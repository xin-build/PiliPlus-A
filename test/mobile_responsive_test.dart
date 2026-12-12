import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:PiliPlus/ai_agent/runtime/agent_runtime.dart';
import 'package:PiliPlus/http/init.dart';
import 'package:PiliPlus/models/common/account_type.dart';
import 'package:PiliPlus/models/user/info.dart';
import 'package:PiliPlus/models_new/story/story_models.dart';
import 'package:PiliPlus/pages/ai_agent/view.dart';
import 'package:PiliPlus/pages/creator/creator_center_page.dart';
import 'package:PiliPlus/pages/creator/manuscripts_page.dart';
import 'package:PiliPlus/pages/creator/publish_edit_video_page.dart';
import 'package:PiliPlus/pages/mall/view.dart';
import 'package:PiliPlus/pages/podcast/view.dart';
import 'package:PiliPlus/pages/setting/pages/color_select.dart';
import 'package:PiliPlus/pages/setting/pages/font_setting.dart';
import 'package:PiliPlus/pages/setting/pages/play_speed_set.dart';
import 'package:PiliPlus/pages/setting/view.dart';
import 'package:PiliPlus/pages/setting/widgets/dual_slider_dialog.dart';
import 'package:PiliPlus/pages/setting/widgets/multi_select_dialog.dart';
import 'package:PiliPlus/pages/setting/widgets/shortcut_keys_dialog.dart';
import 'package:PiliPlus/pages/setting/widgets/slider_dialog.dart';
import 'package:PiliPlus/pages/settings_search/view.dart';
import 'package:PiliPlus/pages/story/controller.dart';
import 'package:PiliPlus/pages/story/view.dart';
import 'package:PiliPlus/pages/workshop/view.dart';
import 'package:PiliPlus/services/account_service.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/accounts/account.dart';
import 'package:PiliPlus/utils/accounts/account_manager/account_mgr.dart';
import 'package:PiliPlus/utils/path_utils.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:dio/dio.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hive_ce/hive.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

class _FastMockHttpAdapter implements HttpClientAdapter {
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final emptyPayload = jsonEncode({
      'code': 0,
      'message': '0',
      'data': <String, dynamic>{
        'list': <dynamic>[],
        'items': <dynamic>[],
        'itemList': <dynamic>[],
        'result': <dynamic>[],
        'cards': <dynamic>[],
        'typelist': <dynamic>[],
        'arc_audits': <dynamic>[],
        'page': {'pn': 1, 'ps': 20, 'count': 0},
      },
    });
    return ResponseBody.fromString(
      emptyPayload,
      200,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

Future<void> _pumpAndVerifyNoOverflow(
  WidgetTester tester, {
  required Size size,
  required Widget home,
  int frames = 6,
}) async {
  await tester.binding.setSurfaceSize(size);
  final errors = <FlutterErrorDetails>[];
  final prevOnError = FlutterError.onError;
  FlutterError.onError = errors.add;
  try {
    await tester.pumpWidget(
      GetMaterialApp(
        theme: ThemeData.dark(useMaterial3: true),
        builder: FlutterSmartDialog.init(),
        home: home,
      ),
    );
    for (var i = 0; i < frames; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(
      errors.map((e) => e.toString()).toList(),
      isEmpty,
      reason: 'Unexpected FlutterError at viewport ${size.width}x${size.height}',
    );
    expect(tester.takeException(), isNull);
  } finally {
    FlutterError.onError = prevOnError;
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 250));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tempDir;

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('piliplus-mobile-resp-');
    appSupportDirPath = p.join(tempDir.path, 'support');
    tmpDirPath = p.join(tempDir.path, 'tmp');
    downloadPath = p.join(tempDir.path, 'download');
    Directory(appSupportDirPath).createSync(recursive: true);
    Directory(tmpDirPath).createSync(recursive: true);
    Directory(downloadPath).createSync(recursive: true);

    Hive.init(tempDir.path);
    GStorage.regAdapter();
    GStorage.userInfo = await Hive.openBox<UserInfoData>(
      'userInfo_mob',
      bytes: Uint8List(0),
    );
    GStorage.setting = await Hive.openBox('setting_mob', bytes: Uint8List(0));
    GStorage.video = await Hive.openBox('video_mob', bytes: Uint8List(0));
    GStorage.localCache = await Hive.openBox(
      'localCache_mob',
      bytes: Uint8List(0),
    );
    GStorage.historyWord = await Hive.openBox(
      'historyWord_mob',
      bytes: Uint8List(0),
    );
    GStorage.watchProgress = await Hive.openBox<int>(
      'watchProgress_mob',
      bytes: Uint8List(0),
    );
    await Hive.openBox<dynamic>('ai_agent', bytes: Uint8List(0));
    await Accounts.init();
    HttpOverrides.global = null;
    Request();
    Request.accountManager = AccountManager();
    Request.dio.httpClientAdapter = _FastMockHttpAdapter();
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

  setUp(() async {
    Get.testMode = true;
    Get.reset();
    await GStorage.setting.clear();
    await GStorage.setting.put(SettingBoxKey.buvid, 'mobile-resp-test-buvid');
    if (Hive.isBoxOpen('ai_agent')) {
      await Hive.box<dynamic>('ai_agent').clear();
    }
    Accounts.accountMode[AccountType.main.index] = AnonymousAccount();
    Get.put(AccountService(), permanent: true);
  });

  tearDown(() async {
    await testerFlushSmartDialog();
    Get.reset();
  });

  group('Settings UI polish & mobile adaptation', () {
    testWidgets('SettingPage switches cleanly between mobile list (<720) and split pane (>=720)', (
      tester,
    ) async {
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await _pumpAndVerifyNoOverflow(
        tester,
        size: const Size(360, 800),
        home: const SettingPage(),
      );

      await _pumpAndVerifyNoOverflow(
        tester,
        size: const Size(820, 600),
        home: const SettingPage(),
      );
    });

    testWidgets('SettingsSearchPage shows hot keywords/categories on empty query and filters 小窗 without 净化分享链接', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(360, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        GetMaterialApp(
          theme: ThemeData.dark(useMaterial3: true),
          builder: FlutterSmartDialog.init(),
          home: const SettingsSearchPage(),
        ),
      );
      await tester.pump(const Duration(milliseconds: 150));

      expect(find.textContaining('快速查找'), findsOneWidget);
      expect(find.text('小窗'), findsOneWidget);
      expect(find.text('净化'), findsNothing);

      await tester.tap(find.text('小窗'));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('小窗运行模式'), findsOneWidget);
      expect(find.text('净化分享链接'), findsNothing);
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 250));
    });

    testWidgets('SliderDialog nudge +/- buttons and ShortcutKeysDialog render cleanly at 360x640 and 667x360', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(360, 640));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      double? picked;
      await tester.pumpWidget(
        GetMaterialApp(
          theme: ThemeData.dark(useMaterial3: true),
          home: Scaffold(
            body: Builder(
              builder: (context) => Center(
                child: ElevatedButton(
                  onPressed: () async {
                    picked = await showDialog<double>(
                      context: context,
                      builder: (_) => const SliderDialog(
                        value: 1.0,
                        title: Text('滑块数值测试'),
                        min: 0.5,
                        max: 2.0,
                        divisions: 15,
                        suffix: 'x',
                      ),
                    );
                  },
                  child: const Text('开滑块'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('开滑块'));
      await tester.pumpAndSettle();
      expect(find.text('1.0x'), findsOneWidget);
      await tester.tap(find.byTooltip('增大'));
      await tester.pump();
      expect(find.text('1.1x'), findsOneWidget);
      await tester.tap(find.text('确定'));
      await tester.pumpAndSettle();
      expect(picked, closeTo(1.1, 0.01));

      await _pumpAndVerifyNoOverflow(
        tester,
        size: const Size(667, 360),
        home: const ShortcutKeysDialog(),
      );
    });
  });

  group('New features mobile portrait (360x800) & landscape (667x360) checks', () {
    testWidgets('AiAgentPage adapts Drawer, bottom NavigationBar, and tabs on 360x800 and 667x360', (
      tester,
    ) async {
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final aiCtr = Get.put(AiAgentController());
      await tester.runAsync(aiCtr.ensureReady);

      await tester.binding.setSurfaceSize(const Size(360, 800));
      final errors = <FlutterErrorDetails>[];
      final prevOnError = FlutterError.onError;
      FlutterError.onError = errors.add;
      try {
        await tester.pumpWidget(
          GetMaterialApp(
            theme: ThemeData.dark(useMaterial3: true),
            builder: FlutterSmartDialog.init(),
            home: const AiAgentPage(),
          ),
        );
        await tester.pump(const Duration(milliseconds: 250));
        expect(find.text('智能对话台'), findsOneWidget);
        expect(find.text('使用数据与账单'), findsOneWidget);
        expect(find.byTooltip('Open navigation menu'), findsOneWidget);

        await tester.ensureVisible(find.text('使用数据与账单'));
        await tester.pump(const Duration(milliseconds: 250));
        await tester.tap(find.text('使用数据与账单'));
        await tester.pump(const Duration(milliseconds: 250));
        expect(find.text('使用数据与模型遥测账本'), findsOneWidget);

        await tester.ensureVisible(find.text('工作区与沙箱'));
        await tester.pump(const Duration(milliseconds: 250));
        await tester.tap(find.text('工作区与沙箱'));
        await tester.pump(const Duration(milliseconds: 250));
        expect(find.text('沙箱 Dry-Run 拦截队列'), findsOneWidget);

        await tester.ensureVisible(find.text('智能对话台'));
        await tester.pump(const Duration(milliseconds: 120));
        await tester.tap(find.text('智能对话台'));
        await tester.pump(const Duration(milliseconds: 250));
        expect(find.byTooltip('导出对话为 Markdown'), findsOneWidget);
        await tester.ensureVisible(find.text('常用指令栏'));
        await tester.tap(find.text('常用指令栏'));
        await tester.pump(const Duration(milliseconds: 250));
        expect(find.text('巡检未读与一键处理'), findsWidgets);

        // Open Drawer on mobile and verify sidebar session/section pane renders cleanly
        await tester.tap(find.byTooltip('Open navigation menu'));
        await tester.pump(const Duration(milliseconds: 350));
        expect(find.text('新建会话'), findsWidgets);
        expect(find.text('搜索历史会话...'), findsWidgets);
        Navigator.of(tester.element(find.byType(Drawer))).pop();
        await tester.pump(const Duration(milliseconds: 350));

        await tester.binding.setSurfaceSize(const Size(667, 360));
        await tester.pump(const Duration(milliseconds: 200));
        expect(
          errors.map((e) => e.exceptionAsString()).toList(),
          isEmpty,
        );
        expect(tester.takeException(), isNull);
      } finally {
        FlutterError.onError = prevOnError;
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 250));
      }
    });

    testWidgets('Mall, Workshop, Podcast, CreatorCenter, PublishEditVideo & Story render cleanly at 360x800 & 667x360', (
      tester,
    ) async {
      addTearDown(() => tester.binding.setSurfaceSize(null));

      for (final size in const [Size(360, 800), Size(667, 360)]) {
        await _pumpAndVerifyNoOverflow(
          tester,
          size: size,
          home: const MallPage(),
        );
        Get
          ..reset()
          ..put(AccountService(), permanent: true);

        await _pumpAndVerifyNoOverflow(
          tester,
          size: size,
          home: const WorkshopPage(),
        );
        Get
          ..reset()
          ..put(AccountService(), permanent: true);

        await _pumpAndVerifyNoOverflow(
          tester,
          size: size,
          home: const PodcastPage(),
        );
        Get
          ..reset()
          ..put(AccountService(), permanent: true);

        await _pumpAndVerifyNoOverflow(
          tester,
          size: size,
          home: const CreatorCenterPage(),
        );
        await _pumpAndVerifyNoOverflow(
          tester,
          size: size,
          home: const ManuscriptsPage(),
        );
        await _pumpAndVerifyNoOverflow(
          tester,
          size: size,
          home: const PublishEditVideoPage(),
        );

        final storyCtr = StoryController(
          enablePlayer: false,
          initialItems: [
            StoryItem(
              aid: 777,
              cid: 888,
              bvid: 'BV1mob',
              title: '横竖屏移动端短视频布局自适配验证长标题',
              ownerName: '演示作者',
              ownerMid: 42,
              tid: 160,
              tname: '生活',
              like: 1200,
              coin: 300,
              favorite: 450,
              reply: 80,
              share: 15,
            ),
          ],
        );
        Get.put(storyCtr);
        await _pumpAndVerifyNoOverflow(
          tester,
          size: size,
          home: StoryPage(controller: storyCtr),
        );
        Get
          ..reset()
          ..put(AccountService(), permanent: true);
      }
    });

    testWidgets('Unified M3 Settings Subpages and Dialogs render cleanly across 360x800, 667x360 & 1280x800', (
      tester,
    ) async {
      addTearDown(() => tester.binding.setSurfaceSize(null));

      for (final size in const [
        Size(360, 800),
        Size(667, 360),
        Size(1280, 800),
      ]) {
        await _pumpAndVerifyNoOverflow(
          tester,
          size: size,
          home: const PlaySpeedPage(),
        );
        await _pumpAndVerifyNoOverflow(
          tester,
          size: size,
          home: const ColorSelectPage(),
        );
        await _pumpAndVerifyNoOverflow(
          tester,
          size: size,
          home: const FontSettingPage(),
        );
      }

      await _pumpAndVerifyNoOverflow(
        tester,
        size: const Size(360, 800),
        home: const DualSliderDialog(
          value1: 1.0,
          value2: 2.0,
          description1: Text('横向'),
          description2: Text('纵向'),
          title: Text('双滑块设置'),
          min: 0.5,
          max: 3.0,
          divisions: 10,
        ),
      );
      await _pumpAndVerifyNoOverflow(
        tester,
        size: const Size(360, 800),
        home: const MultiSelectDialog<String>(
          initValues: {'a'},
          values: {'a': '选项 A', 'b': '选项 B'},
          title: '多选设置',
        ),
      );
    });

    testWidgets('ColorSelectPage interactive theme preview & AMOLED switch work cleanly at 360x800', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(360, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        GetMaterialApp(
          theme: ThemeData.dark(useMaterial3: true),
          builder: FlutterSmartDialog.init(),
          home: const ColorSelectPage(),
        ),
      );
      await tester.pump(const Duration(milliseconds: 120));

      expect(find.text('纯黑深色模式 (AMOLED)'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('实时交互预览'),
        250,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('实时交互预览'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.text('网格'),
        250,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('网格'));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('UP 示范频道'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.textContaining('Primary #'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.textContaining('Primary #'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 150));
    });
  });
}

Future<void> testerFlushSmartDialog() async {}
