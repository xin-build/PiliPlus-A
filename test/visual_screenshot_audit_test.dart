import 'dart:io';
import 'dart:ui' as ui;

import 'package:PiliPlus/ai_agent/models/agent_models.dart';
import 'package:PiliPlus/ai_agent/runtime/agent_runtime.dart';
import 'package:PiliPlus/common/widgets/multitask/multitask_overlay.dart';
import 'package:PiliPlus/common/widgets/share/bili_share_sheet.dart';
import 'package:PiliPlus/grpc/bilibili/app/listener/v1.pb.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/models/common/video/base_quality.dart';
import 'package:PiliPlus/models/common/video/in_app_pip_position.dart';
import 'package:PiliPlus/models/home/rcmd/result.dart';
import 'package:PiliPlus/models/model_hot_video_item.dart';
import 'package:PiliPlus/models/user/info.dart';
import 'package:PiliPlus/models/video/play/url.dart';
import 'package:PiliPlus/models_new/creator/creator_models.dart';
import 'package:PiliPlus/models_new/mall/mall_models.dart';
import 'package:PiliPlus/models_new/space/space_shop/net_price.dart';
import 'package:PiliPlus/models_new/space_garb/garb.dart';
import 'package:PiliPlus/models_new/story/story_models.dart';
import 'package:PiliPlus/models_new/video/video_detail/data.dart';
import 'package:PiliPlus/models_new/video/video_detail/stat.dart';
import 'package:PiliPlus/models_new/workshop/workshop_square.dart';
import 'package:PiliPlus/pages/ai_agent/view.dart';
import 'package:PiliPlus/pages/creator/creator_center_page.dart';
import 'package:PiliPlus/pages/creator/manuscripts_page.dart';
import 'package:PiliPlus/pages/creator/publish_edit_video_page.dart';
import 'package:PiliPlus/pages/file_manager/view.dart';
import 'package:PiliPlus/pages/home/controller.dart';
import 'package:PiliPlus/pages/home/view.dart';
import 'package:PiliPlus/pages/hot/controller.dart';
import 'package:PiliPlus/pages/main/controller.dart';
import 'package:PiliPlus/pages/mall/view.dart';
import 'package:PiliPlus/pages/mine/controller.dart';
import 'package:PiliPlus/pages/mine/view.dart';
import 'package:PiliPlus/pages/podcast/controller.dart';
import 'package:PiliPlus/pages/podcast/view.dart';
import 'package:PiliPlus/pages/rcmd/controller.dart';
import 'package:PiliPlus/pages/setting/pages/gpu_setting.dart';
import 'package:PiliPlus/pages/setting/widgets/select_dialog.dart';
import 'package:PiliPlus/pages/space_garb/controller.dart';
import 'package:PiliPlus/pages/space_garb/view.dart';
import 'package:PiliPlus/pages/story/controller.dart';
import 'package:PiliPlus/pages/story/view.dart';
import 'package:PiliPlus/pages/video/widgets/video_detailed_stats_sheet.dart';
import 'package:PiliPlus/services/multitask_window_manager.dart';
import 'package:PiliPlus/utils/partition_utils.dart';
import 'package:PiliPlus/pages/workshop/controller.dart';
import 'package:PiliPlus/pages/workshop/view.dart';
import 'package:PiliPlus/services/account_service.dart';
import 'package:PiliPlus/services/gpu/gpu_device_manager.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/path_utils.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:dio/dio.dart';
import 'package:path/path.dart' as p;
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/theme_utils.dart';
import 'package:fixnum/fixnum.dart';
import 'package:flex_seed_scheme/flex_seed_scheme.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hive_ce/hive.dart';
import 'package:material_ui/material_ui.dart';

const String _screenshotDir = r'F:\piliplus\.cache\screenshots';

Future<void> _capturePng(GlobalKey key, String filename) async {
  final boundary =
      key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  final image = await boundary.toImage(pixelRatio: 1.0);
  try {
    final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
    final file = File('$_screenshotDir${Platform.pathSeparator}$filename');
    file.parent.createSync(recursive: true);
    file.writeAsBytesSync(byteData!.buffer.asUint8List());
  } finally {
    image.dispose();
  }
}

ThemeData _buildTheme(Brightness brightness) {
  final scheme = SeedColorScheme.fromSeeds(
    primaryKey: const Color(0xFF009688),
    brightness: brightness,
  );
  return ThemeUtils.getThemeData(
    colorScheme: scheme,
    isDynamic: false,
    isDark: brightness == Brightness.dark,
  );
}

class _StubWorkshopController extends WorkshopController {
  @override
  Future<LoadingState<WorkshopTabListData>> fetchSelectTabs() async => Success(
        WorkshopTabListData(
          selectedIndex: 0,
          navigateTabs: WorkshopTabItem.defaults,
        ),
      );

  @override
  Future<LoadingState<WorkshopSquarePageData>> customGetData() async {
    if (page > 1) return Success(WorkshopSquarePageData());
    return Success(
      WorkshopSquarePageData(
        navigates: const [
          WorkshopTabItem(title: '约稿广场', subSource: '90303'),
          WorkshopTabItem(title: '画廊热榜', subSource: '90302'),
        ],
        operations: [
          WorkshopOperationItem(
            operationId: 'op_rank',
            source: 903,
            subSource: 90302,
            cardType: 102,
            title: '每周画廊热门榜单',
            linkUrl: 'https://mall.bilibili.com/neul-next/index.html?page=rank',
            danmus: const ['原创插画 TOP', '人气画师接单榜'],
          ),
          WorkshopOperationItem(
            operationId: 'op_diy',
            source: 902,
            subSource: 90208,
            cardType: 108,
            title: '装机需求广场',
            demandInfos: [
              WorkshopDemandItem(
                projectId: 9001,
                mid: 1001,
                nick: '硬件发烧友',
                suffix: '6500元设计主机方案征集',
                applyCountText: '8位装机UP已应征',
                jumpUrl: 'https://mall.bilibili.com/diy/demand/9001',
                detailInfos: const [
                  WorkshopDemandDetailInfo(text: 'RTX 4060 Ti + i5-14600KF'),
                  WorkshopDemandDetailInfo(text: '纯白海景房 · 低噪风冷'),
                ],
              ),
            ],
          ),
        ],
        cards: [
          WorkshopFeedCard(
            cardType: 10,
            title: '日系半厚涂Q版头像定制',
            cardUrl: 'https://mall.bilibili.com/detail?id=1',
            netPrice: NetPrice(
              pricePrefix: '起',
              priceSymbol: '¥',
              netPrice: '88',
            ),
            gfUpInfoVO: WorkshopPaintingUpInfo(text: '工房认证画师 · 3日交付'),
          ),
          WorkshopFeedCard(
            cardType: 10,
            title: 'Live2D 虚拟形象全套绑定拆分',
            cardUrl: 'https://mall.bilibili.com/detail?id=2',
            netPrice: NetPrice(
              pricePrefix: '起',
              priceSymbol: '¥',
              netPrice: '699',
            ),
            gfUpInfoVO: WorkshopPaintingUpInfo(text: '金牌模师 · 在线排单'),
          ),
          WorkshopFeedCard(
            cardType: 10,
            title: 'Q版人物场景小插图约稿定制',
            cardUrl: 'https://mall.bilibili.com/detail?id=3',
            netPrice: NetPrice(
              pricePrefix: '起',
              priceSymbol: '¥',
              netPrice: '150',
            ),
            gfUpInfoVO: WorkshopPaintingUpInfo(text: '高好评接单中'),
          ),
          WorkshopFeedCard(
            cardType: 10,
            title: '3D 机械键盘键帽个性手工涂装',
            cardUrl: 'https://mall.bilibili.com/detail?id=4',
            netPrice: NetPrice(
              pricePrefix: '起',
              priceSymbol: '¥',
              netPrice: '220',
            ),
            gfUpInfoVO: WorkshopPaintingUpInfo(text: '手作工坊推荐'),
          ),
        ],
      ),
    );
  }
}

class _StubPodcastPickController extends PodcastPickController {
  @override
  Future<LoadingState<PickFeedResp>> customGetData() async => Success(
        PickFeedResp(
          cards: [
            PickCard(
              pickId: Int64(11),
              cardId: Int64(22),
              cardName: '每日精选播客',
              modules: [
                CardModule(
                  moduleType: CardModuleType.Module_header,
                  moduleHeader: PkcmHeader(
                    title: '深夜硬核科技聊透',
                    desc: '每周更新深度对谈',
                  ),
                ),
                CardModule(
                  moduleType: CardModuleType.Module_archive,
                  moduleArchive: PkcmArchive(
                    pickReason: '编辑精选',
                    arc: PickArchive(
                      item: PlayItem(
                        oid: Int64(170001),
                        subId: [Int64(1)],
                        itemType: 1,
                      ),
                      title: 'AI Agent 架构与桌面端重构实录',
                      owner: PickArchiveAuthor(mid: Int64(123), name: '极客电台'),
                      duration: Int64(640),
                      statView: 48200,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      );
}

class _StubPodcastRcmdController extends PodcastRcmdController {
  @override
  Future<LoadingState<RcmdPlaylistResp>> customGetData() async => Success(
        RcmdPlaylistResp(list: const []),
      );
}

class _StubPodcastHistoryController extends PodcastHistoryController {
  @override
  Future<LoadingState<PlayHistoryResp>> customGetData() async => Success(
        PlayHistoryResp(reachEnd: true, list: const []),
      );
}

class _StubPodcastFavController extends PodcastFavController {
  @override
  Future<LoadingState<FavFolderListResp>> customGetData() async => Success(
        FavFolderListResp(
          list: [
            FavFolder(
              fid: Int64(501),
              folderType: 1,
              name: '听视频精选收藏夹',
              count: 12,
              owner: FavFolderAuthor(name: '测试收藏家'),
            ),
          ],
        ),
      );
}

class _StubSpaceGarbController extends SpaceGarbController {
  _StubSpaceGarbController() : super(mid: 12345);

  @override
  Future<LoadingState<SpaceGarbListData>> customGetData() async => Success(
        SpaceGarbListData(
          totalCount: 1,
          list: [
            SpaceGarbItem(
              garbId: '3001',
              garbTitle: '2233 幻彩霓虹空间装扮',
              fansNumber: 'NO.000888',
              isDressed: true,
              buttonTitle: '穿戴中',
            ),
          ],
        ),
      );
}

class _StubRcmdController extends RcmdController {
  @override
  Future<LoadingState> customGetData() async {
    return Success([
      RcmdVideoItemAppModel.fromJson({
        'param': '10001',
        'bvid': 'BV1xx411c7mD',
        'title': '【深度评测】Windows 桌面端渲染管线与 GPU 自适应优化全解析',
        'card_goto': 'av',
        'cover': '',
        'cover_left_text_1': '12.5万',
        'cover_left_text_2': '1842',
        'rcmd_reason': '10万+点赞',
        'args': {
          'tid': 231,
          'tname': '计算机技术',
          'up_id': 8801,
          'up_name': '极客实验室',
        },
        'player_args': {'aid': 10001, 'cid': 20001, 'duration': 542},
      }),
      RcmdVideoItemAppModel.fromJson({
        'param': '10002',
        'bvid': 'BV1yy411c7mA',
        'title': '竖屏体验与工坊画师约稿全流程上手指南',
        'card_goto': 'av',
        'cover': '',
        'cover_left_text_1': '4.8万',
        'cover_left_text_2': '310',
        'args': {
          'tid': 161,
          'tname': '手工DIY',
          'up_id': 8802,
          'up_name': '手作工坊',
        },
        'player_args': {'aid': 10002, 'cid': 20002, 'duration': 215},
      }),
    ]);
  }
}

class _StubHotController extends HotController {
  @override
  Future<LoadingState<List<HotVideoItemModel>>> customGetData() async =>
      const Success([]);
}

List<StoryItem> _mockStoryItems() => [
      StoryItem(
        aid: 100001,
        cid: 200001,
        bvid: 'BV1aa411c7m1',
        title: '第 1 条测试短视频 · PC 滚轮/拖拽与快捷键沉浸体验',
        desc: '支持鼠标拖拽、滚轮上下切集、清屏与倍速控制',
        ownerName: '沉浸视觉 UP',
        ownerMid: 101,
        duration: 68,
        view: 128000,
        like: 9420,
        coin: 2150,
        favorite: 3300,
        share: 540,
        reply: 412,
        danmaku: 880,
        tid: 231,
        tname: '科技科普',
        rcmdReason: '高能精选',
        width: 1080,
        height: 1920,
      ),
      StoryItem(
        aid: 100002,
        cid: 200002,
        bvid: 'BV1aa411c7m2',
        title: '第 2 条测试短视频 · B站工坊画师接单实况',
        desc: '展示鼠标向下切集及键盘 ArrowDown 切换目标',
        ownerName: '画师小透明',
        ownerMid: 102,
        duration: 45,
        view: 64200,
        like: 4210,
        coin: 820,
        favorite: 1450,
        share: 190,
        reply: 210,
        danmaku: 350,
        tid: 161,
        tname: '绘画工房',
        width: 1080,
        height: 1920,
      ),
      StoryItem(
        aid: 100003,
        cid: 200003,
        bvid: 'BV1aa411c7m3',
        title: '第 3 条测试短视频 · AI Agent 后台全权接管效果预览',
        desc: '第三条短视频测试条目',
        ownerName: '自动化工坊',
        ownerMid: 103,
        duration: 92,
        view: 31500,
        like: 1900,
        coin: 420,
        favorite: 780,
        share: 88,
        reply: 96,
        danmaku: 140,
        tid: 17,
        tname: '游戏',
        width: 1080,
        height: 1920,
      ),
    ];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tempDir;

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('piliplus-visual-audit-');
    appSupportDirPath = p.join(tempDir.path, 'support');
    tmpDirPath = p.join(tempDir.path, 'tmp');
    downloadPath = p.join(tempDir.path, 'downloads');
    Directory(appSupportDirPath).createSync(recursive: true);
    Directory(tmpDirPath).createSync(recursive: true);
    Directory(downloadPath).createSync(recursive: true);
    Hive.init(tempDir.path);
    GStorage.regAdapter();
    GStorage.userInfo = await Hive.openBox<UserInfoData>(
      'userInfo',
      bytes: Uint8List(0),
    );
    GStorage.setting = await Hive.openBox('setting', bytes: Uint8List(0));
    GStorage.video = await Hive.openBox('video', bytes: Uint8List(0));
    GStorage.localCache = await Hive.openBox('localCache', bytes: Uint8List(0));
    GStorage.historyWord = await Hive.openBox(
      'historyWord',
      bytes: Uint8List(0),
    );
    GStorage.watchProgress = await Hive.openBox<int>(
      'watchProgress',
      bytes: Uint8List(0),
    );
    await Hive.openBox<dynamic>('ai_agent', bytes: Uint8List(0));
    await Accounts.init();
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
    if (Hive.isBoxOpen('ai_agent')) {
      await Hive.box<dynamic>('ai_agent').clear();
    }
    Get.put(AccountService(), permanent: true);
  });

  tearDown(() {
    PaintingBinding.instance.imageCache.clear();
    Get.reset();
  });

  Future<void> pumpFrames(WidgetTester tester, [int ms = 350]) async {
    await tester.pump();
    await tester.pump(Duration(milliseconds: ms));
    await tester.pump(const Duration(milliseconds: 120));
  }

  /// Temporarily filters out dummy offline NetworkImage 400 errors during widget
  /// pumping & PNG capture, ALWAYS restoring [FlutterError.onError] before
  /// running assertions so TestWidgetsFlutterBinding never trips.
  Future<void> withUiErrorCheck(
    String label,
    Future<void> Function() body,
  ) async {
    final errors = <FlutterErrorDetails>[];
    final prev = FlutterError.onError;
    FlutterError.onError = (details) {
      final msg = details.exceptionAsString();
      if (msg.contains('NetworkImageLoadException') ||
          msg.contains('HTTP request failed, statusCode: 400')) {
        return;
      }
      errors.add(details);
    };
    try {
      await body();
    } finally {
      FlutterError.onError = prev;
    }
    expect(
      errors.map((e) => e.exceptionAsString()).toList(),
      isEmpty,
      reason: 'Unexpected FlutterError(s) on $label',
    );
    expect(
      find.byType(ErrorWidget),
      findsNothing,
      reason: 'ErrorWidget rendered on $label',
    );
  }

  testWidgets('1. GpuSettingPage visual & theme audit (Dark/Light/Mobile)', (
    tester,
  ) async {
    addTearDown(() => tester.binding.setSurfaceSize(null));
    GpuDeviceManager.instance.seedAdaptersForTest(const [
      GpuAdapterInfo(
        id: 'gpu_0',
        name: 'NVIDIA GeForce GTX 1050',
        vendor: GpuVendor.nvidia,
        type: GpuType.dedicated,
        vramBytes: 2147483648,
        computeUnits: 5,
        driverVersion: '31.0.15.3713',
        pnpDeviceId: r'PCI\VEN_10DE&DEV_1C8D',
      ),
      GpuAdapterInfo(
        id: 'gpu_1',
        name: 'Intel(R) UHD Graphics 630',
        vendor: GpuVendor.intel,
        type: GpuType.integrated,
        vramBytes: 134217728,
        computeUnits: 23,
        driverVersion: '31.0.101.2135',
        pnpDeviceId: r'PCI\VEN_8086&DEV_3E9B',
      ),
    ]);

    await withUiErrorCheck('GpuSettingPage', () async {
      final keyDark = GlobalKey();
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      await tester.pumpWidget(
        RepaintBoundary(
          key: keyDark,
          child: GetMaterialApp(
            theme: _buildTheme(Brightness.light),
            darkTheme: _buildTheme(Brightness.dark),
            themeMode: ThemeMode.dark,
            builder: FlutterSmartDialog.init(),
            home: const GpuSettingPage(),
          ),
        ),
      );
      await pumpFrames(tester, 400);
      await tester.runAsync(() => _capturePng(keyDark, '01_gpu_dark.png'));
      expect(find.text('渲染 GPU 与硬件性能配置'), findsOneWidget);
      expect(find.text('GPU 渲染调度策略'), findsOneWidget);

      final keyLight = GlobalKey();
      await tester.pumpWidget(
        RepaintBoundary(
          key: keyLight,
          child: GetMaterialApp(
            theme: _buildTheme(Brightness.light),
            darkTheme: _buildTheme(Brightness.dark),
            themeMode: ThemeMode.light,
            builder: FlutterSmartDialog.init(),
            home: const GpuSettingPage(),
          ),
        ),
      );
      await pumpFrames(tester, 400);
      await tester.runAsync(() => _capturePng(keyLight, '01_gpu_light.png'));

      final keyMob = GlobalKey();
      await tester.binding.setSurfaceSize(const Size(390, 844));
      await tester.pumpWidget(
        RepaintBoundary(
          key: keyMob,
          child: GetMaterialApp(
            theme: _buildTheme(Brightness.dark),
            darkTheme: _buildTheme(Brightness.dark),
            themeMode: ThemeMode.dark,
            builder: FlutterSmartDialog.init(),
            home: const GpuSettingPage(),
          ),
        ),
      );
      await pumpFrames(tester, 400);
      await tester.runAsync(() => _capturePng(keyMob, '01_gpu_mobile.png'));

      await tester.pumpWidget(const SizedBox.shrink());
      await pumpFrames(tester, 100);
    });
  });

  testWidgets('2. AiAgentPage visual audit across all 4 tabs, Light, and Mobile', (
    tester,
  ) async {
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.binding.setSurfaceSize(const Size(1280, 800));

    await tester.runAsync(() async {
      final aiCtr = Get.put(AiAgentController());
      await aiCtr.ensureReady();
    });

    await withUiErrorCheck('AiAgentPage', () async {
      final key = GlobalKey();
      await tester.pumpWidget(
        GetMaterialApp(
          theme: _buildTheme(Brightness.light),
          darkTheme: _buildTheme(Brightness.dark),
          themeMode: ThemeMode.dark,
          builder: FlutterSmartDialog.init(),
          home: RepaintBoundary(key: key, child: const AiAgentPage()),
        ),
      );
      await pumpFrames(tester);

      await tester.runAsync(() => _capturePng(key, '02_ai_tab1.png'));
      expect(find.text('AI 智能体'), findsOneWidget);
      expect(find.text('嗨，我是 PiliPlus 全能 B 站智能体'), findsOneWidget);

      await tester.tap(find.text('渠道与多备用'));
      await pumpFrames(tester);
      await tester.runAsync(() => _capturePng(key, '02_ai_tab2.png'));
      expect(find.text('容灾降级流水线 (Failover Pipeline)'), findsOneWidget);

      await tester.tap(find.text('自主接管 · 心跳 · 并发'));
      await pumpFrames(tester);
      await tester.runAsync(() => _capturePng(key, '02_ai_tab3.png'));
      expect(find.text('开启 B 站账号完整自主接管模式'), findsOneWidget);

      await tester.tap(find.text('Skills · MCP · 记忆'));
      await pumpFrames(tester);
      await tester.runAsync(() => _capturePng(key, '02_ai_tab4.png'));
      expect(find.textContaining('Agent Skills'), findsOneWidget);

      await tester.tap(find.text('智能对话台'));
      await pumpFrames(tester);
      await tester.binding.setSurfaceSize(const Size(390, 844));
      await pumpFrames(tester);
      await tester.runAsync(() => _capturePng(key, '02_ai_mobile.png'));

      await tester.binding.setSurfaceSize(const Size(1280, 800));
      await tester.pumpWidget(
        GetMaterialApp(
          theme: _buildTheme(Brightness.light),
          darkTheme: _buildTheme(Brightness.dark),
          themeMode: ThemeMode.light,
          builder: FlutterSmartDialog.init(),
          home: RepaintBoundary(key: key, child: const AiAgentPage()),
        ),
      );
      await pumpFrames(tester);
      await tester.runAsync(() => _capturePng(key, '02_ai_light.png'));

      await tester.pumpWidget(const SizedBox.shrink());
      await pumpFrames(tester, 100);
    });
  });

  testWidgets('3. PublishEditVideoPage visual audit & partition picker fallback', (
    tester,
  ) async {
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.binding.setSurfaceSize(const Size(1280, 800));

    await withUiErrorCheck('PublishEditVideoPage', () async {
      final key = GlobalKey();
      await tester.pumpWidget(
        RepaintBoundary(
          key: key,
          child: GetMaterialApp(
            theme: _buildTheme(Brightness.dark),
            darkTheme: _buildTheme(Brightness.dark),
            themeMode: ThemeMode.dark,
            builder: FlutterSmartDialog.init(),
            home: const PublishEditVideoPage(),
          ),
        ),
      );
      await pumpFrames(tester, 500);
      await tester.runAsync(() => _capturePng(key, '03_publish.png'));
      expect(find.text('发布视频'), findsOneWidget);
      expect(find.text('投稿分区 *'), findsOneWidget);

      await tester.tap(find.text('投稿分区 *'));
      await pumpFrames(tester);
      await tester.runAsync(() => _capturePng(key, '03_publish_partitions.png'));
      expect(find.text('选择投稿分区'), findsOneWidget);
      expect(find.textContaining('未获取到分区列表'), findsNothing);
      expect(find.text('生活'), findsOneWidget);

      Navigator.of(tester.element(find.text('选择投稿分区'))).pop();
      await pumpFrames(tester, 150);
      await tester.pumpWidget(const SizedBox.shrink());
      await pumpFrames(tester, 100);
    });
  });

  testWidgets('4. StoryPage visual audit & PC mouse/wheel/keyboard/speed verification', (
    tester,
  ) async {
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.binding.setSurfaceSize(const Size(1280, 800));

    final storyCtr = StoryController(
      initialItems: _mockStoryItems(),
      enablePlayer: false,
    );
    Get.put<StoryController>(storyCtr);

    await withUiErrorCheck('StoryPage', () async {
      final key = GlobalKey();
      await tester.pumpWidget(
        GetMaterialApp(
          theme: _buildTheme(Brightness.dark),
          darkTheme: _buildTheme(Brightness.dark),
          themeMode: ThemeMode.dark,
          builder: FlutterSmartDialog.init(),
          home: RepaintBoundary(
            key: key,
            child: StoryPage(controller: storyCtr),
          ),
        ),
      );
      await pumpFrames(tester);

      await tester.runAsync(() => _capturePng(key, '04_story_desktop.png'));
      expect(find.text('切回传统页面'), findsOneWidget);
      expect(find.text('科技科普'), findsOneWidget);
      expect(find.text('1/3'), findsOneWidget);

      // A. PC mouse drag upward (PointerDeviceKind.mouse, short -180px drag!) -> switch to slide 1
      final pageCenter = tester.getCenter(find.byType(PageView));
      final mouseDragDown = await tester.startGesture(
        pageCenter,
        kind: PointerDeviceKind.mouse,
      );
      await mouseDragDown.moveBy(const Offset(0, -180));
      await tester.pump();
      await mouseDragDown.up();
      await pumpFrames(tester, 500);
      expect(storyCtr.currentIndex.value, 1);
      expect(find.text('2/3'), findsOneWidget);

      // PC mouse drag downward -> back to slide 0
      final mouseDragUp = await tester.startGesture(
        pageCenter,
        kind: PointerDeviceKind.mouse,
      );
      await mouseDragUp.moveBy(const Offset(0, 180));
      await tester.pump();
      await mouseDragUp.up();
      await pumpFrames(tester, 500);
      expect(storyCtr.currentIndex.value, 0);

      // B. Desktop mouse wheel PointerScrollEvent (using TestPointer mouse hover + scroll)
      final center = tester.getCenter(find.byType(PageView));
      final wheelPointer = TestPointer(2, PointerDeviceKind.mouse);
      await tester.sendEventToBinding(wheelPointer.hover(center));
      await tester.pump();
      await tester.sendEventToBinding(wheelPointer.scroll(const Offset(0, 48)));
      await pumpFrames(tester, 500);
      expect(storyCtr.currentIndex.value, 1);

      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 320)),
      );
      await tester.sendEventToBinding(wheelPointer.scroll(const Offset(0, -48)));
      await pumpFrames(tester, 500);
      expect(storyCtr.currentIndex.value, 0);

      // C. Desktop side rail Up / Down buttons
      await tester.tap(find.byIcon(Icons.keyboard_arrow_down_rounded));
      await pumpFrames(tester, 500);
      expect(storyCtr.currentIndex.value, 1);

      await tester.tap(find.byIcon(Icons.keyboard_arrow_up_rounded));
      await pumpFrames(tester, 500);
      expect(storyCtr.currentIndex.value, 0);

      // D. Keyboard shortcuts (ArrowDown, KeyD, KeyC)
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await pumpFrames(tester, 500);
      expect(storyCtr.currentIndex.value, 1);

      await tester.sendKeyEvent(LogicalKeyboardKey.keyD);
      await tester.pump();
      expect(storyCtr.showDanmaku.value, isFalse);

      await tester.sendKeyEvent(LogicalKeyboardKey.keyC);
      await tester.pump();
      expect(storyCtr.isCleanMode.value, isTrue);
      expect(find.text('退出清屏'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyC);
      await tester.pump();
      expect(storyCtr.isCleanMode.value, isFalse);

      // E. Permanent speed 1.5x -> temporary 2.0x -> restore 1.5x
      storyCtr.setPermanentSpeed(1.5);
      await tester.pump();
      expect(storyCtr.playbackSpeed.value, 1.5);
      storyCtr.startTempSpeed(2.0);
      await tester.pump();
      expect(storyCtr.isTempSpeedActive.value, isTrue);
      expect(storyCtr.playbackSpeed.value, 2.0);
      storyCtr.endTempSpeed();
      await tester.pump();
      expect(storyCtr.isTempSpeedActive.value, isFalse);
      expect(storyCtr.playbackSpeed.value, 1.5);

      // E2. Open PC Right Comment Drawer -> Details & Queue tab (Zero freeze / overflow)
      final commentChip = find.textContaining('评论 (');
      if (commentChip.evaluate().isNotEmpty) {
        await tester.tap(commentChip.first);
      } else {
        storyCtr.toggleRightDrawer(0);
      }
      await pumpFrames(tester, 450);
      expect(storyCtr.isRightDrawerOpen.value, isTrue);
      expect(storyCtr.rightDrawerTab.value, 0);
      await tester.runAsync(() => _capturePng(key, '04_story_pc_drawer.png'));

      final queueTab = find.textContaining('详情与队列');
      expect(queueTab, findsWidgets);
      await tester.tap(queueTab.first);
      await pumpFrames(tester, 450);
      expect(storyCtr.rightDrawerTab.value, 1);
      await tester.runAsync(() => _capturePng(key, '04_story_pc_queue.png'));

      // Close drawer cleanly before switching to mobile
      storyCtr.isRightDrawerOpen.value = false;
      await pumpFrames(tester, 350);

      // F. Mobile portrait screenshot
      await tester.binding.setSurfaceSize(const Size(390, 844));
      await pumpFrames(tester);
      await tester.runAsync(() => _capturePng(key, '04_story_mobile.png'));

      await tester.pumpWidget(const SizedBox.shrink());
      await pumpFrames(tester, 100);
    });
  });

  testWidgets('5. Workshop, Creator, Stats, Podcast, SpaceGarb visual audit', (
    tester,
  ) async {
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.binding.setSurfaceSize(const Size(1280, 800));

    final key = GlobalKey();

    await withUiErrorCheck('Workshop/Creator/Stats/Podcast/SpaceGarb', () async {
      // WorkshopPage Desktop + Mobile
      await tester.pumpWidget(
        GetMaterialApp(
          theme: _buildTheme(Brightness.dark),
          darkTheme: _buildTheme(Brightness.dark),
          themeMode: ThemeMode.dark,
          builder: FlutterSmartDialog.init(),
          home: RepaintBoundary(
            key: key,
            child: WorkshopPage(controller: _StubWorkshopController()),
          ),
        ),
      );
      await pumpFrames(tester);
      await tester.runAsync(() => _capturePng(key, '05_workshop_desktop.png'));
      expect(find.text('每周画廊热门榜单'), findsOneWidget);
      expect(find.text('装机需求广场'), findsOneWidget);
      expect(find.text('日系半厚涂Q版头像定制'), findsOneWidget);

      await tester.binding.setSurfaceSize(const Size(390, 844));
      await pumpFrames(tester);
      await tester.runAsync(() => _capturePng(key, '05_workshop_mobile.png'));

      await tester.binding.setSurfaceSize(const Size(1280, 800));

      debugPrint('[AUDIT] -> 06_creator');
      // CreatorCenterPage & ManuscriptsPage
      await tester.pumpWidget(
        GetMaterialApp(
          theme: _buildTheme(Brightness.dark),
          darkTheme: _buildTheme(Brightness.dark),
          themeMode: ThemeMode.dark,
          builder: FlutterSmartDialog.init(),
          home: RepaintBoundary(key: key, child: const CreatorCenterPage()),
        ),
      );
      await pumpFrames(tester, 400);
      await tester.runAsync(() => _capturePng(key, '06_creator.png'));

      debugPrint('[AUDIT] -> 07_manuscripts');
      await tester.pumpWidget(
        GetMaterialApp(
          theme: _buildTheme(Brightness.dark),
          darkTheme: _buildTheme(Brightness.dark),
          themeMode: ThemeMode.dark,
          builder: FlutterSmartDialog.init(),
          home: RepaintBoundary(key: key, child: const ManuscriptsPage()),
        ),
      );
      await pumpFrames(tester, 400);
      await tester.runAsync(() => _capturePng(key, '07_manuscripts.png'));

      debugPrint('[AUDIT] -> 08_stats');
      // VideoDetailedStatsSheet
      final detail = VideoDetailData(
        bvid: 'BV1xx411c7mD',
        aid: 10001,
        tid: 231,
        tname: '计算机技术',
        title: 'PiliPlus 桌面端完整详细数据透视演示视频',
        duration: 615,
        stat: VideoStat.fromJson({
          'view': 128450,
          'like': 14200,
          'coin': 6320,
          'favorite': 9100,
          'share': 1850,
          'reply': 740,
          'danmaku': 3290,
        }),
      );
      await tester.pumpWidget(
        GetMaterialApp(
          theme: _buildTheme(Brightness.dark),
          darkTheme: _buildTheme(Brightness.dark),
          themeMode: ThemeMode.dark,
          builder: FlutterSmartDialog.init(),
          home: RepaintBoundary(
            key: key,
            child: Scaffold(
              body: VideoDetailedStatsSheet(
                analytics: VideoDetailedAnalytics.fromVideoDetail(detail),
                ownerMid: 100,
              ),
            ),
          ),
        ),
      );
      await pumpFrames(tester, 400);
      debugPrint('[AUDIT] -> capturing 08_stats.png');
      await tester.runAsync(() => _capturePng(key, '08_stats.png'));

      debugPrint('[AUDIT] -> 09_podcast');
      // PodcastPage
      Get
        ..put<PodcastPickController>(_StubPodcastPickController())
        ..put<PodcastRcmdController>(_StubPodcastRcmdController())
        ..put<PodcastHistoryController>(_StubPodcastHistoryController())
        ..put<PodcastFavController>(_StubPodcastFavController());
      await tester.pumpWidget(
        GetMaterialApp(
          theme: _buildTheme(Brightness.dark),
          darkTheme: _buildTheme(Brightness.dark),
          themeMode: ThemeMode.dark,
          builder: FlutterSmartDialog.init(),
          home: RepaintBoundary(key: key, child: const PodcastPage()),
        ),
      );
      await pumpFrames(tester);
      await tester.runAsync(() => _capturePng(key, '09_podcast.png'));

      debugPrint('[AUDIT] -> 10_space_garb');
      // SpaceGarbPage (unauthenticated + populated)
      await tester.pumpWidget(
        GetMaterialApp(
          theme: _buildTheme(Brightness.dark),
          darkTheme: _buildTheme(Brightness.dark),
          themeMode: ThemeMode.dark,
          builder: FlutterSmartDialog.init(),
          home: RepaintBoundary(key: key, child: const SpaceGarbPage()),
        ),
      );
      await pumpFrames(tester);
      expect(find.text('前往登录'), findsOneWidget);

      await tester.pumpWidget(
        GetMaterialApp(
          theme: _buildTheme(Brightness.dark),
          darkTheme: _buildTheme(Brightness.dark),
          themeMode: ThemeMode.dark,
          builder: FlutterSmartDialog.init(),
          home: RepaintBoundary(
            key: key,
            child: SpaceGarbPage(
              key: const ValueKey('space_garb_populated'),
              controller: _StubSpaceGarbController(),
            ),
          ),
        ),
      );
      await pumpFrames(tester);
      await tester.runAsync(() => _capturePng(key, '10_space_garb.png'));
      expect(find.text('2233 幻彩霓虹空间装扮'), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      await pumpFrames(tester, 100);
      Get.reset();
    });
  });

  testWidgets('6. Home & Mine visual audit', (tester) async {
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.binding.setSurfaceSize(const Size(1280, 800));

    final key = GlobalKey();

    await withUiErrorCheck('Home & Mine', () async {
      debugPrint('[AUDIT] -> 11_home');
      // HomePage Desktop & Mobile
      await GStorage.setting.put(SettingBoxKey.autoUpdate, false);
      await GStorage.setting.put(SettingBoxKey.tabBarSort, [1, 2]);
      await GStorage.setting.put(SettingBoxKey.useSideBar, false);
      await GStorage.setting.put(SettingBoxKey.hideTopBar, false);
      Get
        ..put<RcmdController>(_StubRcmdController())
        ..put<HotController>(_StubHotController())
        ..put<MainController>(MainController())
        ..put<HomeController>(HomeController());
      await tester.pumpWidget(
        GetMaterialApp(
          theme: _buildTheme(Brightness.dark),
          darkTheme: _buildTheme(Brightness.dark),
          themeMode: ThemeMode.dark,
          builder: FlutterSmartDialog.init(),
          home: RepaintBoundary(key: key, child: const Scaffold(body: HomePage())),
        ),
      );
      await pumpFrames(tester);
      await tester.runAsync(() => _capturePng(key, '11_home_desktop.png'));
      expect(find.textContaining('Windows 桌面端渲染管线'), findsAtLeastNWidgets(1));

      await tester.binding.setSurfaceSize(const Size(390, 844));
      await pumpFrames(tester);
      await tester.runAsync(() => _capturePng(key, '11_home_mobile.png'));

      await tester.pumpWidget(const SizedBox.shrink());
      await pumpFrames(tester, 100);

      // MinePage Desktop
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      Get.put<MineController>(MineController());
      await tester.pumpWidget(
        GetMaterialApp(
          theme: _buildTheme(Brightness.dark),
          darkTheme: _buildTheme(Brightness.dark),
          themeMode: ThemeMode.dark,
          builder: FlutterSmartDialog.init(),
          home: RepaintBoundary(key: key, child: const Scaffold(body: MinePage())),
        ),
      );
      await pumpFrames(tester, 400);
      await tester.runAsync(() => _capturePng(key, '12_mine_desktop.png'));

      await tester.pumpWidget(const SizedBox.shrink());
      await pumpFrames(tester, 100);
      Get.reset();
    });
  });

  testWidgets('7. Mall, Unified Share Poster & AI Pro Workbench (Branching/Usage/Workspace/Sandbox) audit', (
    tester,
  ) async {
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final key = GlobalKey();

    await withUiErrorCheck('Mall/Share/AgentPro', () async {
      // 13. Partition Chip + Mall Desktop + TogetherWatch + Mobile
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      await tester.pumpWidget(
        GetMaterialApp(
          theme: _buildTheme(Brightness.dark),
          darkTheme: _buildTheme(Brightness.dark),
          themeMode: ThemeMode.dark,
          builder: FlutterSmartDialog.init(),
          home: RepaintBoundary(
            key: key,
            child: MallPage(
              injectedFeed: const [
                MallGoodsItem(
                  itemsId: 1001,
                  name: '初音未来 15th Anniversary 手办 预售特典版',
                  priceDesc: '1299',
                  shopName: '良笑官方旗舰店',
                  shopId: 101,
                  wantCount: 8420,
                  isWished: true,
                  subType: '定金预售',
                  tags: ['独家特典', '顺丰包邮'],
                ),
                MallGoodsItem(
                  itemsId: 1002,
                  name: '2233 幻彩主题机械键盘键帽套装',
                  priceDesc: '239',
                  shopName: '哔哩哔哩会员购自营',
                  shopId: 102,
                  wantCount: 3120,
                  subType: '现货速发',
                  tags: ['PBT热升华', '联名周边'],
                ),
                MallGoodsItem(
                  itemsId: 1003,
                  name: '小电视毛绒抱枕靠垫 柔软亲肤',
                  priceDesc: '89',
                  shopName: '哔哩哔哩周边小店',
                  shopId: 103,
                  wantCount: 5100,
                  tags: ['官方正版'],
                ),
              ],
              injectedCart: const MallCartSummary(totalCount: 1),
              injectedOrders: const [
                MallOrderItem(
                  orderId: 882101,
                  title: '2233娘典藏徽章礼盒',
                  statusDesc: '运输中',
                  totalMoneyDesc: '¥168.00',
                  shopName: '会员购自营店',
                ),
              ],
              injectedFreyaMovies: const [
                FreyaMovieItem(
                  seasonId: 43164,
                  title: '葬送的芙莉莲',
                  badgeText: '独家',
                  rating: '9.9',
                  styles: '奇幻 / 冒险 / 治愈',
                  actors: '种崎敦美 / 市之濑加那',
                  eps: [
                    FreyaEpisodeItem(epId: 742100, indexTitle: '1'),
                    FreyaEpisodeItem(epId: 742101, indexTitle: '2'),
                  ],
                ),
                FreyaMovieItem(
                  seasonId: 28002,
                  title: '你的名字。',
                  badgeText: '限免',
                  rating: '9.8',
                  styles: '爱情 / 奇幻 / 动画电影',
                  actors: '神木隆之介 / 上白石萌音',
                  eps: [
                    FreyaEpisodeItem(epId: 300101, indexTitle: '正片'),
                  ],
                ),
              ],
            ),
          ),
        ),
      );
      await pumpFrames(tester);
      await tester.runAsync(() => _capturePng(key, '14_mall_desktop.png'));

      await tester.tap(find.text('一起看放映厅'));
      await pumpFrames(tester);
      await tester.runAsync(() => _capturePng(key, '14_mall_together.png'));

      await tester.binding.setSurfaceSize(const Size(390, 844));
      await tester.tap(find.text('精选发现'));
      await pumpFrames(tester);
      await tester.runAsync(() => _capturePng(key, '14_mall_mobile.png'));

      // 15. BiliShareSheet QR Poster Card
      await tester.binding.setSurfaceSize(const Size(1024, 800));
      await tester.pumpWidget(
        GetMaterialApp(
          theme: _buildTheme(Brightness.dark),
          darkTheme: _buildTheme(Brightness.dark),
          themeMode: ThemeMode.dark,
          builder: FlutterSmartDialog.init(),
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 520,
                child: RepaintBoundary(
                  key: key,
                  child: BiliShareSheet(
                    payload: const BiliSharePayload(
                      type: BiliShareType.video,
                      title: '【硬核评测】PiliPlus 跨平台架构与全功能实机展示',
                      subtitle: 'UP主: PiliPlus 架构组',
                      url: 'https://www.bilibili.com/video/BV1piliplus?t=135',
                      timestampSuffix: '&p=1',
                      badgeLabel: 'Bilibili 视频 · 精选海报',
                      statsText: '播放 24.8万 · 点赞 1.9万 · 收藏 8400',
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await pumpFrames(tester);
      await tester.runAsync(() => _capturePng(key, '15_share_poster.png'));

      // 16. AI Agent Pro Workbench: Branching < 1/2 >, Quote, Usage Dashboard, Workspace & Sandbox
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      final aiCtr = Get.put(AiAgentController(), permanent: true);
      await tester.runAsync(() => aiCtr.ensureReady());
      aiCtr.recordUsage(
        const AgentUsageRecord(
          id: 'aud_usg_1',
          timestampMs: 1700000000000,
          modelId: 'qwen3.7-plus',
          source: 'chat',
          promptTokens: 4800,
          completionTokens: 1250,
          cachedTokens: 1200,
          latencyMs: 1120,
          toolCallsCount: 4,
          estimatedCostUsd: 0.0068,
        ),
      );
      aiCtr.recordUsage(
        const AgentUsageRecord(
          id: 'aud_usg_2',
          timestampMs: 1700000120000,
          modelId: 'glm-5.3-flash',
          source: 'heartbeat',
          promptTokens: 2100,
          completionTokens: 480,
          latencyMs: 540,
          toolCallsCount: 3,
          estimatedCostUsd: 0.0006,
        ),
      );
      aiCtr.updateAutonomousConfig(
        aiCtr.autonomousConfig.value.copyWith(sandboxDryRun: true),
      );
      aiCtr.sandboxQueue.insert(
        0,
        const SandboxPendingAction(
          id: 'sbx_demo_1',
          createdAtMs: 1700000200000,
          toolName: 'bili_send_reply',
          arguments: {'oid': 117681332, 'message': 'UP 主讲得太透彻了，已点赞收藏！'},
          summary: 'bili_send_reply(oid=117681332)',
          source: 'heartbeat',
        ),
      );
      final u1 = AgentMessage(
        id: 'pro_u1',
        role: AgentMessageRole.user,
        createdAtMs: 1700000000000,
        quotedPreview: '上一条：实时在看人数 1 人与 #2300073 塔露拉分区解析',
        parts: [AgentMessagePart.text('帮我看完当前短视频的 10 个核心画面并回复作者')],
      );
      final a1 = AgentMessage(
        id: 'pro_a1',
        role: AgentMessageRole.assistant,
        createdAtMs: 1700000010000,
        channelUsed: 'ch_openai_default',
        modelUsed: 'qwen3.7-plus',
        latencyMs: 1180,
        usage: const AgentTokenUsage(
          promptTokens: 4200,
          completionTokens: 890,
          totalTokens: 5090,
          cachedTokens: 2940,
        ),
        parts: [
          AgentMessagePart.text(
            '已看完关键帧与高能弹幕：**01:12** 切入了新版本渲染配置对比。\n'
            '因为开启了「沙箱演练模式」，评论回复已安全入队等待你核准发出。',
          ),
        ],
      );
      final sIdx = aiCtr.sessions.indexWhere((s) => s.id == aiCtr.activeSessionId.value);
      aiCtr.sessions[sIdx] = aiCtr.sessions[sIdx].copyWith(
        forkedFromTitle: '主控对话台',
        messages: [u1, a1],
        branchGroups: [
          AgentBranchGroup(
            id: 'br_demo',
            anchorMessageId: 'pro_u1',
            activeIndex: 0,
            variants: [
              [a1],
              [
                a1.copyWith(
                  modelUsed: 'glm-5.3-flash',
                  parts: [AgentMessagePart.text('备选分支：快速要点摘要已完成。')],
                ),
              ],
            ],
          ),
        ],
      );

      await tester.pumpWidget(
        GetMaterialApp(
          theme: _buildTheme(Brightness.dark),
          darkTheme: _buildTheme(Brightness.dark),
          themeMode: ThemeMode.dark,
          builder: FlutterSmartDialog.init(),
          home: RepaintBoundary(key: key, child: const AiAgentPage()),
        ),
      );
      await pumpFrames(tester);
      await tester.runAsync(() => _capturePng(key, '16_ai_pro_branching.png'));

      await tester.tap(find.text('使用数据与账单'));
      await pumpFrames(tester);
      await tester.runAsync(() => _capturePng(key, '16_ai_usage_tab.png'));

      await tester.tap(find.text('工作区与沙箱'));
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 60)),
      );
      await pumpFrames(tester);
      await tester.runAsync(() => _capturePng(key, '16_ai_workspace_sandbox.png'));

      // 17. Material Files UI (Desktop & Mobile)
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      await tester.pumpWidget(
        GetMaterialApp(
          theme: _buildTheme(Brightness.dark),
          darkTheme: _buildTheme(Brightness.dark),
          themeMode: ThemeMode.dark,
          builder: FlutterSmartDialog.init(),
          home: RepaintBoundary(
            key: key,
            child: const FileManagerPage(),
          ),
        ),
      );
      await pumpFrames(tester);
      await tester.runAsync(() => _capturePng(key, '17_file_manager_desktop.png'));

      await tester.binding.setSurfaceSize(const Size(390, 844));
      await pumpFrames(tester);
      await tester.runAsync(() => _capturePng(key, '17_file_manager_mobile.png'));

      // Also capture UGC VideoPartitionChip non-overlap verification row
      await tester.pumpWidget(
        GetMaterialApp(
          theme: _buildTheme(Brightness.dark),
          darkTheme: _buildTheme(Brightness.dark),
          themeMode: ThemeMode.dark,
          home: Scaffold(
            body: Center(
              child: RepaintBoundary(
                key: key,
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const VideoPartitionChip(
                        tname: '日常 #21',
                        tid: 21,
                        compact: true,
                      ),
                      const SizedBox(width: 10),
                      const Text('1人在看'),
                      const SizedBox(width: 10),
                      FilledButton.tonalIcon(
                        onPressed: () {},
                        icon: const Icon(Icons.smart_toy_outlined, size: 16),
                        label: const Text('AI 看视频'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await pumpFrames(tester);

      // 18. Multitask Parking Dock + One UI Freeform Mini-Window + Floating Bubble (Desktop & Mobile)
      final mgr = MultitaskWindowManager.to
        ..dockedTasks.clear()
        ..miniWindows.clear()
        ..setWindowMode(MultitaskWindowMode.inApp);
      mgr.parkTask(
        ParkedTaskEntry(
          id: 'vis_park_mall',
          route: '/mall',
          title: '会员购 · 精选周边',
          subtitle: '已选定手办 ¥328',
          iconCodePoint: Icons.shopping_bag_rounded.codePoint,
          accentColorValue: 0xFFFF6699,
          parkedAtMs: 1700000100000,
        ),
      );
      mgr.parkTask(
        ParkedTaskEntry(
          id: 'vis_park_partition',
          route: '/partition',
          title: '日常分区 (#21)',
          subtitle: '已加载 2 页 · 40 条实时视频',
          iconCodePoint: Icons.tag_rounded.codePoint,
          accentColorValue: 0xFF00A1D6,
          parkedAtMs: 1700000200000,
        ),
      );
      await mgr.openTaskAsMiniWindow(
        ParkedTaskEntry(
          id: 'vis_win_ai',
          route: '/aiAgent',
          title: 'AI 智能体副窗',
          subtitle: '并行推理与多任务协同',
          iconCodePoint: Icons.auto_awesome_rounded.codePoint,
          accentColorValue: 0xFF00A1D6,
          customBuilder: (_) => const AiAgentPage(),
          parkedAtMs: 1700000300000,
        ),
        viewportSize: const Size(1280, 800),
      );
      final miniId = mgr.miniWindows.first.id;
      mgr.updateWindowBounds(
        miniId,
        const Rect.fromLTWH(48, 86, 400, 560),
        const Size(1280, 800),
      );
      mgr.toggleHeaderMenu(miniId);
      mgr.toggleOpacityBar(miniId);
      mgr.isDockExpanded.value = true;

      await tester.binding.setSurfaceSize(const Size(1280, 800));
      await tester.pumpWidget(
        GetMaterialApp(
          theme: _buildTheme(Brightness.dark),
          darkTheme: _buildTheme(Brightness.dark),
          themeMode: ThemeMode.dark,
          builder: FlutterSmartDialog.init(),
          home: RepaintBoundary(
            key: key,
            child: const Stack(
              fit: StackFit.expand,
              children: [
                FileManagerPage(),
                MultitaskOverlayLayer(),
              ],
            ),
          ),
        ),
      );
      await pumpFrames(tester);
      await tester.runAsync(() => _capturePng(key, '18_multitask_dock_desktop.png'));

      mgr.isDockExpanded.value = false;
      mgr.updateWindowBounds(
        miniId,
        const Rect.fromLTWH(34, 96, 322, 470),
        const Size(390, 844),
      );
      await tester.binding.setSurfaceSize(const Size(390, 844));
      await pumpFrames(tester);
      await tester.runAsync(() => _capturePng(key, '18_multitask_miniwindow_mobile.png'));

      await tester.binding.setSurfaceSize(const Size(1280, 800));
      mgr.minimizeToBubble(miniId);
      await pumpFrames(tester);
      await tester.runAsync(() => _capturePng(key, '18_multitask_bubble_desktop.png'));
      mgr.closeAllMiniWindows();

      await mgr.setInAppPipPositionPreset(
        InAppPipPosition.bottomRight,
        viewportSize: const Size(1280, 800),
      );
      await mgr.enterInAppVideoPip(
        title: '应用内画中画 · 四角停靠与记忆位置',
        viewportSize: const Size(1280, 800),
        showToast: false,
      );
      await pumpFrames(tester);
      await tester.runAsync(
        () => _capturePng(key, '18_in_app_video_pip_desktop.png'),
      );
      mgr.closeAllMiniWindows();

      // 19. Upgraded Concurrent CDN Speed Test Dialog screenshot
      final sampleItem = VideoItem(
        id: VideoQuality.high1080.code,
        quality: VideoQuality.high1080,
        baseUrl:
            'https://upos-sz-mirrorcos.bilivideo.com/upgcxcode/01/video.m4s',
        backupUrl: [
          'https://upos-sz-mirrorali.bilivideo.com/upgcxcode/01/video.m4s',
        ],
      );
      await tester.pumpWidget(
        GetMaterialApp(
          theme: _buildTheme(Brightness.dark),
          darkTheme: _buildTheme(Brightness.dark),
          themeMode: ThemeMode.dark,
          home: Scaffold(
            body: RepaintBoundary(
              key: key,
              child: CdnSelectDialog(
                sample: sampleItem,
                dioBuilder: () => Dio()..httpClientAdapter = _VisualFakeCdnAdapter(),
              ),
            ),
          ),
        ),
      );
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 80)),
      );
      await pumpFrames(tester, 120);
      await tester.runAsync(() => _capturePng(key, '19_cdn_speed_dialog.png'));

      await tester.pumpWidget(const SizedBox.shrink());
      await pumpFrames(tester, 100);
      Get.reset();
    });
  });
}

class _VisualFakeCdnAdapter implements HttpClientAdapter {
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    return ResponseBody(
      Stream<Uint8List>.fromFuture(
        Future<Uint8List>.delayed(
          const Duration(milliseconds: 12),
          () => Uint8List(512 * 1024),
        ),
      ),
      206,
      headers: {
        Headers.contentTypeHeader: ['application/octet-stream'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}
