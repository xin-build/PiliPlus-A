<div align="center">
  <img src="assets/images/logo/logo.png" width="128" height="128" alt="PiliPlus-A Logo" />
  <h1>PiliPlus-A</h1>
  <p>基于 Flutter 打造的跨平台 Bilibili 第三方增强客户端（支持 Android / Windows / Linux / macOS / iOS）</p>

  <p>
    <a href="https://github.com/xin-build/PiliPlus-A/releases">
      <img src="https://img.shields.io/github/v/release/xin-build/PiliPlus-A?style=flat-square&logo=github" alt="Latest Release" />
    </a>
    <a href="https://github.com/xin-build/PiliPlus-A/actions">
      <img src="https://img.shields.io/github/actions/workflow/status/xin-build/PiliPlus-A/build.yml?style=flat-square&logo=githubactions&label=CI%20Build" alt="Build Status" />
    </a>
    <img src="https://img.shields.io/badge/Flutter-%3E%3D3.47.7-02569B?style=flat-square&logo=flutter" alt="Flutter 3.47.7+" />
    <img src="https://img.shields.io/badge/Dart-%3E%3D3.13.0-0175C2?style=flat-square&logo=dart" alt="Dart 3.13.0+" />
    <a href="https://github.com/xin-build/PiliPlus-A/blob/main/LICENSE">
      <img src="https://img.shields.io/github/license/xin-build/PiliPlus-A?style=flat-square" alt="License" />
    </a>
  </p>

  <p>
    <strong>简体中文</strong> | <a href="./README.en.md">English</a> | <a href="./BUILD.md">构建与发布指南</a> | <a href="./CHANGELOG.md">更新日志</a>
  </p>
</div>

> [!NOTE]
> 本项目仅供学习 Flutter 跨平台工程实践与个人兴趣交流使用，**不含任何商业盈利、付费分发或第三方 API 推广绑定**。客户端内所有公开视频、商城及接口版权均归原平台与对应创作者所有；请勿将本项目用于任何违反法律法规或服务条款的用途。
> 以下所有应用内截图均来自 **未登录访客 / 隔离演示工作区环境**，不含任何个人账号、UID、Cookie 或隐私浏览记录。

---

## 界面预览（实机应用内截图）

### 桌面端主页与全向应用内画中画

推荐页支持双列/自适应网格瀑布流、侧边多任务停靠胶囊与自由拖拽/8 向缩放的应用内视频画中画：

<p align="center">
  <img src="assets/screenshots/home_desktop.png" alt="PiliPlus-A 桌面首页与应用内画中画" width="100%" />
</p>

### 多任务自由小窗与 AI 智能体工作台

<table>
  <tr>
    <td width="50%" align="center">
      <img src="assets/screenshots/multitask_pip_desktop.png" alt="多任务暂存区、自由小窗与应用内画中画" />
      <br />
      <sub><b>多任务空间 · 自由悬浮小窗与画中画协同</b>（仅应用内自由小窗 / 系统小窗双模式，支持暂存区切页）</sub>
    </td>
    <td width="50%" align="center">
      <img src="assets/screenshots/ai_agent_pro.png" alt="AI 智能体 Pro 工作台" />
      <br />
      <sub><b>AI 智能体工作台</b>（多渠道适配、消息引用、多分支切换与单次 Token / 缓存命中率统计）</sub>
    </td>
  </tr>
  <tr>
    <td width="50%" align="center">
      <img src="assets/screenshots/mall_shop_desktop.png" alt="原生会员购、工坊集市与一起看" />
      <br />
      <sub><b>原生会员购与工坊小店</b>（商品搜索、分类筛选、心愿单、购物车、订单附件与一起看放映厅）</sub>
    </td>
    <td width="50%" align="center">
      <img src="assets/screenshots/file_manager_desktop.png" alt="质感文件风格工作区与多端文件桥接" />
      <br />
      <sub><b>文件管家与 AI 工作区</b>（灵感源自质感文件，集成 HTTP / RFC-4918 WebDAV 与 Android SAF）</sub>
    </td>
  </tr>
</table>

### 精细化实验设置、竖屏短视频与官方卡片分享

<table>
  <tr>
    <td width="56%" align="center" valign="top">
      <img src="assets/screenshots/settings_experimental_desktop.png" alt="细分设置与实验设置（亮色模式）" />
      <br />
      <sub><b>细分设置与「实验设置」中心（亮色 Material 3）</b><br />集成多任务小窗模式、长按上滑锁定倍速与 Pakku 智能弹幕合并</sub>
    </td>
    <td width="22%" align="center" valign="top">
      <img src="assets/screenshots/story_mobile.png" alt="竖屏短视频模式" />
      <br />
      <sub><b>竖屏短视频（Story）</b><br />连播预加载、听视频、选币确认与上滑锁倍速</sub>
    </td>
    <td width="22%" align="center" valign="top">
      <img src="assets/screenshots/share_card_mobile.png" alt="跨应用卡片海报分享" />
      <br />
      <sub><b>官方卡片海报分享</b><br />QQ Ark 小程序卡、微信与扫码直达</sub>
    </td>
  </tr>
</table>

---

## 核心功能与增强特性

### 1. 影音播放引擎、硬件渲染与 Pakku 弹幕合并
- **多端硬件解码与实时着色器**：基于 `media_kit` (`libmpv`)，内置 **Anime4K** 实时二次元超分着色器套件与 **AMD FidelityFX CAS**（`CAS.glsl`）锐化着色器，支持按视频规格切换。
- **桌面 GPU 调度与 D3D11 呈现优化**：内置 `GpuSettingPage`，支持自动调度、独显高性能、核显节能与手动指定渲染适配器；Windows 平台支持 **Direct3D 11 Flip 翻转交换链**（`d3d11FlipModel`）及 **自适应显存预算**（`adaptiveGpuVram`）。
- **Pakku 风格弹幕智能合并**：支持配置滑窗时间窗口（秒）、匹配敏感度（严格 / 均衡 / 强力）与拼音近音开关（`pinyin_dict.txt` + 全半角/简繁/标点折叠，大批量弹幕自动切换 Isolate 异步聚类）。
- **播放与详情页体验增强**：支持**长按倍速时上滑锁定倍速**（带滞回阈值防误触）、SponsorBlock 空降助手片段跳过、试看画质回退策略、MP4 本地合成导出与 `dlna_dart` 无线投屏；相关推荐网格支持按可用宽度自适应分列（`Grid.computeAdaptiveCrossAxisCount`），并修复跨视频封面缓存串图与侧边选项卡快速切换偶发文字重叠问题。

### 2. 多主题视觉风格、图标体系与弹性动效
- **多主题视觉风格、图标体系与预测性返回动效**：通过 `AppThemeIcons`（`lib/utils/app_theme_icons.dart`）与 `design_style.dart` 为 Fluent / Miuix / Material 多套界面规范提供贴合原生的控件样式、选中态独立图标与清晰利落的圆角比例（投币按钮保留原版 `FontAwesomeIcons.b` 图标）；全端接入**预测性返回动画（Predictive Back）**及 `AppMotion` 双层平滑指示器与轻弹物理曲线，避免快速切页重叠。

### 3. 沉浸式竖屏短视频（Story Mode）
- **交互与性能重构**：修复上下滑动衔接与自动播放竞态，加入相邻视频预加载缓冲，并在 PC 端提供鼠标滚轮切集、宽屏评论抽屉与快捷键体验。
- **二次功能补齐**：支持「切回传统详情页」「仅听视频」音频模式与「清屏模式」，补全可选择 1/2 枚硬币的**投币确认弹窗与动画**。

### 4. AI 智能体工作台、Debian 虚拟容器与内置多内核代理
- **多协议渠道引擎**：原生支持 **OpenAI Compatible**、**Anthropic Messages**、**Google Gemini** 与本地 **AGY ACP CLI** 通道，不内置任何第三方中转站地址，支持用户自主配置与故障回退。
- **交互与工具工程化**：支持消息引用回复、回答分支对比切换（`< 1/N >`）、历史会话分支 Fork、**会话回收站**（误删会话软删除持久化保留，支持检索与单条/批量还原）、编辑撤销、沙箱工作区与内置 `assets/agent_skills/` 技能包。
- **Token 与缓存可观测性**：实时记录并统计单次与累计输入/输出 Token、`cachedTokens` 缓存命中率、请求耗时与参考费用估算，并以 `fl_chart` 图表可视化展示；同时支持多任务自主接管与未登录只读隔离保护。
- **虚拟 Linux 容器（Debian + AGY ACP）与多会话交互终端**：面向缺失原生终端的移动端（Android / iOS）与跨平台调试需求，通过 `DebianContainerService`（`lib/ai_agent/container/debian_container_service.dart`）与 `ContainerTerminalPanel`（`lib/pages/ai_agent/widgets/container_terminal.dart`）提供按需下载与启停的轻量虚拟 Debian 环境，**默认关闭且零后台占用**；支持多终端会话 Tab 管理（新建/切换/重命名/重置/关闭）、实时流式输出与 Stdin 交互、`cd` / `export` 持久化、`su` 切换、可自定义移动端虚拟功能键栏、选区/高级复制、页面压缩分页、终端内容搜索、Ctrl+C 中断与 ↑↓ 历史回溯；Android 支持 **PRoot / Root chroot / Ruri** 三后端切换，Windows 支持 WSL 自定义安装目录与目录迁移及纯中文 UTF-16LE 输出解码；官方安装脚本装入 `agy` 时会自动持久化全球/局部 `PATH` 至 `/etc/profile`、`/root/.profile` 与 `/root/.bashrc` 并直接联动 AGY ACP。
- **内置隔离环境多内核开源代理（默认关闭）**：通过 `AgentProxyService`（`lib/ai_agent/proxy/agent_proxy_service.dart`）与 `AgentProxyTab` 提供完全运行于应用内置隔离环境的代理引擎（默认非冲突高端口 `27890` / `27891` / `29090` / `21053` 并支持动态端口探测避让、IPv4/IPv6 CIDR 直连绕过、配置热重载与系统代理隔离，绝不冲突本机 Clash / FlClash；支持 `ProxyTargetArch` CPU 架构选择、GitHub API 403 HTML/`expanded_assets` 与自定义加速前缀、`sing-box 1.12+/1.14` 现代 rule_set/actions/DNS schema、Mihomo 与 Xray 完整序列化、YAML/JSON/SSR/SIP002 订阅解析与实时连接轮询，安装包**不预打包任何代理内核**），并统一接入 `McpClientManager`、容器出站、下载、上传、更新检查与分享短链解析。

### 5. 多任务暂存、后台任务挂起、自由小窗与应用内画中画
- **后台等待任务一键挂起**：通过 `BackgroundTaskService`（`lib/services/background_task_service.dart`）支持将下载、缓存、上传等耗时任务一键挂起转入后台持续运行，并在全局查看实时进度、切换返回或管理状态。
- **仅应用内 / 系统小窗双模式**：借鉴 **米窗 / crDroid Freeform / 三星 One UI 弹出视图** 交互逻辑，支持右侧边缘微光停靠胶囊与页面暂存抽屉，可随时挂起或一键恢复常用页面。
- **防崩溃缩放与 PC / 移动端双习惯适配**：加固 `MultitaskWindowManager` 与 `MultitaskOverlay` 在极端窗口尺寸下的几何约束（`clampBoundsToViewport` / `clampPipBoundsToViewport`）并修复小窗路由状态异常导致调节尺寸崩溃的问题；PC 端支持鼠标右键快捷菜单与滚轮无级缩放调节，移动端优化侧边半隐藏吸边暂存与紧凑 HUD 控制栏。

### 6. 原生会员购、工坊集市、一起看与官方分享战报
- **全原生会员购体验**：覆盖精选发现、关键词搜商品/商家小店、商品详情与 SKU 选规、心愿单、购物车、订单物流与购前引导，不再单一依赖网页套壳。
- **工坊小店、听视频播客与一起看**：支持工坊数字商品附件下载管理与本地打开、听视频/播客广场、以及自建/加入「一起看」同步放映房间。
- **主题适配数据战报海报与官方分享**：重设计 `AnalyticsSharePoster`（`lib/common/widgets/share/analytics_share_poster.dart`），新增默认「**跟随主题**（`PosterThemeStyle.followApp`）」实时读取当前应用 `ColorScheme` 与 `AppDesignTokens` 呈现和谐一致的数据战报卡片，同时保留可选主题预设与封面切换，导出高清 PNG 战报海报或文本简报；精简冗余“净化分享”开关，保留 `b23.tv` 短链解析、QQ Ark 小程序卡与微信分享接入。

### 7. 文件管家（质感文件风格）与外部直连读写
- **工作区全功能文件管理**：整合应用下载目录、AI 工作区与临时导出目录，支持在线文本编辑/预览、ZIP 打包（`archive`）、校验值计算与删除恢复。
- **跨平台外部访问桥接**：
  - **桌面与局域网**：内置 HTTP 文件浏览器与 **RFC-4918 WebDAV 服务端**，支持令牌鉴权与只读切换，Windows 资源管理器与主流 WebDAV 客户端可直接挂载读写。
  - **Android 原生 SAF 互通**：集成 `BiliDocumentsProvider`（ContentProvider），系统文件选择器及「质感文件（Material Files）」等第三方应用可直接浏览与导出应用沙盒及媒体目录。

### 8. 精细化分组设置、版本比对与多平台发布体系
- **精细化分组设置与全局搜索**：将设置体系梳理为「外观、播放、音画、弹幕、推荐、动态、评论、隐私、其它、**实验设置**」，支持即时关键词搜索及账号/配置全量导入导出。
- **PC 端消息工作台分栏布局与宽屏优化**：`WhisperPage`（`lib/pages/whisper/view.dart`）在 PC / 宽屏下采用「左侧分类宫格+筛选搜索+私信会话列表、右侧内嵌实时会话与通知详情」的 Master-Detail 布局；聊天面板支持 5 分钟时间分组胶囊、桌面悬停操作、Enter 发送 / Shift+Enter 换行；「回复我的 / @我 / 收到的赞 / 系统通知」独立与内嵌视图均自动居中收敛阅读宽度。
- **B 站 Web / App 双端 AI 账号官方标识适配**：适配 B 站 `/x/space/wbi/acc/info` `sys_notice`（`id: 78`）、`/x/v2/space` `card.prInfo` 与 `space_tag`，通过 `AiAccountFlagService` 分离官方核验时间戳与持久化缓存，并内置 FIFO 并发队列探测，主页去重展示单条警告横幅、评论区与子楼层无需先跳转空间即可就地解析并渲染 `[AI]` / `[自述AI]` 角标。
- **单调版本号校验与共存签名**：采用独立应用标识（`com.example.piliplus.a`）与固定发布密钥；`Update.isSameOrNewer` 结合多段 SemVer 与单调递增 `buildCode`，避免三段式 `pubspec.yaml` 构建与四段式热修复标签之间产生误报弹窗（详见 [BUILD.md](./BUILD.md)）。

---

## 构建、CI 与多平台支持

- **环境要求**：`Dart >= 3.13.0`、`Flutter >= 3.47.7`
- **构建指南**：完整的 Android APK/AppBundle 永久签名说明、Windows（含 `tool/env_f_cache.ps1` 缓存隔离说明）、Linux、macOS 与 iOS 打包命令请阅读 **[BUILD.md](./BUILD.md)**。
- **GitHub Actions 工作流**：仓库在 `.github/workflows/` 中维护了 `build.yml`、`win_x64.yml`、`linux_x64.yml`、`mac.yml` 与 `ios.yml` 五条多架构构建流水线。推送至 `main` 分支仅触发测试编译并上传 **GitHub Actions Artifacts**（不会创建 Release）；推送 `v*` 或 `release-*` 标签时自动打包全平台产物，并通过 `RELEASE_NOTES.md` 自动将版本更新日志写入对应 **GitHub Release** 正文（更多历史版本变更详见 **[CHANGELOG.md](./CHANGELOG.md)**）。

---

## 使用的开源项目与技术致谢

PiliPlus-A 的成长建立在众多优秀的开源项目、社区研究与上游仓库之上，在此向所有作者与维护者致以诚挚感谢：

### 一、上游脉络与社区衍生仓库

| 项目 / 仓库 | 说明 |
| :--- | :--- |
| [xin-build/PiliPlus-A](https://github.com/xin-build/PiliPlus-A) | 本分支仓库，聚焦 AI 智能体、多任务自由小窗、画中画重构、原生会员购/工坊与实验增强特性 |
| [bggRGjQaUbCoE/PiliPlus](https://github.com/bggRGjQaUbCoE/PiliPlus) | 核心上游仓库，提供扎实的 Flutter 客户端架构与大量持续修复 |
| [gucooing/PiliPlus](https://github.com/gucooing/PiliPlus) / [chenx-dust/PiliPlus](https://github.com/chenx-dust/PiliPlus) / [cnctem/PiliPlusX](https://github.com/cnctem/PiliPlusX) | 相关社区分支与特性参考仓库 |
| pilipala / PiliPalaX | 早期 Flutter 第三方 B 站客户端开源演进基石 |
| [SocialSisterYi/bilibili-API-collect](https://github.com/SocialSisterYi/bilibili-API-collect) | 详尽的 B 站公开接口文档、WBI / Trace-ID 等协议研究参考 |
| [hanydd/BilibiliSponsorBlock](https://github.com/hanydd/BilibiliSponsorBlock) | 社区众包视频恰饭/片头片尾跳过（空降助手）API 支持 |
| [BiliRoamingX](https://github.com/BiliRoamingX/BiliRoamingX) | Android 漫游及 `BiliDocumentsProvider`（SAF 文档提供程序）实现参考 |
| [bilive/bilive_client](https://github.com/bilive/bilive_client) & [freedom-introvert/biliSendCommAntifraud](https://github.com/freedom-introvert/biliSendCommAntifraud) | 认证与评论状态检测逻辑研究参考 |

### 二、增强功能、算法与交互设计参考

| 开源项目 / 技术参考 | 在 PiliPlus-A 中的应用 |
| :--- | :--- |
| [NousResearch/hermes-agent](https://github.com/NousResearch/hermes-agent) | 自主接管任务编排、工具协同与技能加载设计参考 |
| [anomalyco/opencode](https://github.com/anomalyco/opencode) | 工作区文件工具闭环、会话历史与可撤回工程化交互参考 |
| [rikkahub/rikkahub](https://github.com/rikkahub/rikkahub) | 多厂商模型渠道管理、消息分支对比、引用回复与 Token/缓存命中观测参考 |
| **Anime4K**（Copyright (c) 2019 bloc97, MIT） | 内置于 `assets/shaders/` 的实时高画质二次元超分 GLSL 着色器管线 |
| **AMD FidelityFX CAS**（`CAS.glsl`） | 对比度自适应锐化片元着色器，降低硬件性能开销下提升画面清晰度 |
| **Pakku** 弹幕合并思想 | `lib/utils/danmaku_merge/` 滑窗归一、编辑距离、字符折叠与拼音近音聚类算法思路 |
| **质感文件（Material Files）** | 应用内文件管家浏览交互模型、Android SAF 外部访问开放与 WebDAV 协议兼容参考 |
| **米窗 / crDroid Freeform / 三星 One UI** | 应用内自由悬浮小窗、侧边停靠气泡（Minimized Bubble）与缩放手势交互设计灵感 |
| **SponsorBlock / ReVanced** | 跳过赞助广告片段与模块化交互优化理念 |
| [phfaist/pylatexenc](https://github.com/phfaist/pylatexenc)（MIT） | `latex_to_unicode.dart` 中 LaTeX 数学符号到 Unicode 文本渲染转换参考 |

### 三、核心三方库与维护分支依赖

以下核心引擎与定制维护仓库直接来自本项目 `pubspec.yaml` 与 `pubspec.lock`：

| 包 / 维护仓库 | 用途 |
| :--- | :--- |
| [My-Responsitories/media-kit](https://github.com/My-Responsitories/media-kit) & 本地 `packages/media_kit*` | 基于 `libmpv` 的全平台音视频播放与 D3D11 / GPU 着色渲染桥接 |
| [bggRGjQaUbCoE/canvas_danmaku](https://github.com/bggRGjQaUbCoE/canvas_danmaku) | 高性能 Canvas 弹幕渲染引擎 |
| [My-Responsitories/catcher_2](https://github.com/My-Responsitories/catcher_2) | 应用全局异常捕获与运行日志记录 |
| [Tobiichi-Origuchi/audio-service-mpris](https://github.com/Tobiichi-Origuchi/audio-service-mpris)、[bggRGjQaUbCoE/audio_service](https://github.com/bggRGjQaUbCoE/audio_service)、[bggRGjQaUbCoE/audio_session](https://github.com/bggRGjQaUbCoE/audio_session) | 移动端后台音频会话与 Linux MPRIS 系统媒体控件支持 |
| [wgh136/webdav_client](https://github.com/wgh136/webdav_client) | WebDAV 客户端协议支持 |
| [bggRGjQaUbCoE/flutter_inappwebview](https://github.com/bggRGjQaUbCoE/flutter_inappwebview)、[bggRGjQaUbCoE/flutter_smart_dialog](https://github.com/bggRGjQaUbCoE/flutter_smart_dialog)、[bggRGjQaUbCoE/flutter_html](https://github.com/bggRGjQaUbCoE/flutter_html)、[bggRGjQaUbCoE/flutter_cached_network_image_ce](https://github.com/bggRGjQaUbCoE/flutter_cached_network_image_ce) | 定制增强版 WebView、弹窗交互、富文本渲染与网络图片缓存 |
| [bggRGjQaUbCoE/getx](https://github.com/bggRGjQaUbCoE/getx)、[flutter_chat_packages](https://github.com/bggRGjQaUbCoE/flutter_chat_packages)、[super_sliver_list](https://github.com/bggRGjQaUbCoE/super_sliver_list)、[extended_nested_scroll_view](https://github.com/bggRGjQaUbCoE/extended_nested_scroll_view) 等 | 状态管理、长列表虚拟滚动与定制 UI 组件 fork |
| 生态常用 Dart / Flutter 包 | `dio` / `dio_http2_adapter`、`hive_ce`、`fl_chart`、`flex_seed_scheme`、`dynamic_color`、`re_highlight`、`dlna_dart`、`window_manager`、`tray_manager`、`nativeapi`、`archive`、`pretty_qr_code`、`live_photo_maker`、`saver_gallery`、`protobuf` |
