# 02. 开源 Agent 框架深度对标与融合选型（RikkaHub / OpenCode / Hermes Agent）

> 参考源码均位于 `F:\piliplus\third_party\`（本地参考学习，不打包进最终客户端）。

---

## 一、三大开源框架核心基因剖析

### 1. RikkaHub（Kotlin / Compose 移动端优先架构）
**代表性优点**：
1. **无状态 Provider 与统一请求中间层（`Provider<T>` + `OpenAI/Anthropic/Gemini` 适配）**：
   - 将多厂商差异折叠在统一流接口内（增量 `StreamChunk` + `UIMessagePart`），上层 UI 与 Agent Runner 完全不知道底层跑的是 OpenAI、Claude 还是 Gemini。
2. **UI 友好的部分消息模型（`UIMessagePart`）**：
   - 将文本、Reasoning/Thinking 思维链、ToolCall 状态（pending/running/success/error）、图片/文件附件建模为强类型 Part 列表，支持流式局部刷新，绝不卡死主线程。
3. **多 Key 轮换（`LruKeyRoulette`）与退避重试（`withRetry`）**：
   - 每个渠道支持多个 API Key，出错时自动按 LRU 轮换下一个可用 Key。
4. **滞回上下文裁剪 + 自动摘要检查点（Hysteresis Compaction + `Paused` 中断恢复）**：
   - `CONTEXT_KEEP_RATIO = 0.5f`，同时检测“压缩是否有效（`compressionUseless`）”，防止历史过少却反复触发无效压缩死循环；支持回合内中途超出上下文时暂停、压缩并续跑。
5. **渐进式加载 `SKILL.md`（`use_skill` 工具）**：
   - 系统提示词只注入 Skill 清单（Name + Description，仅占几百 Token），模型需要某领域能力时再显式读取全文指令。

**单独使用 RikkaHub 的短板**：
- ❌ 缺少跨 Provider / 跨模型的 **Failover 备用链条与错误冷却器**（当前 Key 所在的整个上游挂了无法自动换到另一家备用模型）。
- ❌ 缺少心跳（Heartbeat）、后台自主执行、子代理并发调度与 CLI/ACP (`agy acp`) 外部执行器桥接。

---

### 2. OpenCode（TypeScript / 模块化编程 Agent & ACP 生态）
**代表性优点**：
1. **原生 ACP（Agent Client Protocol）JSON-RPC 双向协议**：
   - 完整实现 `initialize` -> `session/new` -> `session/prompt`（支持文本、`ImageContent`、`resource_link`）-> `session/update` 流式增量推送 -> `requestPermission` 工具授权交互 -> `session/cancel`。
   - 对接 `agy acp --stdio`（本地已实测安装）简直是天作之合！
2. **后台与子代理状态摘要追踪（`<subagents>` / `<background-work>` in Compaction）**：
   - 在长对话自动压缩时，把活跃的子代理 ID、后台批处理进度专门写入结构化段落，压缩后主 Agent 依然记得“刚才派了哪个子代理在看哪个视频/回哪批私信”。
3. **强健的 MCP 双传输与瞬断重试**：
   - 支持 Stdio 与 Streamable HTTP / SSE，识别 `408/429/5xx != 501` 瞬态重连；Skill 扫描使用目录白名单防路径穿越。
4. **Tool Output Trim 与 Structured Summary**：
   - 先截断过老的超长工具返回再决定是否重总结，省成本又稳健。

**单独使用 OpenCode 的短板**：
- ❌ 偏向编程 IDE 工具箱，不具备移动端/桌面端账号运营的定时心跳、自主接管风控与消息爆炸多线程消费者模型。

---

### 3. Hermes Agent（Python / 全自主长程运行 Agent 典范）
**代表性优点**：
1. **工业级 20 类错误分类与主备模型 Failover + Cooldown 系统**：
   - `error_classifier.py` 精确识别：`rate_limit` / `upstream_rate_limit` / `context_overflow` / `image_too_large` / `auth_error` / `billing` / `model_not_found` / `timeout` / `server_error` 等；
   - `ParseRetryAfter` 解析标准 `Retry-After` 头与 `retry-after-ms`，结合 Decorrelated Jitter 指数退避；
   - `fallback_cooldown.py` 为连续失败的主渠道设置分级冷却时间窗，冷却期间直接直连健康的 Fallback 渠道，恢复后平滑回切。
2. **ACP + Prompt Tool-Call Bridge (`acp_client.py` + `acp_openai_bridge.py`)**：
   - 当对接 ACP/CLI 智能体（或不支持原生 OpenAI `tools` JSON 参数的模型）时，用严格 `<tool_call>{...}</tool_call>` 桥接解析器把 B 站本地工具无缝暴露给 `agy acp`，让本地 `agy` 也能调用 B 站点赞、评论、发动态、看弹幕！
3. **原生 Heartbeat 心跳与安全唤醒（`heartbeat.py`）**：
   - `MIN_INTERVAL_SECONDS = 60` 防高频刷接口；仅在用户空闲（非前景实时敲字阻塞）时唤醒检查待办事项（通知增量、评论回复、定期创作汇报），绝不与前台用户对话打架；若一切平静支持返回 `HEARTBEAT_OK` 静默消费不骚扰用户。
4. **子代理防失控约束（`delegate_tool.py`）**：
   - 限制最大嵌套深度 `MAX_DEPTH`（禁止孙代无限套娃）、独立工具沙盒、并发上限与超时强制回收，最后汇聚干净结果返回父 Agent。
5. **批量并发任务架构与视觉预校验（`batch_runner.py` + `vision_tools.py`）**：
   - 支持 Worker 线程池消费批量待处理任务（正好用于应付 B 站私信/评论爆炸）；图片传输前预校验格式、尺寸、像素体积并智能压缩，防超限 400 错误。

---

## 二、PiliPlus AI Agent 融合架构选型矩阵

我们将在 `F:\piliplus\lib\ai_agent\` 用纯 Dart/Flutter（不引入沉重第三方运行时）融合三者之长：

| 能力模块 | 吸收来源 | PiliPlus Dart 实现形态 |
| :--- | :--- | :--- |
| **统一多渠道 LLM + 流式模型** | RikkaHub `Provider` + `UIMessagePart` | `AgentProviderClient`（OpenAI Compat / Anthropic / Gemini / `agy acp --stdio`）+ 强类型 `AgentMessagePart`（text, reasoning, toolCall, toolResult, image, videoRef） |
| **多 Key 轮换 + 多渠道备用 Failover + 冷却** | Hermes `error_classifier` + `fallback_cooldown` + RikkaHub `LruKeyRoulette` | `LruKeyPool` + `ProviderFailoverRouter`（支持配置主选 + N 条不同 Provider/Model 的备用链路） |
| **退避重试策略** | Hermes `retry_utils` + OpenCode MCP retry | `AgentRetryExecutor`（Honor `Retry-After` + Decorrelated Jitter + 按 `AgentErrorKind` 精准分流） |
| **上下文自适应压缩与阈值** | RikkaHub 滞回+防无效检测 + OpenCode Tool Trim + 工具边界保护 | `ContextCompactor`（Token 估算 + Usage 校准 + 可配置阈值 `compactionThreshold` 50%~95% + 保留最近 K 组完整工具块 + 结构化进度摘要保留 Prompt Cache Prefix） |
| **心跳周期唤醒 + 空闲守护** | Hermes `heartbeat.py` | `AgentHeartbeatService`（周期 Timer >= 60s，可自定义分钟间隔、活动时间窗、静默 `HEARTBEAT_OK` 机制、会话锁让路用户前景对话） |
| **自主账号接管引擎** | 原创 + Hermes 自治闭环 | `AutonomousTakeoverController`（融合未读监听/定时巡检/策略驱动 + 防重复回复账本 + 动作配额 + 风险层级授权 + 审计流水） |
| **子代理系统（Subagents）** | Hermes `delegate_tool` + OpenCode `<subagents>` | `SubagentOrchestrator`（`spawn_subagent` / `wait_subagent`、深度上限=2、子任务专用强提示词、可指定轻量/快模型如 `deepseek-v4-flash`、可并行多个子代理） |
| **多线程批量并发池（Message Burst）** | Hermes `batch_runner` + 分片消费 | `BurstWorkerPool`（按目标会话/根评论分片 + 并发信号量 `concurrency=1..8` + 全局令牌桶限速防B站风控，专克私信/评论爆炸） |
| **智能看视频 + 自适应采样细看** | `agy acp` 能力 + Hermes `vision_tools` + 自创三阶缩放闭环 | `VideoInspectorService`（支持 `agy acp` / 原生多模态 / `ffmpeg` 粗扫拼图 -> 模型按需调用 `inspect_video_frames(start, end, fps)` 局部提高采样率细看 / 字幕+弹幕+AI总结融合 / 纯文本模型借调视觉子代理） |
| **Skills (`SKILL.md`)** | RikkaHub + OpenCode 安全发现 | `AgentSkillRegistry`（内置精选 B 站运营/剪辑分析/互动话术 Skills + 用户本地目录扩展 + `use_skill` 渐进加载） |
| **MCP 生态扩展** | OpenCode + RikkaHub | `McpClientManager`（Stdio 子进程[Desktop] + SSE / StreamableHTTP[全平台]，自动发现工具并挂载为 `mcp__<server>__<tool>`，支持健康探测与断线重连） |
