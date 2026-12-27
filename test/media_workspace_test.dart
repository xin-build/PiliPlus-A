import 'dart:ui' show DisplayFeature, DisplayFeatureState, DisplayFeatureType;

import 'package:PiliPlus/router/app_page.dart';
import 'package:PiliPlus/router/media_workspace.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  group('large-screen media workspace split', () {
    test(
      'keeps phone layouts single pane and allocates a 3:1 tablet split',
      () {
        const phone = MediaQueryData(size: Size(430, 932));
        expect(workspaceSplit(phone, .25), isNull);

        const tablet = MediaQueryData(size: Size(1200, 900));
        final split = workspaceSplit(tablet, .25)!;
        expect(split.left, 300);
        expect(split.right, 301);
        expect(split.hinged, isFalse);
        expect(split.right - split.left, 1);
      },
    );

    test('clamps dragged ratios and keeps usable columns', () {
      const mq = MediaQueryData(size: Size(1000, 720));
      final left = workspaceSplit(mq, -2)!;
      final right = workspaceSplit(mq, 2)!;
      expect(left.left, 300);
      expect(right.left, 600);
      expect(mq.size.width - right.right, 399);
    });

    test('fold hinge is the fixed split and leaves both panes outside it', () {
      const mq = MediaQueryData(
        size: Size(1200, 900),
        displayFeatures: [
          DisplayFeature(
            bounds: Rect.fromLTRB(590, 0, 610, 900),
            type: DisplayFeatureType.hinge,
            state: DisplayFeatureState.unknown,
          ),
        ],
      );
      final split = workspaceSplit(mq, .25)!;
      expect(split, (left: 590.0, right: 610.0, hinged: true));
    });

    testWidgets('right-hand route is transparent and preserves the live feed', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1200, 900);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        GetMaterialApp(
          initialRoute: '/',
          onInit: () => Get.addPages([
            GetPage(name: '/', page: () => const _Feed()),
            GetPage(name: '/videoV', page: () => const _Media()),
          ]),
          onGenerateRoute: (settings) =>
              AppGetPageRoute.generate(settings, mobile: true),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Open media'));
      await tester.pumpAndSettle();
      expect(find.text('feed remains mounted'), findsOneWidget);
      expect(find.text('right media'), findsOneWidget);
      final feedRect = tester.getRect(find.text('feed remains mounted'));
      final mediaRect = tester.getRect(find.text('right media'));
      expect(feedRect.center.dx, lessThan(300));
      expect(mediaRect.left, greaterThanOrEqualTo(300));
      final feed = tester.element(find.text('feed remains mounted'));
      await tester.tap(find.text('Count 0'));
      await tester.pump();
      expect(find.text('Count 1'), findsOneWidget);
      await tester.dragFrom(const Offset(301, 450), const Offset(160, 0));
      await tester.pumpAndSettle();
      expect(tester.getSize(find.byType(_Feed)).width, greaterThan(360));
      await tester.tap(find.byTooltip('折叠左侧'));
      await tester.pumpAndSettle();
      expect(find.text('Count 1'), findsNothing);
      await tester.tap(find.byTooltip('显示左侧'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('收起到后台'));
      await tester.pumpAndSettle();
      expect(tester.getSize(find.byType(_Feed)).width, 1200);
      expect(find.text('right media'), findsNothing);
      await tester.tap(find.byTooltip('恢复右侧'));
      await tester.pumpAndSettle();
      expect(find.text('right media'), findsOneWidget);
      final splitWidth = tester.getSize(find.byType(_Feed)).width;
      await tester.tap(find.byTooltip('关闭右侧'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text('right media'), findsOneWidget);
      expect(tester.getSize(find.byType(_Feed)).width, splitWidth);
      await tester.pumpAndSettle();
      expect(find.text('right media'), findsNothing);
      expect(find.text('Count 1'), findsOneWidget);
      expect(tester.getSize(find.byType(_Feed)).width, 1200);
      expect(tester.element(find.text('feed remains mounted')), same(feed));
      expect(tester.takeException(), isNull);
    });
  });
}

class _Feed extends StatefulWidget {
  const _Feed();
  @override
  State<_Feed> createState() => _FeedState();
}

class _FeedState extends State<_Feed> {
  int taps = 0;
  @override
  Widget build(BuildContext context) => Scaffold(
    body: Column(
      children: [
        const Text('feed remains mounted'),
        TextButton(
          onPressed: () => setState(() => taps++),
          child: Text('Count $taps'),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pushNamed('/videoV'),
          child: const Text('Open media'),
        ),
      ],
    ),
  );
}

class _Media extends StatelessWidget {
  const _Media();
  @override
  Widget build(BuildContext context) => Scaffold(
    body: Center(
      child: Text(
        'right media',
        style: Theme.of(context).textTheme.bodyLarge,
      ),
    ),
  );
}
