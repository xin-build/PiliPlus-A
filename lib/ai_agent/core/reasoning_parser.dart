import 'package:PiliPlus/ai_agent/models/agent_models.dart';

/// 统一思维链流式与离线解析器
///
/// 负责：
/// 1. 增量解析正文流中的 `<think>` / `<thinking>` / `<thought>` / `<reasoning>` 标签块，
///    防止半截标签（如 `<th`）泄漏进正文并实时路由为 `reasoningDelta`；
/// 2. 兼容各家厂商私有字段（`reasoning_content`、`reasoning`、`thinking`、`thought`、
///    `reasoning_text`、`reasoning_details` 列表等），规避 `"" ?? ...` 空串短路 Bug；
/// 3. 将原始正文切分为干净可见文本与思维链文本。
class ReasoningStreamParser {
  static const List<({String open, String close})> _tags = [
    (open: '<think>', close: '</think>'),
    (open: '<thinking>', close: '</thinking>'),
    (open: '<thought>', close: '</thought>'),
    (open: '<reasoning>', close: '</reasoning>'),
  ];

  final StringBuffer _pending = StringBuffer();
  String? _activeCloseTag;
  bool _trimLeadingNewlinesAfterClose = false;

  /// 处理一段增量文本，返回本块解析出的纯正文增量与思维链增量
  ({String textDelta, String reasoningDelta}) addChunk(String chunk) {
    if (chunk.isEmpty) {
      return const (textDelta: '', reasoningDelta: '');
    }
    _pending.write(chunk);
    return _drain(isEof: false);
  }

  /// 流结束时冲洗缓冲区残留内容
  ({String textDelta, String reasoningDelta}) finish() {
    return _drain(isEof: true);
  }

  ({String textDelta, String reasoningDelta}) _drain({required bool isEof}) {
    final outText = StringBuffer();
    final outReason = StringBuffer();

    while (_pending.isNotEmpty) {
      var buf = _pending.toString();
      final lower = buf.toLowerCase();

      if (_activeCloseTag != null) {
        final closeTag = _activeCloseTag!;
        final closeIdx = lower.indexOf(closeTag);
        if (closeIdx >= 0) {
          if (closeIdx > 0) {
            outReason.write(buf.substring(0, closeIdx));
          }
          var rest = buf.substring(closeIdx + closeTag.length);
          _activeCloseTag = null;
          _trimLeadingNewlinesAfterClose = true;
          rest = _stripLeadingLineBreaks(rest);
          if (rest.isNotEmpty) {
            _trimLeadingNewlinesAfterClose = false;
          }
          _pending
            ..clear()
            ..write(rest);
          continue;
        }

        if (isEof) {
          outReason.write(buf);
          _pending.clear();
          break;
        }

        final holdLen = _longestSuffixPrefixLength(lower, closeTag);
        final emitLen = buf.length - holdLen;
        if (emitLen > 0) {
          outReason.write(buf.substring(0, emitLen));
          _pending
            ..clear()
            ..write(buf.substring(emitLen));
        }
        break;
      }

      if (_trimLeadingNewlinesAfterClose) {
        buf = _stripLeadingLineBreaks(buf);
        _pending
          ..clear()
          ..write(buf);
        if (buf.isEmpty) break;
        _trimLeadingNewlinesAfterClose = false;
      }

      final lowerClean = buf.toLowerCase();
      int earliestIdx = -1;
      ({String open, String close})? matchedTag;

      for (final tag in _tags) {
        final idx = lowerClean.indexOf(tag.open);
        if (idx >= 0 && (earliestIdx == -1 || idx < earliestIdx)) {
          earliestIdx = idx;
          matchedTag = tag;
        }
      }

      if (matchedTag != null) {
        if (earliestIdx > 0) {
          outText.write(buf.substring(0, earliestIdx));
        }
        var rest = buf.substring(earliestIdx + matchedTag.open.length);
        // 去掉紧跟在 `<think>` 后的首个换行符
        if (rest.startsWith('\r\n')) {
          rest = rest.substring(2);
        } else if (rest.startsWith('\n')) {
          rest = rest.substring(1);
        }
        _activeCloseTag = matchedTag.close;
        _pending
          ..clear()
          ..write(rest);
        continue;
      }

      if (isEof) {
        outText.write(buf);
        _pending.clear();
        break;
      }

      int holdLen = 0;
      for (final tag in _tags) {
        final l = _longestSuffixPrefixLength(lowerClean, tag.open);
        if (l > holdLen) holdLen = l;
      }
      final emitLen = buf.length - holdLen;
      if (emitLen > 0) {
        outText.write(buf.substring(0, emitLen));
        _pending
          ..clear()
          ..write(buf.substring(emitLen));
      }
      break;
    }

    return (
      textDelta: outText.toString(),
      reasoningDelta: outReason.toString(),
    );
  }

  static String _stripLeadingLineBreaks(String s) {
    var i = 0;
    while (i < s.length && (s[i] == '\n' || s[i] == '\r')) {
      i++;
    }
    return i == 0 ? s : s.substring(i);
  }

  static int _longestSuffixPrefixLength(String text, String pattern) {
    final maxCheck = text.length < pattern.length - 1
        ? text.length
        : pattern.length - 1;
    for (int len = maxCheck; len >= 1; len--) {
      if (text.endsWith(pattern.substring(0, len))) {
        return len;
      }
    }
    return 0;
  }

  /// 对完整离线文本同步拆分思维链标签与可见正文
  static ({String cleanText, String reasoning}) extractComplete(String raw) {
    if (raw.isEmpty) return const (cleanText: '', reasoning: '');
    final p = ReasoningStreamParser();
    final a = p.addChunk(raw);
    final b = p.finish();
    return (
      cleanText: '${a.textDelta}${b.textDelta}'.trim(),
      reasoning: '${a.reasoningDelta}${b.reasoningDelta}'.trim(),
    );
  }
}

/// 跨厂商思维链结构化字段提取器
abstract final class ReasoningPayloadExtractor {
  static String extractFromMap(Map<String, dynamic> map) {
    const scalarKeys = [
      'reasoning_content',
      'reasoning',
      'thinking',
      'thought',
      'reasoning_text',
    ];
    for (final key in scalarKeys) {
      final val = map[key];
      if (val is String && val.isNotEmpty) {
        return val;
      }
    }

    final details = map['reasoning_details'];
    if (details is List && details.isNotEmpty) {
      final buf = StringBuffer();
      for (final item in details) {
        if (item is String && item.isNotEmpty) {
          buf.write(item);
        } else if (item is Map) {
          final text = item['text'] ?? item['summary'] ?? item['thinking'];
          if (text is String && text.isNotEmpty) {
            buf.write(text);
          }
        }
      }
      if (buf.isNotEmpty) return buf.toString();
    }

    final blocks = map['thinking_blocks'] ?? map['thinkingBlocks'];
    if (blocks is List && blocks.isNotEmpty) {
      final buf = StringBuffer();
      for (final b in blocks) {
        if (b is Map) {
          final t = b['thinking'] ?? b['text'];
          if (t is String && t.isNotEmpty) {
            buf.write(t);
          }
        }
      }
      if (buf.isNotEmpty) return buf.toString();
    }

    return '';
  }

  /// 判断模型 ID / 配置画像是否属于支持或开启深度推理/思维链的模型
  static bool isReasoningCapable(AgentModelProfile model) {
    if (model.costTier == 'reasoning') return true;
    final id = model.modelId.toLowerCase();
    return id.contains('reason') ||
        id.contains('thinking') ||
        id.contains('r1') ||
        id.contains('qwq') ||
        id.startsWith('o1') ||
        id.startsWith('o3') ||
        id.startsWith('o4') ||
        id.contains('/o1') ||
        id.contains('/o3') ||
        id.contains('/o4') ||
        id.contains('gemini-2.5') ||
        id.contains('gemini-3') ||
        id.contains('gemini-4') ||
        id.contains('claude-3-7') ||
        id.contains('claude-3.7') ||
        id.contains('claude-4') ||
        id.contains('claude-sonnet-4') ||
        id.contains('claude-opus-4') ||
        id.contains('kimi-k2') ||
        id.contains('minimax-m') ||
        id.contains('glm-z1');
  }
}
