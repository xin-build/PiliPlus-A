# Bilibili App 独占功能深度映射与移植清单（工坊 / 播客广场 / 空间装扮）

本文档基于 `F:\piliplus\新建文件夹\Bili-v8.9.0-x1.24.1@bb_show.apk` 的精确 Dex / JADX 反编译分析，记录原版 Android 客户端独占功能的 API 协议、类映射、DeepLink 路由与 **PiliPlus-A** 的去重对照及原生移植落地。

---

## 1. 严格查重矩阵（避免重复实现）

|原版 App 功能模块|原版实现类 / API / Scheme|PiliPlus-A 既有实现情况|本次处理结论|
|:---|:---|:---|:---|
|UP 主空间「小店」|`community-hub/small_shop/feed/tab/item`|已有 `MemberShop`（[lib/pages/member_shop/view.dart](../../lib/pages/member_shop/view.dart) + `MemberHttp.spaceShop`）|**不重复**（保留原实现）|
|UP 主空间「课堂 / 音频 / 漫画」|`/x/v2/space/archive/cheese` 等|已有 `MemberCheese`、`MemberAudio`、`MemberComic`| **不重复**|
|单曲 / 播放列表「听视频」播放页|`Listener/PlayURL`, `Playlist`, `ThumbUp`, `TripleLike`, `CoinAdd`|已有 `AudioPage`（[lib/pages/audio/view.dart](../../lib/pages/audio/view.dart)）与 `AudioGrpc` 5 个 RPC|**不重复**（补充发现广场与播单历史对接现有播放器）|
|收藏页基础 7 Tab|视频 / 追番 / 追剧 / 专栏 / 笔记 / 话题 / 课堂|已有 `FavTabType` 7 个枚举|**扩展新增第 8 Tab「工坊」**（无重复）|
|**「工坊 / 工房」集市广场与工坊收藏**|`MallHomeTabPageDiy*` / `MallWorkShopFragment` / `mall.bilibili.com`|完全缺失|**全新移植**（`/workshop` + `FavTabType.workshop`）|
|**「听视频 / 播客发现广场与播单」**|`MusicPodcastFindFragment` / `MusicPodcastHistoryFragment` / `Listener` gRPC 其余接口|Proto 定义已生成（[v1.pb.dart](../../lib/grpc/bilibili/app/listener/v1.pb.dart)），但 gRPC 与 UI 均未接入|**全新移植**（`/podcast` + 扩展 `AudioGrpc`）|
|**「空间装扮 / 个性装扮馆」**|`BiliSpaceApiService` `/x/v2/space/garb/*` + `GarbApiService`|仅空间头部读取背景图，无装扮列表、详情与穿戴/卸下交互|**全新移植**（`/spaceGarb` + `GarbHttp`）|
|App Exclusive Scheme (`mall` / `podcast` / `garb`)|`bilibili://mall/tab3/diy`, `bilibili://mall/favorite/workshop`, `bilibili://podcast*`, `bilibili://garb/*`|`PiliScheme.routePush` 均落入 `未知路径` toast|**完整补全路由映射**|

---

## 2. 模块一：B站「工坊 / 工房」（`Workshop` & `FavWorkshop`）

### 2.1 原版 APK 逆向映射

|维度|APK 源码位置 / 协议详情|
|:---|:---|
|集市导航 Tab 接口|`gm2.a#loadTabs` -> `POST https://mall.bilibili.com/community-hub/tab3_home/select_tab`|
|默认导航兜底数据|`MallHomeTabDataLocalSource` 内置 `navigateTabs`：`二次元`(`bilibili://mall/tab3/hyg`)、`逛一下`(`bilibili://mall/tab3/recommend`)、`数码发烧`(`bilibili://mall/tab3/diy`)、`绘画`(`bilibili://mall/tab3/draw`)|
|集市瀑布流卡片接口|`gm2.c#loadTabPage` / `loadTabPageFeeds` -> `POST https://mall.bilibili.com/community-hub/tab3_home/index`|
|集市请求体字段|`MallHomeTabDataRemoteSource` + `MallHomeTabPageDataRemoteSource` + `com.mall.data.page.home.data.plantseeds.remote.a`：JSON 包含 `ctime`、`deviceInfo` (`PLATFORM: 3`, `version_code`)、`refresh` (`2` 首次 / `1` 加载更多)、`brush` (递增页序)、`source`、`subSource`|
|集市响应 Bean|`MallHomeTabVOBean` (`navigateTabs`, `selectedIndex`, `requestId`)；`MallHomePageVOBean` (`navigates`, `cards` -> `MallHomePageFeedsBean` 含 `title`, `cover`, `cardUrl`, `cardType`, `netPrice`, `gfUpInfoVO` -> `MallHomePageFeedsPaintingUpInfoVO`, `userInfo` -> `MallHomePageFeedsUserInfoBean`, `belowLabels`, `topLeftLabels`, `goodsItems`, `salesDesc`, `publishTimeDesc`)|
|工坊收藏列表接口|`MallWorkShopGoodApiService#loadGoodCollect` -> `POST https://mall.bilibili.com/mall-up-search/items/fav/itemsList/na` (`CollectGoodLoadBean`: `pageNum`, `pageSize`, `network`)|
|工坊取消收藏接口|`MallWorkShopGoodApiService#cancelGoodCollect` -> `POST https://mall.bilibili.com/mall-up-search/items/fav/set` (`MallWorkShopCollectCancelBean`: `favType = "2"`, `itemsId`)|
|工坊收藏响应 Bean|`MallWorkShopGoodsVO` (`hasNextPage`, `total`, `shopSquare` -> `"逛一逛工房集市"`, `list` -> `MallWorkShopGoodBean`: `itemsId`, `name`, `imgList`, `priceStr`, `priceSymbol`, `itemsDetailJumpUrl`, `shopInfo`, `itemsTag.cateTagList`, `isShow`)|
|Mall 请求拦截签名|`com.mall.data.common.k`：附带 `access_key`、`mVersion`、`mallVersion`、`build` 及 `AppSign.appSign`|
|DeepLink Schemes|`bilibili://mall/favorite/workshop`、`bilibili://mall/tab3/diy`、`bilibili://mall/tab3/draw`、`bilibili://mall/tab3/hyg`、`bilibili://mall/tab3/recommend`、`bilibili://mall/web?url=...`|

### 2.2 PiliPlus-A 移植实现

- 数据模型：[lib/models_new/workshop/workshop_good.dart](../../lib/models_new/workshop/workshop_good.dart)、[lib/models_new/workshop/workshop_square.dart](../../lib/models_new/workshop/workshop_square.dart)（复用既有 `NetPrice` / `BelowLabel` / `Cover` 类型体系）。
- 接口封装：[lib/http/workshop.dart](../../lib/http/workshop.dart)（`WorkshopHttp`）及 [lib/http/api.dart](../../lib/http/api.dart)。
- 收藏 Tab 页：[lib/models/common/fav_type.dart](../../lib/models/common/fav_type.dart) 新增 `FavTabType.workshop`；[lib/pages/fav/workshop/](../../lib/pages/fav/workshop/view.dart) 实现工坊收藏列表、商品标签与价格展示、取消收藏、「逛一逛工房集市」横幅。
- 集市瀑布流广场：[lib/pages/workshop/](../../lib/pages/workshop/view.dart)（路由 `/workshop`），支持顶部导航切换、二级子标签筛选（`navigates`）、画师/UP 卡片关联跳转主页、商品/帖子卡片点击跳对应详情或 WebView。

---

## 3. 模块二：App「听视频 / 播客广场与播单」（`PodcastSquare`）

### 3.1 原版 APK 逆向映射

|维度|APK / Protobuf 位置|
|:---|:---|
|每日精选推荐流|`MusicMossApiService#l` -> `/bilibili.app.listener.v1.Listener/PickFeed` (`PickFeedReq` -> `PickFeedResp` -> `PickCard` -> `PkcmHeader` + `PkcmArchive` + `PkcmCenterButton`)|
|精选卡详情|`MusicMossApiService#k` -> `/bilibili.app.listener.v1.Listener/PickCardDetail` (`PickCardDetailReq` -> `PickCardDetailResp`)|
|随心听推荐队列|`MusicMossApiService#n` -> `/bilibili.app.listener.v1.Listener/RcmdPlaylist` (`RcmdPlaylistReq(from: INDEX_ENTRY/UP_ARCHIVE/ARCHIVE_VIEW, needHistory, needTopCards)` -> `RcmdPlaylistResp` 含 `DetailItem` 与 `TopCard`)|
|听视频历史|`MusicMossApiService#j` / `#q` -> `/bilibili.app.listener.v1.Listener/PlayHistory` & `PlayHistoryAdd` & `PlayHistoryDel`|
|音频收藏夹与播单|`MusicMossApiService#e` / `#g` / `#i` -> `/bilibili.app.listener.v1.Listener/FavFolderList`、`FavFolderDetail`、`MainFavMusicMenuList`、`Medialist`|
|DeepLink Schemes|`bilibili://podcast`、`bilibili://podcast/playlist`、`bilibili://podcast/legacy`、`bilibili://podcast/card/transfer`|

### 3.2 PiliPlus-A 移植实现

- gRPC 扩展：[lib/grpc/url.dart](../../lib/grpc/url.dart) 与 [lib/grpc/audio.dart](../../lib/grpc/audio.dart) 补全 `pickFeed`、`pickCardDetail`、`rcmdPlaylist`、`playHistory`、`playHistoryAdd`、`playHistoryDel`、`favFolderList`、`favFolderDetail`、`mainFavMusicMenuList`、`medialist`。
- 播客广场页面：[lib/pages/podcast/](../../lib/pages/podcast/view.dart)（路由 `/podcast`），内置「每日精选」「随心听」「收听与播单」3 个标签页；点击任意卡片直接通过既有 `AudioPage.toAudioPage(...)` 启动连续听视频播放，无重复播放器逻辑。
- 页面入口：`AudioPage` 顶栏新增「播客广场」入口按钮，`MinePage` 快捷入口直达。

---

## 4. 模块三：App「空间装扮 / 个性装扮换装」（`SpaceGarb`）

### 4.1 原版 APK 逆向映射

|维度|APK 源码位置 / 接口|
|:---|:---|
|空间装扮列表|`BiliSpaceApiService#getGarbList` -> `GET https://app.bilibili.com/x/v2/space/garb/list` (`access_key`, `vmid`, `ps`, `pn`) -> `BiliSpaceHeader.GarbList`|
|空间装扮详情|`BiliSpaceApiService#getGarbDetail` -> `GET https://app.bilibili.com/x/v2/space/garb/detail` (`access_key`, `vmid`, `garb_id`, `image_id`) -> `BiliSpaceHeader.GarbDetail`|
|穿戴空间装扮|`BiliSpaceApiService#fansWallBgDress` -> `POST https://app.bilibili.com/x/v2/space/garb/dress` (`access_key`, `garb_id`, `image_id`)|
|卸下空间装扮|`BiliSpaceApiService#fansWallBgTakeOff` -> `POST https://app.bilibili.com/x/v2/space/garb/take_off` (`access_key`)|
|当前应用皮肤主题|`GarbApiService#fetchGarb` -> `GET https://app.bilibili.com/x/resource/show/skin` (`access_key`, `is_free_theme`)|
|DeepLink Scheme|`bilibili://garb/collection-hall/{vmid}`|

### 4.2 PiliPlus-A 移植实现

- 数据模型：[lib/models_new/space_garb/garb.dart](../../lib/models_new/space_garb/garb.dart)。
- 接口封装：[lib/http/garb.dart](../../lib/http/garb.dart)（`GarbHttp`）及 [lib/http/api.dart](../../lib/http/api.dart)。
- 装扮馆页面：[lib/pages/space_garb/](../../lib/pages/space_garb/view.dart)（路由 `/spaceGarb`）：展示UP主/本人拥有的空间头图与装扮套装、粉丝编号、多图预览（点击大图浏览），本人空间支持一键「穿戴」或「卸下」空间装扮。
- 页面入口：`MemberPage` 更多菜单新增「空间装扮」，`MinePage` 与 `AppScheme`（`bilibili://garb/collection-hall/{mid}`）直达。
