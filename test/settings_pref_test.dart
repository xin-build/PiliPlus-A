import 'dart:io';

import 'package:PiliPlus/http/video.dart';
import 'package:PiliPlus/models/common/setting_type.dart';
import 'package:PiliPlus/pages/setting/models/model.dart';
import 'package:PiliPlus/pages/setting/models/play_settings.dart';
import 'package:PiliPlus/pages/setting/models/video_settings.dart';
import 'package:PiliPlus/pages/setting/pages/gpu_setting.dart';
import 'package:PiliPlus/plugin/pl_player/models/hwdec_type.dart';
import 'package:PiliPlus/plugin/pl_player/models/video_output.dart';
import 'package:PiliPlus/utils/filtering_text.dart';
import 'package:PiliPlus/utils/platform_utils.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tempDir;

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('piliplus-pref-test-');
    Hive.init(tempDir.path);
    GStorage.setting = await Hive.openBox('setting');
    GStorage.video = await Hive.openBox('video');
  });

  setUp(() async {
    await GStorage.setting.clear();
    await GStorage.video.clear();
  });

  tearDownAll(() async {
    await Hive.close();
    await tempDir.delete(recursive: true);
  });

  group('Settings deduplication, search indexing, and platform guards', () {
    test('no duplicate SwitchModel/SplitModel keys across SettingType pages', () {
      final seenKeys = <String, String>{};
      const settingTypes = [
        SettingType.privacySetting,
        SettingType.recommendSetting,
        SettingType.videoSetting,
        SettingType.playSetting,
        SettingType.dmSetting,
        SettingType.replySetting,
        SettingType.dynSetting,
        SettingType.styleSetting,
        SettingType.extraSetting,
      ];

      for (final type in settingTypes) {
        for (final item in type.settings) {
          final String? setKey = switch (item) {
            SwitchModel(:final setKey) => setKey,
            SplitModel(:final switchModel) => switchModel.setKey,
            _ => null,
          };
          if (setKey != null) {
            expect(
              seenKeys.containsKey(setKey),
              isFalse,
              reason:
                  'Duplicate SwitchModel key "$setKey" in ${type.name} (already in ${seenKeys[setKey]})',
            );
            seenKeys[setKey] = type.name;
          }
        }
      }
    });

    test('superResolutionType and playerBottomBarSort appear only once across settings', () {
      final all = [
        ...SettingType.videoSetting.settings,
        ...SettingType.playSetting.settings,
        ...SettingType.dmSetting.settings,
        ...SettingType.styleSetting.settings,
        ...SettingType.extraSetting.settings,
      ];
      expect(
        all.where((e) => e.effectiveTitle == '超分辨率').length,
        1,
      );
      expect(
        all.where((e) => e.effectiveTitle == '播放器底栏控件编辑').length,
        1,
      );
    });

    test('platform guards hide Android-only items on desktop & index GPU search', () {
      if (PlatformUtils.isDesktop) {
        expect(
          playSettings.any((e) => e.effectiveTitle == '启用 HDR 视频'),
          isFalse,
        );
        expect(
          videoSettings.any((e) => e.effectiveTitle == '音频输出设备'),
          isFalse,
        );
        expect(
          videoSettings.any((e) => e.effectiveTitle == '渲染 GPU 与硬件性能配置'),
          isTrue,
        );
        expect(
          gpuSettingSearchEntries.any(
            (e) => e.effectiveTitle == 'GPU 渲染调度策略',
          ),
          isTrue,
        );
        if (Platform.isWindows) {
          expect(
            gpuSettingSearchEntries.any(
              (e) =>
                  e.effectiveSubtitle?.contains('d3d11FlipModel') == true,
            ),
            isTrue,
          );
          expect(
            gpuSettingSearchEntries.any(
              (e) =>
                  e.effectiveSubtitle?.contains('adaptiveGpuVram') == true,
            ),
            isTrue,
          );
        }
      }
    });

    test('supportedHwDecTypesForPlatform & supportedVoTypesForPlatform filter per OS', () {
      final winHw = supportedHwDecTypesForPlatform(
        isAndroid: false,
        isIOS: false,
        isWindows: true,
        isLinux: false,
        isMacOS: false,
      );
      expect(winHw, contains(HwDecType.d3d11va));
      expect(winHw, contains(HwDecType.d3d11vaCopy));
      expect(winHw, isNot(contains(HwDecType.mediacodec)));
      expect(winHw, isNot(contains(HwDecType.videotoolbox)));
      expect(winHw, isNot(contains(HwDecType.vaapi)));

      final winVo = supportedVoTypesForPlatform(
        isAndroid: false,
        isIOS: false,
        isWindows: true,
        isLinux: false,
        isMacOS: false,
      );
      expect(winVo, contains(VoType.direct3d));
      expect(winVo, isNot(contains(VoType.mediacodecEmbed)));
      expect(winVo, isNot(contains(VoType.wlshm)));

      final androidVo = supportedVoTypesForPlatform(
        isAndroid: true,
        isIOS: false,
        isWindows: false,
        isLinux: false,
        isMacOS: false,
      );
      expect(androidVo, contains(VoType.mediacodecEmbed));
      expect(androidVo, isNot(contains(VoType.direct3d)));
    });
  });

  group('Pref clamping, defaults, fallback, and FilteringText', () {
    test('Pref.autosync defaults to 0 on desktop and validates values', () async {
      expect(Pref.autosync, PlatformUtils.isDesktop ? '0' : '30');
      await GStorage.setting.put(SettingBoxKey.autosync, '15');
      expect(Pref.autosync, '15');
      await GStorage.setting.put(SettingBoxKey.autosync, 'invalid');
      expect(Pref.autosync, PlatformUtils.isDesktop ? '0' : '30');
    });

    test('Pref.uiScale clamps corrupt or out-of-range values to [0.5, 2.0]', () async {
      expect(Pref.uiScale, 1.0);
      await GStorage.setting.put(SettingBoxKey.uiScale, 0.1);
      expect(Pref.uiScale, 0.5);
      await GStorage.setting.put(SettingBoxKey.uiScale, 4.5);
      expect(Pref.uiScale, 2.0);
      await GStorage.setting.put(SettingBoxKey.uiScale, double.nan);
      expect(Pref.uiScale, 1.0);
    });

    test('Pref buffer getters clamp bounds and handle live buffer resolution', () async {
      await GStorage.setting.put(SettingBoxKey.bufferSize, -5.0);
      expect(Pref.bufferSize, PlatformUtils.isMobile ? 128.0 : 256.0);
      await GStorage.setting.put(SettingBoxKey.bufferSize, 10.0);
      expect(Pref.bufferSize, 32.0);
      await GStorage.setting.put(SettingBoxKey.bufferSize, 5000.0);
      expect(Pref.bufferSize, 2048.0);

      await GStorage.setting.put(SettingBoxKey.bufferSec, 2.0);
      expect(Pref.bufferSec, 8.0);
      await GStorage.setting.put(SettingBoxKey.bufferSec, 999.0);
      expect(Pref.bufferSec, 300.0);

      // liveBufferSize = 0 follows 2x bufferSize clamped to 2048 MB
      await GStorage.setting.put(SettingBoxKey.liveBufferSize, 0.0);
      final liveMax = Pref.initLiveBuffer();
      expect(liveMax['demuxer-max-bytes'], '${2048 * 0x100000}');
      expect(liveMax.containsKey('cache-secs'), isFalse);

      // Resolver caps demuxer-max-bytes (e.g. desktop adaptive iGPU cap)
      final capped = Pref.initLiveBuffer((bytes) => bytes < 96 * 0x100000 ? bytes : 96 * 0x100000);
      expect(capped['demuxer-max-bytes'], '${96 * 0x100000}');

      await GStorage.setting.put(SettingBoxKey.liveBufferSec, 15.0);
      final withSec = Pref.initLiveBuffer();
      expect(withSec['cache-secs'], '15.000');
      expect(withSec['demuxer-hysteresis-secs'], '10.000');
    });

    test('forwardFastDuration & backwardFastDuration fall back to legacy fastForBackwardDuration', () async {
      await GStorage.setting.put(SettingBoxKey.fastForBackwardDuration, 25);
      expect(Pref.fastForBackwardDuration, 25);
      expect(Pref.forwardFastDuration, 25);
      expect(Pref.backwardFastDuration, 25);

      await GStorage.setting.put(SettingBoxKey.forwardFastDuration, 30);
      await GStorage.setting.put(SettingBoxKey.backwardFastDuration, 5);
      expect(Pref.forwardFastDuration, 30);
      expect(Pref.backwardFastDuration, 5);
    });

    test('FilteringText.decimal rejects multiple decimal points', () {
      const oldVal = TextEditingValue(text: '12.5');
      var res = oldVal;
      for (final f in FilteringText.decimal) {
        res = f.formatEditUpdate(res, const TextEditingValue(text: '12.5.3'));
      }
      expect(res.text, '12.5');

      var validRes = TextEditingValue.empty;
      for (final f in FilteringText.decimal) {
        validRes = f.formatEditUpdate(
          validRes,
          const TextEditingValue(text: '128.5'),
        );
      }
      expect(validRes.text, '128.5');
    });

    test('VideoHttp.shouldRequestGrpcTrial requires allowTrial, trialVipQuality, aid, login, non-fallback', () {
      expect(
        VideoHttp.shouldRequestGrpcTrial(
          allowTrial: false,
          trialVipQuality: true,
          aid: 123,
          isLogin: true,
          fallback: false,
        ),
        isFalse,
      );
      expect(
        VideoHttp.shouldRequestGrpcTrial(
          allowTrial: true,
          trialVipQuality: true,
          aid: 123,
          isLogin: false,
          fallback: false,
        ),
        isFalse,
      );
      expect(
        VideoHttp.shouldRequestGrpcTrial(
          allowTrial: true,
          trialVipQuality: false,
          aid: 123,
          isLogin: true,
          fallback: false,
        ),
        isFalse,
      );
      expect(
        VideoHttp.shouldRequestGrpcTrial(
          allowTrial: true,
          trialVipQuality: true,
          aid: 123,
          isLogin: true,
          fallback: true,
        ),
        isFalse,
      );
      expect(
        VideoHttp.shouldRequestGrpcTrial(
          allowTrial: true,
          trialVipQuality: true,
          aid: 123,
          isLogin: true,
          fallback: false,
        ),
        isTrue,
      );
    });
  });
}
