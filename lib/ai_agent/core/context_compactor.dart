import 'dart:math';

import 'package:PiliPlus/ai_agent/models/agent_models.dart';

typedef CompactionSummarizer = Future<String> Function(
  List<AgentMessage> archiveSlice,
  String? existingCheckpoint,
);

/// 上下文 Token 精准估算器
abstract final class ContextEstimator {
  static int estimateTextTokens(String text) {
    if (text.isEmpty) return 0;
    int cjk = 0;
    int other = 0;
    for (final code in text.runes) {
      if ((code >= 0x4E00 && code <= 0x9FFF) ||
          (code >= 0x3040 && code <= 0x30FF) ||
          (code >= 0xFF00 && code <= 0xFFEF)) {
        cjk++;
      } else {
        other++;
      }
    }
    return (cjk * 1.6 + other * 0.28).ceil();
  }

  static int estimatePartTokens(AgentMessagePart part) {
    switch (part.type) {
      case AgentPartType.text:
      case AgentPartType.reasoning:
        return estimateTextTokens(part.text);
      case AgentPartType.toolCall:
        return 16 +
            estimateTextTokens(part.toolName ?? '') +
            estimateTextTokens(part.text);
      case AgentPartType.toolResult:
        var t = 14 + estimateTextTokens(part.text);
        for (final m in part.embeddedMedia) {
          t += estimatePartTokens(m);
        }
        return t;
      case AgentPartType.image:
        return 1000 + estimateTextTokens(part.text);
      case AgentPartType.videoRef:
        return 2400 + estimateTextTokens(part.text);
    }
  }

  static bool _isProtectedReasoningPart(AgentMessagePart part) {
    final m = part.metadata;
    if (m == null) return false;
    return m['isRedacted'] == true ||
        (m['signature'] is String && (m['signature'] as String).isNotEmpty) ||
        (m['thoughtSignature'] is String &&
            (m['thoughtSignature'] as String).isNotEmpty);
  }

  static int estimateMessageTokens(
    AgentMessage msg, {
    bool includeReasoning = true,
  }) {
    int sum = 6;
    for (final p in msg.parts) {
      if (!includeReasoning &&
          p.type == AgentPartType.reasoning &&
          !_isProtectedReasoningPart(p)) {
        continue;
      }
      sum += estimatePartTokens(p);
    }
    return sum;
  }

  /// 结合上一次 API 返回真实 promptTokens 与新增消息增量估算当前上下文水位
  static int estimateConversationTokens(
    List<AgentMessage> messages, {
    int? lastKnownPromptTokens,
    int? anchoredAtMessageCount,
  }) {
    if (lastKnownPromptTokens != null &&
        lastKnownPromptTokens > 0 &&
        anchoredAtMessageCount != null &&
        anchoredAtMessageCount > 0 &&
        anchoredAtMessageCount <= messages.length) {
      int delta = 0;
      for (int i = anchoredAtMessageCount; i < messages.length; i++) {
        delta += estimateMessageTokens(
          messages[i],
          includeReasoning: i >= messages.length - 1,
        );
      }
      return lastKnownPromptTokens + delta;
    }
    int total = 0;
    for (int i = 0; i < messages.length; i++) {
      // 历史轮次的无签名思维链仅用于客户端展示，发送云端时多被忽略，不应虚增上下文配额压力
      total += estimateMessageTokens(
        messages[i],
        includeReasoning: i >= messages.length - 1,
      );
    }
    return total;
  }
}

class CompactionResult {
  final List<AgentMessage> messages;
  final bool wasCompacted;
  final bool usedSummaryModel;
  final bool compressionUselessFallback;
  final int beforeTokens;
  final int afterTokens;
  final int trimmedToolOutputs;
  final String? checkpointText;

  const CompactionResult({
    required this.messages,
    required this.wasCompacted,
    this.usedSummaryModel = false,
    this.compressionUselessFallback = false,
    required this.beforeTokens,
    required this.afterTokens,
    this.trimmedToolOutputs = 0,
    this.checkpointText,
  });
}

/// 融合 Hermes 三阶无损缓存友好型自动压缩器 + Tool-Call 配对原子对齐
class ContextCompactor {
  const ContextCompactor();

  bool shouldCompact({
    required int estimatedTokens,
    required int contextWindow,
    required int outputReserve,
    required double thresholdRatio,
  }) {
    final effectiveBudget = max(4096, contextWindow - outputReserve);
    final triggerAt = (effectiveBudget * thresholdRatio.clamp(0.40, 0.95)).round();
    return estimatedTokens >= triggerAt;
  }

  Future<CompactionResult> compactIfNeeded({
    required List<AgentMessage> messages,
    required int contextWindow,
    required int outputReserve,
    required double thresholdRatio,
    int keepRecentMessages = 8,
    int toolTrimLength = 1800,
    bool force = false,
    CompactionSummarizer? summarizer,
  }) async {
    final beforeTokens = ContextEstimator.estimateConversationTokens(messages);
    if (!force &&
        !shouldCompact(
          estimatedTokens: beforeTokens,
          contextWindow: contextWindow,
          outputReserve: outputReserve,
          thresholdRatio: thresholdRatio,
        )) {
      return CompactionResult(
        messages: messages,
        wasCompacted: false,
        beforeTokens: beforeTokens,
        afterTokens: beforeTokens,
      );
    }

    // 1. 分离头部系统提示词与对话主体
    final systemPrefix = <AgentMessage>[];
    int bodyStart = 0;
    while (bodyStart < messages.length &&
        messages[bodyStart].role == AgentMessageRole.system &&
        !messages[bodyStart].isCompactionCheckpoint) {
      systemPrefix.add(messages[bodyStart]);
      bodyStart++;
    }
    final body = messages.sublist(bodyStart);
    if (body.length <= max(2, keepRecentMessages ~/ 2)) {
      return CompactionResult(
        messages: messages,
        wasCompacted: false,
        beforeTokens: beforeTokens,
        afterTokens: beforeTokens,
      );
    }

    // Step A: 旧工具巨型返回微剪枝 (Soft Trim，不破坏前缀结构与缓存友好性)
    int trimmedCount = 0;
    final softProtectStart = max(0, body.length - min(4, keepRecentMessages));
    final trimmedBody = <AgentMessage>[];
    for (int i = 0; i < body.length; i++) {
      final msg = body[i];
      if (i >= softProtectStart) {
        trimmedBody.add(msg);
        continue;
      }
      bool modified = false;
      final newParts = <AgentMessagePart>[];
      for (final p in msg.parts) {
        if (p.type == AgentPartType.reasoning &&
            !ContextEstimator._isProtectedReasoningPart(p)) {
          modified = true;
          continue;
        }
        if (p.type == AgentPartType.toolResult &&
            p.text.length > toolTrimLength) {
          final headLen = (toolTrimLength * 0.6).round();
          final tailLen = (toolTrimLength * 0.2).round();
          final omitted = p.text.length - headLen - tailLen;
          final compact =
              '${p.text.substring(0, headLen)}\n... [已自动微剪枝 $omitted 字符] ...\n${p.text.substring(p.text.length - tailLen)}';
          // 剥离旧轮次高耗 Token 截图附件，保留文字报告
          newParts.add(
            AgentMessagePart.toolResult(
              toolCallId: p.toolCallId ?? '',
              toolName: p.toolName ?? 'tool',
              resultText: compact,
              isError: p.isError,
            ),
          );
          modified = true;
          trimmedCount++;
        } else {
          newParts.add(p);
        }
      }
      trimmedBody.add(modified ? msg.copyWith(parts: newParts) : msg);
    }

    final afterSoftTokens = ContextEstimator.estimateConversationTokens([
      ...systemPrefix,
      ...trimmedBody,
    ]);
    final softEnoughTarget =
        ((max(4096, contextWindow - outputReserve)) * (thresholdRatio * 0.86))
            .round();
    if (!force && trimmedCount > 0 && afterSoftTokens <= softEnoughTarget) {
      return CompactionResult(
        messages: [...systemPrefix, ...trimmedBody],
        wasCompacted: true,
        beforeTokens: beforeTokens,
        afterTokens: afterSoftTokens,
        trimmedToolOutputs: trimmedCount,
      );
    }

    // Step B: 找到不破坏 Tool-Call / Tool-Result 配对原子完整性的安全切分点
    final effectiveKeep = force
        ? max(2, min(4, trimmedBody.length - 1))
        : min(keepRecentMessages, trimmedBody.length - 1);
    int splitIdx = max(1, trimmedBody.length - effectiveKeep);
    splitIdx = _alignSafeSplitBoundary(trimmedBody, splitIdx);

    if (splitIdx <= 0) {
      return CompactionResult(
        messages: [...systemPrefix, ...trimmedBody],
        wasCompacted: trimmedCount > 0,
        beforeTokens: beforeTokens,
        afterTokens: afterSoftTokens,
        trimmedToolOutputs: trimmedCount,
      );
    }

    final archiveSlice = trimmedBody.sublist(0, splitIdx);
    final recentTail = trimmedBody.sublist(splitIdx);

    String? previousCheckpoint;
    final nonCheckpointArchive = <AgentMessage>[];
    for (final m in archiveSlice) {
      if (m.isCompactionCheckpoint) {
        previousCheckpoint = m.plainText;
      } else {
        nonCheckpointArchive.add(m);
      }
    }

    String checkpointText;
    bool usedModel = false;
    if (summarizer != null && nonCheckpointArchive.isNotEmpty) {
      try {
        final raw = await summarizer(nonCheckpointArchive, previousCheckpoint);
        if (raw.trim().isNotEmpty) {
          checkpointText = raw.trim();
          usedModel = true;
        } else {
          checkpointText = _extractiveSummary(
            nonCheckpointArchive,
            previousCheckpoint,
          );
        }
      } catch (_) {
        checkpointText = _extractiveSummary(
          nonCheckpointArchive,
          previousCheckpoint,
        );
      }
    } else {
      checkpointText = _extractiveSummary(
        nonCheckpointArchive,
        previousCheckpoint,
      );
    }

    final checkpointMsg = AgentMessage(
      id: 'ckpt_${DateTime.now().millisecondsSinceEpoch}',
      role: AgentMessageRole.user,
      createdAtMs: DateTime.now().millisecondsSinceEpoch,
      isCompactionCheckpoint: true,
      parts: [
        AgentMessagePart.text(
          '<compaction_checkpoint>\n$checkpointText\n</compaction_checkpoint>',
        ),
      ],
    );

    final candidate = <AgentMessage>[
      ...systemPrefix,
      checkpointMsg,
      ...recentTail,
    ];
    final candidateTokens =
        ContextEstimator.estimateConversationTokens(candidate);

    // Step C: 防无效压缩死循环 (compressionUseless guard)
    if (candidateTokens >= (beforeTokens * 0.90).round() &&
        recentTail.length > 2) {
      int hardSplit = _alignSafeSplitBoundary(
        trimmedBody,
        max(1, trimmedBody.length - 2),
      );
      final compactTail = trimmedBody.sublist(hardSplit);
      final fallbackList = <AgentMessage>[
        ...systemPrefix,
        AgentMessage(
          id: 'ckpt_trim_${DateTime.now().millisecondsSinceEpoch}',
          role: AgentMessageRole.user,
          createdAtMs: DateTime.now().millisecondsSinceEpoch,
          isCompactionCheckpoint: true,
          parts: [
            AgentMessagePart.text(
              '<compaction_checkpoint>\n[触发强制滑窗瘦身：早期轮次已截断以腾出窗口]\n${_extractiveSummary(archiveSlice, previousCheckpoint)}\n</compaction_checkpoint>',
            ),
          ],
        ),
        ...compactTail,
      ];
      return CompactionResult(
        messages: fallbackList,
        wasCompacted: true,
        usedSummaryModel: usedModel,
        compressionUselessFallback: true,
        beforeTokens: beforeTokens,
        afterTokens: ContextEstimator.estimateConversationTokens(fallbackList),
        trimmedToolOutputs: trimmedCount,
        checkpointText: checkpointText,
      );
    }

    return CompactionResult(
      messages: candidate,
      wasCompacted: true,
      usedSummaryModel: usedModel,
      beforeTokens: beforeTokens,
      afterTokens: candidateTokens,
      trimmedToolOutputs: trimmedCount,
      checkpointText: checkpointText,
    );
  }

  /// 确保不在 `assistant(tool_calls)` 与其 `tool(tool_result)` 中间切开
  static int _alignSafeSplitBoundary(List<AgentMessage> body, int candidateIdx) {
    int idx = candidateIdx.clamp(0, body.length - 1);
    while (idx > 0 && idx < body.length) {
      final at = body[idx];
      final prev = body[idx - 1];
      if (at.role == AgentMessageRole.tool ||
          (prev.role == AgentMessageRole.assistant &&
              prev.toolCalls.isNotEmpty)) {
        idx--;
        continue;
      }
      break;
    }
    return idx;
  }

  static String _extractiveSummary(
    List<AgentMessage> slice,
    String? previousCheckpoint,
  ) {
    final buf = StringBuffer();
    if (previousCheckpoint != null && previousCheckpoint.isNotEmpty) {
      buf.writeln('【历史压缩接力摘要】');
      buf.writeln(
        previousCheckpoint.length > 800
            ? '${previousCheckpoint.substring(0, 800)}...'
            : previousCheckpoint,
      );
      buf.writeln();
    }
    buf.writeln('【本段对话与工具审计记录】');
    for (final m in slice) {
      if (m.role == AgentMessageRole.user) {
        final txt = m.plainText.replaceAll('\n', ' ');
        if (txt.isNotEmpty) {
          buf.writeln(
            '- 用户: ${txt.length > 140 ? '${txt.substring(0, 140)}...' : txt}',
          );
        }
      } else if (m.role == AgentMessageRole.assistant) {
        if (m.toolCalls.isNotEmpty) {
          final names = m.toolCalls.map((e) => e.toolName ?? 'tool').join(', ');
          buf.writeln('- 智能体调用工具: [$names]');
        }
        final txt = m.plainText.replaceAll('\n', ' ');
        if (txt.isNotEmpty) {
          buf.writeln(
            '- 智能体结论: ${txt.length > 140 ? '${txt.substring(0, 140)}...' : txt}',
          );
        }
      } else if (m.role == AgentMessageRole.tool) {
        for (final r in m.toolResults) {
          final txt = r.text.replaceAll('\n', ' ');
          buf.writeln(
            '- 工具[${r.toolName ?? 'tool'}${r.isError ? ':ERROR' : ''}]: ${txt.length > 100 ? '${txt.substring(0, 100)}...' : txt}',
          );
        }
      }
    }
    return buf.toString().trim();
  }
}
