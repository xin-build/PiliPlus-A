import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:PiliPlus/ai_agent/models/agent_models.dart';
import 'package:dio/dio.dart';

/// 用户主动停止或取消当前生成回合异常
class AgentCancelledException implements Exception {
  final String message;
  const AgentCancelledException([this.message = '已停止生成']);

  @override
  String toString() => message;
}

/// 标准化协议与网络错误对象，用于精准识别重试/换Key/备用切换/超长压缩
class AgentHttpException implements Exception {
  final int? statusCode;
  final String body;
  final Map<String, String> headers;
  final String message;

  const AgentHttpException({
    this.statusCode,
    this.body = '',
    this.headers = const {},
    required this.message,
  });

  @override
  String toString() =>
      'AgentHttpException(${statusCode ?? 'no-status'}): $message${body.isNotEmpty ? ' | ${_clip(body, 220)}' : ''}';

  static String _clip(String s, int max) =>
      s.length <= max ? s : '${s.substring(0, max)}...';
}

class ClassifiedAgentError {
  final AgentErrorKind kind;
  final int? statusCode;
  final Duration? retryAfter;
  final Duration cooldownDuration;
  final String reason;

  const ClassifiedAgentError({
    required this.kind,
    this.statusCode,
    this.retryAfter,
    this.cooldownDuration = const Duration(minutes: 2),
    required this.reason,
  });
}

/// 融合 Hermes error_classifier + OpenCode retry 逻辑的 20+ 模式分类器
abstract final class AgentErrorClassifier {
  static final _overflowPatterns = [
    'maximum context length',
    'context_length_exceeded',
    'context length',
    'too many tokens',
    'prompt is too long',
    'input length',
    'exceeds the context window',
    'reduce the length',
    'token limit exceeded',
    'tokens exceed',
  ];

  static final _billingPatterns = [
    'insufficient_quota',
    'insufficient quota',
    'exceeded your current quota',
    'billing',
    'credit balance',
    'out of credits',
    'payment required',
  ];

  static final _authPatterns = [
    'invalid_api_key',
    'incorrect api key',
    'invalid x-api-key',
    'authentication_error',
    'unauthorized',
    'invalid token',
    'token expired',
  ];

  static final _modelOrCapPatterns = [
    'model_not_found',
    'does not exist',
    'unknown model',
    'unsupported',
    'not supported',
    'image_url',
    'multimodal',
    'vision is not enabled',
    'does not support function',
    'tool calling is not supported',
  ];

  static Duration? parseRetryAfter(Map<String, String> headers) {
    final normalized = <String, String>{};
    for (final entry in headers.entries) {
      normalized[entry.key.toLowerCase()] = entry.value.trim();
    }
    final msRaw = normalized['retry-after-ms'];
    if (msRaw != null) {
      final ms = double.tryParse(msRaw);
      if (ms != null && ms > 0) {
        return Duration(milliseconds: ms.ceil().clamp(100, 60000));
      }
    }
    final raRaw = normalized['retry-after'];
    if (raRaw != null && raRaw.isNotEmpty) {
      final secs = double.tryParse(raRaw);
      if (secs != null && secs > 0) {
        return Duration(milliseconds: (secs * 1000).ceil().clamp(200, 60000));
      }
      try {
        final dt = HttpDate.parse(raRaw);
        final diff = dt.difference(DateTime.now().toUtc());
        if (diff.inMilliseconds > 0) {
          return Duration(
            milliseconds: diff.inMilliseconds.clamp(200, 60000),
          );
        }
      } catch (_) {}
    }
    return null;
  }

  static ClassifiedAgentError classify(Object error) {
    if (error is DioException) {
      final status = error.response?.statusCode;
      final body = error.response?.data?.toString() ?? error.message ?? '';
      final hdrs = <String, String>{};
      error.response?.headers.forEach((k, v) {
        if (v.isNotEmpty) hdrs[k] = v.join(',');
      });
      if (error.type == DioExceptionType.connectionTimeout ||
          error.type == DioExceptionType.receiveTimeout ||
          error.type == DioExceptionType.sendTimeout ||
          error.type == DioExceptionType.connectionError) {
        return ClassifiedAgentError(
          kind: AgentErrorKind.transientRetry,
          statusCode: status,
          cooldownDuration: const Duration(seconds: 45),
          reason: '网络超时或连接中断 (${error.type.name})',
        );
      }
      return classify(
        AgentHttpException(
          statusCode: status,
          body: body,
          headers: hdrs,
          message: error.message ?? 'Dio 请求失败',
        ),
      );
    }

    if (error is TimeoutException ||
        error is SocketException ||
        error is HandshakeException ||
        error is HttpException) {
      return ClassifiedAgentError(
        kind: AgentErrorKind.transientRetry,
        cooldownDuration: const Duration(seconds: 45),
        reason: '传输层异常: $error',
      );
    }

    if (error is FormatException || error is ArgumentError) {
      return ClassifiedAgentError(
        kind: AgentErrorKind.fatalConfig,
        cooldownDuration: const Duration(minutes: 5),
        reason: '配置参数错误: $error',
      );
    }

    int? status;
    var lower = error.toString().toLowerCase();
    var headers = const <String, String>{};
    if (error is AgentHttpException) {
      status = error.statusCode;
      lower = '${error.message}\n${error.body}'.toLowerCase();
      headers = error.headers;
    }

    final retryAfter = parseRetryAfter(headers);

    if (_overflowPatterns.any(lower.contains)) {
      return ClassifiedAgentError(
        kind: AgentErrorKind.contextOverflow,
        statusCode: status,
        cooldownDuration: Duration.zero,
        reason: '上下文 Token 超限，需要自动压缩',
      );
    }

    if (status == 402 || _billingPatterns.any(lower.contains)) {
      return ClassifiedAgentError(
        kind: AgentErrorKind.rotateKey,
        statusCode: status ?? 402,
        cooldownDuration: const Duration(minutes: 5),
        reason: '额度耗尽或账户欠费 (${status ?? 402})',
      );
    }

    if (status == 401 || status == 403 || _authPatterns.any(lower.contains)) {
      return ClassifiedAgentError(
        kind: AgentErrorKind.rotateKey,
        statusCode: status ?? 401,
        cooldownDuration: const Duration(minutes: 4),
        reason: '密钥认证失败或权限不足 (${status ?? 401})',
      );
    }

    if (status == 404 ||
        (status == 400 && _modelOrCapPatterns.any(lower.contains)) ||
        _modelOrCapPatterns.any(lower.contains)) {
      return ClassifiedAgentError(
        kind: AgentErrorKind.failover,
        statusCode: status ?? 400,
        cooldownDuration: const Duration(minutes: 3),
        reason: '模型不存在或不支持当前能力 (${status ?? 'cap'})',
      );
    }

    if (status == 429 ||
        status == 529 ||
        lower.contains('rate_limit') ||
        lower.contains('too many requests') ||
        lower.contains('overloaded')) {
      return ClassifiedAgentError(
        kind: AgentErrorKind.transientRetry,
        statusCode: status ?? 429,
        retryAfter: retryAfter,
        cooldownDuration: retryAfter ?? const Duration(seconds: 40),
        reason: '请求限流或上游繁忙 (${status ?? 429})',
      );
    }

    if (status != null && (status >= 500 || status == 408)) {
      return ClassifiedAgentError(
        kind: AgentErrorKind.transientRetry,
        statusCode: status,
        retryAfter: retryAfter,
        cooldownDuration: const Duration(seconds: 35),
        reason: '上游服务端异常 (HTTP $status)',
      );
    }

    if (status != null && status >= 400 && status < 500) {
      return ClassifiedAgentError(
        kind: AgentErrorKind.failover,
        statusCode: status,
        cooldownDuration: const Duration(minutes: 2),
        reason: '客户端请求被上游拒绝 (HTTP $status)',
      );
    }

    return ClassifiedAgentError(
      kind: AgentErrorKind.transientRetry,
      statusCode: status,
      retryAfter: retryAfter,
      cooldownDuration: const Duration(seconds: 30),
      reason: error.toString(),
    );
  }
}

/// 单渠道多 Key LRU + 冷却轮换池
class LruKeyPool {
  final Map<String, int> _cursor = {};
  final Map<String, DateTime> _keyCooldowns = {};

  ({int index, String key})? pickKey(AgentChannel channel) {
    if (channel.kind == AgentChannelKind.agyAcp) {
      return const (index: 0, key: '');
    }
    if (channel.apiKeys.isEmpty) return null;
    final n = channel.apiKeys.length;
    final start = (_cursor[channel.id] ?? 0) % n;
    final now = DateTime.now();

    for (int offset = 0; offset < n; offset++) {
      final idx = (start + offset) % n;
      final cd = _keyCooldowns['${channel.id}#$idx'];
      if (cd == null || !now.isBefore(cd)) {
        _cursor[channel.id] = (idx + 1) % n;
        return (index: idx, key: channel.apiKeys[idx]);
      }
    }

    // 所有 Key 都在冷却中：选取最早解冻的 Key
    int bestIdx = start;
    DateTime bestTime = DateTime.fromMillisecondsSinceEpoch(1 << 50);
    for (int i = 0; i < n; i++) {
      final t = _keyCooldowns['${channel.id}#$i'] ?? now;
      if (t.isBefore(bestTime)) {
        bestTime = t;
        bestIdx = i;
      }
    }
    return (index: bestIdx, key: channel.apiKeys[bestIdx]);
  }

  void markKeyFailed(String channelId, int keyIndex, Duration cooldown) {
    _keyCooldowns['$channelId#$keyIndex'] = DateTime.now().add(cooldown);
  }

  void markKeyHealthy(String channelId, int keyIndex) {
    _keyCooldowns.remove('$channelId#$keyIndex');
  }

  bool hasAlternativeHealthyKey(AgentChannel channel, int failedIndex) {
    final now = DateTime.now();
    for (int i = 0; i < channel.apiKeys.length; i++) {
      if (i == failedIndex) continue;
      final cd = _keyCooldowns['${channel.id}#$i'];
      if (cd == null || !now.isBefore(cd)) return true;
    }
    return false;
  }
}

/// 路由级冷却状态追踪器
class CooldownTracker {
  final Map<String, DateTime> _until = {};
  final Map<String, int> _failures = {};

  bool isCoolingDown(String routeKey) {
    final dt = _until[routeKey];
    if (dt == null) return false;
    if (!DateTime.now().isBefore(dt)) {
      _until.remove(routeKey);
      return false;
    }
    return true;
  }

  DateTime? cooldownExpiry(String routeKey) => _until[routeKey];

  int failureCount(String routeKey) => _failures[routeKey] ?? 0;

  void recordFailure(String routeKey, Duration baseCooldown) {
    final n = (_failures[routeKey] ?? 0) + 1;
    _failures[routeKey] = n;
    final multiplier = min(4, n);
    _until[routeKey] = DateTime.now().add(baseCooldown * multiplier);
  }

  void recordSuccess(String routeKey) {
    _until.remove(routeKey);
    _failures.remove(routeKey);
  }

  void resetAll() {
    _until.clear();
    _failures.clear();
  }
}

/// Decorrelated Jitter 指数退避重试执行器
class AgentRetryExecutor {
  static final Random _rng = Random();

  static Duration computeDelay({
    required int attempt,
    Duration base = const Duration(milliseconds: 800),
    Duration cap = const Duration(seconds: 12),
    Duration? retryAfter,
  }) {
    if (retryAfter != null && retryAfter > Duration.zero) {
      return Duration(
        milliseconds: min(retryAfter.inMilliseconds, cap.inMilliseconds),
      );
    }
    final expMs = base.inMilliseconds * pow(2, attempt).toDouble();
    final jitterFactor = 0.65 + _rng.nextDouble() * 0.7;
    final ms = (expMs * jitterFactor).round().clamp(200, cap.inMilliseconds);
    return Duration(milliseconds: ms);
  }
}

/// 多渠道多备用无缝 Failover 路由器
class ProviderFailoverRouter {
  final LruKeyPool keyPool;
  final CooldownTracker cooldownTracker;
  final Future<void> Function(Duration) sleep;

  ProviderFailoverRouter({
    LruKeyPool? keyPool,
    CooldownTracker? cooldownTracker,
    Future<void> Function(Duration)? sleep,
  })  : keyPool = keyPool ?? LruKeyPool(),
        cooldownTracker = cooldownTracker ?? CooldownTracker(),
        sleep = sleep ?? Future<void>.delayed;

  Future<({
    T result,
    AgentChannel channel,
    AgentModelProfile model,
    List<AgentRouteFailure> failures,
  })> executeWithFailover<T>({
    required List<AgentChannel> channels,
    required AgentRoutingPolicy policy,
    AgentRouteTarget? overridePrimary,
    required Future<T> Function(
      AgentChannel channel,
      AgentModelProfile model,
      String apiKey,
    ) invoke,
    Future<bool> Function()? onContextOverflow,
    void Function(AgentTurnEvent event)? onEvent,
    bool Function(AgentModelProfile model)? routeFilter,
    bool Function()? isCancelled,
  }) async {
    if (isCancelled?.call() == true) {
      throw const AgentCancelledException();
    }
    final chain = policy.orderedChain(overridePrimary: overridePrimary);
    final channelMap = {for (final c in channels) c.id: c};

    final resolved = <({
      AgentChannel channel,
      AgentModelProfile model,
      AgentRouteTarget target,
    })>[];

    for (final target in chain) {
      final ch = channelMap[target.channelId];
      if (ch == null || !ch.enabled) continue;
      final model = ch.findModel(target.modelId) ??
          AgentModelProfile(modelId: target.modelId);
      if (routeFilter != null && !routeFilter(model)) continue;
      resolved.add((channel: ch, model: model, target: target));
    }

    if (resolved.isEmpty) {
      throw const AgentHttpException(
        message: '未找到可用且已启用的 AI 渠道与模型配置，请先在「渠道与备用矩阵」中配置。',
      );
    }

    // 若存在非冷却中的节点，优先执行非冷却节点，避免死等已熔断节点；全部冷却时按冷却到期先后兜底重探
    final healthy = resolved
        .where((r) => !cooldownTracker.isCoolingDown(r.target.routeKey))
        .toList();
    final cooling = resolved
        .where((r) => cooldownTracker.isCoolingDown(r.target.routeKey))
        .toList()
      ..sort((a, b) {
        final ea = cooldownTracker.cooldownExpiry(a.target.routeKey) ??
            DateTime.now();
        final eb = cooldownTracker.cooldownExpiry(b.target.routeKey) ??
            DateTime.now();
        return ea.compareTo(eb);
      });
    final executionOrder = [...healthy, ...cooling];

    final failures = <AgentRouteFailure>[];
    var overflowRecoveredOnce = false;

    for (int routeIdx = 0; routeIdx < executionOrder.length; routeIdx++) {
      if (isCancelled?.call() == true) {
        throw const AgentCancelledException();
      }
      final node = executionOrder[routeIdx];
      final ch = node.channel;
      final model = node.model;

      if (routeIdx > 0) {
        onEvent?.call(
          AgentTurnEvent(
            kind: AgentTurnEventKind.failover,
            message:
                '自动切换至备用链路：${ch.name} / ${model.effectiveName}',
            payload: {
              'channelId': ch.id,
              'modelId': model.modelId,
              'routeIndex': routeIdx,
            },
          ),
        );
      }

      int keySwitchesLeft = max(0, ch.apiKeys.length - 1);
      int retriesLeft = policy.maxRetriesPerRoute;
      int attempt = 0;

      while (true) {
        if (isCancelled?.call() == true) {
          throw const AgentCancelledException();
        }
        final picked = keyPool.pickKey(ch);
        if (picked == null) {
          failures.add(
            AgentRouteFailure(
              channelId: ch.id,
              channelName: ch.name,
              modelId: model.modelId,
              kind: AgentErrorKind.fatalConfig,
              message: '该渠道未配置 API Key',
              timestampMs: DateTime.now().millisecondsSinceEpoch,
            ),
          );
          break;
        }

        try {
          final result = await invoke(ch, model, picked.key);
          if (isCancelled?.call() == true) {
            throw const AgentCancelledException();
          }
          keyPool.markKeyHealthy(ch.id, picked.index);
          cooldownTracker.recordSuccess(node.target.routeKey);
          return (
            result: result,
            channel: ch,
            model: model,
            failures: failures,
          );
        } catch (err) {
          if (err is AgentCancelledException || isCancelled?.call() == true) {
            throw const AgentCancelledException();
          }
          final classified = AgentErrorClassifier.classify(err);

          if (classified.kind == AgentErrorKind.contextOverflow &&
              onContextOverflow != null &&
              !overflowRecoveredOnce) {
            overflowRecoveredOnce = true;
            onEvent?.call(
              const AgentTurnEvent(
                kind: AgentTurnEventKind.compaction,
                message: '检测到上下文超限，正在执行紧急自动压缩并重试当前模型...',
              ),
            );
            final compacted = await onContextOverflow();
            if (compacted) {
              continue;
            }
          }

          failures.add(
            AgentRouteFailure(
              channelId: ch.id,
              channelName: ch.name,
              modelId: model.modelId,
              kind: classified.kind,
              statusCode: classified.statusCode,
              message: classified.reason,
              retryAfter: classified.retryAfter,
              timestampMs: DateTime.now().millisecondsSinceEpoch,
            ),
          );

          if (classified.kind == AgentErrorKind.rotateKey) {
            keyPool.markKeyFailed(
              ch.id,
              picked.index,
              classified.cooldownDuration,
            );
            if (keySwitchesLeft > 0 &&
                keyPool.hasAlternativeHealthyKey(ch, picked.index)) {
              keySwitchesLeft--;
              onEvent?.call(
                AgentTurnEvent(
                  kind: AgentTurnEventKind.retry,
                  message: '${ch.name} 当前 Key 异常(${classified.reason})，正轮换下一个 Key...',
                ),
              );
              continue;
            }
            cooldownTracker.recordFailure(
              node.target.routeKey,
              classified.cooldownDuration,
            );
            break;
          }

          if (classified.kind == AgentErrorKind.transientRetry &&
              retriesLeft > 0) {
            retriesLeft--;
            final delay = AgentRetryExecutor.computeDelay(
              attempt: attempt++,
              retryAfter: classified.retryAfter,
            );
            onEvent?.call(
              AgentTurnEvent(
                kind: AgentTurnEventKind.retry,
                message:
                    '${ch.name}/${model.modelId} ${classified.reason}，${delay.inMilliseconds}ms 后重连 (${attempt}/${policy.maxRetriesPerRoute})...',
              ),
            );
            await sleep(delay);
            // 若有多把 Key 且遭遇 429，重连时也尝试轮换备用 Key
            if (classified.statusCode == 429 && ch.apiKeys.length > 1) {
              keyPool.markKeyFailed(
                ch.id,
                picked.index,
                const Duration(seconds: 25),
              );
            }
            continue;
          }

          // 重试耗尽或明确 failover 错误 -> 记入冷却并跳至下一个备用链路
          cooldownTracker.recordFailure(
            node.target.routeKey,
            classified.cooldownDuration,
          );
          break;
        }
      }
    }

    final summary = failures.map((e) => e.toString()).join('\n');
    throw AgentHttpException(
      message: '主链路及全部 ${executionOrder.length} 个备用节点均调用失败：\n$summary',
    );
  }
}
