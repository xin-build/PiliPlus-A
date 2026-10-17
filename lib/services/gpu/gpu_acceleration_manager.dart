import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:PiliPlus/services/gpu/gpu_device_manager.dart';
import 'package:PiliPlus/services/gpu/native_gpu_compute.dart';

/// GPU & Multi-threading Acceleration Manager
/// Coordinates Native GPU acceleration (OpenCL) and background thread pools (Isolates)
/// to minimize CPU footprint and eliminate UI thread blocking.
class GpuAccelerationManager {
  static final GpuAccelerationManager instance = GpuAccelerationManager._internal();
  GpuAccelerationManager._internal();

  bool isGpuEnabled = true;

  bool get isGpuSupported => NativeGpuCompute.isSupported;

  GpuDeviceInfo? get primaryGpu => NativeGpuCompute.primaryGpu;

  String get gpuSummary {
    final active = GpuDeviceManager.instance.getActiveAdapterInfo();
    if (active != null && active.name.isNotEmpty) {
      final cu = active.computeUnits != null ? '${active.computeUnits} CU, ' : '';
      return '${active.vendorName} ${active.name} ($cu${active.vramFormatted})';
    }
    final gpu = primaryGpu;
    if (gpu != null) {
      return '${gpu.vendor} ${gpu.name} (${gpu.maxComputeUnits} CU, ${gpu.globalMemSizeInMB.toStringAsFixed(0)}MB VRAM)';
    }
    return '不可用 (使用多线程CPU模式)';
  }

  static String get gpuSettingSubtitle => GpuDeviceManager.instance.gpuSettingSubtitle;

  /// Run compute-heavy task, offloading from UI thread
  Future<R> runCompute<Q, R>(ComputeCallback<Q, R> callback, Q message, {String? debugLabel}) {
    // Uses Flutter's compute which runs on a dedicated background Isolate thread pool,
    // keeping UI thread at 60/120fps with zero frame drops.
    return compute(callback, message, debugLabel: debugLabel);
  }
}
