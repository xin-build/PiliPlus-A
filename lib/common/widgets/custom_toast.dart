import 'dart:math' as math;

import 'package:PiliPlus/models/common/theme/ui_design_style.dart';
import 'package:PiliPlus/utils/app_theme_icons.dart';
import 'package:PiliPlus/utils/design_style.dart';
import 'package:PiliPlus/utils/motion_utils.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:material_ui/material_ui.dart';

class CustomToast extends StatelessWidget {
  const CustomToast(this.msg, {super.key});

  final String msg;

  static double? _toastOpacity;
  static double get toastOpacity {
    if (_toastOpacity case final v?) {
      return v;
    }
    try {
      return _toastOpacity = Pref.defaultToastOp;
    } catch (_) {
      return 0.92;
    }
  }

  static set toastOpacity(double value) => _toastOpacity = value;

  @override
  Widget build(BuildContext context) {
    final cs = ColorScheme.of(context);
    final tokens = AppDesign.of(context);

    final Widget toastBody;
    if (tokens.isFluent) {
      toastBody = DecoratedBox(
        decoration: BoxDecoration(
          color: tokens.cardColor.withValues(alpha: math.max(0.94, toastOpacity)),
          borderRadius: const BorderRadius.all(Radius.circular(6)),
          border: Border.all(color: tokens.hairlineColor),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.14),
              blurRadius: 14,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 9, 14, 9),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 3,
                height: 14,
                margin: const EdgeInsets.only(right: 9),
                decoration: BoxDecoration(
                  color: cs.primary,
                  borderRadius: const BorderRadius.all(Radius.circular(1.5)),
                ),
              ),
              DesignThemeIcon(
                role: AppIconRole.about,
                size: 15,
                color: cs.primary,
              ),
              const SizedBox(width: 7),
              Flexible(
                child: Text(
                  msg,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                    color: cs.onSurface,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    } else if (tokens.isMiuix) {
      toastBody = DecoratedBox(
        decoration: ShapeDecoration(
          color: tokens.cardColor.withValues(alpha: math.max(0.95, toastOpacity)),
          shape: const RoundedSuperellipseBorder(
            borderRadius: BorderRadius.all(Radius.circular(18)),
          ),
          shadows: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.10),
              blurRadius: 16,
              offset: const Offset(0, 5),
            ),
          ],
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 6,
                height: 6,
                margin: const EdgeInsets.only(right: 8),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: cs.primary,
                ),
              ),
              Flexible(
                child: Text(
                  msg,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: cs.onSurface,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    } else {
      toastBody = DecoratedBox(
        decoration: BoxDecoration(
          color: cs.primaryContainer.withValues(alpha: toastOpacity),
          borderRadius: const BorderRadius.all(Radius.circular(20)),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.08),
              blurRadius: 10,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 17, vertical: 10),
          child: Text(
            msg,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w500,
              color: cs.onPrimaryContainer,
            ),
          ),
        ),
      );
    }

    return Container(
      margin: EdgeInsets.only(
        left: 20,
        right: 20,
        bottom: MediaQuery.viewPaddingOf(context).bottom + 30,
      ),
      child: _SmartPopupEntrance(
        slideY: 10.0,
        child: toastBody,
      ),
    );
  }
}

class _SmartPopupEntrance extends StatefulWidget {
  const _SmartPopupEntrance({
    required this.child,
    this.slideY = 8.0,
  });

  final Widget child;
  final double slideY;

  @override
  State<_SmartPopupEntrance> createState() => _SmartPopupEntranceState();
}

class _SmartPopupEntranceState extends State<_SmartPopupEntrance>
    with SingleTickerProviderStateMixin {
  AnimationController? _controller;
  Animation<double>? _fadeAnim;
  Animation<double>? _scaleAnim;
  Animation<double>? _curved;
  bool _initialized = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_initialized) return;
    _initialized = true;
    if (!AppMotion.enabled || AppMotion.scale <= 0.01) return;
    final reduced = AppMotion.isReduced;
    final tokens = AppDesign.of(context);
    final Duration duration = reduced
        ? AppMotion.shortDuration
        : (tokens.isFluent
              ? AppMotion.scaleDuration(
                  const Duration(milliseconds: 135),
                  minMs: 40,
                  maxMs: 220,
                )
              : AppMotion.shortDuration);
    final Curve curve = reduced
        ? Curves.easeOut
        : (tokens.isFluent
              ? AppMotion.fluentDecelerate
              : (tokens.isMiuix
                    ? AppMotion.overshootCrisp
                    : AppMotion.popCurve));
    final double beginScale = tokens.isFluent
        ? 0.96
        : (tokens.isMiuix ? 0.89 : 0.94);

    final ctrl = AnimationController(vsync: this, duration: duration);
    final curved = ctrl.drive(CurveTween(curve: curve));
    _controller = ctrl;
    _curved = curved;
    _fadeAnim = _ClampedPopupAnimation(curved);
    if (!reduced) {
      _scaleAnim = Tween<double>(begin: beginScale, end: 1.0).animate(curved);
    }
    ctrl.forward();
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final fade = _fadeAnim;
    final curved = _curved;
    if (fade == null || curved == null) {
      return widget.child;
    }
    final isolated = RepaintBoundary(child: widget.child);
    final scale = _scaleAnim;
    if (scale == null) {
      return FadeTransition(opacity: fade, child: isolated);
    }
    return FadeTransition(
      opacity: fade,
      child: AnimatedBuilder(
        animation: fade,
        child: ScaleTransition(scale: scale, child: isolated),
        builder: (context, inner) => Transform.translate(
          offset: Offset(0, widget.slideY * (1.0 - fade.value)),
          child: inner,
        ),
      ),
    );
  }
}

class _ClampedPopupAnimation extends Animation<double>
    with AnimationWithParentMixin<double> {
  _ClampedPopupAnimation(this.parent);

  @override
  final Animation<double> parent;

  @override
  double get value => parent.value.clamp(0.0, 1.0);
}

class LoadingWidget extends StatelessWidget {
  const LoadingWidget(this.msg, {super.key});

  ///loading msg
  final String msg;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final tokens = AppDesign.of(context);
    final onSurfaceVariant = cs.onSurfaceVariant;
    final Color bg = tokens.isMaterial
        ? (theme.dialogTheme.backgroundColor ?? cs.surface)
        : tokens.cardColor;
    final ShapeBorder shape = switch (tokens.style) {
      UiDesignStyle.fluent => tokens.cardShape(radius: 8),
      UiDesignStyle.miuix => const RoundedSuperellipseBorder(
        borderRadius: BorderRadius.all(Radius.circular(22)),
      ),
      UiDesignStyle.material => const RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(16)),
      ),
    };

    return _SmartPopupEntrance(
      slideY: 6.0,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 20),
      decoration: ShapeDecoration(
        color: bg,
        shape: shape,
        shadows: [
          BoxShadow(
            color: Colors.black.withValues(alpha: tokens.isFluent ? 0.14 : 0.10),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        spacing: 16,
        mainAxisSize: MainAxisSize.min,
        children: [
          CircularProgressIndicator(
            strokeWidth: tokens.isFluent ? 2.6 : 3.0,
            valueColor: AlwaysStoppedAnimation(cs.primary),
          ),
          Text(
            msg,
            style: TextStyle(
              color: onSurfaceVariant,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    ),
  );
}
}

class NotifyWarning extends StatelessWidget {
  const NotifyWarning(this.msg, {super.key});

  final String msg;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final tokens = AppDesign.of(context);
    final onSurfaceVariant = cs.onSurfaceVariant;
    final Color bg = tokens.isMaterial
        ? (theme.dialogTheme.backgroundColor ?? cs.surface)
        : tokens.cardColor;
    final ShapeBorder shape = switch (tokens.style) {
      UiDesignStyle.fluent => tokens.cardShape(radius: 6),
      UiDesignStyle.miuix => const RoundedSuperellipseBorder(
        borderRadius: BorderRadius.all(Radius.circular(18)),
      ),
      UiDesignStyle.material => const RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(12)),
      ),
    };

    return _SmartPopupEntrance(
      slideY: 8.0,
      child: Container(
        decoration: ShapeDecoration(
        shape: shape,
        color: bg,
        shadows: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.12),
            blurRadius: 14,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
      child: Column(
        spacing: 6,
        mainAxisSize: MainAxisSize.min,
        children: [
          DesignThemeIcon(
            role: AppIconRole.warning,
            size: 22,
            color: cs.error,
          ),
          Text(
            msg,
            style: TextStyle(
              color: onSurfaceVariant,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    ),
  );
}
}
