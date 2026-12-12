import 'dart:async';

import 'package:PiliPlus/ai_agent/container/container_models.dart';
import 'package:PiliPlus/ai_agent/container/debian_container_service.dart';
import 'package:PiliPlus/utils/app_theme_icons.dart';
import 'package:PiliPlus/utils/design_style.dart';
import 'package:flutter/services.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

/// 轻量级 ANSI SGR 终端着色解析器（支持标准 16 色、亮色、加粗/暗淡与冗余 CSI/OSC 序列清理）
abstract final class TerminalAnsiParser {
  static final RegExp _csiRegex = RegExp(r'\x1B\[([0-9;]*)([A-Za-z])');
  static final RegExp _oscRegex = RegExp(r'\x1B\][^\x07\x1B]*(?:\x07|\x1B\\)');
  static final RegExp _otherEscRegex = RegExp(r'\x1B[@-_][0-?]*[ -/]*[@-~]|\x1B.');

  static const Map<int, Color> _fgColors = {
    30: Color(0xFF6B7280),
    31: Color(0xFFF87171),
    32: Color(0xFF4ADE80),
    33: Color(0xFFFBBF24),
    34: Color(0xFF60A5FA),
    35: Color(0xFFC084FC),
    36: Color(0xFF22D3EE),
    37: Color(0xFFE5E7EB),
    90: Color(0xFF9CA3AF),
    91: Color(0xFFFCA5A5),
    92: Color(0xFF86EFAC),
    93: Color(0xFFFDE047),
    94: Color(0xFF93C5FD),
    95: Color(0xFFD8B4FE),
    96: Color(0xFF67E8F9),
    97: Color(0xFFFFFFFF),
  };

  static const Map<int, Color> _bgColors = {
    40: Color(0xFF1F2937),
    41: Color(0xFF7F1D1D),
    42: Color(0xFF14532D),
    43: Color(0xFF78350F),
    44: Color(0xFF1E3A8A),
    45: Color(0xFF581C87),
    46: Color(0xFF164E63),
    47: Color(0xFF4B5563),
    100: Color(0xFF374151),
    101: Color(0xFF991B1B),
    102: Color(0xFF166534),
    103: Color(0xFF92400E),
    104: Color(0xFF1D4ED8),
    105: Color(0xFF6B21A8),
    106: Color(0xFF155E75),
    107: Color(0xFF6B7280),
  };

  static String stripAnsi(String raw) {
    return raw
        .replaceAll(_oscRegex, '')
        .replaceAll(_csiRegex, '')
        .replaceAll(_otherEscRegex, '');
  }

  static List<TextSpan> parseLine(String raw, TextStyle baseStyle) {
    final cleanOsc = raw.replaceAll(_oscRegex, '');
    if (!cleanOsc.contains('\x1B')) {
      return [TextSpan(text: cleanOsc, style: baseStyle)];
    }

    final spans = <TextSpan>[];
    var curStyle = baseStyle;
    var last = 0;

    for (final match in _csiRegex.allMatches(cleanOsc)) {
      if (match.start > last) {
        final chunk = cleanOsc
            .substring(last, match.start)
            .replaceAll(_otherEscRegex, '');
        if (chunk.isNotEmpty) {
          spans.add(TextSpan(text: chunk, style: curStyle));
        }
      }
      final cmd = match.group(2) ?? '';
      if (cmd == 'm') {
        curStyle = _applySgr(curStyle, baseStyle, match.group(1) ?? '');
      }
      last = match.end;
    }

    if (last < cleanOsc.length) {
      final tail = cleanOsc.substring(last).replaceAll(_otherEscRegex, '');
      if (tail.isNotEmpty) {
        spans.add(TextSpan(text: tail, style: curStyle));
      }
    }
    return spans.isEmpty ? [TextSpan(text: '', style: baseStyle)] : spans;
  }

  static TextStyle _applySgr(TextStyle cur, TextStyle base, String rawParams) {
    if (rawParams.trim().isEmpty) return base;
    final parts = rawParams.split(';').map((e) => int.tryParse(e) ?? 0).toList();
    var next = cur;
    for (var i = 0; i < parts.length; i++) {
      final code = parts[i];
      if (code == 0) {
        next = base;
      } else if (code == 1) {
        next = next.copyWith(fontWeight: FontWeight.w700);
      } else if (code == 22) {
        next = next.copyWith(fontWeight: FontWeight.w400);
      } else if (code == 3) {
        next = next.copyWith(fontStyle: FontStyle.italic);
      } else if (code == 4) {
        next = next.copyWith(decoration: TextDecoration.underline);
      } else if (code == 39) {
        next = next.copyWith(color: base.color);
      } else if (code == 49) {
        next = next.copyWith(backgroundColor: base.backgroundColor);
      } else if (_fgColors.containsKey(code)) {
        next = next.copyWith(color: _fgColors[code]);
      } else if (_bgColors.containsKey(code)) {
        next = next.copyWith(backgroundColor: _bgColors[code]);
      } else if (code == 38 && i + 2 < parts.length && parts[i + 1] == 5) {
        next = next.copyWith(color: _xterm256Color(parts[i + 2]));
        i += 2;
      } else if (code == 38 &&
          i + 4 < parts.length &&
          parts[i + 1] == 2) {
        next = next.copyWith(
          color: Color.fromARGB(
            255,
            parts[i + 2].clamp(0, 255),
            parts[i + 3].clamp(0, 255),
            parts[i + 4].clamp(0, 255),
          ),
        );
        i += 4;
      }
    }
    return next;
  }

  static Color _xterm256Color(int n) {
    final idx = n.clamp(0, 255);
    if (idx < 8) return _fgColors[30 + idx] ?? const Color(0xFFE5E7EB);
    if (idx < 16) return _fgColors[90 + (idx - 8)] ?? Colors.white;
    if (idx >= 232) {
      final gray = (8 + (idx - 232) * 10).clamp(0, 255);
      return Color.fromARGB(255, gray, gray, gray);
    }
    final c = idx - 16;
    final r = (c ~/ 36) * 51;
    final g = ((c % 36) ~/ 6) * 51;
    final b = (c % 6) * 51;
    return Color.fromARGB(255, r, g, b);
  }
}

/// 完整容器多会话交互终端面板（支持多 Tab 会话管理、工作目录与环境持久化、实时流式输出、Stdin、Ctrl+C 中断、ANSI 着色与历史回溯）
class ContainerTerminalPanel extends StatefulWidget {
  const ContainerTerminalPanel({
    super.key,
    required this.service,
    this.expandedHeight = 290,
  });

  final DebianContainerService service;
  final double expandedHeight;

  @override
  State<ContainerTerminalPanel> createState() => _ContainerTerminalPanelState();
}

class _ContainerTerminalPanelState extends State<ContainerTerminalPanel> {
  final TextEditingController _inputCtr = TextEditingController();
  final FocusNode _inputFocus = FocusNode();
  final ScrollController _scrollCtr = ScrollController();
  final TextEditingController _searchCtr = TextEditingController();

  int _historyCursor = -1;
  int _lastLineCount = 0;
  bool _tallConsole = false;
  bool? _showVirtualKeysOverride;
  bool _ctrlArmed = false;
  bool _ctrlLocked = false;
  bool _altArmed = false;
  bool _altLocked = false;
  int? _lastModifierTapMs;
  String? _lastModifierKey;

  bool _searchVisible = false;
  String _searchQuery = '';
  bool _searchCaseSensitive = false;
  int _activeMatchCursor = 0;

  bool _compressVerboseOutput = false;
  int _pageIndex = 0;
  bool _followLatestPage = true;
  final Set<String> _expandedCompressedGroups = <String>{};

  bool _effectiveShowVirtualKeys(BuildContext context) {
    if (_showVirtualKeysOverride != null) return _showVirtualKeysOverride!;
    final w = MediaQuery.sizeOf(context).width;
    return w < 700 ||
        Theme.of(context).platform == TargetPlatform.android ||
        Theme.of(context).platform == TargetPlatform.iOS;
  }

  void _insertTextAtCursor(String chunk) {
    final text = _inputCtr.text;
    final sel = _inputCtr.selection;
    final start = sel.isValid ? sel.start.clamp(0, text.length) : text.length;
    final end = sel.isValid ? sel.end.clamp(0, text.length) : text.length;
    final nextText = text.replaceRange(start, end, chunk);
    _inputCtr.value = TextEditingValue(
      text: nextText,
      selection: TextSelection.collapsed(offset: start + chunk.length),
    );
    _inputFocus.requestFocus();
  }

  void _moveCursor(int delta) {
    final text = _inputCtr.text;
    final cur = _inputCtr.selection.isValid
        ? _inputCtr.selection.baseOffset
        : text.length;
    final next = (cur + delta).clamp(0, text.length);
    _inputCtr.selection = TextSelection.collapsed(offset: next);
    _inputFocus.requestFocus();
  }

  void _handleTabKey(TerminalSessionState active) {
    if (active.isRunning) {
      unawaited(widget.service.sendRawStdinToSession(active.id, '\t'));
      return;
    }
    final text = _inputCtr.text;
    if (text.trim().isEmpty) {
      const candidates = ['ls -la ', 'cd /root/workspace', 'agy --version'];
      _insertTextAtCursor(candidates.first);
      return;
    }
    final words = text.split(RegExp(r'\s+'));
    final prefix = words.isNotEmpty ? words.last : '';
    const completions = [
      'agy',
      'acp',
      'apt-get',
      'curl',
      'python3',
      'uname',
      'whoami',
      '/root/workspace',
      '--version',
      '--help',
      '--stdio',
    ];
    final hit = completions.firstWhere(
      (c) => prefix.isNotEmpty && c.startsWith(prefix) && c != prefix,
      orElse: () => '',
    );
    if (hit.isNotEmpty) {
      final cut = text.length - prefix.length;
      final next = '${text.substring(0, cut)}$hit ';
      _inputCtr.value = TextEditingValue(
        text: next,
        selection: TextSelection.collapsed(offset: next.length),
      );
    } else {
      _insertTextAtCursor('  ');
    }
    _inputFocus.requestFocus();
  }

  void _scrollConsoleByPage(int direction) {
    if (!_scrollCtr.hasClients) return;
    final pos = _scrollCtr.position;
    final step = (pos.viewportDimension * 0.78).clamp(80.0, 600.0);
    final next = (pos.pixels + direction * step).clamp(
      pos.minScrollExtent,
      pos.maxScrollExtent,
    );
    _scrollCtr.animateTo(
      next,
      duration: const Duration(milliseconds: 140),
      curve: Curves.easeOut,
    );
  }

  void _handleVirtualKey(String keyId, TerminalSessionState active) {
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    if (keyId == 'CTRL') {
      final isDoubleTap =
          _lastModifierKey == 'CTRL' &&
          _lastModifierTapMs != null &&
          (nowMs - _lastModifierTapMs!) < 360;
      _lastModifierKey = 'CTRL';
      _lastModifierTapMs = nowMs;
      setState(() {
        if (isDoubleTap && _ctrlArmed) {
          _ctrlLocked = true;
        } else if (_ctrlLocked) {
          _ctrlLocked = false;
          _ctrlArmed = false;
        } else {
          _ctrlArmed = !_ctrlArmed;
          if (!_ctrlArmed) _ctrlLocked = false;
        }
      });
      _inputFocus.requestFocus();
      return;
    }
    if (keyId == 'ALT') {
      final isDoubleTap =
          _lastModifierKey == 'ALT' &&
          _lastModifierTapMs != null &&
          (nowMs - _lastModifierTapMs!) < 360;
      _lastModifierKey = 'ALT';
      _lastModifierTapMs = nowMs;
      setState(() {
        if (isDoubleTap && _altArmed) {
          _altLocked = true;
        } else if (_altLocked) {
          _altLocked = false;
          _altArmed = false;
        } else {
          _altArmed = !_altArmed;
          if (!_altArmed) _altLocked = false;
        }
      });
      _inputFocus.requestFocus();
      return;
    }

    final useCtrl = _ctrlArmed || _ctrlLocked;
    final useAlt = _altArmed || _altLocked;
    if ((_ctrlArmed && !_ctrlLocked) || (_altArmed && !_altLocked)) {
      setState(() {
        if (!_ctrlLocked) _ctrlArmed = false;
        if (!_altLocked) _altArmed = false;
      });
    }

    if (useCtrl) {
      switch (keyId) {
        case 'c':
        case '^C':
          if (active.isRunning) {
            unawaited(widget.service.interruptSession(active.id));
          } else {
            _inputCtr.clear();
          }
          return;
        case 'd':
        case '^D':
          if (active.isRunning) {
            unawaited(
              widget.service.sendRawStdinToSession(
                active.id,
                '\x04',
                echoLine: '^D',
              ),
            );
          }
          return;
        case 'l':
        case '^L':
          widget.service.clearTerminalSession(active.id);
          return;
        case 'z':
        case '^Z':
          if (active.isRunning) {
            unawaited(
              widget.service.sendRawStdinToSession(
                active.id,
                '\x1A',
                echoLine: '^Z',
              ),
            );
          }
          return;
      }
    }

    switch (keyId) {
      case 'ESC':
        if (active.isRunning) {
          unawaited(widget.service.sendRawStdinToSession(active.id, '\x1B'));
        } else {
          _inputCtr.clear();
          _historyCursor = -1;
        }
        return;
      case 'TAB':
        _handleTabKey(active);
        return;
      case 'UP':
        if (active.isRunning) {
          unawaited(widget.service.sendRawStdinToSession(active.id, '\x1B[A'));
        } else {
          _recallHistory(active, -1);
        }
        return;
      case 'DOWN':
        if (active.isRunning) {
          unawaited(widget.service.sendRawStdinToSession(active.id, '\x1B[B'));
        } else {
          _recallHistory(active, 1);
        }
        return;
      case 'LEFT':
        if (active.isRunning && _inputCtr.text.isEmpty) {
          unawaited(widget.service.sendRawStdinToSession(active.id, '\x1B[D'));
        } else {
          _moveCursor(-1);
        }
        return;
      case 'RIGHT':
        if (active.isRunning && _inputCtr.text.isEmpty) {
          unawaited(widget.service.sendRawStdinToSession(active.id, '\x1B[C'));
        } else {
          _moveCursor(1);
        }
        return;
      case 'HOME':
        if (active.isRunning && _inputCtr.text.isEmpty) {
          unawaited(widget.service.sendRawStdinToSession(active.id, '\x1B[H'));
        } else {
          _inputCtr.selection = const TextSelection.collapsed(offset: 0);
          _inputFocus.requestFocus();
        }
        return;
      case 'END':
        if (active.isRunning && _inputCtr.text.isEmpty) {
          unawaited(widget.service.sendRawStdinToSession(active.id, '\x1B[F'));
        } else {
          _inputCtr.selection = TextSelection.collapsed(
            offset: _inputCtr.text.length,
          );
          _inputFocus.requestFocus();
        }
        return;
      case 'PGUP':
        _scrollConsoleByPage(-1);
        return;
      case 'PGDN':
        _scrollConsoleByPage(1);
        return;
      case '^C':
        if (active.isRunning) {
          unawaited(widget.service.interruptSession(active.id));
        } else {
          _inputCtr.clear();
        }
        return;
      case '^D':
        if (active.isRunning) {
          unawaited(
            widget.service.sendRawStdinToSession(
              active.id,
              '\x04',
              echoLine: '^D',
            ),
          );
        } else {
          SmartDialog.showToast('当前无运行中进程可发送 EOF (^D)');
        }
        return;
      case '^L':
        widget.service.clearTerminalSession(active.id);
        return;
      case '^Z':
        if (active.isRunning) {
          unawaited(
            widget.service.sendRawStdinToSession(
              active.id,
              '\x1A',
              echoLine: '^Z',
            ),
          );
        } else {
          SmartDialog.showToast('当前无运行中进程可挂起 (^Z)');
        }
        return;
      case '^O':
        if (active.isRunning) {
          unawaited(widget.service.sendRawStdinToSession(active.id, '\x0F'));
        }
        return;
      case '^X':
        if (active.isRunning) {
          unawaited(widget.service.sendRawStdinToSession(active.id, '\x18'));
        }
        return;
      default:
        _insertTextAtCursor(useAlt ? '\x1B$keyId' : keyId);
        return;
    }
  }

  void _handleCustomVirtualKey(
    TerminalVirtualKeySpec spec,
    TerminalSessionState active,
  ) {
    if (spec.kind == TerminalVirtualKeyKind.action ||
        spec.kind == TerminalVirtualKeyKind.modifier ||
        spec.kind == TerminalVirtualKeyKind.danger) {
      _handleVirtualKey(spec.payload, active);
      return;
    }
    if (spec.autoSubmit) {
      _inputCtr.text = spec.payload;
      _inputCtr.selection = TextSelection.collapsed(
        offset: spec.payload.length,
      );
      unawaited(_submitInput(active));
    } else {
      _insertTextAtCursor(spec.payload);
    }
  }

  Future<void> _copyTerminalOutput(
    TerminalSessionState active,
    String mode,
  ) async {
    final lines = active.lines;
    if (lines.isEmpty) {
      SmartDialog.showToast('当前终端暂无可复制输出');
      return;
    }
    String text = '';
    String toast = '已复制';
    switch (mode) {
      case 'all_plain':
        text = lines.map((e) => TerminalAnsiParser.stripAnsi(e.text)).join('\n');
        toast = '已复制全部纯文本输出（已去 ANSI 颜色码）';
      case 'all_raw':
        text = lines.map((e) => e.text).join('\n');
        toast = '已复制全部原始输出（含 ANSI 控制码）';
      case 'last_cmd':
        final lastCmd = lines.lastWhere(
          (e) => e.isCommand,
          orElse: () => const ContainerConsoleLine(timestampMs: 0, text: ''),
        );
        text = TerminalAnsiParser.stripAnsi(lastCmd.text)
            .replaceFirst(RegExp(r'^\[[^\]]+\][\$#]\s*'), '')
            .replaceFirst(RegExp(r'^\$\s*'), '');
        toast = '已复制最近一条命令';
      case 'last_output':
        final lastCmdIdx = lines.lastIndexWhere((e) => e.isCommand);
        final slice = lastCmdIdx >= 0 ? lines.sublist(lastCmdIdx + 1) : lines;
        text = slice.map((e) => TerminalAnsiParser.stripAnsi(e.text)).join('\n');
        toast = '已复制最近一次命令输出';
      case 'last_pair':
        final lastCmdIdx = lines.lastIndexWhere((e) => e.isCommand);
        final slice = lastCmdIdx >= 0 ? lines.sublist(lastCmdIdx) : lines;
        text = slice.map((e) => TerminalAnsiParser.stripAnsi(e.text)).join('\n');
        toast = '已复制最近一次命令与完整输出';
    }
    if (text.trim().isEmpty) {
      SmartDialog.showToast('所选范围暂无内容');
      return;
    }
    await Clipboard.setData(ClipboardData(text: text));
    SmartDialog.showToast(toast);
  }

  Future<void> _showCustomVirtualKeyDialog() async {
    final cfg = widget.service.config.value;
    var items = List<TerminalVirtualKeySpec>.from(cfg.effectiveVirtualKeys);
    var twoRows = cfg.virtualKeyTwoRows;
    final labelCtr = TextEditingController();
    final payloadCtr = TextEditingController();
    var autoSubmit = false;

    await showDesignDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => DesignAlertDialog(
          maxWidth: 520,
          titleIconRole: AppIconRole.tune,
          title: const Text('自定义终端虚拟键盘与按键栏'),
          content: SizedBox(
            width: 480,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      DesignActionChip(
                        compact: true,
                        label: const Text('默认全功能'),
                        onPressed: () => setLocal(
                          () => items = List.of(TerminalVirtualKeySpec.defaultKeys),
                        ),
                      ),
                      DesignActionChip(
                        compact: true,
                        label: const Text('Linux 运维预设'),
                        onPressed: () => setLocal(
                          () => items = List.of(TerminalVirtualKeySpec.linuxOpsPreset),
                        ),
                      ),
                      DesignActionChip(
                        compact: true,
                        label: const Text('Vim/Nano 预设'),
                        onPressed: () => setLocal(
                          () => items = List.of(TerminalVirtualKeySpec.editorPreset),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  DesignSwitchListTile(
                    title: const Text('双排换行展示虚拟按键'),
                    subtitle: const Text('开启后自动多行折行展示，减少横向滑动找键'),
                    value: twoRows,
                    onChanged: (v) => setLocal(() => twoRows = v),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: labelCtr,
                          decoration: const InputDecoration(
                            isDense: true,
                            labelText: '显示名称 (如 su - / | grep)',
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: payloadCtr,
                          decoration: const InputDecoration(
                            isDense: true,
                            labelText: '输入字符或命令',
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Expanded(
                        child: CheckboxListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          controlAffinity: ListTileControlAffinity.leading,
                          value: autoSubmit,
                          onChanged: (v) => setLocal(() => autoSubmit = v ?? false),
                          title: const Text('点击即执行', style: TextStyle(fontSize: 12)),
                        ),
                      ),
                      FilledButton.tonalIcon(
                        onPressed: () {
                          final lbl = labelCtr.text.trim();
                          final pay = payloadCtr.text.isEmpty ? lbl : payloadCtr.text;
                          if (lbl.isEmpty && pay.isEmpty) return;
                          setLocal(() {
                            items.add(
                              TerminalVirtualKeySpec(
                                id: 'usr_${DateTime.now().microsecondsSinceEpoch}',
                                label: lbl.isEmpty ? pay : lbl,
                                payload: pay,
                                kind: TerminalVirtualKeyKind.snippet,
                                autoSubmit: autoSubmit,
                              ),
                            );
                            labelCtr.clear();
                            payloadCtr.clear();
                            autoSubmit = false;
                          });
                        },
                        icon: const Icon(Icons.add_rounded, size: 16),
                        label: const Text('添加按键'),
                      ),
                    ],
                  ),
                  const Divider(height: 16),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 220),
                    child: ListView.builder(
                      shrinkWrap: true,
                      itemCount: items.length,
                      itemBuilder: (_, idx) {
                        final k = items[idx];
                        return ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          title: Text('${k.label}  [${k.payload}]${k.autoSubmit ? ' · 即时执行' : ''}'),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (idx > 0)
                                IconButton(
                                  icon: const Icon(Icons.arrow_upward_rounded, size: 16),
                                  onPressed: () => setLocal(() {
                                    final cur = items.removeAt(idx);
                                    items.insert(idx - 1, cur);
                                  }),
                                ),
                              if (idx < items.length - 1)
                                IconButton(
                                  icon: const Icon(Icons.arrow_downward_rounded, size: 16),
                                  onPressed: () => setLocal(() {
                                    final cur = items.removeAt(idx);
                                    items.insert(idx + 1, cur);
                                  }),
                                ),
                              IconButton(
                                icon: const Icon(Icons.delete_outline_rounded, size: 16),
                                onPressed: items.length <= 1
                                    ? null
                                    : () => setLocal(() => items.removeAt(idx)),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () async {
                Navigator.pop(ctx);
                await widget.service.updateConfig(
                  (cur) => cur.copyWith(
                    customVirtualKeys: items,
                    virtualKeyTwoRows: twoRows,
                  ),
                );
                SmartDialog.showToast('已保存虚拟键盘配置 (${items.length} 个按键)');
              },
              child: const Text('保存配置'),
            ),
          ],
        ),
      ),
    );
    labelCtr.dispose();
    payloadCtr.dispose();
  }

  @override
  void dispose() {
    _inputCtr.dispose();
    _inputFocus.dispose();
    _scrollCtr.dispose();
    _searchCtr.dispose();
    super.dispose();
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollCtr.hasClients) {
        _scrollCtr.animateTo(
          _scrollCtr.position.maxScrollExtent,
          duration: const Duration(milliseconds: 140),
          curve: Curves.easeOut,
        );
      }
    });
  }

  Future<void> _submitInput(TerminalSessionState session) async {
    final text = _inputCtr.text;
    if (_ctrlArmed && text.trim().length == 1) {
      final ch = text.trim().toLowerCase();
      _inputCtr.clear();
      setState(() => _ctrlArmed = false);
      if (ch == 'c' || ch == 'd' || ch == 'l') {
        _handleVirtualKey('^${ch.toUpperCase()}', session);
        return;
      }
    }
    if (_ctrlArmed || _altArmed) {
      setState(() {
        _ctrlArmed = false;
        _altArmed = false;
      });
    }
    if (text.trim().isEmpty) return;
    _inputCtr.clear();
    _historyCursor = -1;
    if (session.isRunning) {
      await widget.service.sendStdinToSession(session.id, text);
    } else {
      unawaited(widget.service.runTerminalCommand(text, sessionId: session.id));
    }
    _scrollToBottom();
    _inputFocus.requestFocus();
  }

  void _recallHistory(TerminalSessionState session, int delta) {
    final hist = session.commandHistory;
    if (hist.isEmpty) return;
    if (_historyCursor == -1) {
      if (delta < 0) {
        _historyCursor = hist.length - 1;
      } else {
        return;
      }
    } else {
      _historyCursor = (_historyCursor + delta).clamp(0, hist.length);
      if (_historyCursor == hist.length) {
        _historyCursor = -1;
        _inputCtr.clear();
        return;
      }
    }
    final cmd = hist[_historyCursor];
    _inputCtr.value = TextEditingValue(
      text: cmd,
      selection: TextSelection.collapsed(offset: cmd.length),
    );
  }

  Future<void> _renameSessionDialog(TerminalSessionState session) async {
    final ctr = TextEditingController(text: session.title);
    final res = await showDesignDialog<String>(
      context: context,
      builder: (ctx) => DesignAlertDialog(
        titleIconRole: AppIconRole.edit,
        title: const Text('重命名终端会话'),
        content: TextField(
          controller: ctr,
          autofocus: true,
          decoration: const InputDecoration(
            isDense: true,
            labelText: '会话名称',
          ),
          onSubmitted: (v) => Navigator.pop(ctx, v),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, ctr.text),
            child: const Text('确定'),
          ),
        ],
      ),
    );
    ctr.dispose();
    if (res != null && res.trim().isNotEmpty) {
      widget.service.renameTerminalSession(session.id, res);
    }
  }

  Future<void> _showSessionEnvDialog(TerminalSessionState session) async {
    final cwdCtr = TextEditingController(text: session.workingDir);
    await showDesignDialog<void>(
      context: context,
      builder: (ctx) => DesignAlertDialog(
        titleIconRole: AppIconRole.folder,
        title: Text('${session.title} · 会话工作区与环境'),
        content: SizedBox(
          width: 420,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: cwdCtr,
                  decoration: const InputDecoration(
                    isDense: true,
                    labelText: '当前工作目录 (pwd)',
                    hintText: '/root/workspace',
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  '已记录临时环境变量 (${session.sessionEnv.length})',
                  style: Theme.of(ctx).textTheme.labelMedium,
                ),
                const SizedBox(height: 6),
                if (session.sessionEnv.isEmpty)
                  const Text(
                    '暂无额外导出变量（可通过 export KEY=VALUE 设置）',
                    style: TextStyle(fontSize: 12, color: Colors.grey),
                  )
                else
                  ...session.sessionEnv.entries.map(
                    (e) => Text(
                      '${e.key}=${e.value}',
                      style: const TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 12,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.pop(ctx);
              unawaited(widget.service.restartTerminalSession(session.id));
            },
            child: const Text('重置会话'),
          ),
          FilledButton(
            onPressed: () {
              final next = cwdCtr.text.trim();
              Navigator.pop(ctx);
              if (next.isNotEmpty && next != session.workingDir) {
                unawaited(
                  widget.service.runTerminalCommand(
                    'cd "$next"',
                    sessionId: session.id,
                  ),
                );
              }
            },
            child: const Text('切换目录'),
          ),
        ],
      ),
    );
    cwdCtr.dispose();
  }

  Future<void> _openFullscreenTerminal() async {
    final tokens = AppDesign.of(context);
    await showDesignDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: tokens.cardColor,
        shape: tokens.cardShape(),
        insetPadding: const EdgeInsets.all(16),
        child: SizedBox(
          width: 1080,
          height: MediaQuery.sizeOf(ctx).height * 0.85,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: ContainerTerminalPanel(
              service: widget.service,
              expandedHeight: MediaQuery.sizeOf(ctx).height * 0.56,
            ),
          ),
        ),
      ),
    );
  }

  String _shortCwd(String cwd) {
    if (cwd == '/root/workspace') return '~/workspace';
    if (cwd.startsWith('/root/')) return '~/${cwd.substring(6)}';
    return cwd;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final tokens = AppDesign.of(context);
    final radius = tokens.controlRadius;

    return Obx(() {
      final cfg = widget.service.config.value;
      final sessions = widget.service.terminalSessions.toList();
      final activeId = widget.service.activeTerminalSessionId.value;
      final active = sessions.cast<TerminalSessionState?>().firstWhere(
            (s) => s?.id == activeId,
            orElse: () => null,
          ) ??
          widget.service.activeTerminalSession;
      final cap = widget.service.capabilities.value;
      final lines = active.lines;
      if (lines.length != _lastLineCount) {
        _lastLineCount = lines.length;
        if (_followLatestPage) {
          _scrollToBottom();
        }
      }

      final pageSize = cfg.terminalPageSize.clamp(30, 500);
      final displayItems = _buildDisplayEntries(lines);
      final totalItems = displayItems.length;
      final totalPages = totalItems == 0
          ? 1
          : ((totalItems + pageSize - 1) ~/ pageSize);
      final currentPage = _followLatestPage
          ? (totalPages - 1)
          : _pageIndex.clamp(0, totalPages - 1);
      final startIdx = currentPage * pageSize;
      final endIdx = (startIdx + pageSize).clamp(0, totalItems);
      final pageItems = totalItems == 0
          ? const <_TerminalDisplayEntry>[]
          : displayItems.sublist(startIdx, endIdx);

      final matches = _collectSearchMatches(displayItems);
      final safeMatchCursor = matches.isEmpty
          ? 0
          : _activeMatchCursor.clamp(0, matches.length - 1);

      final consoleH = _tallConsole
          ? (widget.expandedHeight + 170)
          : widget.expandedHeight;

      final titleStrip = Wrap(
        spacing: 8,
        runSpacing: 6,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(
            '容器多会话交互终端',
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(
              horizontal: 8,
              vertical: 3,
            ),
            decoration: BoxDecoration(
              color: cs.surfaceContainerHighest.withValues(alpha: 0.7),
              borderRadius: BorderRadius.circular(radius),
            ),
            child: Text(
              '${active.currentUser}@debian:${_shortCwd(active.workingDir)}',
              style: const TextStyle(
                fontFamily: 'monospace',
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          if (cap != null)
            Text(
              cap.backendKind,
              style: theme.textTheme.labelSmall?.copyWith(
                color: cs.onSurfaceVariant,
              ),
            ),
          if (active.lastExitCode != null)
            Container(
              padding: const EdgeInsets.symmetric(
                horizontal: 6,
                vertical: 2,
              ),
              decoration: BoxDecoration(
                color: active.lastExitCode == 0
                    ? Colors.green.withValues(alpha: 0.14)
                    : cs.errorContainer.withValues(alpha: 0.75),
                borderRadius: BorderRadius.circular(radius - 2),
              ),
              child: Text(
                'exit ${active.lastExitCode}',
                style: TextStyle(
                  fontSize: 11,
                  fontFamily: 'monospace',
                  fontWeight: FontWeight.w600,
                  color: active.lastExitCode == 0
                      ? Colors.green.shade400
                      : cs.onErrorContainer,
                ),
              ),
            ),
        ],
      );

      final actionStrip = SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (active.isRunning)
              Padding(
                padding: const EdgeInsets.only(right: 4),
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: cs.error,
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                  ),
                  onPressed: () =>
                      unawaited(widget.service.interruptSession(active.id)),
                  icon: const Icon(Icons.stop_circle_outlined, size: 15),
                  label: const Text('中断 (Ctrl+C)', style: TextStyle(fontSize: 12)),
                ),
              ),
            IconButton(
              visualDensity: VisualDensity.compact,
              tooltip: '会话目录与环境变量',
              onPressed: () => _showSessionEnvDialog(active),
              icon: const Icon(Icons.folder_open_rounded, size: 18),
            ),
            IconButton(
              visualDensity: VisualDensity.compact,
              tooltip: '重命名当前会话',
              onPressed: () => _renameSessionDialog(active),
              icon: const Icon(Icons.drive_file_rename_outline, size: 18),
            ),
            IconButton(
              visualDensity: VisualDensity.compact,
              tooltip: '重置当前会话',
              onPressed: () =>
                  unawaited(widget.service.restartTerminalSession(active.id)),
              icon: const Icon(Icons.restart_alt_rounded, size: 18),
            ),
            IconButton(
              visualDensity: VisualDensity.compact,
              tooltip: _effectiveShowVirtualKeys(context)
                  ? '隐藏虚拟功能键'
                  : '显示虚拟功能键 (Ctrl/Esc/Tab/方向键)',
              onPressed: () => setState(
                () => _showVirtualKeysOverride =
                    !_effectiveShowVirtualKeys(context),
              ),
              icon: DesignThemeIcon(
                icon: Icons.keyboard_alt_outlined,
                selected: _effectiveShowVirtualKeys(context),
                color: _effectiveShowVirtualKeys(context)
                    ? cs.primary
                    : cs.onSurfaceVariant,
                size: 18,
              ),
            ),
            IconButton(
              visualDensity: VisualDensity.compact,
              tooltip: _tallConsole ? '收起高度' : '展开控制台',
              onPressed: () => setState(() => _tallConsole = !_tallConsole),
              icon: Icon(
                _tallConsole
                    ? Icons.unfold_less_rounded
                    : Icons.unfold_more_rounded,
                size: 18,
              ),
            ),
            IconButton(
              visualDensity: VisualDensity.compact,
              tooltip: '全屏终端窗口',
              onPressed: _openFullscreenTerminal,
              icon: const Icon(Icons.open_in_full_rounded, size: 17),
            ),
            IconButton(
              visualDensity: VisualDensity.compact,
              tooltip: _searchVisible ? '收起输出搜索' : '搜索终端输出',
              onPressed: () {
                setState(() => _searchVisible = !_searchVisible);
              },
              icon: DesignThemeIcon(
                icon: Icons.search_rounded,
                selected: _searchVisible,
                color: _searchVisible ? cs.primary : cs.onSurfaceVariant,
                size: 18,
              ),
            ),
            IconButton(
              visualDensity: VisualDensity.compact,
              tooltip: _compressVerboseOutput ? '展开全部冗余行' : '智能压缩长输出块',
              onPressed: () {
                setState(() {
                  _compressVerboseOutput = !_compressVerboseOutput;
                });
              },
              icon: DesignThemeIcon(
                icon: Icons.compress_rounded,
                selected: _compressVerboseOutput,
                color: _compressVerboseOutput
                    ? cs.primary
                    : cs.onSurfaceVariant,
                size: 18,
              ),
            ),
            DesignPopupMenuButton<String>(
              tooltip: '复制 / 高级复制选项',
              onSelected: (mode) => unawaited(_copyTerminalOutput(active, mode)),
              itemBuilder: (_) => const [
                PopupMenuItem(
                  value: 'all_plain',
                  child: Text('复制全部纯文本 (去 ANSI 颜色)'),
                ),
                PopupMenuItem(
                  value: 'all_raw',
                  child: Text('复制全部原始日志 (含 ANSI)'),
                ),
                PopupMenuItem(
                  value: 'last_cmd',
                  child: Text('仅复制最近一条命令'),
                ),
                PopupMenuItem(
                  value: 'last_output',
                  child: Text('仅复制最近一次输出'),
                ),
                PopupMenuItem(
                  value: 'last_pair',
                  child: Text('复制最近一次命令 + 输出'),
                ),
              ],
              icon: const Icon(Icons.copy_rounded, size: 18),
            ),
            IconButton(
              visualDensity: VisualDensity.compact,
              tooltip: '清屏 (clear)',
              onPressed: lines.isEmpty
                  ? null
                  : () => widget.service.clearTerminalSession(active.id),
              icon: const Icon(Icons.clear_all_rounded, size: 18),
            ),
          ],
        ),
      );

      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 顶部标题与全局终端动作栏（窄屏自动双行防溢出）
          LayoutBuilder(
            builder: (context, constraints) {
              if (constraints.maxWidth >= 780) {
                return Row(
                  children: [
                    Expanded(child: titleStrip),
                    const SizedBox(width: 8),
                    Flexible(flex: 0, child: actionStrip),
                  ],
                );
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  titleStrip,
                  const SizedBox(height: 4),
                  actionStrip,
                ],
              );
            },
          ),
          const SizedBox(height: 8),

          // 多会话 Tab 条
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final sess in sessions)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: GestureDetector(
                      onDoubleTap: () => _renameSessionDialog(sess),
                      child: DesignInteractive(
                        borderRadius: BorderRadius.circular(radius),
                        onTap: () =>
                            widget.service.switchTerminalSession(sess.id),
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 160),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: sess.id == active.id
                                ? cs.primaryContainer
                                : tokens.elevatedFillColor,
                            borderRadius: BorderRadius.circular(radius),
                            border: Border.all(
                              color: sess.id == active.id
                                  ? cs.primary.withValues(alpha: 0.45)
                                  : tokens.hairlineColor,
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (sess.isRunning)
                                const Padding(
                                  padding: EdgeInsets.only(right: 6),
                                  child: SizedBox(
                                    width: 10,
                                    height: 10,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 1.6,
                                    ),
                                  ),
                                )
                              else
                                Container(
                                  width: 7,
                                  height: 7,
                                  margin: const EdgeInsets.only(right: 6),
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: (sess.lastExitCode ?? 0) == 0
                                        ? Colors.green
                                        : cs.error,
                                  ),
                                ),
                              Text(
                                '${sess.title} · ${_shortCwd(sess.workingDir)}',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: sess.id == active.id
                                      ? FontWeight.w700
                                      : FontWeight.w500,
                                  color: sess.id == active.id
                                      ? cs.onPrimaryContainer
                                      : cs.onSurface,
                                ),
                              ),
                              if (sessions.length > 1) ...[
                                const SizedBox(width: 6),
                                GestureDetector(
                                  onTap: () => unawaited(
                                    widget.service.closeTerminalSession(sess.id),
                                  ),
                                  child: Icon(
                                    Icons.close_rounded,
                                    size: 14,
                                    color: sess.id == active.id
                                        ? cs.onPrimaryContainer
                                        : cs.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                DesignActionChip(
                  compact: true,
                  avatar: const Icon(Icons.add_rounded, size: 15),
                  label: const Text('新建会话'),
                  onPressed: () {
                    widget.service.createTerminalSession(
                      workingDir: active.workingDir,
                    );
                  },
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),

          // 快捷命令与目录/历史操作条
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                if (active.commandHistory.isNotEmpty) ...[
                  PopupMenuButton<String>(
                    tooltip: '历史命令',
                    onSelected: (cmd) {
                      _inputCtr.text = cmd;
                      _inputCtr.selection = TextSelection.collapsed(
                        offset: cmd.length,
                      );
                      _inputFocus.requestFocus();
                    },
                    itemBuilder: (_) => active.commandHistory.reversed
                        .take(15)
                        .map(
                          (cmd) => PopupMenuItem<String>(
                            value: cmd,
                            child: Text(
                              cmd,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontFamily: 'monospace',
                                fontSize: 12,
                              ),
                            ),
                          ),
                        )
                        .toList(),
                    child: Container(
                      margin: const EdgeInsets.only(right: 6),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: tokens.elevatedFillColor,
                        borderRadius: BorderRadius.circular(radius),
                        border: Border.all(color: tokens.hairlineColor),
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.history_rounded, size: 14),
                          SizedBox(width: 4),
                          Text('历史', style: TextStyle(fontSize: 12)),
                        ],
                      ),
                    ),
                  ),
                ],
                for (final preset in const [
                  'pwd',
                  'ls -la',
                  'whoami',
                  'su -',
                  'cd /',
                  'cd /root/workspace',
                  'uname -a',
                  'env',
                  'agy acp --help',
                ])
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: DesignActionChip(
                      compact: true,
                      label: Text(preset),
                      onPressed: !cfg.enabled || active.isRunning
                          ? null
                          : () {
                              unawaited(
                                widget.service.runTerminalCommand(
                                  preset,
                                  sessionId: active.id,
                                ),
                              );
                            },
                    ),
                  ),
              ],
            ),
          ),
          if (_searchVisible) ...[
            const SizedBox(height: 6),
            _buildTerminalSearchBar(
              cs: cs,
              tokens: tokens,
              matches: matches,
              activeCursor: safeMatchCursor,
              displayItems: displayItems,
              pageSize: pageSize,
            ),
          ],
          const SizedBox(height: 8),

          // ANSI 着色终端视口（支持自由选词、输出搜索高亮与折叠展开）
          AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            height: consoleH,
            width: double.infinity,
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: const Color(0xFF0E1117),
              borderRadius: BorderRadius.circular(radius),
              border: Border.all(
                color: cs.outlineVariant.withValues(alpha: 0.32),
              ),
            ),
            child: pageItems.isEmpty
                ? Center(
                    child: Text(
                      cfg.enabled
                          ? '输入命令（支持 su / cd / export 持久化、流式输出、ANSI 色彩、↑↓ 历史记录）...'
                          : '容器当前处于默认关闭状态 · 开启并启动后即可使用多会话交互终端',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: Color(0xFF9AA4B2),
                        fontSize: 12,
                      ),
                    ),
                  )
                : SelectionArea(
                    child: ListView.builder(
                      controller: _scrollCtr,
                      itemCount: pageItems.length,
                      itemBuilder: (_, i) {
                        final entry = pageItems[i];
                        if (entry.compressedCount > 0) {
                          return Padding(
                            padding: const EdgeInsets.symmetric(vertical: 4),
                            child: DesignInteractive(
                              onTap: () {
                                setState(() {
                                  _expandedCompressedGroups.add(entry.groupId);
                                });
                              },
                              borderRadius: BorderRadius.circular(6),
                              backgroundColor: const Color(0xFF1F2937),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 5,
                                ),
                                child: Text(
                                  '⋯ 已压缩 ${entry.compressedCount} 行连续输出 · 点击原地展开全部',
                                  style: const TextStyle(
                                    fontFamily: 'monospace',
                                    fontSize: 11.5,
                                    color: Color(0xFF93C5FD),
                                  ),
                                ),
                              ),
                            ),
                          );
                        }
                        final line = entry.line!;
                        final globalIndex = startIdx + i;
                        final isHighlightedRow =
                            matches.isNotEmpty &&
                            matches[safeMatchCursor] == globalIndex;
                        final baseColor = line.isCommand
                            ? const Color(0xFF7DD3FC)
                            : (line.isError
                                  ? const Color(0xFFFCA5A5)
                                  : (line.isSystem
                                        ? const Color(0xFF86EFAC)
                                        : const Color(0xFFE5E7EB)));
                        final baseStyle = TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 12.2,
                          height: 1.38,
                          fontWeight: line.isCommand
                              ? FontWeight.w600
                              : FontWeight.w400,
                          color: baseColor,
                        );
                        return Container(
                          margin: const EdgeInsets.only(bottom: 2),
                          padding: isHighlightedRow
                              ? const EdgeInsets.symmetric(horizontal: 4)
                              : EdgeInsets.zero,
                          decoration: isHighlightedRow
                              ? BoxDecoration(
                                  color: const Color(0xFF334155),
                                  borderRadius: BorderRadius.circular(4),
                                )
                              : null,
                          child: Text.rich(
                            TextSpan(
                              children: _buildStyledSpans(
                                line.text,
                                baseStyle,
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
          ),
          if (totalItems > pageSize || totalPages > 1 || _compressVerboseOutput) ...[
            const SizedBox(height: 6),
            _buildTerminalPaginationBar(
              cs: cs,
              tokens: tokens,
              currentPage: currentPage,
              totalPages: totalPages,
              totalItems: totalItems,
              pageSize: pageSize,
            ),
          ],
          const SizedBox(height: 8),

          if (_effectiveShowVirtualKeys(context)) ...[
            _buildVirtualKeyStrip(context, theme, cs, tokens, active, cfg.enabled),
            const SizedBox(height: 6),
          ],

          // 交互输入栏（支持 ↑↓ 历史导航与运行时 Stdin 发送）
          Focus(
            onKeyEvent: (_, event) {
              if (event is KeyDownEvent) {
                if (event.logicalKey == LogicalKeyboardKey.arrowUp) {
                  _recallHistory(active, -1);
                  return KeyEventResult.handled;
                }
                if (event.logicalKey == LogicalKeyboardKey.arrowDown) {
                  _recallHistory(active, 1);
                  return KeyEventResult.handled;
                }
                if (HardwareKeyboard.instance.isControlPressed &&
                    event.logicalKey == LogicalKeyboardKey.keyL) {
                  widget.service.clearTerminalSession(active.id);
                  return KeyEventResult.handled;
                }
              }
              return KeyEventResult.ignored;
            },
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _inputCtr,
                    focusNode: _inputFocus,
                    enabled: cfg.enabled,
                    onSubmitted: (_) => unawaited(_submitInput(active)),
                    style: const TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 12.5,
                    ),
                    decoration: InputDecoration(
                      isDense: true,
                      prefixText: active.isRunning
                          ? 'stdin> '
                          : '${active.currentUser}@${_shortCwd(active.workingDir)}${active.currentUser == 'root' ? '#' : r'$'} ',
                      prefixStyle: TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: active.isRunning ? cs.tertiary : cs.primary,
                      ),
                      hintText: active.isRunning
                          ? '正在运行 (${active.activeCommand}) · 输入内容发送到标准输入(stdin) 或点中断'
                          : '输入 Debian Shell 命令 (支持 cd / export / ↑↓ 历史)...',
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                if (active.commandHistory.isNotEmpty)
                  IconButton(
                    tooltip: '上一条历史命令',
                    onPressed: () => _recallHistory(active, -1),
                    icon: const Icon(Icons.keyboard_arrow_up_rounded, size: 18),
                  ),
                FilledButton.icon(
                  onPressed: !cfg.enabled
                      ? null
                      : () => unawaited(_submitInput(active)),
                  icon: active.isRunning
                      ? const Icon(Icons.keyboard_return_rounded, size: 17)
                      : const DesignThemeIcon(
                          role: AppIconRole.send,
                          icon: Icons.send_rounded,
                          size: 17,
                        ),
                  label: Text(active.isRunning ? '发送' : '执行'),
                ),
              ],
            ),
          ),
        ],
      );
    });
  }

  Widget _buildVirtualKeyStrip(
    BuildContext context,
    ThemeData theme,
    ColorScheme cs,
    AppDesignTokens tokens,
    TerminalSessionState active,
    bool enabled,
  ) {
    final cfg = widget.service.config.value;
    final keyList = cfg.effectiveVirtualKeys;

    Widget buildKeyChip(TerminalVirtualKeySpec spec) {
      final isCtrl = spec.payload == 'CTRL';
      final isAlt = spec.payload == 'ALT';
      final isLocked = (isCtrl && _ctrlLocked) || (isAlt && _altLocked);
      final isActive =
          isLocked || (isCtrl && _ctrlArmed) || (isAlt && _altArmed);
      final chipRadius = tokens.isFluent ? 4.0 : 7.0;

      return Padding(
        padding: EdgeInsets.only(
          right: 5,
          bottom: cfg.virtualKeyTwoRows ? 5 : 0,
        ),
        child: DesignInteractive(
          borderRadius: BorderRadius.circular(chipRadius),
          backgroundColor: isActive
              ? cs.primary
              : (spec.isDanger
                    ? cs.errorContainer.withValues(alpha: 0.45)
                    : tokens.cardColor),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(chipRadius),
            side: BorderSide(
              color: isActive
                  ? cs.primary
                  : (spec.isDanger
                        ? cs.error.withValues(alpha: 0.35)
                        : tokens.hairlineColor),
            ),
          ),
          onTap: !enabled &&
                  spec.payload != 'PGUP' &&
                  spec.payload != 'PGDN'
              ? null
              : () => _handleCustomVirtualKey(spec, active),
          child: Container(
            constraints: const BoxConstraints(minWidth: 34, minHeight: 28),
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
            child: Center(
              child: Text(
                isLocked ? '${spec.label}*' : spec.label,
                style: TextStyle(
                  fontFamily: 'monospace',
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: isActive
                      ? cs.onPrimary
                      : (spec.isDanger ? cs.error : cs.onSurface),
                ),
              ),
            ),
          ),
        ),
      );
    }

    final customizeChip = Padding(
      padding: EdgeInsets.only(bottom: cfg.virtualKeyTwoRows ? 5 : 0),
      child: DesignInteractive(
        borderRadius: BorderRadius.circular(tokens.isFluent ? 4.0 : 7.0),
        backgroundColor: tokens.cardColor,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(tokens.isFluent ? 4.0 : 7.0),
          side: BorderSide(color: tokens.hairlineColor),
        ),
        onTap: _showCustomVirtualKeyDialog,
        child: Container(
          constraints: const BoxConstraints(minHeight: 28),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              DesignThemeIcon(
                role: AppIconRole.tune,
                size: 13,
                color: cs.primary,
              ),
              const SizedBox(width: 4),
              Text(
                '自定义',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: cs.primary,
                ),
              ),
            ],
          ),
        ),
      ),
    );

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
      decoration: BoxDecoration(
        color: tokens.elevatedFillColor.withValues(alpha: 0.78),
        borderRadius: BorderRadius.circular(tokens.controlRadius),
        border: Border.all(color: tokens.hairlineColor),
      ),
      child: cfg.virtualKeyTwoRows
          ? Wrap(
              children: [
                for (final k in keyList) buildKeyChip(k),
                customizeChip,
              ],
            )
          : SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final k in keyList) buildKeyChip(k),
                  customizeChip,
                ],
              ),
            ),
    );
  }

  List<_TerminalDisplayEntry> _buildDisplayEntries(
    List<ContainerConsoleLine> lines,
  ) {
    if (!_compressVerboseOutput || lines.length < 18) {
      return [
        for (var i = 0; i < lines.length; i++)
          _TerminalDisplayEntry(line: lines[i]),
      ];
    }
    final out = <_TerminalDisplayEntry>[];
    var runStart = -1;
    void flushRun(int endExclusive) {
      if (runStart < 0) return;
      final len = endExclusive - runStart;
      final groupId = '$runStart:$endExclusive';
      if (len >= 12 && !_expandedCompressedGroups.contains(groupId)) {
        for (var k = runStart; k < runStart + 3; k++) {
          out.add(_TerminalDisplayEntry(line: lines[k]));
        }
        out.add(
          _TerminalDisplayEntry(
            compressedCount: len - 6,
            groupId: groupId,
          ),
        );
        for (var k = endExclusive - 3; k < endExclusive; k++) {
          out.add(_TerminalDisplayEntry(line: lines[k]));
        }
      } else {
        for (var k = runStart; k < endExclusive; k++) {
          out.add(_TerminalDisplayEntry(line: lines[k]));
        }
      }
      runStart = -1;
    }

    for (var i = 0; i < lines.length; i++) {
      final ln = lines[i];
      if (!ln.isCommand && !ln.isSystem && !ln.isError) {
        if (runStart < 0) runStart = i;
      } else {
        flushRun(i);
        out.add(_TerminalDisplayEntry(line: ln));
      }
    }
    flushRun(lines.length);
    return out;
  }

  List<int> _collectSearchMatches(List<_TerminalDisplayEntry> items) {
    final q = _searchQuery.trim();
    if (!_searchVisible || q.isEmpty) return const [];
    final needle = _searchCaseSensitive ? q : q.toLowerCase();
    final hits = <int>[];
    for (var i = 0; i < items.length; i++) {
      final line = items[i].line;
      if (line == null) continue;
      final plain = TerminalAnsiParser.stripAnsi(line.text);
      final hay = _searchCaseSensitive ? plain : plain.toLowerCase();
      if (hay.contains(needle)) {
        hits.add(i);
      }
    }
    return hits;
  }

  List<TextSpan> _buildStyledSpans(String raw, TextStyle baseStyle) {
    final spans = TerminalAnsiParser.parseLine(raw, baseStyle);
    final q = _searchQuery.trim();
    if (!_searchVisible || q.isEmpty) return spans;
    final needle = _searchCaseSensitive ? q : q.toLowerCase();
    final result = <TextSpan>[];
    for (final span in spans) {
      final text = span.text ?? '';
      if (text.isEmpty) {
        result.add(span);
        continue;
      }
      final hay = _searchCaseSensitive ? text : text.toLowerCase();
      var start = 0;
      while (true) {
        final idx = hay.indexOf(needle, start);
        if (idx < 0) {
          if (start < text.length) {
            result.add(TextSpan(text: text.substring(start), style: span.style));
          }
          break;
        }
        if (idx > start) {
          result.add(
            TextSpan(text: text.substring(start, idx), style: span.style),
          );
        }
        result.add(
          TextSpan(
            text: text.substring(idx, idx + needle.length),
            style: (span.style ?? baseStyle).copyWith(
              backgroundColor: const Color(0xFFFACC15),
              color: const Color(0xFF111827),
              fontWeight: FontWeight.w700,
            ),
          ),
        );
        start = idx + needle.length;
      }
    }
    return result;
  }

  void _jumpToMatch(int targetEntryIndex, int pageSize) {
    final targetPage = targetEntryIndex ~/ pageSize;
    final offsetInPage = targetEntryIndex % pageSize;
    setState(() {
      _followLatestPage = false;
      _pageIndex = targetPage;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scrollCtr.hasClients) return;
      final approxY = (offsetInPage * 19.0).clamp(
        0.0,
        _scrollCtr.position.maxScrollExtent,
      );
      _scrollCtr.animateTo(
        approxY,
        duration: const Duration(milliseconds: 160),
        curve: Curves.easeOut,
      );
    });
  }

  Widget _buildTerminalSearchBar({
    required ColorScheme cs,
    required AppDesignTokens tokens,
    required List<int> matches,
    required int activeCursor,
    required List<_TerminalDisplayEntry> displayItems,
    required int pageSize,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      decoration: BoxDecoration(
        color: tokens.elevatedFillColor,
        borderRadius: BorderRadius.circular(tokens.controlRadius),
        border: Border.all(color: tokens.hairlineColor),
      ),
      child: Row(
        children: [
          const Icon(Icons.search_rounded, size: 16),
          const SizedBox(width: 6),
          Expanded(
            child: TextField(
              controller: _searchCtr,
              style: const TextStyle(fontSize: 12.5, fontFamily: 'monospace'),
              decoration: const InputDecoration(
                isDense: true,
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                contentPadding: EdgeInsets.symmetric(vertical: 4),
                hintText: '搜索当前会话终端输出...',
              ),
              onChanged: (v) {
                setState(() {
                  _searchQuery = v;
                  _activeMatchCursor = 0;
                });
                final updated = _collectSearchMatches(displayItems);
                if (updated.isNotEmpty) {
                  _jumpToMatch(updated.first, pageSize);
                }
              },
            ),
          ),
          Text(
            matches.isEmpty
                ? '0/0'
                : '${activeCursor + 1}/${matches.length}',
            style: TextStyle(fontSize: 11.5, color: cs.onSurfaceVariant),
          ),
          IconButton(
            tooltip: '区分大小写 (Aa)',
            visualDensity: VisualDensity.compact,
            onPressed: () =>
                setState(() => _searchCaseSensitive = !_searchCaseSensitive),
            icon: Text(
              'Aa',
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                color: _searchCaseSensitive ? cs.primary : cs.onSurfaceVariant,
              ),
            ),
          ),
          IconButton(
            tooltip: '上一个匹配',
            visualDensity: VisualDensity.compact,
            onPressed: matches.isEmpty
                ? null
                : () {
                    final next =
                        (activeCursor - 1 + matches.length) % matches.length;
                    setState(() => _activeMatchCursor = next);
                    _jumpToMatch(matches[next], pageSize);
                  },
            icon: const Icon(Icons.keyboard_arrow_up_rounded, size: 17),
          ),
          IconButton(
            tooltip: '下一个匹配',
            visualDensity: VisualDensity.compact,
            onPressed: matches.isEmpty
                ? null
                : () {
                    final next = (activeCursor + 1) % matches.length;
                    setState(() => _activeMatchCursor = next);
                    _jumpToMatch(matches[next], pageSize);
                  },
            icon: const Icon(Icons.keyboard_arrow_down_rounded, size: 17),
          ),
        ],
      ),
    );
  }

  Widget _buildTerminalPaginationBar({
    required ColorScheme cs,
    required AppDesignTokens tokens,
    required int currentPage,
    required int totalPages,
    required int totalItems,
    required int pageSize,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: tokens.elevatedFillColor.withValues(alpha: 0.72),
        borderRadius: BorderRadius.circular(tokens.controlRadius),
        border: Border.all(color: tokens.hairlineColor),
      ),
      child: Wrap(
        spacing: 8,
        runSpacing: 4,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(
            '第 ${currentPage + 1}/$totalPages 页 · 共 $totalItems 行',
            style: TextStyle(fontSize: 11.5, color: cs.onSurfaceVariant),
          ),
          IconButton(
            tooltip: '上一页',
            visualDensity: VisualDensity.compact,
            onPressed: currentPage <= 0
                ? null
                : () => setState(() {
                    _followLatestPage = false;
                    _pageIndex = currentPage - 1;
                  }),
            icon: const Icon(Icons.chevron_left_rounded, size: 18),
          ),
          IconButton(
            tooltip: '下一页',
            visualDensity: VisualDensity.compact,
            onPressed: currentPage >= totalPages - 1
                ? null
                : () => setState(() {
                    _pageIndex = currentPage + 1;
                    _followLatestPage = _pageIndex >= totalPages - 1;
                  }),
            icon: const Icon(Icons.chevron_right_rounded, size: 18),
          ),
          if (!_followLatestPage)
            DesignActionChip(
              compact: true,
              label: const Text('回最新页'),
              onPressed: () => setState(() {
                _followLatestPage = true;
                _pageIndex = totalPages - 1;
              }),
            ),
          DesignPopupMenuButton<int>(
            tooltip: '每页显示行数',
            onSelected: (size) {
              unawaited(
                widget.service.updateConfig(
                  (c) => c.copyWith(terminalPageSize: size),
                ),
              );
              setState(() => _followLatestPage = true);
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 60, child: Text('每页 60 行')),
              PopupMenuItem(value: 80, child: Text('每页 80 行')),
              PopupMenuItem(value: 150, child: Text('每页 150 行')),
              PopupMenuItem(value: 300, child: Text('每页 300 行')),
            ],
            child: Text(
              '$pageSize 行/页 ▾',
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: cs.primary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _TerminalDisplayEntry {
  const _TerminalDisplayEntry({
    this.line,
    this.compressedCount = 0,
    this.groupId = '',
  });

  final ContainerConsoleLine? line;
  final int compressedCount;
  final String groupId;
}
