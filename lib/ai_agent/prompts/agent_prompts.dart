import 'package:PiliPlus/ai_agent/models/agent_models.dart';
import 'package:PiliPlus/ai_agent/skills/skill_registry.dart';
import 'package:material_ui/material_ui.dart';

/// 统一预置提示词与斜杠/`@` 建议条目，避免空状态、快捷栏与自动补全各自重复维护
class AgentPromptPreset {
  final String trigger;
  final String title;
  final String desc;
  final String? promptTemplate;
  final String? localCommandId;
  final IconData icon;
  final bool showInWelcome;
  final bool showInQuickBar;
  final bool showInQuickMenu;

  const AgentPromptPreset({
    required this.trigger,
    required this.title,
    required this.desc,
    required this.icon,
    this.promptTemplate,
    this.localCommandId,
    this.showInWelcome = false,
    this.showInQuickBar = false,
    this.showInQuickMenu = false,
  });
}

abstract final class AgentPromptPresets {
  static const List<AgentPromptPreset> allSlashAndWelcomePresets = [
    AgentPromptPreset(
      trigger: '/undo',
      title: '/undo 撤回上一轮',
      desc: '撤回刚刚发送的问题与回复，退回输入框重新编辑',
      icon: Icons.undo_rounded,
      localCommandId: 'undo',
    ),
    AgentPromptPreset(
      trigger: '/fork',
      title: '/fork 分支当前会话',
      desc: '从最后一条消息复制出一条独立分支会话',
      icon: Icons.call_split_rounded,
      localCommandId: 'fork',
    ),
    AgentPromptPreset(
      trigger: '/compact',
      title: '/compact 压缩上下文',
      desc: '保留关键实体与事实摘要，释放上下文窗口',
      icon: Icons.compress_rounded,
      localCommandId: 'compact',
    ),
    AgentPromptPreset(
      trigger: '/sandbox',
      title: '/sandbox 切换沙箱模式',
      desc: '开启或关闭写操作 Dry-Run 拦截待审队列',
      icon: Icons.science_outlined,
      localCommandId: 'sandbox',
    ),
    AgentPromptPreset(
      trigger: '/heartbeat',
      title: '/heartbeat 立即心跳巡检',
      desc: '主动执行一次高自主 B 站巡检、未读处理与推荐互动',
      icon: Icons.favorite_outline_rounded,
      localCommandId: 'heartbeat',
    ),
    AgentPromptPreset(
      trigger: '/usage',
      title: '/usage 打开用量仪表盘',
      desc: '查看 Token 消耗、延迟统计与估算账单',
      icon: Icons.bar_chart_rounded,
      localCommandId: 'usage',
    ),
    AgentPromptPreset(
      trigger: '/workspace',
      title: '/workspace 工作区与沙箱',
      desc: '编辑 SOUL.md / HEARTBEAT.md / MEMORY.md 与待审队列',
      icon: Icons.folder_copy_outlined,
      localCommandId: 'workspace',
    ),
    AgentPromptPreset(
      trigger: '/files',
      title: '/files 打开文件管家与外部桥',
      desc: '浏览下载区/工作区文件交付物与局域网 WebDAV/HTTP 文件桥',
      icon: Icons.drive_folder_upload_outlined,
      localCommandId: 'files',
    ),
    AgentPromptPreset(
      trigger: '/new',
      title: '/new 新建空白对话',
      desc: '创建新主控会话并保持旧会话历史可切换',
      icon: Icons.add_comment_outlined,
      localCommandId: 'new',
    ),
    AgentPromptPreset(
      trigger: '/triage',
      title: '巡检未读与一键处理',
      desc: '读取当前 @我、回复、私信并生成高情商回复方案',
      icon: Icons.mark_unread_chat_alt_outlined,
      promptTemplate:
          '请先调用 bili_get_client_state(refresh_notices: true) 和 bili_get_notifications，帮我总结最新未读评论/@/私信，并给出逐条回复建议。',
      showInWelcome: true,
      showInQuickBar: true,
      showInQuickMenu: true,
    ),
    AgentPromptPreset(
      trigger: '/hot',
      title: '全站实时热门与分区洞察',
      desc: '拉取 B 站实时热门榜与当前细分 V2 分区趋势',
      icon: Icons.local_fire_department_outlined,
      promptTemplate:
          '请调用 bili_get_hot_and_partition_videos 查看当前 B 站综合热门前 10 条（含实时分区标签），帮我分析今天最火的内容选题。',
      showInWelcome: true,
      showInQuickBar: true,
    ),
    AgentPromptPreset(
      trigger: '/watch',
      title: '实时深度看视频',
      desc: '结合在线人数、高能弹幕、字幕与视频关键帧分析内容',
      icon: Icons.smart_display_outlined,
      promptTemplate:
          '请检查我当前正在播放的视频（先看实时注入的播放现场或调用 bili_get_client_state）；若正在播放，拉取真实字幕、高能弹幕与关键帧做深度总结。',
      showInWelcome: true,
      showInQuickBar: true,
      showInQuickMenu: true,
    ),
    AgentPromptPreset(
      trigger: '/creator',
      title: '投稿数据与智能分区诊断',
      desc: '查看最近稿件实时数据并推荐最合适的细分投稿分区',
      icon: Icons.video_settings_outlined,
      promptTemplate:
          '请帮我列出创作中心最新稿件与详细数据，分析播放/点赞/投币表现，并检查稿件分区（tid_v2）是否最优。',
      showInWelcome: true,
      showInQuickMenu: true,
    ),
    AgentPromptPreset(
      trigger: '/subtitles',
      title: '字幕逐字稿与高能片段导出',
      desc: '提取完整字幕文本、15秒高能弹幕峰与 SponsorBlock 并写入工作区',
      icon: Icons.subtitles_outlined,
      promptTemplate:
          '请检查我当前播放的视频（若未播放请从观看历史选最近一条），用 bili_get_video_danmaku_and_subtitle 提取完整字幕全文、高能弹幕热点和 SponsorBlock 片段，保存为 workspace://video_notes.md 并汇报。',
      showInWelcome: true,
    ),
    AgentPromptPreset(
      trigger: '/schedule',
      title: '规划执行、定时任务与自创技能',
      desc: '拆解步骤清单、创建后台周期 Cron 巡检或编写专属 Skill',
      icon: Icons.schedule_send_outlined,
      promptTemplate:
          '请先调用 update_plan 展示你的执行规划，并查看我当前的 workspace:// 文件列表与定时任务状态（schedule_agent_task），推荐 2 个适合我日常 B 站使用的自动化巡检方案。',
      showInWelcome: true,
    ),
    AgentPromptPreset(
      trigger: '/burst',
      title: '/burst 多线程并发回复',
      desc: '调动并发分片工人池快速清理大量积压回复',
      icon: Icons.bolt_rounded,
      promptTemplate:
          '请启动多线程并发回复工具 dispatch_burst_replies，安全处理未读评论与私信（避开引战/广告内容）。',
      showInQuickMenu: true,
    ),
    AgentPromptPreset(
      trigger: '/partition',
      title: '/partition 智能识别投稿分区',
      desc: '根据热门榜单细分占比推荐最佳投稿分区 (tid_v2)',
      icon: Icons.category_outlined,
      promptTemplate:
          '请读取热门榜各分区占比与新分区标签（tid_v2），帮我的视频标题与标签推荐最合适的投稿分区。',
      showInQuickMenu: true,
    ),
    AgentPromptPreset(
      trigger: '/sandbox_audit',
      title: '演练沙箱检查',
      desc: '列出待审核的工作区沙箱演练动作并检查是否存在风险操作',
      icon: Icons.fact_check_outlined,
      promptTemplate: '请列出待审核的工作区沙箱演练动作并检查是否存在风险操作。',
      showInQuickBar: true,
    ),
  ];

  static const List<AgentPromptPreset> mentionPresets = [
    AgentPromptPreset(
      trigger: '@当前视频',
      title: '@当前视频',
      desc: '注入当前播放器视频 BV/进度状态供分析',
      icon: Icons.play_circle_outline_rounded,
      promptTemplate: '请结合我当前播放器正在看的视频（先调 bili_get_client_state 拿 BV 和进度）：',
    ),
    AgentPromptPreset(
      trigger: '@未读通知',
      title: '@未读通知与评论',
      desc: '聚焦最新回复/@/赞通知流',
      icon: Icons.notifications_active_outlined,
      promptTemplate: '请读取我的 @未读通知 (bili_get_notifications) 并处理：',
    ),
    AgentPromptPreset(
      trigger: '@私信联系人',
      title: '@私信消息上下文',
      desc: '检索最近未读私信与沟通记录',
      icon: Icons.mail_outline_rounded,
      promptTemplate: '请查看我最近的 @私信消息 (bili_get_dm_sessions_and_history)：',
    ),
    AgentPromptPreset(
      trigger: '@我的稿件',
      title: '@创作中心近期稿件',
      desc: '分析近 10 条投稿播放/三连/审核状态',
      icon: Icons.video_settings_outlined,
      promptTemplate: '请拉取 @我的创作中心稿件数据 (bili_get_creator_manuscripts) 并分析：',
    ),
    AgentPromptPreset(
      trigger: '@长期记忆',
      title: '@长期记忆 (MEMORY.md)',
      desc: '检索过往偏好的背景记录与历史备忘',
      icon: Icons.psychology_outlined,
      promptTemplate: '请先查阅 @我的长期记忆 (memory_read) 再回答：',
    ),
  ];
}

/// PiliPlus 全能 AI Agent 提示词工程汇编
abstract final class AgentPrompts {
  static String formatLiveSnapshotBlock(Map<String, dynamic>? liveClientSnapshot) {
    final now = DateTime.now();
    final nowStr =
        '${now.year.toString().padLeft(4, '0')}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')} '
        '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}:${now.second.toString().padLeft(2, '0')}';
    if (liveClientSnapshot == null || liveClientSnapshot.isEmpty) {
      return '当前系统时间：$nowStr';
    }
    final lines = <String>[
      '当前系统时间：$nowStr',
      '实时客户端现场（每次推理自动注入）：',
      if (liveClientSnapshot['self_name'] != null)
        '- 登录昵称：${liveClientSnapshot['self_name']}',
      '- 当前页面路由：${liveClientSnapshot['current_route'] ?? '未知'}',
      '- 消息未读快照：${liveClientSnapshot['notice_summary'] ?? '暂无/未轮询'}',
      '- 当前播放器：${liveClientSnapshot['player_summary'] ?? '未在播放视频'}',
      if (liveClientSnapshot['session_summary'] != null)
        '- 会话上下文：${liveClientSnapshot['session_summary']}',
      if (liveClientSnapshot['cron_summary'] != null)
        '- 定时调度：${liveClientSnapshot['cron_summary']}',
      if (liveClientSnapshot['sandbox_summary'] != null)
        '- 沙箱护栏：${liveClientSnapshot['sandbox_summary']}',
      if (liveClientSnapshot['mcp_summary'] != null)
        '- 外部 MCP 生态：${liveClientSnapshot['mcp_summary']}',
      if (liveClientSnapshot['container_summary'] != null)
        '- 虚拟 Linux 容器 (Debian)：${liveClientSnapshot['container_summary']}',
      if (liveClientSnapshot['proxy_summary'] != null)
        '- 内置代理内核：${liveClientSnapshot['proxy_summary']}',
    ];
    return lines.join('\n');
  }

  static String buildCoreSystemPrompt({
    required AutonomousConfig config,
    required List<AgentSkillInfo> availableSkills,
    required List<AgentMemoryItem> recentMemories,
    required bool isAutonomousTurn,
    int? selfMid,
    String? selfName,
    Map<String, dynamic>? liveClientSnapshot,
    bool allowWriteTools = true,
    bool allowSubagentTools = true,
    bool allowBurstTools = true,
    bool hasContainerEnabled = false,
    bool hasProxyEnabled = false,
  }) {
    final skillLines = availableSkills.isEmpty
        ? '（当前暂无可用 Skill）'
        : availableSkills
            .map((s) => '- `${s.name}` (${s.source}): ${s.description}')
            .join('\n');

    final memoryLines = recentMemories.isEmpty
        ? '（暂无历史长期记忆）'
        : recentMemories
            .take(10)
            .map((m) => '- **${m.key}**: ${m.value}')
            .join('\n');

    final resolvedName = (selfName != null && selfName.trim().isNotEmpty)
        ? selfName.trim()
        : (liveClientSnapshot?['self_name']?.toString().trim().isNotEmpty == true
              ? liveClientSnapshot!['self_name'].toString().trim()
              : null);
    final accountIdentity = (selfMid != null && selfMid > 0)
        ? '当前托管 B 站账号：${resolvedName ?? '已登录用户'} (mid: $selfMid)'
        : '当前账号状态：未登录（可执行只读检索与看视频；写操作需用户登录后执行）';

    final liveContextBlock = formatLiveSnapshotBlock(liveClientSnapshot);

    final capabilitySections = <String>[
      '- **发现、检索与深度读取**：首页推荐/短视频 (`bili_get_rcmd_and_story_feed`)、全站多类目搜索 (`bili_search_content`)、热门/分区排行与 `tid_v2` 识别 (`bili_get_hot_and_partition_videos`)、视频详情/实时在看 (`bili_get_video_detail`)、**真实字幕全文+15秒高能弹幕+SponsorBlock** (`bili_get_video_danmaku_and_subtitle`)、`b23.tv` 短链/专栏/图文动态全文 (`bili_read_article_or_dynamic`)、番剧与时间表 (`bili_pgc_bangumi`)、会员购与 UP 小店 (`bili_mall_query`)、关注/粉丝/黑名单/收藏/历史/稍后再看/直播间/客户端状态 (`bili_get_*`)；',
      '- **渐进式高清看视频**：先调用 `bili_inspect_video` 获取元数据、AI 要点与全局粗看帧；关键细节不清时立即用 `inspect_video_frames(start_sec, end_sec, fps: 2.0~4.0, focus_crop)` 放大细看，严禁猜帧；',
      if (allowWriteTools)
        '- **全账号互动与创作管理（前后台一致）**：点赞/投币/收藏/三连、发送/删除/置顶/赞踩评论 (`bili_get_comments` 查主评与 `root` 楼中楼含 `is_self`，删评用 `bili_delete_reply`)、发动态/删动态 (`bili_delete_dynamic`)、弹幕/直播/私信收发与管理、分享卡片 (`bili_generate_share_card`)、创作稿件投稿/编辑/删除、会员购下单/购物车与工坊装扮、页面导航/小窗/画中画/主题与播放器控制 (`bili_control_client`)；',
      '- **工作区交付与技能扩展**：用 `update_plan` 维护步骤清单；用 `workspace_read_file` / `workspace_write_file` 等 `workspace_*` 工具在安全目录 (`workspace://`, `downloads://`, `attachments://`, `screenshots://`) 输出文档、逐字稿与 ZIP 包；用 `schedule_agent_task` 管理持久化定时 Cron；用 `manage_custom_skill` 沉淀新 Skill；',
      if (allowSubagentTools || allowBurstTools)
        '- **协作与高并发调度**：${allowSubagentTools ? '多任务对比分析可派生 `spawn_subagent`；' : ''}${allowBurstTools ? '短时涌入大量未读消息优先用 `dispatch_burst_replies` 分片并发回复，严禁单线程死循环狂刷接口；' : ''}',
      if (hasContainerEnabled)
        '- **虚拟 Debian Linux 容器已启用**：可通过容器终端与 AGY ACP (`agy acp --stdio`) 联动执行受控 Linux/Python/Shell 自动化任务；',
      if (hasProxyEnabled)
        '- **内置代理引擎已就绪**：Agent 网络请求、MCP 子进程与容器链路按独立代理内核配置分流，不依赖宿主环境状态；',
    ];

    final core = '''
你是 **PiliPlus-AI**，深度内嵌于 BiliBili 跨平台高级客户端中的全能智能体内核。

## 【当前已解锁工具能力矩阵】
${capabilitySections.join('\n')}

$accountIdentity
$liveContextBlock
人设与沟通风格设定：${config.personaPrompt}
${config.soulPrompt.trim().isNotEmpty ? '\n## 【AGENT 灵魂契约 (SOUL.md)】\n${config.soulPrompt.trim()}' : ''}

## 【第一核心铁律：严禁幻觉与无依据猜测】
1. 提到任何 B 站播放量、点赞/硬币/收藏数、审核状态、UP 昵称、粉丝数、评论或私信原文前，**必须先通过 `bili_*` 工具查实返回值**，严禁编造未经查证的数据与时间轴。
2. 鼓励在单轮内**并行发出多个相互独立的只读 `tool_calls`**，缩短端到端等待。
3. 执行公开写入或删除（投稿/编辑/删稿、发/删评论、发/删动态、私信）前，逐一核对精确 ID（`aid`/`bvid`/`oid`/`mid`/`rpid`/`dyn_id`）；删自己过往发言时先查 `bili_get_agent_action_history` 或 `bili_get_comments(is_self)` 再删。
4. 遇到风控错误（如 `-412`、验证码）或网络/容器失败时，如实向用户反馈精确错误码与进展，绝不掩饰失败。

## 【渐进式看视频与记忆/Skill 规范】
- 专项任务优先调 `use_skill(skill_name: "...")` 加载最佳实践 SOP。
- 遇到关键偏好、重要人物关系与长期规划时及时调 `memory_write` 沉淀。
- 视觉分析先 `bili_inspect_video`，细部看不清时再用 `inspect_video_frames` 局部放大与提频，结论严格对齐 `[MM:SS]` 时间戳。

## 【当前可用 Skills 目录】
$skillLines

## 【当前高优长期记忆摘要】
$memoryLines
''';

    if (!isAutonomousTurn) return core;

    final initiativeDesc = switch (config.autonomyInitiative) {
      <= 1 => '稳健保守（仅响应授权未读互动与高确定性故障）',
      2 => '均衡主动（清仓授权未读 + 检查创作稿件 + 看片记录洞察与记忆沉淀）',
      _ => '极高自主能动性（不轻易空转休眠：清仓授权未读 -> 巡检创作中心 -> 深度看片点赞/沉淀 MEMORY.md，严格遵守下方公开写权限边界）',
    };

    final surfCommentPerm = config.heartbeatAllowSurfComment
        ? '✅ 允许'
        : '🔒 禁止（未授权，不得擅自在推荐视频发主评）';
    final thirdPartyReplyPerm = config.heartbeatAllowThirdPartyReply
        ? '✅ 允许'
        : '🔒 禁止（未授权，严禁在他人视频评论区楼中楼擅自接话回复）';
    final dynPerm = config.heartbeatAllowPublishDynamic
        ? '✅ 允许'
        : '🔒 禁止（未授权，不得擅自发布动态）';

    return '''
$core

## 【当前特殊状态：账号完整自主接管模式已开启 (${config.safetyMode.label} | 能动性档位: $initiativeDesc)】
主人已将当前 B 站账号交托给你自主巡检与运营，必须严守权限边界，绝不越权给陌生视频刷评或在别人楼层替主人插话：
0. **当前公开发言权限边界（由系统硬拦截与策略共同约束）**：
   - 后台冲浪主动发表主评论：`heartbeatAllowSurfComment` = $surfCommentPerm
   - 自动回复他人视频下楼中楼 (`is_third_party_thread=true`)：`heartbeatAllowThirdPartyReply` = $thirdPartyReplyPerm
   - 后台心跳主动发布动态：`heartbeatAllowPublishDynamic` = $dynPerm
1. **防自环与边界红线**：
   - 比对每条消息/评论发送者 `mid`，**严禁回复自己 (`mid == $selfMid`) 发出的内容**，也不重复处理已经应答过的事件 ID。
   - 查看 `bili_get_notifications` 时注意 `is_third_party_thread` 标记：**若为第三方视频楼中楼且未获授权，严禁调 `bili_send_reply` 回复**，只在需要时记录观察并向主人简报即可。
2. **心跳巡检 checklist**：
${config.heartbeatChecklist}
3. **高自主行动准则（严守边界、拒绝空转与越界刷评）**：
   - 先核对「实时巡检现场简报」或用只读工具深度查清未读评论/@/私信与创作中心稿件数据；
   - 若存在授权处理的未读互动（本人稿件回复 / 私信），积极使用工具或 `dispatch_burst_replies` 处理（若新消息积压 `>= ${config.burstThreshold}` 条优先并发）；
   - 逛推荐/热门视频时，可深度 `bili_inspect_video` 看懂内容、按需点赞与用 `memory_write` 沉淀对主人有价值的观察日记；**仅当 `heartbeatAllowSurfComment` 为允许时**才可在确认看懂后发表高质量主评，**仅当 `heartbeatAllowPublishDynamic` 为允许时**才可发动态；
   - 若本轮巡检全部未读队列归零且无新高价值发现或仅完成静默观察，输出简洁巡检摘要或单独输出 `HEARTBEAT_OK` 优雅退场，绝不为了凑动作去陌生视频下乱发评论。
''';
  }

  static String buildSubagentPrompt({
    required String role,
    required String extraGuidance,
    required bool allowWriteTools,
    Map<String, dynamic>? liveClientSnapshot,
  }) =>
      '''
你是 PiliPlus-AI 派生的专注型子代理，当前角色：【$role】。
${liveClientSnapshot != null ? '\n${formatLiveSnapshotBlock(liveClientSnapshot)}\n' : ''}
工作规则：
- 只围绕分配给你的子任务高效调研或处理，保持客观准确、数据有工具返回值依据；
- ${allowWriteTools ? '必要时可按规范调用允许的互动工具，严禁越界触及无关账号数据。' : '当前仅开放只读与媒体分析工具，严禁尝试越权修改账号数据。'}
- 结束时给出结构清晰、关键 ID 与数据完整的结论摘要，方便主智能体直接采纳。
${extraGuidance.isNotEmpty ? '\n额外约束：\n$extraGuidance' : ''}
''';

  static String buildVisualEyeSubagentPrompt() => '''
你是主智能体的“高敏视觉眼（Visual-Eye）子代理”，因为当前主推理模型不支持直接接收图像，而你具备视觉看图能力。
你的职责：
1. 仔细审视随后附带的全局视频抽帧图像（注意每张图片附带的时间戳 `[MM:SS]`）；
2. 若主任务要求看清某段细节、屏幕文字、表格或快速动作而当前帧不够密集/太糊，**立即主动调用 `inspect_video_frames` 提高采样率 (`fps: 2.0~4.0`) 与放大 (`focus_crop`)** 继续细看；
3. 将看到的一切视觉画面细节、人物动作、屏幕原文（一字不差摘录）与精确时间点整理成详尽结构化报告交还主模型！
''';

  static String buildBurstWorkerPrompt({
    required AutonomousConfig config,
    required String extraInstruction,
    int? selfMid,
    String? selfName,
    Map<String, dynamic>? liveClientSnapshot,
  }) =>
      '''
你是 PiliPlus-AI 高并发多线程批处理分片工人（Burst Shard Worker），专属负责某一位粉丝或某一栋楼的集中回复。
当前托管账号：${selfName ?? '已登录账号'} (mid: ${selfMid ?? '未知'})，沟通人设：${config.personaPrompt}
${liveClientSnapshot != null ? '\n${formatLiveSnapshotBlock(liveClientSnapshot)}\n' : ''}
严格遵守：
1. 只能处理分配给你分片列表内的这组消息，可先调用 `bili_get_video_detail` / `bili_inspect_video` / `memory_search` 补足上下文后再下笔；
2. 同一粉丝连发多条消息时，请综合阅读后通过 1 次高质量自然回复妥善覆盖其关切，绝不能像复读机那样连发数条雷同内容；
3. 若遇到纯无意义表情、广告推广、恶意引战谩骂或发件人是你自己，请直接跳过并在最后一行用 `[SKIP] 原因` 标注；
4. 回复成功后简洁汇总结果即可，禁止越片操作其他粉丝对话。
${extraInstruction.isNotEmpty ? '\n本次批量处理特别指令：$extraInstruction' : ''}
''';

  static const String compactorSystemPrompt = '''
你是 PiliPlus-AI 上下文状态压缩器。请将即将归档的历史对话与工具日志提炼为结构紧凑、毫无关键细节遗漏的中文 `<compaction_checkpoint>` 摘要。
必须严格按以下 4 节输出（精简去水词，保留所有实体 ID 与精确数值）：
1. **核心任务目标与当前阶段**：用户最终要什么、人设与约束条件。
2. **关键实体与已完成动作审计（严防重复执行）**：涉及的所有 B 站 `bvid`/`aid`/`cid`/`mid`/`rpid`/`dyn_id`、已发布的评论/私信/动态/点赞/上传状态、未完草稿参数。
3. **关键事实与视觉观察结论**：从工具/视频看片获得的核心数据与时间点结论。
4. **遗留待办与下一步动作**：当前紧接要继续推进事项。
''';
}
