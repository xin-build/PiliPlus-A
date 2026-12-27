# PiliPlus-A 多平台构建与发布指南

本项目为 **PiliPlus-A**（哔哩哔哩第三方 Flutter 客户端），包名与应用标识已全面独立，支持与原版 PiliPlus 以及官方哔哩哔哩客户端在同一设备上**完全共存安装**。

---

## 目录

- [一、环境准备](#一环境准备)
- [二、克隆与初始化](#二克隆与初始化)
- [三、本地多平台编译指南](#三本地多平台编译指南)
  - [1. Android 版本编译](#1-android-版本编译)
  - [2. Windows 桌面版编译](#2-windows-桌面版编译)
  - [3. Linux 桌面版编译](#3-linux-桌面版编译)
  - [4. macOS 桌面版编译](#4-macos-桌面版编译)
  - [5. iOS 移动端编译](#5-ios-移动端编译)
- [四、GitHub Actions 自动化编译与发布 Releases](#四github-actions-自动化编译与发布-releases)
  - [1. 推送 `main` 分支触发测试编译](#1-推送-main-分支触发测试编译仅-artifacts不发-releases)
  - [2. 自动打标签发布正式版本](#2-自动打标签发布正式版本)
  - [3. 手动在 GitHub 触发构建](#3-手动在-github-触发构建)
  - [4. GitHub Actions 失败构建记录排查与清理](#4-github-actions-失败构建记录排查与清理)
- [五、共存特性与标识说明](#五共存特性与标识说明)
- [六、常见问题与注意事项](#六常见问题与注意事项)

---

## 一、环境准备

构建各平台前请确保安装好以下基础依赖：

| 工具 / SDK | 建议版本 | 适用平台 |
| :--- | :--- | :--- |
| **Flutter SDK** | **3.47.7 (Stable)** | 全平台通用 |
| **Dart SDK** | 3.13.0+ (内置于 Flutter) | 全平台通用 |
| **PowerShell** | 7.0+ (pwsh) 或 Windows PowerShell 5.1 | 执行 build.ps1 / patch.ps1 脚本 |
| **JDK (Java)** | 17 (推荐 Zulu JDK 或 Temurin) | Android |
| **Android SDK / NDK** | compileSdk 37, **AGP 9.1.0**, targetSdk 28 (含 `ExpiredTargetSdkVersion` lint 豁免), NDK 26+ | Android |
| **Visual Studio** | 2022 (勾选「使用 C++ 的桌面开发」) | Windows |
| **Inno Setup** | 6.x (安装并在 Languages 放入中文文件) | Windows 安装包打包 |
| **fastforge** | 最新版 (`dart pub global activate fastforge`) | Windows 打包向导 |
| **Xcode** | 15.0+ | macOS / iOS |
| **GTK / CMake / Ninja** | `libgtk-3-dev`, `libmpv-dev`, `webkit2gtk-4.1` | Linux |

---

## 二、克隆与初始化

1. **克隆源码仓库**：
   ```bash
   git clone https://github.com/xin-build/PiliPlus-A.git
   cd PiliPlus-A
   ```

2. **拉取依赖包**：
   ```bash
   flutter pub get
   ```

3. **生成版本元数据**：
   项目内置了自动化版本解析脚本，编译前需执行一次生成 `pili_release.json`：
   ```powershell
   # Windows PowerShell 或 Linux/macOS pwsh
   pwsh lib/scripts/build.ps1
   # 若为 Android 则指定平台参数：
   pwsh lib/scripts/build.ps1 android
   ```

4. **Windows 本地开发盘符与缓存隔离（可选，C 盘空间受限时推荐）**：
   ```powershell
   # 将 PUB_CACHE / GRADLE_USER_HOME / TEMP 定向至项目目录 .cache/，并配置国内 Pub 镜像
   . .\tool\env_f_cache.ps1
   ```

---

## 三、本地多平台编译指南

### 1. Android 版本编译

支持生成主流 64 位、32 位及 x86 平板模拟器专用的独立 APK：

```bash
# 1. 执行补丁脚本（可选）：
pwsh lib/scripts/patch.ps1 android

# 2. 分架构编译 Release APK
flutter build apk --release --split-per-abi --dart-define-from-file=pili_release.json --no-pub
```
构建产物路径：`build/app/outputs/flutter-apk/app-*-release.apk`

> **Android `targetSdk = 28` 与 AGP 9.1.0 Lint 说明**：
> 本项目为了在不依赖 Root 的 Android 10–16 设备上继续允许从 `app_data_file` 目录通过 `execve()` 运行 PRoot / Mihomo / Sing-box 等静态可执行二进制，`android/app/build.gradle.kts` 将 `targetSdk` 刻意固定为 `28`，并在 `android.lint` 中关闭了 `ExpiredTargetSdkVersion` 与 `OldTargetApi` 的致命拦截（`checkReleaseBuilds = false` / `abortOnError = false`），同时保证所有自定义 Kotlin 桥接代码兼容 `minSdk`（避免高版本 Java 8 Map API 在低版本报错）。请勿随意删改此配置或盲目升至 30+，否则 `lintVitalAnalyzeRelease` 或非 Root 容器执行将失败。

---

### 2. Windows 桌面版编译

#### 方式 A：生成安装包 (.exe) 与便携包 (.zip)
```powershell
# 1. 全局激活 fastforge
dart pub global activate fastforge

# 2. 应用 Windows 补丁
pwsh lib/scripts/patch.ps1 windows

# 3. 使用 fastforge 编译打包
fastforge package --platform windows --targets exe --flutter-build-args="dart-define-from-file=pili_release.json,no-pub" --skip-clean
```
构建完成后：
- 安装包位于：`dist/` 目录下
- 二进制绿色目录位于：`build/windows/x64/runner/Release/`

#### 方式 B：仅生成独立可执行程序
```powershell
# 推荐：切换 UTF-8 与英文编译器输出，避免中文 MSVC/MSBuild 日志触发 Dart native assets hook 解码异常
chcp 65001 | Out-Null
$env:VSLANG = '1033'
$env:DOTNET_CLI_UI_LANGUAGE = 'en'
[Console]::OutputEncoding = [System.Text.UTF8Encoding]::new($false)

# 可选：启用项目盘符本地缓存隔离
. .\tool\env_f_cache.ps1

flutter build windows --release --dart-define-from-file=pili_release.json --no-pub
```

> **Windows 本地构建常见排查**：
> - **`FormatException: Missing extension byte`（`cnativeapi` native hook）**：说明 MSBuild/MSVC 输出了 GBK 中文日志，设置上方 `chcp 65001` 与 `$env:VSLANG = '1033'` 即可解决。
> - **`Could not start thread DartWorker: 22` 或链接期报空 `.obj` 错误**：通常是系统虚拟内存提交空间不足导致编译中断，释放内存后清理 `0` 字节 `.obj` 文件并重跑即可。
> - **低内存环境运行测试 OOM**：使用 `flutter test --no-pub --concurrency=1 <test_file>` 串行执行测试。

---

### 3. Linux 桌面版编译

支持在 Ubuntu / Debian / Fedora 等环境下编译：

1. **安装底层依赖（Ubuntu / Debian 为例）**：
   ```bash
   sudo apt-get update
   sudo apt-get install -y clang cmake ninja-build pkg-config libgtk-3-dev \
       libayatana-appindicator3-dev webkit2gtk-4.1 libasound2-dev libmpv-dev rpm
   ```

2. **编译与打包**：
   ```bash
   # 应用 Linux 优化补丁
   pwsh lib/scripts/patch.ps1 Linux

   # 编译二进制
   flutter build linux --release --dart-define-from-file=pili_release.json --no-pub

   # 制作 tar.gz 归档包
   tar -zcvf PiliPlus-A_linux_amd64.tar.gz -C build/linux/x64/release/bundle .
   ```

---

### 4. macOS 桌面版编译

须在 Apple macOS 设备或 macOS 虚拟机/CI 环境下运行：

```bash
# 1. 编译 Mac 原生应用
flutter build macos --release --dart-define-from-file=pili_release.json --no-pub

# 2. 使用 create-dmg 或 hdiutil 生成 DMG 磁盘镜像
hdiutil create -volname "PiliPlus-A" -srcfolder "build/macos/Build/Products/Release/PiliPlus-A.app" -ov -format UDZO "PiliPlus-A_macos.dmg"

# 3. 生成 ZIP 压缩包
ditto -c -k --sequesterRsrc --keepParent "build/macos/Build/Products/Release/PiliPlus-A.app" "PiliPlus-A_macos.zip"
```

---

### 5. iOS 移动端编译

无需开发者付费证书即可生成支持 TrollStore、AltStore、Sideloadly 侧载的 `.ipa`：

```bash
# 1. 编译无证书 iOS 项目
flutter build ios --release --no-codesign --dart-define-from-file=pili_release.json --no-pub

# 2. 组装标准 Payload 目录并压缩成 IPA
rm -rf Payload && mkdir -p Payload
cp -r build/ios/iphoneos/Runner.app Payload/
find Payload/Runner.app/Frameworks -type d -name "*.framework" -exec codesign --force --sign - --preserve-metadata=identifier,entitlements {} \; || true
zip -r9 PiliPlus-A_ios.ipa Payload
```

---

## 四、GitHub Actions 自动化编译与发布 Releases

本仓库配置了全自动化的持续集成与持续发布（CI/CD）工作流，区分 **测试构建（仅产物，不发 Release）** 与 **正式标签发布（关联 Release）**。

### 1. 推送 `main` 分支触发测试编译（仅 Artifacts，不发 Releases）

在测试阶段如需云端全平台编译验证，只需提交代码并推送到 `main` 分支：

```bash
git push origin main
```

- `.github/workflows/` 中的 `build.yml`、`win_x64.yml`、`linux_x64.yml`、`mac.yml`、`ios.yml` 均配置了标签门槛（仅当 `refs/tags/...` 或手动填写 `tag` 时才执行 `softprops/action-gh-release@v2`）。
- 推送到 `main` 会触发全平台编译，并将安装包上传至对应运行记录的 **GitHub Actions Artifacts**，**绝不会创建或污染正式 Releases 页面**。

### 2. 自动打标签发布正式版本（含自动写入 Release 更新日志）

在发版前请同步更新仓库根目录的 **[RELEASE_NOTES.md](./RELEASE_NOTES.md)**（本次发布摘要）、**[CHANGELOG.md](./CHANGELOG.md)**（历史归档）以及 `pubspec.yaml` 的 `version:`（递增构建号）。确认可以正式对外发布后，推送符合规范的版本标签（如 `v2.2.1.2`、`release-2.2.1.2`），CI 会自动触发并在编译成功后将全平台安装包与 `RELEASE_NOTES.md` 正文一并关联写入该 GitHub Release（供 Releases 页面与应用内更新检测弹窗直接阅读）：

```bash
# 创建版本标签
git tag v2.2.1.2

# 推送标签至 GitHub 仓库
git push origin v2.2.1.2
```

GitHub Actions 将自动执行：
- 编译 Android (arm64-v8a / armeabi-v7a / x86_64)
- 编译 Windows (Setup.exe / Portable.zip)
- 编译 macOS (DMG / ZIP)
- 编译 iOS (IPA)
- 编译 Linux (Deb / Rpm / AppImage / Tar.gz)
- 通过 `softprops/action-gh-release@v2`（`body_path: RELEASE_NOTES.md`）仅在标签触发时自动创建并更新对应 Release 及更新内容。

### 3. 手动在 GitHub 触发构建

1. 进入仓库页面：**Actions** -> **Build**
2. 点击 **Run workflow**
3. 选择分支（`main` 或 `master`）
4. 仅需测试编译时将 `tag` 留空即可（只产 Artifacts 不发 Release）；若要发布才填入标签名，勾选目标平台点击运行。

### 4. GitHub Actions 失败构建记录排查与清理

若某次测试构建在云端失败并希望清理失败记录，可在本地登录 GitHub CLI (`gh auth login`) 后批量删除失败运行（切勿将凭据写入代码仓库）：

```powershell
# 查看最近 20 条失败的 Workflow Run ID
gh run list --repo xin-build/PiliPlus-A --status failure --limit 20

# 批量清理失败的运行记录
gh run list --repo xin-build/PiliPlus-A --status failure --limit 50 --json databaseId --jq ".[].databaseId" |
  ForEach-Object { gh run delete $_ --repo xin-build/PiliPlus-A }
```

> 若本地未安装 `gh` CLI 或无 GitHub API 写权限 Token（删除操作需要 `actions:write` 权限），也可直接在仓库网页 **Actions** 列表中筛选 `is:failure`，点击对应运行右上角 **`...` → Delete workflow run** 清理。

---

## 五、共存特性与标识说明

为了避免与原版 PiliPlus 发生覆盖或冲突，本项目各平台已完成下列隔离：

| 平台 | 属性 | 原版 PiliPlus | **本项目 PiliPlus-A** |
| :--- | :--- | :--- | :--- |
| **Android** | ApplicationId | `com.example.piliplus` | **`com.example.piliplus.a`** |
| **Android** | App Name | `PiliPlus` | **`PiliPlus-A`** |
| **Android** | Documents Provider | `.MTDataFilesProvider` | **`${applicationId}.MTDataFilesProvider`** |
| **Windows** | Inno Setup AppId | `5ef970f9-...-b226` | **`c7a42e18-...-d8a1`** |
| **Windows** | 默认安装路径 | `Program Files\PiliPlus` | **`Program Files\PiliPlus-A`** |
| **Windows** | 窗口互斥标识 | `piliplus` | **`PiliPlus-A`** (可双开运行) |
| **macOS** | Bundle Identifier | `com.example.piliplus` | **`com.example.piliplus.a`** |
| **macOS** | App Bundle Name | `PiliPlus.app` | **`PiliPlus-A.app`** |
| **iOS** | Bundle Identifier | `com.example.piliplus` | **`com.example.piliplus.a`** |
| **iOS** | Display Name | `PiliPlus` | **`PiliPlus-A`** |
| **Linux** | Application ID | `com.example.piliplus` | **`com.example.piliplus.a`** |
| **Linux** | Desktop 文件 | `PiliPlus` | **`PiliPlus-A`** |

---

## 六、常见问题与注意事项

1. **`flutter-action` 与原生容器 / 代理环境依赖**：
   - `.github/workflows/` 中统一固定使用 `flutter-version: 3.47.7`，需与 `pubspec.yaml` 中 `environment` SDK/Flutter 下限保持兼容。
   - 虚拟 Debian 容器内的 Antigravity CLI (`agy`) 通过官方原生安装器 `https://antigravity.google/cli/install.sh`（及直连 Manifest 回退）安装至 `/usr/local/bin/agy`，并自动写入 `/etc/profile`、`/root/.profile`、`/root/.bashrc` 持久化全局 `PATH`，不再依赖已下线的 `npm @google/antigravity`；Windows WSL 支持创建时指定或迁移 `ext4.vhdx` 存储目录。
2. **`pubspec.yaml` 版本规范、构建注入与防误报更新检测**：
   - `pubspec.yaml` 中的 `version:` 字段受 Dart 包管理器严格约束，必须保持标准三段式 SemVer 格式（如当前 `2.2.2+54`），切勿使用非标准四段式（如 `2.2.1.2+51`）。
   - `lib/scripts/build.ps1` 在显式标签触发时提取 `$env:tag` / `$env:GITHUB_REF_NAME` / 精确 Git 标签；在 `main` 分支测试构建时还会自动回查前缀相匹配的四段式祖先标签（`git describe --tags --abbrev=0 HEAD`），将其版本名与单调递增构建号注入 `pili_release.json`、`BuildConfig` 与多端打包参数。
   - 应用内更新器 `Update.isSameOrNewer`（`lib/utils/update.dart`）结合 SemVer 比较与单调递增 `buildCode`（`versionCode`），确保三段式 `pubspec.yaml` 构建（如 `2.2.1+51`）与四段式热修复标签（如 `v2.2.1.2+51`）对比时不产生错误更新提示。
3. **`patch.ps1`、`cupertino_ui` 与 Flutter 3.47.7 补丁兼容性**：
   - 执行 patch 之前必须先执行 `flutter pub get`，确保缓存中有相关组件包；新版 `lib/scripts/patch.ps1` 会在重打补丁前自动清理缓存中的 `material_ui-*` 与 `cupertino_ui-*` 并重新拉取，避免重复应用冲突。
   - 若上游更新了 `lib/scripts/double_tap_gesture.patch` 等 Flutter 框架补丁，须先在本地干净的 `3.47.7` 框架目录校验 `git apply --check`，避免 CI 的 `continue-on-error: true` 跳过补丁后引发编译错误。
   - **CI `material_ui 1.14.0+` 符号冲突**：本地镜像若锁定 `material_ui 1.11.1`，而云端 `pub.dev` 自动解析至 `1.14.0+` 时会新增导出 `LoadingIndicator`；自定义 `image_viewer/loading_indicator.dart` 须保持别名导入（`as img_loading`），兼容全部 `material_ui` 版本。
   - 上游针对 Flutter `3.50` 的补丁（如 Linux `libgcc_s` 链接顺序调整）在当前固定的 `3.47.7` 构建链下无需强行迁入，待整体升级 Flutter 版本时一并评估。
   - **Linux RPM 调试包覆盖修复与 Apple Runner 对齐**：`linux_x64.yml` 在 RPM spec 中设置 `%define debug_package %{nil}` 并显式排除 `*-debuginfo-*` / `*-debugsource-*`，防止 `find` 将空 `debuginfo` RPM 覆盖为主安装包；`ios.yml` 与 `mac.yml` 统一固定为 `macos-26` 以规避 `macos-latest` 偶发容量超时。
4. **Android 统一发布签名规范（永久一致保障）**：
   - 为避免云端 GitHub Actions 每次构建随机生成不同证书导致用户无法覆盖安装的问题，本项目自 `v2.1.6.2`（`a3c518d86`）起**已永久内置统一的 Release 签名密钥库**：`android/app/piliplus_release.jks`。
   - **签名信息与证书指纹**：
     - **密钥库路径**：`android/app/piliplus_release.jks`
     - **密钥别名 (Alias)**：`piliplus`
     - **密钥密码 (Store / Key Password)**：`piliplus`
     - **证书有效期**：100 年（至 2126 年）
     - **证书所有者**：`CN=PiliPlus-A Release, OU=PiliPlus, O=PiliPlus-A, L=Beijing, ST=Beijing, C=CN`
     - **SHA-256 指纹**：`93:B9:1A:A2:0D:CA:8E:A0:B0:EC:B0:85:4E:AA:6F:15:D9:08:77:D2:8A:67:51:B1:D2:A5:4A:40:7D:B1:E5:D5`
   - **平滑覆盖更新机制**：
     - 无论是 GitHub Actions 自动化编译还是本地构建，一律强制使用此固定发布密钥进行 V1 + V2 签名并在 CI 构建后校验 SHA-256 指纹。
     - **从 `v2.1.6.2`、`v2.1.6.3` 起，后续所有版本（含 `v2.2.1.1`、`v2.2.1.2`、`v2.2.2`）签名永久 100% 绝对一致**，支持直接覆盖升级；仅更早期（`v2.1.3`～`v2.1.6.1`，引入固定密钥库前由 CI 临时生成的测试签名）需卸载重装一次以完成证书切换。
   - **私有签名覆盖**：
     - 若需使用个人的独立私有签名，在 `android/key.properties` 中填入对应证书路径与密码即可，构建系统将自动优先采用私有密钥。
