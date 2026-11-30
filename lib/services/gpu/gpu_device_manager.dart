import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:PiliPlus/services/gpu/native_gpu_compute.dart';
import 'package:PiliPlus/services/gpu/windows_gpu_probe.dart';
import 'package:PiliPlus/utils/platform_utils.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:flutter/foundation.dart';

enum GpuType {
  dedicated,
  integrated,
  virtual,
  unknown,
}

enum GpuVendor {
  nvidia,
  intel,
  amd,
  apple,
  qualcomm,
  other,
}

class GpuAdapterInfo {
  final String id;
  final String name;
  final GpuVendor vendor;
  final GpuType type;
  final int vramBytes;
  final String driverVersion;
  final String pnpDeviceId;
  final int? computeUnits;

  const GpuAdapterInfo({
    required this.id,
    required this.name,
    required this.vendor,
    required this.type,
    required this.vramBytes,
    required this.driverVersion,
    required this.pnpDeviceId,
    this.computeUnits,
  });

  GpuAdapterInfo copyWith({
    String? id,
    String? name,
    GpuVendor? vendor,
    GpuType? type,
    int? vramBytes,
    String? driverVersion,
    String? pnpDeviceId,
    int? computeUnits,
  }) {
    return GpuAdapterInfo(
      id: id ?? this.id,
      name: name ?? this.name,
      vendor: vendor ?? this.vendor,
      type: type ?? this.type,
      vramBytes: vramBytes ?? this.vramBytes,
      driverVersion: driverVersion ?? this.driverVersion,
      pnpDeviceId: pnpDeviceId ?? this.pnpDeviceId,
      computeUnits: computeUnits ?? this.computeUnits,
    );
  }

  bool get isDedicated => type == GpuType.dedicated;
  bool get isIntegrated => type == GpuType.integrated;
  bool get isVirtual => type == GpuType.virtual;

  double get vramMB => vramBytes / (1024 * 1024);
  double get vramGB => vramBytes / (1024 * 1024 * 1024);

  String get vramFormatted {
    if (vramBytes <= 0) return '动态共享分配';
    if (vramMB >= 1024) {
      return '${vramGB.toStringAsFixed(1)} GB (${vramMB.toStringAsFixed(0)} MB)';
    }
    return '${vramMB.toStringAsFixed(0)} MB';
  }

  String get vendorName {
    switch (vendor) {
      case GpuVendor.nvidia:
        return 'NVIDIA';
      case GpuVendor.intel:
        return 'Intel';
      case GpuVendor.amd:
        return 'AMD';
      case GpuVendor.apple:
        return 'Apple';
      case GpuVendor.qualcomm:
        return 'Qualcomm';
      case GpuVendor.other:
        return '通用图形适配器';
    }
  }

  String get typeLabel {
    switch (type) {
      case GpuType.dedicated:
        return '独立高性能显卡 (dGPU)';
      case GpuType.integrated:
        return '集成低功耗核显 (iGPU)';
      case GpuType.virtual:
        return '虚拟/软件显示适配器';
      case GpuType.unknown:
        return '标准显示设备';
    }
  }

  String get typeTag {
    switch (type) {
      case GpuType.dedicated:
        return '独显·高性能';
      case GpuType.integrated:
        return '核显·省电';
      case GpuType.virtual:
        return '虚拟适配器';
      case GpuType.unknown:
        return '图形设备';
    }
  }

  @override
  String toString() =>
      'GpuAdapterInfo($name, $vendorName, $typeTag, VRAM: $vramFormatted, Driver: $driverVersion)';
}

class GpuVerificationResult {
  final bool verified;
  final int physicalGpuCount;
  final int dedicatedCount;
  final int integratedCount;
  final String statusText;
  final List<String> details;
  final DateTime checkTime;

  const GpuVerificationResult({
    required this.verified,
    required this.physicalGpuCount,
    required this.dedicatedCount,
    required this.integratedCount,
    required this.statusText,
    required this.details,
    required this.checkTime,
  });
}

class GpuDeviceManager {
  static final GpuDeviceManager instance = GpuDeviceManager._internal();
  GpuDeviceManager._internal();

  List<GpuAdapterInfo> _cachedAdapters = [];
  bool _initialized = false;
  Future<List<GpuAdapterInfo>>? _probingFuture;
  GpuVerificationResult? _lastVerification;

  List<GpuAdapterInfo> get adapters => List.unmodifiable(_cachedAdapters);
  GpuVerificationResult? get lastVerification => _lastVerification;

  @visibleForTesting
  void seedAdaptersForTest(List<GpuAdapterInfo> adapters) {
    _cachedAdapters = List<GpuAdapterInfo>.from(adapters);
    _initialized = true;
    _performVerification();
  }

  /// Returns the preferred adapter when in `auto` mode (prioritizes non-virtual dGPU, then iGPU).
  GpuAdapterInfo? getPreferredAdapter() {
    if (_cachedAdapters.isEmpty) return null;
    return _cachedAdapters
            .where((a) => a.isDedicated && !a.isVirtual)
            .firstOrNull ??
        _cachedAdapters.where((a) => !a.isVirtual).firstOrNull ??
        _cachedAdapters.firstOrNull;
  }

  /// Resolves the active GPU adapter info based on current user settings.
  GpuAdapterInfo? getActiveAdapterInfo() {
    ensureInitialized();
    final mode = Pref.renderGpuMode;

    if (mode == 'high_performance') {
      return _cachedAdapters
              .where((a) => a.isDedicated && !a.isVirtual)
              .firstOrNull ??
          _cachedAdapters.where((a) => !a.isVirtual).firstOrNull ??
          _cachedAdapters.firstOrNull;
    }

    if (mode == 'power_saving') {
      return _cachedAdapters
              .where((a) => a.isIntegrated && !a.isVirtual)
              .firstOrNull ??
          _cachedAdapters.where((a) => !a.isVirtual).firstOrNull ??
          _cachedAdapters.firstOrNull;
    }

    if (mode == 'custom') {
      final target = Pref.renderGpuName.trim();
      if (target.isNotEmpty) {
        final exact = _cachedAdapters
            .where((a) => a.name.toLowerCase() == target.toLowerCase())
            .firstOrNull;
        if (exact != null) return exact;
        final partial = _cachedAdapters
            .where(
              (a) =>
                  a.name.toLowerCase().contains(target.toLowerCase()) ||
                  target.toLowerCase().contains(a.name.toLowerCase()),
            )
            .firstOrNull;
        if (partial != null) return partial;
        return GpuAdapterInfo(
          id: 'custom_gpu',
          name: target,
          vendor: _detectVendor(target, ''),
          type: GpuType.dedicated,
          vramBytes: 0,
          driverVersion: '',
          pnpDeviceId: '',
        );
      }
    }

    return getPreferredAdapter();
  }

  /// Get the effective GPU adapter name to pass to MPV (`d3d11-adapter` / `vulkan-device`).
  String? getEffectiveGpuAdapter() {
    if (!PlatformUtils.isDesktop) return null;
    ensureInitialized();
    final mode = Pref.renderGpuMode;

    if (mode == 'auto') {
      return null;
    }

    final active = getActiveAdapterInfo();
    if (active != null && active.name.isNotEmpty) {
      return active.name;
    }
    return null;
  }

  /// Get the effective GPU adapter to pass to MPV's `d3d11-adapter` on Windows
  String? getEffectiveD3D11Adapter() {
    if (!Platform.isWindows) return null;
    return getEffectiveGpuAdapter();
  }

  /// Sync Windows OS GPU Preference in Registry (HKCU\Software\Microsoft\DirectX\UserGpuPreferences)
  Future<void> syncOsGpuPreference() async {
    if (!Platform.isWindows) return;
    try {
      final exe = Platform.resolvedExecutable;
      if (exe.isEmpty) return;
      final mode = Pref.renderGpuMode;
      String? prefValue;
      if (mode == 'high_performance') {
        prefValue = 'GpuPreference=2;';
      } else if (mode == 'power_saving') {
        prefValue = 'GpuPreference=1;';
      } else if (mode == 'custom') {
        final target = Pref.renderGpuName.trim();
        final match =
            _cachedAdapters.where((a) => a.name == target).firstOrNull;
        if (match != null) {
          prefValue = match.isDedicated ? 'GpuPreference=2;' : 'GpuPreference=1;';
        } else {
          final s = target.toLowerCase();
          if (s.contains('nvidia') ||
              s.contains('geforce') ||
              s.contains('rtx') ||
              s.contains('gtx')) {
            prefValue = 'GpuPreference=2;';
          } else {
            prefValue = 'GpuPreference=1;';
          }
        }
      }

      if (WindowsGpuProbe.syncDirectXUserGpuPreference(exe, prefValue)) {
        return;
      }

      if (prefValue != null) {
        await Process.run('reg', [
          'add',
          r'HKCU\Software\Microsoft\DirectX\UserGpuPreferences',
          '/v',
          exe,
          '/t',
          'REG_SZ',
          '/d',
          prefValue,
          '/f',
        ]).timeout(const Duration(seconds: 4));
      } else {
        await Process.run('reg', [
          'delete',
          r'HKCU\Software\Microsoft\DirectX\UserGpuPreferences',
          '/v',
          exe,
          '/f',
        ]).timeout(const Duration(seconds: 4));
      }
    } catch (e) {
      if (kDebugMode) debugPrint('syncOsGpuPreference error: $e');
    }
  }

  /// Cap the user's forward cache only for iGPU, virtual, or low-VRAM adapters.
  /// Discrete GPUs keep the configured buffer.
  int resolveDemuxerMaxBytes(int userBytes) {
    if (!PlatformUtils.isDesktop) return userBytes;
    return resolveDemuxerMaxBytesForAdapter(
      getActiveAdapterInfo(),
      userBytes,
      adaptiveGpuVram: Pref.adaptiveGpuVram,
    );
  }

  /// Pure adapter-based demuxer budget calculation used by [resolveDemuxerMaxBytes].
  int resolveDemuxerMaxBytesForAdapter(
    GpuAdapterInfo? active,
    int userBytes, {
    required bool adaptiveGpuVram,
  }) {
    if (!adaptiveGpuVram || active == null) return userBytes;
    final lowVram = active.vramBytes > 0 && active.vramMB < 1900;
    if (active.isIntegrated || active.isVirtual || lowVram) {
      final cap = getAdaptiveDemuxerBytesForAdapter(active);
      return userBytes < cap ? userBytes : cap;
    }
    return userBytes;
  }

  /// Calculate adaptive demuxer buffer limit based on selected GPU VRAM
  int getAdaptiveDemuxerBytes() {
    if (!PlatformUtils.isDesktop) return 134217728; // 128MB
    return getAdaptiveDemuxerBytesForAdapter(getActiveAdapterInfo());
  }

  /// Calculate adaptive demuxer buffer limit for a given [activeGpu].
  int getAdaptiveDemuxerBytesForAdapter(GpuAdapterInfo? activeGpu) {
    if (activeGpu != null) {
      if (activeGpu.isDedicated && activeGpu.vramMB >= 3800) {
        // High-end dedicated GPU (>=4GB VRAM): 256MB demuxer cache
        return 268435456;
      } else if (activeGpu.isDedicated && activeGpu.vramMB >= 1900) {
        // Standard dedicated GPU (2GB-4GB VRAM): 160MB demuxer cache
        return 167772160;
      } else if (activeGpu.isIntegrated || activeGpu.isVirtual) {
        // Integrated or virtual GPU: conservative 96MB cache to prevent shared RAM pressure
        return 100663296;
      }
    }
    return 134217728; // Default 128MB
  }

  String get gpuSettingSubtitle {
    if (PlatformUtils.isMobile) {
      return '由移动端系统底层 (Vulkan/GLES/Metal) 自动统一调度';
    }
    ensureInitialized();
    final mode = Pref.renderGpuMode;
    final active = getActiveAdapterInfo()?.name;
    if (mode == 'auto') {
      return '自动调度（不锁定显卡，由系统和驱动选择）';
    } else if (mode == 'high_performance') {
      return '高性能模式（优先独立显卡：${active ?? "自动选择"}）';
    } else if (mode == 'power_saving') {
      return '省电节能模式（优先集成显卡：${active ?? "自动选择"}）';
    } else if (mode == 'custom') {
      return '锁定显卡：${Pref.renderGpuName.isNotEmpty ? Pref.renderGpuName : (active ?? "未指定")}';
    }
    return '自动调度';
  }

  /// Ensure detection has been triggered
  void ensureInitialized() {
    if (!_initialized && _probingFuture == null) {
      probeAdapters();
    }
  }

  /// Asynchronously probe system GPU adapters (concurrent calls share the in-flight Future)
  Future<List<GpuAdapterInfo>> probeAdapters({bool force = false}) {
    if (_initialized && !force && _cachedAdapters.isNotEmpty) {
      return Future.value(_cachedAdapters);
    }
    if (_probingFuture != null && !force) {
      return _probingFuture!;
    }
    final future = _doProbeAdapters();
    _probingFuture = future;
    return future;
  }

  Future<List<GpuAdapterInfo>> _doProbeAdapters() async {
    try {
      if (Platform.isWindows) {
        _cachedAdapters = await _probeWindowsGpus();
        await syncOsGpuPreference();
      } else if (Platform.isLinux) {
        _cachedAdapters = await _probeLinuxGpus();
      } else if (Platform.isMacOS) {
        _cachedAdapters = await _probeMacGpus();
      } else {
        _cachedAdapters = _probeMobileGpus();
      }
    } catch (e) {
      if (kDebugMode) debugPrint('GpuDeviceManager.probeAdapters error: $e');
    } finally {
      _initialized = true;
      _probingFuture = null;
      _performVerification();
    }

    return _cachedAdapters;
  }

  /// Verification with host machine hardware
  GpuVerificationResult verifyWithHardware() {
    _performVerification();
    return _lastVerification!;
  }

  void _performVerification() {
    int physical = 0;
    int dgpu = 0;
    int igpu = 0;
    final List<String> details = [];

    for (final adapter in _cachedAdapters) {
      if (!adapter.isVirtual) {
        physical++;
        if (adapter.isDedicated) {
          dgpu++;
          details.add(
            '• 独立显卡: ${adapter.name} (${adapter.vramFormatted}, 驱动: ${adapter.driverVersion})',
          );
        } else if (adapter.isIntegrated) {
          igpu++;
          details.add(
            '• 集成显卡: ${adapter.name} (${adapter.vramFormatted}, 驱动: ${adapter.driverVersion})',
          );
        } else {
          details.add('• 显示设备: ${adapter.name} (${adapter.vramFormatted})');
        }
      } else {
        details.add('• 虚拟设备 (已忽略): ${adapter.name}');
      }
    }

    final bool verified = physical > 0;
    final String status = verified
        ? '已成功与本机物理显卡设备校验一致（发现 $physical 块物理 GPU：$dgpu 独显 / $igpu 核显）'
        : '未能检测到物理独立或集成显卡，回退至系统通用渲染器';

    _lastVerification = GpuVerificationResult(
      verified: verified,
      physicalGpuCount: physical,
      dedicatedCount: dgpu,
      integratedCount: igpu,
      statusText: status,
      details: details,
      checkTime: DateTime.now(),
    );
  }

  Future<List<GpuAdapterInfo>> _probeWindowsGpus() async {
    final List<GpuAdapterInfo> list = [];

    // Run DXGI adapter enumeration + OpenCL probing off the UI isolate without spawning PowerShell.
    final dxgiFuture = Isolate.run(WindowsGpuProbe.enumerateAdapters).catchError(
      (_) => const <WindowsRawGpuInfo>[],
    );
    final openClFuture = NativeGpuCompute.detectDevicesAsync().catchError(
      (_) => const <GpuDeviceInfo>[],
    );

    final results = await Future.wait([dxgiFuture, openClFuture]);
    final rawAdapters = results[0] as List<WindowsRawGpuInfo>;
    final openClDevs = results[1] as List<GpuDeviceInfo>;

    final seenNames = <String>{};
    int index = 0;
    for (final raw in rawAdapters) {
      final key = raw.name.toLowerCase();
      if (!seenNames.add(key)) continue;

      final vendor = _detectVendor(raw.name, raw.pnpDeviceId);
      final type = raw.isSoftwareAdapter
          ? GpuType.virtual
          : _detectGpuType(
              raw.name,
              raw.pnpDeviceId,
              raw.dedicatedVideoMemory,
              vendor,
            );

      list.add(
        GpuAdapterInfo(
          id: 'win_gpu_$index',
          name: raw.name,
          vendor: vendor,
          type: type,
          vramBytes: raw.dedicatedVideoMemory,
          driverVersion: raw.driverVersion,
          pnpDeviceId: raw.pnpDeviceId,
        ),
      );
      index++;
    }

    // Enrich with OpenCL 64-bit VRAM & Compute Units
    int idx = list.length;
    for (final dev in openClDevs) {
      final devNameLower = dev.name.toLowerCase();
      final matchIdx = list.indexWhere(
        (a) =>
            a.name.toLowerCase() == devNameLower ||
            a.name.toLowerCase().contains(devNameLower) ||
            devNameLower.contains(a.name.toLowerCase()),
      );
      if (matchIdx >= 0) {
        final existing = list[matchIdx];
        final betterVram =
            (!existing.isIntegrated &&
                    dev.globalMemSizeInBytes > existing.vramBytes) ||
                existing.vramBytes <= 0
            ? dev.globalMemSizeInBytes
            : existing.vramBytes;
        list[matchIdx] = existing.copyWith(
          vramBytes: betterVram,
          computeUnits: dev.maxComputeUnits,
          type: existing.isVirtual
              ? GpuType.virtual
              : _detectGpuType(
                  existing.name,
                  existing.pnpDeviceId,
                  betterVram,
                  existing.vendor,
                ),
        );
      } else if (list.isEmpty) {
        final vendor = _detectVendor(dev.name, dev.vendor);
        final type = _detectGpuType(
          dev.name,
          '',
          dev.globalMemSizeInBytes,
          vendor,
        );
        list.add(
          GpuAdapterInfo(
            id: 'opencl_gpu_$idx',
            name: dev.name,
            vendor: vendor,
            type: type,
            vramBytes: dev.globalMemSizeInBytes,
            driverVersion: dev.driverVersion,
            pnpDeviceId: '',
            computeUnits: dev.maxComputeUnits,
          ),
        );
        idx++;
      }
    }

    return list;
  }

  Future<List<GpuAdapterInfo>> _probeLinuxGpus() async {
    final List<GpuAdapterInfo> list = [];
    try {
      final res = await Process.run(
        'lspci',
        ['-vnn'],
      ).timeout(const Duration(seconds: 2));
      if (res.exitCode == 0) {
        final lines = (res.stdout as String).split('\n');
        int idx = 0;
        for (final line in lines) {
          if (line.contains('VGA compatible controller') ||
              line.contains('3D controller') ||
              line.contains('Display controller')) {
            final name = line.split(':').last.trim();
            final vendor = _detectVendor(name, '');
            final type = _detectGpuType(name, '', 0, vendor);
            list.add(
              GpuAdapterInfo(
                id: 'linux_gpu_$idx',
                name: name,
                vendor: vendor,
                type: type,
                vramBytes: 0,
                driverVersion: '',
                pnpDeviceId: '',
              ),
            );
            idx++;
          }
        }
      }
    } catch (_) {}

    try {
      final openClDevs = await NativeGpuCompute.detectDevicesAsync();
      int idx = list.length;
      for (final dev in openClDevs) {
        final devNameLower = dev.name.toLowerCase();
        final matchIdx = list.indexWhere(
          (a) =>
              a.name.toLowerCase().contains(devNameLower) ||
              devNameLower.contains(a.name.toLowerCase()),
        );
        if (matchIdx >= 0) {
          final existing = list[matchIdx];
          list[matchIdx] = existing.copyWith(
            vramBytes: dev.globalMemSizeInBytes > existing.vramBytes
                ? dev.globalMemSizeInBytes
                : existing.vramBytes,
            driverVersion: existing.driverVersion.isEmpty
                ? dev.driverVersion
                : existing.driverVersion,
            computeUnits: dev.maxComputeUnits,
          );
        } else if (list.isEmpty) {
          list.add(
            GpuAdapterInfo(
              id: 'opencl_gpu_$idx',
              name: dev.name,
              vendor: _detectVendor(dev.name, dev.vendor),
              type: dev.isGpu ? GpuType.dedicated : GpuType.integrated,
              vramBytes: dev.globalMemSizeInBytes,
              driverVersion: dev.driverVersion,
              pnpDeviceId: '',
              computeUnits: dev.maxComputeUnits,
            ),
          );
          idx++;
        }
      }
    } catch (_) {}

    return list;
  }

  Future<List<GpuAdapterInfo>> _probeMacGpus() async {
    final List<GpuAdapterInfo> list = [];
    try {
      final res = await Process.run(
        'system_profiler',
        ['SPDisplaysDataType', '-json'],
      ).timeout(const Duration(seconds: 3));
      if (res.exitCode == 0) {
        final data = jsonDecode(res.stdout as String);
        final displays = data['SPDisplaysDataType'] as List?;
        if (displays != null) {
          int idx = 0;
          for (final d in displays) {
            final name = d['sppci_model']?.toString() ?? 'Apple Silicon GPU';
            final vram = d['spdisplays_vram']?.toString() ?? '';
            list.add(
              GpuAdapterInfo(
                id: 'mac_gpu_$idx',
                name: name,
                vendor: GpuVendor.apple,
                type: GpuType.integrated,
                vramBytes: 0,
                driverVersion: vram,
                pnpDeviceId: '',
              ),
            );
            idx++;
          }
        }
      }
    } catch (_) {}
    return list;
  }

  List<GpuAdapterInfo> _probeMobileGpus() {
    return [
      GpuAdapterInfo(
        id: 'mobile_soc_gpu',
        name: Platform.isAndroid
            ? 'Android 硬件图形管道 (Vulkan/OpenGL ES)'
            : 'iOS Metal 图形渲染加速',
        vendor: Platform.isIOS ? GpuVendor.apple : GpuVendor.qualcomm,
        type: GpuType.integrated,
        vramBytes: 0,
        driverVersion: '系统统一渲染调度',
        pnpDeviceId: 'SoC_Hardware_Renderer',
      ),
    ];
  }

  GpuVendor _detectVendor(String name, String pnpOrVendor) {
    final s = '${name.toLowerCase()} ${pnpOrVendor.toLowerCase()}';
    if (s.contains('ven_10de') ||
        s.contains('nvidia') ||
        s.contains('geforce') ||
        s.contains('quadro') ||
        s.contains('rtx') ||
        s.contains('gtx')) {
      return GpuVendor.nvidia;
    }
    if (s.contains('ven_8086') ||
        s.contains('intel') ||
        s.contains('uhd') ||
        s.contains('iris') ||
        s.contains('arc')) {
      return GpuVendor.intel;
    }
    if (s.contains('ven_1002') ||
        s.contains('amd') ||
        s.contains('radeon')) {
      return GpuVendor.amd;
    }
    if (s.contains('apple')) {
      return GpuVendor.apple;
    }
    if (s.contains('qualcomm') || s.contains('adreno')) {
      return GpuVendor.qualcomm;
    }
    return GpuVendor.other;
  }

  GpuType _detectGpuType(String name, String pnp, int vram, GpuVendor vendor) {
    final s = '${name.toLowerCase()} ${pnp.toLowerCase()}';
    if (s.contains('idd') ||
        s.contains('virtual') ||
        s.contains('remote') ||
        s.contains('basic render') ||
        s.contains('basic display') ||
        s.contains('software adapter') ||
        s.contains('microsoft') ||
        s.contains('parsec') ||
        s.contains('spacedesk')) {
      return GpuType.virtual;
    }

    // Explicit integrated graphics keywords across all vendors
    final isExplicitIntegrated = s.contains('uhd') ||
        s.contains('hd graphics') ||
        (s.contains('iris') &&
            !s.contains('iris xe max') &&
            !s.contains('dg1')) ||
        s.contains('integrated') ||
        s.contains('apu') ||
        s.contains('radeon(tm) graphics') ||
        s.contains('radeon graphics') ||
        s.contains('vega');

    if (isExplicitIntegrated) {
      return GpuType.integrated;
    }

    if (vendor == GpuVendor.nvidia) {
      return GpuType.dedicated;
    }
    if (vendor == GpuVendor.intel) {
      if (s.contains('arc a') ||
          s.contains('arc b') ||
          s.contains('xe max') ||
          s.contains('dg1') ||
          (s.contains('arc') && !s.contains('graphics'))) {
        return GpuType.dedicated;
      }
      return GpuType.integrated;
    }
    if (vendor == GpuVendor.amd) {
      if (s.contains('rx ') ||
          s.contains('radeon rx') ||
          s.contains('pro ') ||
          s.contains('firepro') ||
          s.contains('xt') ||
          s.contains('xtx')) {
        return GpuType.dedicated;
      }
      if (vram >= 2147483648 && !s.contains('graphics')) {
        return GpuType.dedicated;
      }
      return GpuType.integrated;
    }
    if (vram >= 2147483648) {
      return GpuType.dedicated;
    }
    return GpuType.integrated;
  }
}
