# BiliRoamingX v1.24.1 补丁、类与方法完整逆向手册

BiliRoamingX 代码主要位于 `app.revanced.bilibili.*` 与混淆运行时包 `kofua.*`（集中于 `classes29.dex`、`classes30.dex`、`classes31.dex`、`classes34.dex`）。  
所有 248 个持久化设置项均由 `kofua.Q9` 中的包装字段管理，并通过 `biliroaming_setting_*.xml` 与 `app.revanced.bilibili.settings.fragments.*` 呈现。

---

## 1. 核心基础设施与 Hook 架构

| 层次 | 核心类 | 关键方法 | 职责 |
| :--- | :--- | :--- | :--- |
| 生命周期 | `patches.main.ApplicationDelegate` | `attachBaseContext`, `onCreate`, `getAppResources`, `getCustomDpi` | 进程初始化、资源与 DPI 重写、当前 Activity 跟踪 (`a()`) |
| 偏好仓库 | `kofua.Q9` | 静态字段 `a`..`N3` (共 248 个 key) | 全局开关、集合、整数、浮点与字符串配置读写 |
| gRPC 总线 | `patches.protobuf.MossPatch` | `hookAsyncBefore`, `hookBeforeRequest`, `hookBlockingAfter`, `hookBlockingBefore` | 拦截 41 个 `kofua.Y6` 子类处理的 Moss gRPC 请求/响应，改写 `x-bili-metadata-bin` / `x-bili-device-bin` / `x-bili-network-bin` / `authorization` |
| HTTP / Fastjson | `patches.json.JSONPatch` | `parseObjectHook`, `b(Object)` | 拦截并清洗开屏、动态、直播、我的页面、底部栏、首页标签、UP 主空间、故事流 JSON 响应 |
| HTTP / OkHttp | `patches.okhttp.OkHttpPatch` / `kofua.A0` | `hookBefore`, `hook`, `shouldHook` | 按 URL 路由拦截 `/x/v2/dm/ad`, `/pgc/view/v2/app/*`, `/x/garb/v2/mall/suit/detail`, `/x/v2/search/*`, `/xlive/app-room/v2/index/getRoomPlayInfo` 等 |
| 路由拦截 | `patches.BLRoutePatch` | `intercept(Uri)` | 重写 `bilibili://story` -> `video`、`music/playlist/playpage` -> 旧版、清理 `player_preload`/`playurl`/`current_qn` 参数、转换 `bilibili.tv`/`biliintl.com` 链接 |
| 远程配置覆写 | `patches.ConfigPatch` | `getAb`, `getConfig` | 覆写官方 ABTest 与 Remote Config（禁用 P2P、禁用 AVIF、屏蔽隐私收集、AV 号开关、`unite_login_qn` 等） |

---

## 2. 按模块汇总的功能、配置键与 Java 类/方法映射

### 2.1 解锁区域限制 (`biliroaming_setting_unlock_area_limit.xml`)

- **设置项 (`Q9`)**：
  - `main_func` (`Q9.c`), `allow_download` (`Q9.d`), `allow_mini_play` (`Q9.e`), `tw_server`/`hk_server`/`cn_server`/`th_server` (`Q9.f`..`Q9.i`), `upos_host` (`Q9.j`), `save_th_history` (`Q9.k`), `access_key_main`/`th` (`Q9.B`/`Q9.C`)
- **实现类与方法**：
  - `MossPatch.hookBeforeRequest` + `kofua.C0443r3` (cases 10/11/12/27): 改写播放请求元数据，解析代理返回的 PlayURL 与东南亚 (TH) 剧集信息，放开小窗与下载限制 (`EpPlayable.isPlayable = 1`, `EpPlayableParams.playableType = 0`, `PlayAbilityConf`)。
  - `JSONPatch.b()` (L997-1022) & `kofua.F0` (Bangumi 解锁与泰区历史记录保存)。
  - `TheseusSuppressorPatch` (`shouldDoSuppression`, `shouldUndoSuppression`): 始终允许小窗 (`always_mini_play` / `Q9.F`)。

### 2.2 播放器与字幕增强 (`biliroaming_setting_customize_player.xml`)

| 功能 | 配置键 (`Q9`) | 类与方法 | 说明 |
| :--- | :--- | :--- | :--- |
| 默认画质分网络覆盖 | `half_screen_quality` (`l`), `full_screen_quality` (`m`), `full_screen_quality_mobile` (`n`) | `VideoQualityPatch`: `a()`, `defaultQn()`, `getMatchedFullScreenQuality()`, `onUpdateQualityAdapter()` | 按 Wi-Fi / 移动网络区分默认画质，调整画质列表排序 |
| 试用大会员画质 | `trial_vip_quality` (`t`) | `TrialQualityPatch.onBindOnline()` + `MossPatch.hookBeforeRequest` | 伪装 `NetworkType.WIFI` 与请求参数解锁高画质试用 |
| 倍速定制与记忆 | `default_playback_speed` (`q`), `long_press_playback_speed` (`r`), `playback_speed_override` (`s`), `remember_playback_speed` (`D`), `selected_playback_speed` (`N3`) | `PlaybackSpeedPatch`: `defaultSpeed()`, `getOverrideSpeedArray()`, `onUnitePlayerSetSpeedMenu()`, `onPlaybackSpeedSelected()` | 覆写倍速选项数组、自定义长按倍速、全局记忆倍速 |
| 播放器手势控制 | `disable_player_long_press` (`w`), `scale_to_switch_ratio` (`x`) | `PlayerGestureDetectorPatch`: `disableLongPress()`, `onScale()`, `onScaleEnd()`, `onSetResizeTextVisibility()` | 禁用长按倍速；将双指缩放重定义为适应/铺满切换 |
| 字幕自动生成与选择 | `auto_generate_subtitle` (`i2`), `auto_select_ai_subtitle` (`j2`) | `SubtitlePatch.chooseSubtitle()` + `kofua.C0469t3` (`DmViewReply` Hook) + `kofua.C0348jb` | 仅有繁体 (`zh-Hant`) 时生成 `zh-CN` 简中字幕 (`zh_converter=t2cn`)；无简中时调用翻译服务翻译英文字幕 (`zh_converter=en2cn`)；无 CC 中文字幕时回退选择 `ai-<lang>` |
| 字幕样式自定义 | `custom_subtitle` (`k2`), `subtitle_remove_bg` (`l2`), `subtitle_bold` (`m2`), `subtitle_font_size_portrait` (`n2`), `subtitle_font_size_landscape` (`o2`), `subtitle_font_color2` (`p2`), `subtitle_stroke_color` (`q2`), `subtitle_stroke_width` (`r2`), `subtitle_offset` (`s2`) | `SubtitlePatch`: `drawPath()`, `drawText()`, `measureTextImpl()`, `offset()` + `kofua.AbstractC0413ob` | 移除背景、加粗、横竖屏字号、描边宽度与上下偏移 |
| 字幕导入与保存 | `subtitle_import_save` (`u2`) | `SubtitleImportSavePatch`: `onCreateSubtitleWidget()`, `a(DmViewReply)` + `kofua.C0348jb` | 在字幕面板注入导入 (`ass`/`srt`/`vtt`/`json`) 与导出 (`json`/`srt`) |
| 强制硬解 / 禁 P2P / 优选 CDN / 杂项 | `force_hw_codec` (`y`), `disable_p2p_upload` (`z`), `prefer_stable_cdn` (`A`), `clear_audio` (`E`), `disable_segmented_section` (`u`), `disable_auto_next_play` (`v`), `remember_lossless_setting` (`p`), `old_dm_panel` (`R1`) | `HwCodecPatch`, `ConfigPatch`, `C0443r3`, `C0469t3` | 控制硬解选项、`ijkplayer.p2p_*`、清除无损/杜比按钮、旧版弹幕面板等 |

### 2.3 首页、热门与动态过滤 (`biliroaming_setting_customize_home.xml`, `biliroaming_setting_customize_dynamic.xml`)

- **首页与热门 (`PegasusPatch`、`JSONPatch`、`C0443r3`)**：
  - 自定义底栏 `showing_bottom_items` (`G`) 与顶部 Tab `customize_home_tab` (`H`)，添加港澳台番剧 (`b0`)/影视 (`c0`)/韩综 (`d0`) Tab，隐藏游戏中心 (`e0`)、热门活动 (`h0`)、抽屉化我的页 (`f0` + `drawer.DrawerPatch`)。
  - 按卡片类型过滤首页推荐 (`customize_home_recommend` `I`)、按播放量/时延阈值与标题/理由/UID/UP/分类/频道关键词（支持正则）过滤 (`M`..`Z`, `S`, `U`, `X`)，并可联动到相关推荐 (`J`)、热门 (`K`)、竖屏故事 (`L`)、封面比例裁剪 (`o0`)、动态页头像红点开关 (`I0`)。
- **动态过滤 (`O3` & `P3`)**：
  - `O3` (`DynAllReq`, `DynAllPersonalReq`, `DynSpaceReq`, `DynVideoReq`, `DynVideoPersonalReq`):
    - `customize_dynamic_all_rm_topic` (`s0`) -> `clearTopicList()`
    - `customize_dynamic_all_rm_up` (`t0`) -> `clearUpList()`
    - `customize_dynamic_video_rm_up` (`u0`) -> `clearVideoUpList()`
    - 在动态菜单补齐“稍后再看”三点项 (`P3.B0`)
  - `P3.C0()` 核心过滤引擎：
    - `customize_dynamic_type` (`z0`): 按 `DynamicType` 值移除
    - `customize_dynamic_rm_blocked` (`w0`): 过滤 `extend.hasOnlyFansProperty() && !hasPrivilege`（充电专属/无权查看）
    - `customize_dynamic_rm_ad_link` (`x0`): 过滤描述含 `DescType.desc_type_goods` 或附加卡含 `additional_type_goods` / `additional_type_up_rcmd`
    - `customize_dynamic_rm_up_reservation` (`y0`): 过滤 `additional_type_up_reservation`（直播预约等）
    - `dynamic_rm_cm` (`G0`): 过滤 `SourceContentDto.getIsAdLoc()` 广告推广动态
    - `dynamic_rm_story` (`H0`): 过滤 `VideoType.video_type_story` 竖屏动态
    - `customize_dynamic_keyword_*` (`A0`..`E0`): 按内容(支持正则)、UP主、UID、话题过滤

### 2.4 视频详情页与评论区 (`biliroaming_setting_customize_video_detail.xml`, `biliroaming_setting_filter_comment.xml`)

| 功能 | 配置键 (`Q9`) | 类与方法 |
| :--- | :--- | :--- |
| 视频页自动点赞 | `auto_like` (`a1`) | `AutoLikePatch.autoLike(Object)`：记录已处理 aid 集合 `b`，未赞时自动触发点赞控件点击 |
| 笔记图预览与长按保存 | `save_comment_image` (`b1`) | `CommentImagePatch`: `bindClickListener`, `onCommentImageClick` |
| 解除播放限制 (`PlayArcConf`) | `play_arc_conf` (`c1`) | `U6` + `V6` + `C0443r3`: 解锁后台/小窗/投屏/听视频权限 |
| 评论关键词蓝字搜索屏蔽 | `block_word_search` (`g1`) | `CommentReplyUrlPatch.filterUrls(Content)`：移除 `bilibili://search?from=appcommentline_search` |
| 时间点空降增强 | `time_airborne` (`Q1`) | `ForceCommentNavigablePatch.onPrimaryCommentMainFragmentCreate()` + `C0456s3`：为普通评论与弹幕时间点注入 `airborne:` 跳转动作 |
| 评论过滤 | `block_comment_only_at` (`y1`), `block_comment_goods` (`z1`), `block_comment_uid` (`A1`), `block_comment_up` (`B1`/`C1`), `block_comment_content` (`D1`/`E1`), `block_comment_up_level` (`F1`) | `C0227a9` (`MainListReply`/`DetailListReply`) + `AbstractC0241b9` |
| 评论区/详情页杂项清理 | `block_comment_guide` (`h1`), `block_video_comment` (`i1`), `block_comment_op_search` (`G1`), `block_comment_feedback` (`L1`), `block_up_rcmd_ads` (`j1`), `remove_video_popups` (`f1`), `remove_elec_button` (`u1`), `block_fan_guide` (`t1`), `block_live_order` (`v1`), `block_activity_tab` (`w1`), `block_activity_label` (`S1`) | `C0443r3` + `C0469t3` + `C0227a9` + `A0` |
| 取消自动转动态 / 自动订阅合集 / 旧版收藏 | `disable_auto_select` (`p1`), `disable_auto_subscribe` (`q1`), `old_fav` (`x1`) | `SettingsTransfer.shouldAutoSelectOnce()`, `shouldAutoSubscribe()`, `ConfigPatch.getAb("ff_player_fav_new")` |
| 隐藏指定位置关注按钮 | `block_follow_button` (`l3`: `comment`/`dynamic`/`player`) | `SettingsTransfer`: `shouldShowCommentFollow`, `shouldShowDynamicFollow`, `showBlockPlayerFollow` |

### 2.5 直播间定制 (`biliroaming_setting_customize_live_room.xml`)

| 功能 | 配置键 (`Q9`) | 类与方法 |
| :--- | :--- | :--- |
| 禁用双击点赞改暂停/播放 | `disable_live_room_double_click` (`S0`) | `LiveRoomPatch.onDoubleTap(LiveRoomPlayerContainerView)`：通过反射调用 `getPlayerCommonBridge()` 的 `isPlaying()` / `pause()` / `resume()` |
| 禁止滑动切换直播间 / 禁左滑抽屉 | `forbid_switch_live_room` (`R0`), `disable_slide_left` (`W0`) | `LiveRoomPatch.forbidSwitchLiveRoom()`, `disableSlideLeft()` |
| 净化直播浮窗 / 去遮罩 / 去水印 / 默认原画 | `purify_live_popups` (`T0`), `remove_live_mask` (`U0`), `default_max_qn` (`V0`), `remove_live_watermark` (`Y0`), `live_no_block` (`Z0`) | `JSONPatch.b()` 处理 `BiliLiveRoomInfo`, `LiveShoppingInfo`, `BiliLiveRoomUserInfo`, `LiveRoomReserveInfo` + `BLRoutePatch.intercept()` + `kofua.A0` (`getRoomPlayInfo`) |

### 2.6 空降助手、空间、搜索与杂项 (`sponsorblock`, `space`, `search`, `misc`)

- **空降助手 (`SponsorBlockPatch`, `E6`, `Q9.v2..f3`)**: 完整支持片头/片尾/广告/恰饭/无偿推广/互动提醒等类别色彩 (`B2..T2`)、跳过模式 (`A2..S2`)、投票/提交新片段 (`U2..V2`)、时长扣除显示 (`z2`)。
- **用户空间 (`JSONPatch` + `A0` + `SettingsTransfer`)**: 修复被屏蔽空间 (`fix_space` `U1`)、注入专栏标签 (`add_article_tab` `W1`)、忽略拉黑查看空间 (`ignore_blacklist` `X1`)、复制 UID 去前缀 (`uid_copy_no_prefix` `Y1`)、自定义隐藏空间模块 (`customize_space` `V1`)。
- **搜索净化 (`C0424p9` + `BangumiSeasonHook` + `A0`)**: 跨区番剧/影剧搜索 Tab (`a2`/`b2`)、热搜/默认词/发现清理 (`Z1`)、按结果类型与关键词/UP/UID过滤搜索 (`c2..h2`)。
- **杂项 (`misc`)**:
  - `NumberFormatPatch` (`number_format` `w3`): 在 `onMineBindAccountState` 与 `onSpaceBindAccountState` 将关注/粉丝/动态/获赞设为完整整数文本。
  - `CopyEnhancePatch` (`comment_copy` `h3`, `comment_copy_enhance` `i3`): 自由选择弹窗 `c()`、简介详细信息增强 `onCopyDesc()`（展示 AV/BV/封面保存/AI 总结 `view/conclusion/get`）、评论/动态/私信长按复制拦截。
  - `TextFoldPatch` (`p3`/`q3`/`r3`): 自定义评论与动态文本折叠行数。
  - `CustomThemePatch` (`L3`/`m3`/`n3`/`M3`) + `DarkSwitchPatch` (`N0`) + `SplashPatch` (`z3`/`A3`/`B3`/`F3`) + `DpiPatch` (`y3`) + `MusicNotificationPatch` (`t3`) + `ConfigPatch` (`enable_av` `C3`, `purify_share` `u3`, `disable_avif` `E3`, `disallow_collect_privacy_info` `G3`)。
