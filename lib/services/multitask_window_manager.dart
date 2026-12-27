import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform;
import 'dart:math' show min, max;

import 'package:PiliPlus/models/common/video/in_app_pip_position.dart';
import 'package:PiliPlus/models/common/video/video_type.dart';
import 'package:PiliPlus/plugin/pl_player/controller.dart';
import 'package:PiliPlus/router/media_route_args.dart';
import 'package:PiliPlus/services/background_task_service.dart';
import 'package:PiliPlus/utils/android/bindings.g.dart';
import 'package:PiliPlus/utils/id_utils.dart';
import 'package:PiliPlus/utils/ios/pip_helper.dart';
import 'package:PiliPlus/utils/platform_utils.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:collection/collection.dart';
import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/services.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nativeapi/nativeapi.dart' as nativeapi;
import 'package:window_manager/window_manager.dart';

/// 小窗运行模式：仅应用内自由小窗 vs 系统级小窗（Windows 置顶小窗 / Android Freeform & PiP）
enum MultitaskWindowMode {
  inApp('仅应用内模式', '应用内多开自由悬浮小窗、贴边气泡与暂存切换'),
  system('系统小窗模式', '桌面端置顶精简窗口 / 移动端系统自由小窗与画中画');

  const MultitaskWindowMode(this.label, this.desc);
  final String label;
  final String desc;
}

/// 常见图标常量映射表（避免动态构造 IconData 导致 release 图标裁剪或 lint 告警）
IconData resolveMultitaskIcon(int codePoint) => switch (codePoint) {
  0xe318 => Icons.home_rounded,
  0xf37a => Icons.shopping_bag_rounded,
  0xe838 => Icons.palette_rounded,
  0xe65f => Icons.auto_awesome_rounded,
  0xe2c7 => Icons.folder_rounded,
  0xe1c9 => Icons.play_circle_fill_rounded,
  0xe63a => Icons.smart_display_rounded,
  0xe639 => Icons.live_tv_rounded,
  0xe8b6 => Icons.search_rounded,
  0xf882 => Icons.manage_search_rounded,
  0xef55 => Icons.local_fire_department_rounded,
  0xf6f6 => Icons.dynamic_feed_rounded,
  0xf01b => Icons.star_rounded,
  0xe889 => Icons.history_rounded,
  0xefd6 => Icons.watch_later_rounded,
  0xe8b8 => Icons.settings_rounded,
  0xe322 => Icons.memory_rounded,
  0xe01d => Icons.analytics_rounded,
  0xe80b => Icons.public_rounded,
  _ => Icons.window_rounded,
};

/// 多任务暂存区单个停靠页面条目
class ParkedTaskEntry {
  final String id;
  final String route;
  final String title;
  final String subtitle;
  final int iconCodePoint;
  final IconData? iconOverride;
  final int accentColorValue;
  final Object? arguments;
  final Map<String, String>? parameters;
  final WidgetBuilder? customBuilder;
  final int parkedAtMs;

  const ParkedTaskEntry({
    required this.id,
    required this.route,
    required this.title,
    this.subtitle = '',
    required this.iconCodePoint,
    this.iconOverride,
    required this.accentColorValue,
    this.arguments,
    this.parameters,
    this.customBuilder,
    required this.parkedAtMs,
  });

  IconData get icon => iconOverride ?? resolveMultitaskIcon(iconCodePoint);

  Color get accentColor => Color(accentColorValue);

  static Object? _sanitizeJsonValue(Object? raw) {
    if (raw == null || raw is num || raw is bool || raw is String) return raw;
    if (raw is List) {
      final list = <dynamic>[];
      for (final item in raw) {
        final s = _sanitizeJsonValue(item);
        if (s != null || item == null) list.add(s);
      }
      return list;
    }
    if (raw is Map) {
      final map = <String, dynamic>{};
      for (final e in raw.entries) {
        final k = e.key?.toString();
        if (k == null) continue;
        final v = _sanitizeJsonValue(e.value);
        if (v != null || e.value == null) map[k] = v;
      }
      return map;
    }
    return null;
  }

  Map<String, dynamic>? toPersistJson() {
    if (customBuilder != null) return null;
    Object? payload;
    if (route == '/videoV') {
      payload = parkedUgcPayload(arguments);
      if (payload == null) return null;
    } else if (route == '/liveRoom') {
      if (!validLiveRoomArguments(arguments)) return null;
      payload = arguments;
    } else if (arguments != null) {
      payload = _sanitizeJsonValue(arguments);
      if (payload == null) return null;
    }
    return {
      'version': 2,
      'payload': ?payload,
      'id': id,
      'route': route,
      'title': title,
      'subtitle': subtitle,
      'iconCodePoint': iconCodePoint,
      'accentColorValue': accentColorValue,
      'parameters': parameters,
      'parkedAtMs': parkedAtMs,
    };
  }

  // Old records did not distinguish argument-free routes from lost arguments.
  static const _legacyStandalone = {
    '/',
    '/home',
    '/setting',
    '/workshop',
    '/mall',
    '/fileManager',
    '/aiAgent',
    '/search',
    '/hot',
    '/dynamics',
    '/fav',
    '/history',
    '/later',
    '/podcast',
    '/audio',
    '/gpuSetting',
    '/download',
    '/story',
    '/creator',
    '/manuscripts',
    '/publishVideo',
    '/editVideo',
    '/webdav',
    '/logs',
  };

  static ParkedTaskEntry? fromPersistJson(Map<String, dynamic> json) {
    final id = json['id'];
    final route = json['route'];
    if (id is! String ||
        id.isEmpty ||
        route is! String ||
        !route.startsWith('/')) {
      return null;
    }
    final version = json['version'];
    if (version != 2) {
      if (version != null ||
          id.startsWith('custom_') ||
          !_legacyStandalone.contains(route)) {
        return null;
      }
    }
    final payload = json['payload'];
    Object? args;
    if (route == '/videoV') {
      if (payload is! Map<String, dynamic>) return null;
      final video = {...payload, 'videoType': VideoType.ugc, 'heroTag': id};
      if (parkedUgcPayload(video) == null) return null;
      args = video;
    } else if (route == '/liveRoom') {
      if (!validLiveRoomArguments(payload)) return null;
      args = payload;
    } else if (payload != null) {
      args = payload;
    }
    final rawParams = json['parameters'];
    if (rawParams != null &&
        (rawParams is! Map<String, dynamic> ||
            rawParams.values.any((value) => value is! String))) {
      return null;
    }
    return ParkedTaskEntry(
      id: id,
      route: route,
      arguments: args,
      title: (json['title'] ?? '未命名页面').toString(),
      subtitle: (json['subtitle'] ?? '').toString(),
      iconCodePoint:
          int.tryParse('${json['iconCodePoint']}') ??
          Icons.window_rounded.codePoint,
      accentColorValue:
          int.tryParse('${json['accentColorValue']}') ?? 0xFFFF6699,
      parameters: rawParams is Map ? Map<String, String>.from(rawParams) : null,
      parkedAtMs:
          int.tryParse('${json['parkedAtMs']}') ??
          DateTime.now().millisecondsSinceEpoch,
    );
  }
}

/// 应用内自由悬浮小窗实例（参考 米窗 + crDroid + 三星 One UI 弹出视图交互）
class FloatingMiniWindow {
  final String id;
  final ParkedTaskEntry task;
  final Rect bounds;
  final bool isMinimized;
  final bool bubbleOnRight;
  final double bubbleY;
  final double? bubbleXRatio;
  final bool bubblePeek;
  final double opacity;
  final bool showHeaderMenu;
  final bool showOpacityBar;
  final bool isPinned;
  final int lastFocusedMs;
  final bool isVideoPip;
  final double? aspectRatio;

  const FloatingMiniWindow({
    required this.id,
    required this.task,
    required this.bounds,
    this.isMinimized = false,
    this.bubbleOnRight = true,
    this.bubbleY = 180,
    this.bubbleXRatio,
    this.bubblePeek = false,
    this.opacity = 1.0,
    this.showHeaderMenu = false,
    this.showOpacityBar = false,
    this.isPinned = false,
    required this.lastFocusedMs,
    this.isVideoPip = false,
    this.aspectRatio,
  });

  FloatingMiniWindow copyWith({
    ParkedTaskEntry? task,
    Rect? bounds,
    bool? isMinimized,
    bool? bubbleOnRight,
    double? bubbleY,
    double? bubbleXRatio,
    bool clearBubbleXRatio = false,
    bool? bubblePeek,
    double? opacity,
    bool? showHeaderMenu,
    bool? showOpacityBar,
    bool? isPinned,
    int? lastFocusedMs,
    bool? isVideoPip,
    double? aspectRatio,
  }) {
    return FloatingMiniWindow(
      id: id,
      task: task ?? this.task,
      bounds: bounds ?? this.bounds,
      isMinimized: isMinimized ?? this.isMinimized,
      bubbleOnRight: bubbleOnRight ?? this.bubbleOnRight,
      bubbleY: bubbleY ?? this.bubbleY,
      bubbleXRatio: clearBubbleXRatio
          ? null
          : (bubbleXRatio ?? this.bubbleXRatio),
      bubblePeek: bubblePeek ?? this.bubblePeek,
      opacity: opacity ?? this.opacity,
      showHeaderMenu: showHeaderMenu ?? this.showHeaderMenu,
      showOpacityBar: showOpacityBar ?? this.showOpacityBar,
      isPinned: isPinned ?? this.isPinned,
      lastFocusedMs: lastFocusedMs ?? this.lastFocusedMs,
      isVideoPip: isVideoPip ?? this.isVideoPip,
      aspectRatio: aspectRatio ?? this.aspectRatio,
    );
  }
}

class MultitaskRouteObserver extends NavigatorObserver {
  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    super.didPush(route, previousRoute);
    MultitaskWindowManager.maybeInstance?.onNavigatorRouteChanged(
      route,
      isPush: true,
    );
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    super.didPop(route, previousRoute);
    if (previousRoute != null) {
      MultitaskWindowManager.maybeInstance?.onNavigatorRouteChanged(
        previousRoute,
      );
    }
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    super.didReplace(newRoute: newRoute, oldRoute: oldRoute);
    if (newRoute != null) {
      MultitaskWindowManager.maybeInstance?.onNavigatorRouteChanged(
        newRoute,
        isPush: true,
      );
    }
  }
}

/// 全局多任务停靠区与双模自由小窗管理器
class MultitaskWindowManager extends GetxService {
  static const _channel = MethodChannel(
    'com.example.piliplus/multitask_window',
  );
  static const _kParkedTasksKey = 'multitask_parked_tasks_v1';
  static const _kWindowModeKey = 'multitask_window_mode_v1';
  static const _kDockTriggerYKey = 'multitask_dock_y_v1';
  static const _kDockTriggerRightKey = 'multitask_dock_right_v1';

  static final MultitaskRouteObserver routeObserver = MultitaskRouteObserver();

  static MultitaskWindowManager? get maybeInstance =>
      Get.isRegistered<MultitaskWindowManager>()
      ? Get.find<MultitaskWindowManager>()
      : null;

  static MultitaskWindowManager get to {
    if (Get.isRegistered<MultitaskWindowManager>()) {
      return Get.find<MultitaskWindowManager>();
    }
    return Get.put(MultitaskWindowManager(), permanent: true);
  }

  final Rx<MultitaskWindowMode> windowMode = MultitaskWindowMode.inApp.obs;
  final RxList<ParkedTaskEntry> dockedTasks = <ParkedTaskEntry>[].obs;
  final RxList<FloatingMiniWindow> miniWindows = <FloatingMiniWindow>[].obs;

  final RxBool isDockExpanded = false.obs;
  final RxBool isDockTriggerEnabled = true.obs;
  final RxDouble dockTriggerYRatio = 0.56.obs;
  final RxBool dockTriggerOnRight = true.obs;
  Size _lastViewportSize = const Size(1280, 800);
  EdgeInsets _lastSafePadding = EdgeInsets.zero;

  void updateViewportSize(
    Size size, {
    EdgeInsets? safePadding,
  }) {
    if (size.width > 0 && size.height > 0) {
      _lastViewportSize = size;
    }
    if (safePadding != null) {
      _lastSafePadding = safePadding;
    }
  }

  void setDockTriggerEnabled(bool enabled) {
    isDockTriggerEnabled.value = enabled;
    if (!enabled) {
      isDockExpanded.value = false;
    }
    try {
      GStorage.setting.put(SettingBoxKey.enableMultitaskDock, enabled);
    } catch (_) {}
  }

  final RxString activeRoute = '/'.obs;
  Object? activeArguments;
  Map<String, String>? activeParameters;

  final RxBool isSystemMiniActive = false.obs;
  final RxBool isSystemMiniBannerDismissed = false.obs;
  final RxDouble systemWindowOpacity = 1.0.obs;
  final RxnString adoptedVideoTaskId = RxnString();
  final RxMap<String, PlPlayerController> adoptedPlayers =
      <String, PlPlayerController>{}.obs;
  // A window transition is a transaction.  The old implementation allowed a
  // second tap to retain/detach the same player while the first transition was
  // still popping the route, which is the source of most "stuck" mini windows.
  bool _windowTransitionBusy = false;
  int _systemPipRequest = 0;
  PlPlayerController? getAdoptedPlayer(String winId) {
    final p = adoptedPlayers[winId];
    if (p != null) return p;
    final win = miniWindows.firstWhereOrNull((w) => w.id == winId);
    if (win != null &&
        adoptedVideoTaskId.value != null &&
        win.task.id == adoptedVideoTaskId.value) {
      return PlPlayerController.instance;
    }
    return null;
  }

  final Rx<InAppPipPosition> inAppPipPosition =
      InAppPipPosition.bottomRight.obs;
  final RxDouble inAppPipScale = 1.0.obs;
  final RxDouble inAppPipCustomXRatio = 0.92.obs;
  final RxDouble inAppPipCustomYRatio = 0.88.obs;
  bool _expandingAdoptedVideo = false;
  DateTime? _systemMiniEnteredAt;
  Rect? _savedDesktopBounds;
  nativeapi.Size? _savedMinimumSize;
  bool _savedAlwaysOnTop = false;
  double _savedOpacity = 1.0;
  bool _savedDesktopMaximized = false;

  @override
  void onInit() {
    super.onInit();
    _loadPersisted();
    _initAndroidMultitaskRouteBridge();
  }

  void _initAndroidMultitaskRouteBridge() {
    if (!Platform.isAndroid) return;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'onMultitaskRoute') {
        final route = call.arguments?.toString() ?? '';
        if (route.isNotEmpty && route != '/') {
          unawaited(Get.toNamed(route));
        }
      }
    });
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      try {
        final route = await _channel.invokeMethod<String>(
          'consumePendingMultitaskRoute',
        );
        if (route != null && route.isNotEmpty && route != '/') {
          unawaited(Get.toNamed(route));
        }
      } catch (_) {}
    });
  }

  Future<void> reloadInAppPipPrefs() async {
    try {
      inAppPipPosition.value = Pref.inAppPipPosition;
      inAppPipScale.value = Pref.inAppPipScale;
      inAppPipCustomXRatio.value = Pref.inAppPipCustomXRatio;
      inAppPipCustomYRatio.value = Pref.inAppPipCustomYRatio;
      isDockTriggerEnabled.value = Pref.enableMultitaskDock;
    } catch (_) {}
  }

  void dismissSystemMiniBanner() {
    isSystemMiniBannerDismissed.value = true;
  }

  void onDesktopWindowStateChanged({
    double? width,
    double? height,
    bool? isMaximized,
  }) {
    if (!isSystemMiniActive.value) return;
    final enteredAt = _systemMiniEnteredAt;
    if (enteredAt != null &&
        isMaximized != true &&
        DateTime.now().difference(enteredAt) <
            const Duration(milliseconds: 650)) {
      return;
    }
    final restoredByMax = isMaximized == true;
    final restoredBySize =
        width != null && height != null && width >= 760 && height >= 560;
    if (restoredByMax || restoredBySize) {
      isSystemMiniActive.value = false;
      isSystemMiniBannerDismissed.value = false;
      if (PlatformUtils.isDesktop) {
        try {
          final win = WindowManager.instance.getCurrent();
          if (win != null) _restoreWindowProperties(win);
        } catch (_) {}
      }
    }
  }

  void _loadPersisted() {
    try {
      final box = GStorage.setting;
      final modeIdx = box.get(_kWindowModeKey);
      if (modeIdx is int &&
          modeIdx >= 0 &&
          modeIdx < MultitaskWindowMode.values.length) {
        windowMode.value = MultitaskWindowMode.values[modeIdx];
      }
      final savedY = box.get(_kDockTriggerYKey);
      if (savedY is num) {
        dockTriggerYRatio.value = savedY.toDouble().clamp(0.14, 0.86);
      }
      final savedRight = box.get(_kDockTriggerRightKey);
      if (savedRight is bool) {
        dockTriggerOnRight.value = savedRight;
      }
      final rawTasks = box.get(_kParkedTasksKey);
      if (rawTasks is String && rawTasks.isNotEmpty) {
        final decoded = jsonDecode(rawTasks);
        if (decoded is List) {
          dockedTasks.assignAll(
            decoded
                .whereType<Map<String, dynamic>>()
                .map(ParkedTaskEntry.fromPersistJson)
                .whereType<ParkedTaskEntry>()
                .take(12),
          );
        }
      }
      inAppPipPosition.value = Pref.inAppPipPosition;
      inAppPipScale.value = Pref.inAppPipScale;
      inAppPipCustomXRatio.value = Pref.inAppPipCustomXRatio;
      inAppPipCustomYRatio.value = Pref.inAppPipCustomYRatio;
      isDockTriggerEnabled.value = Pref.enableMultitaskDock;
    } catch (_) {}
  }

  void _persistTasks() {
    try {
      // 仅持久化可通过 route + parameters 重建的任务
      final serializable = dockedTasks
          .map((e) => e.toPersistJson())
          .whereType<Map<String, dynamic>>()
          .take(12)
          .toList();
      GStorage.setting.put(_kParkedTasksKey, jsonEncode(serializable));
    } catch (_) {}
  }

  static bool _isMediaRoute(String cleanRoute) =>
      cleanRoute == '/video' ||
      cleanRoute == '/videoV' ||
      cleanRoute == '/story' ||
      cleanRoute == '/liveRoom';

  void onNavigatorRouteChanged(Route<dynamic> route, {bool isPush = false}) {
    final name = route.settings.name;
    if (name == null || name.isEmpty) return;
    if (name.startsWith('SmartDialog') || name.contains('PopupMenu')) return;
    activeRoute.value = name;
    activeArguments = route.settings.arguments;
    activeParameters = Get.parameters.isNotEmpty
        ? Map<String, String>.from(Get.parameters)
        : null;
    if (isPush) {
      isDockExpanded.value = false;
      final clean = name.split('?').first;
      if (_isMediaRoute(clean)) {
        prepareForMediaNavigation(minimizeOthers: true);
      } else {
        minimizeWindowsForRoute(clean);
      }
    }
  }

  /// Releases the singleton player ref previously retained for a video mini-window.
  void releaseAdoptedVideoPlayer([String? winId]) {
    if (winId != null) {
      final detached = adoptedPlayers.remove(winId);
      if (detached != null) {
        PlPlayerController.releaseFromMiniWindow(detached);
        return;
      }
    }
    if (adoptedVideoTaskId.value != null) {
      adoptedVideoTaskId.value = null;
      PlPlayerController.releaseFromMiniWindow();
    }
  }

  /// Minimizes unpinned non-PiP floating windows when opening a new full-screen
  /// media route, while preserving pinned video PiPs & independent video windows
  /// so multi-video playback works seamlessly.
  void prepareForMediaNavigation({bool minimizeOthers = true}) {
    if (_expandingAdoptedVideo) {
      _expandingAdoptedVideo = false;
      return;
    }
    isDockExpanded.value = false;
    for (int i = 0; i < miniWindows.length; i++) {
      final w = miniWindows[i];
      if (adoptedPlayers.containsKey(w.id)) {
        // Detached window players keep playing independently; only auto-minimize
        // non-pinned non-PiP windows if requested.
        if (minimizeOthers && !w.isMinimized && !w.isPinned && !w.isVideoPip) {
          miniWindows[i] = w.copyWith(
            isMinimized: true,
            showHeaderMenu: false,
            showOpacityBar: false,
          );
        }
        continue;
      }
      final clean = w.task.route.split('?').first;
      if ((_isMediaRoute(clean) || w.task.id == adoptedVideoTaskId.value) &&
          w.task.id == adoptedVideoTaskId.value) {
        // Detach singleton smoothly if it was still bound to the singleton ref.
        final detached = PlPlayerController.retainAndDetachForWindow();
        if (detached != null) {
          adoptedPlayers[w.id] = detached;
          adoptedVideoTaskId.value = null;
        }
        continue;
      }
      if (minimizeOthers && !w.isMinimized && !w.isPinned && !w.isVideoPip) {
        miniWindows[i] = w.copyWith(
          isMinimized: true,
          showHeaderMenu: false,
          showOpacityBar: false,
        );
      }
    }
  }

  /// Minimizes unpinned floating windows matching [cleanRoute] (or non-pinned
  /// duplicate routes) when navigating to a new full page so the foreground UI
  /// remains unobstructed.
  void minimizeWindowsForRoute(String cleanRoute) {
    for (int i = 0; i < miniWindows.length; i++) {
      final w = miniWindows[i];
      if (w.isMinimized || w.isPinned) continue;
      final wClean = w.task.route.split('?').first;
      if (wClean == cleanRoute || cleanRoute != '/') {
        miniWindows[i] = w.copyWith(
          isMinimized: true,
          showHeaderMenu: false,
          showOpacityBar: false,
        );
      }
    }
  }

  void setWindowMode(MultitaskWindowMode mode) {
    if (windowMode.value == mode) return;
    windowMode.value = mode;
    try {
      GStorage.setting.put(_kWindowModeKey, mode.index);
    } catch (_) {}
  }

  void updateDockHandlePosition({
    required double yRatio,
    required bool onRight,
    bool persist = true,
  }) {
    dockTriggerYRatio.value = yRatio.clamp(0.14, 0.86);
    dockTriggerOnRight.value = onRight;
    if (!persist) return;
    try {
      GStorage.setting.putAll({
        _kDockTriggerYKey: dockTriggerYRatio.value,
        _kDockTriggerRightKey: onRight,
      });
    } catch (_) {}
  }

  /// 根据路由及参数生成友好的多任务卡片元数据
  static ({String title, String subtitle, IconData icon, int color})
  describeRoute(
    String route, {
    Map<String, String>? parameters,
    Object? arguments,
  }) {
    final clean = route.split('?').first;
    final bvid = parameters?['bvid'];
    final kw = parameters?['keyword'];
    final titleArg = arguments is Map ? arguments['title']?.toString() : null;
    final url = parameters?['url'];

    return switch (clean) {
      '/' || '/home' => (
        title: '首页推荐',
        subtitle: '主浏览视图',
        icon: Icons.home_rounded,
        color: 0xFFFB7299,
      ),
      '/mall' => (
        title: '会员购 · 小店',
        subtitle: '周边 / 订单 / 购物车',
        icon: Icons.shopping_bag_rounded,
        color: 0xFFFF6699,
      ),
      '/workshop' => (
        title: '工坊集市',
        subtitle: '装扮与约稿企划',
        icon: Icons.palette_rounded,
        color: 0xFF8E6CFF,
      ),
      '/aiAgent' => (
        title: 'AI 智能体工作台',
        subtitle: '对话 · 接管 · 账本',
        icon: Icons.auto_awesome_rounded,
        color: 0xFF00A1D6,
      ),
      '/fileManager' => (
        title: '文件管家',
        subtitle: '质感管理与外部共享',
        icon: Icons.folder_rounded,
        color: 0xFF26A69A,
      ),
      '/videoV' => (
        title: (titleArg != null && titleArg.isNotEmpty)
            ? titleArg
            : (bvid != null && bvid.isNotEmpty ? '视频 $bvid' : '视频播放页'),
        subtitle: bvid ?? '视频详情',
        icon: Icons.play_circle_fill_rounded,
        color: 0xFFEC407A,
      ),
      '/story' => (
        title: '短视频剧院',
        subtitle: '竖屏沉浸连播',
        icon: Icons.smart_display_rounded,
        color: 0xFFFF7043,
      ),
      '/liveRoom' => (
        title: '直播间 ${parameters?['roomId'] ?? ''}'.trim(),
        subtitle: '实时弹幕互动',
        icon: Icons.live_tv_rounded,
        color: 0xFF29B6F6,
      ),
      '/search' => (
        title: '全站搜索',
        subtitle: '视频 / 番剧 / 专栏 / UP 主',
        icon: Icons.search_rounded,
        color: 0xFF5C6BC0,
      ),
      '/searchResult' => (
        title: kw != null && kw.isNotEmpty ? '搜「$kw」' : '搜索结果',
        subtitle: '多维度筛选',
        icon: Icons.manage_search_rounded,
        color: 0xFF5C6BC0,
      ),
      '/hot' => (
        title: '全站热门',
        subtitle: '实时热点视频',
        icon: Icons.local_fire_department_rounded,
        color: 0xFFFF5252,
      ),
      '/dynamics' => (
        title: '动态广场',
        subtitle: '关注更新实时流',
        icon: Icons.dynamic_feed_rounded,
        color: 0xFF42A5F5,
      ),
      '/fav' => (
        title: '我的收藏',
        subtitle: '收藏夹与合集',
        icon: Icons.star_rounded,
        color: 0xFFFFCA28,
      ),
      '/history' => (
        title: '观看历史',
        subtitle: '播放进度续看',
        icon: Icons.history_rounded,
        color: 0xFF78909C,
      ),
      '/later' => (
        title: '稍后再看',
        subtitle: '待播队列',
        icon: Icons.watch_later_rounded,
        color: 0xFF26C6DA,
      ),
      '/setting' => (
        title: '应用设置',
        subtitle: '画质 · CDN · 外观与扩展',
        icon: Icons.settings_rounded,
        color: 0xFF7E57C2,
      ),
      '/gpuSetting' => (
        title: 'GPU 与渲染调度',
        subtitle: '独显 / 核显硬件加速',
        icon: Icons.memory_rounded,
        color: 0xFF66BB6A,
      ),
      '/creator' => (
        title: '创作中心',
        subtitle: '稿件管理与数据',
        icon: Icons.analytics_rounded,
        color: 0xFFEF5350,
      ),
      '/publishVideo' => (
        title: '视频投稿',
        subtitle: 'UPOS 分片上传与提交',
        icon: Icons.cloud_upload_rounded,
        color: 0xFFFB7299,
      ),
      '/editVideo' => (
        title: '编辑稿件',
        subtitle: '修改分 P 与稿件信息',
        icon: Icons.edit_note_rounded,
        color: 0xFFFB7299,
      ),
      '/download' => (
        title: '离线缓存',
        subtitle: '视频下载与任务队列',
        icon: Icons.downloading_rounded,
        color: 0xFF26A69A,
      ),
      '/podcast' => (
        title: '播客听视频广场',
        subtitle: '有声播客 · 后台听播',
        icon: Icons.podcasts_rounded,
        color: 0xFF8E6CFF,
      ),
      '/audio' => (
        title: '音乐与播客播放',
        subtitle: '歌单队列 · 倍速与定时器',
        icon: Icons.music_note_rounded,
        color: 0xFFFF7043,
      ),
      '/webdav' => (
        title: 'WebDAV 云同步',
        subtitle: '配置备份与数据恢复',
        icon: Icons.cloud_sync_rounded,
        color: 0xFF7E57C2,
      ),
      '/webview' => (
        title: '内嵌浏览器',
        subtitle: url ?? '网页视图',
        icon: Icons.public_rounded,
        color: 0xFF26A69A,
      ),
      _ => (
        title: clean == '/' ? '首页' : clean.replaceFirst('/', ''),
        subtitle: clean,
        icon: Icons.window_rounded,
        color: 0xFFFF6699,
      ),
    };
  }

  ParkedTaskEntry buildCurrentPageTask({
    Map<String, dynamic>? mediaArguments,
    String? title,
    String? subtitle,
    IconData? icon,
    WidgetBuilder? customBuilder,
  }) {
    final route = activeRoute.value.isNotEmpty
        ? activeRoute.value
        : (Get.currentRoute.isNotEmpty ? Get.currentRoute : '/');
    final params =
        activeParameters ??
        (Get.parameters.isNotEmpty
            ? Map<String, String>.from(Get.parameters)
            : null);
    final args = mediaArguments ?? activeArguments ?? Get.arguments;
    return buildQuickRouteTask(
      route,
      title: title,
      subtitle: subtitle,
      icon: icon,
      arguments: args,
      parameters: params,
      customBuilder: customBuilder,
    );
  }

  static int _heroSeq = 0;

  Object? _normalizeMediaRouteArgs(
    String cleanRoute,
    Object? rawArgs, {
    required String heroTagPrefix,
  }) {
    if (cleanRoute != '/videoV' || rawArgs is! Map) return rawArgs;
    final map = Map<String, dynamic>.from(rawArgs);
    if (map['videoType'] is! VideoType) {
      map['videoType'] = VideoType.ugc;
    }
    final bvid = map['bvid'];
    final aid = map['aid'];
    if (aid is! int && bvid is String && bvid.isNotEmpty) {
      final parsedAid = IdUtils.bv2av(bvid);
      if (parsedAid > 0) map['aid'] = parsedAid;
    } else if ((bvid is! String || bvid.isEmpty) && aid is int && aid > 0) {
      map['bvid'] = IdUtils.av2bv(aid);
    }
    final heroTag = map['heroTag'];
    if (heroTag is! String || heroTag.isEmpty) {
      map['heroTag'] =
          '${heroTagPrefix}_${++_heroSeq}_${DateTime.now().microsecondsSinceEpoch}';
    }
    return map;
  }

  /// 构建指定路由的多任务条目（供停靠面板直达、小窗快捷跳转复用）
  ParkedTaskEntry buildQuickRouteTask(
    String route, {
    String? title,
    String? subtitle,
    IconData? icon,
    Object? arguments,
    Map<String, String>? parameters,
    WidgetBuilder? customBuilder,
  }) {
    final uri = Uri.tryParse(route);
    final clean = (uri != null && uri.path.isNotEmpty)
        ? uri.path
        : route.split('?').first;
    final normalizedArgs = _normalizeMediaRouteArgs(
      clean,
      arguments,
      heroTagPrefix: 'quick',
    );
    final resolvedParams = (parameters != null && parameters.isNotEmpty)
        ? Map<String, String>.from(parameters)
        : (uri != null && uri.queryParameters.isNotEmpty
              ? Map<String, String>.from(uri.queryParameters)
              : null);
    final meta = describeRoute(
      clean,
      parameters: resolvedParams,
      arguments: normalizedArgs,
    );
    final paramSig = resolvedParams == null || resolvedParams.isEmpty
        ? ''
        : resolvedParams.entries.map((e) => '${e.key}=${e.value}').join('&');
    final mediaKey = switch ((clean, normalizedArgs)) {
      ('/videoV' || '/story', {'aid': final int aid, 'cid': final int cid}) =>
        '$aid/$cid',
      ('/videoV', {'bvid': final String bvid, 'cid': final int cid}) =>
        '$bvid/$cid',
      ('/videoV', {'bvid': final String bvid}) => bvid,
      ('/liveRoom', final int room) => '$room',
      (_, {'aid': final int aid, 'cid': final int cid}) => '$aid/$cid',
      (_, {'bvid': final String bvid, 'cid': final int cid}) => '$bvid/$cid',
      (_, {'bvid': final String bvid}) => bvid,
      (_, {'roomId': final Object roomId}) => '$roomId',
      _ => '',
    };
    final taskId = customBuilder != null
        ? 'custom_${title ?? meta.title}_${DateTime.now().millisecondsSinceEpoch}'
        : 'route_${clean}_$paramSig$mediaKey';
    final resolvedIcon = icon ?? meta.icon;
    return ParkedTaskEntry(
      id: taskId,
      route: clean,
      title: (title != null && title.isNotEmpty) ? title : meta.title,
      subtitle: (subtitle != null && subtitle.isNotEmpty)
          ? subtitle
          : meta.subtitle,
      iconCodePoint: resolvedIcon.codePoint,
      iconOverride: resolvedIcon,
      accentColorValue: meta.color,
      arguments: normalizedArgs,
      parameters: resolvedParams,
      customBuilder: customBuilder,
      parkedAtMs: DateTime.now().millisecondsSinceEpoch,
    );
  }

  /// 将当前页面存入多任务暂存区，随时可一键切回或以小窗呼出
  ParkedTaskEntry parkCurrentPage({
    String? title,
    String? subtitle,
    IconData? icon,
    WidgetBuilder? customBuilder,
    bool showToast = true,
  }) {
    final entry = buildCurrentPageTask(
      title: title,
      subtitle: subtitle,
      icon: icon,
      customBuilder: customBuilder,
    );
    parkTask(entry);
    if (showToast) {
      SmartDialog.showToast('已暂存「${entry.title}」至多任务区');
    }
    return entry;
  }

  void parkTask(ParkedTaskEntry entry) {
    final idx = dockedTasks.indexWhere((e) => e.id == entry.id);
    if (idx != -1) {
      dockedTasks.removeAt(idx);
    }
    dockedTasks.insert(0, entry);
    if (dockedTasks.length > 12) {
      dockedTasks.removeRange(12, dockedTasks.length);
    }
    _persistTasks();
  }

  void removeParkedTask(String id) {
    dockedTasks.removeWhere((e) => e.id == id);
    _persistTasks();
  }

  /// 将后台任务挂起至悬浮球持续运行。
  bool suspendTaskToBackground(
    String id, {
    String? returnRoute,
    Object? returnArguments,
    Map<String, String>? returnParameters,
    VoidCallback? onReturn,
    bool showToast = true,
  }) => BackgroundTaskService.to.suspendTask(
    id,
    returnRoute: returnRoute,
    returnArguments: returnArguments,
    returnParameters: returnParameters,
    onReturn: onReturn,
    showToast: showToast,
  );

  /// 从悬浮面板返回后台任务的来源页面。
  Future<void> openBackgroundTaskReturnPage(
    BackgroundTaskEntry entry, {
    BuildContext? context,
  }) => BackgroundTaskService.to.openTaskOrigin(entry, context: context);

  /// 一键全屏切换回已暂存的任务页面
  Future<void> restoreParkedTask(ParkedTaskEntry entry) async {
    isDockExpanded.value = false;
    final clean = entry.route.split('?').first;
    if (clean == '/' || clean == '/home') {
      Get.until((route) => route.isFirst);
      return;
    }
    var resolvedArgs = _normalizeMediaRouteArgs(
      clean,
      entry.arguments,
      heroTagPrefix: 'dock',
    );
    if (clean == '/videoV' && resolvedArgs is Map<String, dynamic>) {
      resolvedArgs = Map<String, dynamic>.from(resolvedArgs)
        ..['heroTag'] =
            'dock_${++_heroSeq}_${DateTime.now().microsecondsSinceEpoch}';
    }
    if (clean == '/videoV' && !validVideoArguments(resolvedArgs)) {
      SmartDialog.showToast('当前视频缺少必要播放参数，无法直接展开');
      return;
    }
    if (clean == '/liveRoom' && !validLiveRoomArguments(resolvedArgs)) {
      SmartDialog.showToast('当前直播间房间号无效，无法直接展开');
      return;
    }
    await Get.toNamed(
      clean,
      arguments: resolvedArgs,
      parameters: entry.parameters,
      preventDuplicates: false,
    );
  }

  static double _safeClamp(double value, double lower, double upper) {
    final lo = min(lower, upper);
    final hi = max(lower, upper);
    if (!value.isFinite) return lo;
    return value.clamp(lo, hi).toDouble();
  }

  static Size _sanitizeViewport(Size viewport) {
    final w = viewport.width.isFinite && viewport.width > 0
        ? viewport.width
        : 390.0;
    final h = viewport.height.isFinite && viewport.height > 0
        ? viewport.height
        : 844.0;
    return Size(w, h);
  }

  Rect _defaultMiniBounds(Size viewport, int stackIndex) {
    final vp = _sanitizeViewport(viewport);
    final isDesktop = vp.width >= 820;
    final double targetW = isDesktop
        ? min(400.0, vp.width * 0.42)
        : min(312.0, vp.width * 0.84);
    final double targetH = isDesktop
        ? min(580.0, vp.height * 0.74)
        : min(460.0, vp.height * 0.62);
    final double maxLeft = max(12.0, vp.width - targetW - 12.0);
    final double maxTop = max(36.0, vp.height - targetH - 20.0);
    final double offsetStep = (stackIndex % 4) * 26.0;
    final double left = _safeClamp(
      vp.width - targetW - 24.0 - offsetStep,
      12.0,
      maxLeft,
    );
    final double top = _safeClamp(88.0 + offsetStep, 36.0, maxTop);
    return clampBoundsToViewport(
      Rect.fromLTWH(left, top, targetW, targetH),
      vp,
    );
  }

  Rect clampBoundsToViewport(Rect bounds, Size viewport) {
    final vp = _sanitizeViewport(viewport);
    final rawTopSafe = max(24.0, _lastSafePadding.top + 8.0);
    final rawBottomSafe = max(12.0, _lastSafePadding.bottom + 8.0);
    final double topSafe = min(rawTopSafe, max(8.0, vp.height * 0.25));
    final double bottomSafe = min(rawBottomSafe, max(8.0, vp.height * 0.25));
    final double availW = max(64.0, vp.width - 16.0);
    final double availH = max(64.0, vp.height - topSafe - bottomSafe);
    final double minW = min(240.0, max(min(180.0, availW), vp.width - 24.0));
    final double minH = min(220.0, max(min(160.0, availH), availH));
    final double maxW = max(minW, availW);
    final double maxH = max(minH, availH);
    final double w = _safeClamp(
      bounds.width.isFinite ? bounds.width : minW,
      minW,
      maxW,
    );
    final double h = _safeClamp(
      bounds.height.isFinite ? bounds.height : minH,
      minH,
      maxH,
    );
    final double l = _safeClamp(bounds.left, 8.0, max(8.0, vp.width - w - 8.0));
    final double t = _safeClamp(
      bounds.top,
      topSafe,
      max(topSafe, vp.height - h - bottomSafe),
    );
    return Rect.fromLTWH(l, t, w, h);
  }

  Future<void> _exitFullscreenAndDesktopPipIfNeeded() async {
    final pl = PlPlayerController.instance;
    if (pl == null) return;
    if (pl.isDesktopPip) {
      pl.exitDesktopPip();
    }
    if (pl.isFullScreen.value) {
      await pl.triggerFullScreen(status: false);
    }
  }

  /// 当前页直接弹出为自由小窗，并可选同时保留底层页面继续浏览
  Future<void> popCurrentPageToMiniWindow({
    String? title,
    String? subtitle,
    IconData? icon,
    WidgetBuilder? customBuilder,
    Size? viewportSize,
  }) async {
    final entry = parkCurrentPage(
      title: title,
      subtitle: subtitle,
      icon: icon,
      customBuilder: customBuilder,
      showToast: false,
    );
    final clean = entry.route.split('?').first;
    final isRootHome = clean == '/' || clean == '/home';
    if (PlatformUtils.isDesktop &&
        windowMode.value == MultitaskWindowMode.system) {
      // The current route already owns the player. Only resize its window.
      await activateSystemMiniMode();
      return;
    }
    final isVideo = _isMediaRoute(clean);

    // For active video routes, exit fullscreen first and retain+detach the
    // foreground player BEFORE popping so the new mini-window owns an
    // independent player instance and doesn't block opening another video.
    PlPlayerController? detachedPlayer;
    if (isVideo && windowMode.value == MultitaskWindowMode.inApp) {
      await _exitFullscreenAndDesktopPipIfNeeded();
      detachedPlayer = PlPlayerController.retainAndDetachForWindow();
    }

    final navigator = Get.key.currentState;
    if (!isRootHome &&
        windowMode.value == MultitaskWindowMode.inApp &&
        navigator != null &&
        navigator.canPop()) {
      navigator.pop();
    }
    await openTaskAsMiniWindow(
      entry,
      viewportSize: viewportSize,
      adoptedPlayer: detachedPlayer,
    );
  }

  /// 以应用内自由小窗或系统级小窗打开目标任务
  Future<void> openTaskAsMiniWindow(
    ParkedTaskEntry entry, {
    Size? viewportSize,
    PlPlayerController? adoptedPlayer,
  }) async {
    isDockExpanded.value = false;
    if (windowMode.value == MultitaskWindowMode.system) {
      if (adoptedPlayer != null) {
        PlPlayerController.reattachSingleton(adoptedPlayer);
      }
      await activateSystemMiniMode(entry: entry);
      return;
    }

    final existingIdx = miniWindows.indexWhere((w) => w.task.id == entry.id);
    if (existingIdx != -1) {
      final prevId = miniWindows[existingIdx].id;
      if (adoptedPlayer != null && adoptedPlayers[prevId] != adoptedPlayer) {
        releaseAdoptedVideoPlayer(prevId);
        adoptedPlayers[prevId] = adoptedPlayer;
      }
      final existing = miniWindows[existingIdx].copyWith(
        task: entry,
        isMinimized: false,
        showHeaderMenu: false,
        lastFocusedMs: DateTime.now().millisecondsSinceEpoch,
      );
      miniWindows.removeAt(existingIdx);
      miniWindows.add(existing);
      return;
    }

    final vp = viewportSize ?? _lastViewportSize;
    final bounds = clampBoundsToViewport(
      _defaultMiniBounds(vp, miniWindows.length),
      vp,
    );
    final winId = 'win_${entry.id}_${DateTime.now().microsecondsSinceEpoch}';
    if (adoptedPlayer != null) {
      adoptedPlayers[winId] = adoptedPlayer;
    }
    miniWindows.add(
      FloatingMiniWindow(
        id: winId,
        task: entry,
        bounds: bounds,
        bubbleY: (164.0 + miniWindows.length * 64.0)
            .clamp(96.0, max(96.0, vp.height - 96.0))
            .toDouble(),
        lastFocusedMs: DateTime.now().millisecondsSinceEpoch,
      ),
    );
  }

  void bringToFront(String id) {
    final idx = miniWindows.indexWhere((w) => w.id == id);
    if (idx == -1 || idx == miniWindows.length - 1) return;
    final win = miniWindows[idx].copyWith(
      lastFocusedMs: DateTime.now().millisecondsSinceEpoch,
    );
    miniWindows.removeAt(idx);
    miniWindows.add(win);
  }

  void updateWindowBounds(String id, Rect nextBounds, Size viewport) {
    final idx = miniWindows.indexWhere((w) => w.id == id);
    if (idx == -1) return;
    final clamped = clampBoundsToViewport(nextBounds, viewport);
    miniWindows[idx] = miniWindows[idx].copyWith(bounds: clamped);
  }

  /// 一键切换多任务自由小窗预设尺寸（保持当前左上角锚点并自适应视口边界）
  void setWindowPresetSize(String id, Size targetSize, Size viewport) {
    final idx = miniWindows.indexWhere((w) => w.id == id);
    if (idx == -1) return;
    final cur = miniWindows[idx];
    final next = clampBoundsToViewport(
      Rect.fromLTWH(
        cur.bounds.left,
        cur.bounds.top,
        targetSize.width,
        targetSize.height,
      ),
      viewport,
    );
    miniWindows[idx] = cur.copyWith(
      bounds: next,
      lastFocusedMs: DateTime.now().millisecondsSinceEpoch,
    );
  }

  /// 拖拽松手时轻量贴边对齐（仅在极靠近边缘 12px 内轻微对齐，不抢夺用户自由摆放位置）
  void snapWindowEdge(String id, Size viewport) {
    final idx = miniWindows.indexWhere((w) => w.id == id);
    if (idx == -1) return;
    final b = miniWindows[idx].bounds;
    const snapMargin = 12.0;
    double left = b.left;
    if (left < snapMargin) {
      left = 8.0;
    } else if (viewport.width - (left + b.width) < snapMargin) {
      left = max(8.0, viewport.width - b.width - 8.0);
    }
    miniWindows[idx] = miniWindows[idx].copyWith(
      bounds: clampBoundsToViewport(
        Rect.fromLTWH(left, b.top, b.width, b.height),
        viewport,
      ),
    );
  }

  void toggleHeaderMenu(String id) {
    final idx = miniWindows.indexWhere((w) => w.id == id);
    if (idx == -1) return;
    final w = miniWindows[idx];
    miniWindows[idx] = w.copyWith(
      showHeaderMenu: !w.showHeaderMenu,
      showOpacityBar: !w.showHeaderMenu ? w.showOpacityBar : false,
    );
  }

  void toggleOpacityBar(String id) {
    final idx = miniWindows.indexWhere((w) => w.id == id);
    if (idx == -1) return;
    final w = miniWindows[idx];
    miniWindows[idx] = w.copyWith(showOpacityBar: !w.showOpacityBar);
  }

  void togglePinWindow(String id) {
    final idx = miniWindows.indexWhere((w) => w.id == id);
    if (idx == -1) return;
    final w = miniWindows[idx];
    miniWindows[idx] = w.copyWith(isPinned: !w.isPinned);
  }

  void setWindowOpacity(String id, double opacity) {
    final idx = miniWindows.indexWhere((w) => w.id == id);
    if (idx == -1) return;
    miniWindows[idx] = miniWindows[idx].copyWith(
      opacity: opacity.clamp(0.35, 1.0),
    );
  }

  /// 最小化为贴边/自由悬浮气泡（防重叠避让 + 支持半藏贴边）
  void minimizeToBubble(
    String id, {
    double? y,
    bool? onRight,
    bool? peek,
  }) {
    final idx = miniWindows.indexWhere((w) => w.id == id);
    if (idx == -1) return;
    final w = miniWindows[idx];
    final side = onRight ?? w.bubbleOnRight;
    final vp = _sanitizeViewport(_lastViewportSize);
    final minY = min(96.0, max(24.0, vp.height * 0.25));
    final maxY = max(minY, vp.height - minY);
    double targetY = _safeClamp(y ?? w.bounds.top, minY, maxY);

    final occupiedYs = miniWindows
        .where(
          (o) =>
              o.id != id &&
              o.isMinimized &&
              o.bubbleXRatio == null &&
              o.bubbleOnRight == side,
        )
        .map((o) => o.bubbleY)
        .toList();
    for (int attempt = 0; attempt < 12; attempt++) {
      final collides = occupiedYs.any((oy) => (oy - targetY).abs() < 56.0);
      if (!collides) break;
      targetY += 62.0;
      if (targetY > maxY) {
        targetY = minY + ((attempt % 4) * 28.0);
      }
      targetY = _safeClamp(targetY, minY, maxY);
    }

    miniWindows[idx] = w.copyWith(
      isMinimized: true,
      showHeaderMenu: false,
      showOpacityBar: false,
      bubbleY: targetY,
      bubbleOnRight: side,
      clearBubbleXRatio: true,
      bubblePeek: peek ?? w.bubblePeek,
    );
  }

  void updateBubblePosition(String id, Offset delta, Size viewport) {
    updateBubblePosition2D(id, delta, viewport);
  }

  /// 支持横向+纵向二维跟手拖拽悬浮气泡，同时统一顶部安全边界避免僵死区
  void updateBubblePosition2D(String id, Offset delta, Size viewport) {
    final idx = miniWindows.indexWhere((w) => w.id == id);
    if (idx == -1) return;
    if (!delta.dx.isFinite || !delta.dy.isFinite) return;
    final vp = _sanitizeViewport(viewport);
    final w = miniWindows[idx];
    final minY = min(96.0, max(24.0, vp.height * 0.25));
    final maxY = max(minY, vp.height - minY);
    final double nextY = _safeClamp(w.bubbleY + delta.dy, minY, maxY);

    final safeW = max(240.0, vp.width);
    final curCenterX = w.bubbleXRatio != null
        ? (w.bubbleXRatio! * safeW)
        : (w.bubbleOnRight ? (safeW - 41.0) : 37.0);
    final nextCenterX = _safeClamp(curCenterX + delta.dx, 28.0, safeW - 28.0);
    final nextXRatio = _safeClamp(nextCenterX / safeW, 0.03, 0.97);

    miniWindows[idx] = w.copyWith(
      bubbleY: nextY,
      bubbleXRatio: nextXRatio,
      bubbleOnRight: nextCenterX >= safeW * 0.5,
      bubblePeek: false,
    );
  }

  void settleBubbleEdge(String id, Offset globalPos, Size viewport) {
    settleBubblePosition(id, globalPos, viewport, freePosition: false);
  }

  /// 松手定位气泡：靠左/右边缘 48px 内自动磁吸贴边（极靠边 <10px 则半隐藏贴边），否则按设置决定是否保留自由悬停坐标
  void settleBubblePosition(
    String id,
    Offset globalPos,
    Size viewport, {
    bool freePosition = true,
  }) {
    final idx = miniWindows.indexWhere((w) => w.id == id);
    if (idx == -1) return;
    final safeW = max(240.0, viewport.width);
    final onRight = globalPos.dx >= safeW * 0.5;
    final distToEdge = onRight ? (safeW - globalPos.dx) : globalPos.dx;
    final snapEdge = !freePosition || distToEdge <= 56.0;
    final shouldPeek = snapEdge && distToEdge <= 12.0;

    miniWindows[idx] = miniWindows[idx].copyWith(
      bubbleOnRight: onRight,
      clearBubbleXRatio: snapEdge,
      bubblePeek: shouldPeek,
    );
  }

  void toggleBubblePeek(String id) {
    final idx = miniWindows.indexWhere((w) => w.id == id);
    if (idx == -1) return;
    final w = miniWindows[idx];
    miniWindows[idx] = w.copyWith(
      bubblePeek: !w.bubblePeek,
      clearBubbleXRatio: true,
    );
  }

  /// 一键将当前激活中的多扇非最小化小窗平铺排列（支持双视频并排观看）
  void arrangeMiniWindowsTile(Size viewport) {
    final activeIndices = <int>[];
    for (int i = 0; i < miniWindows.length; i++) {
      if (!miniWindows[i].isMinimized) activeIndices.add(i);
    }
    if (activeIndices.isEmpty) return;
    final n = activeIndices.length;
    final cols = n == 1 ? 1 : (viewport.width >= 700 ? 2 : 1);
    final rows = (n / cols).ceil();
    const double pad = 12.0;
    const double topPad = 48.0;
    const double bottomPad = 24.0;
    final usableW = max(260.0, viewport.width - pad * (cols + 1));
    final usableH = max(
      240.0,
      viewport.height - topPad - bottomPad - pad * (rows - 1),
    );
    final cellW = usableW / cols;
    final cellH = usableH / rows;

    for (int k = 0; k < n; k++) {
      final idx = activeIndices[k];
      final w = miniWindows[idx];
      final r = k ~/ cols;
      final c = k % cols;
      final rect = Rect.fromLTWH(
        pad + c * (cellW + pad),
        topPad + r * (cellH + pad),
        cellW,
        cellH,
      );
      final Rect nextBounds;
      if (w.isVideoPip) {
        final safeAspect =
            (w.aspectRatio != null &&
                w.aspectRatio!.isFinite &&
                w.aspectRatio! > 0)
            ? w.aspectRatio!.clamp(0.45, 2.2)
            : 16 / 9;
        double pipW = cellW;
        double pipH = pipW / safeAspect;
        if (pipH > cellH) {
          pipH = cellH;
          pipW = pipH * safeAspect;
        }
        final fitRect = Rect.fromLTWH(
          rect.left + (cellW - pipW) / 2,
          rect.top + (cellH - pipH) / 2,
          pipW,
          pipH,
        );
        nextBounds = clampPipBoundsToViewport(fitRect, viewport);
      } else {
        nextBounds = clampBoundsToViewport(rect, viewport);
      }
      miniWindows[idx] = w.copyWith(
        bounds: nextBounds,
        showHeaderMenu: false,
      );
    }
  }

  /// 一键级联错开排列所有激活小窗
  void arrangeMiniWindowsCascade(Size viewport) {
    int slot = 0;
    for (int i = 0; i < miniWindows.length; i++) {
      final w = miniWindows[i];
      if (w.isMinimized) continue;
      final raw = _defaultMiniBounds(viewport, slot);
      miniWindows[i] = w.copyWith(
        bounds: w.isVideoPip
            ? clampPipBoundsToViewport(
                inAppPipBoundsForViewport(
                  viewport,
                  aspectRatio: w.aspectRatio,
                ).translate(-slot * 26.0, -slot * 26.0),
                viewport,
              )
            : clampBoundsToViewport(raw, viewport),
        showHeaderMenu: false,
      );
      slot++;
    }
  }

  void restoreFromBubble(String id) {
    final idx = miniWindows.indexWhere((w) => w.id == id);
    if (idx == -1) return;
    final win = miniWindows[idx].copyWith(
      isMinimized: false,
      lastFocusedMs: DateTime.now().millisecondsSinceEpoch,
    );
    miniWindows.removeAt(idx);
    miniWindows.add(win);
  }

  static const double _kPipMarginH = 14.0;

  double get _effectivePipTopSafe => max(36.0, _lastSafePadding.top + 8.0);
  double get _effectivePipBottomSafe =>
      max(18.0, _lastSafePadding.bottom + 8.0);

  Rect clampPipBoundsToViewport(Rect bounds, Size viewport) {
    final vp = _sanitizeViewport(viewport);
    final double topSafe = min(_effectivePipTopSafe, max(8.0, vp.height * 0.2));
    final double bottomSafe = min(
      _effectivePipBottomSafe,
      max(8.0, vp.height * 0.2),
    );
    final double availW = max(64.0, vp.width - 16.0);
    final double availH = max(64.0, vp.height - topSafe - bottomSafe);
    final double minW = min(132.0, availW);
    final double minH = min(112.0, availH);
    final double maxW = max(minW, availW);
    final double maxH = max(minH, availH);
    final double w = _safeClamp(
      bounds.width.isFinite ? bounds.width : minW,
      minW,
      maxW,
    );
    final double h = _safeClamp(
      bounds.height.isFinite ? bounds.height : minH,
      minH,
      maxH,
    );
    final double l = _safeClamp(bounds.left, 8.0, max(8.0, vp.width - w - 8.0));
    final double t = _safeClamp(
      bounds.top,
      topSafe,
      max(topSafe, vp.height - h - bottomSafe),
    );
    return Rect.fromLTWH(l, t, w, h);
  }

  Rect inAppPipBoundsForViewport(
    Size viewport, {
    double? aspectRatio,
    InAppPipPosition? positionOverride,
    double? scaleOverride,
  }) {
    final vp = _sanitizeViewport(viewport);
    final safeAspect =
        (aspectRatio != null && aspectRatio.isFinite && aspectRatio > 0)
        ? aspectRatio.clamp(0.45, 2.2)
        : 16 / 9;
    final scale = _safeClamp(scaleOverride ?? inAppPipScale.value, 0.55, 2.2);
    final isPortraitVideo = safeAspect < 0.85;
    final baseShort = vp.width >= 900 ? 196.0 : 152.0;
    double w;
    double h;
    if (isPortraitVideo) {
      w = _safeClamp(baseShort * scale, 132.0, max(132.0, vp.width * 0.55));
      h = _safeClamp(w / safeAspect, 160.0, max(160.0, vp.height * 0.72));
    } else {
      final maxRatioW = vp.width >= 900 ? 0.78 : 0.72;
      final maxRatioH = vp.width >= 900 ? 0.72 : 0.62;
      w = _safeClamp(
        baseShort * (16 / 9) * scale,
        180.0,
        max(180.0, vp.width * maxRatioW),
      );
      h = _safeClamp(
        w / safeAspect,
        112.0,
        max(112.0, vp.height * maxRatioH),
      );
      w = h * safeAspect;
    }
    final topSafe = min(_effectivePipTopSafe, max(8.0, vp.height * 0.2));
    final bottomSafe = min(_effectivePipBottomSafe, max(8.0, vp.height * 0.2));
    final maxW = max(132.0, vp.width - _kPipMarginH * 2);
    final maxH = max(112.0, vp.height - topSafe - bottomSafe);
    w = min(w, maxW);
    h = min(h, maxH);

    final pos = positionOverride ?? inAppPipPosition.value;
    const double minX = _kPipMarginH;
    final double maxX = max(minX, vp.width - w - _kPipMarginH);
    final double minY = topSafe;
    final double maxY = max(minY, vp.height - h - bottomSafe);

    final (rx, ry) = switch (pos) {
      InAppPipPosition.topLeft => (0.0, 0.0),
      InAppPipPosition.topRight => (1.0, 0.0),
      InAppPipPosition.bottomLeft => (0.0, 1.0),
      InAppPipPosition.bottomRight => (1.0, 1.0),
      InAppPipPosition.rememberLast => (
        _safeClamp(inAppPipCustomXRatio.value, 0.0, 1.0),
        _safeClamp(inAppPipCustomYRatio.value, 0.0, 1.0),
      ),
    };
    final double left = minX + (maxX - minX) * rx;
    final double top = minY + (maxY - minY) * ry;
    return clampPipBoundsToViewport(Rect.fromLTWH(left, top, w, h), vp);
  }

  Future<void> setInAppPipPositionPreset(
    InAppPipPosition pos, {
    Size? viewportSize,
  }) async {
    inAppPipPosition.value = pos;
    if (pos != InAppPipPosition.rememberLast) {
      inAppPipCustomXRatio.value = pos.isLeft ? 0.0 : 1.0;
      inAppPipCustomYRatio.value = pos.isTop ? 0.0 : 1.0;
    }
    try {
      await GStorage.setting.putAll({
        SettingBoxKey.inAppPipPosition: pos.index,
        SettingBoxKey.inAppPipCustomXRatio: inAppPipCustomXRatio.value,
        SettingBoxKey.inAppPipCustomYRatio: inAppPipCustomYRatio.value,
      });
    } catch (_) {}

    final vp = viewportSize ?? _lastViewportSize;
    for (int i = 0; i < miniWindows.length; i++) {
      final w = miniWindows[i];
      if (!w.isVideoPip) continue;
      miniWindows[i] = w.copyWith(
        bounds: inAppPipBoundsForViewport(
          vp,
          aspectRatio: w.aspectRatio,
          positionOverride: pos,
        ),
      );
    }
  }

  Future<void> setInAppPipScale(
    double scale, {
    Size? viewportSize,
  }) async {
    final nextScale = scale.clamp(0.55, 2.2);
    inAppPipScale.value = nextScale;
    try {
      await GStorage.setting.put(SettingBoxKey.inAppPipScale, nextScale);
    } catch (_) {}
    final vp = viewportSize ?? _lastViewportSize;
    for (int i = 0; i < miniWindows.length; i++) {
      final w = miniWindows[i];
      if (!w.isVideoPip) continue;
      miniWindows[i] = w.copyWith(
        bounds: inAppPipBoundsForViewport(
          vp,
          aspectRatio: w.aspectRatio,
          scaleOverride: nextScale,
        ),
      );
    }
  }

  double _pipBaseWidth(Size viewport, double? aspectRatio) {
    final safeAspect =
        (aspectRatio != null && aspectRatio.isFinite && aspectRatio > 0)
        ? aspectRatio.clamp(0.45, 2.2)
        : 16 / 9;
    final isPortraitVideo = safeAspect < 0.85;
    final baseShort = viewport.width >= 900 ? 196.0 : 152.0;
    return isPortraitVideo ? baseShort : baseShort * (16 / 9);
  }

  /// 更新应用内画中画拖拽后的自由位置（松手即停留在任意位置并记忆比例，不再强行弹回四角）
  void updateInAppPipDraggedBounds(
    String id,
    Rect nextBounds,
    Size viewport, {
    bool commit = false,
  }) {
    final vp = _sanitizeViewport(viewport);
    final idx = miniWindows.indexWhere((w) => w.id == id);
    if (idx == -1) return;
    final clamped = clampPipBoundsToViewport(nextBounds, vp);
    miniWindows[idx] = miniWindows[idx].copyWith(bounds: clamped);
    if (!commit) return;

    const double minX = _kPipMarginH;
    final double maxX = max(
      minX,
      vp.width - clamped.width - _kPipMarginH,
    );
    final double minY = min(_effectivePipTopSafe, max(8.0, vp.height * 0.2));
    final double bottomSafe = min(
      _effectivePipBottomSafe,
      max(8.0, vp.height * 0.2),
    );
    final double maxY = max(
      minY,
      vp.height - clamped.height - bottomSafe,
    );
    final double spanX = max(1.0, maxX - minX);
    final double spanY = max(1.0, maxY - minY);
    final double rx = _safeClamp((clamped.left - minX) / spanX, 0.0, 1.0);
    final double ry = _safeClamp((clamped.top - minY) / spanY, 0.0, 1.0);

    inAppPipPosition.value = InAppPipPosition.rememberLast;
    inAppPipCustomXRatio.value = rx;
    inAppPipCustomYRatio.value = ry;
    try {
      GStorage.setting.putAll({
        SettingBoxKey.inAppPipPosition: InAppPipPosition.rememberLast.index,
        SettingBoxKey.inAppPipCustomXRatio: rx,
        SettingBoxKey.inAppPipCustomYRatio: ry,
      });
    } catch (_) {}
  }

  /// 更新应用内画中画边角自由缩放后的尺寸与位置，并同步持久化缩放比例与坐标
  void updateInAppPipResizedBounds(
    String id,
    Rect nextBounds,
    Size viewport, {
    bool commit = false,
  }) {
    final vp = _sanitizeViewport(viewport);
    final idx = miniWindows.indexWhere((w) => w.id == id);
    if (idx == -1) return;
    final clamped = clampPipBoundsToViewport(nextBounds, vp);
    miniWindows[idx] = miniWindows[idx].copyWith(bounds: clamped);
    if (!commit) return;

    final baseW = max(
      1.0,
      _pipBaseWidth(vp, miniWindows[idx].aspectRatio),
    );
    final nextScale = _safeClamp(clamped.width / baseW, 0.55, 2.2);
    inAppPipScale.value = nextScale;
    try {
      GStorage.setting.put(SettingBoxKey.inAppPipScale, nextScale);
    } catch (_) {}
    updateInAppPipDraggedBounds(id, clamped, vp, commit: true);
  }

  double _resolveActivePlayerAspectRatio() {
    final pl = PlPlayerController.instance;
    final state = pl?.videoPlayerController?.state;
    final sw = state?.width ?? 0;
    final sh = state?.height ?? 0;
    var w = sw > 0 ? sw : (pl?.width ?? 0);
    var h = sh > 0 ? sh : (pl?.height ?? 0);
    if ((pl?.videoRotation.value ?? 0) % 180 == 90) {
      final tmp = w;
      w = h;
      h = tmp;
    }
    if (w > 0 && h > 0) {
      return (w / h).clamp(0.45, 2.2);
    }
    return 16 / 9;
  }

  ParkedTaskEntry _resolvePipTaskEntry({
    Map<String, dynamic>? mediaArguments,
    String? title,
    String? subtitle,
  }) {
    final base = buildCurrentPageTask(
      title: title,
      subtitle: subtitle,
      icon: Icons.picture_in_picture_alt_rounded,
      mediaArguments: mediaArguments,
    );
    final baseClean = base.route.split('?').first;
    final pl = PlPlayerController.instance;
    if (mediaArguments == null && !_isMediaRoute(baseClean) && pl != null) {
      if (!pl.isLive &&
          (pl.aid != null || (pl.bvidOrNull?.isNotEmpty ?? false)) &&
          pl.cid != null &&
          pl.cid! > 0) {
        final bvid = pl.bvidOrNull ?? IdUtils.av2bv(pl.aid!);
        final aid = pl.aid ?? IdUtils.bv2av(bvid);
        final args = <String, dynamic>{
          'aid': aid,
          'bvid': bvid,
          'cid': pl.cid!,
          'videoType': pl.videoType,
          'epId': ?pl.epId,
          'seasonId': ?pl.seasonId,
          'pgcType': ?pl.pgcType,
          'progress': pl.positionInMilliseconds,
          if (title != null && title.isNotEmpty) 'title': title,
        };
        return buildQuickRouteTask(
          '/videoV',
          title: title,
          subtitle: subtitle ?? bvid,
          icon: Icons.picture_in_picture_alt_rounded,
          arguments: args,
        );
      }
    }
    return base;
  }

  /// 一键开启应用内视频画中画，按用户设定角落/记忆位置停靠并保留当前播放进度与内核实例
  Future<void> enterInAppVideoPip({
    Object? mediaArguments,
    String? title,
    String? subtitle,
    double? aspectRatio,
    Size? viewportSize,
    bool showToast = true,
    bool keepForeground = false,
  }) async {
    if (_windowTransitionBusy) return;
    _windowTransitionBusy = true;
    try {
      isDockExpanded.value = false;
      await _exitFullscreenAndDesktopPipIfNeeded();
      final safeMapArgs = mediaArguments is Map
          ? Map<String, dynamic>.from(mediaArguments)
          : null;
      final activeClean = activeRoute.value.split('?').first;
      final entry = safeMapArgs != null
          ? buildQuickRouteTask(
              _isMediaRoute(activeClean)
                  ? activeClean
                  : (safeMapArgs.containsKey('roomId')
                        ? '/liveRoom'
                        : '/videoV'),
              title: title,
              subtitle: subtitle,
              icon: Icons.picture_in_picture_alt_rounded,
              arguments: safeMapArgs,
            )
          : (mediaArguments is int
                ? buildQuickRouteTask(
                    '/liveRoom',
                    title: title,
                    subtitle: subtitle,
                    icon: Icons.picture_in_picture_alt_rounded,
                    arguments: mediaArguments,
                  )
                : _resolvePipTaskEntry(title: title, subtitle: subtitle));
      final clean = entry.route.split('?').first;
      final isRootHome = clean == '/' || clean == '/home';

      // Do not steal a second foreground player or lose the original bounds.
      for (final win in miniWindows) {
        if (win.isVideoPip && win.task.id == entry.id) {
          if (win.isMinimized) {
            restoreFromBubble(win.id);
          } else {
            bringToFront(win.id);
          }
          _windowTransitionBusy = false;
          return;
        }
      }
      final resolvedAspect =
          aspectRatio != null && aspectRatio.isFinite && aspectRatio > 0
          ? aspectRatio.clamp(.45, 2.2)
          : _resolveActivePlayerAspectRatio();
      final detached = PlPlayerController.retainAndDetachForWindow();
      final vp = viewportSize ?? _lastViewportSize;
      final pipCount = miniWindows
          .where((w) => w.isVideoPip && !w.isMinimized)
          .length;
      final baseBounds = inAppPipBoundsForViewport(
        vp,
        aspectRatio: resolvedAspect,
      );
      final stepX = baseBounds.left < vp.width * 0.5 ? 28.0 : -28.0;
      final stepY = baseBounds.top < vp.height * 0.5 ? 28.0 : -28.0;
      final bounds = clampPipBoundsToViewport(
        pipCount == 0
            ? baseBounds
            : baseBounds.translate(pipCount * stepX, pipCount * stepY),
        vp,
      );
      final winId = 'pip_${entry.id}_${DateTime.now().microsecondsSinceEpoch}';
      if (detached != null) {
        adoptedPlayers[winId] = detached;
      }

      miniWindows.add(
        FloatingMiniWindow(
          id: winId,
          task: entry,
          bounds: bounds,
          isVideoPip: true,
          aspectRatio: resolvedAspect,
          isPinned: true,
          bubbleY: max(96.0, bounds.top),
          lastFocusedMs: DateTime.now().millisecondsSinceEpoch,
        ),
      );

      final navigator = Get.key.currentState;
      if (!isRootHome &&
          !keepForeground &&
          navigator != null &&
          navigator.canPop()) {
        navigator.pop();
      }
      if (showToast) {
        SmartDialog.showToast(
          '已开启应用内画中画 · 长按倍速 · 双击放大 (${inAppPipPosition.value.desc})',
        );
      }
    } finally {
      _windowTransitionBusy = false;
    }
  }

  /// 系统画中画 / 桌面置顶小窗启动入口：若受平台权限或窗口条件限制，按设置自动平滑降级为应用内画中画
  Future<void> triggerPipWithAutoFallback({
    PlPlayerController? playerController,
    Object? mediaArguments,
    String? title,
    String? subtitle,
    Size? viewportSize,
  }) async {
    final pl = playerController ?? PlPlayerController.instance;
    if (pl == null) {
      SmartDialog.showToast('当前播放器尚未就绪');
      return;
    }

    if (PlatformUtils.isDesktop) {
      if (pl.isDesktopPip) {
        pl.exitDesktopPip();
        return;
      }
      try {
        await pl.enterDesktopPip();
      } catch (error) {
        if (!Pref.autoFallbackPip) {
          SmartDialog.showToast('桌面小窗启动失败：$error');
          return;
        }
      }
      if (pl.isDesktopPip || !Pref.autoFallbackPip) return;
      await enterInAppVideoPip(
        mediaArguments: mediaArguments,
        title: title,
        subtitle: subtitle,
        viewportSize: viewportSize,
      );
      return;
    }

    bool systemPipSupported = false;
    if (Platform.isAndroid) {
      systemPipSupported = AndroidHelper.isPipAvailable;
    } else if (Platform.isIOS) {
      systemPipSupported = IOSPipHelper.isAvailable;
    }

    if (systemPipSupported) {
      final request = ++_systemPipRequest;
      if (Platform.isAndroid) {
        // Unlike the old JNI fire-and-forget call, the platform channel returns
        // Android's actual enterPictureInPictureMode result. A rejection can
        // therefore fall back immediately instead of waiting on a callback
        // that will never arrive.
        try {
          final state = pl.videoPlayerController?.state;
          final accepted = await _channel.invokeMethod<bool>(
            'enterSystemPip',
            {
              'width': state?.width ?? pl.width ?? 16,
              'height': state?.height ?? pl.height ?? 9,
            },
          );
          if (request != _systemPipRequest) return;
          if (accepted == true) return;
        } catch (_) {
          if (request != _systemPipRequest) return;
        }
      } else {
        try {
          pl.enterPip();
        } catch (_) {}
        // iOS Picture-in-Picture start is asynchronous; confirm its delegate
        // callback before treating the request as successful.
        for (int i = 0; i < 6; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 100));
          if (request != _systemPipRequest) return;
          if (IOSPipHelper.isActive) return;
        }
        if (request != _systemPipRequest) return;
      }
    }

    if (Pref.autoFallbackPip) {
      await enterInAppVideoPip(
        mediaArguments: mediaArguments,
        title: title,
        subtitle: subtitle,
        viewportSize: viewportSize,
      );
      SmartDialog.showToast('系统画中画暂不可用，已自动切换为应用内画中画');
    } else {
      SmartDialog.showToast('当前环境不支持系统画中画');
    }
  }

  /// 收入多任务停靠区并关闭自由窗体
  void parkMiniWindowToDock(String id) {
    final idx = miniWindows.indexWhere((w) => w.id == id);
    if (idx == -1) return;
    final w = miniWindows[idx];
    parkTask(w.task);
    miniWindows.removeAt(idx);
    releaseAdoptedVideoPlayer(id);
    if (adoptedVideoTaskId.value == w.task.id) {
      releaseAdoptedVideoPlayer();
    }
    SmartDialog.showToast('已收起「${w.task.title}」至多任务停靠区');
  }

  /// 全屏展开小窗内容并移除悬浮窗
  Future<void> expandMiniWindowToFullPage(String id) async {
    final idx = miniWindows.indexWhere((w) => w.id == id);
    if (idx == -1) return;
    final win = miniWindows[idx];
    var task = win.task;
    final detached = adoptedPlayers.remove(id);
    final isAdoptedVideo =
        detached != null || adoptedVideoTaskId.value == task.id;
    miniWindows.removeAt(idx);
    if (isAdoptedVideo) {
      final pl = detached ?? PlPlayerController.instance;
      final posMs =
          pl?.videoPlayerController?.state.position.inMilliseconds ??
          (pl != null ? pl.position.value * 1000 : null);
      if (posMs != null && posMs >= 0 && task.arguments is Map) {
        final nextArgs = Map<String, dynamic>.from(task.arguments as Map)
          ..['progress'] = posMs;
        task = ParkedTaskEntry(
          id: task.id,
          route: task.route,
          title: task.title,
          subtitle: task.subtitle,
          iconCodePoint: task.iconCodePoint,
          iconOverride: task.iconOverride,
          accentColorValue: task.accentColorValue,
          arguments: nextArgs,
          parameters: task.parameters,
          customBuilder: task.customBuilder,
          parkedAtMs: task.parkedAtMs,
        );
      }
      if (detached != null) {
        PlPlayerController.reattachSingleton(detached);
      }
      _expandingAdoptedVideo = true;
    }
    final navigation = restoreParkedTask(task);
    if (isAdoptedVideo) {
      // Wait for destination video route to push and increment ref count before releasing handoff ref.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (detached != null) {
          final cur = PlPlayerController.instance;
          if (identical(cur, detached) && !cur!.isWindowInstance) {
            PlPlayerController.releaseFromMiniWindow();
          }
        } else if (adoptedVideoTaskId.value == task.id &&
            !miniWindows.any((w) => w.task.id == task.id)) {
          releaseAdoptedVideoPlayer();
        }
        Future<void>.delayed(const Duration(milliseconds: 120), () {
          _expandingAdoptedVideo = false;
        });
      });
    }
    await navigation;
  }

  void closeMiniWindow(String id) {
    final idx = miniWindows.indexWhere((w) => w.id == id);
    if (idx == -1) return;
    final task = miniWindows[idx].task;
    miniWindows.removeAt(idx);
    releaseAdoptedVideoPlayer(id);
    if (adoptedVideoTaskId.value == task.id) {
      releaseAdoptedVideoPlayer();
    }
  }

  void closeAllMiniWindows() {
    miniWindows.clear();
    final ids = adoptedPlayers.keys.toList();
    for (final id in ids) {
      releaseAdoptedVideoPlayer(id);
    }
    releaseAdoptedVideoPlayer();
  }

  /// 开启系统级小窗模式（Windows 置顶小窗 / Android 系统 Freeform & 画中画）
  Future<void> activateSystemMiniMode({
    ParkedTaskEntry? entry,
    bool landscapePreset = false,
  }) async {
    isDockExpanded.value = false;
    if (PlatformUtils.isDesktop) {
      try {
        await _exitFullscreenAndDesktopPipIfNeeded();
        final nativeapi.Window? win = WindowManager.instance.getCurrent();
        if (win != null) {
          _systemMiniEnteredAt = DateTime.now();
          if (!isSystemMiniActive.value) {
            _savedDesktopMaximized = win.isMaximized;
            _savedMinimumSize = win.minimumSize;
            _savedAlwaysOnTop = win.isAlwaysOnTop;
            _savedOpacity = win.opacity;
            systemWindowOpacity.value = _savedOpacity.clamp(0.4, 1.0);
            final b = win.bounds;
            _savedDesktopBounds = Rect.fromLTWH(b.x, b.y, b.width, b.height);
            if (_savedDesktopMaximized) {
              win.restore();
            }
          }
          final targetW = landscapePreset ? 560.0 : 420.0;
          final targetH = landscapePreset ? 330.0 : 680.0;
          final b = win.bounds;
          final currentBounds =
              _savedDesktopBounds ?? Rect.fromLTWH(b.x, b.y, b.width, b.height);
          final rightX = max(
            currentBounds.left + 16.0,
            currentBounds.left + currentBounds.width - targetW - 24,
          );
          final topY = max(currentBounds.top + 16.0, currentBounds.top + 36);
          win
            ..isAlwaysOnTop = true
            ..minimumSize = const nativeapi.Size(width: 340, height: 260)
            ..bounds = nativeapi.Rectangle(
              x: rightX,
              y: topY,
              width: targetW,
              height: targetH,
            );
          isSystemMiniBannerDismissed.value = false;
          isSystemMiniActive.value = true;
          SmartDialog.showToast('已切换至桌面系统置顶小窗模式');
        }
      } catch (e) {
        if (kDebugMode) debugPrint('activateSystemMiniMode error: $e');
      }
      if (entry != null) {
        await restoreParkedTask(entry);
      }
      return;
    }

    if (Platform.isAndroid) {
      try {
        final hasActiveVideo =
            PlPlayerController.instance != null &&
            PlPlayerController.instance!.playerStatus.isPlaying &&
            (entry == null || entry.route.startsWith('/video'));
        if (hasActiveVideo) {
          final ok =
              await _channel.invokeMethod<bool>('enterSystemPip') ?? false;
          if (ok) {
            isSystemMiniActive.value = true;
            return;
          }
        }
        final launched =
            await _channel.invokeMethod<bool>(
              'launchSystemFreeform',
              {
                'route': entry?.route ?? activeRoute.value,
                'width': landscapePreset ? 520 : 380,
                'height': landscapePreset ? 320 : 620,
              },
            ) ??
            false;
        if (launched) {
          isSystemMiniActive.value = true;
          return;
        }
      } catch (e) {
        if (kDebugMode) debugPrint('Android system mini mode fallback: $e');
      }
      // 兜底自动回退为应用内自由小窗
      if (entry != null) {
        setWindowMode(MultitaskWindowMode.inApp);
        await openTaskAsMiniWindow(entry);
        SmartDialog.showToast('当前设备限制系统级小窗，已切换应用内自由小窗');
      }
    } else if (Platform.isIOS) {
      setWindowMode(MultitaskWindowMode.inApp);
      if (entry != null) {
        await openTaskAsMiniWindow(entry);
        SmartDialog.showToast('iOS 暂不支持系统自由多窗，已切换应用内小窗');
      } else {
        SmartDialog.showToast('iOS 暂不支持系统级独立多窗，已自动回退应用内自由小窗模式');
      }
    }
  }

  Future<void> setDesktopSystemOpacity(double value) async {
    if (!isSystemMiniActive.value) return;
    final v = value.clamp(0.4, 1.0);
    systemWindowOpacity.value = v;
    if (!PlatformUtils.isDesktop) return;
    try {
      WindowManager.instance.getCurrent()?.opacity = v;
    } catch (_) {}
  }

  void _restoreWindowProperties(nativeapi.Window win) {
    if (_savedMinimumSize case final size?) win.minimumSize = size;
    win
      ..isAlwaysOnTop = _savedAlwaysOnTop
      ..opacity = _savedOpacity;
    systemWindowOpacity.value = _savedOpacity.clamp(0.4, 1.0);
  }

  Future<void> restoreSystemWindow() async {
    if (!isSystemMiniActive.value) return;
    _systemMiniEnteredAt = null;
    isSystemMiniBannerDismissed.value = false;
    isSystemMiniActive.value = false;
    if (PlatformUtils.isDesktop) {
      try {
        final win = WindowManager.instance.getCurrent();
        if (win != null) {
          _restoreWindowProperties(win);
          if (_savedDesktopBounds != null) {
            final sb = _savedDesktopBounds!;
            win.bounds = nativeapi.Rectangle(
              x: sb.left,
              y: sb.top,
              width: sb.width,
              height: sb.height,
            );
          }
          if (_savedDesktopMaximized) {
            win.maximize();
          }
        }
      } catch (e) {
        if (kDebugMode) debugPrint('restoreSystemWindow error: $e');
      }
    }
  }
}
