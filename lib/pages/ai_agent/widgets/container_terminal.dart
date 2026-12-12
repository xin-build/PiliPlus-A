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

  int _historyCursor = -1;
  int _lastLineCount = 0;
  bool _tallConsole = false;
  bool? _showVirtualKeysOverride;
  bool _ctrlArmed = false;
  bool _altArmed = false;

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
    if (keyId == 'CTRL') {
      setState(() => _ctrlArmed = !_ctrlArmed);
      _inputFocus.requestFocus();
      return;
    }
    if (keyId == 'ALT') {
      setState(() => _altArmed = !_altArmed);
      _inputFocus.requestFocus();
      return;
    }

    final useCtrl = _ctrlArmed;
    final useAlt = _altArmed;
    if (useCtrl || useAlt) {
      setState(() {
        _ctrlArmed = false;
        _altArmed = false;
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
      default:
        _insertTextAtCursor(useAlt ? '\x1B$keyId' : keyId);
        return;
    }
  }

  @override
  void dispose() {
    _inputCtr.dispose();
    _inputFocus.dispose();
    _scrollCtr.dispose();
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
    await showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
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
        _scrollToBottom();
      }

      final consoleH = _tallConsole
          ? (widget.expandedHeight + 170)
          : widget.expandedHeight;

      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 顶部标题与全局终端动作栏
          Row(
            children: [
              Expanded(
                child: Wrap(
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
                        'root@debian:${_shortCwd(active.workingDir)}',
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
                ),
              ),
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
                tooltip: '会话目录与环境变量',
                onPressed: () => _showSessionEnvDialog(active),
                icon: const Icon(Icons.folder_open_rounded, size: 18),
              ),
              IconButton(
                tooltip: '重命名当前会话',
                onPressed: () => _renameSessionDialog(active),
                icon: const Icon(Icons.drive_file_rename_outline, size: 18),
              ),
              IconButton(
                tooltip: '重置当前会话',
                onPressed: () =>
                    unawaited(widget.service.restartTerminalSession(active.id)),
                icon: const Icon(Icons.restart_alt_rounded, size: 18),
              ),
              IconButton(
                tooltip: _effectiveShowVirtualKeys(context) ? '隐藏虚拟功能键' : '显示虚拟功能键 (Ctrl/Esc/Tab/方向键)',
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
                tooltip: '全屏终端窗口',
                onPressed: _openFullscreenTerminal,
                icon: const Icon(Icons.open_in_full_rounded, size: 17),
              ),
              IconButton(
                tooltip: '复制控制台输出',
                onPressed: lines.isEmpty
                    ? null
                    : () async {
                        final text = lines.map((e) => e.text).join('\n');
                        await Clipboard.setData(ClipboardData(text: text));
                        SmartDialog.showToast('已复制当前会话日志');
                      },
                icon: const Icon(Icons.copy_rounded, size: 18),
              ),
              IconButton(
                tooltip: '清屏 (clear)',
                onPressed: lines.isEmpty
                    ? null
                    : () => widget.service.clearTerminalSession(active.id),
                icon: const Icon(Icons.clear_all_rounded, size: 18),
              ),
            ],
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
                    child: InkWell(
                      borderRadius: BorderRadius.circular(radius),
                      onTap: () =>
                          widget.service.switchTerminalSession(sess.id),
                      onDoubleTap: () => _renameSessionDialog(sess),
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
          const SizedBox(height: 8),

          // ANSI 着色终端视口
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
            child: lines.isEmpty
                ? Center(
                    child: Text(
                      cfg.enabled
                          ? '输入命令（支持 cd / export 持久化、流式输出、ANSI 色彩、↑↓ 历史记录）...'
                          : '容器当前处于默认关闭状态 · 开启并启动后即可使用多会话交互终端',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: Color(0xFF9AA4B2),
                        fontSize: 12,
                      ),
                    ),
                  )
                : ListView.builder(
                    controller: _scrollCtr,
                    itemCount: lines.length,
                    itemBuilder: (_, i) {
                      final line = lines[i];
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
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 2),
                        child: SelectableText.rich(
                          TextSpan(
                            children: TerminalAnsiParser.parseLine(
                              line.text,
                              baseStyle,
                            ),
                          ),
                        ),
                      );
                    },
                  ),
          ),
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
                          : '${_shortCwd(active.workingDir)}\$ ',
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
    final specs = <({
      String id,
      String label,
      bool isModifier,
      bool isActive,
      bool isDanger,
    })>[
      (id: 'ESC', label: 'Esc', isModifier: false, isActive: false, isDanger: false),
      (id: 'TAB', label: 'Tab', isModifier: false, isActive: false, isDanger: false),
      (id: 'CTRL', label: 'Ctrl', isModifier: true, isActive: _ctrlArmed, isDanger: false),
      (id: 'ALT', label: 'Alt', isModifier: true, isActive: _altArmed, isDanger: false),
      (id: 'LEFT', label: '←', isModifier: false, isActive: false, isDanger: false),
      (id: 'UP', label: '↑', isModifier: false, isActive: false, isDanger: false),
      (id: 'DOWN', label: '↓', isModifier: false, isActive: false, isDanger: false),
      (id: 'RIGHT', label: '→', isModifier: false, isActive: false, isDanger: false),
      (id: 'HOME', label: 'Home', isModifier: false, isActive: false, isDanger: false),
      (id: 'END', label: 'End', isModifier: false, isActive: false, isDanger: false),
      (id: 'PGUP', label: 'PgUp', isModifier: false, isActive: false, isDanger: false),
      (id: 'PGDN', label: 'PgDn', isModifier: false, isActive: false, isDanger: false),
      (id: '/', label: '/', isModifier: false, isActive: false, isDanger: false),
      (id: '~', label: '~', isModifier: false, isActive: false, isDanger: false),
      (id: '-', label: '-', isModifier: false, isActive: false, isDanger: false),
      (id: '_', label: '_', isModifier: false, isActive: false, isDanger: false),
      (id: '|', label: '|', isModifier: false, isActive: false, isDanger: false),
      (id: '>', label: '>', isModifier: false, isActive: false, isDanger: false),
      (id: '&', label: '&', isModifier: false, isActive: false, isDanger: false),
      (id: '"', label: '"', isModifier: false, isActive: false, isDanger: false),
      (id: '^C', label: '^C', isModifier: false, isActive: false, isDanger: true),
      (id: '^D', label: '^D', isModifier: false, isActive: false, isDanger: true),
      (id: '^L', label: '^L', isModifier: false, isActive: false, isDanger: false),
    ];

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
      decoration: BoxDecoration(
        color: tokens.elevatedFillColor.withValues(alpha: 0.78),
        borderRadius: BorderRadius.circular(tokens.controlRadius),
        border: Border.all(color: tokens.hairlineColor),
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            for (final k in specs)
              Padding(
                padding: const EdgeInsets.only(right: 5),
                child: Material(
                  color: k.isActive
                      ? cs.primary
                      : (k.isDanger
                            ? cs.errorContainer.withValues(alpha: 0.45)
                            : tokens.cardColor),
                  borderRadius: BorderRadius.circular(
                    tokens.isFluent ? 4 : 7,
                  ),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(
                      tokens.isFluent ? 4 : 7,
                    ),
                    onTap: !enabled && k.id != 'PGUP' && k.id != 'PGDN'
                        ? null
                        : () => _handleVirtualKey(k.id, active),
                    child: Container(
                      constraints: const BoxConstraints(minWidth: 34, minHeight: 28),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(
                          tokens.isFluent ? 4 : 7,
                        ),
                        border: Border.all(
                          color: k.isActive
                              ? cs.primary
                              : (k.isDanger
                                    ? cs.error.withValues(alpha: 0.35)
                                    : tokens.hairlineColor),
                        ),
                      ),
                      child: Center(
                        child: Text(
                          k.label,
                          style: TextStyle(
                            fontFamily: 'monospace',
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: k.isActive
                                ? cs.onPrimary
                                : (k.isDanger
                                      ? cs.error
                                      : cs.onSurface),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
