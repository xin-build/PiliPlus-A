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
  };

  String toJsonString() => jsonEncode(toJson());

  factory ContainerConfig.fromJson(Map<String, dynamic> json) {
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

/// 虚拟容器多会话交互终端状态模型
class TerminalSessionState {
  const TerminalSessionState({
    required this.id,
    required this.title,
    this.workingDir = '/root/workspace',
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
  final Map<String, String> sessionEnv;
  final List<String> commandHistory;
  final TerminalSessionStatus status;
  final String activeCommand;
  final int? lastExitCode;
  final int createdAtMs;
  final List<ContainerConsoleLine> lines;

  bool get isRunning => status == TerminalSessionStatus.running;

  TerminalSessionState copyWith({
    String? id,
    String? title,
    String? workingDir,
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
