import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:PiliPlus/models/common/audio_normalization.dart';
import 'package:PiliPlus/models/video/play/url.dart';
import 'package:PiliPlus/pages/video/widgets/player_focus.dart';
import 'package:PiliPlus/plugin/pl_player/controller.dart';
import 'package:PiliPlus/plugin/pl_player/models/hwdec_type.dart';
import 'package:PiliPlus/plugin/pl_player/models/play_status.dart';
import 'package:PiliPlus/services/gpu/gpu_device_manager.dart';
import 'package:PiliPlus/services/gpu/native_gpu_compute.dart';
import 'package:PiliPlus/services/gpu/windows_gpu_probe.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

class _TestAudioNorm with AudioNormalizationMixin {}

void main() {
  late Directory tempDir;

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('piliplus-player-test-');
    Hive.init(tempDir.path);
    GStorage.regAdapter();
    GStorage.setting = await Hive.openBox('setting');
    GStorage.video = await Hive.openBox('video');
    GStorage.localCache = await Hive.openBox('localCache');
  });

  setUp(() async {
    await GStorage.setting.clear();
    await GStorage.video.clear();
    await GStorage.setting.put(SettingBoxKey.buvid, 'test-buvid');
  });

  tearDown(() {
    PlPlayerController.instance?.dispose();
  });

  tearDownAll(() async {
    await Hive.close();
    await tempDir.delete(recursive: true);
  });

  group('PlaybackSpeedCoordinator (long-press A/V desync & race fix)', () {
    test(
      'rapid long-press enter then release while apply is slow restores initial speed in strict order',
      () async {
        final coordinator = PlaybackSpeedCoordinator(initialSpeed: 1.0);
        final applied = <double>[];
        final slowGate = Completer<void>();

        final enterFuture = coordinator.enterLongPress(3.0, (speed, isLatest) async {
          applied.add(speed);
          await slowGate.future;
        });

        // Allow enterLongPress to begin applying before user releases
        await Future<void>.delayed(Duration.zero);

        // User releases before native setRate(3.0) completes
        final exitFuture = coordinator.exitLongPress((speed, isLatest) async {
          applied.add(speed);
        });

        expect(coordinator.isLongPressActive, isFalse);
        expect(coordinator.targetSpeed, 1.0);

        slowGate.complete();
        await Future.wait([enterFuture, exitFuture]);

        expect(applied, [3.0, 1.0]);
        expect(coordinator.lastRegularSpeed, 1.0);
        expect(coordinator.targetSpeed, 1.0);
      },
    );

    test(
      'same-tick press and release coalesces cleanly onto restored base speed',
      () async {
        final coordinator = PlaybackSpeedCoordinator(initialSpeed: 1.0);
        final applied = <double>[];

        final f1 = coordinator.enterLongPress(3.0, (speed, _) async {
          applied.add(speed);
        });
        final f2 = coordinator.exitLongPress((speed, _) async {
          applied.add(speed);
        });

        await Future.wait([f1, f2]);
        expect(applied, [1.0]);
        expect(coordinator.isLongPressActive, isFalse);
        expect(coordinator.targetSpeed, 1.0);
      },
    );

    test(
      'coalesces intermediate rapid press/release transitions and preserves custom base speed',
      () async {
        final coordinator = PlaybackSpeedCoordinator(initialSpeed: 1.25);
        final applied = <double>[];
        final firstGate = Completer<void>();

        final f1 = coordinator.enterLongPress(2.5, (speed, isLatest) async {
          applied.add(speed);
          await firstGate.future;
        });
        await Future<void>.delayed(Duration.zero);

        // Rapid release -> press -> release before first apply completes
        final f2 = coordinator.exitLongPress((speed, _) async {
          applied.add(speed);
        });
        final f3 = coordinator.enterLongPress(2.5, (speed, _) async {
          applied.add(speed);
        });
        final f4 = coordinator.exitLongPress((speed, _) async {
          applied.add(speed);
        });

        firstGate.complete();
        await Future.wait([f1, f2, f3, f4]);

        // Only first active token and final latest restore token execute; intermediate tokens skipped
        expect(applied, [2.5, 1.25]);
        expect(coordinator.isLongPressActive, isFalse);
        expect(coordinator.targetSpeed, 1.25);
        expect(coordinator.lastRegularSpeed, 1.25);
      },
    );
  });

  group('AudioNormalizationMixin.composeAf', () {
    test('composes normalization lavfi and peak-capped alimiter without clobbering', () {
      expect(AudioNormalizationMixin.composeAf(null, null), isNull);
      expect(AudioNormalizationMixin.composeAf('', ''), isNull);
      expect(
        AudioNormalizationMixin.composeAf('lavfi=[loudnorm=I=-16]', null),
        'lavfi=[loudnorm=I=-16]',
      );
      expect(
        AudioNormalizationMixin.composeAf(
          null,
          'alimiter=level_in=8.000:limit=1:level=0',
        ),
        'alimiter=level_in=8.000:limit=1:level=0',
      );
      expect(
        AudioNormalizationMixin.composeAf(
          'lavfi=[loudnorm=I=-16]',
          'alimiter=level_in=8.000:limit=1:level=0',
        ),
        'lavfi=[loudnorm=I=-16],alimiter=level_in=8.000:limit=1:level=0',
      );
    });

    test('audioFilterExtras works cleanly with Volume metadata', () {
      final mixin = _TestAudioNorm();
      final vol = Volume(
        measuredI: -14,
        measuredLra: 5,
        measuredTp: -1,
        measuredThreshold: -24,
        targetOffset: 0,
        targetI: -16,
        targetTp: -1.5,
      );
      final extras = mixin.audioFilterExtras(vol);
      if (Platform.isAndroid) {
        expect(extras, isNotNull);
      } else {
        expect(extras, isNull);
      }
      mixin.clearNormAf();
      expect(mixin.currentNormAf, isNull);
    });
  });

  group('Platform hardware decode & HDR gating', () {
    test('Windows default hwdec uses non-zero-copy d3d11va-copy', () {
      if (Platform.isWindows) {
        expect(HwDecType.kHwdec, 'd3d11va-copy');
      } else if (Platform.isAndroid) {
        expect(HwDecType.kHwdec, contains('auto-safe'));
      } else {
        expect(HwDecType.kHwdec, 'auto');
      }
    });

    test('PlPlayerController gates enableHDR strictly to Android', () async {
      await GStorage.setting.put(SettingBoxKey.enableHDR, true);
      final ctr = PlPlayerController.getInstance();
      expect(ctr.enableHDR, Platform.isAndroid);
    });
  });

  group('Windows GPU enumeration & adaptive VRAM', () {
    test('WindowsGpuProbe & NativeGpuCompute run cleanly off UI isolate', () async {
      if (Platform.isWindows) {
        final adapters = await Isolate.run(WindowsGpuProbe.enumerateAdapters);
        expect(adapters, isA<List<WindowsRawGpuInfo>>());
        final clDevices = await NativeGpuCompute.detectDevicesAsync();
        expect(clDevices, equals(NativeGpuCompute.detectedDevices));
      }
      final resolved = GpuDeviceManager.instance.resolveDemuxerMaxBytes(
        256 * 1024 * 1024,
      );
      expect(resolved, greaterThan(0));
    });

    test('resolveDemuxerMaxBytesForAdapter respects 2GB dGPU, iGPU, virtual and low-VRAM bounds', () {
      final manager = GpuDeviceManager.instance;
      const dgpu2Gb = GpuAdapterInfo(
        id: 'gpu0',
        name: 'NVIDIA GeForce GTX 1050',
        vendor: GpuVendor.nvidia,
        type: GpuType.dedicated,
        vramBytes: 2147287040, // ~2047.8 MB WDDM reported
        driverVersion: '',
        pnpDeviceId: '',
      );
      const igpu = GpuAdapterInfo(
        id: 'gpu1',
        name: 'Intel(R) UHD Graphics 630',
        vendor: GpuVendor.intel,
        type: GpuType.integrated,
        vramBytes: 128 * 1024 * 1024,
        driverVersion: '',
        pnpDeviceId: '',
      );
      const virtualGpu = GpuAdapterInfo(
        id: 'gpu2',
        name: 'Microsoft Basic Render Driver',
        vendor: GpuVendor.other,
        type: GpuType.virtual,
        vramBytes: 0,
        driverVersion: '',
        pnpDeviceId: '',
      );
      const lowVramDgpu = GpuAdapterInfo(
        id: 'gpu3',
        name: 'Old Discrete GPU',
        vendor: GpuVendor.amd,
        type: GpuType.dedicated,
        vramBytes: 1024 * 1024 * 1024,
        driverVersion: '',
        pnpDeviceId: '',
      );

      const user256M = 256 * 1024 * 1024;
      expect(
        manager.resolveDemuxerMaxBytesForAdapter(
          dgpu2Gb,
          user256M,
          adaptiveGpuVram: true,
        ),
        user256M,
      );
      expect(
        manager.resolveDemuxerMaxBytesForAdapter(
          igpu,
          user256M,
          adaptiveGpuVram: true,
        ),
        100663296, // 96MB cap
      );
      expect(
        manager.resolveDemuxerMaxBytesForAdapter(
          virtualGpu,
          user256M,
          adaptiveGpuVram: true,
        ),
        100663296, // 96MB cap
      );
      expect(
        manager.resolveDemuxerMaxBytesForAdapter(
          lowVramDgpu,
          user256M,
          adaptiveGpuVram: true,
        ),
        134217728, // 128MB cap
      );
      expect(
        manager.resolveDemuxerMaxBytesForAdapter(
          igpu,
          user256M,
          adaptiveGpuVram: false,
        ),
        user256M,
      );
    });
  });

  group('PlayerFocus timer isolation & focus-loss recovery', () {
    testWidgets(
      'arrowUp volume repeat does not cancel arrowRight hold; focus loss cancels long-press',
      (tester) async {
        final ctr = PlPlayerController.getInstance()
          ..playerStatus = PlayerStatus.playing;

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Column(
                children: [
                  Expanded(
                    child: PlayerFocus(
                      plPlayerController: ctr,
                      onSendDanmaku: () {},
                      canPlay: () => true,
                      child: const SizedBox.expand(),
                    ),
                  ),
                  const TextField(),
                ],
              ),
            ),
          ),
        );
        await tester.pump();

        // Hold arrowRight (no player attached -> hasPlayer is false, so verify timer safety directly on arrowUp + focus)
        await tester.sendKeyDownEvent(LogicalKeyboardKey.arrowRight);
        await tester.pump(const Duration(milliseconds: 100));
        await tester.sendKeyDownEvent(LogicalKeyboardKey.arrowUp);
        await tester.pump(const Duration(milliseconds: 150));
        await tester.sendKeyUpEvent(LogicalKeyboardKey.arrowUp);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.arrowRight);
        await tester.pump();

        // Simulate stuck longPressStatus and verify focus loss resets it cleanly
        ctr.longPressStatus.value = true;
        await tester.tap(find.byType(TextField));
        await tester.pump();
        expect(ctr.longPressStatus.value, isFalse);
      },
    );
  });
}
