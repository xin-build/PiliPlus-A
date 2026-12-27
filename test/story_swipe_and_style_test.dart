import 'dart:typed_data';

import 'package:PiliPlus/models/common/theme/ui_design_style.dart';
import 'package:PiliPlus/models_new/story/story_models.dart';
import 'package:PiliPlus/pages/story/controller.dart';
import 'package:PiliPlus/pages/story/view.dart';
import 'package:PiliPlus/utils/design_style.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hive_ce/hive.dart';
import 'package:material_ui/material_ui.dart';

StoryController _makeController({bool enablePlayer = false}) {
  return StoryController(
    enablePlayer: enablePlayer,
    initialItems: [
      StoryItem(
        aid: 9101,
        cid: 9201,
        bvid: 'BV1storyA',
        title: '第一条短视频测试',
        ownerName: '创作者A',
        ownerMid: 101,
        width: 720,
        height: 1280,
        duration: 40,
        like: 100,
        reply: 12,
      ),
      StoryItem(
        aid: 9102,
        cid: 9202,
        bvid: 'BV1storyB',
        title: '第二条横屏视频测试',
        ownerName: '创作者B',
        ownerMid: 102,
        width: 1920,
        height: 1080,
        duration: 120,
        like: 250,
        reply: 30,
      ),
      StoryItem(
        aid: 9103,
        cid: 9203,
        bvid: 'BV1storyC',
        title: '第三条短视频测试',
        ownerName: '创作者C',
        ownerMid: 103,
        width: 720,
        height: 1280,
        duration: 55,
        like: 42,
        reply: 4,
      ),
    ],
  );
}

ThemeData _buildStyledTheme(UiDesignStyle style, Brightness brightness) {
  final isDark = brightness == Brightness.dark;
  final cs = ColorScheme.fromSeed(
    seedColor: const Color(0xFFFB7299),
    brightness: brightness,
  );
  final tokens = AppDesignTokens.fromStyle(
    style: style,
    colorScheme: cs,
    isDark: isDark,
  );
  return ThemeData(
    useMaterial3: true,
    brightness: brightness,
    colorScheme: cs,
    scaffoldBackgroundColor: tokens.canvasColor,
    extensions: [tokens],
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    GStorage.setting = await Hive.openBox('setting', bytes: Uint8List(0));
    GStorage.video = await Hive.openBox('video', bytes: Uint8List(0));
    GStorage.localCache = await Hive.openBox('localCache', bytes: Uint8List(0));
    GStorage.historyWord = await Hive.openBox('historyWord', bytes: Uint8List(0));
  });

  tearDownAll(() async {
    await Hive.close();
  });

  tearDown(Get.reset);

  group('resolveStorySnapTargetPage', () {
    test('upward drag from page 0 never snaps back between 50% and 84%', () {
      expect(
        resolveStorySnapTargetPage(
          currentPage: 0.10,
          originPage: 0.0,
          velocity: 0.0,
        ),
        0.0,
      );
      expect(
        resolveStorySnapTargetPage(
          currentPage: 0.15,
          originPage: 0.0,
          velocity: 0.0,
        ),
        0.0,
      );
      for (final p in const [0.17, 0.30, 0.45, 0.50, 0.55, 0.70, 0.83, 0.90]) {
        expect(
          resolveStorySnapTargetPage(
            currentPage: p,
            originPage: 0.0,
            velocity: 0.0,
          ),
          1.0,
          reason: 'page $p from origin 0.0 should commit to 1.0',
        );
      }
    });

    test('downward drag from page 1 never snaps forward between 16% and 50%', () {
      expect(
        resolveStorySnapTargetPage(
          currentPage: 0.90,
          originPage: 1.0,
          velocity: 0.0,
        ),
        1.0,
      );
      expect(
        resolveStorySnapTargetPage(
          currentPage: 0.85,
          originPage: 1.0,
          velocity: 0.0,
        ),
        1.0,
      );
      for (final p in const [0.83, 0.70, 0.55, 0.50, 0.45, 0.25, 0.10]) {
        expect(
          resolveStorySnapTargetPage(
            currentPage: p,
            originPage: 1.0,
            velocity: 0.0,
          ),
          0.0,
          reason: 'page $p from origin 1.0 should commit to 0.0',
        );
      }
    });

    test('respects strong flings and falls back cleanly without origin', () {
      // Intentional flick-back after crossing 50%.
      expect(
        resolveStorySnapTargetPage(
          currentPage: 0.60,
          originPage: 0.0,
          velocity: -300.0,
        ),
        0.0,
      );
      // Intentional upward fling.
      expect(
        resolveStorySnapTargetPage(
          currentPage: 0.08,
          originPage: 0.0,
          velocity: 260.0,
        ),
        1.0,
      );
      // Multi-page drag or missing origin falls back to roundToDouble().
      expect(
        resolveStorySnapTargetPage(
          currentPage: 1.40,
          originPage: 0.0,
          velocity: 0.0,
        ),
        1.0,
      );
      expect(
        resolveStorySnapTargetPage(
          currentPage: 0.60,
          originPage: null,
          velocity: 0.0,
        ),
        1.0,
      );
    });
  });

  group('StoryPage swipe behavior & temp speed reset', () {
    testWidgets('dragging up 62% of stage height commits to page 1 (no snap-back)', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final ctr = _makeController();
      Get.put(ctr);

      await tester.pumpWidget(
        GetMaterialApp(
          theme: _buildStyledTheme(UiDesignStyle.fluent, Brightness.dark),
          builder: FlutterSmartDialog.init(),
          home: StoryPage(controller: ctr),
        ),
      );
      await tester.pump(const Duration(milliseconds: 200));

      final pageViewBox = tester.renderObject<RenderBox>(find.byType(PageView));
      final dragDistance = pageViewBox.size.height * 0.62;
      final center = tester.getCenter(find.byType(PageView));

      final gesture = await tester.startGesture(
        center,
        kind: PointerDeviceKind.touch,
      );
      // Slow multi-step drag so release velocity stays near 0.
      const steps = 12;
      for (var i = 1; i <= steps; i++) {
        await gesture.moveBy(Offset(0, -dragDistance / steps));
        await tester.pump(const Duration(milliseconds: 40));
      }
      await tester.pump(const Duration(milliseconds: 120));
      await gesture.up();
      await tester.pumpAndSettle();

      expect(ctr.currentIndex.value, 1);
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 100));
    });

    test('scrolling or changing page clears temporary 2x speed state', () {
      final ctr = _makeController()..onInit();
      addTearDown(ctr.onClose);
      ctr.startTempSpeed(2.0);
      expect(ctr.isTempSpeedActive.value, isTrue);
      expect(ctr.playbackSpeed.value, 2.0);

      ctr.setScrollingPage(true);
      expect(ctr.isTempSpeedActive.value, isFalse);
      expect(ctr.playbackSpeed.value, 1.0);

      ctr
        ..startTempSpeed(2.0)
        ..onPageChanged(1);
      expect(ctr.isTempSpeedActive.value, isFalse);
      expect(ctr.playbackSpeed.value, 1.0);
    });

    testWidgets('pull-back past 50% to 25% commits once on settle; downward drag 62% lands on page 0', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final ctr = _makeController();
      final seenIndices = <int>[];
      final worker = ever<int>(ctr.currentIndex, seenIndices.add);
      addTearDown(worker.dispose);
      Get.put(ctr);

      await tester.pumpWidget(
        GetMaterialApp(
          theme: _buildStyledTheme(UiDesignStyle.material, Brightness.dark),
          builder: FlutterSmartDialog.init(),
          home: StoryPage(controller: ctr),
        ),
      );
      await tester.pump(const Duration(milliseconds: 200));

      final box = tester.renderObject<RenderBox>(find.byType(PageView));
      final h = box.size.height;
      final center = tester.getCenter(find.byType(PageView));

      // Drag up to 60%, pull back to 25%, release slowly -> commits ONCE to page 1.
      final upBack = await tester.startGesture(center, kind: PointerDeviceKind.touch);
      for (var i = 1; i <= 10; i++) {
        await upBack.moveBy(Offset(0, -(h * 0.60) / 10));
        await tester.pump(const Duration(milliseconds: 30));
      }
      for (var i = 1; i <= 7; i++) {
        await upBack.moveBy(Offset(0, (h * 0.35) / 7));
        await tester.pump(const Duration(milliseconds: 30));
      }
      await tester.pump(const Duration(milliseconds: 120));
      await upBack.up();
      await tester.pumpAndSettle();

      expect(ctr.currentIndex.value, 1);
      expect(seenIndices, [1]);

      // Drag down 62% from page 1 -> commits cleanly to page 0.
      seenIndices.clear();
      final down = await tester.startGesture(center, kind: PointerDeviceKind.touch);
      for (var i = 1; i <= 12; i++) {
        await down.moveBy(Offset(0, (h * 0.62) / 12));
        await tester.pump(const Duration(milliseconds: 40));
      }
      await tester.pump(const Duration(milliseconds: 120));
      await down.up();
      await tester.pumpAndSettle();

      expect(ctr.currentIndex.value, 0);
      expect(seenIndices, [0]);
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 50));
    });
  });

  group('StoryPage AppDesign alignment', () {
    testWidgets('desktop chrome matches Material, Miuix, and Fluent in light and dark modes', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      for (final style in UiDesignStyle.values) {
        for (final brightness in Brightness.values) {
          final ctr = _makeController();
          Get.put(ctr);
          final theme = _buildStyledTheme(style, brightness);
          final expectedTokens = theme.extension<AppDesignTokens>()!;

          await tester.pumpWidget(
            GetMaterialApp(
              key: ValueKey('${style.name}_${brightness.name}'),
              theme: theme,
              builder: FlutterSmartDialog.init(),
              home: StoryPage(controller: ctr),
            ),
          );
          await tester.pump(const Duration(milliseconds: 200));

          final scaffold = tester.widget<Scaffold>(find.byType(Scaffold).first);
          expect(
            scaffold.backgroundColor,
            expectedTokens.canvasColor,
            reason: '${style.name}/${brightness.name} canvas mismatch',
          );

          final stageDecor = find.byWidgetPredicate(
            (w) =>
                w is DecoratedBox &&
                w.position == DecorationPosition.foreground &&
                w.decoration is ShapeDecoration,
          );
          expect(stageDecor, findsOneWidget);
          final shape =
              (tester.widget<DecoratedBox>(stageDecor).decoration
                      as ShapeDecoration)
                  .shape;
          if (style == UiDesignStyle.miuix) {
            expect(shape, isA<RoundedSuperellipseBorder>());
          } else {
            expect(shape, isA<RoundedRectangleBorder>());
            final r = (shape as RoundedRectangleBorder).borderRadius
                .resolve(TextDirection.ltr)
                .topLeft
                .x;
            expect(r, style == UiDesignStyle.fluent ? 8.0 : 16.0);
          }

          expect(
            tester.takeException(),
            isNull,
            reason: '${style.name}/${brightness.name} threw exception',
          );

          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pump(const Duration(milliseconds: 50));
          Get.reset();
        }
      }
    });

    testWidgets('mobile light mode keeps black video backdrop & narrow compactDock does not overflow', (
      tester,
    ) async {
      // Mobile light mode: black video backdrop under overlay.
      await tester.binding.setSurfaceSize(const Size(360, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final mobileCtr = _makeController();
      Get.put(mobileCtr);
      await tester.pumpWidget(
        GetMaterialApp(
          theme: _buildStyledTheme(UiDesignStyle.miuix, Brightness.light),
          builder: FlutterSmartDialog.init(),
          home: StoryPage(controller: mobileCtr),
        ),
      );
      await tester.pump(const Duration(milliseconds: 200));
      expect(
        find.byWidgetPredicate(
          (w) => w is ColoredBox && w.color == Colors.black,
        ),
        findsWidgets,
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 50));
      Get.reset();

      // Narrow desktop stage with right drawer open & long quality label.
      await tester.binding.setSurfaceSize(const Size(900, 520));
      final pcCtr = _makeController()
        ..isRightDrawerOpen.value = true
        ..rightDrawerTab.value = 1
        ..activeQualityLabel.value = '1080P 高码率';
      Get.put(pcCtr);
      await tester.pumpWidget(
        GetMaterialApp(
          theme: _buildStyledTheme(UiDesignStyle.fluent, Brightness.light),
          builder: FlutterSmartDialog.init(),
          home: StoryPage(controller: pcCtr),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 50));
      Get.reset();
    });
  });
}
