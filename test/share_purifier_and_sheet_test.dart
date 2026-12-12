import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:PiliPlus/common/widgets/share/bili_share_sheet.dart';
import 'package:PiliPlus/http/init.dart';
import 'package:PiliPlus/http/share.dart';
import 'package:PiliPlus/models/common/account_type.dart';
import 'package:PiliPlus/models/common/setting_type.dart';
import 'package:PiliPlus/models/user/info.dart';
import 'package:PiliPlus/services/account_service.dart';
import 'package:PiliPlus/services/share_card_service.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/accounts/account.dart';
import 'package:PiliPlus/utils/accounts/account_manager/account_mgr.dart';
import 'package:PiliPlus/utils/share_purifier.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:dio/dio.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hive_ce/hive.dart';
import 'package:material_ui/material_ui.dart';

class _ShareStubHttpAdapter implements HttpClientAdapter {
  _ShareStubHttpAdapter(this.handler);

  final ResponseBody Function(RequestOptions options) handler;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async => handler(options);

  @override
  void close({bool force = false}) {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tempDir;

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('piliplus-share-test-');
    Hive.init(tempDir.path);
    GStorage.regAdapter();
    GStorage.userInfo = await Hive.openBox<UserInfoData>(
      'userInfo_share',
      bytes: Uint8List(0),
    );
    GStorage.setting = await Hive.openBox('setting_share', bytes: Uint8List(0));
    GStorage.video = await Hive.openBox('video_share', bytes: Uint8List(0));
    GStorage.localCache = await Hive.openBox(
      'localCache_share',
      bytes: Uint8List(0),
    );
    GStorage.historyWord = await Hive.openBox(
      'historyWord_share',
      bytes: Uint8List(0),
    );
    GStorage.watchProgress = await Hive.openBox<int>(
      'watchProgress_share',
      bytes: Uint8List(0),
    );
    await Accounts.init();
    HttpOverrides.global = null;
    Request();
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
    Accounts.accountMode[AccountType.main.index] = AnonymousAccount();
    Get.put(AccountService(), permanent: true);
    Request.dio.httpClientAdapter = _ShareStubHttpAdapter(
      (_) => ResponseBody.fromString(
        jsonEncode({'code': 0, 'message': '0', 'data': <String, dynamic>{}}),
        200,
        headers: {
          Headers.contentTypeHeader: ['application/json'],
        },
      ),
    );
  });

  tearDown(Get.reset);

  group('SharePurifier unit tests', () {
    test('strips tracking params, drops p=1, preserves business params and reply fragment', () {
      const dirtyVideo =
          'https://www.bilibili.com/video/BV1xx411c7mD?spm_id_from=333.337&share_source=copy_web&vd_source=abc123&buvid=XY99&ts=1710000&p=1&t=128#reply987654';
      expect(
        SharePurifier.stripTrackingParams(dirtyVideo),
        'https://www.bilibili.com/video/BV1xx411c7mD?t=128#reply987654',
      );

      const multiPart =
          'https://www.bilibili.com/video/BV1xx411c7mD?p=2&start_progress=32000&utm_source=qq&unique_k=1122';
      expect(
        SharePurifier.stripTrackingParams(multiPart),
        'https://www.bilibili.com/video/BV1xx411c7mD?p=2&start_progress=32000',
      );

      const mallGood =
          'https://mall.bilibili.com/detail.html?itemsId=10834681&from=share&msource=wap&bbid=9988';
      expect(
        SharePurifier.stripTrackingParams(mallGood),
        'https://mall.bilibili.com/detail.html?itemsId=10834681',
      );
    });

    test('recognizes short Bili hosts, extracts first URL, and purifies mixed copy text', () {
      expect(SharePurifier.isShortBiliUrl('https://b23.tv/abcXYZ'), isTrue);
      expect(SharePurifier.isShortBiliUrl('https://bili2233.cn/xyz'), isTrue);
      expect(
        SharePurifier.isShortBiliUrl('https://www.bilibili.com/video/BV1xx'),
        isFalse,
      );

      const copy =
          '快来看这个视频【PiliPlus】 https://b23.tv/demo123?spm_id_from=333.999 一起看吧';
      expect(
        SharePurifier.extractFirstUrl(copy),
        'https://b23.tv/demo123?spm_id_from=333.999',
      );
      expect(
        SharePurifier.purifyText(
          copy,
          resolvedUrl:
              'https://www.bilibili.com/video/BV1ab4y1c7DE?vd_source=track&t=45',
        ),
        '快来看这个视频【PiliPlus】 https://www.bilibili.com/video/BV1ab4y1c7DE?t=45 一起看吧',
      );
    });
  });

  group('Share preferences, settings wiring & QZone URL', () {
    test('new APK share/VIP/live settings prefs persist and exclude redundant purifyShare setting', () async {
      expect(Pref.preferWebShareCard, isFalse);
      expect(Pref.autoClaimVipBenefits, isFalse);
      expect(Pref.disableLiveRoomSwipe, isFalse);

      await GStorage.setting.put(SettingBoxKey.preferWebShareCard, true);
      await GStorage.setting.put(SettingBoxKey.autoClaimVipBenefits, true);
      await GStorage.setting.put(SettingBoxKey.disableLiveRoomSwipe, true);

      expect(Pref.preferWebShareCard, isTrue);
      expect(Pref.autoClaimVipBenefits, isTrue);
      expect(Pref.disableLiveRoomSwipe, isTrue);

      final extraTitles = SettingType.extraSetting.settings
          .map((e) => e.effectiveTitle)
          .toList();
      final playTitles = SettingType.playSetting.settings
          .map((e) => e.effectiveTitle)
          .toList();

      expect(extraTitles, isNot(contains('净化分享链接')));
      expect(extraTitles, contains('使用网页卡片分享'));
      expect(extraTitles, contains('每日自动领取大会员福利'));
      expect(extraTitles, contains('立即领取大会员卡券与经验'));
      expect(playTitles, contains('禁止直播间横向滑动切换面板'));
    });

    test('ShareCardService builds QZone desktop URL distinct from QQ Connect URL', () {
      const qzoneCard = BiliOfficialShareCard(
        channel: ShareHttp.channelQzone,
        title: '测试动态标题',
        content: '动态摘要',
        picture: 'https://i0.hdslb.com/bfs/test.png',
        link: 'https://www.bilibili.com/video/BV1xx411c7mD',
      );
      final qzoneUrl = ShareCardService.buildDesktopQqConnectUrl(qzoneCard);
      expect(qzoneUrl, contains('sns.qzone.qq.com'));

      const qqCard = BiliOfficialShareCard(
        channel: ShareHttp.channelQq,
        title: '测试动态标题',
        content: '动态摘要',
        picture: '',
        link: 'https://www.bilibili.com/video/BV1xx411c7mD',
      );
      final qqUrl = ShareCardService.buildDesktopQqConnectUrl(qqCard);
      expect(qqUrl, contains('connect.qq.com/widget/shareqq/index.html'));
    });
  });

  group('BiliShareSheet mobile & desktop behavior', () {
    testWidgets('toggles web-card filter chip without removed purify chip at 360x800', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(360, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final capturedErrors = <FlutterErrorDetails>[];
      final prevOnError = FlutterError.onError;
      FlutterError.onError = capturedErrors.add;
      addTearDown(() => FlutterError.onError = prevOnError);

      await tester.pumpWidget(
        GetMaterialApp(
          theme: ThemeData.dark(useMaterial3: true),
          builder: FlutterSmartDialog.init(),
          home: const Scaffold(
            body: BiliShareSheet(
              payload: BiliSharePayload(
                type: BiliShareType.dynamicPost,
                title: '测试动态长标题在 360px 窄屏下的完整展示与不溢出校验',
                subtitle: 'UP主: 测试作者',
                url: 'https://t.bilibili.com/123456789',
                oid: '123456789',
                shareOrigin: 'dynamic',
              ),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.text('净化分享'), findsNothing);
      expect(find.text('网页卡片分享'), findsOneWidget);
      expect(find.text('https://t.bilibili.com/123456789'), findsOneWidget);

      await tester.tap(find.text('网页卡片分享'));
      await tester.pump();
      expect(Pref.preferWebShareCard, isTrue);

      expect(capturedErrors, isEmpty);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 100));
    });

    testWidgets('repost & sheet closure keep callerContext mounted after BiliShareSheet.show pops', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(360, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final prevAccount = Accounts.accountMode[AccountType.main.index];
      Accounts.accountMode[AccountType.main.index] = LoginAccount.fromJson({
        'cookies': const {'DedeUserID': '12345', 'bili_jct': 'csrf_test'},
        'accessKey': 'test_access_key',
        'type': [AccountType.main.index],
      });
      addTearDown(
        () => Accounts.accountMode[AccountType.main.index] = prevAccount,
      );
      var repostCalled = false;
      late BuildContext parentCtx;

      await tester.pumpWidget(
        GetMaterialApp(
          theme: ThemeData.dark(useMaterial3: true),
          builder: FlutterSmartDialog.init(),
          home: Builder(
            builder: (context) {
              parentCtx = context;
              return Scaffold(
                body: Center(
                  child: ElevatedButton(
                    onPressed: () {
                      BiliShareSheet.show(
                        context,
                        payload: BiliSharePayload(
                          type: BiliShareType.article,
                          title: '专栏分享',
                          url: 'https://www.bilibili.com/read/cv123',
                          oid: '123',
                          shareOrigin: 'article',
                          pmContent: const {
                            'id': '123',
                            'title': '专栏分享',
                            'source': 6,
                          },
                          onRepostDynamic: () {
                            if (parentCtx.mounted) {
                              repostCalled = true;
                            }
                          },
                        ),
                      );
                    },
                    child: const Text('打开分享'),
                  ),
                ),
              );
            },
          ),
        ),
      );

      await tester.tap(find.text('打开分享'));
      await tester.pumpAndSettle();

      expect(find.text('私信好友'), findsOneWidget);
      expect(find.text('转发动态'), findsOneWidget);

      await tester.tap(find.text('转发动态'));
      await tester.pumpAndSettle();

      expect(repostCalled, isTrue);
      expect(parentCtx.mounted, isTrue);
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.takeException(), isNull);
    });
  });
}
