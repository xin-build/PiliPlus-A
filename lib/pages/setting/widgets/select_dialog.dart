import 'dart:async';

import 'package:PiliPlus/http/browser_ua.dart';
import 'package:PiliPlus/http/constants.dart';
import 'package:PiliPlus/http/video.dart';
import 'package:PiliPlus/models/common/video/base_quality.dart';
import 'package:PiliPlus/models/common/video/cdn_type.dart';
import 'package:PiliPlus/models/common/video/video_type.dart';
import 'package:PiliPlus/models/video/play/url.dart';
import 'package:PiliPlus/utils/design_style.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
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
  final Widget? header;
  final List<Widget>? actions;
  final double? dialogWidth;

  const SelectDialog({
    super.key,
    this.value,
    required this.values,
    required this.title,
    this.subtitleBuilder,
    this.toggleable = false,
    this.header,
    this.actions,
    this.dialogWidth,
  });

  @override
  Widget build(BuildContext context) {
    final titleMedium = TextTheme.of(context).titleMedium!;
    final effectiveWidth = dialogWidth ??
        (subtitleBuilder != null || header != null ? 360.0 : 380.0);
    final cs = ColorScheme.of(context);
    return DesignAlertDialog(
      title: Text(title),
      maxWidth: effectiveWidth,
      minWidth: 240,
      contentPadding: const EdgeInsets.symmetric(vertical: 10),
      actions: actions,
      content: Material(
        type: .transparency,
        child: SingleChildScrollView(
          child: RadioGroup<T>(
            onChanged: (v) => Navigator.of(context).pop(v ?? value),
            groupValue: value,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ?header,
                ...List.generate(
                  values.length,
                  (index) {
                    final item = values[index];
                    return RadioListTile<T>(
                      toggleable: toggleable,
                      dense: true,
                      selected: item.$1 == value,
                      selectedTileColor: cs.primaryContainer.withValues(
                        alpha: 0.28,
                      ),
                      value: item.$1,
                      title: Text(item.$2, style: titleMedium),
                      subtitle: subtitleBuilder?.call(context, index, item.$1),
                    );
                  },
                ),
              ],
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
List<String> getCdnSpeedTestUrls(Iterable<String> urls, CDNService service) {
  if (urls.isEmpty) return const [];

  final primary = VideoUtils.getCdnUrl(
    urls,
    defaultCDNService: service,
  );
  final targetHost = service.host;
  if (targetHost == null) {
    return primary.isEmpty ? const [] : [primary];
  }

  // A CDN must never be reported as fast based on a request that silently
  // fell back to a different host. Keep the rewritten URL first, then try
  // API-provided alternatives for this exact CDN (important for signed URLs).
  final candidates = <String>[
    if (Uri.tryParse(primary)?.host == targetHost) primary,
    ...urls.where((url) => Uri.tryParse(url)?.host == targetHost),
  ];
  return candidates.toSet().toList(growable: false);
}

bool _isRangeRejected(DioException error) {
  final statusCode = error.response?.statusCode;
  return statusCode == 403 || statusCode == 416;
}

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
  if (speed >= 100) {
    return '${speed.toStringAsFixed(1)}MB/s';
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
  final List<BaseItem>? samples;
  final Dio Function()? dioBuilder;
  final Future<List<BaseItem>> Function()? sampleLoader;

  const CdnSelectDialog({
    super.key,
    this.sample,
    this.samples,
    this.dioBuilder,
    this.sampleLoader,
  });

  @override
  State<CdnSelectDialog> createState() => _CdnSelectDialogState();
}

class _CdnSelectDialogState extends State<CdnSelectDialog> {
  late final List<ValueNotifier<String?>> _cdnResList;
  late final List<double?> _speedValues;
  late final List<CancelToken?> _tokens;
  late final List<StreamSubscription<List<int>>?> _subscriptions;
  CancelToken? _sampleCancelToken;
  bool _cdnSpeedTest = true;
  bool _serialMode = true;
  bool _isTesting = false;
  int _testEpoch = 0;
  int _completedCount = 0;
  CDNService? _fastestService;
  double _fastestSpeed = -1;
  String? _fastestLabel;
  String? _sampleSourceNote;
  bool _usedFallbackSamples = false;
  late final Dio _dio;

  @override
  void initState() {
    super.initState();
    _cdnSpeedTest = Pref.cdnSpeedTest;
    _serialMode = Pref.cdnSpeedTestSerial;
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
      (_) => ValueNotifier<String?>(
        _cdnSpeedTest ? '等待测速' : '测速已关闭',
      ),
    );
    _speedValues = List<double?>.filled(length, null);
    _tokens = List<CancelToken?>.filled(length, null);
    _subscriptions = List<StreamSubscription<List<int>>?>.filled(length, null);
    if (_cdnSpeedTest) {
      _startSpeedTest();
    }
  }

  void _cancelActiveTests() {
    _testEpoch++;
    _sampleCancelToken?.cancel('restarted');
    _sampleCancelToken = null;
    for (int i = 0; i < _subscriptions.length; i++) {
      _subscriptions[i]?.cancel();
      _subscriptions[i] = null;
    }
    for (int i = 0; i < _tokens.length; i++) {
      _tokens[i]?.cancel();
      _tokens[i] = null;
    }
  }

  @override
  void dispose() {
    _cancelActiveTests();
    for (final notifier in _cdnResList) {
      notifier.dispose();
    }
    _dio.close(force: true);
    super.dispose();
  }

  Future<List<BaseItem>> _getSampleItems() async {
    // 优先使用 Web playurl（allowTrial: false），避免 App/Unite gRPC 返回的端侧签名流在 PC UA 测速时触发 403
    const samples = <(String bvid, int cid)>[
      ('BV1fK4y1t7hj', 196018899),
      ('BV1xx411c7mD', 29892777),
    ];

    final collected = <BaseItem>[];
    for (final (bvid, cid) in samples) {
      final result = await VideoHttp.videoUrl(
        cid: cid,
        bvid: bvid,
        qn: VideoQuality.high1080.code,
        tryLook: true,
        allowTrial: false,
        videoType: VideoType.ugc,
      );
      final videos = result.dataOrNull?.dash?.video;
      if (videos != null && videos.isNotEmpty) {
        collected.addAll(videos);
      }
      final audios = result.dataOrNull?.dash?.audio;
      if (collected.isEmpty && audios != null && audios.isNotEmpty) {
        collected.addAll(audios);
      }
      if (collected.any(
        (item) => item.playUrls.any((u) => !u.contains('.mcdn.')),
      )) {
        break;
      }
    }

    // 若账号态/代理导致 VideoHttp.videoUrl 未取到有效 Web 镜像流，兜底直连匿名 Web try_look 接口
    if (collected.isEmpty) {
      final sampleToken = _sampleCancelToken ??= CancelToken();
      try {
        final rawRes = await _dio.get<Map<String, dynamic>>(
          'https://api.bilibili.com/x/player/playurl',
          cancelToken: sampleToken,
          queryParameters: const {
            'bvid': 'BV1fK4y1t7hj',
            'cid': 196018899,
            'qn': 80,
            'fnval': 4048,
            'fourk': 1,
            'try_look': 1,
          },
          options: Options(
            responseType: ResponseType.json,
            headers: {
              'user-agent': BrowserUa.pc,
              'referer': HttpString.baseUrl,
            },
          ),
        );
        final dash = rawRes.data?['data']?['dash'];
        if (dash is Map) {
          final videos = dash['video'];
          if (videos is List) {
            for (final v in videos.whereType<Map>()) {
              collected.add(
                VideoItem.fromJson(v.cast<String, dynamic>(), null),
              );
            }
          }
        }
      } catch (_) {}
    }

    if (collected.isEmpty) {
      throw Exception('无法获取测速视频流');
    }
    // 将包含标准 upos 镜像的条目排在首位，保证各 CDNService 能正确重写 host 测速
    collected.sort((a, b) {
      int score(BaseItem item) {
        final urls = item.playUrls;
        if (urls.any((u) => u.contains('.bilivideo.com/upgcxcode/') && !u.contains('.mcdn.'))) {
          return 0;
        }
        if (urls.any((u) => u.contains('/upgcxcode/') && !u.contains('.mcdn.'))) {
          return 1;
        }
        return 2;
      }
      return score(a).compareTo(score(b));
    });
    return collected;
  }

  Future<void> _startSpeedTest() async {
    _cancelActiveTests();
    final epoch = _testEpoch;
    final providedSamples = <BaseItem>[
      ?widget.sample,
      ...?widget.samples,
    ];
    final hasProvided = providedSamples.isNotEmpty;
    final hasRewriteCandidates = hasProvided &&
        providedSamples.any(
          (item) =>
              getCdnSpeedTestUrls(item.playUrls, CDNService.ali).isNotEmpty &&
              getCdnSpeedTestUrls(item.playUrls, CDNService.cos).isNotEmpty,
        );

    setState(() {
      _isTesting = true;
      _completedCount = 0;
      _fastestService = null;
      _fastestSpeed = -1;
      _fastestLabel = null;
      _usedFallbackSamples = false;
      _sampleSourceNote = hasProvided
          ? (hasRewriteCandidates ? '正在基于当前视频流测速...' : '当前流不支持多节点重写，正在加载标准流...')
          : null;
      for (int i = 0; i < _cdnResList.length; i++) {
        _speedValues[i] = null;
        _tokens[i] = CancelToken();
        _cdnResList[i].value = '等待测速';
      }
    });
    try {
      final loader = widget.sampleLoader ?? _getSampleItems;
      late final List<BaseItem> sampleItems;
      if (!hasProvided) {
        sampleItems = await loader();
      } else if (!hasRewriteCandidates) {
        _usedFallbackSamples = true;
        final fallback = await loader();
        sampleItems = <BaseItem>[...providedSamples, ...fallback];
        _sampleSourceNote = '当前视频流为专用节点，已自动切换标准流完成测速';
      } else {
        sampleItems = providedSamples;
        _sampleSourceNote = '基于当前视频流实时测速';
      }
      if (!mounted || epoch != _testEpoch) return;
      await _testAllCdnServices(sampleItems, epoch: epoch);

      // 若视频内传入的是 App 端签名流 / mcdn / 失效地址导致全部节点无可用测速结果，
      // 自动回退拉取匿名 Web 标准流再补测失败节点，避免“视频内测速全部失败/403”。
      if (mounted &&
          epoch == _testEpoch &&
          hasProvided &&
          _fastestService == null &&
          !_usedFallbackSamples) {
        _usedFallbackSamples = true;
        try {
          final fallback = await loader();
          if (!mounted || epoch != _testEpoch) return;
          if (fallback.isNotEmpty) {
            final retryServices = <CDNService>[
              for (final service in CDNService.values)
                if (_speedValues[service.index] == null) service,
            ];
            if (retryServices.isNotEmpty) {
              setState(() {
                _completedCount =
                    CDNService.values.length - retryServices.length;
                _sampleSourceNote = '当前流测速受限，已自动回退标准流重测...';
                for (final service in retryServices) {
                  _tokens[service.index] = CancelToken();
                  _cdnResList[service.index].value = '回退重测中...';
                }
              });
              await _testAllCdnServices(
                fallback,
                epoch: epoch,
                services: retryServices,
              );
              if (mounted && epoch == _testEpoch) {
                setState(() {
                  _sampleSourceNote = '当前流测速受限，已基于标准示例流完成测速';
                });
              }
            }
          }
        } catch (_) {}
      }
    } catch (e) {
      if (kDebugMode) debugPrint('CDN speed test failed: $e');
      if (!mounted || epoch != _testEpoch) return;
      final message = _formatSpeedTestError(e);
      for (final item in _cdnResList) {
        item.value = '样本获取失败: $message';
      }
    } finally {
      if (mounted && epoch == _testEpoch) {
        setState(() => _isTesting = false);
      }
    }
  }

  Future<void> _testAllCdnServices(
    List<BaseItem> sampleItems, {
    int? epoch,
    List<CDNService>? services,
  }) async {
    final activeEpoch = epoch ?? _testEpoch;
    final queue = List<CDNService>.from(services ?? CDNService.values);
    final maxWorkers = _serialMode ? 1 : 4;
    int cursor = 0;

    Future<void> runWorker() async {
      while (mounted && activeEpoch == _testEpoch) {
        if (cursor >= queue.length) break;
        final service = queue[cursor++];
        await _testSingleCdn(service, sampleItems, epoch: activeEpoch);
      }
    }

    await Future.wait(
      List.generate(maxWorkers, (_) => runWorker()),
    );
  }

  void _recordParsedSpeed(CDNService service, String result) {
    final match = RegExp(
      r'^([0-9]+(?:\.[0-9]+)?(?:[eE][+-]?[0-9]+)?)\s*MB/s',
    ).firstMatch(result);
    if (match != null) {
      final mbps = double.tryParse(match.group(1) ?? '');
      if (mbps != null) {
        _speedValues[service.index] = mbps;
        if (mbps > _fastestSpeed) {
          _fastestSpeed = mbps;
          _fastestService = service;
          _fastestLabel = '${service.desc} ($result)';
          if (mounted) setState(() {});
        }
      }
      return;
    }
    if (result.contains('耗时过短')) {
      // Sub-microsecond completion (e.g. local cache or instantaneous response)
      // has no finite MB/s reading; record a nominal positive score so
      // '选用最快' still surfaces if no finite MB/s candidate finishes later.
      const nominalSpeed = 0.0001;
      _speedValues[service.index] ??= nominalSpeed;
      if (_fastestService == null) {
        _fastestSpeed = nominalSpeed;
        _fastestService = service;
        _fastestLabel = '${service.desc} ($result)';
        if (mounted) setState(() {});
      }
    }
  }

  Future<void> _testSingleCdn(
    CDNService item,
    List<BaseItem> sampleItems, {
    int? epoch,
  }) async {
    final activeEpoch = epoch ?? _testEpoch;
    if (!mounted || activeEpoch != _testEpoch) return;
    final index = item.index;
    _cdnResList[index].value = '测速中...';
    try {
      final cdnUrls = <String>[
        for (final sample in sampleItems)
          ...getCdnSpeedTestUrls(sample.playUrls, item),
      ].toSet().toList(growable: false);
      if (cdnUrls.isEmpty) {
        if (mounted && activeEpoch == _testEpoch) {
          _cdnResList[index].value =
              item == CDNService.akamai ? '仅限原生 Akamai 节点可用' : '无可用测速地址';
        }
        return;
      }
      String? result;
      Object? lastError;
      final cdnWatch = Stopwatch()..start();
      for (int idx = 0; idx < cdnUrls.length; idx++) {
        if (!mounted || activeEpoch != _testEpoch) return;
        if (idx > 0 && cdnWatch.elapsedMilliseconds >= 6000) {
          break;
        }
        final cdnUrl = cdnUrls[idx];
        final hasMore = idx < cdnUrls.length - 1;
        try {
          result = await _measureDownloadSpeed(cdnUrl, index);
          break;
        } on DioException catch (error) {
          lastError = error;
          if (!hasMore || CancelToken.isCancel(error)) {
            rethrow;
          }
          // Rebuild token if aborted inside timeout/partial cancel so next candidate runs cleanly
          _tokens[index] ??= CancelToken();
        }
      }
      if (result == null) {
        Error.throwWithStackTrace(
          lastError ?? Exception('测速失败'),
          StackTrace.current,
        );
      }
      if (mounted && activeEpoch == _testEpoch) {
        _cdnResList[index].value = result;
        _recordParsedSpeed(item, result);
      }
    } catch (e) {
      if (activeEpoch == _testEpoch) {
        _handleSpeedTestError(e, index);
      }
    } finally {
      if (mounted && activeEpoch == _testEpoch) {
        setState(() => _completedCount++);
      }
    }
  }

  Future<String> _measureDownloadSpeed(String url, int index) async {
    final cancelToken = _tokens[index];
    try {
      return await _measureDownloadSpeedRequest(
        url,
        index,
        cancelToken,
        includeRange: true,
      );
    } on DioException catch (error) {
      if (!_isRangeRejected(error)) rethrow;
      // Some CDN edges reject Range requests even though the stream itself is
      // readable. Retry without Range; measureCdnByteStream still cancels the
      // transfer as soon as the 4 MiB sample is collected.
      return _measureDownloadSpeedRequest(
        url,
        index,
        cancelToken,
        includeRange: false,
      );
    }
  }

  Future<String> _measureDownloadSpeedRequest(
    String url,
    int index,
    CancelToken? cancelToken, {
    required bool includeRange,
  }) async {
    final uri = Uri.tryParse(url);
    final isAndroidSigned = uri?.queryParameters['platform'] == 'android';
    final response = await _dio.get<ResponseBody>(
      url,
      cancelToken: cancelToken,
      options: Options(
        responseType: ResponseType.stream,
        headers: {
          'user-agent': isAndroidSigned ? BrowserUa.mob : BrowserUa.pc,
          if (!isAndroidSigned) 'referer': HttpString.baseUrl,
          if (includeRange) 'range': 'bytes=0-${kCdnSpeedTestMaxBytes - 1}',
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

  Widget _buildSpeedHeader(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final total = CDNService.values.length;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: cs.surfaceContainerHighest.withValues(alpha: 0.55),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Icon(
                    _isTesting ? Icons.speed : Icons.network_check_rounded,
                    size: 16,
                    color: cs.primary,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      _isTesting
                          ? (_serialMode
                                ? '串行测速中 ($_completedCount/$total)'
                                : '并发测速中 ($_completedCount/$total)')
                          : (_cdnSpeedTest
                                ? '${_serialMode ? '串行' : '并发'}测速完成 ($_completedCount/$total)'
                                : '测速已关闭'),
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: cs.onSurface,
                      ),
                    ),
                  ),
                  Tooltip(
                    message: _serialMode
                        ? '当前：串行测速（低带宽更严谨），点击切换并发'
                        : '当前：并发测速（4路并行更快），点击切换串行',
                    child: TextButton(
                      style: TextButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                        minimumSize: const Size(0, 28),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      onPressed: () {
                        final next = !_serialMode;
                        setState(() => _serialMode = next);
                        GStorage.setting.put(
                          SettingBoxKey.cdnSpeedTestSerial,
                          next,
                        );
                        if (_cdnSpeedTest || _isTesting) {
                          _startSpeedTest();
                        }
                      },
                      child: Text(
                        _serialMode ? '串行' : '并发',
                        style: TextStyle(
                          fontSize: 12,
                          color: _serialMode ? cs.primary : cs.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ),
                  TextButton(
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      minimumSize: const Size(0, 28),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    onPressed: () {
                      if (!_cdnSpeedTest) {
                        setState(() => _cdnSpeedTest = true);
                      }
                      _startSpeedTest();
                    },
                    child: Text(_isTesting ? '重测' : '立即测速',
                        style: const TextStyle(fontSize: 12)),
                  ),
                ],
              ),
              if (_sampleSourceNote case final note?) ...[
                const SizedBox(height: 2),
                Text(
                  note,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11,
                    color: cs.onSurfaceVariant,
                  ),
                ),
              ],
              if (_fastestService != null && _fastestLabel != null) ...[
                const SizedBox(height: 4),
                InkWell(
                  borderRadius: BorderRadius.circular(8),
                  onTap: () => Navigator.of(context).pop(_fastestService),
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: cs.primaryContainer.withValues(alpha: 0.8),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.bolt_rounded,
                          size: 14,
                          color: cs.onPrimaryContainer,
                        ),
                        const SizedBox(width: 4),
                        Expanded(
                          child: Text(
                            '选用最快：$_fastestLabel',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              color: cs.onPrimaryContainer,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return SelectDialog<CDNService>(
      title: 'CDN 设置',
      header: _buildSpeedHeader(context),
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
