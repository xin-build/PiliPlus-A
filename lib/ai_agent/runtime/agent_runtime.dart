import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:PiliPlus/ai_agent/backends/openai_backend.dart';
import 'package:PiliPlus/ai_agent/backends/provider_client.dart';
import 'package:PiliPlus/ai_agent/container/debian_container_service.dart';
import 'package:PiliPlus/ai_agent/core/context_compactor.dart';
import 'package:PiliPlus/ai_agent/core/error_and_failover.dart';
import 'package:PiliPlus/ai_agent/mcp/mcp_client.dart';
import 'package:PiliPlus/ai_agent/models/agent_models.dart';
import 'package:PiliPlus/ai_agent/prompts/agent_prompts.dart';
import 'package:PiliPlus/ai_agent/proxy/agent_proxy_service.dart';
import 'package:PiliPlus/ai_agent/skills/skill_registry.dart';
import 'package:PiliPlus/ai_agent/tools/bili_agent_tools.dart';
import 'package:PiliPlus/ai_agent/video/video_inspector.dart';
import 'package:PiliPlus/grpc/im.dart';
import 'package:PiliPlus/http/creator.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/http/msg.dart';
import 'package:PiliPlus/http/video.dart';
import 'package:PiliPlus/plugin/pl_player/controller.dart';
import 'package:PiliPlus/services/msg_notice_service.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/id_utils.dart';
import 'package:PiliPlus/utils/path_utils.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:collection/collection.dart';
import 'package:get/get.dart';
import 'package:hive_ce/hive.dart';
import 'package:path/path.dart' as p;

typedef HighRiskConfirmCallback = Future<bool> Function(
  String toolName,
  String summary,
);

/// 幂等防重复事件账本（防止自主接管/多线程回复对同一条评论或私信重发，禁止自环回自己）
class ProcessedEventLedger {
  final Box<dynamic>? _box;
  final LinkedHashSet<String> _keys = LinkedHashSet<String>();
  final int maxEntries;

  ProcessedEventLedger([this._box, this.maxEntries = 4000]) {
    _load();
  }

  void _load() {
    final raw = _box?.get('processed_event_keys');
    if (raw is List) {
      _keys.addAll(raw.map((e) => '$e'));
    }
  }

  bool isProcessed(String key) => key.isNotEmpty && _keys.contains(key);

  void markProcessed(String key) {
    if (key.trim().isEmpty) return;
    _keys.remove(key);
    _keys.add(key);
    while (_keys.length > maxEntries) {
      _keys.remove(_keys.first);
    }
    _box?.put('processed_event_keys', _keys.toList());
  }

  int get count => _keys.length;

  void clear() {
    _keys.clear();
    _box?.delete('processed_event_keys');
  }
}

/// 自主接管安全治理器（滑动小时限频 + 最小人性化延迟 + 审计落盘）
class AutonomousGovernor {
  final ProcessedEventLedger ledger;
  final List<DateTime> _recentWrites = [];
  DateTime? _lastWriteAt;
  Completer<void>? _writeLock;

  AutonomousGovernor({required this.ledger});

  int get hourlyWritesUsed {
    final now = DateTime.now();
    _recentWrites.removeWhere((t) => now.difference(t).inHours >= 1);
    return _recentWrites.length;
  }

  Future<({bool allowed, String? reason})> guardAndThrottle({
    required AutonomousConfig config,
    required String toolName,
    required String dedupKey,
    required String summary,
    required bool isHighRisk,
    required bool isAutonomousContext,
    HighRiskConfirmCallback? confirmHighRisk,
  }) async {
    if (ledger.isProcessed(dedupKey)) {
      return (allowed: false, reason: '事件 $dedupKey 已处理过，自动幂等跳过');
    }

    if (isHighRisk &&
        config.safetyMode == TakeoverSafetyMode.cautiousConfirmHighRisk) {
      if (isAutonomousContext) {
        return (
          allowed: false,
          reason:
              '当前处于「稳健接管」模式，后台无人值守已拦截高危操作「$summary」（可在控制台切换为完全自主放行）',
        );
      }
      if (confirmHighRisk != null) {
        final ok = await confirmHighRisk(toolName, summary);
        if (!ok) {
          return (allowed: false, reason: '用户取消了高危操作确认');
        }
      }
    }

    // 串行排号以保证并发 Worker 之间的写入节流安全
    while (_writeLock != null) {
      await _writeLock!.future;
    }
    final lock = Completer<void>();
    _writeLock = lock;
    try {
      final now = DateTime.now();
      _recentWrites.removeWhere((t) => now.difference(t).inHours >= 1);
      if (_recentWrites.length >= config.maxActionsPerHour) {
        return (
          allowed: false,
          reason:
              '已触发每小时最大写入安全上限 (${config.maxActionsPerHour} 次/小时)，保护账号防风控',
        );
      }

      if (_lastWriteAt != null) {
        final gapMs = config.minWriteGapSeconds * 1000;
        final elapsed = now.difference(_lastWriteAt!).inMilliseconds;
        if (elapsed < gapMs) {
          await Future<void>.delayed(Duration(milliseconds: gapMs - elapsed));
        }
      }
      final doneAt = DateTime.now();
      _lastWriteAt = doneAt;
      _recentWrites.add(doneAt);
      ledger.markProcessed(dedupKey);
      return const (allowed: true, reason: null);
    } finally {
      _writeLock = null;
      lock.complete();
    }
  }

  static bool isWithinQuietHours(AutonomousConfig config, DateTime now) {
    final s = config.quietHoursStartHour;
    final e = config.quietHoursEndHour;
    if (s == null || e == null) return false;
    final h = now.hour;
    if (s <= e) return h >= s && h < e;
    return h >= s || h < e;
  }
}

/// 核心 ReAct + Failover + Auto-Compaction + Visual-Eye 多模态引擎
class AgentRuntime {
  final AgentProviderClient providerClient;
  final ContextCompactor compactor;
  final BiliAgentTools tools;
  final SkillRegistry skillRegistry;
  final AgentMemoryStore memoryStore;
  final AutonomousGovernor governor;

  final List<AgentChannel> Function() getChannels;
  final AgentRoutingPolicy Function() getPolicy;
  final AutonomousConfig Function() getConfig;
  final void Function(AgentAuditEntry entry) onAudit;
  final List<AgentAuditEntry> Function({int limit})? getAuditLogs;
  final Future<String> Function({
    required String task,
    required String role,
    String? modelTier,
    bool allowWrite,
    bool background,
    int depth,
  })? onSpawnSubagent;
  final Future<String> Function(String id)? onCheckSubagent;
  final Future<String> Function({
    required List<String> sources,
    int maxItems,
    int concurrency,
    String extraInstruction,
  })? onDispatchBurst;
  final Future<String?> Function(
    String toolName,
    Map<String, dynamic> arguments,
    String source,
  )? onSandboxIntercept;
  final void Function(AgentUsageRecord record)? onUsage;
  final void Function(List<AgentPlanStep> steps)? onUpdatePlan;
  final Future<String> Function(Map<String, dynamic> args)? manageSchedule;
  final Future<String> Function(Map<String, dynamic> args)? manageCustomSkill;

  AgentRuntime({
    required this.providerClient,
    required this.compactor,
    required this.tools,
    required this.skillRegistry,
    required this.memoryStore,
    required this.governor,
    required this.getChannels,
    required this.getPolicy,
    required this.getConfig,
    required this.onAudit,
    this.getAuditLogs,
    this.onSpawnSubagent,
    this.onCheckSubagent,
    this.onDispatchBurst,
    this.onSandboxIntercept,
    this.onUsage,
    this.onUpdatePlan,
    this.manageSchedule,
    this.manageCustomSkill,
  });

  Future<({
    List<AgentMessage> updatedMessages,
    String finalText,
    int? lastPromptTokens,
    bool compacted,
  })> runConversationTurn({
    required List<AgentMessage> historyMessages,
    required String systemPrompt,
    required bool allowWrite,
    required bool allowSubagent,
    required bool allowBurst,
    required bool isAutonomousContext,
    int currentDepth = 0,
    int maxSteps = 24,
    AgentRouteTarget? overridePrimary,
    HighRiskConfirmCallback? confirmHighRisk,
    void Function(AgentTurnEvent event)? onEvent,
    bool Function()? isCancelled,
    String usageSource = 'chat',
    String sessionId = '',
  }) async {
    final turnStopwatch = Stopwatch()..start();
    int totalPromptTok = 0;
    int totalCompletionTok = 0;
    int totalCachedTok = 0;
    int totalToolCalls = 0;
    String? lastChannelId;
    String? lastChannelName;
    String? lastModelId;
    final working = <AgentMessage>[
      AgentMessage(
        id: 'sys_${DateTime.now().microsecondsSinceEpoch}',
        role: AgentMessageRole.system,
        createdAtMs: DateTime.now().millisecondsSinceEpoch,
        parts: [AgentMessagePart.text(systemPrompt)],
      ),
      ...historyMessages.where((m) => m.role != AgentMessageRole.system),
    ];

    int? lastPromptTokens;
    bool compactedAny = false;
    final schemas = tools.getSchemas(
      allowWrite: allowWrite,
      allowSubagent: allowSubagent && currentDepth < 2,
      allowBurst: allowBurst && currentDepth == 0,
      includeMcp: currentDepth == 0,
    );

    final callbacks = AgentToolRuntimeCallbacks(
      useSkill: (name) async {
        final s = skillRegistry.findByName(name);
        if (s == null) {
          return jsonEncode({
            'error': '未找到 Skill: $name',
            'available': skillRegistry.skills.map((e) => e.name).toList(),
          });
        }
        return jsonEncode({
          'name': s.name,
          'description': s.description,
          'instructions': s.content,
        });
      },
      memoryRead: (key) async {
        if (key == null || key.trim().isEmpty) {
          return jsonEncode(
            memoryStore.listAll().take(20).map((e) => e.toJson()).toList(),
          );
        }
        final item = memoryStore.read(key);
        return jsonEncode(item?.toJson() ?? {'found': false, 'key': key});
      },
      memoryWrite: (key, value, tags) async {
        memoryStore.write(key: key, value: value, tags: tags);
        onAudit(
          AgentAuditEntry(
            id: 'mem_${DateTime.now().microsecondsSinceEpoch}',
            timestampMs: DateTime.now().millisecondsSinceEpoch,
            category: 'tool',
            action: 'memory_write',
            summary: '记忆更新: $key',
            detail: value,
          ),
        );
        return jsonEncode({'saved': true, 'key': key});
      },
      memorySearch: (query) async {
        return jsonEncode(
          memoryStore.search(query).map((e) => e.toJson()).toList(),
        );
      },
      spawnSubagent: ({
        required String task,
        required String role,
        String? modelTier,
        bool allowWrite = false,
        bool background = false,
      }) async {
        if (onSpawnSubagent == null) {
          return jsonEncode({'error': '子代理调度器不可用'});
        }
        return await onSpawnSubagent!(
          task: task,
          role: role,
          modelTier: modelTier,
          allowWrite: allowWrite,
          background: background,
          depth: currentDepth + 1,
        );
      },
      checkSubagent: (id) async {
        if (onCheckSubagent == null) {
          return jsonEncode({'error': '子代理状态查询不可用'});
        }
        return await onCheckSubagent!(id);
      },
      dispatchBurstReplies: ({
        required List<String> sources,
        int maxItems = 40,
        int concurrency = 4,
        String extraInstruction = '',
      }) async {
        if (onDispatchBurst == null) {
          return jsonEncode({'error': '并发回复池不可用'});
        }
        return await onDispatchBurst!(
          sources: sources,
          maxItems: maxItems,
          concurrency: concurrency,
          extraInstruction: extraInstruction,
        );
      },
      guardWriteAction: ({
        required String toolName,
        required String dedupKey,
        required String summary,
        bool isHighRisk = false,
      }) {
        return governor.guardAndThrottle(
          config: getConfig(),
          toolName: toolName,
          dedupKey: dedupKey,
          summary: summary,
          isHighRisk: isHighRisk,
          isAutonomousContext: isAutonomousContext,
          confirmHighRisk: confirmHighRisk,
        );
      },
      onSandboxIntercept: onSandboxIntercept == null
          ? null
          : (toolName, args) => onSandboxIntercept!(toolName, args, usageSource),
      recordAudit: ({
        required String action,
        required String summary,
        String? targetId,
        bool success = true,
        String? detail,
      }) {
        onAudit(
          AgentAuditEntry(
            id: 'act_${DateTime.now().microsecondsSinceEpoch}',
            timestampMs: DateTime.now().millisecondsSinceEpoch,
            category: isAutonomousContext ? 'autonomous' : 'tool',
            action: action,
            summary: summary,
            targetId: targetId,
            success: success,
            detail: detail,
          ),
        );
      },
      isEventProcessed: governor.ledger.isProcessed,
      checkAutonomousPolicy: (policyKind, summary) async {
        if (!isAutonomousContext) {
          return const (allowed: true, reason: null);
        }
        final cfg = getConfig();
        final ({bool allowed, String? reason}) res = switch (policyKind) {
          'surf_main_comment' => cfg.heartbeatAllowSurfComment
              ? const (allowed: true, reason: null)
              : const (
                  allowed: false,
                  reason:
                      '当前未开启「心跳冲浪主动发主评论」，系统已安全拦截；可改为看片点赞/沉淀记忆，或由用户在「自主接管」控制台开启。',
                ),
          'third_party_reply' => cfg.heartbeatAllowThirdPartyReply
              ? const (allowed: true, reason: null)
              : const (
                  allowed: false,
                  reason:
                      '当前未开启「自动回复第三方视频楼中楼」，系统已安全拦截，避免后台替主人在别人视频区擅自接话。',
                ),
          'publish_dynamic' => cfg.heartbeatAllowPublishDynamic
              ? const (allowed: true, reason: null)
              : const (
                  allowed: false,
                  reason:
                      '当前未开启「心跳巡检主动发动态」，系统已安全拦截；如需自动发动态请在「自主接管」控制台开启。',
                ),
          _ => const (allowed: true, reason: null),
        };
        if (!res.allowed) {
          onAudit(
            AgentAuditEntry(
              id: 'pol_${DateTime.now().microsecondsSinceEpoch}',
              timestampMs: DateTime.now().millisecondsSinceEpoch,
              category: 'autonomous',
              action: 'policy_block_$policyKind',
              summary: '策略护栏已拦截越界写操作：$summary',
              success: true,
              detail: res.reason,
            ),
          );
        }
        return res;
      },
      getAuditLogs: getAuditLogs,
      onUpdatePlan: onUpdatePlan,
      manageSchedule: manageSchedule,
      manageCustomSkill: manageCustomSkill,
    );

    String finalText = '';
    final lastUserMsg = working.lastWhereOrNull(
      (m) => m.role == AgentMessageRole.user && m.plainText.trim().isNotEmpty,
    );
    final rawTaskTitle = lastUserMsg?.plainText.trim().replaceAll('\n', ' ') ?? '';
    final taskTitle = rawTaskTitle.length > 36
        ? '${rawTaskTitle.substring(0, 36)}...'
        : rawTaskTitle;
    bool turnSuccess = false;

    try {
      for (int step = 0; step < maxSteps; step++) {
        if (isCancelled?.call() == true) {
          throw const AgentCancelledException();
        }
        final channels = getChannels();
        final policy = getPolicy();
        final cfg = getConfig();
        final targetNode = _resolveExpectedModel(
          channels,
          policy,
          overridePrimary,
        );
        lastChannelId ??= overridePrimary?.channelId ?? policy.primaryRoute?.channelId;
        lastModelId ??= overridePrimary?.modelId ?? policy.primaryRoute?.modelId;

        final cmpRes = await compactor.compactIfNeeded(
          messages: working,
          contextWindow: targetNode.contextWindow,
          outputReserve: targetNode.maxOutputTokens,
          thresholdRatio: cfg.compactionThreshold,
          keepRecentMessages: cfg.keepRecentMessages,
          toolTrimLength: cfg.toolTrimLength,
          summarizer: (slice, prev) => _runCompactionSummarizer(
            slice: slice,
            prevCheckpoint: prev,
            channels: channels,
            policy: policy,
            sessionId: sessionId,
          ),
        );
        if (cmpRes.wasCompacted) {
          compactedAny = true;
          working
            ..clear()
            ..addAll(cmpRes.messages);
          lastPromptTokens = null;
          onEvent?.call(
            AgentTurnEvent(
              kind: AgentTurnEventKind.compaction,
              message:
                  '上下文自动压缩完成 (${cmpRes.beforeTokens} -> ${cmpRes.afterTokens} tokens)',
              payload: {
                'beforeTokens': cmpRes.beforeTokens,
                'afterTokens': cmpRes.afterTokens,
              },
            ),
          );
          onAudit(
            AgentAuditEntry(
              id: 'cmp_${DateTime.now().microsecondsSinceEpoch}',
              timestampMs: DateTime.now().millisecondsSinceEpoch,
              category: 'compaction',
              action: 'auto_compact',
              summary:
                  '上下文自动压缩 ${cmpRes.beforeTokens} -> ${cmpRes.afterTokens} tokens',
            ),
          );
        }

        if (isCancelled?.call() == true) {
          throw const AgentCancelledException();
        }

        // 若待发送上下文含图片但当前首选模型不支持 Vision，激活“视觉眼子代理”无损转述画面再送纯文本主模型
        final preparedMessages = await _prepareMessagesWithVisionEyeIfNeeded(
          messages: working,
          channels: channels,
          policy: policy,
          expectedModel: targetNode,
          onEvent: onEvent,
        );

        if (step > 0) {
          onEvent?.call(
            AgentTurnEvent(
              kind: AgentTurnEventKind.status,
              message: '第 ${step + 1} 步推理中...',
              payload: const {'resetStreamText': true},
            ),
          );
        }

        final llmOutcome = await providerClient.chat(
          channels: channels,
          policy: policy,
          overridePrimary: overridePrimary,
          messages: preparedMessages,
          tools: schemas,
          onEvent: onEvent,
          isCancelled: isCancelled,
          onContextOverflow: () async {
            final forced = await compactor.compactIfNeeded(
              messages: working,
              contextWindow: targetNode.contextWindow,
              outputReserve: targetNode.maxOutputTokens,
              thresholdRatio: cfg.compactionThreshold,
              keepRecentMessages: 4,
              toolTrimLength: 900,
              force: true,
              summarizer: (slice, prev) => _runCompactionSummarizer(
                slice: slice,
                prevCheckpoint: prev,
                channels: channels,
                policy: policy,
                sessionId: sessionId,
              ),
            );
            if (forced.wasCompacted) {
              compactedAny = true;
              working
                ..clear()
                ..addAll(forced.messages);
              lastPromptTokens = null;
              return true;
            }
            return false;
          },
        );

        if (llmOutcome.failures.isNotEmpty) {
          onAudit(
            AgentAuditEntry(
              id: 'fo_${DateTime.now().microsecondsSinceEpoch}',
              timestampMs: DateTime.now().millisecondsSinceEpoch,
              category: 'failover',
              action: 'route_switch',
              summary:
                  '主/备节点失败后已切至 ${llmOutcome.channel.name}/${llmOutcome.model.modelId}',
              detail: llmOutcome.failures.map((e) => e.toString()).join('\n'),
            ),
          );
        }

        final assistantMsg = llmOutcome.message.copyWith(
          latencyMs: turnStopwatch.elapsedMilliseconds,
        );
        lastChannelId = llmOutcome.channel.id;
        lastChannelName = llmOutcome.channel.name;
        lastModelId = llmOutcome.model.modelId;
        working.add(assistantMsg);
        final turnUsage = assistantMsg.usage;
        if (turnUsage != null) {
          totalPromptTok += turnUsage.promptTokens;
          totalCompletionTok += turnUsage.completionTokens;
          totalCachedTok += turnUsage.cachedTokens;
          if (turnUsage.promptTokens > 0) {
            lastPromptTokens = turnUsage.promptTokens + turnUsage.completionTokens;
          }
        } else {
          var estIn = 0;
          for (final m in preparedMessages) {
            estIn += OpenAiCompatibleBackend.estimateTextTokens(m.plainText) + 6;
          }
          final estOut = OpenAiCompatibleBackend.estimateTextTokens(
            assistantMsg.plainText,
          );
          totalPromptTok += estIn;
          totalCompletionTok += estOut;
          lastPromptTokens ??= estIn + estOut;
        }

        final toolCalls = assistantMsg.toolCalls;
        if (toolCalls.isEmpty) {
          finalText = assistantMsg.plainText;
          break;
        }
        totalToolCalls += toolCalls.length;

        onEvent?.call(
          AgentTurnEvent(
            kind: AgentTurnEventKind.status,
            message:
                '正在并行调用 ${toolCalls.length} 个工具：${toolCalls.map((e) => e.toolName).join(', ')}',
          ),
        );

        // 并行触发全部工具调用并保持结果配对顺序一致
        final toolResultParts = await Future.wait(
          toolCalls.map((tc) async {
            final name = tc.toolName ?? '';
            final args = tc.arguments ?? const <String, dynamic>{};
            onEvent?.call(
              AgentTurnEvent(
                kind: AgentTurnEventKind.toolCallStart,
                message: name,
                payload: {'name': name, 'arguments': args},
              ),
            );
            final res = await tools.execute(
              toolName: name,
              arguments: args,
              callbacks: callbacks,
              allowWrite: allowWrite,
              allowSubagent: allowSubagent && currentDepth < 2,
              allowBurst: allowBurst && currentDepth == 0,
            );
            onEvent?.call(
              AgentTurnEvent(
                kind: AgentTurnEventKind.toolCallDone,
                message: name,
                payload: {
                  'name': name,
                  'isError': res.isError,
                  'mediaCount': res.media.length,
                  'preview': res.text.length > 200
                      ? '${res.text.substring(0, 200)}...'
                      : res.text,
                },
              ),
            );
            return AgentMessagePart.toolResult(
              toolCallId: tc.toolCallId ?? '',
              toolName: name,
              resultText: res.text,
              isError: res.isError,
              mediaAttachments: res.media,
            );
          }),
        );

        working.add(
          AgentMessage(
            id: 'tool_${DateTime.now().microsecondsSinceEpoch}',
            role: AgentMessageRole.tool,
            createdAtMs: DateTime.now().millisecondsSinceEpoch,
            parts: toolResultParts,
          ),
        );
      }
      turnSuccess = true;
    } finally {
      turnStopwatch.stop();
      if (lastModelId != null ||
          finalText.isNotEmpty ||
          totalPromptTok > 0 ||
          totalCompletionTok > 0 ||
          totalToolCalls > 0 ||
          !turnSuccess) {
        if (totalPromptTok == 0 && totalCompletionTok == 0 && turnSuccess) {
          for (final m in working) {
            final t = OpenAiCompatibleBackend.estimateTextTokens(m.plainText);
            if (m.role == AgentMessageRole.assistant) {
              totalCompletionTok += t;
            } else {
              totalPromptTok += t;
            }
          }
        }
        onUsage?.call(
          AgentUsageRecord(
            id: 'usg_${DateTime.now().microsecondsSinceEpoch}',
            timestampMs: DateTime.now().millisecondsSinceEpoch,
            sessionId: sessionId,
            channelId: lastChannelId ?? '',
            channelName: lastChannelName ?? '',
            modelId: lastModelId ?? '',
            source: usageSource,
            promptTokens: totalPromptTok,
            completionTokens: totalCompletionTok,
            cachedTokens: totalCachedTok,
            latencyMs: turnStopwatch.elapsedMilliseconds,
            toolCallsCount: totalToolCalls,
            estimatedCostUsd: estimateCostUsd(
              lastModelId ?? '',
              totalPromptTok,
              totalCompletionTok,
              cachedTokens: totalCachedTok,
            ),
            success: turnSuccess,
            taskTitle: taskTitle,
          ),
        );
      }
    }

    final bodyWithoutSystem =
        working.where((m) => m.role != AgentMessageRole.system).toList();
    return (
      updatedMessages: bodyWithoutSystem,
      finalText: finalText,
      lastPromptTokens: lastPromptTokens,
      compacted: compactedAny,
    );
  }

  static double estimateCostUsd(
    String modelId,
    int promptTokens,
    int completionTokens, {
    int cachedTokens = 0,
  }) {
    final lower = modelId.toLowerCase();
    double inPer1M = 0.80;
    double outPer1M = 2.40;
    double cacheDiscount = 0.25;
    if (lower.contains('acp') || lower == 'local') {
      return 0.0;
    } else if (lower.contains('deepseek-reasoner') || lower.contains('deepseek-r1')) {
      inPer1M = 0.55;
      outPer1M = 2.19;
      cacheDiscount = 0.25;
    } else if (lower.contains('deepseek')) {
      inPer1M = 0.27;
      outPer1M = 1.10;
      cacheDiscount = 0.25;
    } else if (lower.contains('claude') && lower.contains('opus')) {
      inPer1M = 15.0;
      outPer1M = 75.0;
      cacheDiscount = 0.10;
    } else if (lower.contains('claude') && lower.contains('haiku')) {
      inPer1M = 0.80;
      outPer1M = 4.00;
      cacheDiscount = 0.10;
    } else if (lower.contains('claude') || lower.contains('sonnet')) {
      inPer1M = 3.00;
      outPer1M = 15.0;
      cacheDiscount = 0.10;
    } else if (lower.contains('gemini') && lower.contains('pro')) {
      inPer1M = 1.25;
      outPer1M = 10.0;
      cacheDiscount = 0.25;
    } else if (lower.contains('gemini') || lower.contains('flash')) {
      inPer1M = 0.15;
      outPer1M = 0.60;
      cacheDiscount = 0.25;
    } else if (lower.contains('gpt-4.1-mini') ||
        lower.contains('gpt-4o-mini') ||
        lower.contains('o4-mini') ||
        lower.contains('mini')) {
      inPer1M = 0.15;
      outPer1M = 0.60;
      cacheDiscount = 0.50;
    } else if (lower.contains('gpt-5') || lower.contains('o3')) {
      inPer1M = 2.00;
      outPer1M = 8.00;
      cacheDiscount = 0.25;
    } else if (lower.contains('gpt-4') || lower.contains('4o')) {
      inPer1M = 2.00;
      outPer1M = 8.00;
      cacheDiscount = 0.50;
    } else if (lower.contains('qwen') && lower.contains('max')) {
      inPer1M = 2.40;
      outPer1M = 9.60;
    } else if (lower.contains('qwen') && lower.contains('turbo')) {
      inPer1M = 0.08;
      outPer1M = 0.30;
    } else if (lower.contains('qwen')) {
      inPer1M = 0.35;
      outPer1M = 1.40;
    } else if (lower.contains('pro') || lower.contains('opus') || lower.contains('max')) {
      inPer1M = 2.50;
      outPer1M = 10.0;
    }
    final safeCached = cachedTokens.clamp(0, promptTokens);
    final uncachedPrompt = promptTokens - safeCached;
    return (uncachedPrompt * inPer1M +
            safeCached * inPer1M * cacheDiscount +
            completionTokens * outPer1M) /
        1000000.0;
  }

  Future<List<AgentMessage>> _prepareMessagesWithVisionEyeIfNeeded({
    required List<AgentMessage> messages,
    required List<AgentChannel> channels,
    required AgentRoutingPolicy policy,
    required AgentModelProfile expectedModel,
    void Function(AgentTurnEvent event)? onEvent,
  }) async {
    if (expectedModel.supportsVision || expectedModel.supportsVideo) {
      return messages;
    }

    // 检查近期工具或用户消息是否携带了未转述的高清帧
    final mediaParts = <AgentMessagePart>[];
    final contextTexts = <String>[];
    for (int i = max(0, messages.length - 4); i < messages.length; i++) {
      final m = messages[i];
      mediaParts.addAll(m.images);
      for (final tr in m.toolResults) {
        mediaParts.addAll(tr.embeddedMedia);
      }
      if (m.role == AgentMessageRole.user && m.plainText.isNotEmpty) {
        contextTexts.add(m.plainText);
      }
    }
    if (mediaParts.isEmpty) return messages;

    final visionTarget = _findVisionRoute(channels, policy);
    if (visionTarget == null) {
      return messages;
    }

    onEvent?.call(
      AgentTurnEvent(
        kind: AgentTurnEventKind.status,
        message:
            '当前模型不支持图像，正自动唤起视觉眼子代理 (${visionTarget.modelId}) 看图转述...',
      ),
    );

    try {
      final res = await providerClient.chat(
        channels: channels,
        policy: policy,
        overridePrimary: visionTarget,
        stream: false,
        messages: [
          AgentMessage(
            id: 'veye_sys',
            role: AgentMessageRole.system,
            createdAtMs: DateTime.now().millisecondsSinceEpoch,
            parts: [
              AgentMessagePart.text(
                AgentPrompts.buildVisualEyeSubagentPrompt(),
              ),
            ],
          ),
          AgentMessage(
            id: 'veye_usr',
            role: AgentMessageRole.user,
            createdAtMs: DateTime.now().millisecondsSinceEpoch,
            parts: [
              AgentMessagePart.text(
                '主人提问背景：${contextTexts.isNotEmpty ? contextTexts.last : '请逐帧详细描述以下图片/视频帧内容与文字'}\n'
                '共附带 ${mediaParts.length} 帧图像：',
              ),
              ...mediaParts,
            ],
          ),
        ],
      );
      final report = res.message.plainText;
      if (report.isNotEmpty) {
        return [
          ...messages,
          AgentMessage(
            id: 'veye_note_${DateTime.now().microsecondsSinceEpoch}',
            role: AgentMessageRole.user,
            createdAtMs: DateTime.now().millisecondsSinceEpoch,
            parts: [
              AgentMessagePart.text(
                '[系统视觉眼子代理 (${visionTarget.modelId}) 已代为看图完毕，以下是详细客观视觉转写报告，请据此结合工具文本数据向用户作答]\n$report',
              ),
            ],
          ),
        ];
      }
    } catch (_) {}

    return messages;
  }

  AgentModelProfile _resolveExpectedModel(
    List<AgentChannel> channels,
    AgentRoutingPolicy policy,
    AgentRouteTarget? overridePrimary,
  ) {
    final first = policy.orderedChain(overridePrimary: overridePrimary).firstOrNull;
    if (first == null) return const AgentModelProfile(modelId: 'unknown');
    for (final c in channels) {
      if (c.id == first.channelId) {
        return c.findModel(first.modelId) ??
            AgentModelProfile(modelId: first.modelId);
      }
    }
    return AgentModelProfile(modelId: first.modelId);
  }

  AgentRouteTarget? _findVisionRoute(
    List<AgentChannel> channels,
    AgentRoutingPolicy policy,
  ) {
    if (policy.visionFallbackRoute != null) return policy.visionFallbackRoute;
    for (final t in policy.fallbackRoutes) {
      for (final c in channels) {
        if (c.id == t.channelId && c.enabled) {
          final m = c.findModel(t.modelId);
          if (m?.supportsVision == true || m?.supportsVideo == true) return t;
        }
      }
    }
    for (final c in channels) {
      if (!c.enabled) continue;
      for (final m in c.models) {
        if (m.supportsVision || m.supportsVideo) {
          return AgentRouteTarget(channelId: c.id, modelId: m.modelId);
        }
      }
    }
    return null;
  }

  Future<String> _runCompactionSummarizer({
    required List<AgentMessage> slice,
    required String? prevCheckpoint,
    required List<AgentChannel> channels,
    required AgentRoutingPolicy policy,
    String sessionId = '',
  }) async {
    final sw = Stopwatch()..start();
    final transcript = StringBuffer();
    if (prevCheckpoint != null && prevCheckpoint.isNotEmpty) {
      transcript.writeln('【上一个 Checkpoint】\n$prevCheckpoint\n');
    }
    transcript.writeln('【需压缩的历史记录】');
    for (final m in slice) {
      transcript.writeln('[${m.role.name}] ${m.plainText}');
      for (final tc in m.toolCalls) {
        transcript.writeln('  call ${tc.toolName}(${jsonEncode(tc.arguments)})');
      }
      for (final tr in m.toolResults) {
        transcript.writeln(
          '  result ${tr.toolName}: ${tr.text.length > 400 ? '${tr.text.substring(0, 400)}...' : tr.text}',
        );
      }
    }

    final summaryRoute = policy.subagentDefaultRoute ?? policy.primaryRoute;
    final res = await providerClient.chat(
      channels: channels,
      policy: policy,
      overridePrimary: summaryRoute,
      stream: false,
      messages: [
        AgentMessage(
          id: 'cmp_sys',
          role: AgentMessageRole.system,
          createdAtMs: DateTime.now().millisecondsSinceEpoch,
          parts: [AgentMessagePart.text(AgentPrompts.compactorSystemPrompt)],
        ),
        AgentMessage(
          id: 'cmp_usr',
          role: AgentMessageRole.user,
          createdAtMs: DateTime.now().millisecondsSinceEpoch,
          parts: [AgentMessagePart.text(transcript.toString())],
        ),
      ],
    );
    sw.stop();
    final u = res.message.usage;
    final pTok = (u != null && u.promptTokens > 0)
        ? u.promptTokens
        : OpenAiCompatibleBackend.estimateTextTokens(transcript.toString());
    final cTok = (u != null && u.completionTokens > 0)
        ? u.completionTokens
        : OpenAiCompatibleBackend.estimateTextTokens(res.message.plainText);
    final cached = u?.cachedTokens ?? 0;
    onUsage?.call(
      AgentUsageRecord(
        id: 'usg_cmp_${DateTime.now().microsecondsSinceEpoch}',
        timestampMs: DateTime.now().millisecondsSinceEpoch,
        sessionId: sessionId,
        channelId: res.channel.id,
        channelName: res.channel.name,
        modelId: res.model.modelId,
        source: 'compactor',
        promptTokens: pTok,
        completionTokens: cTok,
        cachedTokens: cached,
        latencyMs: sw.elapsedMilliseconds,
        toolCallsCount: 0,
        estimatedCostUsd: estimateCostUsd(
          res.model.modelId,
          pTok,
          cTok,
          cachedTokens: cached,
        ),
        success: true,
        taskTitle: '上下文自动摘要压缩',
      ),
    );
    return res.message.plainText;
  }
}

/// Conversation-Sharded 多线程并发批处理工人池（应付评论/@/私信消息爆炸）
class BurstWorkerPool {
  /// 纯算法一致性分片器：按 `(shardKey)` 将同一粉丝或同一楼层的事件归桶
  static List<({String shardKey, List<BurstWorkItem> items})> shardItems(
    List<BurstWorkItem> rawItems,
    bool Function(String eventKey) isAlreadyProcessed,
    int? selfMid,
  ) {
    final buckets = LinkedHashMap<String, List<BurstWorkItem>>();
    for (final item in rawItems) {
      if (selfMid != null && item.senderMid == selfMid) continue;
      if (isAlreadyProcessed(item.eventKey)) continue;
      buckets.putIfAbsent(item.shardKey, () => <BurstWorkItem>[]).add(item);
    }
    return buckets.entries
        .map((e) => (shardKey: e.key, items: e.value))
        .toList();
  }

  Future<BurstJobSnapshot> runBurst({
    required AgentRuntime runtime,
    required AutonomousConfig config,
    required AgentRoutingPolicy policy,
    required List<BurstWorkItem> items,
    int concurrency = 4,
    String extraInstruction = '',
    String? selfName,
    Map<String, dynamic>? liveClientSnapshot,
    void Function(BurstJobSnapshot snapshot)? onProgress,
  }) async {
    final selfMid = Accounts.main.isLogin ? Accounts.main.mid : null;
    final shards = shardItems(
      items,
      runtime.governor.ledger.isProcessed,
      selfMid,
    );

    final jobId = 'burst_${DateTime.now().millisecondsSinceEpoch}';
    if (shards.isEmpty) {
      final done = BurstJobSnapshot(
        jobId: jobId,
        totalItems: 0,
        totalShards: 0,
        running: false,
      );
      onProgress?.call(done);
      return done;
    }

    final workerCount = min(concurrency.clamp(1, 8), shards.length);
    final results = <BurstShardResult>[];
    int nextIdx = 0;
    int activeWorkers = workerCount;
    int replied = 0;
    int skipped = 0;
    int failed = 0;

    void emit() {
      onProgress?.call(
        BurstJobSnapshot(
          jobId: jobId,
          totalItems: items.length,
          totalShards: shards.length,
          completedShards: results.length,
          activeWorkers: activeWorkers,
          repliedCount: replied,
          skippedCount: skipped,
          failedCount: failed,
          running: results.length < shards.length,
          results: List.unmodifiable(results),
        ),
      );
    }

    emit();

    Future<void> workerLoop(int workerIdx) async {
      while (true) {
        if (nextIdx >= shards.length) break;
        final shard = shards[nextIdx++];
        final shardPrompt = _formatShardTask(shard.shardKey, shard.items);
        try {
          final outcome = await runtime.runConversationTurn(
            historyMessages: [
              AgentMessage(
                id: 'bw_${shard.shardKey}',
                role: AgentMessageRole.user,
                createdAtMs: DateTime.now().millisecondsSinceEpoch,
                parts: [AgentMessagePart.text(shardPrompt)],
              ),
            ],
            systemPrompt: AgentPrompts.buildBurstWorkerPrompt(
              config: config,
              extraInstruction: extraInstruction,
              selfMid: selfMid,
              selfName: selfName,
              liveClientSnapshot: liveClientSnapshot,
            ),
            allowWrite: true,
            allowSubagent: false,
            allowBurst: false,
            isAutonomousContext: true,
            currentDepth: 1,
            maxSteps: 6,
            usageSource: 'burst',
            sessionId: jobId,
            overridePrimary: policy.subagentDefaultRoute,
          );
          final text = outcome.finalText;
          final isSkip = text.contains('[SKIP]');
          for (final item in shard.items) {
            runtime.governor.ledger.markProcessed(item.eventKey);
          }
          if (isSkip) {
            skipped += shard.items.length;
          } else {
            replied += 1;
          }
          results.add(
            BurstShardResult(
              shardKey: shard.shardKey,
              workerIndex: workerIdx,
              processedCount: shard.items.length,
              repliedCount: isSkip ? 0 : 1,
              skippedCount: isSkip ? shard.items.length : 0,
              note: text,
            ),
          );
        } catch (e) {
          failed += shard.items.length;
          results.add(
            BurstShardResult(
              shardKey: shard.shardKey,
              workerIndex: workerIdx,
              processedCount: shard.items.length,
              failedCount: shard.items.length,
              note: 'Worker #$workerIdx 处理失败: $e',
            ),
          );
        }
        emit();
      }
      activeWorkers = max(0, activeWorkers - 1);
      emit();
    }

    await Future.wait(
      List.generate(workerCount, (i) => workerLoop(i + 1)),
    );

    final finalSnap = BurstJobSnapshot(
      jobId: jobId,
      totalItems: items.length,
      totalShards: shards.length,
      completedShards: results.length,
      activeWorkers: 0,
      repliedCount: replied,
      skippedCount: skipped,
      failedCount: failed,
      running: false,
      results: List.unmodifiable(results),
    );
    onProgress?.call(finalSnap);
    return finalSnap;
  }

  static Future<List<BurstWorkItem>> collectUnreadBurstItems({
    required List<String> sources,
    int maxItems = 40,
    bool allowThirdPartyReply = false,
  }) async {
    final items = <BurstWorkItem>[];
    final selfMid = Accounts.main.isLogin ? Accounts.main.mid : 0;
    final ownAids = <int>{};
    final aidOwnerCache = <int, int>{};

    if (!allowThirdPartyReply && sources.contains('reply') && selfMid > 0) {
      try {
        final msRes = await CreatorHttp.manuscripts(ps: 30)
            .timeout(const Duration(seconds: 4));
        if (msRes case Success(:final response)) {
          ownAids.addAll(response.items.map((e) => e.aid));
        }
      } catch (_) {}
    }

    if (sources.contains('reply')) {
      final res = await MsgHttp.msgFeedReplyMe();
      if (res case Success(:final response)) {
        for (final e in (response.items ?? const [])) {
          if (items.length >= maxItems) break;
          final senderMid = e.user?.mid ?? 0;
          if (senderMid == selfMid) continue;
          final oid = e.item?.subjectId ?? 0;
          final bizId = e.item?.businessId ?? 1;
          final hasParent =
              (e.item?.rootId ?? 0) > 0 || (e.item?.targetId ?? 0) > 0;
          if (!allowThirdPartyReply &&
              hasParent &&
              bizId == 1 &&
              oid > 0 &&
              !ownAids.contains(oid)) {
            int? ownerMid = aidOwnerCache[oid];
            if (ownerMid == null && aidOwnerCache.length < 10) {
              try {
                final introRes = await VideoHttp.videoIntro(
                  bvid: IdUtils.av2bv(oid),
                ).timeout(const Duration(seconds: 4));
                if (introRes case Success(:final response)) {
                  ownerMid = response.owner?.mid ?? 0;
                  aidOwnerCache[oid] = ownerMid;
                }
              } catch (_) {}
            }
            if (ownerMid != null && ownerMid != selfMid) {
              continue;
            }
          }
          final rootId =
              (e.item?.rootId != null && e.item!.rootId! > 0)
                  ? e.item!.rootId!
                  : (e.item?.sourceId ?? e.id ?? 0);
          items.add(
            BurstWorkItem(
              eventKey: 'reply_${e.id}',
              shardKey: 'reply_${oid}_$rootId',
              kind: BurstItemKind.reply,
              senderName: e.user?.nickname ?? '粉丝',
              senderMid: senderMid,
              content: e.item?.sourceContent ?? '',
              contextTitle: e.item?.targetReplyContent,
              oid: oid,
              rootId: rootId,
              parentId: e.item?.sourceId ?? e.id,
              replyType: e.item?.businessId ?? 1,
            ),
          );
        }
      }
    }

    if (sources.contains('at') && items.length < maxItems) {
      final res = await MsgHttp.msgFeedAtMe();
      if (res case Success(:final response)) {
        for (final e in (response.items ?? const [])) {
          if (items.length >= maxItems) break;
          final senderMid = e.user?.mid ?? 0;
          if (senderMid == selfMid) continue;
          final oid = e.item?.subjectId ?? 0;
          final rootId =
              (e.item?.rootId != null && e.item!.rootId! > 0)
                  ? e.item!.rootId!
                  : (e.item?.sourceId ?? e.id ?? 0);
          items.add(
            BurstWorkItem(
              eventKey: 'at_${e.id}',
              shardKey: 'at_${oid}_$rootId',
              kind: BurstItemKind.at,
              senderName: e.user?.nickname ?? '粉丝',
              senderMid: senderMid,
              content: e.item?.sourceContent ?? '',
              oid: oid,
              rootId: rootId,
              parentId: e.item?.sourceId ?? e.id,
              replyType: e.item?.businessId ?? 1,
            ),
          );
        }
      }
    }

    if (sources.contains('dm') && items.length < maxItems) {
      final sessRes = await ImGrpc.sessionMain();
      if (sessRes case Success(:final response)) {
        for (final s in response.sessions) {
          if (items.length >= maxItems) break;
          if (!s.id.privateId.hasTalkerUid()) continue;
          final unreadCount = s.hasUnread() ? s.unread.number.toInt() : 0;
          if (unreadCount <= 0) continue;
          final talkerId = s.id.privateId.talkerUid.toInt();
          if (talkerId == selfMid) continue;
          items.add(
            BurstWorkItem(
              eventKey: 'dm_${talkerId}_${s.timestamp}',
              shardKey: 'dm_$talkerId',
              kind: BurstItemKind.dm,
              senderName: s.sessionInfo.sessionName,
              senderMid: talkerId,
              content: '[未读私信 $unreadCount 条] 最新摘要: ${s.msgSummary.rawMsg}',
              targetMid: talkerId,
            ),
          );
        }
      }
    }

    return items;
  }

  static String _formatShardTask(String shardKey, List<BurstWorkItem> items) {
    final sb = StringBuffer()
      ..writeln('请处理分片 [$shardKey] 的以下 ${items.length} 条消息：');
    for (int i = 0; i < items.length; i++) {
      final it = items[i];
      sb.writeln(
        '${i + 1}. [${it.kind.name}] 来自 ${it.senderName}(mid=${it.senderMid}) '
        '| event_key=${it.eventKey} '
        '${it.oid != null ? '| oid=${it.oid} type=${it.replyType ?? 1} root=${it.rootId} parent=${it.parentId}' : ''} '
        '${it.targetMid != null ? '| receiver_mid=${it.targetMid}' : ''}',
      );
      sb.writeln('   消息正文: ${it.content}');
      if (it.contextTitle != null && it.contextTitle!.isNotEmpty) {
        sb.writeln('   引用的原文: ${it.contextTitle}');
      }
    }
    sb.writeln(
      '注意：若为私信建议先调 bili_get_dm_sessions_and_history(talker_id: ...) 阅读上下文，然后发 1 条贴心精准的合并回复。',
    );
    return sb.toString();
  }
}

/// PiliPlus 全能 AI Agent 核心服务与 Getx 状态控制器
class AiAgentController extends GetxService {
  static const String _boxName = 'ai_agent';

  Box<dynamic>? _box;
  late final ProcessedEventLedger ledger;
  late final AutonomousGovernor governor;
  late final AgentMemoryStore memoryStore;
  final SkillRegistry skillRegistry = SkillRegistry();
  final McpClientManager mcpManager = McpClientManager();
  final VideoInspectorService videoInspector = VideoInspectorService();
  final AgentProviderClient providerClient = AgentProviderClient();
  final ContextCompactor compactor = const ContextCompactor();
  late final BiliAgentTools biliTools;
  late final AgentRuntime runtime;
  final BurstWorkerPool _burstPool = BurstWorkerPool();

  final RxList<AgentChannel> channels = <AgentChannel>[].obs;
  final Rx<AgentRoutingPolicy> routingPolicy = const AgentRoutingPolicy().obs;
  final Rx<AutonomousConfig> autonomousConfig = const AutonomousConfig().obs;
  final RxList<McpServerConfig> mcpServers = <McpServerConfig>[].obs;
  final RxList<AgentSession> sessions = <AgentSession>[].obs;
  final RxList<AgentSession> trashedSessions = <AgentSession>[].obs;
  final RxString activeSessionId = 'default'.obs;
  final RxList<AgentAuditEntry> auditLogs = <AgentAuditEntry>[].obs;
  final RxList<AgentUsageRecord> usageRecords = <AgentUsageRecord>[].obs;
  final RxList<SandboxPendingAction> sandboxQueue = <SandboxPendingAction>[].obs;
  final RxList<SubagentSnapshot> subagents = <SubagentSnapshot>[].obs;
  final Rxn<BurstJobSnapshot> activeBurstSnapshot = Rxn<BurstJobSnapshot>();
  final RxList<AgentPlanStep> currentPlanSteps = <AgentPlanStep>[].obs;
  final RxList<AgentScheduledTask> scheduledTasks = <AgentScheduledTask>[].obs;
  final RxList<AgentTurnEvent> liveEvents = <AgentTurnEvent>[].obs;
  final RxBool isGenerating = false.obs;
  final RxString streamingText = ''.obs;
  final RxString streamingReasoning = ''.obs;
  final RxString statusMessage = ''.obs;
  final RxInt lastHeartbeatAtMs = 0.obs;
  final RxInt skillsVersion = 0.obs;
  final RxInt mcpVersion = 0.obs;

  Timer? _heartbeatTimer;
  Timer? _cronTimer;
  Timer? _streamFlushTimer;
  final StringBuffer _pendingStreamText = StringBuffer();
  final StringBuffer _pendingStreamReasoning = StringBuffer();
  StreamSubscription<NoticeDeltaEvent>? _noticeSub;
  Worker? _proxyWorker;
  Worker? _proxyPortWorker;
  Timer? _mcpResyncTimer;
  bool _heartbeatRunning = false;
  bool _cronTickRunning = false;
  int _activeGenerationToken = 0;
  Future<void>? _initFuture;
  final RxBool isSubsystemReady = false.obs;
  final Map<String, Future<String>> _subagentFutures = {};

  int get processedEventCount => isSubsystemReady.value ? ledger.count : 0;

  int get hourlyWritesUsed => isSubsystemReady.value ? governor.hourlyWritesUsed : 0;

  int? get nextHeartbeatRemainingSec {
    final cfg = autonomousConfig.value;
    if (!cfg.heartbeatEnabled && !cfg.enabled) return null;
    final last = lastHeartbeatAtMs.value;
    if (last <= 0) return cfg.heartbeatIntervalSeconds;
    final elapsedSec = (DateTime.now().millisecondsSinceEpoch - last) ~/ 1000;
    return max(0, cfg.heartbeatIntervalSeconds - elapsedSec);
  }

  List<AgentMemoryItem> get memoryEntries =>
      isSubsystemReady.value ? memoryStore.listAll() : const [];

  bool get hasRunnableApiKey => channels.any(
        (c) => c.enabled && c.apiKeys.any((k) => k.trim().isNotEmpty),
      );

  bool get hasRunnableRoute {
    if (hasRunnableApiKey) return true;
    final primaryId = routingPolicy.value.primaryRoute?.channelId;
    if (primaryId == null) return false;
    return channels.any(
      (c) => c.enabled && c.id == primaryId && c.kind == AgentChannelKind.agyAcp,
    );
  }

  AgentChannel? get primaryOpenAiChannel =>
      channels.firstWhereOrNull((c) => c.kind == AgentChannelKind.openaiCompatible);

  AgentSession get activeSession {
    for (final s in sessions) {
      if (s.id == activeSessionId.value) return s;
    }
    if (sessions.isNotEmpty) {
      activeSessionId.value = sessions.first.id;
      return sessions.first;
    }
    final def = AgentSession(
      id: 'default',
      title: '主控对话台',
      updatedAtMs: DateTime.now().millisecondsSinceEpoch,
    );
    sessions.add(def);
    activeSessionId.value = def.id;
    return def;
  }

  @override
  void onInit() {
    super.onInit();
    // 预先放一个默认会话占位，避免首个异步帧构建前出现空列表抖动
    if (sessions.isEmpty) {
      sessions.add(
        AgentSession(
          id: 'default',
          title: '主控对话台',
          updatedAtMs: DateTime.now().millisecondsSinceEpoch,
        ),
      );
    }
    ensureReady();
  }

  Future<void> ensureReady() => _initFuture ??= initAgentSubsystem();

  Future<void> initAgentSubsystem() async {
    if (isSubsystemReady.value) return;

    try {
      _box = await Hive.openBox<dynamic>(_boxName);
    } catch (_) {}

    ledger = ProcessedEventLedger(_box);
    governor = AutonomousGovernor(ledger: ledger);
    memoryStore = AgentMemoryStore(_box);
    biliTools = BiliAgentTools(
      videoInspector: videoInspector,
      mcpManager: mcpManager,
    );
    runtime = AgentRuntime(
      providerClient: providerClient,
      compactor: compactor,
      tools: biliTools,
      skillRegistry: skillRegistry,
      memoryStore: memoryStore,
      governor: governor,
      getChannels: () => channels.toList(),
      getPolicy: () => routingPolicy.value,
      getConfig: () => autonomousConfig.value,
      onAudit: _appendAudit,
      getAuditLogs: ({int limit = 300}) => auditLogs.take(limit).toList(),
      onSpawnSubagent: _spawnSubagent,
      onCheckSubagent: _checkSubagent,
      onDispatchBurst: _dispatchBurst,
      onSandboxIntercept: _handleSandboxIntercept,
      onUsage: recordUsage,
      onUpdatePlan: currentPlanSteps.assignAll,
      manageSchedule: _handleManageSchedule,
      manageCustomSkill: _handleManageCustomSkill,
    );

    _loadPersistedState();
    isSubsystemReady.value = true;
    await skillRegistry.reload();
    skillsVersion.value++;
    _bindNoticeStream();
    _rescheduleHeartbeat();
    _rescheduleCronTimer();

    // 异步连接启用的 MCP 服务器，不阻塞应用启动
    if (mcpServers.any((s) => s.enabled)) {
      unawaited(
        mcpManager.syncServers(mcpServers).then((_) => mcpVersion.value++),
      );
    }
    _bindProxyMcpResync();
  }

  void _bindProxyMcpResync() {
    void scheduleResync() {
      if (!mcpServers.any((s) => s.enabled)) return;
      _mcpResyncTimer?.cancel();
      _mcpResyncTimer = Timer(const Duration(milliseconds: 500), () {
        if (mcpServers.any((s) => s.enabled)) {
          unawaited(
            mcpManager.syncServers(mcpServers).then((_) => mcpVersion.value++),
          );
        }
      });
    }

    _proxyWorker?.dispose();
    _proxyPortWorker?.dispose();
    _proxyWorker = ever<bool>(
      AgentProxyService.instance.isRunning,
      (_) => scheduleResync(),
    );
    _proxyPortWorker = ever<int>(
      AgentProxyService.instance.runtimeMixedPort,
      (_) => scheduleResync(),
    );
  }

  void _loadPersistedState() {
    if (_box == null) {
      _seedDefaultPresetsIfEmpty();
      return;
    }

    try {
      final rawChannels = _box!.get('channels');
      if (rawChannels is String && rawChannels.isNotEmpty) {
        final list = jsonDecode(rawChannels) as List;
        var migratedRelay = false;
        final loaded = list.whereType<Map>().map((e) {
          var ch = AgentChannel.fromJson(e.cast<String, dynamic>());
          if (ch.baseUrl.contains('tokyogiftcards.com') &&
              ch.apiKeys.isEmpty) {
            migratedRelay = true;
            ch = ch.copyWith(
              name: 'OpenAI 官方 / 兼容渠道 (请填 Key)',
              baseUrl: 'https://api.openai.com/v1',
            );
          }
          return ch;
        }).toList();
        channels.assignAll(loaded);
        if (migratedRelay) {
          _persistChannels();
        }
      }

      final rawPolicy = _box!.get('routing_policy');
      if (rawPolicy is String && rawPolicy.isNotEmpty) {
        routingPolicy.value = AgentRoutingPolicy.fromJson(
          (jsonDecode(rawPolicy) as Map).cast<String, dynamic>(),
        );
      }

      final rawAuto = _box!.get('autonomous_config');
      if (rawAuto is String && rawAuto.isNotEmpty) {
        autonomousConfig.value = AutonomousConfig.fromJson(
          (jsonDecode(rawAuto) as Map).cast<String, dynamic>(),
        );
      } else {
        // 同步 Pref 的快捷设置默认值
        autonomousConfig.value = autonomousConfig.value.copyWith(
          enabled: Pref.enableAiAgentAutonomous,
          heartbeatIntervalSeconds: Pref.aiAgentHeartbeatMinutes * 60,
        );
      }

      final rawMcp = _box!.get('mcp_servers');
      if (rawMcp is String && rawMcp.isNotEmpty) {
        final list = jsonDecode(rawMcp) as List;
        mcpServers.assignAll(
          list
              .whereType<Map>()
              .map((e) => McpServerConfig.fromJson(e.cast<String, dynamic>())),
        );
      }

      final rawSessions = _box!.get('sessions');
      if (rawSessions is String && rawSessions.isNotEmpty) {
        final list = jsonDecode(rawSessions) as List;
        final loaded = list
            .whereType<Map>()
            .map((e) => AgentSession.fromJson(e.cast<String, dynamic>()))
            .toList();
        if (loaded.isNotEmpty) {
          final seen = <String>{};
          sessions.assignAll(loaded.where((s) => seen.add(s.id)).toList());
        }
      }
      final savedActive = _box!.get('active_session_id')?.toString();
      if (savedActive != null &&
          savedActive.isNotEmpty &&
          sessions.any((s) => s.id == savedActive)) {
        activeSessionId.value = savedActive;
      } else if (sessions.isNotEmpty) {
        activeSessionId.value = sessions.first.id;
      }

      final rawTrash = _box!.get('trashed_sessions');
      if (rawTrash is String && rawTrash.isNotEmpty) {
        final list = jsonDecode(rawTrash) as List;
        final seenTrash = <String>{};
        trashedSessions.assignAll(
          list
              .whereType<Map>()
              .map((e) => AgentSession.fromJson(e.cast<String, dynamic>()))
              .where((s) => seenTrash.add(s.id))
              .take(60)
              .toList(),
        );
      }

      final rawAudits = _box!.get('audit_logs');
      if (rawAudits is String && rawAudits.isNotEmpty) {
        final list = jsonDecode(rawAudits) as List;
        auditLogs.assignAll(
          list
              .whereType<Map>()
              .map((e) => AgentAuditEntry.fromJson(e.cast<String, dynamic>())),
        );
      }

      final rawUsage = _box!.get('usage_records');
      if (rawUsage is String && rawUsage.isNotEmpty) {
        final list = jsonDecode(rawUsage) as List;
        usageRecords.assignAll(
          list
              .whereType<Map>()
              .map((e) => AgentUsageRecord.fromJson(e.cast<String, dynamic>())),
        );
      }

      if (usageRecords.isEmpty &&
          sessions.any(
            (s) => s.messages.any((m) => m.role == AgentMessageRole.assistant),
          ) &&
          _box!.get('usage_cleared_manual') != true) {
        _backfillUsageFromSessions();
      }

      final rawSandbox = _box!.get('sandbox_queue');
      if (rawSandbox is String && rawSandbox.isNotEmpty) {
        final list = jsonDecode(rawSandbox) as List;
        sandboxQueue.assignAll(
          list
              .whereType<Map>()
              .map(
                (e) => SandboxPendingAction.fromJson(e.cast<String, dynamic>()),
              ),
        );
      }

      final rawCron = _box!.get('scheduled_tasks');
      if (rawCron is String && rawCron.isNotEmpty) {
        final list = jsonDecode(rawCron) as List;
        scheduledTasks.assignAll(
          list
              .whereType<Map>()
              .map(
                (e) => AgentScheduledTask.fromJson(e.cast<String, dynamic>()),
              ),
        );
      }
    } catch (_) {}

    _seedDefaultPresetsIfEmpty();
  }

  void _seedDefaultPresetsIfEmpty() {
    if (channels.isEmpty) {
      channels.addAll([
        const AgentChannel(
          id: 'ch_openai_default',
          name: 'OpenAI 官方 / 兼容渠道 (请填 Key)',
          kind: AgentChannelKind.openaiCompatible,
          baseUrl: 'https://api.openai.com/v1',
          models: [
            AgentModelProfile(
              modelId: 'gpt-4.1',
              displayName: 'GPT-4.1 (多模态)',
              contextWindow: 1000000,
              supportsVision: true,
              supportsTools: true,
              costTier: 'standard',
            ),
            AgentModelProfile(
              modelId: 'gpt-4o-mini',
              displayName: 'GPT-4o mini (高速多模态)',
              contextWindow: 128000,
              supportsVision: true,
              supportsTools: true,
              costTier: 'fast',
            ),
          ],
        ),
        const AgentChannel(
          id: 'ch_agy_acp_local',
          name: 'AGY ACP 本地 CLI 引擎',
          kind: AgentChannelKind.agyAcp,
          models: [
            AgentModelProfile(
              modelId: 'acp-default',
              displayName: 'AGY ACP 默认多模态代理',
              contextWindow: 200000,
              supportsVision: true,
              supportsVideo: true,
              supportsTools: true,
            ),
          ],
          enabled: true,
        ),
      ]);
      routingPolicy.value = const AgentRoutingPolicy(
        primaryRoute: AgentRouteTarget(
          channelId: 'ch_openai_default',
          modelId: 'gpt-4.1',
        ),
        fallbackRoutes: [
          AgentRouteTarget(
            channelId: 'ch_openai_default',
            modelId: 'gpt-4o-mini',
          ),
          AgentRouteTarget(
            channelId: 'ch_agy_acp_local',
            modelId: 'acp-default',
          ),
        ],
        visionFallbackRoute: AgentRouteTarget(
          channelId: 'ch_openai_default',
          modelId: 'gpt-4o-mini',
        ),
        subagentDefaultRoute: AgentRouteTarget(
          channelId: 'ch_openai_default',
          modelId: 'gpt-4o-mini',
        ),
      );
      _persistChannels();
      _persistPolicy();
    }

    if (sessions.isEmpty) {
      sessions.add(
        AgentSession(
          id: 'default',
          title: '主控对话台',
          updatedAtMs: DateTime.now().millisecondsSinceEpoch,
        ),
      );
      _persistSessions();
    }
  }

  void _persistChannels() {
    _box?.put('channels', jsonEncode(channels.map((e) => e.toJson()).toList()));
  }

  void _persistPolicy() {
    _box?.put('routing_policy', jsonEncode(routingPolicy.value.toJson()));
  }

  void _persistConfig() {
    _box?.put('autonomous_config', jsonEncode(autonomousConfig.value.toJson()));
  }

  void _persistMcp() {
    _box?.put('mcp_servers', jsonEncode(mcpServers.map((e) => e.toJson()).toList()));
  }

  void _persistSessions() {
    _box?.put('sessions', jsonEncode(sessions.map((e) => e.toJson()).toList()));
    _box?.put(
      'trashed_sessions',
      jsonEncode(trashedSessions.take(60).map((e) => e.toJson()).toList()),
    );
    _box?.put('active_session_id', activeSessionId.value);
  }

  void _appendAudit(AgentAuditEntry entry) {
    auditLogs.insert(0, entry);
    if (auditLogs.length > 500) {
      auditLogs.removeRange(500, auditLogs.length);
    }
    _box?.put(
      'audit_logs',
      jsonEncode(auditLogs.take(300).map((e) => e.toJson()).toList()),
    );
  }

  void _persistUsage() {
    _box?.put(
      'usage_records',
      jsonEncode(usageRecords.take(400).map((e) => e.toJson()).toList()),
    );
  }

  void _persistSandbox() {
    _box?.put(
      'sandbox_queue',
      jsonEncode(sandboxQueue.take(150).map((e) => e.toJson()).toList()),
    );
  }

  void _persistScheduledTasks() {
    _box?.put(
      'scheduled_tasks',
      jsonEncode(scheduledTasks.take(100).map((e) => e.toJson()).toList()),
    );
  }

  void recordUsage(AgentUsageRecord record) {
    usageRecords.insert(0, record);
    if (usageRecords.length > 500) {
      usageRecords.removeRange(500, usageRecords.length);
    }
    _box?.delete('usage_cleared_manual');
    _persistUsage();
  }

  void clearUsageRecords() {
    usageRecords.clear();
    _box?.put('usage_cleared_manual', true);
    _persistUsage();
  }

  /// 对历史已保存的会话进行用量账本回填，确保切换到“使用数据”面板时历史对话不再显示 0 次
  void _backfillUsageFromSessions() {
    final backfilled = <AgentUsageRecord>[];
    final activeCh = channels.firstOrNull;
    for (final s in sessions) {
      int turn = 0;
      int runningPrompt = 0;
      for (final m in s.messages) {
        final int msgTok = OpenAiCompatibleBackend.estimateTextTokens(m.plainText);
        if (m.role == AgentMessageRole.user ||
            m.role == AgentMessageRole.tool ||
            m.role == AgentMessageRole.system) {
          runningPrompt += msgTok + 6;
          continue;
        }
        if (m.role == AgentMessageRole.assistant) {
          turn++;
          final u = m.usage;
          final int p = (u != null && u.promptTokens > 0)
              ? u.promptTokens
              : runningPrompt.clamp(24, 128000).toInt();
          final int c = (u != null && u.completionTokens > 0)
              ? u.completionTokens
              : msgTok.clamp(1, 32000).toInt();
          final int cached = u?.cachedTokens ?? 0;
          final modelId = (m.modelUsed?.isNotEmpty == true)
              ? m.modelUsed!
              : (activeCh?.models.firstOrNull?.modelId ?? 'assistant');
          final chName = (m.channelUsed?.isNotEmpty == true)
              ? m.channelUsed!
              : (activeCh?.name ?? '历史推理');
          final toolCalls = m.toolCalls.length;
          backfilled.add(
            AgentUsageRecord(
              id: 'bf_${s.id}_$turn',
              timestampMs: m.createdAtMs,
              sessionId: s.id,
              channelId: activeCh?.id ?? '',
              channelName: chName,
              modelId: modelId,
              source: 'chat',
              promptTokens: p,
              completionTokens: c,
              cachedTokens: cached,
              latencyMs: m.latencyMs ?? 0,
              toolCallsCount: toolCalls,
              estimatedCostUsd: AgentRuntime.estimateCostUsd(
                modelId,
                p,
                c,
                cachedTokens: cached,
              ),
              success: true,
              taskTitle: s.title,
            ),
          );
          runningPrompt += c + 6;
        }
      }
    }
    if (backfilled.isNotEmpty) {
      backfilled.sort((a, b) => b.timestampMs.compareTo(a.timestampMs));
      usageRecords.assignAll(backfilled.take(400));
      _persistUsage();
    }
  }

  String exportUsageJson() =>
      const JsonEncoder.withIndent('  ')
          .convert(usageRecords.map((e) => e.toJson()).toList());

  ({
    int totalRequests,
    int totalPromptTokens,
    int totalCompletionTokens,
    int totalCachedTokens,
    double cacheHitRate,
    int totalToolCalls,
    double totalCostUsd,
    double avgLatencyMs,
    Map<
      String,
      ({int requests, int tokens, int promptTokens, int cachedTokens, double cost, int avgLatencyMs})
    >
        byModel,
    Map<String, int> bySource,
  }) buildUsageSummary() {
    int req = usageRecords.length;
    int prompt = 0;
    int comp = 0;
    int cached = 0;
    int toolsCount = 0;
    double cost = 0;
    int latencySum = 0;
    final modelAccum = <String, List<AgentUsageRecord>>{};
    final sourceMap = <String, int>{};

    for (final r in usageRecords) {
      prompt += r.promptTokens;
      comp += r.completionTokens;
      cached += r.cachedTokens;
      toolsCount += r.toolCallsCount;
      cost += r.estimatedCostUsd;
      latencySum += r.latencyMs;
      final mKey = r.modelId.isNotEmpty ? r.modelId : 'unknown';
      modelAccum.putIfAbsent(mKey, () => <AgentUsageRecord>[]).add(r);
      sourceMap[r.source] = (sourceMap[r.source] ?? 0) + r.totalTokens;
    }

    final byModel = <
      String,
      ({int requests, int tokens, int promptTokens, int cachedTokens, double cost, int avgLatencyMs})
    >{};
    for (final e in modelAccum.entries) {
      final list = e.value;
      int mTok = 0;
      int mPrompt = 0;
      int mCached = 0;
      double mCost = 0;
      int mLat = 0;
      for (final x in list) {
        mTok += x.totalTokens;
        mPrompt += x.promptTokens;
        mCached += x.cachedTokens;
        mCost += x.estimatedCostUsd;
        mLat += x.latencyMs;
      }
      byModel[e.key] = (
        requests: list.length,
        tokens: mTok,
        promptTokens: mPrompt,
        cachedTokens: mCached,
        cost: mCost,
        avgLatencyMs: list.isEmpty ? 0 : (mLat ~/ list.length),
      );
    }

    return (
      totalRequests: req,
      totalPromptTokens: prompt,
      totalCompletionTokens: comp,
      totalCachedTokens: cached,
      cacheHitRate: prompt > 0 ? (cached / prompt).clamp(0.0, 1.0) : 0.0,
      totalToolCalls: toolsCount,
      totalCostUsd: cost,
      avgLatencyMs: req == 0 ? 0.0 : latencySum / req,
      byModel: byModel,
      bySource: sourceMap,
    );
  }

  ({
    int tasks,
    int promptTokens,
    int cachedTokens,
    int completionTokens,
    double cacheHitRate,
    double costUsd,
  }) buildSessionUsageSummary([String? targetSessionId]) {
    final sid = targetSessionId ?? activeSessionId.value;
    final rows = usageRecords.where((r) => r.sessionId == sid).toList();
    if (rows.isEmpty) {
      // 若无对应 usageRecords，直接汇总消息级 usage（适配导入会话或单轮模型直出）
      final sess = sessions.firstWhereOrNull((s) => s.id == sid);
      int p = 0;
      int c = 0;
      int o = 0;
      int cnt = 0;
      if (sess != null) {
        for (final m in sess.messages) {
          if (m.usage != null) {
            p += m.usage!.promptTokens;
            c += m.usage!.cachedTokens;
            o += m.usage!.completionTokens;
            cnt++;
          }
        }
      }
      return (
        tasks: cnt,
        promptTokens: p,
        cachedTokens: c,
        completionTokens: o,
        cacheHitRate: p > 0 ? (c / p).clamp(0.0, 1.0) : 0.0,
        costUsd: AgentRuntime.estimateCostUsd('', p, o, cachedTokens: c),
      );
    }
    int p = 0;
    int c = 0;
    int o = 0;
    double cost = 0;
    for (final r in rows) {
      p += r.promptTokens;
      c += r.cachedTokens;
      o += r.completionTokens;
      cost += r.estimatedCostUsd;
    }
    return (
      tasks: rows.length,
      promptTokens: p,
      cachedTokens: c,
      completionTokens: o,
      cacheHitRate: p > 0 ? (c / p).clamp(0.0, 1.0) : 0.0,
      costUsd: cost,
    );
  }

  int get pendingSandboxCount =>
      sandboxQueue.where((e) => e.status == SandboxActionStatus.pending).length;

  Future<String?> _handleSandboxIntercept(
    String toolName,
    Map<String, dynamic> args,
    String source,
  ) async {
    if (!autonomousConfig.value.sandboxDryRun) return null;
    final action = SandboxPendingAction(
      id: 'sbx_${DateTime.now().microsecondsSinceEpoch}_${sandboxQueue.length}',
      createdAtMs: DateTime.now().millisecondsSinceEpoch,
      toolName: toolName,
      arguments: Map<String, dynamic>.from(args),
      summary: '$toolName(${jsonEncode(args)})',
      source: source,
    );
    sandboxQueue.insert(0, action);
    if (sandboxQueue.length > 150) {
      sandboxQueue.removeRange(150, sandboxQueue.length);
    }
    _persistSandbox();
    _appendAudit(
      AgentAuditEntry(
        id: 'sbx_aud_${DateTime.now().microsecondsSinceEpoch}',
        timestampMs: DateTime.now().millisecondsSinceEpoch,
        category: 'sandbox',
        action: toolName,
        summary: '沙箱 Dry-Run 已拦截写操作，待人工核准执行',
        detail: action.summary,
      ),
    );
    return jsonEncode({
      'sandbox_intercepted': true,
      'action_id': action.id,
      'tool_name': toolName,
      'arguments': args,
      'message': '当前处于沙箱模拟模式，该操作未实际写入账号，已进入「工作区 · 沙箱待批队列」等待核准执行。',
    });
  }

  Future<String> approveSandboxAction(String actionId) async {
    await ensureReady();
    final idx = sandboxQueue.indexWhere((e) => e.id == actionId);
    if (idx < 0) return '未找到待审操作: $actionId';
    final item = sandboxQueue[idx];
    if (item.status != SandboxActionStatus.pending) {
      return '该操作已处于 ${item.status.label} 状态';
    }

    final directCallbacks = AgentToolRuntimeCallbacks(
      useSkill: (name) async => '{}',
      memoryRead: (k) async => '{}',
      memoryWrite: (k, v, t) async => '{}',
      memorySearch: (q) async => '[]',
      spawnSubagent: ({
        required String task,
        required String role,
        String? modelTier,
        bool allowWrite = false,
        bool background = false,
      }) async =>
          '{}',
      checkSubagent: (id) async => '{}',
      dispatchBurstReplies: ({
        required List<String> sources,
        int maxItems = 40,
        int concurrency = 4,
        String extraInstruction = '',
      }) async =>
          '{}',
      guardWriteAction: ({
        required String toolName,
        required String dedupKey,
        required String summary,
        bool isHighRisk = false,
      }) =>
          governor.guardAndThrottle(
        config: autonomousConfig.value,
        toolName: toolName,
        dedupKey: '${dedupKey}_sbx_${item.id}',
        summary: summary,
        isHighRisk: false,
        isAutonomousContext: false,
      ),
      recordAudit: ({
        required String action,
        required String summary,
        String? targetId,
        bool success = true,
        String? detail,
      }) =>
          _appendAudit(
        AgentAuditEntry(
          id: 'sbx_exec_${DateTime.now().microsecondsSinceEpoch}',
          timestampMs: DateTime.now().millisecondsSinceEpoch,
          category: 'sandbox_exec',
          action: action,
          summary: '沙箱核准放行: $summary',
          targetId: targetId,
          success: success,
          detail: detail,
        ),
      ),
      isEventProcessed: (_) => false,
      getAuditLogs: ({int limit = 300}) => auditLogs.take(limit).toList(),
    );

    final res = await biliTools.execute(
      toolName: item.toolName,
      arguments: item.arguments,
      callbacks: directCallbacks,
      allowWrite: true,
      allowSubagent: false,
      allowBurst: false,
    );
    sandboxQueue[idx] = item.copyWith(
      status: res.isError
          ? SandboxActionStatus.failed
          : SandboxActionStatus.executed,
      executionResult: res.text,
    );
    _persistSandbox();
    return res.text;
  }

  void rejectSandboxAction(String actionId) {
    final idx = sandboxQueue.indexWhere((e) => e.id == actionId);
    if (idx < 0) return;
    sandboxQueue[idx] = sandboxQueue[idx].copyWith(
      status: SandboxActionStatus.rejected,
      executionResult: '已由用户驳回，未执行外部写入',
    );
    _persistSandbox();
  }

  Future<int> approveAllPendingSandboxActions() async {
    final pendingIds = sandboxQueue
        .where((e) => e.status == SandboxActionStatus.pending)
        .map((e) => e.id)
        .toList();
    int executed = 0;
    for (final id in pendingIds) {
      await approveSandboxAction(id);
      executed++;
    }
    return executed;
  }

  void clearFinishedSandboxActions() {
    sandboxQueue.removeWhere((e) => e.status != SandboxActionStatus.pending);
    _persistSandbox();
  }

  // --- 工作区文件视图与读写 (SOUL.md / HEARTBEAT.md / MEMORY.md / Skills / Keyframes) ---

  List<AgentWorkspaceFile> listWorkspaceFiles() {
    final out = <AgentWorkspaceFile>[
      const AgentWorkspaceFile(
        id: 'ws_soul',
        name: 'SOUL.md',
        category: 'core',
        path: 'workspace://SOUL.md',
        description: 'Agent 灵魂契约与价值边界（注入每次系统提示词）',
      ),
      const AgentWorkspaceFile(
        id: 'ws_heartbeat',
        name: 'HEARTBEAT.md',
        category: 'core',
        path: 'workspace://HEARTBEAT.md',
        description: '后台定时巡检 Checklist 与主动操作目标清单',
      ),
      const AgentWorkspaceFile(
        id: 'ws_memory',
        name: 'MEMORY.md',
        category: 'core',
        path: 'workspace://MEMORY.md',
        description: '持久化长期记忆聚合快照（支持追加核心备忘）',
      ),
    ];

    for (final s in skillRegistry.skills) {
      out.add(
        AgentWorkspaceFile(
          id: 'ws_skill_${s.name}',
          name: '${s.name}/SKILL.md',
          category: 'skill',
          path: s.path,
          description: s.description,
          writable: true,
        ),
      );
    }

    try {
      final cacheRoots = <String>[
        p.join(Directory.current.path, '.cache'),
        appSupportDirPath,
      ];
      final seenPaths = <String>{};
      for (final root in cacheRoots) {
        final kfDir = Directory(p.join(root, 'agent_keyframes'));
        if (!kfDir.existsSync()) continue;
        for (final ent in kfDir.listSync().take(24)) {
          if (ent is File && seenPaths.add(ent.path)) {
            out.add(
              AgentWorkspaceFile(
                id: 'ws_art_${ent.path.hashCode}',
                name: p.basename(ent.path),
                category: 'artifact',
                path: ent.path,
                description: '视频抽帧产物 (${(ent.lengthSync() / 1024).toStringAsFixed(1)} KB)',
                writable: false,
              ),
            );
          }
        }
      }
    } catch (_) {}

    return out;
  }

  Future<String> readWorkspaceFile(AgentWorkspaceFile file) async {
    if (file.id == 'ws_soul') {
      return autonomousConfig.value.soulPrompt;
    }
    if (file.id == 'ws_heartbeat') {
      return autonomousConfig.value.heartbeatChecklist;
    }
    if (file.id == 'ws_memory') {
      final list = isSubsystemReady.value ? memoryStore.listAll() : const [];
      if (list.isEmpty) {
        return '# MEMORY.md\n\n（当前尚无长期记忆记录，可直接写一行备忘保存，例如：`[偏好] 喜欢科技与二创剪辑视频`）';
      }
      final sb = StringBuffer()..writeln('# MEMORY.md (${list.length} 条)');
      for (final m in list) {
        sb.writeln('- **${m.key}**: ${m.value}');
      }
      return sb.toString();
    }
    if (file.category == 'skill') {
      final matched = skillRegistry.skills.firstWhereOrNull(
        (s) => '${s.name}/SKILL.md' == file.name,
      );
      if (matched != null) {
        return matched.content;
      }
      final f = File(file.path);
      if (f.existsSync()) return f.readAsStringSync();
    }
    if (file.category == 'artifact') {
      final f = File(file.path);
      if (f.existsSync()) {
        return '二进制媒体文件：${f.path}\n大小：${f.lengthSync()} 字节';
      }
    }
    return '';
  }

  Future<void> writeWorkspaceFile(
    AgentWorkspaceFile file,
    String newContent,
  ) async {
    await ensureReady();
    final trimmed = newContent.trim();
    if (file.id == 'ws_soul') {
      updateAutonomousConfig(
        autonomousConfig.value.copyWith(soulPrompt: trimmed),
      );
      return;
    }
    if (file.id == 'ws_heartbeat') {
      updateAutonomousConfig(
        autonomousConfig.value.copyWith(heartbeatChecklist: trimmed),
      );
      return;
    }
    if (file.id == 'ws_memory') {
      if (trimmed.isNotEmpty) {
        memoryStore.write(
          key: 'workspace_note_${DateTime.now().millisecondsSinceEpoch % 100000}',
          value: trimmed,
          tags: const ['workspace'],
        );
        skillsVersion.value++;
      }
      return;
    }
    if (file.category == 'skill') {
      final skillName = file.name.replaceAll('/SKILL.md', '');
      await skillRegistry.saveUserSkill(
        name: skillName,
        description: file.description.isEmpty ? '工作区自定义技能' : file.description,
        body: trimmed,
      );
      skillsVersion.value++;
    }
  }

  // --- 配置管理 API ---

  void upsertChannel(AgentChannel channel) {
    final idx = channels.indexWhere((c) => c.id == channel.id);
    if (idx >= 0) {
      channels[idx] = channel;
    } else {
      channels.add(channel);
    }
    channels.refresh();
    _persistChannels();
  }

  void deleteChannel(String id) {
    channels.removeWhere((c) => c.id == id);
    _persistChannels();
  }

  void updateRoutingPolicy(AgentRoutingPolicy next) {
    routingPolicy.value = next;
    _persistPolicy();
  }

  void updateAutonomousConfig(AutonomousConfig next) {
    autonomousConfig.value = next;
    _persistConfig();
    _rescheduleHeartbeat();
  }

  Future<void> upsertMcpServer(McpServerConfig cfg) async {
    final idx = mcpServers.indexWhere((s) => s.id == cfg.id);
    if (idx >= 0) {
      mcpServers[idx] = cfg;
    } else {
      mcpServers.add(cfg);
    }
    mcpServers.refresh();
    _persistMcp();
    await mcpManager.connectServer(cfg);
    mcpVersion.value++;
  }

  Future<void> deleteMcpServer(String id) async {
    mcpServers.removeWhere((s) => s.id == id);
    _persistMcp();
    await mcpManager.syncServers(mcpServers);
    mcpVersion.value++;
  }

  Future<void> reconnectAllMcp() async {
    await mcpManager.syncServers(mcpServers);
    mcpVersion.value++;
  }

  // --- 会话管理 ---

  void createNewSession([String? title]) {
    final id = 'sess_${DateTime.now().millisecondsSinceEpoch}';
    sessions.insert(
      0,
      AgentSession(
        id: id,
        title: title ?? '新对话 ${sessions.length + 1}',
        updatedAtMs: DateTime.now().millisecondsSinceEpoch,
      ),
    );
    activeSessionId.value = id;
    _persistSessions();
  }

  void selectSession(String id) {
    activeSessionId.value = id;
    _persistSessions();
  }

  void renameSession(String id, String newTitle) {
    final clean = newTitle.trim();
    if (clean.isEmpty) return;
    final idx = sessions.indexWhere((s) => s.id == id);
    if (idx < 0) return;
    sessions[idx] = sessions[idx].copyWith(
      title: clean,
      updatedAtMs: DateTime.now().millisecondsSinceEpoch,
    );
    _persistSessions();
  }

  AgentSession? deleteSession(String id) {
    final idx = sessions.indexWhere((s) => s.id == id);
    if (idx < 0) return null;
    final target = sessions[idx];
    final now = DateTime.now().millisecondsSinceEpoch;
    final hasMeaningfulData =
        target.messages.isNotEmpty || target.title != '主控对话台';

    if (sessions.length <= 1) {
      if (!hasMeaningfulData) {
        clearActiveSessionMessages();
        return null;
      }
      final trashed = target.copyWith(deletedAtMs: now);
      _insertTrashedSession(trashed);
      final replacementId = 'sess_$now';
      sessions[0] = AgentSession(
        id: replacementId,
        title: '主控对话台',
        updatedAtMs: now,
      );
      activeSessionId.value = replacementId;
      _persistSessions();
      return trashed;
    }

    sessions.removeAt(idx);
    final trashed = target.copyWith(deletedAtMs: now);
    _insertTrashedSession(trashed);
    if (activeSessionId.value == id ||
        !sessions.any((s) => s.id == activeSessionId.value)) {
      activeSessionId.value = sessions.first.id;
    }
    _persistSessions();
    return trashed;
  }

  void _insertTrashedSession(AgentSession trashed) {
    trashedSessions.removeWhere((s) => s.id == trashed.id);
    trashedSessions.insert(0, trashed);
    if (trashedSessions.length > 60) {
      trashedSessions.removeRange(60, trashedSessions.length);
    }
  }

  AgentSession? restoreTrashedSession(String id) {
    final idx = trashedSessions.indexWhere((s) => s.id == id);
    if (idx < 0) return null;
    final trashed = trashedSessions.removeAt(idx);
    final now = DateTime.now().millisecondsSinceEpoch;
    final restored = trashed.copyWith(clearDeletedAtMs: true, updatedAtMs: now);
    sessions.removeWhere((s) => s.id == restored.id);
    sessions.insert(0, restored);
    activeSessionId.value = restored.id;
    _persistSessions();
    return restored;
  }

  void purgeTrashedSession(String id) {
    final prevLen = trashedSessions.length;
    trashedSessions.removeWhere((s) => s.id == id);
    if (trashedSessions.length != prevLen) {
      _persistSessions();
    }
  }

  int restoreAllTrashedSessions() {
    if (trashedSessions.isEmpty) return 0;
    final items = List<AgentSession>.from(trashedSessions);
    trashedSessions.clear();
    final now = DateTime.now().millisecondsSinceEpoch;
    AgentSession? newest;
    for (final t in items.reversed) {
      final restored = t.copyWith(clearDeletedAtMs: true, updatedAtMs: now);
      sessions.removeWhere((s) => s.id == restored.id);
      sessions.insert(0, restored);
      newest = restored;
    }
    if (newest != null) {
      activeSessionId.value = newest.id;
    }
    _persistSessions();
    return items.length;
  }

  int emptySessionTrash() {
    final count = trashedSessions.length;
    if (count == 0) return 0;
    trashedSessions.clear();
    _persistSessions();
    return count;
  }

  void deleteMessageById(String msgId) {
    final cur = activeSession;
    final next = cur.messages.where((m) => m.id != msgId).toList();
    _updateSession(cur.id, next);
  }

  void setPrimaryRoute(AgentRouteTarget target) {
    final cur = routingPolicy.value;
    final oldPrimary = cur.primaryRoute;
    final nextFallbacks = cur.fallbackRoutes
        .where((f) => f != target)
        .toList();
    if (oldPrimary != null &&
        oldPrimary != target &&
        !nextFallbacks.contains(oldPrimary)) {
      nextFallbacks.insert(0, oldPrimary);
    }
    updateRoutingPolicy(
      cur.copyWith(
        primaryRoute: target,
        fallbackRoutes: nextFallbacks,
      ),
    );
  }

  void clearActiveSessionMessages() {
    final cur = activeSession;
    final idx = sessions.indexWhere((s) => s.id == cur.id);
    if (idx >= 0) {
      sessions[idx] = cur.copyWith(
        messages: const [],
        compactionCount: 0,
        updatedAtMs: DateTime.now().millisecondsSinceEpoch,
      );
      _persistSessions();
    }
  }

  Future<void> quickConfigureOpenAiKey({
    required String apiKey,
    String? baseUrl,
    String? primaryModelId,
  }) async {
    await ensureReady();
    final key = apiKey.trim();
    if (key.isEmpty) return;
    final existing = primaryOpenAiChannel;
    if (existing != null) {
      final mergedKeys = <String>{key, ...existing.apiKeys}
          .where((k) => k.trim().isNotEmpty)
          .toList();
      final next = existing.copyWith(
        name: existing.name.replaceAll(' (请填 Key)', ''),
        baseUrl: (baseUrl != null && baseUrl.trim().isNotEmpty)
            ? baseUrl.trim()
            : existing.baseUrl,
        apiKeys: mergedKeys,
        enabled: true,
      );
      upsertChannel(next);
      if (primaryModelId != null && primaryModelId.isNotEmpty) {
        updateRoutingPolicy(
          routingPolicy.value.copyWith(
            primaryRoute: AgentRouteTarget(
              channelId: next.id,
              modelId: primaryModelId,
            ),
          ),
        );
      }
    } else {
      final ch = AgentChannel(
        id: 'ch_openai_default',
        name: 'OpenAI 官方 / 兼容主力渠道',
        kind: AgentChannelKind.openaiCompatible,
        baseUrl: (baseUrl != null && baseUrl.trim().isNotEmpty)
            ? baseUrl.trim()
            : 'https://api.openai.com/v1',
        apiKeys: [key],
        models: [
          AgentModelProfile(
            modelId:
                (primaryModelId != null && primaryModelId.trim().isNotEmpty)
                    ? primaryModelId.trim()
                    : 'gpt-4.1',
            displayName:
                (primaryModelId != null && primaryModelId.trim().isNotEmpty)
                    ? primaryModelId.trim()
                    : 'GPT-4.1',
            contextWindow: 128000,
            supportsVision: true,
            supportsTools: true,
          ),
        ],
      );
      upsertChannel(ch);
      updateRoutingPolicy(
        routingPolicy.value.copyWith(
          primaryRoute: AgentRouteTarget(
            channelId: ch.id,
            modelId: primaryModelId ?? 'qwen3.7-plus',
          ),
        ),
      );
    }
  }

  // --- 交互式对话执行 & 实时状态采集 ---

  Map<String, dynamic> buildLiveClientSnapshot() {
    final noticeSnap = Get.isRegistered<MessageNoticeService>()
        ? Get.find<MessageNoticeService>().latestSnapshot.value
        : null;
    final player = PlPlayerController.instance;
    final hasActiveVideo = player != null && player.cid != null;
    final userName = Accounts.main.isLogin
        ? (Pref.userInfoCache?.uname?.trim().isNotEmpty == true
              ? Pref.userInfoCache!.uname!.trim()
              : 'UID ${Accounts.main.mid}')
        : null;
    final curSession = sessions.firstWhereOrNull(
      (s) => s.id == activeSessionId.value,
    );
    final enabledCrons = scheduledTasks.where((t) => t.enabled).toList();
    enabledCrons.sort((a, b) => a.nextRunAtMs.compareTo(b.nextRunAtMs));
    final nextCron = enabledCrons.firstOrNull;
    final enabledMcpCount = mcpServers.where((m) => m.enabled).length;
    final container = DebianContainerService.instance;
    final proxy = AgentProxyService.instance;
    return {
      if (userName != null) 'self_name': userName,
      'current_route': Get.currentRoute.isEmpty ? '未知/后台' : Get.currentRoute,
      'notice_summary': noticeSnap == null
          ? '暂未刷新（可调 bili_get_notifications 或 bili_get_client_state(refresh_notices: true) 实时查询）'
          : '总未读 ${noticeSnap.total}（回复 ${noticeSnap.reply} / @我 ${noticeSnap.at} / 赞 ${noticeSnap.like} / 私信 ${noticeSnap.whisper} / 系统 ${noticeSnap.sysMsg}）',
      'player_summary': !hasActiveVideo
          ? '未在播放视频'
          : 'bvid=${player.bvid}, cid=${player.cid}, 进度=${player.position.value}s/${player.duration.value}s, 状态=${player.playerStatus.name}, 倍速=${player.playbackSpeed}x',
      'session_summary': curSession != null
          ? '当前会话「${curSession.title}」(消息 ${curSession.messages.length} 条 · 共 ${sessions.length} 个会话)'
          : '共 ${sessions.length} 个会话',
      'cron_summary': enabledCrons.isEmpty
          ? '暂无启用中的定时任务'
          : '已启用 ${enabledCrons.length} 项 · 下次「${nextCron!.name}」约 ${((nextCron.nextRunAtMs - DateTime.now().millisecondsSinceEpoch) / 60000).ceil().clamp(0, 9999)} 分钟后',
      'sandbox_summary': autonomousConfig.value.sandboxDryRun
          ? '已开启 Dry-Run 拦截 · 待审队列 $pendingSandboxCount 项'
          : '直通执行模式（待审 $pendingSandboxCount 项）',
      'mcp_summary':
          '已启用 $enabledMcpCount 个 Server · 已发现工具 ${mcpManager.allToolSchemas.length} 个',
      'container_summary': !container.isEnabled
          ? '未开启'
          : (container.isRunning
                ? '运行中 (${container.config.value.effectiveArch}) · AGY ${container.config.value.antigravityInstalled ? '已安装' : '未安装'}'
                : '已启用(${container.lifecycle.value.name})'),
      'proxy_summary': !proxy.isEnabled
          ? '未开启（直连宿主网络）'
          : (proxy.isRunning.value
                ? '运行中 (${proxy.config.value.activeCore.name} · HTTP:${proxy.effectiveMixedPort})'
                : '已开启但内核未启动'),
    };
  }

  void cancelActiveTurn() {
    _activeGenerationToken++;
    if (isGenerating.value) {
      statusMessage.value = '正在停止生成...';
      isGenerating.value = false;
    }
  }

  AgentBranchGroup? branchGroupForMessage(String msgId) =>
      activeSession.branchGroups.firstWhereOrNull(
        (g) => g.activeHeadMessageId == msgId,
      );

  void switchBranch(String groupId, int targetIndex) {
    final cur = activeSession;
    final gIdx = cur.branchGroups.indexWhere((g) => g.id == groupId);
    if (gIdx < 0) return;
    final group = cur.branchGroups[gIdx];
    if (group.variants.isEmpty) return;
    final nextIdx = targetIndex.clamp(0, group.variants.length - 1);
    if (nextIdx == group.activeIndex) return;

    int anchorPos = -1;
    if (group.anchorMessageId != null) {
      anchorPos =
          cur.messages.indexWhere((m) => m.id == group.anchorMessageId);
      if (anchorPos < 0) return;
    }
    final prefix = cur.messages.take(anchorPos + 1).toList();
    final currentSuffix = cur.messages.skip(anchorPos + 1).toList();

    final updatedVariants = List<List<AgentMessage>>.from(group.variants);
    updatedVariants[group.activeIndex.clamp(0, updatedVariants.length - 1)] =
        currentSuffix;

    final selectedSuffix = updatedVariants[nextIdx];
    final nextMessages = [...prefix, ...selectedSuffix];

    final nextGroups = List<AgentBranchGroup>.from(cur.branchGroups);
    nextGroups[gIdx] = group.copyWith(
      activeIndex: nextIdx,
      variants: updatedVariants,
    );
    _updateSession(
      cur.id,
      nextMessages,
      branchGroups: nextGroups,
    );
  }

  /// 撤回上一轮用户发送与对应 AI 回复，并返回正文/附件/引用供输入框重新编辑
  ({
    String text,
    List<AgentMessagePart> attachments,
    String? quotedMessageId,
    String? quotedPreview,
  })? recallLastTurn() {
    if (isGenerating.value) return null;
    final cur = activeSession;
    if (cur.messages.isEmpty) return null;
    final lastUserIdx =
        cur.messages.lastIndexWhere((m) => m.role == AgentMessageRole.user);
    if (lastUserIdx < 0) return null;

    final userMsg = cur.messages[lastUserIdx];
    final poppedIds =
        cur.messages.sublist(lastUserIdx).map((e) => e.id).toSet();
    final remaining = cur.messages.sublist(0, lastUserIdx);
    final remainingGroups = cur.branchGroups
        .where((g) => !poppedIds.contains(g.activeHeadMessageId))
        .toList();

    _updateSession(
      cur.id,
      remaining,
      branchGroups: remainingGroups,
    );

    return (
      text: userMsg.plainText,
      attachments:
          userMsg.parts.where((p) => p.type != AgentPartType.text).toList(),
      quotedMessageId: userMsg.quotedMessageId,
      quotedPreview: userMsg.quotedPreview,
    );
  }

  /// 从指定消息位置 Fork 一个独立子分支会话
  void forkSessionFromMessage(String msgId) {
    final cur = activeSession;
    final endIdx = cur.messages.indexWhere((m) => m.id == msgId);
    if (endIdx < 0) return;
    final slice = cur.messages.sublist(0, endIdx + 1);
    final newId = 'sess_fork_${DateTime.now().microsecondsSinceEpoch}';
    sessions.insert(
      0,
      AgentSession(
        id: newId,
        title: '${cur.title} · 分支',
        messages: slice,
        updatedAtMs: DateTime.now().millisecondsSinceEpoch,
        parentSessionId: cur.id,
        forkedFromMessageId: msgId,
        forkedFromTitle: cur.title,
      ),
    );
    activeSessionId.value = newId;
    _persistSessions();
  }

  void editAssistantMessageInPlace(String msgId, String newText) {
    final clean = newText.trim();
    if (clean.isEmpty) return;
    final cur = activeSession;
    final idx = cur.messages.indexWhere((m) => m.id == msgId);
    if (idx < 0) return;
    final old = cur.messages[idx];
    final nonTextParts =
        old.parts.where((p) => p.type != AgentPartType.text).toList();
    final nextMsgs = List<AgentMessage>.from(cur.messages);
    nextMsgs[idx] = old.copyWith(
      parts: [AgentMessagePart.text(clean), ...nonTextParts],
      editedAtMs: DateTime.now().millisecondsSinceEpoch,
    );
    _updateSession(cur.id, nextMsgs);
  }

  /// 编辑用户消息并分叉重发，旧对话保留为可切换兄弟分支 `< 1/N >`
  Future<void> editUserMessageAndBranch(
    String msgId,
    String newText, {
    bool resend = true,
    HighRiskConfirmCallback? confirmHighRisk,
  }) async {
    await ensureReady();
    if (isGenerating.value) return;
    final clean = newText.trim();
    if (clean.isEmpty) return;
    final cur = activeSession;
    final idx = cur.messages.indexWhere((m) => m.id == msgId);
    if (idx < 0) return;

    final oldUser = cur.messages[idx];
    final anchorId = idx > 0 ? cur.messages[idx - 1].id : null;
    final prefix = cur.messages.take(idx).toList();
    final oldTail = cur.messages.skip(idx).toList();

    final nonTextAtts =
        oldUser.parts.where((p) => p.type != AgentPartType.text).toList();
    final editedUser = AgentMessage(
      id: 'usr_${DateTime.now().microsecondsSinceEpoch}',
      role: AgentMessageRole.user,
      createdAtMs: DateTime.now().millisecondsSinceEpoch,
      editedAtMs: DateTime.now().millisecondsSinceEpoch,
      quotedMessageId: oldUser.quotedMessageId,
      quotedPreview: oldUser.quotedPreview,
      parts: [AgentMessagePart.text(clean), ...nonTextAtts],
    );

    final existingGIdx = cur.branchGroups.indexWhere(
      (g) => g.anchorMessageId == anchorId && g.activeHeadMessageId == msgId,
    );
    final nextGroups = List<AgentBranchGroup>.from(cur.branchGroups);
    int newGroupIdx = existingGIdx;
    if (existingGIdx >= 0) {
      final g = nextGroups[existingGIdx];
      final variants = List<List<AgentMessage>>.from(g.variants);
      variants[g.activeIndex.clamp(0, variants.length - 1)] = oldTail;
      variants.add([editedUser]);
      nextGroups[existingGIdx] = g.copyWith(
        activeIndex: variants.length - 1,
        variants: variants,
      );
    } else {
      newGroupIdx = nextGroups.length;
      nextGroups.add(
        AgentBranchGroup(
          id: 'br_${DateTime.now().microsecondsSinceEpoch}',
          anchorMessageId: anchorId,
          activeIndex: 1,
          variants: [oldTail, [editedUser]],
        ),
      );
    }

    _updateSession(
      cur.id,
      [...prefix, editedUser],
      branchGroups: nextGroups,
    );

    if (!resend) return;
    await _runTurnOnCurrentSession(
      confirmHighRisk: confirmHighRisk,
      branchGroupIdxToSync: newGroupIdx,
      branchAnchorCount: prefix.length,
    );
  }

  /// 对指定消息重新生成回复，形成同位分支 `< 1/N >`（支持切换模型重生成）
  Future<void> regenerateFromMessage(
    String targetMsgId, {
    AgentRouteTarget? overrideRoute,
    HighRiskConfirmCallback? confirmHighRisk,
  }) async {
    await ensureReady();
    if (isGenerating.value) return;
    final cur = activeSession;
    final idx = cur.messages.indexWhere((m) => m.id == targetMsgId);
    if (idx < 0) return;

    int userIdx = idx;
    if (cur.messages[idx].role != AgentMessageRole.user) {
      userIdx = idx - 1;
      while (userIdx >= 0 && cur.messages[userIdx].role != AgentMessageRole.user) {
        userIdx--;
      }
    }
    if (userIdx < 0) return;

    final replyStart = userIdx + 1;
    final anchorId = cur.messages[userIdx].id;
    final prefix = cur.messages.take(replyStart).toList();
    final oldTail = cur.messages.skip(replyStart).toList();

    final existingGIdx = cur.branchGroups.indexWhere(
      (g) => g.anchorMessageId == anchorId,
    );
    final nextGroups = List<AgentBranchGroup>.from(cur.branchGroups);
    int branchGroupIdxToSync = existingGIdx;
    if (oldTail.isNotEmpty) {
      if (existingGIdx >= 0) {
        final g = nextGroups[existingGIdx];
        final variants = List<List<AgentMessage>>.from(g.variants);
        variants[g.activeIndex.clamp(0, variants.length - 1)] = oldTail;
        variants.add(const []);
        nextGroups[existingGIdx] = g.copyWith(
          activeIndex: variants.length - 1,
          variants: variants,
        );
      } else {
        branchGroupIdxToSync = nextGroups.length;
        nextGroups.add(
          AgentBranchGroup(
            id: 'br_${DateTime.now().microsecondsSinceEpoch}',
            anchorMessageId: anchorId,
            activeIndex: 1,
            variants: [oldTail, const []],
          ),
        );
      }
    }

    _updateSession(cur.id, prefix, branchGroups: nextGroups);
    await _runTurnOnCurrentSession(
      confirmHighRisk: confirmHighRisk,
      overrideRoute: overrideRoute,
      branchGroupIdxToSync: oldTail.isNotEmpty ? branchGroupIdxToSync : null,
      branchAnchorCount: prefix.length,
    );
  }

  Future<void> regenerateLastResponse({
    HighRiskConfirmCallback? confirmHighRisk,
  }) async {
    await ensureReady();
    if (isGenerating.value) return;
    final cur = activeSession;
    if (cur.messages.isEmpty) return;
    await regenerateFromMessage(
      cur.messages.last.id,
      confirmHighRisk: confirmHighRisk,
    );
  }

  Future<void> sendUserMessage(
    String text, {
    List<AgentMessagePart> attachments = const [],
    String? quotedMessageId,
    String? quotedPreview,
    AgentRouteTarget? overrideRoute,
    HighRiskConfirmCallback? confirmHighRisk,
  }) async {
    await ensureReady();
    final trimmed = text.trim();
    if ((trimmed.isEmpty && attachments.isEmpty) || isGenerating.value) return;

    final cur = activeSession;
    final effectiveText = (quotedPreview != null && quotedPreview.trim().isNotEmpty)
        ? '> 引用上下文：${quotedPreview.trim()}\n\n$trimmed'
        : trimmed;
    final userMsg = AgentMessage(
      id: 'usr_${DateTime.now().microsecondsSinceEpoch}',
      role: AgentMessageRole.user,
      createdAtMs: DateTime.now().millisecondsSinceEpoch,
      quotedMessageId: quotedMessageId,
      quotedPreview: quotedPreview,
      parts: [
        if (effectiveText.isNotEmpty) AgentMessagePart.text(effectiveText),
        ...attachments,
      ],
    );
    final updatedTitle =
        cur.messages.isEmpty && trimmed.isNotEmpty
            ? (trimmed.length > 18 ? '${trimmed.substring(0, 18)}...' : trimmed)
            : cur.title;

    final nextHistory = [...cur.messages, userMsg];
    _updateSession(cur.id, nextHistory, title: updatedTitle);

    await _runTurnOnCurrentSession(
      overrideRoute: overrideRoute,
      confirmHighRisk: confirmHighRisk,
    );
  }

  Future<void> _runTurnOnCurrentSession({
    AgentRouteTarget? overrideRoute,
    HighRiskConfirmCallback? confirmHighRisk,
    int? branchGroupIdxToSync,
    int? branchAnchorCount,
  }) async {
    final myToken = ++_activeGenerationToken;
    isGenerating.value = true;
    _clearStreamingBuffers();
    streamingText.value = '';
    streamingReasoning.value = '';
    statusMessage.value = '正在思考并调度模型...';
    liveEvents.clear();
    currentPlanSteps.clear();

    final cur = activeSession;
    final nextHistory = List<AgentMessage>.from(cur.messages);

    try {
      final liveSnapshot = buildLiveClientSnapshot();
      final sysPrompt = AgentPrompts.buildCoreSystemPrompt(
        config: autonomousConfig.value,
        availableSkills: skillRegistry.skills,
        recentMemories: memoryStore.listAll(),
        isAutonomousTurn: false,
        selfMid: Accounts.main.isLogin ? Accounts.main.mid : null,
        selfName: Accounts.main.isLogin ? Pref.userInfoCache?.uname : null,
        liveClientSnapshot: liveSnapshot,
        hasContainerEnabled: DebianContainerService.instance.isEnabled,
        hasProxyEnabled: AgentProxyService.instance.isEnabled,
      );

      final outcome = await runtime.runConversationTurn(
        historyMessages: nextHistory,
        systemPrompt: sysPrompt,
        allowWrite: true,
        allowSubagent: true,
        allowBurst: true,
        isAutonomousContext: false,
        overridePrimary: overrideRoute,
        confirmHighRisk: confirmHighRisk,
        usageSource: 'chat',
        sessionId: cur.id,
        isCancelled: () => _activeGenerationToken != myToken,
        onEvent: (ev) {
          if (_activeGenerationToken != myToken) return;
          _handleTurnEvent(ev);
        },
      );

      List<AgentBranchGroup>? syncedGroups;
      if (branchGroupIdxToSync != null && branchAnchorCount != null) {
        final latest = activeSession;
        if (branchGroupIdxToSync >= 0 &&
            branchGroupIdxToSync < latest.branchGroups.length) {
          final g = latest.branchGroups[branchGroupIdxToSync];
          final variants = List<List<AgentMessage>>.from(g.variants);
          variants[g.activeIndex.clamp(0, variants.length - 1)] =
              outcome.updatedMessages.skip(branchAnchorCount).toList();
          syncedGroups = List<AgentBranchGroup>.from(latest.branchGroups);
          syncedGroups[branchGroupIdxToSync] = g.copyWith(variants: variants);
        }
      }

      _updateSession(
        cur.id,
        outcome.updatedMessages,
        compactionDelta: outcome.compacted ? 1 : 0,
        lastPromptTokens: outcome.lastPromptTokens,
        branchGroups: syncedGroups,
      );
      statusMessage.value = '完成';
    } on AgentCancelledException {
      _flushStreamingBuffers();
      final partial = streamingText.value.trim();
      final partialReasoning = streamingReasoning.value.trim();
      if (partial.isNotEmpty || partialReasoning.isNotEmpty) {
        final stoppedMsg = AgentMessage(
          id: 'stop_${DateTime.now().microsecondsSinceEpoch}',
          role: AgentMessageRole.assistant,
          createdAtMs: DateTime.now().millisecondsSinceEpoch,
          parts: [
            if (partialReasoning.isNotEmpty)
              AgentMessagePart.reasoning(partialReasoning),
            AgentMessagePart.text(
              '${partial.isNotEmpty ? '$partial\n\n' : ''}[已手动停止生成]',
            ),
          ],
        );
        _updateSession(cur.id, [...activeSession.messages, stoppedMsg]);
      }
      statusMessage.value = '已停止生成';
    } catch (e) {
      _flushStreamingBuffers();
      final partial = streamingText.value.trim();
      final partialReasoning = streamingReasoning.value.trim();
      _handleTurnEvent(
        AgentTurnEvent(
          kind: AgentTurnEventKind.error,
          message: '$e',
        ),
      );
      final errAssistant = AgentMessage(
        id: 'err_${DateTime.now().microsecondsSinceEpoch}',
        role: AgentMessageRole.assistant,
        createdAtMs: DateTime.now().millisecondsSinceEpoch,
        parts: [
          if (partialReasoning.isNotEmpty)
            AgentMessagePart.reasoning(partialReasoning),
          AgentMessagePart.text(
            '${partial.isNotEmpty ? '$partial\n\n' : ''}执行遇到异常：\n$e',
          ),
        ],
      );
      _updateSession(cur.id, [...activeSession.messages, errAssistant]);
      statusMessage.value = '执行出错';
    } finally {
      if (_activeGenerationToken == myToken) {
        _clearStreamingBuffers();
        isGenerating.value = false;
        streamingText.value = '';
        streamingReasoning.value = '';
      }
    }
  }

  /// 手动一键压缩当前会话上下文
  Future<CompactionResult> compactActiveSessionNow() async {
    await ensureReady();
    final cur = activeSession;
    final policy = routingPolicy.value;
    final firstRoute = policy.orderedChain().firstOrNull;
    var ctxWindow = 128000;
    var outReserve = 4096;
    if (firstRoute != null) {
      final ch = channels.firstWhereOrNull((c) => c.id == firstRoute.channelId);
      final m = ch?.findModel(firstRoute.modelId);
      if (m != null) {
        ctxWindow = m.contextWindow;
        outReserve = m.maxOutputTokens;
      }
    }
    final res = await compactor.compactIfNeeded(
      messages: cur.messages,
      contextWindow: ctxWindow,
      outputReserve: outReserve,
      thresholdRatio: autonomousConfig.value.compactionThreshold,
      keepRecentMessages: autonomousConfig.value.keepRecentMessages,
      toolTrimLength: autonomousConfig.value.toolTrimLength,
      force: true,
    );
    if (res.wasCompacted) {
      _updateSession(cur.id, res.messages, compactionDelta: 1);
    }
    return res;
  }

  void _clearStreamingBuffers() {
    _streamFlushTimer?.cancel();
    _streamFlushTimer = null;
    _pendingStreamText.clear();
    _pendingStreamReasoning.clear();
  }

  void _flushStreamingBuffers() {
    _streamFlushTimer?.cancel();
    _streamFlushTimer = null;
    if (_pendingStreamText.isNotEmpty) {
      streamingText.value += _pendingStreamText.toString();
      _pendingStreamText.clear();
    }
    if (_pendingStreamReasoning.isNotEmpty) {
      streamingReasoning.value += _pendingStreamReasoning.toString();
      _pendingStreamReasoning.clear();
    }
  }

  void _scheduleStreamingFlush() {
    _streamFlushTimer ??= Timer(const Duration(milliseconds: 45), () {
      _flushStreamingBuffers();
    });
  }

  void _handleTurnEvent(AgentTurnEvent ev) {
    liveEvents.add(ev);
    if (liveEvents.length > 80) {
      liveEvents.removeRange(0, liveEvents.length - 80);
    }
    switch (ev.kind) {
      case AgentTurnEventKind.textDelta:
        _pendingStreamText.write(ev.message);
        _scheduleStreamingFlush();
      case AgentTurnEventKind.reasoningDelta:
        _pendingStreamReasoning.write(ev.message);
        _scheduleStreamingFlush();
      case AgentTurnEventKind.retry:
      case AgentTurnEventKind.failover:
        _clearStreamingBuffers();
        streamingText.value = '';
        streamingReasoning.value = '';
        if (ev.message.isNotEmpty) statusMessage.value = ev.message;
      case AgentTurnEventKind.status:
        if (ev.payload?['resetStreamText'] == true) {
          _flushStreamingBuffers();
          streamingText.value = '';
          if (streamingReasoning.value.isNotEmpty &&
              !streamingReasoning.value.endsWith('\n\n---\n\n')) {
            streamingReasoning.value += '\n\n---\n\n';
          }
        }
        if (ev.message.isNotEmpty) statusMessage.value = ev.message;
      case AgentTurnEventKind.compaction:
        statusMessage.value = ev.message;
      case AgentTurnEventKind.toolCallStart:
        _flushStreamingBuffers();
        statusMessage.value = '正在执行工具: ${ev.message}';
      case AgentTurnEventKind.toolCallDone:
        _flushStreamingBuffers();
        statusMessage.value = '工具 ${ev.message} 完成';
      default:
        break;
    }
  }

  void _updateSession(
    String id,
    List<AgentMessage> messages, {
    String? title,
    int compactionDelta = 0,
    int? lastPromptTokens,
    List<AgentBranchGroup>? branchGroups,
  }) {
    final idx = sessions.indexWhere((s) => s.id == id);
    if (idx < 0) return;
    final old = sessions[idx];
    sessions[idx] = old.copyWith(
      title: title ?? old.title,
      messages: messages,
      updatedAtMs: DateTime.now().millisecondsSinceEpoch,
      compactionCount: old.compactionCount + compactionDelta,
      lastKnownPromptTokens: lastPromptTokens ?? old.lastKnownPromptTokens,
      branchGroups: branchGroups ?? old.branchGroups,
    );
    _persistSessions();
  }

  // --- 心跳 & 自主接管调度 ---

  void _bindNoticeStream() {
    _noticeSub?.cancel();
    if (Get.isRegistered<MessageNoticeService>()) {
      final svc = Get.find<MessageNoticeService>();
      _noticeSub = svc.deltaStream.listen(_onNoticeDelta);
    }
  }

  void _rescheduleHeartbeat() {
    _heartbeatTimer?.cancel();
    final cfg = autonomousConfig.value;
    if (!cfg.heartbeatEnabled && !cfg.enabled) return;
    final secs = cfg.heartbeatIntervalSeconds.clamp(60, 86400);
    _heartbeatTimer = Timer.periodic(
      Duration(seconds: secs),
      (_) => triggerHeartbeat(reason: 'scheduled_timer'),
    );
  }

  Future<void> _onNoticeDelta(NoticeDeltaEvent delta) async {
    final cfg = autonomousConfig.value;
    if (!cfg.enabled || !cfg.autoReactToNotifications) return;
    if (isGenerating.value || _heartbeatRunning) return;

    final totalPending =
        delta.snapshot.reply + delta.snapshot.at + delta.snapshot.whisper;
    if (totalPending >= cfg.burstThreshold) {
      unawaited(runBurstReplyNow());
      return;
    }
    unawaited(
      triggerHeartbeat(
        reason: 'new_notice_delta:${delta.buildSummary()}',
      ),
    );
  }

  Future<String> triggerHeartbeat({String reason = 'manual_trigger'}) async {
    await ensureReady();
    final cfg = autonomousConfig.value;
    if (_heartbeatRunning) return '上次心跳仍在运行中';
    if (isGenerating.value) {
      return '前景用户对话进行中，已顺延本次心跳';
    }
    if (reason == 'scheduled_timer' &&
        AutonomousGovernor.isWithinQuietHours(cfg, DateTime.now())) {
      return '当前处于静默免打扰时段';
    }

    _heartbeatRunning = true;
    lastHeartbeatAtMs.value = DateTime.now().millisecondsSinceEpoch;
    try {
      // 主动预采样客户端现场状态（未读通知 + 创作中心近况 + 近期心跳记忆），避免唤醒空转
      final briefingLines = <String>[];
      var unreadTotal = 0;
      if (Accounts.main.isLogin) {
        try {
          if (Get.isRegistered<MessageNoticeService>()) {
            await Get.find<MessageNoticeService>()
                .checkOnce()
                .timeout(const Duration(seconds: 4));
          }
          final unreadRes = await MsgHttp.msgFeedUnread()
              .timeout(const Duration(seconds: 4));
          if (unreadRes case Success(:final response)) {
            unreadTotal = response.reply + response.at + response.like;
            briefingLines.add(
              '- 未读消息核验：回复 ${response.reply} 条，@我 ${response.at} 条，收赞 ${response.like} 条',
            );
          }
        } catch (_) {}

        try {
          final msRes = await CreatorHttp.manuscripts(ps: 3)
              .timeout(const Duration(seconds: 4));
          if (msRes case Success(:final response) when response.items.isNotEmpty) {
            final latest = response.items.first;
            briefingLines.add(
              '- 最新投稿《${latest.title}》(${latest.bvid}): 播放 ${latest.stat.view} / 评论 ${latest.stat.reply} / 审核 ${latest.stateDesc}',
            );
          }
        } catch (_) {}
      }

      final recentHbAudits = auditLogs
          .where((e) => e.category == 'heartbeat' || e.category == 'autonomous')
          .take(3)
          .map((e) => '  • [${e.action}] ${e.summary}')
          .toList();

      final briefingBlock = [
        '[实时自主心跳唤醒 | 触发原因: $reason | 能动性档位: ${cfg.autonomyInitiative}/3]',
        '### 当前公开发言权限边界：\n'
            '- 冲浪主动发表主评论: ${cfg.heartbeatAllowSurfComment ? "已开启" : "已关闭（禁止对推荐/他人视频发主评）"}\n'
            '- 自动回复他人视频楼中楼: ${cfg.heartbeatAllowThirdPartyReply ? "已开启" : "已关闭（仅处理本人稿件评论与私信，禁止替主人在他人评论区接话）"}\n'
            '- 主动发布动态: ${cfg.heartbeatAllowPublishDynamic ? "已开启" : "已关闭（禁止自动发动态）"}',
        if (briefingLines.isNotEmpty) '### 预采样现场简报：\n${briefingLines.join('\n')}',
        if (recentHbAudits.isNotEmpty)
          '### 近期巡检足迹：\n${recentHbAudits.join('\n')}',
        unreadTotal > 0 || cfg.autonomyInitiative >= 2
            ? '### 行动指令：\n请核查未读互动（严守第三方楼中楼边界）、创作中心数据与推荐视频看片感悟；可将有价值发现点赞并写入长期记忆 MEMORY.md。严禁违反上方公开发言开关强行发评论或动态；若无需要外部写入的事项，只做内部观察或输出 HEARTBEAT_OK 即可。'
            : '### 行动指令：\n请先调用只读工具扫描后再决策是否行动；无需写入时输出 HEARTBEAT_OK。',
      ].join('\n\n');

      final sysPrompt = AgentPrompts.buildCoreSystemPrompt(
        config: cfg,
        availableSkills: skillRegistry.skills,
        recentMemories: memoryStore.listAll(),
        isAutonomousTurn: true,
        selfMid: Accounts.main.isLogin ? Accounts.main.mid : null,
        selfName: Accounts.main.isLogin ? Pref.userInfoCache?.uname : null,
        liveClientSnapshot: buildLiveClientSnapshot(),
        allowWriteTools: cfg.enabled,
        hasContainerEnabled: DebianContainerService.instance.isEnabled,
        hasProxyEnabled: AgentProxyService.instance.isEnabled,
      );
      final outcome = await runtime.runConversationTurn(
        historyMessages: [
          AgentMessage(
            id: 'hb_${DateTime.now().microsecondsSinceEpoch}',
            role: AgentMessageRole.user,
            createdAtMs: DateTime.now().millisecondsSinceEpoch,
            parts: [AgentMessagePart.text(briefingBlock)],
          ),
        ],
        systemPrompt: sysPrompt,
        allowWrite: cfg.enabled,
        allowSubagent: true,
        allowBurst: true,
        isAutonomousContext: true,
        usageSource: 'heartbeat',
        maxSteps: 10,
      );

      final text = outcome.finalText.trim();
      final silentOk = text == 'HEARTBEAT_OK' || text.endsWith('HEARTBEAT_OK');
      _appendAudit(
        AgentAuditEntry(
          id: 'hb_audit_${DateTime.now().microsecondsSinceEpoch}',
          timestampMs: DateTime.now().millisecondsSinceEpoch,
          category: 'heartbeat',
          action: silentOk ? 'heartbeat_ok' : 'heartbeat_action',
          summary: silentOk
              ? '心跳巡检平静 ($reason)'
              : '心跳巡检执行完成 ($reason)',
          detail: text,
        ),
      );
      return text;
    } catch (e) {
      _appendAudit(
        AgentAuditEntry(
          id: 'hb_err_${DateTime.now().microsecondsSinceEpoch}',
          timestampMs: DateTime.now().millisecondsSinceEpoch,
          category: 'heartbeat',
          action: 'heartbeat_error',
          summary: '心跳执行异常: $e',
          success: false,
        ),
      );
      return '心跳异常: $e';
    } finally {
      _heartbeatRunning = false;
    }
  }

  /// 后台静默/定时直调任务执行入口（无需打开 UI 页面，全权调用客户端读写能力）
  Future<String> runBackgroundInstruction(
    String instruction, {
    bool allowWrite = true,
    bool isAutonomous = true,
    int maxSteps = 12,
  }) async {
    await ensureReady();
    final cfg = autonomousConfig.value;
    final sysPrompt = AgentPrompts.buildCoreSystemPrompt(
      config: cfg,
      availableSkills: skillRegistry.skills,
      recentMemories: memoryStore.listAll(),
      isAutonomousTurn: isAutonomous,
      selfMid: Accounts.main.isLogin ? Accounts.main.mid : null,
      selfName: Accounts.main.isLogin ? Pref.userInfoCache?.uname : null,
      liveClientSnapshot: buildLiveClientSnapshot(),
      allowWriteTools: allowWrite,
      hasContainerEnabled: DebianContainerService.instance.isEnabled,
      hasProxyEnabled: AgentProxyService.instance.isEnabled,
    );
    final outcome = await runtime.runConversationTurn(
      historyMessages: [
        AgentMessage(
          id: 'bg_${DateTime.now().microsecondsSinceEpoch}',
          role: AgentMessageRole.user,
          createdAtMs: DateTime.now().millisecondsSinceEpoch,
          parts: [AgentMessagePart.text(instruction)],
        ),
      ],
      systemPrompt: sysPrompt,
      allowWrite: allowWrite,
      allowSubagent: true,
      allowBurst: true,
      isAutonomousContext: isAutonomous,
      maxSteps: maxSteps,
    );
    _appendAudit(
      AgentAuditEntry(
        id: 'bg_audit_${DateTime.now().microsecondsSinceEpoch}',
        timestampMs: DateTime.now().millisecondsSinceEpoch,
        category: 'background',
        action: 'background_instruction',
        summary: '后台任务执行完成',
        detail: outcome.finalText,
      ),
    );
    return outcome.finalText;
  }

  /// 多线程并发批量处理未读评论/@/私信（也可在 UI 直接一键触发）
  Future<BurstJobSnapshot> runBurstReplyNow({
    List<String> sources = const ['reply', 'at', 'dm'],
    int maxItems = 40,
    int? concurrency,
    String extraInstruction = '',
  }) async {
    await ensureReady();
    final cfg = autonomousConfig.value;
    final items = await BurstWorkerPool.collectUnreadBurstItems(
      sources: sources,
      maxItems: maxItems,
      allowThirdPartyReply: cfg.heartbeatAllowThirdPartyReply,
    );
    final snap = await _burstPool.runBurst(
      runtime: runtime,
      config: cfg,
      policy: routingPolicy.value,
      items: items,
      concurrency: concurrency ?? cfg.burstConcurrency,
      extraInstruction: extraInstruction,
      selfName: Accounts.main.isLogin ? Pref.userInfoCache?.uname : null,
      liveClientSnapshot: buildLiveClientSnapshot(),
      onProgress: (s) => activeBurstSnapshot.value = s,
    );
    _appendAudit(
      AgentAuditEntry(
        id: 'burst_${DateTime.now().microsecondsSinceEpoch}',
        timestampMs: DateTime.now().millisecondsSinceEpoch,
        category: 'burst',
        action: 'burst_worker_pool',
        summary:
            '多线程批量处理完成：分片 ${snap.totalShards} | 回复 ${snap.repliedCount} | 跳过 ${snap.skippedCount} | 失败 ${snap.failedCount}',
      ),
    );
    return snap;
  }

  // --- 子代理与并发调用回调 ---

  Future<String> _spawnSubagent({
    required String task,
    required String role,
    String? modelTier,
    bool allowWrite = false,
    bool background = false,
    int depth = 1,
  }) async {
    final id = 'sub_${DateTime.now().microsecondsSinceEpoch}_${subagents.length}';
    final cfg = autonomousConfig.value;
    final policy = routingPolicy.value;
    final routeOverride = modelTier == 'fast' ? policy.subagentDefaultRoute : null;

    final snap = SubagentSnapshot(
      id: id,
      role: role,
      task: task,
      depth: depth,
      state: 'running',
      routeUsed: routeOverride?.modelId,
      startedAtMs: DateTime.now().millisecondsSinceEpoch,
    );
    subagents.insert(0, snap);
    if (subagents.length > 40) subagents.removeLast();

    Future<String> executeSub() async {
      try {
        final outcome = await runtime.runConversationTurn(
          historyMessages: [
            AgentMessage(
              id: 'sub_msg_$id',
              role: AgentMessageRole.user,
              createdAtMs: DateTime.now().millisecondsSinceEpoch,
              parts: [AgentMessagePart.text(task)],
            ),
          ],
          systemPrompt: AgentPrompts.buildSubagentPrompt(
            role: role,
            extraGuidance: '人设要求：${cfg.personaPrompt}',
            allowWriteTools: allowWrite,
            liveClientSnapshot: buildLiveClientSnapshot(),
          ),
          allowWrite: allowWrite,
          allowSubagent: depth < 2,
          allowBurst: false,
          isAutonomousContext: false,
          currentDepth: depth,
          maxSteps: 8,
          usageSource: 'subagent',
          sessionId: id,
          overridePrimary: routeOverride,
        );
        final idx = subagents.indexWhere((s) => s.id == id);
        if (idx >= 0) {
          subagents[idx] = subagents[idx].copyWith(
            state: 'completed',
            resultSummary: outcome.finalText,
            finishedAtMs: DateTime.now().millisecondsSinceEpoch,
          );
        }
        return outcome.finalText;
      } catch (e) {
        final idx = subagents.indexWhere((s) => s.id == id);
        if (idx >= 0) {
          subagents[idx] = subagents[idx].copyWith(
            state: 'failed',
            resultSummary: '$e',
            finishedAtMs: DateTime.now().millisecondsSinceEpoch,
          );
        }
        return jsonEncode({'error': '子代理 $id 失败: $e'});
      }
    }

    final future = executeSub();
    _subagentFutures[id] = future;

    if (background) {
      unawaited(future);
      return jsonEncode({
        'subagent_id': id,
        'status': 'running',
        'message': '子代理已在后台运行，可用 check_subagent(subagent_id: "$id") 查看产出',
      });
    }

    final res = await future;
    return jsonEncode({
      'subagent_id': id,
      'role': role,
      'status': 'completed',
      'result': res,
    });
  }

  Future<String> _checkSubagent(String id) async {
    final s = subagents.firstWhereOrNull((e) => e.id == id);
    if (s == null) {
      return jsonEncode({'error': '未找到子代理 ID: $id'});
    }
    return jsonEncode({
      'subagent_id': s.id,
      'role': s.role,
      'state': s.state,
      'result': s.resultSummary,
    });
  }

  Future<String> _dispatchBurst({
    required List<String> sources,
    int maxItems = 40,
    int concurrency = 4,
    String extraInstruction = '',
  }) async {
    final snap = await runBurstReplyNow(
      sources: sources,
      maxItems: maxItems,
      concurrency: concurrency,
      extraInstruction: extraInstruction,
    );
    return jsonEncode({
      'job_id': snap.jobId,
      'total_items': snap.totalItems,
      'total_shards': snap.totalShards,
      'replied_shards': snap.repliedCount,
      'skipped_items': snap.skippedCount,
      'failed_items': snap.failedCount,
      'details': snap.results
          .map(
            (r) => {
              'shard': r.shardKey,
              'worker': r.workerIndex,
              'replied': r.repliedCount,
              'skipped': r.skippedCount,
              'note': r.note.length > 180
                  ? '${r.note.substring(0, 180)}...'
                  : r.note,
            },
          )
          .toList(),
    });
  }

  void _rescheduleCronTimer() {
    _cronTimer?.cancel();
    if (!scheduledTasks.any((t) => t.enabled)) return;
    _cronTimer = Timer.periodic(
      const Duration(seconds: 30),
      (_) => _tickScheduledTasks(),
    );
  }

  Future<void> _tickScheduledTasks() async {
    if (_cronTickRunning || isGenerating.value || _heartbeatRunning) return;
    final cfg = autonomousConfig.value;
    if (AutonomousGovernor.isWithinQuietHours(cfg, DateTime.now())) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    final dueIds = scheduledTasks
        .where((t) {
          if (!t.enabled) return false;
          if (t.nextRunAtMs > 0) return now >= t.nextRunAtMs;
          final last = t.lastRunAtMs ?? 0;
          return last <= 0 || now - last >= t.intervalMinutes * 60 * 1000;
        })
        .map((t) => t.id)
        .toList();
    if (dueIds.isEmpty) return;

    _cronTickRunning = true;
    try {
      for (final id in dueIds) {
        if (isGenerating.value) break;
        await runScheduledTaskNow(id);
      }
    } finally {
      _cronTickRunning = false;
    }
  }

  Future<AgentScheduledTask> createScheduledTask({
    required String name,
    required String prompt,
    int intervalMinutes = 60,
    bool oneShot = false,
    bool allowWrite = false,
    bool enabled = true,
  }) async {
    await ensureReady();
    final now = DateTime.now().millisecondsSinceEpoch;
    final clamped = intervalMinutes.clamp(5, 10080);
    final task = AgentScheduledTask(
      id: 'cron_${DateTime.now().microsecondsSinceEpoch}',
      name: name.trim(),
      prompt: prompt.trim(),
      intervalMinutes: clamped,
      oneShot: oneShot,
      allowWrite: allowWrite,
      enabled: enabled,
      createdAtMs: now,
      nextRunAtMs: now + clamped * 60 * 1000,
    );
    scheduledTasks.add(task);
    _persistScheduledTasks();
    _rescheduleCronTimer();
    return task;
  }

  Future<bool> toggleScheduledTask(String id, bool enabled) async {
    await ensureReady();
    final idx = scheduledTasks.indexWhere((t) => t.id == id);
    if (idx < 0) return false;
    final cur = scheduledTasks[idx];
    final now = DateTime.now().millisecondsSinceEpoch;
    scheduledTasks[idx] = cur.copyWith(
      enabled: enabled,
      nextRunAtMs: enabled && cur.nextRunAtMs <= now
          ? now + cur.intervalMinutes * 60 * 1000
          : cur.nextRunAtMs,
    );
    _persistScheduledTasks();
    _rescheduleCronTimer();
    return true;
  }

  Future<bool> deleteScheduledTask(String id) async {
    await ensureReady();
    final before = scheduledTasks.length;
    scheduledTasks.removeWhere((t) => t.id == id);
    if (scheduledTasks.length == before) return false;
    _persistScheduledTasks();
    _rescheduleCronTimer();
    return true;
  }

  Future<String> runScheduledTaskNow(String id) async {
    await ensureReady();
    final idx = scheduledTasks.indexWhere((t) => t.id == id);
    if (idx < 0) return '未找到定时任务: $id';
    final task = scheduledTasks[idx];
    final now = DateTime.now().millisecondsSinceEpoch;
    if (!hasRunnableRoute) {
      final err = '未配置可用模型 API Key 或 ACP 主路由，定时任务「${task.name}」跳过';
      scheduledTasks[idx] = task.copyWith(
        lastRunAtMs: now,
        nextRunAtMs: now + task.intervalMinutes * 60 * 1000,
        lastResultSummary: err,
      );
      _persistScheduledTasks();
      return err;
    }

    try {
      final sysPrompt = AgentPrompts.buildCoreSystemPrompt(
        config: autonomousConfig.value,
        availableSkills: skillRegistry.skills,
        recentMemories: memoryStore.listAll(),
        isAutonomousTurn: task.allowWrite,
        selfMid: Accounts.main.isLogin ? Accounts.main.mid : null,
        selfName: Accounts.main.isLogin ? Pref.userInfoCache?.uname : null,
        liveClientSnapshot: buildLiveClientSnapshot(),
        allowWriteTools: task.allowWrite,
        allowBurstTools: false,
        hasContainerEnabled: DebianContainerService.instance.isEnabled,
        hasProxyEnabled: AgentProxyService.instance.isEnabled,
      );
      final outcome = await runtime.runConversationTurn(
        historyMessages: [
          AgentMessage(
            id: 'cron_usr_${DateTime.now().microsecondsSinceEpoch}',
            role: AgentMessageRole.user,
            createdAtMs: now,
            parts: [
              AgentMessagePart.text(
                '[定时任务触发：${task.name} (每 ${task.intervalMinutes} 分钟)]\n${task.prompt}',
              ),
            ],
          ),
        ],
        systemPrompt: sysPrompt,
        allowWrite: task.allowWrite,
        allowSubagent: true,
        allowBurst: false,
        isAutonomousContext: task.allowWrite,
        maxSteps: 16,
        usageSource: 'cron',
        sessionId: 'cron_${task.id}',
      );
      final clipped = outcome.finalText.length > 280
          ? '${outcome.finalText.substring(0, 280)}...'
          : outcome.finalText;
      final doneAt = DateTime.now().millisecondsSinceEpoch;
      final latestIdx = scheduledTasks.indexWhere((t) => t.id == id);
      if (latestIdx >= 0) {
        final curTask = scheduledTasks[latestIdx];
        scheduledTasks[latestIdx] = curTask.copyWith(
          lastRunAtMs: doneAt,
          nextRunAtMs: doneAt + curTask.intervalMinutes * 60 * 1000,
          runCount: curTask.runCount + 1,
          enabled: curTask.oneShot ? false : curTask.enabled,
          lastResultSummary: clipped,
        );
        _persistScheduledTasks();
        _rescheduleCronTimer();
      }
      _appendAudit(
        AgentAuditEntry(
          id: 'cron_run_${DateTime.now().microsecondsSinceEpoch}',
          timestampMs: doneAt,
          category: 'autonomous',
          action: 'cron_run',
          summary: '定时任务「${task.name}」执行完成',
          targetId: task.id,
          detail: clipped,
        ),
      );
      return clipped;
    } catch (e) {
      final failAt = DateTime.now().millisecondsSinceEpoch;
      final latestIdx = scheduledTasks.indexWhere((t) => t.id == id);
      if (latestIdx >= 0) {
        final curTask = scheduledTasks[latestIdx];
        scheduledTasks[latestIdx] = curTask.copyWith(
          lastRunAtMs: failAt,
          nextRunAtMs: failAt + curTask.intervalMinutes * 60 * 1000,
          lastResultSummary: '执行失败: $e',
        );
        _persistScheduledTasks();
      }
      return '定时任务执行失败: $e';
    }
  }

  Future<String> _handleManageSchedule(Map<String, dynamic> args) async {
    final action = args['action']?.toString() ?? 'list';
    switch (action) {
      case 'list':
        return jsonEncode({
          'count': scheduledTasks.length,
          'tasks': scheduledTasks.map((t) => t.toJson()).toList(),
        });
      case 'create':
        final name = args['name']?.toString().trim() ?? '';
        final prompt = args['prompt']?.toString().trim() ?? '';
        if (name.isEmpty || prompt.isEmpty) {
          return jsonEncode({'error': '创建定时任务必须提供非空 name 与 prompt'});
        }
        final interval = (args['interval_minutes'] as num?)?.toInt() ?? 60;
        final oneShot = args['one_shot'] as bool? ?? false;
        final allowWrite = args['allow_write'] as bool? ?? false;
        final enabled = args['enabled'] as bool? ?? true;
        final created = await createScheduledTask(
          name: name,
          prompt: prompt,
          intervalMinutes: interval,
          oneShot: oneShot,
          allowWrite: allowWrite,
          enabled: enabled,
        );
        return jsonEncode({'success': true, 'task': created.toJson()});
      case 'toggle':
        final id = args['id']?.toString() ?? '';
        final enabled = args['enabled'] as bool? ?? true;
        final ok = await toggleScheduledTask(id, enabled);
        return jsonEncode({'success': ok, 'id': id, 'enabled': enabled});
      case 'delete':
        final id = args['id']?.toString() ?? '';
        final ok = await deleteScheduledTask(id);
        return jsonEncode({'success': ok, 'id': id});
      case 'run_now':
        final id = args['id']?.toString() ?? '';
        final res = await runScheduledTaskNow(id);
        return jsonEncode({'success': true, 'id': id, 'summary': res});
      default:
        return jsonEncode({'error': '不支持的 schedule_agent_task action: $action'});
    }
  }

  Future<String> _handleManageCustomSkill(Map<String, dynamic> args) async {
    final action = args['action']?.toString() ?? 'list';
    switch (action) {
      case 'list':
        return jsonEncode({
          'count': skillRegistry.skills.length,
          'skills': skillRegistry.skills
              .map(
                (s) => {
                  'name': s.name,
                  'description': s.description,
                  'is_builtin': s.source == 'builtin',
                  'file_path': s.path,
                },
              )
              .toList(),
        });
      case 'save':
        final name = args['name']?.toString().trim() ?? '';
        final desc = args['description']?.toString().trim() ?? '';
        final whenToUse = args['when_to_use']?.toString().trim() ?? '';
        final instructions = args['instructions']?.toString().trim() ?? '';
        if (name.isEmpty || instructions.isEmpty) {
          return jsonEncode({'error': '保存自定义 Skill 需提供 name 与 instructions'});
        }
        final tags = (args['tags'] as List?)?.map((e) => '$e').toList() ??
            const <String>[];
        final bodyParts = <String>[
          if (whenToUse.isNotEmpty) '## 适用场景\n$whenToUse',
          instructions,
          if (tags.isNotEmpty) '<!-- tags: ${tags.join(", ")} -->',
        ];
        final saved = await skillRegistry.saveUserSkill(
          name: name,
          description: desc.isNotEmpty ? desc : name,
          body: bodyParts.join('\n\n'),
        );
        skillsVersion.value++;
        return jsonEncode({
          'success': true,
          'name': saved.name,
          'file_path': saved.path,
        });
      case 'delete':
        final name = args['name']?.toString().trim() ?? '';
        final ok = await skillRegistry.deleteUserSkill(name);
        if (ok) skillsVersion.value++;
        return jsonEncode({'success': ok, 'name': name});
      default:
        return jsonEncode({'error': '不支持的 manage_custom_skill action: $action'});
    }
  }

  @override
  void onClose() {
    _heartbeatTimer?.cancel();
    _cronTimer?.cancel();
    _streamFlushTimer?.cancel();
    _mcpResyncTimer?.cancel();
    _proxyWorker?.dispose();
    _proxyPortWorker?.dispose();
    _noticeSub?.cancel();
    unawaited(mcpManager.disposeAll());
    super.onClose();
  }
}
