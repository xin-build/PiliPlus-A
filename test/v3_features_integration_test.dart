import 'dart:convert';
import 'dart:io';

import 'package:PiliPlus/ai_agent/backends/openai_backend.dart';
import 'package:PiliPlus/ai_agent/models/agent_models.dart';
import 'package:PiliPlus/ai_agent/runtime/agent_runtime.dart';
import 'package:PiliPlus/common/widgets/multitask/multitask_overlay.dart';
import 'package:PiliPlus/common/widgets/share/bili_share_sheet.dart';
import 'package:PiliPlus/grpc/bilibili/playershared.pb.dart' as $shared;
import 'package:PiliPlus/grpc/playerunite.dart';
import 'package:PiliPlus/http/browser_ua.dart';
import 'package:PiliPlus/http/creator.dart';
import 'package:PiliPlus/http/init.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/http/mall.dart';
import 'package:PiliPlus/http/share.dart';
import 'package:PiliPlus/http/story.dart';
import 'package:PiliPlus/http/video.dart';
import 'package:PiliPlus/http/workshop.dart';
import 'package:PiliPlus/models/common/video/in_app_pip_position.dart';
import 'package:PiliPlus/models/common/video/video_type.dart';
import 'package:PiliPlus/models/model_hot_video_item.dart';
import 'package:PiliPlus/models/user/info.dart';
import 'package:PiliPlus/models/video/play/url.dart';
import 'package:PiliPlus/models/common/account_type.dart';
import 'package:PiliPlus/models_new/creator/creator_models.dart';
import 'package:PiliPlus/models_new/mall/mall_models.dart';
import 'package:PiliPlus/models_new/story/story_models.dart';
import 'package:PiliPlus/pages/creator/manuscripts_page.dart';
import 'package:PiliPlus/pages/file_manager/view.dart';
import 'package:PiliPlus/pages/main/controller.dart';
import 'package:PiliPlus/pages/mall/view.dart';
import 'package:PiliPlus/pages/mine/controller.dart';
import 'package:PiliPlus/pages/mine/view.dart';
import 'package:PiliPlus/pages/podcast/controller.dart';
import 'package:PiliPlus/pages/setting/pages/gpu_setting.dart';
import 'package:PiliPlus/pages/setting/view.dart';
import 'package:PiliPlus/pages/story/controller.dart';
import 'package:PiliPlus/pages/video/view.dart';
import 'package:PiliPlus/pages/workshop/view.dart';
import 'package:PiliPlus/plugin/pl_player/controller.dart';
import 'package:PiliPlus/services/account_service.dart';
import 'package:PiliPlus/services/file_manager/file_bridge_server.dart';
import 'package:PiliPlus/services/file_manager/file_manager_service.dart';
import 'package:PiliPlus/services/multitask_window_manager.dart';
import 'package:PiliPlus/services/share_card_service.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/accounts/account.dart';
import 'package:PiliPlus/utils/accounts/account_manager/account_mgr.dart';
import 'package:PiliPlus/utils/accounts/grpc_headers.dart';
import 'package:PiliPlus/utils/id_utils.dart';
import 'package:PiliPlus/utils/partition_utils.dart';
import 'package:PiliPlus/utils/path_utils.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:dio/dio.dart';
import 'package:fixnum/fixnum.dart' show Int64;
import 'package:flutter/services.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
// ignore: implementation_imports
import 'package:flutter_smart_dialog/src/helper/smart_dialog_test_state.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hive_ce/hive.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tempDir;

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('piliplus-v3-suite-');
    appSupportDirPath = p.join(tempDir.path, 'support');
    tmpDirPath = p.join(tempDir.path, 'tmp');
    Directory(appSupportDirPath).createSync(recursive: true);
    Directory(tmpDirPath).createSync(recursive: true);

    Hive.init(tempDir.path);
    GStorage.regAdapter();
    GStorage.userInfo = await Hive.openBox<UserInfoData>(
      'userInfo_v3',
      bytes: Uint8List(0),
    );
    GStorage.setting = await Hive.openBox('setting_v3', bytes: Uint8List(0));
    GStorage.localCache = await Hive.openBox('localCache_v3', bytes: Uint8List(0));
    GStorage.video = await Hive.openBox('video_v3', bytes: Uint8List(0));
    GStorage.historyWord = await Hive.openBox('history_v3', bytes: Uint8List(0));
    GStorage.watchProgress = await Hive.openBox<int>(
      'watch_v3',
      bytes: Uint8List(0),
    );
    await Hive.openBox<dynamic>('ai_agent', bytes: Uint8List(0));
    await Accounts.init();
    Get.put(AccountService(), permanent: true);
    HttpOverrides.global = null;
    Request();
    Request.accountManager = AccountManager();
    Request.dio.interceptors.add(Request.accountManager);
    try {
      await Accounts.refresh().timeout(const Duration(seconds: 5));
    } catch (_) {}
  });

  tearDownAll(() async {
    await FileManagerService.bridgeServer.stop();
    try {
      await Hive.close().timeout(const Duration(seconds: 2), onTimeout: () {});
    } catch (_) {}
    if (tempDir.existsSync()) {
      try {
        tempDir.deleteSync(recursive: true);
      } catch (_) {}
    }
  });

  group('Mall V2 Schema, Detail, Order Attachments & Categories', () {
    test('Parses live home/index/v2 list prices, category listV2 typeName, SKU & attachments', () {
      final cats = [
        MallCategoryItem.fromJson({
          'typeName': '手办雕像',
          'categoryLogicVOList': [
            {'id': '2_142', 'name': '比例手办', 'img': '//i0.hdslb.com/a.png'},
          ],
        }),
        MallCategoryItem.fromJson({
          'name': '潮玩盲盒',
          'jumpUrl':
              'https://mall.bilibili.com/neul-next/index.html?category=1_108',
        }),
      ];
      expect(cats[0].name, '手办雕像');
      expect(cats[0].children.first.id, '2_142');
      expect(cats[0].categoryParam, '2_142');
      expect(cats[1].categoryParam, '1_108');

      final feedItem = MallGoodsItem.fromJson({
        'itemsId': 10834681,
        'title': '英雄联盟 双城之战 角色双闪徽章',
        'imageUrls': [
          'https://i0.hdslb.com/bfs/davinci-platform/img/sample.png',
        ],
        'price': [6.08],
        'priceDesc': ['6.08'],
        'pricePrefix': '到手价',
        'priceSymbol': '¥',
        'feedTag': {
          'frontTag': [
            {'title': '自营'},
          ],
        },
      });
      expect(feedItem.priceYuan, 6.08);
      expect(feedItem.priceDesc, '6.08');
      expect(feedItem.tags, contains('自营'));

      final detail = MallItemDetail.fromJson({
        'itemsId': 10834681,
        'name': '测试联名手办',
        'price': '898',
        'shopVO': {'shopId': 2233, 'shopName': '会员购自营'},
        'itemsSkuListVO': {
          'specs': ['角色'],
          'itemsSkuList': [
            {
              'id': 1002555331,
              'price': '898',
              'stock': 32,
              'specValues': ['初音未来'],
              'deposit': '134.7',
            },
          ],
          'specInfoList': [
            {
              'specName': '角色',
              'specValueVOList': [
                {'specValueName': '初音未来'},
              ],
            },
          ],
        },
        'fileInfoVOs': [
          {'fileName': '高清壁纸包.zip', 'downLoadUrl': '//i0.hdslb.com/pack.zip'},
        ],
      });
      expect(detail.skus.single.skuId, 1002555331);
      expect(detail.attachments.single.url, 'https://i0.hdslb.com/pack.zip');

      final orderDetail = MallOrderDetailData.fromJson({
        'orderId': 554433,
        'status': 4,
        'statusName': '已完成',
        'payMoney': 6800,
        'skuList': [
          {
            'itemsId': 9988,
            'skuId': 7766,
            'itemsName': '立绘设定集与资源包',
            'skuSpec': '数字典藏',
            'skuNum': 1,
            'virtualSkuList': [
              {
                'itemsTitle': '原画设定集PDF.pdf',
                'downLoadUrl': 'https://mall.bilibili.com/files/artbook.pdf',
              },
            ],
          },
        ],
      });
      expect(orderDetail.attachments.single.name, '原画设定集PDF.pdf');
      expect(
        orderDetail.attachments.single.url,
        'https://mall.bilibili.com/files/artbook.pdf',
      );
    });
  });

  group('Official QQ & WeChat MiniProgram Card Share', () {
    test('Parses /x/share/click share_mode=7 card and generates Ark JSON + QQ Connect URL', () {
      final card = BiliOfficialShareCard.fromJson(
        {
          'title': '【官方测试】视频标题',
          'content': '视频介绍正文',
          'picture': 'https://i0.hdslb.com/bfs/archive/test.jpg',
          'link': 'https://b23.tv/abcXYZ',
          'program_id': '1109937557',
          'program_path': 'pages/video/video?bvid=BV1xx411c7mD&share_source=qq_ugc',
          'header': '哔哩哔哩',
          'share_mode': 7,
        },
        channel: ShareHttp.channelQq,
      );
      expect(card.hasMiniProgram, isTrue);
      expect(card.programId, '1109937557');

      final ark = jsonDecode(ShareCardService.buildQqArkPayloadJson(card)) as Map;
      expect(ark['app'], 'com.tencent.miniapp_01');
      expect((ark['meta']['detail_1'] as Map)['appid'], '1109937557');

      final connectUrl = ShareCardService.buildDesktopQqConnectUrl(card);
      expect(connectUrl, contains('connect.qq.com/widget/shareqq/index.html'));
      expect(connectUrl, contains('b23.tv'));
    });

    testWidgets('BiliShareSheet displays QQ, QZone, WeChat official card actions without overflow', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        GetMaterialApp(
          theme: ThemeData.dark(useMaterial3: true),
          builder: FlutterSmartDialog.init(),
          home: const Scaffold(
            body: SingleChildScrollView(
              child: BiliShareSheet(
                payload: BiliSharePayload(
                  type: BiliShareType.video,
                  title: '官方小程序卡片分享验证视频',
                  subtitle: 'UP主: 测试',
                  url: 'https://www.bilibili.com/video/BV1xx411c7mD',
                  aid: 117681332160981,
                  bvid: 'BV1xx411c7mD',
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('QQ 卡片'), findsOneWidget);
      expect(find.text('QQ 空间'), findsOneWidget);
      expect(find.text('微信分享'), findsOneWidget);
      expect(find.text('朋友圈'), findsOneWidget);
      expect(find.text('卡片预览'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('AI Prompt Cache Hit Rate & Cost Discount', () {
    test('Computes per-turn & aggregated cacheHitRate accurately', () {
      const u = AgentTokenUsage(
        promptTokens: 10000,
        completionTokens: 500,
        totalTokens: 10500,
        cachedTokens: 7500,
      );
      expect(u.cacheHitRate, closeTo(0.75, 0.0001));
      expect(u.cacheHitPercentText, '75.0%');

      final fullCost = AgentRuntime.estimateCostUsd(
        'qwen3.7-plus',
        10000,
        500,
      );
      final discountedCost = AgentRuntime.estimateCostUsd(
        'qwen3.7-plus',
        10000,
        500,
        cachedTokens: 7500,
      );
      expect(discountedCost, lessThan(fullCost));

      final ctr = AiAgentController();
      ctr.recordUsage(
        const AgentUsageRecord(
          id: 'c1',
          timestampMs: 1000,
          sessionId: 'sess_a',
          modelId: 'glm-5.3-flash',
          promptTokens: 4000,
          completionTokens: 200,
          cachedTokens: 3000,
          estimatedCostUsd: 0.0005,
        ),
      );
      final sum = ctr.buildUsageSummary();
      expect(sum.cacheHitRate, closeTo(0.75, 0.0001));
      expect(sum.totalCachedTokens, 3000);
      final sSum = ctr.buildSessionUsageSummary('sess_a');
      expect(sSum.cacheHitRate, closeTo(0.75, 0.0001));
    });
  });

  group('Material Files Kernel, ZIP, Checksums & HTTP/WebDAV Bridge', () {
    test('Performs natural sort, recursive search, copy/cut paste, ZIP round-trip & checksums', () async {
      final workRoot = Directory(p.join(tempDir.path, 'fm_work'))..createSync();
      File(p.join(workRoot.path, 'file10.txt')).writeAsStringSync('ten');
      File(p.join(workRoot.path, 'file2.txt')).writeAsStringSync('two');
      final sub = Directory(p.join(workRoot.path, 'nested'))..createSync();
      File(p.join(sub.path, 'secret_note.md')).writeAsStringSync('# hello');

      final listed = FileManagerService.listDirectory(workRoot);
      expect(p.basename(listed[0].path), 'nested'); // dirs first
      expect(p.basename(listed[1].path), 'file2.txt'); // natural sort 2 < 10
      expect(p.basename(listed[2].path), 'file10.txt');

      final found = FileManagerService.searchRecursive(workRoot, 'secret_note');
      expect(found.length, 1);

      final zipPath = await FileManagerService.compressToZip(
        [p.join(workRoot.path, 'file2.txt'), sub.path],
        p.join(workRoot.path, 'bundle.zip'),
      );
      final entries = FileManagerService.listZipEntries(File(zipPath));
      expect(entries.any((e) => e.name.contains('file2.txt')), isTrue);

      final extractDest = Directory(p.join(workRoot.path, 'extracted'));
      final extCount = FileManagerService.extractZip(File(zipPath), extractDest);
      expect(extCount, greaterThanOrEqualTo(2));

      final checks = await FileManagerService.computeChecksums(
        File(p.join(workRoot.path, 'file2.txt')),
      );
      expect(checks.crc32Hex.length, 8);
      expect(checks.sha256Hex.length, 64);

      final pasteDest = Directory(p.join(workRoot.path, 'pasted'));
      final pasted = await FileManagerService.pasteClipboard(
        FileClipboardState(
          mode: FileClipboardMode.copy,
          sourcePaths: [p.join(workRoot.path, 'file2.txt')],
        ),
        pasteDest,
      );
      expect(pasted, 1);
      expect(File(p.join(pasteDest.path, 'file2.txt')).existsSync(), isTrue);
    });

    test('FileBridgeServer serves real HTTP Explorer, Range GET & WebDAV PROPFIND/PUT/MKCOL/DELETE', () async {
      final rootDir = Directory(p.join(tempDir.path, 'bridge_root'))..createSync();
      File(p.join(rootDir.path, 'hello.txt')).writeAsStringSync('HelloPiliPlus');

      final server = FileBridgeServer();
      await server.start(
        roots: [FileBridgeRoot(id: 'ws', label: '测试工作区', path: rootDir.path)],
      );
      addTearDown(server.stop);

      final client = HttpClient();
      try {
        // 1. HTML Browser
        final r1 = await (await client.getUrl(Uri.parse(server.httpUrl))).close();
        expect(r1.statusCode, 200);
        final html = await utf8.decodeStream(r1);
        expect(html, contains('hello.txt'));

        // 2. Range Byte Streaming
        final reqRange = await client.getUrl(
          Uri.parse('http://127.0.0.1:${server.port}/dav/ws/hello.txt'),
        );
        reqRange.headers.set('Range', 'bytes=0-4');
        final rRange = await reqRange.close();
        expect(rRange.statusCode, 206);
        expect(await utf8.decodeStream(rRange), 'Hello');

        // 3. WebDAV PROPFIND
        final reqProp = await client.openUrl(
          'PROPFIND',
          Uri.parse('http://127.0.0.1:${server.port}/dav/ws/'),
        );
        reqProp.headers.set('Depth', '1');
        final rProp = await reqProp.close();
        expect(rProp.statusCode, 207);
        final xml = await utf8.decodeStream(rProp);
        expect(xml, contains('hello.txt'));

        // 4. WebDAV PUT + DELETE
        final reqPut = await client.openUrl(
          'PUT',
          Uri.parse('http://127.0.0.1:${server.port}/dav/ws/created.txt'),
        );
        reqPut.write('ExternalWriteOK');
        final rPut = await reqPut.close();
        expect(rPut.statusCode, anyOf(201, 204));
        expect(
          File(p.join(rootDir.path, 'created.txt')).readAsStringSync(),
          'ExternalWriteOK',
        );

        final reqDel = await client.openUrl(
          'DELETE',
          Uri.parse('http://127.0.0.1:${server.port}/dav/ws/created.txt'),
        );
        final rDel = await reqDel.close();
        expect(rDel.statusCode, 204);
        expect(File(p.join(rootDir.path, 'created.txt')).existsSync(), isFalse);
      } finally {
        client.close(force: true);
      }
    });

    testWidgets('FileManagerPage renders desktop sidebar & mobile drawer cleanly without overflow', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        GetMaterialApp(
          theme: ThemeData.dark(useMaterial3: true),
          builder: FlutterSmartDialog.init(),
          home: const FileManagerPage(),
        ),
      );
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.textContaining('质感文件'), findsOneWidget);
      expect(find.textContaining('HTTP / WebDAV'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('Real Live Network Verification (Anonymous Online APIs)', () {
    test('MallHttp, StoryHttp & ShareHttp retrieve live non-empty server data cleanly', () async {
      final prevOverrides = HttpOverrides.current;
      HttpOverrides.global = null;
      try {
        final cats = await MallHttp.categories();
        expect(cats.length, greaterThan(1));
        expect(cats.every((c) => c.name != '分类'), isTrue);

        final feed = await MallHttp.homeFeedList(pageNum: 1, pageSize: 10);
        expect(feed, isA<Success<List<MallGoodsItem>>>());
        final feedItems = (feed as Success<List<MallGoodsItem>>).response;
        expect(feedItems, isNotEmpty);

        final firstId = feedItems.first.itemsId;
        final detail = await MallHttp.getItemDetail(firstId);
        expect(detail, isA<Success<MallItemDetail>>());

        final search = await MallHttp.searchGoods(keyword: '初音未来', pageSize: 5);
        expect(search, isA<Success<List<MallGoodsItem>>>());
        expect((search as Success<List<MallGoodsItem>>).response, isNotEmpty);

        final story = await StoryHttp.storyFeed();
        expect(story, isA<Success<StoryFeedData>>());
        expect((story as Success<StoryFeedData>).response.items, isNotEmpty);

        final shareCard = await ShareHttp.fetchOfficialShareCard(
          aid: 117681332160981,
          bvid: 'BV1HDyUzBEVS',
          channel: ShareHttp.channelQq,
        );
        expect(shareCard, isA<Success<BiliOfficialShareCard>>());
        final card = (shareCard as Success<BiliOfficialShareCard>).response;
        expect(card.link, isNotEmpty);
        expect(card.programId, isNotEmpty);

        // Live Partition Pagination: classic rid=21 page 1 & page 2 distinct videos
        final regP1 = await VideoHttp.dynamicRegion(rid: 21, pn: 1, ps: 10);
        final regP2 = await VideoHttp.dynamicRegion(rid: 21, pn: 2, ps: 10);
        expect(regP1, isA<Success<List<HotVideoItemModel>>>());
        expect(regP2, isA<Success<List<HotVideoItemModel>>>());
        final list1 = (regP1 as Success<List<HotVideoItemModel>>).response;
        final list2 = (regP2 as Success<List<HotVideoItemModel>>).response;
        expect(list1, isNotEmpty);
        expect(list2, isNotEmpty);
        final p1Aids = list1.map((e) => e.aid).toSet();
        expect(list2.any((e) => !p1Aids.contains(e.aid)), isTrue);

        // Live Tag Partition (#2300073 塔露拉) pagination
        final tagP1 = await VideoHttp.dynamicRegion(rid: 2300073, pn: 1, ps: 8);
        final tagP2 = await VideoHttp.dynamicRegion(rid: 2300073, pn: 2, ps: 8);
        expect(tagP1, isA<Success<List<HotVideoItemModel>>>());
        expect(tagP2, isA<Success<List<HotVideoItemModel>>>());
        expect((tagP1 as Success<List<HotVideoItemModel>>).response, isNotEmpty);
        expect((tagP2 as Success<List<HotVideoItemModel>>).response, isNotEmpty);

        // Live gRPC PlayViewUnite with gzip header (fixes grpc-status 13)
        final hdrs = GrpcHeaders.phoneHeaders(Accounts.video);
        expect(hdrs['grpc-encoding'], 'gzip');
        final uniteRes = await PlayerUniteGrpc.playViewUnite(
          aid: IdUtils.bv2av('BV1fK4y1t7hj'),
          cid: 196018899,
          bvid: 'BV1fK4y1t7hj',
          qn: 80,
          isNeedTrial: true,
        );
        expect(uniteRes, isA<Success<PlayUrlModel>>());
        final uniteUrl = (uniteRes as Success<PlayUrlModel>).response;
        expect(uniteUrl.dash?.video, isNotEmpty);

      final res1368 = await MallHttp.getItemDetail(13685050);
        expect(res1368, isA<Success<MallItemDetail>>());
        expect((res1368 as Success<MallItemDetail>).response.shopId, greaterThan(0));
      } finally {
        HttpOverrides.global = prevOverrides;
      }
    }, timeout: const Timeout(Duration(seconds: 90)));
  });

  group('OrderCenter Schema, QnTrialMeta, CDN Default, AI Backfill & Multitask', () {
    test('MallOrderItem parses show.bilibili.com ordercenter/list OrderCenterListBean schema', () {
      final order = MallOrderItem.fromJson({
        'order_id': 987654321,
        'status': 1,
        'status_name': '待支付定金',
        'pay_money': 60.0,
        'show_money': 6000,
        'shop_name': 'bilibili旗舰店',
        'item_name_desc': '预售定金手办',
        'order_detail_url': 'https://mall.bilibili.com/detail/987654321',
        'rows': [
          {
            'item_name': '小绿龙毛绒挂件',
            'cover': '//i0.hdslb.com/bfs/test.png',
            'sku_name': '现货定金版',
          },
        ],
      });
      expect(order.orderId, 987654321);
      expect(order.statusDesc, '待支付定金');
      expect(order.totalMoneyDesc, '¥60.00');
      expect(order.shopName, 'bilibili旗舰店');
      expect(order.title, '预售定金手办');
      expect(order.coverUrl, 'https://i0.hdslb.com/bfs/test.png');
    });

    test('PlayUrlModel.fromVodInfo preserves QnTrialInfo metadata and CDN speed test defaults true', () {
      final vi = $shared.VodInfo(quality: 80, timelength: Int64(120000));
      final trial = $shared.QnTrialInfo(
        trialAble: true,
        remainingTimes: 3,
        start: 0,
        timeLength: 300,
        trialQualityType: 112,
        startToast: $shared.Toast(text: '正在体验 1080P 高码率（剩余3次）'),
      );
      final model = PlayUrlModel.fromVodInfo(vi, qnTrialInfo: trial);
      expect(model.qnTrialMeta, isNotNull);
      expect(model.qnTrialMeta!.trialAble, isTrue);
      expect(model.qnTrialMeta!.remainingTimes, 3);
      expect(model.qnTrialMeta!.startToast, contains('1080P'));
      expect(Pref.cdnSpeedTest, isTrue);
    });

    test('OpenAiCompatibleBackend.estimateTextTokens & AiAgentController usage backfill', () async {
      expect(
        OpenAiCompatibleBackend.estimateTextTokens('你好世界 Bilibili 测试 token 统计'),
        greaterThan(5),
      );
      if (Get.isRegistered<AiAgentController>()) {
        Get.delete<AiAgentController>(force: true);
      }
      final box = Hive.box<dynamic>('ai_agent');
      await box.delete('usage_records');
      await box.delete('usage_cleared_manual');

      final sess = AgentSession(
        id: 'bf_sess_1',
        title: '历史任务回溯',
        updatedAtMs: 1700000010000,
        messages: [
          AgentMessage(
            id: 'u1',
            role: AgentMessageRole.user,
            createdAtMs: 1700000001000,
            parts: [AgentMessagePart.text('请帮我总结近期分区热点并缓存结果')],
          ),
          AgentMessage(
            id: 'a1',
            role: AgentMessageRole.assistant,
            createdAtMs: 1700000005000,
            modelUsed: 'gemini-4-carbon',
            latencyMs: 640,
            parts: [AgentMessagePart.text('已完成分析：今日日常与科技分区涨幅居前。')],
          ),
        ],
      );
      await box.put('sessions', jsonEncode([sess.toJson()]));

      final ctr = Get.put(AiAgentController(), permanent: true);
      await ctr.ensureReady();
      expect(ctr.usageRecords, isNotEmpty);
      final summary = ctr.buildUsageSummary();
      expect(summary.totalRequests, greaterThanOrEqualTo(1));
      expect(summary.totalPromptTokens, greaterThan(0));
      expect(summary.totalCompletionTokens, greaterThan(0));

      ctr.clearUsageRecords();
      expect(ctr.usageRecords, isEmpty);
      expect(box.get('usage_cleared_manual'), isTrue);

      ctr.recordUsage(
        const AgentUsageRecord(
          id: 'u_live_1',
          timestampMs: 1700000020000,
          sessionId: 'bf_sess_1',
          modelId: 'gemini-4-carbon',
          source: 'chat',
          promptTokens: 300,
          completionTokens: 120,
          cachedTokens: 150,
          latencyMs: 420,
        ),
      );
      expect(ctr.usageRecords.length, 1);
      expect(ctr.buildUsageSummary().cacheHitRate, closeTo(0.5, 0.001));
    });

    testWidgets('MultitaskWindowManager & MultitaskOverlayLayer full interaction flow (Desktop & Mobile)', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final mgr = MultitaskWindowManager.to
        ..dockedTasks.clear()
        ..miniWindows.clear()
        ..isDockExpanded.value = false
        ..setWindowMode(MultitaskWindowMode.inApp);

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
          home: Scaffold(
            appBar: AppBar(title: const Text('测试主页')),
            body: Center(
              child: FilledButton(
                onPressed: () => mgr.parkCurrentPage(
                  title: '日常分区测试页',
                  subtitle: '#21 多页测试',
                  customBuilder: (_) => const Center(child: Text('小窗实时内容')),
                ),
                child: const Text('停靠页面'),
              ),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));

      // 1. Tap edge trigger -> opens dock panel
      await tester.tap(find.byKey(const Key('multitask_dock_trigger')));
      await tester.pump(const Duration(milliseconds: 150));
      expect(find.byKey(const Key('multitask_dock_panel')), findsOneWidget);
      expect(find.text('多任务空间与小窗'), findsOneWidget);

      // 2. Tap park current page button -> creates docked card
      await tester.tap(find.byKey(const Key('multitask_park_current_btn')));
      await tester.pump(const Duration(milliseconds: 120));
      expect(mgr.dockedTasks.length, 1);

      // 3. Pop open a custom mini window via manager
      await mgr.openTaskAsMiniWindow(
        ParkedTaskEntry(
          id: 'test_win_1',
          route: '/customTest',
          title: '会员购比价小窗',
          subtitle: '实时同框对比',
          iconCodePoint: Icons.shopping_bag_rounded.codePoint,
          accentColorValue: 0xFFFF6699,
          customBuilder: (_) => const Scaffold(
            body: Center(child: Text('自由小窗内部组件正常运行')),
          ),
          parkedAtMs: DateTime.now().millisecondsSinceEpoch,
        ),
        viewportSize: const Size(1280, 800),
      );
      await tester.pump(const Duration(milliseconds: 120));
      expect(mgr.miniWindows.length, 1);
      final winId = mgr.miniWindows.first.id;
      expect(find.text('自由小窗内部组件正常运行'), findsOneWidget);

      // 4. Tap Samsung One UI center pill handle -> toggles floating action menu & opacity slider
      await tester.tap(find.byKey(Key('mini_win_handle_$winId')));
      await tester.pump(const Duration(milliseconds: 120));
      expect(find.byKey(Key('mini_win_menu_$winId')), findsOneWidget);
      mgr.toggleOpacityBar(winId);
      mgr.setWindowOpacity(winId, 0.72);
      await tester.pump(const Duration(milliseconds: 80));
      expect(mgr.miniWindows.first.opacity, closeTo(0.72, 0.01));

      // 5. Drag corner resize grip & verify bounds update cleanly
      final beforeBounds = mgr.miniWindows.first.bounds;
      await tester.drag(
        find.byKey(Key('mini_win_resize_$winId')),
        const Offset(60, 40),
      );
      await tester.pump(const Duration(milliseconds: 80));
      expect(mgr.miniWindows.first.bounds.width, greaterThan(beforeBounds.width));

      // 6. Minimize to magnetic edge bubble -> verify bubble appears -> tap bubble restores window
      mgr.minimizeToBubble(winId);
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byKey(Key('mini_win_bubble_$winId')), findsOneWidget);
      expect(find.byKey(Key('mini_win_frame_$winId')), findsNothing);

      await tester.tap(find.byKey(Key('mini_win_bubble_$winId')));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byKey(Key('mini_win_frame_$winId')), findsOneWidget);

      // 7. Mobile narrow viewport test (390x844) with zero overflow
      await tester.binding.setSurfaceSize(const Size(390, 844));
      mgr.updateWindowBounds(
        winId,
        const Rect.fromLTWH(20, 90, 310, 440),
        const Size(390, 844),
      );
      await tester.pump(const Duration(milliseconds: 120));
      expect(tester.takeException(), isNull);

      mgr.closeAllMiniWindows();
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 3));
    });

    testWidgets('PartitionUtils.buildPartitionFeedPage auto-loads page 2 on scroll cleanly', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final requestedPages = <int>[];
      final page = PartitionUtils.buildPartitionFeedPage(
        tid: 21,
        tname: '日常',
        loader: (rid, pn, ps, order) async {
          requestedPages.add(pn);
          if (pn > 2) return const Success(<HotVideoItemModel>[]);
          final start = (pn - 1) * 15;
          return Success(
            List.generate(15, (i) {
              final id = start + i + 1;
              return HotVideoItemModel.fromJson({
                'aid': 900000 + id,
                'bvid': 'BV1test$id',
                'title': '第$pn页日常测试视频 #$id',
                'pic': '',
                'duration': 95,
                'owner': {'mid': 10 + id, 'name': 'UP$id'},
                'stat': {'view': 1000 * id, 'danmaku': 12},
              });
            }),
          );
        },
      );
      expect(page, isNotNull);
      await tester.pumpWidget(
        GetMaterialApp(
          theme: ThemeData.dark(useMaterial3: true),
          home: page!,
        ),
      );
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text('综合默认'), findsOneWidget);
      expect(find.text('最新发布'), findsOneWidget);
      expect(find.text('最多播放'), findsOneWidget);
      expect(find.text('最多弹幕'), findsOneWidget);
      expect(find.byType(MultitaskAppBarAction), findsOneWidget);
      expect(requestedPages, contains(1));
      expect(find.text('第1页日常测试视频 #1'), findsOneWidget);

      // Scroll down to trigger page 2 automatic pagination
      await tester.drag(find.byType(ListView), const Offset(0, -1400));
      await tester.pump(const Duration(milliseconds: 80));
      await tester.pump(const Duration(milliseconds: 80));
      expect(requestedPages, containsAll(<int>[1, 2]));
      expect(find.textContaining('第2页日常测试视频'), findsWidgets);

      await tester.pumpWidget(const SizedBox.shrink());
    });
  });

  group('Real-Page Fixes: Multitask Safety, Story Like, Signed Mall POST & Live Freya', () {
    testWidgets(
      'Multitask overlay isolates root/workshop/mall, moves 1:1 with cursor, and never closes Hive or blocks video open',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1280, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final mgr = MultitaskWindowManager.to
          ..dockedTasks.clear()
          ..miniWindows.clear()
          ..isDockExpanded.value = false
          ..setWindowMode(MultitaskWindowMode.inApp);
        mgr.activeRoute.value = '/';

        final origAdapter = Request.dio.httpClientAdapter;
        Request.dio.httpClientAdapter = _FakeTestHttpAdapter(
          (_) => ResponseBody.fromString(
            jsonEncode({'code': 0, 'success': true, 'data': {}}),
            200,
            headers: {
              Headers.contentTypeHeader: ['application/json'],
            },
          ),
        );
        try {
          await tester.pumpWidget(
            GetMaterialApp(
              theme: ThemeData.dark(useMaterial3: true),
              navigatorObservers: [MultitaskWindowManager.routeObserver],
              getPages: [
                GetPage(
                  name: '/mall',
                  page: () => const MallPage(
                    injectedFeed: [
                      MallGoodsItem(
                        itemsId: 2001,
                        name: '小窗测试商品',
                        priceDesc: '199',
                      ),
                    ],
                    injectedFreyaMovies: [
                      FreyaMovieItem(seasonId: 43164, title: '葬送的芙莉莲'),
                    ],
                  ),
                ),
                GetPage(
                  name: '/workshop',
                  page: () => const WorkshopPage(),
                ),
                GetPage(
                  name: '/gpuSetting',
                  page: () => const GpuSettingPage(),
                ),
              ],
              builder: FlutterSmartDialog.init(
                builder: (_, child) => Stack(
                  fit: StackFit.expand,
                  children: [
                    child!,
                    const MultitaskOverlayLayer(),
                  ],
                ),
              ),
              home: Scaffold(
                appBar: AppBar(title: const Text('真实主窗口首页')),
                body: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      FilledButton(
                        onPressed: () => mgr.popCurrentPageToMiniWindow(
                          title: '首页多开',
                          viewportSize: const Size(1280, 800),
                        ),
                        child: const Text('首页转小窗'),
                      ),
                      const SizedBox(height: 8),
                      OutlinedButton(
                        onPressed: () => Get.toNamed('/mall'),
                        child: const Text('正常打开会员购'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
          await tester.pump(const Duration(milliseconds: 120));

          // 1. Popping '/' to mini-window must NOT pop MainApp or mount nested MainApp; shows _MiniQuickNavCard
          await tester.tap(find.text('首页转小窗'));
          await tester.pump(const Duration(milliseconds: 120));
          expect(find.text('真实主窗口首页'), findsOneWidget);
          expect(find.text('切回主窗口全屏'), findsOneWidget);
          expect(mgr.miniWindows.length, 1);

          // Close root mini-window & confirm Hive storage stays open!
          mgr.closeAllMiniWindows();
          await tester.pump(const Duration(milliseconds: 80));
          expect(GStorage.setting.isOpen, isTrue);

          // 2. Open two simultaneous safe routes (/workshop + /mall quick route) without ScrollController collision
          await mgr.openTaskAsMiniWindow(
            mgr.buildQuickRouteTask('/workshop'),
            viewportSize: const Size(1280, 800),
          );
          await mgr.openTaskAsMiniWindow(
            ParkedTaskEntry(
              id: 'route_/mall_custom',
              route: '/mall',
              title: '会员购比价小窗',
              subtitle: '多任务同框',
              iconCodePoint: Icons.shopping_bag_rounded.codePoint,
              accentColorValue: 0xFFFF6699,
              customBuilder: (_) => const MallPage(
                injectedFeed: [
                  MallGoodsItem(itemsId: 101, name: '同框测试周边', priceDesc: '88'),
                ],
              ),
              parkedAtMs: DateTime.now().millisecondsSinceEpoch,
            ),
            viewportSize: const Size(1280, 800),
          );
          await tester.pump(const Duration(milliseconds: 120));
          expect(mgr.miniWindows.length, 2);
          expect(tester.takeException(), isNull);

          // 3. Move topmost window via header drag (-160, +50) -> bounds follow cursor cleanly without drift
          final topWinId = mgr.miniWindows.last.id;
          final initialRect = mgr.miniWindows.last.bounds;
          await tester.drag(
            find.text('会员购比价小窗'),
            const Offset(-160, 50),
          );
          await tester.pump(const Duration(milliseconds: 80));
          final movedRect = mgr.miniWindows.last.bounds;
          expect(movedRect.left, lessThan(initialRect.left - 100));
          expect(movedRect.top, closeTo(initialRect.top + 50, 2.0));
          expect(tester.takeException(), isNull);

          // 4. Navigating fullscreen to /mall works cleanly & auto-minimizes unpinned mini-windows
          await tester.tap(find.text('正常打开会员购'));
          await tester.pump(const Duration(milliseconds: 200));
          await tester.pump(const Duration(milliseconds: 200));
          expect(find.text('会员购 · 小店与一起看'), findsOneWidget);
          expect(mgr.miniWindows.every((w) => w.isMinimized), isTrue);

          // 5. Navigating back + prepareForMediaNavigation leaves zero orphaned windows/refs & null args safe on VideoDetailPageV
          mgr
            ..restoreFromBubble(topWinId)
            ..prepareForMediaNavigation();
          expect(mgr.adoptedVideoTaskId.value, isNull);
          expect(mgr.miniWindows.any((w) => !w.isMinimized), isFalse);
          expect(
            () => const VideoDetailPageV().createState(),
            returnsNormally,
          );

          mgr.closeAllMiniWindows();
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pump(const Duration(milliseconds: 200));
          Get
            ..reset()
            ..put(AccountService(), permanent: true);
        } finally {
          Request.dio.httpClientAdapter = origAdapter;
        }
      },
    );

    test('PlPlayerController retain/release helpers safely no-op when uninitialized', () {
      expect(PlPlayerController.retainForMiniWindow(), isFalse);
      expect(PlPlayerController.releaseFromMiniWindow, returnsNormally);
    });

    testWidgets(
      'StoryItem parses req_user.like correctly & StoryController.toggleLike sends Bilibili inverse like=0 / like=1 cleanly',
      (tester) async {
        final item = StoryItem.fromJson({
          'id': 987654,
          'bvid': IdUtils.av2bv(987654),
          'title': '测试短视频点赞状态',
          'owner': {'mid': 1001, 'name': '测试UP', 'face': ''},
          'req_user': {'like': true, 'coin': 0, 'favorite': 0},
          'stat': {'like': 100, 'coin': 5, 'favorite': 12, 'reply': 3, 'share': 2},
        });
        expect(item.isLiked, isTrue);

        final unlikedItem = StoryItem.fromJson({
          'id': 987655,
          'bvid': IdUtils.av2bv(987655),
          'title': '未点赞短视频',
          'owner': {'mid': 1002, 'name': 'UP2', 'face': ''},
          'req_user': {'like': false},
          'stat': {'like': 10},
        });
        expect(unlikedItem.isLiked, isFalse);

        final prevMain = Accounts.main;
        final origAdapter = Request.dio.httpClientAdapter;
        final sentLikeParams = <String>[];
        try {
          Accounts.accountMode[AccountType.main.index] = LoginAccount(
            BiliCookieJar.fromJson({'DedeUserID': '123456', 'bili_jct': 'csrf_test'}),
            'test_access_key',
            'test_refresh',
            null,
            'test_buvid',
          );
          Request.dio.httpClientAdapter = _FakeTestHttpAdapter((options) {
            if (options.path.contains('/x/v2/view/like')) {
              final data = options.data;
              if (data is Map) {
                sentLikeParams.add(data['like']?.toString() ?? '');
              }
              return ResponseBody.fromString(
                jsonEncode({'code': 0, 'message': '0', 'data': {'toast': '点赞成功'}}),
                200,
                headers: {
                  Headers.contentTypeHeader: ['application/json'],
                },
              );
            }
            return ResponseBody.fromString(
              jsonEncode({'code': 0, 'data': {}}),
              200,
              headers: {
                Headers.contentTypeHeader: ['application/json'],
              },
            );
          });

          final ctr = Get.put<StoryController>(
            StoryController(
              initialItems: [unlikedItem, item],
              enablePlayer: false,
            ),
          );
          addTearDown(() => Get.delete<StoryController>(force: true));

          await tester.pumpWidget(
            GetMaterialApp(
              builder: FlutterSmartDialog.init(),
              home: const Scaffold(body: SizedBox.shrink()),
            ),
          );

          // Toggle unlikedItem -> MUST send like='0' (Bilibili APP like) & flip to isLiked=true
          await tester.runAsync(() => ctr.toggleLike(0));
          await tester.pump();
          expect(sentLikeParams, ['0']);
          expect(ctr.items[0].isLiked, isTrue);
          expect(ctr.items[0].like, 11);

          // Toggle liked item -> MUST send like='1' (Bilibili APP cancel like) & flip to isLiked=false
          await tester.runAsync(() => ctr.toggleLike(1));
          await tester.pump();
          expect(sentLikeParams, ['0', '1']);
          expect(ctr.items[1].isLiked, isFalse);
          expect(ctr.items[1].like, 99);

          // Both network completions enqueue real-time toasts in runAsync.
          // Close the queue while its overlay is still mounted.
          SmartDialogTestState.reset();
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pump(const Duration(milliseconds: 200));
        } finally {
          Accounts.accountMode[AccountType.main.index] = prevMain;
          Request.dio.httpClientAdapter = origAdapter;
        }
      },
    );

    test('MallHttp POST endpoints carry signed queryParameters & cartList uses operationType=0 with operationType=2 fallback', () async {
      final origAdapter = Request.dio.httpClientAdapter;
      final prevMain = Accounts.main;
      final recorded = <({String path, Map<String, dynamic> query, dynamic body})>[];
      try {
        Accounts.accountMode[AccountType.main.index] = LoginAccount(
          BiliCookieJar.fromJson({'DedeUserID': '123456', 'bili_jct': 'csrf_test'}),
          'test_access_key',
          'test_refresh',
          null,
          'test_buvid',
        );
        Request.dio.httpClientAdapter = _FakeTestHttpAdapter((options) {
          recorded.add((
            path: options.path,
            query: Map<String, dynamic>.from(options.queryParameters),
            body: options.data,
          ));
          if (options.path.contains('/mall-c/cart/page/list') &&
              options.queryParameters['operationType'] == 0) {
            return ResponseBody.fromString(
              jsonEncode({'code': -1, 'message': 'trigger fallback 2'}),
              200,
              headers: {
                Headers.contentTypeHeader: ['application/json'],
              },
            );
          }
          return ResponseBody.fromString(
            jsonEncode({'code': 0, 'success': true, 'data': {}}),
            200,
            headers: {
              Headers.contentTypeHeader: ['application/json'],
            },
          );
        });

        await MallHttp.cartList();
        await MallHttp.cartAddSku(itemsId: 1001, skuId: 2002, shopId: 10);
        await MallHttp.cartUpdateCount(
          cartId: 1,
          itemsId: 1001,
          skuId: 2002,
          shopId: 10,
          count: 2,
        );
        await MallHttp.cartDelete([1]);
        await MallHttp.getOrderPreview(itemsId: 1001, skuId: 2002, count: 1);
        await MallHttp.createOrder(payload: const {'items': []});
        await MallHttp.favGoods();
        await MallHttp.toggleWishGood(itemsId: 1001, wish: true);

        expect(
          recorded.where((r) => r.path.contains('/mall-c/cart/page/list')).map((r) => r.query['operationType']),
          containsAllInOrder([0, 2, 1, 3, 5]),
        );
        final mallReqs = recorded.where((r) => r.path.contains('/mall-c')).toList();
        expect(mallReqs, isNotEmpty);
        for (final req in mallReqs) {
          expect(req.query.containsKey('appkey'), isTrue, reason: '${req.path} missing appkey in URL query');
          expect(req.query.containsKey('sign'), isTrue, reason: '${req.path} missing sign in URL query');
          expect(req.query['access_key'], 'test_access_key', reason: '${req.path} missing access_key in URL query');
        }
      } finally {
        Accounts.accountMode[AccountType.main.index] = prevMain;
        Request.dio.httpClientAdapter = origAdapter;
      }
    });

    test('Live Bilibili TogetherWatch Freya tabs & movie catalog return real server data', () async {
      final tabsRes = await MallHttp.freyaPageTabs();
      expect(tabsRes, isA<Success<List<FreyaTabItem>>>());
      final tabs = (tabsRes as Success<List<FreyaTabItem>>).response;
      expect(tabs, isNotEmpty);

      final moviesRes = await MallHttp.freyaChooseMovies(pageNo: 1, pageSize: 3);
      expect(moviesRes, isA<Success<List<FreyaMovieItem>>>());
      final movies = (moviesRes as Success<List<FreyaMovieItem>>).response;
      expect(movies, isNotEmpty);
      expect(movies.first.title, isNotEmpty);
      expect(movies.first.seasonId, greaterThan(0));
    });

    testWidgets('MinePage removes duplicate action strip & keeps single clean shortcut row', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      Get
        ..put<MainController>(MainController())
        ..put<MineController>(MineController());
      addTearDown(() {
        Get
          ..delete<MineController>(force: true)
          ..delete<MainController>(force: true);
      });

      await tester.pumpWidget(
        GetMaterialApp(
          theme: ThemeData.dark(useMaterial3: true),
          builder: FlutterSmartDialog.init(),
          home: const Scaffold(body: MinePage()),
        ),
      );
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.text('文件管家'), findsOneWidget);
      expect(find.text('会员购·小店'), findsOneWidget);
      expect(find.text('工坊集市'), findsOneWidget);
      expect(find.text('AI Agent'), findsOneWidget);
      // Duplicate strip strings must NOT exist
      expect(find.text('投稿视频'), findsNothing);
      expect(find.text('会员购小店'), findsNothing);
      expect(find.text('AI 智能体'), findsNothing);
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox.shrink());
    });

    test('CreatorHttp.manuscripts sends class query param matching APK /x/app/archives', () async {
      final origAdapter = Request.dio.httpClientAdapter;
      final prevMain = Accounts.main;
      final captured = <Map<String, dynamic>>[];
      try {
        Accounts.accountMode[AccountType.main.index] = LoginAccount(
          BiliCookieJar.fromJson({'DedeUserID': '123456', 'bili_jct': 'csrf_test'}),
          'test_access_key',
          'test_refresh',
          null,
          'test_buvid',
        );
        Request.dio.httpClientAdapter = _FakeTestHttpAdapter((options) {
          captured.add(Map<String, dynamic>.from(options.queryParameters));
          return ResponseBody.fromString(
            jsonEncode({
              'code': 0,
              'data': {
                'arc_audits': [],
                'type': [
                  {'tid': 17, 'name': '单机游戏', 'count': 3},
                ],
                'page': {'pn': 1, 'ps': 20, 'count': 0},
              },
            }),
            200,
            headers: {
              Headers.contentTypeHeader: ['application/json'],
            },
          );
        });

        final res = await CreatorHttp.manuscripts(status: 'not_pubed', tid: 17);
        expect(res, isA<Success<CreatorArchiveListData>>());
        expect(captured, hasLength(1));
        expect(captured.first['class'], 'not_pubed');
        expect(captured.first.containsKey('status'), isFalse);
        expect(captured.first['tid'], 17);
      } finally {
        Accounts.accountMode[AccountType.main.index] = prevMain;
        Request.dio.httpClientAdapter = origAdapter;
      }
    });

    testWidgets('ManuscriptsPage hides misleading (0) partition counts and keeps non-zero counts', (tester) async {
      final origAdapter = Request.dio.httpClientAdapter;
      final prevMain = Accounts.main;
      try {
        Accounts.accountMode[AccountType.main.index] = LoginAccount(
          BiliCookieJar.fromJson({'DedeUserID': '123456', 'bili_jct': 'csrf_test'}),
          'test_access_key',
          'test_refresh',
          null,
          'test_buvid',
        );
        Request.dio.httpClientAdapter = _FakeTestHttpAdapter((options) {
          return ResponseBody.fromString(
            jsonEncode({
              'code': 0,
              'data': {
                'arc_audits': [
                  {
                    'Archive': {
                      'aid': 9001,
                      'bvid': 'BV1test001',
                      'title': '测试稿件',
                      'cover': '',
                      'duration': 60,
                      'state': 0,
                      'state_desc': '开放浏览',
                      'ptime': 1700000000,
                    },
                    'stat': {'view': 12, 'like': 2, 'coin': 1, 'favorite': 0},
                  },
                ],
                'type': [
                  {'tid': 4, 'name': '游戏', 'count': 0},
                  {'tid': 160, 'name': '生活', 'count': 5},
                ],
                'page': {'pn': 1, 'ps': 20, 'count': 1},
              },
            }),
            200,
            headers: {
              Headers.contentTypeHeader: ['application/json'],
            },
          );
        });

        await tester.binding.setSurfaceSize(const Size(1280, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        await tester.pumpWidget(
          GetMaterialApp(
            theme: ThemeData.dark(useMaterial3: true),
            builder: FlutterSmartDialog.init(),
            home: const ManuscriptsPage(),
          ),
        );
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pump(const Duration(milliseconds: 200));

        expect(find.text('游戏'), findsOneWidget);
        expect(find.text('游戏 (0)'), findsNothing);
        expect(find.text('生活 (5)'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      } finally {
        Accounts.accountMode[AccountType.main.index] = prevMain;
        Request.dio.httpClientAdapter = origAdapter;
      }
    });

    test('MallHttp aligns APK headers/query params and hightLight search key', () async {
      final origAdapter = Request.dio.httpClientAdapter;
      final prevMain = Accounts.main;
      final recorded = <({
        String path,
        Map<String, dynamic> query,
        Map<String, dynamic> headers,
        dynamic body,
      })>[];
      try {
        Accounts.accountMode[AccountType.main.index] = LoginAccount(
          BiliCookieJar.fromJson({'DedeUserID': '123456', 'bili_jct': 'csrf_test'}),
          'test_access_key',
          'test_refresh',
          null,
          'test_buvid',
        );
        final baseParams = WorkshopHttp.buildMallQueryParams();
        expect(baseParams['buvid'], isNotEmpty);
        expect(baseParams['mobi_app'], 'android');
        Request.dio.httpClientAdapter = _FakeTestHttpAdapter((options) {
          recorded.add((
            path: options.path,
            query: Map<String, dynamic>.from(options.queryParameters),
            headers: Map<String, dynamic>.from(options.headers),
            body: options.data,
          ));
          if (options.path.contains('/mall/noah/search/') ||
              options.path.contains('/mall-c/noah/search/')) {
            return ResponseBody.fromString(
              jsonEncode({'code': -1, 'message': 'fallback'}),
              200,
              headers: {
                Headers.contentTypeHeader: ['application/json'],
              },
            );
          }
          return ResponseBody.fromString(
            jsonEncode({'code': 0, 'success': true, 'data': {}}),
            200,
            headers: {
              Headers.contentTypeHeader: ['application/json'],
            },
          );
        });

        await MallHttp.getOrderPreview(itemsId: 1001, skuId: 2002, count: 1);
        await MallHttp.searchGoods(keyword: '手办');

        String? headerVal(Map<String, dynamic> hdrs, String key) {
          final target = key.toLowerCase();
          for (final e in hdrs.entries) {
            if (e.key.toLowerCase() == target) {
              return e.value?.toString();
            }
          }
          return null;
        }

        final orderReq = recorded.firstWhere(
          (r) => r.path.contains('/mall-c/cart/na/orderinfo'),
        );
        expect(orderReq.query['buvid'], isNotEmpty);
        expect(orderReq.query['mobi_app'], 'android');
        expect(orderReq.query['tribeVersion'], isNotNull);
        expect(orderReq.query['brand'], 'google');
        expect(headerVal(orderReq.headers, 'user-agent'), contains('Buvid/'));
        expect(headerVal(orderReq.headers, 'TraceID_END'), isNotEmpty);
        expect(headerVal(orderReq.headers, 'deviceFingerprint'), isNotEmpty);
        expect(headerVal(orderReq.headers, 'local_buvid'), isNotEmpty);
        expect(headerVal(orderReq.headers, 'x-mall-client-session-id'), isNotEmpty);
        expect(orderReq.body, isA<Map>());
        expect((orderReq.body as Map)['msource'], 'detail');
        expect((orderReq.body as Map)['buyerId'], 0);

        final searchShopReq = recorded.firstWhere(
          (r) => r.path.contains('/mall-c-search/search/shop'),
        );
        expect(searchShopReq.query['hightLight'], 'false');
        expect(searchShopReq.query.containsKey('highlight'), isFalse);
      } finally {
        Accounts.accountMode[AccountType.main.index] = prevMain;
        Request.dio.httpClientAdapter = origAdapter;
      }
    });

    test('AccountManager.toast suppresses media CDN .m4s and extra opt-out errors', () {
      final m4sErr = DioException(
        requestOptions: RequestOptions(
          path: 'https://xy112x65x206x7xy.mcdn.bilivideo.cn:4483/upgcxcode/89/48/346489-1-30280.m4s?e=test',
        ),
        type: DioExceptionType.badResponse,
        response: Response(
          requestOptions: RequestOptions(path: 'test.m4s'),
          statusCode: 500,
        ),
      );
      final suppressedErr = DioException(
        requestOptions: RequestOptions(
          path: 'https://api.bilibili.com/x/any/test',
          extra: const {'suppressErrorToast': true},
        ),
        type: DioExceptionType.connectionError,
      );
      expect(() => AccountManager.toast(m4sErr), returnsNormally);
      expect(() => AccountManager.toast(suppressedErr), returnsNormally);
    });

    test('MultitaskWindowManager clears isSystemMiniActive when restored large and manages InAppPipPosition presets', () async {
      final mgr = MultitaskWindowManager.to;
      addTearDown(() {
        mgr
          ..closeAllMiniWindows()
          ..isSystemMiniActive.value = false
          ..isSystemMiniBannerDismissed.value = false;
      });

      // Small desktop window keeps system mini state; maximized/large clears it
      mgr.isSystemMiniActive.value = true;
      mgr.onDesktopWindowStateChanged(width: 560, height: 330, isMaximized: false);
      expect(mgr.isSystemMiniActive.value, isTrue);

      mgr.onDesktopWindowStateChanged(width: 1280, height: 800, isMaximized: true);
      expect(mgr.isSystemMiniActive.value, isFalse);

      const vp = Size(1280, 800);
      final br = mgr.inAppPipBoundsForViewport(
        vp,
        positionOverride: InAppPipPosition.bottomRight,
        scaleOverride: 1.0,
      );
      final tl = mgr.inAppPipBoundsForViewport(
        vp,
        positionOverride: InAppPipPosition.topLeft,
        scaleOverride: 1.0,
      );
      expect(tl.left, lessThan(br.left));
      expect(tl.top, lessThan(br.top));

      await mgr.setInAppPipPositionPreset(
        InAppPipPosition.rememberLast,
        viewportSize: vp,
      );
      await mgr.enterInAppVideoPip(
        title: '画中画位置测试',
        viewportSize: vp,
        showToast: false,
      );
      final pipWin = mgr.miniWindows.firstWhere((w) => w.isVideoPip);
      mgr.updateInAppPipDraggedBounds(
        pipWin.id,
        Rect.fromLTWH(400, 260, pipWin.bounds.width, pipWin.bounds.height),
        vp,
        commit: true,
      );
      expect(Pref.inAppPipPosition, InAppPipPosition.rememberLast);
      expect(Pref.inAppPipCustomXRatio, inInclusiveRange(0.2, 0.7));
      expect(Pref.inAppPipCustomYRatio, inInclusiveRange(0.2, 0.7));
      expect(GStorage.setting.get(SettingBoxKey.inAppPipPosition), InAppPipPosition.rememberLast.index);
    });

    testWidgets('MultitaskOverlayLayer renders In-App Video PiP frame and switches corner presets', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final mgr = MultitaskWindowManager.to;
      addTearDown(() {
        mgr
          ..closeAllMiniWindows()
          ..isDockExpanded.value = false;
      });
      await mgr.setInAppPipPositionPreset(
        InAppPipPosition.bottomRight,
        viewportSize: const Size(1280, 800),
      );
      await mgr.enterInAppVideoPip(
        title: '应用内画中画验证视频',
        viewportSize: const Size(1280, 800),
        showToast: false,
      );

      await tester.pumpWidget(
        GetMaterialApp(
          theme: ThemeData.dark(useMaterial3: true),
          builder: FlutterSmartDialog.init(),
          home: const Scaffold(
            body: Stack(
              fit: StackFit.expand,
              children: [
                ColoredBox(color: Colors.black12),
                MultitaskOverlayLayer(),
              ],
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 200));

      final pipWin = mgr.miniWindows.firstWhere((w) => w.isVideoPip);
      final pipFinder = find.byKey(Key('in_app_pip_${pipWin.id}'));
      expect(pipFinder, findsOneWidget);
      final bottomRightOrigin = tester.getTopLeft(pipFinder);
      expect(bottomRightOrigin.dx, greaterThan(600));
      expect(bottomRightOrigin.dy, greaterThan(400));

      await mgr.setInAppPipPositionPreset(
        InAppPipPosition.topLeft,
        viewportSize: const Size(1280, 800),
      );
      await tester.pump(const Duration(milliseconds: 200));
      final topLeftOrigin = tester.getTopLeft(pipFinder);
      expect(topLeftOrigin.dx, lessThan(80));
      expect(topLeftOrigin.dy, lessThan(120));
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox.shrink());
    });

    test('InAppPip drag never snaps back to corners and resize updates scale cleanly', () async {
      final mgr = MultitaskWindowManager.to;
      addTearDown(() {
        mgr.closeAllMiniWindows();
      });
      const vp = Size(1280, 800);
      await mgr.setInAppPipPositionPreset(
        InAppPipPosition.bottomRight,
        viewportSize: vp,
      );
      await mgr.enterInAppVideoPip(
        title: '自由拖拽缩放画中画测试',
        viewportSize: vp,
        showToast: false,
      );
      final pipWin = mgr.miniWindows.firstWhere((w) => w.isVideoPip);

      // Drag to center-left from default bottomRight -> stays at dragged position without snapping back!
      final draggedRect = Rect.fromLTWH(280, 190, pipWin.bounds.width, pipWin.bounds.height);
      mgr.updateInAppPipDraggedBounds(pipWin.id, draggedRect, vp, commit: true);
      final updated = mgr.miniWindows.firstWhere((w) => w.id == pipWin.id);
      expect(updated.bounds.left, closeTo(280, 1.0));
      expect(updated.bounds.top, closeTo(190, 1.0));
      expect(mgr.inAppPipPosition.value, InAppPipPosition.rememberLast);

      // Resize freely & commit -> persists scale & keeps position
      final resizedRect = Rect.fromLTWH(280, 190, 460, 259);
      mgr.updateInAppPipResizedBounds(pipWin.id, resizedRect, vp, commit: true);
      final afterResize = mgr.miniWindows.firstWhere((w) => w.id == pipWin.id);
      expect(afterResize.bounds.width, closeTo(460, 1.0));
      expect(mgr.inAppPipScale.value, greaterThan(1.1));

      // Preset size for freeform mini windows works cleanly
      final task = mgr.buildQuickRouteTask('/mall');
      await mgr.openTaskAsMiniWindow(task, viewportSize: vp);
      final miniWin = mgr.miniWindows.firstWhere((w) => !w.isVideoPip);
      mgr.setWindowPresetSize(miniWin.id, const Size(640, 500), vp);
      final resizedMini = mgr.miniWindows.firstWhere((w) => w.id == miniWin.id);
      expect(resizedMini.bounds.width, closeTo(640, 1.0));
      expect(resizedMini.bounds.height, closeTo(500, 1.0));
    });

    test('Mall cartList fixes APK params & skuList, order lifecycle uses GET confirm/cancel/express, and WebView uses biliApp UA', () async {
      final origAdapter = Request.dio.httpClientAdapter;
      final prevMain = Accounts.main;
      final reqs = <({String method, String path, Map<String, dynamic> query, dynamic body})>[];
      try {
        Accounts.accountMode[AccountType.main.index] = LoginAccount(
          BiliCookieJar.fromJson({'DedeUserID': '123456', 'bili_jct': 'csrf_test'}),
          'test_access_key',
          'test_refresh',
          null,
          'test_buvid',
        );
        Request.dio.httpClientAdapter = _FakeTestHttpAdapter((options) {
          reqs.add((
            method: options.method,
            path: options.path,
            query: Map<String, dynamic>.from(options.queryParameters),
            body: options.data,
          ));
          if (options.path.contains('/mall-c/cart/page/list')) {
            return ResponseBody.fromString(
              jsonEncode({
                'code': 0,
                'data': {
                  'cartInfo': {
                    'expenseDetail': {
                      'couponInfo': {
                        'sourceId': 'src_1',
                        'sourceAuthorityId': 'auth_1',
                        'couponName': '满99减10券',
                      },
                    },
                    'shopInfo': {
                      'shopId': 1,
                      'shopName': '会员购自营',
                      'warehouseList': [
                        {
                          'warehouseId': 10,
                          'warehouseName': '上海现货仓',
                          'groupList': [
                            {
                              'skuList': [
                                {
                                  'cartId': 9001,
                                  'itemsId': 10834681,
                                  'skuId': 2002,
                                  'shopId': 1,
                                  'shopName': '会员购自营',
                                  'itemsName': '原生测试手办',
                                  'skuSpec': '限定版',
                                  'skuNum': 2,
                                  'realAmount': '128.00',
                                  'cartIsCheck': 1,
                                },
                              ],
                            },
                          ],
                        },
                      ],
                    },
                  },
                },
              }),
              200,
              headers: {
                Headers.contentTypeHeader: ['application/json'],
              },
            );
          }
          if (options.path.contains('/api/ticket/addrinfo/list')) {
            return ResponseBody.fromString(
              jsonEncode({
                'code': 0,
                'data': [
                  {
                    'id': 77,
                    'name': '张三',
                    'phone': '13800000000',
                    'prov': '上海市',
                    'city': '上海市',
                    'area': '杨浦区',
                    'addr': '政立路485号',
                    'def': 1,
                  },
                ],
              }),
              200,
              headers: {
                Headers.contentTypeHeader: ['application/json'],
              },
            );
          }
          if (options.path.contains('/mall-c/order/express/detail')) {
            return ResponseBody.fromString(
              jsonEncode({
                'code': 0,
                'data': {
                  'com_v': '顺丰速运',
                  'sno': 'SF123456',
                  'state_v': '运输中',
                  'detail': [
                    {'time': '2026-11-28 04:00', 'context': '快件已发出'},
                  ],
                },
              }),
              200,
              headers: {
                Headers.contentTypeHeader: ['application/json'],
              },
            );
          }
          return ResponseBody.fromString(
            jsonEncode({'code': 0, 'success': true, 'data': {}}),
            200,
            headers: {
              Headers.contentTypeHeader: ['application/json'],
            },
          );
        });

        final cartRes = await MallHttp.cartList();
        expect(cartRes, isA<Success<MallCartSummary>>());
        final cart = (cartRes as Success<MallCartSummary>).response;
        expect(cart.cartLines, hasLength(1));
        expect(cart.cartLines.single.title, '原生测试手办');
        expect(cart.cartLines.single.count, 2);
        expect(cart.availableCoupon?.sourceId, 'src_1');

        final listReq = reqs.firstWhere((r) => r.path.contains('/mall-c/cart/page/list'));
        final listBody = listReq.body as Map;
        expect(listBody.containsKey('mid'), isFalse);
        expect(listBody.containsKey('tabId'), isFalse);
        expect(listBody['pageIndex'], 0);

        final addrs = await MallHttp.addressList();
        expect(addrs, isA<Success<List<MallAddressItem>>>());
        expect((addrs as Success<List<MallAddressItem>>).response.single.fullAddress, contains('政立路485号'));

        final expRes = await MallHttp.getOrderExpress(554433);
        expect(expRes, isA<Success<List<MallExpressInfo>>>());
        expect((expRes as Success<List<MallExpressInfo>>).response.single.company, '顺丰速运');

        await MallHttp.confirmOrderReceipt(554433);
        await MallHttp.cancelOrder(554433);
        await MallHttp.deleteOrder(554433);
        await MallHttp.receiveCoupon(sourceId: 'src_1', sourceAuthorityId: 'auth_1');
        expect(
          reqs.firstWhere((r) => r.path.contains('/mall-c/order/confirm')).method,
          'GET',
        );
        expect(BrowserUa.biliApp, contains('BiliApp/'));
      } finally {
        Accounts.accountMode[AccountType.main.index] = prevMain;
        Request.dio.httpClientAdapter = origAdapter;
      }
    });

    test('AI Agent seeded channels contain no third-party relay URL', () async {
      final ctr = AiAgentController();
      await ctr.ensureReady();
      expect(
        ctr.channels.any((c) => c.baseUrl.contains('tokyogiftcards.com')),
        isFalse,
      );
      expect(
        ctr.channels.any((c) => c.baseUrl == 'https://api.openai.com/v1'),
        isTrue,
      );
    });

    testWidgets('MallPage native cart tab renders interactive selection, steppers, coupons & checkout cleanly', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        GetMaterialApp(
          theme: ThemeData.dark(useMaterial3: true),
          builder: FlutterSmartDialog.init(),
          home: const MallPage(
            initialTab: 3,
            injectedFeed: [],
            injectedCart: MallCartSummary(
              totalCount: 2,
              availableCoupon: MallCouponOffer(
                sourceId: 'src_1',
                sourceAuthorityId: 'auth_1',
                title: '满199减20官方券',
              ),
              cartLines: [
                MallCartLineItem(
                  cartId: 901,
                  itemsId: 1001,
                  skuId: 2001,
                  shopId: 1,
                  shopName: '会员购自营',
                  title: '初音未来 景品手办',
                  skuSpec: '标准版',
                  priceYuan: 129.0,
                  count: 2,
                  isChecked: true,
                ),
              ],
            ),
            injectedOrders: [],
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.textContaining('初音未来 景品手办'), findsOneWidget);
      expect(find.textContaining('满199减20官方券'), findsOneWidget);
      expect(find.text('一键领券'), findsOneWidget);
      expect(find.text('去结算 (1)'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets(
      'Mini-window pin, viewport shrink clamp, nested Setting navigation & Podcast tag isolation work cleanly',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1280, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final origAdapter = Request.dio.httpClientAdapter;
        Request.dio.httpClientAdapter = _FakeTestHttpAdapter(
          (_) => ResponseBody.fromString(
            jsonEncode({'code': 0, 'data': {}}),
            200,
            headers: {
              Headers.contentTypeHeader: ['application/json'],
            },
          ),
        );
        addTearDown(() => Request.dio.httpClientAdapter = origAdapter);

        final mgr = MultitaskWindowManager.to
          ..dockedTasks.clear()
          ..miniWindows.clear()
          ..isDockExpanded.value = false
          ..setWindowMode(MultitaskWindowMode.inApp);
        mgr.activeRoute.value = '/';

        await tester.pumpWidget(
          GetMaterialApp(
            theme: ThemeData.dark(useMaterial3: true),
            navigatorObservers: [MultitaskWindowManager.routeObserver],
            builder: FlutterSmartDialog.init(
              builder: (_, child) => Stack(
                fit: StackFit.expand,
                children: [
                  child!,
                  const MultitaskOverlayLayer(),
                ],
              ),
            ),
            home: const Scaffold(body: Center(child: Text('主界面底层'))),
          ),
        );
        await tester.pump(const Duration(milliseconds: 80));

        await mgr.openTaskAsMiniWindow(
          ParkedTaskEntry(
            id: 'test_setting_mini',
            route: '/setting',
            title: '应用设置',
            iconCodePoint: Icons.settings_rounded.codePoint,
            accentColorValue: 0xFF7E57C2,
            customBuilder: (_) => const SettingPage(),
            parkedAtMs: DateTime.now().millisecondsSinceEpoch,
          ),
          viewportSize: const Size(1280, 800),
        );
        await tester.pump(const Duration(milliseconds: 120));
        final winId = mgr.miniWindows.single.id;

        // 1. Pin window via togglePinWindow -> stays visible across route minimization
        mgr.togglePinWindow(winId);
        expect(mgr.miniWindows.single.isPinned, isTrue);
        mgr.minimizeWindowsForRoute('/search');
        await tester.pump(const Duration(milliseconds: 60));
        expect(mgr.miniWindows.single.isMinimized, isFalse);

        // 2. Navigating inside mini SettingPage pushes inside local mini-window Navigator cleanly
        await tester.tap(find.text('音视频设置').first);
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.byType(BackButton), findsOneWidget);
        expect(mgr.miniWindows.single.isMinimized, isFalse);
        expect(tester.takeException(), isNull);

        // 3. Moving window far right then shrinking parent viewport clamps frame strictly onscreen
        mgr.updateWindowBounds(
          winId,
          const Rect.fromLTWH(860, 120, 380, 520),
          const Size(1280, 800),
        );
        await tester.pump(const Duration(milliseconds: 80));
        await tester.binding.setSurfaceSize(const Size(480, 640));
        await tester.pump(const Duration(milliseconds: 100));
        final topLeft = tester.getTopLeft(find.byKey(Key('mini_win_frame_$winId')));
        expect(topLeft.dx, greaterThanOrEqualTo(0));
        expect(topLeft.dx, lessThan(240));
        expect(tester.takeException(), isNull);

        // 4. Tagged Podcast controllers isolate cleanly without touching global registrations
        final globalPick = Get.put(PodcastPickController());
        final miniPick = Get.put(
          PodcastPickController(),
          tag: 'mini_podcast_$winId',
        );
        expect(identical(globalPick, miniPick), isFalse);
        Get.delete<PodcastPickController>(tag: 'mini_podcast_$winId', force: true);
        expect(Get.isRegistered<PodcastPickController>(), isTrue);
        Get.delete<PodcastPickController>(force: true);

        mgr.closeAllMiniWindows();
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(seconds: 11));
      },
    );

    testWidgets(
      'In-App Video PiP supports wider 0.55..2.2 scale and compact HUD popover without overflow',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(500, 740));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final mgr = MultitaskWindowManager.to
          ..dockedTasks.clear()
          ..miniWindows.clear()
          ..isDockExpanded.value = false
          ..setWindowMode(MultitaskWindowMode.inApp);
        await mgr.setInAppPipScale(1.0, viewportSize: const Size(500, 740));
        await mgr.setInAppPipPositionPreset(
          InAppPipPosition.bottomRight,
          viewportSize: const Size(500, 740),
        );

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
        await tester.pump(const Duration(milliseconds: 80));

        await mgr.enterInAppVideoPip(
          title: '紧凑画中画测试视频',
          subtitle: 'BV1compactTest',
          mediaArguments: {
            'aid': 778899,
            'bvid': 'BV1compactTest',
            'cid': 665544,
            'videoType': VideoType.ugc,
          },
          viewportSize: const Size(500, 740),
          showToast: false,
        );
        await tester.pump(const Duration(milliseconds: 120));
        final pip = mgr.miniWindows.single;
        expect(pip.isVideoPip, isTrue);

        // Verify scale clamp range supports 0.55 and 2.15
        await mgr.setInAppPipScale(2.15, viewportSize: const Size(1280, 800));
        expect(mgr.inAppPipScale.value, closeTo(2.15, 0.01));
        await mgr.setInAppPipScale(0.55, viewportSize: const Size(500, 740));
        expect(mgr.inAppPipScale.value, closeTo(0.55, 0.01));

        // Reset to compact (<280px) size & tap body -> open more menu cleanly
        await mgr.setInAppPipScale(0.95, viewportSize: const Size(500, 740));
        await tester.pump(const Duration(milliseconds: 100));
        await tester.tap(find.byKey(Key('in_app_pip_${pip.id}')));
        await tester.pump(const Duration(milliseconds: 260));
        await tester.tap(find.byTooltip('更多小窗操作'));
        await tester.pump(const Duration(milliseconds: 150));
        expect(find.text('关闭画中画'), findsOneWidget);
        expect(find.text('记住上次拖动位置'), findsOneWidget);
        expect(tester.takeException(), isNull);

        mgr.closeAllMiniWindows();
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(seconds: 11));
      },
    );
  });
}

class _FakeTestHttpAdapter implements HttpClientAdapter {
  _FakeTestHttpAdapter(this.handler);

  final ResponseBody Function(RequestOptions options) handler;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async =>
      handler(options);

  @override
  void close({bool force = false}) {}
}
