import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:PiliPlus/common/widgets/scroll_physics.dart' show kSpringDescription;
import 'package:PiliPlus/http/init.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/models/common/account_type.dart';
import 'package:PiliPlus/models/common/setting_type.dart';
import 'package:PiliPlus/models/common/theme/theme_type.dart';
import 'package:PiliPlus/models/common/theme/ui_design_style.dart';
import 'package:PiliPlus/models/dynamics/dyn_filter.dart';
import 'package:PiliPlus/models/dynamics/result.dart';
import 'package:PiliPlus/models/dynamics/up.dart';
import 'package:PiliPlus/models/user/info.dart';
import 'package:PiliPlus/pages/about/view.dart';
import 'package:PiliPlus/pages/dynamics/controller.dart';
import 'package:PiliPlus/pages/dynamics/view.dart';
import 'package:PiliPlus/pages/dynamics/widgets/up_panel.dart';
import 'package:PiliPlus/pages/home/controller.dart';
import 'package:PiliPlus/pages/home/view.dart';
import 'package:PiliPlus/pages/main/controller.dart';
import 'package:PiliPlus/pages/main/view.dart' show MainTabViewport;
import 'package:PiliPlus/pages/mine/view.dart';
import 'package:PiliPlus/pages/setting/common_setting.dart';
import 'package:PiliPlus/pages/setting/pages/color_select.dart';
import 'package:PiliPlus/pages/setting/pages/motion_setting.dart';
import 'package:PiliPlus/pages/setting/view.dart';
import 'package:PiliPlus/pages/settings_search/view.dart';
import 'package:PiliPlus/pages/webdav/view.dart';
import 'package:PiliPlus/router/app_page.dart';
import 'package:PiliPlus/services/account_service.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/accounts/account.dart';
import 'package:PiliPlus/utils/accounts/account_manager/account_mgr.dart';
import 'package:PiliPlus/utils/design_style.dart';
import 'package:PiliPlus/utils/motion_utils.dart';
import 'package:PiliPlus/utils/path_utils.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:PiliPlus/utils/theme_utils.dart';
import 'package:dio/dio.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hive_ce/hive.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

class _DynamicsMockHttpAdapter implements HttpClientAdapter {
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final path = options.path;
    Map<String, dynamic> data;
    if (path.contains('portal')) {
      data = {
        'live_users': {
          'count': 1,
          'group': 'live',
          'items': [
            {
              'mid': 9901,
              'uname': '直播测试UP',
              'face': '',
              'room_id': 10086,
              'title': '测试直播间',
            },
          ],
        },
        'up_list': {
          'has_more': false,
          'offset': '',
          'items': [
            {'mid': 101, 'uname': '初始关注A', 'face': '', 'has_update': true},
            {'mid': 102, 'uname': '初始关注B', 'face': '', 'has_update': false},
          ],
        },
      };
    } else if (path.contains('followings')) {
      data = {
        'total': 4,
        'list': [
          {'mid': 101, 'uname': '初始关注A', 'face': ''},
          {'mid': 103, 'uname': '展开关注C', 'face': ''},
          {'mid': 104, 'uname': '展开关注D', 'face': ''},
        ],
      };
    } else if (path.contains('feed/all')) {
      final hasOffset = options.uri.queryParameters.containsKey('offset');
      if (hasOffset) {
        data = {'has_more': false, 'offset': '', 'items': <dynamic>[]};
      } else {
        data = {
          'has_more': false,
          'offset': '',
          'items': [
            {
              'id_str': '1001',
              'type': 'DYNAMIC_TYPE_WORD',
              'visible': true,
              'basic': {'comment_id_str': '1', 'comment_type': 17},
              'modules': {
                'module_author': {
                  'mid': 101,
                  'name': '初始关注A',
                  'face': '',
                  'pub_time': '1小时前',
                  'pub_ts': 1700000000,
                },
                'module_dynamic': {
                  'desc': {'text': '这是一条原创纯文字动态'},
                },
                'module_stat': {
                  'like': {'count': 10, 'status': false},
                  'comment': {'count': 2},
                  'forward': {'count': 1},
                },
              },
            },
            {
              'id_str': '1002',
              'type': 'DYNAMIC_TYPE_FORWARD',
              'visible': true,
              'basic': {'comment_id_str': '2', 'comment_type': 17},
              'modules': {
                'module_author': {
                  'mid': 102,
                  'name': '初始关注B',
                  'face': '',
                  'pub_time': '2小时前',
                  'pub_ts': 1700000000,
                },
                'module_dynamic': {
                  'desc': {'text': '转发一下这个视频'},
                },
                'module_stat': {
                  'like': {'count': 5, 'status': false},
                  'comment': {'count': 1},
                  'forward': {'count': 0},
                },
              },
              'orig': {
                'id_str': '999',
                'type': 'DYNAMIC_TYPE_AV',
                'modules': {
                  'module_author': {'mid': 202, 'name': '原作者', 'face': ''},
                  'module_dynamic': {
                    'major': {
                      'type': 'MAJOR_TYPE_ARCHIVE',
                      'archive': {'title': '原视频标题', 'bvid': 'BV1test', 'cover': ''},
                    },
                  },
                },
              },
            },
          ],
        };
      }
    } else if (path.contains('finger/spi')) {
      data = {'b_3': 'motion-test-b3', 'b_4': 'motion-test-b4'};
    } else {
      data = {'list': <dynamic>[], 'items': <dynamic>[]};
    }

    return ResponseBody.fromString(
      jsonEncode({'code': 0, 'message': '0', 'data': data}),
      200,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

DynamicItemModel _makeDynItem({
  required String id,
  required String type,
  int mid = 100,
  String author = '测试UP',
  String descText = '',
  int? pubTs,
  String? pubTime,
  String? archiveTitle,
  String? opusTitle,
  String? opusSummary,
  List<String> opusPics = const <String>[],
  bool isPgc = false,
  bool isLive = false,
  bool isGoods = false,
  DynamicItemModel? orig,
}) {
  return DynamicItemModel.fromJson({
    'id_str': id,
    'type': type,
    'visible': true,
    'modules': {
      'module_author': {
        'mid': mid,
        'name': author,
        'face': '',
        'pub_ts': ?pubTs,
        'pub_time': ?pubTime,
      },
      'module_dynamic': {
        if (descText.isNotEmpty) 'desc': {'text': descText},
        if (isGoods)
          'additional': {
            'type': 'ADDITIONAL_TYPE_GOODS',
            'goods': {'items': <dynamic>[]},
          },
        if (archiveTitle != null ||
            opusTitle != null ||
            opusSummary != null ||
            opusPics.isNotEmpty ||
            isPgc ||
            isLive)
          'major': {
            if (archiveTitle != null)
              'archive': {'title': archiveTitle, 'bvid': 'BV1xx', 'cover': ''},
            if (opusTitle != null || opusSummary != null || opusPics.isNotEmpty)
              'opus': {
                'title': ?opusTitle,
                if (opusSummary != null) 'summary': {'text': opusSummary},
                if (opusPics.isNotEmpty)
                  'pics': opusPics.map((u) => {'url': u}).toList(),
              },
            if (isPgc) 'pgc': {'title': '新番第1话', 'epid': 123, 'cover': ''},
            if (isLive) 'live': {'title': '直播开播', 'id': 456, 'cover': ''},
          },
      },
    },
    if (orig != null) 'orig': {
      'id_str': orig.idStr,
      'type': orig.type,
      'modules': {
        'module_author': {
          'mid': orig.modules.moduleAuthor?.mid,
          'name': orig.modules.moduleAuthor?.name,
        },
        'module_dynamic': {
          if (orig.modules.moduleDynamic?.desc?.text != null)
            'desc': {'text': orig.modules.moduleDynamic!.desc!.text},
        },
      },
    },
  });
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tempDir;

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('piliplus-motion-dyn-');
    appSupportDirPath = p.join(tempDir.path, 'support');
    tmpDirPath = p.join(tempDir.path, 'tmp');
    downloadPath = p.join(tempDir.path, 'download');
    Directory(appSupportDirPath).createSync(recursive: true);
    Directory(tmpDirPath).createSync(recursive: true);
    Directory(downloadPath).createSync(recursive: true);

    Hive.init(tempDir.path);
    GStorage.regAdapter();
    GStorage.userInfo = await Hive.openBox<UserInfoData>(
      'userInfo_md',
      bytes: Uint8List(0),
    );
    GStorage.setting = await Hive.openBox('setting_md', bytes: Uint8List(0));
    GStorage.video = await Hive.openBox('video_md', bytes: Uint8List(0));
    GStorage.localCache = await Hive.openBox(
      'localCache_md',
      bytes: Uint8List(0),
    );
    GStorage.historyWord = await Hive.openBox(
      'historyWord_md',
      bytes: Uint8List(0),
    );
    GStorage.watchProgress = await Hive.openBox<int>(
      'watchProgress_md',
      bytes: Uint8List(0),
    );
    await GStorage.setting.put(SettingBoxKey.buvid, 'motion-test-buvid');
    HttpOverrides.global = null;
    Request();
    Request.dio
      ..httpClientAdapter = _DynamicsMockHttpAdapter()
      ..transformer = SyncTransformer();
    Request.http11Dio
      ..httpClientAdapter = _DynamicsMockHttpAdapter()
      ..transformer = SyncTransformer();
    await Accounts.init();
    Request.accountManager = AccountManager();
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
    await GStorage.setting.put(SettingBoxKey.buvid, 'motion-test-buvid');
    Accounts.accountMode[AccountType.main.index] = AnonymousAccount();
    Get.put(AccountService(), permanent: true);
  });

  tearDown(Get.reset);

  group('Motion system & settings', () {
    test('AppMotion presets, scale=0 reduced behavior, and spring preset', () async {
      await AppMotion.resetAll();
      expect(AppMotion.enabled, isTrue);
      expect(AppMotion.preset, AppMotionPreset.snappy);

      await AppMotion.setPreset(AppMotionPreset.minimal);
      final minDur = AppMotion.scaleDuration(const Duration(milliseconds: 200));
      expect(minDur.inMilliseconds, lessThan(200));

      await AppMotion.setPreset(AppMotionPreset.reduced);
      expect(AppMotion.isReduced, isTrue);
      expect(AppMotion.heroEnabled, isFalse);
      expect(AppMotion.listAnimation, isFalse);
      expect(
        AppMotion.scaleDuration(
          const Duration(milliseconds: 200),
          allowInReduced: false,
        ),
        Duration.zero,
      );

      await AppMotion.setPreset(AppMotionPreset.snappy);
      await AppMotion.setScale(0.0);
      expect(AppMotion.routeDuration, Duration.zero);
      expect(AppMotion.imageFadeDuration, Duration.zero);

      await AppMotion.applySpringPreset(MotionSpringPreset.elastic);
      expect(kSpringDescription.stiffness, closeTo(304.62, 0.01));
      expect(kSpringDescription.damping, closeTo(29.69, 0.01));

      await AppMotion.resetAll();
      expect(AppMotion.scale, closeTo(0.85, 0.01));
      expect(AppMotion.preset, AppMotionPreset.snappy);
      expect(AppMotion.routeStyle, MotionRouteStyle.fadeForwards);
      expect(
        AppMotion.reverseRouteDuration,
        lessThan(AppMotion.routeDuration),
      );

      await AppMotion.setRouteStyle(MotionRouteStyle.depthZoom);
      expect(AppMotion.routeStyle, MotionRouteStyle.depthZoom);
      await AppMotion.resetAll();
      expect(AppMotion.routeStyle, MotionRouteStyle.fadeForwards);
      expect(AppMotion.routeDuration.inMilliseconds, greaterThanOrEqualTo(180));
      expect(AppMotion.tabDuration.inMilliseconds, greaterThanOrEqualTo(180));
      expect(AppMotion.navIndicatorDuration.inMilliseconds, greaterThan(0));
      expect(AppMotion.navIndicatorDuration.inMilliseconds, lessThan(300));

      final theme = ThemeUtils.getThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFFFB7299)),
        isDynamic: false,
        isDark: false,
      );
      expect(theme.tabBarTheme.dividerColor, Colors.transparent);
      expect(theme.tabBarTheme.indicatorAnimation, TabIndicatorAnimation.elastic);
    });

    testWidgets('AppGetPageRoute honors AppMotion durations and Android transitions', (
      tester,
    ) async {
      await AppMotion.resetAll();
      final page = AppGetPage<void>(
        name: '/motion_probe',
        page: () => const Scaffold(body: Text('目标页内容')),
      );
      await tester.pumpWidget(
        GetMaterialApp(
          theme: ThemeData.dark(useMaterial3: true),
          builder: FlutterSmartDialog.init(),
          defaultTransition: Transition.native,
          home: Builder(
            builder: (context) => Scaffold(
              body: ElevatedButton(
                onPressed: () {
                  final route = page.createRoute(context) as AppGetPageRoute<void>;
                  expect(route.transitionDuration, AppMotion.routeDuration);
                  expect(
                    route.reverseTransitionDuration,
                    AppMotion.reverseRouteDuration,
                  );
                  Navigator.of(context).push(route);
                },
                child: const Text('打开目标页'),
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      for (final rs in MotionRouteStyle.values) {
        await AppMotion.setRouteStyle(rs);
        await tester.tap(find.text('打开目标页'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 220));
        expect(find.text('目标页内容'), findsOneWidget);
        expect(tester.takeException(), isNull);
        Navigator.of(tester.element(find.text('目标页内容'))).pop();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 220));
        expect(tester.takeException(), isNull);
      }

      // Verify AppPageRoute also follows AppMotion durations
      final appRoute = AppPageRoute<void>(
        builder: (_) => const Scaffold(body: Text('设置二级页')),
      );
      expect(appRoute.transitionDuration, AppMotion.routeDuration);
      expect(appRoute.reverseTransitionDuration, AppMotion.reverseRouteDuration);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 50));
      await AppMotion.resetAll();
    });

    testWidgets('MotionSettingPage renders cleanly on mobile portrait & landscape', (
      tester,
    ) async {
      for (final size in const [Size(360, 800), Size(667, 360)]) {
        await tester.binding.setSurfaceSize(size);
        final errors = <FlutterErrorDetails>[];
        final prev = FlutterError.onError;
        FlutterError.onError = errors.add;
        try {
          await tester.pumpWidget(
            GetMaterialApp(
              theme: ThemeData.dark(useMaterial3: true),
              builder: FlutterSmartDialog.init(),
              home: const MotionSettingPage(),
            ),
          );
          await tester.pump(const Duration(milliseconds: 80));
          expect(find.text('动效与过渡设置'), findsOneWidget);
          expect(find.text('开启界面与交互动效'), findsOneWidget);
          expect(errors, isEmpty);
        } finally {
          FlutterError.onError = prev;
        }
      }

      // Interactive preset chip + dialog preview test
      await tester.binding.setSurfaceSize(const Size(360, 800));
      await tester.pumpWidget(
        GetMaterialApp(
          theme: ThemeData.dark(useMaterial3: true),
          builder: FlutterSmartDialog.init(),
          home: const MotionSettingPage(),
        ),
      );
      await tester.pump(const Duration(milliseconds: 80));

      await tester.tap(find.text('灵动弹性'));
      await tester.pump(const Duration(milliseconds: 80));
      expect(AppMotion.preset, AppMotionPreset.bouncy);

      final previewBtn = find.text('测试弹窗');
      await tester.scrollUntilVisible(
        previewBtn,
        250,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(previewBtn);
      await tester.pump(const Duration(milliseconds: 220));
      await tester.tap(previewBtn);
      await tester.pump(const Duration(milliseconds: 220));
      expect(find.textContaining('弹窗过渡 ·'), findsOneWidget);
      await tester.tap(find.text('关闭预览'));
      await tester.pump(const Duration(milliseconds: 220));
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 80));
    });

    testWidgets('SettingsSearchPage indexes motion & dynamics settings', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(360, 800));
      await tester.pumpWidget(
        GetMaterialApp(
          theme: ThemeData.dark(useMaterial3: true),
          builder: FlutterSmartDialog.init(),
          home: const SettingsSearchPage(),
        ),
      );
      await tester.pump(const Duration(milliseconds: 80));
      await tester.tap(find.text('动效'));
      await tester.pump(const Duration(milliseconds: 120));
      expect(find.text('动效与过渡总控 · 高级动画配置'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 50));
    });
  });

  group('Dynamics follow list bug fix & filtering', () {
    test('DynamicsController falls back to followings and deduplicates across pages', () async {
      await GStorage.setting.put(SettingBoxKey.dynamicsShowAllFollowedUp, false);
      final ctr = DynamicsController();
      var followingsCalls = 0;
      ctr.debugFetchUpOverride = (useFollowings, page, offset) async {
        if (!useFollowings && offset == null) {
          return Success(
            FollowUpModel.fromJson({
              'live_users': {'count': 0, 'items': <dynamic>[]},
              'up_list': {
                'has_more': false,
                'offset': '',
                'items': [
                  {'mid': 1, 'uname': 'Recent1'},
                  {'mid': 2, 'uname': 'Recent2'},
                ],
              },
            }),
          );
        }
        followingsCalls++;
        if (page == 1) {
          // 50 items where 2 duplicate initial list -> page 1 still adds 48 new
          final items = [
            {'mid': 1, 'uname': 'Recent1'},
            {'mid': 2, 'uname': 'Recent2'},
            for (var m = 100; m < 148; m++) {'mid': m, 'uname': 'Up$m'},
          ];
          return Success(
            FollowUpModel.fromFollowList({'total': 52, 'list': items}),
          );
        }
        return Success(
          FollowUpModel.fromFollowList({
            'total': 52,
            'list': [
              {'mid': 200, 'uname': 'FinalUp1'},
              {'mid': 201, 'uname': 'FinalUp2'},
            ],
          }),
        );
      };

      await ctr.queryData(true);
      expect(ctr.loadingState.value.dataOrNull?.upList?.length, 2);
      expect(ctr.hasMoreFollowUp.value, isTrue);

      await ctr.ensureLoadMoreUp();
      expect(followingsCalls, 1);
      expect(ctr.loadingState.value.dataOrNull?.upList?.length, 50);
      expect(ctr.allFollowingsLoaded.value, isFalse);

      await ctr.ensureLoadMoreUp();
      expect(followingsCalls, 2);
      expect(ctr.loadingState.value.dataOrNull?.upList?.length, 52);
      expect(ctr.allFollowingsLoaded.value, isTrue);
      expect(ctr.hasMoreFollowUp.value, isFalse);
    });

    test('DynamicFilterCriteria filters media types, time range, repost/goods, and keywords', () {
      const now = 1700100000;
      final items = [
        _makeDynItem(
          id: '1',
          type: 'DYNAMIC_TYPE_AV',
          mid: 10,
          author: '影视飓风',
          descText: '画质对比测试',
          archiveTitle: '4K HDR 实测',
          pubTs: now - 3600,
        ),
        _makeDynItem(
          id: '2',
          type: 'DYNAMIC_TYPE_DRAW',
          mid: 11,
          author: '画师A',
          opusTitle: '插画合集',
          opusPics: const ['https://example.com/1.jpg'],
          pubTs: now - 5 * 86400,
        ),
        _makeDynItem(
          id: '3',
          type: 'DYNAMIC_TYPE_WORD',
          mid: 12,
          author: '日常UP',
          descText: '今天天气不错',
          isGoods: true,
          pubTs: now - 2 * 86400,
        ),
        _makeDynItem(
          id: '4',
          type: 'DYNAMIC_TYPE_FORWARD',
          mid: 13,
          author: '转发君',
          descText: '快来看',
          pubTs: now - 100,
          orig: _makeDynItem(
            id: '40',
            type: 'DYNAMIC_TYPE_WORD',
            mid: 99,
            author: '原作者',
            descText: '抽奖送好礼',
          ),
        ),
        _makeDynItem(
          id: '5',
          type: 'DYNAMIC_TYPE_LIVE',
          mid: 14,
          author: '主播B',
          isLive: true,
          pubTs: now - 1000,
        ),
      ];

      expect(
        const DynamicFilterCriteria(mediaType: DynamicFilterMediaType.video)
            .apply(items, nowSeconds: now)
            .map((e) => e.idStr)
            .toList(),
        ['1'],
      );
      expect(
        const DynamicFilterCriteria(
          mediaType: DynamicFilterMediaType.opusOrArticle,
        ).apply(items, nowSeconds: now).map((e) => e.idStr).toList(),
        ['2'],
      );
      expect(
        const DynamicFilterCriteria(mediaType: DynamicFilterMediaType.textOnly)
            .apply(items, nowSeconds: now)
            .map((e) => e.idStr)
            .toList(),
        ['3'],
      );
      expect(
        const DynamicFilterCriteria(mediaType: DynamicFilterMediaType.pgcOrLive)
            .apply(items, nowSeconds: now)
            .map((e) => e.idStr)
            .toList(),
        ['5'],
      );
      expect(
        const DynamicFilterCriteria(
          hideRepost: true,
          hideGoods: true,
          timeRange: DynamicFilterTimeRange.threeDays,
        ).apply(items, nowSeconds: now).map((e) => e.idStr).toList(),
        ['1', '5'],
      );
      expect(
        const DynamicFilterCriteria(keyword: 'hdr 影视')
            .apply(items, nowSeconds: now)
            .map((e) => e.idStr)
            .toList(),
        ['1'],
      );
      expect(
        const DynamicFilterCriteria(keyword: '抽奖')
            .apply(items, nowSeconds: now)
            .map((e) => e.idStr)
            .toList(),
        ['4'],
      );
      expect(
        const DynamicFilterCriteria(onlyUpMid: 11)
            .apply(items, nowSeconds: now)
            .map((e) => e.idStr)
            .toList(),
        ['2'],
      );
    });

    testWidgets(
      'DynamicsPage & top UpPanel expand on downward drag and toggle filters cleanly on mobile',
      (tester) async {
        void seedLoggedInAccount() {
          Accounts.accountMode[AccountType.main.index] = LoginAccount(
            BiliCookieJar.fromJson({
              'DedeUserID': '123456',
              'SESSDATA': 'mock_sess',
              'bili_jct': 'mock_csrf',
            }),
            'mock_token',
            'mock_refresh',
            const {AccountType.main},
          );
          if (!Get.isRegistered<AccountService>()) {
            Get.put(AccountService(), permanent: true);
          }
          if (!Get.isRegistered<MainController>()) {
            Get.put(MainController());
          }
        }

        seedLoggedInAccount();
        for (final size in const [Size(360, 800), Size(667, 360)]) {
          await GStorage.setting.put(
            SettingBoxKey.upPanelPosition,
            0, // top
          );
          await tester.binding.setSurfaceSize(size);
          final errors = <FlutterErrorDetails>[];
          final prev = FlutterError.onError;
          FlutterError.onError = errors.add;
          try {
            await tester.pumpWidget(
              GetMaterialApp(
                theme: ThemeData.dark(useMaterial3: true),
                builder: FlutterSmartDialog.init(),
                home: const DynamicsPage(),
              ),
            );
            await tester.pump(const Duration(milliseconds: 120));
            await tester.pump(const Duration(milliseconds: 120));

            expect(find.byType(UpPanel), findsOneWidget);
            expect(
              find.descendant(
                of: find.byType(UpPanel),
                matching: find.textContaining('初始关注A'),
              ),
              findsOneWidget,
            );
            expect(errors, isEmpty);
          } finally {
            FlutterError.onError = prev;
            await tester.pumpWidget(const SizedBox.shrink());
            Get.reset();
            seedLoggedInAccount();
          }
        }

        // Now test downward swipe on mobile top UpPanel expands sheet & remaining UPs,
        // and filter bar toggles cleanly.
        await tester.binding.setSurfaceSize(const Size(360, 800));
        await tester.pumpWidget(
          GetMaterialApp(
            theme: ThemeData.dark(useMaterial3: true),
            builder: FlutterSmartDialog.init(),
            home: const DynamicsPage(),
          ),
        );
        await tester.pump(const Duration(milliseconds: 120));
        await tester.pump(const Duration(milliseconds: 120));

        // Swipe down ("下滑") over the top UpPanel
        await tester.drag(find.byType(UpPanel), const Offset(0, 95));
        await tester.pump(const Duration(milliseconds: 120));
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.textContaining('全部关注 UP 主'), findsOneWidget);
        expect(find.text('展开关注C'), findsOneWidget);
        expect(find.text('展开关注D'), findsOneWidget);

        // Close bottom sheet
        await tester.tap(find.byTooltip('关闭'));
        await tester.pump(const Duration(milliseconds: 280));

        // Open filter bar via filter button and test live Hide Repost + Live Layout toggle
        await tester.tap(find.byTooltip('筛选与查找'));
        await tester.pump(const Duration(milliseconds: 120));
        await tester.pump(const Duration(milliseconds: 220));
        expect(find.text('隐藏转发'), findsOneWidget);
        expect(find.text('屏蔽带货'), findsOneWidget);

        final dynCtr = Get.find<DynamicsController>();
        expect(dynCtr.showFilterBar.value, isTrue);
        await tester.tap(find.text('隐藏转发'));
        await tester.pump(const Duration(milliseconds: 100));
        expect(dynCtr.filterCriteria.value.hideRepost, isTrue);

        dynCtr
          ..toggleWaterfallFlow()
          ..toggleCompactMode();
        await tester.pump(const Duration(milliseconds: 100));
        expect(dynCtr.compactMode.value, isTrue);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 250));
      },
    );

    testWidgets(
      'Settings UI 2.0 quick hub, CommonSetting grouped filter, WebDAV & About render cleanly across desktop and mobile',
      (tester) async {
        addTearDown(() => tester.binding.setSurfaceSize(null));

        // 1. Desktop split pane (1280x800) with Quick Control Hub + live ThemeMode switch
        await tester.binding.setSurfaceSize(const Size(1280, 800));
        await tester.pumpWidget(
          GetMaterialApp(
            theme: ThemeData.light(useMaterial3: true),
            darkTheme: ThemeData.dark(useMaterial3: true),
            builder: FlutterSmartDialog.init(),
            home: const SettingPage(),
          ),
        );
        await tester.pump(const Duration(milliseconds: 150));

        expect(find.text('快捷控制'), findsOneWidget);
        expect(find.text('深色'), findsOneWidget);
        expect(find.text('动效与过渡'), findsOneWidget);
        expect(find.text('筛选本页设置项...'), findsOneWidget);

        await tester.tap(find.text('深色'));
        await tester.pump(const Duration(milliseconds: 120));
        expect(Pref.themeType, ThemeType.dark);

        // 2. CommonSetting in-page filter box at mobile width (360x800)
        await tester.binding.setSurfaceSize(const Size(360, 800));
        await tester.pumpWidget(
          GetMaterialApp(
            theme: ThemeData.dark(useMaterial3: true),
            builder: FlutterSmartDialog.init(),
            home: const CommonSetting(settingType: SettingType.extraSetting),
          ),
        );
        await tester.pump(const Duration(milliseconds: 150));
        await tester.enterText(find.byType(TextField), '分享');
        await tester.pump(const Duration(milliseconds: 100));
        expect(find.text('净化分享链接'), findsNothing);
        expect(find.text('使用网页卡片分享'), findsOneWidget);

        // 3. WebDAV & About cards render without overflow at desktop & mobile
        for (final size in const [Size(360, 800), Size(1280, 800)]) {
          await tester.binding.setSurfaceSize(size);
          await tester.pumpWidget(
            GetMaterialApp(
              theme: ThemeData.dark(useMaterial3: true),
              builder: FlutterSmartDialog.init(),
              home: const WebDavSettingPage(),
            ),
          );
          await tester.pump(const Duration(milliseconds: 80));
          expect(find.text('WebDAV 服务器凭据'), findsOneWidget);
          expect(tester.takeException(), isNull);

          await tester.pumpWidget(
            GetMaterialApp(
              theme: ThemeData.dark(useMaterial3: true),
              builder: FlutterSmartDialog.init(),
              home: const AboutPage(),
            ),
          );
          await tester.pump(const Duration(milliseconds: 80));
          expect(find.text('当前版本'), findsOneWidget);
          expect(tester.takeException(), isNull);
        }

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 80));
      },
    );
  });

  group('UiDesignStyle (Material / Miuix / Fluent) & sidebar animations', () {
    test(
      'AppDesignTokens and ThemeUtils differentiate Material, Miuix, and Fluent structurally',
      () async {
        final seedScheme = ColorScheme.fromSeed(
          seedColor: const Color(0xFF0066CC),
        );

        await AppDesign.setStyle(UiDesignStyle.material);
        expect(Pref.uiDesignStyle, UiDesignStyle.material);
        final matTheme = ThemeUtils.getThemeData(
          colorScheme: seedScheme,
          isDynamic: false,
          isDark: false,
        );
        final matTokens = matTheme.extension<AppDesignTokens>()!;
        expect(matTokens.isMaterial, isTrue);
        expect(matTokens.useSquircle, isFalse);
        expect(matTokens.useLargeHeader, isFalse);
        expect(matTokens.useCardNavWrapper, isTrue);

        await AppDesign.setStyle(UiDesignStyle.miuix);
        expect(Pref.uiDesignStyle, UiDesignStyle.miuix);
        final miuixTheme = ThemeUtils.getThemeData(
          colorScheme: seedScheme,
          isDynamic: false,
          isDark: false,
        );
        final miuixTokens = miuixTheme.extension<AppDesignTokens>()!;
        expect(miuixTokens.isMiuix, isTrue);
        expect(miuixTokens.useSquircle, isTrue);
        expect(miuixTokens.useLargeHeader, isTrue);
        expect(miuixTokens.cardBorderWidth, 0.0);
        expect(miuixTokens.cardRadius, 16.0);
        expect(miuixTokens.cardShape(), isA<RoundedSuperellipseBorder>());
        expect(miuixTheme.scaffoldBackgroundColor, const Color(0xFFF7F7F7));
        expect(
          miuixTheme.navigationBarTheme.indicatorColor,
          Colors.transparent,
        );

        await AppDesign.setStyle(UiDesignStyle.fluent);
        expect(Pref.uiDesignStyle, UiDesignStyle.fluent);
        final fluentTheme = ThemeUtils.getThemeData(
          colorScheme: seedScheme,
          isDynamic: false,
          isDark: false,
        );
        final fluentTokens = fluentTheme.extension<AppDesignTokens>()!;
        expect(fluentTokens.isFluent, isTrue);
        expect(fluentTokens.useSquircle, isFalse);
        expect(fluentTokens.useLargeHeader, isTrue);
        expect(fluentTokens.useCardNavWrapper, isFalse);
        expect(fluentTokens.cardBorderWidth, 1.0);
        expect(fluentTokens.cardRadius, 8.0);
        expect(fluentTokens.controlRadius, 4.0);
        expect(fluentTokens.cardShape(), isA<RoundedRectangleBorder>());
        expect(fluentTheme.dividerTheme.space, 1);
        expect(miuixTheme.splashFactory, NoSplash.splashFactory);
        expect(fluentTheme.splashFactory, NoSplash.splashFactory);
        expect(matTheme.splashFactory, InkRipple.splashFactory);

        await AppDesign.setStyle(UiDesignStyle.material);
      },
    );

    testWidgets(
      'DesignSwitch toggles across Material, Miuix capsule, and Fluent WinUI 3 styles',
      (tester) async {
        final lightScheme = ColorScheme.fromSeed(
          seedColor: const Color(0xFF0078D4),
        );

        for (final style in UiDesignStyle.values) {
          await AppDesign.setStyle(style);
          bool current = false;
          await tester.pumpWidget(
            MaterialApp(
              key: ValueKey(style),
              theme: ThemeUtils.getThemeData(
                colorScheme: lightScheme,
                isDynamic: false,
                isDark: false,
              ),
              home: Scaffold(
                body: Center(
                  child: StatefulBuilder(
                    builder: (context, setState) => DesignSwitch(
                      value: current,
                      onChanged: (v) => setState(() => current = v),
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pump(const Duration(milliseconds: 50));

          if (style == UiDesignStyle.material) {
            expect(find.byType(Switch), findsOneWidget);
          } else {
            expect(find.byType(Switch), findsNothing);
            expect(find.byType(DesignSwitch), findsOneWidget);
          }

          await tester.tap(find.byType(DesignSwitch));
          await tester.pump(const Duration(milliseconds: 220));
          expect(
            current,
            isTrue,
            reason: 'DesignSwitch should toggle in style ${style.name}',
          );
          expect(tester.takeException(), isNull);
        }

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 50));
      },
    );

    testWidgets(
      'SettingPage switches Material/Miuix/Fluent live and animates split-pane sidebar category changes',
      (tester) async {
        addTearDown(() async {
          await AppDesign.setStyle(UiDesignStyle.material);
          await tester.binding.setSurfaceSize(null);
        });

        final lightSeed = ColorScheme.fromSeed(
          seedColor: const Color(0xFF0078D4),
        );
        final darkSeed = ColorScheme.fromSeed(
          seedColor: const Color(0xFF0078D4),
          brightness: Brightness.dark,
        );

        await tester.binding.setSurfaceSize(const Size(1280, 800));
        await tester.pumpWidget(
          ValueListenableBuilder<int>(
            valueListenable: AppMotion.version,
            builder: (context, _, _) => GetMaterialApp(
              theme: ThemeUtils.getThemeData(
                colorScheme: lightSeed,
                isDynamic: false,
                isDark: false,
              ),
              darkTheme: ThemeUtils.getThemeData(
                colorScheme: darkSeed,
                isDynamic: false,
                isDark: true,
              ),
              builder: FlutterSmartDialog.init(),
              home: const SettingPage(),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 160));

        expect(find.text('Material'), findsOneWidget);
        expect(find.text('Miuix'), findsOneWidget);
        expect(find.text('Fluent'), findsOneWidget);
        expect(find.byType(DesignSplitContentSwitcher), findsOneWidget);

        // Switch to Miuix style
        await tester.tap(find.text('Miuix'));
        await tester.pump(const Duration(milliseconds: 180));
        expect(Pref.uiDesignStyle, UiDesignStyle.miuix);
        expect(tester.takeException(), isNull);

        // Switch to Fluent WinUI 3 flat sidebar style
        await tester.tap(find.text('Fluent'));
        await tester.pump(const Duration(milliseconds: 180));
        expect(Pref.uiDesignStyle, UiDesignStyle.fluent);
        expect(tester.takeException(), isNull);

        // Switch sidebar option to trigger animated split-pane content transition
        await tester.ensureVisible(find.text('播放器设置'));
        await tester.tap(find.text('播放器设置'));
        await tester.pump(const Duration(milliseconds: 80));
        await tester.pump(const Duration(milliseconds: 240));
        expect(find.text('播放器设置'), findsWidgets);
        expect(tester.takeException(), isNull);

        // Mobile narrow width check under Fluent & Miuix
        await tester.binding.setSurfaceSize(const Size(360, 800));
        await tester.pump(const Duration(milliseconds: 150));
        expect(tester.takeException(), isNull);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 120));
      },
    );

    testWidgets(
      'ColorSelectPage switches 3 design styles and renders differentiated live preview without overflow',
      (tester) async {
        addTearDown(() async {
          await AppDesign.setStyle(UiDesignStyle.material);
          await tester.binding.setSurfaceSize(null);
        });

        final lightSeed = ColorScheme.fromSeed(
          seedColor: const Color(0xFFFB7299),
        );
        final darkSeed = ColorScheme.fromSeed(
          seedColor: const Color(0xFFFB7299),
          brightness: Brightness.dark,
        );

        await tester.binding.setSurfaceSize(const Size(1080, 900));
        await tester.pumpWidget(
          ValueListenableBuilder<int>(
            valueListenable: AppMotion.version,
            builder: (context, _, _) => GetMaterialApp(
              theme: ThemeUtils.getThemeData(
                colorScheme: lightSeed,
                isDynamic: false,
                isDark: false,
              ),
              darkTheme: ThemeUtils.getThemeData(
                colorScheme: darkSeed,
                isDynamic: false,
                isDark: true,
              ),
              builder: FlutterSmartDialog.init(),
              home: const ColorSelectPage(),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 160));

        expect(find.text('Material Design'), findsOneWidget);
        expect(find.text('澎湃 Miuix'), findsOneWidget);
        expect(find.text('WinUI Fluent'), findsOneWidget);

        await tester.tap(find.text('澎湃 Miuix'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 260));
        expect(Pref.uiDesignStyle, UiDesignStyle.miuix);
        final scrollableFinder = find.byType(Scrollable).first;
        await tester.scrollUntilVisible(
          find.text('澎湃视界'),
          250,
          scrollable: scrollableFinder,
        );
        expect(find.text('澎湃视界'), findsOneWidget);
        expect(tester.takeException(), isNull);

        await tester.scrollUntilVisible(
          find.text('WinUI Fluent'),
          -250,
          scrollable: scrollableFinder,
        );
        await tester.tap(find.text('WinUI Fluent'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 260));
        expect(Pref.uiDesignStyle, UiDesignStyle.fluent);
        await tester.scrollUntilVisible(
          find.text('实时交互预览'),
          250,
          scrollable: scrollableFinder,
        );
        expect(find.text('澎湃视界'), findsNothing);
        expect(tester.takeException(), isNull);

        // Mobile narrow portrait sanity check under non-default style
        await tester.binding.setSurfaceSize(const Size(360, 800));
        await tester.pump(const Duration(milliseconds: 160));
        expect(tester.takeException(), isNull);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 120));
      },
    );

    testWidgets(
      'MainController + MainTabViewport switching Home -> Hot -> Mine -> Home & rapid reversals never desync or freeze',
      (tester) async {
        addTearDown(() async {
          await AppDesign.setStyle(UiDesignStyle.material);
          await AppMotion.resetAll();
          await tester.binding.setSurfaceSize(null);
        });
        await tester.binding.setSurfaceSize(const Size(1280, 800));
        // 即使开启 mainTabBarView（以往触发 TabBarView 冻结的选项）也走唯一真相源视口
        await GStorage.setting.put(SettingBoxKey.mainTabBarView, true);

        final mainCtr = Get.put(MainController());
        expect(mainCtr.mainTabBarView, isTrue);

        final isVertical = true.obs;
        await tester.pumpWidget(
          ValueListenableBuilder<int>(
            valueListenable: AppMotion.version,
            builder: (context, _, _) => GetMaterialApp(
              theme: ThemeUtils.getThemeData(
                colorScheme: ColorScheme.fromSeed(
                  seedColor: const Color(0xFF0078D4),
                ),
                isDynamic: false,
                isDark: false,
              ),
              darkTheme: ThemeUtils.getThemeData(
                colorScheme: ColorScheme.fromSeed(
                  seedColor: const Color(0xFF0078D4),
                  brightness: Brightness.dark,
                ),
                isDynamic: false,
                isDark: true,
              ),
              themeMode: ThemeMode.dark,
              builder: FlutterSmartDialog.init(),
              home: Scaffold(
                body: Row(
                  children: [
                    Obx(
                      () => Column(
                        children: [
                          for (int i = 0; i < mainCtr.navigationBars.length; i++)
                            TextButton(
                              onPressed: () => mainCtr.setIndex(i),
                              child: Text(
                                'NAV_${mainCtr.navigationBars[i].label}_${mainCtr.selectedIndex.value == i}',
                              ),
                            ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: Obx(
                        () => MainTabViewport(
                          selectedIndex: mainCtr.selectedIndex.value,
                          transitionSeq: mainCtr.navSwitchSeq.value,
                          tabs: mainCtr.navigationBars,
                          isVertical: isVertical.value,
                          useStrongSlide: mainCtr.mainTabBarView,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 160));

        expect(find.byType(ClipRect), findsWidgets);
        // 1. 在首页内切换到「热门」
        final hotTab = find.text('热门');
        expect(hotTab, findsOneWidget);
        await tester.tap(hotTab);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 260));
        final homeCtr = Get.find<HomeController>();
        expect(homeCtr.tabs[homeCtr.tabController.index].label, '热门');

        // 2. 非相邻跳转：首页(0) -> 我的(2)
        await tester.tap(find.text('NAV_我的_false'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        expect(mainCtr.selectedIndex.value, 2);
        expect(find.byType(MinePage), findsOneWidget);
        expect(find.byType(HomePage), findsNothing);
        expect(find.byType(HomePage, skipOffstage: false), findsOneWidget);

        // 3. 再次点击当前页与返回首页，Home 的「热门」状态保持不变
        await tester.tap(find.text('NAV_我的_true'));
        await tester.pump(const Duration(milliseconds: 80));
        expect(mainCtr.selectedIndex.value, 2);
        expect(find.byType(MinePage), findsOneWidget);

        await tester.tap(find.text('NAV_首页_false'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        expect(mainCtr.selectedIndex.value, 0);
        expect(find.byType(HomePage), findsOneWidget);
        expect(find.byType(MinePage), findsNothing);
        expect(homeCtr.tabs[homeCtr.tabController.index].label, '热门');

        // 4. 极速反向打断连点（20ms 内 0 -> 2 -> 0 -> 1 -> 2），绝不卡死在首页
        mainCtr.setIndex(2);
        await tester.pump(const Duration(milliseconds: 20));
        mainCtr.setIndex(0);
        await tester.pump(const Duration(milliseconds: 20));
        mainCtr.setIndex(1);
        await tester.pump(const Duration(milliseconds: 20));
        mainCtr.setIndex(2);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 320));
        expect(mainCtr.selectedIndex.value, 2);
        expect(find.byType(MinePage), findsOneWidget);
        expect(find.byType(HomePage), findsNothing);

        // 5. 在「我的」页实时切换设计风格（Material -> Miuix -> Fluent），不回弹重置回首页
        await AppDesign.setStyle(UiDesignStyle.miuix);
        await tester.pump(const Duration(milliseconds: 150));
        expect(mainCtr.selectedIndex.value, 2);
        expect(find.byType(MinePage), findsOneWidget);

        await AppDesign.setStyle(UiDesignStyle.fluent);
        await tester.pump(const Duration(milliseconds: 150));
        isVertical.value = false;
        await tester.pump(const Duration(milliseconds: 80));
        expect(mainCtr.selectedIndex.value, 2);
        expect(find.byType(MinePage), findsOneWidget);

        // 6. 关闭页面切换动画后仍严格同步
        await GStorage.setting.put(SettingBoxKey.motionNavTabTransition, false);
        mainCtr.setIndex(1);
        await tester.pump();
        expect(mainCtr.selectedIndex.value, 1);
        expect(find.text('全部'), findsOneWidget);
        mainCtr.setIndex(2);
        await tester.pump();
        expect(find.byType(MinePage), findsOneWidget);
        mainCtr.setIndex(0);
        await tester.pump();
        expect(find.byType(HomePage), findsOneWidget);
        expect(tester.takeException(), isNull);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 150));
      },
    );

    testWidgets(
      'DesignTabBar adapts natively across Material, Miuix, and Fluent without MD ripples',
      (tester) async {
        addTearDown(() => AppDesign.setStyle(UiDesignStyle.material));

        for (final style in UiDesignStyle.values) {
          await AppDesign.setStyle(style);
          await tester.pumpWidget(
            MaterialApp(
              key: ValueKey('tab_style_${style.name}'),
              theme: ThemeUtils.getThemeData(
                colorScheme: ColorScheme.fromSeed(
                  seedColor: const Color(0xFF0078D4),
                ),
                isDynamic: false,
                isDark: false,
              ),
              home: DefaultTabController(
                length: 3,
                child: Scaffold(
                  body: Builder(
                    builder: (context) => DesignTabBar(
                      controller: DefaultTabController.of(context),
                      labels: const ['推荐', '热门', '番剧'],
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pump(const Duration(milliseconds: 80));

          expect(find.byType(TabBar), findsNothing);
          expect(find.byType(DesignTabBar), findsOneWidget);

          await tester.tap(find.text('番剧'));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 280));
          final tabCtr = DefaultTabController.of(
            tester.element(find.byType(DesignTabBar)),
          );
          expect(tabCtr.index, 2);
          final positioned = find.descendant(
            of: find.byType(DesignTabBar),
            matching: find.byType(AnimatedPositioned),
          );
          expect(positioned, findsWidgets);
          final lastPos = tester.widget<AnimatedPositioned>(positioned.last);
          expect(lastPos.left, isNotNull);
          expect(lastPos.left!, greaterThan(40));
          expect(tester.takeException(), isNull);
        }

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 60));
      },
    );

    testWidgets(
      'DesignSplitContentSwitcher single-child transition never attaches ScrollController twice on rapid switches',
      (tester) async {
        final scrollCtr = ScrollController();
        addTearDown(scrollCtr.dispose);
        int active = 0;
        late void Function(VoidCallback) outerSetState;

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: StatefulBuilder(
                builder: (context, setState) {
                  outerSetState = setState;
                  return DesignSplitContentSwitcher(
                    childKey: ValueKey('pane_$active'),
                    direction: active == 0 ? -1 : 1,
                    child: ListView(
                      controller: scrollCtr,
                      children: [
                        ListTile(title: Text('PANE_$active')),
                      ],
                    ),
                  );
                },
              ),
            ),
          ),
        );
        await tester.pump();
        expect(find.text('PANE_0'), findsOneWidget);

        // Rapid A -> B -> A inside single transition window
        outerSetState(() => active = 1);
        await tester.pump(const Duration(milliseconds: 30));
        expect(scrollCtr.positions.length, 1);
        expect(find.text('PANE_1'), findsOneWidget);

        outerSetState(() => active = 0);
        await tester.pump(const Duration(milliseconds: 40));
        expect(scrollCtr.positions.length, 1);
        expect(find.text('PANE_0'), findsOneWidget);
        expect(tester.takeException(), isNull);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 60));
      },
    );
  });
}
