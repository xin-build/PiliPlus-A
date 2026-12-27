import 'dart:io';
import 'dart:typed_data';

import 'package:PiliPlus/grpc/grpc_req.dart';
import 'package:PiliPlus/http/api.dart';
import 'package:PiliPlus/http/hk_api.dart';
import 'package:PiliPlus/http/init.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/http/sponsor_block.dart';
import 'package:PiliPlus/http/sponsor_block_api.dart';
import 'package:PiliPlus/http/video.dart';
import 'package:PiliPlus/models/common/mine_tab_type.dart';
import 'package:PiliPlus/models/common/rcmd_source.dart';
import 'package:PiliPlus/models/common/search/search_type.dart';
import 'package:PiliPlus/models/common/setting_type.dart';
import 'package:PiliPlus/pages/search_result/controller.dart';
import 'package:PiliPlus/pages/setting/models/model.dart';
import 'package:PiliPlus/pages/setting/models/play_settings.dart';
import 'package:PiliPlus/pages/setting/models/video_settings.dart';
import 'package:PiliPlus/pages/setting/pages/bar_set.dart';
import 'package:PiliPlus/pages/setting/pages/gpu_setting.dart';
import 'package:PiliPlus/pages/setting/widgets/ordered_multi_select_dialog.dart';
import 'package:PiliPlus/plugin/pl_player/models/hwdec_type.dart';
import 'package:PiliPlus/plugin/pl_player/models/video_output.dart';
import 'package:PiliPlus/utils/filtering_text.dart';
import 'package:PiliPlus/utils/platform_utils.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:archive/archive.dart';
import 'package:dio/dio.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hive_ce/hive.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    // Widget taps run in fake time; keep Hive writes in memory as well.
    GStorage.setting = await Hive.openBox('setting', bytes: Uint8List(0));
    GStorage.video = await Hive.openBox('video', bytes: Uint8List(0));
  });

  setUp(() async {
    await GStorage.setting.clear();
    await GStorage.video.clear();
  });

  tearDownAll(Hive.close);

  group('PC recommendation feed', () {
    test('desktop source remains available with distinct refresh operations', () {
      expect(RcmdSource.values, contains(RcmdSource.desktop));
      expect(VideoHttp.desktopRcmdFreshType(freshIdx: 0), 0);
      expect(
        VideoHttp.desktopRcmdFreshType(freshIdx: 0, isRefresh: true),
        3,
      );
      expect(VideoHttp.desktopRcmdFreshType(freshIdx: 1), 4);
    });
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
        SettingType.experimentalSetting,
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
        ...SettingType.experimentalSetting.settings,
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
      expect(
        SettingType.experimentalSetting.settings.any(
          (e) => e.effectiveTitle == '小窗运行模式',
        ),
        isTrue,
      );
      expect(
        SettingType.experimentalSetting.settings.any(
          (e) => e.effectiveTitle == '应用内画中画位置与大小',
        ),
        isTrue,
      );
      expect(
        SettingType.playSetting.settings.any((e) => e is SectionModel),
        isTrue,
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
              (e) => e.effectiveTitle == 'Direct3D 11 Flip 翻转呈现模型',
            ),
            isTrue,
          );
          expect(
            gpuSettingSearchEntries.any(
              (e) => e.effectiveTitle == '显存预算自适应 (Adaptive VRAM)',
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

    test('Pref guards dynamicPeriod, danmakuLineHeight, angleDegrees, foldDepth, touchSlopH, windowSize, mineTabs, and blockColor', () async {
      await GStorage.setting.put(SettingBoxKey.dynamicPeriod, 0);
      expect(Pref.dynamicPeriod, 1);
      await GStorage.setting.put(SettingBoxKey.dynamicPeriod, 9999);
      expect(Pref.dynamicPeriod, 1440);

      await GStorage.setting.put(SettingBoxKey.danmakuLineHeight, 0.2);
      expect(Pref.danmakuLineHeight, 1.0);
      await GStorage.setting.put(SettingBoxKey.danmakuLineHeight, 9.0);
      expect(Pref.danmakuLineHeight, 5.0);

      await GStorage.setting.put(SettingBoxKey.angleDegrees, 0);
      expect(Pref.angleDegrees, 1);
      await GStorage.setting.put(SettingBoxKey.foldDepth, -5);
      expect(Pref.foldDepth, 0);

      await GStorage.setting.put(SettingBoxKey.touchSlopH, 0.0);
      expect(Pref.touchSlopH, greaterThan(0.0));

      await GStorage.setting.put(SettingBoxKey.windowSize, [100.0]);
      expect(Pref.windowSize, const Size(1180.0, 720.0));
      await GStorage.setting.put(SettingBoxKey.windowSize, [-10.0, 800.0]);
      expect(Pref.windowSize, const Size(1180.0, 720.0));
      await GStorage.setting.put(SettingBoxKey.windowSize, [1280.0, 800.0]);
      expect(Pref.windowSize, const Size(1280.0, 800.0));

      await GStorage.setting.put(SettingBoxKey.windowPosition, ['bad']);
      expect(Pref.windowPosition, isNull);
      await GStorage.setting.put(SettingBoxKey.windowPosition, [10.0, 20.0]);
      expect(Pref.windowPosition, [10.0, 20.0]);

      await GStorage.setting.put(SettingBoxKey.mineTabs, [-1, 0, 999, 'bad']);
      expect(Pref.mineTabs, {MineTabType.values[0]});

      await GStorage.setting.put(
        SettingBoxKey.blockColor,
        List<dynamic>.filled(100, 12345),
      );
      expect(Pref.blockColor, isNotEmpty);
    });

    test('GStorage.importAllJsonSettings skips invalid or non-Map sections safely', () async {
      await GStorage.setting.put(SettingBoxKey.dynamicPeriod, 15);
      await GStorage.importAllJsonSettings({'setting': null, 'video': 'bad'});
      expect(GStorage.setting.get(SettingBoxKey.dynamicPeriod), 15);

      await GStorage.importAllJsonSettings({
        'setting': {SettingBoxKey.dynamicPeriod: 20},
      });
      expect(GStorage.setting.get(SettingBoxKey.dynamicPeriod), 20);
    });
  });

  group('Upstream sync & regression checks', () {
    test('GrpcReq.compressProtobuf gzips payloads over 64 bytes with valid gRPC header', () {
      final small = Uint8List.fromList(List.filled(16, 42));
      final smallFramed = GrpcReq.compressProtobuf(small);
      expect(smallFramed[0], 0);
      expect(
        ByteData.sublistView(smallFramed, 1, 5).getInt32(0, Endian.big),
        16,
      );
      expect(smallFramed.sublist(5), small);

      final large = Uint8List.fromList(List.generate(256, (i) => i % 29));
      final largeFramed = GrpcReq.compressProtobuf(large);
      expect(largeFramed[0], 1);
      final payloadLen =
          ByteData.sublistView(largeFramed, 1, 5).getInt32(0, Endian.big);
      expect(largeFramed.length, 5 + payloadLen);
      expect(
        const GZipDecoder().decodeBytes(largeFramed.sublist(5)),
        large,
      );
    });

    test('SearchResultController.count supports all SearchType enum values without RangeError', () {
      final ctr = SearchResultController();
      for (final type in SearchType.values) {
        expect(ctr.count[type], -1);
      }
      ctr.count[SearchType.video] = 42;
      expect(ctr.count[SearchType.video], 42);
    });

    test('HkApiRetryInterceptor triggers HK retry on OGV AreaLimitPanel envelopes', () async {
      await GStorage.setting.put(SettingBoxKey.apiHKUrl, 'https://hk.example.com');
      final dio = Dio(BaseOptions(baseUrl: 'https://api.bilibili.com'));
      final requestedUrls = <String>[];
      dio.httpClientAdapter = _FakeHttpClientAdapter((options) {
        requestedUrls.add('${options.baseUrl}${options.path}');
        if (options.baseUrl == 'https://hk.example.com') {
          return ResponseBody.fromString(
            '{"code":0,"data":{"video_info":{"quality":80}}}',
            200,
            headers: {Headers.contentTypeHeader: [Headers.jsonContentType]},
          );
        }
        return ResponseBody.fromString(
          '{"code":0,"data":{"plugins":[{"name":"AreaLimitPanel","config":{"is_block":true}}]}}',
          200,
          headers: {Headers.contentTypeHeader: [Headers.jsonContentType]},
        );
      });
      dio.interceptors.add(HkApiRetryInterceptor(dio));

      final res = await dio.get(Api.ogvUrl, options: HkApi.withFallback());
      expect(requestedUrls, [
        'https://api.bilibili.com${Api.ogvUrl}',
        'https://hk.example.com${Api.ogvUrl}',
      ]);
      expect(res.data['data']['video_info']['quality'], 80);
    });

    test('getVideoFilterSelectModel resolves dynamic getSuffix from Pref changes', () async {
      await GStorage.setting.put(SettingBoxKey.useRelativeSlide, false);
      final model = playSettings.firstWhere(
        (e) => e.effectiveTitle == '滑动快进/快退时长',
      );
      final normal = model as NormalModel;
      expect(normal.subtitle, contains('滑'));

      await GStorage.setting.put(SettingBoxKey.useRelativeSlide, true);
      final customModel = getVideoFilterSelectModel(
        title: '滑动快进/快退时长',
        getSuffix: () => Pref.useRelativeSlide ? '%' : 's',
        key: SettingBoxKey.sliderDuration,
        values: [25, 50, 90, 100],
        defaultValue: 90,
        isFilter: false,
      ) as NormalModel;
      expect(customModel.getSubtitle?.call(), contains('%'));
    });

    testWidgets('OrderedMultiSelectDialog deduplicates invalid keys and returns sorted order after toggle', (tester) async {
      List<String>? result;
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: Get.key,
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () async {
                  result = await showDialog<List<String>>(
                    context: context,
                    builder: (_) => const OrderedMultiSelectDialog<String>(
                      title: Text('顺序多选'),
                      initValues: ['b', 'invalid', 'b', 'a'],
                      values: {'a': 'A项', 'b': 'B项', 'c': 'C项'},
                    ),
                  );
                },
                child: const Text('打开'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('打开'));
      await tester.pumpAndSettle();

      // Uncheck 'b' (rank 1 -> 'a' becomes 1), then re-check 'b' (rank 2), check 'c' (rank 3)
      await tester.tap(find.text('B项'));
      await tester.pump();
      await tester.tap(find.text('B项'));
      await tester.pump();
      await tester.tap(find.text('C项'));
      await tester.pump();

      await tester.tap(find.text('确定'));
      await tester.pumpAndSettle();

      expect(result, ['a', 'b', 'c']);
    });

    testWidgets('BarSetPage prevents saving empty bar selection and preserves checked order', (tester) async {
      Get.routing.args = {
        'key': SettingBoxKey.navBarSort,
        'title': '底部导航栏',
        'defaultBars': const [SearchType.all, SearchType.video],
      };

      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: Get.key,
          builder: FlutterSmartDialog.init(),
          home: const BarSetPage(),
        ),
      );
      // ReorderableListView/SmartDialog can keep a ticker alive in tests;
      // advance the finite route transition instead of waiting indefinitely.
      await tester.pump(const Duration(milliseconds: 300));

      // Uncheck both items -> saving must reject empty selection
      await tester.tap(find.text(SearchType.all.label));
      await tester.pump();
      await tester.tap(find.text(SearchType.video.label));
      await tester.pump();
      await tester.tap(find.text('保存'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 4));
      expect(GStorage.setting.get(SettingBoxKey.navBarSort), isNull);

      // Re-check one item and save -> persisted cleanly
      await tester.tap(find.text(SearchType.all.label));
      await tester.pump();
      await tester.tap(find.text('保存'));
      await tester.pump();
      expect(
        GStorage.setting.get(SettingBoxKey.navBarSort),
        [SearchType.all.index],
      );
      await tester.pump(const Duration(seconds: 4));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpWidget(const SizedBox.shrink());
      Get.routing.args = null;
    });
  });

  group('PC sidebar default and SponsorBlock bsb-mesh failover', () {
    test('Pref.useSideBar defaults to PlatformUtils.isDesktop', () {
      expect(Pref.useSideBar, PlatformUtils.isDesktop);
    });

    test('Pref.blockServer defaults to bsb-mesh01 and migrates dead bsbsb.top', () async {
      expect(Pref.blockServer, 'https://bsb-mesh01.mumudada.xyz');
      expect(
        SponsorBlockApi.presetServers.map((e) => e.url),
        containsAll([
          'https://bsb-mesh01.mumudada.xyz',
          'https://bsb-mesh02.mumudada.xyz',
          'https://bsb-mesh03.mumudada.xyz',
          'https://bsb.prts.cc',
        ]),
      );
      await GStorage.setting.put(
        SettingBoxKey.blockServer,
        'https://www.bsbsb.top/',
      );
      expect(Pref.blockServer, 'https://bsb-mesh01.mumudada.xyz');

      await GStorage.setting.put(
        SettingBoxKey.blockServer,
        'https://bsb-mesh02.mumudada.xyz///',
      );
      expect(Pref.blockServer, 'https://bsb-mesh02.mumudada.xyz');
    });

    test('parseDiscoveredMeshNodes filters non-https, non-Bilibili, and deprecated hosts', () {
      final urls = SponsorBlock.parseDiscoveredMeshNodes({
        'nodes': [
          {
            'url': 'https://bsb-mesh01.mumudada.xyz/',
            'sites': ['Bilibili', 'YouTube'],
          },
          {
            'url': 'https://bsb-mesh04.example.org',
            'sites': ['Bilibili'],
          },
          {
            'url': 'https://yt-only.example.org',
            'sites': ['YouTube'],
          },
          {
            'url': 'http://insecure.example.org',
            'sites': ['Bilibili'],
          },
          {
            'url': 'https://www.bsbsb.top',
            'sites': ['Bilibili'],
          },
          {
            'url': 'https://bsb-mesh01.mumudada.xyz',
            'sites': ['Bilibili'],
          },
        ],
      });
      expect(urls, [
        'https://bsb-mesh01.mumudada.xyz',
        'https://bsb-mesh04.example.org',
      ]);
    });

    test('getSkipSegments fails over on 5xx and stops on 404 without failover', () async {
      Request();
      final origAdapter = Request.dio.httpClientAdapter;
      addTearDown(() {
        Request.dio.httpClientAdapter = origAdapter;
        SponsorBlock.resetHealthyServer();
      });

      final called = <String>[];
      SponsorBlock.resetHealthyServer();
      Request.dio.httpClientAdapter = _FakeHttpClientAdapter((options) {
        called.add(options.uri.origin);
        if (options.uri.origin == 'https://bsb-mesh01.mumudada.xyz') {
          return ResponseBody.fromString('error', 503);
        }
        return ResponseBody.fromString(
          '[{"cid":"62131","category":"sponsor","actionType":"skip","segment":[1.0,2.0],"UUID":"u1","videoDuration":100.0,"locked":0,"votes":1}]',
          200,
          headers: {
            Headers.contentTypeHeader: ['application/json'],
          },
        );
      });

      final res = await SponsorBlock.getSkipSegments(bvid: 'BV1xx', cid: 62131);
      expect(res, isA<Success>());
      expect(called, [
        'https://bsb-mesh01.mumudada.xyz',
        'https://bsb-mesh02.mumudada.xyz',
      ]);

      // 404 means no segments found; must NOT trigger failover to another host.
      called.clear();
      SponsorBlock.resetHealthyServer();
      Request.dio.httpClientAdapter = _FakeHttpClientAdapter((options) {
        called.add(options.uri.origin);
        return ResponseBody.fromString('Not Found', 404);
      });
      final miss = await SponsorBlock.getSkipSegments(bvid: 'BV1yy', cid: 1);
      expect(miss, isA<Error>());
      expect(called, ['https://bsb-mesh01.mumudada.xyz']);
    });

    test('enableTapDm setting is exposed on desktop as well as mobile', () {
      final keys = SettingType.dmSetting.settings
          .whereType<SwitchModel>()
          .map((e) => e.setKey)
          .toSet();
      expect(keys, contains(SettingBoxKey.enableTapDm));
      expect(Pref.enableTapDm, isTrue);
      if (PlatformUtils.isDesktop) {
        expect(keys, isNot(contains(SettingBoxKey.enableTwoFingerDoubleTapDm)));
      }
    });
  });
}

class _FakeHttpClientAdapter implements HttpClientAdapter {
  _FakeHttpClientAdapter(this.handler);

  final ResponseBody Function(RequestOptions options) handler;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    return handler(options);
  }

  @override
  void close({bool force = false}) {}
}
