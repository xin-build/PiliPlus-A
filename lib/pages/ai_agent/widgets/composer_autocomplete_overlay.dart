import 'dart:math' as math;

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

/// 类似 OpenCode / RikkaHub 的实时 `/` 斜杠指令与 `@` 上下文实体弹出面板
class ComposerAutocompleteOverlay extends StatelessWidget {
  const ComposerAutocompleteOverlay({
    super.key,
    required this.inputText,
    required this.onSelect,
  });

  final String inputText;
  final ValueChanged<ComposerSuggestionItem> onSelect;

  static const List<ComposerSuggestionItem> slashItems = [
    ComposerSuggestionItem(
      trigger: '/undo',
      title: '/undo 撤回上一轮',
      subtitle: '撤回刚刚发送的问题与回复，退回输入框重新编辑',
      icon: Icons.undo_rounded,
      localCommandId: 'undo',
    ),
    ComposerSuggestionItem(
      trigger: '/fork',
      title: '/fork 分支当前会话',
      subtitle: '从最后一条消息复制出一条独立分支会话',
      icon: Icons.call_split_rounded,
      localCommandId: 'fork',
    ),
    ComposerSuggestionItem(
      trigger: '/compact',
      title: '/compact 压缩上下文',
      subtitle: '保留关键实体与事实摘要，释放上下文窗口',
      icon: Icons.compress_rounded,
      localCommandId: 'compact',
    ),
    ComposerSuggestionItem(
      trigger: '/sandbox',
      title: '/sandbox 切换沙箱模式',
      subtitle: '开启或关闭写操作 Dry-Run 拦截待审队列',
      icon: Icons.science_outlined,
      localCommandId: 'sandbox',
    ),
    ComposerSuggestionItem(
      trigger: '/heartbeat',
      title: '/heartbeat 立即心跳巡检',
      subtitle: '主动执行一次高自主 B 站巡检、未读处理与推荐互动',
      icon: Icons.favorite_outline_rounded,
      localCommandId: 'heartbeat',
    ),
    ComposerSuggestionItem(
      trigger: '/usage',
      title: '/usage 打开用量仪表盘',
      subtitle: '查看 Token 消耗、延迟统计与估算账单',
      icon: Icons.bar_chart_rounded,
      localCommandId: 'usage',
    ),
    ComposerSuggestionItem(
      trigger: '/workspace',
      title: '/workspace 工作区与沙箱',
      subtitle: '编辑 SOUL.md / HEARTBEAT.md / MEMORY.md 与待审队列',
      icon: Icons.folder_copy_outlined,
      localCommandId: 'workspace',
    ),
    ComposerSuggestionItem(
      trigger: '/files',
      title: '/files 打开文件管家与外部桥',
      subtitle: '浏览下载区/工作区文件交付物与局域网 WebDAV/HTTP 文件桥',
      icon: Icons.drive_folder_upload_outlined,
      localCommandId: 'files',
    ),
    ComposerSuggestionItem(
      trigger: '/new',
      title: '/new 新建空白对话',
      subtitle: '创建新主控会话并保持旧会话历史可切换',
      icon: Icons.add_comment_outlined,
      localCommandId: 'new',
    ),
    ComposerSuggestionItem(
      trigger: '/schedule',
      title: '/schedule 查看或创建定时任务',
      subtitle: '用自然语言让 Agent 添加/查询周期自动化巡检或日报任务',
      icon: Icons.schedule_rounded,
      promptTemplate: '请调用 schedule_agent_task(action: "list") 查看当前所有定时自动化任务，并问我是否需要新建或修改定时任务：',
    ),
    ComposerSuggestionItem(
      trigger: '/plan',
      title: '/plan 复杂任务多步规划交付',
      subtitle: '让 Agent 用 update_plan 拆解步骤并输出文档到 workspace://',
      icon: Icons.checklist_rounded,
      promptTemplate: '请先调用 update_plan 制定清晰的执行步骤清单，逐步核查完成后将完整报告保存到 workspace:// 并汇报结论：',
    ),
    ComposerSuggestionItem(
      trigger: '/subtitles',
      title: '/subtitles 提取当前或指定视频字幕全文',
      subtitle: '抓取带时间戳完整字幕、高能弹幕热点与 SponsorBlock 广告片段，并导出文件',
      icon: Icons.subtitles_outlined,
      promptTemplate: '请检查我当前播放的视频（或指定 BV 号），调用 bili_get_video_danmaku_and_subtitle 抓取真实完整字幕文本、15秒高能弹幕热点和 SponsorBlock 片段，并导出到 workspace://subtitles.md。',
    ),
    ComposerSuggestionItem(
      trigger: '/triage',
      title: '/triage 巡检未读与互动',
      subtitle: '拉取 @我、回复、私信并生成高质量批复方案',
      icon: Icons.mark_unread_chat_alt_outlined,
      promptTemplate: '请调用 bili_get_client_state(refresh_notices: true) 和 bili_get_notifications，汇总我的最新未读评论/@/私信并建议回复方案。',
    ),
    ComposerSuggestionItem(
      trigger: '/burst',
      title: '/burst 多线程并发回复',
      subtitle: '调动并发分片工人池快速清理大量积压回复',
      icon: Icons.bolt_rounded,
      promptTemplate: '请启动多线程并发回复工具 dispatch_burst_replies，安全处理未读评论与私信（避开引战/广告内容）。',
    ),
    ComposerSuggestionItem(
      trigger: '/watch',
      title: '/watch 深度看当前视频',
      subtitle: '结合实时播放进度、字幕、弹幕与抽帧精看视频',
      icon: Icons.ondemand_video_outlined,
      promptTemplate: '请获取我当前播放视频的详情、高能字幕弹幕与关键帧，帮我总结重点时间轴和精彩槽点。',
    ),
  ];

  static const List<ComposerSuggestionItem> mentionItems = [
    ComposerSuggestionItem(
      trigger: '@当前视频',
      title: '@当前视频',
      subtitle: '注入当前播放器视频 BV/进度状态供分析',
      icon: Icons.play_circle_outline_rounded,
      promptTemplate: '请结合我当前播放器正在看的视频（先调 bili_get_client_state 拿 BV 和进度）：',
    ),
    ComposerSuggestionItem(
      trigger: '@未读通知',
      title: '@未读通知与评论',
      subtitle: '聚焦最新回复/@/赞通知流',
      icon: Icons.notifications_active_outlined,
      promptTemplate: '请读取我的 @未读通知 (bili_get_notifications) 并处理：',
    ),
    ComposerSuggestionItem(
      trigger: '@私信联系人',
      title: '@私信消息上下文',
      subtitle: '检索最近未读私信与沟通记录',
      icon: Icons.mail_outline_rounded,
      promptTemplate: '请查看我最近的 @私信消息 (bili_get_dm_sessions_and_history)：',
    ),
    ComposerSuggestionItem(
      trigger: '@我的稿件',
      title: '@创作中心近期稿件',
      subtitle: '分析近 10 条投稿播放/三连/审核状态',
      icon: Icons.video_settings_outlined,
      promptTemplate: '请拉取 @我的创作中心稿件数据 (bili_get_creator_manuscripts) 并分析：',
    ),
    ComposerSuggestionItem(
      trigger: '@长期记忆',
      title: '@长期记忆 (MEMORY.md)',
      subtitle: '检索过往偏好的背景记录与历史备忘',
      icon: Icons.psychology_outlined,
      promptTemplate: '请先查阅 @我的长期记忆 (memory_read) 再回答：',
    ),
  ];

  List<ComposerSuggestionItem> computeMatches() {
    final trimmed = inputText;
    if (trimmed.isEmpty) return const [];
    if (trimmed.startsWith('/')) {
      final q = trimmed.split(' ').first.toLowerCase();
      return slashItems
          .where((e) => e.trigger.toLowerCase().contains(q))
          .take(6)
          .toList();
    }
    final atIdx = trimmed.lastIndexOf('@');
    if (atIdx >= 0 && atIdx >= trimmed.length - 12 && !trimmed.contains(' ', atIdx)) {
      final q = trimmed.substring(atIdx).toLowerCase();
      return mentionItems
          .where((e) => e.trigger.toLowerCase().contains(q) || q == '@')
          .take(5)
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

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: cs.surface,
        elevation: 4,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: cs.primary.withValues(alpha: 0.35)),
        ),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: math.min(
              210.0,
              math.max(96.0, MediaQuery.sizeOf(context).height * 0.34),
            ),
          ),
          child: ListView.separated(
            shrinkWrap: true,
            padding: const EdgeInsets.symmetric(vertical: 4),
            itemCount: matches.length,
            separatorBuilder: (_, _) =>
                Divider(height: 1, color: cs.outlineVariant.withValues(alpha: 0.3)),
            itemBuilder: (_, i) {
              final item = matches[i];
              return ListTile(
                dense: true,
                leading: Icon(item.icon, size: 18, color: cs.primary),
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
