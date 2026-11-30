# 官方 Bilibili Android v8.9.0 功能、类与方法映射

基于 `Bili-v8.9.0-x1.24.1@bb_show.apk` 的 `AndroidManifest.xml`、36 个 DEX、115 个 `res/xml/` 配置文件及核心业务反编译源码整理。

---

## 1. 核心业务包分布（DEX 定位）

| 模块领域 | Java 包前缀 | 主要 DEX 位置 | 类数量 |
| :--- | :--- | :--- | :--- |
| 偏好设置中心 | `com.bilibili.app.preferences.*` | `classes29.dex`, `classes30.dex` | 336 |
| UP 主个人空间 | `com.bilibili.app.authorspace.*` | `classes27–32.dex` | 1,221 |
| 评论系统 (V1/V2/V3) | `com.bilibili.app.comment*` | `classes29–31.dex` | 1,691 |
| 历史记录 | `com.bilibili.app.history.*` | `classes29–30.dex` | 195 |
| OGV 番剧/影视 | `com.bilibili.bangumi.*` | `classes.dex`, `classes2–4.dex`, `classes29–31.dex` | 2,190+ |
| 直播间与流媒体 | `com.bilibili.bililive.*` | `classes.dex`, `classes2–8.dex`, `classes25–31.dex` | 12,000+ |
| 游戏中心/云游戏 | `com.bilibili.biligame.*` | `classes.dex`, `classes2–4.dex` | 300+ |
| 广告与下载器 | `com.bilibili.adcommon.*` | `classes27–28.dex` | 286 |

---

## 2. 主要入口 Activity 与 DeepLink Scheme 映射

### 2.1 代表性 Activity

| 功能模块 | Activity 类名 | 说明 |
| :--- | :--- | :--- |
| 路由总分发 | `tv.danmaku.bili.ui.intent.IntentHandlerActivity` | 处理所有 `bilibili://` 及 `http(s)://*.bilibili.com/*` 深链 |
| 设置主页 | `com.bilibili.app.preferences.BiliPreferencesActivity` | 承载 `main_preferences.xml` |
| 网络诊断 / CPU 信息 / 存储管理 | `PingTestActivity` / `CpuInfoActivity` / `BiliStorageManagerActivity` | 属于 `com.bilibili.app.preferences.*` |
| 定时关闭弹窗 | `com.bilibili.app.comm.timing.ui.TimingReminderDialogActivity` | 计时结束提醒窗 |
| 番剧详情 | `com.bilibili.bangumi.ui.page.detail.BangumiDetailActivityV3` | OGV 剧集播放与详情页 |
| UP 主空间与搜索 | `AuthorSpaceActivity` / `AuthorSpaceSearchActivity` | `com.bilibili.app.authorspace.ui.*` |
| 评论详情 / 折叠评论流 / 评论搜索 | `CommentDetailActivity` / `CommentFeedListActivity` / `CommentSearchActivityV2` | `com.bilibili.app.comment*` |
| 青少年/家长模式/课堂模式 | `ForceTeenagersModeActivity` / `ParentControlModeActivity` / `LessonsModeActivity` | `com.bilibili.app.comm.*` |

### 2.2 支持的 URI Scheme

- `bilibili://video`, `bilibili://story`, `bilibili://bangumi/.*`, `bilibili://bangumi/season.*`, `bilibili://cheese/season.*`
- `bilibili://live`, `bilibili://livearea`, `bilibili://space`, `bilibili://author`, `bilibili://uper`
- `bilibili://following`, `bilibili://following/detail/.*`, `bilibili://opus`, `bilibili://music`, `bilibili://podcast`
- `bilibili://search`, `bilibili://stardust-search`, `bilibili://history`, `bilibili://main/favorite`
- `bilibili://comment/detail/.*/.*/.*`, `bilibili://comment2/detail`, `bilibili://im`, `bilibili://im/notifications`
- Web 域名：`www.bilibili.com`, `m.bilibili.com`, `b23.tv`, `space.bilibili.com`, `t.bilibili.com`, `live.bilibili.com`, `www.bilibili.tv`, `www.biliintl.com`

---

## 3. 官方设置体系与对应类/方法

### 3.1 主设置树 (`main_preferences.xml`)

| 分组 | 配置条目 / XML 文件 | 绑定 Fragment / 组件类 | 说明 |
| :--- | :--- | :--- | :--- |
| 第三方扩展 | 哔哩漫游X | `app.revanced.bilibili.settings.fragments.BiliRoamingSettingsFragment` | 注入漫游X设置入口 |
| 账号安全 | `security_privacy_preference.xml`, `shopping_info_preference.xml` | `PreferenceSecurityPrivacy$SecurityPrivacySettingFragment` / `ShoppingInfoSettingFragment` | 账号安全中心、黑名单、设备管理、青少年保护 |
| 工具设置 | `recommend_setting_preference.xml`, `play_setting_preferences.xml`, `download_preferences.xml`, `ogv_timeline_preference.xml` | `PlaySettingPrefFragment` 等 | 首页推荐、头像入口、播放设置、离线下载、追番设置 |
| 高级与消息 | `im_messages_setting.xml`, `clear_storage_preferences.xml`, `advanced_other_preferences.xml` | `MessagesSettingAction$MessagesSettingFragment`, `PreferenceAdvancedSetting$AdvancedOtherPrefFragment` | 推送/消息通知、清理图片与 IM 缓存、水印/剪贴板跳转 |
| 定时与睡眠 | `timing_reminder_preferences.xml`, `sleep_reminder_preferences.xml` | `PreferenceTools$TimingReminderPrefFragment`, `SleepRemindFragment`, `BLPreference_SleepReminder` | 定时关闭（不开启/15/30/60分钟/自定义/播完当前）与夜间睡眠时段提醒 |

### 3.2 关键功能类与方法详解

1. **睡眠提醒 (`sleep_reminder_preferences.xml`)**
   - 配置类：`com.bilibili.app.preferences.fragment.SleepRemindFragment`、`com.bilibili.app.preferences.custom.BLPreference_SleepReminder`
   - 深链路由：`SleepRemindFragment$SleepRemindInterceptor.intercept()` 拦截 `bilibili://user_center/setting/sleep_remind` 跳转至偏好页面。
   - 时间范围模型：内部类 `SleepRemindFragment$b` 解析 `HH:mm`（默认 `sleep_remind_start = 23:00`、`sleep_remind_end = 07:00`），通过 `TimePickerDialog` 持久化睡眠时段并在睡眠区间触发提醒。
2. **定时关闭 (`timing_reminder_preferences.xml`)**
   - 管理类：`com.bilibili.app.comm.timing.service.manager.BizTimingReminderManager`
   - 核心字段/入口：`TimingReminderManager`, `bilibili://timing_reminder/dialog`, `notifyOnTiming`, `TimingReminderDialogActivity`, `TimingReminderSelectDialog`。
   - 预设项：`不开启`、`15分钟`、`30分钟`、`60分钟`、`自定义`、`播完当前`。
3. **番剧时间表“修仙模式” (`ogv_timeline_preference.xml`)**
   - 配置键：`@string/pref_timeline_night_mode_key` (`pref_timeline_night_mode`，开关值 `"1"`/`"2"`).
   - 功能说明：`开启后深夜0点-6点的动画将在前一天展示`。
4. **播放设置组 (`play_setting_preferences.xml`)**
   - `player_auto_play_setting_preferences.xml`: `pref_key_mobile_data_auto_play`, `Auto_play`, `Auto_full`, `pref_key_dynamic_video_auto_play`, `pref_key_pegasus_v2_inline`
   - `player_vertical_mode_setting_preference.xml`: `pref_key_auto_story`（竖屏视频全屏竖屏播放）
   - `player_float_and_background_setting_preference.xml`: `live_float_window_is_open`（应用外小窗）, `internal_float_window_is_open`（应用内小窗）, `pref_key_float_window_size`, `BackgroundPlayCategory`（后台播放与后台连播）
   - `player_dm_setting_preference.xml`: `danmaku_switch_save`, `DanmakuReportToastSwitcher`, `danmaku_shield_switch`（弹幕优选）, `DanmakuMonospaced`, `Player_subtitle_switch_key`, `Player_subtitle_drag_key`
   - `player_other_setting_preference.xml`: `pref_player_full_screen_online_num_key`（全屏在线人数）, `pref_key_player_rotate`（重力旋屏）, `pref_player_loud_norm_key`（音量均衡）, `pref_player_eyes_protection_mode_key`（护眼模式）, `daltonism_key_setting`（色觉辅助）, `pref_player_https_safe_key`
5. **IM 消息防骚扰 (`im_messages_setting.xml`, `im_anti_disturb_setting.xml`)**
   - 支持分别配置：总开关 `msg_notify`、智能拦截 `ai_intercept`、回复/`@`/赞/新粉丝通知粒度、应援团折叠 (`im_group_setting.xml`: `should_receive_group`, `is_group_fold`)、未关注人消息 (`im_unfollow_setting.xml`: `receive_unfollow_msg`, `ReceiveStrangersMessages`)、7 日一键防骚扰 (`anti_disturb_switch`, `anti_disturb_option`, `anti_disturb_time`)。
