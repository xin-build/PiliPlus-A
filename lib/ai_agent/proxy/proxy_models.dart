import 'dart:convert';
import 'dart:ffi' as ffi;
import 'dart:io' show Platform;

enum ProxyCoreKind {
  mihomo(
    'Mihomo (Clash.Meta)',
    'MetaCubeX/mihomo',
    'FlClash / ClashMeta 同源高性能多协议内核（YAML 规则 + Fake-IP + RuleSet 全兼容）',
  ),
  singBox(
    'sing-box',
    'SagerNet/sing-box',
    'NekoBox / SagerNet 通用轻量核心，原生支持 Reality / Hysteria2 / TUIC / Fake-IP',
  ),
  xray(
    'Xray-core',
    'XTLS/Xray-core',
    'XTLS Vision / Reality / SplitHTTP 核心（v2rayNG / Nekoray 同源）',
  ),
  flclash(
    'FlClash 客户端内核 (Mihomo)',
    'chen08209/FlClash',
    '按 FlClash 规则集与配置习惯驱动；自动拉取同源 Mihomo 无头内核在内置环境运行',
    cliDriverRepo: 'MetaCubeX/mihomo',
  ),
  nekobox(
    'NekoBox 核心通道 (sing-box)',
    'MatsuriDayo/NekoBoxForAndroid',
    '按 NekoBox 多协议方案驱动；自动拉取同源 sing-box 无头内核在内置环境运行',
    cliDriverRepo: 'SagerNet/sing-box',
  );

  const ProxyCoreKind(
    this.label,
    this.githubRepo,
    this.desc, {
    this.cliDriverRepo,
  });

  final String label;
  final String githubRepo;
  final String desc;
  final String? cliDriverRepo;

  String get effectiveDownloadRepo => cliDriverRepo ?? githubRepo;
  bool get usesMihomoEngine => this == mihomo || this == flclash;
  bool get usesSingBoxEngine => this == singBox || this == nekobox;

  static ProxyCoreKind fromName(String? raw) => values.firstWhere(
    (e) => e.name == raw || e.githubRepo == raw,
    orElse: () => ProxyCoreKind.mihomo,
  );
}

enum ProxyTargetArch {
  auto('自动识别', '', '按当前设备操作系统与 CPU 架构自动匹配'),
  arm64('ARM64 (aarch64)', 'arm64', 'Android 真机 / Apple Silicon / ARM64 设备'),
  amd64('x86_64 (amd64)', 'amd64', 'Windows / Linux / Intel Mac 64 位架构'),
  armv7('ARMv7 (32位)', 'armv7', '老款 32 位 ARM Android / 嵌入式设备'),
  x86('x86 (32位)', '386', '32 位 x86 模拟器或旧款 PC');

  const ProxyTargetArch(this.label, this.archToken, this.desc);
  final String label;
  final String archToken;
  final String desc;

  static String detectHostArchToken() {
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
      case ffi.Abi.androidIA32:
      case ffi.Abi.windowsIA32:
      case ffi.Abi.linuxIA32:
        return '386';
      default:
        if (Platform.isAndroid || Platform.isIOS) return 'arm64';
        return 'amd64';
    }
  }

  String resolveArchToken() =>
      archToken.isNotEmpty ? archToken : detectHostArchToken();

  static ProxyTargetArch fromName(String? raw) => values.firstWhere(
    (e) => e.name == raw || e.archToken == raw,
    orElse: () => ProxyTargetArch.auto,
  );
}

enum ProxyIsolationMode {
  builtinIsolated(
    '完全内置隔离（不冲突本机代理）',
    '仅作用于 PiliPlus AI Agent、MCP、工具与 Debian 容器，自动避让 7890/9090 等本机端口，绝不接管系统代理与主机 TUN',
  ),
  systemTun(
    '独立透明代理 (TUN / VPN)',
    '启用本地 TUN / Android VpnService 隧道（可能占用系统路由，请确保未同时开启本机其他 TUN 代理）',
  );

  const ProxyIsolationMode(this.label, this.desc);
  final String label;
  final String desc;

  static ProxyIsolationMode fromName(String? raw) => values.firstWhere(
    (e) => e.name == raw,
    orElse: () => ProxyIsolationMode.builtinIsolated,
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
    if (this == kkgithub) {
      if (trimmed.startsWith('https://api.github.com/')) {
        return trimmed.replaceFirst(
          'https://api.github.com/',
          'https://api.kkgithub.com/',
        );
      }
      if (trimmed.startsWith('https://raw.githubusercontent.com/')) {
        return trimmed.replaceFirst(
          'https://raw.githubusercontent.com/',
          'https://raw.kkgithub.com/',
        );
      }
      if (trimmed.startsWith('https://github.com/')) {
        return trimmed.replaceFirst(
          'https://github.com/',
          'https://kkgithub.com/',
        );
      }
      return trimmed;
    }
    if (trimmed.startsWith(normalizedPrefix)) {
      return trimmed;
    }
    if (trimmed.startsWith('https://github.com/') ||
        trimmed.startsWith('https://raw.githubusercontent.com/') ||
        (this == custom && trimmed.startsWith('https://api.github.com/'))) {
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
  wireguard('WireGuard'),
  other('其他');

  const ProxyProtocol(this.label);
  final String label;

  static ProxyProtocol fromName(String? raw) => values.firstWhere(
    (e) => e.name == raw,
    orElse: () => ProxyProtocol.other,
  );
}

enum ProxyRoutingMode {
  rule('规则分流 (Rule)', '按规则集/GeoIP/域名路由：AI 与海外走代理，B 站与大陆直连'),
  global('全局代理 (Global)', '除本地回环与内网段外全部通过选定策略组转发'),
  direct('全部直连 (Direct)', '保留本地端口与 DNS 解析，出站全直连测试');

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
  domainRegex('DOMAIN-REGEX', '正则匹配'),
  geosite('GEOSITE', 'GeoSite 分类'),
  geoip('GEOIP', 'GeoIP 区域'),
  ipCidr('IP-CIDR', 'IPv4 段'),
  ipCidr6('IP-CIDR6', 'IPv6 段'),
  dstPort('DST-PORT', '目标端口'),
  srcPort('SRC-PORT', '源端口'),
  processName('PROCESS-NAME', '进程名'),
  ruleSet('RULE-SET', '外部规则集');

  const ProxyRuleType(this.clashToken, this.label);
  final String clashToken;
  final String label;

  bool get supportsNoResolve =>
      this == geoip || this == ipCidr || this == ipCidr6;

  static ProxyRuleType fromName(String? raw) => values.firstWhere(
    (e) => e.name == raw || e.clashToken == raw,
    orElse: () => ProxyRuleType.domainSuffix,
  );
}

enum ProxyRuleTarget {
  proxy('PROXY', '主力代理组 (PROXY)'),
  auto('AUTO', '自动优选 (AUTO)'),
  fallback('FALLBACK', '故障转移 (FALLBACK)'),
  direct('DIRECT', '直连放行 (DIRECT)'),
  reject('REJECT', '拦截阻断 (REJECT)');

  const ProxyRuleTarget(this.clashToken, this.label);
  final String clashToken;
  final String label;

  static ProxyRuleTarget fromName(String? raw) => values.firstWhere(
    (e) => e.name == raw || e.clashToken == raw,
    orElse: () => ProxyRuleTarget.proxy,
  );
}

enum ProxyDnsEnhancedMode {
  fakeIp('fake-ip', 'Fake-IP (FlClash 推荐 · 防污染低延迟)'),
  redirHost('redir-host', 'Redir-Host (传统域名映射)'),
  normal('normal', '标准 DNS 解析');

  const ProxyDnsEnhancedMode(this.yamlToken, this.label);
  final String yamlToken;
  final String label;

  static ProxyDnsEnhancedMode fromName(String? raw) => values.firstWhere(
    (e) => e.name == raw || e.yamlToken == raw,
    orElse: () => ProxyDnsEnhancedMode.fakeIp,
  );
}

class ProxyRule {
  const ProxyRule({
    required this.id,
    required this.type,
    required this.pattern,
    required this.target,
    this.enabled = true,
    this.noResolve = false,
    this.comment = '',
  });

  final String id;
  final ProxyRuleType type;
  final String pattern;
  final ProxyRuleTarget target;
  final bool enabled;
  final bool noResolve;
  final String comment;

  String toClashRuleLine() {
    final base = '${type.clashToken},$pattern,${target.clashToken}';
    if (noResolve && type.supportsNoResolve) {
      return '$base,no-resolve';
    }
    return base;
  }

  ProxyRule copyWith({
    ProxyRuleType? type,
    String? pattern,
    ProxyRuleTarget? target,
    bool? enabled,
    bool? noResolve,
    String? comment,
  }) => ProxyRule(
    id: id,
    type: type ?? this.type,
    pattern: pattern ?? this.pattern,
    target: target ?? this.target,
    enabled: enabled ?? this.enabled,
    noResolve: noResolve ?? this.noResolve,
    comment: comment ?? this.comment,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'type': type.name,
    'pattern': pattern,
    'target': target.name,
    'enabled': enabled,
    'noResolve': noResolve,
    'comment': comment,
  };

  factory ProxyRule.fromJson(Map<String, dynamic> json) => ProxyRule(
    id: json['id']?.toString() ?? '',
    type: ProxyRuleType.fromName(json['type']?.toString()),
    pattern: json['pattern']?.toString() ?? '',
    target: ProxyRuleTarget.fromName(json['target']?.toString()),
    enabled: json['enabled'] as bool? ?? true,
    noResolve: json['noResolve'] as bool? ?? false,
    comment: json['comment']?.toString() ?? '',
  );
}

class ProxyRuleProvider {
  const ProxyRuleProvider({
    required this.id,
    required this.name,
    required this.url,
    this.behavior = 'domain',
    this.format = 'yaml',
    this.intervalSeconds = 86400,
    this.enabled = true,
  });

  final String id;
  final String name;
  final String url;
  final String behavior; // domain | ipcidr | classical
  final String format; // yaml | mrs | text
  final int intervalSeconds;
  final bool enabled;

  ProxyRuleProvider copyWith({
    String? name,
    String? url,
    String? behavior,
    String? format,
    int? intervalSeconds,
    bool? enabled,
  }) => ProxyRuleProvider(
    id: id,
    name: name ?? this.name,
    url: url ?? this.url,
    behavior: behavior ?? this.behavior,
    format: format ?? this.format,
    intervalSeconds: intervalSeconds ?? this.intervalSeconds,
    enabled: enabled ?? this.enabled,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'url': url,
    'behavior': behavior,
    'format': format,
    'intervalSeconds': intervalSeconds,
    'enabled': enabled,
  };

  factory ProxyRuleProvider.fromJson(Map<String, dynamic> json) =>
      ProxyRuleProvider(
        id: json['id']?.toString() ?? '',
        name: json['name']?.toString() ?? '',
        url: json['url']?.toString() ?? '',
        behavior: json['behavior']?.toString() ?? 'domain',
        format: json['format']?.toString() ?? 'yaml',
        intervalSeconds: (json['intervalSeconds'] as num?)?.toInt() ?? 86400,
        enabled: json['enabled'] as bool? ?? true,
      );
}

class ProxyDnsConfig {
  const ProxyDnsConfig({
    this.enable = true,
    this.listenPort = 21053,
    this.ipv6 = false,
    this.enhancedMode = ProxyDnsEnhancedMode.fakeIp,
    this.fakeIpRange = '198.18.0.1/16',
    this.fakeIpFilter = defaultFakeIpFilter,
    this.respectRules = true,
    this.preferH3 = false,
    this.useHosts = true,
    this.useSystemHosts = false,
    this.defaultNameserver = defaultBootstrapDns,
    this.nameserver = defaultDomesticDns,
    this.proxyServerNameserver = defaultDomesticDns,
    this.fallback = defaultRemoteDns,
    this.fallbackGeoip = true,
    this.fallbackGeoipCode = 'CN',
    this.fallbackIpCidr = defaultFallbackIpCidr,
    this.nameserverPolicy = defaultNameserverPolicy,
  });

  static const List<String> defaultBootstrapDns = ['223.5.5.5', '119.29.29.29'];
  static const List<String> defaultDomesticDns = [
    'https://dns.alidns.com/dns-query',
    'https://doh.pub/dns-query',
  ];
  static const List<String> defaultRemoteDns = [
    'https://dns.google/dns-query',
    'https://1.1.1.1/dns-query',
  ];
  static const List<String> defaultFakeIpFilter = [
    '*.lan',
    '*.local',
    'localhost.ptlogin2.qq.com',
    '+.stun.*.*',
    '+.bilibili.com',
    '+.bilivideo.com',
    '+.hdslb.com',
    'time.*.com',
    'ntp.*.com',
  ];
  static const List<String> defaultFallbackIpCidr = [
    '240.0.0.0/4',
    '0.0.0.0/32',
  ];
  static const Map<String, String> defaultNameserverPolicy = {
    '+.bilibili.com': 'https://dns.alidns.com/dns-query',
    '+.bilivideo.com': 'https://dns.alidns.com/dns-query',
    '+.hdslb.com': 'https://dns.alidns.com/dns-query',
    '+.cn': 'https://dns.alidns.com/dns-query',
  };

  final bool enable;
  final int listenPort;
  final bool ipv6;
  final ProxyDnsEnhancedMode enhancedMode;
  final String fakeIpRange;
  final List<String> fakeIpFilter;
  final bool respectRules;
  final bool preferH3;
  final bool useHosts;
  final bool useSystemHosts;
  final List<String> defaultNameserver;
  final List<String> nameserver;
  final List<String> proxyServerNameserver;
  final List<String> fallback;
  final bool fallbackGeoip;
  final String fallbackGeoipCode;
  final List<String> fallbackIpCidr;
  final Map<String, String> nameserverPolicy;

  ProxyDnsConfig copyWith({
    bool? enable,
    int? listenPort,
    bool? ipv6,
    ProxyDnsEnhancedMode? enhancedMode,
    String? fakeIpRange,
    List<String>? fakeIpFilter,
    bool? respectRules,
    bool? preferH3,
    bool? useHosts,
    bool? useSystemHosts,
    List<String>? defaultNameserver,
    List<String>? nameserver,
    List<String>? proxyServerNameserver,
    List<String>? fallback,
    bool? fallbackGeoip,
    String? fallbackGeoipCode,
    List<String>? fallbackIpCidr,
    Map<String, String>? nameserverPolicy,
  }) => ProxyDnsConfig(
    enable: enable ?? this.enable,
    listenPort: listenPort ?? this.listenPort,
    ipv6: ipv6 ?? this.ipv6,
    enhancedMode: enhancedMode ?? this.enhancedMode,
    fakeIpRange: fakeIpRange ?? this.fakeIpRange,
    fakeIpFilter: fakeIpFilter ?? this.fakeIpFilter,
    respectRules: respectRules ?? this.respectRules,
    preferH3: preferH3 ?? this.preferH3,
    useHosts: useHosts ?? this.useHosts,
    useSystemHosts: useSystemHosts ?? this.useSystemHosts,
    defaultNameserver: defaultNameserver ?? this.defaultNameserver,
    nameserver: nameserver ?? this.nameserver,
    proxyServerNameserver:
        proxyServerNameserver ?? this.proxyServerNameserver,
    fallback: fallback ?? this.fallback,
    fallbackGeoip: fallbackGeoip ?? this.fallbackGeoip,
    fallbackGeoipCode: fallbackGeoipCode ?? this.fallbackGeoipCode,
    fallbackIpCidr: fallbackIpCidr ?? this.fallbackIpCidr,
    nameserverPolicy: nameserverPolicy ?? this.nameserverPolicy,
  );

  Map<String, dynamic> toJson() => {
    'enable': enable,
    'listenPort': listenPort,
    'ipv6': ipv6,
    'enhancedMode': enhancedMode.name,
    'fakeIpRange': fakeIpRange,
    'fakeIpFilter': fakeIpFilter,
    'respectRules': respectRules,
    'preferH3': preferH3,
    'useHosts': useHosts,
    'useSystemHosts': useSystemHosts,
    'defaultNameserver': defaultNameserver,
    'nameserver': nameserver,
    'proxyServerNameserver': proxyServerNameserver,
    'fallback': fallback,
    'fallbackGeoip': fallbackGeoip,
    'fallbackGeoipCode': fallbackGeoipCode,
    'fallbackIpCidr': fallbackIpCidr,
    'nameserverPolicy': nameserverPolicy,
  };

  factory ProxyDnsConfig.fromJson(Map<String, dynamic> json) => ProxyDnsConfig(
    enable: json['enable'] as bool? ?? true,
    listenPort: (json['listenPort'] as num?)?.toInt() ?? 21053,
    ipv6: json['ipv6'] as bool? ?? false,
    enhancedMode: ProxyDnsEnhancedMode.fromName(json['enhancedMode']?.toString()),
    fakeIpRange: json['fakeIpRange']?.toString() ?? '198.18.0.1/16',
    fakeIpFilter:
        (json['fakeIpFilter'] as List?)?.map((e) => '$e').toList() ??
        defaultFakeIpFilter,
    respectRules: json['respectRules'] as bool? ?? true,
    preferH3: json['preferH3'] as bool? ?? false,
    useHosts: json['useHosts'] as bool? ?? true,
    useSystemHosts: json['useSystemHosts'] as bool? ?? false,
    defaultNameserver:
        (json['defaultNameserver'] as List?)?.map((e) => '$e').toList() ??
        defaultBootstrapDns,
    nameserver:
        (json['nameserver'] as List?)?.map((e) => '$e').toList() ??
        defaultDomesticDns,
    proxyServerNameserver:
        (json['proxyServerNameserver'] as List?)?.map((e) => '$e').toList() ??
        defaultDomesticDns,
    fallback:
        (json['fallback'] as List?)?.map((e) => '$e').toList() ??
        defaultRemoteDns,
    fallbackGeoip: json['fallbackGeoip'] as bool? ?? true,
    fallbackGeoipCode: json['fallbackGeoipCode']?.toString() ?? 'CN',
    fallbackIpCidr:
        (json['fallbackIpCidr'] as List?)?.map((e) => '$e').toList() ??
        defaultFallbackIpCidr,
    nameserverPolicy:
        (json['nameserverPolicy'] as Map?)?.map(
          (k, v) => MapEntry('$k', '$v'),
        ) ??
        defaultNameserverPolicy,
  );
}

class ProxyAdvancedConfig {
  const ProxyAdvancedConfig({
    this.autoAvoidPortConflict = true,
    this.bypassHostSystemProxy = true,
    this.unifiedDelay = true,
    this.tcpConcurrent = true,
    this.ipv6 = false,
    this.findProcessMode = 'strict',
    this.keepAliveInterval = 30,
    this.globalClientFingerprint = 'chrome',
    this.globalSkipCertVerify = false,
    this.snifferEnabled = true,
    this.sniffParsePureIp = true,
    this.geoDataMode = true,
    this.geoAutoUpdate = true,
    this.geoUpdateIntervalHours = 168,
    this.latencyTestUrl = 'https://www.gstatic.com/generate_204',
    this.urlTestIntervalSec = 300,
    this.urlTestToleranceMs = 50,
    this.enableAutoGroup = true,
    this.enableFallbackGroup = true,
    this.controllerSecret = '',
    this.configOverrideText = '',
  });

  final bool autoAvoidPortConflict;
  final bool bypassHostSystemProxy;
  final bool unifiedDelay;
  final bool tcpConcurrent;
  final bool ipv6;
  final String findProcessMode;
  final int keepAliveInterval;
  final String globalClientFingerprint;
  final bool globalSkipCertVerify;
  final bool snifferEnabled;
  final bool sniffParsePureIp;
  final bool geoDataMode;
  final bool geoAutoUpdate;
  final int geoUpdateIntervalHours;
  final String latencyTestUrl;
  final int urlTestIntervalSec;
  final int urlTestToleranceMs;
  final bool enableAutoGroup;
  final bool enableFallbackGroup;
  final String controllerSecret;
  final String configOverrideText;

  ProxyAdvancedConfig copyWith({
    bool? autoAvoidPortConflict,
    bool? bypassHostSystemProxy,
    bool? unifiedDelay,
    bool? tcpConcurrent,
    bool? ipv6,
    String? findProcessMode,
    int? keepAliveInterval,
    String? globalClientFingerprint,
    bool? globalSkipCertVerify,
    bool? snifferEnabled,
    bool? sniffParsePureIp,
    bool? geoDataMode,
    bool? geoAutoUpdate,
    int? geoUpdateIntervalHours,
    String? latencyTestUrl,
    int? urlTestIntervalSec,
    int? urlTestToleranceMs,
    bool? enableAutoGroup,
    bool? enableFallbackGroup,
    String? controllerSecret,
    String? configOverrideText,
  }) => ProxyAdvancedConfig(
    autoAvoidPortConflict:
        autoAvoidPortConflict ?? this.autoAvoidPortConflict,
    bypassHostSystemProxy:
        bypassHostSystemProxy ?? this.bypassHostSystemProxy,
    unifiedDelay: unifiedDelay ?? this.unifiedDelay,
    tcpConcurrent: tcpConcurrent ?? this.tcpConcurrent,
    ipv6: ipv6 ?? this.ipv6,
    findProcessMode: findProcessMode ?? this.findProcessMode,
    keepAliveInterval: keepAliveInterval ?? this.keepAliveInterval,
    globalClientFingerprint:
        globalClientFingerprint ?? this.globalClientFingerprint,
    globalSkipCertVerify: globalSkipCertVerify ?? this.globalSkipCertVerify,
    snifferEnabled: snifferEnabled ?? this.snifferEnabled,
    sniffParsePureIp: sniffParsePureIp ?? this.sniffParsePureIp,
    geoDataMode: geoDataMode ?? this.geoDataMode,
    geoAutoUpdate: geoAutoUpdate ?? this.geoAutoUpdate,
    geoUpdateIntervalHours:
        geoUpdateIntervalHours ?? this.geoUpdateIntervalHours,
    latencyTestUrl: latencyTestUrl ?? this.latencyTestUrl,
    urlTestIntervalSec: urlTestIntervalSec ?? this.urlTestIntervalSec,
    urlTestToleranceMs: urlTestToleranceMs ?? this.urlTestToleranceMs,
    enableAutoGroup: enableAutoGroup ?? this.enableAutoGroup,
    enableFallbackGroup: enableFallbackGroup ?? this.enableFallbackGroup,
    controllerSecret: controllerSecret ?? this.controllerSecret,
    configOverrideText: configOverrideText ?? this.configOverrideText,
  );

  Map<String, dynamic> toJson() => {
    'autoAvoidPortConflict': autoAvoidPortConflict,
    'bypassHostSystemProxy': bypassHostSystemProxy,
    'unifiedDelay': unifiedDelay,
    'tcpConcurrent': tcpConcurrent,
    'ipv6': ipv6,
    'findProcessMode': findProcessMode,
    'keepAliveInterval': keepAliveInterval,
    'globalClientFingerprint': globalClientFingerprint,
    'globalSkipCertVerify': globalSkipCertVerify,
    'snifferEnabled': snifferEnabled,
    'sniffParsePureIp': sniffParsePureIp,
    'geoDataMode': geoDataMode,
    'geoAutoUpdate': geoAutoUpdate,
    'geoUpdateIntervalHours': geoUpdateIntervalHours,
    'latencyTestUrl': latencyTestUrl,
    'urlTestIntervalSec': urlTestIntervalSec,
    'urlTestToleranceMs': urlTestToleranceMs,
    'enableAutoGroup': enableAutoGroup,
    'enableFallbackGroup': enableFallbackGroup,
    'controllerSecret': controllerSecret,
    'configOverrideText': configOverrideText,
  };

  factory ProxyAdvancedConfig.fromJson(Map<String, dynamic> json) =>
      ProxyAdvancedConfig(
        autoAvoidPortConflict:
            json['autoAvoidPortConflict'] as bool? ?? true,
        bypassHostSystemProxy:
            json['bypassHostSystemProxy'] as bool? ?? true,
        unifiedDelay: json['unifiedDelay'] as bool? ?? true,
        tcpConcurrent: json['tcpConcurrent'] as bool? ?? true,
        ipv6: json['ipv6'] as bool? ?? false,
        findProcessMode: json['findProcessMode']?.toString() ?? 'strict',
        keepAliveInterval: (json['keepAliveInterval'] as num?)?.toInt() ?? 30,
        globalClientFingerprint:
            json['globalClientFingerprint']?.toString() ?? 'chrome',
        globalSkipCertVerify: json['globalSkipCertVerify'] as bool? ?? false,
        snifferEnabled: json['snifferEnabled'] as bool? ?? true,
        sniffParsePureIp: json['sniffParsePureIp'] as bool? ?? true,
        geoDataMode: json['geoDataMode'] as bool? ?? true,
        geoAutoUpdate: json['geoAutoUpdate'] as bool? ?? true,
        geoUpdateIntervalHours:
            (json['geoUpdateIntervalHours'] as num?)?.toInt() ?? 168,
        latencyTestUrl:
            json['latencyTestUrl']?.toString() ??
            'https://www.gstatic.com/generate_204',
        urlTestIntervalSec:
            (json['urlTestIntervalSec'] as num?)?.toInt() ?? 300,
        urlTestToleranceMs:
            (json['urlTestToleranceMs'] as num?)?.toInt() ?? 50,
        enableAutoGroup: json['enableAutoGroup'] as bool? ?? true,
        enableFallbackGroup: json['enableFallbackGroup'] as bool? ?? true,
        controllerSecret: json['controllerSecret']?.toString() ?? '',
        configOverrideText: json['configOverrideText']?.toString() ?? '',
      );
}

class ProxyConnectionEntry {
  const ProxyConnectionEntry({
    required this.id,
    required this.host,
    required this.network,
    required this.rule,
    required this.chains,
    this.uploadBytes = 0,
    this.downloadBytes = 0,
    this.process = '',
  });

  final String id;
  final String host;
  final String network;
  final String rule;
  final List<String> chains;
  final int uploadBytes;
  final int downloadBytes;
  final String process;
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
    Map<String, dynamic>? params,
  }) => ProxyNode(
    id: id,
    name: name ?? this.name,
    protocol: protocol,
    server: server,
    port: port,
    rawUri: rawUri,
    params: params ?? this.params,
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
    this.expireTimestamp = 0,
  });

  final String id;
  final String name;
  final String url;
  final int updatedAtMs;
  final int nodeCount;
  final int uploadBytes;
  final int downloadBytes;
  final int totalBytes;
  final int expireTimestamp;

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'url': url,
    'updatedAtMs': updatedAtMs,
    'nodeCount': nodeCount,
    'uploadBytes': uploadBytes,
    'downloadBytes': downloadBytes,
    'totalBytes': totalBytes,
    'expireTimestamp': expireTimestamp,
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
        expireTimestamp: (json['expireTimestamp'] as num?)?.toInt() ?? 0,
      );
}

class InstalledCoreRecord {
  const InstalledCoreRecord({
    required this.core,
    required this.version,
    required this.binaryPath,
    required this.installedAtMs,
    this.sizeBytes = 0,
    this.arch = '',
  });

  final ProxyCoreKind core;
  final String version;
  final String binaryPath;
  final int installedAtMs;
  final int sizeBytes;
  final String arch;

  Map<String, dynamic> toJson() => {
    'core': core.name,
    'version': version,
    'binaryPath': binaryPath,
    'installedAtMs': installedAtMs,
    'sizeBytes': sizeBytes,
    'arch': arch,
  };

  factory InstalledCoreRecord.fromJson(Map<String, dynamic> json) =>
      InstalledCoreRecord(
        core: ProxyCoreKind.fromName(json['core']?.toString()),
        version: json['version']?.toString() ?? '',
        binaryPath: json['binaryPath']?.toString() ?? '',
        installedAtMs: (json['installedAtMs'] as num?)?.toInt() ?? 0,
        sizeBytes: (json['sizeBytes'] as num?)?.toInt() ?? 0,
        arch: json['arch']?.toString() ?? '',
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
    this.resolvedRepo = '',
  });

  final ProxyCoreKind core;
  final String tagName;
  final String assetName;
  final String downloadUrl;
  final int sizeBytes;
  final String publishedAt;
  final String body;
  final String resolvedRepo;
}

class AgentProxyConfig {
  const AgentProxyConfig({
    this.enabled = false,
    this.activeCore = ProxyCoreKind.mihomo,
    this.targetArch = ProxyTargetArch.auto,
    this.isolationMode = ProxyIsolationMode.builtinIsolated,
    this.githubMirror = GithubMirror.direct,
    this.customGithubMirrorPrefix = '',
    this.routingMode = ProxyRoutingMode.rule,
    this.activeGroupName = 'PROXY',
    this.mixedPort = 27890,
    this.socksPort = 27891,
    this.controllerPort = 29090,
    this.transparentProxy = false,
    this.tunStack = 'mixed',
    this.onlyWhitelistedNodes = false,
    this.nodeWhitelistKeywords = const [],
    this.bypassDomains = defaultBypassDomains,
    this.applyToAiAgent = true,
    this.applyToLinuxContainer = true,
    this.applyToMcp = true,
    this.allowLan = false,
    this.installedCores = const {},
    this.subscriptions = const [],
    this.nodes = const [],
    this.activeNodeId,
    this.rules = defaultRules,
    this.ruleProviders = defaultRuleProviders,
    this.dns = const ProxyDnsConfig(),
    this.advanced = const ProxyAdvancedConfig(),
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

  static const List<ProxyRuleProvider> defaultRuleProviders = [
    ProxyRuleProvider(
      id: 'rp_reject_ads',
      name: 'reject',
      url:
          'https://raw.githubusercontent.com/Loyalsoldier/clash-rules/release/reject.txt',
      behavior: 'domain',
      format: 'yaml',
      enabled: false,
    ),
    ProxyRuleProvider(
      id: 'rp_cncidr',
      name: 'cncidr',
      url:
          'https://raw.githubusercontent.com/Loyalsoldier/clash-rules/release/cncidr.txt',
      behavior: 'ipcidr',
      format: 'yaml',
      enabled: false,
    ),
  ];

  final bool enabled;
  final ProxyCoreKind activeCore;
  final ProxyTargetArch targetArch;
  final ProxyIsolationMode isolationMode;
  final GithubMirror githubMirror;
  final String customGithubMirrorPrefix;
  final ProxyRoutingMode routingMode;
  final String activeGroupName;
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
  final bool applyToMcp;
  final bool allowLan;
  final Map<String, InstalledCoreRecord> installedCores;
  final List<ProxySubscription> subscriptions;
  final List<ProxyNode> nodes;
  final String? activeNodeId;
  final List<ProxyRule> rules;
  final List<ProxyRuleProvider> ruleProviders;
  final ProxyDnsConfig dns;
  final ProxyAdvancedConfig advanced;

  bool get isPlatformMobile => Platform.isAndroid || Platform.isIOS;

  ProxyIsolationMode get effectiveIsolationMode =>
      transparentProxy ? ProxyIsolationMode.systemTun : isolationMode;

  String get effectiveArchToken => targetArch.resolveArchToken();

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
    ProxyTargetArch? targetArch,
    ProxyIsolationMode? isolationMode,
    GithubMirror? githubMirror,
    String? customGithubMirrorPrefix,
    ProxyRoutingMode? routingMode,
    String? activeGroupName,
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
    bool? applyToMcp,
    bool? allowLan,
    Map<String, InstalledCoreRecord>? installedCores,
    List<ProxySubscription>? subscriptions,
    List<ProxyNode>? nodes,
    String? activeNodeId,
    bool clearActiveNodeId = false,
    List<ProxyRule>? rules,
    List<ProxyRuleProvider>? ruleProviders,
    ProxyDnsConfig? dns,
    ProxyAdvancedConfig? advanced,
  }) => AgentProxyConfig(
    enabled: enabled ?? this.enabled,
    activeCore: activeCore ?? this.activeCore,
    targetArch: targetArch ?? this.targetArch,
    isolationMode: isolationMode ?? this.isolationMode,
    githubMirror: githubMirror ?? this.githubMirror,
    customGithubMirrorPrefix:
        customGithubMirrorPrefix ?? this.customGithubMirrorPrefix,
    routingMode: routingMode ?? this.routingMode,
    activeGroupName: activeGroupName ?? this.activeGroupName,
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
    applyToMcp: applyToMcp ?? this.applyToMcp,
    allowLan: allowLan ?? this.allowLan,
    installedCores: installedCores ?? this.installedCores,
    subscriptions: subscriptions ?? this.subscriptions,
    nodes: nodes ?? this.nodes,
    activeNodeId: clearActiveNodeId
        ? null
        : (activeNodeId ?? this.activeNodeId),
    rules: rules ?? this.rules,
    ruleProviders: ruleProviders ?? this.ruleProviders,
    dns: dns ?? this.dns,
    advanced: advanced ?? this.advanced,
  );

  Map<String, dynamic> toJson() => {
    'enabled': enabled,
    'activeCore': activeCore.name,
    'targetArch': targetArch.name,
    'isolationMode': isolationMode.name,
    'githubMirror': githubMirror.name,
    'customGithubMirrorPrefix': customGithubMirrorPrefix,
    'routingMode': routingMode.name,
    'activeGroupName': activeGroupName,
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
    'applyToMcp': applyToMcp,
    'allowLan': allowLan,
    'installedCores': {
      for (final e in installedCores.entries) e.key: e.value.toJson(),
    },
    'subscriptions': subscriptions.map((e) => e.toJson()).toList(),
    'nodes': nodes.map((e) => e.toJson()).toList(),
    if (activeNodeId != null) 'activeNodeId': activeNodeId,
    'rules': rules.map((e) => e.toJson()).toList(),
    'ruleProviders': ruleProviders.map((e) => e.toJson()).toList(),
    'dns': dns.toJson(),
    'advanced': advanced.toJson(),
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
    final rawProviders = json['ruleProviders'] as List?;
    final rawDns = json['dns'] as Map?;
    final rawAdv = json['advanced'] as Map?;
    final trans = json['transparentProxy'] as bool? ?? false;
    final isoMode = json['isolationMode'] != null
        ? ProxyIsolationMode.fromName(json['isolationMode']?.toString())
        : (trans
              ? ProxyIsolationMode.systemTun
              : ProxyIsolationMode.builtinIsolated);

    return AgentProxyConfig(
      enabled: json['enabled'] as bool? ?? false,
      activeCore: ProxyCoreKind.fromName(json['activeCore']?.toString()),
      targetArch: ProxyTargetArch.fromName(json['targetArch']?.toString()),
      isolationMode: isoMode,
      githubMirror: GithubMirror.fromName(json['githubMirror']?.toString()),
      customGithubMirrorPrefix:
          json['customGithubMirrorPrefix']?.toString() ?? '',
      routingMode: ProxyRoutingMode.fromName(json['routingMode']?.toString()),
      activeGroupName: json['activeGroupName']?.toString() ?? 'PROXY',
      mixedPort: (json['mixedPort'] as num?)?.toInt() ?? 27890,
      socksPort: (json['socksPort'] as num?)?.toInt() ?? 27891,
      controllerPort: (json['controllerPort'] as num?)?.toInt() ?? 29090,
      transparentProxy: trans,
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
      applyToMcp: json['applyToMcp'] as bool? ?? true,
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
      ruleProviders: rawProviders == null
          ? defaultRuleProviders
          : rawProviders
                .whereType<Map>()
                .map(
                  (e) =>
                      ProxyRuleProvider.fromJson(e.cast<String, dynamic>()),
                )
                .toList(),
      dns: rawDns == null
          ? const ProxyDnsConfig()
          : ProxyDnsConfig.fromJson(rawDns.cast<String, dynamic>()),
      advanced: rawAdv == null
          ? const ProxyAdvancedConfig()
          : ProxyAdvancedConfig.fromJson(rawAdv.cast<String, dynamic>()),
    );
  }
}
