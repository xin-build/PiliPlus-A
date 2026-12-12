import 'dart:convert';
import 'dart:io' show Platform;

enum ProxyCoreKind {
  mihomo(
    'Mihomo (Clash.Meta)',
    'MetaCubeX/mihomo',
    'FlClash / ClashMeta 同源高性能多协议内核（YAML 规则完整）',
  ),
  singBox(
    'sing-box',
    'SagerNet/sing-box',
    'NekoBox / sing-box 通用轻量核心，原生支持 Reality / Hysteria2 / TUIC / TUN',
  ),
  xray(
    'Xray-core',
    'XTLS/Xray-core',
    'XTLS Vision / Reality / SplitHTTP 核心（v2rayNG / Nekoray 同源）',
  ),
  flclash(
    'FlClash 客户端内核',
    'chen08209/FlClash',
    '开源 FlClash（Mihomo 核心）多端发布与配置兼容通道',
  ),
  nekobox(
    'NekoBox 核心通道',
    'MatsuriDayo/NekoBoxForAndroid',
    '开源 NekoBox（sing-box 核心）Android/桌面多协议通道',
  );

  const ProxyCoreKind(this.label, this.githubRepo, this.desc);
  final String label;
  final String githubRepo;
  final String desc;

  static ProxyCoreKind fromName(String? raw) => values.firstWhere(
    (e) => e.name == raw || e.githubRepo == raw,
    orElse: () => ProxyCoreKind.mihomo,
  );
}

enum GithubMirror {
  direct('GitHub 直连', ''),
  ghproxy('gh-proxy 镜像', 'https://gh-proxy.com/'),
  kkgithub('kkgithub 加速', 'https://kkgithub.com/'),
  custom('自定义 GitHub 反代前缀', '');

  const GithubMirror(this.label, this.prefix);
  final String label;
  final String prefix;

  static GithubMirror fromName(String? raw) => values.firstWhere(
    (e) => e.name == raw,
    orElse: () => GithubMirror.direct,
  );

  String rewriteUrl(String url, {String customPrefix = ''}) {
    final trimmed = url.trim();
    if (trimmed.isEmpty) return trimmed;
    final p = this == custom ? customPrefix.trim() : prefix;
    if (p.isEmpty) return trimmed;
    final normalizedPrefix = p.endsWith('/') ? p : '$p/';
    if (trimmed.startsWith('https://api.github.com/') &&
        this == kkgithub) {
      return trimmed.replaceFirst(
        'https://api.github.com/',
        'https://api.kkgithub.com/',
      );
    }
    if (trimmed.startsWith('https://github.com/')) {
      return '$normalizedPrefix$trimmed';
    }
    return trimmed;
  }
}

enum ProxyProtocol {
  vmess('VMess'),
  vless('VLESS'),
  ss('Shadowsocks'),
  trojan('Trojan'),
  hysteria2('Hysteria2'),
  tuic('TUIC'),
  socks5('SOCKS5'),
  http('HTTP'),
  other('其他');

  const ProxyProtocol(this.label);
  final String label;

  static ProxyProtocol fromName(String? raw) => values.firstWhere(
    (e) => e.name == raw,
    orElse: () => ProxyProtocol.other,
  );
}

enum ProxyRoutingMode {
  rule('规则分流', 'AI / GitHub 走代理，B 站及大陆域名直连'),
  global('全局代理', '除本地回环外所有流量通过选定节点转发'),
  direct('全部直连', '仅本地测试/保留配置，不代理出站');

  const ProxyRoutingMode(this.label, this.desc);
  final String label;
  final String desc;

  static ProxyRoutingMode fromName(String? raw) => values.firstWhere(
    (e) => e.name == raw,
    orElse: () => ProxyRoutingMode.rule,
  );
}

enum ProxyRuleType {
  domainSuffix('DOMAIN-SUFFIX', '域名后缀'),
  domainKeyword('DOMAIN-KEYWORD', '域名关键字'),
  domain('DOMAIN', '精确域名'),
  ipCidr('IP-CIDR', 'IP 段'),
  processName('PROCESS-NAME', '进程名');

  const ProxyRuleType(this.clashToken, this.label);
  final String clashToken;
  final String label;

  static ProxyRuleType fromName(String? raw) => values.firstWhere(
    (e) => e.name == raw || e.clashToken == raw,
    orElse: () => ProxyRuleType.domainSuffix,
  );
}

enum ProxyRuleTarget {
  proxy('PROXY', '走代理节点'),
  direct('DIRECT', '直连放行 (白名单)'),
  reject('REJECT', '拦截阻断');

  const ProxyRuleTarget(this.clashToken, this.label);
  final String clashToken;
  final String label;

  static ProxyRuleTarget fromName(String? raw) => values.firstWhere(
    (e) => e.name == raw || e.clashToken == raw,
    orElse: () => ProxyRuleTarget.proxy,
  );
}

class ProxyRule {
  const ProxyRule({
    required this.id,
    required this.type,
    required this.pattern,
    required this.target,
    this.enabled = true,
    this.comment = '',
  });

  final String id;
  final ProxyRuleType type;
  final String pattern;
  final ProxyRuleTarget target;
  final bool enabled;
  final String comment;

  String toClashRuleLine() => '${type.clashToken},$pattern,${target.clashToken}';

  ProxyRule copyWith({
    ProxyRuleType? type,
    String? pattern,
    ProxyRuleTarget? target,
    bool? enabled,
    String? comment,
  }) => ProxyRule(
    id: id,
    type: type ?? this.type,
    pattern: pattern ?? this.pattern,
    target: target ?? this.target,
    enabled: enabled ?? this.enabled,
    comment: comment ?? this.comment,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'type': type.name,
    'pattern': pattern,
    'target': target.name,
    'enabled': enabled,
    'comment': comment,
  };

  factory ProxyRule.fromJson(Map<String, dynamic> json) => ProxyRule(
    id: json['id']?.toString() ?? '',
    type: ProxyRuleType.fromName(json['type']?.toString()),
    pattern: json['pattern']?.toString() ?? '',
    target: ProxyRuleTarget.fromName(json['target']?.toString()),
    enabled: json['enabled'] as bool? ?? true,
    comment: json['comment']?.toString() ?? '',
  );
}

class ProxyNode {
  const ProxyNode({
    required this.id,
    required this.name,
    required this.protocol,
    required this.server,
    required this.port,
    this.rawUri = '',
    this.params = const {},
    this.whitelisted = false,
    this.latencyMs,
    this.subscriptionId = 'manual',
  });

  final String id;
  final String name;
  final ProxyProtocol protocol;
  final String server;
  final int port;
  final String rawUri;
  final Map<String, dynamic> params;
  final bool whitelisted;
  final int? latencyMs;
  final String subscriptionId;

  ProxyNode copyWith({
    String? name,
    bool? whitelisted,
    int? latencyMs,
    bool clearLatency = false,
  }) => ProxyNode(
    id: id,
    name: name ?? this.name,
    protocol: protocol,
    server: server,
    port: port,
    rawUri: rawUri,
    params: params,
    whitelisted: whitelisted ?? this.whitelisted,
    latencyMs: clearLatency ? null : (latencyMs ?? this.latencyMs),
    subscriptionId: subscriptionId,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'protocol': protocol.name,
    'server': server,
    'port': port,
    'rawUri': rawUri,
    'params': params,
    'whitelisted': whitelisted,
    if (latencyMs != null) 'latencyMs': latencyMs,
    'subscriptionId': subscriptionId,
  };

  factory ProxyNode.fromJson(Map<String, dynamic> json) => ProxyNode(
    id: json['id']?.toString() ?? '',
    name: json['name']?.toString() ?? '未命名节点',
    protocol: ProxyProtocol.fromName(json['protocol']?.toString()),
    server: json['server']?.toString() ?? '',
    port: (json['port'] as num?)?.toInt() ?? 443,
    rawUri: json['rawUri']?.toString() ?? '',
    params: (json['params'] as Map?)?.cast<String, dynamic>() ?? const {},
    whitelisted: json['whitelisted'] as bool? ?? false,
    latencyMs: (json['latencyMs'] as num?)?.toInt(),
    subscriptionId: json['subscriptionId']?.toString() ?? 'manual',
  );
}

class ProxySubscription {
  const ProxySubscription({
    required this.id,
    required this.name,
    required this.url,
    this.updatedAtMs = 0,
    this.nodeCount = 0,
    this.uploadBytes = 0,
    this.downloadBytes = 0,
    this.totalBytes = 0,
  });

  final String id;
  final String name;
  final String url;
  final int updatedAtMs;
  final int nodeCount;
  final int uploadBytes;
  final int downloadBytes;
  final int totalBytes;

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'url': url,
    'updatedAtMs': updatedAtMs,
    'nodeCount': nodeCount,
    'uploadBytes': uploadBytes,
    'downloadBytes': downloadBytes,
    'totalBytes': totalBytes,
  };

  factory ProxySubscription.fromJson(Map<String, dynamic> json) =>
      ProxySubscription(
        id: json['id']?.toString() ?? '',
        name: json['name']?.toString() ?? '订阅',
        url: json['url']?.toString() ?? '',
        updatedAtMs: (json['updatedAtMs'] as num?)?.toInt() ?? 0,
        nodeCount: (json['nodeCount'] as num?)?.toInt() ?? 0,
        uploadBytes: (json['uploadBytes'] as num?)?.toInt() ?? 0,
        downloadBytes: (json['downloadBytes'] as num?)?.toInt() ?? 0,
        totalBytes: (json['totalBytes'] as num?)?.toInt() ?? 0,
      );
}

class InstalledCoreRecord {
  const InstalledCoreRecord({
    required this.core,
    required this.version,
    required this.binaryPath,
    required this.installedAtMs,
    this.sizeBytes = 0,
  });

  final ProxyCoreKind core;
  final String version;
  final String binaryPath;
  final int installedAtMs;
  final int sizeBytes;

  Map<String, dynamic> toJson() => {
    'core': core.name,
    'version': version,
    'binaryPath': binaryPath,
    'installedAtMs': installedAtMs,
    'sizeBytes': sizeBytes,
  };

  factory InstalledCoreRecord.fromJson(Map<String, dynamic> json) =>
      InstalledCoreRecord(
        core: ProxyCoreKind.fromName(json['core']?.toString()),
        version: json['version']?.toString() ?? '',
        binaryPath: json['binaryPath']?.toString() ?? '',
        installedAtMs: (json['installedAtMs'] as num?)?.toInt() ?? 0,
        sizeBytes: (json['sizeBytes'] as num?)?.toInt() ?? 0,
      );
}

class CoreReleaseInfo {
  const CoreReleaseInfo({
    required this.core,
    required this.tagName,
    required this.assetName,
    required this.downloadUrl,
    this.sizeBytes = 0,
    this.publishedAt = '',
    this.body = '',
  });

  final ProxyCoreKind core;
  final String tagName;
  final String assetName;
  final String downloadUrl;
  final int sizeBytes;
  final String publishedAt;
  final String body;
}

class AgentProxyConfig {
  const AgentProxyConfig({
    this.enabled = false,
    this.activeCore = ProxyCoreKind.mihomo,
    this.githubMirror = GithubMirror.direct,
    this.customGithubMirrorPrefix = '',
    this.routingMode = ProxyRoutingMode.rule,
    this.mixedPort = 7890,
    this.socksPort = 7891,
    this.controllerPort = 9090,
    this.transparentProxy = false,
    this.tunStack = 'mixed',
    this.onlyWhitelistedNodes = false,
    this.nodeWhitelistKeywords = const [],
    this.bypassDomains = defaultBypassDomains,
    this.applyToAiAgent = true,
    this.applyToLinuxContainer = true,
    this.allowLan = false,
    this.installedCores = const {},
    this.subscriptions = const [],
    this.nodes = const [],
    this.activeNodeId,
    this.rules = defaultRules,
  });

  static const List<String> defaultBypassDomains = [
    'localhost',
    '127.0.0.1',
    '*.bilibili.com',
    '*.bilivideo.com',
    '*.hdslb.com',
    '*.biliapi.net',
    '10.0.0.0/8',
    '172.16.0.0/12',
    '192.168.0.0/16',
  ];

  static const List<ProxyRule> defaultRules = [
    ProxyRule(
      id: 'rule_ai_openai',
      type: ProxyRuleType.domainSuffix,
      pattern: 'openai.com',
      target: ProxyRuleTarget.proxy,
      comment: 'OpenAI API',
    ),
    ProxyRule(
      id: 'rule_ai_anthropic',
      type: ProxyRuleType.domainSuffix,
      pattern: 'anthropic.com',
      target: ProxyRuleTarget.proxy,
      comment: 'Claude API',
    ),
    ProxyRule(
      id: 'rule_ai_gemini',
      type: ProxyRuleType.domainSuffix,
      pattern: 'generativelanguage.googleapis.com',
      target: ProxyRuleTarget.proxy,
      comment: 'Gemini API',
    ),
    ProxyRule(
      id: 'rule_github',
      type: ProxyRuleType.domainSuffix,
      pattern: 'github.com',
      target: ProxyRuleTarget.proxy,
      comment: 'GitHub Releases / ACP',
    ),
    ProxyRule(
      id: 'rule_bili_direct',
      type: ProxyRuleType.domainSuffix,
      pattern: 'bilibili.com',
      target: ProxyRuleTarget.direct,
      comment: 'B 站主站直连',
    ),
    ProxyRule(
      id: 'rule_bilivideo_direct',
      type: ProxyRuleType.domainSuffix,
      pattern: 'bilivideo.com',
      target: ProxyRuleTarget.direct,
      comment: 'B 站视频流直连',
    ),
  ];

  final bool enabled;
  final ProxyCoreKind activeCore;
  final GithubMirror githubMirror;
  final String customGithubMirrorPrefix;
  final ProxyRoutingMode routingMode;
  final int mixedPort;
  final int socksPort;
  final int controllerPort;
  final bool transparentProxy;
  final String tunStack;
  final bool onlyWhitelistedNodes;
  final List<String> nodeWhitelistKeywords;
  final List<String> bypassDomains;
  final bool applyToAiAgent;
  final bool applyToLinuxContainer;
  final bool allowLan;
  final Map<String, InstalledCoreRecord> installedCores;
  final List<ProxySubscription> subscriptions;
  final List<ProxyNode> nodes;
  final String? activeNodeId;
  final List<ProxyRule> rules;

  bool get isPlatformMobile => Platform.isAndroid || Platform.isIOS;

  InstalledCoreRecord? get activeInstalledCore =>
      installedCores[activeCore.name];

  List<ProxyNode> get effectiveSelectableNodes {
    final kw = nodeWhitelistKeywords
        .map((e) => e.trim().toLowerCase())
        .where((e) => e.isNotEmpty)
        .toList();
    bool matchesWhitelist(ProxyNode n) {
      if (n.whitelisted) return true;
      if (kw.isEmpty) return false;
      final lowerName = n.name.toLowerCase();
      return kw.any(lowerName.contains);
    }

    if (!onlyWhitelistedNodes) return nodes;
    return nodes.where(matchesWhitelist).toList();
  }

  ProxyNode? get activeNode {
    final pool = effectiveSelectableNodes;
    if (pool.isEmpty) return null;
    if (activeNodeId != null) {
      for (final n in pool) {
        if (n.id == activeNodeId) return n;
      }
    }
    return pool.first;
  }

  AgentProxyConfig copyWith({
    bool? enabled,
    ProxyCoreKind? activeCore,
    GithubMirror? githubMirror,
    String? customGithubMirrorPrefix,
    ProxyRoutingMode? routingMode,
    int? mixedPort,
    int? socksPort,
    int? controllerPort,
    bool? transparentProxy,
    String? tunStack,
    bool? onlyWhitelistedNodes,
    List<String>? nodeWhitelistKeywords,
    List<String>? bypassDomains,
    bool? applyToAiAgent,
    bool? applyToLinuxContainer,
    bool? allowLan,
    Map<String, InstalledCoreRecord>? installedCores,
    List<ProxySubscription>? subscriptions,
    List<ProxyNode>? nodes,
    String? activeNodeId,
    bool clearActiveNodeId = false,
    List<ProxyRule>? rules,
  }) => AgentProxyConfig(
    enabled: enabled ?? this.enabled,
    activeCore: activeCore ?? this.activeCore,
    githubMirror: githubMirror ?? this.githubMirror,
    customGithubMirrorPrefix:
        customGithubMirrorPrefix ?? this.customGithubMirrorPrefix,
    routingMode: routingMode ?? this.routingMode,
    mixedPort: mixedPort ?? this.mixedPort,
    socksPort: socksPort ?? this.socksPort,
    controllerPort: controllerPort ?? this.controllerPort,
    transparentProxy: transparentProxy ?? this.transparentProxy,
    tunStack: tunStack ?? this.tunStack,
    onlyWhitelistedNodes: onlyWhitelistedNodes ?? this.onlyWhitelistedNodes,
    nodeWhitelistKeywords: nodeWhitelistKeywords ?? this.nodeWhitelistKeywords,
    bypassDomains: bypassDomains ?? this.bypassDomains,
    applyToAiAgent: applyToAiAgent ?? this.applyToAiAgent,
    applyToLinuxContainer:
        applyToLinuxContainer ?? this.applyToLinuxContainer,
    allowLan: allowLan ?? this.allowLan,
    installedCores: installedCores ?? this.installedCores,
    subscriptions: subscriptions ?? this.subscriptions,
    nodes: nodes ?? this.nodes,
    activeNodeId: clearActiveNodeId
        ? null
        : (activeNodeId ?? this.activeNodeId),
    rules: rules ?? this.rules,
  );

  Map<String, dynamic> toJson() => {
    'enabled': enabled,
    'activeCore': activeCore.name,
    'githubMirror': githubMirror.name,
    'customGithubMirrorPrefix': customGithubMirrorPrefix,
    'routingMode': routingMode.name,
    'mixedPort': mixedPort,
    'socksPort': socksPort,
    'controllerPort': controllerPort,
    'transparentProxy': transparentProxy,
    'tunStack': tunStack,
    'onlyWhitelistedNodes': onlyWhitelistedNodes,
    'nodeWhitelistKeywords': nodeWhitelistKeywords,
    'bypassDomains': bypassDomains,
    'applyToAiAgent': applyToAiAgent,
    'applyToLinuxContainer': applyToLinuxContainer,
    'allowLan': allowLan,
    'installedCores': {
      for (final e in installedCores.entries) e.key: e.value.toJson(),
    },
    'subscriptions': subscriptions.map((e) => e.toJson()).toList(),
    'nodes': nodes.map((e) => e.toJson()).toList(),
    if (activeNodeId != null) 'activeNodeId': activeNodeId,
    'rules': rules.map((e) => e.toJson()).toList(),
  };

  String toJsonString() => jsonEncode(toJson());

  factory AgentProxyConfig.fromJson(Map<String, dynamic> json) {
    final rawInstalled = (json['installedCores'] as Map?) ?? const {};
    final installed = <String, InstalledCoreRecord>{};
    for (final e in rawInstalled.entries) {
      if (e.value is Map) {
        installed['${e.key}'] = InstalledCoreRecord.fromJson(
          (e.value as Map).cast<String, dynamic>(),
        );
      }
    }
    final rawRules = json['rules'] as List?;
    return AgentProxyConfig(
      enabled: json['enabled'] as bool? ?? false,
      activeCore: ProxyCoreKind.fromName(json['activeCore']?.toString()),
      githubMirror: GithubMirror.fromName(json['githubMirror']?.toString()),
      customGithubMirrorPrefix:
          json['customGithubMirrorPrefix']?.toString() ?? '',
      routingMode: ProxyRoutingMode.fromName(json['routingMode']?.toString()),
      mixedPort: (json['mixedPort'] as num?)?.toInt() ?? 7890,
      socksPort: (json['socksPort'] as num?)?.toInt() ?? 7891,
      controllerPort: (json['controllerPort'] as num?)?.toInt() ?? 9090,
      transparentProxy: json['transparentProxy'] as bool? ?? false,
      tunStack: json['tunStack']?.toString() ?? 'mixed',
      onlyWhitelistedNodes: json['onlyWhitelistedNodes'] as bool? ?? false,
      nodeWhitelistKeywords:
          (json['nodeWhitelistKeywords'] as List?)
              ?.map((e) => '$e')
              .toList() ??
          const [],
      bypassDomains:
          (json['bypassDomains'] as List?)?.map((e) => '$e').toList() ??
          defaultBypassDomains,
      applyToAiAgent: json['applyToAiAgent'] as bool? ?? true,
      applyToLinuxContainer: json['applyToLinuxContainer'] as bool? ?? true,
      allowLan: json['allowLan'] as bool? ?? false,
      installedCores: installed,
      subscriptions:
          (json['subscriptions'] as List?)
              ?.whereType<Map>()
              .map((e) => ProxySubscription.fromJson(e.cast<String, dynamic>()))
              .toList() ??
          const [],
      nodes:
          (json['nodes'] as List?)
              ?.whereType<Map>()
              .map((e) => ProxyNode.fromJson(e.cast<String, dynamic>()))
              .toList() ??
          const [],
      activeNodeId: json['activeNodeId']?.toString(),
      rules: rawRules == null
          ? defaultRules
          : rawRules
                .whereType<Map>()
                .map((e) => ProxyRule.fromJson(e.cast<String, dynamic>()))
                .toList(),
    );
  }
}
