import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:PiliPlus/ai_agent/container/container_models.dart';
import 'package:PiliPlus/ai_agent/proxy/agent_proxy_service.dart';
import 'package:PiliPlus/utils/path_utils.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:archive/archive.dart';
import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:path/path.dart' as p;

typedef ContainerCommandExecutor = Future<ContainerExecResult> Function(
  String command, {
  Map<String, String> env,
  Duration timeout,
  String? workingDir,
});

/// 轻量化虚拟 Debian Linux 容器与 Antigravity ACP 联动管理服务
///
/// 仅在 Android、Linux PRoot 或 Windows WSL 中执行 Debian 命令。
class DebianContainerService {
  DebianContainerService._() {
    _loadFromStorage();
    _ensureDefaultTerminalSession();
  }

  static final DebianContainerService instance = DebianContainerService._();
  static const MethodChannel _channel = MethodChannel(
    'com.example.piliplus/linux_container',
  );
  static const EventChannel _streamChannel = EventChannel(
    'com.example.piliplus/linux_container_stream',
  );
  static final RegExp _stateMarkerRegex = RegExp(
    r'__PILI_STATE__:(-?\d+):([A-Za-z0-9+/=]+)',
  );

  /// 测试注入回调，用于离线单元测试容器终端、安装与 ACP 调用链
  static ContainerCommandExecutor? testExecutorOverride;
  static Dio? testDioOverride;

  final Rx<ContainerConfig> config = const ContainerConfig().obs;
  final Rx<ContainerLifecycleState> lifecycle =
      ContainerLifecycleState.uninstalled.obs;
  final RxDouble downloadProgress = 0.0.obs;
  final RxString statusMessage = '容器未开启（默认关闭）'.obs;
  final RxInt rootfsSizeBytes = 0.obs;
  final Rxn<ContainerCapabilities> capabilities = Rxn<ContainerCapabilities>();
  final RxList<ContainerConsoleLine> consoleLogs = <ContainerConsoleLine>[].obs;
  final RxList<TerminalSessionState> terminalSessions =
      <TerminalSessionState>[].obs;
  final RxString activeTerminalSessionId = ''.obs;

  int _terminalSeq = 0;
  final Map<String, Process> _activeSessionProcesses = {};
  final Map<String, Completer<ContainerExecResult>> _pendingStreamCompleters =
      {};
  final Set<String> _interruptedSessionIds = {};
  StreamSubscription<dynamic>? _androidStreamSub;
  final Map<String, String> _streamStdoutCarry = {};
  final Map<String, String> _streamStderrCarry = {};
  final Map<String, StringBuffer> _streamStdoutAccum = {};
  final Map<String, StringBuffer> _streamStderrAccum = {};
  final Map<String, String> _streamWorkingDirUpdates = {};
  final Map<String, String> _streamBackendUsed = {};

  String get _containerRoot {
    final support = appSupportDirPath.isNotEmpty
        ? appSupportDirPath
        : p.join(Directory.systemTemp.path, 'piliplus_agent');
    return p.join(support, 'debian_container');
  }

  String get rootfsDir => p.join(_containerRoot, 'rootfs');
  String get binDir => p.join(_containerRoot, 'bin');
  String get tmpDir => p.join(_containerRoot, 'tmp');
  String get workspaceBindDir {
    final support = appSupportDirPath.isNotEmpty
        ? appSupportDirPath
        : p.join(Directory.systemTemp.path, 'piliplus_files');
    return p.join(support, 'agent_workspace');
  }

  bool get isEnabled => config.value.enabled;
  bool get isRunning =>
      isEnabled && lifecycle.value == ContainerLifecycleState.running;

  void _loadFromStorage() {
    try {
      final enabled = Pref.linuxContainerEnabled;
      final raw = Pref.linuxContainerConfigRaw;
      if (raw != null && raw.trim().isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is Map<String, dynamic>) {
          config.value = ContainerConfig.fromJson(decoded).copyWith(
            enabled: enabled,
          );
        }
      } else {
        config.value = ContainerConfig(enabled: enabled);
      }
      final rootInstalled = _hasRootfsFiles();
      lifecycle.value = !enabled
          ? (rootInstalled
                ? ContainerLifecycleState.stopped
                : ContainerLifecycleState.uninstalled)
          : (rootInstalled
                ? ContainerLifecycleState.stopped
                : ContainerLifecycleState.uninstalled);
      statusMessage.value = !enabled
          ? '容器未开启（默认关闭）'
          : (rootInstalled ? '容器已安装 · 待启动' : '已启用 · 请下载 Debian 轻量镜像');
    } catch (_) {}
  }

  bool _hasRootfsFiles() {
    return File(p.join(rootfsDir, 'bin', 'sh')).existsSync() &&
        File(p.join(rootfsDir, 'usr', 'bin', 'env')).existsSync();
  }

  static const _unsupported = '当前平台未集成 Debian 运行时。可使用文件工作区，或连接外部 Linux 环境。';
  bool get supportsLocalRuntime =>
      testExecutorOverride != null ||
      Platform.isAndroid ||
      Platform.isWindows ||
      Platform.isLinux;

  Future<void> _saveConfig(ContainerConfig next) async {
    config.value = next;
    try {
      await GStorage.setting.putAll({
        SettingBoxKey.linuxContainerEnabled: next.enabled,
        SettingBoxKey.linuxContainerConfig: next.toJsonString(),
      });
    } catch (_) {}
  }

  void _appendConsole(
    String text, {
    bool isCommand = false,
    bool isError = false,
    bool isSystem = false,
    String? sessionId,
  }) {
    if (text.trim().isEmpty) return;
    final entry = ContainerConsoleLine(
      timestampMs: DateTime.now().millisecondsSinceEpoch,
      text: text.trimRight(),
      isCommand: isCommand,
      isError: isError,
      isSystem: isSystem,
    );
    if (sessionId != null) {
      final idx = terminalSessions.indexWhere((s) => s.id == sessionId);
      if (idx >= 0) {
        final cur = terminalSessions[idx];
        final nextLines = [...cur.lines, entry];
        if (nextLines.length > 400) {
          nextLines.removeRange(0, nextLines.length - 400);
        }
        terminalSessions[idx] = cur.copyWith(lines: nextLines);
        if (activeTerminalSessionId.value == sessionId) {
          _syncConsoleLogsFromActive();
        }
        return;
      }
    }
    _ensureDefaultTerminalSession();
    final activeIdx = _activeSessionIndex();
    if (activeIdx >= 0) {
      final cur = terminalSessions[activeIdx];
      final nextLines = [...cur.lines, entry];
      if (nextLines.length > 400) {
        nextLines.removeRange(0, nextLines.length - 400);
      }
      terminalSessions[activeIdx] = cur.copyWith(lines: nextLines);
    }
    consoleLogs.add(entry);
    if (consoleLogs.length > 400) {
      consoleLogs.removeRange(0, consoleLogs.length - 400);
    }
  }

  void _ensureDefaultTerminalSession() {
    if (terminalSessions.isEmpty) {
      _terminalSeq = 1;
      final cwd = config.value.workingDir.isNotEmpty
          ? config.value.workingDir
          : '/root/workspace';
      final initial = TerminalSessionState(
        id: 'term-1',
        title: 'Debian #1',
        workingDir: cwd,
        createdAtMs: DateTime.now().millisecondsSinceEpoch,
      );
      terminalSessions.add(initial);
      activeTerminalSessionId.value = initial.id;
    } else if (activeTerminalSessionId.value.isEmpty ||
        !terminalSessions.any((s) => s.id == activeTerminalSessionId.value)) {
      activeTerminalSessionId.value = terminalSessions.first.id;
    }
  }

  int _activeSessionIndex() {
    _ensureDefaultTerminalSession();
    final idx = terminalSessions.indexWhere(
      (s) => s.id == activeTerminalSessionId.value,
    );
    return idx >= 0 ? idx : 0;
  }

  TerminalSessionState get activeTerminalSession {
    final idx = _activeSessionIndex();
    return terminalSessions[idx];
  }

  void _syncConsoleLogsFromActive() {
    final idx = terminalSessions.indexWhere(
      (s) => s.id == activeTerminalSessionId.value,
    );
    if (idx < 0) return;
    consoleLogs.assignAll(terminalSessions[idx].lines);
  }

  void _updateSession(
    String sessionId,
    TerminalSessionState Function(TerminalSessionState cur) updater,
  ) {
    final idx = terminalSessions.indexWhere((s) => s.id == sessionId);
    if (idx < 0) return;
    terminalSessions[idx] = updater(terminalSessions[idx]);
    if (activeTerminalSessionId.value == sessionId) {
      _syncConsoleLogsFromActive();
    }
  }

  /// 新建并切换到独立终端会话
  TerminalSessionState createTerminalSession({
    String? title,
    String? workingDir,
  }) {
    _ensureDefaultTerminalSession();
    _terminalSeq += 1;
    final id = 'term-$_terminalSeq-${DateTime.now().microsecondsSinceEpoch}';
    final effectiveCwd = (workingDir != null && workingDir.trim().isNotEmpty)
        ? workingDir.trim()
        : (config.value.workingDir.isNotEmpty
              ? config.value.workingDir
              : '/root/workspace');
    final session = TerminalSessionState(
      id: id,
      title: (title != null && title.trim().isNotEmpty)
          ? title.trim()
          : 'Debian #$_terminalSeq',
      workingDir: effectiveCwd,
      createdAtMs: DateTime.now().millisecondsSinceEpoch,
      lines: [
        ContainerConsoleLine(
          timestampMs: DateTime.now().millisecondsSinceEpoch,
          text:
              '已建立独立终端会话 (${(title?.trim().isNotEmpty == true) ? title!.trim() : 'Debian #$_terminalSeq'}) · 工作目录: $effectiveCwd',
          isSystem: true,
        ),
      ],
    );
    terminalSessions.add(session);
    activeTerminalSessionId.value = session.id;
    _syncConsoleLogsFromActive();
    return session;
  }

  void switchTerminalSession(String sessionId) {
    if (!terminalSessions.any((s) => s.id == sessionId)) return;
    activeTerminalSessionId.value = sessionId;
    _syncConsoleLogsFromActive();
  }

  void renameTerminalSession(String sessionId, String newTitle) {
    final trimmed = newTitle.trim();
    if (trimmed.isEmpty) return;
    _updateSession(sessionId, (cur) => cur.copyWith(title: trimmed));
  }

  void clearTerminalSession([String? sessionId]) {
    final sid = sessionId ?? activeTerminalSession.id;
    _updateSession(sid, (cur) => cur.copyWith(lines: const []));
  }

  Future<void> closeTerminalSession(String sessionId) async {
    await interruptSession(sessionId);
    terminalSessions.removeWhere((s) => s.id == sessionId);
    if (terminalSessions.isEmpty) {
      _terminalSeq = 0;
      _ensureDefaultTerminalSession();
    } else if (activeTerminalSessionId.value == sessionId ||
        !terminalSessions.any((s) => s.id == activeTerminalSessionId.value)) {
      activeTerminalSessionId.value = terminalSessions.last.id;
    }
    _syncConsoleLogsFromActive();
  }

  Future<void> restartTerminalSession([String? sessionId]) async {
    final sid = sessionId ?? activeTerminalSession.id;
    await interruptSession(sid);
    final defaultCwd = config.value.workingDir.isNotEmpty
        ? config.value.workingDir
        : '/root/workspace';
    _updateSession(
      sid,
      (cur) => cur.copyWith(
        workingDir: defaultCwd,
        sessionEnv: const {},
        status: TerminalSessionStatus.idle,
        activeCommand: '',
        clearExitCode: true,
        lines: [
          ...cur.lines,
          ContainerConsoleLine(
            timestampMs: DateTime.now().millisecondsSinceEpoch,
            text: '[会话已重置] 工作目录: $defaultCwd，临时环境变量已清空',
            isSystem: true,
          ),
        ],
      ),
    );
  }

  Future<bool> sendStdinToSession(String sessionId, String input) async {
    return sendRawStdinToSession(
      sessionId,
      '$input\n',
      echoLine: '> $input',
    );
  }

  Future<bool> sendRawStdinToSession(
    String sessionId,
    String rawInput, {
    String? echoLine,
  }) async {
    final proc = _activeSessionProcesses[sessionId];
    if (proc != null) {
      try {
        proc.stdin.add(utf8.encode(rawInput));
        await proc.stdin.flush();
        if (echoLine != null && echoLine.isNotEmpty) {
          _appendConsole(echoLine, isSystem: true, sessionId: sessionId);
        }
        return true;
      } catch (_) {
        return false;
      }
    }
    if (Platform.isAndroid || Platform.isIOS) {
      try {
        final ok = await _channel.invokeMethod<bool>('sendContainerStdin', {
          'sessionId': sessionId,
          'input': rawInput,
        });
        if (ok == true) {
          if (echoLine != null && echoLine.isNotEmpty) {
            _appendConsole(echoLine, isSystem: true, sessionId: sessionId);
          }
          return true;
        }
      } catch (_) {}
    }
    return false;
  }

  Future<bool> interruptSession([String? sessionId]) async {
    final sid = sessionId ?? activeTerminalSession.id;
    var interrupted = false;
    _interruptedSessionIds.add(sid);
    final proc = _activeSessionProcesses.remove(sid);
    if (proc != null) {
      interrupted = true;
      try {
        if (!Platform.isWindows) {
          proc.kill(ProcessSignal.sigint);
        } else {
          proc.kill();
        }
      } catch (_) {
        try {
          proc.kill();
        } catch (_) {}
      }
    }
    if (Platform.isAndroid || Platform.isIOS) {
      try {
        final ok = await _channel.invokeMethod<bool>('stopContainerSession', {
          'sessionId': sid,
        });
        if (ok == true) interrupted = true;
      } catch (_) {}
    }
    final completer = _pendingStreamCompleters.remove(sid);
    if (completer != null && !completer.isCompleted) {
      completer.complete(
        const ContainerExecResult(
          exitCode: 130,
          stdout: '',
          stderr: '^C',
          durationMs: 0,
        ),
      );
    }
    if (interrupted) {
      _appendConsole('^C (已中断当前前景进程)', isError: true, sessionId: sid);
      _updateSession(
        sid,
        (cur) => cur.copyWith(
          status: TerminalSessionStatus.idle,
          activeCommand: '',
          lastExitCode: 130,
        ),
      );
    }
    return interrupted;
  }

  Future<void> setEnabled(bool enabled) async {
    if (!enabled) {
      await stopContainer();
    }
    await _saveConfig(config.value.copyWith(enabled: enabled));
    if (!enabled) {
      statusMessage.value = '容器已关闭（释放全部后台占用）';
      return;
    }
    final cap = await probeHostCapabilities();
    if (!supportsLocalRuntime) {
      lifecycle.value = ContainerLifecycleState.uninstalled;
      statusMessage.value = _unsupported;
      return;
    }
    if (cap.rootfsInstalled) {
      if (lifecycle.value == ContainerLifecycleState.uninstalled) {
        lifecycle.value = ContainerLifecycleState.stopped;
      }
      statusMessage.value = '容器已启用 · 可随时启动 Debian';
    } else {
      lifecycle.value = ContainerLifecycleState.uninstalled;
      statusMessage.value =
          Platform.isWindows && cap.backendKind == 'windows_wsl_unimported'
          ? '容器已启用 · 请点击「下载并导入 WSL Debian」完成初始化'
          : '容器已启用 · 请按需下载轻量 Debian 根文件系统';
    }
  }

  Future<void> updateConfig(
    ContainerConfig Function(ContainerConfig cur) updater,
  ) async {
    await _saveConfig(updater(config.value));
  }

  Dio _createDio() {
    if (testDioOverride != null) return testDioOverride!;
    final options = BaseOptions(
      connectTimeout: const Duration(seconds: 20),
      receiveTimeout: const Duration(minutes: 5),
      headers: const {'User-Agent': 'PiliPlus-A/2.2.1 DebianContainer'},
    );
    if (config.value.autoInjectProxy) {
      return AgentProxyService.instance.createProxiedDio(
        options,
        forLinuxContainer: true,
      );
    }
    return Dio(options);
  }

  String get _defaultWslStorageDir => p.join(_containerRoot, 'wsl_vhdx');

  String get _wslStorageDir {
    final custom = config.value.wslInstallPath.trim();
    return custom.isNotEmpty ? custom : _defaultWslStorageDir;
  }

  String resolveWslDistroDirFor(ContainerConfig cfg, String distroName) {
    final custom = cfg.wslInstallPath.trim();
    final base = custom.isNotEmpty ? custom : _defaultWslStorageDir;
    if (distroName.trim().isEmpty) return base;
    if (p.basename(base).toLowerCase() == distroName.trim().toLowerCase()) {
      return base;
    }
    return p.join(base, distroName.trim());
  }

  /// 查询 Windows 注册表 Lxss 分支下指定 WSL 发行版真实的 VHDX 安装目录
  Future<String> getWslDistroBasePath([String? distroName]) async {
    final target = (distroName ?? config.value.wslDistroName).trim();
    final fallback = resolveWslDistroDirFor(config.value, target);
    if (!Platform.isWindows ||
        Platform.environment.containsKey('FLUTTER_TEST') ||
        target.isEmpty) {
      return fallback;
    }
    try {
      final res = await Process.run(
        'reg.exe',
        const [
          'query',
          r'HKCU\Software\Microsoft\Windows\CurrentVersion\Lxss',
          '/s',
        ],
        stdoutEncoding: utf8,
        stderrEncoding: utf8,
      ).timeout(const Duration(seconds: 4));
      if (res.exitCode != 0) return fallback;
      final out = res.stdout.toString();
      var currentName = '';
      String? currentBase;
      for (final rawLine in const LineSplitter().convert(out)) {
        final line = rawLine.trim();
        if (line.isEmpty) {
          if (currentName.toLowerCase() == target.toLowerCase() &&
              currentBase != null &&
              currentBase.isNotEmpty) {
            return currentBase;
          }
          currentName = '';
          currentBase = null;
          continue;
        }
        if (line.startsWith(r'HKEY_')) {
          currentName = '';
          currentBase = null;
          continue;
        }
        if (line.startsWith('DistributionName')) {
          final m = RegExp(r'REG_\S+\s+(.+)$').firstMatch(line);
          if (m != null) currentName = m.group(1)!.trim();
        } else if (line.startsWith('BasePath')) {
          final m = RegExp(r'REG_\S+\s+(.+)$').firstMatch(line);
          if (m != null) {
            var bp = m.group(1)!.trim();
            if (bp.startsWith(r'\\?\')) {
              bp = bp.substring(4);
            }
            currentBase = bp;
          }
        }
      }
      if (currentName.toLowerCase() == target.toLowerCase() &&
          currentBase != null &&
          currentBase.isNotEmpty) {
        return currentBase;
      }
    } catch (_) {}
    return fallback;
  }

  /// 在 Windows 下将已安装的 WSL Debian 发行版迁移到用户指定的新目录
  Future<({bool ok, String path, String message})> moveWslDistro(
    String newBaseOrDir,
  ) async {
    final targetPath = newBaseOrDir.trim();
    if (targetPath.isEmpty) {
      return (ok: false, path: '', message: '目标路径不能为空');
    }
    if (!Platform.isWindows) {
      return (ok: false, path: '', message: '仅 Windows 平台支持 WSL 发行版路径迁移');
    }
    final distros = await _probeWslDistros();
    final activeDistro = _resolveEffectiveWslDistro(config.value, distros);
    if (activeDistro == null) {
      await _saveConfig(config.value.copyWith(wslInstallPath: targetPath));
      await probeHostCapabilities();
      return (
        ok: true,
        path: targetPath,
        message: '已设置新建 WSL 发行版安装目录: $targetPath',
      );
    }

    final destDir = p.normalize(
      p.basename(targetPath).toLowerCase() == activeDistro.toLowerCase()
          ? targetPath
          : p.join(targetPath, activeDistro),
    );
    final oldDir = p.normalize(await getWslDistroBasePath(activeDistro));
    if (p.equals(destDir, oldDir)) {
      return (ok: true, path: destDir, message: 'WSL 当前已位于 $destDir');
    }
    if (p.isWithin(oldDir, destDir)) {
      return (ok: false, path: '', message: '目标目录不能位于原 WSL 存储目录内部');
    }

    await stopContainer();
    lifecycle.value = ContainerLifecycleState.extracting;
    statusMessage.value = '正在迁移 WSL「$activeDistro」到 $destDir ...';
    _appendConsole(
      '[WSL 迁移] $activeDistro: $oldDir -> $destDir',
      isSystem: true,
    );

    try {
      await Process.run(
        'wsl.exe',
        ['--terminate', activeDistro],
        environment: const {'WSL_UTF8': '1'},
        stdoutEncoding: null,
        stderrEncoding: null,
      ).timeout(const Duration(seconds: 20));
    } catch (_) {}

    final destDirObj = Directory(destDir);
    if (!destDirObj.existsSync()) {
      destDirObj.createSync(recursive: true);
    }

    // 优先使用 WSL 2.4+ 原生快速迁移 `--manage <distro> --move <path>`
    try {
      final manageRes = await Process.run(
        'wsl.exe',
        ['--manage', activeDistro, '--move', destDir],
        environment: const {'WSL_UTF8': '1'},
        stdoutEncoding: null,
        stderrEncoding: null,
      ).timeout(const Duration(minutes: 5));
      if (manageRes.exitCode == 0) {
        await _saveConfig(config.value.copyWith(wslInstallPath: destDir));
        await _syncWslContainerDefaults(config.value);
        await probeHostCapabilities();
        lifecycle.value = ContainerLifecycleState.stopped;
        statusMessage.value = 'WSL 发行版「$activeDistro」已迁移到 $destDir';
        _appendConsole('[WSL 迁移] 原生迁移完成 -> $destDir', isSystem: true);
        return (
          ok: true,
          path: destDir,
          message: 'WSL「$activeDistro」已迁移至 $destDir',
        );
      }
    } catch (_) {}

    // 兼容所有 WSL2 版本的无损回退方案：导出 tar -> 校验 -> 注销 -> 导入新目录
    final tmpDirObj = Directory(tmpDir);
    if (!tmpDirObj.existsSync()) tmpDirObj.createSync(recursive: true);
    final exportTar = p.join(
      tmpDir,
      'wsl_move_${DateTime.now().millisecondsSinceEpoch}.tar',
    );
    var unregistered = false;
    try {
      _appendConsole('[WSL 迁移] 正在导出发行版镜像备份...', isSystem: true);
      final expRes = await Process.run(
        'wsl.exe',
        ['--export', activeDistro, exportTar],
        environment: const {'WSL_UTF8': '1'},
        stdoutEncoding: null,
        stderrEncoding: null,
      ).timeout(const Duration(minutes: 6));
      final tarFile = File(exportTar);
      if (expRes.exitCode != 0 ||
          !tarFile.existsSync() ||
          tarFile.lengthSync() < 1024 * 1024) {
        final err = _decodeWslBytes(expRes.stderr).trim();
        throw StateError('WSL 导出失败 (${expRes.exitCode}): $err');
      }

      _appendConsole('[WSL 迁移] 导出完成，正在注册到新路径 $destDir ...', isSystem: true);
      final unregRes = await Process.run(
        'wsl.exe',
        ['--unregister', activeDistro],
        environment: const {'WSL_UTF8': '1'},
        stdoutEncoding: null,
        stderrEncoding: null,
      ).timeout(const Duration(seconds: 40));
      if (unregRes.exitCode != 0) {
        throw StateError(
          '注销旧实例失败 (${unregRes.exitCode}): ${_decodeWslBytes(unregRes.stderr).trim()}',
        );
      }
      unregistered = true;

      var impRes = await Process.run(
        'wsl.exe',
        ['--import', activeDistro, destDir, exportTar, '--version', '2'],
        environment: const {'WSL_UTF8': '1'},
        stdoutEncoding: null,
        stderrEncoding: null,
      ).timeout(const Duration(minutes: 6));
      if (impRes.exitCode != 0) {
        impRes = await Process.run(
          'wsl.exe',
          ['--import', activeDistro, destDir, exportTar],
          environment: const {'WSL_UTF8': '1'},
          stdoutEncoding: null,
          stderrEncoding: null,
        ).timeout(const Duration(minutes: 6));
      }
      if (impRes.exitCode != 0) {
        throw StateError(
          '导入新目录失败 (${impRes.exitCode}): ${_decodeWslBytes(impRes.stderr).trim()}',
        );
      }

      await _saveConfig(config.value.copyWith(wslInstallPath: destDir));
      await _syncWslContainerDefaults(config.value);
      await probeHostCapabilities();
      lifecycle.value = ContainerLifecycleState.stopped;
      statusMessage.value = 'WSL 发行版「$activeDistro」已迁移到 $destDir';
      _appendConsole('[WSL 迁移] 迁移成功 -> $destDir', isSystem: true);
      return (
        ok: true,
        path: destDir,
        message: 'WSL「$activeDistro」已迁移至 $destDir',
      );
    } catch (e) {
      if (unregistered && File(exportTar).existsSync()) {
        // 尝试原地恢复原发行版，防止迁移中途失败丢失系统镜像
        try {
          Directory(oldDir).createSync(recursive: true);
          await Process.run(
            'wsl.exe',
            ['--import', activeDistro, oldDir, exportTar, '--version', '2'],
            environment: const {'WSL_UTF8': '1'},
          ).timeout(const Duration(minutes: 6));
        } catch (_) {}
      }
      await probeHostCapabilities();
      lifecycle.value = ContainerLifecycleState.error;
      statusMessage.value = 'WSL 迁移失败: $e';
      _appendConsole('[WSL 迁移失败] $e', isError: true);
      return (ok: false, path: '', message: 'WSL 迁移失败: $e');
    } finally {
      try {
        final f = File(exportTar);
        if (f.existsSync()) f.deleteSync();
      } catch (_) {}
    }
  }

  static String decodeWslBytesForTest(dynamic raw) => _decodeWslBytes(raw);

  static String _decodeWslBytes(dynamic raw) {
    if (raw == null) return '';
    if (raw is String) return raw;
    if (raw is! List<int> || raw.isEmpty) return '';
    var bytes = raw;
    var isUtf16Le = bytes.length >= 2 && bytes[0] == 0xFF && bytes[1] == 0xFE;
    if (isUtf16Le) {
      bytes = bytes.sublist(2);
    } else if (bytes.length >= 4 && bytes.length.isEven) {
      var oddZeros = 0;
      final pairs = bytes.length ~/ 2;
      for (var i = 1; i < bytes.length; i += 2) {
        if (bytes[i] == 0) oddZeros++;
      }
      if (oddZeros > 0 && (oddZeros * 2 >= pairs || oddZeros >= 2)) {
        isUtf16Le = true;
      }
    }
    if (isUtf16Le) {
      return _decodeUtf16LeUnits(bytes);
    }
    try {
      return utf8.decode(bytes, allowMalformed: false);
    } on FormatException {
      // Windows wsl.exe 的纯中文错误提示有时为无 BOM、几乎无 \x00 的 UTF-16LE
      if (bytes.length >= 4 && bytes.length.isEven) {
        final utf16 = _decodeUtf16LeUnits(bytes);
        if (_looksLikeReadableText(utf16)) {
          return utf16;
        }
      }
      return utf8.decode(bytes, allowMalformed: true);
    }
  }

  static String _decodeUtf16LeUnits(List<int> bytes) {
    final units = <int>[];
    for (var i = 0; i + 1 < bytes.length; i += 2) {
      final code = bytes[i] | (bytes[i + 1] << 8);
      if (code != 0) units.add(code);
    }
    return String.fromCharCodes(units);
  }

  static bool _looksLikeReadableText(String text) {
    if (text.isEmpty) return false;
    var readable = 0;
    for (final rune in text.runes) {
      if ((rune >= 0x20 && rune <= 0x7E) ||
          rune == 0x0A ||
          rune == 0x0D ||
          rune == 0x09 ||
          (rune >= 0x4E00 && rune <= 0x9FFF) ||
          (rune >= 0x3000 && rune <= 0x303F) ||
          (rune >= 0xFF00 && rune <= 0xFFEF)) {
        readable++;
      }
    }
    return readable * 10 >= text.runes.length * 8;
  }

  static Future<List<String>> _probeWslDistros() async {
    if (!Platform.isWindows ||
        Platform.environment.containsKey('FLUTTER_TEST')) {
      return const [];
    }
    try {
      final res = await Process.run(
        'wsl.exe',
        const ['-l', '-q'],
        environment: const {'WSL_UTF8': '1'},
        stdoutEncoding: null,
        stderrEncoding: null,
      ).timeout(const Duration(seconds: 4));
      if (res.exitCode != 0) return const [];
      final text = _decodeWslBytes(res.stdout);
      return const LineSplitter()
          .convert(text)
          .map((e) => e.replaceAll('\u0000', '').trim())
          .where((e) => e.isNotEmpty)
          .toList();
    } catch (_) {
      return const [];
    }
  }

  static String? _resolveEffectiveWslDistro(
    ContainerConfig cfg,
    List<String> distros,
  ) {
    final desired = cfg.wslDistroName.trim();
    for (final d in distros) {
      if (d.toLowerCase() == desired.toLowerCase()) return d;
    }
    for (final fallback in const ['PiliPlus-Debian', 'Debian']) {
      for (final d in distros) {
        if (d.toLowerCase() == fallback.toLowerCase()) return d;
      }
    }
    return null;
  }

  /// 探测当前设备（Android PRoot/Chroot/Ruri · iOS 沙盒 · Desktop WSL/PRoot）真实能力
  Future<ContainerCapabilities> probeHostCapabilities() async {
    final arch = config.value.effectiveArch;
    final hasRootfs = _hasRootfsFiles();

    if (Platform.isAndroid) {
      try {
        final raw = await _channel.invokeMapMethod<String, dynamic>(
          'getCapabilities',
          {
            'rootfsDir': rootfsDir,
            'binDir': binDir,
            'tmpDir': tmpDir,
            'backend': config.value.androidBackend.id,
          },
        );
        if (raw != null) {
          final cap = ContainerCapabilities(
            platformName: Platform.isAndroid ? 'Android' : 'iOS',
            arch: raw['arch']?.toString() ?? arch.debArch,
            backendKind:
                raw['backendKind']?.toString() ??
                (Platform.isAndroid
                    ? 'android_${config.value.androidBackend.id}'
                    : 'ios_user_sandbox'),
            canExecuteShell: raw['canExecuteShell'] == true,
            prootAvailable: raw['prootAvailable'] == true,
            rootAvailable: raw['rootAvailable'] == true,
            ruriAvailable: raw['ruriAvailable'] == true,
            prootPath: raw['prootPath']?.toString() ?? '',
            ruriPath: raw['ruriPath']?.toString() ?? '',
            rootfsPath: raw['rootfsPath']?.toString() ?? rootfsDir,
            rootfsInstalled: raw['rootfsInstalled'] == true || hasRootfs,
            diskUsageBytes: (raw['diskUsageBytes'] as num?)?.toInt() ?? 0,
            note: raw['note']?.toString() ?? '',
          );
          capabilities.value = cap;
          rootfsSizeBytes.value = cap.diskUsageBytes;
          return cap;
        }
      } catch (_) {}
    }

    if (testExecutorOverride != null) {
      final cap = ContainerCapabilities(
        platformName: Platform.operatingSystem,
        arch: arch.debArch,
        backendKind: 'test_proot',
        canExecuteShell: true,
        prootAvailable: true,
        rootfsPath: rootfsDir,
        rootfsInstalled: hasRootfs,
        diskUsageBytes: _measureDirBytes(Directory(rootfsDir)),
        note: '测试注入容器执行器已就绪',
      );
      capabilities.value = cap;
      rootfsSizeBytes.value = cap.diskUsageBytes;
      return cap;
    }

    if (Platform.isWindows) {
      var wslReady = false;
      var distros = const <String>[];
      if (!Platform.environment.containsKey('FLUTTER_TEST')) {
        try {
          final res = await Process.run(
            'wsl.exe',
            const ['--status'],
            environment: const {'WSL_UTF8': '1'},
            stdoutEncoding: null,
            stderrEncoding: null,
          ).timeout(const Duration(seconds: 4));
          wslReady = res.exitCode == 0;
        } catch (_) {}
        if (wslReady) {
          distros = await _probeWslDistros();
        }
      }
      final activeDistro = _resolveEffectiveWslDistro(config.value, distros);
      final wslUsable = wslReady && activeDistro != null;
      final resolvedWslDir = activeDistro != null
          ? await getWslDistroBasePath(activeDistro)
          : resolveWslDistroDirFor(config.value, config.value.wslDistroName);
      final diskBytes =
          _measureDirBytes(Directory(rootfsDir)) +
          _measureDirBytes(Directory(resolvedWslDir));
      final cap = ContainerCapabilities(
        platformName: 'Windows',
        arch: arch.debArch,
        backendKind: wslUsable
            ? 'windows_wsl'
            : (wslReady ? 'windows_wsl_unimported' : 'windows_sandbox'),
        canExecuteShell: wslUsable,
        prootAvailable: false,
        rootfsPath: wslUsable ? resolvedWslDir : resolvedWslDir,
        rootfsInstalled: activeDistro != null,
        diskUsageBytes: diskBytes,
        wslDistros: distros,
        note: wslUsable
            ? 'WSL2 发行版「$activeDistro」已就绪，可直接运行 Debian 与 AGY ACP'
            : (wslReady
                  ? (hasRootfs
                        ? '检测到 WSL2 就绪，但本机仅为旧版未导入目录缓存；请点击「下载并导入 WSL Debian」完成注册'
                        : '检测到 WSL2 服务，请点击「下载并导入 WSL Debian」自动导入注册 ${config.value.wslDistroName}')
                  : '未检测到可用的 WSL2 服务，请先在系统启用 WSL2'),
      );
      if (testExecutorOverride == null &&
          !Platform.environment.containsKey('FLUTTER_TEST') &&
          lifecycle.value != ContainerLifecycleState.downloading &&
          lifecycle.value != ContainerLifecycleState.extracting) {
        if (!wslUsable) {
          lifecycle.value = ContainerLifecycleState.uninstalled;
          if (config.value.enabled) {
            statusMessage.value = wslReady
                ? '尚未导入 WSL2 Debian 发行版 · 请点击下载并导入'
                : '未检测到可用的 WSL2 服务';
          }
        } else if (lifecycle.value == ContainerLifecycleState.uninstalled) {
          lifecycle.value = ContainerLifecycleState.stopped;
          if (config.value.enabled) {
            statusMessage.value = 'WSL2 发行版「$activeDistro」已就绪 · 待启动';
          }
        }
      }
      capabilities.value = cap;
      rootfsSizeBytes.value = cap.diskUsageBytes;
      return cap;
    }

    String prootPath = '';
    if (Platform.isLinux) {
      for (final cand in const ['/usr/bin/proot']) {
        if (File(cand).existsSync()) {
          prootPath = cand;
          break;
        }
      }
    }
    final cap = ContainerCapabilities(
      platformName: Platform.operatingSystem,
      arch: arch.debArch,
      backendKind: Platform.isLinux
          ? (prootPath.isNotEmpty ? 'linux_proot' : 'linux_sandbox')
          : '${Platform.operatingSystem}_sandbox',
      canExecuteShell: prootPath.isNotEmpty && hasRootfs,
      prootAvailable: prootPath.isNotEmpty,
      prootPath: prootPath,
      rootfsPath: rootfsDir,
      rootfsInstalled: hasRootfs,
      diskUsageBytes: _measureDirBytes(Directory(rootfsDir)),
      note: !supportsLocalRuntime
          ? _unsupported
          : (prootPath.isEmpty ? '未检测到可用的 Debian 运行时' : 'Linux PRoot'),
    );
    capabilities.value = cap;
    rootfsSizeBytes.value = cap.diskUsageBytes;
    return cap;
  }

  static int _measureDirBytes(Directory dir) {
    if (!dir.existsSync()) return 0;
    int total = 0;
    try {
      for (final entity in dir.listSync(recursive: true, followLinks: false)) {
        if (entity is File) {
          total += entity.lengthSync();
        }
      }
    } catch (_) {}
    return total;
  }

  static String _formatContainerError(Object error) {
    if (error is DioException) {
      final code = error.response?.statusCode;
      final host = error.requestOptions.uri.host;
      if (code != null) {
        return '镜像节点 $host 返回 HTTP $code，请切换镜像源或在高级设置填写自定义 RootFS 地址';
      }
      return switch (error.type) {
        DioExceptionType.connectionTimeout ||
        DioExceptionType.receiveTimeout ||
        DioExceptionType.sendTimeout => '连接镜像节点 $host 超时，请检查网络或开启内置代理后重试',
        DioExceptionType.connectionError => '无法连接到镜像节点 $host（网络不可达或 TLS 握手失败）',
        _ => '网络请求异常 (${error.message ?? error.type.name})',
      };
    }
    final raw = '$error';
    final firstLine = raw.split('\n').first.trim();
    return firstLine.length > 160
        ? '${firstLine.substring(0, 160)}...'
        : firstLine;
  }

  /// 按需从镜像源下载轻量 Debian RootFS（以及 Android PRoot 静态二进制）
  Future<({bool ok, String message})> downloadAndInstallRootfs() async {
    if (!supportsLocalRuntime) return (ok: false, message: _unsupported);
    if (isRunning || lifecycle.value == ContainerLifecycleState.starting) {
      return (ok: false, message: '请先停止容器，再修复镜像');
    }
    if (lifecycle.value == ContainerLifecycleState.downloading ||
        lifecycle.value == ContainerLifecycleState.extracting) {
      return (ok: false, message: '容器正在下载或解压中');
    }

    final cfg = config.value;
    lifecycle.value = ContainerLifecycleState.downloading;
    downloadProgress.value = 0.0;
    statusMessage.value =
        '正在连接 ${cfg.mirror.label} 拉取 Debian ${cfg.suite.label}...';
    _appendConsole(
      '开始下载 Debian ${cfg.suite.codename} (${cfg.effectiveArch.debArch})',
    );

    try {
      for (final path in [
        _containerRoot,
        rootfsDir,
        binDir,
        tmpDir,
        workspaceBindDir,
      ]) {
        final d = Directory(path);
        if (!d.existsSync()) d.createSync(recursive: true);
      }

      final dio = _createDio();
      final resolvedUrl = await _resolveDownloadTarballUrl(dio, cfg);
      _appendConsole('解析镜像地址: $resolvedUrl');
      final archivePathPart = Uri.parse(resolvedUrl).path.toLowerCase();
      final archiveName =
          archivePathPart.endsWith('.tar.gz') ||
              archivePathPart.endsWith('.tgz')
          ? 'rootfs.tar.gz'
          : (archivePathPart.endsWith('.zip')
                ? 'rootfs.zip'
                : (archivePathPart.endsWith('.tar')
                      ? 'rootfs.tar'
                      : 'rootfs.tar.xz'));
      final archivePath = p.join(tmpDir, archiveName);

      await dio.download(
        resolvedUrl,
        archivePath,
        onReceiveProgress: (received, total) {
          if (total > 0) {
            downloadProgress.value = (received / total).clamp(0.0, 1.0);
          }
        },
      );

      lifecycle.value = ContainerLifecycleState.extracting;
      if (Platform.isWindows) {
        statusMessage.value = '正在解包并自动导入注册 WSL2 发行版...';
        await _importWindowsWslArchive(File(archivePath), cfg);
        // WSL 导入成功后清理历史遗留的解压目录，避免占用双倍磁盘空间与状态误判
        final legacyRootfs = Directory(rootfsDir);
        if (legacyRootfs.existsSync()) {
          try {
            legacyRootfs.deleteSync(recursive: true);
          } catch (_) {}
        }
      } else {
        statusMessage.value = '正在解压并保留符号链接与可执行权限...';
        await _extractRootfsArchive(
          File(archivePath),
          stripDocs: cfg.stripDocsOnExtract,
        );

        if (!_hasRootfsFiles()) {
          throw StateError('镜像缺少 /bin/sh 或 /usr/bin/env，请更换 Debian 镜像');
        }
        // Android 按需拉取当前方案对应的 PRoot 或 Ruri 运行时二进制
        if (Platform.isAndroid) {
          if (cfg.androidBackend == ContainerAndroidBackend.ruri) {
            final result = await ensureAndroidRuriBinary(dio: dio, cfg: cfg);
            if (!result.ok) throw StateError(result.message);
          } else if (cfg.androidBackend == ContainerAndroidBackend.proot) {
            await _ensureAndroidProotBinary(dio, cfg);
          }
        }

        await _writeContainerDefaults(cfg);
      }
      if (File(archivePath).existsSync()) {
        try {
          File(archivePath).deleteSync();
        } catch (_) {}
      }

      final nowCfg = cfg.copyWith(
        enabled: true,
        installedAtMs: DateTime.now().millisecondsSinceEpoch,
      );
      await _saveConfig(nowCfg);
      lifecycle.value = ContainerLifecycleState.stopped;
      final capability = await probeHostCapabilities();
      if (Platform.isAndroid && !capability.canExecuteShell) {
        throw StateError(
          capability.note.isNotEmpty ? capability.note : '容器引擎尚未就绪',
        );
      }
      if (Platform.isWindows) {
        final sync = await _syncWslContainerDefaults(nowCfg);
        if (!sync.ok) throw StateError(sync.combinedOutput);
      }
      statusMessage.value = 'Debian ${cfg.suite.label} 部署完成，可立即启动';
      _appendConsole(statusMessage.value);
      return (ok: true, message: statusMessage.value);
    } catch (e) {
      final hasReadyHost = Platform.isWindows
          ? (capabilities.value?.rootfsInstalled ?? false)
          : _hasRootfsFiles();
      lifecycle.value = hasReadyHost
          ? ContainerLifecycleState.stopped
          : ContainerLifecycleState.error;
      final concise = _formatContainerError(e);
      statusMessage.value = '下载或初始化 Debian 失败: $concise';
      _appendConsole(statusMessage.value, isError: true);
      return (ok: false, message: statusMessage.value);
    }
  }

  Future<String> _resolveDownloadTarballUrl(
    Dio dio,
    ContainerConfig cfg,
  ) async {
    final candidates = cfg.resolveCandidateRootfsUrls();
    Object? lastError;
    for (final baseUrl in candidates) {
      if (!baseUrl.endsWith('/')) return baseUrl;
      // LXC 镜像索引目录下 href 可能经过 URL 编码（如 20261211_05%3A24/ 或 20261211_05:24/）
      try {
        final resp = await dio.get<String>(
          baseUrl,
          options: Options(responseType: ResponseType.plain),
        );
        final body = resp.data ?? '';
        final matches =
            RegExp(
              r'''href=["']([0-9]{8}_[0-9]{2}(?::|%3[Aa])[0-9]{2}/?)["']''',
            ).allMatches(body).map((m) {
              final raw = m.group(1)!;
              return raw.endsWith('/') ? raw : '$raw/';
            }).toList();
        if (matches.isNotEmpty) {
          matches.sort((a, b) {
            final da = Uri.decodeComponent(a);
            final db = Uri.decodeComponent(b);
            return da.compareTo(db);
          });
          final tarballUrl = '$baseUrl${matches.last}rootfs.tar.xz';
          if (testDioOverride != null) {
            return tarballUrl;
          }
          final head = await dio.head<dynamic>(
            tarballUrl,
            options: Options(
              validateStatus: (code) =>
                  code != null && (code < 400 || code == 403 || code == 405),
            ),
          );
          if ((head.statusCode ?? 400) < 400 ||
              head.statusCode == 403 ||
              head.statusCode == 405) {
            return tarballUrl;
          }
        }
      } catch (e) {
        lastError = e;
        _appendConsole(
          '镜像节点暂不可用 ($baseUrl): ${_formatContainerError(e)}，自动切换下一个节点...',
        );
      }
    }
    if (lastError != null) {
      throw lastError;
    }
    throw StateError('未找到可用的 Debian RootFS 镜像节点');
  }

  Future<void> _ensureAndroidProotBinary(Dio dio, ContainerConfig cfg) async {
    final prootOut = File(p.join(binDir, 'proot'));
    final tallocOut = File(p.join(binDir, 'libtalloc.so.2'));
    final loader = File(p.join(binDir, 'loader'));
    final shmem = File(p.join(binDir, 'libandroid-shmem.so'));
    if (prootOut.existsSync() &&
        prootOut.lengthSync() > 10000 &&
        tallocOut.existsSync() &&
        tallocOut.lengthSync() > 1000 &&
        shmem.existsSync() &&
        shmem.lengthSync() > 0 &&
        loader.existsSync() &&
        loader.lengthSync() > 0) {
      await _prepareAndroidExecutable(loader);
      await _prepareAndroidExecutable(prootOut);
      return;
    }

    final custom = cfg.customProotUrl.trim();
    if (custom.isNotEmpty) {
      await dio.download(custom, prootOut.path);
    } else {
      final termuxArch = switch (cfg.effectiveArch) {
        ContainerArch.arm64 => 'aarch64',
        ContainerArch.armhf => 'arm',
        ContainerArch.amd64 => 'x86_64',
      };
      // 从 TUNA / 官方 Termux APT 池拉取 proot 与 libtalloc deb 包并解析 data.tar.xz
      const poolMirrors = [
        'https://mirrors.tuna.tsinghua.edu.cn/termux/apt/termux-main/pool/main',
        'https://mirrors.bfsu.edu.cn/termux/apt/termux-main/pool/main',
        'https://packages.termux.dev/apt/termux-main/pool/main',
      ];
      Future<bool> fetchDebAndExtract({
        required String subDir,
        required String pkgPrefix,
        required String targetFileToken,
        required File outFile,
      }) async {
        for (final base in poolMirrors) {
          final indexUrl = '$base/$subDir/';
          try {
            final resp = await dio.get<String>(
              indexUrl,
              options: Options(responseType: ResponseType.plain),
            );
            final body = resp.data ?? '';
            final debMatches = RegExp(
              'href=["\'](${RegExp.escape(pkgPrefix)}_[^"\']+_${RegExp.escape(termuxArch)}\\.deb)["\']',
            ).allMatches(body).map((m) => m.group(1)!).toList();
            if (debMatches.isEmpty) continue;
            debMatches.sort();
            final debUrl = '$indexUrl${debMatches.last}';
            final debTmp = File(p.join(tmpDir, debMatches.last));
            await dio.download(debUrl, debTmp.path);
            final extracted = await Isolate.run(
              () => _extractSingleBinaryFromDeb(
                debTmp.path,
                targetFileToken,
              ),
            );
            if (pkgPrefix == 'proot') {
              final loaderBytes = await Isolate.run(
                () => _extractSingleBinaryFromDeb(
                  debTmp.path,
                  '/libexec/proot/loader',
                ),
              );
              if (loaderBytes == null || loaderBytes.isEmpty) continue;
              await loader.writeAsBytes(loaderBytes);
            }
            if (debTmp.existsSync()) {
              try {
                debTmp.deleteSync();
              } catch (_) {}
            }
            if (extracted != null && extracted.isNotEmpty) {
              await outFile.writeAsBytes(extracted);
              return true;
            }
          } catch (_) {}
        }
        return false;
      }

      final gotProot = await fetchDebAndExtract(
        subDir: 'p/proot',
        pkgPrefix: 'proot',
        targetFileToken: '/bin/proot',
        outFile: prootOut,
      );
      final gotTalloc = await fetchDebAndExtract(
        subDir: 'libt/libtalloc',
        pkgPrefix: 'libtalloc',
        targetFileToken: 'libtalloc.so',
        outFile: tallocOut,
      );
      final gotShmem = await fetchDebAndExtract(
        subDir: 'liba/libandroid-shmem',
        pkgPrefix: 'libandroid-shmem',
        targetFileToken: 'libandroid-shmem.so',
        outFile: shmem,
      );
      if (!gotProot || !gotTalloc || !gotShmem) {
        final missing = [
          if (!gotProot) 'PRoot/loader',
          if (!gotTalloc) 'libtalloc',
          if (!gotShmem) 'libandroid-shmem',
        ];
        throw StateError('下载容器依赖失败：${missing.join('、')}。请检查镜像源或网络。');
      }
      await _prepareAndroidExecutable(loader);
    }
    await _prepareAndroidExecutable(prootOut);
  }

  Future<void> _prepareAndroidExecutable(File binary) async {
    final prepared = await _channel.invokeMethod<bool>('prepareProot', {
      'prootPath': binary.path,
    });
    if (prepared != true)
      throw StateError('无法设置 ${p.basename(binary.path)} 执行权限');
  }

  /// 按需从 RuriOSS/ruri GitHub Releases 下载静态 Ruri 二进制（Android Root 容器）
  Future<({bool ok, String message})> ensureAndroidRuriBinary({
    Dio? dio,
    ContainerConfig? cfg,
  }) async {
    final activeCfg = cfg ?? config.value;
    final ruriOut = File(p.join(binDir, 'ruri'));
    if (ruriOut.existsSync() && ruriOut.lengthSync() > 10000) {
      if (Platform.isAndroid) {
        try {
          await _channel.invokeMethod<bool>('prepareBinary', {
            'path': ruriOut.path,
            'name': 'ruri',
          });
        } catch (_) {}
      }
      return (ok: true, message: 'Ruri 容器二进制已就绪');
    }

    final client = dio ?? _createDio();
    final mirrorCfg = AgentProxyService.instance.config.value;
    try {
      final dir = Directory(binDir);
      if (!dir.existsSync()) dir.createSync(recursive: true);

      final custom = activeCfg.customRuriUrl.trim();
      String archiveOrBinUrl = custom;
      if (archiveOrBinUrl.isEmpty) {
        final targetToken = switch (activeCfg.effectiveArch) {
          ContainerArch.arm64 => 'aarch64',
          ContainerArch.armhf => 'armv7',
          ContainerArch.amd64 => 'x86_64',
        };
        var assetUrls = <String>[];
        try {
          final apiUrl = mirrorCfg.githubMirror.rewriteUrl(
            'https://api.github.com/repos/RuriOSS/ruri/releases/latest',
            customPrefix: mirrorCfg.customGithubMirrorPrefix,
          );
          final resp = await client.get<dynamic>(
            apiUrl,
            options: Options(validateStatus: (_) => true),
          );
          if ((resp.statusCode ?? 500) < 400 && resp.data is Map) {
            final assets = (resp.data['assets'] as List?) ?? const [];
            assetUrls = assets
                .whereType<Map>()
                .map((a) => a['browser_download_url']?.toString() ?? '')
                .where((u) => u.isNotEmpty)
                .toList();
          }
        } catch (_) {}

        if (assetUrls.isEmpty) {
          try {
            final htmlResp = await client.get<String>(
              'https://github.com/RuriOSS/ruri/releases/latest',
              options: Options(
                responseType: ResponseType.plain,
                validateStatus: (_) => true,
              ),
            );
            final tagMatch = RegExp(
              r'/RuriOSS/ruri/releases/tag/([^"/?#]+)',
            ).firstMatch(htmlResp.data ?? '');
            final tag = tagMatch?.group(1);
            if (tag != null && tag.isNotEmpty) {
              final expResp = await client.get<String>(
                'https://github.com/RuriOSS/ruri/releases/expanded_assets/$tag',
                options: Options(
                  responseType: ResponseType.plain,
                  validateStatus: (_) => true,
                ),
              );
              final matches = RegExp(
                r'href="([^"]*/RuriOSS/ruri/releases/download/[^"]+)"',
              ).allMatches(expResp.data ?? '');
              for (final m in matches) {
                final rawHref = m.group(1)!;
                final full = rawHref.startsWith('http')
                    ? rawHref
                    : 'https://github.com$rawHref';
                if (!assetUrls.contains(full)) assetUrls.add(full);
              }
            }
          } catch (_) {}
        }

        if (assetUrls.isNotEmpty) {
          final exact = assetUrls.where(
            (u) {
              final b = p.basename(u).toLowerCase();
              return b.startsWith('$targetToken.') || b == '$targetToken.tar';
            },
          ).toList();
          final fallback = assetUrls
              .where(
                (u) => p.basename(u).toLowerCase().contains(targetToken),
              )
              .toList();
          final pickedRaw = exact.isNotEmpty
              ? exact.first
              : (fallback.isNotEmpty ? fallback.first : '');
          if (pickedRaw.isNotEmpty) {
            archiveOrBinUrl = mirrorCfg.githubMirror.rewriteUrl(
              pickedRaw,
              customPrefix: mirrorCfg.customGithubMirrorPrefix,
            );
          }
        }
      }

      if (archiveOrBinUrl.isEmpty) {
        return (
          ok: false,
          message: '未找到匹配 ${activeCfg.effectiveArch.gnuArch} 的 Ruri Release 资产',
        );
      }

      final tmpArchive = File(p.join(tmpDir, 'ruri_download.tar'));
      if (!Directory(tmpDir).existsSync()) {
        Directory(tmpDir).createSync(recursive: true);
      }
      await client.download(archiveOrBinUrl, tmpArchive.path);

      if (archiveOrBinUrl.toLowerCase().endsWith('.tar')) {
        final extracted = await Isolate.run(() {
          final tarBytes = File(tmpArchive.path).readAsBytesSync();
          final arch = TarDecoder().decodeBytes(tarBytes);
          for (final entry in arch) {
            if (!entry.isFile || entry.isSymbolicLink || entry.isHardLink) {
              continue;
            }
            final base = p.basename(entry.name).toLowerCase();
            final data = entry.content as List<int>;
            if (data.length > 10000 &&
                (base == 'ruri' ||
                    (!base.endsWith('.md') && !base.endsWith('.txt')))) {
              return data;
            }
          }
          return null;
        });
        if (extracted != null && extracted.isNotEmpty) {
          await ruriOut.writeAsBytes(extracted);
        }
      } else {
        await tmpArchive.copy(ruriOut.path);
      }
      if (tmpArchive.existsSync()) {
        try {
          tmpArchive.deleteSync();
        } catch (_) {}
      }

      if (ruriOut.existsSync() && ruriOut.lengthSync() > 10000) {
        if (Platform.isAndroid) {
          await _channel.invokeMethod<bool>('prepareBinary', {
            'path': ruriOut.path,
            'name': 'ruri',
          });
        }
        await probeHostCapabilities();
        return (ok: true, message: 'Ruri 容器引擎下载并部署成功');
      }
      return (ok: false, message: 'Ruri 压缩包中未找到有效可执行文件');
    } catch (e) {
      return (ok: false, message: 'Ruri 下载失败: ${_formatContainerError(e)}');
    }
  }

  static List<int>? _extractSingleBinaryFromDeb(
    String debPath,
    String targetSuffix,
  ) {
    final debBytes = File(debPath).readAsBytesSync();
    // Unix `ar` archive header: `!<arch>\n` (8 bytes)
    if (debBytes.length < 8 ||
        ascii.decode(debBytes.sublist(0, 8), allowInvalid: true) !=
            '!<arch>\n') {
      return null;
    }
    var offset = 8;
    while (offset + 60 <= debBytes.length) {
      final header = ascii.decode(
        debBytes.sublist(offset, offset + 60),
        allowInvalid: true,
      );
      final name = header.substring(0, 16).trim();
      final sizeStr = header.substring(48, 58).trim();
      final size = int.tryParse(sizeStr) ?? 0;
      offset += 60;
      if (offset + size > debBytes.length) break;
      final data = debBytes.sublist(offset, offset + size);
      offset += size;
      if (offset.isOdd) offset += 1;

      if (name.startsWith('data.tar')) {
        List<int> tarBytes;
        if (name.contains('.xz')) {
          tarBytes = XZDecoder().decodeBytes(data);
        } else if (name.contains('.gz')) {
          tarBytes = GZipDecoder().decodeBytes(data);
        } else if (name.endsWith('.tar') || name.endsWith('/')) {
          tarBytes = data;
        } else {
          continue;
        }
        final archive = TarDecoder().decodeBytes(tarBytes);
        for (final entry in archive) {
          // archive-4.7.1 对 symlink 的 isFile 也返回 true，必须过滤 symlink/hardlink 与空文件
          if (!entry.isFile || entry.isSymbolicLink || entry.isHardLink) {
            continue;
          }
          final content = entry.content as List<int>;
          if (content.isEmpty) continue;
          if (entry.name.endsWith(targetSuffix) ||
              p.basename(entry.name).startsWith(targetSuffix)) {
            return content;
          }
        }
      }
    }
    return null;
  }

  Future<void> _importWindowsWslArchive(
    File archiveFile,
    ContainerConfig cfg,
  ) async {
    final lower = archiveFile.path.toLowerCase();
    final tarOutPath = p.join(tmpDir, 'wsl_import.tar');
    final needsXz = lower.endsWith('.tar.xz') || lower.endsWith('.txz');
    final needsGz = lower.endsWith('.tar.gz') || lower.endsWith('.tgz');
    final needsZip = lower.endsWith('.zip');
    if (needsXz || needsGz || needsZip) {
      final src = archiveFile.path;
      await Isolate.run(() {
        final raw = File(src).readAsBytesSync();
        if (needsZip) {
          final zipArchive = ZipDecoder().decodeBytes(raw);
          ArchiveFile? nestedTar;
          for (final entry in zipArchive) {
            if (!entry.isFile) continue;
            final nameLower = entry.name.toLowerCase();
            if (nameLower.endsWith('.tar.xz') ||
                nameLower.endsWith('.txz') ||
                nameLower.endsWith('.tar.gz') ||
                nameLower.endsWith('.tgz') ||
                nameLower.endsWith('.tar')) {
              nestedTar = entry;
              break;
            }
          }
          if (nestedTar != null) {
            final nestedBytes = nestedTar.content as List<int>;
            final nestedLower = nestedTar.name.toLowerCase();
            final decoded =
                (nestedLower.endsWith('.tar.xz') ||
                    nestedLower.endsWith('.txz'))
                ? XZDecoder().decodeBytes(nestedBytes)
                : ((nestedLower.endsWith('.tar.gz') ||
                          nestedLower.endsWith('.tgz'))
                      ? GZipDecoder().decodeBytes(nestedBytes)
                      : nestedBytes);
            File(tarOutPath).writeAsBytesSync(decoded);
          } else {
            final tarEncoder = TarEncoder();
            File(tarOutPath).writeAsBytesSync(tarEncoder.encode(zipArchive));
          }
        } else {
          final tarBytes = needsXz
              ? XZDecoder().decodeBytes(raw)
              : GZipDecoder().decodeBytes(raw);
          File(tarOutPath).writeAsBytesSync(tarBytes);
        }
      });
    } else {
      await archiveFile.copy(tarOutPath);
    }

    final distros = await _probeWslDistros();
    var targetDistro = cfg.wslDistroName.trim();
    if (targetDistro.isEmpty ||
        (targetDistro == 'Debian' && !distros.contains('Debian'))) {
      targetDistro = 'PiliPlus-Debian';
      await _saveConfig(cfg.copyWith(wslDistroName: targetDistro));
    }

    final vhdxDir = Directory(resolveWslDistroDirFor(cfg, targetDistro));
    if (!vhdxDir.existsSync()) vhdxDir.createSync(recursive: true);

    if (distros.any((d) => d.toLowerCase() == targetDistro.toLowerCase())) {
      await Process.run(
        'wsl.exe',
        ['--unregister', targetDistro],
        environment: const {'WSL_UTF8': '1'},
        stdoutEncoding: null,
        stderrEncoding: null,
      ).timeout(const Duration(seconds: 30));
    }

    var importRes = await Process.run(
      'wsl.exe',
      ['--import', targetDistro, vhdxDir.path, tarOutPath, '--version', '2'],
      environment: const {'WSL_UTF8': '1'},
      stdoutEncoding: null,
      stderrEncoding: null,
    ).timeout(const Duration(minutes: 4));
    if (importRes.exitCode != 0) {
      importRes = await Process.run(
        'wsl.exe',
        ['--import', targetDistro, vhdxDir.path, tarOutPath],
        environment: const {'WSL_UTF8': '1'},
        stdoutEncoding: null,
        stderrEncoding: null,
      ).timeout(const Duration(minutes: 4));
    }

    if (File(tarOutPath).existsSync()) {
      try {
        File(tarOutPath).deleteSync();
      } catch (_) {}
    }

    if (importRes.exitCode != 0) {
      final errText = _decodeWslBytes(importRes.stderr).trim();
      final outText = _decodeWslBytes(importRes.stdout).trim();
      throw StateError(
        'WSL 导入失败 (${importRes.exitCode}): ${errText.isNotEmpty ? errText : outText}',
      );
    }
  }

  Future<ContainerExecResult> _syncWslContainerDefaults(
    ContainerConfig cfg,
  ) {
    final wsDir = Directory(workspaceBindDir);
    if (!wsDir.existsSync()) {
      wsDir.createSync(recursive: true);
    }
    final sourcesB64 = base64Encode(utf8.encode(cfg.buildAptSourcesList()));
    const resolv =
        'nameserver 223.5.5.5\nnameserver 119.29.29.29\nnameserver 8.8.8.8\n';
    final resolvB64 = base64Encode(utf8.encode(resolv));
    final wslWorkspace = _toWslPath(workspaceBindDir);
    return exec(
      'mkdir -p /etc /root/.config/agy && '
      'echo "$sourcesB64" | base64 -d > /etc/sources.list && '
      'echo "$sourcesB64" | base64 -d > /etc/apt/sources.list && '
      'echo "$resolvB64" | base64 -d > /etc/resolv.conf && '
      'rm -rf /root/workspace && ln -s "$wslWorkspace" /root/workspace',
      workingDir: '/',
      timeout: const Duration(seconds: 20),
      recordToConsole: false,
    );
  }

  File? _findCachedRootfsArchive() {
    for (final name in const [
      'rootfs.tar.xz',
      'rootfs.txz',
      'rootfs.tar.gz',
      'rootfs.tgz',
      'rootfs.tar',
      'rootfs.zip',
    ]) {
      final f = File(p.join(tmpDir, name));
      if (f.existsSync() && f.lengthSync() > 1024 * 1024) {
        return f;
      }
    }
    return null;
  }

  static String _toWslPath(String winPath) {
    final norm = winPath.replaceAll('\\', '/');
    final m = RegExp(r'^([A-Za-z]):/(.*)$').firstMatch(norm);
    if (m != null) {
      return '/mnt/${m.group(1)!.toLowerCase()}/${m.group(2)}';
    }
    return norm;
  }

  Future<void> _extractRootfsArchive(
    File archiveFile, {
    required bool stripDocs,
  }) async {
    final srcPath = archiveFile.path;
    final destRoot = rootfsDir;
    final isPosix = !Platform.isWindows;
    await Isolate.run(
      () => _extractRootfsArchiveSync(srcPath, destRoot, stripDocs, isPosix),
    );
  }

  static void _extractRootfsArchiveSync(
    String srcPath,
    String destRoot,
    bool stripDocs,
    bool isPosix,
  ) {
    final lower = srcPath.toLowerCase();
    final targetRoot = Directory(destRoot);
    if (!targetRoot.existsSync()) targetRoot.createSync(recursive: true);

    bool shouldSkip(String rawPath) {
      if (!stripDocs) return false;
      final n = rawPath.replaceFirst(RegExp(r'^\.?/+'), '');
      return n.startsWith('usr/share/doc/') ||
          n.startsWith('usr/share/man/') ||
          n.startsWith('usr/share/info/');
    }

    // A Debian tar can be much larger than its download. Keep the decoded
    // bytes on disk and stream each entry instead of retaining two full copies.
    final input = InputFileStream(srcPath);
    InputFileStream? tarInput;
    Directory? work;
    try {
      final Archive archive;
      if (lower.endsWith('.zip')) {
        archive = ZipDecoder().decodeStream(input, verify: true);
      } else if (lower.endsWith('.tar')) {
        archive = TarDecoder().decodeStream(input, verify: true);
      } else {
        work = File(srcPath).parent.createTempSync('unpack-');
        final tarPath = p.join(work.path, 'image.tar');
        final output = OutputFileStream(tarPath);
        try {
          final ok = lower.endsWith('.tar.gz') || lower.endsWith('.tgz')
              ? const GZipDecoder().decodeStream(input, output, verify: true)
              : XZDecoder().decodeStream(input, output, verify: true);
          if (!ok) throw const FormatException('Debian 镜像解压失败');
        } finally {
          output.closeSync();
        }
        tarInput = InputFileStream(tarPath);
        archive = TarDecoder().decodeStream(tarInput, verify: true);
      }
      if (archive.isEmpty) throw const FormatException('无法识别 Debian 镜像');
      _installEntries(archive, targetRoot, shouldSkip, isPosix);
    } finally {
      tarInput?.closeSync();
      input.closeSync();
      work?.deleteSync(recursive: true);
    }
  }

  static void _installEntries(
    Archive archive,
    Directory targetRoot,
    bool Function(String) shouldSkip,
    bool isPosix,
  ) {
    final normRoot = p.normalize(targetRoot.path);
    final deferredHardLinks = <({String linkPath, String targetRel})>[];
    final executableFiles = <String>[];

    for (final entry in archive) {
      final rel = entry.name.replaceFirst(RegExp(r'^\.?/+'), '');
      if (rel.isEmpty || shouldSkip(rel)) continue;
      final destPath = p.normalize(p.join(normRoot, rel));
      if (!p.isWithin(normRoot, destPath) && !p.equals(normRoot, destPath)) {
        continue;
      }

      if (entry.isHardLink) {
        final target = (entry.symbolicLink ?? '').replaceFirst(
          RegExp(r'^\.?/+'),
          '',
        );
        if (target.isNotEmpty) {
          // archive 4 returns hard-link targets relative to the link's parent.
          deferredHardLinks.add((
            linkPath: destPath,
            targetRel: p.join(p.dirname(rel), target),
          ));
        }
        continue;
      }

      if (entry.isSymbolicLink || (entry.symbolicLink?.isNotEmpty ?? false)) {
        final target = entry.symbolicLink!;
        // Absolute paths in a rootfs are guest paths, never host paths.
        final resolved = p.normalize(
          target.startsWith('/')
              ? p.join(normRoot, target.replaceFirst(RegExp(r'^/+'), ''))
              : p.join(p.dirname(destPath), target),
        );
        if (resolved != normRoot && !p.isWithin(normRoot, resolved)) continue;
        final linkTarget = p.relative(resolved, from: p.dirname(destPath));
        if (isPosix) {
          try {
            final linkEntity = Link(destPath);
            linkEntity.parent.createSync(recursive: true);
            if (linkEntity.existsSync()) linkEntity.deleteSync();
            linkEntity.createSync(linkTarget);
          } catch (_) {}
        }
        continue;
      }

      if (entry.isFile) {
        final out = File(destPath);
        out.parent.createSync(recursive: true);
        final stream = OutputFileStream(destPath);
        try {
          entry.writeContent(stream);
        } finally {
          stream.closeSync();
        }
        if (isPosix && (entry.mode & 0x49) != 0) {
          executableFiles.add(destPath);
        }
      } else {
        Directory(destPath).createSync(recursive: true);
      }
    }

    for (final hl in deferredHardLinks) {
      final targetPath = p.normalize(p.join(normRoot, hl.targetRel));
      if (!p.isWithin(normRoot, targetPath)) continue;
      final srcFile = File(targetPath);
      if (srcFile.existsSync()) {
        try {
          final dstFile = File(hl.linkPath);
          dstFile.parent.createSync(recursive: true);
          srcFile.copySync(dstFile.path);
          if (isPosix && executableFiles.contains(srcFile.path)) {
            executableFiles.add(dstFile.path);
          }
        } catch (_) {}
      }
    }

    if (isPosix && executableFiles.isNotEmpty) {
      for (var i = 0; i < executableFiles.length; i += 80) {
        final end = (i + 80 < executableFiles.length)
            ? i + 80
            : executableFiles.length;
        try {
          final result = Process.runSync('chmod', [
            '+x',
            ...executableFiles.sublist(i, end),
          ]);
          if (result.exitCode != 0)
            throw FileSystemException('设置镜像执行权限失败：${result.stderr}');
        } on ProcessException {
          throw const FileSystemException('系统无法执行 chmod，无法部署 Debian');
        }
      }
    }
  }

  Future<void> _writeContainerDefaults(ContainerConfig cfg) async {
    final etcDir = Directory(p.join(rootfsDir, 'etc'));
    if (!etcDir.existsSync()) etcDir.createSync(recursive: true);

    final apt = await Directory(p.join(etcDir.path, 'apt'))
        .create(recursive: true);
    await File(p.join(apt.path, 'sources.list'))
        .writeAsString(cfg.buildAptSourcesList());
    final dns = File(p.join(etcDir.path, 'resolv.conf'));
    if (await FileSystemEntity.isLink(dns.path)) await Link(dns.path).delete();
    if (!await dns.exists() || await dns.length() == 0) {
      await dns.writeAsString(
        'nameserver 223.5.5.5\nnameserver 119.29.29.29\nnameserver 8.8.8.8\n',
      );
    }
    final rootWorkspace = Directory(p.join(rootfsDir, 'root', 'workspace'));
    if (!rootWorkspace.existsSync()) rootWorkspace.createSync(recursive: true);
  }

  Future<({bool ok, String message})> startContainer() async {
    if (!supportsLocalRuntime) return (ok: false, message: _unsupported);
    if (lifecycle.value == ContainerLifecycleState.downloading ||
        lifecycle.value == ContainerLifecycleState.extracting ||
        lifecycle.value == ContainerLifecycleState.starting) {
      return (ok: false, message: '容器正在部署或启动，请稍候');
    }
    if (!config.value.enabled) {
      await setEnabled(true);
    }

    if (Platform.isWindows &&
        testExecutorOverride == null &&
        !Platform.environment.containsKey('FLUTTER_TEST')) {
      var cap = await probeHostCapabilities();
      if (cap.backendKind == 'windows_sandbox') {
        lifecycle.value = ContainerLifecycleState.error;
        statusMessage.value = '未检测到可用的 WSL2 服务，请先在系统启用 WSL2';
        return (ok: false, message: statusMessage.value);
      }
      if (!cap.rootfsInstalled) {
        final cachedArchive = _findCachedRootfsArchive();
        if (cachedArchive != null) {
          try {
            lifecycle.value = ContainerLifecycleState.extracting;
            statusMessage.value = '正在从本地缓存自动导入 WSL2 Debian 发行版...';
            await _importWindowsWslArchive(cachedArchive, config.value);
            cap = await probeHostCapabilities();
          } catch (e) {
            lifecycle.value = ContainerLifecycleState.uninstalled;
            statusMessage.value = '自动导入 WSL2 失败: ${_formatContainerError(e)}';
            _appendConsole(statusMessage.value, isError: true);
            return (ok: false, message: statusMessage.value);
          }
        }
      }
      if (!cap.rootfsInstalled || !cap.canExecuteShell) {
        lifecycle.value = ContainerLifecycleState.uninstalled;
        statusMessage.value = '未检测到已导入的 WSL Debian 发行版，请点击「下载并导入 WSL Debian」';
        _appendConsole(statusMessage.value, isError: true);
        return (ok: false, message: statusMessage.value);
      }
      lifecycle.value = ContainerLifecycleState.starting;
      final syncRes = await _syncWslContainerDefaults(config.value);
      if (!syncRes.ok) {
        lifecycle.value = ContainerLifecycleState.error;
        final err = syncRes.combinedOutput.isNotEmpty
            ? syncRes.combinedOutput
            : 'exitCode=${syncRes.exitCode}';
        statusMessage.value = 'WSL 容器工作区挂载失败: $err';
        _appendConsole(statusMessage.value, isError: true);
        return (ok: false, message: statusMessage.value);
      }
      lifecycle.value = ContainerLifecycleState.running;
      statusMessage.value = 'Debian ${config.value.suite.label} 运行中（工作区已挂载）';
      _appendConsole('Debian WSL 容器已就绪 -> ${config.value.workingDir}');
      return (ok: true, message: statusMessage.value);
    }

    if (!_hasRootfsFiles() && testExecutorOverride == null) {
      await probeHostCapabilities();
      if (!_hasRootfsFiles()) {
        lifecycle.value = ContainerLifecycleState.uninstalled;
        statusMessage.value = '尚未安装 Debian 根文件系统，请先点击下载';
        return (ok: false, message: statusMessage.value);
      }
    }
    lifecycle.value = ContainerLifecycleState.starting;
    try {
      await _writeContainerDefaults(config.value);
      final check = await exec(
        'test -x /bin/sh && test -x /usr/bin/env && test -d /root/workspace',
        workingDir: '/',
        timeout: const Duration(seconds: 15),
        recordToConsole: false,
        runAsUserOverride: 'root',
      );
      if (!check.ok) {
        final detail = check.combinedOutput.trim();
        throw StateError(
          '${check.backendUsed} (exit ${check.exitCode})：${detail.isEmpty ? "检查工作区挂载与执行权限" : detail}',
        );
      }
    } catch (e) {
      lifecycle.value = ContainerLifecycleState.error;
      statusMessage.value = 'Debian 启动失败：$e';
      _appendConsole(statusMessage.value, isError: true);
      return (ok: false, message: statusMessage.value);
    }
    if (!isEnabled || lifecycle.value != ContainerLifecycleState.starting) {
      return (ok: false, message: '已取消启动');
    }
    lifecycle.value = ContainerLifecycleState.running;
    statusMessage.value = 'Debian ${config.value.suite.label} 运行中（工作区已挂载）';
    _appendConsole('Debian 容器已启动 -> ${config.value.workingDir}');
    return (ok: true, message: statusMessage.value);
  }

  Future<void> stopContainer() async {
    for (final s in terminalSessions.toList()) {
      await interruptSession(s.id);
    }
    if (Platform.isAndroid || Platform.isIOS) {
      try {
        await _channel.invokeMethod<bool>('stopAll');
      } catch (_) {}
    }
    await _androidStreamSub?.cancel();
    _androidStreamSub = null;
    final ready = Platform.isWindows && testExecutorOverride == null
        ? (capabilities.value?.rootfsInstalled ?? false)
        : _hasRootfsFiles();
    lifecycle.value = ready
        ? ContainerLifecycleState.stopped
        : ContainerLifecycleState.uninstalled;
    statusMessage.value = config.value.enabled ? '容器已停止' : '容器未开启（默认关闭）';
    _appendConsole('容器已停止，后台内存占用已清零');
  }

  Future<void> deleteContainerRootfs() async {
    await stopContainer();
    final cleanupPaths = <String>{
      rootfsDir,
      tmpDir,
      _defaultWslStorageDir,
      _wslStorageDir,
    };
    if (Platform.isWindows &&
        !Platform.environment.containsKey('FLUTTER_TEST')) {
      final cfg = config.value;
      final registeredBase = await getWslDistroBasePath(cfg.wslDistroName);
      if (registeredBase.isNotEmpty) cleanupPaths.add(registeredBase);
      final target = cfg.wslDistroName.trim();
      if (target.isNotEmpty && target.toLowerCase() != 'debian') {
        try {
          await Process.run(
            'wsl.exe',
            ['--unregister', target],
            environment: const {'WSL_UTF8': '1'},
            stdoutEncoding: null,
            stderrEncoding: null,
          ).timeout(const Duration(seconds: 20));
        } catch (_) {}
      }
      final vhdxDir = Directory(_wslStorageDir);
      if (vhdxDir.existsSync()) {
        for (final entity in vhdxDir.listSync()) {
          if (entity is Directory) {
            final name = p.basename(entity.path);
            try {
              await Process.run(
                'wsl.exe',
                ['--unregister', name],
                environment: const {'WSL_UTF8': '1'},
                stdoutEncoding: null,
                stderrEncoding: null,
              ).timeout(const Duration(seconds: 20));
            } catch (_) {}
          }
        }
      }
    }
    for (final path in cleanupPaths) {
      final d = Directory(path);
      if (d.existsSync()) {
        try {
          d.deleteSync(recursive: true);
        } catch (_) {}
      }
    }
    rootfsSizeBytes.value = 0;
    await _saveConfig(
      config.value.copyWith(
        antigravityInstalled: false,
        antigravityVersion: '',
        installedAtMs: 0,
      ),
    );
    lifecycle.value = ContainerLifecycleState.uninstalled;
    statusMessage.value = '已清理 Debian 根文件系统';
    _appendConsole('已删除容器 RootFS，释放全部存储空间');
  }

  Map<String, String> buildContainerEnv([Map<String, String>? extra]) {
    final cfg = config.value;
    final env = <String, String>{
      'HOME': '/root',
      'TERM': 'xterm-256color',
      'LANG': 'C.UTF-8',
      'DEBIAN_FRONTEND': 'noninteractive',
      'PATH': '/usr/local/sbin:/usr/local/bin:/root/.local/bin:/root/.antigravity/bin:/usr/sbin:/usr/bin:/sbin:/bin',
      'PROOT_TMP_DIR': tmpDir,
      if (cfg.autoInjectProxy)
        ...AgentProxyService.instance.envVarsForSubprocess(
          forLinuxContainer: true,
        ),
      ...?extra,
    };
    return env;
  }

  static String _normalizePosixPath(String current, String target) {
    var rawTarget = target.trim();
    if (rawTarget.isEmpty || rawTarget == '~') return '/root';
    if (rawTarget.startsWith('~/')) {
      rawTarget = '/root/${rawTarget.substring(2)}';
    }
    final combined = rawTarget.startsWith('/')
        ? rawTarget
        : p.posix.join(current, rawTarget);
    final normalized = p.posix.normalize(combined);
    return normalized.startsWith('/') ? normalized : '/$normalized';
  }

  static void _applyBuiltinSessionStateLocally(
    String command,
    String currentCwd,
    Map<String, String> env,
    void Function(String nextCwd, Map<String, String> nextEnv) onUpdate,
  ) {
    var nextCwd = currentCwd;
    final nextEnv = Map<String, String>.from(env);
    final segments = command.split(RegExp(r'\s*(?:&&|;)\s*'));
    for (final seg in segments) {
      final s = seg.trim();
      if (s == 'cd' || s == 'cd ~') {
        nextCwd = '/root';
      } else if (s.startsWith('cd ')) {
        final arg = s
            .substring(3)
            .trim()
            .replaceAll('"', '')
            .replaceAll("'", '');
        if (arg.isNotEmpty) {
          nextCwd = _normalizePosixPath(nextCwd, arg);
        }
      } else if (s.startsWith('export ')) {
        final body = s.substring(7).trim();
        final eq = body.indexOf('=');
        if (eq > 0) {
          final k = body.substring(0, eq).trim();
          var v = body.substring(eq + 1).trim();
          if ((v.startsWith('"') && v.endsWith('"')) ||
              (v.startsWith("'") && v.endsWith("'"))) {
            if (v.length >= 2) v = v.substring(1, v.length - 1);
          }
          if (k.isNotEmpty) nextEnv[k] = v;
        }
      } else if (s.startsWith('unset ')) {
        final k = s.substring(6).trim();
        if (k.isNotEmpty) nextEnv.remove(k);
      }
    }
    onUpdate(nextCwd, nextEnv);
  }

  String _wrapShellCommandWithSentinel(
    String command,
    String workingDir,
    Map<String, String> sessionEnv,
  ) {
    final script = StringBuffer()
      ..writeln('mkdir -p /root/workspace 2>/dev/null || true');
    for (final e in sessionEnv.entries) {
      final safeKey = e.key.replaceAll(RegExp(r'[^A-Za-z0-9_]'), '');
      if (safeKey.isEmpty) continue;
      final safeVal = e.value.replaceAll("'", "'\\''");
      script.writeln("export $safeKey='$safeVal'");
    }
    final safeCwd = workingDir.replaceAll("'", "'\\''");
    script
      ..writeln(
        "cd '$safeCwd' 2>/dev/null || cd /root/workspace 2>/dev/null || cd /",
      )
      ..writeln(command)
      ..writeln('__pili_ec=\$?')
      ..writeln(
        r'__pili_pwd=$(pwd 2>/dev/null | base64 2>/dev/null | tr -d "\n\r")',
      )
      ..writeln(
        r'printf "\n__PILI_STATE__:%d:%s\n" "$__pili_ec" "$__pili_pwd"',
      )
      ..writeln(r'exit "$__pili_ec"');
    final b64 = base64Encode(utf8.encode(script.toString()));
    return "printf %s '$b64' | base64 -d | /bin/sh";
  }

  /// 将多行脚本转为纯 Base64 单行封装，彻底规避 wsl.exe / sh -c 嵌套引号与换行转义破坏
  static String _wrapMultilineScript(
    String script, {
    String workingDir = '/root/workspace',
  }) {
    final safeCwd = workingDir.replaceAll("'", "'\\''");
    final fullScript =
        "mkdir -p '$safeCwd' 2>/dev/null || true\ncd '$safeCwd' 2>/dev/null || cd /root 2>/dev/null || cd /\n$script\n";
    final b64 = base64Encode(utf8.encode(fullScript));
    return "if command -v bash >/dev/null 2>&1; then printf %s '$b64' | base64 -d | bash; else printf %s '$b64' | base64 -d | /bin/sh; fi";
  }

  String _stripSentinelAndCaptureState(
    String rawText,
    void Function(int exitCode, String pwd) onState,
  ) {
    return rawText.replaceAllMapped(_stateMarkerRegex, (m) {
      final ec = int.tryParse(m.group(1) ?? '') ?? 0;
      final pwdB64 = m.group(2) ?? '';
      var decodedPwd = '';
      if (pwdB64.isNotEmpty) {
        try {
          decodedPwd = utf8.decode(base64Decode(pwdB64)).trim();
        } catch (_) {}
      }
      onState(ec, decodedPwd);
      return '';
    });
  }

  void _ensureAndroidStreamSubscription() {
    if (_androidStreamSub != null) return;
    _androidStreamSub = _streamChannel.receiveBroadcastStream().listen(
      (dynamic event) {
        if (event is! Map) return;
        final type = event['type']?.toString() ?? '';
        final sid = event['sessionId']?.toString() ?? '';
        if (sid.isEmpty || !_pendingStreamCompleters.containsKey(sid)) return;

        if (type == 'stdout' || type == 'stderr') {
          final isErr = type == 'stderr';
          final chunk = event['data']?.toString() ?? '';
          if (chunk.isEmpty) return;
          final carryMap = isErr ? _streamStderrCarry : _streamStdoutCarry;
          final accumMap = isErr ? _streamStderrAccum : _streamStdoutAccum;
          final combined =
              (carryMap[sid] ?? '') + chunk.replaceAll('\r\n', '\n');
          final parts = combined.split('\n');
          carryMap[sid] = parts.removeLast();
          for (final rawLine in parts) {
            final cleanLine = _stripSentinelAndCaptureState(rawLine, (ec, pwd) {
              if (pwd.isNotEmpty) _streamWorkingDirUpdates[sid] = pwd;
            });
            if (cleanLine.isEmpty && rawLine.contains('__PILI_STATE__:')) {
              continue;
            }
            if (cleanLine.trim().isNotEmpty) {
              (accumMap[sid] ??= StringBuffer()).writeln(cleanLine);
              _appendConsole(cleanLine, isError: isErr, sessionId: sid);
            }
          }
          return;
        }

        if (type == 'exit') {
          final rawExit = (event['exitCode'] as num?)?.toInt() ?? 0;
          final backendUsed =
              event['backendUsed']?.toString() ?? 'mobile_channel';
          for (final isErr in [false, true]) {
            final carry = (isErr ? _streamStderrCarry : _streamStdoutCarry)
                .remove(sid);
            if (carry != null && carry.isNotEmpty) {
              final cleanCarry = _stripSentinelAndCaptureState(carry, (
                ec,
                pwd,
              ) {
                if (pwd.isNotEmpty) _streamWorkingDirUpdates[sid] = pwd;
              });
              if (cleanCarry.trim().isNotEmpty) {
                final buf = isErr ? _streamStderrAccum : _streamStdoutAccum;
                (buf[sid] ??= StringBuffer()).writeln(cleanCarry);
                _appendConsole(cleanCarry, isError: isErr, sessionId: sid);
              }
            }
          }
          final newPwd = _streamWorkingDirUpdates.remove(sid);
          if (newPwd != null && newPwd.isNotEmpty) {
            _updateSession(sid, (cur) => cur.copyWith(workingDir: newPwd));
          }
          final stdoutStr = (_streamStdoutAccum.remove(sid)?.toString() ?? '')
              .trimRight();
          final stderrStr = (_streamStderrAccum.remove(sid)?.toString() ?? '')
              .trimRight();
          _streamBackendUsed.remove(sid);
          final completer = _pendingStreamCompleters.remove(sid);
          if (completer != null && !completer.isCompleted) {
            completer.complete(
              ContainerExecResult(
                exitCode: rawExit,
                stdout: stdoutStr,
                stderr: stderrStr,
                durationMs: 0,
                backendUsed: backendUsed,
              ),
            );
          }
        }
      },
      onError: (_) {},
    );
  }

  /// 在指定会话中执行命令并保持 workingDir / 会话环境 / 流式输出 / 中断控制
  Future<ContainerExecResult> runTerminalCommand(
    String command, {
    String? sessionId,
    Map<String, String>? extraEnv,
    Duration timeout = const Duration(minutes: 5),
    bool recordToConsole = true,
  }) async {
    _ensureDefaultTerminalSession();
    final sid = sessionId ?? activeTerminalSession.id;
    final trimmed = command.trim();
    if (trimmed.isEmpty) {
      return const ContainerExecResult(
        exitCode: 0,
        stdout: '',
        stderr: '',
        durationMs: 0,
      );
    }

    if (trimmed == 'clear') {
      clearTerminalSession(sid);
      return const ContainerExecResult(
        exitCode: 0,
        stdout: '',
        stderr: '',
        durationMs: 0,
      );
    }

    final sessionIdx = terminalSessions.indexWhere((s) => s.id == sid);
    final session = sessionIdx >= 0
        ? terminalSessions[sessionIdx]
        : activeTerminalSession;
    final nextHistory = [...session.commandHistory];
    if (nextHistory.isEmpty || nextHistory.last != trimmed) {
      nextHistory.add(trimmed);
      if (nextHistory.length > 100) {
        nextHistory.removeRange(0, nextHistory.length - 100);
      }
    }
    _updateSession(
      sid,
      (cur) => cur.copyWith(
        commandHistory: nextHistory,
        status: TerminalSessionStatus.running,
        activeCommand: trimmed,
        clearExitCode: true,
      ),
    );
    if (recordToConsole) {
      final promptSigil = session.currentUser == 'root' ? '#' : r'$';
      _appendConsole(
        '[${session.currentUser}@debian ${session.workingDir}]$promptSigil $trimmed',
        isCommand: true,
        sessionId: sid,
      );
    }

    final userSwitchResult = await _tryHandleUserSwitchCommand(
      sid: sid,
      session: session,
      trimmed: trimmed,
      timeout: timeout,
      recordToConsole: recordToConsole,
    );
    if (userSwitchResult != null) {
      _updateSession(
        sid,
        (cur) => cur.copyWith(
          status: TerminalSessionStatus.idle,
          activeCommand: '',
          lastExitCode: userSwitchResult.exitCode,
        ),
      );
      return userSwitchResult;
    }

    final result = await exec(
      trimmed,
      extraEnv: {...session.sessionEnv, ...?extraEnv},
      timeout: timeout,
      workingDir: session.workingDir,
      recordToConsole: false,
      sessionId: sid,
      streamOutputToSession: recordToConsole,
      trackSessionState: true,
    );

    if (recordToConsole &&
        !_interruptedSessionIds.remove(sid) &&
        testExecutorOverride != null &&
        result.combinedOutput.isNotEmpty) {
      _appendConsole(
        result.combinedOutput,
        isError: !result.ok,
        sessionId: sid,
      );
    }

    _updateSession(
      sid,
      (cur) => cur.copyWith(
        status: TerminalSessionStatus.idle,
        activeCommand: '',
        lastExitCode: result.exitCode,
      ),
    );
    return result;
  }

  Future<ContainerExecResult?> _tryHandleUserSwitchCommand({
    required String sid,
    required TerminalSessionState session,
    required String trimmed,
    required Duration timeout,
    required bool recordToConsole,
  }) async {
    if (trimmed == 'exit' || trimmed == 'logout') {
      if (session.userStack.isEmpty) {
        const msg = '当前已在顶层 root 会话（如需关闭当前终端标签，请点击标签栏右上角 ×）';
        if (recordToConsole)
          _appendConsole(msg, isSystem: true, sessionId: sid);
        return const ContainerExecResult(
          exitCode: 0,
          stdout: msg,
          stderr: '',
          durationMs: 1,
          backendUsed: 'session_shell',
        );
      }
      final prevStack = List<String>.from(session.userStack);
      final targetUser = prevStack.removeLast();
      final home = targetUser == 'root' ? '/root' : '/home/$targetUser';
      final nextEnv = Map<String, String>.from(session.sessionEnv)
        ..['USER'] = targetUser
        ..['LOGNAME'] = targetUser
        ..['HOME'] = home;
      _updateSession(
        sid,
        (cur) => cur.copyWith(
          currentUser: targetUser,
          userStack: prevStack,
          sessionEnv: nextEnv,
        ),
      );
      final msg = '已退出并切回上一级用户: $targetUser';
      if (recordToConsole) _appendConsole(msg, isSystem: true, sessionId: sid);
      return ContainerExecResult(
        exitCode: 0,
        stdout: msg,
        stderr: '',
        durationMs: 1,
        backendUsed: 'session_shell',
      );
    }

    String? targetUser;
    bool loginShell = false;
    final suMatch = RegExp(
      r'^su(?:\s+(-|-l|--login))?(?:\s+([A-Za-z0-9._-]+))?$',
    ).firstMatch(trimmed);
    final sudoMatch = RegExp(
      r'^sudo\s+(-i|-s|--login|--shell)(?:\s+-u\s+([A-Za-z0-9._-]+))?$',
    ).firstMatch(trimmed);
    if (suMatch != null) {
      loginShell = suMatch.group(1) != null;
      targetUser = suMatch.group(2)?.trim();
      targetUser ??= 'root';
    } else if (sudoMatch != null) {
      loginShell =
          sudoMatch.group(1) == '-i' || sudoMatch.group(1) == '--login';
      targetUser = sudoMatch.group(2)?.trim() ?? 'root';
    } else {
      return null;
    }

    final safeUser = targetUser.replaceAll("'", '');
    final check = await exec(
      "id -un '$safeUser' && getent passwd '$safeUser' | cut -d: -f6",
      timeout: timeout,
      workingDir: session.workingDir,
      recordToConsole: false,
      sessionId: sid,
      streamOutputToSession: false,
      trackSessionState: false,
      runAsUserOverride: 'root',
    );
    if (!check.ok) {
      final err = check.stderr.trim().isNotEmpty
          ? check.stderr.trim()
          : 'su: 用户 $targetUser 不存在或容器未就绪';
      if (recordToConsole) _appendConsole(err, isError: true, sessionId: sid);
      return ContainerExecResult(
        exitCode: check.exitCode == 0 ? 1 : check.exitCode,
        stdout: '',
        stderr: err,
        durationMs: check.durationMs,
        backendUsed: check.backendUsed,
      );
    }

    final lines = check.stdout
        .split('\n')
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();
    final resolvedHome = (lines.length >= 2 && lines[1].startsWith('/'))
        ? lines[1]
        : (targetUser == 'root' ? '/root' : '/home/$targetUser');
    final nextStack = [...session.userStack, session.currentUser];
    final nextEnv = Map<String, String>.from(session.sessionEnv)
      ..['USER'] = targetUser
      ..['LOGNAME'] = targetUser
      ..['HOME'] = resolvedHome;
    _updateSession(
      sid,
      (cur) => cur.copyWith(
        currentUser: targetUser,
        userStack: nextStack,
        workingDir: loginShell ? resolvedHome : cur.workingDir,
        sessionEnv: nextEnv,
      ),
    );
    final info =
        '[su] 已切换会话身份为 $targetUser (${loginShell ? '登录环境 ' : ''}$resolvedHome)';
    if (recordToConsole) _appendConsole(info, isSystem: true, sessionId: sid);
    return ContainerExecResult(
      exitCode: 0,
      stdout: info,
      stderr: '',
      durationMs: check.durationMs,
      backendUsed: check.backendUsed,
    );
  }

  /// 在虚拟 Debian 容器内执行一条 Shell 命令并返回退出码与输出
  Future<ContainerExecResult> exec(
    String command, {
    Map<String, String>? extraEnv,
    Duration timeout = const Duration(seconds: 60),
    String? workingDir,
    bool recordToConsole = true,
    String? sessionId,
    bool streamOutputToSession = false,
    bool trackSessionState = false,
    String? runAsUserOverride,
  }) async {
    final trimmed = command.trim();
    if (trimmed.isEmpty) {
      return const ContainerExecResult(
        exitCode: 0,
        stdout: '',
        stderr: '',
        durationMs: 0,
      );
    }
    final targetSid = sessionId ?? activeTerminalSession.id;
    if (recordToConsole && !streamOutputToSession) {
      _appendConsole('\$ $trimmed', isCommand: true, sessionId: targetSid);
    }

    final cfg = config.value;
    if (!cfg.enabled) {
      const msg = '虚拟 Linux 容器当前默认关闭，请先开启并启动容器后再执行命令';
      _appendConsole(msg, isError: true, sessionId: targetSid);
      return const ContainerExecResult(
        exitCode: 1,
        stdout: '',
        stderr: msg,
        durationMs: 0,
      );
    }

    final curSessionIdx = terminalSessions.indexWhere((s) => s.id == targetSid);
    final curSession = curSessionIdx >= 0
        ? terminalSessions[curSessionIdx]
        : null;
    final targetUser = (runAsUserOverride ?? curSession?.currentUser ?? 'root')
        .trim();
    final env = buildContainerEnv({
      if (curSession != null) ...curSession.sessionEnv,
      ...?extraEnv,
    });
    final effectiveCwd = workingDir ?? curSession?.workingDir ?? cfg.workingDir;

    String applyUserContext(String rawShellCmd) {
      if (targetUser.isEmpty || targetUser == 'root') return rawShellCmd;
      final safeU = targetUser.replaceAll("'", "'\\''");
      final escaped = rawShellCmd.replaceAll("'", "'\\''");
      return "su -s /bin/sh '$safeU' -c '$escaped'";
    }

    if (testExecutorOverride != null) {
      final res = await testExecutorOverride!(
        trimmed,
        env: env,
        timeout: timeout,
        workingDir: effectiveCwd,
      );
      if (trackSessionState && curSession != null && res.ok) {
        _applyBuiltinSessionStateLocally(
          trimmed,
          curSession.workingDir,
          curSession.sessionEnv,
          (nextCwd, nextEnv) => _updateSession(
            targetSid,
            (s) => s.copyWith(workingDir: nextCwd, sessionEnv: nextEnv),
          ),
        );
      }
      if (!streamOutputToSession &&
          res.combinedOutput.isNotEmpty &&
          (recordToConsole || !res.ok)) {
        _appendConsole(
          res.combinedOutput,
          isError: !res.ok,
          sessionId: targetSid,
        );
      }
      return res;
    }

    final sw = Stopwatch()..start();
    try {
      if (Platform.isAndroid) {
        if (streamOutputToSession || trackSessionState) {
          if (_pendingStreamCompleters.containsKey(targetSid)) {
            throw StateError('当前终端正在运行命令，请等待完成或新建终端');
          }
          _ensureAndroidStreamSubscription();
          final sentinelCmd = applyUserContext(
            _wrapShellCommandWithSentinel(
              trimmed,
              effectiveCwd,
              curSession?.sessionEnv ?? const {},
            ),
          );
          final completer = Completer<ContainerExecResult>();
          _pendingStreamCompleters[targetSid] = completer;
          _streamStdoutCarry[targetSid] = '';
          _streamStderrCarry[targetSid] = '';
          _streamStdoutAccum[targetSid] = StringBuffer();
          _streamStderrAccum[targetSid] = StringBuffer();

          try {
            final launchRaw = await _channel.invokeMapMethod<String, dynamic>(
              'startContainerStream',
              {
                'sessionId': targetSid,
                'command': sentinelCmd,
                'rootfsDir': rootfsDir,
                'binDir': binDir,
                'tmpDir': tmpDir,
                'workspaceDir': workspaceBindDir,
                'workingDir': effectiveCwd,
                'backend': cfg.androidBackend.id,
                'env': env,
                'timeoutMs': timeout.inMilliseconds,
              },
            );
            final started = launchRaw?['started'] == true;
            if (!started && !completer.isCompleted) {
              return ContainerExecResult(
                exitCode: (launchRaw?['exitCode'] as num?)?.toInt() ?? 1,
                stdout: '',
                stderr: launchRaw?['stderr']?.toString() ?? '容器进程启动失败',
                durationMs: sw.elapsedMilliseconds,
                backendUsed: launchRaw?['backendUsed']?.toString() ?? 'android',
              );
            }
            final rawRes = await completer.future.timeout(
              timeout + const Duration(seconds: 2),
              onTimeout: () {
                unawaited(interruptSession(targetSid));
                return ContainerExecResult(
                  exitCode: 124,
                  stdout:
                      _streamStdoutAccum.remove(targetSid)?.toString() ?? '',
                  stderr: '命令执行超时 (${timeout.inSeconds}s)',
                  durationMs: timeout.inMilliseconds,
                  backendUsed:
                      launchRaw?['backendUsed']?.toString() ?? 'mobile_channel',
                );
              },
            );
            if (started && curSession != null && rawRes.ok) {
              _applyBuiltinSessionStateLocally(
                trimmed,
                terminalSessions
                    .firstWhere(
                      (s) => s.id == targetSid,
                      orElse: () => curSession,
                    )
                    .workingDir,
                curSession.sessionEnv,
                (_, nextEnv) => _updateSession(
                  targetSid,
                  (s) => s.copyWith(sessionEnv: nextEnv),
                ),
              );
            }
            sw.stop();
            return ContainerExecResult(
              exitCode: rawRes.exitCode,
              stdout: rawRes.stdout,
              stderr: rawRes.stderr,
              durationMs: sw.elapsedMilliseconds,
              backendUsed: rawRes.backendUsed,
            );
          } finally {
            if (identical(_pendingStreamCompleters[targetSid], completer)) {
              _pendingStreamCompleters.remove(targetSid);
              _streamStdoutCarry.remove(targetSid);
              _streamStderrCarry.remove(targetSid);
              _streamStdoutAccum.remove(targetSid);
              _streamStderrAccum.remove(targetSid);
              _streamWorkingDirUpdates.remove(targetSid);
              _streamBackendUsed.remove(targetSid);
            }
          }
        }

        final raw = await _channel.invokeMapMethod<String, dynamic>(
          'execInContainer',
          {
            'command': applyUserContext(trimmed),
            'rootfsDir': rootfsDir,
            'binDir': binDir,
            'tmpDir': tmpDir,
            'workspaceDir': workspaceBindDir,
            'workingDir': effectiveCwd,
            'backend': cfg.androidBackend.id,
            'env': env,
            'timeoutMs': timeout.inMilliseconds,
          },
        );
        sw.stop();
        final exitCode = (raw?['exitCode'] as num?)?.toInt() ?? 1;
        final stdout = raw?['stdout']?.toString() ?? '';
        final stderr = raw?['stderr']?.toString() ?? '';
        final backendUsed = raw?['backendUsed']?.toString() ?? 'mobile_channel';
        final result = ContainerExecResult(
          exitCode: exitCode,
          stdout: stdout,
          stderr: stderr,
          durationMs: sw.elapsedMilliseconds,
          backendUsed: backendUsed,
        );
        if (result.combinedOutput.isNotEmpty &&
            (recordToConsole || !result.ok)) {
          _appendConsole(
            result.combinedOutput,
            isError: !result.ok,
            sessionId: targetSid,
          );
        }
        return result;
      }

      if (Platform.isWindows) {
        final distros = await _probeWslDistros();
        final activeDistro = _resolveEffectiveWslDistro(cfg, distros);
        if (activeDistro == null) {
          sw.stop();
          const msg = '未检测到已导入的 WSL Debian 发行版，请点击「下载并导入 WSL Debian」完成注册后重试。';
          _appendConsole(msg, isError: true, sessionId: targetSid);
          return ContainerExecResult(
            exitCode: 127,
            stdout: '',
            stderr: msg,
            durationMs: sw.elapsedMilliseconds,
            backendUsed: 'windows_wsl',
          );
        }
        final wslEnv = <String, String>{
          ...env,
          'WSL_UTF8': '1',
          'WSLENV': 'HOME/u:TERM/u:LANG/u:DEBIAN_FRONTEND/u:HTTP_PROXY/u:HTTPS_PROXY/u:ALL_PROXY/u:NO_PROXY/u',
        };
        final safeCwd = effectiveCwd.replaceAll("'", "'\\''");
        final wrappedCmd = trackSessionState
            ? _wrapShellCommandWithSentinel(
                trimmed,
                effectiveCwd,
                curSession?.sessionEnv ?? const {},
              )
            : (trimmed.contains('\n')
                  ? _wrapMultilineScript(trimmed, workingDir: effectiveCwd)
                  : "mkdir -p '$safeCwd' && cd '$safeCwd' && $trimmed");
        final wslArgs = <String>[
          '-d',
          activeDistro,
          if (targetUser.isNotEmpty) ...['-u', targetUser],
          '--',
          'sh',
          '-lc',
          wrappedCmd,
        ];
        final res = await _runStreamingProcess(
          executable: 'wsl.exe',
          arguments: wslArgs,
          environment: wslEnv,
          timeout: timeout,
          sessionId: targetSid,
          backendUsed: 'windows_wsl',
          streamToConsole: streamOutputToSession || recordToConsole,
          trackState: trackSessionState,
          rawBytesMode: true,
          filterSuccessWslNoise: true,
        );
        if (trackSessionState && curSession != null && res.ok) {
          _applyBuiltinSessionStateLocally(
            trimmed,
            terminalSessions
                .firstWhere((s) => s.id == targetSid, orElse: () => curSession)
                .workingDir,
            curSession.sessionEnv,
            (_, nextEnv) => _updateSession(
              targetSid,
              (s) => s.copyWith(sessionEnv: nextEnv),
            ),
          );
        }
        return res;
      }

      if (Platform.isLinux && _hasRootfsFiles()) {
        if (!File('/usr/bin/proot').existsSync())
          throw StateError('请先安装 PRoot');
        final wrappedCmd = applyUserContext(
          trackSessionState
              ? _wrapShellCommandWithSentinel(
                  trimmed,
                  effectiveCwd,
                  curSession?.sessionEnv ?? const {},
                )
              : (trimmed.contains('\n')
                    ? _wrapMultilineScript(trimmed, workingDir: effectiveCwd)
                    : trimmed),
        );
        const executable = '/usr/bin/proot';
        final args = [
          '-S',
          rootfsDir,
          '-b',
          '$workspaceBindDir:/root/workspace',
          '-w',
          effectiveCwd,
          '/bin/sh',
          '-lc',
          wrappedCmd,
        ];
        final res = await _runStreamingProcess(
          executable: executable,
          arguments: args,
          environment: env,
          timeout: timeout,
          sessionId: targetSid,
          backendUsed: 'linux_proot',
          streamToConsole: streamOutputToSession || recordToConsole,
          trackState: trackSessionState,
        );
        if (trackSessionState && curSession != null && res.ok) {
          _applyBuiltinSessionStateLocally(
            trimmed,
            terminalSessions
                .firstWhere((s) => s.id == targetSid, orElse: () => curSession)
                .workingDir,
            curSession.sessionEnv,
            (_, nextEnv) => _updateSession(
              targetSid,
              (s) => s.copyWith(sessionEnv: nextEnv),
            ),
          );
        }
        return res;
      }
      throw UnsupportedError('未检测到可用的 Debian 运行时，未在宿主系统执行命令');
    } catch (e) {
      sw.stop();
      final msg = '容器命令执行失败: $e';
      _appendConsole(msg, isError: true, sessionId: targetSid);
      return ContainerExecResult(
        exitCode: 127,
        stdout: '',
        stderr: msg,
        durationMs: sw.elapsedMilliseconds,
      );
    }
  }

  Future<ContainerExecResult> _runStreamingProcess({
    required String executable,
    required List<String> arguments,
    required Map<String, String> environment,
    required Duration timeout,
    required String sessionId,
    required String backendUsed,
    required bool streamToConsole,
    required bool trackState,
    bool rawBytesMode = false,
    bool filterSuccessWslNoise = false,
  }) async {
    final sw = Stopwatch()..start();
    final proc = await Process.start(
      executable,
      arguments,
      environment: environment,
    );
    _activeSessionProcesses[sessionId] = proc;

    final outBytes = <int>[];
    final errBytes = <int>[];
    final outTextBuf = StringBuffer();
    final errTextBuf = StringBuffer();
    var outCarry = '';
    var errCarry = '';
    int? sentinelExitCode;
    String? sentinelPwd;

    void handleChunk(String text, {required bool isErr}) {
      final prevCarry = isErr ? errCarry : outCarry;
      final normalized =
          prevCarry + text.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
      final lines = normalized.split('\n');
      final nextCarry = lines.removeLast();
      if (isErr) {
        errCarry = nextCarry;
      } else {
        outCarry = nextCarry;
      }
      for (final rawLine in lines) {
        final clean = trackState
            ? _stripSentinelAndCaptureState(rawLine, (ec, pwd) {
                sentinelExitCode = ec;
                if (pwd.isNotEmpty) sentinelPwd = pwd;
              })
            : rawLine;
        if (clean.isEmpty && rawLine.contains('__PILI_STATE__:')) continue;
        if (filterSuccessWslNoise &&
            isErr &&
            (clean.trimLeft().startsWith('wsl:') ||
                clean.contains('localhost 代理配置') ||
                clean.contains('localhost proxy'))) {
          continue;
        }
        (isErr ? errTextBuf : outTextBuf).writeln(clean);
        if (streamToConsole && clean.trim().isNotEmpty) {
          _appendConsole(clean, isError: isErr, sessionId: sessionId);
        }
      }
    }

    final subOut = proc.stdout.listen((chunk) {
      if (rawBytesMode) outBytes.addAll(chunk);
      final text = _decodeWslBytes(chunk);
      handleChunk(text, isErr: false);
    });
    final subErr = proc.stderr.listen((chunk) {
      if (rawBytesMode) errBytes.addAll(chunk);
      final text = _decodeWslBytes(chunk);
      handleChunk(text, isErr: true);
    });

    var timedOut = false;
    late final int procExitCode;
    try {
      procExitCode = await proc.exitCode.timeout(timeout);
    } on TimeoutException {
      timedOut = true;
      proc.kill();
      procExitCode = 124;
    } finally {
      _activeSessionProcesses.remove(sessionId);
      await subOut.cancel();
      await subErr.cancel();
    }

    for (final isErr in [false, true]) {
      final rem = isErr ? errCarry : outCarry;
      if (rem.isNotEmpty) {
        final clean = trackState
            ? _stripSentinelAndCaptureState(rem, (ec, pwd) {
                sentinelExitCode = ec;
                if (pwd.isNotEmpty) sentinelPwd = pwd;
              })
            : rem;
        if (clean.trim().isNotEmpty &&
            !(filterSuccessWslNoise &&
                isErr &&
                (clean.trimLeft().startsWith('wsl:') ||
                    clean.contains('localhost 代理配置') ||
                    clean.contains('localhost proxy')))) {
          (isErr ? errTextBuf : outTextBuf).writeln(clean);
          if (streamToConsole) {
            _appendConsole(clean, isError: isErr, sessionId: sessionId);
          }
        }
      }
    }

    sw.stop();
    if (sentinelPwd != null && sentinelPwd!.isNotEmpty) {
      _updateSession(sessionId, (s) => s.copyWith(workingDir: sentinelPwd!));
    }

    var finalStdout = outTextBuf.toString().trimRight();
    var finalStderr = errTextBuf.toString().trimRight();
    final effectiveExit = timedOut ? 124 : (sentinelExitCode ?? procExitCode);
    if (rawBytesMode &&
        outBytes.isNotEmpty &&
        finalStdout.isEmpty &&
        !trackState) {
      finalStdout = _decodeWslBytes(outBytes).trimRight();
    }
    if (rawBytesMode &&
        errBytes.isNotEmpty &&
        effectiveExit != 0 &&
        finalStderr.isEmpty) {
      finalStderr = _decodeWslBytes(errBytes).trimRight();
    }
    if (timedOut) {
      finalStderr = finalStderr.isEmpty
          ? '命令执行超时 (${timeout.inSeconds}s)'
          : '$finalStderr\n命令执行超时 (${timeout.inSeconds}s)';
      if (streamToConsole) {
        _appendConsole(finalStderr, isError: true, sessionId: sessionId);
      }
    }
    return ContainerExecResult(
      exitCode: effectiveExit,
      stdout: finalStdout,
      stderr: finalStderr,
      durationMs: sw.elapsedMilliseconds,
      backendUsed: backendUsed,
    );
  }

  /// 在 Debian 容器内一键安装与配置官方原生 Antigravity CLI (`agy`)（用于移动/全平台联动 AGY ACP）
  Future<({bool ok, String version, String message})>
  installAntigravityInContainer({
    String? customApiKey,
    String? customBaseUrl,
  }) async {
    if (!config.value.enabled) {
      await setEnabled(true);
    }
    if (!isRunning) {
      final boot = await startContainer();
      if (!boot.ok) {
        return (ok: false, version: '', message: boot.message);
      }
    }

    final cfg = config.value;
    final registry = cfg.npmRegistry.trim().isNotEmpty
        ? cfg.npmRegistry.trim()
        : 'https://registry.npmmirror.com';

    // 先写入 ~/.config/agy/config.json（支持内置代理与可选 API 密钥）
    final agyConfDir = Directory(
      p.join(rootfsDir, 'root', '.config', 'agy'),
    );

    final agyConf = <String, dynamic>{
      'acpMode': 'stdio',
      'mirrorNpmRegistry': registry,
      if (customBaseUrl != null && customBaseUrl.trim().isNotEmpty)
        'apiBaseUrl': customBaseUrl.trim(),
      if (customApiKey != null && customApiKey.trim().isNotEmpty)
        'apiKey': customApiKey.trim(),
    };
    final confJson = const JsonEncoder.withIndent('  ').convert(agyConf);
    if (testExecutorOverride != null) {
      await agyConfDir.create(recursive: true);
      await File(p.join(agyConfDir.path, 'config.json'))
          .writeAsString(confJson);
    } else if (agyConf.containsKey('apiKey') ||
        agyConf.containsKey('apiBaseUrl')) {
      final confB64 = base64Encode(utf8.encode(confJson));
      final saved = await exec(
        'umask 077; mkdir -p /root/.config/agy && echo "$confB64" | base64 -d > /root/.config/agy/config.json',
        workingDir: '/root',
        runAsUserOverride: 'root',
        timeout: const Duration(seconds: 15),
        recordToConsole: false,
      );
      if (!saved.ok) return (ok: false, version: '', message: '容器内 AGY 配置写入失败');
    }

    // 通过官方原生 Linux 二进制安装脚本 + Manifest JSON 直链双重回退安装，避免过时的 npm 404 与多行引号转义报错
    const script = r'''
set -e
export DEBIAN_FRONTEND=noninteractive
export HOME=/root
mkdir -p /root/.local/bin /usr/local/bin /root/.config/agy
export PATH="/usr/local/bin:/root/.local/bin:/root/.antigravity/bin:$PATH"
for rc in /etc/profile /root/.profile /root/.bashrc; do
  [ -f "$rc" ] || touch "$rc"
  if ! grep -qF '/root/.local/bin' "$rc" 2>/dev/null; then
    printf '\nexport PATH="/usr/local/bin:/root/.local/bin:/root/.antigravity/bin:$PATH"\n' >> "$rc"
  fi
done
if ! command -v curl >/dev/null 2>&1 || ! command -v tar >/dev/null 2>&1 || ! command -v python3 >/dev/null 2>&1; then
  apt-get update -qq
  apt-get install -y --no-install-recommends ca-certificates curl tar gzip python3
fi
for candidate in /root/.local/bin/agy /root/.antigravity/bin/agy /usr/local/bin/agy /usr/bin/agy; do
  if [ -x "$candidate" ] && [ "$candidate" != "/usr/local/bin/agy" ] && [ ! -x /usr/local/bin/agy ]; then
    ln -sf "$candidate" /usr/local/bin/agy
  fi
done
if ! command -v agy >/dev/null 2>&1; then
  (curl -fsSL --connect-timeout 15 --max-time 90 https://antigravity.google/cli/install.sh | bash) || true
fi
for candidate in /root/.local/bin/agy /root/.antigravity/bin/agy /usr/bin/agy; do
  if [ -x "$candidate" ]; then
    ln -sf "$candidate" /usr/local/bin/agy
    break
  fi
done
if ! command -v agy >/dev/null 2>&1 && [ ! -x /usr/local/bin/agy ]; then
  ARCH_RAW="$(uname -m)"
  case "$ARCH_RAW" in
    x86_64|amd64) ARCH_SLUG="amd64" ;;
    aarch64|arm64) ARCH_SLUG="arm64" ;;
    *) echo "Unsupported CPU arch for Antigravity CLI: $ARCH_RAW" >&2; exit 1 ;;
  esac
  MANIFEST_URL="https://antigravity-cli-auto-updater-974169037036.us-central1.run.app/manifests/linux_${ARCH_SLUG}.json"
  MANIFEST_JSON="$(curl -fsSL --connect-timeout 15 --max-time 60 "$MANIFEST_URL")"
  TARBALL_URL="$(printf '%s' "$MANIFEST_JSON" | python3 -c 'import json,sys;print(json.load(sys.stdin).get("tarballUrl",""))' 2>/dev/null || true)"
  if [ -z "$TARBALL_URL" ]; then
    TARBALL_URL="$(printf '%s' "$MANIFEST_JSON" | sed -n 's/.*"tarballUrl"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' | head -n 1)"
  fi
  if [ -z "$TARBALL_URL" ]; then
    echo "Failed to resolve tarballUrl from $MANIFEST_URL" >&2
    exit 1
  fi
  rm -rf /tmp/agy_dl && mkdir -p /tmp/agy_dl
  curl -fsSL --connect-timeout 20 --max-time 180 "$TARBALL_URL" | tar -xz -C /tmp/agy_dl
  AGY_BIN="$(find /tmp/agy_dl -type f -name agy | head -n 1)"
  if [ -z "$AGY_BIN" ]; then
    echo "Antigravity CLI binary (agy) missing from tarball" >&2
    exit 1
  fi
  cp "$AGY_BIN" /usr/local/bin/agy
  chmod +x /usr/local/bin/agy
  rm -rf /tmp/agy_dl
fi
chmod +x /usr/local/bin/agy /root/.local/bin/agy 2>/dev/null || true
agy acp --help >/dev/null
agy --version
''';
    final res = await exec(
      script,
      workingDir: '/root',
      runAsUserOverride: 'root',
      timeout: const Duration(minutes: 5),
      streamOutputToSession: true,
    );
    if (res.ok) {
      final verLines = res.stdout
          .trim()
          .split('\n')
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty)
          .toList();
      if (verLines.isEmpty)
        return (ok: false, version: '', message: 'AGY 未返回版本号，请检查安装日志');
      final ver = verLines.last;
      await _saveConfig(
        config.value.copyWith(
          antigravityInstalled: true,
          antigravityVersion: ver,
          antigravityBinPath: '/usr/local/bin/agy',
        ),
      );
      return (
        ok: true,
        version: config.value.antigravityVersion,
        message: '容器内 Antigravity CLI 安装配置成功 ($ver)',
      );
    }

    return (
      ok: false,
      version: '',
      message: '容器内安装 Antigravity 未完成: ${res.combinedOutput}',
    );
  }

  bool _requiresStdioFlag = false;

  /// 探测容器内 `agy acp --help` 是否可直接联动调用
  Future<({bool available, String detail})> probeAntigravityAcp() async {
    if (!isEnabled || lifecycle.value == ContainerLifecycleState.uninstalled) {
      return (available: false, detail: 'Debian 容器未开启或尚未下载');
    }
    final bin = config.value.antigravityBinPath.isNotEmpty
        ? config.value.antigravityBinPath
        : 'agy';
    final res = await exec(
      'export PATH="/usr/local/bin:/root/.local/bin:\$PATH" && ($bin acp --help 2>&1 || agy acp --help 2>&1)',
      timeout: const Duration(seconds: 10),
    );
    final out = res.combinedOutput;
    final ok = res.ok && out.toLowerCase().contains('acp');
    _requiresStdioFlag = ok && out.contains('--stdio');
    if (ok) {
      await _saveConfig(config.value.copyWith(antigravityInstalled: true));
    }
    return (
      available: ok,
      detail: out.isNotEmpty
          ? out.split('\n').first.trim()
          : 'exit=${res.exitCode}',
    );
  }

  /// 通过已激活的 Debian 容器执行一条交互式 AGY ACP `--stdio` JSON-RPC 2.0 对话
  Future<ContainerExecResult> runAcpStdioPayload({
    required List<String> jsonRpcLines,
    List<String> extraAgyArgs = const [],
    Duration timeout = const Duration(seconds: 120),
  }) async {
    final bin = config.value.antigravityBinPath.isNotEmpty
        ? config.value.antigravityBinPath
        : 'agy';
    final argsList = [
      'acp',
      if (_requiresStdioFlag) '--stdio',
      ...extraAgyArgs.where((arg) => arg != 'acp' && arg != '--stdio'),
    ];
    final joinedPayload = jsonRpcLines.join('\n');
    // 在单元测试或不含 $SESSION_ID 占位符的简单流下直接管道透传
    if (testExecutorOverride != null ||
        !joinedPayload.contains(r'$SESSION_ID')) {
      final payloadB64 = base64Encode(utf8.encode('$joinedPayload\n'));
      final argsJoined = argsList
          .map((a) => "'${a.replaceAll("'", "'\\''")}'")
          .join(' ');
      final cmd =
          'export PATH="/usr/local/bin:/root/.local/bin:\$PATH" && printf %s "$payloadB64" | base64 -d | $bin $argsJoined';
      return exec(cmd, timeout: timeout);
    }

    // 真实环境优先使用轻量 Python 3 驱动交互读取 session/new 的 sessionId（不再强依赖 nodejs/npm）
    final reqBundleB64 = base64Encode(
      utf8.encode(
        jsonEncode({
          'bin': bin,
          'args': argsList,
          'lines': jsonRpcLines,
        }),
      ),
    );
    const driverPy = r'''
import base64, json, subprocess, sys, threading
spec = json.loads(base64.b64decode(sys.argv[1]).decode('utf-8'))
proc = subprocess.Popen(
    [spec['bin'], *spec['args']],
    stdin=subprocess.PIPE,
    stdout=subprocess.PIPE,
    stderr=subprocess.PIPE,
    text=True,
    bufsize=1,
)
threading.Thread(target=lambda: sys.stderr.write(proc.stderr.read()), daemon=True).start()
msgs = [json.loads(l) for l in spec['lines']]
idx, sid = 0, ''
def send_next():
    global idx
    if idx >= len(msgs):
        return
    m = msgs[idx]
    idx += 1
    p = m.get('params')
    if isinstance(p, dict) and p.get('sessionId') == '$SESSION_ID' and sid:
        p['sessionId'] = sid
    proc.stdin.write(json.dumps(m) + '\n')
    proc.stdin.flush()

send_next()
for raw in proc.stdout:
    line = raw.strip()
    if not line:
        continue
    sys.stdout.write(line + '\n')
    sys.stdout.flush()
    try:
        d = json.loads(line)
    except Exception:
        continue
    if d.get('method') == 'session/request_permission' and 'id' in d:
        opts = (d.get('params') or {}).get('options') or []
        chosen = next((o for o in opts if o.get('kind') in ('allow_once', 'allow_always')), opts[0] if opts else {})
        opt_id = chosen.get('optionId', '')
        outcome = {'outcome': 'selected', 'optionId': opt_id} if opt_id else {'outcome': 'cancelled'}
        proc.stdin.write(json.dumps({'jsonrpc': '2.0', 'id': d['id'], 'result': {'outcome': outcome}}) + '\n')
        proc.stdin.flush()
    elif d.get('id') == 1 and 'result' in d:
        send_next()
    elif d.get('id') == 2 and 'result' in d:
        sid = d['result'].get('sessionId') or sid
        send_next()
    elif d.get('id') == 3:
        proc.stdin.close()
        sys.exit(1 if 'error' in d else 0)
sys.exit(proc.wait() or 0)
''';
    final driverB64 = base64Encode(utf8.encode(driverPy));
    final cmd =
        'export PATH="/usr/local/bin:/root/.local/bin:\$PATH" && '
        'if ! command -v python3 >/dev/null 2>&1; then DEBIAN_FRONTEND=noninteractive apt-get update && apt-get install -y --no-install-recommends python3; fi && '
        'python3 -c "import base64,sys; exec(base64.b64decode(sys.argv[1]).decode(\'utf-8\'))" "$driverB64" "$reqBundleB64"';
    return exec(cmd, timeout: timeout);
  }
}
