import 'package:flutter/foundation.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

/// Scoped route metadata and controller-cleanup registry for embedded mini-windows.
class MiniWindowRouteData {
  MiniWindowRouteData({
    required this.windowId,
    required this.scopeTag,
    this.arguments,
    this.parameters,
    this.isolatedPlayer = false,
  });

  final String windowId;
  final String scopeTag;
  final Object? arguments;
  final Map<String, String>? parameters;
  final bool isolatedPlayer;
  final List<VoidCallback> _disposers = <VoidCallback>[];
  bool _disposed = false;

  void addDisposer(VoidCallback fn) {
    if (_disposed) {
      try {
        fn();
      } catch (_) {}
      return;
    }
    _disposers.add(fn);
  }

  void disposeAll() {
    if (_disposed) return;
    _disposed = true;
    for (int i = _disposers.length - 1; i >= 0; i--) {
      try {
        _disposers[i]();
      } catch (e) {
        if (kDebugMode) {
          debugPrint('[MiniWindowRouteData] disposer error: $e');
        }
      }
    }
    _disposers.clear();
  }
}

class MiniWindowRouteScope extends InheritedWidget {
  const MiniWindowRouteScope({
    super.key,
    required this.data,
    required super.child,
  });

  final MiniWindowRouteData data;

  static MiniWindowRouteData? maybeOf(BuildContext? context) {
    if (context == null) return RouteScope.currentSync;
    try {
      return context
              .getInheritedWidgetOfExactType<MiniWindowRouteScope>()
              ?.data ??
          RouteScope.currentSync;
    } catch (_) {
      return RouteScope.currentSync;
    }
  }

  @override
  bool updateShouldNotify(covariant MiniWindowRouteScope oldWidget) =>
      !identical(oldWidget.data, data);
}

/// Hosts one mini-window route subtree and runs all registered GetX disposers
/// automatically when the window or nested route is closed.
class MiniWindowRouteLifecycleHost extends StatefulWidget {
  const MiniWindowRouteLifecycleHost({
    super.key,
    required this.windowId,
    required this.scopeTag,
    this.arguments,
    this.parameters,
    this.isolatedPlayer = false,
    required this.builder,
  });

  final String windowId;
  final String scopeTag;
  final Object? arguments;
  final Map<String, String>? parameters;
  final bool isolatedPlayer;
  final WidgetBuilder builder;

  @override
  State<MiniWindowRouteLifecycleHost> createState() =>
      _MiniWindowRouteLifecycleHostState();
}

class _MiniWindowRouteLifecycleHostState
    extends State<MiniWindowRouteLifecycleHost> {
  late final MiniWindowRouteData _data = MiniWindowRouteData(
    windowId: widget.windowId,
    scopeTag: widget.scopeTag,
    arguments: widget.arguments,
    parameters: widget.parameters,
    isolatedPlayer: widget.isolatedPlayer,
  );

  @override
  void dispose() {
    _data.disposeAll();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MiniWindowRouteScope(
      data: _data,
      child: Builder(
        builder: (innerCtx) =>
            RouteScope.runWithData(_data, () => widget.builder(innerCtx)),
      ),
    );
  }
}

/// Safe route-context accessor that reads window-local arguments, parameters,
/// and controller tags inside embedded mini-windows while seamlessly falling
/// back to global `Get` state in regular full-screen navigation.
abstract final class RouteScope {
  static final List<MiniWindowRouteData> _syncStack = <MiniWindowRouteData>[];

  static MiniWindowRouteData? get currentSync =>
      _syncStack.isEmpty ? null : _syncStack.last;

  static T runWithData<T>(MiniWindowRouteData data, T Function() body) {
    _syncStack.add(data);
    try {
      return body();
    } finally {
      if (_syncStack.isNotEmpty && identical(_syncStack.last, data)) {
        _syncStack.removeLast();
      } else {
        _syncStack.remove(data);
      }
    }
  }

  static T runWithContext<T>(BuildContext? context, T Function() body) {
    final data = MiniWindowRouteScope.maybeOf(context);
    if (data == null || identical(currentSync, data)) {
      return body();
    }
    return runWithData(data, body);
  }

  static bool isInMiniWindow([BuildContext? context]) =>
      MiniWindowRouteScope.maybeOf(context) != null;

  static bool isIsolatedPlayer([BuildContext? context]) =>
      MiniWindowRouteScope.maybeOf(context)?.isolatedPlayer ?? false;

  static String? scopeTagOf([BuildContext? context]) =>
      MiniWindowRouteScope.maybeOf(context)?.scopeTag;

  static dynamic argumentsOf([BuildContext? context]) {
    final data = MiniWindowRouteScope.maybeOf(context);
    if (data != null) return data.arguments;
    if (context != null) {
      try {
        final modalArgs = ModalRoute.of(context)?.settings.arguments;
        if (modalArgs != null) return modalArgs;
      } catch (_) {}
    }
    return Get.arguments;
  }

  static Map<String, String?> parametersOf([BuildContext? context]) {
    final data = MiniWindowRouteScope.maybeOf(context);
    if (data != null) {
      return data.parameters ?? const <String, String?>{};
    }
    return Get.parameters;
  }

  static String tagOf(BuildContext? context, String baseTag) {
    final data = MiniWindowRouteScope.maybeOf(context);
    if (data == null) return baseTag;
    return baseTag.isEmpty ? data.scopeTag : '${data.scopeTag}::$baseTag';
  }

  static void registerDisposer(BuildContext? context, VoidCallback fn) {
    MiniWindowRouteScope.maybeOf(context)?.addDisposer(fn);
  }

  static T putScoped<T>(
    BuildContext? context,
    T Function() creator, {
    String? baseTag,
  }) {
    final data = MiniWindowRouteScope.maybeOf(context);
    if (data == null) {
      final inst = creator();
      return baseTag == null
          ? Get.put<T>(inst)
          : Get.put<T>(inst, tag: baseTag);
    }
    final resolvedTag = baseTag == null || baseTag.isEmpty
        ? data.scopeTag
        : '${data.scopeTag}::$baseTag';
    final inst = runWithData(data, () => Get.put<T>(creator(), tag: resolvedTag));
    data.addDisposer(() {
      if (Get.isRegistered<T>(tag: resolvedTag)) {
        Get.delete<T>(tag: resolvedTag, force: true);
      }
    });
    return inst;
  }

  static T putOrFindScoped<T>(
    BuildContext? context,
    T Function() creator, {
    String? baseTag,
  }) {
    final data = MiniWindowRouteScope.maybeOf(context);
    if (data == null) {
      if (Get.isRegistered<T>(tag: baseTag)) {
        return Get.find<T>(tag: baseTag);
      }
      final inst = creator();
      return baseTag == null
          ? Get.put<T>(inst)
          : Get.put<T>(inst, tag: baseTag);
    }
    final resolvedTag = baseTag == null || baseTag.isEmpty
        ? data.scopeTag
        : '${data.scopeTag}::$baseTag';
    if (Get.isRegistered<T>(tag: resolvedTag)) {
      return Get.find<T>(tag: resolvedTag);
    }
    return putScoped<T>(context, creator, baseTag: baseTag);
  }

  static T findScoped<T>([BuildContext? context, String? baseTag]) {
    final data = MiniWindowRouteScope.maybeOf(context);
    if (data == null) {
      return Get.find<T>(tag: baseTag);
    }
    final resolvedTag = baseTag == null || baseTag.isEmpty
        ? data.scopeTag
        : '${data.scopeTag}::$baseTag';
    return Get.find<T>(tag: resolvedTag);
  }

  static bool isRegisteredScoped<T>([BuildContext? context, String? baseTag]) {
    final data = MiniWindowRouteScope.maybeOf(context);
    if (data == null) {
      return Get.isRegistered<T>(tag: baseTag);
    }
    final resolvedTag = baseTag == null || baseTag.isEmpty
        ? data.scopeTag
        : '${data.scopeTag}::$baseTag';
    return Get.isRegistered<T>(tag: resolvedTag);
  }

  /// Pushes a route inside the nearest mini-window Navigator when inside a mini-window,
  /// or uses normal `Get.toNamed` in full-screen navigation.
  static Future<dynamic>? pushNamed(
    BuildContext? context,
    String routeName, {
    Object? arguments,
    Map<String, String>? parameters,
  }) {
    final data = MiniWindowRouteScope.maybeOf(context);
    if (data == null || context == null) {
      return Get.toNamed(
        routeName,
        arguments: arguments,
        parameters: parameters,
      );
    }
    final uri = Uri.tryParse(routeName);
    final mergedParams = <String, String>{
      ...?uri?.queryParameters,
      ...?parameters,
    };
    return Navigator.of(context).pushNamed(
      uri?.path ?? routeName.split('?').first,
      arguments: MiniWindowPushArgs(
        arguments: arguments,
        parameters: mergedParams.isEmpty ? null : mergedParams,
      ),
    );
  }
}

class MiniWindowPushArgs {
  const MiniWindowPushArgs({this.arguments, this.parameters});
  final Object? arguments;
  final Map<String, String>? parameters;
}
