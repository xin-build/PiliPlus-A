import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:PiliPlus/common/widgets/multitask/mini_window_route_scope.dart';
import 'package:PiliPlus/common/widgets/progress_bar/segment_progress_bar.dart';
import 'package:PiliPlus/grpc/bilibili/app/listener/v1.pb.dart';
import 'package:PiliPlus/grpc/url.dart';
import 'package:PiliPlus/http/api.dart';
import 'package:PiliPlus/http/init.dart';
import 'package:PiliPlus/models/user/info.dart';
import 'package:PiliPlus/models_new/mall/mall_models.dart';
import 'package:PiliPlus/pages/ai_agent/widgets/markdown_message_view.dart';
import 'package:PiliPlus/pages/audio/controller.dart';
import 'package:PiliPlus/pages/creator/creator_center_page.dart';
import 'package:PiliPlus/pages/history/base_controller.dart';
import 'package:PiliPlus/pages/history/controller.dart';
import 'package:PiliPlus/pages/podcast/controller.dart';
import 'package:PiliPlus/pages/podcast/view.dart';
import 'package:PiliPlus/pages/video/controller.dart';
import 'package:PiliPlus/plugin/pl_player/models/play_status.dart';
import 'package:PiliPlus/plugin/pl_player/view/view.dart' show buildDmChart;
import 'package:PiliPlus/services/account_service.dart';
import 'package:PiliPlus/services/audio_handler.dart';
import 'package:PiliPlus/services/background_task_service.dart';
import 'package:PiliPlus/services/download/download_service.dart';
import 'package:PiliPlus/services/file_manager/file_manager_service.dart';
import 'package:PiliPlus/services/service_locator.dart';
import 'package:PiliPlus/services/upload/upos_upload_service.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/accounts/account_manager/account_mgr.dart';
import 'package:PiliPlus/utils/extension/num_ext.dart';
import 'package:PiliPlus/utils/path_utils.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:dio/dio.dart';
import 'package:fixnum/fixnum.dart' show Int64;
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hive_ce/hive.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:protobuf/protobuf.dart' show GeneratedMessage;

class _FakeHttpAdapter implements HttpClientAdapter {
  _FakeHttpAdapter(this._handler);

  final FutureOr<ResponseBody> Function(RequestOptions options) _handler;

  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    return _handler(options);
  }
}

ResponseBody _jsonResponse(
  Object body, {
  int statusCode = 200,
}) {
  return ResponseBody.fromString(
    jsonEncode(body),
    statusCode,
    headers: const {
      Headers.contentTypeHeader: ['application/json; charset=utf-8'],
    },
  );
}

ResponseBody _grpcResponse(GeneratedMessage msg) {
  final payload = msg.writeToBuffer();
  final len = payload.length;
  final framed = Uint8List(5 + len)
    ..[0] = 0
    ..[1] = (len >> 24) & 0xff
    ..[2] = (len >> 16) & 0xff
    ..[3] = (len >> 8) & 0xff
    ..[4] = len & 0xff
    ..setRange(5, 5 + len, payload);
  return ResponseBody.fromBytes(
    framed,
    200,
    headers: const {
      Headers.contentTypeHeader: ['application/grpc'],
      'grpc-status': ['0'],
    },
  );
}

class _FakeUposUploadService extends UposUploadService {
  _FakeUposUploadService(this._completer);

  final Completer<UposUploadResult> _completer;

  @override
  Future<UposUploadResult> uploadVideoFile(
    File file, {
    String profile = 'ugcupos/bup',
    CancelToken? cancelToken,
    void Function(UposUploadProgress progress)? onProgress,
  }) {
    onProgress?.call(
      const UposUploadProgress(
        phase: UposUploadPhase.uploadingChunks,
        uploadedBytes: 50,
        totalBytes: 100,
        currentChunk: 1,
        totalChunks: 2,
        speedBytesPerSec: 1024,
      ),
    );
    return _completer.future;
  }
}

class _RecordingAudioHandler extends VideoPlayerServiceHandler {
  int detailChangeCount = 0;

  @override
  void onVideoDetailChange(
    dynamic data,
    int cid,
    String herotag, {
    String? artist,
    String? cover,
  }) {
    detailChangeCount++;
  }

  @override
  void onUpdateState(
    PlayerStatus status,
    bool isBuffering,
    bool isLive, {
    required Duration position,
    required double speed,
    String? debugLabel,
  }) {}
}

class _StubVideoDetailController extends GetxController
    implements VideoDetailController {
  @override
  final viewPointList = <ViewPointSegment>[].obs;

  @override
  final showVP = false.obs;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

List<TapGestureRecognizer> _collectRecognizers(InlineSpan span) {
  final list = <TapGestureRecognizer>[];
  span.visitChildren((child) {
    if (child is TextSpan) {
      final rec = child.recognizer;
      if (rec is TapGestureRecognizer) {
        list.add(rec);
      }
      final nested = child.children;
      if (nested != null) {
        for (final c in nested) {
          list.addAll(_collectRecognizers(c));
        }
      }
    }
    return true;
  });
  return list;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tempDir;

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('piliplus-v5-suite-');
    appSupportDirPath = p.join(tempDir.path, 'support');
    tmpDirPath = p.join(tempDir.path, 'tmp');
    downloadPath = p.join(tempDir.path, 'download');
    Directory(appSupportDirPath).createSync(recursive: true);
    Directory(tmpDirPath).createSync(recursive: true);
    Directory(downloadPath).createSync(recursive: true);

    Hive.init(tempDir.path);
    GStorage.regAdapter();
    GStorage.userInfo = await Hive.openBox<UserInfoData>(
      'userInfo_v5',
      bytes: Uint8List(0),
    );
    GStorage.setting = await Hive.openBox('setting_v5', bytes: Uint8List(0));
    GStorage.localCache = await Hive.openBox(
      'localCache_v5',
      bytes: Uint8List(0),
    );
    GStorage.video = await Hive.openBox('video_v5', bytes: Uint8List(0));
    GStorage.historyWord = await Hive.openBox(
      'history_v5',
      bytes: Uint8List(0),
    );
    GStorage.watchProgress = await Hive.openBox<int>(
      'watch_v5',
      bytes: Uint8List(0),
    );
    await Accounts.init();
    Get.put(AccountService(), permanent: true);
    HttpOverrides.global = null;
    Request();
    Request.accountManager = AccountManager();
    Request.dio.interceptors.add(Request.accountManager);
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

  group('Track 6 & 5: AgentMarkdownView Memoization & ImageExtension.cacheSize', () {
    testWidgets(
      'AgentMarkdownView preserves memoized TapGestureRecognizers on identical rebuilds and refreshes on data change',
      (tester) async {
        final counter = ValueNotifier<int>(0);
        final data = ValueNotifier<String>(
          '看看这个 BV1xx411c7mD 和 [官网](https://example.com)',
        );
        addTearDown(() {
          counter.dispose();
          data.dispose();
        });

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: ValueListenableBuilder<int>(
                valueListenable: counter,
                builder: (_, tick, _) => ValueListenableBuilder<String>(
                  valueListenable: data,
                  builder: (_, text, _) => Column(
                    children: [
                      Text('tick:$tick'),
                      AgentMarkdownView(data: text),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump();

        List<TapGestureRecognizer> currentRecognizers() {
          final all = <TapGestureRecognizer>[];
          for (final w in tester.widgetList<SelectableText>(
            find.byType(SelectableText),
          )) {
            final span = w.textSpan;
            if (span != null) {
              all.addAll(_collectRecognizers(span));
            }
          }
          return all;
        }

        final first = currentRecognizers();
        expect(first.length, 2);

        // Rebuild parent with identical data -> should reuse exact cached recognizers.
        counter.value = 1;
        await tester.pump();
        final second = currentRecognizers();
        expect(second.length, 2);
        expect(identical(first[0], second[0]), isTrue);
        expect(identical(first[1], second[1]), isTrue);

        // Change markdown data -> should rebuild and replace recognizers cleanly.
        data.value = '新视频 BV1ab411c7xy';
        await tester.pump();
        final third = currentRecognizers();
        expect(third.length, 1);
        expect(identical(first[0], third[0]), isFalse);

        await tester.pumpWidget(const SizedBox.shrink());
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'ImageExtension.cacheSize safely rejects non-positive, infinite, NaN values and invalid DPR',
      (tester) async {
        late BuildContext validCtx;
        late BuildContext zeroDprCtx;

        await tester.pumpWidget(
          MediaQuery(
            data: const MediaQueryData(devicePixelRatio: 2.0),
            child: Builder(
              builder: (c1) {
                validCtx = c1;
                return MediaQuery(
                  data: const MediaQueryData(devicePixelRatio: 0.0),
                  child: Builder(
                    builder: (c2) {
                      zeroDprCtx = c2;
                      return const SizedBox.shrink();
                    },
                  ),
                );
              },
            ),
          ),
        );

        expect(0.cacheSize(validCtx), isNull);
        expect((-12.5).cacheSize(validCtx), isNull);
        expect(double.infinity.cacheSize(validCtx), isNull);
        expect(double.negativeInfinity.cacheSize(validCtx), isNull);
        expect(double.nan.cacheSize(validCtx), isNull);
        expect(120.cacheSize(validCtx), 240);
        expect(120.cacheSize(zeroDprCtx), isNull);
      },
    );
  });

  group('Track 4: BackgroundTaskService Suspend, Cancel & Aggregate Progress', () {
    test(
      'Get.lazyPut(DownloadService.new) + Get.put(BackgroundTaskService) does not recurse and binds cleanly in both orders',
      () async {
        Get
          ..delete<BackgroundTaskService>(force: true)
          ..delete<DownloadService>(force: true);
        addTearDown(() {
          Get
            ..delete<BackgroundTaskService>(force: true)
            ..delete<DownloadService>(force: true);
        });

        // Mirrors main.dart startup registration order: lazyPut DownloadService before put BackgroundTaskService.
        Get.lazyPut(DownloadService.new);
        final bg = Get.put(BackgroundTaskService(), permanent: true);
        expect(BackgroundTaskService.maybeInstance, same(bg));
        expect(DownloadService.maybeInstance, isNull);

        // Resolving DownloadService later binds cleanly without stack overflow.
        final dl = Get.find<DownloadService>();
        expect(DownloadService.maybeInstance, same(dl));
        await dl.waitForInitialization;

        // Reverse order: DownloadService initialized before BackgroundTaskService.
        Get
          ..delete<BackgroundTaskService>(force: true)
          ..delete<DownloadService>(force: true);
        final dlFirst = Get.put(DownloadService());
        final bgSecond = Get.put(BackgroundTaskService(), permanent: true);
        expect(DownloadService.maybeInstance, same(dlFirst));
        expect(BackgroundTaskService.maybeInstance, same(bgSecond));
        await dlFirst.waitForInitialization;
      },
    );

    test('startTrackedTask & startVideoUploadTask track activeCount, aggregateProgress, suspend, and cancel', () async {
      Get.delete<BackgroundTaskService>(force: true);
      final svc = Get.put(BackgroundTaskService());
      addTearDown(() => Get.delete<BackgroundTaskService>(force: true));

      final taskCompleter = Completer<String>();
      final handle = svc.startTrackedTask<String>(
        title: '缓存离线分P',
        subtitle: '测试任务',
        kind: BackgroundTaskKind.cache,
        initialProgress: 0.25,
        task: (ctx) => taskCompleter.future,
      );

      final uploadFile = File(p.join(tempDir.path, 'dummy_upload.mp4'))
        ..writeAsBytesSync(const [1, 2, 3, 4]);
      final uploadCompleter = Completer<UposUploadResult>();
      final uploadEntry = svc.startVideoUploadTask(
        file: uploadFile,
        partTitle: '测试分P投稿',
        uploader: _FakeUposUploadService(uploadCompleter),
      );

      await Future<void>.delayed(Duration.zero);
      expect(svc.activeCount, 2);
      expect(svc.aggregateProgress, closeTo(0.375, 0.001));

      expect(
        svc.suspendTask(
          handle.entry.id,
          returnRoute: '/download',
          showToast: false,
        ),
        isTrue,
      );
      expect(handle.entry.isSuspended.value, isTrue);
      expect(handle.entry.returnRoute, '/download');

      expect(svc.cancelTask(handle.entry.id), isTrue);
      expect(handle.entry.status.value, BackgroundTaskStatus.cancelled);
      expect(handle.cancelToken.isCancelled, isTrue);
      expect(svc.activeCount, 1);
      expect(svc.aggregateProgress, closeTo(0.50, 0.001));

      uploadCompleter.complete(
        const UposUploadResult(
          filename: 'fn_1',
          uposUri: 'upos://bucket/fn_1.mp4',
          uploadId: 'up_1',
          bizId: '100',
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(uploadEntry.status.value, BackgroundTaskStatus.completed);
      expect(svc.activeCount, 0);
      expect(svc.aggregateProgress, isNull);
    });
  });

  group('Track 7: Mall Models Cent Conversion & Refund Metadata', () {
    test('MallOrderItem.fromJson converts integer cents below 10000 properly and keeps decimal yuan intact', () {
      final cent50 = MallOrderItem.fromJson({
        'order_id': 9001,
        'pay_money': 5000,
        'status': 2,
        'rows': [
          {'items_name': '50元测试商品', 'count': 1},
        ],
      });
      expect(cent50.totalMoneyDesc, '¥50.00');

      final cent99 = MallOrderItem.fromJson({
        'order_id': 9002,
        'pay_money': 99,
        'status': 2,
      });
      expect(cent99.totalMoneyDesc, '¥0.99');

      final decimalStr = MallOrderItem.fromJson({
        'order_id': 9003,
        'pay_money': '50.00',
        'status': 2,
      });
      expect(decimalStr.totalMoneyDesc, '¥50.00');

      final decimalNum = MallOrderItem.fromJson({
        'order_id': 9004,
        'pay_money': 50.0,
        'status': 2,
      });
      expect(decimalNum.totalMoneyDesc, '¥50.00');
    });

    test('MallOrderDetailData.fromJson parses canRefund and afterSalesUrl accurately', () {
      final explicitRefund = MallOrderDetailData.fromJson({
        'orderId': 77001,
        'status': 1,
        'op_json': {'canRefund': true},
        'afterSalesUrl': 'https://mall.bilibili.com/custom-refund?id=77001',
      });
      expect(explicitRefund.canRefund, isTrue);
      expect(
        explicitRefund.afterSalesUrl,
        'https://mall.bilibili.com/custom-refund?id=77001',
      );

      final paidOrderDefaultUrl = MallOrderDetailData.fromJson({
        'orderId': 77002,
        'status': 2,
      });
      expect(paidOrderDefaultUrl.canRefund, isTrue);
      expect(
        paidOrderDefaultUrl.afterSalesUrl,
        contains('mall-trade_refund&orderId=77002'),
      );

      final unpaidOrder = MallOrderDetailData.fromJson({
        'orderId': 77003,
        'status': 1,
      });
      expect(unpaidOrder.canRefund, isFalse);
    });
  });

  group('Track 8: AudioController Scoped Isolation & PodcastPage Cleanup', () {
    testWidgets(
      'AudioController scoped mini-window does not overwrite activeInstance or global handler and seeds initialPlaylist',
      (tester) async {
        final origAdapter = Request.dio.httpClientAdapter;
        Request.dio.httpClientAdapter = _FakeHttpAdapter((options) {
          if (options.path.contains(GrpcUrl.audioPlayList)) {
            return _grpcResponse(PlaylistResp(reachEnd: true));
          }
          if (options.path.contains(GrpcUrl.audioPlayUrl)) {
            return _grpcResponse(PlayURLResp());
          }
          return _jsonResponse({'code': 0, 'data': {}});
        });
        addTearDown(() => Request.dio.httpClientAdapter = origAdapter);

        final prevHandler = videoPlayerServiceHandler;
        final recorder = _RecordingAudioHandler();
        videoPlayerServiceHandler = recorder;
        addTearDown(() => videoPlayerServiceHandler = prevHandler);

        final track1 = DetailItem(
          item: PlayItem(oid: Int64(1001), itemType: 1),
          arc: BKArchive(title: '全局音频1'),
          owner: Author(name: 'UP1'),
        );
        final track2 = DetailItem(
          item: PlayItem(oid: Int64(2001), itemType: 1),
          arc: BKArchive(title: '小窗音频2'),
          owner: Author(name: 'UP2'),
        );
        final track3 = DetailItem(
          item: PlayItem(oid: Int64(2002), itemType: 1),
          arc: BKArchive(title: '小窗音频3'),
          owner: Author(name: 'UP3'),
        );

        final globalCtr = AudioController.obtainForRoute(
          args: {
            'oid': 1001,
            'itemType': 1,
            'from': PlaylistSource.UP_ARCHIVE,
            'initialPlaylist': [track1],
          },
          scoped: false,
        );
        expect(globalCtr.isScoped, isFalse);
        expect(identical(AudioController.activeInstance.value, globalCtr), isTrue);
        expect(recorder.onPlay, isNotNull);
        expect(recorder.detailChangeCount, 1);
        final globalOnPlay = recorder.onPlay;

        late BuildContext scopedCtx;
        await tester.pumpWidget(
          GetMaterialApp(
            builder: FlutterSmartDialog.init(),
            home: MiniWindowRouteLifecycleHost(
              windowId: 'w_audio_test',
              scopeTag: 'scope_audio_test',
              builder: (ctx) {
                scopedCtx = ctx;
                return const SizedBox.shrink();
              },
            ),
          ),
        );

        final scopedCtr = AudioController.obtainForRoute(
          args: {
            'oid': 2001,
            'itemType': 1,
            'from': PlaylistSource.UP_ARCHIVE,
            'initialPlaylist': [track2, track3],
          },
          scoped: true,
          context: scopedCtx,
        );
        expect(scopedCtr.isScoped, isTrue);
        expect(scopedCtr.playlist?.length, 2);
        expect(scopedCtr.playlist?.first.item.oid, Int64(2001));
        expect(
          identical(AudioController.activeInstance.value, globalCtr),
          isTrue,
        );
        expect(identical(recorder.onPlay, globalOnPlay), isTrue);
        expect(recorder.detailChangeCount, 1);

        // Unmounting scoped mini-window disposes scopedCtr without clearing global state.
        await tester.pumpWidget(const SizedBox.shrink());
        expect(scopedCtr.isClosed, isTrue);
        expect(
          identical(AudioController.activeInstance.value, globalCtr),
          isTrue,
        );
        expect(identical(recorder.onPlay, globalOnPlay), isTrue);

        Get.delete<AudioController>(tag: AudioController.activeTag, force: true);
        expect(recorder.onPlay, isNull); // cleared by globalCtr.onClose
        await AudioController.stopAndCloseActive();
        await tester.pump(const Duration(milliseconds: 120));
      },
    );

    testWidgets(
      'PodcastPage deletes all tagged controllers cleanly upon route pop',
      (tester) async {
        final origAdapter = Request.dio.httpClientAdapter;
        Request.dio.httpClientAdapter = _FakeHttpAdapter((options) {
          if (options.path.contains(GrpcUrl.audioPickFeed)) {
            return _grpcResponse(PickFeedResp());
          }
          if (options.path.contains(GrpcUrl.audioRcmdPlaylist)) {
            return _grpcResponse(RcmdPlaylistResp());
          }
          if (options.path.contains(GrpcUrl.audioPlayHistory)) {
            return _grpcResponse(PlayHistoryResp());
          }
          if (options.path.contains(GrpcUrl.audioFavFolderList)) {
            return _grpcResponse(FavFolderListResp());
          }
          if (options.path.contains('/wbi/search/type')) {
            return _jsonResponse({
              'code': 0,
              'data': {'result': const []},
            });
          }
          return _jsonResponse({'code': 0, 'data': {}});
        });
        addTearDown(() => Request.dio.httpClientAdapter = origAdapter);

        const tag = 'v5_podcast_pop_test';
        await tester.pumpWidget(
          GetMaterialApp(
            theme: ThemeData.dark(useMaterial3: true),
            builder: FlutterSmartDialog.init(),
            home: Builder(
              builder: (context) => Scaffold(
                body: ElevatedButton(
                  onPressed: () {
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const PodcastPage(controllerTag: tag),
                      ),
                    );
                  },
                  child: const Text('open_podcast'),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('open_podcast'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));

        await tester.tap(find.byTooltip('搜索听视频/播客'));
        await tester.pump(const Duration(milliseconds: 150));
        await tester.enterText(find.byType(TextField), '测试播客');
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pump(const Duration(milliseconds: 200));

        expect(Get.isRegistered<PodcastPickController>(tag: tag), isTrue);
        expect(Get.isRegistered<PodcastSearchController>(tag: tag), isTrue);

        Navigator.of(tester.element(find.byType(PodcastPage))).pop();
        await tester.pumpAndSettle();

        expect(Get.isRegistered<PodcastPickController>(tag: tag), isFalse);
        expect(Get.isRegistered<PodcastRcmdController>(tag: tag), isFalse);
        expect(Get.isRegistered<PodcastHistoryController>(tag: tag), isFalse);
        expect(Get.isRegistered<PodcastFavController>(tag: tag), isFalse);
        expect(Get.isRegistered<PodcastSearchController>(tag: tag), isFalse);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  });

  group('Track 5 & 10: Charts Edge Cases & History Tab Selection Reset', () {
    testWidgets(
      'CreatorCenterPage renders negative deltas with zero errors and negative BarChart range',
      (tester) async {
        final origAdapter = Request.dio.httpClientAdapter;
        Request.dio.httpClientAdapter = _FakeHttpAdapter((options) {
          if (options.path.contains('/x/app/index/v4')) {
            final statJson = jsonEncode({
              'stat': {
                'data': [
                  {
                    'type': 1,
                    'title': '粉丝净增',
                    'last_num': -15,
                    'thirty_num': 240,
                  },
                  {
                    'type': 2,
                    'title': '播放增量',
                    'last_num': 320,
                    'thirty_num': 8800,
                  },
                ],
              },
            });
            return _jsonResponse({
              'code': 0,
              'data': {
                'up_type': 1,
                'modules': [
                  {
                    'type': 1,
                    'title': '数据中心',
                    'data': statJson,
                  },
                ],
              },
            });
          }
          return _jsonResponse({'code': 0, 'data': {}});
        });
        addTearDown(() => Request.dio.httpClientAdapter = origAdapter);

        await tester.pumpWidget(
          GetMaterialApp(
            theme: ThemeData.dark(useMaterial3: true),
            builder: FlutterSmartDialog.init(),
            home: const CreatorCenterPage(),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('昨日 -15'), findsOneWidget);
        expect(find.text('昨日 +320'), findsOneWidget);
        final barChart = tester.widget<BarChart>(find.byType(BarChart));
        expect(barChart.data.minY, lessThan(0));
        expect(barChart.data.barGroups.first.barRods.first.toY, -15.0);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );

    testWidgets(
      'buildDmChart handles single-point trend cleanly without zero X span and empty returns SizedBox.shrink',
      (tester) async {
        final vidCtr = _StubVideoDetailController();
        addTearDown(vidCtr.dispose);

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Column(
                children: [
                  SizedBox(
                    width: 240,
                    height: 36,
                    child: Stack(
                      alignment: Alignment.bottomCenter,
                      children: [
                        buildDmChart(Colors.teal, const [42.0], vidCtr),
                      ],
                    ),
                  ),
                  buildDmChart(Colors.teal, const [], vidCtr),
                ],
              ),
            ),
          ),
        );
        await tester.pump();

        final lineChart = tester.widget<LineChart>(find.byType(LineChart));
        expect(lineChart.data.maxX, greaterThanOrEqualTo(1.0));
        expect(lineChart.data.lineBarsData.first.spots.length, 1);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'HistoryController tab change clears multi-select mode and checkedCount',
      (tester) async {
        final origAdapter = Request.dio.httpClientAdapter;
        Request.dio.httpClientAdapter = _FakeHttpAdapter((options) {
          if (options.path.contains(Api.historyStatus)) {
            return _jsonResponse({'code': 0, 'data': false});
          }
          if (options.path.contains(Api.historyList)) {
            return _jsonResponse({
              'code': 0,
              'data': {
                'tab': [
                  {'type': 'archive', 'name': '视频'},
                  {'type': 'live', 'name': '直播'},
                ],
                'list': const [],
              },
            });
          }
          return _jsonResponse({'code': 0, 'data': {}});
        });
        addTearDown(() => Request.dio.httpClientAdapter = origAdapter);

        final ctr = Get.put(HistoryController(null));
        addTearDown(() {
          Get
            ..delete<HistoryController>(force: true)
            ..delete<HistoryBaseController>(force: true);
        });

        await tester.pump(const Duration(milliseconds: 100));
        expect(ctr.tabController, isNotNull);
        expect(ctr.tabController!.length, 3);

        ctr
          ..enableMultiSelect.value = true
          ..rxCount.value = 3;

        ctr.tabController!.index = 1;
        await tester.pump();

        expect(ctr.enableMultiSelect.value, isFalse);
        expect(ctr.rxCount.value, 0);
      },
    );
  });
}
