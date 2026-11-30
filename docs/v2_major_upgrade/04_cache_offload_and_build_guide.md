# 04. C 盘减负与项目本地缓存构建指南

> 背景检查结果：  
> - `C:` 剩余可用空间 `31.43 GB`（原有 `Local\Pub` 占 `1.55 GB`、`Local\Temp` 占 `3.65 GB`）  
> - `F:` 剩余可用空间 `112.61 GB`，`.gitignore` 已忽略 `.cache/` 与 `third_party/`。

---

## 一、全量缓存迁移至 `F:\piliplus\.cache\`

本次已规划并在 `.gitignore` 屏蔽以下项目内隔离缓存根目录：
- `F:\piliplus\.cache\pub_cache` -> 替代 `C:\Users\Administrator\AppData\Local\Pub\Cache` (`PUB_CACHE`)
- `F:\piliplus\.cache\tmp` -> 替代系统 `%TEMP%` / `%TMP%`（供 `dart` / `flutter` / `gradle` 编译临时文件使用）
- `F:\piliplus\.cache\gradle` -> 替代 `C:\Users\...\.gradle` (`GRADLE_USER_HOME`)
- `F:\piliplus\.cache\apk_decompile` -> 原版 APK 反编译输出（已集中于 F 盘）
- `F:\piliplus\.cache\agent_video` -> AI Agent 抽帧与视频分析临时缓存（支持定期/手动清理）

---

## 二、已落地的环境脚本 `tool/env_f_cache.ps1`

项目内已创建可直接 source 的 PowerShell 脚本 [env_f_cache.ps1](file:///F:/piliplus/tool/env_f_cache.ps1)：
```powershell
$root = Split-Path -Parent $PSScriptRoot
$cache = Join-Path $root ".cache"
$env:PUB_CACHE = Join-Path $cache "pub_cache"
$env:PUB_HOSTED_URL = "https://pub.flutter-io.cn"
$env:TEMP = Join-Path $cache "tmp"
$env:TMP = Join-Path $cache "tmp"
$env:GRADLE_USER_HOME = Join-Path $cache "gradle"
```
> 注意：`pubspec.lock` 与带局部适配补丁的 `material_ui-1.11.1` 依赖位于 `pub.flutter-io.cn` 镜像缓存下，保留 `PUB_HOSTED_URL="https://pub.flutter-io.cn"` 可确保 `flutter pub get --offline` 零冲突直接复用本地 F 盘缓存与已编译的 `cnativeapi` 原生钩子产物。

用法示例：
```powershell
. F:\piliplus\tool\env_f_cache.ps1
flutter pub get --offline
dart analyze lib test\ai_agent_engine_test.dart test\v2_creator_story_notice_test.dart
flutter test --no-pub -j 1 -r expanded test\ai_agent_engine_test.dart test\v2_creator_story_notice_test.dart test\apk_features_test.dart test\app_exclusive_features_test.dart test\settings_pref_test.dart
flutter build windows --release
```

---

## 三、第 3 轮自我反思补充：避免 Pub 重复下载爆盘与测试提速

1. **一次性把 C 盘既有 Pub 缓存硬链或拷贝到 F 盘（可选迁移，零重下）**：  
   因为 `pubspec.yaml` 中带有 Git 依赖的定制 `media_kit` 与上百个三方包，重新从外网全量拉取耗时极长。将现有 `Local\Pub\Cache` 复制到 `F:\piliplus\.cache\pub_cache` 后设定 `$env:PUB_CACHE = "F:\piliplus\.cache\pub_cache"` 并运行 `flutter pub get --offline` 或在线增量解析，`.dart_tool\package_config.json` 即刻全部指向 `F:\piliplus\.cache\pub_cache`，既秒速完成又永久停止继续在 C 盘生长，后续甚至可安全清理 `C:\Users\Administrator\AppData\Local\Pub\Cache`。
2. **不新增多余臃肿第三方库**：  
   经核对 `pubspec.yaml`，现有依赖已完全满足本次绝大多数升级：
   - 图表：`fl_chart` 已内置（用于创作者数据总览/视频互动率图表）；
   - 网络与 SSE/流：`dio` + `dart:io HttpClient` 已足够实现 OpenAI/Anthropic/Gemini SSE 流与 MCP HTTP/SSE（无须引新包导致 Windows 编译变慢）；
   - 子进程与系统：`dart:io Process` 完美驱动 `ffmpeg` / `ffprobe` / `agy acp --stdio` / Stdio MCP；
   - 文件/图片选择与本地持久化：`file_picker`、`image_picker`、`hive_ce`、`flutter_inappwebview` 均已就位！
   -> 实现 **0 新增三方 Pub 依赖**，彻底消除依赖冲突与 C 盘额外膨胀风险！
3. **测试验收闭环标准**：
   - `dart analyze lib test` 零错误、无阻断 lint；
   - 完整单元测试 + Widget 测试覆盖：分区解析与跳转、数据中心 & 详细数据统计计算、消息轮询增量检测与快捷回复参数构造、短视频 Story 模型与一键切换状态保留、UPOS 上传签名与分片逻辑 + Publish/Edit 序列化、AI Agent 错误分类器/多备用 Failover/冷却器/LRU Key 轮换/上下文阈值压缩/Tool-Pair 对齐/`VideoInspector` 采样参数计算/MCP JSON-RPC 编解码/Burst Worker 分片不撞车/Autonomous 防重复与速率锁；
   - 在非入库临时运行脚本中使用用户提供的实测端点探测连通性与工具调用/Failover 真实响应，最后删除临时带秘钥环境确保源码库 100% 干净。
