import 'dart:math' as math;

import 'package:PiliPlus/ai_agent/models/agent_models.dart';
import 'package:PiliPlus/ai_agent/prompts/agent_prompts.dart';
import 'package:PiliPlus/utils/app_theme_icons.dart';
import 'package:PiliPlus/utils/design_style.dart';
import 'package:material_ui/material_ui.dart';

class ComposerSuggestionItem {
  final String trigger;
  final String title;
  final String subtitle;
  final IconData icon;
  final String? promptTemplate;
  final String? localCommandId;

  const ComposerSuggestionItem({
    required this.trigger,
    required this.title,
    required this.subtitle,
    required this.icon,
    this.promptTemplate,
    this.localCommandId,
  });
}

/// 实时 `/` 斜杠指令、已安装 Skill 与 `@` 上下文/工作区文件弹出面板
class ComposerAutocompleteOverlay extends StatelessWidget {
  const ComposerAutocompleteOverlay({
    super.key,
    required this.inputText,
    required this.onSelect,
    this.skills = const [],
    this.workspaceFiles = const ['SOUL.md', 'HEARTBEAT.md', 'MEMORY.md'],
  });

  final String inputText;
  final ValueChanged<ComposerSuggestionItem> onSelect;
  final List<AgentSkillInfo> skills;
  final List<String> workspaceFiles;

  static List<ComposerSuggestionItem> get slashItems => [
    for (final p in AgentPromptPresets.allSlashAndWelcomePresets)
      ComposerSuggestionItem(
        trigger: p.trigger,
        title: p.title.startsWith(p.trigger) ? p.title : '${p.trigger} ${p.title}',
        subtitle: p.desc,
        icon: p.icon,
        promptTemplate: p.promptTemplate,
        localCommandId: p.localCommandId,
      ),
  ];

  static List<ComposerSuggestionItem> get mentionItems => [
    for (final p in AgentPromptPresets.mentionPresets)
      ComposerSuggestionItem(
        trigger: p.trigger,
        title: p.title,
        subtitle: p.desc,
        icon: p.icon,
        promptTemplate: p.promptTemplate,
      ),
  ];

  List<ComposerSuggestionItem> computeMatches() {
    final trimmed = inputText;
    if (trimmed.isEmpty) return const [];
    if (trimmed.startsWith('/')) {
      final q = trimmed.split(' ').first.toLowerCase();
      final combined = <ComposerSuggestionItem>[
        ...slashItems,
        for (final s in skills)
          ComposerSuggestionItem(
            trigger: '/skill:${s.name}',
            title: '/skill:${s.name}',
            subtitle: s.description,
            icon: Icons.extension_outlined,
            promptTemplate:
                '请先调用 use_skill(skill_name: "${s.name}") 加载专项规范后协助我处理：',
          ),
      ];
      return combined
          .where((e) => e.trigger.toLowerCase().contains(q))
          .take(8)
          .toList();
    }
    final atIdx = trimmed.lastIndexOf('@');
    if (atIdx >= 0 && atIdx >= trimmed.length - 14 && !trimmed.contains(' ', atIdx)) {
      final q = trimmed.substring(atIdx).toLowerCase();
      final combined = <ComposerSuggestionItem>[
        ...mentionItems,
        for (final f in workspaceFiles)
          ComposerSuggestionItem(
            trigger: '@$f',
            title: '@工作区文件 $f',
            subtitle: '引用 workspace://$f 文件内容作为上下文',
            icon: Icons.description_outlined,
            promptTemplate:
                '请先调用 workspace_read_file 读取 @$f 上下文，再继续处理：',
          ),
      ];
      return combined
          .where((e) => e.trigger.toLowerCase().contains(q) || q == '@')
          .take(6)
          .toList();
    }
    return const [];
  }

  @override
  Widget build(BuildContext context) {
    final matches = computeMatches();
    if (matches.isEmpty) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final tokens = AppDesign.of(context);

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: DesignSurfaceCard(
        padding: EdgeInsets.zero,
        borderColor: cs.primary.withValues(alpha: 0.35),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: math.min(
              220.0,
              math.max(96.0, MediaQuery.sizeOf(context).height * 0.34),
            ),
          ),
          child: ListView.separated(
            shrinkWrap: true,
            padding: const EdgeInsets.symmetric(vertical: 4),
            itemCount: matches.length,
            separatorBuilder: (_, _) =>
                Divider(height: 1, color: tokens.hairlineColor),
            itemBuilder: (_, i) {
              final item = matches[i];
              return ListTile(
                dense: true,
                leading: DesignThemeIcon.adapt(
                  Icon(item.icon, size: 18, color: cs.primary),
                ),
                title: Text(
                  item.title,
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                subtitle: Text(
                  item.subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: cs.onSurfaceVariant,
                  ),
                ),
                onTap: () => onSelect(item),
              );
            },
          ),
        ),
      ),
    );
  }
}
