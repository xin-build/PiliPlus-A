import 'dart:io';
import 'dart:ui' show DisplayFeature, DisplayFeatureState, DisplayFeatureType;

import 'package:PiliPlus/ai_agent/container/container_models.dart';
import 'package:PiliPlus/ai_agent/container/debian_container_service.dart';
import 'package:PiliPlus/ai_agent/proxy/agent_proxy_service.dart';
import 'package:PiliPlus/common/widgets/expandable.dart';
import 'package:PiliPlus/models/common/search/search_type.dart';
import 'package:PiliPlus/pages/home/shortcuts_drawer.dart';
import 'package:PiliPlus/pages/video/widgets/adaptive_video_panes.dart';
import 'package:PiliPlus/services/multitask_window_manager.dart';
import 'package:PiliPlus/utils/mp4_muxer.dart';
import 'package:PiliPlus/utils/path_utils.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hive_ce/hive.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory scratch;
  setUpAll(() async {
    scratch = await Directory.systemTemp.createTemp('pili-adaptive-');
    appSupportDirPath = scratch.path;
    tmpDirPath = scratch.path;
    Hive.init(scratch.path);
    GStorage.setting = await Hive.openBox('settings', bytes: Uint8List(0));
    GStorage.localCache = await Hive.openBox('local', bytes: Uint8List(0));
  });
  tearDownAll(() async {
    await Hive.close();
    await scratch.delete(recursive: true);
  });
  tearDown(Get.reset);

  test('cover display, tablet ratios and non-finite inputs', () {
    VideoPaneLayout? panes(double w, double h, [double ratio = .72]) =>
        VideoPaneLayout.resolve(
          Size(w, h),
          EdgeInsets.zero,
          const [],
          fraction: ratio,
        );
    expect(panes(390, 844), isNull);
    expect(panes(double.infinity, 500), isNull);
    expect(panes(840, 390), isNull);
    final defaultSplit = panes(1440, 960)!;
    expect(defaultSplit.player.width / 1440, greaterThan(.68));
    expect(defaultSplit.player.width / 1440, lessThan(.75));
    expect(panes(1440, 960, .25)!.details.width, 1074);
    expect(panes(1440, 960, .75)!.player.width, 1074);
    expect(
      panes(600, 700, double.nan)!.details.width,
      greaterThanOrEqualTo(300),
    );
    expect(panes(980, 800, -4)!.player.width, greaterThanOrEqualTo(240));
  });
  test('book and tabletop postures avoid the hinge and the system insets', () {
    const size = Size(900, 840);
    const insets = EdgeInsets.fromLTRB(8, 30, 10, 28);
    final book = VideoPaneLayout.resolve(size, insets, const [
      DisplayFeature(
        bounds: Rect.fromLTWH(440, 0, 20, 840),
        type: DisplayFeatureType.hinge,
        state: DisplayFeatureState.postureFlat,
      ),
    ])!;
    expect(book.player, const Rect.fromLTRB(8, 30, 440, 812));
    expect(book.details.left, 460);
    expect(book.separated, isTrue);
    final desk = VideoPaneLayout.resolve(size, insets, const [
      DisplayFeature(
        bounds: Rect.fromLTWH(0, 400, 900, 0),
        type: DisplayFeatureType.fold,
        state: DisplayFeatureState.postureHalfOpened,
      ),
    ])!;
    expect(desk.axis, Axis.vertical);
    expect(desk.player.bottom, 400);
    expect(desk.details.top, 400);
  });
  testWidgets(
    'tablet can switch layout, enter fullscreen and restore detail state',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1200, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      Widget screen(bool full) => MaterialApp(
        home: AdaptiveVideoPanes(
          fullscreen: full,
          insets: EdgeInsets.zero,
          player: (_) =>
              const ColoredBox(key: Key('video'), color: Colors.black),
          details: (_) => const TextField(),
        ),
      );
      await tester.pumpWidget(screen(false));
      await tester.enterText(find.byType(TextField), '保留评论草稿');
      await tester.tap(find.byTooltip('调整分屏布局'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('上下布局'));
      await tester.pumpAndSettle();
      final video = find.byKey(const Key('video'));
      expect(tester.getSize(video).width, 1200);
      expect(tester.getSize(video).height, lessThan(400));
      await tester.pumpWidget(screen(true));
      expect(tester.getSize(video), const Size(1200, 800));
      expect(find.byType(TextField), findsNothing);
      await tester.pumpWidget(screen(false));
      expect(find.text('保留评论草稿'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'description reverses during expansion and honors reduced motion',
    (tester) async {
      Widget view(bool show, {bool reduce = false}) => MediaQuery(
        data: MediaQueryData(disableAnimations: reduce),
        child: Align(
          alignment: Alignment.topLeft,
          child: MotionDisclosure(
            expanded: show,
            child: const SizedBox(width: 180, height: 200),
          ),
        ),
      );
      await tester.pumpWidget(view(false));
      await tester.pumpWidget(view(true));
      await tester.pump(const Duration(milliseconds: 90));
      final h = tester.getSize(find.byType(MotionDisclosure)).height;
      expect(h, greaterThan(0));
      expect(h, lessThan(200));
      await tester.pumpWidget(view(false));
      await tester.pumpAndSettle();
      expect(tester.getSize(find.byType(MotionDisclosure)).height, 0);
      await tester.pumpWidget(view(true, reduce: true));
      await tester.pump();
      expect(tester.getSize(find.byType(MotionDisclosure)).height, 200);
    },
  );
  test('invalid saved shortcuts and search tabs are ignored, duplicates keep order', () async {
    expect(
      HomeShortcutsDrawer.decode([
        '/download',
        '/old',
        '/download',
        0,
        '/later',
      ]),
      ['/download', '/later'],
    );
    expect(HomeShortcutsDrawer.decode(null), contains('/history'));
    await GStorage.setting.put(SettingBoxKey.searchTypeSort, [-3, 900]);
    expect(SearchType.activeValues, SearchType.actives);
    await GStorage.setting.put(SettingBoxKey.searchTypeSort, [
      SearchType.article.index,
      SearchType.all.index,
      SearchType.article.index,
    ]);
    expect(SearchType.activeValues, [SearchType.article, SearchType.all]);
  });
  test(
    'repeated PiP entry reuses a minimized window and rejects NaN aspect',
    () async {
      final mgr = MultitaskWindowManager.to;
      Future<void> show() => mgr.enterInAppVideoPip(
        mediaArguments: const {'aid': 123, 'cid': 5},
        viewportSize: const Size(420, 790),
        aspectRatio: double.nan,
        showToast: false,
      );
      await show();
      final original = mgr.miniWindows.single;
      expect(original.aspectRatio?.isFinite, isTrue);
      mgr.minimizeToBubble(original.id);
      await show();
      expect(mgr.miniWindows.single.id, original.id);
      expect(mgr.miniWindows.single.isMinimized, isFalse);
      mgr.closeAllMiniWindows();
    },
  );
  test(
    'failed runtime probe never reports running or runs AGY installer',
    () async {
      final svc = DebianContainerService.instance;
      final seen = <String>[];
      DebianContainerService.testExecutorOverride =
          (
            command, {
            env = const {},
            timeout = const Duration(seconds: 60),
            workingDir,
          }) async {
            seen.add(command);
            return const ContainerExecResult(
              exitCode: 114,
              stdout: '',
              stderr: 'chroot container',
              durationMs: 10,
              backendUsed: 'android_ruri',
            );
          };
      addTearDown(() => DebianContainerService.testExecutorOverride = null);
      final result = await svc.installAntigravityInContainer();
      expect(result.ok, isFalse);
      expect(result.message, contains('114'));
      expect(svc.isRunning, isFalse);
      expect(seen.single, contains('/bin/sh'));
      expect(
        File(p.join(svc.rootfsDir, 'etc', 'apt', 'sources.list')).existsSync(),
        isTrue,
      );
      expect(
        File(p.join(svc.rootfsDir, 'etc', 'os-release')).existsSync(),
        isFalse,
      );
    },
  );
  test('local proxy endpoints remain direct, even with no bypass rules', () {
    for (final host in [
      '127.0.0.1',
      '127.0.0.5',
      '::1',
      'LOCALHOST.',
      'control.localhost',
    ]) {
      expect(
        AgentProxyService.matchesBypassHostForTest(host, const []),
        isTrue,
        reason: host,
      );
    }
    expect(
      AgentProxyService.matchesBypassHostForTest(
        'notlocalhost.example',
        const [],
      ),
      isFalse,
    );
  });
  test(
    'export avoids source overwrite and never substitutes silent tracks',
    () async {
      final video = File(p.join(scratch.path, 'clip.mp4'))
        ..writeAsBytesSync([1, 2, 3, 4]);
      final output = p.join(scratch.path, 'missing.mp4');
      expect(
        await Mp4Muxer.muxToMp4(
          videoM4sPath: video.path,
          audioM4sPath: p.join(scratch.path, 'missing.m4s'),
          outputMp4Path: output,
        ),
        isFalse,
      );
      expect(File(output).existsSync(), isFalse);
      expect(
        await Mp4Muxer.muxToMp4(
          videoM4sPath: video.path,
          outputMp4Path: video.path,
        ),
        isFalse,
      );
      final copies = await Future.wait([
        for (var i = 0; i < 2; i++)
          Mp4Muxer.copyToDirectory(video, scratch, 'clip.mp4'),
      ]);
      expect(copies.map((f) => f.path).toSet().length, 2);
      for (final f in copies) {
        expect(f.readAsBytesSync(), [1, 2, 3, 4]);
      }
      expect(video.readAsBytesSync(), [1, 2, 3, 4]);
    },
  );
}
