import 'package:PiliPlus/utils/motion_utils.dart';
import 'package:PiliPlus/utils/platform_utils.dart';
import 'package:material_ui/material_ui.dart';

class PublishRoute<T> extends PopupRoute<T> {
  PublishRoute({
    required this.pageBuilder,
    this.barrierDismissible = true,
    this.barrierLabel,
    this.barrierColor = const Color(0x80000000),
    Duration? transitionDuration,
    this._transitionBuilder,
    super.settings,
  }) : transitionDuration =
           transitionDuration ??
           AppMotion.sheetAnimStyle.duration ??
           Duration(milliseconds: PlatformUtils.isDesktop ? 190 : 210);

  final RoutePageBuilder pageBuilder;

  @override
  final bool barrierDismissible;

  @override
  final String? barrierLabel;

  @override
  final Color barrierColor;

  @override
  final Duration transitionDuration;

  final RouteTransitionsBuilder? _transitionBuilder;

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) {
    return Semantics(
      scopesRoute: true,
      explicitChildNodes: true,
      child: pageBuilder(context, animation, secondaryAnimation),
    );
  }

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    if (_transitionBuilder != null) {
      return _transitionBuilder(context, animation, secondaryAnimation, child);
    }
    if (!AppMotion.enabled || AppMotion.scale <= 0.01) {
      return child;
    }
    final curved = CurvedAnimation(
      parent: animation,
      curve: AppMotion.decelerateCurve,
      reverseCurve: AppMotion.accelerateCurve,
    );
    if (AppMotion.isReduced) {
      return FadeTransition(opacity: curved, child: child);
    }
    return SlideTransition(
      position: curved.drive(
        Tween<Offset>(
          begin: const Offset(0.0, 0.14),
          end: Offset.zero,
        ),
      ),
      child: FadeTransition(
        opacity: CurvedAnimation(
          parent: animation,
          curve: const Interval(0.0, 0.55, curve: Curves.easeOut),
        ),
        child: child,
      ),
    );
  }
}
