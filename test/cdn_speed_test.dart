import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:PiliPlus/models/common/video/base_quality.dart';
import 'package:PiliPlus/models/common/video/cdn_type.dart';
import 'package:PiliPlus/models/video/play/url.dart';
import 'package:PiliPlus/pages/setting/widgets/select_dialog.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/video_utils.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:material_ui/material_ui.dart';

class _FakeCdnAdapter implements HttpClientAdapter {
  final List<RequestOptions> requests = [];
  final Set<String> denyHosts;
  final Set<String> rejectRangeHosts;

  _FakeCdnAdapter({
    this.denyHosts = const {},
    this.rejectRangeHosts = const {},
  });

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    final host = options.uri.host;
    final hasRange = options.headers.keys.any(
      (key) => key.toLowerCase() == 'range',
    );
    if (denyHosts.contains(host) ||
        (hasRange && rejectRangeHosts.contains(host))) {
      throw DioException.badResponse(
        statusCode: 403,
        requestOptions: options,
        response: Response(requestOptions: options, statusCode: 403),
      );
    }

    return ResponseBody(
      Stream<Uint8List>.value(Uint8List(512 * 1024)), // 512 KiB (< 4 MiB EOF)
      206,
      headers: {
        Headers.contentTypeHeader: ['application/octet-stream'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tempDir;

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('piliplus-cdn-test-');
    // Widget taps run in fake time; keep Hive writes in memory to avoid
    // disk-flush deadlocks during Hive.close().
    GStorage.setting = await Hive.openBox('setting', bytes: Uint8List(0));
    GStorage.video = await Hive.openBox('video', bytes: Uint8List(0));
  });

  setUp(() async {
    await GStorage.setting.clear();
    VideoUtils.cdnService = CDNService.backupUrl;
    VideoUtils.disableAudioCDN = false;
  });

  tearDownAll(() async {
    await Hive.close();
    await tempDir.delete(recursive: true);
  });

  group('CDN speed calculation & stream measurement', () {
    test('calculateCdnSpeedMBps rejects non-positive inputs safely', () {
      expect(calculateCdnSpeedMBps(0, 1000000), isNull);
      expect(calculateCdnSpeedMBps(-100, 1000000), isNull);
      expect(calculateCdnSpeedMBps(1024, 0), isNull);
      expect(calculateCdnSpeedMBps(1024, -5), isNull);
      expect(calculateCdnSpeedMBps(2000000, 1000000), 2.0);
    });

    test(
      'formatCdnSpeedResult guards zero/negative duration against Infinity',
      () {
        expect(formatCdnSpeedResult(0, 1000), isNull);
        final fast = formatCdnSpeedResult(256 * 1024, 0);
        expect(fast, isNotNull);
        expect(fast, isNot(contains('Infinity')));
        expect(fast, isNot(contains('NaN')));
        expect(formatCdnSpeedResult(2000000, 1000000), '2.00MB/s');
      },
    );

    test(
      'measureCdnByteStream computes speed on normal EOF below maxBytes (2 MiB regression)',
      () async {
        final twoMiB = Uint8List(2 * 1024 * 1024);
        final res = await measureCdnByteStream(
          Stream<List<int>>.fromIterable([twoMiB]),
          maxBytes: 4 * 1024 * 1024,
          elapsedMicrosecondsOverride: () => 500000,
        );
        expect(res, '4.19MB/s');
      },
    );

    test('measureCdnByteStream stops early once maxBytes is reached', () async {
      final controller = StreamController<List<int>>();
      final token = CancelToken();
      var canceled = false;

      final future = measureCdnByteStream(
        controller.stream,
        maxBytes: 1024,
        cancelToken: token,
        onCancel: () => canceled = true,
        elapsedMicrosecondsOverride: () => 1000,
      );

      controller
        ..add(Uint8List(600))
        ..add(Uint8List(600));

      final res = await future;
      expect(res, '1.20MB/s');
      expect(canceled, isTrue);
      expect(token.isCancelled, isTrue);
      await controller.close();
    });

    test(
      'measureCdnByteStream computes partial speed on timeout if bytes arrived',
      () async {
        final controller = StreamController<List<int>>();
        final future = measureCdnByteStream(
          controller.stream,
          maxBytes: 4 * 1024 * 1024,
          timeout: const Duration(milliseconds: 25),
          elapsedMicrosecondsOverride: () => 25000,
        );

        controller.add(Uint8List(50000));
        final res = await future;
        expect(res, '2.00MB/s');
        await controller.close();
      },
    );

    test(
      'measureCdnByteStream throws TimeoutException when zero bytes arrive',
      () async {
        final controller = StreamController<List<int>>();
        final future = measureCdnByteStream(
          controller.stream,
          timeout: const Duration(milliseconds: 20),
        );
        await expectLater(future, throwsA(isA<TimeoutException>()));
        await controller.close();
      },
    );
  });

  group('VideoUtils.getCdnUrl backupUrl selection', () {
    const upos1 =
        'https://upos-sz-mirrorcosov.bilivideo.com/upgcxcode/01/video.m4s?os=cosovbv';
    const upos2 =
        'https://upos-sz-mirrorali.bilivideo.com/upgcxcode/01/video.m4s?os=alibv';
    const mcdn = 'https://example.mcdn.bilivideo.cn:4483/v1/resource/video.m4s';

    test(
      'backupUrl selects an alternate host instead of repeating urls.first',
      () {
        expect(
          VideoUtils.getCdnUrl(
            [upos1, upos2],
            defaultCDNService: CDNService.backupUrl,
          ),
          upos2,
        );
      },
    );

    test('backupUrl skips mcdn primary and selects valid upos backup', () {
      expect(
        VideoUtils.getCdnUrl(
          [mcdn, upos1, upos2],
          defaultCDNService: CDNService.backupUrl,
        ),
        upos1,
      );
    });

    test('backupUrl does not downgrade primary upos to trailing mcdn', () {
      expect(
        VideoUtils.getCdnUrl(
          [upos1, mcdn],
          defaultCDNService: CDNService.backupUrl,
        ),
        upos1,
      );
    });
  });

  group('CDN speed test URL selection', () {
    test('does not count a different host as the Akamai result', () {
      const urls = [
        'https://upos-sz-mirrorcos.bilivideo.com/upgcxcode/01/video.m4s',
        'https://upos-sz-mirrorali.bilivideo.com/upgcxcode/01/video.m4s',
      ];
      expect(getCdnSpeedTestUrls(urls, CDNService.akamai), isEmpty);
    });
  });

  group('CdnSelectDialog widget speedtest flow', () {
    testWidgets(
      'retries a 403 range request without Range and measures bytes',
      (
        tester,
      ) async {
        await tester.runAsync(
          () => GStorage.setting.put(SettingBoxKey.cdnSpeedTest, true),
        );
        final sample = VideoItem(
          id: VideoQuality.high1080.code,
          quality: VideoQuality.high1080,
          baseUrl:
              'https://upos-sz-mirrorcos.bilivideo.com/upgcxcode/01/video.m4s',
          backupUrl: [
            'https://upos-sz-mirrorali.bilivideo.com/upgcxcode/01/video.m4s',
            'https://upos-hz-mirrorakam.akamaized.net/upgcxcode/01/video.m4s?hdnts=1',
          ],
        );

        final adapter = _FakeCdnAdapter(
          rejectRangeHosts: {CDNService.akamai.host!},
        );
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: CdnSelectDialog(
                sample: sample,
                dioBuilder: () => Dio()..httpClientAdapter = adapter,
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 50));
        await tester.pump(const Duration(milliseconds: 50));

        expect(find.text('测速受限(403)'), findsNothing);
        expect(
          adapter.requests
              .where((request) => request.uri.host == CDNService.akamai.host)
              .any(
                (request) => !request.headers.keys.any(
                  (key) => key.toLowerCase() == 'range',
                ),
              ),
          isTrue,
        );
        expect(find.text('---'), findsNothing);
        expect(find.text('等待测速'), findsNothing);
        expect(find.text('测速中...'), findsNothing);
        expect(
          find.byWidgetPredicate(
            (w) =>
                w is Text &&
                ((w.data?.contains('MB/s') ?? false) ||
                    (w.data?.contains('耗时过短') ?? false)),
          ),
          findsWidgets,
        );

        await tester.pumpWidget(const SizedBox.shrink());
      },
    );

    testWidgets('keeps a persistent CDN 403 visible after retry', (
      tester,
    ) async {
      await tester.runAsync(
        () => GStorage.setting.put(SettingBoxKey.cdnSpeedTest, true),
      );
      final sample = VideoItem(
        id: VideoQuality.high1080.code,
        quality: VideoQuality.high1080,
        baseUrl:
            'https://upos-sz-mirrorcos.bilivideo.com/upgcxcode/01/video.m4s',
        backupUrl: [
          'https://upos-sz-mirrorali.bilivideo.com/upgcxcode/01/video.m4s',
          'https://upos-hz-mirrorakam.akamaized.net/upgcxcode/01/video.m4s?hdnts=1',
        ],
      );
      final adapter = _FakeCdnAdapter(denyHosts: {CDNService.akamai.host!});
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CdnSelectDialog(
              sample: sample,
              dioBuilder: () => Dio()..httpClientAdapter = adapter,
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text('测速受限(403)'), findsOneWidget);
      expect(find.text('---'), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets(
      'falls back to standard Web sample streams when in-video stream has only mcdn URLs',
      (tester) async {
        await tester.runAsync(
          () => GStorage.setting.put(SettingBoxKey.cdnSpeedTest, true),
        );
        final mcdnOnlySample = VideoItem(
          id: VideoQuality.high1080.code,
          quality: VideoQuality.high1080,
          baseUrl:
              'https://123-45-67-89.mcdn.bilivideo.cn:4480/v1/resource/demo.m4s?os=mcdn',
          backupUrl: const [],
        );
        final fallbackSample = VideoItem(
          id: VideoQuality.high1080.code,
          quality: VideoQuality.high1080,
          baseUrl:
              'https://upos-sz-mirrorcos.bilivideo.com/upgcxcode/01/video.m4s',
          backupUrl: const [
            'https://upos-sz-mirrorali.bilivideo.com/upgcxcode/01/video.m4s',
          ],
        );

        final adapter = _FakeCdnAdapter();
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: CdnSelectDialog(
                sample: mcdnOnlySample,
                sampleLoader: () async => [fallbackSample],
                dioBuilder: () => Dio()..httpClientAdapter = adapter,
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 50));
        await tester.pump(const Duration(milliseconds: 100));

        expect(find.textContaining('已自动切换标准流完成测速'), findsOneWidget);
        expect(find.textContaining('选用最快：'), findsOneWidget);

        await tester.pumpWidget(const SizedBox.shrink());
      },
    );

    testWidgets(
      'serial mode runs one request at a time by default and toggles to concurrent mode',
      (tester) async {
        await tester.runAsync(() async {
          await GStorage.setting.put(SettingBoxKey.cdnSpeedTest, true);
          await GStorage.setting.delete(SettingBoxKey.cdnSpeedTestSerial);
        });
        final sample = VideoItem(
          id: VideoQuality.high1080.code,
          quality: VideoQuality.high1080,
          baseUrl:
              'https://upos-sz-mirrorcos.bilivideo.com/upgcxcode/01/video.m4s',
          backupUrl: const [
            'https://upos-sz-mirrorali.bilivideo.com/upgcxcode/01/video.m4s',
          ],
        );
        final serialAdapter = _TrackingConcurrencyAdapter();
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: CdnSelectDialog(
                sample: sample,
                dioBuilder: () => Dio()..httpClientAdapter = serialAdapter,
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 20));
        expect(serialAdapter.maxInFlight, 1);
        expect(find.textContaining('串行测速'), findsOneWidget);

        // Drain serial requests
        for (int i = 0; i < 40 && serialAdapter.pending.isNotEmpty; i++) {
          serialAdapter.completeAll();
          await tester.pump(const Duration(milliseconds: 10));
        }
        expect(serialAdapter.maxInFlight, 1);

        // Toggle to concurrent mode and verify persistence + parallel requests
        await tester.tap(find.text('串行'));
        await tester.pump(const Duration(milliseconds: 20));
        expect(
          GStorage.setting.get(SettingBoxKey.cdnSpeedTestSerial),
          isFalse,
        );
        expect(find.textContaining('并发测速中'), findsOneWidget);
        expect(serialAdapter.maxInFlight, greaterThan(1));

        for (int i = 0; i < 40 && serialAdapter.pending.isNotEmpty; i++) {
          serialAdapter.completeAll();
          await tester.pump(const Duration(milliseconds: 10));
        }
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  });
}

class _TrackingConcurrencyAdapter implements HttpClientAdapter {
  int _inFlight = 0;
  int maxInFlight = 0;
  final List<Completer<ResponseBody>> pending = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) {
    _inFlight++;
    if (_inFlight > maxInFlight) {
      maxInFlight = _inFlight;
    }
    final completer = Completer<ResponseBody>();
    pending.add(completer);
    cancelFuture?.whenComplete(() {
      if (!completer.isCompleted) {
        completer.completeError(
          DioException.requestCancelled(
            requestOptions: options,
            reason: 'cancelled',
          ),
        );
      }
    });
    return completer.future.whenComplete(() {
      _inFlight--;
    });
  }

  void completeAll() {
    final batch = List<Completer<ResponseBody>>.from(pending);
    pending.clear();
    for (final c in batch) {
      if (!c.isCompleted) {
        c.complete(
          ResponseBody(
            Stream<Uint8List>.value(Uint8List(64 * 1024)),
            206,
            headers: {
              Headers.contentTypeHeader: ['application/octet-stream'],
            },
          ),
        );
      }
    }
  }

  @override
  void close({bool force = false}) {
    completeAll();
  }
}
