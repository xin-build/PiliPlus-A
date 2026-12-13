# 更新日志 (Changelog)

本文件记录 **PiliPlus-A** 的主要版本发布与变更摘要。每个正式标签的更新内容会同步通过 `RELEASE_NOTES.md` 自动写入对应 GitHub Release 正文，并由客户端内版本更新检测弹窗直接展示。

---

## v2.2.1.2 (2026-12-13 · Build 51)

> 提交范围：`v2.2.1.1..v2.2.1.2`（`pubspec: 2.2.1+51`）

### 新增与增强 (Features)
- **AI Agent 会话回收站**：为 `AgentSession` 引入 `deletedAtMs` 与 Hive 持久化 `trashedSessions`（上限 60 条），支持检索、单条还原、全部还原、彻底删除与清空确认。
- **容器与多会话终端全面升级**：
  - Android 虚拟 Linux 容器在 PRoot 之外新增 **Root chroot** 与 **Ruri** 后端；Windows WSL 支持自定义安装路径、目录迁移与中文 UTF-16LE 输出解码。
  - 多会话终端新增 `su` 操作、移动端自定义虚拟功能键栏、选区/高级复制、分页压缩与终端内关键字搜索。
- **Antigravity CLI (`agy`) 原生安装器与全局 PATH**：使用官方原生脚本（含 Manifest 回退）安装 `/usr/local/bin/agy`，并自动向 `/etc/profile`、`/root/.profile`、`/root/.bashrc` 持久化注入 `/root/.local/bin` 与 `/root/.antigravity/bin`。
- **预测性返回与微动效体系**：全端接入预测性返回动画（含 Android 14+ 系统手势），补齐双层滑动切换指示器、柔和弹簧回弹及弹窗/列表分层过渡。
- **PC 端消息分栏工作台**：`WhisperPage` 宽屏下采用左列表右详情 Master-Detail 分栏布局，优化选中过渡动画与桌面交互细节。
- **B 站 Web / App 官方 AI 账号识别**：基于 `/x/space/wbi/acc/info` `sys_notice`（`id: 78`）、`card.prInfo` 与 `space_tag` 实现个人空间与评论区/子楼层就地 AI 标识渲染。

### 修复与优化 (Fixes & Polish)
- **UI 图标与主题还原**：将视频详情页投币按钮恢复为原版 `FontAwesomeIcons.b`，修复 Miuix / Fluent 主题视觉保真度、选中态图标缺失与按钮圆角过度圆润问题。
- **内置隔离代理修复**：修复 Mihomo DNS detour 与启动超时、`sing-box 1.14` rule_set/actions schema、uTLS QUIC 错误与 Windows 误匹配 Darwin 资产问题。
- **搜索、倍速与小窗稳定性**：恢复热搜与筛选即时响应；适配移动端上滑锁定倍速触发区域；加固画中画极端窗口缩放边界防崩溃。
- **分享海报与社交卡片**：重构 `AnalyticsSharePoster` 主题自适应排版（不遮挡核心数据），修复移动端 QQ Ark 卡片卡住与微信分享失效问题；精简冗余“净化分享”选项。
- **设置文案与 CDN 测速修复**：正式化新增设置文案；修复高带宽 CDN 测速输出科学计数法时 `_recordParsedSpeed` 无法识别最快节点的问题。
- **CI / Release 工程完善**：修复 Windows GitHub Runner `unzip` 垫片、`macos-26` Runner、Android `targetSdk = 28` lint 豁免，以及全平台 workflow 通过 `body_path: RELEASE_NOTES.md` 自动写入 Release 更新说明。

---

## v2.2.1.1 (2026-12-02 · Build 40)

- 对齐上游 PiliPlus `2.2.1` 基线并完整保留 PiliPlus-A 专属增强特性。
- 引入 AI 智能体 Pro 工作台（OpenAI / Anthropic / Gemini / AGY ACP 多渠道、消息分支与 Token/缓存可视化图表）、多任务自由小窗与应用内画中画重构、原生会员购/工坊集市/一起看、质感文件风格工作区（HTTP / WebDAV / Android SAF）、Anime4K / CAS 实时着色器与桌面 GPU 调度、Pakku 智能弹幕合并、以及 Android 永久统一发布签名（`android/app/piliplus_release.jks`）。
