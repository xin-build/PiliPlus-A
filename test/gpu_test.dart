import 'package:flutter_test/flutter_test.dart';
import 'package:PiliPlus/services/gpu/native_gpu_compute.dart';

// ignore_for_file: avoid_print
void main() {
  test('NativeGpuCompute probes GPU devices safely', () {
    print('OpenCL GPU Supported: ${NativeGpuCompute.isSupported}');
    for (final device in NativeGpuCompute.detectedDevices) {
      print('Detected Device: $device');
    }
  });
}
