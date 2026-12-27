import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:PiliPlus/ai_agent/core/context_compactor.dart';
import 'package:PiliPlus/ai_agent/models/agent_models.dart';
import 'package:PiliPlus/ai_agent/prompts/agent_prompts.dart';
import 'package:PiliPlus/ai_agent/runtime/agent_runtime.dart';
import 'package:PiliPlus/common/widgets/motion_widgets.dart';
import 'package:PiliPlus/common/widgets/multitask/multitask_overlay.dart';
import 'package:PiliPlus/pages/ai_agent/widgets/channel_editor_dialog.dart';
import 'package:PiliPlus/pages/ai_agent/widgets/composer_autocomplete_overlay.dart';
import 'package:PiliPlus/pages/ai_agent/widgets/linux_container_tab.dart';
import 'package:PiliPlus/pages/ai_agent/widgets/markdown_message_view.dart';
import 'package:PiliPlus/pages/ai_agent/widgets/proxy_tab.dart';
import 'package:PiliPlus/pages/ai_agent/widgets/usage_dashboard_tab.dart';
import 'package:PiliPlus/pages/ai_agent/widgets/workspace_sandbox_tab.dart';
import 'package:PiliPlus/pages/file_manager/view.dart';
import 'package:PiliPlus/plugin/pl_player/controller.dart';
import 'package:PiliPlus/services/file_manager/file_manager_service.dart';
import 'package:PiliPlus/services/msg_notice_service.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/app_theme_icons.dart';
import 'package:PiliPlus/utils/design_style.dart';
import 'package:PiliPlus/utils/motion_utils.dart';
import 'package:PiliPlus/utils/platform_utils.dart';
import 'package:collection/collection.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

/// B站全能 AI Agent 控制中心（自适应桌面双栏工作台 / 移动端紧凑分页）
class AiAgentPage extends StatefulWidget {
  const AiAgentPage({super.key, this.initialTabIndex = 0});

  final int initialTabIndex;

  @override
  State<AiAgentPage> createState() => _AiAgentPageState();
}

class _AiAgentPageState extends State<AiAgentPage> {
  static const List<({String label, IconData icon})> _sections = [
    (label: '智能对话台', icon: Icons.chat_bubble_outline_rounded),
    (label: '渠道与多备用', icon: Icons.hub_outlined),
    (label: '自主接管 · 心跳 · 并发', icon: Icons.bolt_rounded),
    (label: 'Skills · MCP · 记忆', icon: Icons.extension_outlined),
    (label: '使用数据与账单', icon: Icons.analytics_outlined),
    (label: '工作区与沙箱', icon: Icons.science_outlined),
    (label: '文件管理与共享', icon: Icons.folder_copy_outlined),
    (label: 'Debian 容器', icon: Icons.terminal_rounded),
    (label: '内置代理', icon: Icons.vpn_lock_rounded),
  ];

  late final AiAgentController _ctr;
  late int _sectionIndex;
  late int _prevSectionIndex;
  bool _visitedFiles = false;

  final TextEditingController _inputCtr = TextEditingController();
  final FocusNode _inputFocus = FocusNode();
  final ScrollController _scrollCtr = ScrollController();
  final ScrollController _mobileNavCtr = ScrollController();
  late final List<GlobalKey> _mobilePillKeys = List.generate(
    _sections.length,
    (_) => GlobalKey(),
  );

  final TextEditingController _personaCtr = TextEditingController();
  final TextEditingController _checklistCtr = TextEditingController();
  final TextEditingController _memorySearchCtr = TextEditingController();
  final TextEditingController _sessionFilterCtr = TextEditingController();

  final List<AgentMessagePart> _pendingAttachments = [];
  final Map<String, String> _channelProbeStatus = {};
  bool _testingAllChannels = false;
  bool _initializedAutonomousCtr = false;
  bool _expandLiveReasoning = false;
  final ValueNotifier<bool> _showScrollDownNotifier = ValueNotifier<bool>(
    false,
  );
  bool _quickPromptsVisible = false;
  String _sessionQuery = '';
  String _auditFilter = 'all';
  String? _quotedMessageId;
  String? _quotedPreview;

  @override
  void initState() {
    super.initState();
    _ctr = Get.isRegistered<AiAgentController>()
        ? Get.find<AiAgentController>()
        : Get.put(AiAgentController(), permanent: true);
    _sectionIndex = widget.initialTabIndex.clamp(0, _sections.length - 1);
    _prevSectionIndex = _sectionIndex;
    unawaited(
      _ctr.ensureReady().then((_) {
        if (!mounted) return;
        _syncAutonomousTextFields();
        setState(() {});
      }),
    );
  }

  void _syncAutonomousTextFields() {
    if (_initializedAutonomousCtr) return;
    _initializedAutonomousCtr = true;
    final cfg = _ctr.autonomousConfig.value;
    _personaCtr.text = cfg.personaPrompt;
    _checklistCtr.text = cfg.heartbeatChecklist;
  }

  @override
  void dispose() {
    _inputCtr.dispose();
    _inputFocus.dispose();
    _scrollCtr.dispose();
    _mobileNavCtr.dispose();
    _personaCtr.dispose();
    _checklistCtr.dispose();
    _memorySearchCtr.dispose();
    _sessionFilterCtr.dispose();
    _showScrollDownNotifier.dispose();
    super.dispose();
  }

  void _selectSection(int idx) {
    if (_sectionIndex == idx) return;
    setState(() {
      _prevSectionIndex = _sectionIndex;
      _sectionIndex = idx;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final pillCtx = _mobilePillKeys[idx].currentContext;
      if (pillCtx != null) {
        Scrollable.ensureVisible(
          pillCtx,
          alignment: 0.5,
          duration: AppMotion.tabDuration,
          curve: AppMotion.decelerateCurve,
        );
      }
    });
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scrollCtr.hasClients) return;
      final dur = AppMotion.tabDuration;
      if (dur <= Duration.zero) {
        _scrollCtr.jumpTo(_scrollCtr.position.maxScrollExtent);
      } else {
        _scrollCtr.animateTo(
          _scrollCtr.position.maxScrollExtent,
          duration: dur,
          curve: AppMotion.decelerateCurve,
        );
      }
      if (mounted && _showScrollDownNotifier.value) {
        _showScrollDownNotifier.value = false;
      }
    });
  }

  Future<void> _exportActiveSessionMarkdown(AgentSession session) async {
    final buf = StringBuffer()
      ..writeln('# ${session.title}')
      ..writeln()
      ..writeln('- 导出时间: ${DateTime.now().toIso8601String()}')
      ..writeln('- 消息条数: ${session.messages.length}')
      ..writeln();
    for (final m in session.messages) {
      final role = switch (m.role) {
        AgentMessageRole.user => '用户',
        AgentMessageRole.assistant => 'AI 助手',
        AgentMessageRole.tool => '工具',
        AgentMessageRole.system => '系统',
      };
      buf.writeln('## $role');
      final reasoning = m.reasoningText.trim();
      if (reasoning.isNotEmpty) {
        buf
          ..writeln('> 思考过程：${reasoning.replaceAll('\n', '\n> ')}')
          ..writeln();
      }
      final body = m.plainText.trim();
      if (body.isNotEmpty) {
        buf
          ..writeln(body)
          ..writeln();
      }
    }
    final md = buf.toString();
    await _copyText(md);
    try {
      final roots = FileManagerService.defaultRoots();
      final wsRoot = roots.firstWhereOrNull((r) => r.id == 'agent_workspace');
      if (wsRoot != null) {
        final exportDir = Directory('${wsRoot.path}/exports');
        if (!exportDir.existsSync()) exportDir.createSync(recursive: true);
        final safeTitle = session.title
            .replaceAll(RegExp(r'[\\/:*?"<>|\s]+'), '_')
            .replaceAll(RegExp(r'^_+|_+$'), '');
        final name = safeTitle.isEmpty ? 'session' : safeTitle;
        final outFile = File(
          '${exportDir.path}/${name}_${DateTime.now().millisecondsSinceEpoch}.md',
        );
        await outFile.writeAsString(md);
        SmartDialog.showToast('已复制对话并导出至文件管家 exports/');
        return;
      }
    } catch (_) {}
    SmartDialog.showToast('已复制 Markdown 格式对话内容');
  }

  String _channelDisplayName(String channelId) {
    return _ctr.channels.firstWhereOrNull((c) => c.id == channelId)?.name ??
        channelId;
  }

  String _activeRouteSummary() {
    final target = _ctr.routingPolicy.value.primaryRoute;
    if (target == null) return '未选择模型';
    final ch = _ctr.channels.firstWhereOrNull((c) => c.id == target.channelId);
    final chName = ch?.name ?? target.channelId;
    return '$chName · ${target.modelId}';
  }

  KeyEventResult _handleComposerKey(FocusNode node, KeyEvent event) {
    final allowPlainEnter =
        !PlatformUtils.isMobile ||
        HardwareKeyboard.instance.isControlPressed ||
        HardwareKeyboard.instance.physicalKeysPressed.any(
          (k) =>
              k == PhysicalKeyboardKey.enter ||
              k == PhysicalKeyboardKey.numpadEnter,
        );
    if (allowPlainEnter &&
        event is KeyDownEvent &&
        event.logicalKey == LogicalKeyboardKey.enter &&
        !HardwareKeyboard.instance.isShiftPressed &&
        !HardwareKeyboard.instance.isAltPressed &&
        !HardwareKeyboard.instance.isMetaPressed &&
        (_inputCtr.value.composing == TextRange.empty ||
            _inputCtr.value.composing.isCollapsed)) {
      if (!_ctr.isGenerating.value &&
          (_inputCtr.text.trim().isNotEmpty ||
              _pendingAttachments.isNotEmpty)) {
        unawaited(_sendMessage());
      }
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  void _recallToComposer() {
    final recalled = _ctr.recallLastTurn();
    if (recalled == null) {
      SmartDialog.showToast('当前没有可撤回的上一轮对话');
      return;
    }
    setState(() {
      _inputCtr.text = recalled.text;
      _inputCtr.selection = TextSelection.fromPosition(
        TextPosition(offset: recalled.text.length),
      );
      _pendingAttachments
        ..clear()
        ..addAll(recalled.attachments);
      _quotedMessageId = recalled.quotedMessageId;
      _quotedPreview = recalled.quotedPreview;
    });
    _inputFocus.requestFocus();
    SmartDialog.showToast('已撤回上一轮消息并退回输入框');
  }

  Future<bool> _tryRunLocalSlashCommand(String cmdText) async {
    final token = cmdText.trim().split(' ').first.toLowerCase();
    switch (token) {
      case '/undo':
        _inputCtr.clear();
        _recallToComposer();
        return true;
      case '/fork':
        _inputCtr.clear();
        final msgs = _ctr.activeSession.messages;
        if (msgs.isEmpty) {
          SmartDialog.showToast('当前会话为空，无法分支');
          return true;
        }
        _ctr.forkSessionFromMessage(msgs.last.id);
        SmartDialog.showToast('已分支创建新会话');
        return true;
      case '/compact':
        _inputCtr.clear();
        final r = await _ctr.compactActiveSessionNow();
        SmartDialog.showToast(
          r.wasCompacted
              ? '已压缩上下文: ${r.beforeTokens} -> ${r.afterTokens} tokens'
              : '当前上下文在安全阈值内',
        );
        return true;
      case '/sandbox':
        _inputCtr.clear();
        final cfg = _ctr.autonomousConfig.value;
        _ctr.updateAutonomousConfig(
          cfg.copyWith(sandboxDryRun: !cfg.sandboxDryRun),
        );
        SmartDialog.showToast(
          !cfg.sandboxDryRun ? '沙箱 Dry-Run 已开启' : '沙箱 Dry-Run 已关闭',
        );
        return true;
      case '/heartbeat':
        _inputCtr.clear();
        SmartDialog.showToast('正在后台唤醒高自主心跳巡检...');
        unawaited(
          _ctr
              .triggerHeartbeat(reason: 'slash_command')
              .then(
                (res) => SmartDialog.showToast(
                  res.length > 60 ? '${res.substring(0, 60)}...' : res,
                ),
              ),
        );
        return true;
      case '/usage':
        _inputCtr.clear();
        _selectSection(4);
        return true;
      case '/workspace':
        _inputCtr.clear();
        _selectSection(5);
        return true;
      case '/files':
        _inputCtr.clear();
        _selectSection(6);
        return true;
      case '/new':
        _inputCtr.clear();
        _ctr.createNewSession();
        _selectSection(0);
        return true;
      default:
        return false;
    }
  }

  Future<void> _handleAutocompleteSelect(ComposerSuggestionItem item) async {
    if (item.localCommandId != null) {
      await _tryRunLocalSlashCommand(item.trigger);
      return;
    }
    final tpl = item.promptTemplate ?? item.trigger;
    final cur = _inputCtr.text;
    String next = tpl;
    if (item.trigger.startsWith('@') && cur.contains('@')) {
      final atIdx = cur.lastIndexOf('@');
      next = '${cur.substring(0, atIdx)}$tpl ';
    }
    setState(() {
      _inputCtr.text = next;
      _inputCtr.selection = TextSelection.fromPosition(
        TextPosition(offset: next.length),
      );
    });
    _inputFocus.requestFocus();
  }

  Future<void> _sendMessage([String? overridePrompt]) async {
    final rawText = (overridePrompt ?? _inputCtr.text).trim();
    if (rawText.isEmpty && _pendingAttachments.isEmpty) return;

    if (overridePrompt == null && await _tryRunLocalSlashCommand(rawText)) {
      return;
    }

    if (!_ctr.hasRunnableRoute) {
      final configured = await _showQuickApiKeyDialog();
      if (!configured) return;
    }

    final attachments = List<AgentMessagePart>.from(_pendingAttachments);
    final qId = _quotedMessageId;
    final qPrev = _quotedPreview;
    if (overridePrompt == null) {
      _inputCtr.clear();
    }
    setState(() {
      _pendingAttachments.clear();
      _quotedMessageId = null;
      _quotedPreview = null;
      _sectionIndex = 0;
    });
    _scrollToBottom();

    await _ctr.sendUserMessage(
      rawText.isEmpty ? '请帮我分析附加的图像或视频内容。' : rawText,
      attachments: attachments,
      quotedMessageId: qId,
      quotedPreview: qPrev,
      confirmHighRisk: _confirmHighRiskDialog,
    );
    _scrollToBottom();
  }

  Future<bool> _confirmHighRiskDialog(
    String toolName,
    String summary,
  ) async {
    final res = await showDesignDialog<bool>(
      context: context,
      builder: (ctx) => DesignAlertDialog(
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            DesignThemeIcon.adapt(
              Icon(
                Icons.warning_amber_rounded,
                color: Theme.of(ctx).colorScheme.error,
                size: 24,
              ),
            ),
            const SizedBox(width: 8),
            const Flexible(child: Text('高风险自主操作确认')),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Agent 请求执行高风险动作：$toolName'),
            const SizedBox(height: 8),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: Theme.of(ctx).colorScheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(8),
              ),
              child: SelectableText(
                summary,
                style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('拒绝'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('允许执行'),
          ),
        ],
      ),
    );
    return res ?? false;
  }

  Future<bool> _showQuickApiKeyDialog() async {
    final primary = _ctr.primaryOpenAiChannel;
    final urlCtr = TextEditingController(
      text: (primary != null && primary.baseUrl.trim().isNotEmpty)
          ? primary.baseUrl
          : 'https://api.openai.com/v1',
    );
    final keyCtr = TextEditingController(
      text: primary != null && primary.apiKeys.isNotEmpty
          ? primary.apiKeys.first
          : '',
    );
    final modelCtr = TextEditingController(
      text: primary != null && primary.models.isNotEmpty
          ? primary.models.first.modelId
          : 'gpt-4o-mini',
    );
    bool obscure = true;

    final maxDialogW = math.min(
      460.0,
      math.max(240.0, MediaQuery.sizeOf(context).width - 56),
    );
    final saved = await showDesignDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => DesignAlertDialog(
          title: const Text('一键配置 API Key'),
          content: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: maxDialogW),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '配置后即可立即对话、自动多模态看视频与后台执行任务。可在「渠道与多备用」中补充更多备用线路。',
                    style: Theme.of(ctx).textTheme.bodySmall,
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: urlCtr,
                    decoration: const InputDecoration(
                      labelText: 'OpenAI 兼容接口地址 (Base URL)',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: keyCtr,
                    obscureText: obscure,
                    decoration: InputDecoration(
                      labelText: 'API Key (sk-...)',
                      border: const OutlineInputBorder(),
                      suffixIcon: IconButton(
                        icon: DesignThemeIcon.adapt(
                          Icon(
                            obscure
                                ? Icons.visibility_outlined
                                : Icons.visibility_off_outlined,
                          ),
                        ),
                        onPressed: () => setD(() => obscure = !obscure),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: modelCtr,
                    decoration: const InputDecoration(
                      labelText: '默认主力模型 ID',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () {
                if (keyCtr.text.trim().isEmpty) {
                  SmartDialog.showToast('请输入 API Key');
                  return;
                }
                Navigator.of(ctx).pop(true);
              },
              child: const Text('保存并启用'),
            ),
          ],
        ),
      ),
    );

    if (saved == true) {
      await _ctr.quickConfigureOpenAiKey(
        apiKey: keyCtr.text.trim(),
        baseUrl: urlCtr.text.trim(),
        primaryModelId: modelCtr.text.trim(),
      );
      SmartDialog.showToast('API Key 已保存并激活');
    }

    urlCtr.dispose();
    keyCtr.dispose();
    modelCtr.dispose();
    return saved == true;
  }

  Future<void> _showQuickModelSwitcher() async {
    final channels = _ctr.channels.where((c) => c.enabled).toList();
    final cur = _ctr.routingPolicy.value.primaryRoute;
    await showDesignBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) {
        final theme = Theme.of(ctx);
        final cs = theme.colorScheme;
        return SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(ctx).height * 0.82,
            ),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          '快速切换主力渠道与模型',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      TextButton.icon(
                        onPressed: () {
                          Navigator.of(ctx).pop();
                          _selectSection(1);
                        },
                        icon: const DesignThemeIcon(
                          role: AppIconRole.tune,
                          icon: Icons.tune_rounded,
                          size: 16,
                        ),
                        label: const Text('管理渠道'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Flexible(
                    child: ListView(
                      shrinkWrap: true,
                      children: [
                        for (final ch in channels)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    DesignThemeIcon.adapt(
                                      Icon(
                                        Icons.dns_outlined,
                                        size: 16,
                                        color: cs.primary,
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    Text(
                                      '${ch.name} (${ch.kind.name})',
                                      style: theme.textTheme.labelLarge,
                                    ),
                                    const SizedBox(width: 8),
                                    if (ch.kind != AgentChannelKind.agyAcp &&
                                        ch.apiKeys.isEmpty)
                                      Text(
                                        '缺少 Key',
                                        style: theme.textTheme.labelSmall
                                            ?.copyWith(color: cs.error),
                                      ),
                                  ],
                                ),
                                const SizedBox(height: 6),
                                Wrap(
                                  spacing: 6,
                                  runSpacing: 6,
                                  children: ch.models.map((m) {
                                    final selected =
                                        cur?.channelId == ch.id &&
                                        cur?.modelId == m.modelId;
                                    return DesignChoiceChip(
                                      selected: selected,
                                      label: Text(
                                        '${m.effectiveName}${m.supportsVision ? ' ·视' : ''}${m.supportsVideo ? ' ·影' : ''}',
                                      ),
                                      onSelected: (_) {
                                        _ctr.setPrimaryRoute(
                                          AgentRouteTarget(
                                            channelId: ch.id,
                                            modelId: m.modelId,
                                          ),
                                        );
                                        Navigator.of(ctx).pop();
                                        SmartDialog.showToast(
                                          '已切换主力模型为 ${m.modelId}',
                                        );
                                      },
                                    );
                                  }).toList(),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Future<void> _showMobileSessionsSheet() async {
    var sheetQuery = '';
    await showDesignBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) => SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(ctx).height * 0.8,
            ),
            child: Obx(() {
              final activeId = _ctr.activeSessionId.value;
              final allList = _ctr.sessions.toList();
              final q = sheetQuery.trim().toLowerCase();
              final list = q.isEmpty
                  ? allList
                  : allList
                        .where(
                          (s) =>
                              s.title.toLowerCase().contains(q) ||
                              s.messages.any(
                                (m) => m.plainText.toLowerCase().contains(q),
                              ),
                        )
                        .toList();
              return Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            '会话管理 (${allList.length})',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(ctx).textTheme.titleMedium
                                ?.copyWith(fontWeight: FontWeight.w700),
                          ),
                        ),
                        Obx(() {
                          final trashCount = _ctr.trashedSessions.length;
                          return IconButton(
                            tooltip: trashCount > 0
                                ? '会话回收站 ($trashCount)'
                                : '会话回收站',
                            onPressed: () {
                              Navigator.of(ctx).pop();
                              unawaited(_showSessionTrashDialog());
                            },
                            icon: Badge(
                              isLabelVisible: trashCount > 0,
                              label: Text('$trashCount'),
                              child: const DesignThemeIcon(
                                role: AppIconRole.delete,
                                icon: Icons.delete_sweep_outlined,
                                size: 20,
                              ),
                            ),
                          );
                        }),
                        const SizedBox(width: 4),
                        FilledButton.tonalIcon(
                          onPressed: () {
                            _ctr.createNewSession();
                            Navigator.of(ctx).pop();
                            _selectSection(0);
                          },
                          icon: const DesignThemeIcon(
                            role: AppIconRole.add,
                            icon: Icons.add_rounded,
                            size: 18,
                          ),
                          label: const Text('新建会话'),
                        ),
                      ],
                    ),
                  ),
                  if (allList.length > 2)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                      child: TextField(
                        onChanged: (v) => setSheet(() => sheetQuery = v),
                        decoration: InputDecoration(
                          isDense: true,
                          hintText: '筛选历史会话...',
                          prefixIcon: const DesignThemeIcon(
                            role: AppIconRole.search,
                            icon: Icons.search_rounded,
                            size: 18,
                          ),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                        ),
                      ),
                    ),
                  Flexible(
                    child: list.isEmpty
                        ? Padding(
                            padding: const EdgeInsets.all(24),
                            child: Text(
                              '未找到匹配“$sheetQuery”的会话',
                              style: Theme.of(ctx).textTheme.bodySmall,
                            ),
                          )
                        : ListView.builder(
                            cacheExtent: 300,
                            shrinkWrap: true,
                            itemCount: list.length,
                            itemBuilder: (_, i) {
                              final s = list[i];
                              final isCur = s.id == activeId;
                              return ListTile(
                                selected: isCur,
                                leading: DesignThemeIcon.adapt(
                                  Icon(
                                    isCur
                                        ? Icons.chat_bubble_rounded
                                        : Icons.chat_bubble_outline_rounded,
                                  ),
                                ),
                                title: Text(
                                  s.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                subtitle: Text('${s.messages.length} 条消息'),
                                onTap: () {
                                  _ctr.selectSession(s.id);
                                  Navigator.of(ctx).pop();
                                  _selectSection(0);
                                },
                                trailing: _buildSessionPopup(s),
                              );
                            },
                          ),
                  ),
                ],
              );
            }),
          ),
        ),
      ),
    );
  }

  DesignPopupMenuButton<String> _buildSessionPopup(AgentSession s) {
    return DesignPopupMenuButton<String>(
      icon: DesignThemeIcon.adapt(
        const Icon(Icons.more_horiz_rounded, size: 18),
      ),
      tooltip: '会话操作',
      onSelected: (v) async {
        if (v == 'rename') {
          final ctr = TextEditingController(text: s.title);
          final next = await showDesignDialog<String>(
            context: context,
            builder: (ctx) => DesignAlertDialog(
              title: const Text('重命名会话'),
              content: TextField(
                controller: ctr,
                autofocus: true,
                decoration: const InputDecoration(
                  labelText: '会话名称',
                  border: OutlineInputBorder(),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(ctx).pop(),
                  child: const Text('取消'),
                ),
                FilledButton(
                  onPressed: () => Navigator.of(ctx).pop(ctr.text.trim()),
                  child: const Text('保存'),
                ),
              ],
            ),
          );
          ctr.dispose();
          if (next != null && next.isNotEmpty) {
            _ctr.renameSession(s.id, next);
          }
        } else if (v == 'delete') {
          final trashed = _ctr.deleteSession(s.id);
          if (trashed != null) {
            SmartDialog.showToast('「${trashed.title}」已移至会话回收站，可随时还原');
          } else {
            SmartDialog.showToast('已清空当前会话记录');
          }
        }
      },
      itemBuilder: (_) => const [
        PopupMenuItem(value: 'rename', child: Text('重命名')),
        PopupMenuItem(value: 'delete', child: Text('移至回收站')),
      ],
    );
  }

  String _formatTrashTimestamp(int? ms) {
    if (ms == null || ms <= 0) return '刚刚';
    final dt = DateTime.fromMillisecondsSinceEpoch(ms);
    String two(int v) => v.toString().padLeft(2, '0');
    return '${dt.year}-${two(dt.month)}-${two(dt.day)} ${two(dt.hour)}:${two(dt.minute)}';
  }

  Future<void> _showSessionTrashDialog() async {
    var trashQuery = '';
    await showDesignDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) {
          final theme = Theme.of(ctx);
          final cs = theme.colorScheme;
          final tokens = AppDesign.of(ctx);
          final maxW = math.min(
            540.0,
            math.max(260.0, MediaQuery.sizeOf(ctx).width - 40),
          );
          final maxH = math.min(
            480.0,
            math.max(220.0, MediaQuery.sizeOf(ctx).height * 0.65),
          );
          return Obx(() {
            final allTrashed = _ctr.trashedSessions.toList();
            final q = trashQuery.trim().toLowerCase();
            final list = q.isEmpty
                ? allTrashed
                : allTrashed
                      .where(
                        (s) =>
                            s.title.toLowerCase().contains(q) ||
                            s.messages.any(
                              (m) => m.plainText.toLowerCase().contains(q),
                            ),
                      )
                      .toList();
            return DesignAlertDialog(
              titleIconRole: AppIconRole.delete,
              title: Text('会话回收站 (${allTrashed.length})'),
              content: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: maxW, maxHeight: maxH),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (allTrashed.length > 3) ...[
                      TextField(
                        onChanged: (v) => setD(() => trashQuery = v),
                        decoration: InputDecoration(
                          isDense: true,
                          hintText: '搜索回收站会话标题或内容...',
                          prefixIcon: const DesignThemeIcon(
                            role: AppIconRole.search,
                            icon: Icons.search_rounded,
                            size: 18,
                          ),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 8,
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                    ],
                    if (allTrashed.isEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 28,
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            DesignThemeIcon(
                              role: AppIconRole.delete,
                              icon: Icons.delete_sweep_outlined,
                              size: 36,
                              color: cs.outline,
                            ),
                            const SizedBox(height: 10),
                            Text(
                              '会话回收站为空',
                              style: theme.textTheme.titleSmall?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              '删除的历史对话将暂存于此，最多保留 60 条记录供随时还原',
                              textAlign: TextAlign.center,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: cs.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      )
                    else if (list.isEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 24),
                        child: Text(
                          '未找到匹配“$trashQuery”的已删除会话',
                          textAlign: TextAlign.center,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                      )
                    else
                      Flexible(
                        child: ListView.separated(
                          shrinkWrap: true,
                          itemCount: list.length,
                          separatorBuilder: (_, _) => Divider(
                            height: 1,
                            color: tokens.hairlineColor,
                          ),
                          itemBuilder: (_, i) {
                            final s = list[i];
                            final preview = s.messages.isEmpty
                                ? '（无消息记录）'
                                : s.messages.last.plainText
                                      .replaceAll(RegExp(r'\s+'), ' ')
                                      .trim();
                            return ListTile(
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 4,
                                vertical: 2,
                              ),
                              title: Text(
                                s.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              subtitle: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '${s.messages.length} 条记录 · 删除于 ${_formatTrashTimestamp(s.deletedAtMs)}',
                                    style: theme.textTheme.labelSmall?.copyWith(
                                      color: cs.onSurfaceVariant,
                                    ),
                                  ),
                                  if (preview.isNotEmpty)
                                    Text(
                                      preview,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: theme.textTheme.bodySmall
                                          ?.copyWith(color: cs.outline),
                                    ),
                                ],
                              ),
                              trailing: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  TextButton.icon(
                                    onPressed: () {
                                      final restored = _ctr
                                          .restoreTrashedSession(s.id);
                                      if (restored != null) {
                                        Navigator.of(ctx).pop();
                                        _selectSection(0);
                                        SmartDialog.showToast(
                                          '已还原会话「${restored.title}」',
                                        );
                                      }
                                    },
                                    icon: const DesignThemeIcon(
                                      role: AppIconRole.restore,
                                      icon: Icons.restore_rounded,
                                      size: 16,
                                    ),
                                    label: const Text('还原'),
                                  ),
                                  IconButton(
                                    tooltip: '彻底删除',
                                    onPressed: () {
                                      _ctr.purgeTrashedSession(s.id);
                                      SmartDialog.showToast('已彻底删除该会话');
                                    },
                                    icon: Icon(
                                      Icons.delete_forever_outlined,
                                      size: 18,
                                      color: cs.error,
                                    ),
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
              actions: [
                if (allTrashed.isNotEmpty) ...[
                  TextButton(
                    onPressed: () async {
                      final confirmed = await showDesignDialog<bool>(
                        context: ctx,
                        builder: (confirmCtx) => DesignAlertDialog(
                          title: const Text('确认清空回收站'),
                          content: Text(
                            '将永久清除回收站中的 ${allTrashed.length} 条历史会话，此操作不可恢复。',
                          ),
                          actions: [
                            TextButton(
                              onPressed: () =>
                                  Navigator.of(confirmCtx).pop(false),
                              child: const Text('取消'),
                            ),
                            FilledButton(
                              style: FilledButton.styleFrom(
                                backgroundColor: cs.error,
                                foregroundColor: cs.onError,
                              ),
                              onPressed: () =>
                                  Navigator.of(confirmCtx).pop(true),
                              child: const Text('彻底清空'),
                            ),
                          ],
                        ),
                      );
                      if (confirmed == true) {
                        final count = _ctr.emptySessionTrash();
                        SmartDialog.showToast('已彻底清空 $count 个回收站会话');
                      }
                    },
                    child: Text(
                      '清空回收站',
                      style: TextStyle(color: cs.error),
                    ),
                  ),
                  FilledButton.tonal(
                    onPressed: () {
                      final count = _ctr.restoreAllTrashedSessions();
                      Navigator.of(ctx).pop();
                      if (count > 0) {
                        _selectSection(0);
                        SmartDialog.showToast('已还原全部 $count 个会话');
                      }
                    },
                    child: const Text('全部还原'),
                  ),
                ],
                TextButton(
                  onPressed: () => Navigator.of(ctx).pop(),
                  child: const Text('关闭'),
                ),
              ],
            );
          });
        },
      ),
    );
  }

  static String _mimeForImageExt(String ext) => switch (ext.toLowerCase()) {
    'png' => 'image/png',
    'webp' => 'image/webp',
    'gif' => 'image/gif',
    'bmp' => 'image/bmp',
    'heic' || 'heif' => 'image/heic',
    'svg' => 'image/svg+xml',
    _ => 'image/jpeg',
  };

  Future<void> _pickImageAttachment() async {
    final files = await FilePicker.pickFiles(
      type: FileType.image,
    );
    if (files.isEmpty) return;
    final f = files.first;
    final bytes = f.path != null ? await File(f.path!).readAsBytes() : null;
    if (bytes == null) return;
    final ext = (f.extension ?? 'jpg').toLowerCase();
    final mime = _mimeForImageExt(ext);
    setState(() {
      _pendingAttachments.add(
        AgentMessagePart.imageBase64(
          base64Data: base64Encode(bytes),
          mimeType: mime,
          caption: f.name,
          filePath: f.path,
        ),
      );
    });
  }

  Future<void> _pickFileAttachment() async {
    final files = await FilePicker.pickFiles(type: FileType.any);
    if (files.isEmpty) return;
    final f = files.first;
    final filePath = f.path;
    if (filePath == null || filePath.isEmpty) return;
    final ext = (f.extension ?? '').toLowerCase();
    const imgExts = {
      'jpg',
      'jpeg',
      'png',
      'webp',
      'gif',
      'bmp',
      'heic',
      'heif',
    };
    if (imgExts.contains(ext)) {
      final bytes = await File(filePath).readAsBytes();
      setState(() {
        _pendingAttachments.add(
          AgentMessagePart.imageBase64(
            base64Data: base64Encode(bytes),
            mimeType: _mimeForImageExt(ext),
            caption: f.name,
            filePath: filePath,
          ),
        );
      });
      return;
    }

    final file = File(filePath);
    final size = file.existsSync() ? file.lengthSync() : 0;
    var preview = '';
    const textExts = {
      'txt',
      'md',
      'json',
      'yaml',
      'yml',
      'csv',
      'tsv',
      'log',
      'xml',
      'html',
      'css',
      'js',
      'ts',
      'dart',
      'py',
      'sh',
      'ps1',
      'kt',
      'swift',
      'c',
      'cpp',
      'h',
      'rs',
      'go',
      'toml',
      'ini',
      'conf',
      'sql',
    };
    if (size <= 512 * 1024 && (textExts.contains(ext) || ext.isEmpty)) {
      try {
        final raw = await file.readAsString();
        preview = raw.length > 16000
            ? '${raw.substring(0, 16000)}\n...(已截断，完整路径: $filePath)'
            : raw;
      } catch (_) {}
    }
    final payload = preview.isNotEmpty
        ? '[附件文件: ${f.name} · 路径: $filePath · 大小: $size B]\n```\n$preview\n```'
        : '[附件文件: ${f.name} · 路径: $filePath · 大小: $size B（可用文件工具读取）]';
    setState(() {
      _pendingAttachments.add(
        AgentMessagePart(
          type: AgentPartType.text,
          text: payload,
          filePath: filePath,
          metadata: {
            'attachmentKind': 'file',
            'fileName': f.name,
            'fileSize': size,
          },
        ),
      );
    });
  }

  Future<void> _pickVideoAttachment() async {
    final player = PlPlayerController.instance;
    final activeBvid = (player != null && player.bvid.isNotEmpty)
        ? player.bvid
        : '';
    final bvidCtr = TextEditingController(text: activeBvid);
    final startCtr = TextEditingController();
    final endCtr = TextEditingController();

    final added = await showDesignDialog<bool>(
      context: context,
      builder: (ctx) => DesignAlertDialog(
        title: const Text('附加视频供 AI 深度观看'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: bvidCtr,
              decoration: InputDecoration(
                labelText: 'B站 BV 号',
                hintText: activeBvid.isNotEmpty
                    ? '已自动读取当前播放: $activeBvid'
                    : '如 BV1xx411c7mD',
                border: const OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: startCtr,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: '开始秒（可选）',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: endCtr,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: '结束秒（可选）',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('添加'),
          ),
        ],
      ),
    );

    if (added == true && bvidCtr.text.trim().isNotEmpty) {
      final bvid = bvidCtr.text.trim();
      final s = double.tryParse(startCtr.text.trim());
      final e = double.tryParse(endCtr.text.trim());
      setState(() {
        _pendingAttachments.add(
          AgentMessagePart.videoRef(
            bvid: bvid,
            startSec: s,
            endSec: e,
            caption: 'B站视频 $bvid',
          ),
        );
      });
    }
    bvidCtr.dispose();
    startCtr.dispose();
    endCtr.dispose();
  }

  Future<void> _copyText(String text) async {
    await Clipboard.setData(ClipboardData(text: text));
    SmartDialog.showToast('已复制到剪贴板');
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    return LayoutBuilder(
      builder: (context, outerConstraints) {
        final w = outerConstraints.maxWidth;
        final isDesktop = w >= 880;
        final isCompactMobile = w < 580;

        return Scaffold(
          backgroundColor: cs.surface,
          drawer: isDesktop
              ? null
              : Drawer(
                  child: SafeArea(
                    child: _buildSessionAndTelemetryPane(
                      theme,
                      cs,
                      showSections: true,
                      onCloseDrawer: (ctx) => Navigator.of(ctx).pop(),
                    ),
                  ),
                ),
          appBar: AppBar(
            elevation: 0,
            scrolledUnderElevation: 0,
            backgroundColor: cs.surface,
            titleSpacing: 8,
            title: Obx(() {
              _ctr.channels.length;
              _ctr.routingPolicy.value;
              final ready = _ctr.hasRunnableApiKey;
              return Row(
                children: [
                  Container(
                    width: 30,
                    height: 30,
                    decoration: BoxDecoration(
                      color: cs.primaryContainer,
                      borderRadius: BorderRadius.circular(9),
                    ),
                    child: DesignThemeIcon(
                      role: AppIconRole.sparkle,
                      icon: Icons.auto_awesome_rounded,
                      size: 18,
                      color: cs.onPrimaryContainer,
                    ),
                  ),
                  if (!isCompactMobile) ...[
                    const SizedBox(width: 10),
                    const Text(
                      'AI 智能体',
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 17,
                      ),
                    ),
                  ],
                  const SizedBox(width: 8),
                  Flexible(
                    child: InkWell(
                      onTap: _showQuickModelSwitcher,
                      borderRadius: BorderRadius.circular(
                        AppDesign.of(context).controlRadius,
                      ),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: ready
                              ? cs.surfaceContainerHigh
                              : cs.errorContainer.withValues(alpha: 0.7),
                          borderRadius: BorderRadius.circular(
                            AppDesign.of(context).controlRadius,
                          ),
                          border: Border.all(
                            color: cs.outlineVariant.withValues(alpha: 0.5),
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 7,
                              height: 7,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: ready ? Colors.green : cs.error,
                              ),
                            ),
                            const SizedBox(width: 6),
                            Flexible(
                              child: Text(
                                _activeRouteSummary(),
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.labelMedium?.copyWith(
                                  color: ready
                                      ? cs.onSurface
                                      : cs.onErrorContainer,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            const SizedBox(width: 2),
                            DesignThemeIcon.adapt(
                              Icon(
                                Icons.keyboard_arrow_down_rounded,
                                size: 16,
                                color: cs.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              );
            }),
            actions: [
              if (w >= 760)
                Obx(() {
                  final sum = _ctr.buildUsageSummary();
                  final hit = (sum.cacheHitRate * 100).toStringAsFixed(1);
                  return Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: DesignActionChip(
                      label: Row(
                        mainAxisSize: MainAxisSize.min,
                        spacing: 5,
                        children: [
                          DesignThemeIcon.adapt(
                            Icon(
                              Icons.cached_rounded,
                              size: 15,
                              color: cs.primary,
                            ),
                          ),
                          Text(
                            '命中 $hit% · ${(sum.totalCachedTokens / 1000).toStringAsFixed(1)}K',
                          ),
                        ],
                      ),
                      onPressed: () => _selectSection(4),
                    ),
                  );
                }),
              if (w >= 960)
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: ValueListenableBuilder<bool>(
                    valueListenable:
                        FileManagerService.bridgeServer.runningNotifier,
                    builder: (_, running, _) {
                      return DesignActionChip(
                        selected: running,
                        label: Row(
                          mainAxisSize: MainAxisSize.min,
                          spacing: 5,
                          children: [
                            DesignThemeIcon.adapt(
                              Icon(
                                running
                                    ? Icons.wifi_tethering
                                    : Icons.folder_open_rounded,
                                size: 15,
                                color: running ? Colors.green : cs.primary,
                              ),
                              selected: running,
                            ),
                            Text(running ? '外部桥运行中' : '文件管家'),
                          ],
                        ),
                        onPressed: () => _selectSection(6),
                      );
                    },
                  ),
                ),
              if (!isCompactMobile) ...[
                Obx(() {
                  final pending = _ctr.pendingSandboxCount;
                  final sandboxOn = _ctr.autonomousConfig.value.sandboxDryRun;
                  if (!sandboxOn && pending == 0)
                    return const SizedBox.shrink();
                  return Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: DesignActionChip(
                      label: Row(
                        mainAxisSize: MainAxisSize.min,
                        spacing: 5,
                        children: [
                          DesignThemeIcon.adapt(
                            Icon(
                              Icons.science_outlined,
                              size: 15,
                              color: Theme.of(context).colorScheme.tertiary,
                            ),
                          ),
                          Text(pending > 0 ? '沙箱待审 ($pending)' : '沙箱演练中'),
                        ],
                      ),
                      onPressed: () => _selectSection(5),
                    ),
                  );
                }),
                Obx(() {
                  final auto = _ctr.autonomousConfig.value;
                  final active = auto.enabled || auto.heartbeatEnabled;
                  return Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: DesignActionChip(
                      label: Row(
                        mainAxisSize: MainAxisSize.min,
                        spacing: 5,
                        children: [
                          DesignThemeIcon.adapt(
                            Icon(
                              auto.enabled
                                  ? Icons.bolt_rounded
                                  : (auto.heartbeatEnabled
                                        ? Icons.monitor_heart_outlined
                                        : Icons.shield_outlined),
                              size: 15,
                              color: active ? cs.primary : cs.onSurfaceVariant,
                            ),
                          ),
                          Text(
                            auto.enabled
                                ? '自主接管中'
                                : (auto.heartbeatEnabled ? '心跳巡检中' : '人工协作'),
                          ),
                        ],
                      ),
                      onPressed: () => _selectSection(2),
                    ),
                  );
                }),
              ],
              if (!isDesktop)
                IconButton(
                  tooltip: '切换或新建会话',
                  onPressed: _showMobileSessionsSheet,
                  icon: DesignThemeIcon.adapt(const Icon(Icons.forum_outlined)),
                ),
              const MultitaskAppBarAction(
                title: 'AI 智能体工作台',
                subtitle: '对话 · 接管 · 账本',
              ),
              if (isCompactMobile)
                DesignPopupMenuButton<String>(
                  tooltip: '更多状态与快捷操作',
                  onSelected: (v) async {
                    switch (v) {
                      case 'sandbox':
                        _selectSection(5);
                      case 'auto':
                        _selectSection(2);
                      case 'usage':
                        _selectSection(4);
                      case 'files':
                        _selectSection(6);
                      case 'container':
                        _selectSection(7);
                      case 'proxy':
                        _selectSection(8);
                      case 'refresh':
                        if (Get.isRegistered<MessageNoticeService>()) {
                          await Get.find<MessageNoticeService>().checkOnce();
                        }
                        if (mounted) setState(() {});
                        SmartDialog.showToast('已同步客户端与未读消息实时状态');
                    }
                  },
                  itemBuilder: (_) {
                    final pending = _ctr.pendingSandboxCount;
                    final auto = _ctr.autonomousConfig.value;
                    return [
                      PopupMenuItem(
                        value: 'auto',
                        child: Text(
                          auto.enabled
                              ? '自主状态：接管运行中'
                              : (auto.heartbeatEnabled
                                    ? '自主状态：心跳巡检中'
                                    : '自主接管与并发'),
                        ),
                      ),
                      PopupMenuItem(
                        value: 'sandbox',
                        child: Text(
                          pending > 0 ? '工作区与沙箱 ($pending 待审)' : '工作区与沙箱',
                        ),
                      ),
                      const PopupMenuItem(
                        value: 'usage',
                        child: Text('使用数据与缓存账单'),
                      ),
                      const PopupMenuItem(
                        value: 'files',
                        child: Text('文件管理与共享'),
                      ),
                      const PopupMenuItem(
                        value: 'container',
                        child: Text('Debian 容器'),
                      ),
                      const PopupMenuItem(
                        value: 'proxy',
                        child: Text('内置代理'),
                      ),
                      const PopupMenuDivider(),
                      const PopupMenuItem(
                        value: 'refresh',
                        child: Text('刷新实时消息与状态'),
                      ),
                    ];
                  },
                )
              else
                IconButton(
                  tooltip: '刷新实时客户端与消息状态',
                  onPressed: () async {
                    if (Get.isRegistered<MessageNoticeService>()) {
                      await Get.find<MessageNoticeService>().checkOnce();
                    }
                    if (mounted) setState(() {});
                    SmartDialog.showToast('已同步客户端与未读消息实时状态');
                  },
                  icon: const DesignThemeIcon(
                    role: AppIconRole.refresh,
                    icon: Icons.refresh_rounded,
                  ),
                ),
            ],
            bottom: PreferredSize(
              preferredSize: const Size.fromHeight(1),
              child: Divider(
                height: 1,
                color: cs.outlineVariant.withValues(alpha: 0.45),
              ),
            ),
          ),
          body: isDesktop
              ? Row(
                  children: [
                    _buildDesktopSidebar(theme, cs),
                    VerticalDivider(
                      width: 1,
                      color: cs.outlineVariant.withValues(alpha: 0.4),
                    ),
                    Expanded(child: _buildActiveSection(isDesktop: true)),
                  ],
                )
              : Column(
                  children: [
                    _buildMobileNavBar(theme, cs),
                    Divider(
                      height: 1,
                      color: cs.outlineVariant.withValues(alpha: 0.4),
                    ),
                    Expanded(child: _buildActiveSection(isDesktop: false)),
                  ],
                ),
        );
      },
    );
  }

  Widget _buildActiveSection({required bool isDesktop}) {
    final child = switch (_sectionIndex) {
      0 => _buildChatWorkspace(isDesktop: isDesktop),
      1 => _buildChannelsTab(isDesktop: isDesktop),
      2 => _buildAutonomousTab(isDesktop: isDesktop),
      3 => _buildExtensionsTab(),
      4 => AgentUsageDashboardTab(
        controller: _ctr,
        isDesktop: isDesktop,
      ),
      5 => AgentWorkspaceSandboxTab(
        controller: _ctr,
        isDesktop: isDesktop,
      ),
      6 => const SizedBox.shrink(),
      7 => AgentLinuxContainerTab(
        controller: _ctr,
        isDesktop: isDesktop,
      ),
      8 => AgentProxyTab(
        controller: _ctr,
        isDesktop: isDesktop,
      ),
      _ => _buildChatWorkspace(isDesktop: isDesktop),
    };
    // Retain the first loaded file browser, including recursive search and scroll.
    // Other tools still dispose their timers and subscriptions when hidden.
    if (_sectionIndex == 6) _visitedFiles = true;
    return DesignSplitContentSwitcher(
      preserveChild: true,
      childKey: ValueKey('agent_section_${_sectionIndex}_$isDesktop'),
      direction: _sectionIndex >= _prevSectionIndex ? 1 : -1,
      horizontal: !isDesktop,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (_sectionIndex != 6)
            KeyedSubtree(key: ValueKey(_sectionIndex), child: child),
          if (_visitedFiles)
            Offstage(
              key: const ValueKey('file_browser'),
              offstage: _sectionIndex != 6,
              child: TickerMode(
                enabled: _sectionIndex == 6,
                child: ExcludeFocus(
                  excluding: _sectionIndex != 6,
                  child: const FileManagerPage(embedded: true),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildDesktopSidebar(ThemeData theme, ColorScheme cs) {
    final tokens = AppDesign.of(context);
    return Container(
      width: 248,
      decoration: BoxDecoration(
        color: tokens.isMaterial ? cs.surfaceContainerLow : tokens.sidebarColor,
        border: tokens.isFluent
            ? Border(right: BorderSide(color: tokens.hairlineColor))
            : null,
      ),
      child: _buildSessionAndTelemetryPane(theme, cs, showSections: true),
    );
  }

  Widget _buildSessionAndTelemetryPane(
    ThemeData theme,
    ColorScheme cs, {
    required bool showSections,
    void Function(BuildContext)? onCloseDrawer,
  }) {
    return Column(
      children: [
        if (showSections) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 10, 10, 6),
            child: DesignSlidingNavContainer(
              child: Column(
                children: List.generate(_sections.length, (i) {
                  final sec = _sections[i];
                  final selected = _sectionIndex == i;
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 3),
                    child: Builder(
                      builder: (tileCtx) => DesignAnimatedNavTile(
                        dense: true,
                        selected: selected,
                        icon: sec.icon,
                        title: sec.label,
                        onTap: () {
                          onCloseDrawer?.call(tileCtx);
                          _selectSection(i);
                        },
                      ),
                    ),
                  );
                }),
              ),
            ),
          ),
          Divider(
            height: 1,
            color: cs.outlineVariant.withValues(alpha: 0.35),
          ),
        ],
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
          child: SizedBox(
            width: double.infinity,
            child: Builder(
              builder: (btnCtx) => FilledButton.tonalIcon(
                onPressed: () {
                  onCloseDrawer?.call(btnCtx);
                  _ctr.createNewSession();
                  _selectSection(0);
                },
                icon: const DesignThemeIcon(
                  role: AppIconRole.add,
                  icon: Icons.add_rounded,
                  size: 18,
                ),
                label: const Text('新建会话'),
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
          child: SizedBox(
            height: 34,
            child: TextField(
              controller: _sessionFilterCtr,
              onChanged: (v) => setState(() => _sessionQuery = v),
              style: theme.textTheme.bodySmall,
              decoration: InputDecoration(
                isDense: true,
                hintText: '搜索历史会话...',
                hintStyle: theme.textTheme.bodySmall?.copyWith(
                  color: cs.onSurfaceVariant,
                ),
                prefixIcon: DesignThemeIcon(
                  role: AppIconRole.search,
                  icon: Icons.search_rounded,
                  size: 16,
                  color: cs.onSurfaceVariant,
                ),
                suffixIcon: _sessionQuery.isNotEmpty
                    ? IconButton(
                        iconSize: 15,
                        padding: EdgeInsets.zero,
                        onPressed: () {
                          _sessionFilterCtr.clear();
                          setState(() => _sessionQuery = '');
                        },
                        icon: const DesignThemeIcon(
                          role: AppIconRole.close,
                          icon: Icons.close_rounded,
                        ),
                      )
                    : null,
                filled: true,
                fillColor: cs.surfaceContainerHigh.withValues(alpha: 0.65),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                  borderSide: BorderSide.none,
                ),
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 8,
                  vertical: 6,
                ),
              ),
            ),
          ),
        ),
        Expanded(
          child: Obx(() {
            final allSessions = _ctr.sessions;
            final q = _sessionQuery.trim().toLowerCase();
            final sessions = q.isEmpty
                ? allSessions
                : allSessions
                      .where(
                        (s) =>
                            s.title.toLowerCase().contains(q) ||
                            s.messages.any(
                              (m) => m.plainText.toLowerCase().contains(q),
                            ),
                      )
                      .toList();
            final activeId = _ctr.activeSessionId.value;
            if (sessions.isEmpty) {
              return Center(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(
                    q.isEmpty ? '暂无会话' : '未匹配到相关会话',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: cs.onSurfaceVariant,
                    ),
                  ),
                ),
              );
            }
            return ListView.builder(
              cacheExtent: 300,
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              itemCount: sessions.length,
              itemBuilder: (itemCtx, i) {
                final s = sessions[i];
                final selected = s.id == activeId;
                return Padding(
                  padding: const EdgeInsets.only(bottom: 3),
                  child: AnimatedContainer(
                    duration: AppMotion.shortDuration,
                    curve: AppMotion.decelerateCurve,
                    decoration: BoxDecoration(
                      color: selected
                          ? cs.surfaceContainerHighest
                          : Colors.transparent,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Material(
                      color: Colors.transparent,
                      borderRadius: BorderRadius.circular(10),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(10),
                        onTap: () {
                          onCloseDrawer?.call(itemCtx);
                          _ctr.selectSession(s.id);
                          _selectSection(0);
                        },
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(10, 6, 4, 6),
                          child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      s.title,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: theme.textTheme.bodySmall
                                          ?.copyWith(
                                            fontWeight: selected
                                                ? FontWeight.w700
                                                : FontWeight.w500,
                                            color: cs.onSurface,
                                          ),
                                    ),
                                    Text(
                                      '${s.messages.length} 条记录',
                                      style: theme.textTheme.labelSmall
                                          ?.copyWith(
                                            color: cs.onSurfaceVariant,
                                          ),
                                    ),
                                  ],
                                ),
                              ),
                              _buildSessionPopup(s),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              },
            );
          }),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(10, 4, 10, 0),
          child: Obx(() {
            final trashCount = _ctr.trashedSessions.length;
            return Builder(
              builder: (trashBtnCtx) => Material(
                color: Colors.transparent,
                borderRadius: BorderRadius.circular(10),
                child: InkWell(
                  borderRadius: BorderRadius.circular(10),
                  onTap: () {
                    onCloseDrawer?.call(trashBtnCtx);
                    unawaited(_showSessionTrashDialog());
                  },
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 7,
                    ),
                    child: Row(
                      children: [
                        DesignThemeIcon(
                          role: AppIconRole.delete,
                          icon: Icons.delete_sweep_outlined,
                          size: 17,
                          color: trashCount > 0
                              ? cs.primary
                              : cs.onSurfaceVariant,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            '会话回收站',
                            style: theme.textTheme.bodySmall?.copyWith(
                              fontWeight: FontWeight.w600,
                              color: cs.onSurfaceVariant,
                            ),
                          ),
                        ),
                        if (trashCount > 0)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 1.5,
                            ),
                            decoration: BoxDecoration(
                              color: cs.secondaryContainer,
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              '$trashCount',
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: cs.onSecondaryContainer,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          }),
        ),
        _buildLiveClientTelemetryCard(theme, cs),
      ],
    );
  }

  Widget _buildLiveClientTelemetryCard(ThemeData theme, ColorScheme cs) {
    final isLogin = Accounts.main.isLogin;
    return Container(
      margin: const EdgeInsets.all(10),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: cs.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: cs.outlineVariant.withValues(alpha: 0.45),
        ),
      ),
      child: Obx(() {
        _ctr.autonomousConfig.value;
        _ctr.lastHeartbeatAtMs.value;
        final snap = _ctr.buildLiveClientSnapshot();
        final nextSec = _ctr.nextHeartbeatRemainingSec;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                DesignThemeIcon.adapt(
                  Icon(
                    Icons.sensors_rounded,
                    size: 14,
                    color: isLogin ? Colors.green : cs.error,
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    isLogin
                        ? '${snap['self_name'] ?? 'UID ${Accounts.main.mid}'} 已连接'
                        : '账号未登录（仅可读）',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: cs.onSurface,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              '未读: ${snap['notice_summary']}',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.labelSmall?.copyWith(
                color: cs.onSurfaceVariant,
                fontSize: 11,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              '播放: ${snap['player_summary']}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.labelSmall?.copyWith(
                color: cs.onSurfaceVariant,
                fontSize: 11,
              ),
            ),
            if (snap['container_summary'] != null ||
                snap['proxy_summary'] != null) ...[
              const SizedBox(height: 2),
              Text(
                '环境: 容器${snap['container_summary'] ?? '关'} · 代理${snap['proxy_summary'] ?? '关'}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: cs.onSurfaceVariant,
                  fontSize: 10.5,
                ),
              ),
            ],
            if (nextSec != null) ...[
              const SizedBox(height: 4),
              Text(
                '下次心跳唤醒：${nextSec}s 后',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: cs.primary,
                  fontWeight: FontWeight.w600,
                  fontSize: 11,
                ),
              ),
            ],
          ],
        );
      }),
    );
  }

  Widget _buildMobileNavBar(ThemeData theme, ColorScheme cs) {
    final pillDur = AppMotion.navIndicatorDuration;
    final tokens = AppDesign.of(context);
    final pillRadius = BorderRadius.circular(tokens.navRadius);
    return Container(
      constraints: const BoxConstraints(minHeight: 54),
      color: tokens.sidebarColor,
      child: SingleChildScrollView(
        controller: _mobileNavCtr,
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        child: Row(
          children: List.generate(_sections.length, (i) {
            final sec = _sections[i];
            final selected = _sectionIndex == i;
            return Padding(
              key: _mobilePillKeys[i],
              padding: const EdgeInsets.only(right: 6),
              child: InkWell(
                borderRadius: pillRadius,
                onTap: () => _selectSection(i),
                child: AnimatedContainer(
                  duration: pillDur,
                  curve: AppMotion.decelerateCurve,
                  constraints: const BoxConstraints(minHeight: 40),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 13,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: selected
                        ? cs.primaryContainer
                        : cs.surfaceContainerHigh,
                    borderRadius: pillRadius,
                    border: Border.all(
                      color: selected
                          ? cs.primary.withValues(alpha: 0.35)
                          : Colors.transparent,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      DesignThemeIcon.adapt(
                        Icon(
                          sec.icon,
                          size: 16,
                          color: selected
                              ? cs.onPrimaryContainer
                              : cs.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        sec.label,
                        style: theme.textTheme.labelMedium?.copyWith(
                          fontWeight: selected
                              ? FontWeight.w700
                              : FontWeight.w500,
                          color: selected
                              ? cs.onPrimaryContainer
                              : cs.onSurface,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          }),
        ),
      ),
    );
  }

  // ==================== Section 0: 智能对话台 ====================

  Widget _buildChatWorkspace({required bool isDesktop}) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    return Obx(() {
      final session = _ctr.activeSession;
      final generating = _ctr.isGenerating.value;
      final threshold = _ctr.autonomousConfig.value.compactionThreshold;
      final primaryTarget = _ctr.routingPolicy.value.primaryRoute;
      int ctxWindow = 128000;
      if (primaryTarget != null) {
        final ch = _ctr.channels.firstWhereOrNull(
          (c) => c.id == primaryTarget.channelId,
        );
        ctxWindow =
            ch?.findModel(primaryTarget.modelId)?.contextWindow ?? 128000;
      }
      final estTokens = ContextEstimator.estimateConversationTokens(
        session.messages,
        lastKnownPromptTokens: session.lastKnownPromptTokens,
      );
      final ratio = ctxWindow > 0
          ? (estTokens / ctxWindow).clamp(0.0, 1.0)
          : 0.0;
      final meterColor = ratio >= threshold
          ? cs.error
          : (ratio >= threshold * 0.8 ? Colors.orange : cs.primary);

      return LayoutBuilder(
        builder: (context, constraints) {
          final isCompactHeight = constraints.maxHeight < 480;
          final sessionHeader = Container(
            width: double.infinity,
            padding: EdgeInsets.symmetric(
              horizontal: 14,
              vertical: isCompactHeight ? 6 : 8,
            ),
            decoration: BoxDecoration(
              color: cs.surfaceContainerLow,
              border: Border(
                bottom: BorderSide(
                  color: cs.outlineVariant.withValues(alpha: 0.35),
                ),
              ),
            ),
            child: Wrap(
              spacing: 10,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              alignment: WrapAlignment.spaceBetween,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    ConstrainedBox(
                      constraints: BoxConstraints(
                        maxWidth: math.max(120.0, constraints.maxWidth - 48),
                      ),
                      child: Text(
                        session.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                          color: cs.onSurface,
                        ),
                      ),
                    ),
                    if (session.forkedFromTitle != null &&
                        session.forkedFromTitle!.isNotEmpty)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: cs.tertiaryContainer,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          '分支自: ${session.forkedFromTitle}',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: cs.onTertiaryContainer,
                          ),
                        ),
                      ),
                    if (session.compactionCount > 0)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: cs.secondaryContainer,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          '已压缩 ${session.compactionCount} 次',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: cs.onSecondaryContainer,
                          ),
                        ),
                      ),
                  ],
                ),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Builder(
                      builder: (_) {
                        final su = _ctr.buildSessionUsageSummary(session.id);
                        final hit = (su.cacheHitRate * 100).toStringAsFixed(1);
                        return InkWell(
                          onTap: () => _selectSection(4),
                          borderRadius: BorderRadius.circular(8),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: cs.surfaceContainerHigh,
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                color: cs.outlineVariant.withValues(
                                  alpha: 0.45,
                                ),
                              ),
                            ),
                            child: Text(
                              '缓存命中 $hit% · 入${su.promptTokens}/缓${su.cachedTokens}/出${su.completionTokens} · \$${su.costUsd.toStringAsFixed(4)}',
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: cs.onSurfaceVariant,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                    SizedBox(
                      width: isDesktop ? 172 : 124,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            '上下文 ${(estTokens / 1000).toStringAsFixed(1)}K / ${(ctxWindow / 1000).toStringAsFixed(0)}K (${(ratio * 100).round()}%)',
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: cs.onSurfaceVariant,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 3),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(4),
                            child: LinearProgressIndicator(
                              value: ratio,
                              minHeight: 4,
                              color: meterColor,
                              backgroundColor: cs.surfaceContainerHighest,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: '导出对话为 Markdown',
                      onPressed: session.messages.isEmpty
                          ? null
                          : () => unawaited(
                              _exportActiveSessionMarkdown(session),
                            ),
                      icon: const DesignThemeIcon(
                        role: AppIconRole.download,
                        icon: Icons.download_rounded,
                        size: 18,
                      ),
                    ),
                    IconButton(
                      tooltip: '打开工作区文件管家',
                      onPressed: () => _selectSection(6),
                      icon: const DesignThemeIcon(
                        role: AppIconRole.folder,
                        icon: Icons.folder_open_rounded,
                        size: 18,
                      ),
                    ),
                    TextButton.icon(
                      onPressed: generating
                          ? null
                          : () async {
                              final r = await _ctr.compactActiveSessionNow();
                              SmartDialog.showToast(
                                r.wasCompacted
                                    ? '已压缩上下文：${r.beforeTokens} -> ${r.afterTokens} tokens'
                                    : '当前上下文在安全阈值内',
                              );
                            },
                      icon: DesignThemeIcon.adapt(
                        const Icon(Icons.compress_rounded, size: 15),
                      ),
                      label: const Text('压缩'),
                    ),
                    IconButton(
                      tooltip: '清空当前会话记录',
                      onPressed: generating || session.messages.isEmpty
                          ? null
                          : _ctr.clearActiveSessionMessages,
                      icon: DesignThemeIcon.adapt(
                        const Icon(Icons.cleaning_services_outlined, size: 18),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          );

          final Widget? keyBanner = !_ctr.hasRunnableApiKey
              ? Container(
                  width: double.infinity,
                  margin: const EdgeInsets.fromLTRB(14, 10, 14, 0),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: cs.primaryContainer,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: cs.primary.withValues(alpha: 0.3),
                    ),
                  ),
                  child: Row(
                    children: [
                      DesignThemeIcon.adapt(
                        Icon(
                          Icons.vpn_key_outlined,
                          size: 20,
                          color: cs.onPrimaryContainer,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '尚未配置可用 API Key',
                              style: theme.textTheme.titleSmall?.copyWith(
                                fontWeight: FontWeight.w700,
                                color: cs.onPrimaryContainer,
                              ),
                            ),
                            Text(
                              '点击右侧按钮立即填写 Key 并启用多备用容灾、B站全站操控与实时视频解析。',
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: cs.onPrimaryContainer.withValues(
                                  alpha: 0.9,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 10),
                      FilledButton(
                        onPressed: _showQuickApiKeyDialog,
                        child: const Text('一键填 Key'),
                      ),
                    ],
                  ),
                )
              : null;

          final Widget messageArea = session.messages.isEmpty && !generating
              ? _buildWelcomeEmptyState(theme, cs)
              : ListView.builder(
                  controller: _scrollCtr,
                  cacheExtent: 600,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 12,
                  ),
                  itemCount: session.messages.length + (generating ? 1 : 0),
                  itemBuilder: (ctx, i) {
                    if (i == session.messages.length) {
                      return RepaintBoundary(
                        key: const ValueKey('streaming_bubble'),
                        child: _buildStreamingBubble(theme, cs),
                      );
                    }
                    final msg = session.messages[i];
                    final isLastAssistant =
                        i == session.messages.length - 1 &&
                        msg.role == AgentMessageRole.assistant &&
                        !msg.isCompactionCheckpoint;
                    return RepaintBoundary(
                      key: ValueKey(msg.id),
                      child: _buildMessageBubble(
                        msg,
                        theme,
                        cs,
                        canRegenerate: isLastAssistant && !generating,
                      ),
                    );
                  },
                );

          final Widget trackedMessages =
              NotificationListener<ScrollNotification>(
                onNotification: (n) {
                  if (!_scrollCtr.hasClients || session.messages.isEmpty) {
                    return false;
                  }
                  final distFromBottom =
                      _scrollCtr.position.maxScrollExtent - _scrollCtr.offset;
                  final shouldShow = distFromBottom > 120;
                  if (shouldShow != _showScrollDownNotifier.value && mounted) {
                    _showScrollDownNotifier.value = shouldShow;
                  }
                  return false;
                },
                child: Stack(
                  children: [
                    messageArea,
                    Positioned(
                      right: 16,
                      bottom: 12,
                      child: ValueListenableBuilder<bool>(
                        valueListenable: _showScrollDownNotifier,
                        builder: (_, showScrollDown, _) {
                          final visible =
                              showScrollDown && session.messages.isNotEmpty;
                          return IgnorePointer(
                            ignoring: !visible,
                            child: AnimatedSlide(
                              offset: visible
                                  ? Offset.zero
                                  : const Offset(0, 0.35),
                              duration: AppMotion.shortDuration,
                              curve: AppMotion.decelerateCurve,
                              child: AnimatedOpacity(
                                opacity: visible ? 1.0 : 0.0,
                                duration: AppMotion.shortDuration,
                                child: DesignActionChip(
                                  label: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    spacing: 5,
                                    children: [
                                      DesignThemeIcon.adapt(
                                        Icon(
                                          Icons.arrow_downward_rounded,
                                          size: 16,
                                          color: cs.onSecondaryContainer,
                                        ),
                                      ),
                                      Text(
                                        '回到底部',
                                        style: theme.textTheme.labelMedium
                                            ?.copyWith(
                                              color: cs.onSecondaryContainer,
                                              fontWeight: FontWeight.w600,
                                            ),
                                      ),
                                    ],
                                  ),
                                  onPressed: _scrollToBottom,
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                ),
              );

          return Column(
            children: [
              if (!isCompactHeight) sessionHeader,
              if (!isCompactHeight && keyBanner != null) keyBanner,
              Expanded(
                child: DesignSplitContentSwitcher(
                  childKey: ValueKey('agent_chat_${session.id}'),
                  child: trackedMessages,
                ),
              ),
              _buildChatComposer(theme, cs, generating),
            ],
          );
        },
      );
    });
  }

  Widget _buildWelcomeEmptyState(ThemeData theme, ColorScheme cs) {
    final starters = AgentPromptPresets.allSlashAndWelcomePresets
        .where((e) => e.showInWelcome && e.promptTemplate != null)
        .toList();

    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 740),
          child: Column(
            children: [
              Container(
                width: 60,
                height: 60,
                decoration: BoxDecoration(
                  color: cs.primaryContainer,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(
                    color: cs.primary.withValues(alpha: 0.25),
                  ),
                ),
                child: DesignThemeIcon(
                  role: AppIconRole.sparkle,
                  icon: Icons.auto_awesome_rounded,
                  size: 32,
                  color: cs.onPrimaryContainer,
                ),
              ),
              const SizedBox(height: 14),
              Text(
                '嗨，我是 PiliPlus 全能 B 站智能体',
                textAlign: TextAlign.center,
                style: theme.textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: cs.onSurface,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                '支持全客户端工具控制（含小窗/画中画）、完整字幕与高能分析、工作区文件读写与 HTTP/WebDAV 桥、定时 Cron 自动化、自创 Skill 及多线程并发回复。',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: cs.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 20),
              Wrap(
                spacing: 12,
                runSpacing: 12,
                alignment: WrapAlignment.center,
                children: starters.map((s) {
                  return SizedBox(
                    width: 320,
                    child: DesignSurfaceCard(
                      padding: const EdgeInsets.all(14),
                      onTap: () => _sendMessage(s.promptTemplate!),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              color: cs.primaryContainer,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: DesignThemeIcon.adapt(
                              Icon(
                                s.icon,
                                size: 18,
                                color: cs.onPrimaryContainer,
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  s.title,
                                  style: theme.textTheme.titleSmall?.copyWith(
                                    fontWeight: FontWeight.w700,
                                    color: cs.onSurface,
                                  ),
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  s.desc,
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: cs.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                }).toList(),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _showEditMessageDialog(AgentMessage msg) async {
    final isUser = msg.role == AgentMessageRole.user;
    final ctr = TextEditingController(text: msg.plainText);
    final maxEditW = math.min(
      480.0,
      math.max(240.0, MediaQuery.sizeOf(context).width - 56),
    );
    final action = await showDesignDialog<String>(
      context: context,
      builder: (ctx) => DesignAlertDialog(
        title: Text(isUser ? '编辑并创建对话分支' : '编辑 AI 回复正文'),
        content: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxEditW),
          child: SingleChildScrollView(
            child: TextField(
              controller: ctr,
              autofocus: true,
              minLines: 3,
              maxLines: 8,
              decoration: const InputDecoration(
                border: OutlineInputBorder(),
                hintText: '修改消息内容...',
              ),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('取消'),
          ),
          if (isUser)
            OutlinedButton(
              onPressed: () => Navigator.of(ctx).pop('edit_only'),
              child: const Text('仅保存修改'),
            ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop('save_send'),
            child: Text(isUser ? '保存并分叉重发' : '保存修改'),
          ),
        ],
      ),
    );
    final newText = ctr.text.trim();
    ctr.dispose();
    if (action == null || newText.isEmpty) return;

    if (isUser) {
      await _ctr.editUserMessageAndBranch(
        msg.id,
        newText,
        resend: action == 'save_send',
        confirmHighRisk: _confirmHighRiskDialog,
      );
      _scrollToBottom();
    } else {
      _ctr.editAssistantMessageInPlace(msg.id, newText);
    }
  }

  Future<void> _showSwitchModelAndRegenDialog(String msgId) async {
    final targets = <({String label, AgentRouteTarget target})>[];
    for (final ch in _ctr.channels) {
      if (!ch.enabled) continue;
      for (final m in ch.models) {
        targets.add((
          label: '${ch.name} · ${m.displayName}',
          target: AgentRouteTarget(channelId: ch.id, modelId: m.modelId),
        ));
      }
    }
    if (targets.isEmpty) return;
    final picked = await showDesignDialog<AgentRouteTarget>(
      context: context,
      builder: (ctx) => DesignAlertDialog(
        title: const Text('换一个模型重生成此条分支'),
        contentPadding: const EdgeInsets.symmetric(vertical: 8),
        content: SizedBox(
          width: math.min(
            420.0,
            math.max(240.0, MediaQuery.sizeOf(ctx).width - 56),
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final t in targets)
                  ListTile(
                    title: Text(t.label),
                    onTap: () => Navigator.of(ctx).pop(t.target),
                  ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('取消'),
          ),
        ],
      ),
    );
    if (picked == null) return;
    await _ctr.regenerateFromMessage(
      msgId,
      overrideRoute: picked,
      confirmHighRisk: _confirmHighRiskDialog,
    );
    _scrollToBottom();
  }

  Widget _buildMessageBubble(
    AgentMessage msg,
    ThemeData theme,
    ColorScheme cs, {
    bool canRegenerate = false,
  }) {
    if (msg.isCompactionCheckpoint) {
      return Center(
        child: Container(
          constraints: const BoxConstraints(maxWidth: 760),
          margin: const EdgeInsets.symmetric(vertical: 8),
          decoration: BoxDecoration(
            color: cs.secondaryContainer.withValues(alpha: 0.55),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: cs.secondary.withValues(alpha: 0.35)),
          ),
          child: ExpansionTile(
            dense: true,
            leading: DesignThemeIcon.adapt(
              Icon(Icons.compress_rounded, size: 18, color: cs.secondary),
            ),
            title: Text(
              '上下文已智能压缩（点击展开摘要快照）',
              style: theme.textTheme.labelMedium?.copyWith(
                fontWeight: FontWeight.w700,
                color: cs.onSecondaryContainer,
              ),
            ),
            childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
            children: [
              AgentMarkdownView(data: msg.plainText),
            ],
          ),
        ),
      );
    }

    final isUser = msg.role == AgentMessageRole.user;
    final reasoning = msg.reasoningText;
    final text = msg.plainText;
    final calls = msg.toolCalls;
    final results = msg.toolResults;
    final images = msg.images;
    final videos = msg.videoRefs;
    final branchGroup = _ctr.branchGroupForMessage(msg.id);

    if (msg.role == AgentMessageRole.tool && results.isNotEmpty) {
      return Align(
        alignment: Alignment.centerLeft,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: results
                .map((r) => _buildCompactToolResultPill(r, theme, cs))
                .toList(),
          ),
        ),
      );
    }

    return Align(
      alignment: isUser ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        constraints: const BoxConstraints(maxWidth: 760),
        margin: const EdgeInsets.symmetric(vertical: 6),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: isUser ? cs.primaryContainer : cs.surfaceContainerLow,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: isUser
                ? cs.primary.withValues(alpha: 0.25)
                : cs.outlineVariant.withValues(alpha: 0.45),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            LayoutBuilder(
              builder: (context, bubbleConstraints) {
                final titleLeading = Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    DesignThemeIcon.adapt(
                      Icon(
                        isUser
                            ? Icons.person_outline_rounded
                            : Icons.smart_toy_outlined,
                        size: 15,
                        color: isUser ? cs.onPrimaryContainer : cs.primary,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        isUser
                            ? '我${msg.editedAtMs != null ? ' (已编辑)' : ''}'
                            : '${_channelDisplayName(msg.channelUsed ?? '')} · ${msg.modelUsed ?? 'Assistant'}${msg.editedAtMs != null ? ' (已编辑)' : ''}'
                                  .replaceAll(
                                    ' · ',
                                    msg.channelUsed == null ? '' : ' · ',
                                  ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                          color: isUser ? cs.onPrimaryContainer : cs.onSurface,
                        ),
                      ),
                    ),
                  ],
                );
                final trailingMetaAndActions = <Widget>[
                  if (branchGroup != null && branchGroup.variants.length > 1)
                    Container(
                      margin: const EdgeInsets.only(right: 4),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 4,
                        vertical: 1,
                      ),
                      decoration: BoxDecoration(
                        color: cs.surfaceContainerHighest.withValues(
                          alpha: 0.8,
                        ),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          InkWell(
                            onTap: branchGroup.activeIndex > 0
                                ? () => _ctr.switchBranch(
                                    branchGroup.id,
                                    branchGroup.activeIndex - 1,
                                  )
                                : null,
                            child: DesignThemeIcon.adapt(
                              Icon(
                                Icons.chevron_left_rounded,
                                size: 16,
                                color: branchGroup.activeIndex > 0
                                    ? cs.primary
                                    : cs.outline,
                              ),
                            ),
                          ),
                          Text(
                            '${branchGroup.activeIndex + 1}/${branchGroup.variants.length}',
                            style: theme.textTheme.labelSmall?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          InkWell(
                            onTap:
                                branchGroup.activeIndex <
                                    branchGroup.variants.length - 1
                                ? () => _ctr.switchBranch(
                                    branchGroup.id,
                                    branchGroup.activeIndex + 1,
                                  )
                                : null,
                            child: DesignThemeIcon.adapt(
                              Icon(
                                Icons.chevron_right_rounded,
                                size: 16,
                                color:
                                    branchGroup.activeIndex <
                                        branchGroup.variants.length - 1
                                    ? cs.primary
                                    : cs.outline,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  if (msg.latencyMs != null && msg.latencyMs! > 0)
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: Text(
                        '${(msg.latencyMs! / 1000).toStringAsFixed(1)}s',
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                    ),
                  if (msg.usage != null && msg.usage!.totalTokens > 0)
                    Padding(
                      padding: const EdgeInsets.only(right: 4),
                      child: Text(
                        '${msg.usage!.totalTokens} tok',
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                    ),
                  if (text.isNotEmpty) ...[
                    IconButton(
                      tooltip: '引用此消息',
                      visualDensity: VisualDensity.compact,
                      iconSize: 15,
                      onPressed: () {
                        final snip = text.length > 80
                            ? '${text.substring(0, 80)}...'
                            : text;
                        setState(() {
                          _quotedMessageId = msg.id;
                          _quotedPreview = snip;
                        });
                        _inputFocus.requestFocus();
                      },
                      icon: DesignThemeIcon.adapt(
                        const Icon(Icons.format_quote_rounded),
                      ),
                    ),
                    IconButton(
                      tooltip: isUser ? '编辑并创建分支' : '编辑回复',
                      visualDensity: VisualDensity.compact,
                      iconSize: 15,
                      onPressed: _ctr.isGenerating.value
                          ? null
                          : () => unawaited(_showEditMessageDialog(msg)),
                      icon: const DesignThemeIcon(
                        role: AppIconRole.edit,
                        icon: Icons.edit_outlined,
                      ),
                    ),
                    IconButton(
                      tooltip: '复制正文',
                      visualDensity: VisualDensity.compact,
                      iconSize: 15,
                      onPressed: () => _copyText(text),
                      icon: const DesignThemeIcon(
                        role: AppIconRole.copy,
                        icon: Icons.copy_rounded,
                      ),
                    ),
                  ],
                  if (!isUser && !_ctr.isGenerating.value)
                    IconButton(
                      tooltip: canRegenerate ? '重新生成 (生成对比分支)' : '从此轮重生成分支',
                      visualDensity: VisualDensity.compact,
                      iconSize: 15,
                      onPressed: () => unawaited(
                        _ctr.regenerateFromMessage(
                          msg.id,
                          confirmHighRisk: _confirmHighRiskDialog,
                        ),
                      ),
                      icon: const DesignThemeIcon(
                        role: AppIconRole.refresh,
                        icon: Icons.refresh_rounded,
                      ),
                    ),
                  DesignPopupMenuButton<String>(
                    tooltip: '更多消息操作',
                    iconSize: 16,
                    padding: EdgeInsets.zero,
                    onSelected: (v) async {
                      if (v == 'fork') {
                        _ctr.forkSessionFromMessage(msg.id);
                        SmartDialog.showToast('已从此条消息 Fork 出新分支会话');
                      } else if (v == 'model_regen') {
                        await _showSwitchModelAndRegenDialog(msg.id);
                      } else if (v == 'recall') {
                        _recallToComposer();
                      } else if (v == 'delete') {
                        _ctr.deleteMessageById(msg.id);
                      }
                    },
                    itemBuilder: (_) => [
                      PopupMenuItem(
                        value: 'fork',
                        child: Row(
                          children: [
                            DesignThemeIcon.adapt(
                              const Icon(Icons.call_split_rounded, size: 17),
                            ),
                            const SizedBox(width: 8),
                            const Text('Fork 为独立新会话'),
                          ],
                        ),
                      ),
                      if (!isUser && !_ctr.isGenerating.value)
                        PopupMenuItem(
                          value: 'model_regen',
                          child: Row(
                            children: [
                              DesignThemeIcon.adapt(
                                const Icon(Icons.swap_horiz_rounded, size: 17),
                              ),
                              const SizedBox(width: 8),
                              const Text('切换模型重生成'),
                            ],
                          ),
                        ),
                      if (!_ctr.isGenerating.value)
                        PopupMenuItem(
                          value: 'recall',
                          child: Row(
                            children: [
                              DesignThemeIcon.adapt(
                                const Icon(Icons.undo_rounded, size: 17),
                              ),
                              const SizedBox(width: 8),
                              const Text('撤回上一轮到输入框'),
                            ],
                          ),
                        ),
                      PopupMenuItem(
                        value: 'delete',
                        child: Row(
                          children: [
                            const DesignThemeIcon(
                              role: AppIconRole.delete,
                              icon: Icons.delete_outline_rounded,
                              size: 17,
                            ),
                            const SizedBox(width: 8),
                            const Text('删除此消息'),
                          ],
                        ),
                      ),
                    ],
                  ),
                ];
                if (bubbleConstraints.maxWidth >= 420) {
                  return Row(
                    children: [
                      Expanded(child: titleLeading),
                      ...trailingMetaAndActions,
                    ],
                  );
                }
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    titleLeading,
                    const SizedBox(height: 2),
                    Wrap(
                      spacing: 2,
                      runSpacing: 2,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: trailingMetaAndActions,
                    ),
                  ],
                );
              },
            ),
            if (!isUser &&
                msg.usage != null &&
                msg.usage!.promptTokens > 0) ...[
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 7,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: cs.primaryContainer.withValues(alpha: 0.45),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      '缓存命中 ${msg.usage!.cacheHitPercentText} (${msg.usage!.cachedTokens}/${msg.usage!.promptTokens})',
                      style: theme.textTheme.labelSmall?.copyWith(
                        fontSize: 10.5,
                        color: cs.primary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 7,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: cs.surfaceContainerHighest.withValues(alpha: 0.65),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      '输出 ${msg.usage!.completionTokens} tok · \$${AgentRuntime.estimateCostUsd(msg.modelUsed ?? '', msg.usage!.promptTokens, msg.usage!.completionTokens, cachedTokens: msg.usage!.cachedTokens).toStringAsFixed(4)}',
                      style: theme.textTheme.labelSmall?.copyWith(
                        fontSize: 10.5,
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ),
            ],
            if (msg.quotedPreview != null && msg.quotedPreview!.isNotEmpty) ...[
              const SizedBox(height: 6),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: cs.surfaceContainerHighest.withValues(alpha: 0.55),
                  borderRadius: BorderRadius.circular(8),
                  border: Border(
                    left: BorderSide(color: cs.primary, width: 3),
                  ),
                ),
                child: Text(
                  msg.quotedPreview!,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: cs.onSurfaceVariant,
                  ),
                ),
              ),
            ],
            if (images.isNotEmpty || videos.isNotEmpty) ...[
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  ...images.map((img) => _buildThumbnailChip(img, cs)),
                  ...videos.map(
                    (v) => Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: AppDesign.of(context).elevatedFillColor,
                        borderRadius: BorderRadius.circular(
                          AppDesign.of(context).isMaterial
                              ? 8
                              : AppDesign.of(context).cardRadius,
                        ),
                        border: Border.all(
                          color: AppDesign.of(context).hairlineColor,
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        spacing: 5,
                        children: [
                          DesignThemeIcon.adapt(
                            const Icon(Icons.movie_outlined, size: 15),
                          ),
                          Text(
                            '${v.videoBvid ?? '视频'}${v.startSec != null ? ' ${v.startSec!.round()}-${(v.endSec ?? v.startSec!).round()}s' : ''}',
                            style: theme.textTheme.labelMedium,
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ],
            if (reasoning.isNotEmpty) ...[
              const SizedBox(height: 6),
              Container(
                decoration: BoxDecoration(
                  color: cs.surfaceContainerHighest.withValues(alpha: 0.6),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: ExpansionTile(
                  dense: true,
                  leading: DesignThemeIcon.adapt(
                    Icon(
                      Icons.psychology_outlined,
                      size: 16,
                      color: cs.primary,
                    ),
                  ),
                  title: Text(
                    '思考推理过程（${reasoning.length} 字）',
                    style: theme.textTheme.labelSmall?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
                  children: [
                    SelectableText(
                      reasoning,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ],
            if (calls.isNotEmpty) ...[
              const SizedBox(height: 6),
              ...calls.map((tc) => _buildCompactToolCallPill(tc, theme, cs)),
            ],
            if (text.isNotEmpty) ...[
              const SizedBox(height: 8),
              if (isUser)
                SelectableText(
                  text,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: cs.onPrimaryContainer,
                    height: 1.48,
                  ),
                )
              else
                AgentMarkdownView(data: text, textColor: cs.onSurface),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildThumbnailChip(AgentMessagePart img, ColorScheme cs) {
    Uint8List? bytes;
    if (img.base64Data != null && img.base64Data!.isNotEmpty) {
      try {
        bytes = base64Decode(img.base64Data!);
      } catch (_) {}
    }
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: cs.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: cs.outlineVariant.withValues(alpha: 0.45)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (bytes != null)
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: Image.memory(
                bytes,
                width: 44,
                height: 32,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => const DesignThemeIcon(
                  role: AppIconRole.image,
                  icon: Icons.image_outlined,
                ),
              ),
            )
          else
            const DesignThemeIcon(
              role: AppIconRole.image,
              icon: Icons.image_outlined,
              size: 18,
            ),
          if (img.text.isNotEmpty) ...[
            const SizedBox(width: 6),
            Text(img.text, style: const TextStyle(fontSize: 12)),
          ],
        ],
      ),
    );
  }

  Widget _buildCompactToolCallPill(
    AgentMessagePart tc,
    ThemeData theme,
    ColorScheme cs,
  ) {
    return Container(
      margin: const EdgeInsets.only(bottom: 4),
      decoration: BoxDecoration(
        color: cs.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: cs.outlineVariant.withValues(alpha: 0.35)),
      ),
      child: ExpansionTile(
        dense: true,
        tilePadding: const EdgeInsets.symmetric(horizontal: 10),
        leading: DesignThemeIcon.adapt(
          Icon(Icons.build_circle_outlined, size: 16, color: cs.primary),
        ),
        title: Text(
          '调用工具：${tc.toolName ?? 'tool'}',
          style: theme.textTheme.labelMedium?.copyWith(
            fontWeight: FontWeight.w600,
            color: cs.onSurface,
          ),
        ),
        childrenPadding: const EdgeInsets.fromLTRB(10, 0, 10, 8),
        children: [
          Align(
            alignment: Alignment.centerLeft,
            child: SelectableText(
              tc.text,
              style: const TextStyle(fontFamily: 'monospace', fontSize: 11),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCompactToolResultPill(
    AgentMessagePart tr,
    ThemeData theme,
    ColorScheme cs,
  ) {
    final media = tr.embeddedMedia;
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 3),
      decoration: BoxDecoration(
        color: tr.isError
            ? cs.errorContainer.withValues(alpha: 0.45)
            : cs.surfaceContainerHigh.withValues(alpha: 0.8),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: (tr.isError ? cs.error : cs.outlineVariant).withValues(
            alpha: 0.4,
          ),
        ),
      ),
      child: ExpansionTile(
        dense: true,
        tilePadding: const EdgeInsets.symmetric(horizontal: 10),
        leading: DesignThemeIcon.adapt(
          Icon(
            tr.isError ? Icons.error_outline_rounded : Icons.task_alt_rounded,
            size: 16,
            color: tr.isError ? cs.error : Colors.green,
          ),
        ),
        title: Text(
          '${tr.toolName ?? 'tool'} · ${tr.isError ? '返回异常' : '执行完成'} (${tr.text.length} 字${media.isNotEmpty ? ' · ${media.length} 图' : ''})',
          style: theme.textTheme.labelMedium?.copyWith(
            color: tr.isError ? cs.onErrorContainer : cs.onSurface,
            fontWeight: FontWeight.w600,
          ),
        ),
        childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
        children: [
          if (media.isNotEmpty)
            SizedBox(
              height: 86,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: media.length,
                separatorBuilder: (_, _) => const SizedBox(width: 8),
                itemBuilder: (_, idx) {
                  final img = media[idx];
                  Uint8List? bytes;
                  if (img.base64Data != null) {
                    try {
                      bytes = base64Decode(img.base64Data!);
                    } catch (_) {}
                  }
                  if (bytes == null) return const SizedBox.shrink();
                  return ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: Image.memory(
                      bytes,
                      width: 140,
                      height: 82,
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) => const SizedBox.shrink(),
                    ),
                  );
                },
              ),
            ),
          if (media.isNotEmpty) const SizedBox(height: 6),
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 220),
            child: SingleChildScrollView(
              child: SelectableText(
                tr.text,
                style: const TextStyle(fontFamily: 'monospace', fontSize: 11),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStreamingBubble(ThemeData theme, ColorScheme cs) {
    return Align(
      alignment: Alignment.centerLeft,
      child: Container(
        constraints: const BoxConstraints(maxWidth: 760),
        margin: const EdgeInsets.symmetric(vertical: 6),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: cs.surfaceContainerLow,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: cs.primary.withValues(alpha: 0.45)),
        ),
        child: Obx(() {
          final status = _ctr.statusMessage.value;
          final reasoning = _ctr.streamingReasoning.value;
          final text = _ctr.streamingText.value;
          final allEvents = _ctr.liveEvents;
          final recentEvs = allEvents.length > 4
              ? allEvents.sublist(allEvents.length - 4)
              : allEvents.toList();
          final planSteps = _ctr.currentPlanSteps.toList();
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      status.isNotEmpty ? status : '正在思考与调用工具...',
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: cs.primary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
              if (planSteps.isNotEmpty) ...[
                const SizedBox(height: 8),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: cs.surface,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: cs.outlineVariant.withValues(alpha: 0.45),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '实时任务规划 (${planSteps.where((s) => s.status == 'done').length}/${planSteps.length})',
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: cs.primary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 4),
                      ...planSteps.map((s) {
                        final (icon, color) = switch (s.status) {
                          'done' => (Icons.check_circle_rounded, Colors.green),
                          'in_progress' => (
                            Icons.timelapse_rounded,
                            cs.primary,
                          ),
                          'failed' => (Icons.error_rounded, cs.error),
                          _ => (
                            Icons.radio_button_unchecked_rounded,
                            cs.onSurfaceVariant,
                          ),
                        };
                        return Padding(
                          padding: const EdgeInsets.symmetric(vertical: 2),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              DesignThemeIcon.adapt(
                                Icon(icon, size: 15, color: color),
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  s.note != null && s.note!.isNotEmpty
                                      ? '${s.title} · ${s.note}'
                                      : s.title,
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: s.status == 'done'
                                        ? cs.onSurfaceVariant
                                        : cs.onSurface,
                                    decoration: s.status == 'done'
                                        ? TextDecoration.lineThrough
                                        : null,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        );
                      }),
                    ],
                  ),
                ),
              ],
              if (recentEvs.isNotEmpty) ...[
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: recentEvs
                      .map(
                        (e) => Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: cs.surfaceContainerHighest,
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            e.message,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: cs.onSurfaceVariant,
                            ),
                          ),
                        ),
                      )
                      .toList(),
                ),
              ],
              if (reasoning.isNotEmpty) ...[
                const SizedBox(height: 8),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: cs.surfaceContainerHighest.withValues(alpha: 0.55),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          DesignThemeIcon.adapt(
                            Icon(
                              Icons.psychology_outlined,
                              size: 15,
                              color: cs.primary,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Text(
                            '实时思考推理 (${reasoning.length} 字)',
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: cs.primary,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const Spacer(),
                          TextButton(
                            onPressed: () => setState(
                              () =>
                                  _expandLiveReasoning = !_expandLiveReasoning,
                            ),
                            style: TextButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 2,
                              ),
                              minimumSize: Size.zero,
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                            child: Text(
                              _expandLiveReasoning ? '收起' : '展开全部',
                              style: theme.textTheme.labelSmall,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      ConstrainedBox(
                        constraints: BoxConstraints(
                          maxHeight: _expandLiveReasoning ? 360 : 140,
                        ),
                        child: SingleChildScrollView(
                          reverse: !_expandLiveReasoning,
                          child: SelectableText(
                            reasoning,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: cs.onSurfaceVariant,
                              height: 1.42,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              if (text.isNotEmpty) ...[
                const SizedBox(height: 8),
                AgentMarkdownView(data: text, textColor: cs.onSurface),
              ],
            ],
          );
        }),
      ),
    );
  }

  Widget _buildChatComposer(
    ThemeData theme,
    ColorScheme cs,
    bool generating,
  ) {
    final sandboxOn = _ctr.autonomousConfig.value.sandboxDryRun;
    return SafeArea(
      top: false,
      child: Container(
        margin: const EdgeInsets.fromLTRB(12, 4, 12, 10),
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: cs.surfaceContainerHigh,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: sandboxOn
                ? Colors.amber.withValues(alpha: 0.75)
                : cs.outlineVariant.withValues(alpha: 0.55),
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ValueListenableBuilder<TextEditingValue>(
              valueListenable: _inputCtr,
              builder: (context, val, _) => ComposerAutocompleteOverlay(
                inputText: val.text,
                skills: _ctr.skillRegistry.skills,
                onSelect: (item) => unawaited(_handleAutocompleteSelect(item)),
              ),
            ),
            if (sandboxOn)
              Container(
                width: double.infinity,
                margin: const EdgeInsets.only(bottom: 6),
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color: Colors.amber.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(
                  children: [
                    DesignThemeIcon.adapt(
                      Icon(
                        Icons.science_outlined,
                        size: 15,
                        color: Colors.amber.shade800,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        '沙箱演练模式已启用 · 所有写操作均拦截进入待审核队列',
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: Colors.amber.shade900,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: () => _selectSection(5),
                      style: TextButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                      ),
                      child: Text('去审阅 (${_ctr.pendingSandboxCount})'),
                    ),
                  ],
                ),
              ),
            if (_quotedPreview != null && _quotedPreview!.isNotEmpty) ...[
              Container(
                width: double.infinity,
                margin: const EdgeInsets.only(bottom: 6),
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: cs.surface,
                  borderRadius: BorderRadius.circular(8),
                  border: Border(left: BorderSide(color: cs.primary, width: 3)),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        '引用：$_quotedPreview',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: '取消引用',
                      visualDensity: VisualDensity.compact,
                      iconSize: 15,
                      onPressed: () => setState(() {
                        _quotedMessageId = null;
                        _quotedPreview = null;
                      }),
                      icon: const DesignThemeIcon(
                        role: AppIconRole.close,
                        icon: Icons.close_rounded,
                      ),
                    ),
                  ],
                ),
              ),
            ],
            if (_pendingAttachments.isNotEmpty) ...[
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: List.generate(_pendingAttachments.length, (i) {
                  final att = _pendingAttachments[i];
                  final chipTokens = AppDesign.of(context);
                  return InputChip(
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(
                        chipTokens.cardRadius,
                      ),
                      side: BorderSide(color: chipTokens.hairlineColor),
                    ),
                    avatar: DesignThemeIcon.adapt(
                      Icon(
                        att.type == AgentPartType.videoRef
                            ? Icons.movie_outlined
                            : (att.type == AgentPartType.text
                                  ? Icons.attach_file_rounded
                                  : Icons.image_outlined),
                        size: 16,
                      ),
                    ),
                    label: Text(
                      att.type == AgentPartType.videoRef
                          ? '${att.videoBvid ?? '视频'}${att.startSec != null ? ' ${att.startSec!.round()}-${(att.endSec ?? att.startSec!).round()}s' : ''}'
                          : (att.metadata?['fileName']?.toString().isNotEmpty ==
                                    true
                                ? att.metadata!['fileName'].toString()
                                : (att.text.isNotEmpty ? att.text : '图片附件')),
                    ),
                    onDeleted: () =>
                        setState(() => _pendingAttachments.removeAt(i)),
                  );
                }),
              ),
              const SizedBox(height: 6),
            ],
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  TextButton.icon(
                    onPressed: _pickImageAttachment,
                    icon: const DesignThemeIcon(
                      role: AppIconRole.image,
                      icon: Icons.image_outlined,
                      size: 16,
                    ),
                    label: const Text('图片'),
                  ),
                  TextButton.icon(
                    onPressed: _pickFileAttachment,
                    icon: const DesignThemeIcon(
                      role: AppIconRole.attachFile,
                      icon: Icons.attach_file_rounded,
                      size: 16,
                    ),
                    label: const Text('文件'),
                  ),
                  TextButton.icon(
                    onPressed: _pickVideoAttachment,
                    icon: DesignThemeIcon.adapt(
                      const Icon(Icons.video_library_outlined, size: 16),
                    ),
                    label: const Text('看视频'),
                  ),
                  TextButton.icon(
                    onPressed: generating ? null : _recallToComposer,
                    icon: DesignThemeIcon.adapt(
                      const Icon(Icons.undo_rounded, size: 16),
                    ),
                    label: const Text('撤回上轮'),
                  ),
                  TextButton.icon(
                    onPressed: () => setState(
                      () => _quickPromptsVisible = !_quickPromptsVisible,
                    ),
                    icon: DesignThemeIcon.adapt(
                      Icon(
                        _quickPromptsVisible
                            ? Icons.expand_less_rounded
                            : Icons.auto_awesome_outlined,
                        size: 16,
                      ),
                    ),
                    label: const Text('常用指令栏'),
                  ),
                  DesignPopupMenuButton<String>(
                    tooltip: '插入快捷指令模板',
                    onSelected: (prompt) {
                      _inputCtr.text = prompt;
                      _inputCtr.selection = TextSelection.fromPosition(
                        TextPosition(offset: prompt.length),
                      );
                      _inputFocus.requestFocus();
                    },
                    itemBuilder: (_) => [
                      for (final preset
                          in AgentPromptPresets.allSlashAndWelcomePresets.where(
                            (e) =>
                                e.showInQuickMenu && e.promptTemplate != null,
                          ))
                        PopupMenuItem(
                          value: preset.promptTemplate!,
                          child: Text(
                            preset.title.startsWith('/')
                                ? preset.title
                                : '${preset.trigger} ${preset.title}',
                          ),
                        ),
                    ],
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      child: Row(
                        children: [
                          DesignThemeIcon.adapt(
                            const Icon(Icons.flash_on_outlined, size: 16),
                          ),
                          const SizedBox(width: 4),
                          const Text('快捷指令 /'),
                        ],
                      ),
                    ),
                  ),
                  if (!PlatformUtils.isMobile) ...[
                    const SizedBox(width: 8),
                    Text(
                      'Enter 发送 · Shift+Enter 换行',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            AnimatedSize(
              duration: AppMotion.shortDuration,
              curve: AppMotion.decelerateCurve,
              child: _quickPromptsVisible
                  ? Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: [
                            for (final item
                                in AgentPromptPresets.allSlashAndWelcomePresets
                                    .where(
                                      (e) =>
                                          e.showInQuickBar &&
                                          e.promptTemplate != null,
                                    ))
                              Padding(
                                padding: const EdgeInsets.only(right: 6),
                                child: DesignActionChip(
                                  label: Text(
                                    item.title,
                                    style: theme.textTheme.labelSmall,
                                  ),
                                  onPressed: generating
                                      ? null
                                      : () {
                                          _inputCtr.text = item.promptTemplate!;
                                          _inputCtr.selection =
                                              TextSelection.fromPosition(
                                                TextPosition(
                                                  offset: item
                                                      .promptTemplate!
                                                      .length,
                                                ),
                                              );
                                          _inputFocus.requestFocus();
                                        },
                                ),
                              ),
                          ],
                        ),
                      ),
                    )
                  : const SizedBox(width: double.infinity),
            ),
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: Focus(
                    onKeyEvent: _handleComposerKey,
                    child: TextField(
                      controller: _inputCtr,
                      focusNode: _inputFocus,
                      minLines: 1,
                      maxLines: 5,
                      decoration: const InputDecoration(
                        hintText: '输入指令，或键入 / 唤起斜杠命令 (/undo /fork /sandbox) 、@ 引用 B 站上下文...',
                        border: InputBorder.none,
                        isDense: true,
                        contentPadding: EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 8,
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                MotionSwitcher(
                  duration: AppMotion.shortDuration,
                  slideOffset: Offset.zero,
                  useScale: true,
                  child: generating
                      ? FilledButton.icon(
                          key: const ValueKey('agent_stop_btn'),
                          style: FilledButton.styleFrom(
                            backgroundColor: cs.error,
                            foregroundColor: cs.onError,
                          ),
                          onPressed: _ctr.cancelActiveTurn,
                          icon: DesignThemeIcon.adapt(
                            const Icon(Icons.stop_rounded, size: 18),
                          ),
                          label: const Text('停止'),
                        )
                      : FilledButton.icon(
                          key: const ValueKey('agent_send_btn'),
                          onPressed: () => unawaited(_sendMessage()),
                          icon: DesignThemeIcon.adapt(
                            const Icon(Icons.send_rounded, size: 17),
                          ),
                          label: const Text('发送'),
                        ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  // ==================== Section 1: 渠道与多备用 ====================

  Widget _buildChannelsTab({required bool isDesktop}) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    return Obx(() {
      final channels = _ctr.channels.toList();
      final policy = _ctr.routingPolicy.value;
      final primary = policy.primaryRoute;
      final fallbacks = policy.fallbackRoutes;

      return ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Wrap(
            spacing: 10,
            runSpacing: 8,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '模型路由与多渠道自动故障转移',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: cs.onSurface,
                    ),
                  ),
                  Text(
                    '主用模型失败、限流或 Key 耗尽时，按流水线顺序自动无缝切换至备用模型。',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: cs.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  OutlinedButton.icon(
                    onPressed: _testingAllChannels
                        ? null
                        : () => _testAllChannels(channels),
                    icon: _testingAllChannels
                        ? const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : DesignThemeIcon.adapt(
                            const Icon(Icons.network_check_rounded, size: 17),
                          ),
                    label: const Text('探测全部渠道'),
                  ),
                  OutlinedButton.icon(
                    onPressed: _showQuickApiKeyDialog,
                    icon: DesignThemeIcon.adapt(
                      const Icon(Icons.vpn_key_outlined, size: 17),
                    ),
                    label: const Text('一键填 Key'),
                  ),
                  FilledButton.icon(
                    onPressed: () => _openChannelEditor(null),
                    icon: const DesignThemeIcon(
                      role: AppIconRole.add,
                      icon: Icons.add_rounded,
                      size: 18,
                    ),
                    label: const Text('添加新渠道'),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 14),
          Card(
            color: AppDesign.of(context).cardColor,
            elevation: 0,
            shape: AppDesign.of(context).cardShape(),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          DesignThemeIcon.adapt(
                            Icon(
                              Icons.alt_route_rounded,
                              size: 18,
                              color: cs.primary,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Flexible(
                            child: Text(
                              '容灾降级流水线 (Failover)',
                              style: theme.textTheme.titleSmall?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ),
                      TextButton.icon(
                        onPressed: () =>
                            _addFallbackRouteDialog(channels, policy),
                        icon: const DesignThemeIcon(
                          role: AppIconRole.link,
                          icon: Icons.add_link_rounded,
                          size: 16,
                        ),
                        label: const Text('追加备用节点'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      _buildRouteNodePill(
                        badge: '主力',
                        target: primary,
                        isPrimary: true,
                        cs: cs,
                        theme: theme,
                      ),
                      for (int i = 0; i < fallbacks.length; i++) ...[
                        DesignThemeIcon.adapt(
                          Icon(
                            Icons.arrow_forward_rounded,
                            size: 16,
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                        _buildRouteNodePill(
                          badge: '备用 #${i + 1}',
                          target: fallbacks[i],
                          isPrimary: false,
                          cs: cs,
                          theme: theme,
                          onMoveUp: i > 0
                              ? () {
                                  final next = List<AgentRouteTarget>.from(
                                    fallbacks,
                                  );
                                  final tmp = next[i - 1];
                                  next[i - 1] = next[i];
                                  next[i] = tmp;
                                  _ctr.updateRoutingPolicy(
                                    policy.copyWith(fallbackRoutes: next),
                                  );
                                }
                              : null,
                          onDelete: () {
                            final next = List<AgentRouteTarget>.from(fallbacks)
                              ..removeAt(i);
                            _ctr.updateRoutingPolicy(
                              policy.copyWith(fallbackRoutes: next),
                            );
                          },
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 12,
                    runSpacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      _buildRoleRoutePicker(
                        label: '子代理快模型',
                        current: policy.subagentDefaultRoute,
                        channels: channels,
                        onSelected: (t) => _ctr.updateRoutingPolicy(
                          t == null
                              ? policy.copyWith(clearSubagentDefault: true)
                              : policy.copyWith(subagentDefaultRoute: t),
                        ),
                      ),
                      _buildRoleRoutePicker(
                        label: '视觉抽帧兜底',
                        current: policy.visionFallbackRoute,
                        channels: channels,
                        onSelected: (t) => _ctr.updateRoutingPolicy(
                          t == null
                              ? policy.copyWith(clearVisionFallback: true)
                              : policy.copyWith(visionFallbackRoute: t),
                        ),
                      ),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            '单节点重试:',
                            style: theme.textTheme.labelMedium,
                          ),
                          const SizedBox(width: 6),
                          DropdownButton<int>(
                            value: policy.maxRetriesPerRoute.clamp(0, 4),
                            items: const [0, 1, 2, 3, 4]
                                .map(
                                  (v) => DropdownMenuItem(
                                    value: v,
                                    child: Text('$v 次'),
                                  ),
                                )
                                .toList(),
                            onChanged: (v) {
                              if (v == null) return;
                              _ctr.updateRoutingPolicy(
                                policy.copyWith(maxRetriesPerRoute: v),
                              );
                            },
                          ),
                        ],
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),
          LayoutBuilder(
            builder: (_, c) {
              final twoCols = isDesktop && c.maxWidth >= 820;
              final cardWidth = twoCols ? (c.maxWidth - 12) / 2 : c.maxWidth;
              return Wrap(
                spacing: 12,
                runSpacing: 12,
                children: channels
                    .map(
                      (ch) => SizedBox(
                        width: cardWidth,
                        child: _buildChannelCard(ch, policy, theme, cs),
                      ),
                    )
                    .toList(),
              );
            },
          ),
        ],
      );
    });
  }

  Widget _buildRouteNodePill({
    required String badge,
    required AgentRouteTarget? target,
    required bool isPrimary,
    required ColorScheme cs,
    required ThemeData theme,
    VoidCallback? onMoveUp,
    VoidCallback? onDelete,
  }) {
    final text = target == null
        ? '未配置'
        : '${_channelDisplayName(target.channelId)} · ${target.modelId}';
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: isPrimary ? cs.primaryContainer : cs.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: (isPrimary ? cs.primary : cs.outlineVariant).withValues(
            alpha: 0.45,
          ),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
            decoration: BoxDecoration(
              color: isPrimary ? cs.primary : cs.secondaryContainer,
              borderRadius: BorderRadius.circular(5),
            ),
            child: Text(
              badge,
              style: theme.textTheme.labelSmall?.copyWith(
                color: isPrimary ? cs.onPrimary : cs.onSecondaryContainer,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.labelMedium?.copyWith(
                color: isPrimary ? cs.onPrimaryContainer : cs.onSurface,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          if (onMoveUp != null)
            IconButton(
              visualDensity: VisualDensity.compact,
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(minWidth: 24, minHeight: 24),
              iconSize: 15,
              tooltip: '前移优先级',
              onPressed: onMoveUp,
              icon: DesignThemeIcon.adapt(
                const Icon(Icons.arrow_upward_rounded),
              ),
            ),
          if (onDelete != null)
            IconButton(
              visualDensity: VisualDensity.compact,
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(minWidth: 24, minHeight: 24),
              iconSize: 15,
              tooltip: '移除备用',
              onPressed: onDelete,
              icon: const DesignThemeIcon(
                role: AppIconRole.close,
                icon: Icons.close_rounded,
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildRoleRoutePicker({
    required String label,
    required AgentRouteTarget? current,
    required List<AgentChannel> channels,
    required ValueChanged<AgentRouteTarget?> onSelected,
  }) {
    final allTargets = <AgentRouteTarget>[];
    for (final c in channels.where((e) => e.enabled)) {
      for (final m in c.models) {
        allTargets.add(AgentRouteTarget(channelId: c.id, modelId: m.modelId));
      }
    }
    return Wrap(
      spacing: 8,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text('$label:', style: const TextStyle(fontSize: 12)),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 240),
          child: DropdownButton<String>(
            isExpanded: true,
            value:
                current != null &&
                    allTargets.any((e) => e.routeKey == current.routeKey)
                ? current.routeKey
                : '__auto__',
            items: [
              const DropdownMenuItem(value: '__auto__', child: Text('跟随主力')),
              ...allTargets.map(
                (t) => DropdownMenuItem(
                  value: t.routeKey,
                  child: Text(
                    '${_channelDisplayName(t.channelId)} · ${t.modelId}',
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
            ],
            onChanged: (key) {
              if (key == null || key == '__auto__') {
                onSelected(null);
                return;
              }
              final matched = allTargets.firstWhereOrNull(
                (t) => t.routeKey == key,
              );
              onSelected(matched);
            },
          ),
        ),
      ],
    );
  }

  Widget _buildChannelCard(
    AgentChannel ch,
    AgentRoutingPolicy policy,
    ThemeData theme,
    ColorScheme cs,
  ) {
    final missingKey = ch.kind != AgentChannelKind.agyAcp && ch.apiKeys.isEmpty;
    final probeInfo = _channelProbeStatus[ch.id];

    final tokens = AppDesign.of(context);
    return Card(
      color: tokens.cardColor,
      elevation: 0,
      shape: tokens.cardShape(
        borderColor: missingKey && ch.enabled
            ? Colors.orange.withValues(alpha: 0.65)
            : null,
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                DesignSwitch(
                  value: ch.enabled,
                  onChanged: (v) => _ctr.upsertChannel(ch.copyWith(enabled: v)),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        ch.name,
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        '${ch.kind.label} · ${ch.baseUrl.isEmpty ? '本地进程' : ch.baseUrl}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: missingKey
                        ? Colors.orange.withValues(alpha: 0.16)
                        : cs.secondaryContainer,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    ch.kind == AgentChannelKind.agyAcp
                        ? '本地认证'
                        : (missingKey
                              ? '未填 Key'
                              : '${ch.apiKeys.length} 个 Key'),
                    style: theme.textTheme.labelSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: missingKey
                          ? Colors.orange.shade800
                          : cs.onSecondaryContainer,
                    ),
                  ),
                ),
              ],
            ),
            if (probeInfo != null) ...[
              const SizedBox(height: 6),
              Text(
                probeInfo,
                style: theme.textTheme.bodySmall?.copyWith(color: cs.primary),
              ),
            ],
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: ch.models.map((m) {
                final isPrimary =
                    policy.primaryRoute?.channelId == ch.id &&
                    policy.primaryRoute?.modelId == m.modelId;
                return DesignChoiceChip(
                  selected: isPrimary,
                  label: Text(
                    '${m.modelId}${m.supportsVision ? ' ·视' : ''}${m.supportsVideo ? ' ·影' : ''}',
                  ),
                  onSelected: (_) {
                    _ctr.setPrimaryRoute(
                      AgentRouteTarget(channelId: ch.id, modelId: m.modelId),
                    );
                    SmartDialog.showToast('已设为当前主力模型：${m.modelId}');
                  },
                );
              }).toList(),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                TextButton.icon(
                  onPressed: () => _probeSingleChannel(ch),
                  icon: DesignThemeIcon.adapt(
                    const Icon(Icons.bolt_rounded, size: 16),
                  ),
                  label: const Text('测试 & 拉取模型'),
                ),
                TextButton.icon(
                  onPressed: () => _openChannelEditor(ch),
                  icon: const DesignThemeIcon(
                    role: AppIconRole.edit,
                    icon: Icons.edit_outlined,
                    size: 16,
                  ),
                  label: const Text('编辑'),
                ),
                const Spacer(),
                IconButton(
                  tooltip: '删除渠道',
                  onPressed: () => _ctr.deleteChannel(ch.id),
                  icon: DesignThemeIcon(
                    role: AppIconRole.delete,
                    icon: Icons.delete_outline_rounded,
                    color: cs.error,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _probeSingleChannel(AgentChannel ch) async {
    setState(() => _channelProbeStatus[ch.id] = '正在探测连通性与可用模型...');
    final res = await _ctr.providerClient.testChannelAndFetchModels(ch);
    if (res.ok && res.models.isNotEmpty) {
      final merged = <String, AgentModelProfile>{
        for (final m in ch.models) m.modelId: m,
      };
      for (final m in res.models) {
        merged.putIfAbsent(m.modelId, () => m);
      }
      _ctr.upsertChannel(ch.copyWith(models: merged.values.toList()));
    }
    if (mounted) {
      setState(() => _channelProbeStatus[ch.id] = res.detail);
    }
  }

  Future<void> _testAllChannels(List<AgentChannel> channels) async {
    setState(() => _testingAllChannels = true);
    try {
      for (final ch in channels.where((e) => e.enabled)) {
        await _probeSingleChannel(ch);
      }
      SmartDialog.showToast('全部启用渠道探测完成');
    } finally {
      if (mounted) setState(() => _testingAllChannels = false);
    }
  }

  Future<void> _openChannelEditor(AgentChannel? existing) async {
    final res = await ChannelEditorDialog.show(
      context,
      controller: _ctr,
      existing: existing,
    );
    if (res != null) {
      _ctr.upsertChannel(res);
      SmartDialog.showToast('渠道 "${res.name}" 已保存');
    }
  }

  Future<void> _addFallbackRouteDialog(
    List<AgentChannel> channels,
    AgentRoutingPolicy policy,
  ) async {
    final choices = <AgentRouteTarget>[];
    for (final ch in channels.where((c) => c.enabled)) {
      for (final m in ch.models) {
        final t = AgentRouteTarget(channelId: ch.id, modelId: m.modelId);
        if (policy.primaryRoute != t && !policy.fallbackRoutes.contains(t)) {
          choices.add(t);
        }
      }
    }
    if (choices.isEmpty) {
      SmartDialog.showToast('没有可追加的备用模型节点');
      return;
    }
    final picked = await showDesignDialog<AgentRouteTarget>(
      context: context,
      builder: (ctx) => DesignAlertDialog(
        title: const Text('选择要追加到故障转移链的模型'),
        contentPadding: const EdgeInsets.symmetric(vertical: 8),
        content: SizedBox(
          width: math.min(
            420.0,
            math.max(240.0, MediaQuery.sizeOf(ctx).width - 56),
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: choices
                  .map(
                    (t) => ListTile(
                      title: Text(
                        '${_channelDisplayName(t.channelId)} · ${t.modelId}',
                      ),
                      onTap: () => Navigator.of(ctx).pop(t),
                    ),
                  )
                  .toList(),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('取消'),
          ),
        ],
      ),
    );
    if (picked != null) {
      _ctr.updateRoutingPolicy(
        policy.copyWith(fallbackRoutes: [...policy.fallbackRoutes, picked]),
      );
    }
  }

  // ==================== Section 2: 自主接管 / 心跳 / 并发 ====================

  Widget _buildAutonomousTab({required bool isDesktop}) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    return Obx(() {
      _syncAutonomousTextFields();
      final cfg = _ctr.autonomousConfig.value;
      final remaining = _ctr.nextHeartbeatRemainingSec;
      final usedWrites = _ctr.hourlyWritesUsed;
      final processed = _ctr.processedEventCount;
      final burst = _ctr.activeBurstSnapshot.value;
      final cronTasks = _ctr.scheduledTasks.toList();
      final logs = _ctr.auditLogs.where((e) {
        if (_auditFilter == 'all') return true;
        return e.category == _auditFilter;
      }).toList();

      return ListView(
        padding: const EdgeInsets.all(16),
        children: [
          LayoutBuilder(
            builder: (_, c) {
              final tileWidth = isDesktop && c.maxWidth >= 820
                  ? (c.maxWidth - 30) / 4
                  : (c.maxWidth - 10) / 2;
              return Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  _buildKpiTile(
                    width: tileWidth,
                    icon: Icons.bolt_rounded,
                    label: '当前自主模式',
                    value: cfg.enabled ? '全权自主中' : '仅人工协作',
                    highlight: cfg.enabled,
                    cs: cs,
                    theme: theme,
                  ),
                  _buildKpiTile(
                    width: tileWidth,
                    icon: Icons.favorite_border_rounded,
                    label: '心跳巡检引擎',
                    value: cfg.heartbeatEnabled
                        ? '每 ${cfg.heartbeatIntervalSeconds}s · 剩余 ${remaining ?? cfg.heartbeatIntervalSeconds}s'
                        : '已暂停',
                    highlight: cfg.heartbeatEnabled,
                    cs: cs,
                    theme: theme,
                  ),
                  _buildKpiTile(
                    width: tileWidth,
                    icon: Icons.speed_rounded,
                    label: '本小时写配额',
                    value: '$usedWrites / ${cfg.maxActionsPerHour}',
                    highlight: false,
                    cs: cs,
                    theme: theme,
                  ),
                  _buildKpiTile(
                    width: tileWidth,
                    icon: Icons.verified_user_outlined,
                    label: '防重账本累计',
                    value: '$processed 条记录',
                    highlight: false,
                    cs: cs,
                    theme: theme,
                  ),
                ],
              );
            },
          ),
          const SizedBox(height: 14),
          Card(
            color: AppDesign.of(context).cardColor,
            elevation: 0,
            shape: AppDesign.of(context).cardShape(),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  DesignSwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text(
                      '开启 B 站账号完整自主接管模式',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                    subtitle: const Text(
                      '允许 Agent 自主决定评论、点赞、投币、转发、发动态、回复私信、关注以及创作运营操作。',
                    ),
                    value: cfg.enabled,
                    onChanged: (v) => _ctr.updateAutonomousConfig(
                      cfg.copyWith(enabled: v),
                    ),
                  ),
                  const SizedBox(height: 8),
                  DesignSegmented<TakeoverSafetyMode>(
                    compact: true,
                    value: cfg.safetyMode,
                    onChanged: (v) => _ctr.updateAutonomousConfig(
                      cfg.copyWith(safetyMode: v),
                    ),
                    options: TakeoverSafetyMode.values
                        .map(
                          (m) => DesignSegmentedOption(
                            value: m,
                            label: m.label,
                          ),
                        )
                        .toList(),
                  ),
                  const SizedBox(height: 12),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Text(
                        '自主能动性档位:',
                        style: TextStyle(fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: 8),
                      DesignSegmented<int>(
                        compact: true,
                        value: cfg.autonomyInitiative,
                        onChanged: (v) => _ctr.updateAutonomousConfig(
                          cfg.copyWith(autonomyInitiative: v),
                        ),
                        options: const [
                          DesignSegmentedOption(value: 1, label: '1 稳健'),
                          DesignSegmentedOption(value: 2, label: '2 均衡'),
                          DesignSegmentedOption(value: 3, label: '3 自主'),
                        ],
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  DesignSwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    secondary: DesignThemeIcon.adapt(
                      Icon(
                        Icons.science_outlined,
                        color: cfg.sandboxDryRun
                            ? Colors.amber.shade700
                            : cs.primary,
                      ),
                    ),
                    title: const Text(
                      '沙箱模拟演练模式 (Sandbox Dry-Run)',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                    subtitle: const Text(
                      '安全测试自主策略：写工具全部拦截进「工作区与沙箱」待审批列表，人工确认后执行。',
                    ),
                    value: cfg.sandboxDryRun,
                    onChanged: (v) => _ctr.updateAutonomousConfig(
                      cfg.copyWith(sandboxDryRun: v),
                    ),
                  ),
                  const Divider(height: 16),
                  DesignSwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    secondary: DesignThemeIcon.adapt(
                      const Icon(Icons.rate_review_outlined, size: 20),
                    ),
                    title: const Text('心跳冲浪允许主动发表主评论'),
                    subtitle: const Text(
                      '默认关闭：防止后台定时巡检擅自在推荐或他人视频下发评论（不影响你在对话中明确指令发评）。',
                    ),
                    value: cfg.heartbeatAllowSurfComment,
                    onChanged: (v) => _ctr.updateAutonomousConfig(
                      cfg.copyWith(heartbeatAllowSurfComment: v),
                    ),
                  ),
                  DesignSwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    secondary: DesignThemeIcon.adapt(
                      const Icon(Icons.forum_outlined, size: 20),
                    ),
                    title: const Text('允许自动回复第三方视频楼中楼'),
                    subtitle: const Text(
                      '默认关闭：收件箱收到他人视频下对你的回复时，后台心跳与并发池不会替你在别人楼层擅自接话。',
                    ),
                    value: cfg.heartbeatAllowThirdPartyReply,
                    onChanged: (v) => _ctr.updateAutonomousConfig(
                      cfg.copyWith(heartbeatAllowThirdPartyReply: v),
                    ),
                  ),
                  DesignSwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    secondary: DesignThemeIcon.adapt(
                      const Icon(Icons.campaign_outlined, size: 20),
                    ),
                    title: const Text('心跳巡检允许主动发布动态'),
                    subtitle: const Text(
                      '默认关闭：防止后台心跳自动向动态广场发送或转发公开动态。',
                    ),
                    value: cfg.heartbeatAllowPublishDynamic,
                    onChanged: (v) => _ctr.updateAutonomousConfig(
                      cfg.copyWith(heartbeatAllowPublishDynamic: v),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _personaCtr,
                    maxLines: 3,
                    decoration: const InputDecoration(
                      labelText: '自主接管人格人设 (Persona Prompt)',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          '写间隔冷却: ${cfg.minWriteGapSeconds}s | 每小时上限: ${cfg.maxActionsPerHour} 次 | 自动压缩阈值: ${(cfg.compactionThreshold * 100).round()}%',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                      ),
                      FilledButton.tonal(
                        onPressed: () {
                          _ctr.updateAutonomousConfig(
                            cfg.copyWith(
                              personaPrompt: _personaCtr.text.trim(),
                              heartbeatChecklist: _checklistCtr.text.trim(),
                            ),
                          );
                          SmartDialog.showToast('人设与心跳巡检策略已保存');
                        },
                        child: const Text('保存人设与清单'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Card(
            color: AppDesign.of(context).cardColor,
            elevation: 0,
            shape: AppDesign.of(context).cardShape(),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  DesignSwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text(
                      '定时心跳后台巡检 (Heartbeat)',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                    subtitle: const Text(
                      '按周期自动唤醒 Agent 读取实时客户端状态、未读互动与热门趋势，并严格受护栏与账本保护。',
                    ),
                    value: cfg.heartbeatEnabled,
                    onChanged: (v) => _ctr.updateAutonomousConfig(
                      cfg.copyWith(heartbeatEnabled: v),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      const Text('唤醒间隔:'),
                      for (final sec in const [60, 180, 300, 900, 1800])
                        DesignChoiceChip(
                          selected: cfg.heartbeatIntervalSeconds == sec,
                          label: Text(sec < 60 ? '${sec}s' : '${sec ~/ 60}分钟'),
                          onSelected: (_) => _ctr.updateAutonomousConfig(
                            cfg.copyWith(heartbeatIntervalSeconds: sec),
                          ),
                        ),
                      FilledButton.tonalIcon(
                        onPressed: () =>
                            unawaited(_ctr.triggerHeartbeat(reason: '手动测试心跳')),
                        icon: DesignThemeIcon.adapt(
                          const Icon(Icons.play_arrow_rounded, size: 18),
                        ),
                        label: const Text('立即执行一次心跳'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _checklistCtr,
                    maxLines: 3,
                    decoration: const InputDecoration(
                      labelText: '心跳巡检清单 (Heartbeat Checklist)',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Card(
            color: AppDesign.of(context).cardColor,
            elevation: 0,
            shape: AppDesign.of(context).cardShape(),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: double.infinity,
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            DesignThemeIcon.adapt(
                              Icon(
                                Icons.groups_2_outlined,
                                size: 18,
                                color: cs.primary,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Flexible(
                              child: Text(
                                '多线程分片并发回复池 (Burst Worker)',
                                style: theme.textTheme.titleSmall?.copyWith(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ],
                        ),
                        FilledButton.icon(
                          onPressed: burst?.running == true
                              ? null
                              : () => unawaited(
                                  _ctr.runBurstReplyNow(
                                    sources: const ['reply', 'at', 'dm'],
                                    concurrency: cfg.burstConcurrency,
                                  ),
                                ),
                          icon: DesignThemeIcon.adapt(
                            const Icon(Icons.bolt_rounded, size: 17),
                          ),
                          label: Text(
                            burst?.running == true
                                ? '并发处理中...'
                                : '立即并发回复未读 (${cfg.burstConcurrency} 线程)',
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Text('并发线程数: ${cfg.burstConcurrency}'),
                      Expanded(
                        child: Slider(
                          value: cfg.burstConcurrency.toDouble(),
                          min: 1,
                          max: 8,
                          divisions: 7,
                          onChanged: (v) => _ctr.updateAutonomousConfig(
                            cfg.copyWith(burstConcurrency: v.round()),
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (burst != null) ...[
                    LinearProgressIndicator(
                      value: burst.totalShards > 0
                          ? burst.completedShards / burst.totalShards
                          : 0,
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '最近任务：分片 ${burst.completedShards}/${burst.totalShards} · 已回复 ${burst.repliedCount} · 跳过 ${burst.skippedCount} · 失败 ${burst.failedCount}',
                      style: theme.textTheme.bodySmall,
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Card(
            color: AppDesign.of(context).cardColor,
            elevation: 0,
            shape: AppDesign.of(context).cardShape(),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      DesignThemeIcon.adapt(
                        Icon(
                          Icons.schedule_rounded,
                          size: 18,
                          color: cs.primary,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          '定时自动化任务 (Cron · ${cronTasks.length})',
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      FilledButton.tonalIcon(
                        onPressed: _showCreateCronDialog,
                        icon: const DesignThemeIcon(
                          role: AppIconRole.add,
                          icon: Icons.add_rounded,
                          size: 17,
                        ),
                        label: const Text('新建定时任务'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '按设定分钟周期后台自动唤醒 Agent 执行巡检、日报生成或追番检查（也可直接让对话里的 Agent 通过 schedule_agent_task 创建）。',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: cs.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 8),
                  if (cronTasks.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      child: Center(
                        child: Text(
                          '暂无定时自动化任务',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                      ),
                    )
                  else
                    ...cronTasks.map((t) {
                      final lastRun =
                          (t.lastRunAtMs != null && t.lastRunAtMs! > 0)
                          ? DateTime.fromMillisecondsSinceEpoch(t.lastRunAtMs!)
                                .toString()
                                .substring(0, 16)
                          : '尚未运行';
                      final summaryText = t.lastResultSummary?.trim() ?? '';
                      return Container(
                        margin: const EdgeInsets.only(top: 8),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: cs.surface,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: cs.outlineVariant.withValues(alpha: 0.4),
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text(
                              '${t.name} · 每 ${t.intervalMinutes} 分钟 · 已运行 ${t.runCount} 次${t.allowWrite ? ' · 可写' : ' · 只读'}',
                              style: theme.textTheme.bodyMedium?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              t.prompt,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: cs.onSurfaceVariant,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '上次执行: $lastRun${summaryText.isNotEmpty ? ' · $summaryText' : ''}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: cs.onSurfaceVariant,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.end,
                              children: [
                                IconButton(
                                  tooltip: '立即运行一次',
                                  onPressed: () {
                                    SmartDialog.showToast(
                                      '正在后台执行「${t.name}」...',
                                    );
                                    unawaited(
                                      _ctr.runScheduledTaskNow(t.id).then((
                                        res,
                                      ) {
                                        SmartDialog.showToast(
                                          res.length > 50
                                              ? '${res.substring(0, 50)}...'
                                              : res,
                                        );
                                      }),
                                    );
                                  },
                                  icon: DesignThemeIcon.adapt(
                                    const Icon(Icons.play_arrow_rounded),
                                  ),
                                ),
                                DesignSwitch(
                                  value: t.enabled,
                                  onChanged: (v) => unawaited(
                                    _ctr.toggleScheduledTask(t.id, v),
                                  ),
                                ),
                                IconButton(
                                  tooltip: '删除任务',
                                  onPressed: () =>
                                      unawaited(_ctr.deleteScheduledTask(t.id)),
                                  icon: DesignThemeIcon(
                                    role: AppIconRole.delete,
                                    icon: Icons.delete_outline_rounded,
                                    color: cs.error,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      );
                    }),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Card(
            color: AppDesign.of(context).cardColor,
            elevation: 0,
            shape: AppDesign.of(context).cardShape(),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: double.infinity,
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          '实时行动与审计日志 (${logs.length})',
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(
                            children:
                                const [
                                  ('all', '全部'),
                                  ('autonomous', '自主写'),
                                  ('heartbeat', '心跳'),
                                  ('failover', '容灾'),
                                  ('tool', '工具'),
                                ].map((pair) {
                                  return Padding(
                                    padding: const EdgeInsets.only(right: 4),
                                    child: DesignChoiceChip(
                                      selected: _auditFilter == pair.$1,
                                      label: Text(pair.$2),
                                      onSelected: (_) => setState(
                                        () => _auditFilter = pair.$1,
                                      ),
                                    ),
                                  );
                                }).toList(),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                  if (logs.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      child: Center(
                        child: Text(
                          '暂无符合筛选条件的执行日志',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                      ),
                    )
                  else
                    ...logs
                        .take(25)
                        .map(
                          (log) => ListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            leading: DesignThemeIcon.adapt(
                              Icon(
                                log.success
                                    ? Icons.check_circle_outline_rounded
                                    : Icons.error_outline_rounded,
                                size: 18,
                                color: log.success ? Colors.green : cs.error,
                              ),
                            ),
                            title: Text(
                              '[${log.category}] ${log.action} · ${log.summary}',
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodySmall,
                            ),
                            subtitle: Text(
                              DateTime.fromMillisecondsSinceEpoch(
                                log.timestampMs,
                              ).toString().substring(0, 19),
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: cs.onSurfaceVariant,
                              ),
                            ),
                          ),
                        ),
                ],
              ),
            ),
          ),
        ],
      );
    });
  }

  Future<void> _showCreateCronDialog() async {
    final nameCtr = TextEditingController();
    final promptCtr = TextEditingController();
    final intervalCtr = TextEditingController(text: '60');
    var allowWrite = false;
    await showDesignDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) => DesignAlertDialog(
          title: const Text('新建定时自动化任务 (Cron)'),
          content: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: math.min(
                420.0,
                math.max(240.0, MediaQuery.sizeOf(ctx).width - 56),
              ),
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: nameCtr,
                    decoration: const InputDecoration(
                      labelText: '任务名称',
                      hintText: '如：每日早报生成',
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: intervalCtr,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: '执行周期 (分钟，最少 5)',
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: promptCtr,
                    minLines: 2,
                    maxLines: 4,
                    decoration: const InputDecoration(
                      labelText: '到点执行指令 Prompt',
                      hintText: '如：拉取我追的番剧和热门榜单，生成今日摘要写入 workspace://daily.md',
                    ),
                  ),
                  const SizedBox(height: 8),
                  DesignSwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    title: const Text('允许执行写操作 / 文件保存'),
                    value: allowWrite,
                    onChanged: (v) => setDlgState(() => allowWrite = v),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () {
                final n = nameCtr.text.trim();
                final p = promptCtr.text.trim();
                if (n.isEmpty || p.isEmpty) return;
                final mins = int.tryParse(intervalCtr.text.trim()) ?? 60;
                Navigator.of(ctx).pop();
                unawaited(
                  _ctr.createScheduledTask(
                    name: n,
                    prompt: p,
                    intervalMinutes: mins,
                    allowWrite: allowWrite,
                  ),
                );
              },
              child: const Text('创建并启用'),
            ),
          ],
        ),
      ),
    );
    nameCtr.dispose();
    promptCtr.dispose();
    intervalCtr.dispose();
  }

  Widget _buildKpiTile({
    required double width,
    required IconData icon,
    required String label,
    required String value,
    required bool highlight,
    required ColorScheme cs,
    required ThemeData theme,
  }) {
    return Container(
      width: width,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: highlight ? cs.primaryContainer : cs.surfaceContainerLow,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: highlight
              ? cs.primary.withValues(alpha: 0.35)
              : cs.outlineVariant.withValues(alpha: 0.45),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              DesignThemeIcon.adapt(
                Icon(
                  icon,
                  size: 16,
                  color: highlight ? cs.onPrimaryContainer : cs.primary,
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: highlight
                        ? cs.onPrimaryContainer.withValues(alpha: 0.85)
                        : cs.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w700,
              color: highlight ? cs.onPrimaryContainer : cs.onSurface,
            ),
          ),
        ],
      ),
    );
  }

  // ==================== Section 3: Skills / MCP / 记忆 ====================

  Widget _buildExtensionsTab() {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    return Obx(() {
      _ctr.skillsVersion.value;
      _ctr.mcpVersion.value;
      final skills = _ctr.skillRegistry.skills;
      final mcps = _ctr.mcpServers;
      final query = _memorySearchCtr.text.trim().toLowerCase();
      final memories = _ctr.memoryEntries.where((m) {
        if (query.isEmpty) return true;
        return m.key.toLowerCase().contains(query) ||
            m.value.toLowerCase().contains(query) ||
            m.tags.any((t) => t.toLowerCase().contains(query));
      }).toList();

      return ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 6,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                'Agent Skills (${skills.length})',
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  OutlinedButton.icon(
                    onPressed: () async {
                      await _ctr.skillRegistry.reload();
                      _ctr.skillsVersion.value++;
                      SmartDialog.showToast('已重新加载 ${skills.length} 个 Skill');
                    },
                    icon: const DesignThemeIcon(
                      role: AppIconRole.refresh,
                      icon: Icons.refresh_rounded,
                      size: 16,
                    ),
                    label: const Text('热重载'),
                  ),
                  const SizedBox(width: 8),
                  FilledButton.tonalIcon(
                    onPressed: _createCustomSkillDialog,
                    icon: const DesignThemeIcon(
                      role: AppIconRole.add,
                      icon: Icons.add_rounded,
                      size: 17,
                    ),
                    label: const Text('新建 Skill'),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 8),
          ...skills.map(
            (s) => Card(
              color: AppDesign.of(context).cardColor,
              elevation: 0,
              margin: const EdgeInsets.only(bottom: 8),
              shape: AppDesign.of(context).cardShape(),
              child: ExpansionTile(
                leading: DesignThemeIcon.adapt(
                  Icon(
                    Icons.auto_stories_outlined,
                    color: cs.primary,
                  ),
                ),
                title: Row(
                  children: [
                    Flexible(
                      child: Text(
                        s.name,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: AppDesign.of(context).elevatedFillColor,
                        borderRadius: BorderRadius.circular(
                          AppDesign.of(context).isMaterial
                              ? 8
                              : AppDesign.of(context).cardRadius,
                        ),
                        border: Border.all(
                          color: AppDesign.of(context).hairlineColor,
                        ),
                      ),
                      child: Text(
                        s.source == 'builtin' ? '内置' : '用户',
                        style: theme.textTheme.labelSmall,
                      ),
                    ),
                  ],
                ),
                subtitle: Text(
                  s.description,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                children: [
                  AgentMarkdownView(data: s.content),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                'MCP 外部服务 (${mcps.length})',
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  OutlinedButton.icon(
                    onPressed: _ctr.reconnectAllMcp,
                    icon: DesignThemeIcon.adapt(
                      const Icon(Icons.sync_rounded, size: 16),
                    ),
                    label: const Text('全部重连'),
                  ),
                  const SizedBox(width: 8),
                  FilledButton.tonalIcon(
                    onPressed: _addMcpServerDialog,
                    icon: const DesignThemeIcon(
                      role: AppIconRole.add,
                      icon: Icons.add_rounded,
                      size: 17,
                    ),
                    label: const Text('添加 MCP'),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (mcps.isEmpty)
            Card(
              color: AppDesign.of(context).cardColor,
              elevation: 0,
              shape: AppDesign.of(context).cardShape(),
              child: const Padding(
                padding: EdgeInsets.all(14),
                child: Text(
                  '尚未添加外部 MCP Server。支持桌面本地 Stdio、SSE 与 StreamableHTTP 协议扩展任意外部工具。',
                ),
              ),
            )
          else
            ...mcps.map((srv) {
              final st = _ctr.mcpManager.states[srv.id];
              final tools = st?.tools ?? const [];
              return Card(
                color: AppDesign.of(context).cardColor,
                elevation: 0,
                margin: const EdgeInsets.only(bottom: 8),
                shape: AppDesign.of(context).cardShape(),
                child: ListTile(
                  leading: DesignThemeIcon.adapt(
                    Icon(
                      st?.connected == true
                          ? Icons.link_rounded
                          : Icons.link_off_rounded,
                      color: st?.connected == true ? Colors.green : cs.error,
                    ),
                  ),
                  title: Text(srv.name),
                  subtitle: Text(
                    '${srv.transport.label} · ${st?.statusText ?? '未连接'} · 工具 ${tools.length} 个',
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      DesignSwitch(
                        value: srv.enabled,
                        onChanged: (v) => _ctr.upsertMcpServer(
                          srv.copyWith(enabled: v),
                        ),
                      ),
                      IconButton(
                        onPressed: () => _ctr.deleteMcpServer(srv.id),
                        icon: DesignThemeIcon(
                          role: AppIconRole.delete,
                          icon: Icons.delete_outline,
                          color: cs.error,
                        ),
                      ),
                    ],
                  ),
                ),
              );
            }),
          const SizedBox(height: 16),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            alignment: WrapAlignment.spaceBetween,
            children: [
              Text(
                '长期跨会话记忆 (${memories.length})',
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              FilledButton.tonalIcon(
                onPressed: _addMemoryDialog,
                icon: const DesignThemeIcon(
                  role: AppIconRole.add,
                  icon: Icons.add_rounded,
                  size: 17,
                ),
                label: const Text('新增记忆'),
              ),
            ],
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _memorySearchCtr,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(
              prefixIcon: DesignThemeIcon(
                role: AppIconRole.search,
                icon: Icons.search_rounded,
              ),
              hintText: '搜索记忆关键词或标签...',
              isDense: true,
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 8),
          if (memories.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: Text('暂无长期记忆条目。Agent 在运行中也会自动沉淀账号习惯与核心偏好。'),
            )
          else
            ...memories.map(
              (m) => Card(
                color: AppDesign.of(context).cardColor,
                elevation: 0,
                shape: AppDesign.of(context).cardShape(),
                margin: const EdgeInsets.only(bottom: 6),
                child: ListTile(
                  title: Text(
                    m.key,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  subtitle: Text(
                    '${m.value}${m.tags.isNotEmpty ? '\n标签: ${m.tags.join(', ')}' : ''}',
                  ),
                  trailing: IconButton(
                    icon: const DesignThemeIcon(
                      role: AppIconRole.delete,
                      icon: Icons.delete_outline_rounded,
                    ),
                    onPressed: () {
                      _ctr.memoryStore.delete(m.key);
                      setState(() {});
                    },
                  ),
                ),
              ),
            ),
        ],
      );
    });
  }

  Future<void> _createCustomSkillDialog() async {
    final nameCtr = TextEditingController();
    final descCtr = TextEditingController();
    final bodyCtr = TextEditingController();
    final ok = await showDesignDialog<bool>(
      context: context,
      builder: (ctx) => DesignAlertDialog(
        title: const Text('新建用户 Skill'),
        content: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: math.min(
              480.0,
              math.max(240.0, MediaQuery.sizeOf(ctx).width - 56),
            ),
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nameCtr,
                  decoration: const InputDecoration(
                    labelText: 'Skill 英文标识（如 daily-comment-guard）',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: descCtr,
                  decoration: const InputDecoration(
                    labelText: '简短描述（何时自动触发此 Skill）',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: bodyCtr,
                  maxLines: 5,
                  decoration: const InputDecoration(
                    labelText: 'Markdown 指南正文',
                    border: OutlineInputBorder(),
                  ),
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('保存并加载'),
          ),
        ],
      ),
    );
    if (ok == true && nameCtr.text.trim().isNotEmpty) {
      await _ctr.skillRegistry.saveUserSkill(
        name: nameCtr.text.trim(),
        description: descCtr.text.trim(),
        body: bodyCtr.text.trim(),
      );
      await _ctr.skillRegistry.reload();
      _ctr.skillsVersion.value++;
      SmartDialog.showToast('Skill 已创建并热加载');
    }
    nameCtr.dispose();
    descCtr.dispose();
    bodyCtr.dispose();
  }

  Future<void> _addMcpServerDialog() async {
    McpTransportKind transport = McpTransportKind.streamableHttp;
    final nameCtr = TextEditingController(text: '自定义 MCP');
    final targetCtr = TextEditingController();
    final argsCtr = TextEditingController();

    final ok = await showDesignDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => DesignAlertDialog(
          title: const Text('添加 MCP Server'),
          content: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: math.min(
                460.0,
                math.max(240.0, MediaQuery.sizeOf(ctx).width - 56),
              ),
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: nameCtr,
                    decoration: const InputDecoration(
                      labelText: '服务名称',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 8),
                  DropdownButtonFormField<McpTransportKind>(
                    initialValue: transport,
                    decoration: const InputDecoration(labelText: '传输协议'),
                    items: McpTransportKind.values
                        .map(
                          (e) =>
                              DropdownMenuItem(value: e, child: Text(e.label)),
                        )
                        .toList(),
                    onChanged: (v) {
                      if (v != null) setD(() => transport = v);
                    },
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: targetCtr,
                    decoration: InputDecoration(
                      labelText: transport == McpTransportKind.stdio
                          ? '可执行命令 (如 npx / uvx)'
                          : '服务 URL (https://...)',
                      border: const OutlineInputBorder(),
                    ),
                  ),
                  if (transport == McpTransportKind.stdio) ...[
                    const SizedBox(height: 8),
                    TextField(
                      controller: argsCtr,
                      decoration: const InputDecoration(
                        labelText: '参数（空格分隔）',
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('连接并保存'),
            ),
          ],
        ),
      ),
    );
    if (ok == true && targetCtr.text.trim().isNotEmpty) {
      await _ctr.upsertMcpServer(
        McpServerConfig(
          id: 'mcp_${DateTime.now().millisecondsSinceEpoch}',
          name: nameCtr.text.trim(),
          transport: transport,
          command: transport == McpTransportKind.stdio
              ? targetCtr.text.trim()
              : '',
          args: transport == McpTransportKind.stdio
              ? argsCtr.text
                    .trim()
                    .split(RegExp(r'\s+'))
                    .where((e) => e.isNotEmpty)
                    .toList()
              : const [],
          url: transport == McpTransportKind.stdio ? '' : targetCtr.text.trim(),
        ),
      );
      SmartDialog.showToast('MCP 服务已添加');
    }
    nameCtr.dispose();
    targetCtr.dispose();
    argsCtr.dispose();
  }

  Future<void> _addMemoryDialog() async {
    final keyCtr = TextEditingController();
    final valCtr = TextEditingController();
    final tagsCtr = TextEditingController();
    final ok = await showDesignDialog<bool>(
      context: context,
      builder: (ctx) => DesignAlertDialog(
        title: const Text('新增长期记忆'),
        content: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: math.min(
              440.0,
              math.max(240.0, MediaQuery.sizeOf(ctx).width - 56),
            ),
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: keyCtr,
                  decoration: const InputDecoration(
                    labelText: '记忆键 (Key，如 persona_style)',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: valCtr,
                  maxLines: 3,
                  decoration: const InputDecoration(
                    labelText: '记忆内容',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: tagsCtr,
                  decoration: const InputDecoration(
                    labelText: '标签（逗号分隔，可选）',
                    border: OutlineInputBorder(),
                  ),
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('保存'),
          ),
        ],
      ),
    );
    if (ok == true &&
        keyCtr.text.trim().isNotEmpty &&
        valCtr.text.trim().isNotEmpty) {
      _ctr.memoryStore.write(
        key: keyCtr.text.trim(),
        value: valCtr.text.trim(),
        tags: tagsCtr.text
            .split(RegExp(r'[,，]'))
            .map((e) => e.trim())
            .where((e) => e.isNotEmpty)
            .toList(),
      );
      setState(() {});
      SmartDialog.showToast('已写入长期记忆');
    }
    keyCtr.dispose();
    valCtr.dispose();
    tagsCtr.dispose();
  }
}
