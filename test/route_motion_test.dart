import 'dart:typed_data';

import 'package:PiliPlus/common/widgets/motion_widgets.dart';
import 'package:PiliPlus/router/app_page.dart';
import 'package:PiliPlus/utils/motion_utils.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hive_ce/hive.dart';
import 'package:material_ui/material_ui.dart';

const _page = ColoredBox(key: ValueKey('detail'), color: Colors.blue);
final _detail = find.byKey(_page.key!);

Future<NavigatorState> _start(
  WidgetTester tester, {
  Transition transition = Transition.native,
  bool disable = false,
  Widget detailPage = _page,
}) async {
  await tester.pumpWidget(
    GetMaterialApp(
      defaultTransition: transition,
      initialRoute: '/',
      onInit: () => Get.addPages([
        GetPage(
          name: '/',
          page: () => const ColoredBox(color: Colors.white),
        ),
        GetPage(name: '/detail', page: () => detailPage),
      ]),
      onGenerateRoute: AppGetPageRoute.generate,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(disableAnimations: disable),
        child: child!,
      ),
    ),
  );
  await tester.pumpAndSettle();
  return Get.key.currentState!;
}

class _PaintProbe extends CustomPainter {
  int count = 0;
  @override
  void paint(Canvas canvas, Size size) {
    count++;
  }

  @override
  bool shouldRepaint(_PaintProbe oldDelegate) => oldDelegate != this;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    GStorage.setting = await Hive.openBox('route_motion', bytes: Uint8List(0));
  });
  tearDownAll(Hive.close);
  tearDown(() async {
    Get.reset();
    await GStorage.setting.clear();
  });

  testWidgets('panel moves without repainting static contents', (tester) async {
    final animation = AnimationController(
      vsync: tester,
      duration: const Duration(milliseconds: 220),
    );
    addTearDown(animation.dispose);
    final painter = _PaintProbe();
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(),
        child: PanelEntrance(
          animation: animation,
          travel: const Offset(26, 0),
          curve: Curves.easeOut,
          child: CustomPaint(painter: painter, child: _page),
        ),
      ),
    );
    final start = tester.getTopLeft(_detail);
    animation.forward();
    await tester.pump();
    final before = painter.count;
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(tester.getTopLeft(_detail).dx, lessThan(start.dx));
    expect(painter.count - before, 0);
    animation.stop();
  });

  testWidgets('route motion reuses static page paint', (tester) async {
    final painter = _PaintProbe();
    final page = CustomPaint(
      key: const ValueKey('painted-detail'),
      painter: painter,
      size: const Size(120, 120),
    );
    final nav = await _start(tester, detailPage: page);
    nav.pushNamed('/detail');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 24));
    final paints = painter.count;
    expect(paints, greaterThan(0));
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(painter.count, paints);
    nav.pop();
    await tester.pumpAndSettle();
  });

  testWidgets('finishing list entry keeps its original element', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MediaQuery(
        data: MediaQueryData(),
        child: MotionFadeSlideItem(child: _page),
      ),
    );
    final element = tester.element(_detail);
    await tester.pumpAndSettle();
    expect(tester.element(_detail), same(element));
  });

  for (final style in MotionRouteStyle.values) {
    testWidgets('named $style has visible forward and reverse frames', (
      tester,
    ) async {
      await GStorage.setting.put(SettingBoxKey.motionRouteStyle, style.index);
      final nav = await _start(tester);
      nav.pushNamed('/detail');
      await tester.pump();
      await tester.pump(AppMotion.routeDuration ~/ 6);
      final entering = tester.getRect(_detail);
      await tester.pumpAndSettle();
      final rest = tester.getRect(_detail);
      expect(entering, isNot(rest));
      final element = tester.element(_detail);
      nav.pop();
      await tester.pump();
      expect(tester.getRect(_detail), rest);
      await tester.pump(AppMotion.reverseRouteDuration ~/ 2);
      expect(tester.element(_detail), same(element));
      expect(tester.getRect(_detail), isNot(rest));
      await tester.pumpAndSettle();
      expect(_detail, findsNothing);
    });
  }

  testWidgets('direct Get-style page pushes use the shared transition', (
    tester,
  ) async {
    final nav = await _start(tester);
    pushPage<void>(_page, routeName: '/direct');
    await tester.pump();
    await tester.pump(AppMotion.routeDuration ~/ 5);
    final entering = tester.getRect(_detail);
    await tester.pumpAndSettle();
    expect(entering, isNot(tester.getRect(_detail)));
    nav.pop();
    await tester.pumpAndSettle();
    expect(_detail, findsNothing);
  });

  testWidgets('explicit no-transition preference remains immediate', (
    tester,
  ) async {
    final nav = await _start(tester, transition: Transition.noTransition);
    nav.pushNamed('/detail');
    await tester.pump();
    final full = tester.getRect(_detail);
    await tester.pump(const Duration(milliseconds: 30));
    expect(tester.getRect(_detail), full);
    nav.pop();
    await tester.pump();
    expect(_detail, findsNothing);
  });

  testWidgets('pop while entering does not teleport on the reversal frame', (
    tester,
  ) async {
    final nav = await _start(tester);
    nav.pushNamed('/detail');
    await tester.pump();
    await tester.pump(AppMotion.routeDuration ~/ 3);
    final before = tester.getRect(_detail);
    nav.pop();
    await tester.pump();
    expect(tester.getRect(_detail), before);
    await tester.pumpAndSettle();
    expect(_detail, findsNothing);
  });

  testWidgets(
    'edge commit continues from the drag, including vertical offset',
    (tester) async {
      final nav = await _start(tester);
      nav.pushNamed('/detail');
      await tester.pumpAndSettle();
      final gesture = await tester.startGesture(const Offset(2, 200));
      await gesture.moveBy(const Offset(32, 0));
      await tester.pump();
      await gesture.moveBy(const Offset(235, 65));
      await tester.pump();
      final dragged = tester.getRect(_detail);
      expect(dragged.left, greaterThan(1));
      await gesture.up();
      await tester.pump();
      expect(tester.getRect(_detail).left, closeTo(dragged.left, .1));
      expect(tester.getRect(_detail).top, closeTo(dragged.top, .1));
      await tester.pumpAndSettle();
      expect(_detail, findsNothing);
    },
  );
}
