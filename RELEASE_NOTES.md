## PiliPlus-A v2.2.2 (Build 55)

本次更新基于 **v2.2.1.2**（标签：`v2.2.2`，`Build 55`），同步上游 PiliPlus `2.2.1..3a69534d4`（含 `2.2.2-pre` 阶段）中兼容的修复与特性，并聚焦 **短视频模式上滑物理与主题风格重构、全链路卡死/死锁修复、PC 端默认侧边栏与点击弹幕操作、SponsorBlock 多节点容灾、CDN 串行测速与零削减动画性能优化**。

### 核心更新亮点

#### 1. 上游 PiliPlus 同步与跨端兼容增强
- 同步上游 `217fb54f5..3a69534d4` 范围内 30 项兼容提交（含双指双击弹幕开关、多 P 缓存、直播弹幕短帧边界守卫 `PackageHeaderRes.fixedHeaderSize = 0x10` 防 `RangeError`、播放器更多按钮尺寸对齐、`bsb` 服务更新及动态详情/音频播放/会员页多项稳定性修复）。
- 保留 Flutter `3.47.7` 兼容性基线（跳过仅针对 Flutter `3.50` 的 Linux `libgcc_s` 链接补丁、需重放 patch 的桌面 `onDoubleTapUp` 改动及含状态清零缺陷的直播长按点赞组件）。

#### 2. 短视频模式（Story Mode）逐帧修复与风格对齐
- **修复翻页过半反向回弹**：`_StoryPageScrollPhysics` 改为相对起滑页判定翻页（抽离 `resolveStorySnapTargetPage`），消除从第 0 条上滑到 `50%–84%` 区间松手反而弹回的缺陷。
- **画面与弹幕同步位移、消除封面重影**：新增 `videoOwnerIndex` / `videoOwnerCid` 严格绑定当前媒体归属，单例 `Video` 与 `PlDanmaku` 随 `PageView` 像素级同步滑出；移除滚动期间封面闪烁重影，并在 `ScrollEndNotification` 落定后再提交切条与横竖屏宽度过渡，避免中途二次暂停/重载。
- **Material / Miuix / Fluent 浅深色风格对齐**：外层桌面顶栏、背景背板、侧边操纵柱、右侧抽屉、快捷键浮窗与评论面板统一遵循当前 `AppDesignTokens`（Fluent 利落圆角描边、Miuix 超椭圆、Material 3 tonal 容器），仅在视频画面与移动端全屏沉浸层保持黑底对比。

#### 3. 稳定性与卡死/死锁专项修复
- **播放器与短视频切流防死锁**：为 `StoryController._playerSwapLock` 内 `setDataSource()`（10s）与 `play()`（6s）增加超时保护；修复单曲循环 EOF 无限重播微任务风暴（`pos >= 500ms` 才重置且对 `0` 时长/短时连续 EOF 熔断）；`media_kit` `dispose()` 立即失败挂起请求消除 5s 阻塞，并为 `command()` 增加 8s 超时。
- **UI 无限循环与输入拦截修复**：修复 `RenderVideoHeader` 在 `minVideoHeight == kToolbarHeight` 时除零产生 `NaN` 引发的每帧回调死循环；桌面端侧滑返回仅响应触控并避开 `Drawer` 页面，消除左侧拖拽误触发整页重挂载；`PlayerFocus` 失焦/切后台自动取消长按方向键定时器；桌面视频舞台改用 `ClipRRect` 并提升 `_buildStageBody` 出缩放回调。
- **网络快失败与测速优化**：`RetryInterceptor` 支持 `extra['noRetry']`，SponsorBlock 单节点超时收紧为 `3s` 不重试；CDN 测速兜底样本请求支持取消，单节点多 URL 探测增加 `6s` 预算上限；默认启用**串行测速模式**以保障小带宽环境测速准确度。

#### 4. PC 桌面交互与 SponsorBlock 容灾升级
- **PC 默认侧边栏**：桌面端默认启用侧边导航栏（`useSideBar` 默认跟随 `PlatformUtils.isDesktop`）。
- **SponsorBlock `bsb-mesh` 多节点自动容灾**：自动迁移已停服的 `bsbsb.top` 至 `https://bsb-mesh01.mumudada.xyz`，内置 `bsb-mesh01/02/03.mumudada.xyz` 与 `bsb.prts.cc` 节点预设、网状节点发现与 5xx/超时自动切换（404 不误切）。
- **PC 点击弹幕操作栏与列表复制**：桌面端默认开放点击弹幕操作（点赞/复制/举报/时间点跳转），修复 `_onTapDown` 漏清 `_suspendedDm` 吞点击、构建期改 Rx 与弹窗长期悬停问题，并在弹幕列表新增一键复制按钮。
- **零视觉削减动画性能优化**：优化全局转场、加载器、滑动导航指示器、进度条与自由小窗合成层/重绘边界隔离，保持完整动效品质。

#### 5. 构建与多平台发布修复
- 修复 Linux RPM 打包时 `find` 误将 `piliplus-debuginfo-*.rpm` 覆盖为主包的问题（`%define debug_package %{nil}` + 显式排除调试包并校验非空，RPM 产物恢复为 `17.1 MB` 完整包）。
- 修复 CI 环境下 `material_ui 1.14.0+` 与自定义 `image_viewer/loading_indicator.dart` 的 `LoadingIndicator` 符号冲突，并将 `ios.yml` 与 `mac.yml` 统一对齐至 `macos-26` runner。

### 安装与升级注意事项
- **Android 签名一致**：沿用项目固定发布签名（`com.example.piliplus.a`，SHA-256：`93:B9:1A:A2:0D:CA:8E:A0:B0:EC:B0:85:4E:AA:6F:15:D9:08:77:D2:8A:67:51:B1:D2:A5:4A:40:7D:B1:E5:D5`），可自 `v2.1.6.2` 及之后版本直接覆盖升级。
- **版本说明**：本正式版本标签为 `v2.2.2`（`Build 55`），由 GitHub Actions 自动编译并上传全平台安装包（Android 3 ABI / Windows 安装包与便携包 / Linux deb·rpm·AppImage·tar.gz / macOS dmg·zip / iOS ipa）。
