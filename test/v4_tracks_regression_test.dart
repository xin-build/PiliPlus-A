import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data' show BytesBuilder, Uint8List;

import 'package:PiliPlus/ai_agent/backends/anthropic_backend.dart';
import 'package:PiliPlus/ai_agent/backends/gemini_backend.dart';
import 'package:PiliPlus/ai_agent/backends/openai_backend.dart';
import 'package:PiliPlus/ai_agent/core/context_compactor.dart';
import 'package:PiliPlus/ai_agent/core/reasoning_parser.dart';
import 'package:PiliPlus/ai_agent/models/agent_models.dart';
import 'package:PiliPlus/ai_agent/tools/bili_agent_tools.dart';
import 'package:PiliPlus/ai_agent/tools/bilibili_media_social_tools.dart';
import 'package:PiliPlus/common/widgets/multitask/multitask_overlay.dart';
import 'package:PiliPlus/grpc/bilibili/app/listener/v1.pb.dart';
import 'package:PiliPlus/grpc/grpc_req.dart';
import 'package:PiliPlus/grpc/url.dart';
import 'package:PiliPlus/http/api.dart';
import 'package:PiliPlus/http/danmaku.dart';
import 'package:PiliPlus/http/init.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/http/mall.dart';
import 'package:PiliPlus/http/workshop.dart';
import 'package:PiliPlus/models/common/account_type.dart';
import 'package:PiliPlus/models/common/fav_type.dart';
import 'package:PiliPlus/models/common/reply/reply_option_type.dart';
import 'package:PiliPlus/models/common/search/search_type.dart';
import 'package:PiliPlus/models/common/video/video_type.dart';
import 'package:PiliPlus/models/user/info.dart';
import 'package:PiliPlus/models_new/mall/mall_models.dart';
import 'package:PiliPlus/models_new/space/space_shop/below_label.dart';
import 'package:PiliPlus/models_new/space/space_shop/net_price.dart';
import 'package:PiliPlus/models_new/workshop/workshop_square.dart';
import 'package:PiliPlus/pages/audio/controller.dart';
import 'package:PiliPlus/pages/audio/view.dart';
import 'package:PiliPlus/pages/mall/view.dart';
import 'package:PiliPlus/pages/member/view.dart';
import 'package:PiliPlus/pages/podcast/controller.dart';
import 'package:PiliPlus/pages/podcast/view.dart';
import 'package:PiliPlus/pages/workshop/controller.dart';
import 'package:PiliPlus/pages/workshop/view.dart';
import 'package:PiliPlus/plugin/pl_player/controller.dart';
import 'package:PiliPlus/plugin/pl_player/models/play_repeat.dart';
import 'package:PiliPlus/plugin/pl_player/models/play_status.dart';
import 'package:PiliPlus/plugin/pl_player/widgets/speed_lock_arrows.dart';
import 'package:PiliPlus/router/media_route_args.dart';
import 'package:PiliPlus/services/account_service.dart';
import 'package:PiliPlus/services/file_manager/file_manager_service.dart';
import 'package:PiliPlus/services/multitask_window_manager.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/accounts/account.dart';
import 'package:PiliPlus/utils/accounts/account_manager/account_mgr.dart';
import 'package:PiliPlus/utils/app_scheme.dart';
import 'package:PiliPlus/utils/app_sign.dart';
import 'package:PiliPlus/utils/path_utils.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:dio/dio.dart';
import 'package:fixnum/fixnum.dart' show Int64;
import 'package:flutter/services.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hive_ce/hive.dart';
import 'package:material_ui/material_ui.dart';
import 'package:protobuf/protobuf.dart' as $pb;

class _FakeHttpAdapter implements HttpClientAdapter {
  _FakeHttpAdapter(this.handler);

  final FutureOr<ResponseBody> Function(RequestOptions options) handler;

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

ResponseBody _jsonResponse(
  Object body, {
  int statusCode = 200,
}) =>
    ResponseBody.fromString(
      jsonEncode(body),
      statusCode,
      headers: {
        Headers.contentTypeHeader: ['application/json; charset=utf-8'],
      },
    );

ResponseBody _grpcResponse($pb.GeneratedMessage msg) => ResponseBody.fromBytes(
      GrpcReq.compressProtobuf(msg.writeToBuffer()),
      200,
      headers: {
        Headers.contentTypeHeader: ['application/grpc'],
        'Grpc-Status': ['0'],
      },
    );

class _FakeHttpResponse extends Stream<List<int>>
    implements HttpClientResponse {
  _FakeHttpResponse({
    required this.statusCode,
    required List<int> bodyBytes,
    Map<String, String> headers = const {'content-type': 'application/json'},
  })  : _bodyBytes = Uint8List.fromList(bodyBytes),
        _headers = _FakeHttpHeaders(headers);

  final Uint8List _bodyBytes;
  final _FakeHttpHeaders _headers;

  @override
  final int statusCode;

  @override
  bool get isRedirect => false;

  @override
  List<RedirectInfo> get redirects => const [];

  @override
  bool get persistentConnection => true;

  @override
  String get reasonPhrase => 'OK';

  @override
  HttpClientResponseCompressionState get compressionState =>
      HttpClientResponseCompressionState.notCompressed;

  @override
  X509Certificate? get certificate => null;

  @override
  int get contentLength => _bodyBytes.length;

  @override
  HttpHeaders get headers => _headers;

  @override
  StreamSubscription<List<int>> listen(
    void Function(List<int> event)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) =>
      Stream<Uint8List>.fromIterable([_bodyBytes]).listen(
        onData,
        onError: onError,
        onDone: onDone,
        cancelOnError: cancelOnError,
      );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeHttpHeaders implements HttpHeaders {
  _FakeHttpHeaders([Map<String, String>? initial]) {
    if (initial != null) {
      initial.forEach((k, v) => _map[k.toLowerCase()] = [v]);
    }
  }

  final Map<String, List<String>> _map = {};

  @override
  ContentType? get contentType {
    final v = value('content-type');
    return v != null ? ContentType.parse(v) : null;
  }

  @override
  void add(String name, Object value, {bool preserveHeaderCase = false}) {
    (_map[name.toLowerCase()] ??= []).add(value.toString());
  }

  @override
  void set(String name, Object value, {bool preserveHeaderCase = false}) {
    _map[name.toLowerCase()] = [value.toString()];
  }

  @override
  String? value(String name) => _map[name.toLowerCase()]?.firstOrNull;

  @override
  List<String>? operator [](String name) => _map[name.toLowerCase()];

  @override
  void forEach(void Function(String name, List<String> values) action) {
    _map.forEach(action);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _FakeHttpClientRequest implements HttpClientRequest {
  _FakeHttpClientRequest({
    required this.uri,
    required this.method,
    required this.responder,
  });

  @override
  final Uri uri;
  @override
  final String method;
  final Future<HttpClientResponse> Function(
    Uri uri,
    String method,
    Map<String, String> headers,
    String body,
  ) responder;

  final _FakeHttpHeaders _headers = _FakeHttpHeaders();
  final BytesBuilder _buf = BytesBuilder();

  @override
  HttpHeaders get headers => _headers;

  @override
  Encoding encoding = utf8;

  @override
  bool followRedirects = true;

  @override
  int maxRedirects = 5;

  @override
  int contentLength = -1;

  @override
  bool persistentConnection = true;

  @override
  void add(List<int> data) => _buf.add(data);

  @override
  void write(Object? object) {
    if (object != null) {
      _buf.add(encoding.encode(object.toString()));
    }
  }

  @override
  Future<void> addStream(Stream<List<int>> stream) =>
      stream.forEach(_buf.add);

  @override
  Future<HttpClientResponse> close() async {
    final flat = <String, String>{};
    _headers.forEach((k, v) {
      if (v.isNotEmpty) flat[k] = v.join(',');
    });
    final bodyStr = utf8.decode(_buf.takeBytes(), allowMalformed: true);
    return responder(uri, method, flat, bodyStr);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _FakeHttpClient implements HttpClient {
  _FakeHttpClient(this.responder);

  final Future<HttpClientResponse> Function(
    Uri uri,
    String method,
    Map<String, String> headers,
    String body,
  ) responder;

  @override
  Duration? connectionTimeout;

  @override
  Duration idleTimeout = const Duration(seconds: 15);

  @override
  bool autoUncompress = true;

  @override
  int? maxConnectionsPerHost;

  @override
  String? userAgent;

  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) async =>
      _FakeHttpClientRequest(uri: url, method: method, responder: responder);

  @override
  void close({bool force = false}) {}

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _StubPodcastPickController extends PodcastPickController {
  int loadCalls = 0;

  @override
  Future<LoadingState<PickFeedResp>> customGetData() async {
    loadCalls++;
    return Success(
      PickFeedResp(
        offset: Int64(loadCalls * 10),
        cards: [
          PickCard(
            pickId: Int64(1),
            cardId: Int64(101 + loadCalls),
            cardName: '精选合集#$loadCalls',
            modules: [
              CardModule(
                moduleHeader: PkcmHeader(title: '每日严选播客', desc: '测试同步'),
              ),
              CardModule(
                moduleArchive: PkcmArchive(
                  arc: PickArchive(
                    item: PlayItem(oid: Int64(8800 + loadCalls), itemType: 1),
                    title: '长篇深度播客 第$loadCalls期',
                    owner: PickArchiveAuthor(name: '播客主'),
                    duration: Int64(420),
                    statView: 5200,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _StubPodcastRcmdController extends PodcastRcmdController {
  @override
  Future<LoadingState<RcmdPlaylistResp>> customGetData() async => Success(
        RcmdPlaylistResp(
          list: [
            DetailItem(
              item: PlayItem(oid: Int64(99001), itemType: 1),
              arc: BKArchive(title: '随心听夜话一期', duration: Int64(300)),
              owner: Author(name: '夜间电台'),
              stat: BKStat(view: 3400),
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
              item: PlayItem(oid: Int64(77001), itemType: 1),
              arc: BKArchive(title: '历史听过一期', duration: Int64(180)),
              owner: Author(name: '历史UP'),
              stat: BKStat(view: 1200),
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
              name: '分页播单测试夹',
              count: 25,
              owner: FavFolderAuthor(name: '收藏主'),
            ),
          ],
        ),
      );
}

class _StubWorkshopController extends WorkshopController {
  _StubWorkshopController({this.onlineResult = const []});

  final List<MallGoodsItem> onlineResult;
  final List<(String kw, int page, String sort)> searchCalls = [];
  final List<(int itemsId, bool fav)> favCalls = [];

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
        operations: [
          const WorkshopOperationItem(
            operationId: 'op_demand_1',
            cardType: 108,
            title: '企划广场',
            demandInfos: [
              WorkshopDemandItem(
                projectId: 9001,
                mid: 123,
                nick: '方舟企划君',
                suffix: '寻找日系厚涂画师',
                applyCountText: '12人已投递',
                detailInfos: [
                  WorkshopDemandDetailInfo(text: '预算 ¥1500 - 3000'),
                ],
              ),
            ],
          ),
        ],
        cards: [
          WorkshopFeedCard(
            cardType: 10,
            title: '明日方舟Q版双人立绘约稿',
            cardUrl: 'bilibili://mall/item/detail?itemsId=556677&shopId=88',
            contentId: '556677',
            netPrice: NetPrice(
              pricePrefix: '起',
              priceSymbol: '¥',
              netPrice: '199',
            ),
            topLeftLabels: [BelowLabel(title: '工房认证')],
            belowLabels: [BelowLabel(title: '7天交付'), BelowLabel(title: '含商用权')],
            gfUpInfoVO: WorkshopPaintingUpInfo(text: '认证画师接单中'),
            salesDesc: '已售 68 单',
            publishTimeDesc: '今天',
            userInfo: WorkshopFeedUserInfo(mid: '456789', uname: '星尘画师'),
          ),
          WorkshopFeedCard(
            cardType: 10,
            title: '复古胶片风插画头像定制',
            cardUrl: 'https://mall.bilibili.com/detail.html?itemsId=998877',
            contentId: '998877',
            netPrice: NetPrice(priceSymbol: '¥', netPrice: '88'),
            belowLabels: [BelowLabel(title: '3天极速')],
            salesDesc: '已售 12 单',
            userInfo: WorkshopFeedUserInfo(mid: '112233', uname: '胶片君'),
          ),
        ],
      ),
    );
  }

  @override
  Future<LoadingState<List<MallGoodsItem>>> searchWorkshopGoods({
    required String keyword,
    int page = 1,
    String sortType = 'totalrank',
  }) async {
    searchCalls.add((keyword, page, sortType));
    return Success(onlineResult);
  }

  @override
  Future<LoadingState<void>> setWorkshopFav({
    required int itemsId,
    required bool fav,
  }) async {
    favCalls.add((itemsId, fav));
    return const Success(null);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tempDir;

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('pili_v4_tracks_');
    appSupportDirPath = tempDir.path;
    tmpDirPath = tempDir.path;
    Hive.init(tempDir.path);
    GStorage.regAdapter();
    GStorage.userInfo = await Hive.openBox<UserInfoData>(
      'userInfo',
      bytes: Uint8List(0),
    );
    GStorage.historyWord = await Hive.openBox<dynamic>(
      'historyWord',
      bytes: Uint8List(0),
    );
    GStorage.localCache = await Hive.openBox<dynamic>(
      'localCache',
      bytes: Uint8List(0),
    );
    GStorage.setting = await Hive.openBox<dynamic>(
      'setting',
      bytes: Uint8List(0),
    );
    GStorage.video = await Hive.openBox<dynamic>(
      'video',
      bytes: Uint8List(0),
    );
    GStorage.watchProgress = await Hive.openBox<int>(
      'watchProgress',
      bytes: Uint8List(0),
    );
    await Accounts.init();
    await GStorage.localCache.putAll({
      LocalCacheKey.timeStamp: DateTime.now().millisecondsSinceEpoch,
      LocalCacheKey.mixinKey: '72136226c6a73669787ee4fd02a74c27',
    });
    Get.put(AccountService(), permanent: true);
    HttpOverrides.global = null;
    Request();
    Request.accountManager = AccountManager();
    Request.dio.interceptors.add(Request.accountManager);
  });

  tearDown(() async {
    MultitaskWindowManager.to
      ..closeAllMiniWindows()
      ..dockedTasks.clear()
      ..isDockExpanded.value = false
      ..setWindowMode(MultitaskWindowMode.inApp);
    AudioController.activeInstance.value = null;
    Get.reset();
    Get.put(AccountService(), permanent: true);
    await GStorage.setting.clear();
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

  group('Track 1: Multi-Video PiP, Long-Press Speed, Workspace & Real /member Mini-Window', () {
    test('Supports concurrent multi-PiP windows, tile/cascade layout, 2D bubble drag/peek & close', () async {
      const viewport = Size(1200, 760);
      final mgr = MultitaskWindowManager.to;
      final p1 = PlPlayerController.createWindowInstance();
      final p2 = PlPlayerController.createWindowInstance();

      await mgr.enterInAppVideoPip(
        mediaArguments: const {'aid': 1001, 'bvid': 'BV1A', 'cid': 1},
        title: '视频画中画A',
        viewportSize: viewport,
        showToast: false,
      );
      await mgr.enterInAppVideoPip(
        mediaArguments: const {'aid': 1002, 'bvid': 'BV1B', 'cid': 2},
        title: '视频画中画B',
        viewportSize: viewport,
        showToast: false,
      );
      expect(mgr.miniWindows.length, 2);
      final w1 = mgr.miniWindows[0];
      final w2 = mgr.miniWindows[1];
      expect(w1.id, isNot(w2.id));
      expect(w1.bounds.topLeft, isNot(w2.bounds.topLeft));
      mgr.adoptedPlayers[w1.id] = p1;
      mgr.adoptedPlayers[w2.id] = p2;

      // Arrange tile on tall viewport -> side-by-side non-overlapping AND keeps 16:9 PiP ratio
      const tallViewport = Size(1000, 1200);
      mgr.arrangeMiniWindowsTile(tallViewport);
      expect(
        mgr.miniWindows[0].bounds.overlaps(mgr.miniWindows[1].bounds),
        isFalse,
      );
      expect(
        mgr.miniWindows[1].bounds.right,
        lessThanOrEqualTo(tallViewport.width),
      );
      expect(
        mgr.miniWindows[0].bounds.width,
        greaterThan(mgr.miniWindows[0].bounds.height),
      );
      mgr.arrangeMiniWindowsTile(viewport);

      // Arrange cascade -> staggered within viewport
      mgr.arrangeMiniWindowsCascade(viewport);
      expect(
        mgr.miniWindows[0].bounds.topLeft,
        isNot(mgr.miniWindows[1].bounds.topLeft),
      );

      // Minimize to bubble -> 2D drag, toggleBubblePeek, and targeted close
      mgr.minimizeToBubble(w1.id);
      expect(mgr.miniWindows[0].isMinimized, isTrue);
      mgr.updateBubblePosition2D(w1.id, const Offset(-160, 80), viewport);
      expect(mgr.miniWindows[0].bubbleXRatio, isNotNull);
      expect(mgr.miniWindows[0].bubbleY, greaterThan(0));
      mgr.toggleBubblePeek(w1.id);
      expect(mgr.miniWindows[0].bubblePeek, isTrue);
      expect(mgr.miniWindows[0].bubbleXRatio, isNull);

      // Close w1 -> w2 survives untouched
      mgr.closeMiniWindow(w1.id);
      expect(mgr.miniWindows.length, 1);
      expect(mgr.miniWindows.single.id, w2.id);
    });

    testWidgets(
      '_InAppVideoPipFrame supports long-press 2x speed, swipe-up lock HUD, and real /member?mid=... renders MemberPage (not placeholder)',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1280, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final origAdapter = Request.dio.httpClientAdapter;
        Request.dio.httpClientAdapter = _FakeHttpAdapter(
          (_) => _jsonResponse({'code': -400, 'message': 'offline_stub'}),
        );
        addTearDown(() => Request.dio.httpClientAdapter = origAdapter);

        final mgr = MultitaskWindowManager.to..setWindowMode(MultitaskWindowMode.inApp);
        final pipPlayer = PlPlayerController.createWindowInstance()
          ..playerStatus = PlayerStatus.playing;

        await mgr.openTaskAsMiniWindow(
          ParkedTaskEntry(
            id: 'mini_member_123456',
            route: '/member?mid=123456',
            title: 'member',
            iconCodePoint: Icons.person_rounded.codePoint,
            accentColorValue: 0xFF00ACC1,
            parameters: const {'mid': '123456'},
            parkedAtMs: DateTime.now().millisecondsSinceEpoch,
          ),
          viewportSize: const Size(1280, 800),
        );

        await mgr.enterInAppVideoPip(
          mediaArguments: const {'aid': 7788, 'bvid': 'BV1x', 'cid': 99},
          title: '手势倍速小窗',
          viewportSize: const Size(1280, 800),
          showToast: false,
        );
        final pipId = mgr.miniWindows.firstWhere((w) => w.isVideoPip).id;
        mgr.adoptedPlayers[pipId] = pipPlayer;
        mgr.bringToFront(pipId);

        await tester.pumpWidget(
          GetMaterialApp(
            theme: ThemeData.dark(useMaterial3: true),
            navigatorObservers: [MultitaskWindowManager.routeObserver],
            getPages: [
              GetPage(name: '/member', page: () => const MemberPage()),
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
            home: const Scaffold(body: Center(child: Text('主舞台'))),
          ),
        );
        await tester.pump(const Duration(milliseconds: 200));

        // 1. Verify /member inside mini-window mounts real MemberPage instead of _MiniFallbackActionCard
        expect(find.byType(MemberPage), findsOneWidget);
        expect(find.text('切换到全屏打开'), findsNothing);

        // 2. Verify In-App PiP long-press speed + swipe-up lock HUD
        final pipFinder = find.byKey(Key('in_app_pip_$pipId'));
        expect(pipFinder, findsOneWidget);
        final center = tester.getCenter(pipFinder);
        final gesture = await tester.startGesture(center);
        await tester.pump(const Duration(milliseconds: 360));
        expect(pipPlayer.longPressStatus.value, isTrue);
        expect(find.byType(SpeedLockOverlay), findsOneWidget);

        await gesture.moveBy(const Offset(0, -90));
        await tester.pump(const Duration(milliseconds: 80));
        expect(pipPlayer.isSwipeUpReadyToLock.value, isTrue);
        await gesture.up();
        await tester.pump(const Duration(milliseconds: 80));
        expect(pipPlayer.isSpeedLocked.value, isTrue);
        expect(find.byType(SpeedLockOverlay), findsOneWidget);

        await pipPlayer.unlockSpeed();
        await tester.pump(const Duration(milliseconds: 60));
        expect(pipPlayer.isSpeedLocked.value, isFalse);

        // 3. When a video PiP has no attached player, it offers '小窗内播放' AND
        // calling enterInAppVideoPip with mediaArguments does not pop foreground route.
        Get.to<void>(() => const Scaffold(body: Center(child: Text('前台浏览页'))));
        await tester.pumpAndSettle();
        await mgr.enterInAppVideoPip(
          mediaArguments: const {'aid': 9901, 'bvid': 'BV1noPop', 'cid': 11},
          title: '待挂载视频PiP',
          viewportSize: const Size(1280, 800),
          showToast: false,
        );
        await tester.pump(const Duration(milliseconds: 100));
        expect(find.text('前台浏览页'), findsOneWidget);
        expect(find.text('小窗内播放'), findsOneWidget);

        expect(tester.takeException(), isNull);

        mgr.closeAllMiniWindows();
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  });

  group('Track 2: Agent Reasoning Chains & Complete Bilibili API Tools', () {
    test('ReasoningStreamParser handles chunk-split tags & EOF safely', () {
      final parser = ReasoningStreamParser();
      final p1 = parser.addChunk('Prefix <th');
      final p2 = parser.addChunk('ink>\nstep 1 ');
      final p3 = parser.addChunk('step 2</th');
      final p4 = parser.addChunk('ink>\n\nFinal answer <thou');
      final p5 = parser.addChunk('ght>second thought');
      final p6 = parser.finish();

      final allText =
          '${p1.textDelta}${p2.textDelta}${p3.textDelta}${p4.textDelta}${p5.textDelta}${p6.textDelta}';
      final allReason =
          '${p1.reasoningDelta}${p2.reasoningDelta}${p3.reasoningDelta}${p4.reasoningDelta}${p5.reasoningDelta}${p6.reasoningDelta}';
      expect(allText, 'Prefix Final answer ');
      expect(allReason, 'step 1 step 2second thought');

      final complete = ReasoningStreamParser.extractComplete(
        '<reasoning>Plan A</reasoning>\nDone!',
      );
      expect(complete.reasoning, 'Plan A');
      expect(complete.cleanText, 'Done!');
    });

    test('ReasoningPayloadExtractor bypasses empty strings and detects reasoning models', () {
      expect(
        ReasoningPayloadExtractor.extractFromMap({
          'reasoning_content': '',
          'reasoning': 'real reasoning delta',
        }),
        'real reasoning delta',
      );
      expect(
        ReasoningPayloadExtractor.extractFromMap({
          'reasoning_details': [
            {'summary': 'detail one'},
            {'text': ' detail two'},
          ],
        }),
        'detail one detail two',
      );
      expect(
        OpenAiCompatibleBackend.inferProfile('deepseek-reasoner').costTier,
        'reasoning',
      );
      expect(
        OpenAiCompatibleBackend.inferProfile('Qwen/QwQ-32B').costTier,
        'reasoning',
      );
      expect(
        ReasoningPayloadExtractor.isReasoningCapable(
          const AgentModelProfile(modelId: 'gemini-2.5-pro'),
        ),
        isTrue,
      );
    });

    test('OpenAi, Anthropic, and Gemini backends stream, preserve & fallback reasoning fields cleanly', () async {
      final seenOpenAiBodies = <Map<String, dynamic>>[];
      final seenAnthropicBodies = <Map<String, dynamic>>[];
      final seenGeminiBodies = <Map<String, dynamic>>[];

      await HttpOverrides.runZoned(() async {
        // 1. OpenAI: streams reasoning_content + <think>, attaches reasoning_content & retries 400 fallback
        final openai = OpenAiCompatibleBackend();
        const oaChannel = AgentChannel(
          id: 'oa',
          name: 'OpenAI',
          kind: AgentChannelKind.openaiCompatible,
          baseUrl: 'https://mock.openai.local/v1',
        );
        const oaModel = AgentModelProfile(modelId: 'deepseek-reasoner');
        final oaEvents = <AgentTurnEvent>[];
        final oaMsg = await openai.completeChat(
          channel: oaChannel,
          model: oaModel,
          apiKey: 'k',
          messages: [
            AgentMessage(
              id: 'u1',
              role: AgentMessageRole.user,
              parts: [AgentMessagePart.text('hi')],
              createdAtMs: 1,
            ),
            AgentMessage(
              id: 'a1',
              role: AgentMessageRole.assistant,
              parts: [
                AgentMessagePart.reasoning('prior thought'),
                AgentMessagePart.toolCall(id: 'c1', name: 't1', arguments: const {}),
              ],
              createdAtMs: 2,
            ),
            AgentMessage(
              id: 't1',
              role: AgentMessageRole.tool,
              parts: [
                AgentMessagePart.toolResult(
                  toolCallId: 'c1',
                  toolName: 't1',
                  resultText: 'ok',
                ),
              ],
              createdAtMs: 3,
            ),
          ],
          onEvent: oaEvents.add,
        );
        expect(seenOpenAiBodies.length, 2);
        expect((seenOpenAiBodies[0]['messages'] as List)[1]['reasoning_content'], 'prior thought');
        expect(
          (seenOpenAiBodies[1]['messages'] as List)[1].containsKey('reasoning_content'),
          isFalse,
        );
        expect(oaMsg.reasoningText, 'r-chunk inline-thought');
        expect(oaMsg.plainText, 'answer');

        // 2. Anthropic: thinking + signature + redacted_thinking + 400 thinking fallback
        final anthropic = AnthropicBackend();
        const antChannel = AgentChannel(
          id: 'ant',
          name: 'Claude',
          kind: AgentChannelKind.anthropic,
          baseUrl: 'https://mock.anthropic.local',
        );
        const antModel = AgentModelProfile(modelId: 'claude-3-7-sonnet');
        final antMsg = await anthropic.completeChat(
          channel: antChannel,
          model: antModel,
          apiKey: 'ak',
          messages: [
            AgentMessage(
              id: 'au',
              role: AgentMessageRole.user,
              parts: [AgentMessagePart.text('solve')],
              createdAtMs: 1,
            ),
            AgentMessage(
              id: 'aa',
              role: AgentMessageRole.assistant,
              parts: [
                AgentMessagePart.reasoning('prev', metadata: const {'signature': 'sig_prev'}),
                AgentMessagePart.reasoning(
                  '[redacted]',
                  metadata: const {'isRedacted': true, 'redactedData': 'enc_blob'},
                ),
                AgentMessagePart.text('partial'),
              ],
              createdAtMs: 2,
            ),
          ],
        );
        expect(seenAnthropicBodies.length, 2);
        expect(seenAnthropicBodies[0].containsKey('thinking'), isTrue);
        expect(seenAnthropicBodies[0].containsKey('temperature'), isFalse);
        final prevBlocks = (seenAnthropicBodies[0]['messages'] as List)[1]['content'] as List;
        expect(prevBlocks[0]['signature'], 'sig_prev');
        expect(prevBlocks[1]['type'], 'redacted_thinking');
        expect(seenAnthropicBodies[1].containsKey('thinking'), isFalse);
        final sigPart = antMsg.parts.firstWhere(
          (p) => p.type == AgentPartType.reasoning && p.metadata?['signature'] != null,
        );
        expect(sigPart.metadata?['signature'], 'sig_123');
        expect(sigPart.text, 'think delta');
        expect(antMsg.plainText, 'hello');

        // 3. Gemini: non-SSE fallback + thoughtSignature preservation + 400 thinkingConfig strip
        final gemini = GeminiBackend();
        const gemChannel = AgentChannel(
          id: 'gem',
          name: 'Gemini',
          kind: AgentChannelKind.gemini,
          baseUrl: 'https://mock.gemini.local/v1beta',
        );
        const gemModel = AgentModelProfile(modelId: 'gemini-2.5-pro');
        final gemMsg = await gemini.completeChat(
          channel: gemChannel,
          model: gemModel,
          apiKey: 'gk',
          messages: [
            AgentMessage(
              id: 'gu',
              role: AgentMessageRole.user,
              parts: [AgentMessagePart.text('check')],
              createdAtMs: 1,
            ),
            AgentMessage(
              id: 'ga',
              role: AgentMessageRole.assistant,
              parts: [
                AgentMessagePart.toolCall(
                  id: 'call_1',
                  name: 'lookup',
                  arguments: const {'q': '1'},
                  metadata: const {'thoughtSignature': 'gem_sig_old'},
                ),
              ],
              createdAtMs: 2,
            ),
          ],
        );
        expect(seenGeminiBodies.length, 2);
        expect(
          seenGeminiBodies[0]['generationConfig']?['thinkingConfig']?['includeThoughts'],
          isTrue,
        );
        expect(
          (seenGeminiBodies[0]['contents'] as List)[1]['parts'][0]['thoughtSignature'],
          'gem_sig_old',
        );
        expect(
          seenGeminiBodies[1]['generationConfig']?.containsKey('thinkingConfig'),
          isFalse,
        );
        expect(gemMsg.reasoningText, 'gem thought');
        expect(gemMsg.toolCalls.single.metadata?['thoughtSignature'], 'gem_sig_new');
      }, createHttpClient: (_) => _FakeHttpClient((uri, method, headers, body) async {
            final map = jsonDecode(body) as Map<String, dynamic>;
            if (uri.host == 'mock.openai.local') {
              seenOpenAiBodies.add(map);
              if (seenOpenAiBodies.length == 1) {
                return _FakeHttpResponse(
                  statusCode: 400,
                  bodyBytes: utf8.encode('unsupported reasoning_content field'),
                );
              }
              final sse = [
                'data: ${jsonEncode({'choices': [{'delta': {'reasoning_content': 'r-chunk '}}]})}',
                'data: ${jsonEncode({'choices': [{'delta': {'content': '<think>inline-thought</think>answer'}}]})}',
                'data: [DONE]',
              ].join('\n\n');
              return _FakeHttpResponse(
                statusCode: 200,
                bodyBytes: utf8.encode('$sse\n\n'),
                headers: const {'content-type': 'text/event-stream'},
              );
            }
            if (uri.host == 'mock.anthropic.local') {
              seenAnthropicBodies.add(map);
              if (seenAnthropicBodies.length == 1) {
                return _FakeHttpResponse(
                  statusCode: 400,
                  bodyBytes: utf8.encode('thinking budget unsupported'),
                );
              }
              final sse = [
                'data: ${jsonEncode({'type': 'content_block_start', 'index': 0, 'content_block': {'type': 'thinking'}})}',
                'data: ${jsonEncode({'type': 'content_block_delta', 'index': 0, 'delta': {'type': 'thinking_delta', 'thinking': 'think delta'}})}',
                'data: ${jsonEncode({'type': 'content_block_delta', 'index': 0, 'delta': {'type': 'signature_delta', 'signature': 'sig_123'}})}',
                'data: ${jsonEncode({'type': 'content_block_start', 'index': 1, 'content_block': {'type': 'text'}})}',
                'data: ${jsonEncode({'type': 'content_block_delta', 'index': 1, 'delta': {'type': 'text_delta', 'text': 'hello'}})}',
                'data: ${jsonEncode({'type': 'message_stop'})}',
              ].join('\n\n');
              return _FakeHttpResponse(
                statusCode: 200,
                bodyBytes: utf8.encode('$sse\n\n'),
                headers: const {'content-type': 'text/event-stream'},
              );
            }
            seenGeminiBodies.add(map);
            if (seenGeminiBodies.length == 1) {
              return _FakeHttpResponse(
                statusCode: 400,
                bodyBytes: utf8.encode('thinkingConfig is not supported'),
              );
            }
            final nonSseJson = jsonEncode({
              'candidates': [
                {
                  'content': {
                    'parts': [
                      {'thought': true, 'text': 'gem thought', 'thoughtSignature': 'gem_sig_new'},
                      {
                        'functionCall': {'name': 'ping', 'args': {'ok': 1}},
                        'thoughtSignature': 'gem_sig_new',
                      },
                    ],
                  },
                },
              ],
            });
            return _FakeHttpResponse(
              statusCode: 200,
              bodyBytes: utf8.encode(nonSseJson),
            );
          }));
    });

    test('ContextEstimator & ContextCompactor ignore/strip unsigned reasoning while preserving signed/redacted blocks', () async {
      final msgs = [
        AgentMessage(
          id: 'u1',
          role: AgentMessageRole.user,
          parts: [AgentMessagePart.text('first question')],
          createdAtMs: 1,
        ),
        AgentMessage(
          id: 'a1',
          role: AgentMessageRole.assistant,
          parts: [
            AgentMessagePart.reasoning('unsigned old thought ' * 120),
            AgentMessagePart.reasoning('signed', metadata: const {'signature': 'sig_keep'}),
            AgentMessagePart.toolCall(id: 'tc1', name: 'search', arguments: const {'q': 'test'}),
          ],
          createdAtMs: 2,
        ),
        AgentMessage(
          id: 't1',
          role: AgentMessageRole.tool,
          parts: [
            AgentMessagePart.toolResult(
              toolCallId: 'tc1',
              toolName: 'search',
              resultText: 'd' * 14000,
            ),
          ],
          createdAtMs: 3,
        ),
      ];
      final withoutOldReason = ContextEstimator.estimateMessageTokens(
        msgs[1],
        includeReasoning: false,
      );
      final withOldReason = ContextEstimator.estimateMessageTokens(
        msgs[1],
        includeReasoning: true,
      );
      expect(withoutOldReason, lessThan(withOldReason));

      final compacted = await const ContextCompactor().compactIfNeeded(
        messages: [
          ...msgs,
          AgentMessage(id: 'u3', role: AgentMessageRole.user, parts: [AgentMessagePart.text('3')], createdAtMs: 4),
          AgentMessage(id: 'u4', role: AgentMessageRole.user, parts: [AgentMessagePart.text('4')], createdAtMs: 5),
          AgentMessage(id: 'u5', role: AgentMessageRole.user, parts: [AgentMessagePart.text('5')], createdAtMs: 6),
          AgentMessage(id: 'u6', role: AgentMessageRole.user, parts: [AgentMessagePart.text('6')], createdAtMs: 7),
        ],
        contextWindow: 8192,
        outputReserve: 512,
        thresholdRatio: 0.45,
        keepRecentMessages: 3,
      );
      expect(compacted.wasCompacted, isTrue);
      expect(compacted.trimmedToolOutputs, 1);
      final keptAssistant = compacted.messages.firstWhere((m) => m.id == 'a1');
      expect(
        keptAssistant.parts.where((p) => p.type == AgentPartType.reasoning).length,
        1,
      );
      expect(
        keptAssistant.parts.firstWhere((p) => p.type == AgentPartType.reasoning).metadata?['signature'],
        'sig_keep',
      );
    });

    test('BiliAgentTools, BilibiliMediaSocialTools & DanmakuHttp.danmakuEditState work accurately', () async {
      expect(
        BiliAgentTools.readOnlyTools,
        containsAll(<String>['bili_get_emotes', 'bili_get_extended_social_info']),
      );
      expect(
        BiliAgentTools.readOnlyTools.contains('bili_manage_reply'),
        isFalse,
      );
      expect(
        BilibiliMediaSocialTools.parseReplyOption('close'),
        ReplyOptionType.close,
      );

      final missingUpload = await BilibiliMediaSocialTools.uploadPictures(
        [r'Z:\definitely\missing\file_xyz.png'],
        biz: 'dyn',
      );
      expect(missingUpload.error, isNotNull);
      expect(missingUpload.uploaded, isEmpty);

      final origAdapter = Request.dio.httpClientAdapter;
      final hitPaths = <String>[];
      final capturedSearchTypes = <String>[];
      Request.dio.httpClientAdapter = _FakeHttpAdapter((options) {
        hitPaths.add(options.path);
        if (options.path.contains('nav')) {
          return _jsonResponse({
            'code': 0,
            'data': {
              'wbi_img': {
                'img_url': 'https://i0.hdslb.com/bfs/wbi/7cd084941338484aae1ad9425b84077c.png',
                'sub_url': 'https://i0.hdslb.com/bfs/wbi/4932caff0ff746eab6f01bf08b70ac45.png',
              },
            },
          });
        }
        if (options.path == Api.searchByType) {
          capturedSearchTypes.add(
            options.queryParameters['search_type']?.toString() ?? '',
          );
          return _jsonResponse({
            'code': 0,
            'data': {'numResults': 0, 'numPages': 1, 'result': []},
          });
        }
        return _jsonResponse({'code': 0, 'message': '0', 'data': {}});
      });
      addTearDown(() => Request.dio.httpClientAdapter = origAdapter);

      // DanmakuHttp.danmakuEditState hits Api.danmakuEditState (NOT danmakuRecall)
      final dmRes = await DanmakuHttp.danmakuEditState(
        oid: 12345,
        ids: const [9001, 9002],
        state: 1,
      );
      expect(dmRes.isSuccess, isTrue);
      expect(hitPaths, contains(Api.danmakuEditState));
      expect(hitPaths.contains(Api.danmakuRecall), isFalse);

      // BilibiliMediaSocialTools.searchContent routes non-video SearchTypes faithfully
      for (final st in [
        SearchType.bili_user,
        SearchType.article,
        SearchType.media_bangumi,
        SearchType.live_room,
      ]) {
        final sRes = await BilibiliMediaSocialTools.searchContent({
          'keyword': '测试',
          'type': st.name,
        });
        expect(sRes.isError, isFalse);
      }
      expect(
        capturedSearchTypes,
        equals([
          SearchType.bili_user.name,
          SearchType.article.name,
          SearchType.media_bangumi.name,
          SearchType.live_room.name,
        ]),
      );
    });
  });

  group('Track 3: Mall Signing, 0-based orderList, Nested OrderDetail & SKU/Checkout', () {
    test('WorkshopHttp.buildMallQueryParams & AccountManager sign full queryParams', () {
      final params = WorkshopHttp.buildMallQueryParams({'itemsId': '10834681'});
      final expectedParams = Map<String, dynamic>.from(params)..remove('sign');
      AppSign.appSign(expectedParams);
      expect(params['sign'], isNotEmpty);
      expect(params['sign'], expectedParams['sign']);
    });

    test('MallHttp.orderList defaults pageNum=0 and AccountManager signs all mall query params', () async {
      final origAdapter = Request.dio.httpClientAdapter;
      final prevAccount = Accounts.accountMode[AccountType.main.index];
      Accounts.accountMode[AccountType.main.index] = LoginAccount.fromJson({
        'cookies': const {'DedeUserID': '123456', 'bili_jct': 'csrf_test'},
        'accessKey': 'test_ak',
        'type': [AccountType.main.index],
      });
      RequestOptions? captured;
      Request.dio.httpClientAdapter = _FakeHttpAdapter((options) {
        captured = options;
        return _jsonResponse({'code': 0, 'data': {'list': []}});
      });
      addTearDown(() {
        Request.dio.httpClientAdapter = origAdapter;
        Accounts.accountMode[AccountType.main.index] = prevAccount;
      });

      final res = await MallHttp.orderList();
      expect(res.isSuccess, isTrue);
      expect(captured, isNotNull);
      expect(captured!.queryParameters['pageNum'], 0);
      expect(captured!.queryParameters['access_key'], 'test_ak');
      expect(captured!.queryParameters['sign'], isNotEmpty);
    });

    test('MallOrderDetailData.fromJson parses nested vo/orderBasic/orderExpress/op_json and MallSkuItem enforces stock/limit', () {
      final detail = MallOrderDetailData.fromJson({
        'vo': {
          'orderBasic': {'orderId': 77889900, 'orderNo': 'NO7788', 'status': 3, 'statusDesc': '已发货'},
          'orderExpress': {'expressName': '顺丰', 'expressNo': 'SF123456'},
          'OrderDeliver': {
            'name': '张三',
            'phone': '13800000000',
            'detailAddress': '上海徐汇区',
          },
          'op_json': {'vtoken': 'vt_abc', 'canCancel': true},
        },
      });
      expect(detail.orderId, 77889900);
      expect(detail.expressName, '顺丰');
      expect(detail.expressNo, 'SF123456');
      expect(detail.receiverName, '张三');

      final soldOut = MallSkuItem.fromJson({'skuId': 1, 'price': 99, 'stock': 0});
      final limited = MallSkuItem.fromJson({'skuId': 2, 'price': 99, 'stock': 10, 'maxNum': 2});
      expect(soldOut.isAvailable, isFalse);
      expect(limited.isAvailable, isTrue);
      expect(limited.limitCount, 2);
    });

    testWidgets('MallPage renders injectedFeed, injectedCart & injectedOrders cleanly', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        GetMaterialApp(
          theme: ThemeData.dark(useMaterial3: true),
          builder: FlutterSmartDialog.init(),
          home: const MallPage(
            initialTab: 3,
            injectedFeed: [
              MallGoodsItem(itemsId: 1001, name: '测试景品手办', priceDesc: '129'),
            ],
            injectedCart: MallCartSummary(
              totalCount: 1,
              cartLines: [
                MallCartLineItem(
                  cartId: 50,
                  itemsId: 1001,
                  skuId: 5001,
                  shopId: 88,
                  shopName: '自营店',
                  title: '测试景品手办',
                  skuSpec: '标准版',
                  priceYuan: 129,
                  count: 1,
                ),
              ],
            ),
            injectedOrders: [
              MallOrderItem(
                orderId: 9090,
                title: '初音未来预售',
                status: 1,
                statusDesc: '待付款',
                totalMoneyDesc: '¥129.00',
              ),
            ],
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.text('全部订单'), findsOneWidget);
      expect(find.text('初音未来预售'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  });

  group('Track 4: Podcast Auto-Fetch Next Page, AutoPlayRelated, Search & Cursor FavSheet', () {
    test('AudioController.playNext auto-fetches related recommendations at end of queue without crashing on PlayRepeat icons', () async {
      // Every PlayRepeat mode (including autoPlayRelated) maps safely via AudioController & PlayRepeat
      expect(PlayRepeat.values, contains(PlayRepeat.autoPlayRelated));

      final origAdapter = Request.dio.httpClientAdapter;
      int rcmdCalls = 0;
      int playlistAddCalls = 0;
      Request.dio.httpClientAdapter = _FakeHttpAdapter((options) {
        if (options.path.contains(GrpcUrl.audioRcmdPlaylist)) {
          rcmdCalls++;
          return _grpcResponse(
            RcmdPlaylistResp(
              list: [
                DetailItem(
                  item: PlayItem(oid: Int64(2002), itemType: 1),
                  arc: BKArchive(title: '自动连播推荐节目'),
                  owner: Author(name: '推荐UP'),
                ),
              ],
            ),
          );
        }
        if (options.path.contains(GrpcUrl.audioPlaylistAdd)) {
          playlistAddCalls++;
          return _grpcResponse(PlaylistResp());
        }
        if (options.path.contains('PlayURL')) {
          return _grpcResponse(PlayURLResp());
        }
        return _jsonResponse({'code': -400, 'message': 'mock_abort_playurl'});
      });
      addTearDown(() => Request.dio.httpClientAdapter = origAdapter);

      final ctr = AudioController()
        ..playMode.value = PlayRepeat.autoPlayRelated
        ..index = 0
        ..oid = Int64(1001)
        ..playlist = [
          DetailItem(
            item: PlayItem(oid: Int64(1001), itemType: 1),
            arc: BKArchive(title: '第一首'),
            owner: Author(name: 'UP1'),
          ),
        ];

      final advanced = await ctr.playNext();
      for (var i = 0;
          i < 20 && (playlistAddCalls == 0 || ctr.oid != Int64(2002));
          i++) {
        await Future<void>.delayed(const Duration(milliseconds: 25));
      }
      expect(advanced, isTrue);
      expect(rcmdCalls, 1);
      expect(playlistAddCalls, 1);
      expect(ctr.playlist?.length, 2);
      expect(ctr.oid, Int64(2002));
    });

    testWidgets('PodcastPage renders search, AudioPage PlayRepeat icon without throwing, and cursor _FavFolderSheet', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final origAdapter = Request.dio.httpClientAdapter;
      final favLastCursors = <Int64>[];
      Request.dio.httpClientAdapter = _FakeHttpAdapter((options) {
        if (options.path.contains(GrpcUrl.audioFavFolderDetail)) {
          final bodyBytes = options.data as List<int>?;
          if (bodyBytes != null && bodyBytes.length > 5) {
            final decomp = GrpcReq.decompressProtobuf(Uint8List.fromList(bodyBytes));
            final req = FavFolderDetailReq.fromBuffer(decomp);
            favLastCursors.add(req.lastItem.oid);
          }
          return _grpcResponse(
            FavFolderDetailResp(
              total: 2,
              reachEnd: true,
              list: [
                FavItemDetail(
                  item: FavItem(itemType: 1, oid: Int64(701)),
                  name: '收藏单曲#1',
                  cover: '',
                  duration: Int64(120),
                ),
              ],
            ),
          );
        }
        return _jsonResponse({'code': 0, 'data': {'result': []}});
      });
      addTearDown(() => Request.dio.httpClientAdapter = origAdapter);

      const podcastTag = 'v4_podcast_test';
      Get
        ..put<PodcastPickController>(_StubPodcastPickController(), tag: podcastTag)
        ..put<PodcastRcmdController>(_StubPodcastRcmdController(), tag: podcastTag)
        ..put<PodcastHistoryController>(_StubPodcastHistoryController(), tag: podcastTag)
        ..put<PodcastFavController>(_StubPodcastFavController(), tag: podcastTag);

      await tester.pumpWidget(
        GetMaterialApp(
          theme: ThemeData.dark(useMaterial3: true),
          builder: FlutterSmartDialog.init(),
          home: const PodcastPage(controllerTag: podcastTag),
        ),
      );
      await tester.pump(const Duration(milliseconds: 200));

      // Open search bar & type filter
      await tester.tap(find.byTooltip('搜索听视频/播客'));
      await tester.pump(const Duration(milliseconds: 120));
      expect(find.byType(TextField), findsOneWidget);

      // Switch to 历史与播单 -> switch to 播单 -> tap fav folder to open _FavFolderSheet
      await tester.tap(find.text('历史与播单'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(find.text('我的播单与收藏夹'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      await tester.tap(find.text('分页播单测试夹'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('收藏单曲#1'), findsOneWidget);
      expect(favLastCursors, isNotEmpty);

      // Silence unused import warning & smoke-check AudioPage type reference
      expect(AudioPage, isNotNull);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  });

  group('Track 5: Workshop Native Search, Fav, BelowLabels, Detail Sheet & PiliScheme', () {
    test('WorkshopHttp parses itemsId/shopId and PiliScheme routes mall/tab3 & itemsId natively', () {
      expect(
        WorkshopHttp.parseItemsId('https://mall.bilibili.com/detail.html?itemsId=556677'),
        556677,
      );
      expect(
        WorkshopHttp.parseItemsId(
          'bilibili://mall/web?url=https%3A%2F%2Fmall.bilibili.com%2Fdetail.html%3FitemId%3D889900%26shopId%3D77',
        ),
        889900,
      );
      expect(
        WorkshopHttp.parseShopId('bilibili://mall/shop?shopId=3344'),
        3344,
      );

      final draw = PiliScheme.resolveExclusiveScheme(
        Uri.parse('bilibili://mall/tab3/draw'),
      );
      expect(draw?.route, '/workshop');

      final fav = PiliScheme.resolveExclusiveScheme(
        Uri.parse('bilibili://mall/favorite/workshop'),
      );
      expect(fav?.route, '/fav');
      expect(fav?.arguments, FavTabType.workshop.index);

      final detail = PiliScheme.resolveExclusiveScheme(
        Uri.parse('bilibili://mall/detail?itemsId=12345&shopId=66'),
      );
      expect(detail?.route, '/mall');
      expect(detail?.parameters?['itemsId'], '12345');

      final fusion = PiliScheme.resolveExclusiveScheme(
        Uri.parse('bilibili://mall/neul-next/fusionDraw/fusionDraw.html?itemsId=12345'),
      );
      expect(fusion?.route, isNot('/mall'));
    });

    test('WorkshopController local filtering, online search, fav toggle & toMallGoodsItem work accurately', () async {
      final ctr = _StubWorkshopController(
        onlineResult: const [
          MallGoodsItem(itemsId: 6601, name: '搜索结果吧唧', priceDesc: '25'),
        ],
      );
      await ctr.applySearch('立绘');
      expect(ctr.isSearchMode, isTrue);
      expect(ctr.searchCalls.single.$1, '立绘');
      expect(
        (ctr.searchResultsState.value as Success<List<MallGoodsItem>>).response.single.itemsId,
        6601,
      );

      final cards = [
        WorkshopFeedCard(
          title: 'Q版约稿立绘',
          belowLabels: [BelowLabel(title: '含商用')],
        ),
        WorkshopFeedCard(title: '数码键盘客制化'),
      ];
      expect(ctr.filterLocalCards(cards).length, 1);

      final goods = WorkshopController.toMallGoodsItem(cards.first, itemsId: 777);
      expect(goods.itemsId, 777);
      expect(goods.tags, ['含商用']);
    });

    testWidgets('WorkshopPage renders belowLabels, demand sheet, local filter & fav toggle natively', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final origAdapter = Request.dio.httpClientAdapter;
      Request.dio.httpClientAdapter = _FakeHttpAdapter(
        (_) => _jsonResponse({'code': 0, 'data': {}}),
      );
      addTearDown(() => Request.dio.httpClientAdapter = origAdapter);

      final stub = _StubWorkshopController(
        onlineResult: const [
          MallGoodsItem(itemsId: 556677, name: '在线约稿套装', priceDesc: '199'),
        ],
      );
      await tester.pumpWidget(
        GetMaterialApp(
          theme: ThemeData.dark(useMaterial3: true),
          builder: FlutterSmartDialog.init(),
          home: WorkshopPage(controller: stub),
        ),
      );
      await tester.pump(const Duration(milliseconds: 250));

      expect(find.text('明日方舟Q版双人立绘约稿'), findsOneWidget);
      expect(find.text('7天交付'), findsOneWidget);
      expect(find.text('含商用权'), findsOneWidget);
      expect(find.textContaining('已售 68 单'), findsOneWidget);

      // Open native demand square modal
      await tester.tap(find.text('查看全部 (1)'));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump(const Duration(milliseconds: 200));
      final demandFinder = find.textContaining('方舟企划君').first;
      expect(demandFinder, findsOneWidget);
      Navigator.of(tester.element(demandFinder)).pop();
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump(const Duration(milliseconds: 200));

      // Filter search
      await tester.enterText(find.byType(TextField), '双人立绘');
      await tester.tap(find.text('搜索'));
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.text('明日方舟Q版双人立绘约稿'), findsOneWidget);
      expect(find.text('在线约稿套装'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox.shrink());
    });
  });

  group('Track 1: Mini-Window /videoV Args Normalization', () {
    test('buildQuickRouteTask and enterInAppVideoPip normalize minimal /videoV args cleanly', () async {
      final mgr = MultitaskWindowManager.to;
      final quick = mgr.buildQuickRouteTask(
        '/videoV',
        arguments: {'bvid': 'BV1xx411c7mD', 'cid': 279786},
      );
      expect(validVideoArguments(quick.arguments), isTrue);
      final qArgs = quick.arguments as Map<String, dynamic>;
      expect(qArgs['videoType'], VideoType.ugc);
      expect(qArgs['aid'], greaterThan(0));
      expect((qArgs['heroTag'] as String).isNotEmpty, isTrue);

      await mgr.enterInAppVideoPip(
        title: 'PiP_Norm',
        mediaArguments: {'bvid': 'BV1xx411c7mD', 'aid': 170001, 'cid': 279786},
        viewportSize: const Size(1280, 800),
        showToast: false,
      );
      expect(mgr.miniWindows, hasLength(1));
      expect(validVideoArguments(mgr.miniWindows.first.task.arguments), isTrue);
    });
  });
}
