<div align="center">
  <img src="assets/images/logo/logo.png" width="128" height="128" alt="PiliPlus-A Logo" />
  <h1>PiliPlus-A</h1>
  <p>An enhanced cross-platform third-party Bilibili client built with Flutter (Android / Windows / Linux / macOS / iOS)</p>

  <p>
    <a href="https://github.com/xin-build/PiliPlus-A/releases">
      <img src="https://img.shields.io/github/v/release/xin-build/PiliPlus-A?style=flat-square&logo=github" alt="Latest Release" />
    </a>
    <a href="https://github.com/xin-build/PiliPlus-A/actions">
      <img src="https://img.shields.io/github/actions/workflow/status/xin-build/PiliPlus-A/build.yml?style=flat-square&logo=githubactions&label=CI%20Build" alt="Build Status" />
    </a>
    <img src="https://img.shields.io/badge/Flutter-%3E%3D3.47.7-02569B?style=flat-square&logo=flutter" alt="Flutter 3.47.7+" />
    <img src="https://img.shields.io/badge/Dart-%3E%3D3.13.0-0175C2?style=flat-square&logo=dart" alt="Dart 3.13.0+" />
    <a href="https://github.com/xin-build/PiliPlus-A/blob/main/LICENSE">
      <img src="https://img.shields.io/github/license/xin-build/PiliPlus-A?style=flat-square" alt="License" />
    </a>
  </p>

  <p>
    <a href="./README.md">简体中文</a> | <strong>English</strong> | <a href="./BUILD.md">Build &amp; Release Guide</a> | <a href="./CHANGELOG.md">Changelog</a>
  </p>
</div>

> [!NOTE]
> This project is developed strictly for personal learning, cross-platform Flutter engineering practice, and open-source exchange—with **no commercial monetization or third-party relay affiliation**. All platform content and APIs belong to their respective owners.
> Every screenshot below was captured in an **isolated, logged-out guest session** with zero personal account IDs, cookies, or private browsing data.

---

## Real In-App Screenshots

### Desktop Feed & Omnidirectional In-App PiP

<p align="center">
  <img src="assets/screenshots/home_desktop.png" alt="PiliPlus-A Desktop Home and In-App PiP" width="100%" />
</p>

### Multitasking Freeform Windows & AI Agent Pro Workbench

<table>
  <tr>
    <td width="50%" align="center">
      <img src="assets/screenshots/multitask_pip_desktop.png" alt="Multitask Freeform Mini-Windows and In-App PiP" />
      <br />
      <sub><b>Multitask Space &amp; Freeform Windows</b> (In-App Freeform / System Window modes, edge dock &amp; resizable mini-windows)</sub>
    </td>
    <td width="50%" align="center">
      <img src="assets/screenshots/ai_agent_pro.png" alt="AI Agent Pro Workbench" />
      <br />
      <sub><b>AI Agent Pro Workbench</b> (Multi-provider channels, quoted replies, branch variants, token &amp; cache-hit telemetry)</sub>
    </td>
  </tr>
  <tr>
    <td width="50%" align="center">
      <img src="assets/screenshots/mall_shop_desktop.png" alt="Native Mall, Workshop and TogetherWatch" />
      <br />
      <sub><b>Native Mall, Workshop &amp; TogetherWatch</b> (Product search, SKU/cart/orders, workshop downloads &amp; watch rooms)</sub>
    </td>
    <td width="50%" align="center">
      <img src="assets/screenshots/file_manager_desktop.png" alt="File Manager Workspace and HTTP/WebDAV Bridge" />
      <br />
      <sub><b>Workspace File Manager</b> (Material Files UX inspiration, local HTTP / RFC-4918 WebDAV bridge &amp; Android SAF)</sub>
    </td>
  </tr>
</table>

### Experimental Settings, Story Mode & Official Share Sheet

<table>
  <tr>
    <td width="56%" align="center" valign="top">
      <img src="assets/screenshots/settings_experimental_desktop.png" alt="Segmented Settings and Experimental Features" />
      <br />
      <sub><b>Segmented &amp; Experimental Settings (Light Material 3)</b><br />Multitask Window Modes, Swipe-Up Speed Lock, and Pakku Smart Danmaku Merge</sub>
    </td>
    <td width="22%" align="center" valign="top">
      <img src="assets/screenshots/story_mobile.png" alt="Vertical Story Short Video Mode" />
      <br />
      <sub><b>Story Short Video</b><br />Preload pipeline, audio-only toggle, multi-coin prompt &amp; gestures</sub>
    </td>
    <td width="22%" align="center" valign="top">
      <img src="assets/screenshots/share_card_mobile.png" alt="Official Poster and Card Share Sheet" />
      <br />
      <sub><b>Official Share Sheet</b><br />QQ Ark mini-app card, WeChat, QR poster &amp; short links</sub>
    </td>
  </tr>
</table>

---

## Key Features & Enhancements

- **Video Engine, Shaders & Adaptive Feed**: Powered by `media_kit` (`libmpv`) with **Anime4K** GLSL shaders and **AMD FidelityFX CAS** (`CAS.glsl`); includes desktop GPU adapter selection, **Windows Direct3D 11 Flip presentation model**, adaptive VRAM budgeting, **SponsorBlock** segment skipping, MP4 export, DLNA casting, width-adaptive related-video grids (`Grid.computeAdaptiveCrossAxisCount`), and strict per-video cover cache isolation.
- **Theme-Adaptive Icons, Predictive Back & Spring Motion**: Dedicated theme icon mapping (`AppThemeIcons`) and `design_style.dart` adapters faithfully align Fluent / Miuix / Material components, selected-state glyphs, crisp button radii, and the classic `FontAwesomeIcons.b` coin icon, paired with cross-platform **Predictive Back** animations, unified dual-layer sliding indicators, and gentle `AppMotion` spring rebound transitions (`motion_widgets.dart`) that prevent label overlaps across tablets, desktops, and phones.
- **Pakku-Inspired Smart Danmaku Merging**: Time-window deduplication, character/width/script folding (`danmaku_normalizer.dart`), edit-distance + Mandarin Pinyin similarity clustering (`pinyin_dict.txt` with Isolate offloading), and **swipe-up speed lock** during long-press fast playback.
- **Immersive Story Short-Video Mode**: Revamped vertical feed lifecycle and preloading, smooth transition to/from standard player pages, audio-only mode, multi-coin selection dialog, comment drawer, and desktop mouse-wheel / keyboard support.
- **AI Agent Pro, Session Trash, Debian Container & Built-In Isolated Multi-Core Proxy**: Configurable **OpenAI Compatible**, **Anthropic Messages**, **Google Gemini**, and interactive **AGY ACP CLI** channels (BYO endpoints/keys) with general file/image composer attachments, branching responses, quoted replies, persistent **Session Recycle Bin (`trashedSessions`)** with restore/purge, sandbox previews, and token/cache telemetry (`fl_chart`). Includes an **opt-in virtual Debian container** (`DebianContainerService`, default OFF; Android **PRoot / Root chroot / Ruri** backends, customizable virtual keys / `su` / advanced copy / terminal search, Windows `wsl --import` custom location & migration + UTF-16LE decoding, automatic `agy` global `PATH` persistence across `/etc/profile`, `/root/.profile`, `/root/.bashrc`, and proxy env forwarding), plus an **opt-in built-in isolated multi-core proxy** (`AgentProxyService`, default OFF, zero bundled cores—fetches GitHub Releases with HTML fallback, custom mirror prefixes, archive cleanup, modern `sing-box 1.12+/1.14` rule_set/actions/DNS schema, Mihomo live config reload, CIDR bypass, and unified proxy routing across AI Agent, MCP, container, updates, downloads, uploads, and share resolution).
- **Background Task Suspension, Hardened Freeform Windows & In-App PiP**: `BackgroundTaskService` lets downloads/caches/uploads run in the background with live progress tracking and quick resume. Inspired by MiWindow, crDroid Freeform, and Samsung One UI pop-up view, `MultitaskWindowManager` & `MultitaskOverlay` harden extreme-viewport resize/drag bounds (`clampBoundsToViewport` / `clampPipBoundsToViewport`) to prevent crashes, add PC right-click menus & mouse-wheel zooming, and refine mobile edge-tuck + compact HUD controls.
- **Native Mall, Workshop, Listen-Video Plaza, TogetherWatch & Analytics Share Posters**: Native shopping flow (with full mini-window `RouteScope` support), workshop digital downloads, listen-video podcast plaza, watch-together rooms, official QQ Ark (`com.tencent.miniapp_01`) / WeChat sharing, and redesigned theme-following `AnalyticsSharePoster` (`PosterThemeStyle.followApp` default + presets).
- **Material-Files-Style Workspace & Cross-Device Access**: Built-in file browser with ZIP packaging, checksums, local **HTTP + RFC-4918 WebDAV** server, and Android **SAF (`BiliDocumentsProvider`)** for direct external file access.
- **Segmented Settings, Monotonic Version Check & Multi-Platform CI**: 10 searchable setting groups with formalized copy and CDN speed-test scientific-notation support, coexistence Android package ID (`com.example.piliplus.a`), permanent release signing key, and `Update.isSameOrNewer` monotonic `buildCode` checking against 4-part hotfix tags. Pushing to `main` runs 5-platform CI test builds uploaded strictly as **GitHub Actions Artifacts**; pushing a `v*` / `release-*` tag builds and publishes all platform installers to GitHub Releases populated automatically from [`RELEASE_NOTES.md`](./RELEASE_NOTES.md) (see [`CHANGELOG.md`](./CHANGELOG.md) and [`BUILD.md`](./BUILD.md)).

---

## Open-Source Projects & Acknowledgements

PiliPlus-A is built on the shoulders of many open-source projects, community forks, and technical references:

### Upstream Lineage & Community References
- **[xin-build/PiliPlus-A](https://github.com/xin-build/PiliPlus-A)** — This enhanced fork.
- **[bggRGjQaUbCoE/PiliPlus](https://github.com/bggRGjQaUbCoE/PiliPlus)** — Core upstream PiliPlus repository, preceded historically by **pilipala** and **PiliPalaX**.
- **[gucooing/PiliPlus](https://github.com/gucooing/PiliPlus)**, **[chenx-dust/PiliPlus](https://github.com/chenx-dust/PiliPlus)**, **[cnctem/PiliPlusX](https://github.com/cnctem/PiliPlusX)** — Related community forks and engineering references.
- **[SocialSisterYi/bilibili-API-collect](https://github.com/SocialSisterYi/bilibili-API-collect)**, **[hanydd/BilibiliSponsorBlock](https://github.com/hanydd/BilibiliSponsorBlock)**, **[BiliRoamingX](https://github.com/BiliRoamingX/BiliRoamingX)** (`BiliDocumentsProvider` / SAF reference), **[bilive/bilive_client](https://github.com/bilive/bilive_client)**, **[freedom-introvert/biliSendCommAntifraud](https://github.com/freedom-introvert/biliSendCommAntifraud)**.

### Architecture, Shaders & Feature Inspirations
- **[NousResearch/hermes-agent](https://github.com/NousResearch/hermes-agent)**, **[anomalyco/opencode](https://github.com/anomalyco/opencode)**, and **[rikkahub/rikkahub](https://github.com/rikkahub/rikkahub)** — Autonomous agent loop, workspace tools, branching responses, quoting, and token/cache telemetry UX inspirations.
- **Anime4K** (`assets/shaders/*.glsl`, Copyright (c) 2019 bloc97, MIT License) & **AMD FidelityFX CAS** (`CAS.glsl`).
- **Pakku** — Sliding-window, normalization, edit-distance, and Pinyin danmaku clustering inspiration (`lib/utils/danmaku_merge/`).
- **Material Files (质感文件)** — Workspace file management and external SAF/WebDAV bridge design inspiration.
- **MiWindow / crDroid Freeform / Samsung One UI Pop-up View** — Multi-window dock, minimized bubble, and freeform mini-window interaction design.
- **SponsorBlock / ReVanced** & **[phfaist/pylatexenc](https://github.com/phfaist/pylatexenc)** (MIT, Unicode math conversion).

### Core Packages & Maintained Forks
- **[My-Responsitories/media-kit](https://github.com/My-Responsitories/media-kit)** & bundled `packages/media_kit*`, **[bggRGjQaUbCoE/canvas_danmaku](https://github.com/bggRGjQaUbCoE/canvas_danmaku)**, **[My-Responsitories/catcher_2](https://github.com/My-Responsitories/catcher_2)**
- **[Tobiichi-Origuchi/audio-service-mpris](https://github.com/Tobiichi-Origuchi/audio-service-mpris)**, **[bggRGjQaUbCoE/audio_service](https://github.com/bggRGjQaUbCoE/audio_service)**, **[bggRGjQaUbCoE/audio_session](https://github.com/bggRGjQaUbCoE/audio_session)**
- **[wgh136/webdav_client](https://github.com/wgh136/webdav_client)**, **[bggRGjQaUbCoE/flutter_inappwebview](https://github.com/bggRGjQaUbCoE/flutter_inappwebview)**, **[bggRGjQaUbCoE/flutter_smart_dialog](https://github.com/bggRGjQaUbCoE/flutter_smart_dialog)**, **[bggRGjQaUbCoE/flutter_cached_network_image_ce](https://github.com/bggRGjQaUbCoE/flutter_cached_network_image_ce)**, **[bggRGjQaUbCoE/flutter_html](https://github.com/bggRGjQaUbCoE/flutter_html)**, **[bggRGjQaUbCoE/flutter_chat_packages](https://github.com/bggRGjQaUbCoE/flutter_chat_packages)**, **[bggRGjQaUbCoE/getx](https://github.com/bggRGjQaUbCoE/getx)**, **[super_sliver_list](https://github.com/bggRGjQaUbCoE/super_sliver_list)**, **[extended_nested_scroll_view](https://github.com/bggRGjQaUbCoE/extended_nested_scroll_view)**
- Ecosystem packages: `dio` / `dio_http2_adapter`, `hive_ce`, `fl_chart`, `flex_seed_scheme`, `dynamic_color`, `re_highlight`, `dlna_dart`, `window_manager`, `tray_manager`, `nativeapi`, `archive`, `pretty_qr_code`, `live_photo_maker`, `saver_gallery`, `protobuf`.
