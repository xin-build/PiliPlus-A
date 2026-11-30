import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:PiliPlus/common/widgets/multitask/multitask_overlay.dart';
import 'package:PiliPlus/models/common/setting_type.dart';
import 'package:PiliPlus/models/common/video/in_app_pip_position.dart';
import 'package:PiliPlus/pages/setting/models/experimental_settings.dart';
import 'package:PiliPlus/pages/setting/models/model.dart';
import 'package:PiliPlus/plugin/pl_player/controller.dart';
import 'package:PiliPlus/plugin/pl_player/models/play_status.dart';
import 'package:PiliPlus/plugin/pl_player/models/speed_lock_hint.dart';
import 'package:PiliPlus/plugin/pl_player/widgets/speed_lock_arrows.dart';
import 'package:PiliPlus/services/multitask_window_manager.dart';
import 'package:PiliPlus/utils/danmaku_merge/danmaku_normalizer.dart';
import 'package:PiliPlus/utils/danmaku_merge/pakku_clusterer.dart';
import 'package:PiliPlus/utils/danmaku_merge/pinyin_table.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:PiliPlus/utils/update.dart';
import 'package:dio/dio.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hive_ce/hive.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tempDir;

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('piliplus-issue2-test-');
    Hive.init(tempDir.path);
    GStorage.regAdapter();
    GStorage.setting = await Hive.openBox(
      'issue2_setting',
      bytes: Uint8List(0),
    );
    GStorage.video = await Hive.openBox(
      'issue2_video',
      bytes: Uint8List(0),
    );
    GStorage.localCache = await Hive.openBox(
      'issue2_localCache',
      bytes: Uint8List(0),
    );
    if (!Get.isRegistered<MultitaskWindowManager>()) {
      Get.put(MultitaskWindowManager(), permanent: true);
    }
  });

  setUp(() async {
    await GStorage.setting.clear();
    await GStorage.video.clear();
    await GStorage.localCache.clear();
    await GStorage.setting.put(SettingBoxKey.buvid, 'issue2-test-buvid');
    await GStorage.setting.put(SettingBoxKey.enableSwipeUpSpeedLock, true);
    Update.testFetcher = null;
    Update.testCurrentVersionLoader = null;
  });

  tearDown(() {
    PlPlayerController.instance?.dispose();
    MultitaskWindowManager.to
      ..closeAllMiniWindows()
      ..dockedTasks.clear()
      ..isDockExpanded.value = false;
    Update.testFetcher = null;
    Update.testCurrentVersionLoader = null;
  });

  tearDownAll(() async {
    await Hive.close();
    if (tempDir.existsSync()) {
      await tempDir.delete(recursive: true);
    }
  });

  Future<void> pumpUntil(WidgetTester tester, Future<void> future) async {
    bool done = false;
    // ignore: unawaited_futures
    future.whenComplete(() => done = true);
    for (int i = 0; i < 60 && !done; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(done, isTrue);
  }

  group('1. Update Check Manual & Release Dialog', () {
    testWidgets(
      'Update.checkUpdate(false) displays release dialog in debug/test mode and respects already-latest state',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1000, 720));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        Update.testCurrentVersionLoader = Future.value((
          version: '2.3.0',
          buildCode: 37,
          buildTime: 0,
        ));
        Update.testFetcher = (url) async => Response<dynamic>(
              requestOptions: RequestOptions(path: url),
              statusCode: 200,
              data: jsonEncode([
                {
                  'tag_name': 'v2.9.0',
                  'name': 'v2.9.0',
                  'draft': false,
                  'prerelease': false,
                  'body': 'Experimental Settings + Issue #2 features',
                  'html_url':
                      'https://github.com/xin-build/PiliPlus-A/releases/tag/v2.9.0',
                  'assets': [
                    {
                      'name': 'PiliPlus_windows_2.9.0+99_x64_portable.zip',
                      'browser_download_url': 'https://example.com/win.zip',
                    },
                  ],
                },
              ]),
            );

        await tester.pumpWidget(
          GetMaterialApp(
            theme: ThemeData.dark(useMaterial3: true),
            builder: FlutterSmartDialog.init(),
            home: const Scaffold(body: SizedBox.expand()),
          ),
        );
        await tester.pump();

        await pumpUntil(tester, Update.checkUpdate(false));
        await tester.pump(const Duration(milliseconds: 200));

        expect(find.text('🎉 发现新版本'), findsOneWidget);
        expect(find.textContaining('2.9.0'), findsWidgets);

        await pumpUntil(tester, SmartDialog.dismiss());

        // Same version should not open the new-version dialog again
        Update.testFetcher = (url) async => Response<dynamic>(
              requestOptions: RequestOptions(path: url),
              statusCode: 200,
              data: jsonEncode([
                {
                  'tag_name': 'v2.3.0',
                  'name': 'v2.3.0',
                  'draft': false,
                  'prerelease': false,
                  'body': 'Current',
                  'assets': [
                    {
                      'name': 'PiliPlus_windows_2.3.0+37_x64_portable.zip',
                      'browser_download_url': 'https://example.com/cur.zip',
                    },
                  ],
                },
              ]),
            );

        await pumpUntil(tester, Update.checkUpdate(false));
        await tester.pump(const Duration(milliseconds: 200));
        expect(find.text('🎉 发现新版本'), findsNothing);

        await pumpUntil(tester, SmartDialog.dismiss());
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(seconds: 3));
      },
    );
  });

  group('2. Settings Subdivision & Experimental Settings', () {
    test('SettingType.experimentalSetting registers structured sections and widens inAppPipScale 0.55..2.2', () async {
      expect(SettingType.experimentalSetting.title, '实验设置');

      final sections = experimentalSettings.whereType<SectionModel>().toList();
      expect(sections.map((s) => s.title), containsAll([
        '多任务与小窗模式',
        '播放手势与交互实验',
        'Pakku 风格弹幕智能合并',
        'AI 与前沿功能',
      ]));

      await GStorage.setting.put(SettingBoxKey.inAppPipScale, 0.3);
      expect(Pref.inAppPipScale, closeTo(0.55, 0.001));

      await GStorage.setting.put(SettingBoxKey.inAppPipScale, 2.8);
      expect(Pref.inAppPipScale, closeTo(2.2, 0.001));

      await GStorage.setting.put(SettingBoxKey.inAppPipScale, 1.85);
      expect(Pref.inAppPipScale, closeTo(1.85, 0.001));
    });

    testWidgets(
      'showInAppPipPositionDialog allows dragging preview frame, adjusting slider to 1.85x, and persists to MultitaskWindowManager',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1000, 720));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        int refreshCalls = 0;
        late BuildContext capturedCtx;

        await tester.pumpWidget(
          GetMaterialApp(
            theme: ThemeData.dark(useMaterial3: true),
            builder: FlutterSmartDialog.init(),
            home: Scaffold(
              body: Builder(
                builder: (context) {
                  capturedCtx = context;
                  return const SizedBox.expand();
                },
              ),
            ),
          ),
        );
        await tester.pump();

        final dialogFuture = showInAppPipPositionDialog(
          capturedCtx,
          () => refreshCalls++,
        );
        await tester.pump(const Duration(milliseconds: 200));

        expect(find.text('应用内画中画位置与大小'), findsOneWidget);
        expect(find.text('左上角'), findsOneWidget);
        expect(find.text('右下角'), findsOneWidget);

        // Drag preview box toward center-left -> selects rememberLast automatically
        final handleIcon = find.byIcon(Icons.open_with_rounded);
        expect(handleIcon, findsOneWidget);
        await tester.drag(handleIcon, const Offset(-120, -45));
        await tester.pump(const Duration(milliseconds: 100));

        // Adjust slider max range (verify min=0.55 & max=2.2)
        final slider = tester.widget<Slider>(find.byType(Slider));
        expect(slider.min, closeTo(0.55, 0.001));
        expect(slider.max, closeTo(2.2, 0.001));
        slider.onChanged?.call(1.85);
        await tester.pump(const Duration(milliseconds: 100));
        expect(find.text('185%'), findsWidgets);

        await tester.tap(find.text('保存'));
        await pumpUntil(tester, dialogFuture);

        expect(refreshCalls, 1);
        expect(Pref.inAppPipPosition, InAppPipPosition.rememberLast);
        expect(Pref.inAppPipScale, closeTo(1.85, 0.01));
        expect(MultitaskWindowManager.to.inAppPipScale.value, closeTo(1.85, 0.01));

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(seconds: 3));
      },
    );

    testWidgets(
      'enableMultitaskDock toggle hides & restores _EdgeDockTrigger cleanly',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1000, 700));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final mgr = MultitaskWindowManager.to
          ..setDockTriggerEnabled(true);

        await tester.pumpWidget(
          GetMaterialApp(
            theme: ThemeData.dark(useMaterial3: true),
            builder: FlutterSmartDialog.init(
              builder: (_, child) => Stack(
                fit: StackFit.expand,
                children: [
                  child!,
                  const MultitaskOverlayLayer(),
                ],
              ),
            ),
            home: const Scaffold(body: SizedBox.expand()),
          ),
        );
        await tester.pump(const Duration(milliseconds: 100));
        expect(
          find.byKey(const Key('multitask_dock_trigger')),
          findsOneWidget,
        );

        mgr.setDockTriggerEnabled(false);
        await tester.pump(const Duration(milliseconds: 100));
        expect(
          find.byKey(const Key('multitask_dock_trigger')),
          findsNothing,
        );

        mgr.setDockTriggerEnabled(true);
        await tester.pump(const Duration(milliseconds: 100));
        expect(
          find.byKey(const Key('multitask_dock_trigger')),
          findsOneWidget,
        );

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(seconds: 3));
      },
    );
  });

  group('3. In-App PiP Bottom-Right Expand, Free Move, Wheel Zoom & Auto Fallback', () {
    testWidgets(
      'Bottom-right docked In-App PiP expands freely via bottom-right & top-left handles, moves 1:1 over video body, zooms on scroll wheel, and supports auto fallback',
      (tester) async {
        const vp = Size(1000, 700);
        await tester.binding.setSurfaceSize(vp);
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final mgr = MultitaskWindowManager.to;
        await mgr.setInAppPipPositionPreset(
          InAppPipPosition.bottomRight,
          viewportSize: vp,
        );
        await mgr.setInAppPipScale(1.0, viewportSize: vp);

        await tester.pumpWidget(
          GetMaterialApp(
            theme: ThemeData.dark(useMaterial3: true),
            builder: FlutterSmartDialog.init(
              builder: (_, child) => Stack(
                fit: StackFit.expand,
                children: [
                  child!,
                  const MultitaskOverlayLayer(),
                ],
              ),
            ),
            home: const Scaffold(body: SizedBox.expand()),
          ),
        );
        await tester.pump(const Duration(milliseconds: 100));

        // Verify triggerPipWithAutoFallback creates an In-App Video PiP when autoFallbackPip is enabled
        final pl = PlPlayerController.getInstance()
          ..playerStatus = PlayerStatus.playing;
        await GStorage.setting.put(SettingBoxKey.autoFallbackPip, true);
        await mgr.triggerPipWithAutoFallback(
          playerController: pl,
          title: '自适应回退画中画测试',
          subtitle: 'LIVE / UGC',
          viewportSize: vp,
        );
        await tester.pump(const Duration(milliseconds: 150));

        final pipWin = mgr.miniWindows.firstWhere((w) => w.isVideoPip);
        final pipFinder = find.byKey(Key('in_app_pip_${pipWin.id}'));
        expect(pipFinder, findsOneWidget);

        final initialRect = tester.getRect(pipFinder);
        expect(initialRect.right, greaterThan(900));
        expect(initialRect.bottom, greaterThan(600));

        // Regression test: dragging bottom-right corner outward EVEN while parked at bottomRight expands leftward+upward!
        final brHandlePoint = initialRect.bottomRight - const Offset(5, 5);
        await tester.dragFrom(brHandlePoint, const Offset(90, 50));
        await tester.pump(const Duration(milliseconds: 120));

        final afterBrExpand = tester.getRect(pipFinder);
        expect(afterBrExpand.width, greaterThan(initialRect.width + 65));

        // Dragging top-left corner inward expands further cleanly
        final tlHandlePoint = afterBrExpand.topLeft + const Offset(5, 5);
        await tester.dragFrom(tlHandlePoint, const Offset(-60, -34));
        await tester.pump(const Duration(milliseconds: 120));
        final afterTlExpand = tester.getRect(pipFinder);
        expect(afterTlExpand.width, greaterThan(afterBrExpand.width + 40));

        // Drag video surface body toward top-left -> 1:1 movement with zero corner snapback
        await tester.dragFrom(afterTlExpand.center, const Offset(-320, -240));
        await tester.pump(const Duration(milliseconds: 120));
        final afterMove = tester.getRect(pipFinder);
        expect(afterMove.left, lessThan(afterTlExpand.left - 250));
        expect(afterMove.top, lessThan(afterTlExpand.top - 180));
        expect(Pref.inAppPipPosition, InAppPipPosition.rememberLast);

        // Mouse wheel scroll up zooms size up cleanly
        final widthBeforeWheel = afterMove.width;
        final pointer = TestPointer(7, PointerDeviceKind.mouse);
        await tester.sendEventToBinding(pointer.hover(afterMove.center));
        await tester.sendEventToBinding(pointer.scroll(const Offset(0, -160)));
        await tester.pump(const Duration(milliseconds: 120));
        final afterWheel = tester.getRect(pipFinder);
        expect(afterWheel.width, greaterThan(widthBeforeWheel + 10));

        expect(tester.takeException(), isNull);
        mgr.closeAllMiniWindows();
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(seconds: 4));
      },
    );
  });

  group('4. Issue #2 Item 1 - Pakku Danmaku Smart Merging & Isolate Offload', () {
    test('DanmakuNormalizer folds punctuation, repeats, Traditional Chinese, and mood particles', () {
      expect(
        DanmakuNormalizer.normalize('前方高能！'),
        DanmakuNormalizer.normalize('前方高能啊'),
      );
      expect(
        DanmakuNormalizer.normalize('前方高能~~~'),
        DanmakuNormalizer.normalize('前方高能'),
      );
      expect(
        DanmakuNormalizer.normalize('哈哈哈哈哈'),
        DanmakuNormalizer.normalize('哈哈哈'),
      );
      expect(
        DanmakuNormalizer.normalize('這個會對嗎？'),
        DanmakuNormalizer.normalize('这个会对吗'),
      );
    });

    test('PakkuDanmakuMerger merges phonetic homophones (确实/雀食), enforces window expiration, and preserves self/mode-7 danmaku', () {
      final clusters = PakkuDanmakuMerger.mergeBatchSync(
        const [
          DanmakuMergeInput(id: 1, progressMs: 1000, mode: 1, content: '前方高能！'),
          DanmakuMergeInput(id: 2, progressMs: 2500, mode: 1, content: '前方高能啊'),
          DanmakuMergeInput(id: 3, progressMs: 4000, mode: 1, content: '前方高能~~'),
          DanmakuMergeInput(id: 4, progressMs: 5000, mode: 1, content: '确实'),
          DanmakuMergeInput(id: 5, progressMs: 6500, mode: 1, content: '雀食'),
          DanmakuMergeInput(
            id: 6,
            progressMs: 7000,
            mode: 1,
            content: '前方高能',
            isSelf: true,
          ),
          DanmakuMergeInput(id: 7, progressMs: 7500, mode: 7, content: '前方高能'),
          DanmakuMergeInput(id: 8, progressMs: 25000, mode: 1, content: '前方高能'),
        ],
        const DanmakuMergeConfig(
          smartMerge: true,
          windowMs: 20000,
          sensitivity: 1,
          enablePinyin: true,
        ),
      );

      final gaoneng1 = clusters.firstWhere((c) => c.representativeId == 1);
      final phonetic = clusters.firstWhere((c) => c.representativeId == 4);
      final selfDm = clusters.firstWhere((c) => c.representativeId == 6);
      final seniorDm = clusters.firstWhere((c) => c.representativeId == 7);
      final gaonengWindowExpired =
          clusters.firstWhere((c) => c.representativeId == 8);

      expect(gaoneng1.count, 3);
      expect(phonetic.count, 2);
      expect(selfDm.count, 1);
      expect(seniorDm.count, 1);
      expect(gaonengWindowExpired.count, 1);

      // Strict sensitivity=0 / enablePinyin=false separates phonetic variants
      final strictClusters = PakkuDanmakuMerger.mergeBatchSync(
        const [
          DanmakuMergeInput(id: 1, progressMs: 1000, mode: 1, content: '确实'),
          DanmakuMergeInput(id: 2, progressMs: 2000, mode: 1, content: '雀食'),
        ],
        const DanmakuMergeConfig(
          smartMerge: true,
          windowMs: 20000,
          sensitivity: 0,
          enablePinyin: false,
        ),
      );
      expect(strictClusters.length, 2);
    });

    test('PakkuDanmakuMerger offloads >=160 danmaku batches to Worker Isolate and LiveDanmakuWindowTracker deduplicates streams', () async {
      final largeBatch = List<DanmakuMergeInput>.generate(
        220,
        (i) => DanmakuMergeInput(
          id: i,
          progressMs: 1000 + (i ~/ 20) * 500,
          mode: 1,
          content: i.isEven ? '哈哈哈哈哈！' : '哈哈~~',
        ),
      );

      final clusters = await PakkuDanmakuMerger.mergeBatch(
        largeBatch,
        const DanmakuMergeConfig(
          smartMerge: true,
          windowMs: 20000,
          sensitivity: 1,
        ),
      );
      expect(clusters.length, 1);
      expect(clusters.single.count, 220);
      expect(PinyinTable.toPhoneticKey('确实'), PinyinTable.toPhoneticKey('雀食'));

      final liveTracker = LiveDanmakuWindowTracker();
      expect(liveTracker.shouldMergeIncoming('哈哈哈哈哈！'), isFalse);
      expect(liveTracker.shouldMergeIncoming('哈哈~~~'), isTrue);
      expect(liveTracker.shouldMergeIncoming('完全不同的新弹幕'), isFalse);
    });
  });

  group('5. Issue #2 Item 2 - Swipe-Up Long-Press Speed Lock & HUD', () {
    test('PlPlayerController swipe-up progress, hysteresis, lockLongPressSpeed, unlockSpeed & live bypass', () async {
      final ctr = PlPlayerController.getInstance()
        ..playerStatus = PlayerStatus.playing;

      expect(ctr.isSpeedLocked.value, isFalse);
      expect(ctr.speedLockHintState.phase, SpeedLockPhase.inactive);

      await ctr.setLongPressStatus(true);
      expect(ctr.longPressStatus.value, isTrue);
      expect(ctr.playbackSpeed, 3.0);
      expect(ctr.speedLockHintState.phase, SpeedLockPhase.swipingUp);

      ctr.updateSwipeUpLockProgress(-26.0);
      expect(ctr.swipeUpLockProgress.value, closeTo(0.5, 0.02));
      expect(ctr.isSwipeUpReadyToLock.value, isFalse);

      // Cross threshold (>=52px upward) -> readyToLock
      ctr.updateSwipeUpLockProgress(-60.0);
      expect(ctr.isSwipeUpReadyToLock.value, isTrue);
      expect(ctr.swipeUpLockProgress.value, 1.0);
      expect(ctr.speedLockHintState.phase, SpeedLockPhase.readyToLock);

      // Small downward jitter to -40 stays locked-ready due to hysteresis
      ctr.updateSwipeUpLockProgress(-40.0);
      expect(ctr.isSwipeUpReadyToLock.value, isTrue);

      // Large downward pull drops ready flag
      ctr.updateSwipeUpLockProgress(-10.0);
      expect(ctr.isSwipeUpReadyToLock.value, isFalse);

      // Lock again cleanly
      ctr.updateSwipeUpLockProgress(-58.0);
      expect(ctr.isSwipeUpReadyToLock.value, isTrue);
      await ctr.lockLongPressSpeed();
      expect(ctr.isSpeedLocked.value, isTrue);
      expect(ctr.longPressStatus.value, isFalse);
      expect(ctr.playbackSpeed, 3.0);
      expect(ctr.speedLockHintState.phase, SpeedLockPhase.locked);

      // Unlock restores baseline speed (1.0)
      await ctr.unlockSpeed();
      expect(ctr.isSpeedLocked.value, isFalse);
      expect(ctr.playbackSpeed, 1.0);
      expect(ctr.speedLockHintState.phase, SpeedLockPhase.inactive);

      // Live stream refuses swipe-up speed lock
      ctr
        ..isLive = true
        ..updateSwipeUpLockProgress(-60.0);
      await ctr.lockLongPressSpeed();
      expect(ctr.isSpeedLocked.value, isFalse);
    });

    testWidgets(
      'SpeedLockOverlay renders swipingUp, readyToLock & locked states cleanly and invokes onUnlock on tap',
      (tester) async {
        bool unlocked = false;
        final notifier = ValueNotifier<SpeedLockHintState>(
          const SpeedLockHintState(
            phase: SpeedLockPhase.swipingUp,
            speed: 3.0,
            progress: 0.45,
          ),
        );
        addTearDown(notifier.dispose);

        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData.dark(useMaterial3: true),
            home: Scaffold(
              body: Center(
                child: ValueListenableBuilder<SpeedLockHintState>(
                  valueListenable: notifier,
                  builder: (_, state, _) => SpeedLockOverlay(
                    state: state,
                    onUnlock: () => unlocked = true,
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        expect(find.text('上滑锁定 3.0X'), findsOneWidget);

        notifier.value = const SpeedLockHintState(
          phase: SpeedLockPhase.readyToLock,
          speed: 3.0,
          progress: 1.0,
        );
        await tester.pump();
        expect(find.text('松手锁定 3.0X 倍速'), findsOneWidget);

        notifier.value = const SpeedLockHintState(
          phase: SpeedLockPhase.locked,
          speed: 3.0,
          progress: 1.0,
        );
        await tester.pump();
        expect(find.text('3.0X 已锁定 · 点击恢复'), findsOneWidget);

        await tester.tap(find.text('3.0X 已锁定 · 点击恢复'));
        await tester.pump();
        expect(unlocked, isTrue);

        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  });
}
