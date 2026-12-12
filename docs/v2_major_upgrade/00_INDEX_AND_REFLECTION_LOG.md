# PiliPlus-A v2.3+ 重大升级总览与多轮自我反思日志

> 文档目录：`F:\piliplus\docs\v2_major_upgrade\`  
> 参考源：  
> - 原版 APK 反编译 (`Bili-v8.9.0-x1.24.1@bb_show.apk` -> `F:\piliplus\.cache\apk_decompile\`)  
> - 开源 Agent 框架（已克隆至 `F:\piliplus\third_party\`，`.gitignore` 已忽略）：`rikkahub`、`opencode`、`hermes-agent`  
> - 本项目现有代码：`F:\piliplus\lib\`（当前版本基准 `2.2.1+41`，详见 `pubspec.yaml`）

---

## 一、文档导航

| 文档 | 内容 | 状态 |
| :--- | :--- | :--- |
| [01_apk_deep_survey_and_app_features.md](./01_apk_deep_survey_and_app_features.md) | APK 深度调研结论、防重复审计、App 独占功能移植规格与 API/UI 设计 | 已完稿（含 3 轮反思补充） |
| [02_agent_frameworks_benchmark.md](./02_agent_frameworks_benchmark.md) | RikkaHub + OpenCode + Hermes Agent 架构对标与优点融合方案 | 已完稿 |
| [03_ai_agent_architecture_and_prompts.md](./03_ai_agent_architecture_and_prompts.md) | PiliPlus 全能 AI Agent 完整架构、强提示词工程、工具目录、Skills、MCP、视频细看、多线程/子代理、自主接管 | 已完稿（含 3 轮反思补充） |
| [04_cache_offload_and_build_guide.md](./04_cache_offload_and_build_guide.md) | C 盘减负方案、F 盘编译/Pub/Temp/Gradle 缓存脚本与测试验收方案 | 已完稿 |

---

## 二、需求覆盖与零重复审计矩阵

| 用户要求模块 | 本项目现有基线 | 是否存在重复风险 | 本次新增/增强方案 |
| :--- | :--- | :--- | :--- |
| **工坊（已检查）** | 已有 `lib/pages/workshop/`、`lib/http/workshop.dart`、`lib/pages/fav/workshop/` | **高（已完整实现）** | **不重复建设**，仅保持入口可用 |
| **显示视频投稿分区** | `HotVideoItemModel` 已有 `tid`/`tname`；但 `VideoDetailData`、`UgcIntroPanel` 及首页卡片均未解析/展示分区 | 低（局部补全） | 补全 `VideoDetailData.tid/tname`、详情页可点击分区 Chip、卡片可选分区标签，点击跳转对应分区排行榜 |
| **查看详细数据** | 仅有基础播放/点赞/收藏数；无创作中心、无 `archives` 列表、无详细互动率/限流/AI 审核状态/H5 数据中心联动 | 无 | 新增 `CreatorHttp` + 创作中心概览页(`/creator`) + 视频详细数据面板（含点赞率/投币率/收藏率/互动率/荣誉榜/`fl_chart`图表 + UP 主限流/AI 状态诊断 + Gabriel 数据中心 WebView 快捷入口） |
| **消息通知** | 已有 `WhisperPage` 顶部 4 入口（回复/@/赞/系统消息）、`MsgHttp.msgSetNotice`、`WhisperSettingsPage`；但缺少**新消息主动轮询提醒**、通知内**直接快速回复/点赞**、点赞通知卡片直接开关免打扰按钮 | 中（需精准增强） | **不重建私信列表**，增强：① `MessageNoticeService` 定时轮询未读增量并弹窗/桌面通知，同时驱动 AI Agent；② `ReplyMe`/`AtMe` 内置**快捷回复输入框 & 一键点赞评论**；③ `LikeMePage` 直接暴露 `msgSetNotice` 开关及汇总操作 |
| **短视频模式 + 一键切回** | `lib/http/member.dart` 仅有一段被注释的 `spaceStory`；无竖屏刷视频流，无传统/短视频一键切换 | 无 | 移植 `/x/v2/feed/index/story`（支持 `/x/v2/feed/index/relate/story` 与推荐流自适应回退），构建竖屏滑动 `StoryPage` 复用 `PlPlayerController`，顶部/首页/详情页提供**一键切回传统页面**与**进入短视频模式**明显入口，并完整保留传统页滚动状态 |
| **视频发布** | 仅有动态发布 `DynamicsCreatePage` 与图片 BFS 上传；无视频分片 UPOS 上传、无投稿接口 | 无 | 实现完整 4 步 UPOS 分片上传引擎 (`preupload` -> Init -> Concurrent Chunk PUT+Retry+Progress+Cancel -> Merge) + `/x/vu/app/cover/up` + `/x/vupre/app/archive/pre/v2` + `/x/vu/app/add` |
| **视频信息编辑（与稿件管理）** | 仅有“我的空间投稿展示”；无创作者视角的稿件审核管理与编辑接口 | 无 | 新增 `ManuscriptsPage`（全部/已通过/审核中/未通过 状态筛选、删除 `/x/app/archive/delete`、数据详情、点击进入 `/editVideo`）+ `EditVideoPage` (`/x/vupre/app/archive/view` + `/x/vu/app/edit/full`) |
| **AI Agent 系统** | 仅有官方接口的 `AiConclusionPanel`（视频AI总结只读展示）；完全无大模型对话、无 Agent 循环 | 无 | 融合 RikkaHub + OpenCode + Hermes Agent 构建完整本地 AI Agent 内核 + 管理控制台 (`/aiAgent`) |

---

## 三、多轮深度自我反思与文档完善记录

### Reflection Round 1（第 1 轮反思：B 站底层鉴权、API 兼容性与平台边界）
**反思发现的问题与遗漏**：
1. **`member.bilibili.com` 请求未走现有签名逻辑**：`PiliPlus-A` 的 `Request().dio` 默认按 Cookie + `app-key: android64` 发请求，但 `preupload`、`ArchiveApiService.add` (`/x/vu/app/add`)、`editArchive` (`/x/vu/app/edit/full`) 和 `UpperCenterApiService` (`/x/app/index/v4`, `/x/app/archives`) 需要携带 `access_key` 并部分使用 `AppSign.appSign()`，且 `upos://` 实际域名需解析成 `https://{endpoint}/{keyWithoutSlash}` + `X-Upos-Auth` 头。若只传 Cookie 在无 Cookie 鉴权域会报 `-101` 或 `-403`。
2. **`videos[].filename` 陷阱**：APK `RequestAdd` 上传成功后，`add` 接口传给 B 站的 `videos[i].filename` 不是本地文件名，也不是完整的 `upos://bucket/key.mp4`，而是从 Init 返回的 `key` 中剥离前导路径与后缀后的文件标识（即 APK `UploadUtils.getFileNameFromUrl(key)`，例如 `n2611...`）。若传错格式，投稿会卡在转码失败 `-400`。
3. **Android vs Desktop 平台差异**：`ffmpeg` 进程与 `agy acp --stdio` 子进程 Stdio 管道、Stdio MCP Server 仅可在桌面端（Windows/macOS/Linux）直接拉起外部可执行文件；Android 端不能假设宿主机自带 `ffmpeg`/`agy`。
4. **H5 数据中心 (`gabriel`) 与原生 Stats 互补**：B 站新版创作者详细数据（如播放完成率曲线、流量来源扇形图、观众画像）大量由 `member.bilibili.com/studio/gabriel/data-center/detail` 承载，而手机端首页和稿件列表返回核心结构化指标。若只接静态字段会缺趋势，只塞 WebView 则无原生交互和 AI Agent 结构化读取能力。

**第 1 轮修正写入**：
- 在文档 `01` 中补全：专门的 `BiliCreatorClient` 请求签发层（自动附带 `access_key`、`AppSign` 与 Cookie）、`upos_uri` -> `filename` 严格提取规则，以及**原生结构化统计（首页趋势/互动转化率/荣誉/限流原因/AI 审核状态 + `fl_chart` 可视化）与内置鉴权 WebView (`data-center/overview` / `data-center/detail`) 双轨结合**。
- 在文档 `03` 中补全：移动端降级策略——Desktop 用原生 `ffmpeg` + `ffprobe` 抽帧/缩放；Android 端无内置 `ffmpeg` 时，可通过内置轻量解码截图/用户配置远程视频预处理或在线 `videoshot` PBF 雪碧图 (`VideoHttp.videoShot`) + 播放器离屏帧截取，确保全平台不崩溃！

---

### Reflection Round 2（第 2 轮反思：AI Agent 稳定性、上下文缓存命中与自主接管安全防线）
**反思发现的问题与遗漏**：
1. **错误更换（Failover）的粒度不能仅停在重试同一模型**：RikkaHub 仅在同一 Provider 上轮转 Key 与重试；若用户的主渠道配额耗尽（429/402）、模型下线（404）、上游超时（504）或不支持多模态（400 unsupported image/video），必须按照 `Provider/Model Failover Chain` 自动降级到第 1/2/3... 备用渠道或备用模型，并对不可用主节点启用**指数冷却表（CooldownRegistry）**，避免每次请求先浪费 30 秒等已知挂掉的主模型超时。
2. **上下文自动压缩（Auto-Compaction）容易破坏 Prompt Cache 或丢掉正在进行的工具状态**：如果每次超过阈值就重写 system prompt 或丢弃最近的 tool_call / tool_result 对，会触发 OpenAI `tool_call_id` 不匹配错误（400）！同时直接全量重摘要会导致后续几轮缓存完全失效。
3. **自主接管模式（Autonomous Takeover Mode）的失控风险**：用户说“将账号完整交给 Agent，想回复就回复、想发视频就发、想发动态就发、想回私信就回”，但如果不加工程级护栏，一次轮询 Bug 或大模型幻觉可能导致：
   - 无限循环回复同一条私信或自己回复自己（Echo Loop）；
   - 1 分钟内连发 50 条评论/动态触发 B 站 `-412` 风控封号；
   - 误删已有稿件或删除全部分组关注。
4. **心跳（Heartbeat）不能与用户前台交互抢占会话锁**：用户在聊天窗口手动输入时，若后台心跳同一秒也操作同一个主会话，会产生竞态污染。

**第 2 轮修正写入**：
- 在文档 `03` 中加入：
  - **20 类标准化错误分类器（`AgentErrorKind`）**，严格区分：可立即重试（429/502/503/网络抖动）、需降级切换备用渠道/模型（quota/auth/model_not_found/modality_unsupported/persistent_5xx）、需触发紧急压缩（`context_length_exceeded`）、不可重试参数错误。
  - **工具配对原子边界感知压缩器（Tool-Pair Boundary Compactor）**：压缩断点永远对齐到完整 `assistant(tool_calls) + tool(results)` 块之外；对旧回合先微剪枝超长工具输出（Tool Output Pruning），仅在 token 占比仍超过可配置阈值（如默认 `75%`，可调 `40%-95%`）时才调用压缩器生成结构化 Checkpoint（包含：目标、已完成操作、待跟进 UID/AV/BV、重要记忆、关键约束），保留尾部近轮原文与头部 System Prompt 不变以最大化 Prefix Cache 命中。
  - **自主接管防风控与防循环内核（Autonomous Safety Governor）**：① 已处理事件幂等去重账本（按 `reply_id` / `msg_key` / `aid` 持久化到 Hive，绝不重复回复自己或同一消息）；② 动作速率限制器与全局操作配额（如每小时发动态/评论/私信上限、每轮最大步数、动作冷却间隔）；③ 操作分级开关（读取全自动 / 轻互动点赞回复可自动 / 高危不可逆操作如 `delete_manuscript` 可配置“强制二次确认 / 白名单禁用 / 全自主放行”）；④ 全链路动作审计日志表，用户可随时暂停接管、回溯或撤回。
  - **会话互斥锁 + 非抢占式心跳**：`userBusy` 时心跳静默推迟或转入只读事件缓存队列。

---

### Reflection Round 3（第 3 轮反思：多线程爆炸消息处理、视频细看缩放闭环、`agy acp` 真实协议适配）
**反思发现的问题与遗漏**：
1. **“多线程（多个 Agent 批量回复，应付消息爆炸情况）”若只用简单并发，会导致共享账户状态混乱和 B 站并发风控**：如果有 300 条新评论/私信涌入，开启 `workerConcurrency = 4` 的并发池时，2 个 Worker 可能抽到同一条根评论下的两条子回复，甚至对同一个用户重复发送欢迎语；此外每个 Worker 都需要独立上下文避免互相撑爆 Token，又要共享去重账本与全局节流器。
2. **“看视频”如果不结合 B 站已有信息，盲目高频截屏既慢又费 Token**：很多模型其实能先看视频元数据、分P信息、高能进度条/Ai结论字幕、弹幕热点、**低采样率概览帧拼图（Contact Sheet / Coarse Keyframes）**，快速定位真正需要看细节的区间（如 `[01:12 - 01:28]`），再调用 `inspect_video_frames(start_sec, end_sec, fps: 2.0~4.0)` **按需提高采样率细看局部画面**，同时如果连接的是 `agy acp --stdio` 或原生支持视频/多图的 Gemini 渠道，则优先直传原片/高密度图像块。
3. **测试与热验（Live Endpoint Verification）**：用户已提供测试端点与密钥，但不能硬编码进版本库；文档应设计支持从环境变量或本地配置动态导入测试配置（且 UI 内一键配置多备用渠道与健康探针测试按钮），保证代码仓库零明文敏感凭据泄露，同时实测 `linghui/v1` (`deepseek-v4-flash` / `glm-5.3` / `qwen3.7-plus` 等) 与 `agy acp --stdio` 握手与对话。

**第 3 轮修正写入**：
- 在文档 `03` 中定稿：
  - **基于话题/发送者分片的 Concurrent Burst Worker Pool**：按 `conversationKey` / `rootRpid` 分桶（Consistent Sharding），同一个会话/楼层绝不被拆给两个并行 Worker；共享线程安全去重账本与全局令牌桶限流器；支持可配置并发数（1–8）、批次大小、每消息独立微型沙盒上下文与聚合战报输出。
  - **三阶自适应视频理解引擎（`VideoUnderstandingEngine`）**：
    1. *Capability Router*：判断当前通道/模型是 `agy_acp` / `native_video` / `vision_images` / `text_only`；
    2. *Coarse Pass（粗看）*：采集元信息 + 字幕/AI 总结/弹幕峰值 + 均匀分布低 FPS（默认 6-12 帧）拼图或分段帧；若连图片都不支持的纯文本备用模型，自动调用具备视觉能力的备用模型担任“Visual Eye Subagent”转录画面再交由主模型推理！
    3. *Adaptive Zoom-in Pass（模型驱动按需细看）*：暴露 `inspect_video_frames(source, start_sec, end_sec, fps, max_frames, focus_crop)` 与 `read_video_transcript` 工具，系统提示词明确指导模型“当画面文字看不清、动作转瞬即逝或细节不足时，主动指定起止秒数并提高采样率细看”。
  - **C 盘零污染开发工作流** 固化于文档 `04`（`PUB_CACHE`, `TEMP`, `TMP`, `GRADLE_USER_HOME` 全部映射至 `F:\piliplus\.cache\`）。

---

### Reflection Round 4（第 4 轮演进与修复同步：多主题UI/动效、容器与代理、多任务防崩溃、战报海报与单调版本校验）
1. **主题图标差异化与全局轻量回弹动效**：
   - 在 `lib/utils/app_theme_icons.dart`（`AppThemeIcons`）与 `lib/utils/design_style.dart` 为不同 UI 风格提供独立图标映射；在 `lib/common/widgets/motion_widgets.dart` 与 `lib/utils/motion_utils.dart` 统一采用 `AppMotion` 轻回弹曲线，并修复部分界面快速点击侧边选项卡偶发文字重叠。
2. **后台等待任务挂起、详情页推荐自适应与封面缓存隔离**：
   - 新增 `BackgroundTaskService`（`lib/services/background_task_service.dart`）支持下载/缓存/上传等耗时操作一键挂起、进度追踪与页面恢复；详情页相关推荐接入 `Grid.computeAdaptiveCrossAxisCount` 解决窄栏卡片拥堵，通过 `VideoDetailController` 按视频隔离封面加载，并移除多余的 `purifyShare` 选项。
3. **数据战报海报重设计与多任务小窗/画中画加固**：
   - 重写 `AnalyticsSharePoster`（`lib/common/widgets/share/analytics_share_poster.dart`）支持 4 套视觉风格（`PosterThemeStyle`）、可选封面/作者头、核心指标聚焦面板与透明条对比导出；
   - 在 `MultitaskWindowManager` 与 `MultitaskOverlay`（`lib/common/widgets/multitask/multitask_overlay.dart`）中修复窗口调节尺寸时 `InheritedWidget` / `Overlay` 与几何边界越界导致的崩溃（`clampBoundsToViewport` / `clampPipBoundsToViewport`），完善 PC 右键菜单与滚轮缩放及移动端侧边半隐藏吸边手势。
4. **虚拟 Debian Linux 容器与多内核代理（默认关闭）**：
   - 新增 `DebianContainerService`（`lib/ai_agent/container/debian_container_service.dart`）为移动端（Android / iOS）补足可自由下载、启停、联动 `AGY ACP` 的 Debian 容器环境；新增 `AgentProxyService`（`lib/ai_agent/proxy/agent_proxy_service.dart`）支持从 GitHub Releases 按需下载更新、多内核切换、订阅解析与节点白名单管理，二者默认均保持关闭且零内置内核体积占用。
5. **版本检测与 `main` 测试编译规范**：
   - 升级 `Update.isSameOrNewer`（`lib/utils/update.dart`）与 `lib/scripts/build.ps1`：以三段式 SemVer + 单调递增 `buildCode` 联动比对，并允许在 `main` 分支构建时回溯前缀一致的四段式祖先标签，彻底解决 `2.2.1+40` 对 `v2.2.1.1+40` 误弹窗复发问题；确认直接推送 `main` 仅产出 **GitHub Actions Artifacts** 测试包而不发布 Releases。

---

### Reflection Round 5（第 5 轮精修：战报海报无遮挡布局、Debian 镜像 `%3A` 修复与内置隔离环境 FlClash 级代理升级）
1. **战报海报与容器表单视觉精修**：
   - 优化 `AnalyticsSharePosterCard` / `AnalyticsSharePosterDialog`（`lib/common/widgets/share/analytics_share_poster.dart`）：将 `_PosterTopBar` 移至独立无文字遮挡封面卡片 `_PosterFramedCover` 上方，统一 4 套 `PosterThemeStyle` 进度条同色系、柔化卡片边框分割线并限制最多 4 个标签，同时在 360px 窄屏弹窗工具栏将「封面背景」切换固定于右侧可见区。
   - 优化 `AgentLinuxContainerTab`（`lib/pages/ai_agent/widgets/linux_container_tab.dart`）下拉标签长度与内边距，避免标签压线截断，并以简明错误摘要替代长篇原始 `DioException` 堆叠。
2. **虚拟 Debian 容器下载与 Android PRoot 链路修复**：
   - 修复 `ContainerConfig`（`lib/ai_agent/container/container_models.dart`）与 `DebianContainerService`（`lib/ai_agent/container/debian_container_service.dart`）无法解析 TUNA / BFSU / ISCAS LXC 目录 `%3A` 编码时间戳链接导致 `404` 的问题，补充多镜像自动回退、失效地址清理、`Isolate.run` 异步解压、从 Termux `.deb` 解析提取 `proot` / `libtalloc`、`testExecutorOverride`/`FLUTTER_TEST` 测试进程保护，以及 `AgentRuntimeBridge.kt` 向 `/usr/bin/env -i` 透传隔离代理环境变量。
3. **内置隔离环境与 FlClash 级开源代理能力补齐**：
   - `AgentProxyService`（`lib/ai_agent/proxy/agent_proxy_service.dart`）与 `proxy_models.dart` / `proxy_tab.dart` / `mcp_client.dart` 全面对齐 FlClash 能力：默认 `ProxyIsolationMode.builtinIsolated` 使用非冲突高端口（`27890` / `27891` / `29090` / `21053`）与 `resolveIsolatedPorts` 端口占用避让、剔除子进程本机代理循环环境变量、MCP 与容器直连隔离链路；
   - 新增 `ProxyTargetArch`（`auto`/`arm64`/`amd64`/`armv7`/`x86`）与精确 Release 资产匹配（过滤 `.apk` / `.dgst` / GUI 安装包、区分 `Xray` `64` 与 `arm64`、`FlClash`/`NekoBox` 解析真 CLI 引擎、GitHub 403 HTML/`expanded_assets` 回退）；
   - 补齐块状 Clash YAML 与 SIP002 `ss://` 完整协议参数解析序列化、`PROXY`/`AUTO`/`FALLBACK` 策略组、Fake-IP/DoH DNS、`Sniffer`、`GeoData`/`Rule-Providers`、规则排序与预置包、以及 Clash REST 实时连接与延迟接口。

---

### Reflection Round 6（第 6 轮深度修复：Android chroot/Ruri、WSL UTF-16LE 与跨端内置代理/UI 一致性闭环）
1. **虚拟 Linux 容器多后端与平台实测修复**：
   - Android 新增 **Root `chroot`** 与 **`Ruri` (`RuriOSS/ruri`)** 容器后端选项（保留免 Root PRoot，`targetSdk = 28` 规避 Android 10+ W^X 对应用目录 `execve` 的限制，`AgentRuntimeBridge.kt` 处理 `/data/local/tmp/piliplus_bin` Root 中转、`proc/sys/dev/devpts` 挂载卸载清理与真实主机边界），并在 `DebianContainerService` 修复 `package:archive` 将 tar 符号链接当作 0 字节文件覆盖写入导致 `/bin/sh`、`libtalloc.so.2` 丢失的问题。
   - Windows 修复 `wsl.exe` 输出 UTF-16LE 乱码（`_decodeWslBytes` + `WSL_UTF8=1`）及首次下载仅解压 `rootfs` 而未自动 `wsl --import` 的问题；重构容器内 `AGY ACP` 交互式 `session/new` / `session/request_permission` stdio 驱动。
2. **全平台内置代理链路与协议兼容升级**：
   - 升级 `GithubMirror.rewriteUrl` 支持 `raw.githubusercontent.com`、`kkgithub` 域名置换及自定义加速前缀 UI 输入；修复 `_extractCoreArchive` 忽略非二进制文件与符号链接、清理临时压缩包、并在无可用二进制或 iOS 沙盒受限时给出明确提示。
   - 对齐 **sing-box 1.12+/1.14** 现代配置架构（移除废弃 `block`/`dns` outbound 与入站 `sniff`，改用 `route.rules` action 与现代 DNS `type`/`domain_resolver`/`rule_set`/`utls`），补充 Mihomo `WireGuard`、`ProxyDnsConfig` 无 `geosite` 启动陷阱默认值、热重载 `PUT /configs`、IPv4/IPv6 CIDR 绕过、端口监听就绪探针及定时连接池刷新，并接入 `DownloadManager`、`UposUploadService`、`Update`、`ShareHttp`、`VideoInspector` 与 `McpClientManager` 状态联动。
3. **残缺功能与全局图标/动效/战报风格统一**：
   - 修复 WebDAV 任务异常被吞导致错标完成、投稿编辑 `archiveView` 覆盖刚完成分 P、`MallPage`/`BarSetPage` 在小窗下未读取 `RouteScope`、Android 多窗口 `multitask_route` 未消费、`file_manager` 桥接状态与 Token 开关、非 Android 刷新率设置页永久转圈、`video_settings` 假开关，以及 AI 对话通用文件上传与图片真实 MIME 识别。
   - 移除 `main/view.dart` 平板端静态 `NavigationDrawer` 分支使全主题统一享双层 `AnimatedPositioned`（`AppMotion.popCurve`）滑行侧栏；在 `app_theme_icons.dart` 补全全部未映射图标角色；将 `AnalyticsSharePoster` 默认主题改为 `PosterThemeStyle.followApp`（跟随应用 `ColorScheme` 与 `AppDesignTokens`），彻底去除不搭的霓虹高光边框。
