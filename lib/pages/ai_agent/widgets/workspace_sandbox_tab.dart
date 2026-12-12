import 'dart:convert';
import 'dart:io';

import 'package:PiliPlus/ai_agent/models/agent_models.dart';
import 'package:PiliPlus/ai_agent/runtime/agent_runtime.dart';
import 'package:PiliPlus/utils/app_theme_icons.dart';
import 'package:PiliPlus/utils/design_style.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

/// AI Agent 工作区 (SOUL.md / HEARTBEAT.md / MEMORY.md / Skills / 抽帧产物) 与 沙箱 Dry-Run 审阅放行台
class AgentWorkspaceSandboxTab extends StatefulWidget {
  const AgentWorkspaceSandboxTab({
    super.key,
    required this.controller,
    required this.isDesktop,
  });

  final AiAgentController controller;
  final bool isDesktop;

  @override
  State<AgentWorkspaceSandboxTab> createState() =>
      _AgentWorkspaceSandboxTabState();
}

class _AgentWorkspaceSandboxTabState extends State<AgentWorkspaceSandboxTab> {
  final TextEditingController _fileEditorCtr = TextEditingController();
  List<AgentWorkspaceFile> _files = const [];
  AgentWorkspaceFile? _selectedFile;
  bool _loadingFile = false;
  bool _dirty = false;

  AiAgentController get _ctr => widget.controller;

  @override
  void initState() {
    super.initState();
    _reloadWorkspaceFiles();
  }

  @override
  void dispose() {
    _fileEditorCtr.dispose();
    super.dispose();
  }

  Future<void> _reloadWorkspaceFiles() async {
    final files = _ctr.listWorkspaceFiles();
    if (!mounted) return;
    setState(() {
      _files = files;
      _selectedFile ??= files.isNotEmpty ? files.first : null;
    });
    if (_selectedFile != null) {
      await _openFile(_selectedFile!);
    }
  }

  Future<void> _openFile(AgentWorkspaceFile file) async {
    setState(() {
      _selectedFile = file;
      _loadingFile = true;
      _dirty = false;
    });
    final content = await _ctr.readWorkspaceFile(file);
    if (!mounted) return;
    setState(() {
      _fileEditorCtr.text = content;
      _loadingFile = false;
      _dirty = false;
    });
  }

  Future<void> _saveCurrentFile() async {
    final f = _selectedFile;
    if (f == null || !f.writable) return;
    await _ctr.writeWorkspaceFile(f, _fileEditorCtr.text);
    if (!mounted) return;
    setState(() => _dirty = false);
    SmartDialog.showToast('已写入工作区文件 ${f.name}');
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    return Obx(() {
      final cfg = _ctr.autonomousConfig.value;
      final queue = _ctr.sandboxQueue.toList();
      final pendingCount = _ctr.pendingSandboxCount;

      final sandboxPanel = Card(
        color: cs.surfaceContainerLow,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(
            color: cfg.sandboxDryRun
                ? Colors.amber.withValues(alpha: 0.7)
                : cs.outlineVariant.withValues(alpha: 0.45),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  DesignThemeIcon(
                    role: AppIconRole.experiment,
                    color: cfg.sandboxDryRun ? Colors.amber.shade700 : cs.primary,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          spacing: 8,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              '沙箱 Dry-Run 拦截队列',
                              style: theme.textTheme.titleSmall?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            if (pendingCount > 0)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 7,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: Colors.amber.withValues(alpha: 0.2),
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: Text(
                                  '$pendingCount 待审核',
                                  style: theme.textTheme.labelSmall?.copyWith(
                                    color: Colors.amber.shade800,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                          ],
                        ),
                        Text(
                          '开启后，一切外部写操作（评论/私信/发动态/点赞/稿件编辑）仅演练入队，核准后才真正调用接口。',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  DesignSwitch(
                    value: cfg.sandboxDryRun,
                    onChanged: (v) {
                      _ctr.updateAutonomousConfig(cfg.copyWith(sandboxDryRun: v));
                      SmartDialog.showToast(
                        v ? '沙箱 Dry-Run 已开启：写操作将安全入队审阅' : '沙箱 Dry-Run 已关闭：直接执行写操作',
                      );
                    },
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  FilledButton.tonalIcon(
                    onPressed: pendingCount == 0
                        ? null
                        : () async {
                            final n =
                                await _ctr.approveAllPendingSandboxActions();
                            SmartDialog.showToast('已核准并放行 $n 项沙箱操作');
                          },
                    icon: const DesignThemeIcon(
                      role: AppIconRole.checkCircle,
                      size: 16,
                    ),
                    label: Text('全部核准执行 ($pendingCount)'),
                  ),
                  TextButton.icon(
                    onPressed: queue.isEmpty
                        ? null
                        : _ctr.clearFinishedSandboxActions,
                    icon: const DesignThemeIcon(
                      role: AppIconRole.clean,
                      size: 16,
                    ),
                    label: const Text('清理已处理'),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              if (queue.isEmpty)
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: cs.surfaceContainerHighest.withValues(alpha: 0.45),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Center(
                    child: Text(
                      cfg.sandboxDryRun
                          ? '沙箱已就绪：现在让 AI 去评论/发动态/关注，动作都会先停在这里等你拍板。'
                          : '暂无沙箱拦截记录（开启上方开关即可演练所有写操作）。',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  ),
                )
              else
                Column(
                  children: [
                    for (final item in queue.take(25))
                      Container(
                        margin: const EdgeInsets.only(bottom: 8),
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
                            Row(
                              children: [
                                DesignThemeIcon(
                                  role: AppIconRole.terminal,
                                  size: 16,
                                  color: cs.primary,
                                ),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Text(
                                    '${item.toolName} (${item.source})',
                                    style: theme.textTheme.labelLarge?.copyWith(
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 3,
                                  ),
                                  decoration: BoxDecoration(
                                    color: AppDesign.of(context)
                                        .elevatedFillColor,
                                    borderRadius: BorderRadius.circular(
                                      AppDesign.of(context).isMaterial
                                          ? 8
                                          : AppDesign.of(context).cardRadius,
                                    ),
                                    border: Border.all(
                                      color:
                                          AppDesign.of(context).hairlineColor,
                                    ),
                                  ),
                                  child: Text(
                                    item.status.label,
                                    style: theme.textTheme.labelSmall,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 4),
                            SelectableText(
                              const JsonEncoder.withIndent('  ')
                                  .convert(item.arguments),
                              style: const TextStyle(
                                fontFamily: 'monospace',
                                fontSize: 11.5,
                              ),
                            ),
                            if (item.executionResult != null &&
                                item.executionResult!.isNotEmpty) ...[
                              const SizedBox(height: 6),
                              Text(
                                '回执: ${item.executionResult}',
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color: cs.onSurfaceVariant,
                                ),
                              ),
                            ],
                            if (item.status == SandboxActionStatus.pending) ...[
                              const SizedBox(height: 8),
                              Wrap(
                                alignment: WrapAlignment.end,
                                spacing: 6,
                                runSpacing: 6,
                                children: [
                                  TextButton(
                                    onPressed: () =>
                                        _ctr.rejectSandboxAction(item.id),
                                    child: const Text('驳回丢弃'),
                                  ),
                                  FilledButton.icon(
                                    onPressed: () async {
                                      await _ctr.approveSandboxAction(item.id);
                                      SmartDialog.showToast(
                                        '已真实执行 ${item.toolName}',
                                      );
                                    },
                                    icon: const DesignThemeIcon(
                                      role: AppIconRole.play,
                                      size: 16,
                                    ),
                                    label: const Text('核准并真执行'),
                                  ),
                                ],
                              ),
                            ],
                          ],
                        ),
                      ),
                  ],
                ),
            ],
          ),
        ),
      );

      final workspacePanel = Card(
        color: cs.surfaceContainerLow,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: cs.outlineVariant.withValues(alpha: 0.45)),
        ),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  DesignThemeIcon(
                    role: AppIconRole.folder,
                    color: cs.primary,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Agent 工作区文件 (SOUL / HEARTBEAT / MEMORY / Skills / 产物)',
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: '刷新工作区目录',
                    visualDensity: VisualDensity.compact,
                    onPressed: _reloadWorkspaceFiles,
                    icon: const DesignThemeIcon(
                      role: AppIconRole.refresh,
                      size: 18,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              LayoutBuilder(
                builder: (context, constraints) {
                  final useSplit = constraints.maxWidth >= 560;
                  Widget buildEditor() {
                    if (_selectedFile == null) {
                      return const Center(child: Text('选择一个工作区文件查看或编辑'));
                    }
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                _selectedFile!.description,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color: cs.onSurfaceVariant,
                                ),
                              ),
                            ),
                            if (_selectedFile!.writable) ...[
                              const SizedBox(width: 8),
                              FilledButton.tonalIcon(
                                onPressed: _dirty ? _saveCurrentFile : null,
                                icon: const Icon(
                                  Icons.save_outlined,
                                  size: 15,
                                ),
                                label: const Text('保存修改'),
                              ),
                            ],
                          ],
                        ),
                        const SizedBox(height: 8),
                        if (_selectedFile!.category == 'artifact' &&
                            File(_selectedFile!.path).existsSync())
                          Expanded(
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(8),
                              child: Image.file(
                                File(_selectedFile!.path),
                                fit: BoxFit.contain,
                                errorBuilder: (_, _, _) => Center(
                                  child: Text(_fileEditorCtr.text),
                                ),
                              ),
                            ),
                          )
                        else if (_loadingFile)
                          const Expanded(
                            child: Center(
                              child: CircularProgressIndicator(),
                            ),
                          )
                        else
                          Expanded(
                            child: TextField(
                              controller: _fileEditorCtr,
                              readOnly: !_selectedFile!.writable,
                              maxLines: null,
                              expands: true,
                              onChanged: (_) {
                                if (!_dirty) {
                                  setState(() => _dirty = true);
                                }
                              },
                              style: const TextStyle(
                                fontFamily: 'monospace',
                                fontSize: 12.5,
                                height: 1.4,
                              ),
                              decoration: InputDecoration(
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                filled: true,
                                fillColor: cs.surface,
                              ),
                            ),
                          ),
                      ],
                    );
                  }

                  if (!useSplit) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        SizedBox(
                          height: 44,
                          child: ListView.separated(
                            scrollDirection: Axis.horizontal,
                            itemCount: _files.length,
                            separatorBuilder: (_, _) =>
                                const SizedBox(width: 6),
                            itemBuilder: (_, i) {
                              final f = _files[i];
                              final active = _selectedFile?.id == f.id;
                              return DesignChoiceChip(
                                selected: active,
                                label: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  spacing: 5,
                                  children: [
                                    DesignThemeIcon.adapt(
                                      Icon(
                                        f.category == 'core'
                                            ? Icons.description_outlined
                                            : (f.category == 'skill'
                                                  ? Icons.auto_fix_high_outlined
                                                  : Icons.image_outlined),
                                        size: 15,
                                      ),
                                    ),
                                    Flexible(
                                      child: Text(
                                        f.name,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                  ],
                                ),
                                onSelected: (_) => _openFile(f),
                              );
                            },
                          ),
                        ),
                        const SizedBox(height: 10),
                        SizedBox(height: 300, child: buildEditor()),
                      ],
                    );
                  }

                  return SizedBox(
                    height: 360,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        SizedBox(
                          width: widget.isDesktop ? 210 : 170,
                          child: SingleChildScrollView(
                            child: DesignSlidingNavContainer(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: List.generate(_files.length, (i) {
                                  final f = _files[i];
                                  final active = _selectedFile?.id == f.id;
                                  return Padding(
                                    padding: const EdgeInsets.only(bottom: 3),
                                    child: DesignAnimatedNavTile(
                                      dense: true,
                                      selected: active,
                                      icon: f.category == 'core'
                                          ? Icons.description_outlined
                                          : (f.category == 'skill'
                                                ? Icons.auto_fix_high_outlined
                                                : Icons.image_outlined),
                                      title: f.name,
                                      onTap: () => _openFile(f),
                                    ),
                                  );
                                }),
                              ),
                            ),
                          ),
                        ),
                        const VerticalDivider(width: 16),
                        Expanded(
                          child: DesignSplitContentSwitcher(
                            childKey: ValueKey(_selectedFile?.id ?? 'none'),
                            child: buildEditor(),
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ],
          ),
        ),
      );

      return ListView(
        padding: EdgeInsets.fromLTRB(
          16,
          16,
          16,
          MediaQuery.viewPaddingOf(context).bottom + 24,
        ),
        children: [
          sandboxPanel,
          const SizedBox(height: 14),
          workspacePanel,
        ],
      );
    });
  }
}
