# Bilibili APK 深度逆向与功能映射分析 (`Bili-v8.9.0-x1.24.1@bb_show.apk`)

本目录记录了对 `F:\piliplus\新建文件夹\Bili-v8.9.0-x1.24.1@bb_show.apk` 的完整静态反编译分析结果，包括官方原版客户端（v8.9.0）与集成模块 **BiliRoamingX（哔哩漫游X v1.24.1）** 的功能清单、配置键名、核心实现类/方法映射，以及与当前 **PiliPlus-A（v2.2.2+36）** 的逐项查重与缺失功能评估。

## 1. APK 基础信息

| 属性 | 值 |
| :--- | :--- |
| APK 文件 | `F:\piliplus\新建文件夹\Bili-v8.9.0-x1.24.1@bb_show.apk` |
| 官方包名 / 版本 | `tv.danmaku.bili` · Bilibili Android `v8.9.0` (`versionCode=8090300`) |
| 注入框架与模块 | LSPatch (`libbiliroamingx.so`) + `app.revanced.bilibili.*` (BiliRoamingX v1.24.1) |
| DEX 结构 | 共 36 个 DEX 文件（其中 `classes29.dex`、`classes30.dex`、`classes31.dex`、`classes34.dex` 完整包含全部 `app.revanced.*` 及偏好/番剧/评论/空间/播放器业务模块） |
|  Manifest 组件统计 | `Activities`: 618 · `Services`: 65 · `Receivers`: 25 · `Providers`: 53 |
| 资源统计 | 18,988 条字符串资源 · 164 条数组资源 · 115 个 `res/xml/*.xml` 配置 · 297 个 `assets/` 资源文件 |

## 2. 文档索引

1. **[01_official_v8_9_0_features.md](./01_official_v8_9_0_features.md)**  
   官方客户端 v8.9.0 模块架构、主要 Activity / DeepLink 路由、`res/xml/` 全量设置树及其对应的 `com.bilibili.*` / `tv.danmaku.bili.*` 实现类与关键方法。
2. **[02_biliroamingx_v1_24_1_patches.md](./02_biliroamingx_v1_24_1_patches.md)**  
   BiliRoamingX v1.24.1 全量设置 XML、248 个 `kofua.Q9` 持久化键值映射、以及全量 Hook 补丁（`MossPatch`、`JSONPatch`、`PegasusPatch`、`SubtitlePatch`、`SubtitleImportSavePatch`、`CopyEnhancePatch`、`PlaybackSpeedPatch`、`SponsorBlockPatch`、`NumberFormatPatch`、`LiveRoomPatch` 等）的类、方法与拦截点详单。
3. **[03_piliplus_gap_analysis.md](./03_piliplus_gap_analysis.md)**  
   PiliPlus-A 与 APK 功能逐项比对矩阵（明确区分 `已有` / `部分实现` / `缺失`），严格避免重复造轮子，并列出本次补充实现的非重复功能与对应落盘模块。
4. **[04_app_exclusive_ports.md](./04_app_exclusive_ports.md)**  
   Bilibili 原版 App 独占功能（**工坊集市与工坊收藏**、**听视频/播客广场与播单**、**空间装扮/换装馆** 及对应 App Scheme 路由）的完整逆向接口详单与 PiliPlus-A 移植说明。
