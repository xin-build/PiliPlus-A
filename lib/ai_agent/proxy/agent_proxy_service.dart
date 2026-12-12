import 'dart:async';
import 'dart:convert';
import 'dart:ffi' as ffi;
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

/// AI Agent 内置开源多内核代理中心（Mihomo / FlClash / sing-box / NekoBox / Xray）
///
/// 默认关闭、默认不预装或后台自动下载任何内核；仅在用户主动启用并从 GitHub 下载内核后激活。
class AgentProxyService {
  AgentProxyService._() {
    _loadFromStorage();
  }

  static final AgentProxyService instance = AgentProxyService._();
  static const MethodChannel _channel = MethodChannel(
    'com.example.piliplus/agent_proxy',
  );

  /// 单元测试可注入自定义 Dio / 测速回调，避免真实联网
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

  String? get activeHttpProxyUrl =>
      (isEnabled && isRunning.value)
          ? 'http://127.0.0.1:${config.value.mixedPort}'
          : null;

  String? get activeSocksProxyUrl =>
      (isEnabled && isRunning.value)
          ? 'socks5://127.0.0.1:${config.value.socksPort}'
          : null;

  Map<String, String> envVarsForSubprocess({bool forLinuxContainer = false}) {
    final cfg = config.value;
    if (!cfg.enabled || !isRunning.value) return const {};
    if (forLinuxContainer && !cfg.applyToLinuxContainer) return const {};
    if (!forLinuxContainer && !cfg.applyToAiAgent) return const {};
    final httpUrl = 'http://127.0.0.1:${cfg.mixedPort}';
    final socksUrl = 'socks5://127.0.0.1:${cfg.socksPort}';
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

  /// 为 AI Agent HTTP 后端（OpenAI / Anthropic / Gemini）构建可选内置代理透传的 Dio 实例
  Dio createProxiedDio(BaseOptions options) {
    final dio = Dio(options);
    final cfg = config.value;
    if (cfg.enabled && isRunning.value && cfg.applyToAiAgent) {
      final hostPort = '127.0.0.1:${cfg.mixedPort}';
      dio.httpClientAdapter = IOHttpClientAdapter(
        createHttpClient: () {
          final client = HttpClient();
          client.findProxy = (uri) {
            final host = uri.host.toLowerCase();
            if (host == 'localhost' || host == '127.0.0.1' || host == '::1') {
              return 'DIRECT';
            }
            return 'PROXY $hostPort; DIRECT';
          };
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
    if (runtimeLogs.length > 200) {
      runtimeLogs.removeRange(0, runtimeLogs.length - 200);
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

  Dio _createDio() =>
      testDioOverride ??
      Dio(
        BaseOptions(
          connectTimeout: const Duration(seconds: 15),
          receiveTimeout: const Duration(seconds: 120),
          headers: const {
            'User-Agent': 'PiliPlus-A/2.2.1 (OpenSource Proxy Client)',
            'Accept': 'application/vnd.github+json',
          },
        ),
      );

  static String _currentTargetOsToken() {
    if (Platform.isWindows) return 'windows';
    if (Platform.isAndroid) return 'android';
    if (Platform.isIOS) return 'ios';
    if (Platform.isMacOS) return 'darwin';
    return 'linux';
  }

  static String _currentTargetArchToken() {
    switch (ffi.Abi.current()) {
      case ffi.Abi.androidArm64:
      case ffi.Abi.iosArm64:
      case ffi.Abi.linuxArm64:
      case ffi.Abi.macosArm64:
      case ffi.Abi.windowsArm64:
        return 'arm64';
      case ffi.Abi.androidArm:
      case ffi.Abi.linuxArm:
        return 'armv7';
      default:
        if (Platform.isAndroid || Platform.isIOS) return 'arm64';
        return 'amd64';
    }
  }

  /// 为不同开源项目的 GitHub Release 资产匹配当前系统与 CPU 架构的最佳安装包
  static Map<String, dynamic>? selectBestReleaseAsset(
    ProxyCoreKind core,
    List<dynamic> assets, {
    String? osOverride,
    String? archOverride,
  }) {
    final os = (osOverride ?? _currentTargetOsToken()).toLowerCase();
    final arch = (archOverride ?? _currentTargetArchToken()).toLowerCase();
    final archAliases = switch (arch) {
      'arm64' => const ['arm64', 'aarch64'],
      'amd64' => const ['amd64', 'x86_64', 'x64', 'win64', '64'],
      'armv7' => const ['armv7', 'arm32'],
      _ => [arch],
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
          lower.contains('.deb') ||
          lower.contains('.rpm')) {
        return -100;
      }
      var score = 0;
      if (osAliases.any(lower.contains)) {
        score += 50;
      } else if (os == 'android' && lower.contains('linux') && lower.contains('arm64')) {
        score += 20;
      } else {
        return -10;
      }
      if (archAliases.any(lower.contains)) {
        score += 40;
      } else if (lower.contains('universal')) {
        score += 25;
      } else if (lower.contains('386') || lower.contains('mips') || lower.contains('riscv')) {
        return -20;
      }
      if (lower.endsWith('.zip') ||
          lower.endsWith('.tar.gz') ||
          lower.endsWith('.tgz') ||
          lower.endsWith('.gz')) {
        score += 12;
      }
      if (core == ProxyCoreKind.mihomo && lower.contains('compatible')) {
        score -= 4;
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

  /// 从 GitHub Releases 检测指定内核最新版本（支持国内加速镜像）
  Future<({CoreReleaseInfo? info, bool hasUpdate, String? error})>
  checkCoreUpdate(ProxyCoreKind core) async {
    try {
      final dio = _createDio();
      final cfg = config.value;
      final rawApi =
          'https://api.github.com/repos/${core.githubRepo}/releases/latest';
      final apiUrl = cfg.githubMirror.rewriteUrl(
        rawApi,
        customPrefix: cfg.customGithubMirrorPrefix,
      );
      final resp = await dio.get<dynamic>(apiUrl);
      final data = resp.data;
      if (data is! Map) {
        return (info: null, hasUpdate: false, error: 'GitHub API 响应格式异常');
      }
      final tag = data['tag_name']?.toString() ?? '';
      final assets = data['assets'] as List? ?? const [];
      final picked = selectBestReleaseAsset(core, assets);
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
            : 'https://github.com/${core.githubRepo}/releases/tag/$tag',
        sizeBytes: (picked?['size'] as num?)?.toInt() ?? 0,
        publishedAt: data['published_at']?.toString() ?? '',
        body: data['body']?.toString() ?? '',
      );
      latestReleases[core] = info;
      final installed = cfg.installedCores[core.name]?.version ?? '';
      final hasUpdate = tag.isNotEmpty && installed != tag;
      return (info: info, hasUpdate: hasUpdate, error: null);
    } catch (e) {
      return (info: null, hasUpdate: false, error: '$e');
    }
  }

  /// 按需从 GitHub 下载并解压安装代理内核
  Future<({bool ok, String message})> downloadCore(ProxyCoreKind core) async {
    if (isDownloading.value) {
      return (ok: false, message: '已有内核正在下载中');
    }
    isDownloading.value = true;
    downloadProgress.value = 0.0;
    statusMessage.value = '正在检测 ${core.label} GitHub Release...';
    _appendLog('开始检测并下载 ${core.label} (${core.githubRepo})');

    try {
      final check = await checkCoreUpdate(core);
      final info = check.info;
      if (info == null || info.downloadUrl.isEmpty) {
        statusMessage.value = '获取 ${core.label} 下载地址失败: ${check.error ?? "无匹配资产"}';
        return (ok: false, message: statusMessage.value);
      }

      final dir = Directory(p.join(coresDir, core.name));
      if (!dir.existsSync()) {
        dir.createSync(recursive: true);
      }
      final archivePath = p.join(dir.path, info.assetName);

      final dio = _createDio();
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
      );
      await _saveConfig(
        config.value.copyWith(
          installedCores: nextCores,
          activeCore: core,
        ),
      );
      statusMessage.value = '内核 ${core.label} ${info.tagName} 下载安装完成';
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
    final expectedNames = switch (core) {
      ProxyCoreKind.mihomo || ProxyCoreKind.flclash => [
        'mihomo$exeSuffix',
        'clash$exeSuffix',
      ],
      ProxyCoreKind.singBox || ProxyCoreKind.nekobox => ['sing-box$exeSuffix'],
      ProxyCoreKind.xray => ['xray$exeSuffix'],
    };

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
            baseLower == 'xray') {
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

    // 直接二进制或 APK 安装包回退保留文件自身
    return archiveFile;
  }

  /// 解析并导入订阅链接（支持网络订阅与直接粘贴分享链/Base64/Clash YAML）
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

    if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) {
      try {
        final dio = _createDio();
        final resp = await dio.get<String>(
          trimmed,
          options: Options(
            headers: const {'User-Agent': 'clash-verge/v2.0.0'},
            responseType: ResponseType.plain,
          ),
        );
        rawBody = resp.data ?? '';
        final userInfo = resp.headers.value('subscription-userinfo') ?? '';
        for (final part in userInfo.split(';')) {
          final kv = part.trim().split('=');
          if (kv.length != 2) continue;
          final v = int.tryParse(kv[1].trim()) ?? 0;
          if (kv[0] == 'upload') upload = v;
          if (kv[0] == 'download') download = v;
          if (kv[0] == 'total') total = v;
        }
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
    if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) {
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

  /// 解析 Base64 / 多行分享链接 (vmess/vless/ss/trojan/hy2/tuic/socks) 或 Clash YAML `proxies:`
  static List<ProxyNode> parseSubscriptionContent(
    String raw, {
    String subscriptionId = 'manual',
  }) {
    var content = raw.trim();
    if (content.isEmpty) return const [];

    // 检测是否整体为 Base64 编码的节点列表
    if (!content.contains('://') && !content.contains('proxies:')) {
      final decoded = _tryDecodeBase64Utf8(content);
      if (decoded != null &&
          (decoded.contains('://') || decoded.contains('proxies:'))) {
        content = decoded;
      }
    }

    final nodes = <ProxyNode>[];
    var seq = 0;

    // 1) Clash YAML 内联 `- {name: ..., type: ..., server: ..., port: ...}` 行解析
    if (content.contains('proxies:') || content.contains('server:')) {
      final yamlFlowExp = RegExp(r'-\s*\{([^}]+)\}');
      for (final m in yamlFlowExp.allMatches(content)) {
        final body = m.group(1) ?? '';
        final kv = <String, String>{};
        for (final entry in body.split(',')) {
          final idx = entry.indexOf(':');
          if (idx <= 0) continue;
          final k = entry.substring(0, idx).trim();
          final v = entry
              .substring(idx + 1)
              .trim()
              .replaceAll(RegExp(r'''^['"]|['"]$'''), '');
          kv[k] = v;
        }
        final server = kv['server'] ?? '';
        final port = int.tryParse(kv['port'] ?? '') ?? 0;
        if (server.isNotEmpty && port > 0) {
          nodes.add(
            ProxyNode(
              id: '${subscriptionId}_yaml_${seq++}',
              name: kv['name']?.isNotEmpty == true ? kv['name']! : '$server:$port',
              protocol: _mapTypeToken(kv['type']),
              server: server,
              port: port,
              params: kv,
              subscriptionId: subscriptionId,
            ),
          );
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

    final uri = Uri.tryParse(rawUri);
    if (uri == null || uri.host.isEmpty) return null;
    final proto = _mapTypeToken(uri.scheme);
    if (proto == ProxyProtocol.other) return null;
    final fragment = Uri.decodeComponent(uri.fragment).trim();
    final port = uri.hasPort ? uri.port : 443;
    return ProxyNode(
      id: id,
      name: fragment.isNotEmpty ? fragment : '${uri.host}:$port',
      protocol: proto,
      server: uri.host,
      port: port,
      rawUri: rawUri,
      params: uri.queryParameters,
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
      await _writeRuntimeConfigFile();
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
    await _saveConfig(config.value.copyWith(rules: rules));
  }

  Future<void> removeRule(String id) async {
    final rules = config.value.rules.where((r) => r.id != id).toList();
    await _saveConfig(config.value.copyWith(rules: rules));
  }

  Future<void> addBypassDomain(String domain) async {
    final cleaned = domain.trim();
    if (cleaned.isEmpty) return;
    final set = List<String>.from(config.value.bypassDomains);
    if (!set.contains(cleaned)) {
      set.add(cleaned);
      await _saveConfig(config.value.copyWith(bypassDomains: set));
    }
  }

  Future<void> removeBypassDomain(String domain) async {
    final next = config.value.bypassDomains.where((d) => d != domain).toList();
    await _saveConfig(config.value.copyWith(bypassDomains: next));
  }

  Future<int?> testNodeLatency(String nodeId) async {
    final idx = config.value.nodes.indexWhere((n) => n.id == nodeId);
    if (idx < 0) return null;
    final node = config.value.nodes[idx];
    int? ms;
    if (testLatencyOverride != null) {
      ms = await testLatencyOverride!(node);
    } else {
      final sw = Stopwatch()..start();
      try {
        final socket = await Socket.connect(
          node.server,
          node.port,
          timeout: const Duration(seconds: 4),
        );
        sw.stop();
        await socket.close();
        ms = sw.elapsedMilliseconds.clamp(1, 9999);
      } catch (_) {
        ms = -1;
      }
    }
    final nextNodes = List<ProxyNode>.from(config.value.nodes);
    nextNodes[idx] = node.copyWith(latencyMs: ms);
    await _saveConfig(config.value.copyWith(nodes: nextNodes));
    return ms;
  }

  Future<void> testAllLatencies() async {
    final ids = config.value.nodes.map((e) => e.id).toList();
    for (final id in ids) {
      await testNodeLatency(id);
    }
  }

  /// 生成与当前所选开源内核匹配的配置（Mihomo YAML / sing-box JSON / Xray JSON）
  String generateCoreConfigContent([ProxyCoreKind? coreOverride]) {
    final cfg = config.value;
    final core = coreOverride ?? cfg.activeCore;
    final pool = cfg.effectiveSelectableNodes;
    final selected = cfg.activeNode;
    final activeRules = cfg.rules.where((r) => r.enabled).toList();

    if (core == ProxyCoreKind.mihomo || core == ProxyCoreKind.flclash) {
      final buf = StringBuffer()
        ..writeln('# Generated by PiliPlus AI Agent Proxy (${core.label})')
        ..writeln('mixed-port: ${cfg.mixedPort}')
        ..writeln('socks-port: ${cfg.socksPort}')
        ..writeln('allow-lan: ${cfg.allowLan}')
        ..writeln('mode: ${cfg.routingMode.name}')
        ..writeln('log-level: info')
        ..writeln('external-controller: 127.0.0.1:${cfg.controllerPort}')
        ..writeln('skip-auth-prefixes: ["127.0.0.1/8", "::1/128"]');

      if (cfg.transparentProxy) {
        buf
          ..writeln('tun:')
          ..writeln('  enable: true')
          ..writeln('  stack: ${cfg.tunStack}')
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
          final safeName = n.name.replaceAll('"', '\\"');
          final typeName = switch (n.protocol) {
            ProxyProtocol.hysteria2 => 'hysteria2',
            ProxyProtocol.socks5 => 'socks5',
            _ => n.protocol.name,
          };
          buf.writeln(
            '  - {name: "$safeName", type: $typeName, server: ${n.server}, port: ${n.port}}',
          );
        }
      }

      buf
        ..writeln('proxy-groups:')
        ..writeln('  - name: PROXY')
        ..writeln('    type: select')
        ..writeln('    proxies:');
      if (selected != null) {
        buf.writeln('      - "${selected.name.replaceAll('"', '\\"')}"');
      }
      for (final n in pool) {
        if (n.id != selected?.id) {
          buf.writeln('      - "${n.name.replaceAll('"', '\\"')}"');
        }
      }
      buf.writeln('      - DIRECT');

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
      buf.writeln(
        cfg.routingMode == ProxyRoutingMode.direct
            ? '  - MATCH,DIRECT'
            : '  - MATCH,PROXY',
      );
      return buf.toString();
    }

    if (core == ProxyCoreKind.singBox || core == ProxyCoreKind.nekobox) {
      final singRules = <Map<String, dynamic>>[];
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
          case ProxyRuleType.ipCidr:
            singRules.add({'ip_cidr': [r.pattern], 'outbound': out});
          case ProxyRuleType.processName:
            singRules.add({'process_name': [r.pattern], 'outbound': out});
        }
      }
      final doc = <String, dynamic>{
        'log': {'level': 'info'},
        'inbounds': [
          {
            'type': 'mixed',
            'tag': 'mixed-in',
            'listen': cfg.allowLan ? '0.0.0.0' : '127.0.0.1',
            'listen_port': cfg.mixedPort,
          },
          if (cfg.transparentProxy)
            {
              'type': 'tun',
              'tag': 'tun-in',
              'stack': cfg.tunStack,
              'auto_route': true,
              'strict_route': true,
            },
        ],
        'outbounds': [
          if (selected != null)
            {
              'type': switch (selected.protocol) {
                ProxyProtocol.socks5 => 'socks',
                ProxyProtocol.hysteria2 => 'hysteria2',
                _ => selected.protocol.name,
              },
              'tag': 'proxy',
              'server': selected.server,
              'server_port': selected.port,
            }
          else
            {'type': 'direct', 'tag': 'proxy'},
          {'type': 'direct', 'tag': 'direct'},
          {'type': 'block', 'tag': 'block'},
        ],
        'route': {
          'rules': singRules,
          'final': cfg.routingMode == ProxyRoutingMode.direct ? 'direct' : 'proxy',
        },
      };
      return const JsonEncoder.withIndent('  ').convert(doc);
    }

    // Xray-core JSON
    final xrayDoc = {
      'log': {'loglevel': 'warning'},
      'inbounds': [
        {
          'port': cfg.mixedPort,
          'listen': cfg.allowLan ? '0.0.0.0' : '127.0.0.1',
          'protocol': 'http',
        },
        {
          'port': cfg.socksPort,
          'listen': cfg.allowLan ? '0.0.0.0' : '127.0.0.1',
          'protocol': 'socks',
          'settings': {'udp': true},
        },
      ],
      'outbounds': [
        {
          'tag': 'proxy',
          'protocol': selected?.protocol.name ?? 'freedom',
          if (selected != null)
            'settings': {
              'vnext': [
                {'address': selected.server, 'port': selected.port},
              ],
            },
        },
        {'tag': 'direct', 'protocol': 'freedom'},
        {'tag': 'block', 'protocol': 'blackhole'},
      ],
      'routing': {
        'domainStrategy': 'AsIs',
        'rules': [
          for (final r in activeRules)
            {
              'type': 'field',
              'domain': [
                r.type == ProxyRuleType.domainSuffix
                    ? 'domain:${r.pattern}'
                    : r.pattern,
              ],
              'outboundTag': r.target.name,
            },
        ],
      },
    };
    return const JsonEncoder.withIndent('  ').convert(xrayDoc);
  }

  Future<File> _writeRuntimeConfigFile() async {
    final dir = Directory(runtimeDir);
    if (!dir.existsSync()) dir.createSync(recursive: true);
    final isYaml = config.value.activeCore == ProxyCoreKind.mihomo ||
        config.value.activeCore == ProxyCoreKind.flclash;
    final file = File(p.join(dir.path, isYaml ? 'config.yaml' : 'config.json'));
    await file.writeAsString(generateCoreConfigContent());
    return file;
  }

  /// 启动当前已下载的代理内核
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
    final confFile = await _writeRuntimeConfigFile();

    try {
      if (Platform.isAndroid) {
        if (cfg.transparentProxy) {
          final granted =
              await _channel.invokeMethod<bool>('requestVpnPermission') ?? false;
          if (!granted) {
            return (ok: false, message: '已请求 Android 透明代理 (VPN) 权限，授权后请重试');
          }
        }
        final started =
            await _channel.invokeMethod<bool>('startCoreProcess', {
              'core': cfg.activeCore.name,
              'binaryPath': installed.binaryPath,
              'configPath': confFile.path,
              'mixedPort': cfg.mixedPort,
              'transparentProxy': cfg.transparentProxy,
              'bypassDomains': cfg.bypassDomains,
            }) ??
            false;
        isRunning.value = started;
        statusMessage.value = started
            ? '代理运行中 (${cfg.activeCore.label} :${cfg.mixedPort})'
            : 'Android 内核启动失败（请确认已下载对应 ABI 核心二进制）';
        return (ok: started, message: statusMessage.value);
      }

      if (Platform.isIOS) {
        final res = await _channel.invokeMapMethod<String, dynamic>(
          'setSystemProxyConfig',
          {
            'core': cfg.activeCore.name,
            'configPath': confFile.path,
            'mixedPort': cfg.mixedPort,
            'socksPort': cfg.socksPort,
            'transparentProxy': cfg.transparentProxy,
          },
        );
        final tunnelReady = res?['tunnelReady'] == true;
        isRunning.value = true;
        statusMessage.value = tunnelReady
            ? 'iOS PacketTunnel + 本地代理已就绪 (:${cfg.mixedPort})'
            : 'iOS 代理策略已加载 (本地配置已就绪；系统全局 TUN 需签发 NetworkExtension 权限)';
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

      final proc = await Process.start(installed.binaryPath, args);
      _desktopProcess = proc;
      _stdoutSub = proc.stdout
          .transform(utf8.decoder)
          .transform(const LineSplitter())
          .listen(_appendLog);
      _stderrSub = proc.stderr
          .transform(utf8.decoder)
          .transform(const LineSplitter())
          .listen(_appendLog);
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
      statusMessage.value = '代理运行中 (${cfg.activeCore.label} :${cfg.mixedPort})';
      _appendLog(statusMessage.value);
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
    statusMessage.value = config.value.enabled ? '代理已停止' : '未启用（默认关闭）';
    _appendLog('代理服务已停止');
  }
}
