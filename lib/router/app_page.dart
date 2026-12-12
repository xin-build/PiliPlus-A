import 'package:PiliPlus/utils/motion_utils.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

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
      children: source.children
          .map(AppGetPage<dynamic>.fromGetPage)
          .toList(),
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
      routeName: base.routeName,
      settings: base.settings,
      binding: base.binding,
      bindings: base.bindings,
      middlewares: base.middlewares,
    );
  }
}

/// 实时跟随 [AppMotion] 配置响应推入/返回耗时及原生 Android 转场的路由实现。
class AppGetPageRoute<T> extends GetPageRoute<T> {
  AppGetPageRoute({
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

  static const AppPageTransitionsBuilder _androidTransitions =
      AppPageTransitionsBuilder();

  @override
  Duration get transitionDuration => AppMotion.routeDuration;

  @override
  Duration get reverseTransitionDuration => AppMotion.reverseRouteDuration;

  @override
  DelegatedTransitionBuilder? get delegatedTransition {
    if (Get.defaultTransition == Transition.native) {
      return AppPageTransitionsBuilder.delegatedPageTransition;
    }
    return super.delegatedTransition;
  }

  @override
  bool canTransitionTo(TransitionRoute<dynamic> nextRoute) {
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
    if (Get.defaultTransition == Transition.native) {
      return _androidTransitions.buildTransitions<T>(
        this,
        context,
        animation,
        secondaryAnimation,
        child,
      );
    }
    return _androidTransitions.buildTransitionsWithFallback<T>(
      this,
      context,
      animation,
      secondaryAnimation,
      child,
      fallback: () => super.buildTransitions(
        context,
        animation,
        secondaryAnimation,
        child,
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
  Duration get transitionDuration => AppMotion.routeDuration;

  @override
  Duration get reverseTransitionDuration => AppMotion.reverseRouteDuration;
}
