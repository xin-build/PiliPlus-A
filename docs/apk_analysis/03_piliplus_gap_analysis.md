# PiliPlus-A 与原版+漫游X APK 功能查重与缺口分析

本表将 `Bili-v8.9.0-x1.24.1@bb_show.apk` 的核心功能与 **PiliPlus-A (`lib/`)** 现有实现逐项核对，明确标注 **已有**（严禁重复开发）、**部分实现** 与 **缺失**，作为功能补充的唯一直指清单。

---

## 1. 全量功能比对矩阵

| 模块 | APK 功能与对应依据 | PiliPlus-A 现状 | 状态 | PiliPlus-A 对应实现文件 |
| :--- | :--- | :--- | :---: | :--- |
| 番剧解锁/代理 | 港澳台解析服务器 (`BangumiSeasonHook`, `hk_server`) | 已完整支持港澳台代理配置与 `AreaLimitPanel` 回退 | **已有** | `lib/http/hk_api.dart`, `lib/pages/setting/models/extra_settings.dart` |
| CDN / UPOS | UPOS 节点选择、测速、音频分离 (`upos_host`, `test_upos`) | 已支持 CDN 选择、`cdnSpeedTest` 测速、音频独立 CDN | **已有** | `lib/utils/cdn_speed_test.dart`, `lib/models/common/video/cdn_type.dart` |
| 清晰度与试看 | Wi-Fi/蜂窝独立清晰度/编解码、无限试用画质 (`trial_vip_quality`) | 已实现 `defaultVideoQa`/`Cellular`、`preferCodecs`/`Cellular`、`trialVipQuality`、`p1080` | **已有** | `lib/pages/video/controller.dart`, `lib/http/video.dart` |
| 空降助手 | SponsorBlock 跳过/染色/投票/提交/本地缓存 (`SponsorBlockPatch`) | 已完整实现分类动作、自定义颜色、提交分段、进度条标记 | **已有** | `lib/pages/sponsor_block/`, `lib/http/sponsor_block.dart` |
| 字幕偏好与导出 | 自动选字幕/跳过AI/导入外挂字幕/导出 SRT·VTT·JSON | 已实现 `SubtitlePrefType` (`off`/`on`/`withoutAi`/`auto`)、文件导入及 VTT/SRT/JSON 导出 | **已有** | `lib/pages/video/controller.dart`, `lib/pages/video/widgets/header_control.dart`, `lib/utils/subtitle_utils.dart` |
| **字幕繁转简** | 无简中时由繁体字幕生成简体字幕 (`auto_generate_subtitle`, `C0469t3`) | 已补充繁体转简体自动生成与加载/导出转换 | **已补充** | `lib/utils/zh_converter.dart`, `lib/utils/subtitle_utils.dart`, `lib/pages/video/controller.dart`, `lib/pages/video/widgets/header_control.dart`, `lib/pages/setting/models/play_settings.dart` |
| 播放倍速与手势 | 自定义倍速列表、默认/长按倍速、双指缩放 (`PlaybackSpeedPatch`) | 已实现倍速列表、长按倍速及自动 2x、双指缩小视频 | **已有** | `lib/pages/play_speed_set/`, `lib/plugin/pl_player/view/view.dart` |
| **PGC 修仙模式** | 时间表 00:00-06:00 动画归入前一天展示 (`ogv_timeline_preference.xml`) | 仅支持 `showPgcTimeline` 开关，未按 00:00-06:00 前移归组 | **缺失** | `lib/pages/pgc/controller.dart` (`PgcController`) |
| 定时关闭 | 定时倒计时/播完当前暂停或退出 (`TimingReminder`) | 已实现 `ShutdownTimerService` | **已有** | `lib/services/shutdown_timer_service.dart` |
| **睡眠提醒时段** | 设定睡眠起止时段（默认 23:00–07:00）到期/进入时段提醒 (`SleepRemindFragment`) | 仅有手动倒计时关闭，缺睡眠时段开关与起止时间设置 | **缺失** | 可直接扩展 `ShutdownTimerService`（复用不重复） |
| 音量均衡/超分 | AudioNormalization / SuperResolution / HDR / GPU调优 | 已实现均衡参数配置、CAS/Anime4K 超分、GPU 渲染面板 | **已有** | `lib/models/common/audio_normalization.dart`, `lib/services/gpu/` |
| AI 视频总结 | 获取 `view/conclusion/get` 摘要与大纲 (`CopyEnhancePatch.a`) | 已实现 `AiConclusionPanel` 与详情页入口 | **已有** | `lib/pages/video/ai_conclusion/view.dart`, `lib/http/video.dart` |
| 自由复制增强 | 评论/动态长按自由选择文本 (`CopyEnhancePatch.c`) | 评论菜单已有「自由复制 (`showReplyCopyDialog`)」与「复制全部」；简介 `SelectionText.rich` | **已有** | `lib/common/widgets/context_menu/reply_menu_helper.dart`, `lib/pages/video/reply/widgets/reply_item_grpc.dart` |
| AV/BV 双展示 | 视频详情页同时展示 AV 号 (`enable_av`) | 展开视频信息已同时显示 `bvid` 与 `av${aid}` 并支持单击复制 | **已有** | `lib/pages/video/introduction/ugc/view.dart` |
| **视频自动点赞** | 打开视频详情时自动点赞 (`AutoLikePatch`, `auto_like`) | 仅有投币同时点赞 (`coinWithLike`)，无进详情自动点赞 | **缺失** | `lib/pages/video/introduction/ugc/controller.dart` |
| 评论净化与反诈 | 发评反诈、`antiGoodsReply`、`blockAtOnlyReply`、`blockReplyAtCount`、`filterIntro`、`foldDepth`、`replyLengthLimit`、`enableWordRe`（搜索关键词） | 已全部实现对应开关与正则/阈值配置 | **已有** | `lib/pages/setting/models/reply_settings.dart`, `lib/grpc/reply.dart`, `lib/pages/video/reply/widgets/reply_item_grpc.dart` |
| 时间点空降 | 评论/简介中的 `mm:ss` / `hh:mm:ss` 时间戳跳转 (`time_airborne`) | 简介与评论正则均已支持时间戳跳转至播放位置 | **已有** | `lib/pages/video/reply/widgets/reply_item_grpc.dart`, `lib/pages/video/introduction/ugc/view.dart` |
| 动态页过滤 (基础) | 按关键词正则过滤 (`banWordForDyn`)、屏蔽带货 (`antiGoodsDyn`)、动态发布反诈 | 已实现关键词过滤、带货 `ADDITIONAL_TYPE_GOODS` 过滤与发布反诈 | **已有** | `lib/models/dynamics/result.dart`, `lib/pages/setting/models/dyn_settings.dart` |
| **动态高级过滤** | 屏蔽无权查看/充电专属动态 (`customize_dynamic_rm_blocked`)、屏蔽直播预约/抽奖推广动态 (`customize_dynamic_rm_up_reservation`) | 已在 `DynamicsDataModel` 过滤 `moduleBlocked` / `MAJOR_TYPE_BLOCKED` / `upowerCommon` / `ADDITIONAL_TYPE_RESERVE` / `ADDITIONAL_TYPE_UPOWER_LOTTERY` | **已补充** | `lib/models/dynamics/result.dart`, `lib/pages/setting/models/dyn_settings.dart` |
| **精准数字展示** | UP主空间/统计区域展示精确整数而不缩写“万/亿” (`NumberFormatPatch`, `number_format`) | `MinePage` 本身显示精确数字；`NumUtils.numFormat()` 固定缩写万/亿，`UserInfoCard` 仅长按 Toast 显示精确值 | **缺失** | `lib/utils/num_utils.dart` + `styleSettings` |
| **直播间双击暂停** | 直播间双击画面暂停/恢复播放 (`LiveRoomPatch.onDoubleTap`, `disable_live_room_double_click`) | `PLVideoPlayer.onDoubleTapDownMobile` 对 `isLive` 直接 `return` 且未绑定 `_doubleTapGestureRecognizer` | **缺失** | `lib/plugin/pl_player/view/view.dart` + `playSettings` |
| 首页推荐过滤 | 时长/播放量/点赞率阈值、标题/分区关键词、关注豁免、相关视频联动 | 已全部实现于 `RecommendFilter` 与 `recommendSettings` | **已有** | `lib/utils/recommend_filter.dart`, `lib/pages/setting/models/recommend_settings.dart` |
| 自定义导航与外观 | 底栏/首页Tab/我的页/搜索Tab/播放底栏排序与显隐、主题色/纯黑、WebDAV 备份 | 已实现 `/barSetting`、主题系统、`WebDav` 同步与导出设置 | **已有** | `lib/pages/setting/pages/bar_set.dart`, `lib/utils/config_archive.dart` |

---

## 2. 本次非重复补充功能清单（已核实零重复）

基于上表查重结果，本次向 **PiliPlus-A** 补充以下 7 项来自参考 APK 的实用且**完全不与现有功能重复**的特性：

1. **PGC 追番时间表「修仙模式」 (`pgcTimelineNightMode`)** — 来自官方 v8.9.0 `ogv_timeline_preference.xml`：开启后将时间表中 `00:00–05:59` 更新的剧集移入前一天的深夜档并显示为 `24:xx–29:xx`，支持时间表动态刷新。
2. **播放「睡眠提醒时段」 (`enableSleepReminder`, `sleepReminderStart`, `sleepReminderEnd`)** — 来自官方 v8.9.0 `sleep_reminder_preferences.xml` / `SleepRemindFragment`：扩展现有 `ShutdownTimerService` 与 `ShutdownPanel`，支持开启/关闭及起止时间（默认 `23:00–07:00`，跨午夜兼容）配置，在睡眠时段开始或继续播放时给出温和管理提醒（每个时段窗口仅提醒一次）。
3. **数量精确展示 (`exactNumberFormat`)** — 来自 BiliRoamingX `NumberFormatPatch`：在视觉样式设置新增开关，开启后 `NumUtils.numFormat` 返回完整整数而非 `万`/`亿` 缩写（立即生效）。
4. **视频自动点赞 (`autoLikeVideo`)** — 来自 BiliRoamingX `AutoLikePatch`：在播放设置新增开关，已登录进入 UGC 视频详情页、服务端返回尚未点赞时自动完成点赞（同一视频会话不重复触发）。
5. **动态高级过滤 (`filterDynBlocked`, `filterDynReservation`)** — 来自 BiliRoamingX `P3.java`：在动态设置新增「屏蔽充电专属/无权查看动态」与「屏蔽直播预约/充电抽奖推广动态」，在 `DynamicsDataModel.fromJson` 洁净过滤，全被过滤时自动触发下一页加载。
6. **直播间双击暂停/播放 (`liveDoubleTapPause`)** — 来自 BiliRoamingX `LiveRoomPatch`：在播放设置新增开关，开启后移动端/触屏在未锁定控件状态下双击直播画面可快捷暂停或恢复播放。
7. **繁体字幕自动繁转简 (`autoConvertSubtitleT2S`)** — 来自 BiliRoamingX `SubtitlePatch` / `C0469t3`：当视频或港澳台番剧仅有 `zh-Hant`/`zh-TW`/`zh-HK` 等繁体中文字幕而无 `zh-CN`/`zh-Hans` 字幕时，自动注入虚拟「简中（繁转简）」字幕轨道并在加载/导出 VTT·SRT·JSON 时自动转换为简体中文。

---

## 3. 二次深度逆向补充对照（分享链路 / 直播间 / 大会员福利）

进一步对照参考 APK (`com.bilibili.lib.sharewrapper`、`com.bilibili.app.comm.supermenu.share`、`kofua/S9.java`、`ec1/c.java`、`kofua/W.java`、`LiveRoomPatch` 及 `biliroaming_setting_*.xml`) 后，查重结果如下：

| 特性项 | APK 对应实现 | PiliPlus-A 原状 | 处理策略 |
| :--- | :--- | :--- | :--- |
| 通用短链与分享卡片 | `/x/share/click` + `/x/share/finish` + `QQ/WeChat/QZone` | 原短链仅调用 Mall `/mall-c-search/short/link/get` 且非 UGC 不请求官方卡片；弹窗 `Navigator.pop()` 早于异步 `pmShare`/`onRepostDynamic` 导致私信好友失效 | **全面修复**（`ShareHttp`、`BiliShareSheet`、`ShareCardService`） |
| 净化分享 (`purify_share`) | `kofua/S9.java` 剥离追踪参数并解析 `b23.tv`，仅保留业务参数与 `#reply` 锚点 | 原有分享直接输出带追踪参数链接 | **新增**（`SharePurifier`、`Pref.purifyShare`，设置页与分享面板均可切换） |
| 网页卡片分享 (`mini_program`) | `kofua/S9.java:120` 将 `share_mode=7` 小程序转为 `share_mode=3` 网页卡片 | 仅固定传 `share_mode=7` | **新增**（`Pref.preferWebShareCard`） |
| 大会员卡券与经验自动/一键领取 (`auto_receive_coupon`) | `kofua/W.java:154-261` `/x/vip/privilege/my` + `receive` + `experience/add` | 仅手动调用 `vipExpAdd`，未领每月卡券亦无每日分享完成上报 | **升级**（`UserHttp.claimVipBenefits` + `Pref.autoClaimVipBenefits` + `/x/share/finish`） |
| 直播间防误触横滑 (`disable_slide_left`) | `LiveRoomPatch` 禁用侧滑抽屉防止与系统手势返回冲突 | `LiveRoom` 内聊天/SC `PageView` 始终允许横向滑动 | **新增**（`Pref.disableLiveRoomSwipe`） |
| 发评自动勾选同步动态 (`disable_auto_select`) | `Q9.p1` | `ReplyPage` `_syncToDynamic` 默认已为 `false` | **已有，跳过** |
| UID 复制去前缀 (`uid_copy_no_prefix`) | `CopyEnhance` | `UserInfoCard` 已直接复制纯数字 `card.mid` | **已有，跳过** |
| 相关视频推荐过滤 (`video_detail_filter`) | `RecommendFilter` | `VideoHttp.relatedVideoList` 已联动 `RecommendFilter.applyFilterToRelatedVideos` | **已有，跳过** |
