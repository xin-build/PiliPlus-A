# 01. 原版 APK v8.9.0 深度调研与缺失 App 独占功能移植规格

> 调研对象：`F:\piliplus\新建文件夹\Bili-v8.9.0-x1.24.1@bb_show.apk`  
> 反编译缓存目录：`F:\piliplus\.cache\apk_decompile\`（涵盖资源与核心 DEX `classes5,10,13..19,23,25,33`）

---

## 一、防重复开发基线排查结果

经全量检索 `F:\piliplus\lib\`，确认以下模块现状：
1. **工坊模块（已存在，不重复）**：`lib/pages/workshop/`、`lib/pages/fav/workshop/`、`lib/http/workshop.dart`、`lib/models_new/workshop/workshop_square.dart` 已完整支持工坊广场瀑布流及工坊收藏夹。
2. **私信与顶栏消息反馈（部分存在，只做增强）**：
   - 已有：`lib/pages/whisper/`、`lib/pages/msg_feed_top/{reply_me,at_me,like_me,like_detail,sys_msg}/`、`lib/pages/whisper_settings/`（基于 `ImGrpc.getImSettings`/`setImSettings`）、`lib/http/msg.dart`（含 `/x/msgfeed/unread`、`/x/msgfeed/reply`、`/x/msgfeed/at`、`/x/msgfeed/like`、`/x/msgfeed/del`、`/x/msgfeed/notice`、`like_detail`）。
   - 缺失：主动消息轮询与实时弹窗/桌面提醒服务、通知列表页内的**原位快捷回复（参考 APK `IMDanmuReplyInputBar`）与点赞按钮**、`LikeMePage` UI 中直接操控 `msgSetNotice` 的便捷入口（Controller 已实现但视图未挂接明显按钮或状态反馈需核实完善）。
3. **动态发布与视频 AI 总结（部分存在，不重复）**：
   - 已有：`DynamicsCreatePage`（文字+图片 BFS 上传 `/x/dynamic/feed/upload/bfs`）与 `AiConclusionPanel`（只读查看 B 站官方 AI 看点总结）。
   - 缺失：**真实视频分片投稿（UPOS 上传 + `/x/vu/app/add`）** 与 **已有视频投稿信息编辑（`/x/vupre/app/archive/view` + `/x/vu/app/edit/full`）**。
4. **以下功能经源码确认在 `lib/` 中完全缺失（0 实现）**：
   - 视频详情页 `VideoDetailData` 与界面内的**视频投稿分区（`tid` / `tname`）展示与跳转**；
   - **创作中心概览与视频详细数据统计**（`/x/app/index/v4`、`/x/app/archives`、详细互动率分析及 Gabriel 数据中心联动）；
   - **竖屏沉浸式短视频模式（`/x/v2/feed/index/story` 等）及与传统页面之间的一键切换**；
   - **视频稿件发布、视频封面单独上传、已投稿件管理与信息全量编辑**；
   - **本地可编程全能 AI Agent 系统**。

---

## 二、APK 核心源码逆向发现与接口契约

### 1. 视频投稿分区展示（Partition Display）
- **APK 源码位置**：
  - `src_classes23/tv/danmaku/bili/videopage/data/view/model/BiliVideoDetail.java` (`mTid`, `mTypeName`)
  - `src_classes13/com/bilibili/pegasus/category/PagerRegionFragment.java` (`categoryMeta.mTid`, `categoryMeta.mTypeName`)
  - `src_classes23/tv/danmaku/bili/ui/rank/g.java` (分区跳转到对应分区排行榜/频道)
- **接口现状**：
  - `PiliPlus-A` 调用的 `GET /x/web-interface/wbi/view` 响应 JSON `data` 中已经返回 `tid`（如 `31`）与 `tname`（如 `"翻唱"`），以及部分 gRPC `viewunite` 响应中 `Arc.typeId` 也携带分区 ID，但 `lib/models_new/video/video_detail/data.dart` 的 `VideoDetailData` **丢弃了这两个字段**。
  - `HotVideoItemModel` 已有 `tid`/`tname` 字段但卡片未渲染。
- **移植设计**：
  1. 在 `VideoDetailData` 新增 `int? tid;` 与 `String? tname;` 并在 `fromJson` 解析。
  2. 在 `UgcIntroPanel`（`lib/pages/video/introduction/ugc/view.dart`）视频标题下方/信息行显著位置渲染**可点击分区胶囊徽章**（显示图标 `Icons.folder_outlined` + `tname`，以及折叠信息区内同步显示），点击后：
     - 若匹配 `RankType`（主分区及二级分区映射表），直接跳转 `/rank` 并自动定位到对应分区 Tab（或弹出“查看该分区热门 / 搜索该分区视频”选择）。
  3. 在推荐卡片/热门卡片元数据区可选展示精简分区小徽章（受外观设置开关控制，默认开启）。

---

### 2. 查看详细数据与创作中心（Creator Studio & Video Detailed Data）
- **APK 源码位置**：
  - `src_classes16/com/bilibili/upper/api/service/UpperCenterApiService.java` (`@BaseUrl("https://member.bilibili.com")`)
  - `src_classes15/com/bilibili/upper/api/bean/centerv4/UpperCenterIndexResV4.java`
  - `src_classes15/com/bilibili/upper/api/bean/centerv4/UpperMainDataCenterAndArchiveBean.java`
  - `src_classes18/com/bilibili/upper/module/uppercenter/adapterv4/section/DataCenterAndArchiveSection.java`
  - `src_classes16/com/bilibili/upper/api/bean/manuscript/{ManuscriptBean,ArcAudit,VideoItem,ArchivePre}.java`
  - `src_classes17/com/bilibili/upper/module/uppercenter/datacenter/DataCenterBean.java` & `src_classes14/com/bilibili/upper/comm/router/service/a.java` (`PlayerUpperCenterServiceImpl`)
  - `src_classes13/fc2/a.java` & `src_classes16/com/bilibili/upper/comm/config/b.java` (H5 URL 映射)
  - `src_classes13/q42/c.java` (`GetVideoAIStatus`)
- **精准接口清单**：
  1. **创作中心首页 V4**：`GET https://member.bilibili.com/x/app/index/v4?access_key={ak}&coop=1`  
     返回 `up_type`, `modules` (`[{type, title, more_title, url, data}]`)。解析 `data` 中包含 `stat.data` 列表：`{type, title, last_num (昨日增量), thirty_num (近30日/总计), url}` 及最近稿件 `archive`。
  2. **稿件管理列表**：`GET https://member.bilibili.com/x/app/archives?access_key={ak}&pn={pn}&ps={ps}&status={status}&tid={tid}&order={order}&keyword={kw}&coop=1`  
     返回 `ManuscriptBean`:
     - `type`: 各分区稿件数量统计 (`{tid, name, count}`)
     - `arc_audits`: `[{Archive: VideoItem, stat: {view, danmaku, reply, favorite, coin, share, like, vt}, app_rules: {stats_url, show_stats, out_oper, more_oper}, fast_pub, honors}]`
     - `page`: `{pn, ps, count}`
  3. **列表前置配置**：`GET https://member.bilibili.com/x/app/archive/list/pre?source=1` -> `sort_fields`, `play_type` (`==2` 表示显示播完/完整观看等 VT 指标)。
  4. **限流诊断 / 转码 / AI 审核状态（独家发现）**：
     - `GET https://member.bilibili.com/x/vupre/app/limit/reasons?aid={aid}`
     - `GET https://member.bilibili.com/x/creative-tool/v1/bigplus/GetVideoAIStatus?aid={aid}&mid={mid}`
  5. **H5 数据中心深度详情**：
     - 全盘数据：`https://member.bilibili.com/studio/gabriel/data-center/overview`
     - 单视频数据：`https://member.bilibili.com/studio/gabriel/data-center/detail?aid={aid}`
- **防重复 & UI 入口设计**：
  1. **普通观众视角（任何视频详情页的“详细数据”入口）**：  
     在 `UgcIntroPanel` 统计行/操作菜单增加**“详细数据”**图标按钮，弹出半屏/全屏原生分析面板（复用项目已有的 `fl_chart` 库）：
     - 精确千分位数字展示：播放 (`view`)、弹幕 (`danmaku`)、评论 (`reply`)、点赞 (`like`)、投币 (`coin`)、收藏 (`favorite`)、分享 (`share`)、`AV/BV/CID`、发布时间、分区 (`tid`/`tname`)、时长与多 P 统计；
     - 自动计算实时转化率条形对比：**点赞率、投币率、收藏率、三连综合互动率、弹幕密度（条/分钟）**；
     - 展示官方榜单荣誉 (`honors` / `hisRank` / `nowRank`)；
     - 若当前登录账号是该视频 UP 主（`owner.mid == Accounts.main.mid`），自动额外拉取 `/x/vupre/app/archive/view`、`/x/vupre/app/limit/reasons`、`GetVideoAIStatus`，展示审核状态/限流诊断，并提供**直达“编辑此视频”与“打开 Gabriel 数据中心详情”**按钮！
  2. **创作者专页 (`/creator` 从“我的”页面右上角/快捷入口进入)**：
     - 数据总览卡片网格（30 天累计 + 昨日净增高亮）+ 收折展开 + 快捷操作（发布新视频、管理稿件、打开官方数据中心 WebView、收益中心、粉丝管理 WebView、互动管理 WebView）；
     - 内置最近稿件概览与直达全部稿件管理 `/manuscripts`。

---

### 3. 消息通知增强（Message Notifications）
- **APK 源码位置**：
  - `src_classes5/com/bilibili/bplus/privateletter/comment/api/NoticeApiService.java`
  - `src_classes5/com/bilibili/bplus/privateletter/notice/{BaseNoticeListFragment,ReplyNoticeListFragment,AtNoticeListFragment,LikeNoticeFragment,danmu/IMDanmuReplyInputBar}.java`
  - `src_classes5/com/bilibili/bplus/privateletter/notification/ui/{NotificationPageFragment,NotifyCardItemKt,NotifyThankDialogKt}.java`
- **精准接口与补强设计（不与现有 `WhisperPage` / `ReplyMePage` 等重复）**：
  1. **全局消息轮询与实时提醒服务 (`MessageNoticeService`)**：
     - 定时（或手动触发）请求 `ImGrpc.getTotalUnread(unreadType: 2)` 与 `MsgHttp.msgFeedUnread()`；
     - 对比上一次已读快照检测新增量（`replyDelta`, `atDelta`, `likeDelta`, `sysDelta`, `whisperDelta`）；
     - 产生新消息时：在应用内弹出非侵入式顶部交互卡片 / 桌面右下角提醒（若开启），附带发送者/类型摘要与“立即查看”跳转；同时向 AI Agent 自主接管模块推送结构化通知事件！
  2. **原位快速回复与快速点赞 (`ReplyMePage` / `AtMePage`)**：
     - 复用 `MsgReplyItem.item` 中的 `subjectId` (`oid`)、`businessId` (`type`)、`rootId`、`sourceId` (`target`)，在通知卡片右下角增加 **「赞」** 与 **「回复」** 快捷按钮；
     - 点击「回复」直接在底部弹出轻量回复栏（类比 APK `IMDanmuReplyInputBar`，支持复用表情面板），直接调用已有 `ReplyHttp.replyAdd`，无需跳转退出列表再翻评论区！
  3. **`LikeMePage` 通知控制完整露出**：
     - `LikeMeController.onSetNotice` 已实现 `/x/msgfeed/notice` (`id`, `tp`, `notice_state`)；检查并在 `LikeMePage` 卡片菜单与长按菜单中清楚提供「关闭/开启此内容赞通知」操作，附带即时状态徽标与“收到喜欢通知说明”，并在顶部栏提供全局“一键清空未读/快捷跳转消息设置”增强。

---

### 4. 短视频模式（刷视频）与一键切回传统页面（Short Video Story Mode + Toggle）
- **APK 源码位置**：
  - `src_classes16/com/bilibili/video/story/api/{StoryBiliAppService,StoryFeedParams,StoryFeedResponse}.java`
  - `src_classes16/com/bilibili/video/story/{StoryDetail,StoryVideoActivity,StoryVideoFragment,StoryVideoLoader}.java`
  - Deep link：`bilibili://story/{id}`、`VideoDetailPlayer$fullscreen2Story$1`
- **精准接口清单**：
  - 主流：`GET https://app.bilibili.com/x/v2/feed/index/story`  
    关键参数：`aid`, `cid`, `bvid`, `trackid`, `story_param`, `pull` (`1`/`0`), `request_from`, `contain` (`false`), `feed_status`, `fnver=0`, `fnval=4048`, `fourk=1`, `qn=80`, `access_key`, `build=8090300`, `mobi_app=android`, `platform=android`, `display_id`, 以及 `AppSign`。
  - 相关故事续播：`GET https://app.bilibili.com/x/v2/feed/index/relate/story`
  - 动态流短视频：`GET https://app.bilibili.com/x/v2/feed/index/dynamic/story`
  - 空间短视频游标：`GET https://app.bilibili.com/x/v2/feed/index/space/story/cursor`
  - 高热评论预取：`GET https://app.bilibili.com/x/v2/feed/index/story/reply?aid=...&spmid=...`
- **核心 UX 要求（“刷视频 + 一键切回传统页面”）**：
  1. **多入口直达与平滑切换**：
     - 首页（`HomePage` 顶栏/悬浮快捷按钮）新增 **「短视频模式」** 开关按钮；
     - 视频详情页（`VideoDetailPageV` 播放器控制栏）增加 **「竖屏短视频」** 按钮（带当前 `aid`/`cid`/`bvid` 切入 `StoryPage`）。
  2. **随时一键切回传统页面**：
     - 在 `StoryPage` 左上角（以及顶部明显 Pill 切换条「短视频 ｜ 传统页」）永久悬浮 **「切回传统页面」** 一键按钮 + 快捷键 `Esc` 支持；
     - 若用户从首页切换到短视频模式，可通过同一宿主容器切换或路由平滑切回并**完整保留原本推荐页滚动位置、Tab 状态和后台状态**（切入短视频时自动暂停传统播放器，切回传统页时即时释放/回收短视频播放实例，绝不出现双音轨重叠或黑屏）。
  3. **播放体验细节**：
     - 纵向全屏 `PageView.builder` 上下滑动切换；单视频循环播放（支持设置开关切换“播完自动滑到下一个”或“单条循环”）；
     - 下条视频 URL 预解析（仅解析地址与封面预热，严禁多实例同时解码造成性能卡顿与黑屏间隙！单 `PlPlayerController` 或受控双槽安全切换，并在换集时清理旧视图帧缓存）；
     - 左侧显示 UP 主、标题、展开简介、分区标签 (`tname`) 与底部可拖动进度条；右侧竖排：关注按钮+头像、点赞（双击屏幕也可点赞）、投币、收藏、评论（半屏抽屉复用 `VideoReplyPanel`）、分享、进入完整传统详情页 (`/videoV`)。
  4. **健壮回退策略**：当官方 `/x/v2/feed/index/story` 因区域、未登录或风控偶发空数据时，自动回退读取 App 推荐流中的高适配视频序列作为连续刷视频源，确保任何情况下都不会开屏报错。

---

### 5. 视频发布与稿件管理 + 信息编辑（Video Publish & Archive Edit）
- **APK 源码位置**：
  - UPOS 上传链：`src_classes14/vb2/{a,e,f,g,i}.java` & `com/bilibili/upos/videoupload/utils/UploadUtils.java`
  - 投稿前置/提交：`src_classes16/com/bilibili/upper/api/service/ArchiveApiService.java`, `src_classes13/com/bilibili/studio/centerplus/network/entity/{PreviewData,Type}.java`
  - 请求体 & 编辑：`src_classes15/com/bilibili/upper/contribute/up/entity/{RequestAdd,ResultAdd,ResultUploadCover}.java`, `src_classes14/com/bilibili/upper/module/archivetask/step/ArchiveSubmitStep.java`, `src_classes15/com/bilibili/upper/module/contribute/up/ui/Presenter.java`, `QueryArchiveResponse.java`
- **完整技术链路**：
  1. **上传前预检 (`/x/vupre/app/archive/pre/v2`)**：拉取两级分区列表 `typelist`、水印开关、简介字数规则、是否新 UP 主提示。
  2. **UPOS 4 步分片上传引擎 (`UposUploadService`)**：
     - Step 1 `PreUpload`：`GET https://member.bilibili.com/preupload`（AppSign 签名：`appkey, access_key, mid, r=upos, profile=ugcupos/bup, build, mobi_app, name, path, size, ts, sign`）-> 提取 `upos_uri` (`upos://<bucket>/<key>`), `biz_id`, `endpoint`, `endpoints`, `auth`, `chunk_size` (默认 4MB)。
     - Step 2 `InitUpload`：`POST https://{endpoint}/{bucket}/{key}?uploads&output=json`（Header `X-Upos-Auth: {auth}`）-> 获取 `upload_id`, `bucket`, `key`。
     - Step 3 `ChunkUpload`：按 `chunk_size` 读取本地文件字节流分片（支持单分片 1~N 序号、失败自动重试最多 10 次并每 2 次切换备用 CDN `endpoints`、支持 `CancelToken` 取消与实时速度/百分比进度回调）。
       `PUT https://{endpoint}/{bucket}/{key}?partNumber={index+1}&uploadId={upload_id}` (Header `X-Upos-Auth: {auth}`)
     - Step 4 `MergeChunks`：`POST https://{endpoint}/{bucket}/{key}?uploadId={upload_id}&profile=ugcupos/bup&from=1&biz_id={biz_id}&output=json` (Header `X-Upos-Auth: {auth}`)
     - 上传后文件名提取：从 `upos_uri` 提取 `filename`（去掉协议/bucket 与扩展名，符合 `UploadUtils.getFileNameFromUrl` 规范）。
  3. **封面上传 (`/x/vu/app/cover/up`)**：`MultipartFile` 表单字段名严格为 `"file"`，带上 `access_key` 与 `AppSign` 参数 -> 返回 `data.url`。支持用户从本地选图，或调用 `ffmpeg` 从待发布视频抽关键帧作默认封面！
  4. **投稿提交 (`/x/vu/app/add`) & 全量编辑 (`/x/vu/app/edit/full`)**：
     - `Content-Type: application/json; charset=UTF-8`
     - Query 参数带 `access_key` + `AppSign` 签名；
     - Body 包含：`title`、`tid`、`tag`（逗号分隔）、`desc`、`copyright` (1自制 / 2转载)、`source`（转载来源）、`no_reprint` (0/1)、`cover`、`dynamic`、`dtime`（定时发布 Unix 秒级时间戳，0 为立即发布）、`up_close_danmu`、`up_close_reply`、`up_selection_reply`、`videos: [{title, filename, desc, cid}]`；编辑模式额外提交 `aid`。
  5. **稿件管理 (`/manuscripts`)**：
     - 状态筛选（全部 / 已通过 / 进行中 / 未通过）+ 关键词搜索；
     - 支持点击视频预览播放、查看详细数据、进入信息编辑 (`/editVideo?aid=...`)、或删稿 (`/x/app/archive/delete` 支持短信验证提示或错误透传)。

---

## 三、第 1 轮自我反思补充结论（针对 App 功能）

1. **离线发布草稿箱与断点安全**：长视频分片上传途中若用户误返退，必须支持进度条展示、后台/通知提示及草稿保存（本地暂存标题/分区/标签/封面路径），避免填好的元数据丢失。
2. **多 P 视频与编辑兼容**：`/x/vupre/app/archive/view` 返回的是完整的 `videos` 列表。`EditVideoPage` 不仅支持改封面、标题、分区、标签、简介、粉丝动态、互动权限（关评论/关弹幕/精选评论），还要支持**修改单个分 P 的标题/排序或追加分 P 上传**，不破坏原有多 P 结构。
3. **无原生权限/未过审报错友好提示**：对于部分新号或受限 API（如删除稿件要求短信验证码 `sms_code`、部分转载需填来源），接口层应完整返回 B 站 `code` 与 `message` 给 UI 弹窗（甚至给 AI Agent 返回明确报错字段以便解释给用户）。
