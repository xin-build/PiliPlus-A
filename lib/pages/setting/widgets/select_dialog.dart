import 'dart:async';

import 'package:PiliPlus/http/browser_ua.dart';
import 'package:PiliPlus/http/constants.dart';
import 'package:PiliPlus/http/video.dart';
import 'package:PiliPlus/models/common/video/base_quality.dart';
import 'package:PiliPlus/models/common/video/cdn_type.dart';
import 'package:PiliPlus/models/common/video/video_type.dart';
import 'package:PiliPlus/models/video/play/url.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:PiliPlus/utils/video_utils.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show kDebugMode, visibleForTesting;
import 'package:material_ui/material_ui.dart';

class SelectDialog<T> extends StatelessWidget {
  final T? value;
  final String title;
  final List<(T, String)> values;
  final Widget? Function(BuildContext context, int index, T value)?
  subtitleBuilder;
  final bool toggleable;

  const SelectDialog({
    super.key,
    this.value,
    required this.values,
    required this.title,
    this.subtitleBuilder,
    this.toggleable = false,
  });

  @override
  Widget build(BuildContext context) {
    final titleMedium = TextTheme.of(context).titleMedium!;
    return AlertDialog(
      clipBehavior: Clip.hardEdge,
      title: Text(title),
      constraints: subtitleBuilder != null
          ? const BoxConstraints.tightFor(width: 320)
          : null,
      contentPadding: const EdgeInsets.symmetric(vertical: 12),
      content: Material(
        type: .transparency,
        child: SingleChildScrollView(
          child: RadioGroup<T>(
            onChanged: (v) => Navigator.of(context).pop(v ?? value),
            groupValue: value,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: List.generate(
                values.length,
                (index) {
                  final item = values[index];
                  return RadioListTile<T>(
                    toggleable: toggleable,
                    dense: true,
                    value: item.$1,
                    title: Text(item.$2, style: titleMedium),
                    subtitle: subtitleBuilder?.call(context, index, item.$1),
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}

const int kCdnSpeedTestMaxBytes = 4 * 1024 * 1024;
const Duration kCdnSpeedTestTimeout = Duration(seconds: 6);
const Duration kCdnSpeedTestConnectTimeout = Duration(seconds: 5);

@visibleForTesting
double? calculateCdnSpeedMBps(int downloadedBytes, int elapsedMicroseconds) {
  if (downloadedBytes <= 0 || elapsedMicroseconds <= 0) {
    return null;
  }
  return downloadedBytes / elapsedMicroseconds;
}

@visibleForTesting
String? formatCdnSpeedResult(int downloadedBytes, int elapsedMicroseconds) {
  if (downloadedBytes <= 0) {
    return null;
  }
  final speed = calculateCdnSpeedMBps(downloadedBytes, elapsedMicroseconds);
  if (speed == null || !speed.isFinite) {
    final kb = (downloadedBytes / 1024).clamp(1, double.infinity);
    return '${kb.toStringAsFixed(0)}KB (耗时过短)';
  }
  return '${speed.toStringAsPrecision(3)}MB/s';
}

@visibleForTesting
Future<String> measureCdnByteStream(
  Stream<List<int>> stream, {
  int maxBytes = kCdnSpeedTestMaxBytes,
  Duration timeout = kCdnSpeedTestTimeout,
  CancelToken? cancelToken,
  VoidCallback? onCancel,
  int Function()? elapsedMicrosecondsOverride,
  void Function(StreamSubscription<List<int>> sub)? onSubscriptionCreated,
}) {
  int downloaded = 0;
  final stopwatch = Stopwatch()..start();
  final completer = Completer<String>();
  StreamSubscription<List<int>>? subscription;
  Timer? timer;

  void finishSuccess() {
    if (completer.isCompleted) return;
    timer?.cancel();
    stopwatch.stop();
    final elapsedUs =
        elapsedMicrosecondsOverride?.call() ?? stopwatch.elapsedMicroseconds;
    final formatted = formatCdnSpeedResult(downloaded, elapsedUs);
    if (formatted != null) {
      completer.complete(formatted);
    } else {
      completer.completeError(Exception('测速失败'));
    }
    onCancel?.call();
    cancelToken?.cancel();
    unawaited(subscription?.cancel());
  }

  void finishError(Object error, [StackTrace? st]) {
    if (completer.isCompleted) return;
    timer?.cancel();
    stopwatch.stop();
    completer.completeError(error, st);
    onCancel?.call();
    unawaited(subscription?.cancel());
  }

  timer = Timer(timeout, () {
    if (downloaded > 0) {
      finishSuccess();
    } else {
      finishError(TimeoutException('测速超时'));
    }
  });

  if (cancelToken != null) {
    unawaited(
      cancelToken.whenCancel.then(finishError),
    );
  }

  subscription = stream.listen(
    (chunk) {
      if (completer.isCompleted) return;
      downloaded += chunk.length;
      if (downloaded >= maxBytes) {
        finishSuccess();
      }
    },
    onDone: () {
      if (completer.isCompleted) return;
      if (downloaded > 0) {
        finishSuccess();
      } else {
        finishError(Exception('测速无响应数据'));
      }
    },
    onError: (Object error, StackTrace st) {
      if (completer.isCompleted) return;
      if (downloaded > 0 &&
          error is DioException &&
          CancelToken.isCancel(error)) {
        finishSuccess();
      } else {
        finishError(error, st);
      }
    },
    cancelOnError: true,
  );
  onSubscriptionCreated?.call(subscription);

  return completer.future;
}

class CdnSelectDialog extends StatefulWidget {
  final BaseItem? sample;
  final Dio Function()? dioBuilder;

  const CdnSelectDialog({
    super.key,
    this.sample,
    this.dioBuilder,
  });

  @override
  State<CdnSelectDialog> createState() => _CdnSelectDialogState();
}

class _CdnSelectDialogState extends State<CdnSelectDialog> {
  late final List<ValueNotifier<String?>> _cdnResList;
  late final List<CancelToken?> _tokens;
  late final List<StreamSubscription<List<int>>?> _subscriptions;
  late final bool _cdnSpeedTest;
  late final Dio _dio;

  @override
  void initState() {
    super.initState();
    _cdnSpeedTest = Pref.cdnSpeedTest;
    if (_cdnSpeedTest) {
      _dio =
          widget.dioBuilder?.call() ??
          (Dio(
              BaseOptions(
                connectTimeout: kCdnSpeedTestConnectTimeout,
                receiveTimeout: kCdnSpeedTestTimeout,
              ),
            )
            ..options.headers = {
              'user-agent': BrowserUa.pc,
              'referer': HttpString.baseUrl,
            });
      final length = CDNService.values.length;
      _cdnResList = List.generate(
        length,
        (_) => ValueNotifier<String?>('等待测速'),
      );
      _tokens = List.generate(length, (_) => CancelToken());
      _subscriptions = List.filled(length, null);
      _startSpeedTest();
    }
  }

  @override
  void dispose() {
    if (_cdnSpeedTest) {
      for (int i = 0; i < _subscriptions.length; i++) {
        _subscriptions[i]?.cancel();
        _subscriptions[i] = null;
      }
      for (int i = 0; i < _tokens.length; i++) {
        _tokens[i]?.cancel();
        _tokens[i] = null;
      }
      for (final notifier in _cdnResList) {
        notifier.dispose();
      }
      _dio.close(force: true);
    }
    super.dispose();
  }

  Future<BaseItem> _getSampleUrl() async {
    final result = await VideoHttp.videoUrl(
      cid: 196018899,
      bvid: 'BV1fK4y1t7hj',
      qn: VideoQuality.high1080.code,
      tryLook: false,
      allowTrial: false,
      videoType: VideoType.ugc,
    );
    final videos = result.dataOrNull?.dash?.video;
    final item = (videos != null && videos.isNotEmpty) ? videos.first : null;
    if (item == null) {
      throw Exception('无法获取测速视频流');
    }
    return item;
  }

  Future<void> _startSpeedTest() async {
    try {
      final videoItem = widget.sample ?? await _getSampleUrl();
      if (!mounted) return;
      await _testAllCdnServices(videoItem);
    } catch (e) {
      if (kDebugMode) debugPrint('CDN speed test failed: $e');
      if (!mounted) return;
      final message = _formatSpeedTestError(e);
      for (final item in _cdnResList) {
        item.value = '样本获取失败: $message';
      }
    }
  }

  Future<void> _testAllCdnServices(BaseItem videoItem) async {
    for (final item in CDNService.values) {
      if (!mounted) break;
      await _testSingleCdn(item, videoItem);
    }
  }

  Future<void> _testSingleCdn(CDNService item, BaseItem videoItem) async {
    if (!mounted) return;
    final index = item.index;
    _cdnResList[index].value = '测速中...';
    try {
      final cdnUrl = VideoUtils.getCdnUrl(
        videoItem.playUrls,
        defaultCDNService: item,
      );
      if (cdnUrl.isEmpty) {
        throw Exception('无可用测速地址');
      }
      final result = await _measureDownloadSpeed(cdnUrl, index);
      if (mounted) {
        _cdnResList[index].value = result;
      }
    } catch (e) {
      _handleSpeedTestError(e, index);
    }
  }

  Future<String> _measureDownloadSpeed(String url, int index) async {
    final cancelToken = _tokens[index];
    final response = await _dio.get<ResponseBody>(
      url,
      cancelToken: cancelToken,
      options: Options(
        responseType: ResponseType.stream,
        headers: {
          'user-agent': BrowserUa.pc,
          'referer': HttpString.baseUrl,
          'range': 'bytes=0-${kCdnSpeedTestMaxBytes - 1}',
        },
      ),
    );
    final body = response.data;
    if (body == null) {
      throw Exception('测速响应为空');
    }
    return measureCdnByteStream(
      body.stream,
      cancelToken: cancelToken,
      onCancel: () {
        _tokens[index] = null;
        _subscriptions[index] = null;
      },
      onSubscriptionCreated: (sub) {
        _subscriptions[index] = sub;
      },
    );
  }

  String _formatSpeedTestError(dynamic error) {
    String message;
    if (error is TimeoutException) {
      return error.message ?? '测速超时';
    }
    if (error is DioException) {
      final statusCode = error.response?.statusCode;
      if (statusCode != null && 400 <= statusCode && statusCode < 500) {
        message = '测速受限($statusCode)';
      } else if (error.type == DioExceptionType.connectionTimeout ||
          error.type == DioExceptionType.receiveTimeout ||
          error.type == DioExceptionType.sendTimeout) {
        message = '测速超时';
      } else {
        message = error.message ?? error.toString();
      }
    } else {
      message = error.toString();
    }
    if (message.isEmpty) {
      message = '测速失败';
    }
    return message;
  }

  void _handleSpeedTestError(dynamic error, int index) {
    _subscriptions[index]?.cancel();
    _subscriptions[index] = null;
    _tokens
      ..[index]?.cancel()
      ..[index] = null;

    if (kDebugMode) debugPrint('CDN speed test error: $error');
    if (!mounted) return;
    _cdnResList[index].value = _formatSpeedTestError(error);
  }

  @override
  Widget build(BuildContext context) {
    return SelectDialog<CDNService>(
      title: 'CDN 设置',
      values: CDNService.values.map((i) => (i, i.desc)).toList(),
      value: VideoUtils.cdnService,
      subtitleBuilder: _cdnSpeedTest
          ? (context, index, type) {
              final item = _cdnResList[index];
              return ValueListenableBuilder(
                valueListenable: item,
                builder: (context, value, _) {
                  return Text(
                    value ?? '---',
                    style: const TextStyle(fontSize: 13),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  );
                },
              );
            }
          : null,
    );
  }
}
