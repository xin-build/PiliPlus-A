import 'dart:convert';

import 'dart:math' as math;

import 'package:PiliPlus/ai_agent/models/agent_models.dart';
import 'package:PiliPlus/ai_agent/runtime/agent_runtime.dart';
import 'package:PiliPlus/utils/app_theme_icons.dart';
import 'package:PiliPlus/utils/design_style.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:material_ui/material_ui.dart';

/// 渠道添加 / 编辑弹窗（支持多 API Key 轮换、多模型能力标记、一键拉取模型与测速）
class ChannelEditorDialog extends StatefulWidget {
  const ChannelEditorDialog({
    super.key,
    required this.controller,
    this.existing,
  });

  final AiAgentController controller;
  final AgentChannel? existing;

  static Future<AgentChannel?> show(
    BuildContext context, {
    required AiAgentController controller,
    AgentChannel? existing,
  }) {
    return showDesignDialog<AgentChannel>(
      context: context,
      builder: (_) =>
          ChannelEditorDialog(controller: controller, existing: existing),
    );
  }

  @override
  State<ChannelEditorDialog> createState() => _ChannelEditorDialogState();
}

class _ChannelPreset {
  final String label;
  final AgentChannelKind kind;
  final String name;
  final String baseUrl;
  final List<AgentModelProfile> models;

  const _ChannelPreset({
    required this.label,
    required this.kind,
    required this.name,
    required this.baseUrl,
    required this.models,
  });
}

const _channelPresets = <_ChannelPreset>[
  _ChannelPreset(
    label: 'OpenAI',
    kind: AgentChannelKind.openaiCompatible,
    name: 'OpenAI 官方',
    baseUrl: 'https://api.openai.com/v1',
    models: [
      AgentModelProfile(
        modelId: 'gpt-4.1',
        displayName: 'GPT-4.1',
        contextWindow: 1000000,
        supportsVision: true,
        supportsTools: true,
      ),
      AgentModelProfile(
        modelId: 'gpt-4o-mini',
        displayName: 'GPT-4o mini',
        contextWindow: 128000,
        supportsVision: true,
        supportsTools: true,
        costTier: 'fast',
      ),
    ],
  ),
  _ChannelPreset(
    label: '通义千问',
    kind: AgentChannelKind.openaiCompatible,
    name: '阿里云百炼 DashScope',
    baseUrl: 'https://dashscope.aliyuncs.com/compatible-mode/v1',
    models: [
      AgentModelProfile(
        modelId: 'qwen-plus',
        displayName: 'Qwen Plus',
        contextWindow: 128000,
        supportsVision: true,
        supportsTools: true,
      ),
      AgentModelProfile(
        modelId: 'qwen-turbo',
        displayName: 'Qwen Turbo',
        contextWindow: 128000,
        supportsVision: false,
        supportsTools: true,
        costTier: 'fast',
      ),
    ],
  ),
  _ChannelPreset(
    label: '智谱 GLM',
    kind: AgentChannelKind.openaiCompatible,
    name: '智谱开放平台 BigModel',
    baseUrl: 'https://open.bigmodel.cn/api/paas/v4',
    models: [
      AgentModelProfile(
        modelId: 'glm-4.5-flash',
        displayName: 'GLM-4.5 Flash',
        contextWindow: 128000,
        supportsVision: true,
        supportsTools: true,
        costTier: 'fast',
      ),
    ],
  ),
  _ChannelPreset(
    label: 'Moonshot Kimi',
    kind: AgentChannelKind.openaiCompatible,
    name: '月之暗面 Kimi',
    baseUrl: 'https://api.moonshot.cn/v1',
    models: [
      AgentModelProfile(
        modelId: 'moonshot-v1-auto',
        displayName: 'Moonshot v1 Auto',
        contextWindow: 128000,
        supportsVision: false,
        supportsTools: true,
      ),
    ],
  ),
  _ChannelPreset(
    label: 'DeepSeek',
    kind: AgentChannelKind.openaiCompatible,
    name: 'DeepSeek 官方',
    baseUrl: 'https://api.deepseek.com/v1',
    models: [
      AgentModelProfile(
        modelId: 'deepseek-chat',
        displayName: 'DeepSeek Chat',
        contextWindow: 128000,
        supportsVision: false,
        supportsTools: true,
      ),
      AgentModelProfile(
        modelId: 'deepseek-reasoner',
        displayName: 'DeepSeek Reasoner',
        contextWindow: 128000,
        supportsVision: false,
        supportsTools: true,
        costTier: 'reasoning',
      ),
    ],
  ),
  _ChannelPreset(
    label: 'Gemini',
    kind: AgentChannelKind.gemini,
    name: 'Google Gemini API',
    baseUrl: 'https://generativelanguage.googleapis.com/v1beta',
    models: [
      AgentModelProfile(
        modelId: 'gemini-2.5-pro',
        displayName: 'Gemini 2.5 Pro',
        contextWindow: 1000000,
        supportsVision: true,
        supportsVideo: true,
        supportsTools: true,
      ),
      AgentModelProfile(
        modelId: 'gemini-2.5-flash',
        displayName: 'Gemini 2.5 Flash',
        contextWindow: 1000000,
        supportsVision: true,
        supportsVideo: true,
        supportsTools: true,
        costTier: 'fast',
      ),
    ],
  ),
  _ChannelPreset(
    label: 'Anthropic',
    kind: AgentChannelKind.anthropic,
    name: 'Anthropic Claude',
    baseUrl: 'https://api.anthropic.com',
    models: [
      AgentModelProfile(
        modelId: 'claude-sonnet-4-5',
        displayName: 'Claude Sonnet 4.5',
        contextWindow: 200000,
        supportsVision: true,
        supportsTools: true,
      ),
    ],
  ),
  _ChannelPreset(
    label: 'Ollama 本地',
    kind: AgentChannelKind.openaiCompatible,
    name: '本地 Ollama',
    baseUrl: 'http://127.0.0.1:11434/v1',
    models: [
      AgentModelProfile(
        modelId: 'qwen2.5:14b',
        displayName: 'Qwen 2.5 14B (本地)',
        contextWindow: 32768,
        supportsVision: false,
        supportsTools: true,
      ),
    ],
  ),
  _ChannelPreset(
    label: 'AGY ACP',
    kind: AgentChannelKind.agyAcp,
    name: 'AGY ACP 本地 CLI',
    baseUrl: '',
    models: [
      AgentModelProfile(
        modelId: 'acp-default',
        displayName: 'AGY ACP 本地代理',
        contextWindow: 200000,
        supportsVision: true,
        supportsVideo: true,
        supportsTools: true,
      ),
    ],
  ),
];

class _ChannelEditorDialogState extends State<ChannelEditorDialog> {
  late AgentChannelKind _kind;
  late TextEditingController _nameCtr;
  late TextEditingController _urlCtr;
  late TextEditingController _keysCtr;
  late TextEditingController _headersCtr;
  late TextEditingController _acpCwdCtr;
  late int _timeoutSec;
  late bool _enabled;
  late bool _skipPerms;
  late List<AgentModelProfile> _models;
  bool _testing = false;
  bool _obscureKeys = true;
  String? _testResult;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _kind = e?.kind ?? AgentChannelKind.openaiCompatible;
    _nameCtr = TextEditingController(text: e?.name ?? '新 AI 渠道');
    _urlCtr = TextEditingController(
      text: e?.baseUrl ?? '',
    );
    _keysCtr = TextEditingController(text: e?.apiKeys.join('\n') ?? '');
    _headersCtr = TextEditingController(
      text: e != null && e.customHeaders.isNotEmpty
          ? jsonEncode(e.customHeaders)
          : '',
    );
    _acpCwdCtr = TextEditingController(text: e?.acpWorkingDir ?? '');
    _timeoutSec = e?.timeoutSeconds ?? 90;
    _enabled = e?.enabled ?? true;
    _skipPerms = e?.acpDangerouslySkipPermissions ?? true;
    _models = List<AgentModelProfile>.from(
      e?.models ??
          const [
            AgentModelProfile(
              modelId: 'gpt-4o-mini',
              displayName: 'GPT-4o mini',
              supportsVision: true,
              supportsTools: true,
            ),
          ],
    );
  }

  void _applyPreset(_ChannelPreset p) {
    setState(() {
      _kind = p.kind;
      _nameCtr.text = p.name;
      _urlCtr.text = p.baseUrl;
      _models = List<AgentModelProfile>.from(p.models);
      if (p.baseUrl.contains('127.0.0.1') && _keysCtr.text.trim().isEmpty) {
        _keysCtr.text = 'ollama';
      }
    });
  }

  @override
  void dispose() {
    _nameCtr.dispose();
    _urlCtr.dispose();
    _keysCtr.dispose();
    _headersCtr.dispose();
    _acpCwdCtr.dispose();
    super.dispose();
  }

  AgentChannel _buildDraftChannel() {
    Map<String, String> headers = const {};
    if (_headersCtr.text.trim().isNotEmpty) {
      try {
        final d = jsonDecode(_headersCtr.text.trim());
        if (d is Map) {
          headers = d.map((k, v) => MapEntry('$k', '$v'));
        }
      } catch (_) {}
    }
    final keys = _keysCtr.text
        .split(RegExp(r'[\r\n,;]+'))
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();

    return AgentChannel(
      id: widget.existing?.id ?? 'ch_${DateTime.now().millisecondsSinceEpoch}',
      name: _nameCtr.text.trim().isEmpty ? '未命名渠道' : _nameCtr.text.trim(),
      kind: _kind,
      baseUrl: _urlCtr.text.trim(),
      apiKeys: keys,
      models: _models,
      customHeaders: headers,
      timeoutSeconds: _timeoutSec,
      enabled: _enabled,
      acpWorkingDir:
          _acpCwdCtr.text.trim().isEmpty ? null : _acpCwdCtr.text.trim(),
      acpDangerouslySkipPermissions: _skipPerms,
    );
  }

  Future<void> _testAndFetch() async {
    setState(() {
      _testing = true;
      _testResult = null;
    });
    final draft = _buildDraftChannel();
    final res = await widget.controller.providerClient.testChannelAndFetchModels(
      draft,
    );
    if (!mounted) return;
    setState(() {
      _testing = false;
      _testResult = res.detail;
      if (res.ok && res.models.isNotEmpty) {
        final existingMap = {for (final m in _models) m.modelId: m};
        for (final m in res.models) {
          existingMap.putIfAbsent(m.modelId, () => m);
        }
        _models = existingMap.values.toList();
      }
    });
  }

  Future<void> _addOrEditModel([int? editIndex]) async {
    final prev = editIndex != null ? _models[editIndex] : null;
    final idCtr = TextEditingController(text: prev?.modelId ?? '');
    final nameCtr = TextEditingController(text: prev?.displayName ?? '');
    final ctxCtr =
        TextEditingController(text: '${prev?.contextWindow ?? 128000}');
    bool vision = prev?.supportsVision ?? true;
    bool video = prev?.supportsVideo ?? false;
    bool tools = prev?.supportsTools ?? true;
    String tier = prev?.costTier ?? 'standard';

    final ok = await showDesignDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => DesignAlertDialog(
          titleIconRole: AppIconRole.sparkle,
          title: Text(prev == null ? '添加模型' : '编辑模型能力'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: idCtr,
                  decoration: const InputDecoration(
                    labelText: '模型 ID (modelId)',
                    hintText: '如 qwen3.7-plus / gemini-2.5-pro / deepseek-v4-flash',
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: nameCtr,
                  decoration: const InputDecoration(labelText: '显示名称（可选）'),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: ctxCtr,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: '上下文窗口大小 (Tokens)'),
                ),
                DesignSwitchListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: const Text('支持视觉图片输入 (Vision)'),
                  value: vision,
                  onChanged: (v) => setS(() => vision = v),
                ),
                DesignSwitchListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: const Text('支持原生视频直传 (Video)'),
                  value: video,
                  onChanged: (v) => setS(() => video = v),
                ),
                DesignSwitchListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: const Text('支持 Tool Calling / 函数调用'),
                  value: tools,
                  onChanged: (v) => setS(() => tools = v),
                ),
                DropdownButtonFormField<String>(
                  initialValue: tier,
                  decoration: const InputDecoration(labelText: '算力定位'),
                  items: const [
                    DropdownMenuItem(value: 'standard', child: Text('主力旗舰 (standard)')),
                    DropdownMenuItem(value: 'fast', child: Text('高并发低耗 (fast)')),
                    DropdownMenuItem(value: 'reasoning', child: Text('深度推理 (reasoning)')),
                  ],
                  onChanged: (v) => setS(() => tier = v ?? 'standard'),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () {
                if (idCtr.text.trim().isEmpty) {
                  SmartDialog.showToast('请输入模型 ID');
                  return;
                }
                Navigator.of(ctx).pop(true);
              },
              child: const Text('确定'),
            ),
          ],
        ),
      ),
    );

    if (ok == true) {
      final profile = AgentModelProfile(
        modelId: idCtr.text.trim(),
        displayName: nameCtr.text.trim(),
        contextWindow: int.tryParse(ctxCtr.text.trim()) ?? 128000,
        supportsVision: vision,
        supportsVideo: video,
        supportsTools: tools,
        costTier: tier,
      );
      setState(() {
        if (editIndex != null) {
          _models[editIndex] = profile;
        } else {
          _models.add(profile);
        }
      });
    }
    idCtr.dispose();
    nameCtr.dispose();
    ctxCtr.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final maxW = math.min(
      560.0,
      math.max(240.0, MediaQuery.sizeOf(context).width - 56),
    );
    return DesignAlertDialog(
      titleIconRole: AppIconRole.sparkle,
      maxWidth: maxW,
      title: Text(widget.existing == null ? '新增 AI 渠道' : '配置 AI 渠道'),
      content: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxW),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '一键预设模板',
                style: theme.textTheme.labelMedium?.copyWith(
                  color: cs.onSurfaceVariant,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 6),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: _channelPresets
                      .map(
                        (p) => Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: DesignActionChip(
                            label: Row(
                              mainAxisSize: MainAxisSize.min,
                              spacing: 5,
                              children: [
                                DesignThemeIcon.adapt(
                                  Icon(
                                    p.kind == AgentChannelKind.agyAcp
                                        ? Icons.terminal_rounded
                                        : Icons.bolt_rounded,
                                    size: 15,
                                  ),
                                ),
                                Text(p.label),
                              ],
                            ),
                            onPressed: () => _applyPreset(p),
                          ),
                        ),
                      )
                      .toList(),
                ),
              ),
              const SizedBox(height: 8),
              DesignSwitchListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: const Text('启用此渠道'),
                value: _enabled,
                onChanged: (v) => setState(() => _enabled = v),
              ),
              DropdownButtonFormField<AgentChannelKind>(
                initialValue: _kind,
                decoration: const InputDecoration(labelText: '协议类型'),
                items: AgentChannelKind.values
                    .map(
                      (k) => DropdownMenuItem(value: k, child: Text(k.label)),
                    )
                    .toList(),
                onChanged: (v) {
                  if (v == null) return;
                  setState(() {
                    _kind = v;
                    if (_kind == AgentChannelKind.anthropic &&
                        _urlCtr.text.contains('openai.com')) {
                      _urlCtr.text = 'https://api.anthropic.com';
                    } else if (_kind == AgentChannelKind.gemini &&
                        _urlCtr.text.contains('openai.com')) {
                      _urlCtr.text =
                          'https://generativelanguage.googleapis.com/v1beta';
                    }
                  });
                },
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _nameCtr,
                decoration: const InputDecoration(labelText: '渠道名称'),
              ),
              if (_kind != AgentChannelKind.agyAcp) ...[
                const SizedBox(height: 8),
                TextField(
                  controller: _urlCtr,
                  decoration: const InputDecoration(
                    labelText: 'API Base URL',
                    hintText: '填写官方 API Base URL，如 https://api.openai.com/v1',
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _keysCtr,
                  obscureText: _obscureKeys,
                  minLines: _obscureKeys ? 1 : 2,
                  maxLines: _obscureKeys ? 1 : 4,
                  decoration: InputDecoration(
                    labelText: 'API Keys（每行一个，支持多 Key 自动 LRU 轮换）',
                    border: const OutlineInputBorder(),
                    suffixIcon: IconButton(
                      tooltip: _obscureKeys ? '显示 Key 以便多行编辑' : '隐藏 Key',
                      icon: DesignThemeIcon.adapt(
                        Icon(
                          _obscureKeys
                              ? Icons.visibility_outlined
                              : Icons.visibility_off_outlined,
                        ),
                      ),
                      onPressed: () =>
                          setState(() => _obscureKeys = !_obscureKeys),
                    ),
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  _obscureKeys
                      ? '当前已遮罩显示；点击右侧眼睛图标可展开多行输入多个备用 Key。'
                      : '每行粘贴一个 API Key，系统将按 LRU 自动轮换并在限流/失效时切换。',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: cs.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _headersCtr,
                  decoration: const InputDecoration(
                    labelText: '自定义请求头 JSON（可选）',
                    hintText: '{"x-custom": "val"}',
                  ),
                ),
              ] else ...[
                const SizedBox(height: 8),
                TextField(
                  controller: _acpCwdCtr,
                  decoration: const InputDecoration(
                    labelText: 'ACP 工作目录（留空默认项目根目录）',
                  ),
                ),
                DesignSwitchListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: const Text('自动批准权限 (--dangerously-skip-permissions)'),
                  value: _skipPerms,
                  onChanged: (v) => setState(() => _skipPerms = v),
                ),
              ],
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                alignment: WrapAlignment.spaceBetween,
                children: [
                  Text(
                    '模型清单 (${_models.length})',
                    style: theme.textTheme.titleSmall,
                  ),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      OutlinedButton.icon(
                        onPressed: _testing ? null : _testAndFetch,
                        icon: _testing
                            ? const SizedBox(
                                width: 14,
                                height: 14,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : DesignThemeIcon.adapt(
                                const Icon(Icons.bolt_rounded, size: 16),
                              ),
                        label: const Text('测试并拉取模型'),
                      ),
                      TextButton.icon(
                        onPressed: () => _addOrEditModel(),
                        icon: const DesignThemeIcon(
                          role: AppIconRole.add,
                          size: 16,
                        ),
                        label: const Text('手动添加'),
                      ),
                    ],
                  ),
                ],
              ),
              if (_testResult != null)
                Padding(
                  padding: const EdgeInsets.only(top: 6, bottom: 6),
                  child: Text(
                    '探测结果: $_testResult',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.primary,
                    ),
                  ),
                ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: List.generate(_models.length, (i) {
                  final m = _models[i];
                  return InputChip(
                    label: Text(
                      '${m.modelId}${m.supportsVision ? ' ·视' : ''}${m.supportsVideo ? ' ·影' : ''}',
                    ),
                    onPressed: () => _addOrEditModel(i),
                    deleteIcon: const DesignThemeIcon(
                      role: AppIconRole.close,
                      size: 15,
                    ),
                    onDeleted: _models.length > 1
                        ? () => setState(() => _models.removeAt(i))
                        : null,
                  );
                }),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(_buildDraftChannel()),
          child: const Text('保存渠道'),
        ),
      ],
    );
  }
}
