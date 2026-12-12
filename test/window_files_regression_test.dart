import 'dart:io';

import 'package:PiliPlus/common/widgets/multitask/multitask_overlay.dart';
import 'package:PiliPlus/pages/file_manager/view.dart';
import 'package:PiliPlus/services/file_manager/file_bridge_server.dart';
import 'package:PiliPlus/services/file_manager/file_manager_service.dart';
import 'package:PiliPlus/services/multitask_window_manager.dart';
import 'package:PiliPlus/utils/path_utils.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:flutter/services.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hive_ce/hive.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory fixture;
  setUpAll(() async {
    fixture = await Directory.systemTemp.createTemp('pili-window-files-');
    appSupportDirPath = fixture.path;
    tmpDirPath = fixture.path;
    Hive.init(fixture.path);
    GStorage.setting = await Hive.openBox('settings', bytes: Uint8List(0));
    GStorage.localCache = await Hive.openBox('local', bytes: Uint8List(0));
  });
  tearDownAll(() async {
    await Hive.close();
    await fixture.delete(recursive: true);
  });
  tearDown(Get.reset);
  testWidgets('system dock works above the navigator at compact window size', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(420, 680));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final mgr = MultitaskWindowManager.to;
    mgr.setWindowMode(MultitaskWindowMode.system);
    int taps = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => taps++,
            child: const SizedBox.expand(),
          ),
        ),
        builder: (_, child) => Stack(
          fit: StackFit.expand,
          children: [child!, const MultitaskOverlayLayer()],
        ),
      ),
    );
    await tester.tapAt(const Offset(20, 100));
    expect(taps, 1);
    await tester.tap(find.byKey(const Key('multitask_dock_trigger')));
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(find.text('窗口透明'), findsOneWidget);
    await tester.tap(find.text('应用内小窗'));
    await tester.pumpAndSettle();
    expect(find.text('窗口透明'), findsNothing);
    mgr.isDockExpanded.value = false;
  });

  testWidgets(
    'portrait PiP can minimize, restore its preview and return to the current story',
    (tester) async {
      const viewport = Size(360, 540);
      await tester.binding.setSurfaceSize(viewport);
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final manager = MultitaskWindowManager.to;
      const arguments = {'aid': 42, 'cid': 7, 'progress': 12345};
      Map? restored;
      await tester.pumpWidget(
        GetMaterialApp(
          home: const Scaffold(),
          getPages: [
            GetPage(
              name: '/story',
              page: () {
                restored = Get.arguments as Map;
                return const Scaffold(body: Text('原短视频'));
              },
            ),
          ],
          builder: (_, child) => Stack(
            fit: StackFit.expand,
            children: [child!, const MultitaskOverlayLayer()],
          ),
        ),
      );
      manager.activeRoute.value = '/story';
      await manager.enterInAppVideoPip(
        mediaArguments: arguments,
        viewportSize: viewport,
        aspectRatio: 0.5,
        showToast: false,
      );
      await tester.pumpAndSettle();
      final id = manager.miniWindows.single.id;
      final frame = find.byKey(Key('in_app_pip_$id'));
      await tester.tap(frame);
      await tester.pump(const Duration(milliseconds: 260));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('更多小窗操作'));
      await tester.pumpAndSettle();
      expect(find.text('关闭画中画').hitTestable(), findsOneWidget);
      await tester.tap(find.byTooltip('最小化气泡'));
      await tester.pumpAndSettle();
      expect(frame, findsNothing);
      await tester.tap(find.byKey(Key('mini_win_bubble_$id')));
      await tester.pumpAndSettle();
      expect(frame, findsOneWidget);
      await tester.tap(find.text('返回原页面').hitTestable());
      await tester.pumpAndSettle();
      expect(restored, arguments);
      expect(find.text('原短视频'), findsOneWidget);
      expect(manager.miniWindows, isEmpty);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'file manager retries a missing root and previews files in a narrow window',
    (tester) async {
      final root = Directory(p.join(fixture.path, 'new-workspace'));
      await tester.binding.setSurfaceSize(const Size(320, 480));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      Future<void> waitFor(Finder target) async {
        for (int i = 0; i < 120 && target.evaluate().isEmpty; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)),
          );
          await tester.pump(const Duration(milliseconds: 25));
        }
        expect(target, findsWidgets);
      }

      await tester.pumpWidget(
        MaterialApp(home: FileManagerPage(customWorkspaceRoot: root.path)),
      );
      await waitFor(find.text('无法读取目录'));
      expect(root.existsSync(), isFalse);
      await tester.tap(find.text('创建根目录'));
      await waitFor(find.text('当前目录为空'));
      final file = File(p.join(root.path, 'example.md'))
        ..writeAsStringSync('preview content');
      await tester.tap(find.byTooltip('刷新目录'));
      await waitFor(find.text('example.md'));
      await tester.tap(find.text('example.md'));
      await waitFor(find.text('preview content'));
      expect(find.text('预览'), findsOneWidget);
      expect(find.text('编辑'), findsOneWidget);
      await tester.tap(find.text('编辑'));
      await tester.pumpAndSettle();
      expect(find.byType(TextFormField), findsOneWidget);
      expect(find.text('保存修改'), findsOneWidget);
      await tester.tap(find.text('关闭'));
      await tester.pumpAndSettle();
      expect(file.readAsStringSync(), 'preview content');
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'embedded file manager keeps selection and roots reachable at 240 pixels',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(240, 460));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final root = Directory(p.join(fixture.path, 'compact'))..createSync();
      File(p.join(root.path, 'source.txt')).writeAsStringSync('source');
      final attachments = Directory(p.join(fixture.path, 'mall_attachments'))
        ..createSync();
      File(p.join(attachments.path, 'attachment.txt'))
          .writeAsStringSync('attachment');
      Future<void> waitForFile(String name) async {
        for (var i = 0; i < 120 && find.text(name).evaluate().isEmpty; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)),
          );
          await tester.pump(const Duration(milliseconds: 25));
        }
        expect(find.text(name), findsOneWidget);
      }

      await tester.pumpWidget(
        MaterialApp(
          builder: FlutterSmartDialog.init(),
          home: Scaffold(
            body: FileManagerPage(
              embedded: true,
              customWorkspaceRoot: root.path,
            ),
          ),
        ),
      );
      await waitForFile('source.txt');
      expect(find.textContaining('0 个目录 · 1 个文件'), findsOneWidget);
      await tester.longPress(find.text('source.txt'));
      await tester.pump();
      expect(tester.takeException(), isNull);
      await tester.tap(find.byTooltip('所选文件操作'));
      await tester.pumpAndSettle();
      expect(find.text('全选当前目录').hitTestable(), findsOneWidget);
      expect(find.text('反选').hitTestable(), findsOneWidget);
      expect(find.text('删除所选').hitTestable(), findsOneWidget);
      expect(find.text('压缩为 ZIP').hitTestable(), findsOneWidget);
      await tester.tap(find.text('复制'));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('切换根目录'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.widgetWithText(CheckedPopupMenuItem<FileBridgeRoot>, '小店/工坊附件'),
      );
      await waitForFile('attachment.txt');
      await tester.tap(find.byTooltip('粘贴到此处'));
      await waitForFile('source.txt');
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
      expect(
        File(p.join(attachments.path, 'source.txt')).readAsStringSync(),
        'source',
      );
      expect(tester.takeException(), isNull);
    },
  );

  test('file copies preserve collisions and recursive searches discard superseded requests', () async {
    final root = await Directory(p.join(fixture.path, 'transfers')).create();
    final folder = await Directory(p.join(root.path, 'nested')).create();
    final source = await File(p.join(root.path, 'notes.txt'))
        .writeAsString('source');
    final existing = await File(p.join(folder.path, 'notes.txt'))
        .writeAsString('existing');
    expect(
      await FileManagerService.pasteClipboard(
        FileClipboardState(
          mode: FileClipboardMode.copy,
          sourcePaths: [source.path],
        ),
        folder,
      ),
      1,
    );
    expect(await existing.readAsString(), 'existing');
    expect(
      await File(p.join(folder.path, 'notes (1).txt')).readAsString(),
      'source',
    );
    expect(
      await FileManagerService.searchRecursiveAsync(
        root,
        'notes',
        isCurrent: () => false,
      ),
      isEmpty,
    );
    expect(
      await FileManagerService.searchRecursiveAsync(root, 'notes'),
      hasLength(3),
    );
    await expectLater(
      FileManagerService.pasteClipboard(
        FileClipboardState(
          mode: FileClipboardMode.cut,
          sourcePaths: [root.path],
        ),
        folder,
      ),
      throwsStateError,
    );
  });
}
