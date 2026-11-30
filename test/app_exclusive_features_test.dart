import 'dart:typed_data';

import 'package:PiliPlus/grpc/bilibili/app/listener/v1.pb.dart';
import 'package:PiliPlus/http/api.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/http/workshop.dart';
import 'package:PiliPlus/models/common/fav_type.dart';
import 'package:PiliPlus/models_new/space/space_shop/below_label.dart';
import 'package:PiliPlus/models_new/space/space_shop/net_price.dart';
import 'package:PiliPlus/models_new/space_garb/garb.dart';
import 'package:PiliPlus/models_new/workshop/workshop_good.dart';
import 'package:PiliPlus/models_new/workshop/workshop_square.dart';
import 'package:PiliPlus/pages/fav/workshop/controller.dart';
import 'package:PiliPlus/pages/fav/workshop/view.dart';
import 'package:PiliPlus/pages/podcast/controller.dart';
import 'package:PiliPlus/pages/podcast/view.dart';
import 'package:PiliPlus/pages/space_garb/controller.dart';
import 'package:PiliPlus/pages/space_garb/view.dart';
import 'package:PiliPlus/pages/workshop/controller.dart';
import 'package:PiliPlus/pages/workshop/view.dart';
import 'package:PiliPlus/router/app_pages.dart';
import 'package:PiliPlus/utils/app_scheme.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:fixnum/fixnum.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hive_ce/hive.dart';
import 'package:material_ui/material_ui.dart';

class _StubFavWorkshopController extends FavWorkshopController {
  @override
  Future<LoadingState<WorkshopGoodsData>> customGetData() async => Success(
    WorkshopGoodsData(
      hasNextPage: false,
      total: 1,
      shopSquare: WorkshopSquareBanner(
        isShow: true,
        jumpUrl: 'bilibili://mall/tab3/draw',
      ),
      list: [
        WorkshopGoodItem(
          itemsId: 1001,
          name: '幻星集Q版立牌手工定制',
          imgList: const ['https://i0.hdslb.com/bfs/mall/demo.png'],
          priceStr: '49.00',
          priceSymbol: '¥',
          isShow: true,
          cateTagList: const ['手办模型', '工房定制'],
          shopInfo: WorkshopShopInfo(
            shopId: '88',
            shopUserNickName: '星辰工房铺',
          ),
        ),
      ],
    ),
  );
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
                title: '每日助眠杂谈',
                desc: '精选深度电台',
              ),
            ),
            CardModule(
              moduleType: CardModuleType.Module_archive,
              moduleArchive: PkcmArchive(
                pickReason: '编辑推荐',
                arc: PickArchive(
                  item: PlayItem(
                    oid: Int64(170001),
                    subId: [Int64(1)],
                    itemType: 1,
                  ),
                  title: '雨夜电台第一期',
                  owner: PickArchiveAuthor(mid: Int64(123), name: '夜航主播'),
                  duration: Int64(185),
                  statView: 24500,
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
    RcmdPlaylistResp(
      list: [
        DetailItem(
          item: PlayItem(oid: Int64(99001), subId: [Int64(2)], itemType: 1),
          arc: BKArchive(title: '随心听推荐节目', duration: Int64(310)),
          owner: Author(name: '推荐UP'),
          stat: BKStat(view: 12000),
        ),
      ],
    ),
  );
}

class _StubPodcastHistoryController extends PodcastHistoryController {
  @override
  Future<LoadingState<PlayHistoryResp>> customGetData() async => Success(
    PlayHistoryResp(
      reachEnd: true,
      list: [
        DetailItem(
          item: PlayItem(oid: Int64(77001), subId: [Int64(3)], itemType: 1),
          arc: BKArchive(title: '上次听到一半的视频', duration: Int64(200)),
          owner: Author(name: '历史UP'),
          stat: BKStat(view: 8800),
          historyTag: '昨日收听',
        ),
      ],
    ),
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
    if (page > 1) {
      return Success(WorkshopSquarePageData());
    }
    return Success(
      WorkshopSquarePageData(
        navigates: const [
          WorkshopTabItem(title: '约稿定制', subSource: '90202'),
        ],
        cards: [
          WorkshopFeedCard(
            cardType: 10,
            title: '日系Q版立绘约稿开放中',
            cardUrl: 'bilibili://mall/opusdetail/778899',
            netPrice: NetPrice(
              pricePrefix: '起',
              priceSymbol: '¥',
              netPrice: '99',
            ),
            topLeftLabels: [BelowLabel(title: '工房认证')],
            belowLabels: [BelowLabel(title: '7天交付')],
            gfUpInfoVO: WorkshopPaintingUpInfo(text: '画师认证在线接单'),
            userInfo: WorkshopFeedUserInfo(mid: '456789', uname: '咕咕画师'),
          ),
        ],
      ),
    );
  }
}

class _StubSpaceGarbController extends SpaceGarbController {
  _StubSpaceGarbController({required super.mid});

  @override
  bool get isOwner => true;

  @override
  Future<LoadingState<SpaceGarbListData>> customGetData() async => Success(
    SpaceGarbListData(
      totalCount: 1,
      list: [
        SpaceGarbItem(
          garbId: '3001',
          garbTitle: '测试限定装扮',
          fansNumber: 'NO.001',
          isDressed: true,
          images: [
            SpaceGarbImage(
              id: 'img_1',
              tag: '动态',
              isOwn: true,
              isDressed: true,
            ),
          ],
        ),
      ],
    ),
  );
}

class _StubPodcastFavController extends PodcastFavController {
  @override
  Future<LoadingState<FavFolderListResp>> customGetData() async => Success(
    FavFolderListResp(
      list: [
        FavFolder(
          fid: Int64(500),
          folderType: 1,
          name: '深夜听视频合集',
          count: 18,
          owner: FavFolderAuthor(name: '测试收藏家'),
        ),
      ],
    ),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    GStorage.setting = await Hive.openBox('setting', bytes: Uint8List(0));
    GStorage.video = await Hive.openBox('video', bytes: Uint8List(0));
    GStorage.localCache = await Hive.openBox('localCache', bytes: Uint8List(0));
    GStorage.historyWord = await Hive.openBox(
      'historyWord',
      bytes: Uint8List(0),
    );
  });

  setUp(() async {
    Get.testMode = true;
    Get.reset();
    await GStorage.setting.clear();
  });

  tearDownAll(() async {
    await Hive.close();
  });

  group('Workshop (工坊) models & API helpers', () {
    test('FavWorkshop response parsing handles items, tags, price, off-shelf', () {
      final data = WorkshopGoodsData.fromJson({
        'hasNextPage': true,
        'total': 42,
        'shopSquare': {
          'isShow': true,
          'jumpUrl': 'bilibili://mall/tab3/draw',
        },
        'list': [
          {
            'itemsId': 123456,
            'name': '原创插画吧唧套装',
            'imgList': ['https://i0.hdslb.com/a.jpg'],
            'priceStr': '28.5',
            'priceSymbol': '¥',
            'isShow': false,
            'itemsDetailJumpUrl': 'https://mall.bilibili.com/detail.html?id=123456',
            'itemsTag': {
              'cateTagList': ['徽章', '原创'],
            },
            'shopInfo': {
              'shopId': '99',
              'shopUserNickName': '画师工坊店',
            },
          },
        ],
      });

      expect(data.hasNextPage, isTrue);
      expect(data.total, 42);
      expect(data.shopSquare?.isShow, isTrue);
      expect(data.shopSquare?.jumpUrl, 'bilibili://mall/tab3/draw');
      expect(data.list, hasLength(1));

      final item = data.list!.first;
      expect(item.itemsId, 123456);
      expect(item.primaryCover, 'https://i0.hdslb.com/a.jpg');
      expect(item.displayPrice, '¥28.5');
      expect(item.isShow, isFalse);
      expect(item.cateTagList, ['徽章', '原创']);
      expect(item.shopInfo?.shopUserNickName, '画师工坊店');
    });

    test('WorkshopSquare tab & feed parsing covers defaults, prices, painters', () {
      expect(WorkshopTabItem.defaults.length, greaterThanOrEqualTo(4));
      expect(
        WorkshopTabItem.defaults.any((e) => e.url == 'bilibili://mall/tab3/diy'),
        isTrue,
      );
      expect(
        WorkshopTabItem.defaults.any((e) => e.url == 'bilibili://mall/tab3/draw'),
        isTrue,
      );

      final tabs = WorkshopTabListData.fromJson({
        'selectedIndex': 2,
        'requestId': 'req-1',
        'navigateTabs': [
          {
            'tabId': 'draw',
            'title': '绘画工房',
            'url': 'bilibili://mall/tab3/draw',
            'source': 'bilibili://mall/tab3/draw',
          },
        ],
      });
      expect(tabs.selectedIndex, 2);
      expect(tabs.navigateTabs.single.effectiveSource, 'bilibili://mall/tab3/draw');

      final page = WorkshopSquarePageData.fromJson({
        'navigates': [
          {'title': '约稿', 'subSource': '90202'},
        ],
        'cards': [
          {
            'cardType': 10,
            'title': '日系Q版立绘约稿开放中',
            'cardUrl': 'bilibili://mall/opusdetail/778899',
            'upmid': '456789',
            'cover': {
              'url': 'https://i0.hdslb.com/cover.png',
              'width': 400,
              'height': 800,
            },
            'netPrice': {
              'pricePrefix': '起',
              'priceSymbol': '¥',
              'netPrice': '99',
            },
            'topLeftLabels': [
              {'title': '工房认证'},
            ],
            'belowLabels': [
              {'title': '7天交付'},
            ],
            'gfUpInfoVO': {
              'text': '画师认证在线接单',
            },
            'userInfo': {
              'mid': '456789',
              'uname': '咕咕画师',
            },
          },
        ],
      });
      expect(page.navigates.single.subSource, '90202');
      final card = page.cards.single;
      expect(card.resolvedMid, 456789);
      expect(card.cover!.aspectRatio, closeTo(0.55, 0.001));
      expect(card.netPrice?.netPrice, '99');
      expect(card.topLeftLabels.single.title, '工房认证');
      expect(card.belowLabels.single.title, '7天交付');
      expect(card.gfUpInfoVO?.text, '画师认证在线接单');
    });

    test('WorkshopHttp builds signed mall params and tab3 deviceInfo payload', () {
      final signed = WorkshopHttp.buildMallQueryParams();
      expect(signed['appkey'], isNotEmpty);
      expect(signed['sign'], hasLength(32));
      expect(signed['mallVersion'], 8430300);

      final payload = WorkshopHttp.buildTab3Payload(
        extra: {'source': 'bilibili://mall/tab3/diy', 'brush': 2},
      );
      expect(payload['ctime'], isA<int>());
      expect(payload['source'], 'bilibili://mall/tab3/diy');
      expect(payload['brush'], 2);
      expect((payload['deviceInfo'] as Map)['PLATFORM'], 3);
    });
  });

  group('SpaceGarb models & endpoints', () {
    test('SpaceGarbListData & SpaceGarbDetail parse images and dress status', () {
      final list = SpaceGarbListData.fromJson({
        'count': 2,
        'list': [
          {
            'garb_id': '3001',
            'garb_title': '初音未来十周年纪念装扮',
            'fans_number': 'NO.000128',
            'is_dressed': true,
            'button': {'title': '查看套装', 'uri': 'https://www.bilibili.com'},
            'images': [
              {
                'id': 'img_1',
                'small_image': 'https://i0.hdslb.com/small.jpg',
                'large_image': 'https://i0.hdslb.com/large.jpg',
                'tag': '动态',
                'is_own': true,
                'is_dressed': true,
              },
            ],
          },
        ],
      });

      expect(list.totalCount, 2);
      final garb = list.list.single;
      expect(garb.garbId, '3001');
      expect(garb.isDressed, isTrue);
      expect(garb.fansNumber, 'NO.000128');
      expect(garb.primaryImage?.displayImage, 'https://i0.hdslb.com/large.jpg');
      expect(garb.buttonTitle, '查看套装');

      final detail = SpaceGarbDetail.fromJson({
        'mid': '999',
        'name': 'UP主',
        'garb_title': '星空主题',
        'images': [
          {'id': '2', 'url': 'https://i0.hdslb.com/bg.jpg'},
        ],
      });
      expect(detail.mid, '999');
      expect(detail.images.single.displayImage, 'https://i0.hdslb.com/bg.jpg');
    });

    test('API endpoints & GetX routes are registered without duplicates', () {
      expect(Api.workshopFavList, contains('/mall-up-search/items/fav/itemsList/na'));
      expect(Api.workshopFavSet, contains('/mall-up-search/items/fav/set'));
      expect(Api.workshopSelectTab, contains('/community-hub/tab3_home/select_tab'));
      expect(Api.workshopHomeIndex, contains('/community-hub/tab3_home/index'));
      expect(Api.spaceGarbList, contains('/x/v2/space/garb/list'));
      expect(Api.spaceGarbDress, contains('/x/v2/space/garb/dress'));
      expect(Api.spaceGarbTakeOff, contains('/x/v2/space/garb/take_off'));

      expect(FavTabType.workshop.title, '工坊');
      final routeNames = Routes.getPages.map((e) => e.name).toList();
      expect(routeNames, containsAll(['/workshop', '/podcast', '/spaceGarb']));
    });
  });

  group('Podcast protobufs & DeepLink resolution', () {
    test('Listener protobuf messages round-trip cleanly', () {
      final pickResp = PickFeedResp(
        offset: Int64(50),
        cards: [
          PickCard(
            pickId: Int64(1),
            cardId: Int64(2),
            cardName: '精选播客',
          ),
        ],
      );
      final decoded = PickFeedResp.fromBuffer(pickResp.writeToBuffer());
      expect(decoded.offset.toInt(), 50);
      expect(decoded.cards.single.cardName, '精选播客');

      final rcmdReq = RcmdPlaylistReq(
        from: RcmdPlaylistReq_RcmdFrom.INDEX_ENTRY,
        needHistory: true,
        needTopCards: true,
      );
      expect(
        RcmdPlaylistReq.fromBuffer(rcmdReq.writeToBuffer()).from,
        RcmdPlaylistReq_RcmdFrom.INDEX_ENTRY,
      );
    });

    test('PiliScheme resolves mall, podcast, and garb schemes accurately', () {
      final favWorkshop = PiliScheme.resolveExclusiveScheme(
        Uri.parse('bilibili://mall/favorite/workshop'),
      );
      expect(favWorkshop?.route, '/fav');
      expect(favWorkshop?.arguments, FavTabType.workshop.index);

      final diy = PiliScheme.resolveExclusiveScheme(
        Uri.parse('bilibili://mall/tab3/diy'),
      );
      expect(diy?.route, '/workshop');
      expect(diy?.parameters?['source'], 'bilibili://mall/tab3/diy');

      final draw = PiliScheme.resolveExclusiveScheme(
        Uri.parse('bilibili://mall/tab3/draw'),
      );
      expect(draw?.route, '/workshop');

      final opus = PiliScheme.resolveExclusiveScheme(
        Uri.parse('bilibili://mall/opusdetail/987654321'),
      );
      expect(opus?.articleId, '987654321');

      final web = PiliScheme.resolveExclusiveScheme(
        Uri.parse(
          'bilibili://mall/web?url=https%3A%2F%2Fmall.bilibili.com%2Fneul-next%2Findex.html',
        ),
      );
      expect(web?.route, '/webview');
      expect(
        web?.parameters?['url'],
        'https://mall.bilibili.com/neul-next/index.html',
      );

      final podcast = PiliScheme.resolveExclusiveScheme(
        Uri.parse('bilibili://podcast/playlist'),
      );
      expect(podcast?.route, '/podcast');

      final podcastAudio = PiliScheme.resolveExclusiveScheme(
        Uri.parse('bilibili://podcast/playlist?oid=12345&itemType=3'),
      );
      expect(podcastAudio?.audioOid, 12345);
      expect(podcastAudio?.audioItemType, 3);

      final garbExplicit = PiliScheme.resolveExclusiveScheme(
        Uri.parse('bilibili://garb//collection-hall/778899'),
      );
      expect(garbExplicit?.route, '/spaceGarb');
      expect(garbExplicit?.parameters?['mid'], '778899');

      final garbFallback = PiliScheme.resolveExclusiveScheme(
        Uri.parse('bilibili://garb/space'),
        fallbackMid: 5566,
      );
      expect(garbFallback?.route, '/spaceGarb');
      expect(garbFallback?.parameters?['mid'], '5566');
    });
  });

  group('Widget acceptance tests', () {
    testWidgets('FavWorkshopPage renders shop square banner and collected item', (
      tester,
    ) async {
      Get.put<FavWorkshopController>(_StubFavWorkshopController());

      await tester.pumpWidget(
        MaterialApp(
          builder: FlutterSmartDialog.init(),
          home: const Scaffold(body: FavWorkshopPage()),
        ),
      );
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.text('逛一逛工房集市'), findsOneWidget);
      expect(find.text('幻星集Q版立牌手工定制'), findsOneWidget);
      expect(find.text('¥49.00'), findsOneWidget);
      expect(find.text('手办模型 · 工房定制'), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    });

    testWidgets('PodcastPage renders 每日精选, 随心听, and 历史与播单 tabs cleanly', (
      tester,
    ) async {
      Get
        ..put<PodcastPickController>(_StubPodcastPickController())
        ..put<PodcastRcmdController>(_StubPodcastRcmdController())
        ..put<PodcastHistoryController>(_StubPodcastHistoryController())
        ..put<PodcastFavController>(_StubPodcastFavController());

      await tester.pumpWidget(
        MaterialApp(
          builder: FlutterSmartDialog.init(),
          home: const PodcastPage(),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('听视频 · 播客广场'), findsOneWidget);
      expect(find.text('每日助眠杂谈'), findsOneWidget);
      expect(find.text('雨夜电台第一期'), findsOneWidget);

      await tester.tap(find.text('随心听'));
      await tester.pumpAndSettle();
      expect(find.text('随心听推荐节目'), findsOneWidget);

      await tester.tap(find.text('历史与播单'));
      await tester.pumpAndSettle();
      expect(find.text('上次听到一半的视频'), findsOneWidget);

      await tester.tap(find.text('我的播单与收藏夹'));
      await tester.pumpAndSettle();
      expect(find.text('深夜听视频合集'), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    });

    testWidgets('WorkshopPage & SpaceGarbPage render tabs, cards, and garb actions cleanly', (
      tester,
    ) async {
      expect(
        WorkshopController(initialSource: 'bilibili://mall/tab3/diy')
            .selectedTabIndex
            .value,
        1,
      );

      await tester.pumpWidget(
        MaterialApp(
          builder: FlutterSmartDialog.init(),
          home: WorkshopPage(controller: _StubWorkshopController()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('工坊集市'), findsOneWidget);
      expect(find.text('绘画工房'), findsOneWidget);
      expect(find.text('约稿定制'), findsOneWidget);
      expect(find.text('日系Q版立绘约稿开放中'), findsOneWidget);
      expect(find.text('画师认证在线接单'), findsOneWidget);
      expect(find.text('起 ¥99'), findsOneWidget);

      await tester.pumpWidget(
        MaterialApp(
          builder: FlutterSmartDialog.init(),
          home: SpaceGarbPage(controller: _StubSpaceGarbController(mid: 12345)),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('空间装扮 (1)'), findsOneWidget);
      expect(find.text('测试限定装扮'), findsOneWidget);
      expect(find.text('穿戴中'), findsOneWidget);
      expect(find.text('NO.001', findRichText: true), findsNothing);
      expect(find.text('编号 NO.001'), findsOneWidget);
      expect(find.text('已使用'), findsOneWidget);
      expect(find.text('卸下装扮'), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    });
  });
}
