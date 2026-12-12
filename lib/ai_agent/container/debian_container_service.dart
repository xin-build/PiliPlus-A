import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:PiliPlus/ai_agent/container/container_models.dart';
import 'package:PiliPlus/ai_agent/proxy/agent_proxy_service.dart';
import 'package:PiliPlus/utils/path_utils.dart';
import 'package:PiliPlus/utils/platform_utils.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:archive/archive.dart';
import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:path/path.dart' as p;

typedef ContainerCommandExecutor =
    Future<ContainerExecResult> Function(
      String command, {
      Map<String, String> env,
      Duration timeout,
      String? workingDir,
    });

/// 轻量化虚拟 Debian Linux 容器与 Antigravity ACP 联动管理服务
///
/// 专为 Android（无 Root PRoot + Debian Slim RootFS）与 iOS（User-Space 容器目录与桥接运行时）
/// 打造，同时兼容桌面端 WSL / PRoot / Bubblewrap；默认完全关闭且零后台资源占用。
class DebianContainerService {
  DebianContainerService._() {
    _loadFromStorage();
  }

  static final DebianContainerService instance = DebianContainerService._();
  static const MethodChannel _channel = MethodChannel(
    'com.example.piliplus/linux_container',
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
    final dir = Directory(rootfsDir);
    if (!dir.existsSync()) return false;
    return File(p.join(rootfsDir, 'etc', 'os-release')).existsSync() ||
        Directory(p.join(rootfsDir, 'bin')).existsSync() ||
        Directory(p.join(rootfsDir, 'usr')).existsSync();
  }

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
  }) {
    if (text.trim().isEmpty) return;
    consoleLogs.add(
      ContainerConsoleLine(
        timestampMs: DateTime.now().millisecondsSinceEpoch,
        text: text.trimRight(),
        isCommand: isCommand,
        isError: isError,
      ),
    );
    if (consoleLogs.length > 250) {
      consoleLogs.removeRange(0, consoleLogs.length - 250);
    }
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
    await probeHostCapabilities();
    if (_hasRootfsFiles()) {
      statusMessage.value = '容器已启用 · 可随时启动 Debian';
    } else {
      lifecycle.value = ContainerLifecycleState.uninstalled;
      statusMessage.value = '容器已启用 · 请按需下载轻量 Debian 根文件系统';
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

  /// 探测当前设备（Android PRoot / iOS UserSandbox / Desktop WSL or PRoot）真实能力
  Future<ContainerCapabilities> probeHostCapabilities() async {
    final arch = config.value.effectiveArch;
    final hasRootfs = _hasRootfsFiles();

    if (Platform.isAndroid || Platform.isIOS) {
      try {
        final raw = await _channel.invokeMapMethod<String, dynamic>(
          'getCapabilities',
          {
            'rootfsDir': rootfsDir,
            'binDir': binDir,
            'tmpDir': tmpDir,
          },
        );
        if (raw != null) {
          final cap = ContainerCapabilities(
            platformName: Platform.isAndroid ? 'Android' : 'iOS',
            arch: raw['arch']?.toString() ?? arch.debArch,
            backendKind:
                raw['backendKind']?.toString() ??
                (Platform.isAndroid ? 'android_proot' : 'ios_user_sandbox'),
            canExecuteShell: raw['canExecuteShell'] == true,
            prootAvailable: raw['prootAvailable'] == true,
            prootPath: raw['prootPath']?.toString() ?? '',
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
      if (testExecutorOverride == null &&
          !Platform.environment.containsKey('FLUTTER_TEST')) {
        try {
          final res = await Process.run(
            'wsl.exe',
            const ['--status'],
          ).timeout(const Duration(seconds: 4));
          wslReady = res.exitCode == 0;
        } catch (_) {}
      }
      final cap = ContainerCapabilities(
        platformName: 'Windows',
        arch: arch.debArch,
        backendKind: wslReady ? 'windows_wsl' : 'windows_sandbox',
        canExecuteShell: wslReady,
        prootAvailable: false,
        rootfsPath: rootfsDir,
        rootfsInstalled: hasRootfs,
        diskUsageBytes: _measureDirBytes(Directory(rootfsDir)),
        note: wslReady
            ? '检测到 WSL2，可直接联动 Debian 与 AGY ACP'
            : '桌面端可按需安装 Debian 根目录或配合 WSL 运行',
      );
      capabilities.value = cap;
      rootfsSizeBytes.value = cap.diskUsageBytes;
      return cap;
    }

    String prootPath = '';
    if (Platform.isLinux) {
      for (final cand in const ['/usr/bin/proot', '/usr/bin/bwrap']) {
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
          : 'macos_sandbox',
      canExecuteShell: prootPath.isNotEmpty || Platform.isLinux || Platform.isMacOS,
      prootAvailable: prootPath.isNotEmpty,
      prootPath: prootPath,
      rootfsPath: rootfsDir,
      rootfsInstalled: hasRootfs,
      diskUsageBytes: _measureDirBytes(Directory(rootfsDir)),
      note: Platform.isIOS
          ? 'iOS 沙盒启用轻量化容器文件系统与 ACP 桥接'
          : '桌面/类 Unix 适配运行时',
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
        DioExceptionType.sendTimeout =>
          '连接镜像节点 $host 超时，请检查网络或开启内置代理后重试',
        DioExceptionType.connectionError =>
          '无法连接到镜像节点 $host（网络不可达或 TLS 握手失败）',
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
    if (lifecycle.value == ContainerLifecycleState.downloading ||
        lifecycle.value == ContainerLifecycleState.extracting) {
      return (ok: false, message: '容器正在下载或解压中');
    }

    final cfg = config.value;
    lifecycle.value = ContainerLifecycleState.downloading;
    downloadProgress.value = 0.0;
    statusMessage.value = '正在连接 ${cfg.mirror.label} 拉取 Debian ${cfg.suite.label}...';
    _appendConsole('开始下载 Debian ${cfg.suite.codename} (${cfg.effectiveArch.debArch})');

    try {
      for (final path in [_containerRoot, rootfsDir, binDir, tmpDir, workspaceBindDir]) {
        final d = Directory(path);
        if (!d.existsSync()) d.createSync(recursive: true);
      }

      final dio = _createDio();
      final resolvedUrl = await _resolveDownloadTarballUrl(dio, cfg);
      _appendConsole('解析镜像地址: $resolvedUrl');
      final archiveName = resolvedUrl.endsWith('.tar.gz') || resolvedUrl.endsWith('.tgz')
          ? 'rootfs.tar.gz'
          : (resolvedUrl.endsWith('.zip') ? 'rootfs.zip' : 'rootfs.tar.xz');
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
      statusMessage.value = '正在解压并裁剪精简镜像（低占用优化）...';
      await _extractRootfsArchive(
        File(archivePath),
        stripDocs: cfg.stripDocsOnExtract,
      );

      // Android 按需拉取 Termux APT 兼容 PRoot 与 libtalloc（全镜像自适应）
      if (Platform.isAndroid) {
        await _ensureAndroidProotBinary(dio, cfg);
      }

      await _writeContainerDefaults(cfg);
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
      await probeHostCapabilities();
      statusMessage.value = 'Debian ${cfg.suite.label} 部署完成，可立即启动';
      _appendConsole(statusMessage.value);
      return (ok: true, message: statusMessage.value);
    } catch (e) {
      lifecycle.value = _hasRootfsFiles()
          ? ContainerLifecycleState.stopped
          : ContainerLifecycleState.error;
      final concise = _formatContainerError(e);
      statusMessage.value = '下载或初始化 Debian 失败: $concise';
      _appendConsole(statusMessage.value, isError: true);
      return (ok: false, message: statusMessage.value);
    }
  }

  Future<String> _resolveDownloadTarballUrl(Dio dio, ContainerConfig cfg) async {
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
        final matches = RegExp(
          r'''href=["']([0-9]{8}_[0-9]{2}(?::|%3[Aa])[0-9]{2}/?)["']''',
        )
            .allMatches(body)
            .map((m) {
              final raw = m.group(1)!;
              return raw.endsWith('/') ? raw : '$raw/';
            })
            .toList();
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
          final head = await dio.head<dynamic>(tarballUrl);
          if ((head.statusCode ?? 400) < 400) {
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
    if (prootOut.existsSync() &&
        prootOut.lengthSync() > 10000 &&
        tallocOut.existsSync() &&
        tallocOut.lengthSync() > 1000) {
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

      try {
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
        if (!gotProot || !gotTalloc) {
          _appendConsole(
            '提示: 未能完整拉取 PRoot 依赖，将回退内置或原生兼容模式',
            isError: false,
          );
        }
      } catch (e) {
        _appendConsole(
          '提示: PRoot 二进制拉取未完成 (${_formatContainerError(e)})，将优先使用系统内置运行模式',
          isError: false,
        );
      }
    }
    if (prootOut.existsSync()) {
      try {
        await _channel.invokeMethod<bool>('prepareProot', {
          'prootPath': prootOut.path,
        });
      } catch (_) {}
    }
  }

  static List<int>? _extractSingleBinaryFromDeb(
    String debPath,
    String targetSuffix,
  ) {
    final debBytes = File(debPath).readAsBytesSync();
    // Unix `ar` archive header: `!<arch>\n` (8 bytes)
    if (debBytes.length < 8 ||
        ascii.decode(debBytes.sublist(0, 8), allowInvalid: true) != '!<arch>\n') {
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
          if (!entry.isFile) continue;
          if (entry.name.endsWith(targetSuffix) ||
              p.basename(entry.name).startsWith(targetSuffix)) {
            return entry.content as List<int>;
          }
        }
      }
    }
    return null;
  }

  Future<void> _extractRootfsArchive(
    File archiveFile, {
    required bool stripDocs,
  }) async {
    final srcPath = archiveFile.path;
    final destRoot = rootfsDir;
    await Isolate.run(
      () => _extractRootfsArchiveSync(srcPath, destRoot, stripDocs),
    );
  }

  static void _extractRootfsArchiveSync(
    String srcPath,
    String destRoot,
    bool stripDocs,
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

    Archive? archive;
    final bytes = File(srcPath).readAsBytesSync();
    if (lower.endsWith('.zip')) {
      archive = ZipDecoder().decodeBytes(bytes);
    } else if (lower.endsWith('.tar.gz') || lower.endsWith('.tgz')) {
      final tarBytes = GZipDecoder().decodeBytes(bytes);
      archive = TarDecoder().decodeBytes(tarBytes);
    } else if (lower.endsWith('.tar.xz') || lower.endsWith('.txz')) {
      final tarBytes = XZDecoder().decodeBytes(bytes);
      archive = TarDecoder().decodeBytes(tarBytes);
    }

    if (archive == null) return;
    final normRoot = p.normalize(targetRoot.path);
    for (final entry in archive) {
      final rel = entry.name.replaceFirst(RegExp(r'^\.?/+'), '');
      if (rel.isEmpty || shouldSkip(rel)) continue;
      final destPath = p.normalize(p.join(normRoot, rel));
      if (!p.isWithin(normRoot, destPath) && !p.equals(normRoot, destPath)) {
        continue;
      }
      if (entry.isFile) {
        final out = File(destPath);
        out.parent.createSync(recursive: true);
        out.writeAsBytesSync(entry.content as List<int>);
      } else {
        Directory(destPath).createSync(recursive: true);
      }
    }
  }

  Future<void> _writeContainerDefaults(ContainerConfig cfg) async {
    final etcDir = Directory(p.join(rootfsDir, 'etc'));
    if (!etcDir.existsSync()) etcDir.createSync(recursive: true);

    await File(p.join(etcDir.path, 'sources.list')).writeAsString(
      cfg.buildAptSourcesList(),
    );
    await File(p.join(etcDir.path, 'resolv.conf')).writeAsString(
      'nameserver 223.5.5.5\nnameserver 119.29.29.29\nnameserver 8.8.8.8\n',
    );
    final osRel = File(p.join(etcDir.path, 'os-release'));
    if (!osRel.existsSync()) {
      await osRel.writeAsString(
        'NAME="Debian GNU/Linux"\nVERSION_CODENAME=${cfg.suite.codename}\nID=debian\n',
      );
    }
    final rootWorkspace = Directory(p.join(rootfsDir, 'root', 'workspace'));
    if (!rootWorkspace.existsSync()) rootWorkspace.createSync(recursive: true);
  }

  Future<({bool ok, String message})> startContainer() async {
    if (!config.value.enabled) {
      await setEnabled(true);
    }
    if (!_hasRootfsFiles() && !(Platform.isWindows && (capabilities.value?.canExecuteShell ?? false))) {
      lifecycle.value = ContainerLifecycleState.uninstalled;
      statusMessage.value = '尚未安装 Debian 根文件系统，请先点击下载';
      return (ok: false, message: statusMessage.value);
    }
    lifecycle.value = ContainerLifecycleState.starting;
    await _writeContainerDefaults(config.value);
    lifecycle.value = ContainerLifecycleState.running;
    statusMessage.value = 'Debian ${config.value.suite.label} 运行中（工作区已挂载）';
    _appendConsole('Debian 容器已启动 -> ${config.value.workingDir}');
    return (ok: true, message: statusMessage.value);
  }

  Future<void> stopContainer() async {
    if (Platform.isAndroid || Platform.isIOS) {
      try {
        await _channel.invokeMethod<bool>('stopAll');
      } catch (_) {}
    }
    lifecycle.value = _hasRootfsFiles()
        ? ContainerLifecycleState.stopped
        : ContainerLifecycleState.uninstalled;
    statusMessage.value = config.value.enabled ? '容器已停止' : '容器未开启（默认关闭）';
    _appendConsole('容器已停止，后台内存占用已清零');
  }

  Future<void> deleteContainerRootfs() async {
    await stopContainer();
    for (final path in [rootfsDir, tmpDir]) {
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
      'PATH': '/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin',
      'PROOT_TMP_DIR': tmpDir,
      if (cfg.autoInjectProxy)
        ...AgentProxyService.instance.envVarsForSubprocess(
          forLinuxContainer: true,
        ),
      ...?extra,
    };
    return env;
  }

  /// 在虚拟 Debian 容器内执行一条 Shell 命令并返回退出码与输出
  Future<ContainerExecResult> exec(
    String command, {
    Map<String, String>? extraEnv,
    Duration timeout = const Duration(seconds: 60),
    String? workingDir,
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
    _appendConsole('\$ $trimmed', isCommand: true);

    final cfg = config.value;
    if (!cfg.enabled) {
      const msg = '虚拟 Linux 容器当前默认关闭，请先开启并启动容器后再执行命令';
      _appendConsole(msg, isError: true);
      return const ContainerExecResult(
        exitCode: 1,
        stdout: '',
        stderr: msg,
        durationMs: 0,
      );
    }

    final env = buildContainerEnv(extraEnv);
    final effectiveCwd = workingDir ?? cfg.workingDir;

    if (testExecutorOverride != null) {
      final res = await testExecutorOverride!(
        trimmed,
        env: env,
        timeout: timeout,
        workingDir: effectiveCwd,
      );
      if (res.combinedOutput.isNotEmpty) {
        _appendConsole(res.combinedOutput, isError: !res.ok);
      }
      return res;
    }

    final sw = Stopwatch()..start();
    try {
      if (Platform.isAndroid || Platform.isIOS) {
        final raw = await _channel.invokeMapMethod<String, dynamic>(
          'execInContainer',
          {
            'command': trimmed,
            'rootfsDir': rootfsDir,
            'binDir': binDir,
            'tmpDir': tmpDir,
            'workspaceDir': workspaceBindDir,
            'workingDir': effectiveCwd,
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
        if (result.combinedOutput.isNotEmpty) {
          _appendConsole(result.combinedOutput, isError: !result.ok);
        }
        return result;
      }

      if (Platform.isWindows) {
        final res = await Process.run(
          'wsl.exe',
          ['-d', cfg.wslDistroName, '--', 'sh', '-lc', trimmed],
          environment: env,
        ).timeout(timeout);
        sw.stop();
        final result = ContainerExecResult(
          exitCode: res.exitCode,
          stdout: '${res.stdout}',
          stderr: '${res.stderr}',
          durationMs: sw.elapsedMilliseconds,
          backendUsed: 'windows_wsl',
        );
        if (result.combinedOutput.isNotEmpty) {
          _appendConsole(result.combinedOutput, isError: !result.ok);
        }
        return result;
      }

      if (Platform.isLinux && _hasRootfsFiles()) {
        final hasProot = File('/usr/bin/proot').existsSync();
        final executable = hasProot ? '/usr/bin/proot' : '/bin/sh';
        final args = hasProot
            ? [
                '-S',
                rootfsDir,
                '-b',
                '$workspaceBindDir:/root/workspace',
                '-w',
                effectiveCwd,
                '/bin/sh',
                '-lc',
                trimmed,
              ]
            : ['-lc', trimmed];
        final res = await Process.run(
          executable,
          args,
          environment: env,
        ).timeout(timeout);
        sw.stop();
        final result = ContainerExecResult(
          exitCode: res.exitCode,
          stdout: '${res.stdout}',
          stderr: '${res.stderr}',
          durationMs: sw.elapsedMilliseconds,
          backendUsed: hasProot ? 'linux_proot' : 'linux_shell',
        );
        if (result.combinedOutput.isNotEmpty) {
          _appendConsole(result.combinedOutput, isError: !result.ok);
        }
        return result;
      }

      final res = await Process.run(
        '/bin/sh',
        ['-lc', trimmed],
        environment: env,
      ).timeout(timeout);
      sw.stop();
      final result = ContainerExecResult(
        exitCode: res.exitCode,
        stdout: '${res.stdout}',
        stderr: '${res.stderr}',
        durationMs: sw.elapsedMilliseconds,
        backendUsed: PlatformUtils.isDesktop ? 'desktop_posix' : 'fallback',
      );
      if (result.combinedOutput.isNotEmpty) {
        _appendConsole(result.combinedOutput, isError: !result.ok);
      }
      return result;
    } catch (e) {
      sw.stop();
      final msg = '容器命令执行失败: $e';
      _appendConsole(msg, isError: true);
      return ContainerExecResult(
        exitCode: 127,
        stdout: '',
        stderr: msg,
        durationMs: sw.elapsedMilliseconds,
      );
    }
  }

  /// 在 Debian 容器内一键安装与配置 Antigravity CLI（用于移动/全平台联动 AGY ACP）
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
    final pkg = cfg.antigravityPackage.trim().isNotEmpty
        ? cfg.antigravityPackage.trim()
        : '@google/antigravity';

    // 先写入 ~/.config/agy/config.json（支持大陆镜像、代理与可选 API 密钥）
    final agyConfDir = Directory(
      p.join(rootfsDir, 'root', '.config', 'agy'),
    );
    if (!agyConfDir.existsSync()) agyConfDir.createSync(recursive: true);
    final agyConf = <String, dynamic>{
      'acpMode': 'stdio',
      'mirrorNpmRegistry': registry,
      if (customBaseUrl != null && customBaseUrl.trim().isNotEmpty)
        'apiBaseUrl': customBaseUrl.trim(),
      if (customApiKey != null && customApiKey.trim().isNotEmpty)
        'apiKey': customApiKey.trim(),
    };
    await File(p.join(agyConfDir.path, 'config.json')).writeAsString(
      const JsonEncoder.withIndent('  ').convert(agyConf),
    );

    final script =
        'apt-get update && apt-get install -y ca-certificates curl nodejs npm && '
        'npm config set registry $registry && '
        'npm install -g $pkg && '
        'agy --version';
    final res = await exec(
      script,
      timeout: const Duration(minutes: 4),
    );
    if (res.ok) {
      final ver = res.stdout.trim().split('\n').last.trim();
      await _saveConfig(
        config.value.copyWith(
          antigravityInstalled: true,
          antigravityVersion: ver.isEmpty ? 'installed' : ver,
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

  /// 探测容器内 `agy acp --help` 是否可直接联动调用
  Future<({bool available, String detail})> probeAntigravityAcp() async {
    if (!isEnabled || lifecycle.value == ContainerLifecycleState.uninstalled) {
      return (available: false, detail: 'Debian 容器未开启或尚未下载');
    }
    final bin = config.value.antigravityBinPath.isNotEmpty
        ? config.value.antigravityBinPath
        : 'agy';
    final res = await exec(
      '$bin acp --help 2>&1 || agy acp --help 2>&1',
      timeout: const Duration(seconds: 10),
    );
    final out = res.combinedOutput;
    final ok = res.ok && out.contains('stdio');
    if (ok) {
      await _saveConfig(config.value.copyWith(antigravityInstalled: true));
    }
    return (
      available: ok,
      detail: out.isNotEmpty ? out.split('\n').first.trim() : 'exit=${res.exitCode}',
    );
  }

  /// 通过已激活的 Debian 容器执行一条单轮 AGY ACP `--stdio` JSON-RPC 2.0 对话
  Future<ContainerExecResult> runAcpStdioPayload({
    required List<String> jsonRpcLines,
    List<String> extraAgyArgs = const [],
    Duration timeout = const Duration(seconds: 120),
  }) async {
    final payloadB64 = base64Encode(utf8.encode('${jsonRpcLines.join('\n')}\n'));
    final argsJoined = ['acp', '--stdio', ...extraAgyArgs]
        .map((a) => "'${a.replaceAll("'", "'\\''")}'")
        .join(' ');
    final bin = config.value.antigravityBinPath.isNotEmpty
        ? config.value.antigravityBinPath
        : 'agy';
    final cmd =
        'printf %s "$payloadB64" | base64 -d | $bin $argsJoined';
    return exec(cmd, timeout: timeout);
  }
}
