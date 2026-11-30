import 'dart:async';
import 'dart:math';

import 'package:PiliPlus/ai_agent/core/context_compactor.dart';
import 'package:PiliPlus/ai_agent/core/error_and_failover.dart';
import 'package:PiliPlus/ai_agent/mcp/mcp_client.dart';
import 'package:PiliPlus/ai_agent/models/agent_models.dart';
import 'package:PiliPlus/ai_agent/runtime/agent_runtime.dart';
import 'package:PiliPlus/ai_agent/skills/skill_registry.dart';
import 'package:PiliPlus/ai_agent/video/video_inspector.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Agent Error Classifier & Retry', () {
    test('classifies context overflow, auth, billing, capability & 429', () {
      final overflow = AgentErrorClassifier.classify(
        const AgentHttpException(
          statusCode: 400,
          body: '{"error":{"code":"context_length_exceeded"}}',
          message: 'bad request',
        ),
      );
      expect(overflow.kind, AgentErrorKind.contextOverflow);

      final auth = AgentErrorClassifier.classify(
        const AgentHttpException(statusCode: 401, message: 'unauthorized'),
      );
      expect(auth.kind, AgentErrorKind.rotateKey);

      final billing = AgentErrorClassifier.classify(
        const AgentHttpException(statusCode: 402, message: 'insufficient_quota'),
      );
      expect(billing.kind, AgentErrorKind.rotateKey);

      final notFound = AgentErrorClassifier.classify(
        const AgentHttpException(statusCode: 404, message: 'model_not_found'),
      );
      expect(notFound.kind, AgentErrorKind.failover);

      final rateLimit = AgentErrorClassifier.classify(
        const AgentHttpException(
          statusCode: 429,
          headers: {'Retry-After': '3'},
          message: 'Too Many Requests',
        ),
      );
      expect(rateLimit.kind, AgentErrorKind.transientRetry);
      expect(rateLimit.retryAfter?.inSeconds, 3);

      final timeout = AgentErrorClassifier.classify(
        TimeoutException('timed out'),
      );
      expect(timeout.kind, AgentErrorKind.transientRetry);

      final badCfg = AgentErrorClassifier.classify(
        ArgumentError('invalid url'),
      );
      expect(badCfg.kind, AgentErrorKind.fatalConfig);
    });
  });

  group('Multi-Key LRU Rotation & Multi-Backup Failover Router', () {
    test('rotates failing key inside channel without failing over', () async {
      final router = ProviderFailoverRouter(
        sleep: (_) async {},
      );
      const ch = AgentChannel(
        id: 'ch1',
        name: 'Primary',
        kind: AgentChannelKind.openaiCompatible,
        apiKeys: ['key-bad', 'key-good'],
        models: [AgentModelProfile(modelId: 'model-a')],
      );
      const policy = AgentRoutingPolicy(
        primaryRoute: AgentRouteTarget(channelId: 'ch1', modelId: 'model-a'),
      );

      final calledKeys = <String>[];
      final res = await router.executeWithFailover<String>(
        channels: const [ch],
        policy: policy,
        invoke: (channel, model, key) async {
          calledKeys.add(key);
          if (key == 'key-bad') {
            throw const AgentHttpException(statusCode: 401, message: 'bad key');
          }
          return 'ok-from-$key';
        },
      );

      expect(res.result, 'ok-from-key-good');
      expect(calledKeys, ['key-bad', 'key-good']);
    });

    test('retries transient errors then cascades through multiple backups', () async {
      final router = ProviderFailoverRouter(
        sleep: (_) async {},
      );
      const ch1 = AgentChannel(
        id: 'ch1',
        name: 'Channel-1',
        kind: AgentChannelKind.openaiCompatible,
        apiKeys: ['k1'],
        models: [
          AgentModelProfile(modelId: 'main-m'),
          AgentModelProfile(modelId: 'backup-m1'),
        ],
      );
      const ch2 = AgentChannel(
        id: 'ch2',
        name: 'Channel-2',
        kind: AgentChannelKind.anthropic,
        apiKeys: ['k2'],
        models: [AgentModelProfile(modelId: 'backup-m2')],
      );
      const policy = AgentRoutingPolicy(
        primaryRoute: AgentRouteTarget(channelId: 'ch1', modelId: 'main-m'),
        fallbackRoutes: [
          AgentRouteTarget(channelId: 'ch1', modelId: 'backup-m1'),
          AgentRouteTarget(channelId: 'ch2', modelId: 'backup-m2'),
        ],
        maxRetriesPerRoute: 1,
      );

      final events = <AgentTurnEvent>[];
      final sequence = <String>[];
      final res = await router.executeWithFailover<String>(
        channels: const [ch1, ch2],
        policy: policy,
        onEvent: events.add,
        invoke: (channel, model, key) async {
          sequence.add('${channel.id}/${model.modelId}');
          if (model.modelId == 'main-m') {
            // 触发 429 瞬时重试 1 次后再切换备用
            throw const AgentHttpException(statusCode: 429, message: 'busy');
          }
          if (model.modelId == 'backup-m1') {
            // 第一个备用也不支持 -> 无缝继续切第二个跨渠道备用
            throw const AgentHttpException(statusCode: 404, message: 'missing');
          }
          return 'served-by-${model.modelId}';
        },
      );

      expect(res.result, 'served-by-backup-m2');
      expect(res.channel.id, 'ch2');
      expect(sequence, [
        'ch1/main-m', // initial try
        'ch1/main-m', // 1 transient retry
        'ch1/backup-m1', // first backup
        'ch2/backup-m2', // second cross-channel backup
      ]);
      expect(
        events.where((e) => e.kind == AgentTurnEventKind.retry).length,
        1,
      );
      expect(
        events.where((e) => e.kind == AgentTurnEventKind.failover).length,
        2,
      );
      expect(router.cooldownTracker.isCoolingDown('ch1::main-m'), isTrue);
      expect(router.cooldownTracker.isCoolingDown('ch2::backup-m2'), isFalse);
    });

    test('triggers emergency context compaction on 400 contextOverflow', () async {
      final router = ProviderFailoverRouter(sleep: (_) async {});
      const ch = AgentChannel(
        id: 'ch1',
        name: 'Primary',
        kind: AgentChannelKind.openaiCompatible,
        apiKeys: ['k1'],
        models: [AgentModelProfile(modelId: 'm1')],
      );
      const policy = AgentRoutingPolicy(
        primaryRoute: AgentRouteTarget(channelId: 'ch1', modelId: 'm1'),
      );

      bool compacted = false;
      final res = await router.executeWithFailover<String>(
        channels: const [ch],
        policy: policy,
        onContextOverflow: () async {
          compacted = true;
          return true;
        },
        invoke: (_, _, _) async {
          if (!compacted) {
            throw const AgentHttpException(
              statusCode: 400,
              body: 'maximum context length exceeded',
              message: 'too long',
            );
          }
          return 'ok-after-compact';
        },
      );

      expect(compacted, isTrue);
      expect(res.result, 'ok-after-compact');
    });
  });

  group('ContextCompactor (Threshold, Soft-Trim & Atomic Tool Boundaries)', () {
    test('respects configurable threshold and compacts keeping atomic pairs', () async {
      const compactor = ContextCompactor();
      final messages = <AgentMessage>[
        AgentMessage(
          id: 'sys',
          role: AgentMessageRole.system,
          createdAtMs: 1,
          parts: [AgentMessagePart.text('system rules')],
        ),
        AgentMessage(
          id: 'u1',
          role: AgentMessageRole.user,
          createdAtMs: 2,
          parts: [AgentMessagePart.text('问题一 ' * 300)],
        ),
        AgentMessage(
          id: 'a1',
          role: AgentMessageRole.assistant,
          createdAtMs: 3,
          parts: [
            AgentMessagePart.toolCall(
              id: 'tc_1',
              name: 'bili_search_content',
              arguments: {'keyword': 'A'},
            ),
          ],
        ),
        AgentMessage(
          id: 't1',
          role: AgentMessageRole.tool,
          createdAtMs: 4,
          parts: [
            AgentMessagePart.toolResult(
              toolCallId: 'tc_1',
              toolName: 'bili_search_content',
              resultText: '结果明细 ' * 600,
            ),
          ],
        ),
        AgentMessage(
          id: 'a2',
          role: AgentMessageRole.assistant,
          createdAtMs: 5,
          parts: [AgentMessagePart.text('这是基于搜索结果的回答 ' * 200)],
        ),
        // 确保尾部有一个完整的 tool_call + tool_result 配对
        AgentMessage(
          id: 'u2',
          role: AgentMessageRole.user,
          createdAtMs: 6,
          parts: [AgentMessagePart.text('继续查下一个视频')],
        ),
        AgentMessage(
          id: 'a3',
          role: AgentMessageRole.assistant,
          createdAtMs: 7,
          parts: [
            AgentMessagePart.toolCall(
              id: 'tc_2',
              name: 'bili_get_video_detail',
              arguments: {'bvid': 'BV123'},
            ),
          ],
        ),
        AgentMessage(
          id: 't2',
          role: AgentMessageRole.tool,
          createdAtMs: 8,
          parts: [
            AgentMessagePart.toolResult(
              toolCallId: 'tc_2',
              toolName: 'bili_get_video_detail',
              resultText: '{"title":"recent"}',
            ),
          ],
        ),
      ];

      final res = await compactor.compactIfNeeded(
        messages: messages,
        contextWindow: 5000,
        outputReserve: 500,
        thresholdRatio: 0.45,
        keepRecentMessages: 2, // 故意给 2，检验会回溯保护 a3+t2 成对完整！
        summarizer: (slice, _) async => '压缩摘要：已处理搜索A，当前准备看BV123',
      );

      expect(res.wasCompacted, isTrue);
      expect(res.afterTokens, lessThan(res.beforeTokens));
      expect(res.messages.first.role, AgentMessageRole.system);
      expect(
        res.messages.any((m) => m.isCompactionCheckpoint),
        isTrue,
      );

      // 验证尾部绝对没有 orphaned `tool` 消息脱离前置 `assistant(toolCalls)`
      for (int i = 0; i < res.messages.length; i++) {
        if (res.messages[i].role == AgentMessageRole.tool) {
          expect(i, greaterThan(0));
          expect(res.messages[i - 1].role, AgentMessageRole.assistant);
          expect(res.messages[i - 1].toolCalls, isNotEmpty);
        }
      }
    });
  });

  group('BurstWorkerPool Sharding, Ledger & AutonomousGovernor', () {
    test('shards bursts by conversation/thread and avoids self/duplicate reply', () {
      final ledger = ProcessedEventLedger(null)..markProcessed('reply_done');
      final raw = [
        const BurstWorkItem(
          eventKey: 'reply_self',
          shardKey: 'reply_1_1',
          kind: BurstItemKind.reply,
          senderName: '我自己',
          senderMid: 999,
          content: 'self msg',
        ),
        const BurstWorkItem(
          eventKey: 'reply_done',
          shardKey: 'reply_1_2',
          kind: BurstItemKind.reply,
          senderName: 'FanA',
          senderMid: 101,
          content: 'already handled',
        ),
        const BurstWorkItem(
          eventKey: 'dm_102_1',
          shardKey: 'dm_102',
          kind: BurstItemKind.dm,
          senderName: 'FanB',
          senderMid: 102,
          content: '你好在吗',
          targetMid: 102,
        ),
        const BurstWorkItem(
          eventKey: 'dm_102_2',
          shardKey: 'dm_102',
          kind: BurstItemKind.dm,
          senderName: 'FanB',
          senderMid: 102,
          content: '顺便问个问题',
          targetMid: 102,
        ),
        const BurstWorkItem(
          eventKey: 'reply_88_10',
          shardKey: 'reply_88_10',
          kind: BurstItemKind.reply,
          senderName: 'FanC',
          senderMid: 103,
          content: '催更！',
          oid: 88,
          rootId: 10,
        ),
      ];

      final shards = BurstWorkerPool.shardItems(raw, ledger.isProcessed, 999);
      expect(shards.length, 2);
      expect(shards[0].shardKey, 'dm_102');
      expect(shards[0].items.length, 2); // 同一粉丝连续私信合并入同一个串行分片桶！
      expect(shards[1].shardKey, 'reply_88_10');
      expect(shards[1].items.length, 1);
    });

    test('AutonomousGovernor enforces hourly cap, dedup & quiet hours', () async {
      final ledger = ProcessedEventLedger(null);
      final gov = AutonomousGovernor(ledger: ledger);
      const cautiousCfg = AutonomousConfig(
        enabled: true,
        safetyMode: TakeoverSafetyMode.cautiousConfirmHighRisk,
        minWriteGapSeconds: 0,
        maxActionsPerHour: 2,
        quietHoursStartHour: 23,
        quietHoursEndHour: 7,
      );

      expect(
        AutonomousGovernor.isWithinQuietHours(
          cautiousCfg,
          DateTime(2026, 11, 27, 2, 30),
        ),
        isTrue,
      );
      expect(
        AutonomousGovernor.isWithinQuietHours(
          cautiousCfg,
          DateTime(2026, 11, 27, 14, 0),
        ),
        isFalse,
      );

      final blockedHighRisk = await gov.guardAndThrottle(
        config: cautiousCfg,
        toolName: 'bili_delete_manuscript',
        dedupKey: 'del_1',
        summary: '删除稿件 1',
        isHighRisk: true,
        isAutonomousContext: true,
      );
      expect(blockedHighRisk.allowed, isFalse);

      final ok1 = await gov.guardAndThrottle(
        config: cautiousCfg,
        toolName: 'bili_send_reply',
        dedupKey: 'r_1',
        summary: '回1',
        isHighRisk: false,
        isAutonomousContext: true,
      );
      expect(ok1.allowed, isTrue);

      // 重复事件拦截
      final dup = await gov.guardAndThrottle(
        config: cautiousCfg,
        toolName: 'bili_send_reply',
        dedupKey: 'r_1',
        summary: '回1',
        isHighRisk: false,
        isAutonomousContext: true,
      );
      expect(dup.allowed, isFalse);

      final ok2 = await gov.guardAndThrottle(
        config: cautiousCfg,
        toolName: 'bili_send_reply',
        dedupKey: 'r_2',
        summary: '回2',
        isHighRisk: false,
        isAutonomousContext: true,
      );
      expect(ok2.allowed, isTrue);

      // 第 3 次写操作触发每小时上限 2 次限制
      final rateBlocked = await gov.guardAndThrottle(
        config: cautiousCfg,
        toolName: 'bili_send_reply',
        dedupKey: 'r_3',
        summary: '回3',
        isHighRisk: false,
        isAutonomousContext: true,
      );
      expect(rateBlocked.allowed, isFalse);
      expect(rateBlocked.reason, contains('每小时最大写入安全上限'));
    });
  });

  group('Adaptive Video Sampling, Skills, Memory & MCP', () {
    test('computes zoom-in high-FPS timestamps clamped inside bounds', () {
      final coarse = VideoInspectorService.computeFrameTimestamps(
        startSec: 0,
        endSec: 120,
        maxFrames: 6,
        totalDurationSec: 120,
      );
      expect(coarse.length, 6);
      expect(coarse.first, greaterThan(0));
      expect(coarse.last, lessThan(120));

      final zoom = VideoInspectorService.computeFrameTimestamps(
        startSec: 40,
        endSec: 45,
        fps: 2.0,
        maxFrames: 16,
        totalDurationSec: 120,
      );
      expect(zoom, [40.0, 40.5, 41.0, 41.5, 42.0, 42.5, 43.0, 43.5, 44.0, 44.5, 45.0]);
    });

    test('parses SKILL.md frontmatter, manages memory & decodes MCP SSE JSON-RPC', () {
      final parsed = SkillRegistry.parseSkillMarkdown(
        '''---
name: my-video-skill
description: 专看细节字幕
---
# Step 1
先调 inspect_video_frames
''',
        source: 'builtin',
        path: 'assets/my-video-skill/SKILL.md',
        fallbackName: 'fallback',
      );
      expect(parsed.name, 'my-video-skill');
      expect(parsed.description, '专看细节字幕');
      expect(parsed.content, contains('inspect_video_frames'));

      final mem = AgentMemoryStore();
      mem.write(key: 'fan_alice', value: '喜欢科技评测视频', tags: ['fan']);
      expect(mem.search('科技').length, 1);
      expect(mem.read('fan_alice')?.value, '喜欢科技评测视频');

      expect(McpClientManager.sanitizeName('My GitHub Server!'), 'my_github_server');
      final sseDecoded = McpClientManager.decodeJsonRpcPayload(
        'event: message\ndata: {"jsonrpc":"2.0","id":1,"result":{"tools":[{"name":"echo"}]}}\n\n',
      );
      expect((sseDecoded['tools'] as List).first['name'], 'echo');
      expect(McpClientManager().states, isEmpty);
      expect(min(5, 3), 3);
    });
  });
}
