import 'package:PiliPlus/utils/page_utils.dart';
import 'package:PiliPlus/utils/utils.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:material_ui/material_ui.dart';

/// 轻量级 AI 消息 Markdown 富文本渲染器（支持标题/代码块/列表/加粗/行内代码/B站 BV 号点击）
class AgentMarkdownView extends StatefulWidget {
  const AgentMarkdownView({
    super.key,
    required this.data,
    this.textColor,
  });

  final String data;
  final Color? textColor;

  @override
  State<AgentMarkdownView> createState() => _AgentMarkdownViewState();
}

class _AgentMarkdownViewState extends State<AgentMarkdownView> {
  static final _inlinePattern = RegExp(
    r'(`[^`]+`|\*\*[^*]+\*\*|\[[^\]]+\]\([^)]+\)|https?://[^\s)\]>]+|BV[0-9A-Za-z]{10})',
  );
  static final _bvRegExp = RegExp(r'^BV[0-9A-Za-z]{10}$');
  static final _dividerRegExp = RegExp(r'^[-*_]{3,}$');
  static final _headingRegExp = RegExp(r'^(#{1,4})\s+(.+)$');
  static final _bulletRegExp = RegExp(r'^\s*[-*•]\s+(.+)$');
  static final _numRegExp = RegExp(r'^\s*(\d+\.)\s+(.+)$');

  final List<TapGestureRecognizer> _recognizers = [];
  String? _cachedParsedData;
  List<_MdBlock>? _cachedBlocks;

  String? _cachedRenderData;
  Color? _cachedTextColor;
  TextStyle? _cachedBodyMedium;
  ColorScheme? _cachedScheme;
  Widget? _cachedContent;

  void _disposeRecognizers() {
    for (final r in _recognizers) {
      r.dispose();
    }
    _recognizers.clear();
  }

  TapGestureRecognizer _trackRecognizer(VoidCallback onTap) {
    final recognizer = TapGestureRecognizer()..onTap = onTap;
    _recognizers.add(recognizer);
    return recognizer;
  }

  @override
  void dispose() {
    _disposeRecognizers();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final bodyMedium = theme.textTheme.bodyMedium;

    if (_cachedContent != null &&
        _cachedRenderData == widget.data &&
        _cachedTextColor == widget.textColor &&
        _cachedBodyMedium == bodyMedium &&
        _cachedScheme == cs) {
      return _cachedContent!;
    }

    if (_cachedParsedData != widget.data || _cachedBlocks == null) {
      _cachedParsedData = widget.data;
      _cachedBlocks = _parseBlocks(widget.data);
    }
    final blocks = _cachedBlocks!;

    final baseStyle = (bodyMedium ?? const TextStyle(fontSize: 14)).copyWith(
      color: widget.textColor ?? cs.onSurface,
      height: 1.52,
    );

    _disposeRecognizers();

    final Widget built;
    if (blocks.isEmpty) {
      built = SelectableText(widget.data, style: baseStyle);
    } else {
      built = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (int i = 0; i < blocks.length; i++) ...[
            if (i > 0) const SizedBox(height: 6),
            _buildBlock(context, theme, cs, baseStyle, blocks[i]),
          ],
        ],
      );
    }

    _cachedRenderData = widget.data;
    _cachedTextColor = widget.textColor;
    _cachedBodyMedium = bodyMedium;
    _cachedScheme = cs;
    _cachedContent = built;
    return built;
  }

  Widget _buildBlock(
    BuildContext context,
    ThemeData theme,
    ColorScheme cs,
    TextStyle baseStyle,
    _MdBlock block,
  ) {
    switch (block.kind) {
      case _MdBlockKind.code:
        return Container(
          width: double.infinity,
          decoration: BoxDecoration(
            color: cs.surfaceContainerLowest,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: cs.outlineVariant.withValues(alpha: 0.45),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: cs.surfaceContainerLow,
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(9),
                  ),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        block.lang.isEmpty ? 'code' : block.lang,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: cs.primary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    InkWell(
                      borderRadius: BorderRadius.circular(6),
                      onTap: () {
                        Utils.copyText(block.text);
                        SmartDialog.showToast('已复制代码');
                      },
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 6,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.copy_rounded, size: 13, color: cs.outline),
                            const SizedBox(width: 4),
                            Text(
                              '复制',
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: cs.outline,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.all(10),
                child: SelectableText(
                  block.text,
                  style: TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 12.5,
                    height: 1.45,
                    color: cs.onSurface,
                  ),
                ),
              ),
            ],
          ),
        );

      case _MdBlockKind.heading:
        final size = switch (block.level) {
          1 => 18.0,
          2 => 16.0,
          _ => 14.5,
        };
        return Padding(
          padding: const EdgeInsets.only(top: 4),
          child: _buildRichText(
            block.text,
            baseStyle.copyWith(
              fontSize: size,
              fontWeight: FontWeight.w700,
              color: cs.primary,
            ),
            cs,
          ),
        );

      case _MdBlockKind.quote:
        return Container(
          width: double.infinity,
          padding: const EdgeInsets.fromLTRB(10, 6, 10, 6),
          decoration: BoxDecoration(
            color: cs.surfaceContainerLow.withValues(alpha: 0.65),
            border: Border(
              left: BorderSide(color: cs.primary, width: 3),
            ),
            borderRadius: const BorderRadius.horizontal(
              right: Radius.circular(8),
            ),
          ),
          child: _buildRichText(
            block.text,
            baseStyle.copyWith(color: cs.onSurfaceVariant),
            cs,
          ),
        );

      case _MdBlockKind.listItem:
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 2, right: 6),
              child: Text(
                block.prefix,
                style: baseStyle.copyWith(
                  color: cs.primary,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            Expanded(child: _buildRichText(block.text, baseStyle, cs)),
          ],
        );

      case _MdBlockKind.divider:
        return Divider(
          height: 12,
          color: cs.outlineVariant.withValues(alpha: 0.5),
        );

      case _MdBlockKind.paragraph:
        return _buildRichText(block.text, baseStyle, cs);
    }
  }

  Widget _buildRichText(String raw, TextStyle baseStyle, ColorScheme cs) {
    final spans = _parseInline(raw, baseStyle, cs);
    return SelectableText.rich(TextSpan(children: spans));
  }

  List<InlineSpan> _parseInline(
    String text,
    TextStyle baseStyle,
    ColorScheme cs,
  ) {
    final spans = <InlineSpan>[];
    var cursor = 0;

    for (final m in _inlinePattern.allMatches(text)) {
      if (m.start > cursor) {
        spans.add(TextSpan(
          text: text.substring(cursor, m.start),
          style: baseStyle,
        ));
      }
      final tok = m.group(0)!;
      if (tok.startsWith('`') && tok.endsWith('`') && tok.length >= 2) {
        spans.add(
          TextSpan(
            text: ' ${tok.substring(1, tok.length - 1)} ',
            style: baseStyle.copyWith(
              fontFamily: 'monospace',
              fontSize: (baseStyle.fontSize ?? 14) - 1,
              backgroundColor: cs.secondaryContainer.withValues(alpha: 0.55),
              color: cs.onSecondaryContainer,
            ),
          ),
        );
      } else if (tok.startsWith('**') && tok.endsWith('**') && tok.length >= 4) {
        spans.add(
          TextSpan(
            text: tok.substring(2, tok.length - 2),
            style: baseStyle.copyWith(fontWeight: FontWeight.w700),
          ),
        );
      } else if (tok.startsWith('[') && tok.contains('](')) {
        final sep = tok.indexOf('](');
        final label = tok.substring(1, sep);
        final url = tok.substring(sep + 2, tok.length - 1);
        spans.add(
          TextSpan(
            text: label,
            style: baseStyle.copyWith(
              color: cs.primary,
              decoration: TextDecoration.underline,
            ),
            recognizer: _trackRecognizer(
              () => PageUtils.handleWebview(url, inApp: true),
            ),
          ),
        );
      } else if (tok.startsWith('http://') || tok.startsWith('https://')) {
        spans.add(
          TextSpan(
            text: tok,
            style: baseStyle.copyWith(
              color: cs.primary,
              decoration: TextDecoration.underline,
            ),
            recognizer: _trackRecognizer(
              () => PageUtils.handleWebview(tok, inApp: true),
            ),
          ),
        );
      } else if (_bvRegExp.hasMatch(tok)) {
        spans.add(
          TextSpan(
            text: tok,
            style: baseStyle.copyWith(
              color: cs.primary,
              fontWeight: FontWeight.w600,
              decoration: TextDecoration.underline,
            ),
            recognizer: _trackRecognizer(
              () => PageUtils.handleWebview(
                'https://www.bilibili.com/video/$tok',
                inApp: true,
              ),
            ),
          ),
        );
      } else {
        spans.add(TextSpan(text: tok, style: baseStyle));
      }
      cursor = m.end;
    }

    if (cursor < text.length) {
      spans.add(TextSpan(text: text.substring(cursor), style: baseStyle));
    }
    return spans;
  }

  List<_MdBlock> _parseBlocks(String input) {
    final lines = input.replaceAll('\r\n', '\n').split('\n');
    final out = <_MdBlock>[];
    final paraBuf = <String>[];

    void flushPara() {
      if (paraBuf.isNotEmpty) {
        out.add(_MdBlock.paragraph(paraBuf.join('\n')));
        paraBuf.clear();
      }
    }

    var inCode = false;
    var codeLang = '';
    final codeBuf = <String>[];

    for (final line in lines) {
      final trimmed = line.trimRight();
      if (trimmed.trimLeft().startsWith('```')) {
        if (!inCode) {
          flushPara();
          inCode = true;
          codeLang = trimmed.trimLeft().substring(3).trim();
          codeBuf.clear();
        } else {
          out.add(_MdBlock.code(codeBuf.join('\n'), codeLang));
          inCode = false;
          codeLang = '';
          codeBuf.clear();
        }
        continue;
      }

      if (inCode) {
        codeBuf.add(line);
        continue;
      }

      if (trimmed.trim().isEmpty) {
        flushPara();
        continue;
      }

      if (_dividerRegExp.hasMatch(trimmed.trim())) {
        flushPara();
        out.add(const _MdBlock.divider());
        continue;
      }

      final hMatch = _headingRegExp.firstMatch(trimmed);
      if (hMatch != null) {
        flushPara();
        out.add(_MdBlock.heading(hMatch.group(2)!, hMatch.group(1)!.length));
        continue;
      }

      if (trimmed.startsWith('> ')) {
        flushPara();
        out.add(_MdBlock.quote(trimmed.substring(2)));
        continue;
      }

      final bulletMatch = _bulletRegExp.firstMatch(trimmed);
      if (bulletMatch != null) {
        flushPara();
        out.add(_MdBlock.listItem('•', bulletMatch.group(1)!));
        continue;
      }

      final numMatch = _numRegExp.firstMatch(trimmed);
      if (numMatch != null) {
        flushPara();
        out.add(_MdBlock.listItem(numMatch.group(1)!, numMatch.group(2)!));
        continue;
      }

      paraBuf.add(trimmed);
    }

    if (inCode && codeBuf.isNotEmpty) {
      out.add(_MdBlock.code(codeBuf.join('\n'), codeLang));
    }
    flushPara();
    return out;
  }
}

enum _MdBlockKind { paragraph, heading, code, listItem, quote, divider }

class _MdBlock {
  final _MdBlockKind kind;
  final String text;
  final String lang;
  final String prefix;
  final int level;

  const _MdBlock._({
    required this.kind,
    this.text = '',
    this.lang = '',
    this.prefix = '',
    this.level = 1,
  });

  factory _MdBlock.paragraph(String text) =>
      _MdBlock._(kind: _MdBlockKind.paragraph, text: text);
  factory _MdBlock.code(String text, String lang) =>
      _MdBlock._(kind: _MdBlockKind.code, text: text, lang: lang);
  factory _MdBlock.heading(String text, int level) =>
      _MdBlock._(kind: _MdBlockKind.heading, text: text, level: level);
  factory _MdBlock.listItem(String prefix, String text) =>
      _MdBlock._(kind: _MdBlockKind.listItem, prefix: prefix, text: text);
  factory _MdBlock.quote(String text) =>
      _MdBlock._(kind: _MdBlockKind.quote, text: text);
  const _MdBlock.divider() : this._(kind: _MdBlockKind.divider);
}
