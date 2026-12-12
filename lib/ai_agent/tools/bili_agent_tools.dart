import 'dart:convert';
import 'dart:io';

import 'package:PiliPlus/ai_agent/backends/openai_backend.dart';
import 'package:PiliPlus/ai_agent/container/debian_container_service.dart';
import 'package:PiliPlus/ai_agent/mcp/mcp_client.dart';
import 'package:PiliPlus/ai_agent/models/agent_models.dart';
import 'package:PiliPlus/ai_agent/proxy/agent_proxy_service.dart';
import 'package:PiliPlus/ai_agent/tools/bilibili_extra_tools.dart';
import 'package:PiliPlus/ai_agent/tools/bilibili_media_social_tools.dart';
import 'package:PiliPlus/ai_agent/tools/workspace_file_tools.dart';
import 'package:PiliPlus/ai_agent/video/video_inspector.dart';
import 'package:PiliPlus/common/widgets/pair.dart';
import 'package:PiliPlus/grpc/bilibili/im/type.pbenum.dart' show MsgType;
import 'package:PiliPlus/grpc/bilibili/main/community/reply/v1.pb.dart'
    show ReplyInfo;
import 'package:PiliPlus/grpc/bilibili/main/community/reply/v1.pbenum.dart';
import 'package:PiliPlus/grpc/im.dart';
import 'package:PiliPlus/grpc/reply.dart';
import 'package:PiliPlus/http/black.dart';
import 'package:PiliPlus/http/creator.dart';
import 'package:PiliPlus/http/danmaku.dart';
import 'package:PiliPlus/http/danmaku_block.dart';
import 'package:PiliPlus/http/dynamics.dart';
import 'package:PiliPlus/http/fav.dart';
import 'package:PiliPlus/http/garb.dart';
import 'package:PiliPlus/http/live.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/http/member.dart';
import 'package:PiliPlus/http/msg.dart';
import 'package:PiliPlus/http/reply.dart';
import 'package:PiliPlus/http/story.dart';
import 'package:PiliPlus/http/user.dart';
import 'package:PiliPlus/http/video.dart';
import 'package:PiliPlus/http/workshop.dart';
import 'package:PiliPlus/models/common/dynamic/dynamics_type.dart';
import 'package:PiliPlus/models/common/member/contribute_type.dart';
import 'package:PiliPlus/models/common/theme/theme_type.dart';
import 'package:PiliPlus/models_new/creator/creator_models.dart';
import 'package:PiliPlus/plugin/pl_player/controller.dart';
import 'package:PiliPlus/services/file_manager/file_manager_service.dart';
import 'package:PiliPlus/services/msg_notice_service.dart';
import 'package:PiliPlus/services/multitask_window_manager.dart';
import 'package:PiliPlus/services/upload/upos_upload_service.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/id_utils.dart';
import 'package:PiliPlus/utils/page_utils.dart';
import 'package:PiliPlus/utils/partition_utils.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:PiliPlus/utils/theme_utils.dart';
import 'package:flutter/material.dart' show Icons;
import 'package:get/get.dart';

class AgentToolExecutionResult {
  final String text;
  final List<AgentMessagePart> media;
  final bool isError;

  const AgentToolExecutionResult({
    required this.text,
    this.media = const [],
    this.isError = false,
  });
}

class AgentToolRuntimeCallbacks {
  final Future<String> Function(String skillName) useSkill;
  final Future<String> Function(String? key) memoryRead;
  final Future<String> Function(String key, String value, List<String> tags)
      memoryWrite;
  final Future<String> Function(String query) memorySearch;
  final Future<String> Function({
    required String task,
    required String role,
    String? modelTier,
    bool allowWrite,
    bool background,
  }) spawnSubagent;
  final Future<String> Function(String subagentId) checkSubagent;
  final Future<String> Function({
    required List<String> sources,
    int maxItems,
    int concurrency,
    String extraInstruction,
  }) dispatchBurstReplies;
  final Future<({bool allowed, String? reason})> Function({
    required String toolName,
    required String dedupKey,
    required String summary,
    bool isHighRisk,
  }) guardWriteAction;
  final Future<String?> Function(
    String toolName,
    Map<String, dynamic> arguments,
  )? onSandboxIntercept;
  final void Function({
    required String action,
    required String summary,
    String? targetId,
    bool success,
    String? detail,
  }) recordAudit;
  final bool Function(String eventKey) isEventProcessed;
  final Future<({bool allowed, String? reason})> Function(
    String policyKind,
    String summary,
  )? checkAutonomousPolicy;
  final List<AgentAuditEntry> Function({int limit})? getAuditLogs;
  final void Function(List<AgentPlanStep> steps)? onUpdatePlan;
  final Future<String> Function(Map<String, dynamic> args)? manageSchedule;
  final Future<String> Function(Map<String, dynamic> args)? manageCustomSkill;

  const AgentToolRuntimeCallbacks({
    required this.useSkill,
    required this.memoryRead,
    required this.memoryWrite,
    required this.memorySearch,
    required this.spawnSubagent,
    required this.checkSubagent,
    required this.dispatchBurstReplies,
    required this.guardWriteAction,
    this.onSandboxIntercept,
    required this.recordAudit,
    required this.isEventProcessed,
    this.checkAutonomousPolicy,
    this.getAuditLogs,
    this.onUpdatePlan,
    this.manageSchedule,
    this.manageCustomSkill,
  });
}

/// PiliPlus B 站账户全能力工具注册与执行器
class BiliAgentTools {
  final VideoInspectorService videoInspector;
  final McpClientManager mcpManager;
  final Map<int, int> _aidOwnerCache = {};
  final Set<int> _ownAidCache = {};
  DateTime? _ownAidCacheAt;

  BiliAgentTools({
    VideoInspectorService? videoInspector,
    McpClientManager? mcpManager,
  })  : videoInspector = videoInspector ?? VideoInspectorService(),
        mcpManager = mcpManager ?? McpClientManager();

  static const Set<String> readOnlyTools = {
    'bili_get_my_profile_and_stats',
    'bili_search_content',
    'bili_get_rcmd_and_story_feed',
    'bili_get_hot_and_partition_videos',
    'bili_get_video_detail',
    'bili_get_video_danmaku_and_subtitle',
    'bili_get_comments',
    'bili_get_notifications',
    'bili_get_dm_sessions_and_history',
    'bili_get_dynamic_feed',
    'bili_get_creator_manuscripts',
    'bili_get_watch_later',
    'bili_get_watch_history',
    'bili_get_fav_folders_and_items',
    'bili_get_user_space',
    'bili_get_live_status_and_following',
    'bili_get_workshop_and_garb',
    'bili_get_blacklist',
    'bili_get_client_state',
    'bili_get_agent_action_history',
    'bili_read_article_or_dynamic',
    'bili_mall_query',
    'bili_get_follow_and_fans',
    'bili_generate_share_card',
    'bili_get_emotes',
    'bili_get_extended_social_info',
    'bili_inspect_video',
    'inspect_video_frames',
    'workspace_list_files',
    'workspace_read_file',
    'update_plan',
    'use_skill',
    'memory_read',
    'memory_search',
    'check_subagent',
    'linux_container_status',
    'agent_proxy_status',
  };

  List<AgentToolSchema> getSchemas({
    bool allowWrite = true,
    bool allowSubagent = true,
    bool allowBurst = true,
    bool includeMcp = true,
  }) {
    final list = <AgentToolSchema>[
      const AgentToolSchema(
        name: 'bili_get_my_profile_and_stats',
        description: '获取当前登录 B 站账号个人资料、粉丝/关注/硬币与创作中心首页汇总数据。',
        parameters: {'type': 'object', 'properties': {}},
      ),
      const AgentToolSchema(
        name: 'bili_search_content',
        description: '搜索 B 站视频、UP主用户、专栏文章、番剧或直播间。',
        parameters: {
          'type': 'object',
          'properties': {
            'keyword': {'type': 'string', 'description': '搜索关键词'},
            'type': {
              'type': 'string',
              'enum': ['video', 'bili_user', 'article', 'media_bangumi', 'live_room'],
              'description': '搜索分类，默认 video',
            },
            'page': {'type': 'integer', 'description': '页码，默认 1'},
          },
          'required': ['keyword'],
        },
      ),
      const AgentToolSchema(
        name: 'bili_get_rcmd_and_story_feed',
        description: '获取 B 站首页推荐视频流或竖屏短视频 Story 流列表。',
        parameters: {
          'type': 'object',
          'properties': {
            'mode': {
              'type': 'string',
              'enum': ['rcmd', 'story'],
              'description': 'rcmd=首页推荐，story=竖屏短视频',
            },
            'limit': {'type': 'integer', 'description': '返回条目上限，默认 12'},
          },
        },
      ),
      const AgentToolSchema(
        name: 'bili_get_hot_and_partition_videos',
        description:
            '获取实时 B 站全站热门、全站/分区排行榜、指定子分区(tid)实时动态流，或智能识别视频标题/标签所属分区与拉取实时全量分区列表。',
        parameters: {
          'type': 'object',
          'properties': {
            'mode': {
              'type': 'string',
              'enum': ['hot', 'rank', 'partition', 'identify', 'list_partitions'],
              'description':
                  'hot=全站热门；rank=官方排行；partition=指定tid分区实时最新热门；identify=根据标题标签智能识别分区；list_partitions=返回线上同步的全部分区列表',
            },
            'tid': {'type': 'integer', 'description': '分区 tid（rank 或 partition 时传入）'},
            'title': {'type': 'string', 'description': 'identify 模式传入视频标题'},
            'desc': {'type': 'string', 'description': 'identify 模式传入简介'},
            'tags': {
              'type': 'array',
              'items': {'type': 'string'},
              'description': 'identify 模式传入标签列表',
            },
            'page': {'type': 'integer', 'description': '页码，默认 1'},
            'limit': {'type': 'integer', 'description': '返回数量上限，默认 15'},
          },
          'required': ['mode'],
        },
      ),
      const AgentToolSchema(
        name: 'bili_get_video_detail',
        description: '查询视频详细信息，包括实时同时在看人数(online_watching)、投稿分区(tname/tid/tid_v2)、播放/赞/币/收藏实时数据、全站排名、分P与标签。',
        parameters: {
          'type': 'object',
          'properties': {
            'bvid': {'type': 'string', 'description': '视频 BV 号或链接'},
            'aid': {'type': 'integer', 'description': '可选：视频 AV 号'},
          },
        },
      ),
      const AgentToolSchema(
        name: 'bili_get_video_danmaku_and_subtitle',
        description:
            '实时读取视频在看人数、AI总结、实时弹幕与15秒高能弹幕切片（danmaku_hotspots）、SponsorBlock 跳过/广告片段（sponsor_segments），并抓取真实字幕全文（带 [MM:SS] 时间戳），支持分段读取或导出至工作区 Markdown 文件。',
        parameters: {
          'type': 'object',
          'properties': {
            'bvid': {'type': 'string', 'description': '视频 BV 号'},
            'aid': {'type': 'integer', 'description': '可选：视频 AV 号'},
            'segment_index': {'type': 'integer', 'description': '弹幕6分钟分段索引，默认 1'},
            'limit': {'type': 'integer', 'description': '返回弹幕条数上限，默认 40'},
            'fetch_subtitle': {'type': 'boolean', 'description': '是否自动拉取字幕轨道全文，默认 true'},
            'sub_start_sec': {'type': 'number', 'description': '可选：字幕截取起始秒数'},
            'sub_end_sec': {'type': 'number', 'description': '可选：字幕截取结束秒数'},
            'max_chars': {'type': 'integer', 'description': '返回字幕全文最大字符数，默认 6000'},
            'save_transcript_path': {
              'type': 'string',
              'description': '可选：将完整带时间戳字幕保存为工作区 Markdown 文件（如 workspace://subtitles_BVxxx.md）',
            },
          },
        },
      ),
      const AgentToolSchema(
        name: 'bili_get_comments',
        description: '获取指定视频或动态的主评论列表或楼中楼子回复（传入 root 可直接拉取某楼层全部子回复并自动标记 is_self）。',
        parameters: {
          'type': 'object',
          'properties': {
            'oid': {'type': 'integer', 'description': '评论区宿主 ID（视频为 aid）'},
            'bvid': {'type': 'string', 'description': '若为视频也可直接传 BV 号'},
            'type': {'type': 'integer', 'description': '评论区类型，视频为 1，图文动态为 11，纯文动态为 17'},
            'root': {'type': 'integer', 'description': '可选：传入根评论 rpid 即拉取该楼层全部楼中楼子回复'},
            'rpid': {'type': 'integer', 'description': '可选：搭配 root 锚定指定子评论 rpid'},
            'hot': {'type': 'boolean', 'description': 'true 按热度，false 按时间'},
            'limit': {'type': 'integer', 'description': '最多返回条数，默认 20'},
          },
        },
      ),
      const AgentToolSchema(
        name: 'bili_get_notifications',
        description: '获取我的未读消息统计以及收到的回复(reply)、@我(at)、点赞(like)和系统通知详情。',
        parameters: {
          'type': 'object',
          'properties': {
            'channel': {
              'type': 'string',
              'enum': ['all', 'reply', 'at', 'like', 'sys'],
              'description': '通知类型，默认 all',
            },
            'limit': {'type': 'integer', 'description': '每种最多返回条数，默认 15'},
          },
        },
      ),
      const AgentToolSchema(
        name: 'bili_get_dm_sessions_and_history',
        description: '查看私信会话列表；若传入 talker_id 则同时拉取与该用户的近期私信聊天记录。',
        parameters: {
          'type': 'object',
          'properties': {
            'talker_id': {'type': 'integer', 'description': '可选：指定对方 mid/talkerId 拉取详情消息'},
            'limit': {'type': 'integer', 'description': '会话/消息条数上限，默认 15'},
          },
        },
      ),
      const AgentToolSchema(
        name: 'bili_get_dynamic_feed',
        description: '浏览关注的人与自己的 B 站动态流（支持按类型或指定 UP mid 过滤）。',
        parameters: {
          'type': 'object',
          'properties': {
            'host_mid': {'type': 'integer', 'description': '可选：仅看该 mid UP 主动态'},
            'limit': {'type': 'integer', 'description': '返回条数上限，默认 15'},
          },
        },
      ),
      const AgentToolSchema(
        name: 'bili_get_creator_manuscripts',
        description: '获取创作中心稿件列表、审核退回原因/AI审核状态及编辑详情。',
        parameters: {
          'type': 'object',
          'properties': {
            'status': {
              'type': 'string',
              'enum': ['all', 'pubed', 'is_pubing', 'not_pubed'],
            },
            'aid': {'type': 'integer', 'description': '可选：查看单个稿件完整编辑详情与限流/AI状态'},
            'limit': {'type': 'integer', 'description': '列表数量，默认 15'},
          },
        },
      ),
      const AgentToolSchema(
        name: 'bili_get_watch_later',
        description: '读取当前账号的「稍后再看」视频列表。',
        parameters: {
          'type': 'object',
          'properties': {
            'keyword': {'type': 'string', 'description': '可选关键词过滤'},
            'viewed': {'type': 'integer', 'description': '0=全部，1=未看完，2=已看完'},
            'limit': {'type': 'integer', 'description': '返回上限，默认 20'},
          },
        },
      ),
      const AgentToolSchema(
        name: 'bili_get_watch_history',
        description: '查询或搜索当前账号的观看历史记录（视频/直播/专栏等）。',
        parameters: {
          'type': 'object',
          'properties': {
            'keyword': {'type': 'string', 'description': '可选搜索关键词'},
            'type': {'type': 'string', 'description': 'all / archive / live / article，默认 all'},
            'limit': {'type': 'integer', 'description': '返回上限，默认 20'},
          },
        },
      ),
      const AgentToolSchema(
        name: 'bili_get_fav_folders_and_items',
        description: '读取用户收藏夹列表；传入 media_id 可同时查看该收藏夹内的具体视频明细。',
        parameters: {
          'type': 'object',
          'properties': {
            'mid': {'type': 'integer', 'description': '可选目标 UID，默认当前登录账号'},
            'media_id': {'type': 'integer', 'description': '可选指定收藏夹 ID 查看内容明细'},
            'limit': {'type': 'integer', 'description': '返回上限，默认 20'},
          },
        },
      ),
      const AgentToolSchema(
        name: 'bili_get_user_space',
        description: '查看指定 UP 主的个人空间资料、粉丝/关注数、直播状态与近期投稿视频列表。',
        parameters: {
          'type': 'object',
          'properties': {
            'mid': {'type': 'integer', 'description': '目标 UP 主 UID'},
            'limit': {'type': 'integer', 'description': '返回投稿视频条数上限，默认 12'},
          },
          'required': ['mid'],
        },
      ),
      const AgentToolSchema(
        name: 'bili_get_live_status_and_following',
        description: '查看正在直播的关注主播列表，或传入 room_id 获取特定直播间的实时标题、分区、人气与开播状态。',
        parameters: {
          'type': 'object',
          'properties': {
            'room_id': {'type': 'integer', 'description': '可选指定直播间 ID'},
            'limit': {'type': 'integer', 'description': '列表数量上限，默认 20'},
          },
        },
      ),
      const AgentToolSchema(
        name: 'bili_get_workshop_and_garb',
        description: '浏览工坊集市（绘画/装机需求/会员购）或读取指定用户的空间装扮套装列表。',
        parameters: {
          'type': 'object',
          'properties': {
            'target': {
              'type': 'string',
              'enum': ['workshop', 'space_garb'],
              'description': '默认 workshop',
            },
            'source': {'type': 'integer', 'description': '工坊频道代码：903=绘画，902=装机，901=会员购'},
            'mid': {'type': 'integer', 'description': 'space_garb 目标 UID'},
          },
        },
      ),
      const AgentToolSchema(
        name: 'bili_get_blacklist',
        description: '查看当前账号黑名单屏蔽用户列表。',
        parameters: {'type': 'object', 'properties': {}},
      ),
      const AgentToolSchema(
        name: 'bili_get_client_state',
        description:
            '查询 PiliPlus 客户端当前实时运行状态：登录账号、消息未读快照（支持 refresh_notices=true 实时联网刷新）、播放器正在观看的视频 BV/进度/倍速、当前界面路由。',
        parameters: {
          'type': 'object',
          'properties': {
            'refresh_notices': {
              'type': 'boolean',
              'description': '可选：true 时先实时联网拉取最新未读通知与私信数，默认 false',
            },
          },
        },
      ),
      const AgentToolSchema(
        name: 'bili_inspect_video',
        description: '深入观看 B 站视频或本地视频：拉取元信息/官方AI总结/雪碧图并抽取带时间戳的全局粗看关键帧图像。如觉画面不够细，可再调 inspect_video_frames 提高采样率细看。',
        parameters: {
          'type': 'object',
          'properties': {
            'video_ref': {'type': 'string', 'description': 'BV号、AV号、B站链接或本地视频文件路径'},
            'coarse_frames': {'type': 'integer', 'description': '粗看采样帧数，默认 8'},
          },
          'required': ['video_ref'],
        },
      ),
      const AgentToolSchema(
        name: 'inspect_video_frames',
        description: '按指定时间区间与更高采样率(fps)密集抽取高清视频帧特写，可选裁剪放大局部区域以看清文字、字幕或瞬间动作。',
        parameters: {
          'type': 'object',
          'properties': {
            'video_ref': {'type': 'string', 'description': 'BV号、AV号、B站链接或本地路径'},
            'start_sec': {'type': 'number', 'description': '起始秒数'},
            'end_sec': {'type': 'number', 'description': '结束秒数'},
            'fps': {'type': 'number', 'description': '采样率帧/秒（0.5~6.0），细看建议 2.0~4.0'},
            'max_frames': {'type': 'integer', 'description': '最多抽取帧数（1~24），默认 12'},
            'scale_width': {'type': 'integer', 'description': '图像宽度（640~1920），看小字建议 1280~1600'},
            'focus_crop': {
              'type': 'string',
              'enum': ['full', 'center', 'bottom', 'top', 'left', 'right'],
              'description': '可选裁剪放大焦点区域',
            },
          },
          'required': ['video_ref', 'start_sec', 'end_sec'],
        },
      ),
      const AgentToolSchema(
        name: 'use_skill',
        description: '按名称加载并阅读完整的专业技能手册 (SKILL.md) 以指导复杂运营、看视频或并发处理任务。',
        parameters: {
          'type': 'object',
          'properties': {
            'skill_name': {'type': 'string', 'description': '技能名称'},
          },
          'required': ['skill_name'],
        },
      ),
      const AgentToolSchema(
        name: 'memory_read',
        description: '读取持久化长期记忆（不传 key 则列出近期记忆概览）。',
        parameters: {
          'type': 'object',
          'properties': {
            'key': {'type': 'string', 'description': '可选：精确记忆键名'},
          },
        },
      ),
      const AgentToolSchema(
        name: 'memory_search',
        description: '按关键词搜索长期记忆（如粉丝昵称、历史互动约定、账号风格等）。',
        parameters: {
          'type': 'object',
          'properties': {
            'query': {'type': 'string', 'description': '检索关键词'},
          },
          'required': ['query'],
        },
      ),
      const AgentToolSchema(
        name: 'memory_write',
        description: '写入或更新持久化长期记忆条目（跨会话永久保存）。',
        parameters: {
          'type': 'object',
          'properties': {
            'key': {'type': 'string', 'description': '简洁清晰的记忆键'},
            'value': {'type': 'string', 'description': '完整记忆内容'},
            'tags': {
              'type': 'array',
              'items': {'type': 'string'},
              'description': '可选标签',
            },
          },
          'required': ['key', 'value'],
        },
      ),
      const AgentToolSchema(
        name: 'bili_get_agent_action_history',
        description: '查询 Agent 历史操作审计账本及本地已发送评论记录（含精确 oid、bvid、type、rpid、root、dyn_id 与是否已删除状态，便于精准排查或批量清理误发评论/动态）。',
        parameters: {
          'type': 'object',
          'properties': {
            'action': {
              'type': 'string',
              'enum': ['all', 'send_reply', 'delete_reply', 'publish_dynamic', 'delete_dynamic', 'like_coin_fav_triple', 'send_dm'],
              'description': '按动作类型筛选，默认 all',
            },
            'source': {
              'type': 'string',
              'enum': ['all', 'autonomous', 'tool'],
              'description': 'autonomous=后台心跳/自主模式，tool=前台对话操作，默认 all',
            },
            'include_deleted': {'type': 'boolean', 'description': '是否包含已由 Agent 删除的记录，默认 false'},
            'include_client_sent_replies': {'type': 'boolean', 'description': '是否补充读取客户端本地已发送评论缓存，默认 true'},
            'limit': {'type': 'integer', 'description': '返回条数上限，默认 40'},
          },
        },
      ),
      const AgentToolSchema(
        name: 'update_plan',
        description: '维护并实时向用户展示当前多步任务的执行步骤清单（pending / in_progress / done / failed），复杂多步骤任务建议优先规划再推进。',
        parameters: {
          'type': 'object',
          'properties': {
            'steps': {
              'type': 'array',
              'description': '完整任务步骤清单（覆盖更新）',
              'items': {
                'type': 'object',
                'properties': {
                  'title': {'type': 'string', 'description': '步骤简短标题'},
                  'status': {
                    'type': 'string',
                    'enum': ['pending', 'in_progress', 'done', 'failed'],
                  },
                  'note': {'type': 'string', 'description': '可选：备注或当前进展说明'},
                },
                'required': ['title', 'status'],
              },
            },
          },
          'required': ['steps'],
        },
      ),
      const AgentToolSchema(
        name: 'workspace_list_files',
        description: '列出应用安全根目录（workspace://, downloads://, attachments://, screenshots://）下的文件与局域网 WebDAV/HTTP 文件桥状态。',
        parameters: {
          'type': 'object',
          'properties': {
            'path': {'type': 'string', 'description': '目录 URI，默认 workspace://'},
            'recursive': {'type': 'boolean', 'description': '是否递归扫描子目录，默认 false'},
            'pattern': {'type': 'string', 'description': '可选：文件名/扩展名过滤关键词'},
            'limit': {'type': 'integer', 'description': '返回条数上限，默认 80'},
          },
        },
      ),
      const AgentToolSchema(
        name: 'workspace_read_file',
        description: '按行范围或关键词检索读取工作区/下载区等安全根目录下的文本、Markdown、JSON、SRT 或日志文件内容。',
        parameters: {
          'type': 'object',
          'properties': {
            'path': {'type': 'string', 'description': '文件 URI，如 workspace://report.md'},
            'query': {'type': 'string', 'description': '可选：按关键词检索匹配行'},
            'start_line': {'type': 'integer', 'description': '可选：起始行号（1 基），默认 1'},
            'end_line': {'type': 'integer', 'description': '可选：结束行号'},
          },
          'required': ['path'],
        },
      ),
      const AgentToolSchema(
        name: 'bili_read_article_or_dynamic',
        description: '解析 b23.tv 短链真实落地目标，或读取 B 站专栏文章（cv号/opus链接）与动态全文详情。',
        parameters: {
          'type': 'object',
          'properties': {
            'url_or_id': {'type': 'string', 'description': 'b23.tv 短链、专栏链接、cvXXXX、opus/XXXXX 或动态 ID'},
          },
          'required': ['url_or_id'],
        },
      ),
      const AgentToolSchema(
        name: 'bili_mall_query',
        description: '查询 B 站会员购与 UP 主小店：搜索手办周边/盲盒商品、查看热门推荐、商品 SKU 库存价格详情、以及我的心愿单。',
        parameters: {
          'type': 'object',
          'properties': {
            'mode': {
              'type': 'string',
              'enum': ['search', 'recommend', 'detail', 'wishlist'],
              'description': '默认 search',
            },
            'keyword': {'type': 'string', 'description': '搜索关键词（mode=search 时使用）'},
            'shop_id': {'type': 'string', 'description': '可选：限定店铺 ID'},
            'items_id': {'type': 'integer', 'description': '商品 ID（mode=detail 时必传）'},
            'limit': {'type': 'integer', 'description': '返回上限，默认 12'},
          },
        },
      ),
      const AgentToolSchema(
        name: 'bili_get_follow_and_fans',
        description: '查询指定或当前账号的关注列表与粉丝列表，并标注互关（is_mutual）及个性签名信息。',
        parameters: {
          'type': 'object',
          'properties': {
            'mode': {'type': 'string', 'enum': ['followings', 'fans'], 'description': '默认 followings'},
            'mid': {'type': 'integer', 'description': '可选：目标 UID，默认当前登录账号'},
            'page': {'type': 'integer', 'description': '页码，默认 1'},
            'limit': {'type': 'integer', 'description': '每页条数，默认 20'},
          },
        },
      ),
      const AgentToolSchema(
        name: 'bili_generate_share_card',
        description: '调用官方分享卡片接口生成视频或链接的结构化分享数据、QQ 小程序卡片文本与 Ark JSON 载荷。',
        parameters: {
          'type': 'object',
          'properties': {
            'bvid': {'type': 'string', 'description': '视频 BV 号'},
            'aid': {'type': 'integer', 'description': '可选：AV 号'},
            'channel': {'type': 'string', 'description': '分享渠道，默认 qq'},
            'title': {'type': 'string', 'description': '可选：备用标题'},
            'url': {'type': 'string', 'description': '可选：目标链接'},
          },
        },
      ),
      const AgentToolSchema(
        name: 'bili_get_emotes',
        description: '查询当前账号可用的 B 站官方/粉丝/装扮表情包与直播间表情包，返回 `[狗头]`、`[doge]` 或 `emoticon_unique` 精确口令以便发表图文/评论/直播弹幕时使用。',
        parameters: {
          'type': 'object',
          'properties': {
            'business': {'type': 'string', 'enum': ['reply', 'dynamic', 'live'], 'description': '默认 reply'},
            'room_id': {'type': 'integer', 'description': 'business=live 时必填直播间号'},
            'query': {'type': 'string', 'description': '可选表情包名称筛选关键词'},
            'limit': {'type': 'integer', 'description': '返回条数上限，默认 40'},
          },
        },
      ),
      const AgentToolSchema(
        name: 'bili_get_extended_social_info',
        description: '读取扩展社交/屏蔽/创作元数据：云端弹幕屏蔽词列表、私信关键词屏蔽表、关注分组及分组成员、动态@候选用户、收到的赞详情、投稿推荐标签、直播粉丝牌列表、投票详情、预约详情。',
        parameters: {
          'type': 'object',
          'properties': {
            'mode': {
              'type': 'string',
              'enum': [
                'follow_groups',
                'follow_group_members',
                'danmaku_blocks',
                'im_block_keywords',
                'mentions',
                'msg_like_detail',
                'creator_recommend_tags',
                'live_fans_medals',
                'vote_info',
                'reserve_info',
              ],
            },
            'tagid': {'type': 'integer', 'description': 'follow_group_members 时分组 tagid'},
            'mid': {'type': 'integer'},
            'keyword': {'type': 'string', 'description': 'mentions 搜索关键词'},
            'card_id': {'type': 'integer', 'description': 'msg_like_detail 的通知 card_id'},
            'tid': {'type': 'integer', 'description': 'creator_recommend_tags 目标分区 tid'},
            'title': {'type': 'string'},
            'vote_id': {'type': 'integer'},
            'sid': {'type': 'integer'},
            'page': {'type': 'integer'},
            'limit': {'type': 'integer'},
          },
          'required': ['mode'],
        },
      ),
    ];

    if (allowWrite) {
      list.addAll(const [
        AgentToolSchema(
          name: 'bili_upload_image',
          description: '将工作区或本地图片上传至 B 站 BFS 图床或封面图床，用于发表带图评论、带图动态、发送私信图片或视频封面替换。',
          parameters: {
            'type': 'object',
            'properties': {
              'path': {'type': 'string', 'description': '本地或 workspace:// 图片路径'},
              'purpose': {
                'type': 'string',
                'enum': ['dynamic', 'reply', 'dm', 'cover', 'vote', 'draw'],
                'description': '用途，默认 dynamic',
              },
            },
            'required': ['path'],
          },
        ),
        AgentToolSchema(
          name: 'bili_like_coin_fav_triple',
          description: '对视频执行点赞、取消点赞、点踩/取消点踩、推荐反馈不感兴趣/撤销不感兴趣、投币、收藏到默认/指定收藏夹、取消收藏或一键三连。',
          parameters: {
            'type': 'object',
            'properties': {
              'bvid': {'type': 'string', 'description': '视频 BV 号'},
              'aid': {'type': 'integer', 'description': '视频 AV 号（与 bvid 二选一）'},
              'action': {
                'type': 'string',
                'enum': [
                  'like',
                  'unlike',
                  'dislike',
                  'cancel_dislike',
                  'coin',
                  'fav',
                  'unfav',
                  'triple',
                  'feed_dislike',
                  'feed_dislike_cancel',
                ],
              },
              'coin_count': {'type': 'integer', 'description': '投币数 1 或 2'},
              'media_ids': {'type': 'string', 'description': 'fav/unfav 指定逗号分隔收藏夹 ID（省略则用默认或全部）'},
              'goto': {'type': 'string', 'description': 'feed_dislike 类型，默认 av'},
              'reason_id': {'type': 'integer', 'description': 'feed_dislike 原因 ID（默认 1）'},
              'feedback_id': {'type': 'integer', 'description': 'feed_dislike 反馈 ID（与 reason_id 互斥）'},
            },
            'required': ['action'],
          },
        ),
        AgentToolSchema(
          name: 'bili_follow_or_unfollow',
          description: '关注或取消关注指定 B 站用户。',
          parameters: {
            'type': 'object',
            'properties': {
              'mid': {'type': 'integer'},
              'follow': {'type': 'boolean', 'description': 'true=关注，false=取关'},
            },
            'required': ['mid', 'follow'],
          },
        ),
        AgentToolSchema(
          name: 'bili_send_reply',
          description: '发表视频/动态/专栏主评论或楼中楼回复（支持内嵌表情 token 如 [doge]、本地图片路径数组带图评论、@用户映射以及同步转发动态）。',
          parameters: {
            'type': 'object',
            'properties': {
              'oid': {'type': 'integer', 'description': '宿主 ID（视频即 aid；也可直接传 bvid）'},
              'bvid': {'type': 'string', 'description': '可选视频 BV 号'},
              'type': {'type': 'integer', 'description': '评论区类型，默认 1（视频），图文动态 11，纯文动态 17'},
              'message': {'type': 'string', 'description': '真实自然、言之有物的评论正文（可含 [表情] token）'},
              'root': {'type': 'integer', 'description': '回复楼中楼时的根评论 rpid'},
              'parent': {'type': 'integer', 'description': '直接回复的目标评论 rpid'},
              'image_paths': {
                'type': 'array',
                'items': {'type': 'string'},
                'description': '可选：要随评论上传发送的本地/workspace 图片路径列表',
              },
              'at_name_to_mid': {
                'type': 'object',
                'description': '可选：{"昵称": mid} 用于评论内 @ 通知',
              },
              'sync_to_dynamic': {'type': 'boolean', 'description': '是否同步到动态，默认 false'},
              'event_key': {'type': 'string', 'description': '防重复幂等事件键（如 reply_12345）'},
            },
            'required': ['message'],
          },
        ),
        AgentToolSchema(
          name: 'bili_manage_reply',
          description: '管理评论区与单条评论：置顶/取消置顶自己视频下的评论、踩/取消踩评论、举报违规评论、或修改自己评论区权限（关闭/仅精选/开放）。',
          parameters: {
            'type': 'object',
            'properties': {
              'action': {
                'type': 'string',
                'enum': ['pin', 'unpin', 'dislike', 'cancel_dislike', 'report', 'modify_subject'],
              },
              'oid': {'type': 'integer', 'description': '宿主 aid/oid'},
              'bvid': {'type': 'string', 'description': '可选视频 BV 号'},
              'type': {'type': 'integer', 'description': '评论区类型，默认 1'},
              'rpid': {'type': 'integer', 'description': '目标评论 rpid（modify_subject 可不传）'},
              'reason_type': {'type': 'integer', 'description': 'report 原因枚举，默认 1'},
              'ban_uid': {'type': 'boolean', 'description': 'report 时是否拉黑对方'},
              'reason_desc': {'type': 'string'},
              'subject_action': {'type': 'integer', 'description': 'modify_subject 状态码（1=开放,2=精选,3=关闭等）'},
            },
            'required': ['action'],
          },
        ),
        AgentToolSchema(
          name: 'bili_like_reply',
          description: '对指定评论点赞或取消点赞。',
          parameters: {
            'type': 'object',
            'properties': {
              'oid': {'type': 'integer'},
              'rpid': {'type': 'integer'},
              'type': {'type': 'integer', 'description': '默认 1'},
              'like': {'type': 'boolean', 'description': '默认 true'},
            },
            'required': ['oid', 'rpid'],
          },
        ),
        AgentToolSchema(
          name: 'bili_delete_reply',
          description: '调用官方 /x/v2/reply/del 删除自己发出的单条或多条评论（含主评论与楼中楼子回复）。支持单条传 oid/bvid+rpid，或传 items 数组批量清理。',
          parameters: {
            'type': 'object',
            'properties': {
              'oid': {'type': 'integer', 'description': '宿主 ID（视频为 aid，动态需对应 oid）'},
              'bvid': {'type': 'string', 'description': '可选视频 BV 号（自动换算 oid）'},
              'type': {'type': 'integer', 'description': '评论区类型，默认 1（视频），图文动态 11，纯文动态 17'},
              'rpid': {'type': 'integer', 'description': '要删除的本人评论 rpid'},
              'items': {
                'type': 'array',
                'description': '可选批量清理数组，每项含 {oid/bvid, type, rpid}',
                'items': {
                  'type': 'object',
                  'properties': {
                    'oid': {'type': 'integer'},
                    'bvid': {'type': 'string'},
                    'type': {'type': 'integer'},
                    'rpid': {'type': 'integer'},
                  },
                  'required': ['rpid'],
                },
              },
            },
          },
        ),
        AgentToolSchema(
          name: 'bili_send_dm',
          description: '向指定用户发送私信文本、图片、自定义表情，或撤回已发出的私信消息 (`msg_type="withdraw"` + `msg_key`)。',
          parameters: {
            'type': 'object',
            'properties': {
              'receiver_mid': {'type': 'integer', 'description': '对方用户 UID/talkerId'},
              'msg_type': {
                'type': 'string',
                'enum': ['text', 'image', 'custom_face', 'withdraw'],
                'description': '消息类型，默认 text',
              },
              'content': {'type': 'string', 'description': 'text 时为文本；custom_face 时为图片 URL 或表情JSON；withdraw 可不填'},
              'image_path': {'type': 'string', 'description': 'msg_type=image 时本地或 workspace:// 图片路径'},
              'msg_key': {'type': 'string', 'description': 'msg_type=withdraw 时要撤回的消息 msg_key'},
              'event_key': {'type': 'string', 'description': '可选防重复键（如 dm_mid_seq）'},
            },
            'required': ['receiver_mid'],
          },
        ),
        AgentToolSchema(
          name: 'bili_manage_dm_and_notices',
          description: '精细管理私信会话与通知中心：标为已读(ack)、置顶/取消置顶会话、移除/清空会话列表、免打扰设置、接收/拒收推送、增删私信关键词屏蔽、删除回复/@/赞/系统通知条目、举报私信。',
          parameters: {
            'type': 'object',
            'properties': {
              'action': {
                'type': 'string',
                'enum': [
                  'ack',
                  'pin',
                  'unpin',
                  'remove_session',
                  'delete_session_list',
                  'set_dnd',
                  'set_push',
                  'add_block_keyword',
                  'del_block_keyword',
                  'del_msg_feed',
                  'del_sys_msg',
                  'report_dm',
                ],
              },
              'talker_id': {'type': 'integer', 'description': '私信会话对方 UID'},
              'ack_seqno': {'type': 'integer', 'description': '可选精确已读序列号'},
              'page_type': {'type': 'string', 'enum': ['home', 'stranger', 'unfollowed', 'dustbin']},
              'mute': {'type': 'boolean', 'description': 'set_dnd 时 true=开启免打扰'},
              'setting': {'type': 'integer'},
              'keyword': {'type': 'string'},
              'id': {'type': 'integer', 'description': 'del_msg_feed / del_sys_msg 通知条目 id'},
              'tp': {'type': 'integer'},
              'msg_key': {'type': 'string'},
              'content': {'type': 'string'},
              'reason_type': {'type': 'integer'},
              'reason_desc': {'type': 'string'},
            },
            'required': ['action'],
          },
        ),
        AgentToolSchema(
          name: 'bili_set_notice_state',
          description: '设置通知条目提醒状态（关闭或开启后续同类提醒，对应 /x/msgfeed/notice）。',
          parameters: {
            'type': 'object',
            'properties': {
              'id': {'type': 'integer', 'description': '通知条目 ID'},
              'notice_state': {'type': 'integer', 'description': '1=接收提醒，0/2=静音不再提醒'},
            },
            'required': ['id', 'notice_state'],
          },
        ),
        AgentToolSchema(
          name: 'bili_publish_dynamic',
          description: '在当前账号发布 B 站文字/图文/专栏混合动态（支持本地多图上传、标题、话题、定时发布时间、仅自己可见、评论开关及附带直播预约卡）。',
          parameters: {
            'type': 'object',
            'properties': {
              'text': {'type': 'string', 'description': '动态正文内容（可含 [表情] token）'},
              'image_paths': {
                'type': 'array',
                'items': {'type': 'string'},
                'description': '可选：要上传附带的本地/workspace 图片路径列表（最多9张）',
              },
              'title': {'type': 'string', 'description': '可选：长文/图文标题'},
              'topic_id': {'type': 'integer', 'description': '可选：话题 ID'},
              'topic_name': {'type': 'string', 'description': '可选：话题名称'},
              'publish_time': {'type': 'integer', 'description': '可选：定时发布 Unix 秒级时间戳'},
              'private_pub': {'type': 'integer', 'description': '1=仅自己可见'},
              'reply_option': {'type': 'string', 'enum': ['allow', 'close', 'choose']},
              'reserve_sid': {'type': 'integer', 'description': '可选：附带直播预约卡 sid'},
            },
            'required': ['text'],
          },
        ),
        AgentToolSchema(
          name: 'bili_manage_dynamic',
          description: '高级动态管理：修改已发动态内容/图片/权限、置顶/取消置顶动态、切换私密/公开可见性、创建并参与动态投票、创建及关注/取消直播预约、举报动态。',
          parameters: {
            'type': 'object',
            'properties': {
              'action': {
                'type': 'string',
                'enum': [
                  'edit',
                  'pin',
                  'unpin',
                  'set_private',
                  'set_public',
                  'vote_create',
                  'vote_cast',
                  'reserve_create',
                  'reserve_toggle',
                  'report',
                ],
              },
              'dyn_id': {'type': 'string'},
              'dyn_type': {'type': 'integer'},
              'text': {'type': 'string'},
              'title': {'type': 'string'},
              'desc': {'type': 'string'},
              'image_paths': {'type': 'array', 'items': {'type': 'string'}},
              'private_pub': {'type': 'integer'},
              'reply_option': {'type': 'string', 'enum': ['allow', 'close', 'choose']},
              'options': {'type': 'array', 'items': {'type': 'string'}},
              'choice_cnt': {'type': 'integer'},
              'duration_sec': {'type': 'integer'},
              'vote_id': {'type': 'integer'},
              'votes': {'type': 'array', 'items': {'type': 'integer'}},
              'anonymous': {'type': 'boolean'},
              'live_plan_start_time': {'type': 'integer'},
              'sub_type': {'type': 'integer'},
              'sid': {'type': 'integer'},
              'cancel': {'type': 'boolean'},
              'up_mid': {'type': 'integer'},
              'reason_type': {'type': 'integer'},
              'reason_desc': {'type': 'string'},
            },
            'required': ['action'],
          },
        ),
        AgentToolSchema(
          name: 'bili_delete_dynamic',
          description: '删除当前账号发布的指定动态。',
          parameters: {
            'type': 'object',
            'properties': {
              'dyn_id': {'type': 'string', 'description': '要删除的动态 ID (dyn_id_str)'},
            },
            'required': ['dyn_id'],
          },
        ),
        AgentToolSchema(
          name: 'bili_publish_video',
          description: '从本地视频文件通过官方 UPOS 4步分片上传并正式投稿发布到当前 B 站账号。',
          parameters: {
            'type': 'object',
            'properties': {
              'video_path': {'type': 'string', 'description': '本地 MP4/MKV 等视频文件路径'},
              'title': {'type': 'string', 'description': '视频标题'},
              'tid': {'type': 'integer', 'description': '目标投稿分区 tid'},
              'tags': {
                'type': 'array',
                'items': {'type': 'string'},
                'description': '标签数组，逗号分隔也可',
              },
              'desc': {'type': 'string', 'description': '视频简介'},
              'cover_path': {'type': 'string', 'description': '可选本地封面图路径'},
              'copyright': {'type': 'integer', 'description': '1=自制，2=转载'},
              'source': {'type': 'string', 'description': '转载来源说明'},
              'dynamic_text': {'type': 'string', 'description': '随投稿附带的粉丝动态文案'},
              'no_reprint': {'type': 'integer', 'description': '1=禁止未经授权转载'},
              'dtime': {'type': 'integer', 'description': '可选定时发布 Unix 秒级时间戳'},
              'up_close_danmu': {'type': 'boolean'},
              'up_close_reply': {'type': 'boolean'},
              'up_selection_reply': {'type': 'boolean'},
            },
            'required': ['video_path', 'title', 'tid'],
          },
        ),
        AgentToolSchema(
          name: 'bili_edit_video_info',
          description: '修改自己已发布或审核中视频的标题、简介、分区 tid、标签、封面、禁止转载、定时发布或弹幕/评论精选开关（会自动保留原分P信息）。',
          parameters: {
            'type': 'object',
            'properties': {
              'aid': {'type': 'integer', 'description': '要编辑的稿件 aid'},
              'title': {'type': 'string'},
              'desc': {'type': 'string'},
              'tid': {'type': 'integer'},
              'tags': {
                'type': 'array',
                'items': {'type': 'string'},
              },
              'cover_path': {'type': 'string', 'description': '可选新本地封面图路径'},
              'dynamic_text': {'type': 'string'},
              'no_reprint': {'type': 'integer'},
              'dtime': {'type': 'integer'},
              'up_close_danmu': {'type': 'boolean'},
              'up_close_reply': {'type': 'boolean'},
              'up_selection_reply': {'type': 'boolean'},
            },
            'required': ['aid'],
          },
        ),
        AgentToolSchema(
          name: 'bili_delete_manuscript',
          description: '删除自己的投稿稿件（高危不可逆操作；部分账号需短信验证码）。',
          parameters: {
            'type': 'object',
            'properties': {
              'aid': {'type': 'integer'},
              'sms_code': {'type': 'string', 'description': '可选短信验证码'},
            },
            'required': ['aid'],
          },
        ),
        AgentToolSchema(
          name: 'bili_manage_watch_later',
          description: '管理稍后再看：添加视频、删除指定视频、仅清除失效/已观看视频或全部清空。',
          parameters: {
            'type': 'object',
            'properties': {
              'action': {
                'type': 'string',
                'enum': ['add', 'delete', 'clear', 'clear_invalid', 'clear_viewed'],
              },
              'bvid': {'type': 'string', 'description': '视频 BV 号（add 时使用）'},
              'aid': {'type': 'integer', 'description': '视频 AV 号'},
              'aids': {'type': 'string', 'description': 'delete 时传入逗号分隔 aid，如 "123,456"'},
            },
            'required': ['action'],
          },
        ),
        AgentToolSchema(
          name: 'bili_manage_history',
          description: '管理观看历史：删除单条历史、清空历史（高危）、暂停或恢复记录历史。',
          parameters: {
            'type': 'object',
            'properties': {
              'action': {'type': 'string', 'enum': ['delete', 'clear', 'pause', 'resume']},
              'kid': {'type': 'string', 'description': 'delete 时传入 history 中的 kid 字符串'},
            },
            'required': ['action'],
          },
        ),
        AgentToolSchema(
          name: 'bili_manage_fav_folders',
          description: '全方位管理收藏内容：新建/编辑/删除收藏夹、清理失效视频、排序收藏夹或条目、移动/复制视频、订阅/取消订阅合集与外部收藏夹、收藏/取藏话题与专栏文章、收藏/取藏课程以及删除笔记。',
          parameters: {
            'type': 'object',
            'properties': {
              'action': {
                'type': 'string',
                'enum': [
                  'create',
                  'edit',
                  'delete',
                  'clean_invalid',
                  'sort_folders',
                  'sort_items',
                  'move',
                  'copy',
                  'fav_folder',
                  'unfav_folder',
                  'fav_season',
                  'unfav_season',
                  'add_topic',
                  'del_topic',
                  'like_topic',
                  'add_article',
                  'del_article',
                  'add_pugv',
                  'del_pugv',
                  'del_note',
                ],
              },
              'title': {'type': 'string', 'description': 'create/edit 收藏夹名称'},
              'intro': {'type': 'string', 'description': 'create/edit 简介'},
              'privacy': {'type': 'integer', 'description': '0=公开，1=私密'},
              'media_id': {'type': 'integer', 'description': '源/目标收藏夹 ID'},
              'target_media_id': {'type': 'integer', 'description': 'move/copy 目标收藏夹 ID'},
              'resources': {'type': 'string', 'description': 'move/copy 资源串，如 "aid:2"'},
              'sort': {'type': 'string', 'description': 'sort_folders/sort_items 逗号分隔排序串'},
              'season_id': {'type': 'integer', 'description': '合集或课程 season_id'},
              'topic_id': {'type': 'integer'},
              'like': {'type': 'boolean', 'description': 'like_topic 时 true=赞，false=取消'},
              'article_id': {'type': 'integer', 'description': '专栏 cv 号'},
              'note_ids': {'type': 'string', 'description': 'del_note 逗号分隔 note_id 或 cvid'},
              'is_publish_note': {'type': 'boolean', 'description': 'del_note 是否为公开发布的笔记'},
            },
            'required': ['action'],
          },
        ),
        AgentToolSchema(
          name: 'bili_interact_dynamic_and_danmaku',
          description: '全面互动动态与视频弹幕：赞动态、转发分享、发视频弹幕（含颜色/位置）、撤回刚发送的弹幕、点赞/取消赞弹幕、举报弹幕、修改稿件弹幕状态（保护/删除/恢复），以及增删云端弹幕屏蔽规则。',
          parameters: {
            'type': 'object',
            'properties': {
              'action': {
                'type': 'string',
                'enum': [
                  'thumb_dynamic',
                  'repost_dynamic',
                  'send_danmaku',
                  'recall_danmaku',
                  'like_danmaku',
                  'unlike_danmaku',
                  'report_danmaku',
                  'edit_danmaku_state',
                  'add_danmaku_block',
                  'del_danmaku_block',
                ],
              },
              'dyn_id': {'type': 'string', 'description': '动态 ID'},
              'up_mid': {'type': 'integer', 'description': '点赞对象 UP mid'},
              'bvid': {'type': 'string', 'description': '视频 BV 号（转发视频或操作视频弹幕时传）'},
              'cid': {'type': 'integer', 'description': '视频 cid（不传时可由 bvid 自动解析）'},
              'dmid': {'type': 'integer', 'description': '弹幕 dmid'},
              'dmids': {'type': 'array', 'items': {'type': 'integer'}, 'description': '批量修改弹幕状态 id 列表'},
              'state': {'type': 'integer', 'description': 'edit_danmaku_state: 0=恢复 1=删除 2=保护 3=取消保护'},
              'text': {'type': 'string', 'description': '转发附言/弹幕正文/举报说明/屏蔽词内容'},
              'progress_ms': {'type': 'integer', 'description': '弹幕出现时间（毫秒）'},
              'mode': {'type': 'integer', 'description': '1=滚动 4=底端 5=顶端'},
              'color': {'type': 'integer', 'description': '十进制颜色值，默认 16777215 白色'},
              'reason': {'type': 'integer', 'description': 'report_danmaku 原因枚举'},
              'block': {'type': 'boolean', 'description': 'report_danmaku 是否顺带屏蔽'},
              'filter_type': {'type': 'integer', 'description': 'add_danmaku_block: 0=关键词 1=正则 2=用户hash'},
              'filter_id': {'type': 'integer', 'description': 'del_danmaku_block 规则 id'},
            },
            'required': ['action'],
          },
        ),
        AgentToolSchema(
          name: 'bili_send_live_danmaku',
          description: '在指定 B 站直播间发送普通文本弹幕、直播间官方表情包 (`dm_type=1`) 或 @ 回复弹幕。',
          parameters: {
            'type': 'object',
            'properties': {
              'room_id': {'type': 'integer'},
              'msg': {'type': 'string', 'description': '弹幕文本，或表情包 emoticon_unique'},
              'dm_type': {'type': 'integer', 'description': '0=普通文本，1=表情包'},
              'reply_mid': {'type': 'integer'},
              'replay_dmid': {'type': 'string'},
            },
            'required': ['room_id', 'msg'],
          },
        ),
        AgentToolSchema(
          name: 'bili_manage_live',
          description: '直播间深层互动与管理：点赞直播间、佩戴/摘下/删除粉丝勋章、增删直播间屏蔽词、屏蔽/解封房内用户、设置直播间禁言等级。',
          parameters: {
            'type': 'object',
            'properties': {
              'action': {
                'type': 'string',
                'enum': [
                  'like_room',
                  'wear_medal',
                  'take_off_medal',
                  'del_medal',
                  'add_shield_keyword',
                  'del_shield_keyword',
                  'shield_user',
                  'set_silent',
                ],
              },
              'room_id': {'type': 'integer'},
              'anchor_id': {'type': 'integer'},
              'click_time': {'type': 'integer', 'description': 'like_room 点赞次数'},
              'medal_id': {'type': 'integer'},
              'keyword': {'type': 'string'},
              'uid': {'type': 'integer'},
              'shield': {'type': 'boolean'},
              'silent_type': {'type': 'string'},
              'level': {'type': 'integer'},
            },
            'required': ['action'],
          },
        ),
        AgentToolSchema(
          name: 'bili_manage_relation',
          description: '完整关注与关系分组管理：关注、取关、拉黑、取消拉黑、移除粉丝、设置特别关注/取消特别关注、创建/重命名/删除关注分组、以及调整用户的分组归属。',
          parameters: {
            'type': 'object',
            'properties': {
              'mid': {'type': 'integer', 'description': '目标用户 UID（分组本身操作可不填）'},
              'fids': {'type': 'string', 'description': 'set_user_groups 时逗号分隔目标 UID'},
              'tagids': {'type': 'string', 'description': 'set_user_groups 时逗号分隔 tagid，0=默认分组'},
              'tagid': {'type': 'integer', 'description': 'rename_group / delete_group 时组 ID'},
              'tag_name': {'type': 'string', 'description': 'create_group / rename_group 组名'},
              'action': {
                'type': 'string',
                'enum': [
                  'follow',
                  'unfollow',
                  'block',
                  'unblock',
                  'remove_fan',
                  'special_follow',
                  'unspecial_follow',
                  'create_group',
                  'rename_group',
                  'delete_group',
                  'set_user_groups',
                ],
              },
            },
            'required': ['action'],
          },
        ),
        AgentToolSchema(
          name: 'bili_manage_workshop_and_garb',
          description: '管理工坊、会员购/小店与个人空间装扮：收藏/取消收藏工坊作品、加减会员购心愿单、加入/删除购物车、领优惠券、取消待付款订单/确认收货、穿戴或卸下个人空间装扮。',
          parameters: {
            'type': 'object',
            'properties': {
              'action': {
                'type': 'string',
                'enum': [
                  'fav_workshop',
                  'unfav_workshop',
                  'toggle_wish',
                  'cart_add',
                  'cart_del',
                  'receive_coupon',
                  'cancel_order',
                  'confirm_receipt',
                  'dress_garb',
                  'take_off_garb',
                ],
              },
              'items_id': {'type': 'integer'},
              'sku_id': {'type': 'integer'},
              'shop_id': {'type': 'integer'},
              'count': {'type': 'integer'},
              'wish': {'type': 'boolean'},
              'cart_ids': {'type': 'array', 'items': {'type': 'integer'}},
              'coupon_id': {'type': 'string'},
              'coupon_source_id': {'type': 'string'},
              'order_id': {'type': 'integer'},
              'garb_id': {'type': 'string'},
              'image_id': {'type': 'string'},
            },
            'required': ['action'],
          },
        ),
        AgentToolSchema(
          name: 'bili_control_client',
          description:
              '在客户端前台或后台控制本地播放器、多任务小窗、画中画、主题模式与页面路由（跳转页面、打开视频/直播间/会员购/文件管家、开启小窗或应用内画中画、切换深浅主题、暂停/继续/跳转进度、立即刷新消息轮询）。',
          parameters: {
            'type': 'object',
            'properties': {
              'command': {
                'type': 'string',
                'enum': [
                  'navigate_route',
                  'open_video',
                  'open_live_room',
                  'open_mini_window',
                  'enter_pip',
                  'exit_pip',
                  'toggle_theme',
                  'open_mall',
                  'open_file_manager',
                  'player_pause',
                  'player_resume',
                  'player_seek',
                  'poll_notices_now',
                ],
              },
              'route': {
                'type': 'string',
                'description': '如 /home, /story, /workshop, /creator, /publishVideo, /fav, /history, /later, /mall, /fileManager',
              },
              'bvid': {'type': 'string', 'description': 'open_video 时传 BV 号'},
              'room_id': {'type': 'integer', 'description': 'open_live_room 时传直播间号'},
              'seconds': {'type': 'integer', 'description': 'player_seek 目标秒数'},
              'title': {'type': 'string', 'description': '可选：open_mini_window / enter_pip 小窗标题'},
              'theme_mode': {
                'type': 'string',
                'enum': ['light', 'dark', 'system'],
                'description': '可选：toggle_theme 指定切换到的目标主题模式',
              },
            },
            'required': ['command'],
          },
        ),
        AgentToolSchema(
          name: 'workspace_write_file',
          description: '向工作区或安全目录（workspace://, downloads://）创建或覆盖/追加文本文件（Markdown 报告、JSON 数据、字幕文稿、脚本等），并自动返回 SHA-256 校验值。',
          parameters: {
            'type': 'object',
            'properties': {
              'path': {'type': 'string', 'description': '目标 URI，如 workspace://weekly_report.md'},
              'content': {'type': 'string', 'description': '要写入的完整文本内容'},
              'mode': {'type': 'string', 'enum': ['overwrite', 'append'], 'description': '默认 overwrite'},
            },
            'required': ['path', 'content'],
          },
        ),
        AgentToolSchema(
          name: 'workspace_file_ops',
          description: '执行安全文件系统高级操作：创建目录、删除/重命名、ZIP 打包与解压、计算文件哈希校验，以及启停局域网 HTTP/WebDAV 文件桥共享。',
          parameters: {
            'type': 'object',
            'properties': {
              'action': {
                'type': 'string',
                'enum': [
                  'mkdir',
                  'delete',
                  'rename',
                  'checksums',
                  'zip_pack',
                  'unzip',
                  'bridge_status',
                  'start_bridge',
                  'stop_bridge',
                ],
              },
              'path': {'type': 'string', 'description': '源文件/目录 URI'},
              'dest_path': {'type': 'string', 'description': 'rename / zip_pack / unzip 时的目标 URI'},
              'allow_lan': {'type': 'boolean', 'description': 'start_bridge 时是否允许局域网接入'},
              'read_only': {'type': 'boolean', 'description': 'start_bridge 时是否只读模式'},
              'require_token': {'type': 'boolean', 'description': 'start_bridge 时是否启用 Bearer Token，默认 true'},
            },
            'required': ['action'],
          },
        ),
        AgentToolSchema(
          name: 'schedule_agent_task',
          description: '管理持久化的后台定时自动化任务（Cron / 间隔执行）：列出、创建、启停、立即触发或删除周期性巡检与整理任务（如每日早报、定时追番检查、评论/动态摘要写入工作区等）。',
          parameters: {
            'type': 'object',
            'properties': {
              'action': {
                'type': 'string',
                'enum': ['list', 'create', 'toggle', 'run_now', 'delete'],
              },
              'id': {'type': 'string', 'description': 'toggle / run_now / delete 时的任务 ID'},
              'name': {'type': 'string', 'description': 'create 时的任务名称'},
              'prompt': {'type': 'string', 'description': 'create 时到点自动执行给 Agent 的完整任务指令'},
              'interval_minutes': {'type': 'integer', 'description': 'create 时的执行周期（分钟），最小 5'},
              'allow_write': {'type': 'boolean', 'description': 'create 时是否允许定时任务执行写操作，默认 false'},
              'enabled': {'type': 'boolean', 'description': 'toggle / create 时是否启用'},
            },
            'required': ['action'],
          },
        ),
        AgentToolSchema(
          name: 'manage_custom_skill',
          description: '自我编写、更新、列出或删除本地用户自定义 Skill（SKILL.md），让 Agent 把复杂固定工作流固化为可复用的技能并在后续直接通过 use_skill 调用。',
          parameters: {
            'type': 'object',
            'properties': {
              'action': {'type': 'string', 'enum': ['list', 'save', 'delete']},
              'name': {'type': 'string', 'description': 'Skill 名称（英文短标识，如 daily_digest）'},
              'description': {'type': 'string', 'description': 'save 时的简短描述'},
              'when_to_use': {'type': 'string', 'description': 'save 时的适用场景说明'},
              'instructions': {'type': 'string', 'description': 'save 时的 SKILL.md 详细执行规范正文'},
              'tags': {
                'type': 'array',
                'items': {'type': 'string'},
                'description': '可选标签列表',
              },
            },
            'required': ['action'],
          },
        ),
        AgentToolSchema(
          name: 'bili_pgc_bangumi',
          description: 'B 站番剧/国创/影视全功能工具：查询放送新番时间表、我的追番/追剧列表、剧集详情评分，以及追番或取消追番。',
          parameters: {
            'type': 'object',
            'properties': {
              'mode': {
                'type': 'string',
                'enum': ['timeline', 'my_follows', 'detail', 'follow', 'unfollow'],
                'description': '默认 timeline',
              },
              'types': {'type': 'integer', 'description': 'timeline 分区：1番剧 3电影 4国创'},
              'pgc_type': {'type': 'integer', 'description': 'my_follows 分区：1追番 2追剧'},
              'season_id': {'type': 'integer', 'description': 'detail / follow / unfollow 时传剧集 season_id'},
              'ep_id': {'type': 'integer', 'description': 'detail 时可选传单集 ep_id'},
            },
          },
        ),
        AgentToolSchema(
          name: 'bili_download_video',
          description: '完整管理客户端离线缓存下载：查询队列/已完成列表，添加视频分P或番剧分集到下载队列，暂停/取消当前下载，或删除指定离线缓存任务。',
          parameters: {
            'type': 'object',
            'properties': {
              'action': {
                'type': 'string',
                'enum': ['status', 'download_video', 'download_bangumi', 'cancel', 'delete'],
                'description': '默认 status',
              },
              'bvid': {'type': 'string', 'description': 'download_video / delete 时传 BV 号'},
              'cid': {'type': 'integer', 'description': 'delete 时可选传精确 cid'},
              'page': {'type': 'integer', 'description': '分P序号（从 1 开始），默认 1'},
              'season_id': {'type': 'integer', 'description': 'download_bangumi 时番剧 season_id'},
              'ep_id': {'type': 'integer', 'description': 'download_bangumi 时剧集 ep_id'},
              'episode_index': {'type': 'integer', 'description': '第几集（1 基，未传 ep_id 时生效）'},
              'is_delete': {'type': 'boolean', 'description': 'cancel 时是否同时移除当前部分文件'},
              'quality_code': {'type': 'integer', 'description': '清晰度编码，如 80=1080P, 64=720P，默认 80'},
            },
          },
        ),
      ]);
    }

    if (allowSubagent) {
      list.addAll(const [
        AgentToolSchema(
          name: 'spawn_subagent',
          description: '派生一个具备独立上下文的子代理执行复杂或可并行的子任务（如深度考据多部视频或统计创作数据）。',
          parameters: {
            'type': 'object',
            'properties': {
              'role': {'type': 'string', 'description': '子代理角色名，如「视频考据专员」'},
              'task': {'type': 'string', 'description': '明确清晰的任务描述与要求返回内容'},
              'model_tier': {
                'type': 'string',
                'enum': ['default', 'fast'],
                'description': 'fast 优先走配置的低成本快速子代理路由',
              },
              'allow_write': {'type': 'boolean', 'description': '是否允许执行写操作，默认 false'},
              'background': {'type': 'boolean', 'description': '是否后台异步运行并立即返回 ID，默认 false 等待直出结果'},
            },
            'required': ['role', 'task'],
          },
        ),
        AgentToolSchema(
          name: 'check_subagent',
          description: '查询后台子代理的执行状态与产出结果。',
          parameters: {
            'type': 'object',
            'properties': {
              'subagent_id': {'type': 'string'},
            },
            'required': ['subagent_id'],
          },
        ),
      ]);
    }

    if (allowBurst) {
      list.add(
        const AgentToolSchema(
          name: 'dispatch_burst_replies',
          description: '触发多线程并发分片工人池以批量处理大量涌入的未读评论、@ 提及与私信（自动按用户/楼层分片去重，防连发撞车）。',
          parameters: {
            'type': 'object',
            'properties': {
              'sources': {
                'type': 'array',
                'items': {'type': 'string', 'enum': ['reply', 'at', 'dm']},
                'description': '拉取来源列表，默认 ["reply", "at", "dm"]',
              },
              'max_items': {'type': 'integer', 'description': '本次批处理最大拉取事件数，默认 40'},
              'concurrency': {'type': 'integer', 'description': '并发工人数 1~8，默认 4'},
              'extra_instruction': {'type': 'string', 'description': '给各分片工人的附加语气/筛选要求'},
            },
          },
        ),
      );
    }

    list.addAll(const [
      AgentToolSchema(
        name: 'linux_container_status',
        description: '查询虚拟 Debian Linux 容器与容器内 Antigravity ACP 启用/安装/运行状态（默认关闭）。',
        parameters: {'type': 'object', 'properties': {}},
      ),
      AgentToolSchema(
        name: 'agent_proxy_status',
        description: '查询 AI Agent 内置多内核代理（Mihomo/sing-box/Xray/FlClash/NekoBox）状态、节点白名单与分流规则概要（默认关闭）。',
        parameters: {'type': 'object', 'properties': {}},
      ),
    ]);

    if (allowWrite) {
      list.add(
        const AgentToolSchema(
          name: 'linux_exec',
          description: '在已开启的虚拟 Debian Linux 容器内执行 Shell 命令（用于移动/桌面终端任务或测试 agy）。',
          parameters: {
            'type': 'object',
            'properties': {
              'command': {'type': 'string', 'description': '要执行的 Bash/sh 命令'},
              'working_dir': {'type': 'string', 'description': '可选容器内工作目录'},
            },
            'required': ['command'],
          },
        ),
      );
    }

    if (includeMcp) {
      list.addAll(mcpManager.allToolSchemas);
    }

    return list;
  }

  Future<AgentToolExecutionResult> execute({
    required String toolName,
    required Map<String, dynamic> arguments,
    required AgentToolRuntimeCallbacks callbacks,
    required bool allowWrite,
    required bool allowSubagent,
    required bool allowBurst,
  }) async {
    try {
      if (toolName.startsWith('mcp__')) {
        final out = await mcpManager.callTool(toolName, arguments);
        callbacks.recordAudit(
          action: toolName,
          summary: '调用 MCP 工具 $toolName',
          detail: out,
        );
        return AgentToolExecutionResult(text: out);
      }

      final isEffectiveReadOnly = _isEffectiveReadOnlyCall(toolName, arguments);
      if (!isEffectiveReadOnly && !allowWrite && toolName != 'memory_write') {
        if (toolName != 'spawn_subagent' && toolName != 'dispatch_burst_replies') {
          return AgentToolExecutionResult(
            text: jsonEncode({'error': '当前子代理或安全策略未开放写工具: $toolName'}),
            isError: true,
          );
        }
      }

      if (!isEffectiveReadOnly &&
          toolName != 'memory_write' &&
          toolName != 'spawn_subagent' &&
          toolName != 'dispatch_burst_replies' &&
          callbacks.onSandboxIntercept != null) {
        final interceptReply =
            await callbacks.onSandboxIntercept!(toolName, arguments);
        if (interceptReply != null) {
          return AgentToolExecutionResult(text: interceptReply);
        }
      }

      switch (toolName) {
        case 'update_plan':
          return _updatePlan(arguments, callbacks);

        case 'workspace_list_files':
          return AgentToolExecutionResult(
            text: await WorkspaceFileTools.listFiles(arguments),
          );

        case 'workspace_read_file':
          return AgentToolExecutionResult(
            text: await WorkspaceFileTools.readFile(arguments),
          );

        case 'workspace_write_file':
          return await _workspaceWriteFile(arguments, callbacks);

        case 'workspace_file_ops':
          return await _workspaceFileOps(arguments, callbacks);

        case 'schedule_agent_task':
          return await _scheduleAgentTask(arguments, callbacks);

        case 'manage_custom_skill':
          return await _manageCustomSkill(arguments, callbacks);

        case 'use_skill':
          final name = arguments['skill_name']?.toString() ?? '';
          return AgentToolExecutionResult(text: await callbacks.useSkill(name));

        case 'memory_read':
          return AgentToolExecutionResult(
            text: await callbacks.memoryRead(arguments['key']?.toString()),
          );

        case 'memory_search':
          return AgentToolExecutionResult(
            text: await callbacks.memorySearch(
              arguments['query']?.toString() ?? '',
            ),
          );

        case 'memory_write':
          final key = arguments['key']?.toString() ?? '';
          final val = arguments['value']?.toString() ?? '';
          final tags = (arguments['tags'] as List?)?.map((e) => '$e').toList() ??
              const <String>[];
          return AgentToolExecutionResult(
            text: await callbacks.memoryWrite(key, val, tags),
          );

        case 'spawn_subagent':
          if (!allowSubagent) {
            return AgentToolExecutionResult(
              text: jsonEncode({'error': '已达到子代理最大嵌套深度上限，不能继续派生'}),
              isError: true,
            );
          }
          return AgentToolExecutionResult(
            text: await callbacks.spawnSubagent(
              role: arguments['role']?.toString() ?? '研究子代理',
              task: arguments['task']?.toString() ?? '',
              modelTier: arguments['model_tier']?.toString(),
              allowWrite: arguments['allow_write'] as bool? ?? false,
              background: arguments['background'] as bool? ?? false,
            ),
          );

        case 'check_subagent':
          return AgentToolExecutionResult(
            text: await callbacks.checkSubagent(
              arguments['subagent_id']?.toString() ?? '',
            ),
          );

        case 'dispatch_burst_replies':
          if (!allowBurst) {
            return AgentToolExecutionResult(
              text: jsonEncode({'error': '当前上下文禁止嵌套触发并发回复池'}),
              isError: true,
            );
          }
          final sources = (arguments['sources'] as List?)
                  ?.map((e) => '$e')
                  .toList() ??
              const ['reply', 'at', 'dm'];
          return AgentToolExecutionResult(
            text: await callbacks.dispatchBurstReplies(
              sources: sources,
              maxItems: (arguments['max_items'] as num?)?.toInt() ?? 40,
              concurrency: (arguments['concurrency'] as num?)?.toInt() ?? 4,
              extraInstruction:
                  arguments['extra_instruction']?.toString() ?? '',
            ),
          );

        case 'linux_container_status':
          final ctr = DebianContainerService.instance;
          final c = ctr.config.value;
          return AgentToolExecutionResult(
            text: jsonEncode({
              'enabled': c.enabled,
              'lifecycle': ctr.lifecycle.value.name,
              'suite': c.suite.codename,
              'arch': c.effectiveArch.debArch,
              'antigravity_installed': c.antigravityInstalled,
              'antigravity_version': c.antigravityVersion,
              'status_message': ctr.statusMessage.value,
            }),
          );

        case 'agent_proxy_status':
          final px = AgentProxyService.instance;
          final pc = px.config.value;
          return AgentToolExecutionResult(
            text: jsonEncode({
              'enabled': pc.enabled,
              'running': px.isRunning.value,
              'active_core': pc.activeCore.name,
              'core_installed': pc.activeInstalledCore != null,
              'routing_mode': pc.routingMode.name,
              'transparent_proxy': pc.transparentProxy,
              'only_whitelisted_nodes': pc.onlyWhitelistedNodes,
              'node_count': pc.nodes.length,
              'selectable_node_count': pc.effectiveSelectableNodes.length,
              'active_node': pc.activeNode?.name,
              'rule_count': pc.rules.length,
              'status_message': px.statusMessage.value,
            }),
          );

        case 'linux_exec':
          final cmd = arguments['command']?.toString() ?? '';
          final wd = arguments['working_dir']?.toString();
          final res = await DebianContainerService.instance.exec(
            cmd,
            workingDir: wd,
          );
          callbacks.recordAudit(
            action: 'linux_exec',
            summary: '容器命令: ${_clip(cmd, 60)}',
            detail: res.combinedOutput,
            success: res.ok,
          );
          return AgentToolExecutionResult(
            text: jsonEncode({
              'exit_code': res.exitCode,
              'backend': res.backendUsed,
              'duration_ms': res.durationMs,
              'stdout': res.stdout,
              'stderr': res.stderr,
            }),
            isError: !res.ok,
          );

        case 'bili_get_my_profile_and_stats':
          return await _getMyProfileAndStats();

        case 'bili_search_content':
          return await _searchContent(arguments);

        case 'bili_get_rcmd_and_story_feed':
          return await _getRcmdAndStoryFeed(arguments);

        case 'bili_get_hot_and_partition_videos':
          return await _getHotAndPartitionVideos(arguments);

        case 'bili_get_video_detail':
          return await _getVideoDetail(arguments);

        case 'bili_get_video_danmaku_and_subtitle':
          return await _getVideoDanmakuAndSubtitle(arguments);

        case 'bili_get_comments':
          return await _getComments(arguments);

        case 'bili_get_notifications':
          return await _getNotifications(arguments, callbacks);

        case 'bili_get_dm_sessions_and_history':
          return await _getDmSessionsAndHistory(arguments, callbacks);

        case 'bili_get_dynamic_feed':
          return await _getDynamicFeed(arguments);

        case 'bili_get_creator_manuscripts':
          return await _getCreatorManuscripts(arguments);

        case 'bili_get_watch_later':
          return await _getWatchLater(arguments);

        case 'bili_get_watch_history':
          return await _getWatchHistory(arguments);

        case 'bili_get_fav_folders_and_items':
          return await _getFavFoldersAndItems(arguments);

        case 'bili_get_user_space':
          return await _getUserSpace(arguments);

        case 'bili_get_live_status_and_following':
          return await _getLiveStatusAndFollowing(arguments);

        case 'bili_get_workshop_and_garb':
          return await _getWorkshopAndGarb(arguments);

        case 'bili_get_blacklist':
          return await _getBlacklist();

        case 'bili_get_client_state':
          return await _getClientState(arguments);

        case 'bili_get_agent_action_history':
          return await _getAgentActionHistory(arguments, callbacks);

        case 'bili_inspect_video':
          final videoRef = arguments['video_ref']?.toString() ?? '';
          final coarseFrames =
              (arguments['coarse_frames'] as num?)?.toInt() ?? 8;
          final outcome = await videoInspector.inspectOverview(
            videoRef: videoRef,
            coarseFrames: coarseFrames,
          );
          return AgentToolExecutionResult(
            text: outcome.summaryJson,
            media: outcome.frames,
          );

        case 'inspect_video_frames':
          final videoRef = arguments['video_ref']?.toString() ?? '';
          final startSec =
              (arguments['start_sec'] as num?)?.toDouble() ?? 0.0;
          final endSec =
              (arguments['end_sec'] as num?)?.toDouble() ?? (startSec + 8.0);
          final fps = (arguments['fps'] as num?)?.toDouble() ?? 2.0;
          final maxFrames = (arguments['max_frames'] as num?)?.toInt() ?? 12;
          final scaleWidth =
              (arguments['scale_width'] as num?)?.toInt() ?? 1280;
          final focusCrop = arguments['focus_crop']?.toString() ?? 'full';
          final outcome = await videoInspector.inspectFramesRange(
            videoRef: videoRef,
            startSec: startSec,
            endSec: endSec,
            fps: fps,
            maxFrames: maxFrames,
            scaleWidth: scaleWidth,
            focusCrop: focusCrop,
          );
          return AgentToolExecutionResult(
            text: outcome.summaryJson,
            media: outcome.frames,
          );

        case 'bili_like_coin_fav_triple':
          return await _likeCoinFavTriple(arguments, callbacks);

        case 'bili_follow_or_unfollow':
          return await _followOrUnfollow(arguments, callbacks);

        case 'bili_send_reply':
          return await _sendReply(arguments, callbacks);

        case 'bili_like_reply':
          return await _likeReply(arguments, callbacks);

        case 'bili_delete_reply':
          return await _deleteReply(arguments, callbacks);

        case 'bili_send_dm':
          return await _sendDm(arguments, callbacks);

        case 'bili_set_notice_state':
          return await _setNoticeState(arguments, callbacks);

        case 'bili_publish_dynamic':
          return await _publishDynamic(arguments, callbacks);

        case 'bili_delete_dynamic':
          return await _deleteDynamic(arguments, callbacks);

        case 'bili_publish_video':
          return await _publishVideo(arguments, callbacks);

        case 'bili_edit_video_info':
          return await _editVideoInfo(arguments, callbacks);

        case 'bili_delete_manuscript':
          return await _deleteManuscript(arguments, callbacks);

        case 'bili_manage_watch_later':
          return await _manageWatchLater(arguments, callbacks);

        case 'bili_manage_history':
          return await _manageHistory(arguments, callbacks);

        case 'bili_manage_fav_folders':
          return await _manageFavFolders(arguments, callbacks);

        case 'bili_interact_dynamic_and_danmaku':
          return await _interactDynamicAndDanmaku(arguments, callbacks);

        case 'bili_send_live_danmaku':
          return await _sendLiveDanmaku(arguments, callbacks);

        case 'bili_manage_relation':
          return await _manageRelation(arguments, callbacks);

        case 'bili_control_client':
          return await _controlClient(arguments, callbacks);

        case 'bili_read_article_or_dynamic':
          return await _readArticleOrDynamic(arguments);

        case 'bili_pgc_bangumi':
          return await _pgcBangumi(arguments, allowWrite: allowWrite, callbacks: callbacks);

        case 'bili_mall_query':
          return await _mallQuery(arguments);

        case 'bili_get_follow_and_fans':
          return await _getFollowAndFans(arguments);

        case 'bili_download_video':
          return await _downloadVideo(arguments, allowWrite: allowWrite, callbacks: callbacks);

        case 'bili_generate_share_card':
          return await _generateShareCard(arguments);

        case 'bili_get_emotes':
          final emRes = await BilibiliMediaSocialTools.getEmotes(arguments);
          return AgentToolExecutionResult(text: emRes.text, isError: emRes.isError);

        case 'bili_get_extended_social_info':
          final socRes =
              await BilibiliMediaSocialTools.getExtendedSocialInfo(arguments);
          return AgentToolExecutionResult(
            text: socRes.text,
            isError: socRes.isError,
          );

        case 'bili_upload_image':
          return await _uploadImage(arguments, callbacks);

        case 'bili_manage_reply':
          return await _manageReply(arguments, callbacks);

        case 'bili_manage_dm_and_notices':
          return await _manageDmAndNotices(arguments, callbacks);

        case 'bili_manage_dynamic':
          return await _manageDynamic(arguments, callbacks);

        case 'bili_manage_live':
          return await _manageLive(arguments, callbacks);

        case 'bili_manage_workshop_and_garb':
          return await _manageWorkshopAndGarb(arguments, callbacks);

        default:
          return AgentToolExecutionResult(
            text: jsonEncode({'error': '未知工具名: $toolName'}),
            isError: true,
          );
      }
    } catch (e) {
      return AgentToolExecutionResult(
        text: jsonEncode({'error': '执行 $toolName 异常: $e'}),
        isError: true,
      );
    }
  }

  Future<AgentToolExecutionResult> _getMyProfileAndStats() async {
    if (!Accounts.main.isLogin) {
      return AgentToolExecutionResult(
        text: jsonEncode({'logged_in': false, 'message': '当前客户端尚未登录 B 站账号'}),
      );
    }
    final infoRes = await UserHttp.userInfo();
    final statRes = await UserHttp.userStatOwner();
    final creatorRes = await CreatorHttp.indexV4();

    final info = switch (infoRes) {
      Success(:final response) => response,
      _ => null,
    };
    final stat = switch (statRes) {
      Success(:final response) => response,
      _ => null,
    };
    final creator = switch (creatorRes) {
      Success(:final response) => response,
      _ => null,
    };

    return AgentToolExecutionResult(
      text: jsonEncode({
        'logged_in': true,
        'mid': Accounts.main.mid,
        if (info != null) ...{
          'uname': info.uname,
          'coins': info.money,
          'vip_status': info.vipStatus,
          'level': info.levelInfo?.currentLevel,
        },
        if (stat != null) ...{
          'following': stat.following,
          'follower': stat.follower,
          'dynamic_count': stat.dynamicCount,
        },
        if (creator != null)
          'creator_stats': creator.stats
              .map(
                (s) => {
                  'title': s.title,
                  'latest': s.lastNum,
                  'thirty_days': s.thirtyNum,
                },
              )
              .toList(),
      }),
    );
  }

  Future<AgentToolExecutionResult> _searchContent(
    Map<String, dynamic> args,
  ) async {
    final res = await BilibiliMediaSocialTools.searchContent(args);
    return AgentToolExecutionResult(text: res.text, isError: res.isError);
  }

  Future<AgentToolExecutionResult> _getRcmdAndStoryFeed(
    Map<String, dynamic> args,
  ) async {
    final mode = args['mode']?.toString() ?? 'rcmd';
    final limit = ((args['limit'] as num?)?.toInt() ?? 12).clamp(1, 25);

    if (mode == 'story') {
      final res = await StoryHttp.storyFeed();
      if (res case Success(:final response)) {
        return AgentToolExecutionResult(
          text: jsonEncode({
            'mode': 'story',
            'items': response.items.take(limit).map(
                  (e) => {
                    'aid': e.aid,
                    'bvid': e.bvid,
                    'title': e.title,
                    'owner_name': e.ownerName,
                    'owner_mid': e.ownerMid,
                    'duration': e.duration,
                    'view': e.view,
                    'like': e.like,
                    'tname': e.tname,
                  },
                ).toList(),
          }),
        );
      }
      return AgentToolExecutionResult(
        text: jsonEncode({'error': (res as Error).errMsg}),
        isError: true,
      );
    }

    final res = await VideoHttp.rcmdVideoListApp(freshIdx: 1);
    if (res case Success(:final response)) {
      return AgentToolExecutionResult(
        text: jsonEncode({
          'mode': 'rcmd',
          'items': response.take(limit).map(
                (e) => {
                  'aid': e.aid,
                  'bvid': e.bvid,
                  'title': e.title,
                  'owner_name': e.owner.name,
                  'owner_mid': e.owner.mid,
                  'duration': e.duration,
                  'view': e.stat.view,
                  'danmaku': e.stat.danmu,
                  'tname': e.tname,
                  'tid': e.tid,
                },
              ).toList(),
        }),
      );
    }
    return AgentToolExecutionResult(
      text: jsonEncode({'error': (res as Error).errMsg}),
      isError: true,
    );
  }

  Future<AgentToolExecutionResult> _getHotAndPartitionVideos(
    Map<String, dynamic> args,
  ) async {
    final mode = args['mode']?.toString() ?? 'hot';
    final tid = (args['tid'] as num?)?.toInt() ?? 0;
    final page = ((args['page'] as num?)?.toInt() ?? 1).clamp(1, 50);
    final limit = ((args['limit'] as num?)?.toInt() ?? 15).clamp(1, 30);

    if (mode == 'list_partitions') {
      await PartitionUtils.syncLivePartitions();
      final tree = PartitionCatalog.liveTree;
      return AgentToolExecutionResult(
        text: jsonEncode({
          'synced_at': PartitionCatalog.lastSyncedAt?.toIso8601String(),
          'live_groups': tree.map((p) => {
                'tid': p.id,
                'name': p.name,
                'children': p.children
                    .map((c) => {'tid': c.id, 'name': c.name})
                    .toList(),
              }).toList(),
          'builtin_count': PartitionCatalog.builtinMap.length,
        }),
      );
    }

    if (mode == 'identify') {
      await PartitionUtils.syncLivePartitions();
      final title = args['title']?.toString() ?? '';
      final desc = args['desc']?.toString() ?? '';
      final tags = (args['tags'] as List?)?.map((e) => '$e').toList() ?? const <String>[];
      final suggestions = PartitionCatalog.predictPartitions(
        title: title,
        desc: desc,
        tags: tags,
        limit: 5,
      );
      return AgentToolExecutionResult(
        text: jsonEncode({
          'title': title,
          'suggestions': suggestions
              .map(
                (s) => {
                  'tid': s.tid,
                  'name': s.name,
                  'parent_name': s.parentName,
                  'display': s.displayLabel,
                  'score': s.score,
                  'matched_hint': s.matchedHint,
                },
              )
              .toList(),
        }),
      );
    }

    if (mode == 'partition' && tid > 0) {
      final res = await VideoHttp.dynamicRegion(rid: tid, pn: page, ps: limit);
      if (res case Success(:final response)) {
        return AgentToolExecutionResult(
          text: jsonEncode({
            'mode': 'partition',
            'tid': tid,
            'partition_name': PartitionUtils.resolveDisplayName(tid: tid),
            'items': response
                .take(limit)
                .map(
                  (v) => {
                    'aid': v.aid,
                    'bvid': v.bvid,
                    'title': v.title,
                    'owner': v.owner.name,
                    'owner_mid': v.owner.mid,
                    'tid': v.resolvedTid,
                    'tname': v.resolvedTname,
                    'view': v.stat.view,
                    'danmaku': v.stat.danmu,
                    'duration': v.duration,
                  },
                )
                .toList(),
          }),
        );
      }
      return AgentToolExecutionResult(
        text: jsonEncode({'error': (res as Error).errMsg}),
        isError: true,
      );
    }

    if (mode == 'rank') {
      final res = await VideoHttp.getRankVideoList(tid > 0 ? tid : 0);
      if (res case Success(:final response)) {
        return AgentToolExecutionResult(
          text: jsonEncode({
            'mode': 'rank',
            'rid': tid,
            'partition_name':
                tid > 0 ? PartitionUtils.resolveDisplayName(tid: tid) : '全站',
            'items': response
                .take(limit)
                .map(
                  (v) => {
                    'aid': v.aid,
                    'bvid': v.bvid,
                    'title': v.title,
                    'owner': v.owner.name,
                    'owner_mid': v.owner.mid,
                    'tid': v.resolvedTid,
                    'tname': v.resolvedTname,
                    'view': v.stat.view,
                    'danmaku': v.stat.danmu,
                    'duration': v.duration,
                  },
                )
                .toList(),
          }),
        );
      }
      return AgentToolExecutionResult(
        text: jsonEncode({'error': (res as Error).errMsg}),
        isError: true,
      );
    }

    final hotRes = await VideoHttp.hotVideoList(pn: page, ps: limit);
    if (hotRes case Success(:final response)) {
      return AgentToolExecutionResult(
        text: jsonEncode({
          'mode': 'hot',
          'page': page,
          'items': response
              .take(limit)
              .map(
                (v) => {
                  'aid': v.aid,
                  'bvid': v.bvid,
                  'title': v.title,
                  'owner': v.owner.name,
                  'owner_mid': v.owner.mid,
                  'tid': v.resolvedTid,
                  'tname': v.resolvedTname,
                  'view': v.stat.view,
                  'danmaku': v.stat.danmu,
                  'duration': v.duration,
                },
              )
              .toList(),
        }),
      );
    }
    return AgentToolExecutionResult(
      text: jsonEncode({'error': (hotRes as Error).errMsg}),
      isError: true,
    );
  }

  Future<AgentToolExecutionResult> _getVideoDetail(
    Map<String, dynamic> args,
  ) async {
    var bvid = _extractBvid(args['bvid']?.toString());
    final aid = (args['aid'] as num?)?.toInt();
    if (bvid == null && aid != null && aid > 0) {
      bvid = IdUtils.av2bv(aid);
    }
    if (bvid == null || bvid.isEmpty) {
      return AgentToolExecutionResult(
        text: jsonEncode({'error': '请提供有效的 bvid 或 aid'}),
        isError: true,
      );
    }
    final res = await VideoHttp.videoIntro(bvid: bvid);
    if (res case Success(:final response)) {
      final cid = response.cid ?? response.pages?.firstOrNull?.cid;
      ({String total, String count})? online;
      List<String> tagNames = const [];
      if (cid != null && cid > 0) {
        await Future.wait([
          VideoHttp.onlineTotalDetailed(
            aid: response.aid,
            bvid: bvid,
            cid: cid,
          ).then((r) {
            if (r case Success(:final response)) online = response;
          }).catchError((_) {}),
          UserHttp.videoTags(bvid: bvid, cid: cid).then((r) {
            if (r case Success(:final response) when response != null) {
              tagNames = response
                  .map((e) => e.tagName ?? '')
                  .where((e) => e.isNotEmpty)
                  .toList();
            }
          }).catchError((_) {}),
        ]);
      }
      final resolvedTname = response.resolvedTname;
      return AgentToolExecutionResult(
        text: jsonEncode({
          'aid': response.aid,
          'bvid': response.bvid,
          'title': response.title,
          'tid': response.tid,
          'tid_v2': response.tidV2,
          'tname': resolvedTname,
          'partition_path': PartitionCatalog.resolveFullPath(
            tid: response.tid,
            tidV2: response.tidV2,
            tname: response.tname,
            tnameV2: response.tnameV2,
          ),
          'duration': response.duration,
          'desc': response.desc,
          'tags': tagNames,
          if (online != null)
            'online_watching': {
              'total': online!.total,
              'web_count': online!.count,
            },
          'owner': {
            'mid': response.owner?.mid,
            'name': response.owner?.name,
          },
          'stat': {
            'view': response.stat?.view,
            'danmaku': response.stat?.danmaku,
            'reply': response.stat?.reply,
            'favorite': response.stat?.favorite,
            'coin': response.stat?.coin,
            'share': response.stat?.share,
            'like': response.stat?.like,
            'now_rank': response.stat?.nowRank,
            'his_rank': response.stat?.hisRank,
          },
          'pages': response.pages
              ?.map(
                (p) => {'cid': p.cid, 'page': p.page, 'part': p.part},
              )
              .toList(),
        }),
      );
    }
    return AgentToolExecutionResult(
      text: jsonEncode({'error': (res as Error).errMsg}),
      isError: true,
    );
  }

  Future<AgentToolExecutionResult> _getVideoDanmakuAndSubtitle(
    Map<String, dynamic> args,
  ) async {
    var bvid = _extractBvid(args['bvid']?.toString());
    int? aid = (args['aid'] as num?)?.toInt();
    if (bvid == null && aid != null && aid > 0) {
      bvid = IdUtils.av2bv(aid);
    }
    if (bvid == null || bvid.isEmpty) {
      return AgentToolExecutionResult(
        text: jsonEncode({'error': '请提供有效的 bvid 或 aid'}),
        isError: true,
      );
    }
    aid ??= IdUtils.bv2av(bvid);
    final segIdx = ((args['segment_index'] as num?)?.toInt() ?? 1).clamp(1, 30);
    final limit = ((args['limit'] as num?)?.toInt() ?? 40).clamp(1, 100);
    final fetchSubtitle = args['fetch_subtitle'] as bool? ?? true;
    final subStartSec = (args['sub_start_sec'] as num?)?.toDouble();
    final subEndSec = (args['sub_end_sec'] as num?)?.toDouble();
    final maxChars = ((args['max_chars'] as num?)?.toInt() ?? 6000).clamp(500, 30000);
    final saveTranscriptPath = args['save_transcript_path']?.toString();

    final result = await BilibiliExtraTools.fetchDanmakuSubtitleAndSponsor(
      bvid: bvid,
      aid: aid,
      segmentIndex: segIdx,
      danmakuLimit: limit,
      fetchSubtitle: fetchSubtitle,
      subStartSec: subStartSec,
      subEndSec: subEndSec,
      maxChars: maxChars,
      saveTranscriptPath: saveTranscriptPath,
    );
    return AgentToolExecutionResult(
      text: jsonEncode(result),
      isError: result.containsKey('error'),
    );
  }

  Future<void> _ensureOwnManuscriptsCached() async {
    final now = DateTime.now();
    if (_ownAidCacheAt != null &&
        now.difference(_ownAidCacheAt!).inMinutes < 5) {
      return;
    }
    if (!Accounts.main.isLogin) return;
    try {
      final res = await CreatorHttp.manuscripts(ps: 30)
          .timeout(const Duration(seconds: 4));
      if (res case Success(:final response)) {
        _ownAidCache
          ..clear()
          ..addAll(response.items.map((e) => e.aid));
        for (final item in response.items) {
          _aidOwnerCache[item.aid] = Accounts.main.mid;
        }
        _ownAidCacheAt = now;
      }
    } catch (_) {}
  }

  /// 判断 oid 是否属于当前登录账号自己发布的内容：
  /// true=自己的稿件/动态；false=第三方内容；null=未知/未登录
  Future<bool?> _isOwnContent({
    required int oid,
    required int businessId,
  }) async {
    if (!Accounts.main.isLogin || oid <= 0) return null;
    final selfMid = Accounts.main.mid;
    if (businessId == 1) {
      await _ensureOwnManuscriptsCached();
      if (_ownAidCache.contains(oid)) return true;
      final cachedOwner = _aidOwnerCache[oid];
      if (cachedOwner != null) return cachedOwner == selfMid;
      try {
        final res = await VideoHttp.videoIntro(bvid: IdUtils.av2bv(oid))
            .timeout(const Duration(seconds: 4));
        if (res case Success(:final response)) {
          final ownerMid = response.owner?.mid;
          if (ownerMid != null && ownerMid > 0) {
            _aidOwnerCache[oid] = ownerMid;
            return ownerMid == selfMid;
          }
        }
      } catch (_) {}
      return null;
    }
    return null;
  }

  Map<String, dynamic> _replyToAgentMap(
    ReplyInfo r, {
    required int oid,
    required int type,
    required int selfMid,
    bool includeSubReplies = false,
  }) {
    final mid = r.mid.toInt();
    return {
      'rpid': r.id.toInt(),
      'oid': oid,
      if (type == 1) 'bvid': IdUtils.av2bv(oid),
      'type': type,
      'mid': mid,
      'is_self': selfMid > 0 && mid == selfMid,
      'root': r.root.toInt(),
      'parent': r.parent.toInt(),
      'ctime': r.ctime.toInt(),
      'user_name': r.member.name,
      'message': r.content.message,
      'like': r.like.toInt(),
      'sub_reply_count': r.count.toInt(),
      if (includeSubReplies && r.replies.isNotEmpty)
        'sub_replies': r.replies.take(5).map((sub) {
          final subMid = sub.mid.toInt();
          return {
            'rpid': sub.id.toInt(),
            'oid': oid,
            'type': type,
            'mid': subMid,
            'is_self': selfMid > 0 && subMid == selfMid,
            'root': sub.root.toInt(),
            'parent': sub.parent.toInt(),
            'ctime': sub.ctime.toInt(),
            'user_name': sub.member.name,
            'message': sub.content.message,
            'like': sub.like.toInt(),
          };
        }).toList(),
    };
  }

  Future<AgentToolExecutionResult> _getComments(
    Map<String, dynamic> args,
  ) async {
    int oid = (args['oid'] as num?)?.toInt() ?? 0;
    final bvid = _extractBvid(args['bvid']?.toString());
    if (oid <= 0 && bvid != null) {
      oid = IdUtils.bv2av(bvid);
    }
    if (oid <= 0) {
      return AgentToolExecutionResult(
        text: jsonEncode({'error': '请提供有效的 oid 或 bvid'}),
        isError: true,
      );
    }
    final type = (args['type'] as num?)?.toInt() ?? 1;
    final root = (args['root'] as num?)?.toInt() ?? 0;
    final rpid = (args['rpid'] as num?)?.toInt() ?? 0;
    final hot = args['hot'] as bool? ?? true;
    final limit = ((args['limit'] as num?)?.toInt() ?? 20).clamp(1, 50);
    final selfMid = Accounts.main.isLogin ? Accounts.main.mid : 0;
    final mode = hot ? Mode.MAIN_LIST_HOT : Mode.MAIN_LIST_TIME;

    if (root > 0) {
      final res = await ReplyGrpc.detailList(
        type: type,
        oid: oid,
        root: root,
        rpid: rpid,
        mode: mode,
        offset: null,
      );
      if (res case Success(:final response)) {
        final rootReply = response.root;
        final subList = rootReply.replies
            .take(limit)
            .map(
              (r) => _replyToAgentMap(
                r,
                oid: oid,
                type: type,
                selfMid: selfMid,
              ),
            )
            .toList();
        return AgentToolExecutionResult(
          text: jsonEncode({
            'oid': oid,
            if (type == 1) 'bvid': IdUtils.av2bv(oid),
            'type': type,
            'self_mid': selfMid,
            'root_comment': _replyToAgentMap(
              rootReply,
              oid: oid,
              type: type,
              selfMid: selfMid,
            ),
            'sub_replies': subList,
          }),
        );
      }
      return AgentToolExecutionResult(
        text: jsonEncode({'error': (res as Error).errMsg}),
        isError: true,
      );
    }

    final res = await ReplyGrpc.mainList(
      type: type,
      oid: oid,
      mode: mode,
      offset: null,
    );
    if (res case Success(:final response)) {
      final list = response.replies
          .take(limit)
          .map(
            (r) => _replyToAgentMap(
              r,
              oid: oid,
              type: type,
              selfMid: selfMid,
              includeSubReplies: true,
            ),
          )
          .toList();
      return AgentToolExecutionResult(
        text: jsonEncode({
          'oid': oid,
          if (type == 1) 'bvid': IdUtils.av2bv(oid),
          'type': type,
          'self_mid': selfMid,
          'replies': list,
        }),
      );
    }
    return AgentToolExecutionResult(
      text: jsonEncode({'error': (res as Error).errMsg}),
      isError: true,
    );
  }

  Future<AgentToolExecutionResult> _getNotifications(
    Map<String, dynamic> args,
    AgentToolRuntimeCallbacks callbacks,
  ) async {
    if (!Accounts.main.isLogin) {
      return AgentToolExecutionResult(
        text: jsonEncode({'error': '账号未登录'}),
        isError: true,
      );
    }
    final ch = args['channel']?.toString() ?? 'all';
    final limit = ((args['limit'] as num?)?.toInt() ?? 15).clamp(1, 40);
    final selfMid = Accounts.main.mid;
    final out = <String, dynamic>{'self_mid': selfMid};

    final unreadRes = await MsgHttp.msgFeedUnread();
    if (unreadRes case Success(:final response)) {
      out['unread_summary'] = {
        'reply': response.reply,
        'at': response.at,
        'like': response.like,
        'sys_msg': response.sysMsg,
      };
    }

    if (ch == 'all' || ch == 'reply') {
      final res = await MsgHttp.msgFeedReplyMe();
      if (res case Success(:final response)) {
        final rawItems = (response.items ?? const []).take(limit).toList();
        final replyOut = <Map<String, dynamic>>[];
        int ownerChecks = 0;
        for (final e in rawItems) {
          final eventKey = 'reply_${e.id}';
          final senderMid = e.user?.mid ?? 0;
          final subjectId = e.item?.subjectId ?? 0;
          final bizId = e.item?.businessId ?? 1;
          bool? isOwnContent;
          if (senderMid != selfMid && subjectId > 0 && ownerChecks < 12) {
            ownerChecks++;
            isOwnContent = await _isOwnContent(
              oid: subjectId,
              businessId: bizId,
            );
          }
          final hasParent =
              (e.item?.rootId ?? 0) > 0 || (e.item?.targetId ?? 0) > 0;
          final isThirdPartyThread = isOwnContent == false && hasParent;
          replyOut.add({
            'id': e.id,
            'event_key': eventKey,
            'already_processed': callbacks.isEventProcessed(eventKey),
            'is_self': senderMid == selfMid,
            'is_own_content': isOwnContent,
            'is_third_party_thread': isThirdPartyThread,
            'sender_mid': senderMid,
            'sender_name': e.user?.nickname,
            'content': e.item?.sourceContent,
            'target_content': e.item?.targetReplyContent,
            'subject_id': e.item?.subjectId,
            if (bizId == 1 && subjectId > 0)
              'bvid': IdUtils.av2bv(subjectId),
            'root_id': e.item?.rootId,
            'target_id': e.item?.targetId,
            'source_id': e.item?.sourceId,
            'business_id': e.item?.businessId,
            'business': e.item?.business,
            'reply_time': e.replyTime,
          });
        }
        out['reply_me'] = replyOut;
      }
    }

    if (ch == 'all' || ch == 'at') {
      final res = await MsgHttp.msgFeedAtMe();
      if (res case Success(:final response)) {
        out['at_me'] = (response.items ?? const []).take(limit).map((e) {
          final eventKey = 'at_${e.id}';
          final senderMid = e.user?.mid ?? 0;
          return {
            'id': e.id,
            'event_key': eventKey,
            'already_processed': callbacks.isEventProcessed(eventKey),
            'is_self': senderMid == selfMid,
            'sender_mid': senderMid,
            'sender_name': e.user?.nickname,
            'content': e.item?.sourceContent,
            'subject_id': e.item?.subjectId,
            'root_id': e.item?.rootId,
            'target_id': e.item?.targetId,
            'source_id': e.item?.sourceId,
            'business_id': e.item?.businessId,
            'business': e.item?.business,
            'at_time': e.atTime,
          };
        }).toList();
      }
    }

    if (ch == 'like') {
      final res = await MsgHttp.msgFeedLikeMe();
      if (res case Success(:final response)) {
        final totalLikes = response.total?.items ?? const [];
        out['like_me_count'] = totalLikes.length;
      }
    }

    if (ch == 'sys') {
      final res = await MsgHttp.msgFeedNotify();
      if (res case Success(:final response)) {
        out['sys_msg'] = (response ?? const [])
            .take(limit)
            .map((e) => {'title': e.title, 'content': e.content, 'time': e.timeAt})
            .toList();
      }
    }

    return AgentToolExecutionResult(text: jsonEncode(out));
  }

  Future<AgentToolExecutionResult> _getDmSessionsAndHistory(
    Map<String, dynamic> args,
    AgentToolRuntimeCallbacks callbacks,
  ) async {
    if (!Accounts.main.isLogin) {
      return AgentToolExecutionResult(
        text: jsonEncode({'error': '账号未登录'}),
        isError: true,
      );
    }
    final selfMid = Accounts.main.mid;
    final talkerId = (args['talker_id'] as num?)?.toInt();
    final limit = ((args['limit'] as num?)?.toInt() ?? 15).clamp(1, 30);

    final out = <String, dynamic>{'self_mid': selfMid};
    final sessRes = await ImGrpc.sessionMain();
    if (sessRes case Success(:final response)) {
      out['sessions'] = response.sessions
          .where((s) => s.id.privateId.hasTalkerUid())
          .take(limit)
          .map(
            (s) => {
              'talker_id': s.id.privateId.talkerUid.toInt(),
              'name': s.sessionInfo.sessionName,
              'unread_count': s.hasUnread() ? s.unread.number.toInt() : 0,
              'last_msg': s.msgSummary.rawMsg,
              'is_muted': s.isMuted,
            },
          )
          .toList();
    }

    if (talkerId != null && talkerId > 0) {
      final msgRes = await ImGrpc.syncFetchSessionMsgs(talkerId: talkerId);
      if (msgRes case Success(:final response)) {
        out['history'] = response.messages.take(limit).map((m) {
          final sender = m.senderUid.toInt();
          final seq = m.msgSeqno.toInt();
          final eventKey = 'dm_${talkerId}_$seq';
          return {
            'sender_uid': sender,
            'is_self': sender == selfMid,
            'msg_seqno': seq,
            'event_key': eventKey,
            'already_processed': callbacks.isEventProcessed(eventKey),
            'content': m.content,
            'timestamp': m.timestamp.toInt(),
          };
        }).toList();
      }
    }

    return AgentToolExecutionResult(text: jsonEncode(out));
  }

  Future<AgentToolExecutionResult> _getDynamicFeed(
    Map<String, dynamic> args,
  ) async {
    final hostMid = (args['host_mid'] as num?)?.toInt();
    final limit = ((args['limit'] as num?)?.toInt() ?? 15).clamp(1, 30);
    final res = await DynamicsHttp.followDynamic(
      hostMid: hostMid,
      type: hostMid != null ? DynamicsTabType.up : DynamicsTabType.all,
    );
    if (res case Success(:final response)) {
      final items = (response.items ?? const []).take(limit).map((d) {
        final author = d.modules.moduleAuthor?.name;
        final text = d.modules.moduleDynamic?.desc?.text ??
            d.modules.moduleDynamic?.major?.opus?.summary?.text ??
            '';
        final arc = d.modules.moduleDynamic?.major?.archive;
        return {
          'dyn_id': '${d.idStr}',
          'type': d.type,
          'author': author,
          'author_mid': d.modules.moduleAuthor?.mid,
          'text': text.length > 260 ? '${text.substring(0, 260)}...' : text,
          if (arc != null)
            'video': {'bvid': arc.bvid, 'aid': arc.aid, 'title': arc.title},
          'rid_str': d.basic?.ridStr,
          'comment_type': d.basic?.commentType,
          'comment_id_str': d.basic?.commentIdStr,
        };
      }).toList();
      return AgentToolExecutionResult(text: jsonEncode({'items': items}));
    }
    return AgentToolExecutionResult(
      text: jsonEncode({'error': (res as Error).errMsg}),
      isError: true,
    );
  }

  Future<AgentToolExecutionResult> _getCreatorManuscripts(
    Map<String, dynamic> args,
  ) async {
    if (!Accounts.main.isLogin) {
      return AgentToolExecutionResult(
        text: jsonEncode({'error': '账号未登录'}),
        isError: true,
      );
    }
    final aid = (args['aid'] as num?)?.toInt();
    if (aid != null && aid > 0) {
      final viewRes = await CreatorHttp.archiveView(aid);
      final limitRes = await CreatorHttp.limitReasons(aid);
      final aiRes = await CreatorHttp.videoAiStatus(aid);
      if (viewRes case Success(:final response)) {
        return AgentToolExecutionResult(
          text: jsonEncode({
            'aid': response.aid,
            'bvid': response.bvid,
            'title': response.title,
            'tid': response.tid,
            'tags': response.tags,
            'desc': response.desc,
            'cover': response.cover,
            'videos': response.videos
                .map(
                  (v) => {
                    'cid': v.cid,
                    'title': v.title,
                    'filename': v.filename,
                  },
                )
                .toList(),
            if (limitRes case Success(:final response))
              'limit_reasons': response,
            if (aiRes case Success(:final response)) 'ai_status': response,
          }),
        );
      }
      return AgentToolExecutionResult(
        text: jsonEncode({'error': (viewRes as Error).errMsg}),
        isError: true,
      );
    }

    final status = args['status']?.toString() ?? 'all';
    final limit = ((args['limit'] as num?)?.toInt() ?? 15).clamp(1, 30);
    final res = await CreatorHttp.manuscripts(ps: limit, status: status);
    if (res case Success(:final response)) {
      return AgentToolExecutionResult(
        text: jsonEncode({
          'total': response.total,
          'items': response.items
              .map(
                (m) => {
                  'aid': m.aid,
                  'bvid': m.bvid,
                  'title': m.title,
                  'tid': m.tid,
                  'state': m.state,
                  'state_desc': m.stateDesc,
                  if (m.rejectReason.isNotEmpty) 'reject_reason': m.rejectReason,
                  'view': m.stat.view,
                  'like': m.stat.like,
                  'coin': m.stat.coin,
                  'favorite': m.stat.favorite,
                  'reply': m.stat.reply,
                },
              )
              .toList(),
        }),
      );
    }
    return AgentToolExecutionResult(
      text: jsonEncode({'error': (res as Error).errMsg}),
      isError: true,
    );
  }

  Future<AgentToolExecutionResult> _likeCoinFavTriple(
    Map<String, dynamic> args,
    AgentToolRuntimeCallbacks callbacks,
  ) async {
    if (!Accounts.main.isLogin) {
      return AgentToolExecutionResult(
        text: jsonEncode({'error': '未登录 B 站账号'}),
        isError: true,
      );
    }
    var bvid = _extractBvid(args['bvid']?.toString());
    final rawAid = (args['aid'] as num?)?.toInt();
    if (bvid == null && rawAid != null && rawAid > 0) {
      bvid = IdUtils.av2bv(rawAid);
    }
    final action = args['action']?.toString() ?? 'like';
    final resolvedAid = rawAid ?? (bvid != null ? IdUtils.bv2av(bvid) : null);
    if (bvid == null &&
        !(const {'feed_dislike', 'feed_dislike_cancel'}.contains(action) &&
            resolvedAid != null)) {
      return AgentToolExecutionResult(
        text: jsonEncode({'error': '缺少有效 bvid 或 aid'}),
        isError: true,
      );
    }
    final targetLabel = bvid ?? 'aid=${resolvedAid ?? 0}';
    final guard = await callbacks.guardWriteAction(
      toolName: 'bili_like_coin_fav_triple',
      dedupKey: '${action}_$targetLabel',
      summary: '对 $targetLabel 执行 $action',
      isHighRisk: action == 'coin' || action == 'triple',
    );
    if (!guard.allowed) {
      return AgentToolExecutionResult(
        text: jsonEncode({'skipped': true, 'reason': guard.reason}),
      );
    }

    late LoadingState res;
    switch (action) {
      case 'like':
        res = await VideoHttp.likeVideo(bvid: bvid!, type: false);
      case 'unlike':
        res = await VideoHttp.likeVideo(bvid: bvid!, type: true);
      case 'dislike':
        res = await VideoHttp.dislikeVideo(bvid: bvid!, type: false);
      case 'cancel_dislike':
        res = await VideoHttp.dislikeVideo(bvid: bvid!, type: true);
      case 'feed_dislike':
        final fbId = (args['feedback_id'] as num?)?.toInt();
        res = await VideoHttp.feedDislike(
          goto: args['goto']?.toString() ?? 'av',
          id: resolvedAid ?? 0,
          reasonId: fbId == null ? ((args['reason_id'] as num?)?.toInt() ?? 1) : null,
          feedbackId: fbId,
        );
      case 'feed_dislike_cancel':
        final fbId = (args['feedback_id'] as num?)?.toInt();
        res = await VideoHttp.feedDislikeCancel(
          goto: args['goto']?.toString() ?? 'av',
          id: resolvedAid ?? 0,
          reasonId: fbId == null ? ((args['reason_id'] as num?)?.toInt() ?? 1) : null,
          feedbackId: fbId,
        );
      case 'coin':
        res = await VideoHttp.coinVideo(
          bvid: bvid!,
          multiply: (args['coin_count'] as num?)?.toInt() ?? 1,
        );
      case 'triple':
        res = await VideoHttp.ugcTriple(bvid: bvid!);
      case 'fav':
        final aid = resolvedAid ?? IdUtils.bv2av(bvid!);
        var mediaIds = args['media_ids']?.toString().trim() ?? '';
        if (mediaIds.isEmpty) {
          final foldersRes = await FavHttp.allFavFolders(Accounts.main.mid);
          if (foldersRes case Success(:final response)) {
            final firstId = response.list?.firstOrNull?.id;
            if (firstId == null) {
              return AgentToolExecutionResult(
                text: jsonEncode({'error': '未找到可用收藏夹'}),
                isError: true,
              );
            }
            mediaIds = '$firstId';
          } else {
            res = foldersRes;
            break;
          }
        }
        res = await FavHttp.favVideo(
          resources: '$aid:2',
          addIds: mediaIds,
        );
      case 'unfav':
        final aid = resolvedAid ?? IdUtils.bv2av(bvid!);
        final mediaIds = args['media_ids']?.toString().trim() ?? '';
        if (mediaIds.isNotEmpty) {
          res = await FavHttp.favVideo(
            resources: '$aid:2',
            delIds: mediaIds,
          );
        } else {
          res = await FavHttp.unfavAll(rid: aid, type: 2);
        }
      default:
        return AgentToolExecutionResult(
          text: jsonEncode({'error': '不支持的操作: $action'}),
          isError: true,
        );
    }

    final ok = res is Success;
    callbacks.recordAudit(
      action: 'video_$action',
      summary: '${ok ? '成功' : '失败'}: 对 $targetLabel 执行 $action',
      targetId: targetLabel,
      success: ok,
      detail: res is Error ? res.errMsg : null,
    );
    return AgentToolExecutionResult(
      text: jsonEncode({
        'success': ok,
        if (bvid != null) 'bvid': bvid,
        if (resolvedAid != null) 'aid': resolvedAid,
        'action': action,
        if (res is Error) 'error': res.errMsg,
      }),
      isError: !ok,
    );
  }

  Future<AgentToolExecutionResult> _followOrUnfollow(
    Map<String, dynamic> args,
    AgentToolRuntimeCallbacks callbacks,
  ) async {
    if (!Accounts.main.isLogin) {
      return AgentToolExecutionResult(
        text: jsonEncode({'error': '未登录 B 站账号'}),
        isError: true,
      );
    }
    final mid = (args['mid'] as num?)?.toInt() ?? 0;
    final follow = args['follow'] as bool? ?? true;
    final guard = await callbacks.guardWriteAction(
      toolName: 'bili_follow_or_unfollow',
      dedupKey: '${follow ? 'follow' : 'unfollow'}_$mid',
      summary: '${follow ? '关注' : '取关'} 用户 mid=$mid',
      isHighRisk: !follow,
    );
    if (!guard.allowed) {
      return AgentToolExecutionResult(
        text: jsonEncode({'skipped': true, 'reason': guard.reason}),
      );
    }
    final res = await VideoHttp.relationMod(
      mid: mid,
      act: follow ? 1 : 2,
      reSrc: 11,
    );
    final ok = res is Success;
    callbacks.recordAudit(
      action: follow ? 'follow' : 'unfollow',
      summary: '${follow ? '关注' : '取消关注'} mid=$mid',
      targetId: '$mid',
      success: ok,
      detail: res is Error ? res.errMsg : null,
    );
    return AgentToolExecutionResult(
      text: jsonEncode({
        'success': ok,
        if (res is Error) 'error': res.errMsg,
      }),
      isError: !ok,
    );
  }

  Future<AgentToolExecutionResult> _sendReply(
    Map<String, dynamic> args,
    AgentToolRuntimeCallbacks callbacks,
  ) async {
    if (!Accounts.main.isLogin) {
      return AgentToolExecutionResult(
        text: jsonEncode({'error': '未登录 B 站账号'}),
        isError: true,
      );
    }
    int oid = (args['oid'] as num?)?.toInt() ?? 0;
    final bvid = _extractBvid(args['bvid']?.toString());
    if (oid <= 0 && bvid != null) {
      oid = IdUtils.bv2av(bvid);
    }
    final type = (args['type'] as num?)?.toInt() ?? 1;
    final root = (args['root'] as num?)?.toInt();
    final parent = (args['parent'] as num?)?.toInt();
    final message = args['message']?.toString().trim() ?? '';
    final eventKey = args['event_key']?.toString() ??
        (parent != null
            ? 'reply_sent_${oid}_$parent'
            : 'reply_post_${oid}_${message.hashCode}');

    if (oid <= 0 || message.isEmpty) {
      return AgentToolExecutionResult(
        text: jsonEncode({'error': '缺少有效 oid 或评论正文'}),
        isError: true,
      );
    }

    final isMainSurf =
        (root == null || root == 0) && (parent == null || parent == 0);
    if (callbacks.checkAutonomousPolicy != null) {
      if (isMainSurf) {
        final policyCheck = await callbacks.checkAutonomousPolicy!(
          'surf_main_comment',
          '在 oid=$oid 发表主评论: ${_clip(message, 40)}',
        );
        if (!policyCheck.allowed) {
          return AgentToolExecutionResult(
            text: jsonEncode({'skipped': true, 'reason': policyCheck.reason}),
          );
        }
      } else {
        final ownContent = await _isOwnContent(oid: oid, businessId: type);
        if (ownContent != true) {
          final policyCheck = await callbacks.checkAutonomousPolicy!(
            'third_party_reply',
            '在他人内容 oid=$oid 楼中楼回复 (root=$root, parent=$parent): ${_clip(message, 40)}',
          );
          if (!policyCheck.allowed) {
            return AgentToolExecutionResult(
              text: jsonEncode({'skipped': true, 'reason': policyCheck.reason}),
            );
          }
        }
      }
    }

    final guard = await callbacks.guardWriteAction(
      toolName: 'bili_send_reply',
      dedupKey: eventKey,
      summary: '在 oid=$oid 发表评论: ${_clip(message, 40)}',
    );
    if (!guard.allowed) {
      return AgentToolExecutionResult(
        text: jsonEncode({'skipped': true, 'reason': guard.reason}),
      );
    }

    List<Map<String, dynamic>>? replyPics;
    final rawImagePaths = args['image_paths'] as List?;
    if (rawImagePaths != null && rawImagePaths.isNotEmpty) {
      final up = await BilibiliMediaSocialTools.uploadPictures(
        rawImagePaths,
        biz: 'reply',
      );
      if (up.error != null) {
        return AgentToolExecutionResult(
          text: jsonEncode({'error': up.error}),
          isError: true,
        );
      }
      replyPics = up.uploaded
          .map(
            (e) => <String, dynamic>{
              'img_width': e['img_width'],
              'img_height': e['img_height'],
              'img_size': e['img_size'],
              'img_src': e['img_src'],
            },
          )
          .toList();
    }

    Map<String, int>? atNameToMid;
    if (args['at_name_to_mid'] is Map) {
      atNameToMid = <String, int>{};
      (args['at_name_to_mid'] as Map).forEach((k, v) {
        final midVal = v is num ? v.toInt() : int.tryParse('$v');
        if (midVal != null && midVal > 0 && '$k'.isNotEmpty) {
          atNameToMid!['$k'] = midVal;
        }
      });
    }

    final res = await VideoHttp.replyAdd(
      type: type,
      oid: oid,
      message: message,
      root: root,
      parent: parent,
      pictures: replyPics,
      syncToDynamic: args['sync_to_dynamic'] as bool? ?? false,
      atNameToMid: atNameToMid,
    );
    final ok = res is Success;
    final rpid = switch (res) {
      Success(:final response) => response?.id.toInt(),
      _ => null,
    };
    final resolvedBvid = type == 1 ? (bvid ?? IdUtils.av2bv(oid)) : bvid;
    callbacks.recordAudit(
      action: 'send_reply',
      summary:
          '${resolvedBvid ?? 'oid=$oid'}${rpid != null ? ' rpid=$rpid' : ''}: ${_clip(message, 40)}',
      targetId: (rpid != null && rpid > 0) ? '$rpid' : '${parent ?? oid}',
      success: ok,
      detail: ok
          ? jsonEncode({
              'oid': oid,
              'bvid': ?resolvedBvid,
              'type': type,
              if (rpid != null && rpid > 0) 'rpid': rpid,
              if (root != null && root > 0) 'root': root,
              if (parent != null && parent > 0) 'parent': parent,
              'message': message,
            })
          : (res is Error ? res.errMsg : null),
    );
    return AgentToolExecutionResult(
      text: jsonEncode({
        'success': ok,
        'oid': oid,
        'bvid': ?resolvedBvid,
        'type': type,
        if (rpid != null && rpid > 0) 'rpid': rpid,
        if (res is Error) 'error': res.errMsg,
      }),
      isError: !ok,
    );
  }

  Future<AgentToolExecutionResult> _deleteReply(
    Map<String, dynamic> args,
    AgentToolRuntimeCallbacks callbacks,
  ) async {
    if (!Accounts.main.isLogin) {
      return AgentToolExecutionResult(
        text: jsonEncode({'error': '未登录 B 站账号'}),
        isError: true,
      );
    }
    final targets = <({int oid, String? bvid, int type, int rpid})>[];
    void addTarget(Map<String, dynamic> m) {
      int oid = (m['oid'] as num?)?.toInt() ?? 0;
      final bv = _extractBvid(m['bvid']?.toString());
      if (oid <= 0 && bv != null) {
        oid = IdUtils.bv2av(bv);
      }
      final type = (m['type'] as num?)?.toInt() ?? 1;
      final rpid = (m['rpid'] as num?)?.toInt() ??
          int.tryParse(m['rpid']?.toString() ?? '') ??
          0;
      if (oid > 0 && rpid > 0) {
        targets.add((
          oid: oid,
          bvid: type == 1 ? (bv ?? IdUtils.av2bv(oid)) : bv,
          type: type,
          rpid: rpid,
        ));
      }
    }

    final rawItems = args['items'];
    if (rawItems is List) {
      for (final item in rawItems.whereType<Map>()) {
        addTarget(item.cast<String, dynamic>());
      }
    }
    if (targets.isEmpty) {
      addTarget(args);
    }

    if (targets.isEmpty) {
      return AgentToolExecutionResult(
        text: jsonEncode({
          'error': '请提供有效的 oid(或 bvid) 与 rpid，或传 items 批量列表',
        }),
        isError: true,
      );
    }

    final batch = targets.take(30).toList();
    final guard = await callbacks.guardWriteAction(
      toolName: 'bili_delete_reply',
      dedupKey:
          'del_reply_${batch.map((e) => '${e.oid}_${e.rpid}').join(',').hashCode}_${DateTime.now().millisecondsSinceEpoch ~/ 3000}',
      summary: batch.length == 1
          ? '删除评论 rpid=${batch.first.rpid} (oid=${batch.first.oid})'
          : '批量删除 ${batch.length} 条评论 (rpids: ${batch.map((e) => e.rpid).take(4).join(", ")})',
      isHighRisk: true,
    );
    if (!guard.allowed) {
      return AgentToolExecutionResult(
        text: jsonEncode({'skipped': true, 'reason': guard.reason}),
      );
    }

    final results = <Map<String, dynamic>>[];
    int deletedCount = 0;
    int failedCount = 0;
    for (int i = 0; i < batch.length; i++) {
      final t = batch[i];
      if (i > 0) {
        await Future<void>.delayed(const Duration(milliseconds: 250));
      }
      final res = await VideoHttp.replyDel(
        type: t.type,
        oid: t.oid,
        rpid: t.rpid,
      );
      final ok = res is Success;
      if (ok) {
        deletedCount++;
      } else {
        failedCount++;
      }
      callbacks.recordAudit(
        action: 'delete_reply',
        summary:
            '${ok ? '已删评论' : '删评失败'} ${t.bvid ?? 'oid=${t.oid}'} rpid=${t.rpid}',
        targetId: '${t.rpid}',
        success: ok,
        detail: jsonEncode({
          'oid': t.oid,
          if (t.bvid != null) 'bvid': t.bvid,
          'type': t.type,
          'rpid': t.rpid,
          if (res is Error) 'error': res.errMsg,
        }),
      );
      results.add({
        'oid': t.oid,
        if (t.bvid != null) 'bvid': t.bvid,
        'type': t.type,
        'rpid': t.rpid,
        'success': ok,
        if (res is Error) 'error': res.errMsg,
      });
    }

    return AgentToolExecutionResult(
      text: jsonEncode({
        'success': failedCount == 0,
        'deleted_count': deletedCount,
        'failed_count': failedCount,
        'results': results,
      }),
      isError: deletedCount == 0 && failedCount > 0,
    );
  }

  Future<AgentToolExecutionResult> _likeReply(
    Map<String, dynamic> args,
    AgentToolRuntimeCallbacks callbacks,
  ) async {
    if (!Accounts.main.isLogin) {
      return AgentToolExecutionResult(
        text: jsonEncode({'error': '未登录 B 站账号'}),
        isError: true,
      );
    }
    final oid = (args['oid'] as num?)?.toInt() ?? 0;
    final rpid = (args['rpid'] as num?)?.toInt() ?? 0;
    final type = (args['type'] as num?)?.toInt() ?? 1;
    final like = args['like'] as bool? ?? true;
    final res = await ReplyHttp.likeReply(
      type: type,
      oid: oid,
      rpid: rpid,
      action: like ? 1 : 0,
    );
    final ok = res is Success;
    callbacks.recordAudit(
      action: 'like_reply',
      summary: '${like ? '赞' : '取消赞'}评论 rpid=$rpid',
      targetId: '$rpid',
      success: ok,
    );
    return AgentToolExecutionResult(
      text: jsonEncode({'success': ok, if (res is Error) 'error': res.errMsg}),
      isError: !ok,
    );
  }

  Future<AgentToolExecutionResult> _sendDm(
    Map<String, dynamic> args,
    AgentToolRuntimeCallbacks callbacks,
  ) async {
    if (!Accounts.main.isLogin) {
      return AgentToolExecutionResult(
        text: jsonEncode({'error': '未登录'}),
        isError: true,
      );
    }
    final receiverMid = (args['receiver_mid'] as num?)?.toInt() ?? 0;
    final msgTypeRaw = args['msg_type']?.toString() ?? 'text';
    final content = args['content']?.toString().trim() ?? '';
    final imagePath = args['image_path']?.toString().trim() ?? '';
    final msgKey = args['msg_key']?.toString().trim() ?? '';

    if (receiverMid <= 0 || receiverMid == Accounts.main.mid) {
      return AgentToolExecutionResult(
        text: jsonEncode({'error': '无效接收者或不能给自己发私信'}),
        isError: true,
      );
    }
    if (msgTypeRaw == 'withdraw' && msgKey.isEmpty) {
      return AgentToolExecutionResult(
        text: jsonEncode({'error': '撤回私信请传入 msg_key'}),
        isError: true,
      );
    }
    if (msgTypeRaw == 'image' && imagePath.isEmpty && content.isEmpty) {
      return AgentToolExecutionResult(
        text: jsonEncode({'error': '发送私信图片请传入 image_path'}),
        isError: true,
      );
    }
    if (msgTypeRaw == 'text' && content.isEmpty) {
      return AgentToolExecutionResult(
        text: jsonEncode({'error': '发送文本私信不能为空'}),
        isError: true,
      );
    }

    final eventKey =
        args['event_key']?.toString() ??
        'dm_${msgTypeRaw}_${receiverMid}_${(msgKey.isNotEmpty ? msgKey : (imagePath.isNotEmpty ? imagePath : content)).hashCode}';

    final guard = await callbacks.guardWriteAction(
      toolName: 'bili_send_dm',
      dedupKey: eventKey,
      summary: msgTypeRaw == 'withdraw'
          ? '撤回私信 mid=$receiverMid msg_key=$msgKey'
          : '发私信($msgTypeRaw)给 mid=$receiverMid: ${_clip(content.isNotEmpty ? content : imagePath, 40)}',
    );
    if (!guard.allowed) {
      return AgentToolExecutionResult(
        text: jsonEncode({'skipped': true, 'reason': guard.reason}),
      );
    }

    late MsgType grpcType;
    late String encodedPayload;
    switch (msgTypeRaw) {
      case 'withdraw':
        grpcType = MsgType.EN_MSG_TYPE_DRAW_BACK;
        encodedPayload = msgKey;
      case 'image':
        final up = await BilibiliMediaSocialTools.uploadPictures(
          [imagePath.isNotEmpty ? imagePath : content],
          biz: 'im',
        );
        if (up.error != null) {
          return AgentToolExecutionResult(
            text: jsonEncode({'error': up.error}),
            isError: true,
          );
        }
        final pic = up.uploaded.first;
        grpcType = MsgType.EN_MSG_TYPE_PIC;
        encodedPayload = jsonEncode({
          'url': pic['url'],
          'height': pic['height'],
          'width': pic['width'],
          'imageType': pic['imageType'],
          'original': 1,
          'size': pic['size'],
        });
      case 'custom_face':
        grpcType = MsgType.EN_MSG_TYPE_CUSTOM_FACE;
        encodedPayload = content.startsWith('{')
            ? content
            : jsonEncode({'url': content});
      default:
        grpcType = MsgType.EN_MSG_TYPE_TEXT;
        encodedPayload = jsonEncode({'content': content});
    }

    final res = await ImGrpc.sendMsg(
      senderUid: Accounts.main.mid,
      receiverId: receiverMid,
      content: encodedPayload,
      msgType: grpcType,
    );
    final ok = res is Success;
    final sentMsgKey = res.dataOrNull?.msgKey.toString();
    callbacks.recordAudit(
      action: msgTypeRaw == 'withdraw' ? 'withdraw_dm' : 'send_dm',
      summary: msgTypeRaw == 'withdraw'
          ? '撤回发往 mid=$receiverMid 的私信 msg_key=$msgKey'
          : '向 mid=$receiverMid 发私信($msgTypeRaw): ${_clip(content.isNotEmpty ? content : imagePath, 40)}',
      targetId: '$receiverMid',
      success: ok,
      detail: res is Error ? res.errMsg : (sentMsgKey != null ? 'msg_key=$sentMsgKey' : null),
    );
    return AgentToolExecutionResult(
      text: jsonEncode({
        'success': ok,
        'msg_type': msgTypeRaw,
        if (sentMsgKey != null && sentMsgKey.isNotEmpty) 'msg_key': sentMsgKey,
        if (res is Error) 'error': res.errMsg,
      }),
      isError: !ok,
    );
  }

  Future<AgentToolExecutionResult> _setNoticeState(
    Map<String, dynamic> args,
    AgentToolRuntimeCallbacks callbacks,
  ) async {
    final id = (args['id'] as num?)?.toInt() ?? 0;
    final state = (args['notice_state'] as num?)?.toInt() ?? 1;
    final res = await MsgHttp.msgSetNotice(id: id, noticeState: state);
    final ok = res is Success;
    callbacks.recordAudit(
      action: 'set_notice_state',
      summary: '设置通知 #$id 状态=$state',
      targetId: '$id',
      success: ok,
    );
    return AgentToolExecutionResult(
      text: jsonEncode({'success': ok, if (res is Error) 'error': res.errMsg}),
      isError: !ok,
    );
  }

  Future<AgentToolExecutionResult> _publishDynamic(
    Map<String, dynamic> args,
    AgentToolRuntimeCallbacks callbacks,
  ) async {
    if (!Accounts.main.isLogin) {
      return AgentToolExecutionResult(
        text: jsonEncode({'error': '未登录 B 站账号'}),
        isError: true,
      );
    }
    final text = args['text']?.toString().trim() ?? '';
    if (text.isEmpty) {
      return AgentToolExecutionResult(
        text: jsonEncode({'error': '动态内容不能为空'}),
        isError: true,
      );
    }
    if (callbacks.checkAutonomousPolicy != null) {
      final policyCheck = await callbacks.checkAutonomousPolicy!(
        'publish_dynamic',
        '发布动态: ${_clip(text, 45)}',
      );
      if (!policyCheck.allowed) {
        return AgentToolExecutionResult(
          text: jsonEncode({'skipped': true, 'reason': policyCheck.reason}),
        );
      }
    }
    final guard = await callbacks.guardWriteAction(
      toolName: 'bili_publish_dynamic',
      dedupKey: 'dyn_${text.hashCode}_${DateTime.now().minute}',
      summary: '发布动态: ${_clip(text, 45)}',
    );
    if (!guard.allowed) {
      return AgentToolExecutionResult(
        text: jsonEncode({'skipped': true, 'reason': guard.reason}),
      );
    }
    List<Map<String, dynamic>>? pics;
    final rawImgPaths = args['image_paths'] as List?;
    if (rawImgPaths != null && rawImgPaths.isNotEmpty) {
      final up = await BilibiliMediaSocialTools.uploadPictures(
        rawImgPaths.take(9).toList(),
        biz: 'new_dyn',
      );
      if (up.error != null) {
        return AgentToolExecutionResult(
          text: jsonEncode({'error': up.error}),
          isError: true,
        );
      }
      pics = up.uploaded
          .map(
            (e) => <String, dynamic>{
              'img_width': e['img_width'],
              'img_height': e['img_height'],
              'img_size': e['img_size'],
              'img_src': e['img_src'],
            },
          )
          .toList();
    }
    final topicId = (args['topic_id'] as num?)?.toInt();
    final topicName = args['topic_name']?.toString().trim() ?? '';
    final topic = (topicId != null && topicId > 0 && topicName.isNotEmpty)
        ? Pair<int, String>(first: topicId, second: topicName)
        : null;
    final reserveSid = (args['reserve_sid'] as num?)?.toInt();
    final res = await DynamicsHttp.createDynamic(
      mid: Accounts.main.mid,
      rawText: text,
      dynType: 4,
      pics: pics,
      title: args['title']?.toString(),
      publishTime: (args['publish_time'] as num?)?.toInt(),
      privatePub: (args['private_pub'] as num?)?.toInt(),
      replyOption: BilibiliMediaSocialTools.parseReplyOption(
        args['reply_option']?.toString(),
      ),
      topic: topic,
      attachCard: reserveSid != null && reserveSid > 0
          ? {
              'common_card': {
                'type': 14,
                'biz_id': reserveSid,
                'reserve_source': 0,
                'reserve_lottery': 0,
              },
            }
          : null,
    );
    final ok = res is Success;
    String? dynId;
    if (res case Success(:final response) when response != null) {
      dynId = (response['dyn_id_str'] ?? response['dyn_id'])?.toString();
    }
    callbacks.recordAudit(
      action: 'publish_dynamic',
      summary: '发布 B 站动态: ${_clip(text, 45)}',
      targetId: dynId,
      success: ok,
      detail: ok
          ? jsonEncode({
              if (dynId != null && dynId.isNotEmpty) 'dyn_id': dynId,
              'text': text,
            })
          : (res is Error ? res.errMsg : null),
    );
    return AgentToolExecutionResult(
      text: jsonEncode({
        'success': ok,
        if (dynId != null && dynId.isNotEmpty) 'dyn_id': dynId,
        if (res case Success(:final response)) 'data': response,
        if (res is Error) 'error': res.errMsg,
      }),
      isError: !ok,
    );
  }

  Future<AgentToolExecutionResult> _deleteDynamic(
    Map<String, dynamic> args,
    AgentToolRuntimeCallbacks callbacks,
  ) async {
    if (!Accounts.main.isLogin) {
      return AgentToolExecutionResult(
        text: jsonEncode({'error': '未登录 B 站账号'}),
        isError: true,
      );
    }
    final dynId = args['dyn_id']?.toString().trim() ?? '';
    if (dynId.isEmpty) {
      return AgentToolExecutionResult(
        text: jsonEncode({'error': '请提供有效的 dyn_id'}),
        isError: true,
      );
    }
    final guard = await callbacks.guardWriteAction(
      toolName: 'bili_delete_dynamic',
      dedupKey: 'del_dyn_$dynId',
      summary: '删除动态 dyn_id=$dynId',
      isHighRisk: true,
    );
    if (!guard.allowed) {
      return AgentToolExecutionResult(
        text: jsonEncode({'skipped': true, 'reason': guard.reason}),
      );
    }
    final res = await MsgHttp.removeDynamic(dynIdStr: dynId);
    final ok = res is Success;
    callbacks.recordAudit(
      action: 'delete_dynamic',
      summary: '${ok ? '已删动态' : '删动态失败'} dyn_id=$dynId',
      targetId: dynId,
      success: ok,
      detail: jsonEncode({
        'dyn_id': dynId,
        if (res is Error) 'error': res.errMsg,
      }),
    );
    return AgentToolExecutionResult(
      text: jsonEncode({
        'success': ok,
        'dyn_id': dynId,
        if (res is Error) 'error': res.errMsg,
      }),
      isError: !ok,
    );
  }

  Future<AgentToolExecutionResult> _publishVideo(
    Map<String, dynamic> args,
    AgentToolRuntimeCallbacks callbacks,
  ) async {
    if (!Accounts.main.isLogin) {
      return AgentToolExecutionResult(
        text: jsonEncode({'error': '未登录 B 站账号'}),
        isError: true,
      );
    }
    final videoPath = args['video_path']?.toString() ?? '';
    final title = args['title']?.toString().trim() ?? '';
    final tid = (args['tid'] as num?)?.toInt() ?? 0;
    final tagsRaw = args['tags'];
    final tags = tagsRaw is List
        ? tagsRaw.map((e) => '$e').where((e) => e.trim().isNotEmpty).join(',')
        : (tagsRaw?.toString() ?? '日常');
    final desc = args['desc']?.toString() ?? '';
    final coverPath = args['cover_path']?.toString() ?? '';
    final copyright = (args['copyright'] as num?)?.toInt() ?? 1;
    final source = args['source']?.toString() ?? '';
    final dynamicText = args['dynamic_text']?.toString() ?? '';

    final videoFile = File(videoPath);
    if (!videoFile.existsSync()) {
      return AgentToolExecutionResult(
        text: jsonEncode({'error': '本地视频文件不存在: $videoPath'}),
        isError: true,
      );
    }

    final guard = await callbacks.guardWriteAction(
      toolName: 'bili_publish_video',
      dedupKey: 'upload_${videoFile.path}_${title.hashCode}',
      summary: '上传并投稿发布视频《$title》(tid=$tid)',
      isHighRisk: true,
    );
    if (!guard.allowed) {
      return AgentToolExecutionResult(
        text: jsonEncode({'skipped': true, 'reason': guard.reason}),
      );
    }

    String coverUrl = '';
    if (coverPath.isNotEmpty && File(coverPath).existsSync()) {
      final coverRes = await CreatorHttp.uploadCover(File(coverPath));
      if (coverRes case Success(:final response)) {
        coverUrl = response;
      }
    }

    final upos = UposUploadService();
    final uploaded = await upos.uploadVideoFile(videoFile);
    final submitRes = await CreatorHttp.submitArchiveAdd(
      title: title,
      tid: tid,
      tag: tags.isEmpty ? '日常' : tags,
      desc: desc,
      cover: coverUrl,
      copyright: copyright,
      source: source,
      dynamicText: dynamicText,
      noReprint: (args['no_reprint'] as num?)?.toInt() ?? 0,
      dTime: (args['dtime'] as num?)?.toInt() ?? 0,
      upCloseDanmu: args['up_close_danmu'] as bool? ?? false,
      upCloseReply: args['up_close_reply'] as bool? ?? false,
      upSelectionReply: args['up_selection_reply'] as bool? ?? false,
      videos: [
        ArchiveVideoPart(
          filename: uploaded.filename,
          title: title,
        ),
      ],
    );

    final ok = submitRes is Success;
    callbacks.recordAudit(
      action: 'publish_video',
      summary: '投稿《$title》(${ok ? 'aid=${(submitRes as Success).response}' : '失败'})',
      targetId: ok ? '${(submitRes as Success).response}' : null,
      success: ok,
      detail: submitRes is Error ? submitRes.errMsg : null,
    );
    return AgentToolExecutionResult(
      text: jsonEncode({
        'success': ok,
        if (submitRes case Success(:final response)) 'aid': response,
        'uploaded_filename': uploaded.filename,
        if (submitRes is Error) 'error': submitRes.errMsg,
      }),
      isError: !ok,
    );
  }

  Future<AgentToolExecutionResult> _editVideoInfo(
    Map<String, dynamic> args,
    AgentToolRuntimeCallbacks callbacks,
  ) async {
    if (!Accounts.main.isLogin) {
      return AgentToolExecutionResult(
        text: jsonEncode({'error': '未登录 B 站账号'}),
        isError: true,
      );
    }
    final aid = (args['aid'] as num?)?.toInt() ?? 0;
    if (aid <= 0) {
      return AgentToolExecutionResult(
        text: jsonEncode({'error': '缺少有效 aid'}),
        isError: true,
      );
    }
    final guard = await callbacks.guardWriteAction(
      toolName: 'bili_edit_video_info',
      dedupKey: 'edit_${aid}_${args['title'] ?? ''}',
      summary: '编辑稿件 aid=$aid 信息',
      isHighRisk: true,
    );
    if (!guard.allowed) {
      return AgentToolExecutionResult(
        text: jsonEncode({'skipped': true, 'reason': guard.reason}),
      );
    }

    final origRes = await CreatorHttp.archiveView(aid);
    if (origRes case Error(:final errMsg)) {
      return AgentToolExecutionResult(
        text: jsonEncode({'error': '读取原稿件信息失败: $errMsg'}),
        isError: true,
      );
    }
    final orig = (origRes as Success<ArchiveViewDetail>).response;

    String coverUrl = orig.cover;
    final coverPath = args['cover_path']?.toString() ?? '';
    if (coverPath.isNotEmpty && File(coverPath).existsSync()) {
      final up = await CreatorHttp.uploadCover(File(coverPath));
      if (up case Success(:final response)) coverUrl = response;
    }

    final newTags = args['tags'] is List
        ? (args['tags'] as List).map((e) => '$e').join(',')
        : orig.tags.join(',');

    final editRes = await CreatorHttp.submitArchiveEdit(
      aid: aid,
      title: args['title']?.toString().trim().isNotEmpty == true
          ? args['title'].toString().trim()
          : orig.title,
      tid: (args['tid'] as num?)?.toInt() ?? orig.tid,
      tag: newTags,
      desc: args['desc']?.toString() ?? orig.desc,
      cover: coverUrl,
      copyright: orig.copyright,
      source: orig.source,
      noReprint: (args['no_reprint'] as num?)?.toInt() ?? orig.noReprint,
      dynamicText: args['dynamic_text']?.toString() ?? orig.dynamicText,
      dTime: (args['dtime'] as num?)?.toInt() ?? orig.dTime,
      upCloseDanmu: args['up_close_danmu'] as bool? ?? orig.upCloseDanmu,
      upCloseReply: args['up_close_reply'] as bool? ?? orig.upCloseReply,
      upSelectionReply:
          args['up_selection_reply'] as bool? ?? orig.upSelectionReply,
      videos: orig.videos,
    );

    final ok = editRes is Success;
    callbacks.recordAudit(
      action: 'edit_video_info',
      summary: '编辑稿件 aid=$aid',
      targetId: '$aid',
      success: ok,
      detail: editRes is Error ? editRes.errMsg : null,
    );
    return AgentToolExecutionResult(
      text: jsonEncode({'success': ok, if (editRes is Error) 'error': editRes.errMsg}),
      isError: !ok,
    );
  }

  Future<AgentToolExecutionResult> _deleteManuscript(
    Map<String, dynamic> args,
    AgentToolRuntimeCallbacks callbacks,
  ) async {
    if (!Accounts.main.isLogin) {
      return AgentToolExecutionResult(
        text: jsonEncode({'error': '未登录 B 站账号'}),
        isError: true,
      );
    }
    final aid = (args['aid'] as num?)?.toInt() ?? 0;
    final smsCode = args['sms_code']?.toString() ?? '';
    final guard = await callbacks.guardWriteAction(
      toolName: 'bili_delete_manuscript',
      dedupKey: 'del_$aid',
      summary: '删除稿件 aid=$aid',
      isHighRisk: true,
    );
    if (!guard.allowed) {
      return AgentToolExecutionResult(
        text: jsonEncode({'skipped': true, 'reason': guard.reason}),
      );
    }
    final res = await CreatorHttp.deleteArchive(aid, smsCode: smsCode);
    final ok = res is Success;
    callbacks.recordAudit(
      action: 'delete_manuscript',
      summary: '删除稿件 aid=$aid',
      targetId: '$aid',
      success: ok,
      detail: res is Error ? res.errMsg : null,
    );
    return AgentToolExecutionResult(
      text: jsonEncode({'success': ok, if (res is Error) 'error': res.errMsg}),
      isError: !ok,
    );
  }

  // ==================== 全量客户端只读与控制扩展实现 ====================

  Future<AgentToolExecutionResult> _getWatchLater(
    Map<String, dynamic> args,
  ) async {
    if (!Accounts.main.isLogin) {
      return AgentToolExecutionResult(
        text: jsonEncode({'error': '未登录 B 站账号'}),
        isError: true,
      );
    }
    final limit = (args['limit'] as num?)?.toInt().clamp(1, 50) ?? 20;
    final viewed = (args['viewed'] as num?)?.toInt() ?? 0;
    final keyword = args['keyword']?.toString() ?? '';
    final res = await UserHttp.seeYouLater(
      page: 1,
      viewed: viewed,
      keyword: keyword,
      ps: limit,
    );
    if (res case Success(:final response)) {
      return AgentToolExecutionResult(
        text: jsonEncode({
          'count': response.count ?? 0,
          'items': (response.list ?? const [])
              .take(limit)
              .map(
                (v) => {
                  'aid': v.aid,
                  'bvid': v.bvid,
                  'cid': v.cid,
                  'title': v.title,
                  'author': v.owner?.name,
                  'duration_sec': v.duration,
                  'progress_sec': v.progress,
                },
              )
              .toList(),
        }),
      );
    }
    return AgentToolExecutionResult(
      text: jsonEncode({'error': (res as Error).errMsg}),
      isError: true,
    );
  }

  Future<AgentToolExecutionResult> _getWatchHistory(
    Map<String, dynamic> args,
  ) async {
    if (!Accounts.main.isLogin) {
      return AgentToolExecutionResult(
        text: jsonEncode({'error': '未登录 B 站账号'}),
        isError: true,
      );
    }
    final limit = (args['limit'] as num?)?.toInt().clamp(1, 50) ?? 20;
    final keyword = args['keyword']?.toString().trim() ?? '';
    final type = args['type']?.toString() ?? 'all';
    final res = keyword.isNotEmpty
        ? await UserHttp.searchHistory(pn: 1, keyword: keyword)
        : await UserHttp.historyList(type: type, ps: limit);
    if (res case Success(:final response)) {
      return AgentToolExecutionResult(
        text: jsonEncode({
          'items': (response.list ?? const [])
              .take(limit)
              .map(
                (h) => {
                  'title': h.title,
                  'author': h.authorName,
                  'author_mid': h.authorMid,
                  'oid': h.history.oid,
                  'bvid': h.history.bvid,
                  'business': h.history.business,
                  'kid': h.kid,
                  'progress_sec': h.progress,
                  'duration_sec': h.duration,
                  'view_at': h.viewAt,
                },
              )
              .toList(),
        }),
      );
    }
    return AgentToolExecutionResult(
      text: jsonEncode({'error': (res as Error).errMsg}),
      isError: true,
    );
  }

  Future<AgentToolExecutionResult> _getFavFoldersAndItems(
    Map<String, dynamic> args,
  ) async {
    final targetMid =
        (args['mid'] as num?)?.toInt() ??
        (Accounts.main.isLogin ? Accounts.main.mid : 0);
    if (targetMid <= 0) {
      return AgentToolExecutionResult(
        text: jsonEncode({'error': '未登录且未指定 mid'}),
        isError: true,
      );
    }
    final limit = (args['limit'] as num?)?.toInt().clamp(1, 50) ?? 20;
    final mediaId = (args['media_id'] as num?)?.toInt();

    final foldersRes = await FavHttp.allFavFolders(targetMid);
    final folders = switch (foldersRes) {
      Success(:final response) =>
        (response.list ?? const [])
            .map(
              (f) => {
                'id': f.id,
                'fid': f.fid,
                'title': f.title,
                'media_count': f.mediaCount,
                'intro': f.intro,
              },
            )
            .toList(),
      _ => const <Map<String, dynamic>>[],
    };

    List<Map<String, dynamic>>? medias;
    if (mediaId != null && mediaId > 0) {
      final detailRes = await FavHttp.userFavFolderDetail(
        mediaId: mediaId,
        pn: 1,
        ps: limit,
      );
      if (detailRes case Success(:final response)) {
        medias = (response.medias ?? const [])
            .take(limit)
            .map(
              (m) => {
                'id': m.id,
                'bvid': m.bvid,
                'title': m.title,
                'upper': m.upper?.name,
                'duration_sec': m.duration,
              },
            )
            .toList();
      }
    }

    return AgentToolExecutionResult(
      text: jsonEncode({
        'folders': folders,
        'medias': ?medias,
      }),
    );
  }

  Future<AgentToolExecutionResult> _getUserSpace(
    Map<String, dynamic> args,
  ) async {
    final mid = (args['mid'] as num?)?.toInt() ?? 0;
    if (mid <= 0) {
      return AgentToolExecutionResult(
        text: jsonEncode({'error': '请提供有效的 mid'}),
        isError: true,
      );
    }
    final limit = (args['limit'] as num?)?.toInt().clamp(1, 30) ?? 12;
    final spaceRes = await MemberHttp.space(mid: mid);
    final arcRes = await MemberHttp.spaceArchive(
      type: ContributeType.video,
      mid: mid,
      pn: 1,
    );
    return AgentToolExecutionResult(
      text: jsonEncode({
        if (spaceRes case Success(:final response))
          'profile': {
            'mid': mid,
            'name': response.card?.name,
            'sign': response.card?.sign,
            'fans': response.card?.fans,
            'attention': response.card?.attention,
            'level': response.card?.levelInfo?.currentLevel,
            'relation': response.relation,
          },
        if (arcRes case Success(:final response))
          'videos': (response.item ?? const [])
              .take(limit)
              .map(
                (v) => {
                  'bvid': v.bvid,
                  'title': v.title,
                  'duration': v.length,
                  'pubtime': v.publishTimeText,
                  'goto': v.goto,
                },
              )
              .toList(),
      }),
    );
  }

  Future<AgentToolExecutionResult> _getLiveStatusAndFollowing(
    Map<String, dynamic> args,
  ) async {
    final roomId = (args['room_id'] as num?)?.toInt();
    final limit = (args['limit'] as num?)?.toInt().clamp(1, 40) ?? 20;
    final result = <String, dynamic>{};

    if (roomId != null && roomId > 0) {
      final h5Res = await LiveHttp.liveRoomInfoH5(roomId: roomId);
      if (h5Res case Success(:final response)) {
        result['room'] = {
          'room_id': roomId,
          'title': response.roomInfo?.title,
          'area_id': response.roomInfo?.areaId,
          'parent_area_id': response.roomInfo?.parentAreaId,
          'anchor': response.anchorInfo?.baseInfo?.uname,
          'watched': response.watchedShow?.textLarge,
        };
      } else if (h5Res case Error(:final errMsg)) {
        result['room_error'] = errMsg;
      }
    }

    if (Accounts.main.isLogin) {
      final followRes = await LiveHttp.liveFollow(1);
      if (followRes case Success(:final response)) {
        result['following_live'] = (response.list ?? const [])
            .take(limit)
            .map(
              (r) => {
                'room_id': r.roomid,
                'uname': r.uname,
                'title': r.title,
                'area': r.areaName,
              },
            )
            .toList();
      }
    }
    return AgentToolExecutionResult(text: jsonEncode(result));
  }

  Future<AgentToolExecutionResult> _getWorkshopAndGarb(
    Map<String, dynamic> args,
  ) async {
    final target = args['target']?.toString() ?? 'workshop';
    if (target == 'space_garb') {
      final mid =
          (args['mid'] as num?)?.toInt() ??
          (Accounts.main.isLogin ? Accounts.main.mid : 2);
      final res = await GarbHttp.spaceGarbList(mid: mid);
      if (res case Success(:final response)) {
        return AgentToolExecutionResult(
          text: jsonEncode({
            'mid': mid,
            'total_count': response.totalCount,
            'items': response.list
                .take(20)
                .map(
                  (g) => {
                    'garb_id': g.garbId,
                    'title': g.garbTitle,
                    'fans_number': g.fansNumber,
                    'dressed': g.isDressed,
                  },
                )
                .toList(),
          }),
        );
      }
      return AgentToolExecutionResult(
        text: jsonEncode({'error': (res as Error).errMsg}),
        isError: true,
      );
    }

    final src = (args['source'] as num?)?.toInt() ?? 903;
    final res = await WorkshopHttp.squareFeeds(source: '$src', brush: 1);
    if (res case Success(:final response)) {
      return AgentToolExecutionResult(
        text: jsonEncode({
          'source': src,
          'operations': response.operations
              .map(
                (o) => {
                  'title': o.displayTitle,
                  'subtitle': o.displaySubtitle,
                  'link': o.linkUrl,
                  'demands': o.demandInfos
                      .map(
                        (d) => {
                          'nick': d.nick,
                          'details': d.detailInfos.map((i) => i.text).toList(),
                          'url': d.jumpUrl,
                        },
                      )
                      .toList(),
                },
              )
              .toList(),
          'cards': response.cards
              .take(15)
              .map(
                (c) => {
                  'title': c.title,
                  'price': c.netPrice?.netPrice,
                  'author': c.userInfo?.uname,
                  'url': c.cardUrl,
                },
              )
              .toList(),
        }),
      );
    }
    return AgentToolExecutionResult(
      text: jsonEncode({'error': (res as Error).errMsg}),
      isError: true,
    );
  }

  Future<AgentToolExecutionResult> _getBlacklist() async {
    if (!Accounts.main.isLogin) {
      return AgentToolExecutionResult(
        text: jsonEncode({'error': '未登录 B 站账号'}),
        isError: true,
      );
    }
    final res = await BlackHttp.blackList(pn: 1);
    if (res case Success(:final response)) {
      return AgentToolExecutionResult(
        text: jsonEncode({
          'total': response.total ?? 0,
          'users': (response.list ?? const [])
              .map((u) => {'mid': u.mid, 'uname': u.uname})
              .toList(),
        }),
      );
    }
    return AgentToolExecutionResult(
      text: jsonEncode({'error': (res as Error).errMsg}),
      isError: true,
    );
  }

  Future<AgentToolExecutionResult> _getClientState([
    Map<String, dynamic> args = const {},
  ]) async {
    final refreshNotices = args['refresh_notices'] as bool? ?? false;
    if (refreshNotices && Get.isRegistered<MessageNoticeService>()) {
      await Get.find<MessageNoticeService>()
          .checkOnce()
          .catchError((_) => null);
    }
    final player = PlPlayerController.instance;
    final noticeSvc = Get.isRegistered<MessageNoticeService>()
        ? Get.find<MessageNoticeService>()
        : null;
    final noticeSnap = noticeSvc?.latestSnapshot.value;
    final isPlayingNow = player != null && player.cid != null;
    final multitask = Get.isRegistered<MultitaskWindowManager>()
        ? Get.find<MultitaskWindowManager>()
        : null;
    final bridge = FileManagerService.bridgeServer;
    return AgentToolExecutionResult(
      text: jsonEncode({
        'timestamp': DateTime.now().toIso8601String(),
        'logged_in': Accounts.main.isLogin,
        'mid': Accounts.main.isLogin ? Accounts.main.mid : null,
        'current_route': Get.currentRoute,
        'theme_mode': Pref.themeMode.name,
        'notice_polling_enabled': noticeSvc?.pollingEnabled.value ?? false,
        'notice_snapshot': noticeSnap == null
            ? null
            : {
                'reply': noticeSnap.reply,
                'at': noticeSnap.at,
                'like': noticeSnap.like,
                'sys_msg': noticeSnap.sysMsg,
                'whisper': noticeSnap.whisper,
                'total': noticeSnap.total,
                'updated_at': noticeSnap.timestamp.toIso8601String(),
              },
        'player': player == null
            ? null
            : {
                'status': player.playerStatus.name,
                'active': isPlayingNow,
                'position_sec': player.position.value,
                'duration_sec': player.duration.value,
                'speed': player.playbackSpeed,
                'cid': player.cid,
                'bvid': isPlayingNow ? player.bvid : null,
              },
        'multitask': multitask == null
            ? null
            : {
                'window_mode': multitask.windowMode.value.name,
                'mini_window_count': multitask.miniWindows.length,
                'docked_count': multitask.dockedTasks.length,
                'has_video_pip': multitask.miniWindows.any((w) => w.isVideoPip),
                'mini_windows': multitask.miniWindows
                    .map(
                      (w) => {
                        'id': w.id,
                        'title': w.task.title,
                        'route': w.task.route,
                        'is_pip': w.isVideoPip,
                        'is_minimized': w.isMinimized,
                      },
                    )
                    .toList(),
              },
        'file_bridge': {
          'running': bridge.isRunning,
          if (bridge.isRunning) 'http_url': bridge.httpUrl,
          if (bridge.isRunning) 'webdav_url': bridge.webDavUrl,
          'read_only': bridge.readOnly,
        },
      }),
    );
  }

  Future<AgentToolExecutionResult> _manageWatchLater(
    Map<String, dynamic> args,
    AgentToolRuntimeCallbacks callbacks,
  ) async {
    if (!Accounts.main.isLogin) {
      return AgentToolExecutionResult(
        text: jsonEncode({'error': '未登录 B 站账号'}),
        isError: true,
      );
    }
    final action = args['action']?.toString() ?? 'add';
    final bvid = _extractBvid(args['bvid']?.toString());
    final aid = (args['aid'] as num?)?.toInt() ??
        (bvid != null ? IdUtils.bv2av(bvid) : null);
    final isClear = action == 'clear';
    final guard = await callbacks.guardWriteAction(
      toolName: 'bili_manage_watch_later',
      dedupKey: 'wl_${action}_${bvid ?? aid ?? args['aids'] ?? 'all'}',
      summary: isClear ? '清空稍后再看列表' : '稍后再看 $action (${bvid ?? aid ?? args['aids']})',
      isHighRisk: isClear,
    );
    if (!guard.allowed) {
      return AgentToolExecutionResult(
        text: jsonEncode({'skipped': true, 'reason': guard.reason}),
      );
    }
    final LoadingState<void> res;
    switch (action) {
      case 'delete':
        final aids = args['aids']?.toString() ?? '${aid ?? ''}';
        res = await UserHttp.toViewDel(aids: aids);
      case 'clear':
        res = await UserHttp.toViewClear();
      case 'clear_invalid':
        res = await UserHttp.toViewClear(1);
      case 'clear_viewed':
        res = await UserHttp.toViewClear(2);
      default:
        res = await UserHttp.toViewLater(bvid: bvid, aid: aid);
    }
    final ok = res is Success;
    callbacks.recordAudit(
      action: 'watch_later_$action',
      summary: '稍后再看 $action (${bvid ?? aid ?? ''})',
      success: ok,
      detail: res is Error ? res.errMsg : null,
    );
    return AgentToolExecutionResult(
      text: jsonEncode({'success': ok, if (res is Error) 'error': res.errMsg}),
      isError: !ok,
    );
  }

  Future<AgentToolExecutionResult> _manageHistory(
    Map<String, dynamic> args,
    AgentToolRuntimeCallbacks callbacks,
  ) async {
    if (!Accounts.main.isLogin) {
      return AgentToolExecutionResult(
        text: jsonEncode({'error': '未登录 B 站账号'}),
        isError: true,
      );
    }
    final action = args['action']?.toString() ?? 'delete';
    final kid = args['kid']?.toString() ?? '';
    final guard = await callbacks.guardWriteAction(
      toolName: 'bili_manage_history',
      dedupKey: 'hist_${action}_$kid',
      summary: action == 'clear' ? '清空观看历史' : '管理观看历史 $action $kid',
      isHighRisk: action == 'clear',
    );
    if (!guard.allowed) {
      return AgentToolExecutionResult(
        text: jsonEncode({'skipped': true, 'reason': guard.reason}),
      );
    }
    final LoadingState<void> res;
    switch (action) {
      case 'clear':
        res = await UserHttp.clearHistory();
      case 'pause':
        res = await UserHttp.pauseHistory(true);
      case 'resume':
        res = await UserHttp.pauseHistory(false);
      default:
        res = await UserHttp.delHistory(kid);
    }
    final ok = res is Success;
    callbacks.recordAudit(
      action: 'history_$action',
      summary: '观看历史 $action $kid',
      success: ok,
      detail: res is Error ? res.errMsg : null,
    );
    return AgentToolExecutionResult(
      text: jsonEncode({'success': ok, if (res is Error) 'error': res.errMsg}),
      isError: !ok,
    );
  }

  Future<AgentToolExecutionResult> _manageFavFolders(
    Map<String, dynamic> args,
    AgentToolRuntimeCallbacks callbacks,
  ) async {
    if (!Accounts.main.isLogin) {
      return AgentToolExecutionResult(
        text: jsonEncode({'error': '未登录 B 站账号'}),
        isError: true,
      );
    }
    final action = args['action']?.toString() ?? 'create';
    final mediaId = (args['media_id'] as num?)?.toInt();
    final targetId = (args['target_media_id'] as num?)?.toInt();
    final guard = await callbacks.guardWriteAction(
      toolName: 'bili_manage_fav_folders',
      dedupKey: 'favf_${action}_${mediaId ?? args['title'] ?? ''}',
      summary: '收藏夹操作 $action (${args['title'] ?? mediaId})',
      isHighRisk: action == 'delete',
    );
    if (!guard.allowed) {
      return AgentToolExecutionResult(
        text: jsonEncode({'skipped': true, 'reason': guard.reason}),
      );
    }
    LoadingState<dynamic> res;
    switch (action) {
      case 'edit':
        res = await FavHttp.addOrEditFolder(
          isAdd: false,
          mediaId: mediaId,
          title: args['title']?.toString() ?? '收藏夹',
          privacy: (args['privacy'] as num?)?.toInt() ?? 0,
          cover: '',
          intro: args['intro']?.toString() ?? '',
        );
      case 'delete':
        res = await FavHttp.deleteFolder(mediaIds: '${mediaId ?? ''}');
      case 'clean_invalid':
        res = await FavHttp.cleanFav(mediaId: mediaId ?? '');
      case 'sort_folders':
        res = await FavHttp.sortFavFolder(
          sort: args['sort']?.toString() ?? '',
        );
      case 'sort_items':
        res = await FavHttp.sortFav(
          mediaId: mediaId ?? '',
          sort: args['sort']?.toString() ?? '',
        );
      case 'fav_folder':
        res = await FavHttp.favFavFolder(mediaId ?? '');
      case 'unfav_folder':
        res = await FavHttp.unfavFavFolder(mediaId ?? '');
      case 'fav_season':
      case 'unfav_season':
        res = await FavHttp.seasonFav(
          isFav: action == 'unfav_season',
          seasonId: args['season_id'] ?? mediaId ?? '',
        );
      case 'add_topic':
        res = await FavHttp.addFavTopic(args['topic_id'] ?? '');
      case 'del_topic':
        res = await FavHttp.delFavTopic(args['topic_id'] ?? '');
      case 'like_topic':
        res = await FavHttp.likeTopic(
          args['topic_id'] ?? '',
          !(args['like'] as bool? ?? true),
        );
      case 'add_article':
        res = await FavHttp.addFavArticle(id: args['article_id'] ?? '');
      case 'del_article':
        res = await FavHttp.delFavArticle(id: args['article_id'] ?? '');
      case 'add_pugv':
        res = await FavHttp.addFavPugv(args['season_id'] ?? '');
      case 'del_pugv':
        res = await FavHttp.delFavPugv(args['season_id'] ?? '');
      case 'del_note':
        res = await FavHttp.delNote(
          isPublish: args['is_publish_note'] as bool? ?? false,
          noteIds: args['note_ids']?.toString() ?? '',
        );
      case 'move':
      case 'copy':
        res = await FavHttp.copyOrMoveFav(
          isCopy: action == 'copy',
          isFav: true,
          srcMediaId: mediaId,
          tarMediaId: targetId,
          mid: Accounts.main.mid,
          resources: args['resources']?.toString() ?? '',
        );
      default:
        res = await FavHttp.addOrEditFolder(
          isAdd: true,
          title: args['title']?.toString() ?? '新建收藏夹',
          privacy: (args['privacy'] as num?)?.toInt() ?? 0,
          cover: '',
          intro: args['intro']?.toString() ?? '',
        );
    }
    final ok = res is Success;
    callbacks.recordAudit(
      action: 'fav_folder_$action',
      summary: '收藏夹 $action',
      success: ok,
      detail: res is Error ? res.errMsg : null,
    );
    return AgentToolExecutionResult(
      text: jsonEncode({'success': ok, if (res is Error) 'error': res.errMsg}),
      isError: !ok,
    );
  }

  Future<AgentToolExecutionResult> _interactDynamicAndDanmaku(
    Map<String, dynamic> args,
    AgentToolRuntimeCallbacks callbacks,
  ) async {
    if (!Accounts.main.isLogin) {
      return AgentToolExecutionResult(
        text: jsonEncode({'error': '未登录 B 站账号'}),
        isError: true,
      );
    }
    final action = args['action']?.toString() ?? 'thumb_dynamic';
    final dynId = args['dyn_id']?.toString();
    final bvid = _extractBvid(args['bvid']?.toString());
    final text = args['text']?.toString() ?? '';
    final guard = await callbacks.guardWriteAction(
      toolName: 'bili_interact_dynamic_and_danmaku',
      dedupKey: 'dyn_dm_${action}_${dynId ?? bvid ?? ''}_${text.hashCode}',
      summary: '$action (${dynId ?? bvid ?? ''})',
      isHighRisk: false,
    );
    if (!guard.allowed) {
      return AgentToolExecutionResult(
        text: jsonEncode({'skipped': true, 'reason': guard.reason}),
      );
    }
    if (action == 'thumb_dynamic') {
      final res = await DynamicsHttp.thumbDynamic(
        dynamicId: dynId,
        up: (args['up_mid'] as num?)?.toInt(),
      );
      final ok = res is Success;
      return AgentToolExecutionResult(
        text: jsonEncode({'success': ok, if (res is Error) 'error': res.errMsg}),
        isError: !ok,
      );
    } else if (action == 'repost_dynamic') {
      if (callbacks.checkAutonomousPolicy != null) {
        final policyCheck = await callbacks.checkAutonomousPolicy!(
          'publish_dynamic',
          '转发动态/视频 (${dynId ?? bvid ?? ''})',
        );
        if (!policyCheck.allowed) {
          return AgentToolExecutionResult(
            text: jsonEncode({'skipped': true, 'reason': policyCheck.reason}),
          );
        }
      }
      final res = await DynamicsHttp.createDynamic(
        mid: Accounts.main.mid,
        dynIdStr: dynId,
        rid: bvid != null ? IdUtils.bv2av(bvid) : null,
        rawText: text.isEmpty ? '转发分享' : text,
      );
      final ok = res is Success;
      String? newDynId;
      if (res case Success(:final response) when response != null) {
        newDynId = (response['dyn_id_str'] ?? response['dyn_id'])?.toString();
      }
      callbacks.recordAudit(
        action: 'repost_dynamic',
        summary: '转发动态/视频: ${_clip(text, 28)}',
        targetId: newDynId ?? dynId ?? bvid,
        success: ok,
        detail: ok && newDynId != null
            ? jsonEncode({'dyn_id': newDynId, 'text': text})
            : (res is Error ? res.errMsg : null),
      );
      return AgentToolExecutionResult(
        text: jsonEncode({
          'success': ok,
          'dyn_id': ?newDynId,
          if (res is Error) 'error': res.errMsg,
        }),
        isError: !ok,
      );
    } else if (action == 'add_danmaku_block') {
      final res = await DanmakuFilterHttp.danmakuFilterAdd(
        filter: text,
        type: (args['filter_type'] as num?)?.toInt() ?? 0,
      );
      final ok = res is Success;
      return AgentToolExecutionResult(
        text: jsonEncode({
          'success': ok,
          if (res case Success(:final response)) 'rule_id': response.id,
          if (res is Error) 'error': res.errMsg,
        }),
        isError: !ok,
      );
    } else if (action == 'del_danmaku_block') {
      final fid = (args['filter_id'] as num?)?.toInt() ?? 0;
      if (fid <= 0) {
        return AgentToolExecutionResult(
          text: jsonEncode({'error': '删除屏蔽规则请提供 filter_id'}),
          isError: true,
        );
      }
      final res = await DanmakuFilterHttp.danmakuFilterDel(ids: fid);
      final ok = res is Success;
      return AgentToolExecutionResult(
        text: jsonEncode({'success': ok, if (res is Error) 'error': res.errMsg}),
        isError: !ok,
      );
    } else {
      int? cid = (args['cid'] as num?)?.toInt();
      if ((cid == null || cid <= 0) && bvid != null) {
        final intro = await VideoHttp.videoIntro(bvid: bvid);
        if (intro case Success(:final response)) {
          cid = response.pages?.firstOrNull?.cid ?? response.cid;
        }
      }
      if (cid == null || cid <= 0) {
        return AgentToolExecutionResult(
          text: jsonEncode({'error': '操作弹幕需要有效 cid 或 bvid'}),
          isError: true,
        );
      }
      final dmid = (args['dmid'] as num?)?.toInt() ?? 0;
      switch (action) {
        case 'recall_danmaku':
          if (dmid <= 0) {
            return AgentToolExecutionResult(
              text: jsonEncode({'error': '撤回弹幕需要 dmid'}),
              isError: true,
            );
          }
          final res = await DanmakuHttp.danmakuRecall(cid: cid, id: dmid);
          final ok = res is Success;
          return AgentToolExecutionResult(
            text: jsonEncode({'success': ok, 'dmid': dmid, if (res is Error) 'error': res.errMsg}),
            isError: !ok,
          );
        case 'like_danmaku':
        case 'unlike_danmaku':
          if (dmid <= 0) {
            return AgentToolExecutionResult(
              text: jsonEncode({'error': '需要 dmid'}),
              isError: true,
            );
          }
          final res = await DanmakuHttp.danmakuLike(
            isLike: action == 'like_danmaku',
            cid: cid,
            id: dmid,
          );
          final ok = res is Success;
          return AgentToolExecutionResult(
            text: jsonEncode({'success': ok, 'dmid': dmid, if (res is Error) 'error': res.errMsg}),
            isError: !ok,
          );
        case 'report_danmaku':
          if (dmid <= 0) {
            return AgentToolExecutionResult(
              text: jsonEncode({'error': '举报弹幕需要 dmid'}),
              isError: true,
            );
          }
          final res = await DanmakuHttp.danmakuReport(
            reason: (args['reason'] as num?)?.toInt() ?? 1,
            cid: cid,
            id: dmid,
            block: args['block'] as bool? ?? false,
            content: text.isEmpty ? null : text,
          );
          final ok = res is Success;
          return AgentToolExecutionResult(
            text: jsonEncode({'success': ok, if (res is Error) 'error': res.errMsg}),
            isError: !ok,
          );
        case 'edit_danmaku_state':
          final ids = (args['dmids'] as List? ?? const [])
              .map((e) => (e as num).toInt())
              .toList();
          if (ids.isEmpty && dmid > 0) ids.add(dmid);
          if (ids.isEmpty) {
            return AgentToolExecutionResult(
              text: jsonEncode({'error': '请提供 dmids 或 dmid'}),
              isError: true,
            );
          }
          final res = await DanmakuHttp.danmakuEditState(
            oid: cid,
            ids: ids,
            state: (args['state'] as num?)?.toInt() ?? 1,
          );
          final ok = res is Success;
          return AgentToolExecutionResult(
            text: jsonEncode({'success': ok, if (res is Error) 'error': res.errMsg}),
            isError: !ok,
          );
        default:
          // send_danmaku
          if (bvid == null) {
            return AgentToolExecutionResult(
              text: jsonEncode({'error': '发送弹幕需要有效 bvid 与 cid'}),
              isError: true,
            );
          }
          final res = await DanmakuHttp.shootDanmaku(
            oid: cid,
            bvid: bvid,
            msg: text,
            mode: (args['mode'] as num?)?.toInt() ?? 1,
            color: (args['color'] as num?)?.toInt() ?? 16777215,
            progress: (args['progress_ms'] as num?)?.toInt() ?? 0,
          );
          final ok = res is Success;
          callbacks.recordAudit(
            action: 'send_danmaku',
            summary: '在 $bvid 发送弹幕：${_clip(text, 24)}',
            targetId: bvid,
            success: ok,
          );
          return AgentToolExecutionResult(
            text: jsonEncode({
              'success': ok,
              if (res case Success(:final response)) 'dmid': response.dmid,
              if (res is Error) 'error': res.errMsg,
            }),
            isError: !ok,
          );
      }
    }
  }

  Future<AgentToolExecutionResult> _sendLiveDanmaku(
    Map<String, dynamic> args,
    AgentToolRuntimeCallbacks callbacks,
  ) async {
    if (!Accounts.main.isLogin) {
      return AgentToolExecutionResult(
        text: jsonEncode({'error': '未登录 B 站账号'}),
        isError: true,
      );
    }
    final roomId = (args['room_id'] as num?)?.toInt() ?? 0;
    final msg = args['msg']?.toString().trim() ?? '';
    if (roomId <= 0 || msg.isEmpty) {
      return AgentToolExecutionResult(
        text: jsonEncode({'error': '请提供有效的 room_id 与弹幕内容'}),
        isError: true,
      );
    }
    final guard = await callbacks.guardWriteAction(
      toolName: 'bili_send_live_danmaku',
      dedupKey: 'live_dm_${roomId}_${msg.hashCode}',
      summary: '在直播间 $roomId 发送弹幕：${_clip(msg, 20)}',
      isHighRisk: false,
    );
    if (!guard.allowed) {
      return AgentToolExecutionResult(
        text: jsonEncode({'skipped': true, 'reason': guard.reason}),
      );
    }
    final dmType = (args['dm_type'] as num?)?.toInt();
    final res = await LiveHttp.sendLiveMsg(
      roomId: roomId,
      msg: msg,
      dmType: dmType == 1 ? 1 : null,
      emoticonOptions: dmType == 1 ? '[object Object]' : null,
      replyMid: (args['reply_mid'] as num?)?.toInt() ?? 0,
      replayDmid: args['replay_dmid']?.toString() ?? '',
    );
    final ok = res is Success;
    callbacks.recordAudit(
      action: 'send_live_danmaku',
      summary: '直播间 $roomId 弹幕',
      targetId: '$roomId',
      success: ok,
    );
    return AgentToolExecutionResult(
      text: jsonEncode({'success': ok, if (res is Error) 'error': res.errMsg}),
      isError: !ok,
    );
  }

  Future<AgentToolExecutionResult> _manageRelation(
    Map<String, dynamic> args,
    AgentToolRuntimeCallbacks callbacks,
  ) async {
    if (!Accounts.main.isLogin) {
      return AgentToolExecutionResult(
        text: jsonEncode({'error': '未登录 B 站账号'}),
        isError: true,
      );
    }
    final mid = (args['mid'] as num?)?.toInt() ?? 0;
    final action = args['action']?.toString() ?? 'follow';
    final guard = await callbacks.guardWriteAction(
      toolName: 'bili_manage_relation',
      dedupKey: 'rel_${action}_${mid}_${args['tagid'] ?? args['tag_name'] ?? ''}',
      summary: '$action (${mid > 0 ? 'mid=$mid' : args['tag_name'] ?? args['tagid'] ?? ''})',
      isHighRisk: action == 'block' || action == 'remove_fan' || action == 'delete_group',
    );
    if (!guard.allowed) {
      return AgentToolExecutionResult(
        text: jsonEncode({'skipped': true, 'reason': guard.reason}),
      );
    }

    late LoadingState<dynamic> res;
    switch (action) {
      case 'special_follow':
      case 'unspecial_follow':
        if (mid <= 0) {
          return AgentToolExecutionResult(
            text: jsonEncode({'error': '需要有效 mid'}),
            isError: true,
          );
        }
        res = await MemberHttp.specialAction(
          fid: mid,
          isAdd: action == 'special_follow',
        );
      case 'create_group':
        final name = args['tag_name']?.toString().trim() ?? '';
        if (name.isEmpty) {
          return AgentToolExecutionResult(
            text: jsonEncode({'error': '新建关注分组需要 tag_name'}),
            isError: true,
          );
        }
        res = await MemberHttp.createFollowTag(name);
      case 'rename_group':
        final tagId = (args['tagid'] as num?)?.toInt() ?? 0;
        final name = args['tag_name']?.toString().trim() ?? '';
        if (tagId <= 0 || name.isEmpty) {
          return AgentToolExecutionResult(
            text: jsonEncode({'error': '重命名关注分组需要 tagid 与 tag_name'}),
            isError: true,
          );
        }
        res = await MemberHttp.updateFollowTag(tagId, name);
      case 'delete_group':
        final tagId = (args['tagid'] as num?)?.toInt() ?? 0;
        if (tagId <= 0) {
          return AgentToolExecutionResult(
            text: jsonEncode({'error': '删除关注分组需要 tagid'}),
            isError: true,
          );
        }
        res = await MemberHttp.delFollowTag(tagId);
      case 'set_user_groups':
        final fids = args['fids']?.toString().trim() ?? (mid > 0 ? '$mid' : '');
        final tagids = args['tagids']?.toString().trim() ?? '0';
        if (fids.isEmpty) {
          return AgentToolExecutionResult(
            text: jsonEncode({'error': '需要 fids 或 mid'}),
            isError: true,
          );
        }
        res = await MemberHttp.addUsers(fids, tagids);
      default:
        if (mid <= 0) {
          return AgentToolExecutionResult(
            text: jsonEncode({'error': '请提供有效 mid'}),
            isError: true,
          );
        }
        final actCode = switch (action) {
          'follow' => 1,
          'unfollow' => 2,
          'block' => 5,
          'unblock' => 6,
          'remove_fan' => 7,
          _ => 1,
        };
        res = await VideoHttp.relationMod(mid: mid, act: actCode, reSrc: 11);
    }

    final ok = res is Success;
    callbacks.recordAudit(
      action: 'relation_$action',
      summary: '关系/分组操作 $action',
      targetId: mid > 0 ? '$mid' : args['tagid']?.toString(),
      success: ok,
    );
    return AgentToolExecutionResult(
      text: jsonEncode({
        'success': ok,
        'action': action,
        if (res case Success(:final response) when response is int) 'tagid': response,
        if (res is Error) 'error': res.errMsg,
      }),
      isError: !ok,
    );
  }

  Future<AgentToolExecutionResult> _runGuardedMediaSocial(
    String toolName,
    String action,
    Map<String, dynamic> args,
    AgentToolRuntimeCallbacks callbacks,
    Future<ToolResultTuple> Function() runner, {
    bool isHighRisk = false,
  }) async {
    if (!Accounts.main.isLogin) {
      return AgentToolExecutionResult(
        text: jsonEncode({'error': '未登录 B 站账号'}),
        isError: true,
      );
    }
    final guard = await callbacks.guardWriteAction(
      toolName: toolName,
      dedupKey: '${toolName}_${action}_${args.hashCode}',
      summary: '$toolName($action)',
      isHighRisk: isHighRisk,
    );
    if (!guard.allowed) {
      return AgentToolExecutionResult(
        text: jsonEncode({'skipped': true, 'reason': guard.reason}),
      );
    }
    final res = await runner();
    callbacks.recordAudit(
      action: '${toolName}_$action',
      summary: '$toolName $action',
      success: !res.isError,
      detail: res.isError ? res.text : null,
    );
    return AgentToolExecutionResult(text: res.text, isError: res.isError);
  }

  Future<AgentToolExecutionResult> _uploadImage(
    Map<String, dynamic> args,
    AgentToolRuntimeCallbacks callbacks,
  ) => _runGuardedMediaSocial(
    'bili_upload_image',
    args['purpose']?.toString() ?? 'dynamic',
    args,
    callbacks,
    () => BilibiliMediaSocialTools.uploadImage(args),
  );

  Future<AgentToolExecutionResult> _manageReply(
    Map<String, dynamic> args,
    AgentToolRuntimeCallbacks callbacks,
  ) {
    final action = args['action']?.toString() ?? '';
    int oid = (args['oid'] as num?)?.toInt() ?? 0;
    final bvid = _extractBvid(args['bvid']?.toString());
    if (oid <= 0 && bvid != null) {
      oid = IdUtils.bv2av(bvid);
    }
    final type = (args['type'] as num?)?.toInt() ?? 1;
    final rpid = (args['rpid'] as num?)?.toInt() ?? 0;
    return _runGuardedMediaSocial(
      'bili_manage_reply',
      action,
      args,
      callbacks,
      () => BilibiliMediaSocialTools.manageReplyAction(
        action: action,
        oid: oid,
        type: type,
        rpid: rpid,
        reasonType: (args['reason_type'] as num?)?.toInt() ?? 1,
        banUid: args['ban_uid'] as bool? ?? false,
        reasonDesc: args['reason_desc']?.toString(),
        subjectAction: (args['subject_action'] as num?)?.toInt(),
      ),
      isHighRisk: action == 'report' || action == 'modify_subject',
    );
  }

  Future<AgentToolExecutionResult> _manageDmAndNotices(
    Map<String, dynamic> args,
    AgentToolRuntimeCallbacks callbacks,
  ) {
    final action = args['action']?.toString() ?? '';
    return _runGuardedMediaSocial(
      'bili_manage_dm_and_notices',
      action,
      args,
      callbacks,
      () => BilibiliMediaSocialTools.manageDmAndNotices(args),
      isHighRisk: action == 'delete_session_list' ||
          action == 'remove_session' ||
          action == 'del_msg_feed' ||
          action == 'del_sys_msg',
    );
  }

  Future<AgentToolExecutionResult> _manageDynamic(
    Map<String, dynamic> args,
    AgentToolRuntimeCallbacks callbacks,
  ) {
    final action = args['action']?.toString() ?? '';
    return _runGuardedMediaSocial(
      'bili_manage_dynamic',
      action,
      args,
      callbacks,
      () => BilibiliMediaSocialTools.manageDynamicAction(args),
      isHighRisk: action == 'edit' || action == 'report',
    );
  }

  Future<AgentToolExecutionResult> _manageLive(
    Map<String, dynamic> args,
    AgentToolRuntimeCallbacks callbacks,
  ) {
    final action = args['action']?.toString() ?? '';
    return _runGuardedMediaSocial(
      'bili_manage_live',
      action,
      args,
      callbacks,
      () => BilibiliMediaSocialTools.manageLive(args),
      isHighRisk: action == 'del_medal' || action == 'shield_user',
    );
  }

  Future<AgentToolExecutionResult> _manageWorkshopAndGarb(
    Map<String, dynamic> args,
    AgentToolRuntimeCallbacks callbacks,
  ) {
    final action = args['action']?.toString() ?? '';
    return _runGuardedMediaSocial(
      'bili_manage_workshop_and_garb',
      action,
      args,
      callbacks,
      () => BilibiliMediaSocialTools.manageWorkshopAndGarb(args),
      isHighRisk: action == 'cancel_order' || action == 'confirm_receipt',
    );
  }

  Future<AgentToolExecutionResult> _controlClient(
    Map<String, dynamic> args,
    AgentToolRuntimeCallbacks callbacks,
  ) async {
    final command = args['command']?.toString() ?? '';
    final hasUiNav = Get.key.currentState != null;
    final guard = await callbacks.guardWriteAction(
      toolName: 'bili_control_client',
      dedupKey: 'ctrl_${command}_${DateTime.now().millisecondsSinceEpoch ~/ 3000}',
      summary: '客户端控制 $command',
      isHighRisk: false,
    );
    if (!guard.allowed) {
      return AgentToolExecutionResult(
        text: jsonEncode({'skipped': true, 'reason': guard.reason}),
      );
    }

    switch (command) {
      case 'poll_notices_now':
        if (Get.isRegistered<MessageNoticeService>()) {
          await Get.find<MessageNoticeService>().checkOnce();
          return AgentToolExecutionResult(
            text: jsonEncode({'success': true, 'message': '已立即刷新消息通知轮询'}),
          );
        }
        return AgentToolExecutionResult(
          text: jsonEncode({'success': false, 'message': '消息轮询服务未注册'}),
        );

      case 'player_pause':
        await PlPlayerController.instance?.pause();
        return AgentToolExecutionResult(
          text: jsonEncode({
            'success': PlPlayerController.instance != null,
            'message': PlPlayerController.instance != null ? '播放器已暂停' : '当前无活跃播放器实例',
          }),
        );

      case 'player_resume':
        await PlPlayerController.instance?.play();
        return AgentToolExecutionResult(
          text: jsonEncode({
            'success': PlPlayerController.instance != null,
            'message': PlPlayerController.instance != null ? '播放器继续播放' : '当前无活跃播放器实例',
          }),
        );

      case 'player_seek':
        final secs = (args['seconds'] as num?)?.toInt() ?? 0;
        await PlPlayerController.instance?.seekTo(Duration(seconds: secs));
        return AgentToolExecutionResult(
          text: jsonEncode({
            'success': PlPlayerController.instance != null,
            'seek_to_sec': secs,
          }),
        );

      case 'navigate_route':
        final route = args['route']?.toString() ?? '/home';
        if (hasUiNav) {
          Get.toNamed(route);
        }
        return AgentToolExecutionResult(
          text: jsonEncode({
            'success': true,
            'route': route,
            'ui_mounted': hasUiNav,
          }),
        );

      case 'open_video':
        final bvid = _extractBvid(args['bvid']?.toString());
        if (bvid == null) {
          return AgentToolExecutionResult(
            text: jsonEncode({'error': '无效 bvid'}),
            isError: true,
          );
        }
        final intro = await VideoHttp.videoIntro(bvid: bvid);
        final introData = intro.dataOrNull;
        final cid = introData?.cid ?? 0;
        final aid = IdUtils.bv2av(bvid);
        if (hasUiNav) {
          PageUtils.toVideoPage(
            aid: aid,
            bvid: bvid,
            cid: cid,
            title: introData?.title ?? bvid,
            cover: introData?.pic ?? '',
          );
        }
        return AgentToolExecutionResult(
          text: jsonEncode({
            'success': true,
            'bvid': bvid,
            'cid': cid,
            'ui_mounted': hasUiNav,
          }),
        );

      case 'open_live_room':
        final roomId = (args['room_id'] as num?)?.toInt() ?? 0;
        if (roomId <= 0) {
          return AgentToolExecutionResult(
            text: jsonEncode({'error': '无效 room_id'}),
            isError: true,
          );
        }
        if (hasUiNav) {
          PageUtils.toLiveRoom(roomId);
        }
        return AgentToolExecutionResult(
          text: jsonEncode({
            'success': true,
            'room_id': roomId,
            'ui_mounted': hasUiNav,
          }),
        );

      case 'open_mall':
        if (hasUiNav) {
          Get.toNamed('/mall');
        }
        return AgentToolExecutionResult(
          text: jsonEncode({'success': true, 'route': '/mall', 'ui_mounted': hasUiNav}),
        );

      case 'open_file_manager':
        if (hasUiNav) {
          Get.toNamed('/fileManager');
        }
        return AgentToolExecutionResult(
          text: jsonEncode({
            'success': true,
            'route': '/fileManager',
            'ui_mounted': hasUiNav,
          }),
        );

      case 'toggle_theme':
        final requested = args['theme_mode']?.toString();
        ThemeType targetTheme;
        if (requested != null && requested.isNotEmpty) {
          targetTheme = ThemeType.values.firstWhere(
            (e) => e.name == requested,
            orElse: () => ThemeType.system,
          );
        } else {
          ThemeType currentTheme = ThemeType.system;
          try {
            currentTheme = Pref.themeType;
          } catch (_) {}
          targetTheme =
              ThemeType.values[(currentTheme.index + 1) % ThemeType.values.length];
        }
        try {
          await GStorage.setting.put(SettingBoxKey.themeMode, targetTheme.index);
        } catch (_) {}
        ThemeUtils.themeMode = targetTheme.toThemeMode;
        if (hasUiNav) {
          Get.changeThemeMode(ThemeUtils.themeMode);
        }
        callbacks.recordAudit(
          action: 'toggle_theme',
          summary: '切换主题为 ${targetTheme.name}',
        );
        return AgentToolExecutionResult(
          text: jsonEncode({
            'success': true,
            'theme_mode': targetTheme.name,
            'ui_mounted': hasUiNav,
          }),
        );

      case 'open_mini_window':
      case 'enter_pip':
      case 'exit_pip':
        if (!Get.isRegistered<MultitaskWindowManager>()) {
          return AgentToolExecutionResult(
            text: jsonEncode({
              'success': false,
              'ui_mounted': hasUiNav,
              'message': 'MultitaskWindowManager 未挂载（无界面测试环境）',
            }),
          );
        }
        final multitask = Get.find<MultitaskWindowManager>();
        if (command == 'exit_pip') {
          final pipIds = multitask.miniWindows
              .where((w) => w.isVideoPip)
              .map((w) => w.id)
              .toList();
          for (final id in pipIds) {
            multitask.closeMiniWindow(id);
          }
          return AgentToolExecutionResult(
            text: jsonEncode({'success': true, 'closed_pip_count': pipIds.length}),
          );
        }
        final bvid = _extractBvid(args['bvid']?.toString());
        final title = args['title']?.toString();
        Map<String, dynamic>? mediaArgs;
        String resolvedTitle = title ?? '';
        if (bvid != null) {
          final intro = await VideoHttp.videoIntro(bvid: bvid);
          final data = intro.dataOrNull;
          final cid = data?.cid ?? 0;
          final aid = IdUtils.bv2av(bvid);
          if (resolvedTitle.isEmpty) resolvedTitle = data?.title ?? bvid;
          mediaArgs = {
            'aid': aid,
            'bvid': bvid,
            'cid': cid,
            'heroTag': 'agent_win_${DateTime.now().microsecondsSinceEpoch}',
            'pic': ?data?.pic,
          };
        }
        if (command == 'enter_pip') {
          await multitask.enterInAppVideoPip(
            mediaArguments: mediaArgs,
            title: resolvedTitle.isNotEmpty ? resolvedTitle : null,
            showToast: false,
          );
          return AgentToolExecutionResult(
            text: jsonEncode({
              'success': true,
              'mode': 'in_app_pip',
              'bvid': ?bvid,
              'mini_window_count': multitask.miniWindows.length,
            }),
          );
        }
        final route = args['route']?.toString() ?? (mediaArgs != null ? '/videoV' : '/home');
        final entry = multitask.buildQuickRouteTask(
          route,
          title: resolvedTitle.isNotEmpty ? resolvedTitle : null,
          icon: Icons.widgets_rounded,
          arguments: mediaArgs,
        );
        await multitask.openTaskAsMiniWindow(entry);
        return AgentToolExecutionResult(
          text: jsonEncode({
            'success': true,
            'mode': 'mini_window',
            'task_id': entry.id,
            'route': route,
            'mini_window_count': multitask.miniWindows.length,
          }),
        );

      default:
        return AgentToolExecutionResult(
          text: jsonEncode({'error': '未知客户端控制指令: $command'}),
          isError: true,
        );
    }
  }

  static bool _isEffectiveReadOnlyCall(
    String toolName,
    Map<String, dynamic> args,
  ) {
    if (toolName == 'bili_get_video_danmaku_and_subtitle') {
      final savePath = args['save_transcript_path']?.toString().trim() ?? '';
      return savePath.isEmpty;
    }
    if (readOnlyTools.contains(toolName)) return true;
    return switch (toolName) {
      'workspace_file_ops' => const {'bridge_status', 'checksums'}.contains(
          args['action']?.toString() ?? 'bridge_status',
        ),
      'bili_pgc_bangumi' => const {'timeline', 'my_follows', 'detail'}.contains(
          args['mode']?.toString() ?? 'timeline',
        ),
      'bili_download_video' => (args['action']?.toString() ?? 'status') == 'status',
      'schedule_agent_task' => (args['action']?.toString() ?? 'list') == 'list',
      'manage_custom_skill' => (args['action']?.toString() ?? 'list') == 'list',
      _ => false,
    };
  }

  AgentToolExecutionResult _updatePlan(
    Map<String, dynamic> args,
    AgentToolRuntimeCallbacks callbacks,
  ) {
    final rawSteps = args['steps'] as List? ?? const [];
    final steps = rawSteps
        .whereType<Map>()
        .map((m) => AgentPlanStep.fromJson(m.cast<String, dynamic>()))
        .where((s) => s.title.trim().isNotEmpty)
        .toList();
    callbacks.onUpdatePlan?.call(steps);
    return AgentToolExecutionResult(
      text: jsonEncode({
        'success': true,
        'step_count': steps.length,
        'done': steps.where((s) => s.status == 'done').length,
        'in_progress': steps.where((s) => s.status == 'in_progress').length,
        'pending': steps.where((s) => s.status == 'pending').length,
      }),
    );
  }

  Future<AgentToolExecutionResult> _workspaceWriteFile(
    Map<String, dynamic> args,
    AgentToolRuntimeCallbacks callbacks,
  ) async {
    final path = args['path']?.toString() ?? '';
    final guard = await callbacks.guardWriteAction(
      toolName: 'workspace_write_file',
      dedupKey: 'write_${path}_${DateTime.now().millisecondsSinceEpoch ~/ 2000}',
      summary: '写入工作区文件 $path',
      isHighRisk: false,
    );
    if (!guard.allowed) {
      return AgentToolExecutionResult(
        text: jsonEncode({'skipped': true, 'reason': guard.reason}),
      );
    }
    final out = await WorkspaceFileTools.writeFile(args);
    final map = _tryDecodeJsonMap(out);
    final ok = map?['success'] == true;
    callbacks.recordAudit(
      action: 'workspace_write_file',
      summary: '写入文件 $path',
      targetId: map?['uri']?.toString(),
      success: ok,
      detail: out,
    );
    return AgentToolExecutionResult(text: out, isError: !ok);
  }

  Future<AgentToolExecutionResult> _workspaceFileOps(
    Map<String, dynamic> args,
    AgentToolRuntimeCallbacks callbacks,
  ) async {
    final action = args['action']?.toString() ?? 'bridge_status';
    final isRead = action == 'bridge_status' || action == 'checksums';
    if (!isRead) {
      final guard = await callbacks.guardWriteAction(
        toolName: 'workspace_file_ops',
        dedupKey: 'fop_${action}_${args['path']}_${DateTime.now().millisecondsSinceEpoch ~/ 2000}',
        summary: '文件操作 $action ${args['path'] ?? ''}',
        isHighRisk: action == 'delete' || action == 'start_bridge',
      );
      if (!guard.allowed) {
        return AgentToolExecutionResult(
          text: jsonEncode({'skipped': true, 'reason': guard.reason}),
        );
      }
    }
    final out = await WorkspaceFileTools.manageFile(args);
    final map = _tryDecodeJsonMap(out);
    final isErr = map?.containsKey('error') == true;
    if (!isRead) {
      callbacks.recordAudit(
        action: 'workspace_file_$action',
        summary: '执行文件操作 $action',
        targetId: args['path']?.toString(),
        success: !isErr,
        detail: out,
      );
    }
    return AgentToolExecutionResult(text: out, isError: isErr);
  }

  Future<AgentToolExecutionResult> _scheduleAgentTask(
    Map<String, dynamic> args,
    AgentToolRuntimeCallbacks callbacks,
  ) async {
    if (callbacks.manageSchedule == null) {
      return AgentToolExecutionResult(
        text: jsonEncode({'error': '当前上下文未绑定定时任务调度器'}),
        isError: true,
      );
    }
    final action = args['action']?.toString() ?? 'list';
    if (action != 'list') {
      final guard = await callbacks.guardWriteAction(
        toolName: 'schedule_agent_task',
        dedupKey: 'sched_${action}_${args['name'] ?? args['id'] ?? ''}_${DateTime.now().millisecondsSinceEpoch ~/ 2000}',
        summary: '定时任务操作 $action ${args['name'] ?? args['id'] ?? ''}',
        isHighRisk: action == 'delete',
      );
      if (!guard.allowed) {
        return AgentToolExecutionResult(
          text: jsonEncode({'skipped': true, 'reason': guard.reason}),
        );
      }
    }
    final out = await callbacks.manageSchedule!(args);
    final map = _tryDecodeJsonMap(out);
    final isErr = map?.containsKey('error') == true;
    if (action != 'list') {
      callbacks.recordAudit(
        action: 'schedule_$action',
        summary: '定时任务 $action ${args['name'] ?? args['id'] ?? ''}',
        success: !isErr,
        detail: out,
      );
    }
    return AgentToolExecutionResult(text: out, isError: isErr);
  }

  Future<AgentToolExecutionResult> _manageCustomSkill(
    Map<String, dynamic> args,
    AgentToolRuntimeCallbacks callbacks,
  ) async {
    if (callbacks.manageCustomSkill == null) {
      return AgentToolExecutionResult(
        text: jsonEncode({'error': '当前上下文未绑定自定义 Skill 管理器'}),
        isError: true,
      );
    }
    final action = args['action']?.toString() ?? 'list';
    if (action != 'list') {
      final guard = await callbacks.guardWriteAction(
        toolName: 'manage_custom_skill',
        dedupKey: 'skill_${action}_${args['name'] ?? ''}',
        summary: '自定义技能 $action ${args['name'] ?? ''}',
        isHighRisk: action == 'delete',
      );
      if (!guard.allowed) {
        return AgentToolExecutionResult(
          text: jsonEncode({'skipped': true, 'reason': guard.reason}),
        );
      }
    }
    final out = await callbacks.manageCustomSkill!(args);
    final map = _tryDecodeJsonMap(out);
    final isErr = map?.containsKey('error') == true;
    if (action != 'list') {
      callbacks.recordAudit(
        action: 'skill_$action',
        summary: '自定义 Skill $action: ${args['name'] ?? ''}',
        targetId: args['name']?.toString(),
        success: !isErr,
        detail: out,
      );
    }
    return AgentToolExecutionResult(text: out, isError: isErr);
  }

  Future<AgentToolExecutionResult> _readArticleOrDynamic(
    Map<String, dynamic> args,
  ) async {
    final res = await BilibiliExtraTools.readArticleOrDynamic(args);
    return AgentToolExecutionResult(
      text: jsonEncode(res),
      isError: res.containsKey('error'),
    );
  }

  Future<AgentToolExecutionResult> _pgcBangumi(
    Map<String, dynamic> args, {
    required bool allowWrite,
    required AgentToolRuntimeCallbacks callbacks,
  }) async {
    final mode = args['mode']?.toString() ?? 'timeline';
    if (mode == 'follow' || mode == 'unfollow') {
      final guard = await callbacks.guardWriteAction(
        toolName: 'bili_pgc_bangumi',
        dedupKey: 'pgc_${mode}_${args['season_id']}',
        summary: '番剧订阅操作 $mode season_id=${args['season_id']}',
      );
      if (!guard.allowed) {
        return AgentToolExecutionResult(
          text: jsonEncode({'skipped': true, 'reason': guard.reason}),
        );
      }
    }
    final res = await BilibiliExtraTools.pgcBangumi(args, allowWrite: allowWrite);
    if (mode == 'follow' || mode == 'unfollow') {
      callbacks.recordAudit(
        action: 'pgc_$mode',
        summary: '番剧 $mode season_id=${args['season_id']}',
        targetId: args['season_id']?.toString(),
        success: res['success'] == true,
      );
    }
    return AgentToolExecutionResult(
      text: jsonEncode(res),
      isError: res.containsKey('error'),
    );
  }

  Future<AgentToolExecutionResult> _mallQuery(Map<String, dynamic> args) async {
    final res = await BilibiliExtraTools.queryMall(args);
    return AgentToolExecutionResult(
      text: jsonEncode(res),
      isError: res.containsKey('error'),
    );
  }

  Future<AgentToolExecutionResult> _getFollowAndFans(
    Map<String, dynamic> args,
  ) async {
    final res = await BilibiliExtraTools.queryFollowAndFans(args);
    return AgentToolExecutionResult(
      text: jsonEncode(res),
      isError: res.containsKey('error'),
    );
  }

  Future<AgentToolExecutionResult> _downloadVideo(
    Map<String, dynamic> args, {
    required bool allowWrite,
    required AgentToolRuntimeCallbacks callbacks,
  }) async {
    final action = args['action']?.toString() ?? 'status';
    if (action == 'download_video') {
      final guard = await callbacks.guardWriteAction(
        toolName: 'bili_download_video',
        dedupKey: 'dl_${args['bvid']}_${args['page'] ?? 1}',
        summary: '离线缓存下载 ${args['bvid']}',
      );
      if (!guard.allowed) {
        return AgentToolExecutionResult(
          text: jsonEncode({'skipped': true, 'reason': guard.reason}),
        );
      }
    }
    final res = await BilibiliExtraTools.manageDownloads(
      args,
      allowWrite: allowWrite,
    );
    if (action == 'download_video') {
      callbacks.recordAudit(
        action: 'download_video',
        summary: '加入离线缓存队列 ${args['bvid']}',
        targetId: args['bvid']?.toString(),
        success: res['success'] == true,
      );
    }
    return AgentToolExecutionResult(
      text: jsonEncode(res),
      isError: res.containsKey('error'),
    );
  }

  Future<AgentToolExecutionResult> _generateShareCard(
    Map<String, dynamic> args,
  ) async {
    final res = await BilibiliExtraTools.generateShareCard(args);
    return AgentToolExecutionResult(
      text: jsonEncode(res),
      isError: res.containsKey('error'),
    );
  }

  static Map<String, dynamic>? _tryDecodeJsonMap(String? raw) {
    if (raw == null || raw.isEmpty || !raw.trimLeft().startsWith('{')) {
      return null;
    }
    try {
      final d = jsonDecode(raw);
      return d is Map ? d.cast<String, dynamic>() : null;
    } catch (_) {
      return null;
    }
  }

  Future<AgentToolExecutionResult> _getAgentActionHistory(
    Map<String, dynamic> args,
    AgentToolRuntimeCallbacks callbacks,
  ) async {
    final actionFilter = args['action']?.toString() ?? 'all';
    final sourceFilter = args['source']?.toString() ?? 'all';
    final includeDeleted = args['include_deleted'] as bool? ?? false;
    final includeClientReplies =
        args['include_client_sent_replies'] as bool? ?? true;
    final limit = ((args['limit'] as num?)?.toInt() ?? 40).clamp(1, 150);

    final rawAudits = callbacks.getAuditLogs?.call(limit: 300) ?? const [];
    final deletedRpids = <int>{};
    final deletedDynIds = <String>{};

    for (final e in rawAudits) {
      if (!e.success) continue;
      if (e.action == 'delete_reply') {
        final detailMap = _tryDecodeJsonMap(e.detail);
        final r = (detailMap?['rpid'] as num?)?.toInt() ??
            int.tryParse(e.targetId ?? '');
        if (r != null && r > 0) deletedRpids.add(r);
      } else if (e.action == 'delete_dynamic') {
        final detailMap = _tryDecodeJsonMap(e.detail);
        final d = detailMap?['dyn_id']?.toString() ?? e.targetId;
        if (d != null && d.isNotEmpty) deletedDynIds.add(d);
      }
    }

    final records = <Map<String, dynamic>>[];
    final seenRpids = <int>{};

    for (final e in rawAudits) {
      if (actionFilter != 'all' && e.action != actionFilter) continue;
      if (sourceFilter != 'all' && e.category != sourceFilter) continue;

      final detailMap = _tryDecodeJsonMap(e.detail);
      int? rpid = (detailMap?['rpid'] as num?)?.toInt();
      int? oid = (detailMap?['oid'] as num?)?.toInt();
      String? bvid = detailMap?['bvid']?.toString();
      int? type = (detailMap?['type'] as num?)?.toInt();
      String? dynId = detailMap?['dyn_id']?.toString();

      // 兼容早期纯文本审计日志（例如 "回复 oid=123 (...)"）
      if (e.action == 'send_reply') {
        oid ??= int.tryParse(
          RegExp(r'oid=(\d+)').firstMatch(e.summary)?.group(1) ?? '',
        );
        bvid ??= _extractBvid(e.summary);
        if (oid == null && bvid != null) oid = IdUtils.bv2av(bvid);
        if (bvid == null && oid != null && oid > 0) bvid = IdUtils.av2bv(oid);
        if (rpid == null && e.targetId != null && oid != null) {
          final parsedTarget = int.tryParse(e.targetId!);
          if (parsedTarget != null && parsedTarget > 0 && parsedTarget != oid) {
            rpid = parsedTarget;
          }
        }
        type ??= 1;
      } else if (e.action == 'publish_dynamic' || e.action == 'repost_dynamic') {
        dynId ??= e.targetId;
      }

      final isDeleted = (rpid != null && deletedRpids.contains(rpid)) ||
          (dynId != null && deletedDynIds.contains(dynId));
      if (!includeDeleted && isDeleted) continue;

      if (rpid != null && rpid > 0) seenRpids.add(rpid);

      records.add({
        'id': e.id,
        'timestamp_iso': DateTime.fromMillisecondsSinceEpoch(
          e.timestampMs,
        ).toIso8601String(),
        'source': e.category,
        'action': e.action,
        'success': e.success,
        'deleted': isDeleted,
        'summary': e.summary,
        if (oid != null && oid > 0) 'oid': oid,
        if (bvid != null && bvid.isNotEmpty) 'bvid': bvid,
        'type': ?type,
        if (rpid != null && rpid > 0) 'rpid': rpid,
        if (detailMap?['root'] != null) 'root': detailMap!['root'],
        if (detailMap?['parent'] != null) 'parent': detailMap!['parent'],
        if (detailMap?['message'] != null) 'message': detailMap!['message'],
        if (dynId != null && dynId.isNotEmpty) 'dyn_id': dynId,
      });
      if (records.length >= limit) break;
    }

    if (includeClientReplies &&
        (actionFilter == 'all' || actionFilter == 'send_reply') &&
        sourceFilter == 'all' &&
        records.length < limit) {
      final replyBox = GStorage.reply;
      if (replyBox != null && replyBox.isOpen) {
        final selfMid = Accounts.main.isLogin ? Accounts.main.mid : 0;
        for (final key in replyBox.keys) {
          if (records.length >= limit) break;
          try {
            final bytes = replyBox.get(key);
            if (bytes == null) continue;
            final info = ReplyInfo.fromBuffer(bytes);
            final rpid = info.id.toInt();
            if (rpid <= 0 || seenRpids.contains(rpid)) continue;
            if (deletedRpids.contains(rpid) && !includeDeleted) continue;
            if (selfMid > 0 &&
                info.mid.toInt() > 0 &&
                info.mid.toInt() != selfMid) {
              continue;
            }
            final oid = info.oid.toInt();
            final type = info.type.toInt();
            final ctimeMs = info.ctime.toInt() * 1000;
            records.add({
              'id': 'local_reply_$rpid',
              if (ctimeMs > 0)
                'timestamp_iso': DateTime.fromMillisecondsSinceEpoch(
                  ctimeMs,
                ).toIso8601String(),
              'source': 'client_reply_cache',
              'action': 'send_reply',
              'success': true,
              'deleted': deletedRpids.contains(rpid),
              'oid': oid,
              if (type == 1 && oid > 0) 'bvid': IdUtils.av2bv(oid),
              'type': type,
              'rpid': rpid,
              if (info.root.toInt() > 0) 'root': info.root.toInt(),
              if (info.parent.toInt() > 0) 'parent': info.parent.toInt(),
              'message': info.content.message,
            });
          } catch (_) {}
        }
      }
    }

    return AgentToolExecutionResult(
      text: jsonEncode({
        'count': records.length,
        'deleted_rpid_count': deletedRpids.length,
        'records': records,
      }),
    );
  }

  static String? _extractBvid(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    final m = RegExp(r'(BV[0-9A-Za-z]{10})').firstMatch(raw);
    return m?.group(1);
  }

  static String _clip(String s, int max) =>
      s.length <= max ? s : '${s.substring(0, max)}...';
}
