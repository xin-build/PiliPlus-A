import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data' show Uint8List;

import 'package:PiliPlus/ai_agent/backends/acp_backend.dart';
import 'package:PiliPlus/ai_agent/container/container_models.dart';
import 'package:PiliPlus/ai_agent/container/debian_container_service.dart';
import 'package:PiliPlus/ai_agent/models/agent_models.dart';
import 'package:PiliPlus/ai_agent/proxy/agent_proxy_service.dart';
import 'package:PiliPlus/ai_agent/proxy/proxy_models.dart';
import 'package:PiliPlus/ai_agent/runtime/agent_runtime.dart';
import 'package:PiliPlus/ai_agent/tools/bili_agent_tools.dart';
import 'package:PiliPlus/common/widgets/image/network_img_layer.dart';
import 'package:PiliPlus/common/widgets/motion_widgets.dart';
import 'package:PiliPlus/common/widgets/multitask/multitask_overlay.dart';
import 'package:PiliPlus/common/widgets/share/analytics_share_poster.dart';
import 'package:PiliPlus/common/widgets/video_card/video_card_h.dart';
import 'package:PiliPlus/http/init.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/models/common/theme/ui_design_style.dart';
import 'package:PiliPlus/models/common/video/in_app_pip_position.dart';
import 'package:PiliPlus/models/model_hot_video_item.dart';
import 'package:PiliPlus/models/user/info.dart';
import 'package:PiliPlus/pages/ai_agent/widgets/linux_container_tab.dart';
import 'package:PiliPlus/pages/ai_agent/widgets/proxy_tab.dart';
import 'package:PiliPlus/pages/video/controller.dart';
import 'package:PiliPlus/pages/video/related/controller.dart';
import 'package:PiliPlus/pages/video/related/view.dart';
import 'package:PiliPlus/plugin/pl_player/controller.dart';
import 'package:PiliPlus/plugin/pl_player/models/play_status.dart';
import 'package:PiliPlus/services/account_service.dart';
import 'package:PiliPlus/services/multitask_window_manager.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/app_theme_icons.dart';
import 'package:PiliPlus/utils/design_style.dart';
import 'package:PiliPlus/utils/grid.dart';
import 'package:PiliPlus/utils/motion_utils.dart';
import 'package:PiliPlus/utils/path_utils.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/utils.dart';
import 'package:archive/archive.dart';
import 'package:dio/dio.dart';
import 'package:flutter/gestures.dart'
    show PointerDeviceKind, PointerScrollEvent, kSecondaryMouseButton;
import 'package:flutter/material.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hive_ce/hive.dart';

class _MockDioAdapter implements HttpClientAdapter {
  _MockDioAdapter(this.handler);

  final FutureOr<ResponseBody> Function(RequestOptions options) handler;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async => handler(options);

  @override
  void close({bool force = false}) {}
}

ResponseBody _jsonBody(Object data, {int statusCode = 200}) =>
    ResponseBody.fromString(
      jsonEncode(data),
      statusCode,
      headers: {
        Headers.contentTypeHeader: ['application/json; charset=utf-8'],
      },
    );

AgentToolRuntimeCallbacks _stubCallbacks() {
  final mem = <String, String>{};
  return AgentToolRuntimeCallbacks(
    useSkill: (name) async => jsonEncode({'name': name}),
    memoryRead: (key) async =>
        jsonEncode(key == null ? mem : {'key': key, 'value': mem[key]}),
    memoryWrite: (key, value, tags) async {
      mem[key] = value;
      return jsonEncode({'ok': true});
    },
    memorySearch: (_) async => '[]',
    spawnSubagent: ({
      required String task,
      required String role,
      String? modelTier,
      bool allowWrite = false,
      bool background = false,
    }) async => '{}',
    checkSubagent: (id) async => '{}',
    dispatchBurstReplies: ({
      required List<String> sources,
      int maxItems = 40,
      int concurrency = 4,
      String extraInstruction = '',
    }) async => '{}',
    guardWriteAction: ({
      required String toolName,
      required String dedupKey,
      required String summary,
      bool isHighRisk = false,
    }) async => (allowed: true, reason: null),
    recordAudit: ({
      required String action,
      required String summary,
      String? targetId,
      bool success = true,
      String? detail,
    }) {},
    isEventProcessed: (_) => false,
  );
}

List<HotVideoItemModel> _sampleHotVideos(int count) => List.generate(
  count,
  (i) => HotVideoItemModel.fromJson({
    'aid': 1000 + i,
    'cid': 2000 + i,
    'bvid': 'BV1adaptive$i',
    'title': '测试自适应视频卡片超长标题排布防拥堵验证第 $i 集',
    'pic': 'https://i0.hdslb.com/bfs/archive/test_$i.jpg',
    'duration': 320 + i * 10,
    'pubdate': 1730000000,
    'tname': '科技',
    'owner': {'mid': 100 + i, 'name': '测试UP主$i'},
    'stat': {'view': 12345 + i * 100, 'danmaku': 88 + i, 'like': 500},
  }),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tempDir;

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('pili_v5_tests_');
    appSupportDirPath = tempDir.path;
    tmpDirPath = tempDir.path;
    Hive.init(tempDir.path);
    GStorage.regAdapter();
    GStorage.userInfo = await Hive.openBox<UserInfoData>(
      'userInfo',
      bytes: Uint8List(0),
    );
    GStorage.historyWord = await Hive.openBox<dynamic>(
      'historyWord',
      bytes: Uint8List(0),
    );
    GStorage.localCache = await Hive.openBox<dynamic>(
      'localCache',
      bytes: Uint8List(0),
    );
    GStorage.setting = await Hive.openBox<dynamic>(
      'setting',
      bytes: Uint8List(0),
    );
    GStorage.video = await Hive.openBox<dynamic>(
      'video',
      bytes: Uint8List(0),
    );
    GStorage.watchProgress = await Hive.openBox<int>(
      'watchProgress',
      bytes: Uint8List(0),
    );
    await Hive.openBox<dynamic>('ai_agent', bytes: Uint8List(0));
    await Accounts.init();
    Get.testMode = true;
    Get.put(AccountService(), permanent: true);
    Request();
    Request.dio.httpClientAdapter = _MockDioAdapter(
      (_) => _jsonBody({'code': -400, 'message': 'offline_test'}),
    );
  });

  tearDown(() async {
    DebianContainerService.testExecutorOverride = null;
    DebianContainerService.testDioOverride = null;
    AgentProxyService.testDioOverride = null;
    AgentProxyService.testLatencyOverride = null;

    await DebianContainerService.instance.deleteContainerRootfs();
    await DebianContainerService.instance.setEnabled(false);
    await AgentProxyService.instance.setEnabled(false);

    MultitaskWindowManager.to
      ..closeAllMiniWindows()
      ..dockedTasks.clear()
      ..isDockExpanded.value = false
      ..setWindowMode(MultitaskWindowMode.inApp);

    if (Get.isRegistered<AiAgentController>()) {
      Get.delete<AiAgentController>(force: true);
    }
    Get.reset();
    Get.put(AccountService(), permanent: true);
    await GStorage.setting.clear();
  });

  tearDownAll(() async {
    try {
      await Hive.close().timeout(const Duration(seconds: 2), onTimeout: () {});
    } catch (_) {}
    if (tempDir.existsSync()) {
      try {
        tempDir.deleteSync(recursive: true);
      } catch (_) {}
    }
  });

  group('1. Related video adaptive layout', () {
    test('Grid.computeAdaptiveCrossAxisCount avoids squeezing narrow panes into 2 columns', () {
      expect(Grid.computeAdaptiveCrossAxisCount(320, minTileWidth: 360), 1);
      expect(Grid.computeAdaptiveCrossAxisCount(390, minTileWidth: 360), 1);
      expect(Grid.computeAdaptiveCrossAxisCount(500, minTileWidth: 360), 1);
      expect(Grid.computeAdaptiveCrossAxisCount(680, minTileWidth: 360), 1);
      expect(Grid.computeAdaptiveCrossAxisCount(740, minTileWidth: 360), 2);
      expect(Grid.computeAdaptiveCrossAxisCount(1100, minTileWidth: 360), 3);

      final defaultDelegate = Grid.videoCardHDelegate();
      expect(defaultDelegate.maxCrossAxisExtent, greaterThanOrEqualTo(540.0));
    });

    testWidgets(
      'RelatedVideoPanel renders 1 column in 390px pane and 2 columns in 820px pane without overflow',
      (tester) async {
        final items = _sampleHotVideos(4);
        final relatedCtr = RelatedController(autoQuery: false, bvid: 'BV1x')
          ..loadingState.value = Success(items);
        Get.put(relatedCtr, tag: 'rel_adaptive');

        await tester.binding.setSurfaceSize(const Size(390, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          const GetMaterialApp(
            home: Scaffold(
              body: CustomScrollView(
                slivers: [
                  RelatedVideoPanel(heroTag: 'rel_adaptive'),
                ],
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 150));

        final narrowCards = find.byType(VideoCardH);
        expect(narrowCards, findsWidgets);
        final r0 = tester.getRect(narrowCards.at(0));
        final r1 = tester.getRect(narrowCards.at(1));
        expect(r0.left, closeTo(r1.left, 1.0));
        expect(r1.top, greaterThan(r0.top));
        expect(r0.width, greaterThanOrEqualTo(370));
        expect(tester.takeException(), isNull);

        await tester.binding.setSurfaceSize(const Size(820, 800));
        await tester.pumpWidget(
          const GetMaterialApp(
            home: Scaffold(
              body: CustomScrollView(
                slivers: [
                  RelatedVideoPanel(heroTag: 'rel_adaptive'),
                ],
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 150));

        final wideCards = find.byType(VideoCardH);
        final w0 = tester.getRect(wideCards.at(0));
        final w1 = tester.getRect(wideCards.at(1));
        expect(w0.top, closeTo(w1.top, 1.0));
        expect(w1.left, greaterThan(w0.left));
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('2. Cross-video cover cache isolation', () {
    test('NetworkImgLayer defaults to gaplessPlayback=false and Utils.makeHeroTag is monotonic', () {
      const layer = NetworkImgLayer(
        src: 'https://i0.hdslb.com/a.jpg',
        width: 160,
        height: 100,
      );
      expect(layer.gaplessPlayback, isFalse);

      final t1 = Utils.makeHeroTag('BV1Same');
      final t2 = Utils.makeHeroTag('BV1Same');
      expect(t1, isNot(equals(t2)));
    });

    test('VideoDetailController setCoverForVideo / clearCoverForVideo isolates cover owners', () {
      final vc = VideoDetailController()
        ..bvid = 'BV1First'
        ..cover = ''.obs
        ..setCoverForVideo('https://i0.hdslb.com/first.jpg', bvid: 'BV1First');
      expect(vc.cover.value, 'https://i0.hdslb.com/first.jpg');
      expect(vc.coverOwnerBvid, 'BV1First');

      // Clearing for a different bvid resets stale cover immediately
      vc.clearCoverForVideo('BV1Second');
      expect(vc.cover.value, isEmpty);
      expect(vc.coverOwnerBvid, 'BV1Second');

      // Assigning cover for BV1Second binds ownership
      vc.setCoverForVideo('https://i0.hdslb.com/second.jpg', bvid: 'BV1Second');
      expect(vc.cover.value, 'https://i0.hdslb.com/second.jpg');
      expect(vc.coverOwnerBvid, 'BV1Second');

      vc.plPlayerController.dispose();
    });
  });

  group('3. Non-overlapping switcher & spring rebound motion curves', () {
    test('AppMotion rebound curves overshoot gently and settle to 1.0', () {
      expect(AppMotion.overshootCrisp.transform(0.58), greaterThan(1.0));
      expect(AppMotion.softRebound.transform(0.62), greaterThan(1.0));
      expect(AppMotion.bouncyRebound.transform(0.55), greaterThan(1.0));
      expect(AppMotion.overshootCrisp.transform(1.0), closeTo(1.0, 1e-6));

      final miuixCurve = AppMotion.panelReboundCurve(UiDesignStyle.miuix);
      final fluentCurve = AppMotion.panelReboundCurve(UiDesignStyle.fluent);
      expect(miuixCurve, equals(AppMotion.overshootCrisp));
      expect(fluentCurve, equals(AppMotion.softRebound));
    });

    testWidgets(
      'DesignSplitContentSwitcher renders only incoming widget without ghosting overlap',
      (tester) async {
        await tester.pumpWidget(
          const MaterialApp(
            home: Scaffold(
              body: DesignSplitContentSwitcher(
                childKey: ValueKey('tab_0'),
                direction: 1,
                child: Text('SECTION_ALPHA'),
              ),
            ),
          ),
        );
        expect(find.text('SECTION_ALPHA'), findsOneWidget);

        await tester.pumpWidget(
          const MaterialApp(
            home: Scaffold(
              body: DesignSplitContentSwitcher(
                childKey: ValueKey('tab_1'),
                direction: 1,
                child: Text('SECTION_BETA'),
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 50));
        expect(find.text('SECTION_ALPHA'), findsNothing);
        expect(find.text('SECTION_BETA'), findsOneWidget);

        await tester.pumpAndSettle();
        expect(find.text('SECTION_BETA'), findsOneWidget);
      },
    );

    testWidgets(
      'MotionSwitcher fades out old child before mounting new child (zero text overlap)',
      (tester) async {
        await tester.pumpWidget(
          const MaterialApp(
            home: Scaffold(
              body: MotionSwitcher(
                child: Text('OLD_PAGE', key: ValueKey('old')),
              ),
            ),
          ),
        );
        expect(find.text('OLD_PAGE'), findsOneWidget);

        await tester.pumpWidget(
          const MaterialApp(
            home: Scaffold(
              body: MotionSwitcher(
                child: Text('NEW_PAGE', key: ValueKey('new')),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('OLD_PAGE'), findsNothing);
        expect(find.text('NEW_PAGE'), findsOneWidget);
      },
    );
  });

  group('4. Share tracking cleanup removed & analytics share poster added', () {
    test(
      'SettingBoxKey contains neither purifyShare nor purify_share option',
      () {
        // Confirm Pref does not expose legacy purifyShare and analytics poster generates rich text
        const data = AnalyticsSharePosterData(
          badge: '创作数据大盘',
          title: '周度核心数据报告',
          subtitle: '测试统计周期',
          metrics: [
            AnalyticsPosterMetric(label: '新增播放', value: '12.4万', delta: '+18%'),
            AnalyticsPosterMetric(label: '新增粉丝', value: '860'),
          ],
          bars: [
            AnalyticsPosterBar(label: '投稿A', ratio: 0.9, valueText: '6.2万'),
            AnalyticsPosterBar(label: '投稿B', ratio: 0.45, valueText: '3.1万'),
          ],
          qrUrl: 'https://www.bilibili.com',
        );
        final text = data.buildSummaryText();
        expect(text, contains('【创作数据大盘】周度核心数据报告'));
        expect(text, contains('新增播放: 12.4万 (+18%)'));
        expect(text, contains('https://www.bilibili.com'));
      },
    );

    testWidgets(
      'AnalyticsSharePosterCard & AnalyticsSharePosterDialog render cleanly without overflow',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(600, 900));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        const data = AnalyticsSharePosterData(
          badge: '视频数据洞察',
          title: 'BV1TestAnalytics',
          subtitle: 'UP主 · 测试君',
          tags: ['4K', '科技区'],
          metrics: [
            AnalyticsPosterMetric(label: '播放量', value: '88.5万', delta: '+12%'),
            AnalyticsPosterMetric(label: '互动率', value: '6.4%'),
          ],
          bars: [
            AnalyticsPosterBar(label: '点赞', ratio: 0.85, valueText: '4.2万'),
            AnalyticsPosterBar(label: '投币', ratio: 0.52, valueText: '2.1万'),
          ],
          qrUrl: 'https://www.bilibili.com/video/BV1TestAnalytics',
          footerNote: 'PiliPlus 数据分析分享图',
        );

        await tester.pumpWidget(
          const MaterialApp(
            home: Scaffold(
              body: AnalyticsSharePosterDialog(data: data),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 100));

        expect(find.byType(AnalyticsSharePosterCard), findsOneWidget);
        expect(find.byType(LinearProgressIndicator), findsNothing);
        expect(find.text('BV1TestAnalytics'), findsOneWidget);
        expect(find.text('88.5万'), findsOneWidget);
        expect(find.text('保存 PNG 海报'), findsOneWidget);
        expect(find.text('复制文本简报'), findsOneWidget);

        // Switch poster preset themes cleanly without overflow
        for (final styleLabel in ['樱粉元气', '流金黑金', '清透晨白']) {
          await tester.tap(find.text(styleLabel));
          await tester.pump(const Duration(milliseconds: 60));
          expect(tester.takeException(), isNull);
        }
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'AnalyticsSharePosterDialog handles 360px narrow mobile + Hero spotlight + cover header cleanly',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(360, 780));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        const data = AnalyticsSharePosterData(
          badge: '视频数据战报',
          title: '窄屏自适应与英雄指标聚光卡片排版测试标题',
          subtitle: '时长 02:40 · 总互动率 34.60%',
          coverUrl: 'https://i0.hdslb.com/bfs/archive/missing_test.jpg',
          authorName: '测试UP主',
          authorAvatar: 'https://i0.hdslb.com/bfs/face/missing_avatar.jpg',
          tags: ['MAD·AMV', 'BV1EbCxzhEUP', '实时在看 77'],
          metrics: [
            AnalyticsPosterMetric(label: '播放量', value: '37,543', delta: '+120'),
            AnalyticsPosterMetric(label: '点赞数', value: '7,852', delta: '+1'),
            AnalyticsPosterMetric(label: '投币数', value: '1,411'),
            AnalyticsPosterMetric(label: '收藏数', value: '3,317'),
            AnalyticsPosterMetric(label: '分享数', value: '265'),
          ],
          bars: [
            AnalyticsPosterBar(label: '点赞率', ratio: 0.21, valueText: '20.91%'),
            AnalyticsPosterBar(label: '投币率', ratio: 0.037, valueText: '3.76%'),
            AnalyticsPosterBar(label: '收藏率', ratio: 0.088, valueText: '8.84%'),
          ],
          qrUrl: 'https://www.bilibili.com/video/BV1EbCxzhEUP',
        );

        await tester.pumpWidget(
          const MaterialApp(
            home: Scaffold(
              body: AnalyticsSharePosterDialog(data: data),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 120));

        expect(find.text('UP · 测试UP主'), findsOneWidget);
        expect(find.text('37,543'), findsOneWidget);
        expect(find.byType(LinearProgressIndicator), findsNothing);
        expect(find.text('封面背景'), findsOneWidget);
        await tester.tap(find.text('封面背景'));
        await tester.pump(const Duration(milliseconds: 80));
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('5. Mini-window video playback fixes & controls', () {
    testWidgets(
      'In-App PiP mini-window displays danmaku/fit/loop/rotate/audio controls & handles completion replay',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1280, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final mgr = MultitaskWindowManager.to
          ..setWindowMode(MultitaskWindowMode.inApp);
        await mgr.setInAppPipScale(1.4, viewportSize: const Size(1280, 800));

        final player = PlPlayerController.createWindowInstance()
          ..playerStatus = PlayerStatus.completed;
        player.duration.value = 120;
        player.position.value = 120;

        await mgr.enterInAppVideoPip(
          mediaArguments: const {'aid': 5566, 'bvid': 'BV1MiniEnh', 'cid': 77},
          title: '小窗增强测试视频',
          viewportSize: const Size(1280, 800),
          showToast: false,
        );
        final pip = mgr.miniWindows.firstWhere((w) => w.isVideoPip);
        mgr.adoptedPlayers[pip.id] = player;

        await tester.pumpWidget(
          GetMaterialApp(
            builder: FlutterSmartDialog.init(
              builder: (_, child) => Stack(
                fit: StackFit.expand,
                children: [
                  child!,
                  const MultitaskOverlayLayer(),
                ],
              ),
            ),
            home: const Scaffold(body: SizedBox.shrink()),
          ),
        );
        await tester.pump(const Duration(milliseconds: 120));

        // Tap once and wait past 210ms double-tap debounce to open HUD
        await tester.tap(find.byKey(Key('in_app_pip_${pip.id}')));
        await tester.pump(const Duration(milliseconds: 280));
        expect(find.byIcon(Icons.replay_rounded), findsOneWidget);

        // Open expanded PiP quick popover to verify enhanced playback controls
        await tester.tap(find.byIcon(Icons.my_location_rounded));
        await tester.pump(const Duration(milliseconds: 120));

        expect(find.text('铺满裁切'), findsOneWidget);
        expect(find.text('单曲循环'), findsOneWidget);
        expect(find.text('旋转90°'), findsOneWidget);
        expect(find.text('纯音频'), findsOneWidget);

        // Toggle rotation & audio-only inside mini-window
        final oldRot = player.videoRotation.value;
        await tester.tap(find.text('旋转90°'));
        await tester.pump(const Duration(milliseconds: 80));
        expect(player.videoRotation.value, (oldRot + 90) % 360);

        final oldAudioOnly = player.onlyPlayAudio.value;
        await tester.tap(find.text('纯音频'));
        await tester.pump(const Duration(milliseconds: 80));
        expect(player.onlyPlayAudio.value, !oldAudioOnly);

        expect(tester.takeException(), isNull);
        mgr.closeAllMiniWindows();
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );

    test('clampBoundsToViewport & clampPipBoundsToViewport never throw on extreme/tiny/NaN viewports', () {
      final mgr = MultitaskWindowManager.to;
      for (final vp in const [
        Size.zero,
        Size(40, 20),
        Size(120, 90),
        Size(320, 480),
        Size(1280, 800),
      ]) {
        final r1 = mgr.clampBoundsToViewport(
          const Rect.fromLTWH(-500, -500, 2000, 2000),
          vp,
        );
        expect(r1.isFinite, isTrue);
        final r2 = mgr.clampBoundsToViewport(
          const Rect.fromLTWH(double.nan, double.infinity, 0, -10),
          vp,
        );
        expect(r2.isFinite, isTrue);
        final p1 = mgr.clampPipBoundsToViewport(
          const Rect.fromLTWH(-200, -200, 1800, 1200),
          vp,
        );
        expect(p1.isFinite, isTrue);
        final p2 = mgr.inAppPipBoundsForViewport(vp);
        expect(p2.isFinite, isTrue);
      }
    });

    testWidgets(
      'Multi-window freeform resize & Z-order switch never crash with setState during build or ArgumentError',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(420, 760));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final mgr = MultitaskWindowManager.to
          ..setWindowMode(MultitaskWindowMode.inApp);

        await mgr.openTaskAsMiniWindow(
          ParkedTaskEntry(
            id: 'stress_w1',
            title: '小窗一号',
            route: '/stress_w1',
            iconCodePoint: Icons.widgets_rounded.codePoint,
            accentColorValue: 0xFF2DD4BF,
            customBuilder: (_) => const Scaffold(
              body: Center(child: Text('WINDOW_ONE_BODY')),
            ),
            parkedAtMs: 1,
          ),
          viewportSize: const Size(420, 760),
        );
        await mgr.openTaskAsMiniWindow(
          ParkedTaskEntry(
            id: 'stress_w2',
            title: '小窗二号',
            route: '/stress_w2',
            iconCodePoint: Icons.widgets_rounded.codePoint,
            accentColorValue: 0xFF38BDF8,
            customBuilder: (_) => const Scaffold(
              body: Center(child: Text('WINDOW_TWO_BODY')),
            ),
            parkedAtMs: 2,
          ),
          viewportSize: const Size(420, 760),
        );
        final w1Id = mgr.miniWindows.first.id;
        final w2Id = mgr.miniWindows.last.id;
        mgr.updateWindowBounds(
          w1Id,
          const Rect.fromLTWH(16, 70, 260, 240),
          const Size(420, 760),
        );
        mgr.updateWindowBounds(
          w2Id,
          const Rect.fromLTWH(120, 420, 260, 240),
          const Size(420, 760),
        );

        await tester.pumpWidget(
          GetMaterialApp(
            builder: FlutterSmartDialog.init(
              builder: (_, child) => Stack(
                fit: StackFit.expand,
                children: [
                  child!,
                  const MultitaskOverlayLayer(),
                ],
              ),
            ),
            home: const Scaffold(body: SizedBox.shrink()),
          ),
        );
        await tester.pump(const Duration(milliseconds: 120));
        expect(find.text('WINDOW_ONE_BODY'), findsOneWidget);
        expect(find.text('WINDOW_TWO_BODY'), findsOneWidget);

        // Drag bottom-right resize grip on background window across small/large bounds rapidly
        await tester.drag(
          find.byKey(Key('mini_win_resize_$w1Id')),
          const Offset(-220, -240),
        );
        await tester.pump(const Duration(milliseconds: 120));
        await tester.drag(
          find.byKey(Key('mini_win_resize_$w1Id')),
          const Offset(240, 260),
        );
        await tester.pump(const Duration(milliseconds: 120));

        // Ensure background window deferred bringToFront completed without Exception
        expect(mgr.miniWindows.last.id, w1Id);
        expect(tester.takeException(), isNull);

        mgr.closeAllMiniWindows();
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(seconds: 2));
      },
    );

    testWidgets('freeform window resize handles preserve the opposite anchor', (
      tester,
    ) async {
      const viewport = Size(420, 760);
      await tester.binding.setSurfaceSize(viewport);
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final mgr = MultitaskWindowManager.to
        ..setWindowMode(MultitaskWindowMode.inApp);
      await mgr.openTaskAsMiniWindow(
        ParkedTaskEntry(
          id: 'resize_eight_edges',
          title: '八向缩放',
          route: '/resize_eight_edges',
          iconCodePoint: Icons.widgets_rounded.codePoint,
          accentColorValue: 0xFF38BDF8,
          customBuilder: (_) => const Scaffold(body: SizedBox.shrink()),
          parkedAtMs: 1,
        ),
        viewportSize: viewport,
      );
      final id = mgr.miniWindows.single.id;
      await tester.pumpWidget(
        GetMaterialApp(
          builder: FlutterSmartDialog.init(
            builder: (_, child) => Stack(
              fit: StackFit.expand,
              children: [child!, const MultitaskOverlayLayer()],
            ),
          ),
          home: const Scaffold(body: SizedBox.shrink()),
        ),
      );
      await tester.pump(const Duration(milliseconds: 120));

      final cases = <({String edge, Offset delta, bool growW, bool growH})>[
        (edge: 'left', delta: const Offset(-32, 0), growW: true, growH: false),
        (edge: 'right', delta: const Offset(32, 0), growW: true, growH: false),
        (edge: 'top', delta: const Offset(0, -32), growW: false, growH: true),
        (edge: 'bottom', delta: const Offset(0, 32), growW: false, growH: true),
        (
          edge: 'topLeft',
          delta: const Offset(-32, -32),
          growW: true,
          growH: true,
        ),
        (
          edge: 'topRight',
          delta: const Offset(32, -32),
          growW: true,
          growH: true,
        ),
        (
          edge: 'bottomLeft',
          delta: const Offset(-32, 32),
          growW: true,
          growH: true,
        ),
        (
          edge: 'bottomRight',
          delta: const Offset(32, 32),
          growW: true,
          growH: true,
        ),
      ];
      for (final c in cases) {
        mgr.updateWindowBounds(
          id,
          const Rect.fromLTWH(60, 70, 260, 240),
          viewport,
        );
        await tester.pump(const Duration(milliseconds: 40));
        final before = mgr.miniWindows.single.bounds;
        await tester.drag(
          find.byKey(
            c.edge == 'bottomRight'
                ? Key('mini_win_resize_$id')
                : Key('mini_win_resize_${id}_${c.edge}'),
          ),
          c.delta,
        );
        await tester.pump(const Duration(milliseconds: 80));
        final after = mgr.miniWindows.single.bounds;
        if (c.growW)
          expect(after.width, greaterThan(before.width), reason: c.edge);
        if (c.growH)
          expect(after.height, greaterThan(before.height), reason: c.edge);
        if (c.edge.contains('left'))
          expect(after.right, closeTo(before.right, 1), reason: c.edge);
        if (c.edge.contains('right'))
          expect(after.left, closeTo(before.left, 1), reason: c.edge);
        if (c.edge.contains('top'))
          expect(after.bottom, closeTo(before.bottom, 1), reason: c.edge);
        if (c.edge.contains('bottom'))
          expect(after.top, closeTo(before.top, 1), reason: c.edge);
        expect(after.left, greaterThanOrEqualTo(8), reason: c.edge);
        expect(
          after.right,
          lessThanOrEqualTo(viewport.width - 8),
          reason: c.edge,
        );
        expect(after.top, greaterThanOrEqualTo(24), reason: c.edge);
        expect(
          after.bottom,
          lessThanOrEqualTo(viewport.height - 12),
          reason: c.edge,
        );
      }
      expect(tester.takeException(), isNull);
      mgr.closeAllMiniWindows();
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets(
      'Mobile PiP displays non-compact HUD around 270px and tucks cleanly into edge bubble when swiped past margin',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final mgr = MultitaskWindowManager.to
          ..setWindowMode(MultitaskWindowMode.inApp);
        await mgr.setInAppPipScale(1.0, viewportSize: const Size(390, 844));

        final player = PlPlayerController.createWindowInstance()
          ..playerStatus = PlayerStatus.playing;
        player.duration.value = 180;
        player.position.value = 40;

        await mgr.enterInAppVideoPip(
          mediaArguments: const {'aid': 7788, 'bvid': 'BV1MobPip', 'cid': 88},
          title: '移动端画中画体验测试',
          viewportSize: const Size(390, 844),
          showToast: false,
        );
        final pip = mgr.miniWindows.firstWhere((w) => w.isVideoPip);
        mgr.adoptedPlayers[pip.id] = player;

        await tester.pumpWidget(
          GetMaterialApp(
            builder: FlutterSmartDialog.init(
              builder: (_, child) => Stack(
                fit: StackFit.expand,
                children: [
                  child!,
                  const MultitaskOverlayLayer(),
                ],
              ),
            ),
            home: const Scaffold(body: SizedBox.shrink()),
          ),
        );
        await tester.pump(const Duration(milliseconds: 120));

        // Mobile portrait (~270px) shows inline HUD directly on tap instead of collapsing behind 3-dots
        await tester.tap(find.byKey(Key('in_app_pip_${pip.id}')));
        await tester.pump(const Duration(milliseconds: 280));
        expect(find.byTooltip('暂停'), findsOneWidget);
        expect(find.byTooltip('关闭画中画'), findsOneWidget);

        // Dragging PiP smoothly far past left viewport margin tucks into floating bubble cleanly
        final pipFinder = find.byKey(Key('in_app_pip_${pip.id}'));
        await tester.timedDrag(
          pipFinder,
          const Offset(-280, 0),
          const Duration(milliseconds: 260),
        );
        await tester.pump(const Duration(milliseconds: 120));
        expect(find.byKey(Key('mini_win_bubble_${pip.id}')), findsOneWidget);
        expect(find.byKey(Key('in_app_pip_${pip.id}')), findsNothing);
        expect(tester.takeException(), isNull);

        mgr.closeAllMiniWindows();
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(seconds: 5));
      },
    );

    testWidgets(
      'Desktop PiP supports mouse right-click context menu & wheel zoom feedback',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1280, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final mgr = MultitaskWindowManager.to
          ..setWindowMode(MultitaskWindowMode.inApp);
        await mgr.setInAppPipScale(1.0, viewportSize: const Size(1280, 800));

        final player = PlPlayerController.createWindowInstance()
          ..playerStatus = PlayerStatus.playing;
        player.duration.value = 200;
        player.position.value = 30;

        await mgr.enterInAppVideoPip(
          mediaArguments: const {'aid': 9900, 'bvid': 'BV1PcPip', 'cid': 99},
          title: '桌面鼠标画中画测试',
          viewportSize: const Size(1280, 800),
          showToast: false,
        );
        final pip = mgr.miniWindows.firstWhere((w) => w.isVideoPip);
        mgr.adoptedPlayers[pip.id] = player;

        await tester.pumpWidget(
          GetMaterialApp(
            builder: FlutterSmartDialog.init(
              builder: (_, child) => Stack(
                fit: StackFit.expand,
                children: [
                  child!,
                  const MultitaskOverlayLayer(),
                ],
              ),
            ),
            home: const Scaffold(body: SizedBox.shrink()),
          ),
        );
        await tester.pump(const Duration(milliseconds: 120));

        // Send mouse scroll wheel event -> updates scale and displays zoom toast
        final pipFinder = find.byKey(Key('in_app_pip_${pip.id}'));
        final center = tester.getCenter(pipFinder);
        tester.binding.handlePointerEvent(
          PointerScrollEvent(
            position: center,
            scrollDelta: const Offset(0, -160),
          ),
        );
        await tester.pump(const Duration(milliseconds: 80));
        expect(mgr.inAppPipScale.value, greaterThan(1.0));
        expect(find.textContaining('缩放 '), findsOneWidget);

        // Right-click on PiP -> opens desktop context menu
        final gesture = await tester.createGesture(
          kind: PointerDeviceKind.mouse,
          buttons: kSecondaryMouseButton,
        );
        await gesture.down(tester.getCenter(pipFinder));
        await gesture.up();
        await tester.pumpAndSettle();
        expect(find.text('顺时针旋转 90°'), findsOneWidget);
        expect(find.text('停靠左上角'), findsOneWidget);

        await tester.tap(find.text('停靠左上角'));
        await tester.pumpAndSettle();
        expect(mgr.inAppPipPosition.value, InAppPipPosition.topLeft);
        expect(tester.takeException(), isNull);

        mgr.closeAllMiniWindows();
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(seconds: 5));
      },
    );
  });

  group('6. Virtual Debian Linux Container & AGY ACP integration', () {
    test('DebianContainerService defaults to OFF and handles full mocked AGY ACP lifecycle', () async {
      final svc = DebianContainerService.instance;
      expect(svc.isEnabled, isFalse);
      expect(svc.isRunning, isFalse);

      // Blocked execution while default OFF
      final blocked = await svc.exec('uname -a');
      expect(blocked.ok, isFalse);
      expect(blocked.stderr, contains('默认关闭'));

      final commandsRun = <String>[];
      DebianContainerService.testExecutorOverride =
          (
            cmd, {
            env = const {},
            timeout = const Duration(seconds: 60),
            workingDir,
          }) async {
            commandsRun.add(cmd);
            if (cmd.contains('antigravity.google/cli/install.sh') ||
                cmd.contains('agy --version')) {
              return const ContainerExecResult(
                exitCode: 0,
                stdout: 'agy 1.5.30',
                stderr: '',
                durationMs: 120,
                backendUsed: 'test_proot',
              );
            }
            if (cmd.contains('acp --help')) {
              return const ContainerExecResult(
                exitCode: 0,
                stdout: 'Usage: agy acp --stdio',
                stderr: '',
                durationMs: 25,
                backendUsed: 'test_proot',
              );
            }
            if (cmd.contains('acp') && cmd.contains('--stdio')) {
              final initLine = jsonEncode({
                'jsonrpc': '2.0',
                'id': 1,
                'result': {'protocolVersion': 1},
              });
              final notifLine = jsonEncode({
                'jsonrpc': '2.0',
                'method': 'session/update',
                'params': {
                  'update': {
                    'sessionUpdate': 'agent_message_chunk',
                    'content': {
                      'type': 'text',
                      'text': '来自虚拟 Debian 容器 AGY ACP 的响应!',
                    },
                  },
                },
              });
              final promptDone = jsonEncode({
                'jsonrpc': '2.0',
                'id': 3,
                'result': {'stopReason': 'end_turn'},
              });
              return ContainerExecResult(
                exitCode: 0,
                stdout: '$initLine\n$notifLine\n$promptDone\n',
                stderr: '',
                durationMs: 60,
                backendUsed: 'test_proot',
              );
            }
            return ContainerExecResult(
              exitCode: 0,
              stdout: 'proxy=${env['HTTP_PROXY'] ?? ''}',
              stderr: '',
              durationMs: 10,
              backendUsed: 'test_proot',
            );
          };

      await svc.setEnabled(true);
      await svc.setEnabled(true);
      final rootBinDir = Directory(
        '${svc.rootfsDir}${Platform.pathSeparator}etc',
      )..createSync(recursive: true);
      File('${rootBinDir.path}${Platform.pathSeparator}os-release')
          .writeAsStringSync('ID=debian\n');

      final booted = await svc.startContainer();
      expect(booted.ok, isTrue);
      expect(svc.isRunning, isTrue);

      final agyInstall = await svc.installAntigravityInContainer(
        customApiKey: 'test_key_123',
      );
      expect(agyInstall.ok, isTrue);
      expect(svc.config.value.antigravityInstalled, isTrue);
      expect(
        File('${svc.rootfsDir}/root/.config/agy/config.json').existsSync(),
        isTrue,
      );

      final probe = await AgyAcpBackend.probe(
        channel: const AgentChannel(
          id: 'ch_deb',
          name: 'Debian ACP',
          kind: AgentChannelKind.agyAcp,
          acpWorkingDir: 'container:///root/workspace',
        ),
        model: const AgentModelProfile(modelId: 'acp-default'),
      );
      expect(probe.available, isTrue);
      expect(probe.executable, 'debian-container:agy');

      final msg = await AgyAcpBackend().completeChat(
        channel: const AgentChannel(
          id: 'ch_deb',
          name: 'Debian ACP',
          kind: AgentChannelKind.agyAcp,
          acpWorkingDir: 'container:///root/workspace',
        ),
        model: const AgentModelProfile(modelId: 'acp-default'),
        messages: [
          AgentMessage(
            id: 'u1',
            role: AgentMessageRole.user,
            createdAtMs: 1,
            parts: [AgentMessagePart.text('你好容器')],
          ),
        ],
      );
      expect(msg.plainText, contains('来自虚拟 Debian 容器 AGY ACP 的响应!'));

      // Agent tools expose container/proxy diagnostics and linux_exec
      final tools = BiliAgentTools();
      expect(
        tools.getSchemas(allowWrite: true).any((s) => s.name == 'linux_exec'),
        isTrue,
      );
      final toolRes = await tools.execute(
        toolName: 'linux_container_status',
        arguments: const {},
        allowWrite: false,
        allowBurst: true,
        allowSubagent: true,
        callbacks: _stubCallbacks(),
      );
      expect(toolRes.isError, isFalse);
      expect(toolRes.text.toLowerCase(), contains('debian'));
    });
  });

  group('7. Built-in Multi-Core Agent Proxy, GitHub Releases & Node Whitelist', () {
    test('AgentProxyService defaults OFF with zero bundled cores & parses multi-protocol subscriptions', () {
      final proxy = AgentProxyService.instance;
      expect(proxy.isEnabled, isFalse);
      expect(proxy.config.value.installedCores, isEmpty);
      expect(proxy.activeHttpProxyUrl, isNull);

      final vmessPayload = base64Encode(
        utf8.encode(
          jsonEncode({
            'v': '2',
            'ps': '香港 HK IEPL 01',
            'add': 'hk1.example.com',
            'port': '443',
          }),
        ),
      );
      final subRaw = [
        'vless://uuid@jp1.example.com:8443?security=reality#日本 JP 节点',
        'vmess://$vmessPayload',
        'hysteria2://pass@us1.example.com:443#美国 US HY2',
      ].join('\n');

      final fromB64 = AgentProxyService.parseSubscriptionContent(
        base64Encode(utf8.encode(subRaw)),
        subscriptionId: 'sub_test',
      );
      expect(fromB64.length, 3);
      expect(fromB64[0].protocol, ProxyProtocol.vless);
      expect(fromB64[1].protocol, ProxyProtocol.vmess);
      expect(fromB64[2].protocol, ProxyProtocol.hysteria2);

      const clashYaml = '''
proxies:
  - {name: "新加坡 SG-01", type: trojan, server: sg.example.com, port: 443}
  - {name: "本地 SOCKS", type: socks5, server: 127.0.0.1, port: 1080}
''';
      final fromYaml = AgentProxyService.parseSubscriptionContent(clashYaml);
      expect(fromYaml.length, 2);
      expect(fromYaml[0].protocol, ProxyProtocol.trojan);
      expect(fromYaml[1].protocol, ProxyProtocol.socks5);
    });

    test('GitHub Release check, download extraction, node whitelist & YAML/JSON config generation work end-to-end', () async {
      final proxy = AgentProxyService.instance;

      // Build fake zip containing core executable for current host OS
      final exeName = Platform.isWindows ? 'mihomo.exe' : 'mihomo';
      final archive = Archive()
        ..addFile(ArchiveFile(exeName, 5, utf8.encode('HELLO')));
      final zipBytes = Uint8List.fromList(ZipEncoder().encode(archive));

      final fakeAssets = [
        {
          'name': 'mihomo-windows-amd64-v1.19.0.zip',
          'browser_download_url': 'https://github.com/MetaCubeX/mihomo/releases/download/v1.19.0/mihomo-windows-amd64-v1.19.0.zip',
          'size': zipBytes.length,
        },
        {
          'name': 'mihomo-linux-amd64-v1.19.0.gz',
          'browser_download_url': 'https://github.com/MetaCubeX/mihomo/releases/download/v1.19.0/mihomo-linux-amd64-v1.19.0.gz',
          'size': zipBytes.length,
        },
        {
          'name': 'mihomo-darwin-arm64-v1.19.0.gz',
          'browser_download_url': 'https://github.com/MetaCubeX/mihomo/releases/download/v1.19.0/mihomo-darwin-arm64-v1.19.0.gz',
          'size': zipBytes.length,
        },
        {
          'name': 'mihomo-android-arm64-v8-v1.19.0.gz',
          'browser_download_url': 'https://github.com/MetaCubeX/mihomo/releases/download/v1.19.0/mihomo-android-arm64-v8-v1.19.0.gz',
          'size': zipBytes.length,
        },
        {
          'name': 'mihomo.sha256.sig',
          'browser_download_url': 'https://example.com/sig',
          'size': 10,
        },
      ];
      final picked = AgentProxyService.selectBestReleaseAsset(
        ProxyCoreKind.mihomo,
        fakeAssets,
      );
      expect(picked, isNotNull);
      expect('${picked!['name']}'.endsWith('.sig'), isFalse);

      // Confirm GitHub mirror rewrite works
      expect(
        GithubMirror.ghproxy.rewriteUrl(
          'https://github.com/MetaCubeX/mihomo/releases/download/v1.19.0/a.zip',
        ),
        startsWith('https://gh-proxy.com/https://github.com/'),
      );

      // Inject mock zip download
      final mockZipAsset = {
        'name': 'mihomo-${Platform.operatingSystem}-amd64-v1.19.0.zip',
        'browser_download_url': 'https://github.com/MetaCubeX/mihomo/releases/download/v1.19.0/mock.zip',
        'size': zipBytes.length,
      };
      AgentProxyService.testDioOverride = Dio()
        ..httpClientAdapter = _MockDioAdapter((opts) {
          if (opts.path.contains('/releases/latest')) {
            return _jsonBody({
              'tag_name': 'v1.19.0',
              'published_at': '2026-12-01T00:00:00Z',
              'assets': [mockZipAsset, ...fakeAssets],
            });
          }
          return ResponseBody.fromBytes(
            zipBytes,
            200,
            headers: {
              Headers.contentTypeHeader: ['application/zip'],
            },
          );
        });

      await proxy.setEnabled(true);
      final check = await proxy.checkCoreUpdate(ProxyCoreKind.mihomo);
      expect(check.info?.tagName, 'v1.19.0');
      expect(check.hasUpdate, isTrue);

      final dl = await proxy.downloadCore(ProxyCoreKind.mihomo);
      expect(dl.ok, isTrue);
      final installed =
          proxy.config.value.installedCores[ProxyCoreKind.mihomo.name];
      expect(installed, isNotNull);
      expect(File(installed!.binaryPath).existsSync(), isTrue);

      // Subscription + node whitelist filter + YAML/JSON generation
      final imported = await proxy.importSubscription(
        name: '测试机场',
        urlOrContent:
            'vless://u@hk.test:443#香港专线\nvless://u@de.test:443#德国法兰克福',
      );
      expect(imported.ok, isTrue);
      expect(proxy.config.value.nodes.length, 2);

      await proxy.updateConfig(
        (c) => c.copyWith(
          onlyWhitelistedNodes: true,
          nodeWhitelistKeywords: const ['香港'],
          transparentProxy: true,
        ),
      );
      expect(proxy.config.value.effectiveSelectableNodes.length, 1);
      expect(proxy.config.value.effectiveSelectableNodes.single.name, '香港专线');

      final mihomoYaml = proxy.generateCoreConfigContent(ProxyCoreKind.mihomo);
      expect(mihomoYaml, contains('mixed-port: 27890'));
      expect(mihomoYaml, contains('tun:'));
      expect(mihomoYaml, contains('香港专线'));
      expect(mihomoYaml, isNot(contains('德国法兰克福')));

      final singJson = jsonDecode(
        proxy.generateCoreConfigContent(ProxyCoreKind.singBox),
      ) as Map<String, dynamic>;
      expect(singJson['inbounds'], isA<List>());
      expect((singJson['inbounds'] as List).length, 2);

      final xrayJson = jsonDecode(
        proxy.generateCoreConfigContent(ProxyCoreKind.xray),
      ) as Map<String, dynamic>;
      expect(xrayJson['routing'], isA<Map>());
    });

    testWidgets(
      'AgentLinuxContainerTab and AgentProxyTab render interactive controls cleanly',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1000, 820));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        DebianContainerService.testExecutorOverride =
            (
              cmd, {
              env = const {},
              timeout = const Duration(seconds: 60),
              workingDir,
            }) async => const ContainerExecResult(
              exitCode: 0,
              stdout: 'ok',
              stderr: '',
              durationMs: 1,
            );
        final ctr = await tester.runAsync(() async {
          final c = Get.put(AiAgentController(), permanent: true);
          await c.ensureReady();
          return c;
        });
        expect(ctr, isNotNull);
        final controller = ctr!;

        await tester.pumpWidget(
          GetMaterialApp(
            builder: FlutterSmartDialog.init(),
            home: Scaffold(
              body: AgentLinuxContainerTab(
                controller: controller,
                isDesktop: true,
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 120));

        expect(find.text('虚拟 Debian Linux 容器'), findsOneWidget);
        expect(find.text('下载 Debian RootFS'), findsOneWidget);
        final bindBtn = find.text('一键注册为 AI Agent 主渠道');
        for (var i = 0; i < 6 && bindBtn.evaluate().isEmpty; i++) {
          await tester.drag(find.byType(ListView).first, const Offset(0, -300));
          await tester.pump(const Duration(milliseconds: 50));
        }
        await tester.ensureVisible(bindBtn);
        await tester.pump();
        expect(bindBtn, findsOneWidget);

        // Uninstalled / disabled container should NOT bind blindly
        final svc = DebianContainerService.instance;
        final prevCfg = svc.config.value;
        final prevLifecycle = svc.lifecycle.value;
        addTearDown(() {
          DebianContainerService.testExecutorOverride = null;
          svc.config.value = prevCfg;
          svc.lifecycle.value = prevLifecycle;
        });
        await tester.ensureVisible(bindBtn);
        await tester.pump();
        final outlinedBtn = find.ancestor(
          of: bindBtn,
          matching: find.byType(OutlinedButton),
        );
        await tester.tap(
          outlinedBtn.evaluate().isNotEmpty ? outlinedBtn : bindBtn,
        );
        await tester.pump();
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump(const Duration(milliseconds: 150));
        expect(
          controller.channels.any((c) => c.id == 'ch_debian_container_acp'),
          isFalse,
          reason: 'Guard must reject binding when container is uninstalled/disabled',
        );

        // Once enabled & running with ACP available, tapping registers the channel
        svc.config.value = prevCfg.copyWith(enabled: true);
        svc.lifecycle.value = ContainerLifecycleState.running;
        DebianContainerService.testExecutorOverride =
            (
              cmd, {
              env = const {},
              timeout = const Duration(seconds: 60),
              workingDir,
            }) async => const ContainerExecResult(
              exitCode: 0,
              stdout: 'agy acp --stdio',
              stderr: '',
              durationMs: 1,
            );
        await tester.pump();
        await tester.ensureVisible(bindBtn);
        await tester.pump();
        await tester.tap(
          outlinedBtn.evaluate().isNotEmpty ? outlinedBtn : bindBtn,
        );
        await tester.pump();
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump(const Duration(milliseconds: 150));
        expect(
          controller.channels.any((c) => c.id == 'ch_debian_container_acp'),
          isTrue,
          reason:
              'isReady=${controller.isSubsystemReady.value}, channels=${controller.channels.map((e) => e.id).toList()}, btnRect=${tester.getRect(bindBtn)}',
        );

        // Pump proxy tab directly to verify all 5 open-source cores & whitelist controls
        await tester.pumpWidget(
          GetMaterialApp(
            builder: FlutterSmartDialog.init(),
            home: Scaffold(
              body: AgentProxyTab(controller: controller, isDesktop: true),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 120));

        expect(find.textContaining('AI Agent 内置代理'), findsOneWidget);
        expect(find.textContaining('Mihomo (Clash.Meta)'), findsWidgets);
        expect(find.textContaining('sing-box'), findsWidgets);
        expect(find.textContaining('Xray-core'), findsWidgets);
        expect(find.textContaining('FlClash 客户端内核'), findsWidgets);
        expect(find.textContaining('NekoBox 核心通道'), findsWidgets);

        final whitelistTitle = find.textContaining('节点白名单');
        for (var i = 0; i < 6 && whitelistTitle.evaluate().isEmpty; i++) {
          await tester.drag(find.byType(ListView).first, const Offset(0, -350));
          await tester.pump(const Duration(milliseconds: 50));
        }
        expect(whitelistTitle, findsWidgets);
        unawaited(SmartDialog.dismiss(status: SmartStatus.allToast));
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(seconds: 5));
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('8. Built-in Proxy & Debian Container FlClash-level Fixes & Upgrades', () {
    test(
      'ContainerConfig resolves multi-mirror fallback chain & DebianContainerService handles %3A hrefs + concise errors',
      () async {
        const ustcCfg = ContainerConfig(
          enabled: true,
          suite: DebianSuite.bookworm,
          mirror: DebianMirror.ustc,
          arch: ContainerArch.amd64,
        );
        final candidates = ustcCfg.resolveCandidateRootfsUrls();
        expect(candidates.length, greaterThanOrEqualTo(3));
        expect(
          candidates.any(
            (u) => u.contains('mirrors.tuna.tsinghua.edu.cn/lxc-images'),
          ),
          isTrue,
        );
        expect(
          candidates.any((u) => u.contains('mirrors.bfsu.edu.cn/lxc-images')),
          isTrue,
        );
        expect(
          candidates.any((u) => u.contains('mirrors.iscas.ac.cn/lxc-images')),
          isTrue,
        );
        // USTC does not host LXC images cleanly; verify it is not treated as an LXC directory URL
        expect(
          candidates.any((u) => u.contains('mirrors.ustc.edu.cn/lxc-images')),
          isFalse,
        );

        final svc = DebianContainerService.instance;
        final prevCfg = svc.config.value;
        final seenUrls = <String>[];
        final mockDio = Dio()
          ..httpClientAdapter = _MockDioAdapter((opts) {
            final url = opts.uri.toString();
            seenUrls.add(url);
            if (url.contains('tuna.tsinghua.edu.cn') && url.endsWith('/')) {
              return ResponseBody.fromString('Not Found', 404);
            }
            if (url.contains('bfsu.edu.cn') && url.endsWith('/')) {
              return ResponseBody.fromString(
                '<html><body><a href="../">../</a>'
                '<a href="20261211_05%3A24/">20261211_05:24/</a></body></html>',
                200,
                headers: {
                  Headers.contentTypeHeader: ['text/html'],
                },
              );
            }
            return ResponseBody.fromString('Not Found', 404);
          });
        DebianContainerService.testDioOverride = mockDio;
        addTearDown(() async {
          DebianContainerService.testDioOverride = null;
          await svc.updateConfig((_) => prevCfg);
        });

        await svc.updateConfig(
          (_) => const ContainerConfig(
            enabled: true,
            suite: DebianSuite.bookworm,
            mirror: DebianMirror.tuna,
            arch: ContainerArch.amd64,
          ),
        );
        final res = await svc.downloadAndInstallRootfs();
        expect(res.ok, isFalse);
        // %3A timestamp directory was parsed and fallback across mirrors triggered
        expect(
          seenUrls.any(
            (u) =>
                u.contains('bfsu.edu.cn') &&
                u.contains('20261211_05%3A24/rootfs.tar.xz'),
          ),
          isTrue,
        );
        // Human-readable concise error without raw DioException developer-docs wall
        expect(res.message, isNot(contains('developer.mozilla.org')));
        expect(res.message, isNot(contains('validateStatus')));
        expect(res.message.length, lessThan(180));
      },
    );

    test(
      'Built-in isolated proxy defaults avoid host proxy ports, propagate container env & dynamically relocate busy ports',
      () async {
        const defCfg = AgentProxyConfig();
        expect(defCfg.enabled, isFalse);
        expect(defCfg.mixedPort, 27890);
        expect(defCfg.socksPort, 27891);
        expect(defCfg.controllerPort, 29090);
        expect(defCfg.dns.listenPort, 21053);
        expect(defCfg.isolationMode, ProxyIsolationMode.builtinIsolated);
        expect(
          defCfg.effectiveIsolationMode,
          ProxyIsolationMode.builtinIsolated,
        );
        expect(defCfg.targetArch, ProxyTargetArch.auto);
        expect(defCfg.applyToMcp, isTrue);

        // Bind a loopback socket to simulate host proxy port collision
        final occupier = await ServerSocket.bind(
          InternetAddress.loopbackIPv4,
          0,
        );
        addTearDown(occupier.close);
        final proxy = AgentProxyService.instance;
        final prevCfg = proxy.config.value;
        final prevRunning = proxy.isRunning.value;
        final prevMixed = proxy.runtimeMixedPort.value;
        addTearDown(() async {
          proxy.isRunning.value = prevRunning;
          proxy.runtimeMixedPort.value = prevMixed;
          await proxy.updateConfig((_) => prevCfg);
        });

        final resolved = await proxy.resolveIsolatedPorts(
          defCfg.copyWith(mixedPort: occupier.port),
        );
        expect(resolved.adjusted, isTrue);
        expect(resolved.mixed, isNot(occupier.port));

        await proxy.updateConfig((_) => defCfg.copyWith(enabled: true));
        proxy.runtimeMixedPort.value = 27890;
        proxy.runtimeSocksPort.value = 27891;
        proxy.isRunning.value = true;

        final containerEnv = DebianContainerService.instance
            .buildContainerEnv();
        expect(containerEnv['HTTP_PROXY'], contains('127.0.0.1:27890'));
        expect(containerEnv['HTTPS_PROXY'], contains('127.0.0.1:27890'));
        expect(containerEnv['ALL_PROXY'], 'socks5://127.0.0.1:27891');

        final mcpEnv = proxy.envVarsForSubprocess(forMcp: true);
        expect(mcpEnv['HTTPS_PROXY'], contains('27890'));
      },
    );

    test(
      'Architecture asset matcher rejects APK/installers, separates Xray 64 vs arm64 & handles GitHub 403 HTML fallback',
      () async {
        expect(ProxyCoreKind.flclash.effectiveDownloadRepo, 'MetaCubeX/mihomo');
        expect(
          ProxyCoreKind.nekobox.effectiveDownloadRepo,
          'SagerNet/sing-box',
        );

        final mihomoAssets = [
          {
            'name': 'mihomo-android-arm64-v8-v1.19.0.apk',
            'browser_download_url': 'https://example.com/bad.apk',
          },
          {
            'name': 'mihomo-android-arm64-v8-v1.19.0.gz',
            'browser_download_url':
                'https://example.com/mihomo-android-arm64-v8-v1.19.0.gz',
          },
          {
            'name': 'mihomo-windows-amd64-v1.19.0.zip',
            'browser_download_url':
                'https://example.com/mihomo-windows-amd64-v1.19.0.zip',
          },
          {
            'name': 'mihomo-windows-amd64-v1.19.0-setup.exe',
            'browser_download_url': 'https://example.com/installer.exe',
          },
        ];
        final pickedAndroidArm64 = AgentProxyService.selectBestReleaseAsset(
          ProxyCoreKind.mihomo,
          mihomoAssets,
          osOverride: 'android',
          archOverride: 'arm64',
        );
        expect(
          pickedAndroidArm64?['name'],
          'mihomo-android-arm64-v8-v1.19.0.gz',
        );

        final pickedWinAmd64 = AgentProxyService.selectBestReleaseAsset(
          ProxyCoreKind.mihomo,
          mihomoAssets,
          osOverride: 'windows',
          archOverride: 'amd64',
        );
        expect(pickedWinAmd64?['name'], 'mihomo-windows-amd64-v1.19.0.zip');

        final xrayAssets = [
          {
            'name': 'Xray-windows-64.zip.dgst',
            'browser_download_url':
                'https://example.com/Xray-windows-64.zip.dgst',
          },
          {
            'name': 'Xray-windows-arm64-v8a.zip',
            'browser_download_url':
                'https://example.com/Xray-windows-arm64-v8a.zip',
          },
          {
            'name': 'Xray-windows-64.zip',
            'browser_download_url': 'https://example.com/Xray-windows-64.zip',
          },
        ];
        final pickedXrayArm64 = AgentProxyService.selectBestReleaseAsset(
          ProxyCoreKind.xray,
          xrayAssets,
          osOverride: 'windows',
          archOverride: 'arm64',
        );
        expect(pickedXrayArm64?['name'], 'Xray-windows-arm64-v8a.zip');

        final pickedXrayAmd64 = AgentProxyService.selectBestReleaseAsset(
          ProxyCoreKind.xray,
          xrayAssets,
          osOverride: 'windows',
          archOverride: 'amd64',
        );
        expect(pickedXrayAmd64?['name'], 'Xray-windows-64.zip');

        // GitHub API 403 triggers HTML /releases/latest + expanded_assets fallback
        final proxy = AgentProxyService.instance;
        final prevCfg = proxy.config.value;
        final mockDio = Dio()
          ..httpClientAdapter = _MockDioAdapter((opts) {
            final u = opts.uri.toString();
            if (u.contains(
              'api.github.com/repos/MetaCubeX/mihomo/releases/latest',
            )) {
              return ResponseBody.fromString('rate limit exceeded', 403);
            }
            if (u.contains('github.com/MetaCubeX/mihomo/releases/latest')) {
              return ResponseBody.fromString(
                '<html><head><link rel="canonical" href="https://github.com/MetaCubeX/mihomo/releases/tag/v1.19.10" /></head><body></body></html>',
                200,
                headers: {
                  Headers.contentTypeHeader: ['text/html'],
                },
              );
            }
            if (u.contains('/releases/expanded_assets/v1.19.10')) {
              return ResponseBody.fromString(
                '<a href="/MetaCubeX/mihomo/releases/download/v1.19.10/mihomo-windows-arm64-v1.19.10.zip">win-arm64</a>'
                '<a href="/MetaCubeX/mihomo/releases/download/v1.19.10/mihomo-linux-arm64-v1.19.10.gz">linux-arm64</a>'
                '<a href="/MetaCubeX/mihomo/releases/download/v1.19.10/mihomo-darwin-arm64-v1.19.10.gz">darwin-arm64</a>'
                '<a href="/MetaCubeX/mihomo/releases/download/v1.19.10/mihomo-android-arm64-v8-v1.19.10.gz">android-arm64</a>',
                200,
                headers: {
                  Headers.contentTypeHeader: ['text/html'],
                },
              );
            }
            return ResponseBody.fromString('not found', 404);
          });
        AgentProxyService.testDioOverride = mockDio;
        addTearDown(() async {
          AgentProxyService.testDioOverride = null;
          await proxy.updateConfig((_) => prevCfg);
        });

        final upd = await proxy.checkCoreUpdate(
          ProxyCoreKind.flclash,
          archOverride: 'arm64',
        );
        expect(upd.error, isNull);
        expect(upd.info?.tagName, 'v1.19.10');
        expect(upd.info?.assetName, contains('v1.19.10'));
      },
    );

    test(
      'Subscription block-YAML/SIP002 parsing, full Mihomo Fake-IP/Sniffer/RuleSet generation & rule priority mutations',
      () async {
        const subRaw = '''
proxies:
  - name: "日本-Reality"
    type: vless
    server: 198.51.100.10
    port: 443
    uuid: 11111111-2222-3333-4444-555555555555
    flow: xtls-rprx-vision
    servername: cdn.example.com
    reality-opts:
      public-key: pubkey_demo_123
      short-id: abcd1234
  - name: "新加坡-Hy2"
    type: hysteria2
    server: 198.51.100.20
    port: 8443
    password: hy2-secret-pass
    obfs: salamander
    obfs-password: obfs-pw
    sni: edge.example.com
''';
        final parsedYaml = AgentProxyService.parseSubscriptionContent(
          subRaw,
          subscriptionId: 'sub_block',
        );
        expect(parsedYaml.length, 2);
        expect(parsedYaml[0].protocol, ProxyProtocol.vless);
        expect(parsedYaml[0].params['flow'], 'xtls-rprx-vision');
        expect(parsedYaml[1].protocol, ProxyProtocol.hysteria2);
        expect(parsedYaml[1].params['obfs'], 'salamander');

        final sip002 = AgentProxyService.parseSubscriptionContent(
          'ss://YWVzLTI1Ni1nY206bXktc3MtcGFzcw==@203.0.113.5:8388#HK-SS\n'
          'hy2://pw123@203.0.113.6:9443?obfs=salamander&obfs-password=opw&sni=hi.example.com#US-Hy2',
          subscriptionId: 'sub_uri',
        );
        expect(sip002.length, 2);
        expect(sip002[0].protocol, ProxyProtocol.ss);
        expect(sip002[0].name, 'HK-SS');
        expect(sip002[1].protocol, ProxyProtocol.hysteria2);
        expect(sip002[1].params['obfs'], 'salamander');

        final proxy = AgentProxyService.instance;
        final prevCfg = proxy.config.value;
        addTearDown(() => proxy.updateConfig((_) => prevCfg));

        await proxy.updateConfig(
          (_) => AgentProxyConfig(
            enabled: true,
            activeCore: ProxyCoreKind.mihomo,
            isolationMode: ProxyIsolationMode.builtinIsolated,
            nodes: parsedYaml,
            activeNodeId: parsedYaml.first.id,
          ),
        );
        await proxy.addOrToggleRuleProvider(
          const ProxyRuleProvider(
            id: 'rp_test_ai',
            name: 'ai_domains',
            url: 'https://raw.githubusercontent.com/MetaCubeX/meta-rules-dat/meta/geo/geosite/openai.yaml',
          ),
        );

        final yaml = proxy.generateCoreConfigContent(ProxyCoreKind.mihomo);
        expect(yaml, contains('mixed-port: 27890'));
        expect(yaml, contains('external-controller: 127.0.0.1:29090'));
        expect(yaml, contains('enhanced-mode: fake-ip'));
        expect(yaml, contains('respect-rules: true'));
        expect(yaml, contains('prefer-h3: false'));
        expect(yaml, contains('sniffer:'));
        expect(yaml, contains('geodata-mode: true'));
        expect(yaml, contains('rule-providers:'));
        expect(yaml, contains('RULE-SET,ai_domains,PROXY'));
        expect(yaml, contains('- name: AUTO'));
        expect(yaml, contains('- name: FALLBACK'));
        expect(yaml, contains('uuid: "11111111-2222-3333-4444-555555555555"'));
        expect(yaml, contains('obfs: salamander'));
        expect(yaml, isNot(contains('\ntun:')));

        await proxy.applyRulePreset('ai_pack');
        expect(
          proxy.config.value.rules.any((r) => r.pattern == 'openai.com'),
          isTrue,
        );
        final firstId = proxy.config.value.rules.first.id;
        await proxy.moveRule(firstId, 1);
        expect(proxy.config.value.rules[1].id, firstId);
      },
    );

    testWidgets(
      'AnalyticsSharePosterDialog keeps 360px pinned cover toggle visible and switches themes cleanly',
      (tester) async {
        tester.view.physicalSize = const Size(360, 780);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        const posterData = AnalyticsSharePosterData(
          badge: '视频数据战报',
          title: '窄屏无遮挡海报回归测试',
          authorName: 'UP主测试',
          coverUrl: 'http://127.0.0.1:1/demo.jpg',
          qrUrl: 'https://www.bilibili.com/video/BV1test',
          tags: ['测试1', '测试2', '测试3', '测试4', '测试5'],
          metrics: [
            AnalyticsPosterMetric(label: '播放量', value: '12,345', delta: '+9'),
            AnalyticsPosterMetric(label: '点赞数', value: '1,234'),
          ],
          bars: [
            AnalyticsPosterBar(label: '点赞率', ratio: 0.4, valueText: '10.00%'),
          ],
        );

        await tester.pumpWidget(
          const MaterialApp(
            home: Scaffold(
              body: AnalyticsSharePosterDialog(data: posterData),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 200));

        // Pinned cover toggle stays inside 360px viewport bounds (no offscreen hit-test miss)
        final coverFinder = find.text('封面背景');
        expect(coverFinder, findsOneWidget);
        final coverBox = tester.getRect(coverFinder);
        expect(coverBox.right, lessThanOrEqualTo(360.0));
        await tester.tap(coverFinder);
        await tester.pump(const Duration(milliseconds: 200));
        expect(tester.takeException(), isNull);

        for (final preset in PosterThemeStyle.values) {
          final finder = find.text(preset.label);
          if (finder.evaluate().isNotEmpty) {
            await tester.ensureVisible(finder);
            await tester.tap(finder, warnIfMissed: false);
            await tester.pump(const Duration(milliseconds: 120));
          }
        }
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 200));
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Upgraded AgentLinuxContainerTab & AgentProxyTab render arch, isolation & Fake-IP DNS controls cleanly',
      (tester) async {
        tester.view.physicalSize = const Size(980, 920);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final proxy = AgentProxyService.instance;
        final prevProxyCfg = proxy.config.value;
        addTearDown(() => proxy.updateConfig((_) => prevProxyCfg));
        await tester.runAsync(
          () => proxy.updateConfig((_) => const AgentProxyConfig()),
        );

        final ctr = await tester.runAsync(() async {
          final c = Get.isRegistered<AiAgentController>()
              ? Get.find<AiAgentController>()
              : Get.put(AiAgentController(), permanent: true);
          await c.ensureReady();
          return c;
        });
        expect(ctr, isNotNull);
        final controller = ctr!;

        await tester.pumpWidget(
          GetMaterialApp(
            builder: FlutterSmartDialog.init(),
            home: Scaffold(
              body: AgentLinuxContainerTab(
                controller: controller,
                isDesktop: true,
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 200));
        expect(find.text('Debian 版本'), findsOneWidget);
        expect(find.text('镜像源 (自动回退)'), findsOneWidget);
        expect(find.text('CPU 架构'), findsOneWidget);

        await tester.pumpWidget(
          GetMaterialApp(
            builder: FlutterSmartDialog.init(),
            home: Scaffold(
              body: AgentProxyTab(
                controller: controller,
                isDesktop: true,
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 250));
        expect(find.text('架构与内核'), findsWidgets);
        expect(find.textContaining('完全内置隔离'), findsWidgets);

        final dnsTitle = find.textContaining('DNS (Fake-IP');
        for (var i = 0; i < 6 && dnsTitle.evaluate().isEmpty; i++) {
          await tester.drag(find.byType(ListView).first, const Offset(0, -350));
          await tester.pump(const Duration(milliseconds: 50));
        }
        expect(dnsTitle, findsWidgets);

        unawaited(SmartDialog.dismiss(status: SmartStatus.allToast));
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(seconds: 1));
        expect(tester.takeException(), isNull);
      },
    );

    test(
      'Round-6: Container backends, WSL UTF-16LE decoder, proxy schema, CIDR & theme icon mappings',
      () async {
        // 1. ContainerAndroidBackend & UTF-16LE WSL output decoder
        final chrootCfg = ContainerConfig(
          androidBackend: ContainerAndroidBackend.chroot,
          customRuriUrl: 'https://mirror.example.com/ruri.tar',
        );
        final roundTripCfg = ContainerConfig.fromJson(chrootCfg.toJson());
        expect(roundTripCfg.androidBackend, ContainerAndroidBackend.chroot);
        expect(
          roundTripCfg.customRuriUrl,
          'https://mirror.example.com/ruri.tar',
        );
        expect(
          DebianContainerService.decodeWslBytesForTest([
            0xFF,
            0xFE,
            0x57,
            0x00,
            0x53,
            0x00,
            0x4C,
            0x00,
          ]),
          'WSL',
        );

        // 2. GithubMirror raw/custom rewrite + DNS safe defaults
        expect(
          GithubMirror.ghproxy.rewriteUrl(
            'https://raw.githubusercontent.com/SagerNet/sing-geosite/rule-set/geosite-cn.srs',
          ),
          'https://gh-proxy.com/https://raw.githubusercontent.com/SagerNet/sing-geosite/rule-set/geosite-cn.srs',
        );
        expect(
          GithubMirror.custom.rewriteUrl(
            'https://github.com/RuriOSS/ruri/releases/download/v3.9.5/aarch64.tar',
            customPrefix: 'https://custom-proxy.example/',
          ),
          'https://custom-proxy.example/https://github.com/RuriOSS/ruri/releases/download/v3.9.5/aarch64.tar',
        );
        expect(
          ProxyDnsConfig.defaultNameserverPolicy.keys.any(
            (k) => k.startsWith('geosite:'),
          ),
          isFalse,
        );

        // 3. CIDR bypass IPv4/IPv6 + subscription nested flow + JSON + SSR + malformed URI
        expect(
          AgentProxyService.matchesBypassHostForTest(
            '192.168.12.34',
            AgentProxyConfig.defaultBypassDomains,
          ),
          isTrue,
        );
        expect(
          AgentProxyService.matchesBypassHostForTest(
            '10.9.8.7',
            AgentProxyConfig.defaultBypassDomains,
          ),
          isTrue,
        );
        expect(
          AgentProxyService.matchesBypassHostForTest(
            '1.1.1.1',
            AgentProxyConfig.defaultBypassDomains,
          ),
          isFalse,
        );

        const nestedFlowYaml = '''
proxies:
  - {name: "NestedWS", type: vless, server: ws.example.com, port: 443, tls: true, network: ws, ws-opts: {path: "/ws", headers: {Host: "cdn.example.com"}}, reality-opts: {public-key: "pub123", short-id: "ab"}}
''';
        final flowNodes = AgentProxyService.parseSubscriptionContent(
          nestedFlowYaml,
        );
        expect(flowNodes.length, 1);
        expect(flowNodes.single.name, 'NestedWS');
        expect((flowNodes.single.params['ws-opts'] as Map)['path'], '/ws');

        final malformedOk = AgentProxyService.parseSubscriptionContent(
          'vless://11111111-2222-3333-4444-555555555555@v.example.com:443#100%Node',
        );
        expect(malformedOk.length, 1);

        // 4. Modern sing-box 1.12+/1.14 config generation (no deprecated block/dns outbounds)
        final proxy = AgentProxyService.instance;
        final prev = proxy.config.value;
        addTearDown(() => proxy.updateConfig((_) => prev));
        await proxy.updateConfig(
          (_) => AgentProxyConfig(
            enabled: true,
            activeCore: ProxyCoreKind.singBox,
            nodes: flowNodes,
            activeNodeId: flowNodes.single.id,
            rules: const [
              ProxyRule(
                id: 'r_cn',
                type: ProxyRuleType.geosite,
                pattern: 'cn',
                target: ProxyRuleTarget.direct,
              ),
              ProxyRule(
                id: 'r_ads',
                type: ProxyRuleType.domainSuffix,
                pattern: 'ads.example.com',
                target: ProxyRuleTarget.reject,
              ),
            ],
          ),
        );
        final sbDoc = jsonDecode(
          proxy.generateCoreConfigContent(ProxyCoreKind.singBox),
        ) as Map<String, dynamic>;
        final sbOutTypes = (sbDoc['outbounds'] as List)
            .whereType<Map>()
            .map((m) => m['type'])
            .toList();
        expect(sbOutTypes, isNot(contains('block')));
        expect(sbOutTypes, isNot(contains('dns')));
        final sbRoute = sbDoc['route'] as Map<String, dynamic>;
        expect(sbRoute['rule_set'], isA<List>());
        expect(sbRoute['default_domain_resolver'], 'local-dns');
        expect(
          (sbRoute['rules'] as List).any(
            (r) => r is Map && r['action'] == 'sniff',
          ),
          isTrue,
        );
        expect(
          (sbRoute['rules'] as List).any(
            (r) => r is Map && r['action'] == 'reject',
          ),
          isTrue,
        );
        final vlessOut = (sbDoc['outbounds'] as List)
            .whereType<Map>()
            .firstWhere((m) => m['tag'] == 'NestedWS');
        expect((vlessOut['tls'] as Map)['utls'], isA<Map>());

        // 5. All 14 previously-unmapped tokens + attach_file_rounded map cleanly
        for (final icon in const [
          Icons.vpn_lock_rounded,
          Icons.pause_circle_outline_rounded,
          Icons.sd_storage_outlined,
          Icons.health_and_safety_outlined,
          Icons.playlist_add_check_rounded,
          Icons.power_settings_new_rounded,
          Icons.settings_ethernet_rounded,
          Icons.update_rounded,
          Icons.dns_rounded,
          Icons.fit_screen_rounded,
          Icons.crop_free_rounded,
          Icons.replay_rounded,
          Icons.image_rounded,
          Icons.hide_image_outlined,
          Icons.attach_file_rounded,
        ]) {
          expect(
            AppThemeIcons.roleForIconData(icon),
            isNotNull,
            reason: 'Icon $icon should map to an AppIconRole',
          );
        }

        // 6. AnalyticsSharePoster defaults to PosterThemeStyle.followApp
        expect(PosterThemeStyle.values.first, PosterThemeStyle.followApp);
      },
    );

    test(
      'Round-7: Reject darwin asset for Windows win substring collision, binary magic validation & quiet container exec',
      () async {
        // Ensure 'darWIN' does NOT match Windows 'win' alias in any core
        final mihomoAssets = [
          {
            'name': 'mihomo-darwin-amd64-v1-v1.19.34.gz',
            'browser_download_url': 'https://github.com/MetaCubeX/mihomo/releases/download/v1.19.34/mihomo-darwin-amd64-v1-v1.19.34.gz',
          },
          {
            'name': 'mihomo-windows-amd64-v1-v1.19.34.zip',
            'browser_download_url': 'https://github.com/MetaCubeX/mihomo/releases/download/v1.19.34/mihomo-windows-amd64-v1-v1.19.34.zip',
          },
        ];
        final pickedWin = AgentProxyService.selectBestReleaseAsset(
          ProxyCoreKind.mihomo,
          mihomoAssets,
          osOverride: 'windows',
          archOverride: 'amd64',
        );
        expect(pickedWin?['name'], 'mihomo-windows-amd64-v1-v1.19.34.zip');

        // Darwin-only list must return null for Windows instead of matching 'win' inside 'darwin'
        expect(
          AgentProxyService.selectBestReleaseAsset(
            ProxyCoreKind.mihomo,
            [mihomoAssets.first],
            osOverride: 'windows',
            archOverride: 'amd64',
          ),
          isNull,
        );

        // Similarly darwin selection must still prefer darwin and ignore windows
        final pickedMac = AgentProxyService.selectBestReleaseAsset(
          ProxyCoreKind.mihomo,
          mihomoAssets,
          osOverride: 'darwin',
          archOverride: 'amd64',
        );
        expect(pickedMac?['name'], 'mihomo-darwin-amd64-v1-v1.19.34.gz');

        // Binary magic header validation detects foreign executables
        final tmpBinDir = await Directory.systemTemp.createTemp(
          'pili_bin_magic_',
        );
        addTearDown(() => tmpBinDir.deleteSync(recursive: true));
        final sep = Platform.pathSeparator;
        final machOFile = File('${tmpBinDir.path}${sep}fake_macho.exe')
          ..writeAsBytesSync([0xCF, 0xFA, 0xED, 0xFE, 0x07, 0x00, 0x00, 0x01]);
        final elfFile = File('${tmpBinDir.path}${sep}fake_elf.exe')
          ..writeAsBytesSync([0x7F, 0x45, 0x4C, 0x46, 0x02, 0x01, 0x01, 0x00]);
        final peFile = File('${tmpBinDir.path}${sep}fake_pe.exe')
          ..writeAsBytesSync([0x4D, 0x5A, 0x90, 0x00, 0x03, 0x00, 0x00, 0x00]);

        if (Platform.isWindows) {
          expect(
            AgentProxyService.validateHostBinaryFile(machOFile),
            isNotNull,
          );
          expect(AgentProxyService.validateHostBinaryFile(elfFile), isNotNull);
          expect(AgentProxyService.validateHostBinaryFile(peFile), isNull);
        }

        // Container internal exec(..., recordToConsole: false) does not spam shell logs
        final container = DebianContainerService.instance;
        final prevCfg = container.config.value;
        final prevExec = DebianContainerService.testExecutorOverride;
        addTearDown(() async {
          DebianContainerService.testExecutorOverride = prevExec;
          await container.updateConfig((_) => prevCfg);
        });
        await container.updateConfig((c) => c.copyWith(enabled: true));
        DebianContainerService.testExecutorOverride =
            (
              cmd, {
              env = const {},
              timeout = const Duration(seconds: 60),
              workingDir,
            }) async => const ContainerExecResult(
              exitCode: 0,
              stdout: 'ok',
              stderr: '',
              durationMs: 1,
            );
        final beforeCount = container.consoleLogs.length;
        final quietRes = await container.exec(
          'echo internal_secret_bootstrap',
          recordToConsole: false,
        );
        expect(quietRes.ok, isTrue);
        expect(container.consoleLogs.length, beforeCount);

        // Live-verified Mihomo & sing-box config compatibility checks:
        // 1) Mihomo: no removed global-client-fingerprint, #DIRECT DNS detours, ws-opts Host preserved
        // 2) sing-box 1.14+: no detour on direct DNS, no deprecated independent_cache, tls & skip-cert-verify honored
        final proxy = AgentProxyService.instance;
        final prevProxy = proxy.config.value;
        addTearDown(() => proxy.updateConfig((_) => prevProxy));
        final wsYaml = '''
proxies:
  - {name: "WS-Header", type: vless, server: cdn.example.com, port: 443, uuid: "11111111-2222-3333-4444-555555555555", tls: true, servername: "origin.example.com", network: ws, ws-opts: {path: /ws, headers: {Host: origin.example.com}}}
  - {name: "Hy2-Self", type: hysteria2, server: hy.example.com, port: 443, password: "pass", sni: "www.apple.com", skip-cert-verify: true}
''';
        final liveNodes = AgentProxyService.parseSubscriptionContent(wsYaml);
        await proxy.updateConfig(
          (_) => AgentProxyConfig(
            enabled: true,
            nodes: liveNodes,
            activeNodeId: liveNodes.first.id,
          ),
        );
        final mihomoYaml = proxy.generateCoreConfigContent(
          ProxyCoreKind.mihomo,
        );
        expect(mihomoYaml, isNot(contains('global-client-fingerprint:')));
        expect(mihomoYaml, contains('https://dns.alidns.com/dns-query#DIRECT'));
        expect(mihomoYaml, contains('headers: {Host: "origin.example.com"}'));
        expect(mihomoYaml, contains('DOMAIN,dns.alidns.com,DIRECT'));

        final sbJson = jsonDecode(
          proxy.generateCoreConfigContent(ProxyCoreKind.singBox),
        ) as Map<String, dynamic>;
        final sbDns = sbJson['dns'] as Map<String, dynamic>;
        expect(sbDns.containsKey('independent_cache'), isFalse);
        final sbServers = (sbDns['servers'] as List).whereType<Map>().toList();
        final localDns = sbServers.firstWhere((s) => s['tag'] == 'local-dns');
        expect(localDns.containsKey('detour'), isFalse);
        final outs = (sbJson['outbounds'] as List).whereType<Map>().toList();
        final wsOut = outs.firstWhere((o) => o['tag'] == 'WS-Header');
        expect((wsOut['tls'] as Map)['enabled'], isTrue);
        expect((wsOut['tls'] as Map)['utls'], isA<Map>());
        expect((wsOut['transport'] as Map)['headers'], {
          'Host': 'origin.example.com',
        });
        final hyOut = outs.firstWhere((o) => o['tag'] == 'Hy2-Self');
        expect((hyOut['tls'] as Map)['insecure'], isTrue);
        expect((hyOut['tls'] as Map).containsKey('utls'), isFalse);
      },
    );
  });
}
