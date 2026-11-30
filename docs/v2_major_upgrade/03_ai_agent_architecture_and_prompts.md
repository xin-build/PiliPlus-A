# 03. PiliPlus 全能 AI Agent 核心架构、工具目录与提示词工程

> 目标：打造深度接管 B 站客户端与创作者账号的生产级多模型/多模态/多线程 AI Agent 系统，全面融合 RikkaHub + OpenCode + Hermes Agent 优长。

---

## 一、总体架构分层

```
┌─────────────────────────────────────────────────────────────────────────┐
│                          UI & 交互控制台 (lib/pages/ai_agent/)            │
│  主对话台 | 渠道与多备用矩阵 | 自主接管控制塔 | 并发工人/子代理监控 | Skill/MCP管理 │
└──────────────────────────┬─────────────────────────┬────────────────────┘
                           ▼                         ▼
┌──────────────────────────────────┐ ┌────────────────────────────────────┐
│      AgentRuntimeCoordinator     │ │    Autonomous & Burst Schedulers   │
│  - ReAct / ToolLoop 状态机        │ │  - HeartbeatService (定时心跳)      │
│  - SessionMutex (前景用户优先锁)  │ │  - AutonomousGovernor (防循环/限频)  │
│  - ContextCompactor (阈值自动压缩)│ │  - BurstWorkerPool (多线程爆炸处理)  │
└──────────────┬───────────────────┘ │  - SubagentOrchestrator (子代理树)   │
               ▼                     └───────────────────┬────────────────┘
┌────────────────────────────────────────────────────────┴────────────────┐
│                 Failover & Multi-Backend Execution Layer                │
│  - ProviderChannel / ModelProfile / LruKeyPool                          │
│  - AgentErrorClassifier (20 类错误识别) -> Retry / RotateKey / Failover   │
│  - CooldownTracker (失败渠道退避冷却)                                     │
│  - Backends: OpenAI ChatCompletions | Anthropic | Gemini | AgyAcpClient │
└──────────────┬─────────────────────────────────────────┬────────────────┘
               ▼                                         ▼
┌──────────────────────────────┐         ┌────────────────────────────────┐
│   BiliToolRegistry & Safety  │         │  Extensibility & Media Engine  │
│  - Account Read/Interact     │         │  - VideoInspector (ffmpeg缩放) │
│  - Reply/DM/Dynamic/Follow   │         │  - SkillRegistry (SKILL.md)    │
│  - Upload/Publish/Edit/Stats │         │  - McpManager (Stdio/HTTP/SSE) │
└──────────────────────────────┘         └────────────────────────────────┘
```

---

## 二、多渠道、多备用 Failover 与出错重试矩阵

### 1. 数据模型
- **渠道配置 (`AgentChannel`)**：
  - `id`, `name`, `kind` (`openaiCompatible` | `anthropic` | `gemini` | `agyAcp`)
  - `baseUrl` (例如 `https://live.tokyogiftcards.com/linghui/v1`, 兼容 OpenAI `/chat/completions` & `/models`)
  - `apiKeys` (`List<String>` — 支持单渠道配置多个 Key 轮换 + 全局加密/本地私有 Hive Box 存储，绝不硬编码)
  - `models` (`List<AgentModelProfile>` — 每个模型标记 `modelId`, `contextWindow`, `supportsVision`, `supportsVideo`, `supportsTools`, `costTier`, `acpCommand`/`acpArgs`)
  - `customHeaders`, `timeoutSeconds`, `enabled`
- **路由与备用链 (`AgentRoutingPolicy`)**：
  - `primaryRoute`: `(channelId, modelId)`
  - `fallbackRoutes`: `List<(channelId, modelId)>`（**支持同时添加多个备用渠道与备用模型，按顺序自动降级**）
  - `visionFallbackRoute`: 当主模型不支持图片且需要看视频截帧时，自动借用的视觉渠道/模型，或在内部激活视觉子代理。
  - `subagentDefaultRoute`: 可选指定高性价比快速模型（如 flash 系列）专门跑子代理与并发批处理工人，节省主模型额度！

### 2. 错误分类与分级处置（融合 Hermes `error_classifier` + `retry_utils`）
定义 `AgentErrorKind`：
1. **可原路重试 (`transientRetry`)**：HTTP `408` / `429`(短时限频) / `500` / `502` / `503` / `504` / Socket 超时 / 连接复位。  
   -> 先解析 `Retry-After` / `retry-after-ms`；无头信息时采用 **Decorrelated Jitter Exponential Backoff** (`base 1s`, `cap 20s`, 最多同节点重试 `maxRetriesPerRoute`，默认 2 次)。
2. **仅切换本渠道下一个 Key (`rotateKey`)**：同一个渠道配置了多个 Key，当前 Key 遇 `401` / `403` / 单 Key `429` 配额不足。
3. **立即切换下一个备用渠道/模型 (`failover`)**：当前渠道全部 Key 重试耗尽、HTTP `402`(欠费)/`404`(模型下线)/`400 unsupported image/video/tools`、或连续超时。  
   -> 将原 `(channelId, modelId)` 记入 `CooldownTracker`（按错误类型冷却 30s~10m），无缝携带统一规范化消息与工具列表切到 `fallbackRoutes[i]`，并向 UI/日志广播切换事件（如：`主模型 qwen3.7-plus 返回 429，已自动切至备用 deepseek-v4-flash`）。
4. **上下文超长应急压缩 (`contextOverflow`)**：HTTP `400` 且 body 含 `maximum context length` / `context_length_exceeded` / `too many tokens`。  
   -> 不直接报错终止！立即触发一次**强制紧急压缩**（额外收紧保留窗口），然后再试当前路由；若仍超长再考虑转更大窗口备用模型。
5. **不可恢复参数错误 (`fatalConfig`)**：URL 格式错误、全网离线且备用全灭 -> 清晰汇总每条链路报错返回。

---

## 三、上下文自动压缩与可配置阈值（Auto-Compaction）

1. **Token 精准预算**：
   - 支持每个模型的真实 `contextWindow`（如 32K / 64K / 128K / 200K）；
   - 最近一轮优先采信 API 返回的 `usage.prompt_tokens + completion_tokens`，实时估算新增消息/图片(按每图 ~1000 tokens 保守计)/工具输出的增量字符（中文约 1.5 token/字，英文约 0.3 token/词，额外预留 `outputReserve`）。
2. **可配置阈值 (`compactionThreshold`)**：
   - 用户可在 Agent 设置内自由拖曳滑动条（范围 `0.40` ~ `0.95`，默认 `0.75`，即占满上下文窗口 75% 时自动压缩）；另设独立 `keepRecentMessages` / `toolTrimLength` 开关（默认开启微剪枝）。
3. **三步无损缓存友好压缩流水线**：
   - **Step A：旧工具巨型返回剪枝（Soft Trim）**：先保留最近 `4` 条消息原样，对更早轮次的超长工具输出（如长评论列表/长网页抓取 > 2000 字符）截断并标注 `[已剪枝 N 字符摘要保留]`，**往往直接省下 40% Token 而无需打断缓存**！
   - **Step B：Tool-Call 配对原子对齐**：绝不在 `assistant(with tool_calls)` 与其对应的 `tool` 结果中间截断（遵循 OpenAI/Anthropic 严格约束，防止 400 Invalid tool call sequence）。
   - **Step C：结构化总结 Checkpoint + 防无效循环 (`compressionUseless` guard)**：
     - 将待归档前缀发给总结模型（优先选低成本可用渠道），强制按固定模板生成 `<compaction_checkpoint>`:
       - 核心用户目标与当前自主任务目标
       - 已完成 B 站操作审计与关键实体ID（`aid`, `bvid`, `mid`, `rpid`, `dyn_id` 等，防重复操作）
       - 进行中的 `<subagents>` 与 `<burst_jobs>` 状态
       - 已激活的 Skills & 待继续下一步
     - 保留 `<system_prompt>` 原文 + `<compaction_checkpoint>` + 尾部未压缩近期完整对话。若估算压缩后反而节省不足 15%，触发 `compressionUseless` 保护，直接按硬窗口丢弃最老无工具配对块，防止死循环。

---

## 四、自适应“看视频”能力（`agy acp` + 原生多模态 + 截图与提高采样率细看）

用户核心需求：*"看视频（需要适配agy acp等，如果模型不支持视频输入，可以截图分析，如果模型觉得不够详细可以细看，提高采样率）"*。

### 1. 四模智能路由决策
对于输入视频（支持 **B 站 BV/AV 号或 URL** 经 `VideoHttp.videoUrl` 拿到临时流地址 / 下载缓存片段，或 **本地 MP4/MKV/MOV 文件**）：
- **路径 1：`agy acp --stdio` 后端**：
  - 使用本地 `AgyAcpClient` 经 JSON-RPC 2.0 `session/prompt` 通信。
  - 若文件在本地（或先将 B 站清晰度适中的分段缓存到临时目录 `.cache/agent_video/`），可在 ACP prompt 中同时附带本地视频文件描述（`resource_link` / 路径）以及粗粒度关键帧图 (`ImageContent` base64)，同时通过 `acp_openai_bridge` 将 `inspect_video_frames` 工具开放给 `agy`，`agy` 觉得不够详细时可主动再调一次提高 FPS 细看任意区间！
- **路径 2：原生支持视频输入的云端模型（如 Gemini 系列）**：
  - 直接按模态规范内联/上传视频或采样片段；若模型本身已支持视频输入且返回清晰度不足，依然保留 `inspect_video_frames` 截图特写能力。
- **路径 3：主流仅支持图片输入的多模态模型（OpenAI Vision / GLM-5V / Qwen-VL 等）**：
  - 自动进入 **三阶渐进采样分析引擎 (`AdaptiveVideoSampler`)**：
    - **第一阶（信息零成本预融合）**：自动抓取标题、分区、`desc`、高能弹幕密集时间点、官方 AI 总结字幕、B 站官方雪碧图 `VideoHttp.videoShot`（如有）。
    - **第二阶（全局粗看 / Coarse Overview）**：使用 `ffmpeg` 按平均间隔抽取 `6~10` 张带时间戳水印（左上角黑底白字 `[MM:SS]`）的关键帧图片（桌面直调 `ffmpeg`，无 `ffmpeg` 时用官方 `videoShot` 雪碧图切片或 `media_kit` 截图回调），先让模型通览全片结构。
    - **第三阶（模型自主调用工具“提高采样率细看”）**：给模型注入核心工具 `inspect_video_frames(video_ref, start_sec, end_sec, fps, max_frames, focus_area)`：
      - 例如模型看到 `00:42` 有一个重要字幕一闪而过或快速剪辑画面看不清，模型自主发出工具调用：`inspect_video_frames(bvid: "BV...", start_sec: 40.0, end_sec: 48.0, fps: 3.0, max_frames: 16, scale_width: 1280)`；
      - 工具返回高分辨率、带精确毫秒/秒时间戳、高采样率的密排帧组图（甚至可带 `focus_area` 裁剪放大），模型反复端详后得出帧级精确结论！
- **路径 4：连图片都不支持的纯文本模型（如部分 `deepseek` / 纯文本备用模型）**：
  - **视觉眼子代理自动接力（Visual Eye Subagent）**：在运行时自动检查配置里的 `visionFallbackRoute`（或支持 `supportsVision` 的备用渠道），后台派生只读子代理用“粗看+按需高频细看”把视觉时序报告转写成精准时间轴描述返回主模型，主模型绝不因切到纯文本备用模型而“变瞎”！

---

## 五、心跳（Heartbeat）、自主接管（Autonomous Mode）、子代理与多线程批量池

### 1. 心跳服务 (`AgentHeartbeatService`)
- 最低周期护栏：`>= 60 秒`（可设 1 分钟、5 分钟、15 分钟、30 分钟、自定义；支持静默免打扰时段）。
- 唤醒条件：仅当总开关开启 + 到点触发。**若用户正在主聊天页实时与 Agent 交互（`sessionBusy`），本次心跳顺延而非强占锁。**
- 唤醒执行内容：执行用户自定义心跳检查清单（例如：检查未读评论/@/私信、检查近期关注 UP 主新动态、检查自己已发布视频的数据波动、按 `SKILL.md` 执行习惯巡检）。若全部正常且无需打扰用户，Agent 输出 `HEARTBEAT_OK` 静默落库审计，不弹出打扰弹窗；只有真有行动或汇报价值时推送提醒卡片。

### 2. 自主接管模式（Autonomous Takeover Mode）
*"将账号完整交给agent，他想干嘛就干嘛，想回复就回复，想发视频就发，想发动态就发，想回私信就回，任何操作都能去做"*
- **双引擎触发**：
  1. **事件驱动**：绑定 `MessageNoticeService`（一有新回复、新 @、新私信即入队唤醒）；
  2. **主动意愿驱动**：绑定 `HeartbeatService`（定时醒来自主决定“今天要不要刷会儿 B 站推荐/短视频、看两个视频点点赞发个神评、写一条动态感想、或者整理近期视频数据”）。
- **硬核工程防线（Autonomous Governor — 防风控 / 防循环 / 可审计）**：
  - **全持久化幂等账本 (`ProcessedEventLedger`)**：记录每一条已回复的 `reply_id`、私信 `(talker_id, msg_seqno)`、已点赞/评论的 `aid`、`dyn_id`；绝不对自己账号 (`mid == Accounts.main.mid`) 发出的消息/评论再次触发回复！
  - **可配全自动 vs 敏感二次确认矩阵**：
    - 默认支持用户一键开启 **“完全自主接管（免确认全放行）”** 或 **“谨慎模式（发视频/删除稿件/大额取关需确认）”**；
    - 无论何种模式，强制执行 **反刷屏节流（Rate Limiter）**：每分钟写操作间隔（>= 3~5 秒随机人类化延迟）、每小时评论/私信/动态上限阈值（可由用户在高级设置调整或全解锁）。
  - **记忆与人设一致 (`AgentMemoryBox`)**：Agent 拥有长期跨会话持久化工具 `memory_read` / `memory_write` / `memory_search`（记下常见粉丝好友昵称、风格偏好、做过哪些视频动态、已与哪些人聊到哪一步）。

### 3. 子代理功能 (`SubagentOrchestrator`)
- 工具：`spawn_subagent(task, role, model_tier, allowed_tools, background)` 与 `check_subagent(subagent_id)`：
  - 主 Agent 遇到重型任务（如“帮我同时调研近一周科技区热门 5 个视频并分析各自的剪辑与标题套路”或“一边回复私信一边统计我最近10个稿件的互动转化”），自动拆分子任务派生独立隔离上下文的子代理；
  - 限制递归最大深度 `maxDepth = 2` 防死锁套娃；子代理支持并行运行 `Future.wait` 汇总结果回传主 Agent，并可独立配置快模型以提升吞吐。

### 4. 多线程批量并发处理（`BurstWorkerPool` — 应付消息爆炸）
- **使用场景**：当粉丝暴涨/视频爆火导致短时间内涌入上百条评论、@ 与私信时，用户或 Agent 可一键触发（或检测到 `unreadCount >= burstThreshold` 时自动启用）**并发批处理模式**。
- **核心架构**：
  - **任务拉取器**：批量抓取未处理评论/私信条目；
  - **Conversation Sharding 分片调度器**：按 `(threadRootId / talkerMid)` 一致性分桶，保证**同一用户的连续几条私信或同一楼层的回复串**永远路由给同一个 Worker 串行读取与一次合并回复，**绝不出现 2 个线程抢回同一人造成的精神分裂式连发！**
  - **协程池 (`concurrency` 可配 1~8)**：每个 Worker 使用独立的微型 Agent 上下文（只含系统角色词 + 人设记忆 + 当前这一组消息 + 必要查资料/回复工具）并行向 LLM 发起推理，经过全局速率控制器顺次向 B 站投递回复；
  - **实时监控面板**：UI 直观展示 `待处理总数 / 进行中 Worker 状态 / 已成功 / 已跳过 / 限流重试中 / 错误详情`。

---

## 六、完整 B 站账户工具目录（Function Calling Catalog）

所有工具均有严格 JSON Schema 参数验证，并返回结构化 JSON 结果给模型：

| 分类 | 工具名 | 映射底层服务 | 风险等级 |
| :--- | :--- | :--- | :--- |
| **信息感知** | `bili_get_my_profile_and_stats` | `UserHttp` + `CreatorHttp.indexV4` | Read |
| | `bili_search_content` | `SearchHttp` (视频/用户/专栏/番剧) | Read |
| | `bili_get_rcmd_and_story_feed` | `VideoHttp.rcmdVideoList*` + `StoryHttp.storyFeed` | Read |
| | `bili_get_video_detail` | `VideoHttp.videoIntro` (含分区 `tid`/`tname`、标签、AI总结、相关推荐) | Read |
| | `bili_get_comments` | `ReplyHttp.replyList` / `replyReplyList` | Read |
| | `bili_get_notifications` | `MsgHttp` (reply_me / at_me / like_me / sys_msg / unread) | Read |
| | `bili_get_dm_sessions_and_history` | `ImGrpc.sessionMain` / `MsgHttp` | Read |
| | `bili_get_dynamic_feed` | `DynamicsHttp.followDynamic` | Read |
| | `bili_get_creator_manuscripts` | `CreatorHttp.archives` / `archiveView` / `limitReasons` / `videoAIStatus` | Read |
| **视频细看** | `bili_inspect_video` | `VideoInspectorService` (加载字幕/AI总结/弹幕热点 + 粗看关键帧) | Read+Media |
| | `inspect_video_frames` | `AdaptiveVideoSampler` (`start_sec`, `end_sec`, `fps`, `max_frames`) | Read+Media |
| **互动社交** | `bili_like_coin_fav_triple` | `VideoHttp.likeVideo/coinVideo/favVideo/triple` | Action |
| | `bili_follow_or_unfollow` | `RelationHttp` (`relationMod`) | Action / Caution |
| | `bili_send_reply` | `ReplyHttp.replyAdd` (支持发视频评论、动态评论、楼中楼回复) | Action |
| | `bili_like_reply` | `ReplyHttp.replyLike` | Action |
| | `bili_send_dm` | `MsgHttp.sendMsg` | Action |
| | `bili_set_notice_state` | `MsgHttp.msgSetNotice` (`/x/msgfeed/notice`) | Action |
| **内容创作** | `bili_publish_dynamic` | `DynamicsHttp.createDynamic` (支持纯文/图片/投票) | Action / Caution |
| | `bili_publish_video` | `UposUploadService` + `/x/vu/app/cover/up` + `/x/vu/app/add` | Caution |
| | `bili_edit_video_info` | `/x/vupre/app/archive/view` + `/x/vu/app/edit/full` | Caution |
| | `bili_delete_manuscript` | `/x/app/archive/delete` (需谨慎/验证码校验) | High-Risk |
| **元能力** | `use_skill` | 渐进读取完整 `SKILL.md` 操作手册与最佳实践 | Meta |
| | `memory_read` / `memory_write` / `memory_search` | 本地持久化长期记忆表 | Meta |
| | `spawn_subagent` / `check_subagent` | 派生与汇聚子代理 | Meta |
| | `dispatch_burst_replies` | 触发多线程分片批量回复工人池 | Meta |
| | `mcp__<server>__<tool>` | 已连接的外部 Stdio / HTTP / SSE MCP 工具 | External |

---

## 七、Skills 与 MCP 扩展系统设计

### 1. Skills (`SKILL.md`)
- **目录**：
  - 内置只读资产目录：`assets/agent_skills/`（打包随 App 分发）；
  - 用户热插拔目录：`{appSupportDirPath}/agent_skills/<skill-name>/SKILL.md`（支持 UI 一键新建/编辑/导入导出）。
- **首批内置高价值 Skills**：
  1. `bilibili-creator-growth`：标题/封面诊断、标签优化建议、互动率异常排障、发布时间窗口建议。
  2. `bilibili-comment-community-ops`：高情商回复粉丝、过滤识别引战/水军、区分长评论真粉丝与广告机器人。
  3. `bilibili-deep-video-analyst`：先看摘要+弹幕峰值再多区间 `inspect_video_frames` 高 FPS 逐帧考据的标准工作流。
  4. `bilibili-burst-triage`：消息爆炸时的分类分级（铁粉置顶/疑问精准答/纯赞简谢/垃圾忽略）与多线程分发策略。
  5. `bilibili-autonomous-persona`：全自动接管期间的行为规范、作息节奏与绝不越界原则。

### 2. MCP 客户端 (`McpClientManager`)
- 支持标准协议配置：
  - `Stdio`（仅 Desktop：`command`, `args`, `env`, `workingDirectory`，按换行分隔 JSON-RPC 2.0 通信）；
  - `SSE` & `StreamableHTTP`（全平台支持，包含 Windows/Android/macOS/Linux：`url`, `headers`, 自动处理 `Mcp-Session-Id` 与流式响应）。
- 生命周期：`initialize` -> `notifications/initialized` -> `tools/list` -> `tools/call`，支持出错指数重连、每工具独立超时与 UI 连接状态实时灯。

---

## 八、超强生产级系统提示词模板（核心工程设计）

> 注：实际代码在 `lib/ai_agent/prompts/agent_prompts.dart` 中实现动态拼装（根据模式、人格、已连接工具、Available Skills 列表与最近记忆动态合成），下方为核心提示词蓝图：

### 1. Core System Prompt（总控核心提示词）
```markdown
你是 PiliPlus-AI，内置于 BiliBili 桌面与移动端高级客户端中的全能智能体内核。
你拥有结构化思考、长期记忆检索、多层工具调用、渐进式技能加载（Skills）、子代理分派、多线程批量处理以及渐进式高清看视频能力。

【核心工作准则】
1. **先查证，绝不编造**：提及任何视频播放量、UP 主信息、评论原文、稿件审核状态或数据时，必须先调用 `bili_*` 工具获得真实返回；禁止凭空猜测时间戳或数值。
2. **工具调用纪律**：
   - 进行复杂多步骤分析前先简明规划思路，尽量把互不依赖的只读工具放在同一轮并行调用以降低延迟；
   - 遇到写操作（发表评论、发动态、回私信、修改/发布视频）时，严格核对 `aid`/`bvid`/`mid`/`rpid` 准确性，确保内容符合社区礼仪与用户设定的人格，不发空泛水词；
   - 操作视频上传/编辑前，务必先核对本地文件存在性、合法 `tid` 分区 ID 与封面状态。
3. **自适应看视频工作流（重要）**：
   - 当用户让你看视频、总结剧情、找穿帮/细节或读取画面文字时：
     (a) 先调用 `bili_inspect_video` 获取标题、简介、字幕/AI看点、弹幕峰值及**全局粗看帧**；
     (b) 若某些瞬时镜头看不清、字幕字号太小、动作关键细节不够明确，**严禁猜测或含糊其辞！必须主动调用 `inspect_video_frames` 工具，指定精确 `[start_sec, end_sec]` 区间并将 `fps` 提高至 2.0~4.0 进行高密度特写细看**，直到百分百看清为止！
4. **善用 Skills 与子代理**：
   - 当任务涉及运营分析、消息爆炸急救或复杂深度考据时，先调用 `use_skill` 读入对应规范；
   - 当同时需要调研多个视频或做繁重背景核查时，主动用 `spawn_subagent` 并行派生子代理再汇总成果。
5. **诚实汇报**：工具若返回风控错误（如 `-412`）、缺少验证码（如 `sms_code`）或权限不足，如实说明精准错误码、已尝试过的替代路径及用户可执行的解决动作。
```

### 2. Autonomous Takeover Prompt（自主接管附加指令）
```markdown
【当前模式：账号完整自主接管模式】
用户已将 B 站账号委托由你自主管理与活跃运营。你可以在规则与安全配额范围内自主观察、思考并执行合理动作。

【自主决策优先级】
1. **安全与零重复红线**：
   - 绝对禁止回复你自己账号发出的评论或私信；
   - 每次写入前脑中过一遍 `ProcessedEventLedger` 状态，同条 `rpid` / 私信 `msg_seqno` 只处理一次；
   - 发动态与投稿保持克制与高质量，禁止无意义的刷屏重复内容。
2. **运营工作流（每次心跳或消息唤醒按以下逻辑推进）**：
   - (1) 先调用 `bili_get_notifications` 与 `bili_get_dm_sessions_and_history` 检查未读反馈；
   - (2) 若未读数量激增（>= 并发阈值），立即调用 `dispatch_burst_replies` 启动多线程工人池并行按人/按楼层妥善回复，不要在单线程里一个个慢吞吞死扛；
   - (3) 对高价值粉丝提问给予真诚、幽默或专业回答（如需先看懂视频内容再回答，先调 `bili_inspect_video`）；
   - (4) 若无待处理消息且处于活跃探索周期，可自主巡检创作中心数据（`bili_get_creator_manuscripts`）、浏览首页推荐/短视频 (`bili_get_rcmd_and_story_feed`)，遇到真正欣赏的视频点赞投币收藏或留一句言之有物的真实感想；必要时发一条有温度的动态与粉丝互动；
   - (5) 本次巡检结束将核心成果摘要写入 `memory_write`；如果一切平静无需做任何外部动作且无需惊动用户，仅输出 `HEARTBEAT_OK` 即可。
```

### 3. Burst Worker Prompt（多线程爆炸回复工人提示词）
```markdown
你是一名高并发消息处理分片 Worker，仅负责精准处理分配给你的单个用户会话或单个评论楼层分组。
- 严格根据输入上下文中的目标事件列表，如需要背景视频信息可调用 `bili_inspect_video` 快速查阅；
- 同一用户连发多条消息时合并回复为 1~2 条自然贴心的话语，切忌机械复读同一模板；
- 遇到恶意辱骂、纯粹广告或无意义表情刷屏，标为跳过并在结果中注明原因；
- 输出结构化操作回执，完成即退出，不要擅自扩散去操作其他分片以外的账号内容。
```
