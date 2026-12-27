import 'dart:async';

import 'package:PiliPlus/common/widgets/sliver/video_header.dart';
import 'package:PiliPlus/http/retry_interceptor.dart';
import 'package:PiliPlus/http/sponsor_block.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('RenderVideoHeader NaN guard', () {
    testWidgets('minVideoHeight == kToolbarHeight emits finite 0.0 once (no NaN loop)', (
      tester,
    ) async {
      final emitted = <double>[];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CustomScrollView(
              slivers: [
                VideoHeader(
                  minExtent: kToolbarHeight,
                  maxExtent: kToolbarHeight,
                  minVideoHeight: kToolbarHeight,
                  onScrollRatioChanged: emitted.add,
                  child: const SizedBox(height: kToolbarHeight),
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
      await tester.pump();

      expect(emitted, isNotEmpty);
      for (final ratio in emitted) {
        expect(ratio.isFinite, isTrue);
        expect(ratio, 0.0);
      }
      expect(emitted.length, 1);
      expect(tester.takeException(), isNull);
    });
  });

  group('SponsorBlock and RetryInterceptor fast-fail', () {
    test('SponsorBlock options set bounded timeouts and noRetry extra', () {
      expect(SponsorBlock.options.sendTimeout, const Duration(seconds: 3));
      expect(SponsorBlock.options.receiveTimeout, const Duration(seconds: 3));
      expect(SponsorBlock.options.extra?['noRetry'], isTrue);
    });

    test('RetryInterceptor skips retries when extra[noRetry] is true', () async {
      var calls = 0;
      final dio = Dio();
      dio.interceptors.add(RetryInterceptor(dio, 2, 10));
      dio.httpClientAdapter = _FailingAdapter(() => calls++);

      await expectLater(
        () => dio.get<void>(
          'https://example.invalid/test',
          options: Options(extra: const {'noRetry': true}),
        ),
        throwsA(isA<DioException>()),
      );
      expect(calls, 1);
      dio.close(force: true);
    });
  });
}

class _FailingAdapter implements HttpClientAdapter {
  _FailingAdapter(this.onFetch);
  final VoidCallback onFetch;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) {
    onFetch();
    return Future<ResponseBody>.error(
      DioException.connectionError(
        requestOptions: options,
        reason: 'simulated failure',
      ),
    );
  }

  @override
  void close({bool force = false}) {}
}
