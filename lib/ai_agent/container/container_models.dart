import 'dart:convert';
import 'dart:ffi' as ffi;
import 'dart:io' show Platform;

enum DebianSuite {
  bookworm('12 Bookworm (LTS)', 'bookworm', '轻量稳定 · 低内存占用的 Debian 12 长期支持版'),
  trixie('13 Trixie (新版)', 'trixie', '更新的 Node.js / glibc / 工具链，适合最新 ACP CLI'),
  sid('Sid (滚动开发)', 'sid', '滚动前沿软件包');

  const DebianSuite(this.label, this.codename, this.desc);
  final String label;
  final String codename;
  final String desc;

  static DebianSuite fromCodename(String? raw) => values.firstWhere(
    (e) => e.codename == raw,
    orElse: () => DebianSuite.bookworm,
  );
}

enum DebianMirror {
  tuna('清华 TUNA 镜像', 'mirrors.tuna.tsinghua.edu.cn', true),
  bfsu('北外 BFSU 镜像', 'mirrors.bfsu.edu.cn', true),
  iscas('中科院 ISCAS 镜像', 'mirrors.iscas.ac.cn', true),
  ustc('中科大 USTC 镜像', 'mirrors.ustc.edu.cn', false),
  official('LinuxContainers 官方', 'deb.debian.org', false);

  const DebianMirror(this.label, this.host, this.supportsLxcImages);
  final String label;
  final String host;
  final bool supportsLxcImages;

  static DebianMirror fromName(String? raw) => values.firstWhere(
    (e) => e.name == raw || e.host == raw,
    orElse: () => DebianMirror.tuna,
  );
}

enum ContainerArch {
  arm64('arm64', 'aarch64', 'ARM64 (Android/iOS/Apple Silicon)'),
  amd64('amd64', 'x86_64', 'x86_64 (PC/模拟器)'),
  armhf('armhf', 'armv7l', 'ARMv7 (32位旧设备)');

  const ContainerArch(this.debArch, this.gnuArch, this.desc);
  final String debArch;
  final String gnuArch;
  final String desc;

  static ContainerArch detectHostArch() {
    switch (ffi.Abi.current()) {
      case ffi.Abi.androidArm64:
      case ffi.Abi.iosArm64:
      case ffi.Abi.linuxArm64:
      case ffi.Abi.macosArm64:
      case ffi.Abi.windowsArm64:
        return ContainerArch.arm64;
      case ffi.Abi.androidArm:
      case ffi.Abi.linuxArm:
        return ContainerArch.armhf;
      default:
        if (Platform.isAndroid || Platform.isIOS) {
          return ContainerArch.arm64;
        }
        return ContainerArch.amd64;
    }
  }

  static ContainerArch fromName(String? raw) => values.firstWhere(
    (e) => e.debArch == raw || e.name == raw,
    orElse: detectHostArch,
  );
}

enum ContainerLifecycleState {
  uninstalled('未下载', '按需从镜像站下载 Debian rootfs，不占用空闲内存与磁盘'),
  downloading('正在下载', '正在流式拉取精简 Debian RootFS...'),
  extracting('正在解压', '正在初始化轻量化容器根目录并裁剪冗余文档...'),
  stopped('已关闭', '容器已停止，零 CPU 与后台内存占用'),
  starting('启动中', '正在挂载工作区并初始化虚拟终端环境...'),
  running('运行中', '虚拟 Debian 环境就绪，可直接执行命令与调用 AGY ACP'),
  error('状态异常', '请检查架构、存储权限或网络镜像配置');

  const ContainerLifecycleState(this.label, this.desc);
  final String label;
  final String desc;
}

/// Android 端容器执行方案
enum ContainerAndroidBackend {
  proot('proot', 'PRoot (免 Root)', '无需 Root 权限，在用户空间拦截系统调用运行 Debian'),
  chroot('chroot', 'Chroot (Root)', '需要 Root (Magisk/KernelSU/APatch)，原生 Chroot 挂载直通、零额外开销'),
  ruri('ruri', 'Ruri 容器 (Root)', '需要 Root，基于 Moe-hacker/Ruri 静态容器（支持 Unshare 与安全挂载，高效率推荐）');

  const ContainerAndroidBackend(this.id, this.label, this.desc);
  final String id;
  final String label;
  final String desc;

  static ContainerAndroidBackend fromName(String? raw) => values.firstWhere(
    (e) => e.name == raw || e.id == raw,
    orElse: () => ContainerAndroidBackend.proot,
  );
}

class ContainerConfig {
  const ContainerConfig({
    this.enabled = false,
    this.suite = DebianSuite.bookworm,
    this.arch,
    this.mirror = DebianMirror.tuna,
    this.androidBackend = ContainerAndroidBackend.proot,
    this.customRootfsUrl = '',
    this.customProotUrl = '',
    this.customRuriUrl = '',
    this.npmRegistry = 'https://registry.npmmirror.com',
    this.antigravityPackage = '@google/antigravity',
    this.antigravityInstalled = false,
    this.antigravityVersion = '',
    this.antigravityBinPath = '/usr/local/bin/agy',
    this.workingDir = '/root/workspace',
    this.memoryLimitMb = 512,
    this.autoInjectProxy = true,
    this.stripDocsOnExtract = true,
    this.installedAtMs = 0,
    this.wslDistroName = 'PiliPlus-Debian',
    this.wslInstallPath = '',
    this.customVirtualKeys = const [],
    this.virtualKeyTwoRows = false,
    this.terminalPageSize = 80,
  });

  final bool enabled;
  final DebianSuite suite;
  final ContainerArch? arch;
  final DebianMirror mirror;
  final ContainerAndroidBackend androidBackend;
  final String customRootfsUrl;
  final String customProotUrl;
  final String customRuriUrl;
  final String npmRegistry;
  final String antigravityPackage;
  final bool antigravityInstalled;
  final String antigravityVersion;
  final String antigravityBinPath;
  final String workingDir;
  final int memoryLimitMb;
  final bool autoInjectProxy;
  final bool stripDocsOnExtract;
  final int installedAtMs;
  final String wslDistroName;
  final String wslInstallPath;
  final List<TerminalVirtualKeySpec> customVirtualKeys;
  final bool virtualKeyTwoRows;
  final int terminalPageSize;

  List<TerminalVirtualKeySpec> get effectiveVirtualKeys =>
      customVirtualKeys.isNotEmpty
      ? customVirtualKeys
      : TerminalVirtualKeySpec.defaultKeys;

  ContainerArch get effectiveArch => arch ?? ContainerArch.detectHostArch();

  /// 返回主选镜像源地址（用于兼容单 URL 校验与 UI 预览）
  String resolveRootfsUrl() => resolveCandidateRootfsUrls().first;

  /// 返回按优先级排列的候选 Debian RootFS LXC 镜像列表（支持镜像 403/404 自动回退）
  List<String> resolveCandidateRootfsUrls() {
    if (customRootfsUrl.trim().isNotEmpty) {
      return [customRootfsUrl.trim()];
    }
    final archSlug = effectiveArch.debArch;
    final c = suite.codename;
    String lxcUrlFor(DebianMirror m) {
      if (m == DebianMirror.official) {
        return 'https://images.linuxcontainers.org/images/debian/$c/$archSlug/default/';
      }
      return 'https://${m.host}/lxc-images/images/debian/$c/$archSlug/default/';
    }

    final candidates = <String>[];
    void addUnique(String url) {
      if (!candidates.contains(url)) candidates.add(url);
    }

    if (mirror == DebianMirror.official) {
      addUnique(lxcUrlFor(DebianMirror.official));
    } else if (mirror.supportsLxcImages) {
      addUnique(lxcUrlFor(mirror));
    }

    for (final fallback in const [
      DebianMirror.tuna,
      DebianMirror.bfsu,
      DebianMirror.iscas,
      DebianMirror.official,
    ]) {
      addUnique(lxcUrlFor(fallback));
    }
    return candidates;
  }

  /// 生成 apt sources.list（写入容器内部保证高效装包）
  String buildAptSourcesList() {
    final host = mirror.host;
    final c = suite.codename;
    if (suite == DebianSuite.sid) {
      return 'deb https://$host/debian/ sid main contrib non-free-firmware\n';
    }
    return '''
deb https://$host/debian/ $c main contrib non-free-firmware
deb https://$host/debian/ $c-updates main contrib non-free-firmware
deb https://$host/debian-security $c-security main contrib non-free-firmware
''';
  }

  ContainerConfig copyWith({
    bool? enabled,
    DebianSuite? suite,
    ContainerArch? arch,
    DebianMirror? mirror,
    ContainerAndroidBackend? androidBackend,
    String? customRootfsUrl,
    String? customProotUrl,
    String? customRuriUrl,
    String? npmRegistry,
    String? antigravityPackage,
    bool? antigravityInstalled,
    String? antigravityVersion,
    String? antigravityBinPath,
    String? workingDir,
    int? memoryLimitMb,
    bool? autoInjectProxy,
    bool? stripDocsOnExtract,
    int? installedAtMs,
    String? wslDistroName,
    String? wslInstallPath,
    List<TerminalVirtualKeySpec>? customVirtualKeys,
    bool? virtualKeyTwoRows,
    int? terminalPageSize,
  }) {
    return ContainerConfig(
      enabled: enabled ?? this.enabled,
      suite: suite ?? this.suite,
      arch: arch ?? this.arch,
      mirror: mirror ?? this.mirror,
      androidBackend: androidBackend ?? this.androidBackend,
      customRootfsUrl: customRootfsUrl ?? this.customRootfsUrl,
      customProotUrl: customProotUrl ?? this.customProotUrl,
      customRuriUrl: customRuriUrl ?? this.customRuriUrl,
      npmRegistry: npmRegistry ?? this.npmRegistry,
      antigravityPackage: antigravityPackage ?? this.antigravityPackage,
      antigravityInstalled: antigravityInstalled ?? this.antigravityInstalled,
      antigravityVersion: antigravityVersion ?? this.antigravityVersion,
      antigravityBinPath: antigravityBinPath ?? this.antigravityBinPath,
      workingDir: workingDir ?? this.workingDir,
      memoryLimitMb: memoryLimitMb ?? this.memoryLimitMb,
      autoInjectProxy: autoInjectProxy ?? this.autoInjectProxy,
      stripDocsOnExtract: stripDocsOnExtract ?? this.stripDocsOnExtract,
      installedAtMs: installedAtMs ?? this.installedAtMs,
      wslDistroName: wslDistroName ?? this.wslDistroName,
      wslInstallPath: wslInstallPath ?? this.wslInstallPath,
      customVirtualKeys: customVirtualKeys ?? this.customVirtualKeys,
      virtualKeyTwoRows: virtualKeyTwoRows ?? this.virtualKeyTwoRows,
      terminalPageSize: terminalPageSize ?? this.terminalPageSize,
    );
  }

  Map<String, dynamic> toJson() => {
    'enabled': enabled,
    'suite': suite.codename,
    'arch': effectiveArch.debArch,
    'mirror': mirror.name,
    'androidBackend': androidBackend.name,
    'customRootfsUrl': customRootfsUrl,
    'customProotUrl': customProotUrl,
    'customRuriUrl': customRuriUrl,
    'npmRegistry': npmRegistry,
    'antigravityPackage': antigravityPackage,
    'antigravityInstalled': antigravityInstalled,
    'antigravityVersion': antigravityVersion,
    'antigravityBinPath': antigravityBinPath,
    'workingDir': workingDir,
    'memoryLimitMb': memoryLimitMb,
    'autoInjectProxy': autoInjectProxy,
    'stripDocsOnExtract': stripDocsOnExtract,
    'installedAtMs': installedAtMs,
    'wslDistroName': wslDistroName,
    'wslInstallPath': wslInstallPath,
    'customVirtualKeys': customVirtualKeys.map((e) => e.toJson()).toList(),
    'virtualKeyTwoRows': virtualKeyTwoRows,
    'terminalPageSize': terminalPageSize,
  };

  String toJsonString() => jsonEncode(toJson());

  factory ContainerConfig.fromJson(Map<String, dynamic> json) {
    final rawKeys = json['customVirtualKeys'];
    final parsedKeys = <TerminalVirtualKeySpec>[];
    if (rawKeys is List) {
      for (final item in rawKeys) {
        if (item is Map) {
          parsedKeys.add(
            TerminalVirtualKeySpec.fromJson(Map<String, dynamic>.from(item)),
          );
        }
      }
    }
    return ContainerConfig(
      enabled: json['enabled'] as bool? ?? false,
      suite: DebianSuite.fromCodename(json['suite']?.toString()),
      arch: json['arch'] != null
          ? ContainerArch.fromName(json['arch']?.toString())
          : null,
      mirror: DebianMirror.fromName(json['mirror']?.toString()),
      androidBackend: ContainerAndroidBackend.fromName(
        json['androidBackend']?.toString(),
      ),
      customRootfsUrl: json['customRootfsUrl']?.toString() ?? '',
      customProotUrl: json['customProotUrl']?.toString() ?? '',
      customRuriUrl: json['customRuriUrl']?.toString() ?? '',
      npmRegistry:
          json['npmRegistry']?.toString() ?? 'https://registry.npmmirror.com',
      antigravityPackage:
          json['antigravityPackage']?.toString() ?? '@google/antigravity',
      antigravityInstalled: json['antigravityInstalled'] as bool? ?? false,
      antigravityVersion: json['antigravityVersion']?.toString() ?? '',
      antigravityBinPath:
          json['antigravityBinPath']?.toString() ?? '/usr/local/bin/agy',
      workingDir: json['workingDir']?.toString() ?? '/root/workspace',
      memoryLimitMb: (json['memoryLimitMb'] as num?)?.toInt() ?? 512,
      autoInjectProxy: json['autoInjectProxy'] as bool? ?? true,
      stripDocsOnExtract: json['stripDocsOnExtract'] as bool? ?? true,
      installedAtMs: (json['installedAtMs'] as num?)?.toInt() ?? 0,
      wslDistroName: json['wslDistroName']?.toString() ?? 'PiliPlus-Debian',
      wslInstallPath: json['wslInstallPath']?.toString() ?? '',
      customVirtualKeys: parsedKeys,
      virtualKeyTwoRows: json['virtualKeyTwoRows'] as bool? ?? false,
      terminalPageSize: ((json['terminalPageSize'] as num?)?.toInt() ?? 80)
          .clamp(30, 500),
    );
  }
}

class ContainerCapabilities {
  const ContainerCapabilities({
    required this.platformName,
    required this.arch,
    required this.backendKind,
    required this.canExecuteShell,
    required this.prootAvailable,
    this.rootAvailable = false,
    this.ruriAvailable = false,
    this.prootPath = '',
    this.ruriPath = '',
    this.rootfsPath = '',
    this.rootfsInstalled = false,
    this.diskUsageBytes = 0,
    this.wslDistros = const [],
    this.note = '',
  });

  final String platformName;
  final String arch;
  final String backendKind;
  final bool canExecuteShell;
  final bool prootAvailable;
  final bool rootAvailable;
  final bool ruriAvailable;
  final String prootPath;
  final String ruriPath;
  final String rootfsPath;
  final bool rootfsInstalled;
  final int diskUsageBytes;
  final List<String> wslDistros;
  final String note;
}

class ContainerExecResult {
  const ContainerExecResult({
    required this.exitCode,
    required this.stdout,
    required this.stderr,
    required this.durationMs,
    this.backendUsed = 'none',
  });

  final int exitCode;
  final String stdout;
  final String stderr;
  final int durationMs;
  final String backendUsed;

  bool get ok => exitCode == 0;

  String get combinedOutput {
    final s = stdout.trimRight();
    final e = stderr.trimRight();
    if (s.isNotEmpty && e.isNotEmpty) return '$s\n$e';
    return s.isNotEmpty ? s : e;
  }
}

enum TerminalSessionStatus {
  idle('空闲'),
  running('运行中'),
  closed('已关闭');

  const TerminalSessionStatus(this.label);
  final String label;
}

class ContainerConsoleLine {
  const ContainerConsoleLine({
    required this.timestampMs,
    required this.text,
    this.isCommand = false,
    this.isError = false,
    this.isSystem = false,
  });

  final int timestampMs;
  final String text;
  final bool isCommand;
  final bool isError;
  final bool isSystem;
}

enum TerminalVirtualKeyKind {
  action,
  modifier,
  snippet,
  danger,
}

/// 终端自定义虚拟功能键/快捷片段条目
class TerminalVirtualKeySpec {
  const TerminalVirtualKeySpec({
    required this.id,
    required this.label,
    required this.payload,
    this.kind = TerminalVirtualKeyKind.snippet,
    this.autoSubmit = false,
  });

  final String id;
  final String label;
  final String payload;
  final TerminalVirtualKeyKind kind;
  final bool autoSubmit;

  bool get isModifier => kind == TerminalVirtualKeyKind.modifier;
  bool get isDanger => kind == TerminalVirtualKeyKind.danger;

  TerminalVirtualKeySpec copyWith({
    String? id,
    String? label,
    String? payload,
    TerminalVirtualKeyKind? kind,
    bool? autoSubmit,
  }) {
    return TerminalVirtualKeySpec(
      id: id ?? this.id,
      label: label ?? this.label,
      payload: payload ?? this.payload,
      kind: kind ?? this.kind,
      autoSubmit: autoSubmit ?? this.autoSubmit,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'label': label,
    'payload': payload,
    'kind': kind.name,
    'autoSubmit': autoSubmit,
  };

  factory TerminalVirtualKeySpec.fromJson(Map<String, dynamic> json) {
    final rawKind = json['kind']?.toString() ?? '';
    final parsedKind = TerminalVirtualKeyKind.values.firstWhere(
      (k) => k.name == rawKind,
      orElse: () => TerminalVirtualKeyKind.snippet,
    );
    final label = json['label']?.toString() ?? '';
    final payload = json['payload']?.toString() ?? label;
    final id = json['id']?.toString() ?? (payload.isNotEmpty ? payload : label);
    return TerminalVirtualKeySpec(
      id: id,
      label: label.isNotEmpty ? label : payload,
      payload: payload,
      kind: parsedKind,
      autoSubmit: json['autoSubmit'] as bool? ?? false,
    );
  }

  static const List<TerminalVirtualKeySpec> defaultKeys = [
    TerminalVirtualKeySpec(id: 'ESC', label: 'Esc', payload: 'ESC', kind: TerminalVirtualKeyKind.action),
    TerminalVirtualKeySpec(id: 'TAB', label: 'Tab', payload: 'TAB', kind: TerminalVirtualKeyKind.action),
    TerminalVirtualKeySpec(id: 'CTRL', label: 'Ctrl', payload: 'CTRL', kind: TerminalVirtualKeyKind.modifier),
    TerminalVirtualKeySpec(id: 'ALT', label: 'Alt', payload: 'ALT', kind: TerminalVirtualKeyKind.modifier),
    TerminalVirtualKeySpec(id: 'LEFT', label: '←', payload: 'LEFT', kind: TerminalVirtualKeyKind.action),
    TerminalVirtualKeySpec(id: 'UP', label: '↑', payload: 'UP', kind: TerminalVirtualKeyKind.action),
    TerminalVirtualKeySpec(id: 'DOWN', label: '↓', payload: 'DOWN', kind: TerminalVirtualKeyKind.action),
    TerminalVirtualKeySpec(id: 'RIGHT', label: '→', payload: 'RIGHT', kind: TerminalVirtualKeyKind.action),
    TerminalVirtualKeySpec(id: 'HOME', label: 'Home', payload: 'HOME', kind: TerminalVirtualKeyKind.action),
    TerminalVirtualKeySpec(id: 'END', label: 'End', payload: 'END', kind: TerminalVirtualKeyKind.action),
    TerminalVirtualKeySpec(id: 'PGUP', label: 'PgUp', payload: 'PGUP', kind: TerminalVirtualKeyKind.action),
    TerminalVirtualKeySpec(id: 'PGDN', label: 'PgDn', payload: 'PGDN', kind: TerminalVirtualKeyKind.action),
    TerminalVirtualKeySpec(id: '/', label: '/', payload: '/'),
    TerminalVirtualKeySpec(id: '~', label: '~', payload: '~'),
    TerminalVirtualKeySpec(id: '-', label: '-', payload: '-'),
    TerminalVirtualKeySpec(id: '_', label: '_', payload: '_'),
    TerminalVirtualKeySpec(id: '|', label: '|', payload: '|'),
    TerminalVirtualKeySpec(id: '>', label: '>', payload: '>'),
    TerminalVirtualKeySpec(id: '&', label: '&', payload: '&'),
    TerminalVirtualKeySpec(id: '"', label: '"', payload: '"'),
    TerminalVirtualKeySpec(id: '^C', label: '^C', payload: '^C', kind: TerminalVirtualKeyKind.danger),
    TerminalVirtualKeySpec(id: '^D', label: '^D', payload: '^D', kind: TerminalVirtualKeyKind.danger),
    TerminalVirtualKeySpec(id: '^L', label: '^L', payload: '^L', kind: TerminalVirtualKeyKind.action),
  ];

  static const List<TerminalVirtualKeySpec> linuxOpsPreset = [
    ...defaultKeys,
    TerminalVirtualKeySpec(id: 'snip_su', label: 'su -', payload: 'su - '),
    TerminalVirtualKeySpec(id: 'snip_sudo', label: 'sudo', payload: 'sudo '),
    TerminalVirtualKeySpec(id: 'snip_grep', label: '| grep', payload: ' | grep '),
    TerminalVirtualKeySpec(id: 'snip_chmod', label: '+x', payload: 'chmod +x '),
    TerminalVirtualKeySpec(id: 'snip_whoami', label: 'whoami', payload: 'whoami', autoSubmit: true),
    TerminalVirtualKeySpec(id: 'snip_exit', label: 'exit', payload: 'exit', autoSubmit: true),
  ];

  static const List<TerminalVirtualKeySpec> editorPreset = [
    TerminalVirtualKeySpec(id: 'ESC', label: 'Esc', payload: 'ESC', kind: TerminalVirtualKeyKind.action),
    TerminalVirtualKeySpec(id: 'TAB', label: 'Tab', payload: 'TAB', kind: TerminalVirtualKeyKind.action),
    TerminalVirtualKeySpec(id: 'CTRL', label: 'Ctrl', payload: 'CTRL', kind: TerminalVirtualKeyKind.modifier),
    TerminalVirtualKeySpec(id: '^C', label: '^C', payload: '^C', kind: TerminalVirtualKeyKind.danger),
    TerminalVirtualKeySpec(id: '^D', label: '^D', payload: '^D', kind: TerminalVirtualKeyKind.danger),
    TerminalVirtualKeySpec(id: 'nano_save', label: '^O', payload: '^O', kind: TerminalVirtualKeyKind.action),
    TerminalVirtualKeySpec(id: 'nano_exit', label: '^X', payload: '^X', kind: TerminalVirtualKeyKind.action),
    TerminalVirtualKeySpec(id: 'vim_wq', label: ':wq', payload: ':wq', autoSubmit: true),
    TerminalVirtualKeySpec(id: 'vim_q', label: ':q!', payload: ':q!', autoSubmit: true),
    TerminalVirtualKeySpec(id: '/', label: '/', payload: '/'),
    TerminalVirtualKeySpec(id: 'LEFT', label: '←', payload: 'LEFT', kind: TerminalVirtualKeyKind.action),
    TerminalVirtualKeySpec(id: 'UP', label: '↑', payload: 'UP', kind: TerminalVirtualKeyKind.action),
    TerminalVirtualKeySpec(id: 'DOWN', label: '↓', payload: 'DOWN', kind: TerminalVirtualKeyKind.action),
    TerminalVirtualKeySpec(id: 'RIGHT', label: '→', payload: 'RIGHT', kind: TerminalVirtualKeyKind.action),
  ];
}

/// 虚拟容器多会话交互终端状态模型
class TerminalSessionState {
  const TerminalSessionState({
    required this.id,
    required this.title,
    this.workingDir = '/root/workspace',
    this.currentUser = 'root',
    this.userStack = const [],
    this.sessionEnv = const {},
    this.commandHistory = const [],
    this.status = TerminalSessionStatus.idle,
    this.activeCommand = '',
    this.lastExitCode,
    this.createdAtMs = 0,
    this.lines = const [],
  });

  final String id;
  final String title;
  final String workingDir;
  final String currentUser;
  final List<String> userStack;
  final Map<String, String> sessionEnv;
  final List<String> commandHistory;
  final TerminalSessionStatus status;
  final String activeCommand;
  final int? lastExitCode;
  final int createdAtMs;
  final List<ContainerConsoleLine> lines;

  bool get isRunning => status == TerminalSessionStatus.running;
  String get homeDir => currentUser == 'root' ? '/root' : '/home/$currentUser';

  TerminalSessionState copyWith({
    String? id,
    String? title,
    String? workingDir,
    String? currentUser,
    List<String>? userStack,
    Map<String, String>? sessionEnv,
    List<String>? commandHistory,
    TerminalSessionStatus? status,
    String? activeCommand,
    int? lastExitCode,
    bool clearExitCode = false,
    int? createdAtMs,
    List<ContainerConsoleLine>? lines,
  }) {
    return TerminalSessionState(
      id: id ?? this.id,
      title: title ?? this.title,
      workingDir: workingDir ?? this.workingDir,
      currentUser: currentUser ?? this.currentUser,
      userStack: userStack ?? this.userStack,
      sessionEnv: sessionEnv ?? this.sessionEnv,
      commandHistory: commandHistory ?? this.commandHistory,
      status: status ?? this.status,
      activeCommand: activeCommand ?? this.activeCommand,
      lastExitCode: clearExitCode ? null : (lastExitCode ?? this.lastExitCode),
      createdAtMs: createdAtMs ?? this.createdAtMs,
      lines: lines ?? this.lines,
    );
  }
}
