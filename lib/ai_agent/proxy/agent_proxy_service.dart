import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:PiliPlus/ai_agent/proxy/proxy_models.dart';
import 'package:PiliPlus/utils/path_utils.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:archive/archive.dart';
import 'package:dio/dio.dart';
import 'package:dio/io.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:path/path.dart' as p;

/// AI Agent 内置开源多内核代理中枢（Mihomo / FlClash / sing-box / NekoBox / Xray）
///
/// 核心原则：
/// 1. 完全内置环境隔离运行：默认不修改本机系统代理、不接管主机 TUN，自动避让 7890/9090 等本机端口。
/// 2. 默认关闭、默认零预置二进制：仅在用户启用后按需从 GitHub Releases（支持架构选择与国内加速）下载内核。
/// 3. 对标 FlClash：支持多策略组（手动/自动测速/故障转移）、完整协议序列化、Fake-IP/DoH DNS、
///    Sniffer 嗅探、GeoData/Rule-Providers、规则排序/预设包与 Clash REST API 实时管理。
class AgentProxyService {
  AgentProxyService._() {
    _loadFromStorage();
  }

  static final AgentProxyService instance = AgentProxyService._();
  static const MethodChannel _channel = MethodChannel(
    'com.example.piliplus/agent_proxy',
  );

  static Dio? testDioOverride;
  static Future<int?> Function(ProxyNode node)? testLatencyOverride;

  final Rx<AgentProxyConfig> config = const AgentProxyConfig().obs;
  final RxBool isRunning = false.obs;
  final RxBool isDownloading = false.obs;
  final RxDouble downloadProgress = 0.0.obs;
  final RxString statusMessage = '未启用（默认关闭）'.obs;
  final RxMap<ProxyCoreKind, CoreReleaseInfo> latestReleases =
      <ProxyCoreKind, CoreReleaseInfo>{}.obs;
  final RxList<String> runtimeLogs = <String>[].obs;

  final RxInt runtimeMixedPort = 27890.obs;
  final RxInt runtimeSocksPort = 27891.obs;
  final RxInt runtimeControllerPort = 29090.obs;
  final RxInt runtimeDnsPort = 21053.obs;

  final RxList<ProxyConnectionEntry> liveConnections =
      <ProxyConnectionEntry>[].obs;
  final RxInt liveMemoryBytes = 0.obs;
  final RxString liveCoreVersion = ''.obs;

  Process? _desktopProcess;
  StreamSubscription<String>? _stdoutSub;
  StreamSubscription<String>? _stderrSub;

  String get _baseDir {
    final support = appSupportDirPath.isNotEmpty
        ? appSupportDirPath
        : p.join(Directory.systemTemp.path, 'piliplus_agent');
    return p.join(support, 'agent_proxy');
  }

  String get coresDir => p.join(_baseDir, 'cores');
  String get runtimeDir => p.join(_baseDir, 'runtime');

  bool get isEnabled => config.value.enabled;

  int get effectiveMixedPort =>
      isRunning.value ? runtimeMixedPort.value : config.value.mixedPort;
  int get effectiveSocksPort =>
      isRunning.value ? runtimeSocksPort.value : config.value.socksPort;
  int get effectiveControllerPort =>
      isRunning.value ? runtimeControllerPort.value : config.value.controllerPort;
  int get effectiveDnsPort =>
      isRunning.value ? runtimeDnsPort.value : config.value.dns.listenPort;

  String? get activeHttpProxyUrl =>
      (isEnabled && isRunning.value)
          ? 'http://127.0.0.1:$effectiveMixedPort'
          : null;

  String? get activeSocksProxyUrl =>
      (isEnabled && isRunning.value)
          ? 'socks5://127.0.0.1:$effectiveSocksPort'
          : null;

  Map<String, String> envVarsForSubprocess({
    bool forLinuxContainer = false,
    bool forMcp = false,
  }) {
    final cfg = config.value;
    if (!cfg.enabled || !isRunning.value) return const {};
    if (forLinuxContainer && !cfg.applyToLinuxContainer) return const {};
    if (forMcp && !cfg.applyToMcp) return const {};
    if (!forLinuxContainer && !forMcp && !cfg.applyToAiAgent) return const {};
    final httpUrl = 'http://127.0.0.1:$effectiveMixedPort';
    final socksUrl = 'socks5://127.0.0.1:$effectiveSocksPort';
    final noProxy = cfg.bypassDomains.join(',');
    return {
      'HTTP_PROXY': httpUrl,
      'HTTPS_PROXY': httpUrl,
      'ALL_PROXY': socksUrl,
      'NO_PROXY': noProxy,
      'http_proxy': httpUrl,
      'https_proxy': httpUrl,
      'all_proxy': socksUrl,
      'no_proxy': noProxy,
    };
  }

  static bool _matchesBypassHost(String rawHost, List<String> bypassDomains) {
    final host = rawHost.toLowerCase().trim();
    if (host.isEmpty ||
        host == 'localhost' ||
        host == '127.0.0.1' ||
        host == '::1') {
      return true;
    }
    for (final rawRule in bypassDomains) {
      final rule = rawRule.toLowerCase().trim();
      if (rule.isEmpty) continue;
      if (rule.startsWith('*.') || rule.startsWith('+.')) {
        final suffix = rule.substring(2);
        if (host == suffix || host.endsWith('.$suffix')) return true;
      } else if (host == rule || host.endsWith('.$rule')) {
        return true;
      }
    }
    return false;
  }

  /// 为 AI Agent / MCP / 容器下载构建严格绑定内置代理的 Dio 实例（不随本机代理冲突）
  Dio createProxiedDio(
    BaseOptions options, {
    bool forLinuxContainer = false,
    bool forMcp = false,
  }) {
    final dio = Dio(options);
    final cfg = config.value;
    final scopeEnabled = forLinuxContainer
        ? cfg.applyToLinuxContainer
        : (forMcp ? cfg.applyToMcp : cfg.applyToAiAgent);
    if (cfg.enabled && isRunning.value && scopeEnabled) {
      final hostPort = '127.0.0.1:$effectiveMixedPort';
      final bypass = cfg.bypassDomains;
      dio.httpClientAdapter = IOHttpClientAdapter(
        createHttpClient: () {
          final client = HttpClient();
          client.findProxy = (uri) {
            if (_matchesBypassHost(uri.host, bypass)) {
              return 'DIRECT';
            }
            return 'PROXY $hostPort';
          };
          return client;
        },
      );
    } else if (cfg.advanced.bypassHostSystemProxy) {
      dio.httpClientAdapter = IOHttpClientAdapter(
        createHttpClient: () {
          final client = HttpClient();
          client.findProxy = (_) => 'DIRECT';
          return client;
        },
      );
    }
    return dio;
  }

  void _loadFromStorage() {
    try {
      final enabled = Pref.agentProxyEnabled;
      final raw = Pref.agentProxyConfigRaw;
      if (raw != null && raw.trim().isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is Map<String, dynamic>) {
          final loaded = AgentProxyConfig.fromJson(decoded).copyWith(
            enabled: enabled,
          );
          config.value = loaded;
          runtimeMixedPort.value = loaded.mixedPort;
          runtimeSocksPort.value = loaded.socksPort;
          runtimeControllerPort.value = loaded.controllerPort;
          runtimeDnsPort.value = loaded.dns.listenPort;
          statusMessage.value = loaded.enabled
              ? (loaded.activeInstalledCore != null
                    ? '已配置内核 ${loaded.activeCore.label}（待启动）'
                    : '已启用 · 请从 GitHub 下载所选内核')
              : '未启用（默认关闭）';
          return;
        }
      }
      config.value = AgentProxyConfig(enabled: enabled);
    } catch (_) {}
  }

  Future<void> _saveConfig(AgentProxyConfig next) async {
    config.value = next;
    try {
      await GStorage.setting.putAll({
        SettingBoxKey.agentProxyEnabled: next.enabled,
        SettingBoxKey.agentProxyConfig: next.toJsonString(),
      });
    } catch (_) {}
  }

  void _appendLog(String line) {
    final trimmed = line.trimRight();
    if (trimmed.isEmpty) return;
    final dt = DateTime.now();
    final ts =
        '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}:${dt.second.toString().padLeft(2, '0')}';
    runtimeLogs.add('[$ts] $trimmed');
    if (runtimeLogs.length > 250) {
      runtimeLogs.removeRange(0, runtimeLogs.length - 250);
    }
  }

  Future<void> setEnabled(bool enabled) async {
    if (!enabled && isRunning.value) {
      await stopProxy();
    }
    final next = config.value.copyWith(enabled: enabled);
    await _saveConfig(next);
    statusMessage.value = enabled
        ? (next.activeInstalledCore != null ? '已就绪 · 可点击启动代理' : '已启用 · 需先下载代理内核')
        : '未启用（默认关闭）';
  }

  Future<void> updateConfig(
    AgentProxyConfig Function(AgentProxyConfig current) updater,
  ) async {
    final next = updater(config.value);
    await _saveConfig(next);
    if (isRunning.value) {
      await _writeRuntimeConfigFile(
        mixedPort: runtimeMixedPort.value,
        socksPort: runtimeSocksPort.value,
        controllerPort: runtimeControllerPort.value,
        dnsPort: runtimeDnsPort.value,
      );
    }
  }

  Future<void> setIsolationMode(ProxyIsolationMode mode) async {
    await updateConfig(
      (c) => c.copyWith(
        isolationMode: mode,
        transparentProxy: mode == ProxyIsolationMode.systemTun,
      ),
    );
  }

  Future<void> setTargetArch(ProxyTargetArch arch) async {
    await updateConfig((c) => c.copyWith(targetArch: arch));
  }

  Future<void> switchCore(ProxyCoreKind core) async {
    if (isRunning.value) {
      await stopProxy();
    }
    await _saveConfig(config.value.copyWith(activeCore: core));
    final rec = config.value.installedCores[core.name];
    statusMessage.value = rec != null
        ? '已切换内核至 ${core.label} (${rec.version})'
        : '已选择 ${core.label}（尚未下载内核）';
  }

  Dio _createDio({bool allowProxy = false}) {
    if (testDioOverride != null) return testDioOverride!;
    final options = BaseOptions(
      connectTimeout: const Duration(seconds: 15),
      receiveTimeout: const Duration(minutes: 2),
      headers: const {
        'User-Agent': 'PiliPlus-A/2.2.1 (OpenSource Proxy Client)',
        'Accept': 'application/vnd.github+json',
      },
    );
    if (allowProxy && isRunning.value) {
      return createProxiedDio(options);
    }
    return Dio(options);
  }

  static String _currentTargetOsToken() {
    if (Platform.isWindows) return 'windows';
    if (Platform.isAndroid) return 'android';
    if (Platform.isIOS) return 'ios';
    if (Platform.isMacOS) return 'darwin';
    return 'linux';
  }

  /// 精准匹配不同开源内核在 GitHub Releases 中的可执行 CLI 压缩包资产（严格屏蔽 GUI 安装包与校验文件）
  static Map<String, dynamic>? selectBestReleaseAsset(
    ProxyCoreKind core,
    List<dynamic> assets, {
    String? osOverride,
    String? archOverride,
  }) {
    final os = (osOverride ?? _currentTargetOsToken()).toLowerCase();
    final arch =
        (archOverride ??
                AgentProxyService.instance.config.value.effectiveArchToken)
            .toLowerCase();

    final archPatterns = switch (arch) {
      'arm64' => [RegExp(r'(^|[-_.])(arm64|aarch64)([-_.]|$)')],
      'amd64' => [RegExp(r'(^|[-_.])(amd64|x86_64|x64|win64|64)([-_.]|$)')],
      'armv7' => [RegExp(r'(^|[-_.])(armv7|arm32[-_]?v7a?|arm)([-_.]|$)')],
      '386' => [RegExp(r'(^|[-_.])(386|i686|x86|32)([-_.]|$)')],
      _ => [RegExp(RegExp.escape(arch))],
    };
    final forbiddenArchPatterns = switch (arch) {
      'amd64' => [RegExp(r'(arm64|aarch64|armv|arm32|386|mips|riscv|loong|ppc|s390)')],
      'arm64' => [RegExp(r'(amd64|x86_64|x64|armv7|armv6|armv5|arm32|386|mips|riscv|loong)')],
      'armv7' => [RegExp(r'(arm64|aarch64|amd64|x86_64|386|mips|riscv)')],
      '386' => [RegExp(r'(arm64|aarch64|amd64|x86_64|64|armv)')],
      _ => <RegExp>[],
    };
    final osAliases = switch (os) {
      'darwin' => const ['darwin', 'macos'],
      'windows' => const ['windows', 'win'],
      _ => [os],
    };

    int scoreAsset(String name) {
      final lower = name.toLowerCase();
      if (lower.endsWith('.sha256') ||
          lower.endsWith('.sig') ||
          lower.endsWith('.asc') ||
          lower.endsWith('.dgst') ||
          lower.endsWith('.json') ||
          lower.endsWith('.txt') ||
          lower.endsWith('.apk') ||
          lower.endsWith('.deb') ||
          lower.endsWith('.rpm') ||
          lower.endsWith('.dmg') ||
          lower.endsWith('.msi') ||
          lower.endsWith('.appimage') ||
          lower.endsWith('.pkg.tar.zst') ||
          lower.contains('-setup.exe') ||
          lower.contains('sha256sums') ||
          lower.contains('metadata')) {
        return -1000;
      }
      var score = 0;
      if (osAliases.any(lower.contains)) {
        if (lower.contains('win7') || lower.contains('legacy')) {
          score += 20;
        } else {
          score += 60;
        }
      } else if (os == 'android' &&
          lower.contains('linux') &&
          !lower.contains('glibc') &&
          archPatterns.any((r) => r.hasMatch(lower))) {
        score += 18;
      } else {
        return -100;
      }

      if (forbiddenArchPatterns.any((r) => r.hasMatch(lower))) {
        return -200;
      }
      if (archPatterns.any((r) => r.hasMatch(lower))) {
        score += 50;
      } else if (lower.contains('universal')) {
        score += 25;
      } else {
        return -50;
      }

      if (lower.endsWith('.zip') ||
          lower.endsWith('.tar.gz') ||
          lower.endsWith('.tgz') ||
          lower.endsWith('.gz')) {
        score += 15;
      }
      if (core.usesMihomoEngine) {
        if (lower.contains('compatible') ||
            RegExp(r'-go12[0-9]-').hasMatch(lower)) {
          score -= 8;
        }
        if (lower.contains('-v1-')) {
          score += 4;
        }
      }
      return score;
    }

    Map<String, dynamic>? best;
    var bestScore = -1;
    for (final raw in assets) {
      if (raw is! Map) continue;
      final m = raw.cast<String, dynamic>();
      final name = m['name']?.toString() ?? '';
      final s = scoreAsset(name);
      if (s > bestScore) {
        bestScore = s;
        best = m;
      }
    }
    return best;
  }

  Future<({String tag, List<Map<String, dynamic>> assets, String publishedAt})?>
  _fetchGithubReleaseViaHtml(Dio dio, String repo) async {
    final latestUrl = config.value.githubMirror.rewriteUrl(
      'https://github.com/$repo/releases/latest',
      customPrefix: config.value.customGithubMirrorPrefix,
    );
    final resp = await dio.get<String>(
      latestUrl,
      options: Options(responseType: ResponseType.plain),
    );
    final html = resp.data ?? '';
    var tag = '';
    final redirectPath = resp.realUri.path;
    if (redirectPath.contains('/releases/tag/')) {
      tag = redirectPath.split('/releases/tag/').last.trim();
    }
    if (tag.isEmpty) {
      final m = RegExp(
        '/${RegExp.escape(repo)}/releases/tag/([^"\'\\s<>]+)',
      ).firstMatch(html);
      if (m != null) tag = m.group(1)!.trim();
    }
    if (tag.isEmpty) return null;

    final expUrl = config.value.githubMirror.rewriteUrl(
      'https://github.com/$repo/releases/expanded_assets/$tag',
      customPrefix: config.value.customGithubMirrorPrefix,
    );
    final expResp = await dio.get<String>(
      expUrl,
      options: Options(responseType: ResponseType.plain),
    );
    final expHtml = expResp.data ?? '';
    final hrefExp = RegExp(
      'href="(/[^"]*/releases/download/[^"]+)"',
    );
    final assets = <Map<String, dynamic>>[];
    for (final m in hrefExp.allMatches(expHtml)) {
      final path = m.group(1)!;
      final name = Uri.decodeComponent(path.split('/').last);
      assets.add({
        'name': name,
        'browser_download_url': 'https://github.com$path',
        'size': 0,
      });
    }
    return (tag: tag, assets: assets, publishedAt: '');
  }

  /// 从 GitHub Releases 检测指定内核最新版本（支持国内镜像、架构选择与 403 HTML 自动回退）
  Future<({CoreReleaseInfo? info, bool hasUpdate, String? error})>
  checkCoreUpdate(
    ProxyCoreKind core, {
    String? archOverride,
  }) async {
    final cfg = config.value;
    final effectiveArch = archOverride ?? cfg.effectiveArchToken;
    final repo = core.effectiveDownloadRepo;
    try {
      final dio = _createDio(allowProxy: isRunning.value);
      String tag = '';
      String publishedAt = '';
      String body = '';
      List<dynamic> assets = const [];

      try {
        final rawApi = 'https://api.github.com/repos/$repo/releases/latest';
        final apiUrl = cfg.githubMirror.rewriteUrl(
          rawApi,
          customPrefix: cfg.customGithubMirrorPrefix,
        );
        final resp = await dio.get<dynamic>(
          apiUrl,
          options: Options(validateStatus: (_) => true),
        );
        final data = resp.data;
        if ((resp.statusCode ?? 500) < 400 && data is Map) {
          tag = data['tag_name']?.toString() ?? '';
          assets = data['assets'] as List? ?? const [];
          publishedAt = data['published_at']?.toString() ?? '';
          body = data['body']?.toString() ?? '';
        }
      } catch (_) {}

      if (tag.isEmpty || assets.isEmpty) {
        final fallback = await _fetchGithubReleaseViaHtml(dio, repo);
        if (fallback != null) {
          tag = fallback.tag;
          assets = fallback.assets;
          publishedAt = fallback.publishedAt;
        }
      }

      if (tag.isEmpty) {
        return (
          info: null,
          hasUpdate: false,
          error: '未能获取 $repo 最新版本（请尝试切换 GitHub 加速镜像）',
        );
      }

      final picked = selectBestReleaseAsset(
        core,
        assets,
        archOverride: effectiveArch,
      );
      final rawDownload = picked?['browser_download_url']?.toString() ?? '';
      final rewrittenDownload = cfg.githubMirror.rewriteUrl(
        rawDownload,
        customPrefix: cfg.customGithubMirrorPrefix,
      );
      final info = CoreReleaseInfo(
        core: core,
        tagName: tag,
        assetName: picked?['name']?.toString() ?? '${core.name}-$tag',
        downloadUrl: rewrittenDownload.isNotEmpty
            ? rewrittenDownload
            : 'https://github.com/$repo/releases/tag/$tag',
        sizeBytes: (picked?['size'] as num?)?.toInt() ?? 0,
        publishedAt: publishedAt,
        body: body,
        resolvedRepo: repo,
      );
      latestReleases[core] = info;
      final installed = cfg.installedCores[core.name]?.version ?? '';
      final hasUpdate = tag.isNotEmpty && installed != tag;
      return (info: info, hasUpdate: hasUpdate, error: null);
    } catch (e) {
      return (info: null, hasUpdate: false, error: '$e');
    }
  }

  /// 按需从 GitHub 下载并解压安装所选架构的代理内核
  Future<({bool ok, String message})> downloadCore(
    ProxyCoreKind core, {
    String? archOverride,
  }) async {
    if (isDownloading.value) {
      return (ok: false, message: '已有内核正在下载中');
    }
    final targetArch = archOverride ?? config.value.effectiveArchToken;
    isDownloading.value = true;
    downloadProgress.value = 0.0;
    statusMessage.value =
        '正在检测 ${core.label} (${core.effectiveDownloadRepo} · $targetArch)...';
    _appendLog(statusMessage.value);

    try {
      final check = await checkCoreUpdate(core, archOverride: targetArch);
      final info = check.info;
      if (info == null || info.downloadUrl.isEmpty || info.downloadUrl.contains('/releases/tag/')) {
        statusMessage.value =
            '未匹配到适配 ${_currentTargetOsToken()}/$targetArch 的内核二进制资产: ${check.error ?? info?.assetName ?? "请尝试切换架构或镜像"}';
        _appendLog(statusMessage.value);
        return (ok: false, message: statusMessage.value);
      }

      final dir = Directory(p.join(coresDir, core.name));
      if (!dir.existsSync()) {
        dir.createSync(recursive: true);
      }
      final archivePath = p.join(dir.path, info.assetName);

      final dio = _createDio(allowProxy: isRunning.value);
      statusMessage.value = '正在下载 ${info.assetName}...';
      await dio.download(
        info.downloadUrl,
        archivePath,
        onReceiveProgress: (received, total) {
          if (total > 0) {
            downloadProgress.value = (received / total).clamp(0.0, 1.0);
          }
        },
      );

      final installedBin = await _extractCoreArchive(
        core: core,
        archiveFile: File(archivePath),
        targetDir: dir,
      );

      if (Platform.isAndroid) {
        try {
          await _channel.invokeMethod<bool>('prepareCoreBinary', {
            'path': installedBin.path,
          });
        } catch (_) {}
      } else if (!Platform.isWindows) {
        try {
          await Process.run('chmod', ['+x', installedBin.path]);
        } catch (_) {}
      }

      final size = installedBin.existsSync() ? installedBin.lengthSync() : 0;
      final nextCores = Map<String, InstalledCoreRecord>.from(
        config.value.installedCores,
      );
      nextCores[core.name] = InstalledCoreRecord(
        core: core,
        version: info.tagName,
        binaryPath: installedBin.path,
        installedAtMs: DateTime.now().millisecondsSinceEpoch,
        sizeBytes: size,
        arch: targetArch,
      );
      await _saveConfig(
        config.value.copyWith(
          installedCores: nextCores,
          activeCore: core,
        ),
      );
      statusMessage.value =
          '内核 ${core.label} ${info.tagName} ($targetArch) 安装完成';
      _appendLog(statusMessage.value);
      return (ok: true, message: statusMessage.value);
    } catch (e) {
      statusMessage.value = '下载 ${core.label} 失败: $e';
      _appendLog(statusMessage.value);
      return (ok: false, message: statusMessage.value);
    } finally {
      isDownloading.value = false;
    }
  }

  Future<File> _extractCoreArchive({
    required ProxyCoreKind core,
    required File archiveFile,
    required Directory targetDir,
  }) async {
    final lower = archiveFile.path.toLowerCase();
    final exeSuffix = Platform.isWindows ? '.exe' : '';
    final expectedNames = core.usesMihomoEngine
        ? ['mihomo$exeSuffix', 'clash$exeSuffix']
        : (core.usesSingBoxEngine
              ? ['sing-box$exeSuffix']
              : ['xray$exeSuffix']);

    if (lower.endsWith('.zip')) {
      final bytes = await archiveFile.readAsBytes();
      final archive = ZipDecoder().decodeBytes(bytes);
      File? mainBin;
      for (final file in archive) {
        if (!file.isFile) continue;
        final base = p.basename(file.name);
        final outFile = File(p.join(targetDir.path, base));
        await outFile.writeAsBytes(file.content as List<int>);
        final baseLower = base.toLowerCase();
        if (baseLower.contains('mihomo') ||
            baseLower.contains('sing-box') ||
            baseLower == 'xray' ||
            baseLower == 'xray.exe') {
          mainBin = outFile;
        }
      }
      if (mainBin != null) return mainBin;
    } else if (lower.endsWith('.tar.gz') || lower.endsWith('.tgz')) {
      final gzBytes = await archiveFile.readAsBytes();
      final tarBytes = GZipDecoder().decodeBytes(gzBytes);
      final archive = TarDecoder().decodeBytes(tarBytes);
      File? mainBin;
      for (final file in archive) {
        if (!file.isFile) continue;
        final base = p.basename(file.name);
        final baseLower = base.toLowerCase();
        if (baseLower.contains('mihomo') ||
            baseLower.contains('sing-box') ||
            baseLower == 'xray' ||
            baseLower == 'xray.exe') {
          final outFile = File(p.join(targetDir.path, expectedNames.first));
          await outFile.writeAsBytes(file.content as List<int>);
          mainBin = outFile;
          break;
        }
      }
      if (mainBin != null) return mainBin;
    } else if (lower.endsWith('.gz')) {
      final gzBytes = await archiveFile.readAsBytes();
      final rawBytes = GZipDecoder().decodeBytes(gzBytes);
      final outFile = File(p.join(targetDir.path, expectedNames.first));
      await outFile.writeAsBytes(rawBytes);
      return outFile;
    }

    return archiveFile;
  }

  /// 导入订阅链接或文本节点（支持 Base64、多行 URI 与 Clash YAML block/flow 语法）
  Future<({bool ok, int addedCount, String message})> importSubscription({
    required String name,
    required String urlOrContent,
  }) async {
    final trimmed = urlOrContent.trim();
    if (trimmed.isEmpty) {
      return (ok: false, addedCount: 0, message: '请输入订阅 URL 或节点内容');
    }

    final subId = 'sub_${DateTime.now().millisecondsSinceEpoch}';
    String rawBody = trimmed;
    int upload = 0;
    int download = 0;
    int total = 0;
    int expire = 0;

    final isUrl = trimmed.startsWith('http://') || trimmed.startsWith('https://');
    if (isUrl) {
      try {
        final fetched = await _fetchSubscriptionText(trimmed);
        rawBody = fetched.body;
        upload = fetched.upload;
        download = fetched.download;
        total = fetched.total;
        expire = fetched.expire;
      } catch (e) {
        return (ok: false, addedCount: 0, message: '拉取订阅失败: $e');
      }
    }

    final parsed = parseSubscriptionContent(rawBody, subscriptionId: subId);
    if (parsed.isEmpty) {
      return (ok: false, addedCount: 0, message: '未解析到有效代理节点');
    }

    final cfg = config.value;
    final subs = List<ProxySubscription>.from(cfg.subscriptions);
    if (isUrl) {
      subs.add(
        ProxySubscription(
          id: subId,
          name: name.trim().isEmpty ? '新建订阅' : name.trim(),
          url: trimmed,
          updatedAtMs: DateTime.now().millisecondsSinceEpoch,
          nodeCount: parsed.length,
          uploadBytes: upload,
          downloadBytes: download,
          totalBytes: total,
          expireTimestamp: expire,
        ),
      );
    }

    final nextNodes = [...cfg.nodes, ...parsed];
    final nextActiveId = cfg.activeNodeId ?? parsed.first.id;
    await _saveConfig(
      cfg.copyWith(
        subscriptions: subs,
        nodes: nextNodes,
        activeNodeId: nextActiveId,
      ),
    );
    return (
      ok: true,
      addedCount: parsed.length,
      message: '成功导入 ${parsed.length} 个节点',
    );
  }

  Future<({String body, int upload, int download, int total, int expire})>
  _fetchSubscriptionText(String url) async {
    final dio = _createDio(allowProxy: isRunning.value);
    final resp = await dio.get<String>(
      url,
      options: Options(
        headers: const {'User-Agent': 'FlClash/0.9.5 clash.meta'},
        responseType: ResponseType.plain,
      ),
    );
    var upload = 0;
    var download = 0;
    var total = 0;
    var expire = 0;
    final userInfo = resp.headers.value('subscription-userinfo') ?? '';
    for (final part in userInfo.split(';')) {
      final kv = part.trim().split('=');
      if (kv.length != 2) continue;
      final v = int.tryParse(kv[1].trim()) ?? 0;
      switch (kv[0].trim()) {
        case 'upload':
          upload = v;
        case 'download':
          download = v;
        case 'total':
          total = v;
        case 'expire':
          expire = v;
      }
    }
    return (
      body: resp.data ?? '',
      upload: upload,
      download: download,
      total: total,
      expire: expire,
    );
  }

  /// 更新单个已有订阅并保留原有白名单星标
  Future<({bool ok, int count, String message})> refreshSubscription(
    String subId,
  ) async {
    final cfg = config.value;
    final subIdx = cfg.subscriptions.indexWhere((s) => s.id == subId);
    if (subIdx < 0) return (ok: false, count: 0, message: '未找到指定订阅');
    final sub = cfg.subscriptions[subIdx];
    try {
      final fetched = await _fetchSubscriptionText(sub.url);
      final parsed = parseSubscriptionContent(fetched.body, subscriptionId: subId);
      if (parsed.isEmpty) {
        return (ok: false, count: 0, message: '${sub.name}: 未解析到节点');
      }
      final starredKeys = cfg.nodes
          .where((n) => n.subscriptionId == subId && n.whitelisted)
          .map((n) => '${n.name}|${n.server}:${n.port}')
          .toSet();
      final merged = parsed
          .map(
            (n) => starredKeys.contains('${n.name}|${n.server}:${n.port}')
                ? n.copyWith(whitelisted: true)
                : n,
          )
          .toList();
      final keptOtherNodes = cfg.nodes
          .where((n) => n.subscriptionId != subId)
          .toList();
      final nextNodes = [...keptOtherNodes, ...merged];
      final nextSubs = List<ProxySubscription>.from(cfg.subscriptions);
      nextSubs[subIdx] = ProxySubscription(
        id: sub.id,
        name: sub.name,
        url: sub.url,
        updatedAtMs: DateTime.now().millisecondsSinceEpoch,
        nodeCount: merged.length,
        uploadBytes: fetched.upload,
        downloadBytes: fetched.download,
        totalBytes: fetched.total,
        expireTimestamp: fetched.expire,
      );
      await _saveConfig(cfg.copyWith(subscriptions: nextSubs, nodes: nextNodes));
      if (isRunning.value) {
        await _writeRuntimeConfigFile(
          mixedPort: runtimeMixedPort.value,
          socksPort: runtimeSocksPort.value,
          controllerPort: runtimeControllerPort.value,
          dnsPort: runtimeDnsPort.value,
        );
      }
      return (
        ok: true,
        count: merged.length,
        message: '订阅「${sub.name}」已更新 (${merged.length} 个节点)',
      );
    } catch (e) {
      return (ok: false, count: 0, message: '更新「${sub.name}」失败: $e');
    }
  }

  Future<({int updatedSubs, int totalNodes})> refreshAllSubscriptions() async {
    final ids = config.value.subscriptions.map((s) => s.id).toList();
    var okCount = 0;
    var nodesCount = 0;
    for (final id in ids) {
      final res = await refreshSubscription(id);
      if (res.ok) {
        okCount++;
        nodesCount += res.count;
      }
    }
    return (updatedSubs: okCount, totalNodes: nodesCount);
  }

  Future<void> deleteSubscription(String subId, {bool removeNodes = true}) async {
    final cfg = config.value;
    final nextSubs = cfg.subscriptions.where((s) => s.id != subId).toList();
    final nextNodes = removeNodes
        ? cfg.nodes.where((n) => n.subscriptionId != subId).toList()
        : cfg.nodes;
    final nextActive =
        nextNodes.any((n) => n.id == cfg.activeNodeId)
        ? cfg.activeNodeId
        : nextNodes.firstOrNull?.id;
    await _saveConfig(
      cfg.copyWith(
        subscriptions: nextSubs,
        nodes: nextNodes,
        activeNodeId: nextActive,
        clearActiveNodeId: nextActive == null,
      ),
    );
  }

  /// 解析 Base64 / 多行分享链接 (vmess/vless/ss/trojan/hy2/tuic/socks/http) 与 Clash YAML block/flow `proxies:`
  static List<ProxyNode> parseSubscriptionContent(
    String raw, {
    String subscriptionId = 'manual',
  }) {
    var content = raw.trim();
    if (content.isEmpty) return const [];

    if (!content.contains('://') && !content.contains('proxies:')) {
      final decoded = _tryDecodeBase64Utf8(content);
      if (decoded != null &&
          (decoded.contains('://') || decoded.contains('proxies:'))) {
        content = decoded;
      }
    }

    final nodes = <ProxyNode>[];
    var seq = 0;

    if (content.contains('proxies:') || content.contains('server:')) {
      // 1a) Clash YAML 内联流式 `- {name: ..., type: ..., ...}`
      final yamlFlowExp = RegExp(r'-\s*\{([^}]+)\}');
      for (final m in yamlFlowExp.allMatches(content)) {
        final body = m.group(1) ?? '';
        final kv = _parseFlowMap(body);
        final server = '${kv['server'] ?? ''}'.trim();
        final port = int.tryParse('${kv['port'] ?? ''}') ?? 0;
        if (server.isNotEmpty && port > 0) {
          nodes.add(
            ProxyNode(
              id: '${subscriptionId}_yaml_${seq++}',
              name: '${kv['name'] ?? ''}'.trim().isNotEmpty
                  ? '${kv['name']}'.trim()
                  : '$server:$port',
              protocol: _mapTypeToken('${kv['type'] ?? ''}'),
              server: server,
              port: port,
              params: kv,
              subscriptionId: subscriptionId,
            ),
          );
        }
      }

      // 1b) Clash YAML 缩进块状 `- name: xxx\n  type: vless\n  server: ...`
      final blockNodes = _parseClashBlockYamlNodes(
        content,
        subscriptionId: subscriptionId,
        startSeq: seq,
      );
      if (blockNodes.isNotEmpty) {
        final seen = nodes.map((e) => '${e.name}|${e.server}:${e.port}').toSet();
        for (final bn in blockNodes) {
          if (seen.add('${bn.name}|${bn.server}:${bn.port}')) {
            nodes.add(bn);
          }
        }
      }
    }

    // 2) 逐行解析标准化分享链接
    for (final rawLine in const LineSplitter().convert(content)) {
      final line = rawLine.trim();
      if (line.isEmpty || !line.contains('://')) continue;
      final node = _parseSingleUri(
        line,
        id: '${subscriptionId}_uri_${seq++}',
        subscriptionId: subscriptionId,
      );
      if (node != null) {
        nodes.add(node);
      }
    }

    return nodes;
  }

  static Map<String, dynamic> _parseFlowMap(String body) {
    final kv = <String, dynamic>{};
    // Avoid splitting inside {...} nested maps if simple split
    var depth = 0;
    final parts = <String>[];
    var start = 0;
    for (var i = 0; i < body.length; i++) {
      final ch = body[i];
      if (ch == '{' || ch == '[') depth++;
      if (ch == '}' || ch == ']') depth = (depth - 1).clamp(0, 99);
      if (ch == ',' && depth == 0) {
        parts.add(body.substring(start, i));
        start = i + 1;
      }
    }
    parts.add(body.substring(start));

    for (final entry in parts) {
      final idx = entry.indexOf(':');
      if (idx <= 0) continue;
      final k = entry.substring(0, idx).trim();
      final rawVal = entry
          .substring(idx + 1)
          .trim()
          .replaceAll(RegExp(r'''^['"]|['"]$'''), '');
      if (rawVal == 'true') {
        kv[k] = true;
      } else if (rawVal == 'false') {
        kv[k] = false;
      } else if (rawVal.startsWith('{') && rawVal.endsWith('}')) {
        kv[k] = _parseFlowMap(rawVal.substring(1, rawVal.length - 1));
      } else {
        kv[k] = rawVal;
      }
    }
    return kv;
  }

  static List<ProxyNode> _parseClashBlockYamlNodes(
    String content, {
    required String subscriptionId,
    required int startSeq,
  }) {
    final lines = const LineSplitter().convert(content);
    var inProxies = false;
    var proxiesIndent = -1;
    var seq = startSeq;
    final result = <ProxyNode>[];
    Map<String, dynamic>? cur;
    String? curNestedKey;
    int? curNestedIndent;

    void flushCur() {
      if (cur == null) return;
      final server = '${cur!['server'] ?? ''}'.trim();
      final port = int.tryParse('${cur!['port'] ?? ''}') ?? 0;
      final typeStr = '${cur!['type'] ?? ''}'.trim();
      if (server.isNotEmpty && port > 0 && typeStr.isNotEmpty) {
        final name = '${cur!['name'] ?? ''}'.trim();
        result.add(
          ProxyNode(
            id: '${subscriptionId}_block_${seq++}',
            name: name.isNotEmpty ? name : '$server:$port',
            protocol: _mapTypeToken(typeStr),
            server: server,
            port: port,
            params: Map<String, dynamic>.from(cur!),
            subscriptionId: subscriptionId,
          ),
        );
      }
      cur = null;
      curNestedKey = null;
      curNestedIndent = null;
    }

    for (final rawLine in lines) {
      final stripped = rawLine.trim();
      if (stripped.isEmpty || stripped.startsWith('#')) continue;
      final indent = rawLine.length - rawLine.trimLeft().length;

      if (stripped == 'proxies:') {
        inProxies = true;
        proxiesIndent = indent;
        continue;
      }
      if (!inProxies) continue;

      if (indent <= proxiesIndent && !stripped.startsWith('-')) {
        flushCur();
        inProxies = false;
        continue;
      }

      if (stripped.startsWith('- ') && !stripped.startsWith('- {')) {
        flushCur();
        cur = <String, dynamic>{};
        final firstPair = stripped.substring(2).trim();
        final colon = firstPair.indexOf(':');
        if (colon > 0) {
          final k = firstPair.substring(0, colon).trim();
          final v = firstPair
              .substring(colon + 1)
              .trim()
              .replaceAll(RegExp(r'''^['"]|['"]$'''), '');
          cur![k] = v;
        }
        continue;
      }

      if (cur == null) continue;
      final colon = stripped.indexOf(':');
      if (colon > 0) {
        final k = stripped.substring(0, colon).trim();
        final v = stripped
            .substring(colon + 1)
            .trim()
            .replaceAll(RegExp(r'''^['"]|['"]$'''), '');
        final nestedKey = curNestedKey;
        final nestedIndent = curNestedIndent;
        if (nestedKey != null &&
            nestedIndent != null &&
            indent > nestedIndent) {
          final sub =
              (cur![nestedKey] as Map<String, dynamic>?) ??
              <String, dynamic>{};
          sub[k] = v == 'true' ? true : (v == 'false' ? false : v);
          cur![nestedKey] = sub;
        } else {
          curNestedKey = null;
          curNestedIndent = null;
          if (v.isEmpty) {
            curNestedKey = k;
            curNestedIndent = indent;
            cur![k] = <String, dynamic>{};
          } else {
            cur![k] = v == 'true' ? true : (v == 'false' ? false : v);
          }
        }
      }
    }
    flushCur();
    return result;
  }

  static ProxyProtocol _mapTypeToken(String? raw) {
    final t = raw?.toLowerCase().trim() ?? '';
    return switch (t) {
      'vmess' => ProxyProtocol.vmess,
      'vless' => ProxyProtocol.vless,
      'ss' || 'shadowsocks' => ProxyProtocol.ss,
      'trojan' => ProxyProtocol.trojan,
      'hysteria2' || 'hy2' => ProxyProtocol.hysteria2,
      'tuic' => ProxyProtocol.tuic,
      'socks' || 'socks5' => ProxyProtocol.socks5,
      'http' || 'https' => ProxyProtocol.http,
      'wireguard' || 'wg' => ProxyProtocol.wireguard,
      _ => ProxyProtocol.other,
    };
  }

  static ProxyNode? _parseSingleUri(
    String rawUri, {
    required String id,
    required String subscriptionId,
  }) {
    final lower = rawUri.toLowerCase();
    if (lower.startsWith('vmess://')) {
      final payload = _tryDecodeBase64Utf8(rawUri.substring(8));
      if (payload != null) {
        try {
          final m = (jsonDecode(payload) as Map).cast<String, dynamic>();
          final server = m['add']?.toString() ?? '';
          final port = int.tryParse('${m['port']}') ?? 443;
          if (server.isEmpty) return null;
          return ProxyNode(
            id: id,
            name: m['ps']?.toString().isNotEmpty == true
                ? m['ps'].toString()
                : '$server:$port',
            protocol: ProxyProtocol.vmess,
            server: server,
            port: port,
            rawUri: rawUri,
            params: m,
            subscriptionId: subscriptionId,
          );
        } catch (_) {}
      }
    }

    if (lower.startsWith('ss://')) {
      final withoutScheme = rawUri.substring(5);
      final hashIdx = withoutScheme.indexOf('#');
      final fragment = hashIdx >= 0
          ? Uri.decodeComponent(withoutScheme.substring(hashIdx + 1)).trim()
          : '';
      final mainPart = hashIdx >= 0
          ? withoutScheme.substring(0, hashIdx)
          : withoutScheme;
      // Legacy ss://base64(method:pass@host:port)
      if (!mainPart.contains('@')) {
        final decoded = _tryDecodeBase64Utf8(mainPart.split('?').first);
        if (decoded != null && decoded.contains('@')) {
          final atIdx = decoded.lastIndexOf('@');
          final userPart = decoded.substring(0, atIdx);
          final hostPart = decoded.substring(atIdx + 1);
          final hp = hostPart.split(':');
          final colonIdx = userPart.indexOf(':');
          if (hp.length >= 2 && colonIdx > 0) {
            final server = hp.sublist(0, hp.length - 1).join(':');
            final port = int.tryParse(hp.last) ?? 443;
            return ProxyNode(
              id: id,
              name: fragment.isNotEmpty ? fragment : '$server:$port',
              protocol: ProxyProtocol.ss,
              server: server,
              port: port,
              rawUri: rawUri,
              params: {
                'cipher': userPart.substring(0, colonIdx),
                'password': userPart.substring(colonIdx + 1),
              },
              subscriptionId: subscriptionId,
            );
          }
        }
      }
    }

    final uri = Uri.tryParse(rawUri);
    if (uri == null || uri.host.isEmpty) return null;
    final proto = _mapTypeToken(uri.scheme);
    if (proto == ProxyProtocol.other) return null;
    final fragment = Uri.decodeComponent(uri.fragment).trim();
    final port = uri.hasPort ? uri.port : 443;

    final params = Map<String, dynamic>.from(uri.queryParameters);
    if (uri.userInfo.isNotEmpty) {
      if (proto == ProxyProtocol.ss) {
        final decodedUser = _tryDecodeBase64Utf8(uri.userInfo);
        final effectiveUser =
            (decodedUser != null && decodedUser.contains(':'))
            ? decodedUser
            : Uri.decodeComponent(uri.userInfo);
        final idx = effectiveUser.indexOf(':');
        if (idx > 0) {
          params['cipher'] = effectiveUser.substring(0, idx);
          params['password'] = effectiveUser.substring(idx + 1);
        }
      } else if (proto == ProxyProtocol.vless || proto == ProxyProtocol.vmess) {
        params['uuid'] = Uri.decodeComponent(uri.userInfo);
      } else if (proto == ProxyProtocol.tuic) {
        final parts = Uri.decodeComponent(uri.userInfo).split(':');
        params['uuid'] = parts.first;
        if (parts.length > 1) params['password'] = parts.sublist(1).join(':');
      } else if (proto == ProxyProtocol.socks5 || proto == ProxyProtocol.http) {
        final parts = Uri.decodeComponent(uri.userInfo).split(':');
        params['username'] = parts.first;
        if (parts.length > 1) params['password'] = parts.sublist(1).join(':');
      } else {
        params['password'] = Uri.decodeComponent(uri.userInfo);
      }
    }

    return ProxyNode(
      id: id,
      name: fragment.isNotEmpty ? fragment : '${uri.host}:$port',
      protocol: proto,
      server: uri.host,
      port: port,
      rawUri: rawUri,
      params: params,
      subscriptionId: subscriptionId,
    );
  }

  static String? _tryDecodeBase64Utf8(String input) {
    try {
      final cleaned = input.replaceAll(RegExp(r'\s+'), '');
      final pad = (4 - cleaned.length % 4) % 4;
      final normalized = cleaned.replaceAll('-', '+').replaceAll('_', '/') +
          ('=' * pad);
      return utf8.decode(base64Decode(normalized));
    } catch (_) {
      return null;
    }
  }

  Future<void> toggleNodeWhitelist(String nodeId) async {
    final nextNodes = config.value.nodes
        .map((n) => n.id == nodeId ? n.copyWith(whitelisted: !n.whitelisted) : n)
        .toList();
    var nextCfg = config.value.copyWith(nodes: nextNodes);
    final selected = nextCfg.activeNode;
    if (selected != null) {
      nextCfg = nextCfg.copyWith(activeNodeId: selected.id);
    }
    await _saveConfig(nextCfg);
  }

  Future<void> selectNode(String nodeId) async {
    await _saveConfig(config.value.copyWith(activeNodeId: nodeId));
    if (isRunning.value) {
      final matches = config.value.nodes.where((n) => n.id == nodeId);
      final node = matches.isEmpty ? null : matches.first;
      if (node != null && config.value.activeCore.usesMihomoEngine) {
        final switched = await switchControllerGroupProxy('PROXY', node.name);
        if (switched) return;
      }
      await _writeRuntimeConfigFile(
        mixedPort: runtimeMixedPort.value,
        socksPort: runtimeSocksPort.value,
        controllerPort: runtimeControllerPort.value,
        dnsPort: runtimeDnsPort.value,
      );
    }
  }

  Future<void> deleteNode(String nodeId) async {
    final nextNodes = config.value.nodes.where((n) => n.id != nodeId).toList();
    final nextActive = config.value.activeNodeId == nodeId
        ? (nextNodes.isNotEmpty ? nextNodes.first.id : null)
        : config.value.activeNodeId;
    await _saveConfig(
      config.value.copyWith(
        nodes: nextNodes,
        activeNodeId: nextActive,
        clearActiveNodeId: nextActive == null,
      ),
    );
  }

  Future<void> addOrToggleRule(ProxyRule rule) async {
    final rules = List<ProxyRule>.from(config.value.rules);
    final idx = rules.indexWhere((r) => r.id == rule.id);
    if (idx >= 0) {
      rules[idx] = rule;
    } else {
      rules.insert(0, rule);
    }
    await updateConfig((c) => c.copyWith(rules: rules));
  }

  Future<void> moveRule(String id, int delta) async {
    final rules = List<ProxyRule>.from(config.value.rules);
    final idx = rules.indexWhere((r) => r.id == id);
    if (idx < 0) return;
    final nextIdx = (idx + delta).clamp(0, rules.length - 1);
    if (nextIdx == idx) return;
    final item = rules.removeAt(idx);
    rules.insert(nextIdx, item);
    await updateConfig((c) => c.copyWith(rules: rules));
  }

  Future<void> removeRule(String id) async {
    final rules = config.value.rules.where((r) => r.id != id).toList();
    await updateConfig((c) => c.copyWith(rules: rules));
  }

  Future<void> applyRulePreset(String presetKey) async {
    final existing = List<ProxyRule>.from(config.value.rules);
    void upsertAll(List<ProxyRule> batch) {
      for (final r in batch.reversed) {
        final idx = existing.indexWhere(
          (e) => e.id == r.id || (e.type == r.type && e.pattern == r.pattern),
        );
        if (idx >= 0) {
          existing[idx] = r;
        } else {
          existing.insert(0, r);
        }
      }
    }

    switch (presetKey) {
      case 'reset':
        await updateConfig((c) => c.copyWith(rules: AgentProxyConfig.defaultRules));
        return;
      case 'ai_pack':
        upsertAll(const [
          ProxyRule(
            id: 'preset_ai_openai',
            type: ProxyRuleType.domainSuffix,
            pattern: 'openai.com',
            target: ProxyRuleTarget.proxy,
            comment: 'OpenAI',
          ),
          ProxyRule(
            id: 'preset_ai_chatgpt',
            type: ProxyRuleType.domainSuffix,
            pattern: 'chatgpt.com',
            target: ProxyRuleTarget.proxy,
            comment: 'ChatGPT',
          ),
          ProxyRule(
            id: 'preset_ai_claude',
            type: ProxyRuleType.domainSuffix,
            pattern: 'claude.ai',
            target: ProxyRuleTarget.proxy,
            comment: 'Claude',
          ),
          ProxyRule(
            id: 'preset_ai_gemini',
            type: ProxyRuleType.domainSuffix,
            pattern: 'gemini.google.com',
            target: ProxyRuleTarget.proxy,
            comment: 'Gemini',
          ),
          ProxyRule(
            id: 'preset_ai_huggingface',
            type: ProxyRuleType.domainSuffix,
            pattern: 'huggingface.co',
            target: ProxyRuleTarget.proxy,
            comment: 'HuggingFace',
          ),
        ]);
      case 'cn_geo_direct':
        upsertAll(const [
          ProxyRule(
            id: 'preset_geosite_cn',
            type: ProxyRuleType.geosite,
            pattern: 'cn',
            target: ProxyRuleTarget.direct,
            comment: '大陆网站直连',
          ),
          ProxyRule(
            id: 'preset_geoip_cn',
            type: ProxyRuleType.geoip,
            pattern: 'CN',
            target: ProxyRuleTarget.direct,
            noResolve: true,
            comment: '大陆 IP 段直连',
          ),
        ]);
      case 'ads_block':
        upsertAll(const [
          ProxyRule(
            id: 'preset_geosite_ads',
            type: ProxyRuleType.geosite,
            pattern: 'category-ads-all',
            target: ProxyRuleTarget.reject,
            comment: '拦截广告追踪域名',
          ),
        ]);
    }
    await updateConfig((c) => c.copyWith(rules: existing));
  }

  Future<void> addOrToggleRuleProvider(ProxyRuleProvider rp) async {
    final list = List<ProxyRuleProvider>.from(config.value.ruleProviders);
    final idx = list.indexWhere((e) => e.id == rp.id);
    if (idx >= 0) {
      list[idx] = rp;
    } else {
      list.add(rp);
    }
    await updateConfig((c) => c.copyWith(ruleProviders: list));
  }

  Future<void> removeRuleProvider(String id) async {
    final list =
        config.value.ruleProviders.where((e) => e.id != id).toList();
    await updateConfig((c) => c.copyWith(ruleProviders: list));
  }

  Future<void> addBypassDomain(String domain) async {
    final cleaned = domain.trim();
    if (cleaned.isEmpty) return;
    final set = List<String>.from(config.value.bypassDomains);
    if (!set.contains(cleaned)) {
      set.add(cleaned);
      await updateConfig((c) => c.copyWith(bypassDomains: set));
    }
  }

  Future<void> removeBypassDomain(String domain) async {
    final next = config.value.bypassDomains.where((d) => d != domain).toList();
    await updateConfig((c) => c.copyWith(bypassDomains: next));
  }

  Future<int?> testNodeLatency(String nodeId) async {
    final idx = config.value.nodes.indexWhere((n) => n.id == nodeId);
    if (idx < 0) return null;
    final node = config.value.nodes[idx];
    int? ms;
    if (testLatencyOverride != null) {
      ms = await testLatencyOverride!(node);
    } else if (isRunning.value && config.value.activeCore.usesMihomoEngine) {
      ms = await testControllerNodeDelay(node.name);
      ms ??= await _tcpPing(node.server, node.port);
    } else {
      ms = await _tcpPing(node.server, node.port);
    }
    final nextNodes = List<ProxyNode>.from(config.value.nodes);
    if (idx < nextNodes.length) {
      nextNodes[idx] = node.copyWith(latencyMs: ms);
      await _saveConfig(config.value.copyWith(nodes: nextNodes));
    }
    return ms;
  }

  static Future<int> _tcpPing(String host, int port) async {
    final sw = Stopwatch()..start();
    try {
      final socket = await Socket.connect(
        host,
        port,
        timeout: const Duration(seconds: 4),
      );
      sw.stop();
      await socket.close();
      return sw.elapsedMilliseconds.clamp(1, 9999);
    } catch (_) {
      return -1;
    }
  }

  Future<void> testAllLatencies() async {
    final ids = config.value.nodes.map((e) => e.id).toList();
    for (final id in ids) {
      await testNodeLatency(id);
    }
  }

  /// 生成与当前所选开源内核匹配的高级完整配置（Mihomo/FlClash YAML · sing-box/NekoBox JSON · Xray JSON）
  String generateCoreConfigContent([
    ProxyCoreKind? coreOverride,
    int? mixedPortOverride,
    int? socksPortOverride,
    int? controllerPortOverride,
    int? dnsPortOverride,
  ]) {
    final cfg = config.value;
    final core = coreOverride ?? cfg.activeCore;
    final effMixed = mixedPortOverride ?? effectiveMixedPort;
    final effSocks = socksPortOverride ?? effectiveSocksPort;
    final effCtrl = controllerPortOverride ?? effectiveControllerPort;
    final effDns = dnsPortOverride ?? effectiveDnsPort;
    final pool = cfg.effectiveSelectableNodes;
    final selected = cfg.activeNode;
    final activeRules = cfg.rules.where((r) => r.enabled).toList();
    final dns = cfg.dns;
    final adv = cfg.advanced;

    if (core.usesMihomoEngine) {
      final buf = StringBuffer()
        ..writeln('# Generated by PiliPlus AI Agent Proxy (${core.label})')
        ..writeln('mixed-port: $effMixed')
        ..writeln('socks-port: $effSocks')
        ..writeln('allow-lan: ${cfg.allowLan}')
        ..writeln('mode: ${cfg.routingMode.name}')
        ..writeln('log-level: info')
        ..writeln('ipv6: ${adv.ipv6}')
        ..writeln('unified-delay: ${adv.unifiedDelay}')
        ..writeln('tcp-concurrent: ${adv.tcpConcurrent}')
        ..writeln('find-process-mode: ${adv.findProcessMode}')
        ..writeln('keep-alive-interval: ${adv.keepAliveInterval}')
        ..writeln('global-client-fingerprint: ${adv.globalClientFingerprint}')
        ..writeln('external-controller: 127.0.0.1:$effCtrl');
      if (adv.controllerSecret.trim().isNotEmpty) {
        buf.writeln('secret: "${adv.controllerSecret.trim()}"');
      }
      buf
        ..writeln('skip-auth-prefixes: ["127.0.0.1/8", "::1/128"]')
        ..writeln('geodata-mode: ${adv.geoDataMode}')
        ..writeln('geo-auto-update: ${adv.geoAutoUpdate}')
        ..writeln('geo-update-interval: ${adv.geoUpdateIntervalHours}')
        ..writeln('geox-url:')
        ..writeln(
          '  geoip: "${cfg.githubMirror.rewriteUrl('https://github.com/MetaCubeX/meta-rules-dat/releases/download/latest/geoip.dat', customPrefix: cfg.customGithubMirrorPrefix)}"',
        )
        ..writeln(
          '  geosite: "${cfg.githubMirror.rewriteUrl('https://github.com/MetaCubeX/meta-rules-dat/releases/download/latest/geosite.dat', customPrefix: cfg.customGithubMirrorPrefix)}"',
        )
        ..writeln(
          '  mmdb: "${cfg.githubMirror.rewriteUrl('https://github.com/MetaCubeX/meta-rules-dat/releases/download/latest/country.mmdb', customPrefix: cfg.customGithubMirrorPrefix)}"',
        );

      if (adv.snifferEnabled) {
        buf
          ..writeln('sniffer:')
          ..writeln('  enable: true')
          ..writeln('  parse-pure-ip: ${adv.sniffParsePureIp}')
          ..writeln('  sniff:')
          ..writeln('    HTTP:')
          ..writeln('      ports: [80, 8080-8880]')
          ..writeln('      override-destination: true')
          ..writeln('    TLS:')
          ..writeln('      ports: [443, 8443]')
          ..writeln('    QUIC:')
          ..writeln('      ports: [443, 8443]');
      }

      buf
        ..writeln('dns:')
        ..writeln('  enable: ${dns.enable}')
        ..writeln('  listen: 127.0.0.1:$effDns')
        ..writeln('  ipv6: ${dns.ipv6}')
        ..writeln('  enhanced-mode: ${dns.enhancedMode.yamlToken}')
        ..writeln('  fake-ip-range: ${dns.fakeIpRange}')
        ..writeln('  respect-rules: ${dns.respectRules}')
        ..writeln('  prefer-h3: ${dns.preferH3}')
        ..writeln('  use-hosts: ${dns.useHosts}')
        ..writeln('  use-system-hosts: ${dns.useSystemHosts}');
      if (dns.fakeIpFilter.isNotEmpty) {
        buf.writeln('  fake-ip-filter:');
        for (final f in dns.fakeIpFilter) {
          buf.writeln('    - "$f"');
        }
      }
      if (dns.defaultNameserver.isNotEmpty) {
        buf.writeln('  default-nameserver:');
        for (final d in dns.defaultNameserver) {
          buf.writeln('    - "$d"');
        }
      }
      if (dns.nameserver.isNotEmpty) {
        buf.writeln('  nameserver:');
        for (final d in dns.nameserver) {
          buf.writeln('    - "$d"');
        }
      }
      if (dns.proxyServerNameserver.isNotEmpty) {
        buf.writeln('  proxy-server-nameserver:');
        for (final d in dns.proxyServerNameserver) {
          buf.writeln('    - "$d"');
        }
      }
      if (dns.fallback.isNotEmpty) {
        buf
          ..writeln('  fallback:');
        for (final d in dns.fallback) {
          buf.writeln('    - "$d"');
        }
        buf
          ..writeln('  fallback-filter:')
          ..writeln('    geoip: ${dns.fallbackGeoip}')
          ..writeln('    geoip-code: ${dns.fallbackGeoipCode}');
        if (dns.fallbackIpCidr.isNotEmpty) {
          buf.writeln('    ipcidr:');
          for (final c in dns.fallbackIpCidr) {
            buf.writeln('      - "$c"');
          }
        }
      }
      if (dns.nameserverPolicy.isNotEmpty) {
        buf.writeln('  nameserver-policy:');
        for (final e in dns.nameserverPolicy.entries) {
          buf.writeln('    "${e.key}": "${e.value}"');
        }
      }

      if (cfg.effectiveIsolationMode == ProxyIsolationMode.systemTun) {
        buf
          ..writeln('tun:')
          ..writeln('  enable: true')
          ..writeln('  stack: ${cfg.tunStack}')
          ..writeln('  dns-hijack: ["any:53", "tcp://any:53"]')
          ..writeln('  auto-route: true')
          ..writeln('  auto-detect-interface: true')
          ..writeln('  route-exclude-address:');
        for (final b in cfg.bypassDomains) {
          if (b.contains('/')) {
            buf.writeln('    - "$b"');
          }
        }
      }

      buf.writeln('proxies:');
      if (pool.isEmpty) {
        buf.writeln('  []');
      } else {
        for (final n in pool) {
          _writeMihomoProxyYaml(buf, n, adv);
        }
      }

      buf
        ..writeln('proxy-groups:')
        ..writeln('  - name: PROXY')
        ..writeln('    type: select')
        ..writeln('    proxies:');
      if (adv.enableAutoGroup && pool.isNotEmpty) {
        buf.writeln('      - AUTO');
      }
      if (adv.enableFallbackGroup && pool.isNotEmpty) {
        buf.writeln('      - FALLBACK');
      }
      if (selected != null) {
        buf.writeln('      - ${_yamlQuoted(selected.name)}');
      }
      for (final n in pool) {
        if (n.id != selected?.id) {
          buf.writeln('      - ${_yamlQuoted(n.name)}');
        }
      }
      buf.writeln('      - DIRECT');

      if (adv.enableAutoGroup && pool.isNotEmpty) {
        buf
          ..writeln('  - name: AUTO')
          ..writeln('    type: url-test')
          ..writeln('    url: "${adv.latencyTestUrl}"')
          ..writeln('    interval: ${adv.urlTestIntervalSec}')
          ..writeln('    tolerance: ${adv.urlTestToleranceMs}')
          ..writeln('    proxies:');
        for (final n in pool) {
          buf.writeln('      - ${_yamlQuoted(n.name)}');
        }
      }

      if (adv.enableFallbackGroup && pool.isNotEmpty) {
        buf
          ..writeln('  - name: FALLBACK')
          ..writeln('    type: fallback')
          ..writeln('    url: "${adv.latencyTestUrl}"')
          ..writeln('    interval: ${adv.urlTestIntervalSec}')
          ..writeln('    proxies:');
        for (final n in pool) {
          buf.writeln('      - ${_yamlQuoted(n.name)}');
        }
      }

      final enabledProviders =
          cfg.ruleProviders.where((p) => p.enabled).toList();
      if (enabledProviders.isNotEmpty) {
        buf.writeln('rule-providers:');
        for (final rp in enabledProviders) {
          final rpUrl = cfg.githubMirror.rewriteUrl(
            rp.url,
            customPrefix: cfg.customGithubMirrorPrefix,
          );
          buf
            ..writeln('  ${rp.name}:')
            ..writeln('    type: http')
            ..writeln('    behavior: ${rp.behavior}')
            ..writeln('    format: ${rp.format}')
            ..writeln('    url: "$rpUrl"')
            ..writeln('    path: ./ruleset/${rp.name}.${rp.format}')
            ..writeln('    interval: ${rp.intervalSeconds}');
        }
      }

      buf.writeln('rules:');
      for (final b in cfg.bypassDomains) {
        if (b.contains('/')) {
          buf.writeln('  - IP-CIDR,$b,DIRECT,no-resolve');
        } else {
          final cleanDom = b.replaceFirst('*.', '');
          buf.writeln('  - DOMAIN-SUFFIX,$cleanDom,DIRECT');
        }
      }
      for (final r in activeRules) {
        buf.writeln('  - ${r.toClashRuleLine()}');
      }
      for (final rp in enabledProviders) {
        final target = rp.name.contains('reject') ? 'REJECT' : (rp.name.contains('cn') ? 'DIRECT' : 'PROXY');
        buf.writeln('  - RULE-SET,${rp.name},$target');
      }
      buf.writeln(
        cfg.routingMode == ProxyRoutingMode.direct
            ? '  - MATCH,DIRECT'
            : '  - MATCH,${cfg.activeGroupName}',
      );

      if (adv.configOverrideText.trim().isNotEmpty) {
        buf
          ..writeln('# --- Custom Override ---')
          ..writeln(adv.configOverrideText.trim());
      }
      return buf.toString();
    }

    if (core.usesSingBoxEngine) {
      final singRules = <Map<String, dynamic>>[
        {'protocol': 'dns', 'action': 'hijack-dns'},
      ];
      for (final b in cfg.bypassDomains) {
        if (b.contains('/')) {
          singRules.add({'ip_cidr': [b], 'outbound': 'direct'});
        } else {
          singRules.add({
            'domain_suffix': [b.replaceFirst('*.', '')],
            'outbound': 'direct',
          });
        }
      }
      for (final r in activeRules) {
        final out = switch (r.target) {
          ProxyRuleTarget.proxy => 'proxy',
          ProxyRuleTarget.auto => 'auto',
          ProxyRuleTarget.fallback => 'proxy',
          ProxyRuleTarget.direct => 'direct',
          ProxyRuleTarget.reject => 'block',
        };
        switch (r.type) {
          case ProxyRuleType.domainSuffix:
            singRules.add({'domain_suffix': [r.pattern], 'outbound': out});
          case ProxyRuleType.domainKeyword:
            singRules.add({'domain_keyword': [r.pattern], 'outbound': out});
          case ProxyRuleType.domain:
            singRules.add({'domain': [r.pattern], 'outbound': out});
          case ProxyRuleType.domainRegex:
            singRules.add({'domain_regex': [r.pattern], 'outbound': out});
          case ProxyRuleType.geosite:
            singRules.add({'rule_set': ['geosite-${r.pattern}'], 'outbound': out});
          case ProxyRuleType.geoip:
            singRules.add({'rule_set': ['geoip-${r.pattern.toLowerCase()}'], 'outbound': out});
          case ProxyRuleType.ipCidr || ProxyRuleType.ipCidr6:
            singRules.add({'ip_cidr': [r.pattern], 'outbound': out});
          case ProxyRuleType.dstPort:
            final pNum = int.tryParse(r.pattern);
            if (pNum != null) singRules.add({'port': [pNum], 'outbound': out});
          case ProxyRuleType.srcPort:
            final pNum = int.tryParse(r.pattern);
            if (pNum != null) singRules.add({'source_port': [pNum], 'outbound': out});
          case ProxyRuleType.processName:
            singRules.add({'process_name': [r.pattern], 'outbound': out});
          case ProxyRuleType.ruleSet:
            singRules.add({'rule_set': [r.pattern], 'outbound': out});
        }
      }

      final nodeTags = pool.map((n) => n.name).toList();
      final outbounds = <Map<String, dynamic>>[
        if (pool.isNotEmpty) ...[
          {
            'type': 'selector',
            'tag': 'proxy',
            'outbounds': [
              if (adv.enableAutoGroup) 'auto',
              ...nodeTags,
              'direct',
            ],
            'default': selected?.name ?? nodeTags.first,
          },
          if (adv.enableAutoGroup)
            {
              'type': 'urltest',
              'tag': 'auto',
              'outbounds': nodeTags,
              'url': adv.latencyTestUrl,
              'interval': '${adv.urlTestIntervalSec}s',
              'tolerance': adv.urlTestToleranceMs,
            },
          for (final n in pool) _buildSingBoxNodeOutbound(n, adv),
        ] else
          {'type': 'direct', 'tag': 'proxy'},
        {'type': 'direct', 'tag': 'direct'},
        {'type': 'block', 'tag': 'block'},
        {'type': 'dns', 'tag': 'dns-out'},
      ];

      final doc = <String, dynamic>{
        'log': {'level': 'info', 'timestamp': true},
        'experimental': {
          'clash_api': {
            'external_controller': '127.0.0.1:$effCtrl',
            if (adv.controllerSecret.trim().isNotEmpty)
              'secret': adv.controllerSecret.trim(),
          },
        },
        if (dns.enable)
          'dns': {
            'servers': [
              {
                'tag': 'remote-dns',
                'address': dns.fallback.firstOrNull ?? 'https://dns.google/dns-query',
                'detour': 'proxy',
              },
              {
                'tag': 'local-dns',
                'address': dns.nameserver.firstOrNull ?? 'https://dns.alidns.com/dns-query',
                'detour': 'direct',
              },
              if (dns.enhancedMode == ProxyDnsEnhancedMode.fakeIp)
                {
                  'tag': 'fakeip',
                  'address': 'fakeip',
                },
            ],
            'rules': [
              {'outbound': 'any', 'server': 'local-dns'},
              if (dns.enhancedMode == ProxyDnsEnhancedMode.fakeIp)
                {
                  'query_type': ['A', 'AAAA'],
                  'server': 'fakeip',
                },
            ],
            if (dns.enhancedMode == ProxyDnsEnhancedMode.fakeIp)
              'fakeip': {
                'enabled': true,
                'inet4_range': dns.fakeIpRange,
              },
            'strategy': dns.ipv6 ? 'prefer_ipv6' : 'ipv4_only',
            'independent_cache': true,
          },
        'inbounds': [
          {
            'type': 'mixed',
            'tag': 'mixed-in',
            'listen': cfg.allowLan ? '0.0.0.0' : '127.0.0.1',
            'listen_port': effMixed,
            'sniff': adv.snifferEnabled,
            'sniff_override_destination': adv.snifferEnabled,
          },
          if (cfg.effectiveIsolationMode == ProxyIsolationMode.systemTun)
            {
              'type': 'tun',
              'tag': 'tun-in',
              'address': ['172.19.0.1/30'],
              'stack': cfg.tunStack,
              'auto_route': true,
              'strict_route': true,
              'sniff': adv.snifferEnabled,
            },
        ],
        'outbounds': outbounds,
        'route': {
          'rules': singRules,
          'final': cfg.routingMode == ProxyRoutingMode.direct ? 'direct' : 'proxy',
          'auto_detect_interface': true,
        },
      };
      return const JsonEncoder.withIndent('  ').convert(doc);
    }

    // Xray-core JSON
    final xrayDoc = {
      'log': {'loglevel': 'warning'},
      if (dns.enable)
        'dns': {
          'servers': [
            ...dns.nameserver,
            ...dns.fallback,
            ...dns.defaultNameserver,
          ],
        },
      'inbounds': [
        {
          'port': effMixed,
          'listen': cfg.allowLan ? '0.0.0.0' : '127.0.0.1',
          'protocol': 'http',
          if (adv.snifferEnabled)
            'sniffing': {
              'enabled': true,
              'destOverride': ['http', 'tls', 'quic'],
            },
        },
        {
          'port': effSocks,
          'listen': cfg.allowLan ? '0.0.0.0' : '127.0.0.1',
          'protocol': 'socks',
          'settings': {'udp': true},
        },
      ],
      'outbounds': [
        selected != null
            ? _buildXrayNodeOutbound(selected, adv)
            : {'tag': 'proxy', 'protocol': 'freedom'},
        {'tag': 'direct', 'protocol': 'freedom'},
        {'tag': 'block', 'protocol': 'blackhole'},
      ],
      'routing': {
        'domainStrategy': 'IPIfNonMatch',
        'rules': [
          for (final r in activeRules)
            {
              'type': 'field',
              if (r.type == ProxyRuleType.ipCidr || r.type == ProxyRuleType.ipCidr6)
                'ip': [r.pattern]
              else
                'domain': [
                  r.type == ProxyRuleType.domainSuffix
                      ? 'domain:${r.pattern}'
                      : (r.type == ProxyRuleType.domain
                            ? 'full:${r.pattern}'
                            : r.pattern),
                ],
              'outboundTag': r.target == ProxyRuleTarget.reject
                  ? 'block'
                  : (r.target == ProxyRuleTarget.direct ? 'direct' : 'proxy'),
            },
        ],
      },
    };
    return const JsonEncoder.withIndent('  ').convert(xrayDoc);
  }

  static String _yamlQuoted(String s) =>
      '"${s.replaceAll('\\', '\\\\').replaceAll('"', '\\"')}"';

  static void _writeMihomoProxyYaml(
    StringBuffer buf,
    ProxyNode n,
    ProxyAdvancedConfig adv,
  ) {
    final pMap = n.params;
    final typeName = switch (n.protocol) {
      ProxyProtocol.hysteria2 => 'hysteria2',
      ProxyProtocol.socks5 => 'socks5',
      ProxyProtocol.wireguard => 'wireguard',
      _ => n.protocol.name,
    };
    final fields = <String>[
      'name: ${_yamlQuoted(n.name)}',
      'type: $typeName',
      'server: ${n.server}',
      'port: ${n.port}',
      'udp: ${pMap['udp'] ?? true}',
    ];

    String? strParam(List<String> keys) {
      for (final k in keys) {
        final v = pMap[k]?.toString().trim();
        if (v != null && v.isNotEmpty) return v;
      }
      return null;
    }

    bool boolParam(List<String> keys, {bool defaultVal = false}) {
      for (final k in keys) {
        final raw = pMap[k];
        if (raw is bool) return raw;
        final s = raw?.toString().toLowerCase();
        if (s == 'true' || s == '1') return true;
        if (s == 'false' || s == '0') return false;
      }
      return defaultVal;
    }

    switch (n.protocol) {
      case ProxyProtocol.vless:
        final uuid = strParam(['uuid', 'id']) ?? '';
        if (uuid.isNotEmpty) fields.add('uuid: ${_yamlQuoted(uuid)}');
        final flow = strParam(['flow']);
        if (flow != null) fields.add('flow: ${_yamlQuoted(flow)}');
      case ProxyProtocol.vmess:
        final uuid = strParam(['uuid', 'id']) ?? '';
        if (uuid.isNotEmpty) fields.add('uuid: ${_yamlQuoted(uuid)}');
        final aid = int.tryParse(strParam(['alterId', 'aid']) ?? '') ?? 0;
        fields.add('alterId: $aid');
        fields.add('cipher: ${strParam(['cipher', 'scy']) ?? 'auto'}');
      case ProxyProtocol.trojan:
      case ProxyProtocol.hysteria2:
        final pw = strParam(['password', 'auth']) ?? '';
        if (pw.isNotEmpty) fields.add('password: ${_yamlQuoted(pw)}');
        if (n.protocol == ProxyProtocol.hysteria2) {
          final obfs = strParam(['obfs']);
          if (obfs != null && obfs != 'none') {
            fields.add('obfs: $obfs');
            final opw = strParam(['obfs-password']);
            if (opw != null) fields.add('obfs-password: ${_yamlQuoted(opw)}');
          }
        }
      case ProxyProtocol.ss:
        final cipher = strParam(['cipher', 'method']) ?? 'aes-128-gcm';
        final pw = strParam(['password']) ?? '';
        fields.add('cipher: ${_yamlQuoted(cipher)}');
        if (pw.isNotEmpty) fields.add('password: ${_yamlQuoted(pw)}');
      case ProxyProtocol.tuic:
        final uuid = strParam(['uuid']) ?? '';
        final pw = strParam(['password']) ?? '';
        if (uuid.isNotEmpty) fields.add('uuid: ${_yamlQuoted(uuid)}');
        if (pw.isNotEmpty) fields.add('password: ${_yamlQuoted(pw)}');
        fields.add(
          'congestion-controller: ${strParam(['congestion_control', 'congestion-controller']) ?? 'bbr'}',
        );
        fields.add(
          'udp-relay-mode: ${strParam(['udp_relay_mode', 'udp-relay-mode']) ?? 'native'}',
        );
      case ProxyProtocol.socks5:
      case ProxyProtocol.http:
        final u = strParam(['username', 'user']);
        final pw = strParam(['password']);
        if (u != null) fields.add('username: ${_yamlQuoted(u)}');
        if (pw != null) fields.add('password: ${_yamlQuoted(pw)}');
      case ProxyProtocol.wireguard:
      case ProxyProtocol.other:
        break;
    }

    final sec = strParam(['security', 'tls'])?.toLowerCase() ?? '';
    final enableTls = sec == 'tls' ||
        sec == 'reality' ||
        boolParam(['tls']) ||
        n.protocol == ProxyProtocol.trojan ||
        n.protocol == ProxyProtocol.hysteria2 ||
        n.protocol == ProxyProtocol.tuic;
    if (enableTls &&
        n.protocol != ProxyProtocol.socks5 &&
        n.protocol != ProxyProtocol.http) {
      fields.add('tls: true');
      final sni = strParam(['sni', 'servername', 'host']);
      if (sni != null) {
        fields.add(
          n.protocol == ProxyProtocol.hysteria2 ||
                  n.protocol == ProxyProtocol.trojan ||
                  n.protocol == ProxyProtocol.tuic
              ? 'sni: ${_yamlQuoted(sni)}'
              : 'servername: ${_yamlQuoted(sni)}',
        );
      }
      if (adv.globalSkipCertVerify ||
          boolParam(['skip-cert-verify', 'allowInsecure', 'insecure'])) {
        fields.add('skip-cert-verify: true');
      }
      final fp = strParam(['fp', 'client-fingerprint']) ?? adv.globalClientFingerprint;
      if (fp.isNotEmpty) fields.add('client-fingerprint: ${_yamlQuoted(fp)}');
      final alpn = strParam(['alpn']);
      if (alpn != null) {
        final list = alpn
            .split(',')
            .map((e) => _yamlQuoted(e.trim()))
            .where((e) => e != '""')
            .join(', ');
        if (list.isNotEmpty) fields.add('alpn: [$list]');
      }
    }

    if (sec == 'reality' || pMap['reality-opts'] is Map || strParam(['pbk']) != null) {
      final ro = pMap['reality-opts'] is Map
          ? (pMap['reality-opts'] as Map).cast<String, dynamic>()
          : const <String, dynamic>{};
      final pbk = strParam(['pbk']) ?? ro['public-key']?.toString() ?? '';
      final sid = strParam(['sid']) ?? ro['short-id']?.toString() ?? '';
      if (pbk.isNotEmpty) {
        fields.add(
          'reality-opts: {public-key: ${_yamlQuoted(pbk)}${sid.isNotEmpty ? ', short-id: ${_yamlQuoted(sid)}' : ''}}',
        );
      }
    }

    final net = strParam(['network', 'type', 'net'])?.toLowerCase();
    if (net == 'ws') {
      final wo = pMap['ws-opts'] is Map
          ? (pMap['ws-opts'] as Map).cast<String, dynamic>()
          : const <String, dynamic>{};
      final path = strParam(['path']) ?? wo['path']?.toString() ?? '/';
      final hostHeader = strParam(['host']) ?? '';
      fields.add('network: ws');
      fields.add(
        'ws-opts: {path: ${_yamlQuoted(path)}${hostHeader.isNotEmpty ? ', headers: {Host: ${_yamlQuoted(hostHeader)}}' : ''}}',
      );
    } else if (net == 'grpc') {
      final go = pMap['grpc-opts'] is Map
          ? (pMap['grpc-opts'] as Map).cast<String, dynamic>()
          : const <String, dynamic>{};
      final svc =
          strParam(['serviceName', 'service-name']) ??
          go['grpc-service-name']?.toString() ??
          '';
      fields.add('network: grpc');
      if (svc.isNotEmpty) {
        fields.add('grpc-opts: {grpc-service-name: ${_yamlQuoted(svc)}}');
      }
    }

    buf.writeln('  - {${fields.join(', ')}}');
  }

  static Map<String, dynamic> _buildSingBoxNodeOutbound(
    ProxyNode n,
    ProxyAdvancedConfig adv,
  ) {
    final pMap = n.params;
    String? strParam(List<String> keys) {
      for (final k in keys) {
        final v = pMap[k]?.toString().trim();
        if (v != null && v.isNotEmpty) return v;
      }
      return null;
    }

    final typeName = switch (n.protocol) {
      ProxyProtocol.socks5 => 'socks',
      ProxyProtocol.ss => 'shadowsocks',
      ProxyProtocol.hysteria2 => 'hysteria2',
      _ => n.protocol.name,
    };
    final out = <String, dynamic>{
      'type': typeName,
      'tag': n.name,
      'server': n.server,
      'server_port': n.port,
    };
    final uuid = strParam(['uuid', 'id']);
    final password = strParam(['password', 'auth']);
    final cipher = strParam(['cipher', 'method']);
    if (uuid != null) out['uuid'] = uuid;
    if (password != null) out['password'] = password;
    if (cipher != null) out['method'] = cipher;
    final flow = strParam(['flow']);
    if (flow != null) out['flow'] = flow;

    final sec = strParam(['security', 'tls'])?.toLowerCase() ?? '';
    if (sec == 'tls' ||
        sec == 'reality' ||
        n.protocol == ProxyProtocol.trojan ||
        n.protocol == ProxyProtocol.hysteria2 ||
        n.protocol == ProxyProtocol.tuic) {
      final pbk = strParam(['pbk']);
      final sid = strParam(['sid']) ?? '';
      out['tls'] = {
        'enabled': true,
        if (strParam(['sni', 'servername', 'host']) != null)
          'server_name': strParam(['sni', 'servername', 'host']),
        if (adv.globalSkipCertVerify) 'insecure': true,
        if (sec == 'reality' && pbk != null)
          'reality': {'enabled': true, 'public_key': pbk, 'short_id': sid},
      };
    }

    final net = strParam(['network', 'type', 'net'])?.toLowerCase();
    if (net == 'ws') {
      out['transport'] = {
        'type': 'ws',
        'path': strParam(['path']) ?? '/',
        if (strParam(['host']) != null)
          'headers': {'Host': strParam(['host'])},
      };
    } else if (net == 'grpc') {
      out['transport'] = {
        'type': 'grpc',
        'service_name': strParam(['serviceName', 'service-name']) ?? '',
      };
    }
    return out;
  }

  static Map<String, dynamic> _buildXrayNodeOutbound(
    ProxyNode n,
    ProxyAdvancedConfig adv,
  ) {
    final pMap = n.params;
    final uuid = pMap['uuid']?.toString() ?? pMap['id']?.toString() ?? '';
    final pw = pMap['password']?.toString() ?? '';
    final sec = pMap['security']?.toString().toLowerCase() ?? '';
    final net = pMap['type']?.toString().toLowerCase() ??
        pMap['network']?.toString().toLowerCase() ??
        'tcp';
    return {
      'tag': 'proxy',
      'protocol': n.protocol == ProxyProtocol.socks5
          ? 'socks'
          : (n.protocol == ProxyProtocol.ss ? 'shadowsocks' : n.protocol.name),
      'settings': {
        if (n.protocol == ProxyProtocol.vless || n.protocol == ProxyProtocol.vmess)
          'vnext': [
            {
              'address': n.server,
              'port': n.port,
              'users': [
                {
                  'id': uuid,
                  if (n.protocol == ProxyProtocol.vless) 'encryption': 'none',
                  if (pMap['flow'] != null) 'flow': '${pMap['flow']}',
                },
              ],
            },
          ]
        else
          'servers': [
            {
              'address': n.server,
              'port': n.port,
              if (pw.isNotEmpty) 'password': pw,
              if (pMap['cipher'] != null) 'method': '${pMap['cipher']}',
            },
          ],
      },
      'streamSettings': {
        'network': net,
        if (sec.isNotEmpty) 'security': sec,
        if (sec == 'tls')
          'tlsSettings': {
            'allowInsecure': adv.globalSkipCertVerify,
            if (pMap['sni'] != null) 'serverName': '${pMap['sni']}',
          },
      },
    };
  }

  Future<File> _writeRuntimeConfigFile({
    int? mixedPort,
    int? socksPort,
    int? controllerPort,
    int? dnsPort,
  }) async {
    final dir = Directory(runtimeDir);
    if (!dir.existsSync()) dir.createSync(recursive: true);
    final isYaml = config.value.activeCore.usesMihomoEngine;
    final file = File(p.join(dir.path, isYaml ? 'config.yaml' : 'config.json'));
    await file.writeAsString(
      generateCoreConfigContent(
        null,
        mixedPort,
        socksPort,
        controllerPort,
        dnsPort,
      ),
    );
    return file;
  }

  static Future<bool> _isPortFree(int port) async {
    try {
      final server = await ServerSocket.bind(
        InternetAddress.loopbackIPv4,
        port,
        shared: false,
      );
      await server.close();
      return true;
    } catch (_) {
      return false;
    }
  }

  static Future<int> _pickAvailablePort(int preferred, Set<int> taken) async {
    if (!taken.contains(preferred) && await _isPortFree(preferred)) {
      taken.add(preferred);
      return preferred;
    }
    try {
      final s = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      final p = s.port;
      await s.close();
      if (!taken.contains(p)) {
        taken.add(p);
        return p;
      }
    } catch (_) {}
    for (var cand = 28100; cand < 28500; cand++) {
      if (!taken.contains(cand) && await _isPortFree(cand)) {
        taken.add(cand);
        return cand;
      }
    }
    taken.add(preferred);
    return preferred;
  }

  /// 为当前配置动态探测并避让与本机代理冲突的端口
  Future<({int mixed, int socks, int controller, int dns, bool adjusted})>
  resolveIsolatedPorts(AgentProxyConfig cfg) async {
    if (!cfg.advanced.autoAvoidPortConflict || Platform.isIOS) {
      return (
        mixed: cfg.mixedPort,
        socks: cfg.socksPort,
        controller: cfg.controllerPort,
        dns: cfg.dns.listenPort,
        adjusted: false,
      );
    }
    final taken = <int>{};
    final mixed = await _pickAvailablePort(cfg.mixedPort, taken);
    final socks = await _pickAvailablePort(cfg.socksPort, taken);
    final ctrl = await _pickAvailablePort(cfg.controllerPort, taken);
    final dns = await _pickAvailablePort(cfg.dns.listenPort, taken);
    final adjusted =
        mixed != cfg.mixedPort ||
        socks != cfg.socksPort ||
        ctrl != cfg.controllerPort ||
        dns != cfg.dns.listenPort;
    return (
      mixed: mixed,
      socks: socks,
      controller: ctrl,
      dns: dns,
      adjusted: adjusted,
    );
  }

  /// 启动内置隔离环境代理内核
  Future<({bool ok, String message})> startProxy() async {
    final cfg = config.value;
    if (!cfg.enabled) {
      return (ok: false, message: '代理总开关当前处于关闭状态，请先开启后再启动');
    }
    final installed = cfg.activeInstalledCore;
    if (installed == null || installed.binaryPath.isEmpty) {
      return (ok: false, message: '尚未下载 ${cfg.activeCore.label} 内核，请先从 GitHub 下载');
    }
    if (cfg.onlyWhitelistedNodes && cfg.effectiveSelectableNodes.isEmpty) {
      return (ok: false, message: '已开启「仅白名单节点」，当前没有符合白名单条件的可用节点');
    }

    await stopProxy();

    final ports = await resolveIsolatedPorts(cfg);
    runtimeMixedPort.value = ports.mixed;
    runtimeSocksPort.value = ports.socks;
    runtimeControllerPort.value = ports.controller;
    runtimeDnsPort.value = ports.dns;
    if (ports.adjusted) {
      _appendLog(
        '检测到本机端口占用，已自动避让至内置隔离端口 Mixed:${ports.mixed} SOCKS:${ports.socks} API:${ports.controller}',
      );
    }

    final confFile = await _writeRuntimeConfigFile(
      mixedPort: ports.mixed,
      socksPort: ports.socks,
      controllerPort: ports.controller,
      dnsPort: ports.dns,
    );

    final isSystemTun =
        cfg.effectiveIsolationMode == ProxyIsolationMode.systemTun;

    try {
      if (Platform.isAndroid) {
        if (isSystemTun) {
          final granted =
              await _channel.invokeMethod<bool>('requestVpnPermission') ??
              false;
          if (!granted) {
            return (ok: false, message: '已请求 Android 透明代理 (VPN) 权限，授权后请重试');
          }
        }
        final started =
            await _channel.invokeMethod<bool>('startCoreProcess', {
              'core': cfg.activeCore.name,
              'binaryPath': installed.binaryPath,
              'configPath': confFile.path,
              'mixedPort': ports.mixed,
              'transparentProxy': isSystemTun,
              'bypassDomains': cfg.bypassDomains,
            }) ??
            false;
        isRunning.value = started;
        statusMessage.value = started
            ? '内置隔离代理运行中 (${cfg.activeCore.label} :${ports.mixed})'
            : 'Android 内核启动失败（请确认已选择匹配的 CPU 架构二进制）';
        return (ok: started, message: statusMessage.value);
      }

      if (Platform.isIOS) {
        final res = await _channel.invokeMapMethod<String, dynamic>(
          'setSystemProxyConfig',
          {
            'core': cfg.activeCore.name,
            'configPath': confFile.path,
            'mixedPort': ports.mixed,
            'socksPort': ports.socks,
            'transparentProxy': isSystemTun,
          },
        );
        final tunnelReady = res?['tunnelReady'] == true;
        isRunning.value = true;
        statusMessage.value = tunnelReady
            ? 'iOS PacketTunnel + 内置代理已就绪 (:${ports.mixed})'
            : 'iOS 内置代理配置已加载 (:${ports.mixed})';
        return (ok: true, message: statusMessage.value);
      }

      final args = switch (cfg.activeCore) {
        ProxyCoreKind.mihomo || ProxyCoreKind.flclash => [
          '-d',
          runtimeDir,
          '-f',
          confFile.path,
        ],
        ProxyCoreKind.singBox || ProxyCoreKind.nekobox => [
          'run',
          '-c',
          confFile.path,
        ],
        ProxyCoreKind.xray => ['run', '-config', confFile.path],
      };

      // 强制清除宿主机代理环境变量，确保内置内核直连节点而不会循环回环至本机 Clash/FlClash
      final scrubbedEnv = <String, String>{
        'HTTP_PROXY': '',
        'HTTPS_PROXY': '',
        'ALL_PROXY': '',
        'http_proxy': '',
        'https_proxy': '',
        'all_proxy': '',
      };

      final proc = await Process.start(
        installed.binaryPath,
        args,
        workingDirectory: runtimeDir,
        environment: scrubbedEnv,
      );
      _desktopProcess = proc;
      _stdoutSub = proc.stdout
          .transform(utf8.decoder)
          .transform(const LineSplitter())
          .listen(_appendLog);
      _stderrSub = proc.stderr
          .transform(utf8.decoder)
          .transform(const LineSplitter())
          .listen(_appendLog);

      final earlyExit = await Future.any<int?>([
        proc.exitCode.then<int?>((c) => c),
        Future<int?>.delayed(const Duration(milliseconds: 380), () => null),
      ]);
      if (earlyExit != null) {
        _desktopProcess = null;
        isRunning.value = false;
        statusMessage.value = '内核启动后立即退出 (exit=$earlyExit)，请检查日志或节点配置';
        _appendLog(statusMessage.value);
        return (ok: false, message: statusMessage.value);
      }

      unawaited(
        proc.exitCode.then((code) {
          _appendLog('内核进程退出 (exitCode=$code)');
          if (identical(_desktopProcess, proc)) {
            _desktopProcess = null;
            isRunning.value = false;
            statusMessage.value = '内核已停止 (exit=$code)';
          }
        }),
      );
      isRunning.value = true;
      statusMessage.value =
          '内置隔离代理运行中 (${cfg.activeCore.label} :${ports.mixed} · API :${ports.controller})';
      _appendLog(statusMessage.value);
      unawaited(fetchControllerOverview());
      return (ok: true, message: statusMessage.value);
    } catch (e) {
      isRunning.value = false;
      statusMessage.value = '启动内核失败: $e';
      _appendLog(statusMessage.value);
      return (ok: false, message: statusMessage.value);
    }
  }

  Future<void> stopProxy() async {
    await _stdoutSub?.cancel();
    await _stderrSub?.cancel();
    _stdoutSub = null;
    _stderrSub = null;
    final proc = _desktopProcess;
    _desktopProcess = null;
    if (proc != null) {
      proc.kill();
    }
    if (Platform.isAndroid || Platform.isIOS) {
      try {
        await _channel.invokeMethod<bool>('stopCoreProcess');
      } catch (_) {}
    }
    isRunning.value = false;
    liveConnections.clear();
    liveMemoryBytes.value = 0;
    liveCoreVersion.value = '';
    statusMessage.value = config.value.enabled ? '代理已停止' : '未启用（默认关闭）';
    _appendLog('内置代理服务已停止');
  }

  // ==================== Clash / Mihomo External Controller 实时管理 API ====================

  Dio _controllerDio() {
    final secret = config.value.advanced.controllerSecret.trim();
    final dio = Dio(
      BaseOptions(
        baseUrl: 'http://127.0.0.1:$effectiveControllerPort',
        connectTimeout: const Duration(seconds: 3),
        receiveTimeout: const Duration(seconds: 6),
        headers: {
          if (secret.isNotEmpty) 'Authorization': 'Bearer $secret',
        },
        validateStatus: (_) => true,
      ),
    );
    dio.httpClientAdapter = IOHttpClientAdapter(
      createHttpClient: () => HttpClient()..findProxy = (_) => 'DIRECT',
    );
    return dio;
  }

  Future<void> fetchControllerOverview() async {
    if (!isRunning.value) return;
    try {
      final dio = _controllerDio();
      final verResp = await dio.get<dynamic>('/version');
      if (verResp.data is Map) {
        final v = (verResp.data as Map)['version']?.toString() ?? '';
        if (v.isNotEmpty) liveCoreVersion.value = v;
      }
      final connResp = await dio.get<dynamic>('/connections');
      if (connResp.data is Map) {
        final m = (connResp.data as Map).cast<String, dynamic>();
        liveMemoryBytes.value = (m['memory'] as num?)?.toInt() ?? 0;
        final rawConns = m['connections'] as List? ?? const [];
        liveConnections.assignAll(
          rawConns.whereType<Map>().map((item) {
            final meta = (item['metadata'] as Map?) ?? const {};
            final chains =
                (item['chains'] as List?)?.map((e) => '$e').toList() ??
                const [];
            final host = meta['host']?.toString().isNotEmpty == true
                ? meta['host'].toString()
                : (meta['destinationIP']?.toString() ?? '');
            return ProxyConnectionEntry(
              id: item['id']?.toString() ?? '',
              host: '$host:${meta['destinationPort'] ?? ''}',
              network: meta['network']?.toString() ?? 'tcp',
              rule: item['rule']?.toString() ?? '',
              chains: chains,
              uploadBytes: (item['upload'] as num?)?.toInt() ?? 0,
              downloadBytes: (item['download'] as num?)?.toInt() ?? 0,
              process: meta['process']?.toString() ?? '',
            );
          }).toList(),
        );
      }
    } catch (_) {}
  }

  Future<bool> switchControllerGroupProxy(
    String groupName,
    String proxyName,
  ) async {
    if (!isRunning.value) return false;
    try {
      final dio = _controllerDio();
      final resp = await dio.put<dynamic>(
        '/proxies/${Uri.encodeComponent(groupName)}',
        data: {'name': proxyName},
      );
      return (resp.statusCode ?? 500) < 300;
    } catch (_) {
      return false;
    }
  }

  Future<int?> testControllerNodeDelay(String nodeName) async {
    if (!isRunning.value) return null;
    try {
      final dio = _controllerDio();
      final testUrl = config.value.advanced.latencyTestUrl;
      final resp = await dio.get<dynamic>(
        '/proxies/${Uri.encodeComponent(nodeName)}/delay',
        queryParameters: {'timeout': 4500, 'url': testUrl},
      );
      if ((resp.statusCode ?? 500) == 200 && resp.data is Map) {
        return ((resp.data as Map)['delay'] as num?)?.toInt();
      }
    } catch (_) {}
    return null;
  }

  Future<bool> closeControllerConnection(String id) async {
    if (!isRunning.value) return false;
    try {
      final resp = await _controllerDio().delete<dynamic>(
        '/connections/${Uri.encodeComponent(id)}',
      );
      if ((resp.statusCode ?? 500) < 300) {
        await fetchControllerOverview();
        return true;
      }
    } catch (_) {}
    return false;
  }

  Future<bool> closeAllControllerConnections() async {
    if (!isRunning.value) return false;
    try {
      final resp = await _controllerDio().delete<dynamic>('/connections');
      if ((resp.statusCode ?? 500) < 300) {
        liveConnections.clear();
        return true;
      }
    } catch (_) {}
    return false;
  }

  Future<bool> flushFakeIpCache() async {
    if (!isRunning.value) return false;
    try {
      final resp = await _controllerDio().post<dynamic>('/cache/fakeip/flush');
      return (resp.statusCode ?? 500) < 300;
    } catch (_) {
      return false;
    }
  }
}
