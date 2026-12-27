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
  Timer? _overviewTimer;
  Future<void> _lifecycle = Future.value();

  // Serialize start, stop and configuration writes. A failed update must not
  // poison subsequent requests, including an explicit stop during startup.
  Future<T> _serialize<T>(Future<T> Function() operation) {
    final result = _lifecycle.then((_) => operation());
    _lifecycle = result.then<void>(
      (_) {},
      onError: (Object _, StackTrace __) {},
    );
    return result;
  }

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
  int get effectiveControllerPort => isRunning.value
      ? runtimeControllerPort.value
      : config.value.controllerPort;
  int get effectiveDnsPort =>
      isRunning.value ? runtimeDnsPort.value : config.value.dns.listenPort;

  String? get activeHttpProxyUrl => (isEnabled && isRunning.value)
      ? 'http://127.0.0.1:$effectiveMixedPort'
      : null;

  String? get activeSocksProxyUrl => (isEnabled && isRunning.value)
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
    final noProxyTokens = <String>{'localhost', '127.0.0.1', '::1'};
    for (final raw in cfg.bypassDomains) {
      final t = raw.trim();
      if (t.isEmpty) continue;
      if (t.startsWith('*.') || t.startsWith('+.')) {
        noProxyTokens.add('.${t.substring(2)}');
      } else {
        noProxyTokens.add(t);
      }
    }
    final noProxy = noProxyTokens.join(',');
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

  static bool _matchesIpCidr(String host, String cidr) {
    final slashIdx = cidr.indexOf('/');
    if (slashIdx <= 0) return false;
    final prefixLen = int.tryParse(cidr.substring(slashIdx + 1).trim());
    if (prefixLen == null || prefixLen < 0) return false;
    final cleanHost = host.startsWith('[') && host.endsWith(']')
        ? host.substring(1, host.length - 1)
        : host;
    final hostAddr = InternetAddress.tryParse(cleanHost);
    final netAddr = InternetAddress.tryParse(
      cidr.substring(0, slashIdx).trim(),
    );
    if (hostAddr == null || netAddr == null || hostAddr.type != netAddr.type) {
      return false;
    }
    final hBytes = hostAddr.rawAddress;
    final nBytes = netAddr.rawAddress;
    final maxBits = hBytes.length * 8;
    if (prefixLen > maxBits) return false;
    final fullBytes = prefixLen ~/ 8;
    for (var i = 0; i < fullBytes; i++) {
      if (hBytes[i] != nBytes[i]) return false;
    }
    final remBits = prefixLen % 8;
    if (remBits > 0) {
      final mask = (0xFF << (8 - remBits)) & 0xFF;
      if ((hBytes[fullBytes] & mask) != (nBytes[fullBytes] & mask)) {
        return false;
      }
    }
    return true;
  }

  static bool matchesBypassHostForTest(
    String rawHost,
    List<String> bypassDomains,
  ) => _matchesBypassHost(rawHost, bypassDomains);

  static bool _matchesBypassHost(String rawHost, List<String> bypassDomains) {
    final host = rawHost.toLowerCase().trim().replaceFirst(RegExp(r'\.$'), '');
    if (host.isEmpty ||
        host == 'localhost' ||
        host.endsWith('.localhost') ||
        InternetAddress.tryParse(host)?.isLoopback == true ||
        host == '::1') {
      return true;
    }
    for (final rawRule in bypassDomains) {
      final rule = rawRule.toLowerCase().trim();
      if (rule.isEmpty) continue;
      if (rule.contains('/')) {
        if (_matchesIpCidr(host, rule)) return true;
        continue;
      }
      if (rule.startsWith('*.') || rule.startsWith('+.')) {
        final suffix = rule.substring(2);
        if (host == suffix || host.endsWith('.$suffix')) return true;
      } else if (host == rule || host.endsWith('.$rule')) {
        return true;
      }
    }
    return false;
  }

  /// 计算指定 [uri] 在当前隔离代理下的 `HttpClient.findProxy` 指令
  String resolveProxyDirective(
    Uri uri, {
    bool forLinuxContainer = false,
    bool forMcp = false,
    bool respectSystemProxy = false,
  }) {
    final cfg = config.value;
    final scopeEnabled = forLinuxContainer
        ? cfg.applyToLinuxContainer
        : (forMcp ? cfg.applyToMcp : cfg.applyToAiAgent);
    if (cfg.enabled &&
        isRunning.value &&
        scopeEnabled &&
        !_matchesBypassHost(uri.host, cfg.bypassDomains)) {
      return 'PROXY 127.0.0.1:$effectiveMixedPort';
    }
    if (respectSystemProxy &&
        !cfg.advanced.bypassHostSystemProxy &&
        Pref.enableSystemProxy &&
        Pref.systemProxyHost.isNotEmpty &&
        int.tryParse(Pref.systemProxyPort) != null &&
        !_matchesBypassHost(uri.host, cfg.bypassDomains)) {
      return 'PROXY ${Pref.systemProxyHost}:${Pref.systemProxyPort}';
    }
    if (cfg.advanced.bypassHostSystemProxy ||
        (cfg.enabled && isRunning.value)) {
      return 'DIRECT';
    }
    return 'DIRECT';
  }

  /// 为已有 [Dio] 实例挂载动态读取当前代理状态的适配器
  static Dio attachDynamicProxyAdapter(
    Dio dio, {
    bool respectSystemProxy = false,
    bool forLinuxContainer = false,
    bool forMcp = false,
  }) {
    dio.httpClientAdapter = IOHttpClientAdapter(
      createHttpClient: () {
        final client = HttpClient();
        client.findProxy = (uri) => instance.resolveProxyDirective(
          uri,
          forLinuxContainer: forLinuxContainer,
          forMcp: forMcp,
          respectSystemProxy: respectSystemProxy,
        );
        if (respectSystemProxy && Pref.badCertificateCallback) {
          client.badCertificateCallback = (_, _, _) => true;
        }
        return client;
      },
    );
    return dio;
  }

  /// 为 AI Agent / MCP / 容器下载构建严格绑定内置代理的 Dio 实例（不随本机代理冲突）
  Dio createProxiedDio(
    BaseOptions options, {
    bool forLinuxContainer = false,
    bool forMcp = false,
  }) {
    return attachDynamicProxyAdapter(
      Dio(options),
      forLinuxContainer: forLinuxContainer,
      forMcp: forMcp,
    );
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
    if (!enabled) {
      await stopProxy();
    }
    final next = config.value.copyWith(enabled: enabled);
    await _saveConfig(next);
    statusMessage.value = enabled
        ? (next.activeInstalledCore != null
              ? '已就绪 · 可点击启动代理'
              : '已启用 · 需先下载代理内核')
        : '未启用（默认关闭）';
  }

  Future<void> _reloadRunningCore({bool allowRestart = true}) =>
      _serialize(() async {
        if (!isRunning.value) return;
        final confFile = await _writeRuntimeConfigFile(
          mixedPort: runtimeMixedPort.value,
          socksPort: runtimeSocksPort.value,
          controllerPort: runtimeControllerPort.value,
          dnsPort: runtimeDnsPort.value,
        );
        final cfg = config.value;
        if (cfg.activeCore.usesMihomoEngine) {
          try {
            final resp = await _controllerDio().put<dynamic>(
              '/configs',
              queryParameters: {'force': true},
              data: {'path': confFile.path, 'payload': ''},
            );
            if ((resp.statusCode ?? 500) < 300) {
              _appendLog('已热重载 ${cfg.activeCore.label} 运行配置');
              unawaited(fetchControllerOverview());
              return;
            }
          } catch (_) {}
        }
        if (allowRestart && (_desktopProcess != null || Platform.isAndroid)) {
          await _startProxy();
        }
      });

  Future<void> updateConfig(
    AgentProxyConfig Function(AgentProxyConfig current) updater,
  ) async {
    final next = updater(config.value);
    await _saveConfig(next);
    await _reloadRunningCore(allowRestart: true);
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
      'amd64' => [
        RegExp(
          r'(arm64|aarch64|armv|arm32|386|win32|[-_.]32([-_.]|$)|mips|riscv|loong|ppc|s390)',
        ),
      ],
      'arm64' => [
        RegExp(
          r'(amd64|x86_64|x64|win64|armv7|armv6|armv5|arm32|386|mips|riscv|loong)',
        ),
      ],
      'armv7' => [RegExp(r'(arm64|aarch64|amd64|x86_64|x64|386|mips|riscv)')],
      '386' => [RegExp(r'(arm64|aarch64|amd64|x86_64|x64|win64|64|armv)')],
      _ => <RegExp>[],
    };
    // 使用词边界正则识别目标系统，防止 'win' 子串误匹配 'darWIN'（导致 Windows 下载到 macOS 二进制）
    final osPositivePatterns = switch (os) {
      'windows' => [
        RegExp(r'(^|[-_.])(windows|win64|win32|win)([-_.]|$)'),
      ],
      'darwin' => [RegExp(r'(^|[-_.])(darwin|macos|osx)([-_.]|$)')],
      'android' => [RegExp(r'(^|[-_.])android([-_.]|$)')],
      _ => [RegExp('(^|[-_.])(${RegExp.escape(os)})([-_.]|\$)')],
    };
    final osForbiddenPatterns = switch (os) {
      'windows' => [
        RegExp(
          r'(^|[-_.])(darwin|macos|osx|linux|android|freebsd|openbsd|netbsd|dragonfly|ios)([-_.]|$)',
        ),
      ],
      'darwin' => [
        RegExp(
          r'(^|[-_.])(windows|win64|win32|win|linux|android|freebsd|openbsd|netbsd|ios)([-_.]|$)',
        ),
      ],
      'linux' => [
        RegExp(
          r'(^|[-_.])(windows|win64|win32|win|darwin|macos|osx|android|freebsd|openbsd|ios)([-_.]|$)',
        ),
      ],
      'android' => [
        RegExp(
          r'(^|[-_.])(windows|win64|win32|win|darwin|macos|osx|freebsd|openbsd|ios)([-_.]|$)',
        ),
      ],
      _ => <RegExp>[],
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
          lower.startsWith('sfa-') ||
          lower.startsWith('sfi-') ||
          lower.startsWith('sfl-') ||
          lower.contains('-setup.exe') ||
          lower.contains('sha256sums') ||
          lower.contains('metadata')) {
        return -1000;
      }
      if (osForbiddenPatterns.any((r) => r.hasMatch(lower))) {
        return -1000;
      }
      var score = 0;
      if (osPositivePatterns.any((r) => r.hasMatch(lower))) {
        if (lower.contains('win7') || lower.contains('legacy')) {
          score += 20;
        } else {
          score += 60;
        }
      } else if (os == 'android' &&
          RegExp(r'(^|[-_.])linux([-_.]|$)').hasMatch(lower) &&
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

      if (os == 'windows' &&
          (lower.endsWith('.zip') || lower.endsWith('.exe'))) {
        score += 22;
      } else if (lower.endsWith('.zip') ||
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
    final rawLatestUrl = 'https://github.com/$repo/releases/latest';
    final mirrorLatestUrl = config.value.githubMirror.rewriteUrl(
      rawLatestUrl,
      customPrefix: config.value.customGithubMirrorPrefix,
    );
    Response<String>? resp;
    for (final candidate in {rawLatestUrl, mirrorLatestUrl}) {
      try {
        final r = await dio.get<String>(
          candidate,
          options: Options(
            responseType: ResponseType.plain,
            validateStatus: (_) => true,
            headers: const {'Accept': 'text/html,application/xhtml+xml'},
          ),
        );
        if ((r.statusCode ?? 500) < 400 && (r.data?.isNotEmpty ?? false)) {
          resp = r;
          break;
        }
      } catch (_) {}
    }
    if (resp == null) return null;
    final html = resp.data ?? '';
    var tag = '';
    final redirectPath = resp.realUri.path;
    if (redirectPath.contains('/releases/tag/')) {
      tag = redirectPath.split('/releases/tag/').last.trim();
    }
    if (tag.isEmpty) {
      final m = RegExp(
        '/${RegExp.escape(repo)}/releases/tag/([^"\'\\s<>?]+)',
      ).firstMatch(html);
      if (m != null) tag = m.group(1)!.trim();
    }
    if (tag.isEmpty) return null;

    final rawExpUrl = 'https://github.com/$repo/releases/expanded_assets/$tag';
    final mirrorExpUrl = config.value.githubMirror.rewriteUrl(
      rawExpUrl,
      customPrefix: config.value.customGithubMirrorPrefix,
    );
    var expHtml = '';
    for (final candidate in {rawExpUrl, mirrorExpUrl}) {
      try {
        final expResp = await dio.get<String>(
          candidate,
          options: Options(
            responseType: ResponseType.plain,
            validateStatus: (_) => true,
            headers: const {'Accept': 'text/html,application/xhtml+xml'},
          ),
        );
        if ((expResp.statusCode ?? 500) < 400 &&
            (expResp.data?.contains('/releases/download/') ?? false)) {
          expHtml = expResp.data!;
          break;
        }
      } catch (_) {}
    }
    if (expHtml.isEmpty && html.contains('/releases/download/')) {
      expHtml = html;
    }

    final hrefExp = RegExp(
      r'''href=["']((?:https?://[^"']+)?/[^"']*/releases/download/[^"']+)["']''',
    );
    final seenNames = <String>{};
    final assets = <Map<String, dynamic>>[];
    for (final m in hrefExp.allMatches(expHtml)) {
      final rawHref = m.group(1)!.replaceAll('&amp;', '&').trim();
      final fullUrl = rawHref.startsWith('http')
          ? rawHref
          : 'https://github.com$rawHref';
      final pathOnly = Uri.tryParse(fullUrl)?.path ?? fullUrl;
      final lastSeg = pathOnly.split('/').last;
      final name = _safeDecodeComponent(lastSeg);
      if (name.isEmpty || !seenNames.add(name)) continue;
      assets.add({
        'name': name,
        'browser_download_url': fullUrl,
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
      if (picked == null) {
        return (
          info: null,
          hasUpdate: false,
          error:
              '当前平台 (${_currentTargetOsToken()}/$effectiveArch) 在 $repo ($tag) 中未提供可直接运行的二进制包',
        );
      }
      final rawDownload = picked['browser_download_url']?.toString() ?? '';
      final rewrittenDownload = cfg.githubMirror.rewriteUrl(
        rawDownload,
        customPrefix: cfg.customGithubMirrorPrefix,
      );
      final info = CoreReleaseInfo(
        core: core,
        tagName: tag,
        assetName: picked['name']?.toString() ?? '${core.name}-$tag',
        downloadUrl: rewrittenDownload,
        sizeBytes: (picked['size'] as num?)?.toInt() ?? 0,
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
    if (Platform.isIOS) {
      const msg = 'iOS 系统沙盒禁止执行外部代理内核二进制，需集成 PacketTunnel Extension 后使用';
      statusMessage.value = msg;
      _appendLog(msg);
      return (ok: false, message: msg);
    }
    if (isDownloading.value) {
      return (ok: false, message: '已有内核正在下载中');
    }
    final targetArch = archOverride ?? config.value.effectiveArchToken;
    isDownloading.value = true;
    downloadProgress.value = 0.0;
    statusMessage.value =
        '正在检测 ${core.label} (${core.effectiveDownloadRepo} · $targetArch)...';
    _appendLog(statusMessage.value);

    File? archiveFile;
    File? installedBin;
    try {
      final check = await checkCoreUpdate(core, archOverride: targetArch);
      final info = check.info;
      if (info == null ||
          info.downloadUrl.isEmpty ||
          info.downloadUrl.contains('/releases/tag/')) {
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
      archiveFile = File(archivePath);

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

      if (archiveFile.existsSync() && archiveFile.lengthSync() < 64 * 1024) {
        final head = utf8
            .decode(
              await archiveFile.openRead(0, 64).expand((x) => x).toList(),
              allowMalformed: true,
            )
            .trimLeft();
        if (head.startsWith('<') || head.startsWith('{')) {
          throw StateError('下载内容非有效内核二进制（镜像限流或返回错误页面）');
        }
      }

      installedBin = await _extractCoreArchive(
        core: core,
        archiveFile: archiveFile,
        targetDir: dir,
      );

      if (Platform.isAndroid) {
        final prepOk = await _channel.invokeMethod<bool>('prepareCoreBinary', {
          'path': installedBin.path,
        });
        if (prepOk == false) {
          throw StateError('Android 未能设置可执行权限 (prepareCoreBinary 返回 false)');
        }
      } else if (!Platform.isWindows) {
        final chmodRes = await Process.run('chmod', ['+x', installedBin.path]);
        if (chmodRes.exitCode != 0) {
          _appendLog('chmod +x 警告: ${chmodRes.stderr}');
        }
      }

      final size = installedBin.existsSync() ? installedBin.lengthSync() : 0;
      if (size <= 0) {
        throw StateError('解压后的内核二进制为空');
      }
      if (testDioOverride == null) {
        final magicErr = validateHostBinaryFile(installedBin);
        if (magicErr != null) {
          try {
            await installedBin.delete();
          } catch (_) {}
          throw StateError(magicErr);
        }
      }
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
      if (archiveFile != null &&
          installedBin?.path != archiveFile.path &&
          archiveFile.existsSync()) {
        try {
          await archiveFile.delete();
        } catch (_) {}
      }
      isDownloading.value = false;
    }
  }

  static bool _isCoreBinaryCandidate(
    String fileName,
    ProxyCoreKind core,
  ) {
    final lower = fileName.toLowerCase();
    const ignoredExts = [
      '.md',
      '.txt',
      '.service',
      '.json',
      '.yaml',
      '.yml',
      '.sig',
      '.sha256',
      '.asc',
      '.license',
      '.1',
      '.desktop',
      '.dat',
    ];
    if (ignoredExts.any(lower.endsWith)) return false;
    if (core.usesMihomoEngine) {
      return lower == 'mihomo' ||
          lower == 'mihomo.exe' ||
          lower == 'clash' ||
          lower == 'clash.exe' ||
          (lower.startsWith('mihomo') && !lower.contains('license'));
    }
    if (core.usesSingBoxEngine) {
      return lower == 'sing-box' ||
          lower == 'sing-box.exe' ||
          lower.startsWith('sing-box');
    }
    return lower == 'xray' || lower == 'xray.exe';
  }

  Future<File> _extractCoreArchive({
    required ProxyCoreKind core,
    required File archiveFile,
    required Directory targetDir,
  }) async {
    final lower = archiveFile.path.toLowerCase();
    final exeSuffix = Platform.isWindows ? '.exe' : '';
    final canonicalName = core.usesMihomoEngine
        ? 'mihomo$exeSuffix'
        : (core.usesSingBoxEngine ? 'sing-box$exeSuffix' : 'xray$exeSuffix');
    final outFile = File(p.join(targetDir.path, canonicalName));

    if (lower.endsWith('.zip')) {
      final bytes = await archiveFile.readAsBytes();
      final archive = ZipDecoder().decodeBytes(bytes);
      ArchiveFile? picked;
      for (final file in archive) {
        if (!file.isFile || file.isSymbolicLink || file.size == 0) continue;
        final base = p.basename(file.name);
        if (!_isCoreBinaryCandidate(base, core)) continue;
        picked = file;
        final baseLower = base.toLowerCase();
        if (baseLower == canonicalName) break;
      }
      if (picked != null) {
        await outFile.writeAsBytes(picked.content as List<int>);
        return outFile;
      }
      throw StateError('ZIP 压缩包内未找到 ${core.label} 可执行二进制');
    } else if (lower.endsWith('.tar.gz') || lower.endsWith('.tgz')) {
      final gzBytes = await archiveFile.readAsBytes();
      final tarBytes = GZipDecoder().decodeBytes(gzBytes);
      final archive = TarDecoder().decodeBytes(tarBytes);
      ArchiveFile? picked;
      for (final file in archive) {
        if (!file.isFile || file.isSymbolicLink || file.size == 0) continue;
        final base = p.basename(file.name);
        if (!_isCoreBinaryCandidate(base, core)) continue;
        picked = file;
        if (base.toLowerCase() == canonicalName) break;
      }
      if (picked != null) {
        await outFile.writeAsBytes(picked.content as List<int>);
        return outFile;
      }
      throw StateError('TAR.GZ 压缩包内未找到 ${core.label} 可执行二进制');
    } else if (lower.endsWith('.gz')) {
      final gzBytes = await archiveFile.readAsBytes();
      final rawBytes = GZipDecoder().decodeBytes(gzBytes);
      if (rawBytes.isEmpty) {
        throw StateError('GZ 解压后二进制为空');
      }
      await outFile.writeAsBytes(rawBytes);
      return outFile;
    }

    if (archiveFile.path != outFile.path) {
      await archiveFile.copy(outFile.path);
    }
    return outFile;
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

    final isUrl =
        trimmed.startsWith('http://') || trimmed.startsWith('https://');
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
      final parsed = parseSubscriptionContent(
        fetched.body,
        subscriptionId: subId,
      );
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
      await _saveConfig(
        cfg.copyWith(subscriptions: nextSubs, nodes: nextNodes),
      );
      await _reloadRunningCore(allowRestart: true);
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

  Future<void> deleteSubscription(
    String subId, {
    bool removeNodes = true,
  }) async {
    final cfg = config.value;
    final nextSubs = cfg.subscriptions.where((s) => s.id != subId).toList();
    final nextNodes = removeNodes
        ? cfg.nodes.where((n) => n.subscriptionId != subId).toList()
        : cfg.nodes;
    final nextActive = nextNodes.any((n) => n.id == cfg.activeNodeId)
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

  static String _safeDecodeComponent(String raw) {
    try {
      return Uri.decodeComponent(raw);
    } catch (_) {
      try {
        return Uri.decodeComponent(raw.replaceAll('%', '%25'));
      } catch (_) {
        return raw;
      }
    }
  }

  /// 解析 Base64 / JSON / 多行分享链接 (vmess/vless/ss/ssr/trojan/hy2/tuic/socks/http/wg) 与 Clash YAML block/flow `proxies:`
  static List<ProxyNode> parseSubscriptionContent(
    String raw, {
    String subscriptionId = 'manual',
  }) {
    var content = raw.trim();
    if (content.isEmpty) return const [];

    if (!content.contains('://') &&
        !content.contains('proxies:') &&
        !content.startsWith('{') &&
        !content.startsWith('[')) {
      final decoded = _tryDecodeBase64Utf8(content);
      if (decoded != null &&
          (decoded.contains('://') ||
              decoded.contains('proxies:') ||
              decoded.trimLeft().startsWith('{') ||
              decoded.trimLeft().startsWith('['))) {
        content = decoded.trim();
      }
    }

    final nodes = <ProxyNode>[];
    var seq = 0;

    // 0) JSON 订阅格式（Clash Meta JSON / sing-box JSON / 节点数组）
    if (content.startsWith('{') || content.startsWith('[')) {
      try {
        final decoded = jsonDecode(content);
        final list = switch (decoded) {
          List l => l,
          Map m when m['proxies'] is List => m['proxies'] as List,
          Map m when m['outbounds'] is List => m['outbounds'] as List,
          _ => const [],
        };
        for (final item in list) {
          if (item is! Map) continue;
          final kv = item.cast<String, dynamic>();
          final server = '${kv['server'] ?? ''}'.trim();
          final port =
              int.tryParse('${kv['port'] ?? kv['server_port'] ?? ''}') ?? 0;
          final typeTok = '${kv['type'] ?? ''}'.trim();
          if (server.isNotEmpty && port > 0 && typeTok.isNotEmpty) {
            final nodeName = '${kv['name'] ?? kv['tag'] ?? ''}'.trim();
            nodes.add(
              ProxyNode(
                id: '${subscriptionId}_json_${seq++}',
                name: nodeName.isNotEmpty ? nodeName : '$server:$port',
                protocol: _mapTypeToken(typeTok),
                server: server,
                port: port,
                params: Map<String, dynamic>.from(kv),
                subscriptionId: subscriptionId,
              ),
            );
          }
        }
        if (nodes.isNotEmpty) return nodes;
      } catch (_) {}
    }

    if (content.contains('proxies:') || content.contains('server:')) {
      // 1a) Clash YAML 内联流式 `- {name: ..., type: ..., ws-opts: {...}}`（支持任意嵌套大括号）
      for (final body in _extractYamlFlowMaps(content)) {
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
        final seen = nodes
            .map((e) => '${e.name}|${e.server}:${e.port}')
            .toSet();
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
      if (line.isEmpty || line.startsWith('#') || !line.contains('://'))
        continue;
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

  static List<String> _extractYamlFlowMaps(String content) {
    final results = <String>[];
    for (final line in const LineSplitter().convert(content)) {
      final trimmed = line.trim();
      if (!trimmed.startsWith('-')) continue;
      final braceIdx = trimmed.indexOf('{');
      if (braceIdx < 0) continue;
      final between = trimmed.substring(1, braceIdx).trim();
      if (between.isNotEmpty) continue;
      var depth = 0;
      String? quote;
      var escaped = false;
      var endIdx = -1;
      for (var i = braceIdx; i < trimmed.length; i++) {
        final ch = trimmed[i];
        if (escaped) {
          escaped = false;
          continue;
        }
        if (ch == r'\') {
          escaped = true;
          continue;
        }
        if (quote != null) {
          if (ch == quote) quote = null;
          continue;
        }
        if (ch == '"' || ch == "'") {
          quote = ch;
          continue;
        }
        if (ch == '{') {
          depth++;
        } else if (ch == '}') {
          depth--;
          if (depth == 0) {
            endIdx = i;
            break;
          }
        }
      }
      if (endIdx > braceIdx) {
        results.add(trimmed.substring(braceIdx + 1, endIdx));
      }
    }
    return results;
  }

  static String _stripYamlCommentAndQuotes(String raw) {
    final s = raw.trim();
    if (s.isEmpty) return '';
    if ((s.startsWith('"') && s.endsWith('"') && s.length >= 2) ||
        (s.startsWith("'") && s.endsWith("'") && s.length >= 2)) {
      return s.substring(1, s.length - 1);
    }
    String? quote;
    for (var i = 0; i < s.length; i++) {
      final ch = s[i];
      if (quote != null) {
        if (ch == quote) quote = null;
      } else if (ch == '"' || ch == "'") {
        quote = ch;
      } else if (ch == '#' && (i == 0 || s[i - 1] == ' ' || s[i - 1] == '\t')) {
        return s
            .substring(0, i)
            .trim()
            .replaceAll(RegExp(r'''^['"]|['"]$'''), '');
      }
    }
    return s.replaceAll(RegExp(r'''^['"]|['"]$'''), '');
  }

  static dynamic _parseYamlScalarOrFlow(String rawVal) {
    final cleaned = _stripYamlCommentAndQuotes(rawVal);
    if (cleaned == 'true') return true;
    if (cleaned == 'false') return false;
    if (cleaned.startsWith('{') && cleaned.endsWith('}')) {
      return _parseFlowMap(cleaned.substring(1, cleaned.length - 1));
    }
    if (cleaned.startsWith('[') && cleaned.endsWith(']')) {
      return cleaned
          .substring(1, cleaned.length - 1)
          .split(',')
          .map((e) => _stripYamlCommentAndQuotes(e))
          .where((e) => e.isNotEmpty)
          .toList();
    }
    return cleaned;
  }

  static Map<String, dynamic> _parseFlowMap(String body) {
    final kv = <String, dynamic>{};
    var depth = 0;
    String? quote;
    final parts = <String>[];
    var start = 0;
    for (var i = 0; i < body.length; i++) {
      final ch = body[i];
      if (quote != null) {
        if (ch == quote) quote = null;
        continue;
      }
      if (ch == '"' || ch == "'") {
        quote = ch;
        continue;
      }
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
      final k = _stripYamlCommentAndQuotes(entry.substring(0, idx));
      final rawVal = entry.substring(idx + 1).trim();
      kv[k] = _parseYamlScalarOrFlow(rawVal);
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
    var itemIndent = -1;
    var seq = startSeq;
    final result = <ProxyNode>[];
    Map<String, dynamic>? cur;
    final mapStack = <({int indent, String key, Map<String, dynamic> map})>[];
    String? activeListKey;
    int activeListIndent = -1;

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
      mapStack.clear();
      activeListKey = null;
      activeListIndent = -1;
    }

    for (final rawLine in lines) {
      final stripped = rawLine.trim();
      if (stripped.isEmpty || stripped.startsWith('#')) continue;
      final indent = rawLine.length - rawLine.trimLeft().length;

      if (stripped == 'proxies:' || stripped.startsWith('proxies: #')) {
        inProxies = true;
        proxiesIndent = indent;
        itemIndent = -1;
        continue;
      }
      if (!inProxies) continue;

      if (indent <= proxiesIndent && !stripped.startsWith('-')) {
        flushCur();
        inProxies = false;
        continue;
      }

      if (stripped.startsWith('- ') &&
          !stripped.startsWith('- {') &&
          (itemIndent < 0 || indent <= itemIndent)) {
        itemIndent = indent;
        flushCur();
        cur = <String, dynamic>{};
        final firstPair = stripped.substring(2).trim();
        final colon = firstPair.indexOf(':');
        if (colon > 0) {
          final k = _stripYamlCommentAndQuotes(firstPair.substring(0, colon));
          final v = _parseYamlScalarOrFlow(firstPair.substring(colon + 1));
          cur![k] = v;
        }
        continue;
      }

      if (cur == null) continue;

      // YAML list element under an active key, e.g.:
      //   alpn:
      //     - h2
      if (stripped.startsWith('- ') &&
          activeListKey != null &&
          indent >= activeListIndent) {
        final targetMap = mapStack.isEmpty ? cur! : mapStack.last.map;
        final existingList =
            (targetMap[activeListKey!] as List?)?.cast<dynamic>() ??
            <dynamic>[];
        existingList.add(_parseYamlScalarOrFlow(stripped.substring(2)));
        targetMap[activeListKey!] = existingList;
        continue;
      }

      activeListKey = null;
      activeListIndent = -1;
      while (mapStack.isNotEmpty && indent <= mapStack.last.indent) {
        mapStack.removeLast();
      }

      final colon = stripped.indexOf(':');
      if (colon > 0) {
        final k = _stripYamlCommentAndQuotes(stripped.substring(0, colon));
        final valPart = stripped.substring(colon + 1).trim();
        final targetMap = mapStack.isEmpty ? cur! : mapStack.last.map;
        if (valPart.isEmpty || valPart.startsWith('#')) {
          final nested = <String, dynamic>{};
          targetMap[k] = nested;
          mapStack.add((indent: indent, key: k, map: nested));
          activeListKey = k;
          activeListIndent = indent;
        } else {
          final parsed = _parseYamlScalarOrFlow(valPart);
          if (parsed is List || (parsed is String && parsed.isEmpty)) {
            targetMap[k] = parsed;
          } else {
            targetMap[k] = parsed;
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
      'ssr' || 'shadowsocksr' => ProxyProtocol.ss,
      'trojan' => ProxyProtocol.trojan,
      'hysteria2' || 'hy2' => ProxyProtocol.hysteria2,
      'tuic' => ProxyProtocol.tuic,
      'socks' || 'socks5' => ProxyProtocol.socks5,
      'http' || 'https' => ProxyProtocol.http,
      'wireguard' || 'wg' => ProxyProtocol.wireguard,
      _ => ProxyProtocol.other,
    };
  }

  static ({String server, int port})? _splitHostPort(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;
    if (trimmed.startsWith('[')) {
      final close = trimmed.indexOf(']');
      if (close <= 1) return null;
      final host = trimmed.substring(1, close);
      final rest = trimmed.substring(close + 1);
      final port = rest.startsWith(':')
          ? (int.tryParse(rest.substring(1)) ?? 0)
          : 0;
      if (port <= 0) return null;
      return (server: host, port: port);
    }
    final colon = trimmed.lastIndexOf(':');
    if (colon <= 0) return null;
    final host = trimmed.substring(0, colon);
    final port = int.tryParse(trimmed.substring(colon + 1)) ?? 0;
    if (host.isEmpty || port <= 0) return null;
    return (server: host, port: port);
  }

  static ProxyNode? _parseSingleUri(
    String rawUri, {
    required String id,
    required String subscriptionId,
  }) {
    final lower = rawUri.toLowerCase();
    if (lower.startsWith('vmess://')) {
      final payload = _tryDecodeBase64Utf8(
        rawUri.substring(8).split('#').first,
      );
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

    if (lower.startsWith('ssr://')) {
      final payload = _tryDecodeBase64Utf8(rawUri.substring(6));
      if (payload != null) {
        final qIdx = payload.indexOf('/?');
        final mainPart = qIdx >= 0 ? payload.substring(0, qIdx) : payload;
        final parts = mainPart.split(':');
        if (parts.length >= 6) {
          final server = parts.sublist(0, parts.length - 5).join(':');
          final tail = parts.sublist(parts.length - 5);
          final port = int.tryParse(tail[0]) ?? 0;
          final cipher = tail[2];
          final password = _tryDecodeBase64Utf8(tail[4]) ?? tail[4];
          var remarks = '';
          if (qIdx >= 0) {
            final qp = Uri.splitQueryString(payload.substring(qIdx + 2));
            if (qp['remarks'] != null) {
              remarks = _tryDecodeBase64Utf8(qp['remarks']!) ?? qp['remarks']!;
            }
          }
          if (server.isNotEmpty && port > 0) {
            return ProxyNode(
              id: id,
              name: remarks.isNotEmpty ? remarks : '$server:$port',
              protocol: ProxyProtocol.ss,
              server: server,
              port: port,
              rawUri: rawUri,
              params: {
                'cipher': cipher,
                'password': password,
                'protocol': tail[1],
                'obfs': tail[3],
              },
              subscriptionId: subscriptionId,
            );
          }
        }
      }
    }

    if (lower.startsWith('ss://')) {
      final withoutScheme = rawUri.substring(5);
      final hashIdx = withoutScheme.indexOf('#');
      final fragment = hashIdx >= 0
          ? _safeDecodeComponent(withoutScheme.substring(hashIdx + 1)).trim()
          : '';
      final mainPart = hashIdx >= 0
          ? withoutScheme.substring(0, hashIdx)
          : withoutScheme;
      // Legacy ss://base64(method:pass@host:port) or [ipv6]:port
      if (!mainPart.contains('@')) {
        final decoded = _tryDecodeBase64Utf8(mainPart.split('?').first);
        if (decoded != null && decoded.contains('@')) {
          final atIdx = decoded.lastIndexOf('@');
          final userPart = decoded.substring(0, atIdx);
          final hostPart = decoded.substring(atIdx + 1);
          final hp = _splitHostPort(hostPart);
          final colonIdx = userPart.indexOf(':');
          if (hp != null && colonIdx > 0) {
            return ProxyNode(
              id: id,
              name: fragment.isNotEmpty ? fragment : '${hp.server}:${hp.port}',
              protocol: ProxyProtocol.ss,
              server: hp.server,
              port: hp.port,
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
    final fragment = _safeDecodeComponent(uri.fragment).trim();
    final port = uri.hasPort ? uri.port : 443;

    final params = Map<String, dynamic>.from(uri.queryParameters);
    if (uri.userInfo.isNotEmpty) {
      final unescapedUserInfo = _safeDecodeComponent(uri.userInfo);
      if (proto == ProxyProtocol.ss) {
        final decodedUser =
            _tryDecodeBase64Utf8(uri.userInfo) ??
            _tryDecodeBase64Utf8(unescapedUserInfo);
        final effectiveUser = (decodedUser != null && decodedUser.contains(':'))
            ? decodedUser
            : unescapedUserInfo;
        final idx = effectiveUser.indexOf(':');
        if (idx > 0) {
          params['cipher'] = effectiveUser.substring(0, idx);
          params['password'] = effectiveUser.substring(idx + 1);
        }
      } else if (proto == ProxyProtocol.vless || proto == ProxyProtocol.vmess) {
        params['uuid'] = unescapedUserInfo;
      } else if (proto == ProxyProtocol.tuic) {
        final parts = unescapedUserInfo.split(':');
        params['uuid'] = parts.first;
        if (parts.length > 1) params['password'] = parts.sublist(1).join(':');
      } else if (proto == ProxyProtocol.socks5 || proto == ProxyProtocol.http) {
        final parts = unescapedUserInfo.split(':');
        params['username'] = parts.first;
        if (parts.length > 1) params['password'] = parts.sublist(1).join(':');
      } else {
        params['password'] = unescapedUserInfo;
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
      final normalized =
          cleaned.replaceAll('-', '+').replaceAll('_', '/') + ('=' * pad);
      return utf8.decode(base64Decode(normalized));
    } catch (_) {
      return null;
    }
  }

  Future<void> toggleNodeWhitelist(String nodeId) async {
    final nextNodes = config.value.nodes
        .map(
          (n) => n.id == nodeId ? n.copyWith(whitelisted: !n.whitelisted) : n,
        )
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
      final groupTag = config.value.activeCore.usesSingBoxEngine
          ? 'proxy'
          : config.value.activeGroupName;
      if (node != null &&
          (config.value.activeCore.usesMihomoEngine ||
              config.value.activeCore.usesSingBoxEngine)) {
        final switched = await switchControllerGroupProxy(groupTag, node.name);
        if (switched) return;
      }
      await _reloadRunningCore(allowRestart: true);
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
        await updateConfig(
          (c) => c.copyWith(rules: AgentProxyConfig.defaultRules),
        );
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
    final list = config.value.ruleProviders.where((e) => e.id != id).toList();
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
    } else if (isRunning.value &&
        (config.value.activeCore.usesMihomoEngine ||
            config.value.activeCore.usesSingBoxEngine)) {
      ms = await testControllerNodeDelay(node.name);
      ms ??= await _tcpPing(node.server, node.port);
    } else {
      ms = await _tcpPing(node.server, node.port);
    }
    final nextNodes = List<ProxyNode>.from(config.value.nodes);
    final refreshIdx = nextNodes.indexWhere((n) => n.id == nodeId);
    if (refreshIdx >= 0) {
      nextNodes[refreshIdx] = nextNodes[refreshIdx].copyWith(latencyMs: ms);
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
    const batchSize = 6;
    for (var i = 0; i < ids.length; i += batchSize) {
      final chunk = ids.sublist(i, (i + batchSize).clamp(0, ids.length));
      await Future.wait(chunk.map(testNodeLatency));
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
          buf.writeln('    - "${_withMihomoDnsDetour(d, 'DIRECT')}"');
        }
      }
      if (dns.nameserver.isNotEmpty) {
        buf.writeln('  nameserver:');
        for (final d in dns.nameserver) {
          buf.writeln('    - "${_withMihomoDnsDetour(d, 'DIRECT')}"');
        }
      }
      if (dns.proxyServerNameserver.isNotEmpty) {
        buf.writeln('  proxy-server-nameserver:');
        for (final d in dns.proxyServerNameserver) {
          buf.writeln('    - "${_withMihomoDnsDetour(d, 'DIRECT')}"');
        }
      }
      if (dns.fallback.isNotEmpty) {
        buf..writeln('  fallback:');
        for (final d in dns.fallback) {
          buf.writeln(
            '    - "${pool.isNotEmpty ? _withMihomoDnsDetour(d, 'PROXY') : d}"',
          );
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

      final enabledProviders = cfg.ruleProviders
          .where((p) => p.enabled)
          .toList();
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
      buf
        ..writeln('  - DOMAIN,dns.alidns.com,DIRECT')
        ..writeln('  - DOMAIN,doh.pub,DIRECT')
        ..writeln('  - IP-CIDR,223.5.5.5/32,DIRECT,no-resolve')
        ..writeln('  - IP-CIDR,119.29.29.29/32,DIRECT,no-resolve');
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
        final target = rp.name.contains('reject')
            ? 'REJECT'
            : (rp.name.contains('cn') ? 'DIRECT' : 'PROXY');
        buf.writeln('  - RULE-SET,${rp.name},$target');
      }
      final effectiveGroup =
          (pool.isEmpty ||
              (cfg.activeGroupName == 'AUTO' && !adv.enableAutoGroup) ||
              (cfg.activeGroupName == 'FALLBACK' && !adv.enableFallbackGroup))
          ? 'PROXY'
          : cfg.activeGroupName;
      buf.writeln(
        cfg.routingMode == ProxyRoutingMode.direct
            ? '  - MATCH,DIRECT'
            : '  - MATCH,$effectiveGroup',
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
        if (adv.snifferEnabled) {'action': 'sniff'},
        {'protocol': 'dns', 'action': 'hijack-dns'},
        {'ip_is_private': true, 'outbound': 'direct'},
      ];
      final usedRuleSets = <String>{};
      final bypassSuffixes = <String>[];
      for (final b in cfg.bypassDomains) {
        if (b.contains('/')) {
          singRules.add({
            'ip_cidr': [b],
            'outbound': 'direct',
          });
        } else {
          final dom = b.replaceFirst(RegExp(r'^(\*\.|\+\.)'), '').trim();
          if (dom.isNotEmpty) {
            bypassSuffixes.add(dom);
            singRules.add({
              'domain_suffix': [dom],
              'outbound': 'direct',
            });
          }
        }
      }
      for (final r in activeRules) {
        final isReject = r.target == ProxyRuleTarget.reject;
        final out = switch (r.target) {
          ProxyRuleTarget.proxy => 'proxy',
          ProxyRuleTarget.auto => adv.enableAutoGroup ? 'auto' : 'proxy',
          ProxyRuleTarget.fallback => 'proxy',
          ProxyRuleTarget.direct => 'direct',
          ProxyRuleTarget.reject => 'reject',
        };
        Map<String, dynamic> withAction(Map<String, dynamic> base) => {
          ...base,
          if (isReject) 'action': 'reject' else 'outbound': out,
        };
        switch (r.type) {
          case ProxyRuleType.domainSuffix:
            singRules.add(
              withAction({
                'domain_suffix': [r.pattern],
              }),
            );
          case ProxyRuleType.domainKeyword:
            singRules.add(
              withAction({
                'domain_keyword': [r.pattern],
              }),
            );
          case ProxyRuleType.domain:
            singRules.add(
              withAction({
                'domain': [r.pattern],
              }),
            );
          case ProxyRuleType.domainRegex:
            singRules.add(
              withAction({
                'domain_regex': [r.pattern],
              }),
            );
          case ProxyRuleType.geosite:
            final rsTag = 'geosite-${r.pattern}';
            usedRuleSets.add(rsTag);
            singRules.add(
              withAction({
                'rule_set': [rsTag],
              }),
            );
          case ProxyRuleType.geoip:
            final rsTag = 'geoip-${r.pattern.toLowerCase()}';
            usedRuleSets.add(rsTag);
            singRules.add(
              withAction({
                'rule_set': [rsTag],
              }),
            );
          case ProxyRuleType.ipCidr || ProxyRuleType.ipCidr6:
            singRules.add(
              withAction({
                'ip_cidr': [r.pattern],
              }),
            );
          case ProxyRuleType.dstPort:
            final pNum = int.tryParse(r.pattern);
            if (pNum != null)
              singRules.add(
                withAction({
                  'port': [pNum],
                }),
              );
          case ProxyRuleType.srcPort:
            final pNum = int.tryParse(r.pattern);
            if (pNum != null) {
              singRules.add(
                withAction({
                  'source_port': [pNum],
                }),
              );
            }
          case ProxyRuleType.processName:
            singRules.add(
              withAction({
                'process_name': [r.pattern],
              }),
            );
          case ProxyRuleType.ruleSet:
            usedRuleSets.add(r.pattern);
            singRules.add(
              withAction({
                'rule_set': [r.pattern],
              }),
            );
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
      ];

      final ruleSetDefs = <Map<String, dynamic>>[];
      for (final tag in usedRuleSets) {
        if (tag.startsWith('geosite-')) {
          final rawSrs =
              'https://raw.githubusercontent.com/SagerNet/sing-geosite/rule-set/$tag.srs';
          ruleSetDefs.add({
            'tag': tag,
            'type': 'remote',
            'format': 'binary',
            'url': cfg.githubMirror.rewriteUrl(
              rawSrs,
              customPrefix: cfg.customGithubMirrorPrefix,
            ),
            'download_detour': pool.isNotEmpty ? 'proxy' : 'direct',
          });
        } else if (tag.startsWith('geoip-')) {
          final rawSrs =
              'https://raw.githubusercontent.com/SagerNet/sing-geoip/rule-set/$tag.srs';
          ruleSetDefs.add({
            'tag': tag,
            'type': 'remote',
            'format': 'binary',
            'url': cfg.githubMirror.rewriteUrl(
              rawSrs,
              customPrefix: cfg.customGithubMirrorPrefix,
            ),
            'download_detour': pool.isNotEmpty ? 'proxy' : 'direct',
          });
        }
      }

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
                'tag': 'bootstrap-dns',
                'type': 'udp',
                'server': _extractSingBoxIpOrHost(
                  dns.defaultNameserver.firstOrNull ?? '223.5.5.5',
                ),
              },
              _buildSingBoxDnsServer(
                'local-dns',
                dns.nameserver.firstOrNull ??
                    'https://dns.alidns.com/dns-query',
                domainResolver: 'bootstrap-dns',
              ),
              _buildSingBoxDnsServer(
                'remote-dns',
                dns.fallback.firstOrNull ?? 'https://dns.google/dns-query',
                detour: pool.isNotEmpty ? 'proxy' : null,
                domainResolver: 'local-dns',
              ),
              if (dns.enhancedMode == ProxyDnsEnhancedMode.fakeIp)
                {
                  'tag': 'fakeip',
                  'type': 'fakeip',
                  'inet4_range': dns.fakeIpRange,
                },
            ],
            'rules': [
              {'clash_mode': 'direct', 'server': 'local-dns'},
              {'clash_mode': 'global', 'server': 'remote-dns'},
              if (bypassSuffixes.isNotEmpty)
                {'domain_suffix': bypassSuffixes, 'server': 'local-dns'},
              if (dns.enhancedMode == ProxyDnsEnhancedMode.fakeIp)
                {
                  'query_type': ['A', 'AAAA'],
                  'server': 'fakeip',
                },
            ],
            'final': cfg.routingMode == ProxyRoutingMode.direct
                ? 'local-dns'
                : 'remote-dns',
            'strategy': dns.ipv6 ? 'prefer_ipv6' : 'ipv4_only',
          },
        'inbounds': [
          {
            'type': 'mixed',
            'tag': 'mixed-in',
            'listen': cfg.allowLan ? '0.0.0.0' : '127.0.0.1',
            'listen_port': effMixed,
          },
          if (cfg.effectiveIsolationMode == ProxyIsolationMode.systemTun)
            {
              'type': 'tun',
              'tag': 'tun-in',
              'address': ['172.19.0.1/30'],
              'stack': cfg.tunStack,
              'auto_route': true,
              'strict_route': true,
            },
        ],
        'outbounds': outbounds,
        'route': {
          'rules': singRules,
          if (ruleSetDefs.isNotEmpty) 'rule_set': ruleSetDefs,
          'final': cfg.routingMode == ProxyRoutingMode.direct
              ? 'direct'
              : 'proxy',
          'auto_detect_interface': true,
          if (dns.enable) 'default_domain_resolver': 'local-dns',
        },
      };
      return const JsonEncoder.withIndent('  ').convert(doc);
    }

    // Xray-core JSON
    final xrayRules = <Map<String, dynamic>>[
      for (final b in cfg.bypassDomains)
        {
          'type': 'field',
          if (b.contains('/'))
            'ip': [b]
          else
            'domain': ['domain:${b.replaceFirst(RegExp(r'^(\*\.|\+\.)'), '')}'],
          'outboundTag': 'direct',
        },
      for (final r in activeRules)
        {
          'type': 'field',
          if (r.type == ProxyRuleType.ipCidr || r.type == ProxyRuleType.ipCidr6)
            'ip': [r.pattern]
          else if (r.type == ProxyRuleType.dstPort)
            'port': r.pattern
          else if (r.type == ProxyRuleType.geoip)
            'ip': ['geoip:${r.pattern.toLowerCase()}']
          else
            'domain': [
              switch (r.type) {
                ProxyRuleType.domainSuffix => 'domain:${r.pattern}',
                ProxyRuleType.domain => 'full:${r.pattern}',
                ProxyRuleType.domainRegex => 'regexp:${r.pattern}',
                ProxyRuleType.geosite => 'geosite:${r.pattern}',
                _ => r.pattern,
              },
            ],
          'outboundTag': r.target == ProxyRuleTarget.reject
              ? 'block'
              : (r.target == ProxyRuleTarget.direct ? 'direct' : 'proxy'),
        },
    ];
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
        'rules': xrayRules,
      },
    };
    return const JsonEncoder.withIndent('  ').convert(xrayDoc);
  }

  static String _withMihomoDnsDetour(String raw, String detour) {
    final s = raw.trim();
    if (s.isEmpty || s.contains('#')) return s;
    return '$s#$detour';
  }

  static String _extractSingBoxIpOrHost(String raw) {
    final s = raw.trim();
    if (s.contains('://')) {
      return Uri.tryParse(s)?.host ?? '223.5.5.5';
    }
    return s.split(':').first.trim().isEmpty ? '223.5.5.5' : s.split(':').first;
  }

  static Map<String, dynamic> _buildSingBoxDnsServer(
    String tag,
    String rawAddr, {
    String? detour,
    String? domainResolver,
  }) {
    final s = rawAddr.trim();
    if (s.startsWith('https://')) {
      final u = Uri.tryParse(s);
      final host = (u?.host.isNotEmpty ?? false) ? u!.host : 'dns.google';
      final isIp = InternetAddress.tryParse(host) != null;
      return {
        'tag': tag,
        'type': 'https',
        'server': host,
        if (u != null && u.path.isNotEmpty && u.path != '/dns-query')
          'path': u.path,
        if (detour != null && detour != 'direct') 'detour': detour,
        if (!isIp && domainResolver != null) 'domain_resolver': domainResolver,
      };
    }
    if (s.startsWith('tls://')) {
      final u = Uri.tryParse(s);
      final host = (u?.host.isNotEmpty ?? false) ? u!.host : '1.1.1.1';
      final isIp = InternetAddress.tryParse(host) != null;
      return {
        'tag': tag,
        'type': 'tls',
        'server': host,
        if (detour != null && detour != 'direct') 'detour': detour,
        if (!isIp && domainResolver != null) 'domain_resolver': domainResolver,
      };
    }
    final host = _extractSingBoxIpOrHost(s);
    return {
      'tag': tag,
      'type': 'udp',
      'server': host,
      if (detour != null && detour != 'direct') 'detour': detour,
    };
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
        final priv = strParam(['private-key', 'privateKey']);
        final pub = strParam(['public-key', 'publicKey']);
        final psk = strParam(['preshared-key', 'pre-shared-key', 'psk']);
        final ip = strParam(['ip', 'address']);
        final ipv6 = strParam(['ipv6']);
        final mtu = int.tryParse(strParam(['mtu']) ?? '');
        if (priv != null) fields.add('private-key: ${_yamlQuoted(priv)}');
        if (pub != null) fields.add('public-key: ${_yamlQuoted(pub)}');
        if (psk != null) fields.add('preshared-key: ${_yamlQuoted(psk)}');
        if (ip != null) fields.add('ip: ${_yamlQuoted(ip)}');
        if (ipv6 != null) fields.add('ipv6: ${_yamlQuoted(ipv6)}');
        if (mtu != null) fields.add('mtu: $mtu');
      case ProxyProtocol.other:
        break;
    }

    final sec = strParam(['security', 'tls'])?.toLowerCase() ?? '';
    final enableTls =
        sec == 'tls' ||
        sec == 'reality' ||
        boolParam(['tls']) ||
        n.protocol == ProxyProtocol.trojan ||
        n.protocol == ProxyProtocol.hysteria2 ||
        n.protocol == ProxyProtocol.tuic;
    if (enableTls &&
        n.protocol != ProxyProtocol.socks5 &&
        n.protocol != ProxyProtocol.http &&
        n.protocol != ProxyProtocol.wireguard) {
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
      final fp =
          strParam(['fp', 'client-fingerprint']) ?? adv.globalClientFingerprint;
      if (fp.isNotEmpty) fields.add('client-fingerprint: ${_yamlQuoted(fp)}');
      final rawAlpn = pMap['alpn'];
      final alpnItems = rawAlpn is List
          ? rawAlpn
                .map((e) => _yamlQuoted('$e'.trim()))
                .where((e) => e != '""')
                .join(', ')
          : (strParam(['alpn']) ?? '')
                .split(',')
                .map((e) => _yamlQuoted(e.trim()))
                .where((e) => e != '""')
                .join(', ');
      if (alpnItems.isNotEmpty) fields.add('alpn: [$alpnItems]');
    }

    if (sec == 'reality' ||
        pMap['reality-opts'] is Map ||
        strParam(['pbk']) != null) {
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
      final woHeaders = wo['headers'] is Map
          ? (wo['headers'] as Map).cast<String, dynamic>()
          : const <String, dynamic>{};
      final path = strParam(['path']) ?? wo['path']?.toString() ?? '/';
      final hostHeader =
          strParam(['host']) ??
          woHeaders['Host']?.toString().trim() ??
          woHeaders['host']?.toString().trim() ??
          '';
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
      ProxyProtocol.wireguard => 'wireguard',
      _ => n.protocol.name,
    };
    final out = <String, dynamic>{
      'type': typeName,
      'tag': n.name,
      if (n.protocol != ProxyProtocol.wireguard) 'server': n.server,
      if (n.protocol != ProxyProtocol.wireguard) 'server_port': n.port,
    };
    final uuid = strParam(['uuid', 'id']);
    final password = strParam(['password', 'auth']);
    final cipher = strParam(['cipher', 'method', 'scy']);
    if (uuid != null) out['uuid'] = uuid;
    if (password != null) out['password'] = password;
    if (cipher != null && n.protocol == ProxyProtocol.ss) {
      out['method'] = cipher;
    } else if (n.protocol == ProxyProtocol.vmess) {
      out['security'] = cipher ?? 'auto';
      final aid = int.tryParse(strParam(['alterId', 'aid']) ?? '') ?? 0;
      out['alter_id'] = aid;
    }
    final flow = strParam(['flow']);
    if (flow != null) out['flow'] = flow;

    if (n.protocol == ProxyProtocol.hysteria2) {
      final obfsType = strParam(['obfs']);
      final obfsPw = strParam(['obfs-password']);
      if (obfsType != null && obfsType != 'none') {
        out['obfs'] = {
          'type': obfsType,
          if (obfsPw != null) 'password': obfsPw,
        };
      }
    } else if (n.protocol == ProxyProtocol.tuic) {
      out['congestion_control'] =
          strParam(['congestion_control', 'congestion-controller']) ?? 'bbr';
      out['udp_relay_mode'] =
          strParam(['udp_relay_mode', 'udp-relay-mode']) ?? 'native';
    } else if (n.protocol == ProxyProtocol.wireguard) {
      final priv = strParam(['private-key', 'privateKey']) ?? '';
      final pub = strParam(['public-key', 'publicKey']) ?? '';
      final ip = strParam(['ip', 'address']) ?? '172.16.0.2/32';
      out['local_address'] = ip.contains('/') ? [ip] : ['$ip/32'];
      if (priv.isNotEmpty) out['private_key'] = priv;
      out['peers'] = [
        {
          'server': n.server,
          'server_port': n.port,
          if (pub.isNotEmpty) 'public_key': pub,
        },
      ];
    }

    bool boolParam(List<String> keys) {
      for (final k in keys) {
        final raw = pMap[k];
        if (raw is bool) return raw;
        final s = raw?.toString().trim().toLowerCase();
        if (s == 'true' || s == '1') return true;
        if (s == 'false' || s == '0') return false;
      }
      return false;
    }

    final sec = strParam(['security', 'tls'])?.toLowerCase() ?? '';
    final pbk =
        strParam(['pbk']) ??
        (pMap['reality-opts'] is Map
            ? (pMap['reality-opts'] as Map)['public-key']?.toString()
            : null);
    final sid =
        strParam(['sid']) ??
        (pMap['reality-opts'] is Map
            ? (pMap['reality-opts'] as Map)['short-id']?.toString() ?? ''
            : '');
    final tlsEnabled =
        sec == 'tls' ||
        sec == 'reality' ||
        pbk != null ||
        boolParam(['tls']) ||
        n.protocol == ProxyProtocol.trojan ||
        n.protocol == ProxyProtocol.hysteria2 ||
        n.protocol == ProxyProtocol.tuic;
    if (tlsEnabled &&
        n.protocol != ProxyProtocol.socks5 &&
        n.protocol != ProxyProtocol.http &&
        n.protocol != ProxyProtocol.wireguard) {
      final fp =
          strParam(['fp', 'client-fingerprint']) ?? adv.globalClientFingerprint;
      final insecure =
          adv.globalSkipCertVerify ||
          boolParam(['skip-cert-verify', 'allowInsecure', 'insecure']);
      final rawAlpn = pMap['alpn'];
      final alpnList = rawAlpn is List
          ? rawAlpn.map((e) => '$e'.trim()).where((e) => e.isNotEmpty).toList()
          : (strParam(['alpn']) ?? '')
                .split(',')
                .map((e) => e.trim())
                .where((e) => e.isNotEmpty)
                .toList();
      out['tls'] = {
        'enabled': true,
        if (strParam(['sni', 'servername', 'host']) != null)
          'server_name': strParam(['sni', 'servername', 'host']),
        if (insecure) 'insecure': true,
        if (alpnList.isNotEmpty) 'alpn': alpnList,
        // sing-box QUIC protocols (hysteria2 / tuic) forbid uTLS at dial time
        if (fp.isNotEmpty &&
            n.protocol != ProxyProtocol.hysteria2 &&
            n.protocol != ProxyProtocol.tuic)
          'utls': {'enabled': true, 'fingerprint': fp},
        if ((sec == 'reality' || pbk != null) && pbk != null)
          'reality': {'enabled': true, 'public_key': pbk, 'short_id': sid},
      };
    }

    final net = strParam(['network', 'type', 'net'])?.toLowerCase();
    if (net == 'ws') {
      final wo = pMap['ws-opts'] is Map
          ? (pMap['ws-opts'] as Map).cast<String, dynamic>()
          : const <String, dynamic>{};
      final headerHost =
          strParam(['host']) ??
          (wo['headers'] is Map
              ? (wo['headers'] as Map)['Host']?.toString()
              : null);
      out['transport'] = {
        'type': 'ws',
        'path': strParam(['path']) ?? wo['path']?.toString() ?? '/',
        if (headerHost != null && headerHost.isNotEmpty)
          'headers': {'Host': headerHost},
      };
    } else if (net == 'grpc') {
      final go = pMap['grpc-opts'] is Map
          ? (pMap['grpc-opts'] as Map).cast<String, dynamic>()
          : const <String, dynamic>{};
      out['transport'] = {
        'type': 'grpc',
        'service_name':
            strParam(['serviceName', 'service-name']) ??
            go['grpc-service-name']?.toString() ??
            '',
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
    final ro = pMap['reality-opts'] is Map
        ? (pMap['reality-opts'] as Map).cast<String, dynamic>()
        : const <String, dynamic>{};
    final pbk = pMap['pbk']?.toString() ?? ro['public-key']?.toString() ?? '';
    final sid = pMap['sid']?.toString() ?? ro['short-id']?.toString() ?? '';
    bool xrayBool(String k) {
      final raw = pMap[k];
      if (raw is bool) return raw;
      final s = raw?.toString().trim().toLowerCase();
      return s == 'true' || s == '1';
    }

    final rawSec =
        pMap['security']?.toString().toLowerCase() ??
        (xrayBool('tls') ? 'tls' : '');
    final sec = pbk.isNotEmpty ? 'reality' : rawSec;
    final net =
        pMap['type']?.toString().toLowerCase() ??
        pMap['network']?.toString().toLowerCase() ??
        pMap['net']?.toString().toLowerCase() ??
        'tcp';
    final sni =
        pMap['sni']?.toString() ??
        pMap['servername']?.toString() ??
        pMap['host']?.toString() ??
        '';
    final fp =
        pMap['fp']?.toString() ??
        pMap['client-fingerprint']?.toString() ??
        adv.globalClientFingerprint;
    final wo = pMap['ws-opts'] is Map
        ? (pMap['ws-opts'] as Map).cast<String, dynamic>()
        : const <String, dynamic>{};
    final go = pMap['grpc-opts'] is Map
        ? (pMap['grpc-opts'] as Map).cast<String, dynamic>()
        : const <String, dynamic>{};
    return {
      'tag': 'proxy',
      'protocol': n.protocol == ProxyProtocol.socks5
          ? 'socks'
          : (n.protocol == ProxyProtocol.ss ? 'shadowsocks' : n.protocol.name),
      'settings': {
        if (n.protocol == ProxyProtocol.vless ||
            n.protocol == ProxyProtocol.vmess)
          'vnext': [
            {
              'address': n.server,
              'port': n.port,
              'users': [
                {
                  'id': uuid,
                  if (n.protocol == ProxyProtocol.vless) 'encryption': 'none',
                  if (n.protocol == ProxyProtocol.vmess)
                    'security': pMap['cipher']?.toString() ?? 'auto',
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
              if (pMap['username'] != null)
                'users': [
                  {'user': '${pMap['username']}', 'pass': pw},
                ],
              if (pMap['cipher'] != null) 'method': '${pMap['cipher']}',
            },
          ],
      },
      'streamSettings': {
        'network': net,
        if (sec.isNotEmpty) 'security': sec,
        if (sec == 'tls')
          'tlsSettings': {
            'allowInsecure':
                adv.globalSkipCertVerify ||
                xrayBool('skip-cert-verify') ||
                xrayBool('allowInsecure') ||
                xrayBool('insecure'),
            if (sni.isNotEmpty) 'serverName': sni,
            if (fp.isNotEmpty) 'fingerprint': fp,
          },
        if (sec == 'reality')
          'realitySettings': {
            if (sni.isNotEmpty) 'serverName': sni,
            if (fp.isNotEmpty) 'fingerprint': fp,
            'publicKey': pbk,
            if (sid.isNotEmpty) 'shortId': sid,
          },
        if (net == 'ws')
          'wsSettings': () {
            final woHeaders = wo['headers'] is Map
                ? (wo['headers'] as Map).cast<String, dynamic>()
                : const <String, dynamic>{};
            final hostHdr = (pMap['host']?.toString() ?? '').trim().isNotEmpty
                ? pMap['host'].toString().trim()
                : (woHeaders['Host']?.toString().trim() ??
                      woHeaders['host']?.toString().trim() ??
                      '');
            return {
              'path': pMap['path']?.toString() ?? wo['path']?.toString() ?? '/',
              if (hostHdr.isNotEmpty) 'headers': {'Host': hostHdr},
            };
          }(),
        if (net == 'grpc')
          'grpcSettings': {
            'serviceName':
                pMap['serviceName']?.toString() ??
                pMap['service-name']?.toString() ??
                go['grpc-service-name']?.toString() ??
                '',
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

  void _startOverviewPolling() {
    _overviewTimer?.cancel();
    _overviewTimer = Timer.periodic(const Duration(seconds: 3), (_) {
      if (isRunning.value) {
        unawaited(fetchControllerOverview());
      } else {
        _overviewTimer?.cancel();
      }
    });
  }

  static Future<bool> _waitForLocalPortListening(
    int port,
    Process? proc, {
    Duration timeout = const Duration(seconds: 25),
    VoidCallback? onPoll,
  }) async {
    var exited = false;
    if (proc != null) unawaited(proc.exitCode.then((_) => exited = true));
    final deadline = DateTime.now().add(timeout);
    while (DateTime.now().isBefore(deadline)) {
      if (exited) return false;
      onPoll?.call();
      try {
        final s = await Socket.connect(
          InternetAddress.loopbackIPv4,
          port,
          timeout: const Duration(milliseconds: 250),
        );
        await s.close();
        return true;
      } catch (_) {}
      await Future<void>.delayed(const Duration(milliseconds: 150));
    }
    return false;
  }

  /// 校验可执行文件魔数是否匹配当前宿主系统（拦截如 Windows 误下 darwin/ELF 二进制的情况）
  static String? validateHostBinaryFile(File file) {
    if (!file.existsSync()) return '内核可执行文件不存在';
    final len = file.lengthSync();
    if (len < 4) return '内核文件过小，疑似损坏';
    try {
      final raf = file.openSync(mode: FileMode.read);
      final hdr = raf.readSync(4);
      raf.closeSync();
      if (hdr.length < 4) return '无法读取内核文件头';
      final isPe = hdr[0] == 0x4D && hdr[1] == 0x5A; // MZ
      final isElf =
          hdr[0] == 0x7F && hdr[1] == 0x45 && hdr[2] == 0x4C && hdr[3] == 0x46;
      final isMachO =
          (hdr[0] == 0xFE &&
              hdr[1] == 0xED &&
              hdr[2] == 0xFA &&
              (hdr[3] == 0xCE || hdr[3] == 0xCF)) ||
          (hdr[3] == 0xFE &&
              hdr[2] == 0xED &&
              hdr[1] == 0xFA &&
              (hdr[0] == 0xCE || hdr[0] == 0xCF)) ||
          (hdr[0] == 0xCA &&
              hdr[1] == 0xFE &&
              hdr[2] == 0xBA &&
              hdr[3] == 0xBE) ||
          (hdr[0] == 0xBE &&
              hdr[1] == 0xBA &&
              hdr[2] == 0xFE &&
              hdr[3] == 0xCA);

      if (Platform.isWindows) {
        if (isMachO || isElf) {
          return '检测到旧版误下载的非 Windows 可执行内核（Mach-O/ELF），请更新或重下 Windows 内核';
        }
        if (len > 512 * 1024 && !isPe) {
          return '内核文件并非有效的 Windows PE 可执行程序，请重新下载';
        }
      } else if (Platform.isLinux || Platform.isAndroid) {
        if (isPe || isMachO) {
          return '检测到非 Linux/Android ELF 可执行内核，请重新下载适配版本';
        }
        if (len > 512 * 1024 && !isElf) {
          return '内核文件并非有效的 ELF 可执行程序，请重新下载';
        }
      } else if (Platform.isMacOS) {
        if (isPe || isElf) {
          return '检测到非 macOS Mach-O 可执行内核，请重新下载适配版本';
        }
        if (len > 512 * 1024 && !isMachO) {
          return '内核文件并非有效的 Mach-O 可执行程序，请重新下载';
        }
      }
    } catch (_) {}
    return null;
  }

  /// 检查已记录内核的本地二进制是否与当前宿主系统兼容
  String? hostBinaryErrorFor(ProxyCoreKind core) {
    final rec = config.value.installedCores[core.name];
    if (rec == null || rec.binaryPath.isEmpty) return null;
    final err = validateHostBinaryFile(File(rec.binaryPath));
    if (err == null) return null;
    return err;
  }

  /// 启动内置隔离环境代理内核
  Future<({bool ok, String message})> startProxy() => _serialize(_startProxy);

  Future<({bool ok, String message})> _startProxy() async {
    var cfg = config.value;
    if (!cfg.enabled) {
      return (ok: false, message: '代理总开关当前处于关闭状态，请先开启后再启动');
    }
    if (Platform.isIOS) {
      const msg = 'iOS 系统沙盒限制独立代理子进程常驻；需集成 PacketTunnel Extension 后使用';
      isRunning.value = false;
      statusMessage.value = msg;
      _appendLog(msg);
      return (ok: false, message: msg);
    }
    var installed = cfg.activeInstalledCore;
    if (installed == null || installed.binaryPath.isEmpty) {
      return (
        ok: false,
        message: '尚未下载 ${cfg.activeCore.label} 内核，请先从 GitHub 下载',
      );
    }
    if (cfg.onlyWhitelistedNodes && cfg.effectiveSelectableNodes.isEmpty) {
      return (ok: false, message: '已开启「仅白名单节点」，当前没有符合白名单条件的可用节点');
    }

    final binaryErr = validateHostBinaryFile(File(installed.binaryPath));
    if (binaryErr != null) {
      _appendLog('$binaryErr · 正在尝试自动重新下载修复...');
      try {
        final f = File(installed.binaryPath);
        if (f.existsSync()) f.deleteSync();
      } catch (_) {}
      if (testDioOverride == null) {
        final repaired = await downloadCore(cfg.activeCore);
        if (!repaired.ok) {
          statusMessage.value = '$binaryErr（自动修复失败: ${repaired.message}）';
          return (ok: false, message: statusMessage.value);
        }
        cfg = config.value;
        installed = cfg.activeInstalledCore;
        if (installed == null || installed.binaryPath.isEmpty) {
          return (ok: false, message: '内核自动修复后仍未就绪，请手动重下');
        }
      } else {
        return (ok: false, message: binaryErr);
      }
    }

    await _stopProxy();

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
        await _channel.invokeMethod<bool>('prepareCoreBinary', {
          'path': installed.binaryPath,
        });
        final started =
            await _channel.invokeMethod<bool>('startCoreProcess', {
              'core': cfg.activeCore.name,
              'binaryPath': installed.binaryPath,
              'configPath': confFile.path,
              'mixedPort': ports.mixed,
              'controllerPort': ports.controller,
              'transparentProxy': isSystemTun,
              'bypassDomains': cfg.bypassDomains,
            }) ??
            false;
        try {
          final nativeLogs = await _channel.invokeMethod<List<dynamic>>(
            'getProxyLogs',
          );
          if (nativeLogs != null) {
            for (final line in nativeLogs) {
              _appendLog('$line');
            }
          }
        } catch (_) {}
        if (!started) {
          isRunning.value = false;
          final tail = runtimeLogs.isNotEmpty ? ' · ${runtimeLogs.last}' : '';
          statusMessage.value = 'Android 内核启动失败（请确认 CPU 架构匹配且系统允许执行）$tail';
          return (ok: false, message: statusMessage.value);
        }
        if (!await _waitForLocalPortListening(ports.mixed, null)) {
          await _stopProxy();
          statusMessage.value = 'Android 代理未能在本机端口 ${ports.mixed} 就绪';
          return (ok: false, message: statusMessage.value);
        }
        isRunning.value = true;
        statusMessage.value =
            '内置隔离代理运行中 (${cfg.activeCore.label} :${ports.mixed} · API :${ports.controller})';
        unawaited(fetchControllerOverview());
        _startOverviewPolling();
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
          .transform(const Utf8Decoder(allowMalformed: true))
          .transform(const LineSplitter())
          .listen(_appendLog);
      _stderrSub = proc.stderr
          .transform(const Utf8Decoder(allowMalformed: true))
          .transform(const LineSplitter())
          .listen(_appendLog);

      statusMessage.value = '正在启动 ${cfg.activeCore.label}...';
      final listening = await _waitForLocalPortListening(
        ports.mixed,
        proc,
        onPoll: () {
          if (runtimeLogs.isNotEmpty) {
            final last = runtimeLogs.last;
            if (last.contains('GeoSite') ||
                last.contains('GeoIP') ||
                last.contains('MMDB') ||
                last.contains('download')) {
              statusMessage.value = '正在拉取地理规则库并初始化内核，请稍候...';
            }
          }
        },
      );
      if (!listening) {
        _desktopProcess = null;
        try {
          proc.kill();
        } catch (_) {}
        isRunning.value = false;
        final usefulLogs = runtimeLogs.where(
          (l) => !l.contains('内核未能在') && !l.contains('启动内核失败'),
        );
        final tail = usefulLogs.isNotEmpty ? ' · ${usefulLogs.last}' : '';
        statusMessage.value = '内核未能在 127.0.0.1:${ports.mixed} 就绪$tail';
        _appendLog(statusMessage.value);
        return (ok: false, message: statusMessage.value);
      }

      unawaited(
        proc.exitCode.then((code) {
          _appendLog('内核进程退出 (exitCode=$code)');
          if (identical(_desktopProcess, proc)) {
            _desktopProcess = null;
            _overviewTimer?.cancel();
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
      _startOverviewPolling();
      return (ok: true, message: statusMessage.value);
    } catch (e) {
      await _stopProxy();
      final concise = e is ProcessException
          ? '无法执行内核进程 (${e.message.trim()})'
          : '$e'.split('\n').first;
      statusMessage.value = '启动内核失败: $concise';
      _appendLog('启动内核失败: $e');
      return (ok: false, message: statusMessage.value);
    }
  }

  Future<void> stopProxy() => _serialize(_stopProxy);

  Future<void> _stopProxy() async {
    isRunning.value = false;
    _overviewTimer?.cancel();
    _overviewTimer = null;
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
