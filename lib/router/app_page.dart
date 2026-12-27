import 'package:PiliPlus/router/media_workspace.dart';
import 'package:PiliPlus/utils/platform_utils.dart';
import 'package:PiliPlus/utils/motion_utils.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

/// Direct widget pushes do not pass through GetMaterialApp.onGenerateRoute.
/// Keep their semantics while routing them through the shared motion pipeline.
Future<T?>? pushPage<T>(
  dynamic page, {
  int? id,
  String? routeName,
  Object? arguments,
  Bindings? binding,
  bool preventDuplicates = true,
}) {
  routeName ??= '/${page.runtimeType}';
  routeName = routeName.replaceAll('() => ', '');
  if (!routeName.startsWith('/')) routeName = '/$routeName';
  routeName = Uri.tryParse(routeName)?.toString() ?? routeName;
  if (preventDuplicates && routeName == Get.currentRoute) return null;
  final GetPageBuilder builder = switch (page) {
    Widget widget => () => widget,
    GetPageBuilder callback => callback,
    _ => throw ArgumentError.value(
      page,
      'page',
      'Expected Widget or GetPageBuilder',
    ),
  };
  return Get.global(id).currentState?.push<T>(
    AppGetPageRoute<T>(
      page: builder,
      routeName: routeName,
      settings: RouteSettings(name: routeName, arguments: arguments),
      binding: binding,
      workspace: PlatformUtils.isMobile ? WorkspacePane() : null,
    ),
  );
}

/// 绑定 [AppMotion] 动态时长与原生 Android M3 过渡构建器的命名路由包装。
///
/// 解决 GetX 原生 `GetPageRouteTransitionMixin` 固定 300ms 且在 `Transition.native`
/// 时绕过 `ThemeData.pageTransitionsTheme` 的问题。
class AppGetPage<T> extends GetPage<T> {
  AppGetPage({
    required super.name,
    required super.page,
    super.title,
    super.participatesInRootNavigator,
    super.maintainState,
    super.parameters,
    super.binding,
    super.bindings,
    super.children,
    super.middlewares,
    super.unknownRoute,
    super.arguments,
    super.preventDuplicates,
  });

  factory AppGetPage.fromGetPage(GetPage<T> source) {
    if (source is AppGetPage<T>) return source;
    return AppGetPage<T>(
      name: source.name,
      page: source.page,
      title: source.title,
      participatesInRootNavigator: source.participatesInRootNavigator,
      maintainState: source.maintainState,
      parameters: source.parameters,
      binding: source.binding,
      bindings: source.bindings,
      children: source.children.map(AppGetPage<dynamic>.fromGetPage).toList(),
      middlewares: source.middlewares,
      unknownRoute: source.unknownRoute,
      arguments: source.arguments,
      preventDuplicates: source.preventDuplicates,
    );
  }

  @override
  GetPage<T> copy({
    String? name,
    GetPageBuilder? page,
    Map<String, String>? parameters,
    String? title,
    bool? maintainState,
    Bindings? binding,
    List<Bindings>? bindings,
    RouteSettings? settings,
    List<GetPage>? children,
    GetPage? unknownRoute,
    List<GetMiddleware>? middlewares,
    bool? preventDuplicates,
    bool? participatesInRootNavigator,
    Object? arguments,
  }) {
    return AppGetPage<T>(
      participatesInRootNavigator:
          participatesInRootNavigator ?? this.participatesInRootNavigator,
      preventDuplicates: preventDuplicates ?? this.preventDuplicates,
      name: name ?? this.name,
      page: page ?? this.page,
      parameters: parameters ?? this.parameters,
      title: title ?? this.title,
      maintainState: maintainState ?? this.maintainState,
      binding: binding ?? this.binding,
      bindings: bindings ?? this.bindings,
      children: (children ?? this.children)
          .map(AppGetPage<dynamic>.fromGetPage)
          .toList(),
      unknownRoute: unknownRoute ?? this.unknownRoute,
      middlewares: middlewares ?? this.middlewares,
      arguments: arguments ?? this.arguments,
    );
  }

  @override
  Route<T> createRoute(BuildContext context) {
    final match = Get.routeTree.matchRoute(name);
    if (match.route == null) {
      return AppGetPageRoute<T>(
        page: page,
        parameter: parameters,
        maintainState: maintainState,
        routeName: name,
        settings: this,
        binding: binding,
        bindings: bindings,
        middlewares: middlewares,
      );
    }
    final base = PageRedirect(
      route: this,
      settings: this,
      unknownRoute: unknownRoute,
    ).getPageToRoute<T>(this, unknownRoute);

    return AppGetPageRoute<T>(
      page: base.page,
      parameter: base.parameter,
      maintainState: base.maintainState,
      routeName: base.routeName ?? base.settings.name,
      settings: base.settings,
      binding: base.binding,
      bindings: base.bindings,
      middlewares: base.middlewares,
    );
  }
}

/// 实时跟随 [AppMotion] 配置响应推入/返回耗时及原生 Android 转场的路由实现。
class AppGetPageRoute<T> extends GetPageRoute<T> {
  // GetMaterialApp's Navigator 1 generator calls PageRedirect.page directly,
  // bypassing GetPage.createRoute. Keep its middleware/parameters, then apply
  // the app's motion and workspace policies to the actual pushed route.
  static Route<dynamic> generate(RouteSettings settings, {bool? mobile}) {
    final base = PageRedirect(settings: settings).page<dynamic>();
    final media = Get.context
        ?.getInheritedWidgetOfExactType<MediaQuery>()
        ?.data;
    final isMobile = mobile ?? PlatformUtils.isMobile;
    final name = base.settings.name?.split('?').first;
    final detail =
        isMobile &&
        WorkspacePane.destinations.contains(name) &&
        media != null &&
        (media.size.shortestSide >= 600 || workspaceSplit(media, .25) != null);
    return AppGetPageRoute<dynamic>(
      settings: base.settings,
      routeName: base.routeName ?? base.settings.name,
      page: base.page,
      parameter: base.parameter,
      binding: base.binding,
      bindings: base.bindings,
      maintainState: base.maintainState,
      middlewares: base.middlewares,
      workspace: isMobile ? WorkspacePane(detail: detail) : null,
    );
  }

  final WorkspacePane? workspace;
  bool get _detail => workspace?.detail ?? false;

  @override
  bool get opaque => !_detail;

  @override
  Widget buildModalBarrier() =>
      _detail ? const SizedBox.shrink() : super.buildModalBarrier();

  AppGetPageRoute<dynamic>? _closingDetail;

  @override
  void didChangeNext(Route<dynamic>? nextRoute) {
    super.didChangeNext(nextRoute);
    if (nextRoute == null && _closingDetail != null) return;
    _closingDetail = null;
    workspace?.follow(
      nextRoute is AppGetPageRoute && nextRoute._detail
          ? nextRoute.workspace
          : null,
    );
  }

  @override
  void didPopNext(Route<dynamic> nextRoute) {
    super.didPopNext(nextRoute);
    final pane = workspace;
    if (pane == null) return;
    if (!pane.detail &&
        nextRoute is AppGetPageRoute &&
        nextRoute._detail &&
        !pane.front.expanded &&
        !pane.front.fullscreen &&
        !pane.front.collapsed) {
      // Do not widen the feed until the transparent detail route has actually
      // completed its reverse animation. didPopNext itself is called at pop start.
      _closingDetail = nextRoute;
      nextRoute.completed.then((_) {
        if (_closingDetail != nextRoute) return;
        _closingDetail = null;
        pane.follow(null);
      });
    } else {
      _closingDetail = null;
      pane.follow(null);
    }
  }

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) {
    final child = super.buildPage(context, animation, secondaryAnimation);
    final pane = workspace;
    return pane == null ? child : MediaWorkspaceFrame(pane: pane, child: child);
  }

  @override
  void dispose() {
    _closingDetail = null;
    workspace?.dispose();
    super.dispose();
  }

  AppGetPageRoute({
    this.workspace,
    super.settings,
    super.parameter,
    super.barrierDismissible,
    super.barrierColor,
    super.binding,
    super.bindings,
    super.routeName,
    super.page,
    super.barrierLabel,
    super.maintainState,
    super.middlewares,
  });

  static const AppPageTransitionsBuilder _transitions =
      AppPageTransitionsBuilder();

  @override
  Duration get transitionDuration =>
      Get.defaultTransition == Transition.noTransition
      ? Duration.zero
      : AppMotion.routeDuration;

  @override
  Duration get reverseTransitionDuration =>
      Get.defaultTransition == Transition.noTransition
      ? Duration.zero
      : AppMotion.reverseRouteDuration;

  @override
  DelegatedTransitionBuilder? get delegatedTransition =>
      _detail || Get.defaultTransition == Transition.noTransition
      ? null
      : AppPageTransitionsBuilder.delegatedPageTransition;

  @override
  bool get popGestureEnabled =>
      Get.defaultTransition != Transition.noTransition &&
      super.popGestureEnabled;

  @override
  bool canTransitionTo(TransitionRoute<dynamic> nextRoute) {
    if (nextRoute is AppGetPageRoute && nextRoute._detail) return false;
    final bool nextNotFullscreen =
        (nextRoute is! PageRoute) || !nextRoute.fullscreenDialog;
    return nextNotFullscreen && nextRoute is PageRoute;
  }

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    if (Get.defaultTransition == Transition.noTransition ||
        MediaQuery.disableAnimationsOf(context) ||
        !AppMotion.enabled ||
        AppMotion.scale <= 0.01) {
      return child;
    }

    // Route surfaces mostly move as a single unit. Isolate their display lists
    // so transform/opacity ticks don't repaint long feeds and image-heavy pages.
    final routeSurface = RepaintBoundary(child: child);
    if (_detail) {
      return FadeTransition(
        opacity: animation.drive(CurveTween(curve: Curves.easeInOut)),
        child: routeSurface,
      );
    }
    if (Get.defaultTransition == Transition.native) {
      return _transitions.buildTransitions<T>(
        this,
        context,
        animation,
        secondaryAnimation,
        routeSurface,
      );
    }
    return _transitions.buildTransitionsWithFallback<T>(
      this,
      context,
      animation,
      secondaryAnimation,
      routeSurface,
      fallback: () => super.buildTransitions(
        context,
        animation,
        secondaryAnimation,
        routeSurface,
      ),
    );
  }
}

/// 实时跟随 [AppMotion] 动态时长与原生 Android M3 转场的 [MaterialPageRoute] 替代类。
class AppPageRoute<T> extends MaterialPageRoute<T> {
  AppPageRoute({
    required super.builder,
    super.settings,
    super.maintainState = true,
    super.fullscreenDialog,
    super.allowSnapshotting = true,
  });

  @override
  Duration get transitionDuration =>
      Get.defaultTransition == Transition.noTransition
      ? Duration.zero
      : AppMotion.routeDuration;

  @override
  Duration get reverseTransitionDuration =>
      Get.defaultTransition == Transition.noTransition
      ? Duration.zero
      : AppMotion.reverseRouteDuration;

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    if (Get.defaultTransition == Transition.noTransition ||
        MediaQuery.disableAnimationsOf(context) ||
        !AppMotion.enabled ||
        AppMotion.scale <= 0.01) {
      return child;
    }
    return const AppPageTransitionsBuilder().buildTransitions<T>(
      this,
      context,
      animation,
      secondaryAnimation,
      RepaintBoundary(child: child),
    );
  }
}
