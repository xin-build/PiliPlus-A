import 'dart:async';

import 'package:PiliPlus/utils/motion_utils.dart';
import 'package:material_ui/material_ui.dart';

/// 轻量级列表/容器首次呈现入场动效包装器（支持去重 key 避免长列表回滑重播，结束后释放 AnimationController/Transition）。
class MotionFadeSlideItem extends StatefulWidget {
  const MotionFadeSlideItem({
    super.key,
    required this.child,
    this.index = 0,
    this.stagger = true,
    this.trackKey,
  });

  final Widget child;
  final int index;
  final bool stagger;
  final Object? trackKey;

  static final List<Object> _playedOrder = <Object>[];
  static final Set<Object> _playedSet = <Object>{};

  static bool _hasPlayed(Object? key) =>
      key != null && _playedSet.contains(key);

  static void _markPlayed(Object? key) {
    if (key == null || _playedSet.contains(key)) return;
    _playedSet.add(key);
    _playedOrder.add(key);
    if (_playedOrder.length > 600) {
      final oldest = _playedOrder.removeAt(0);
      _playedSet.remove(oldest);
    }
  }

  @override
  State<MotionFadeSlideItem> createState() => _MotionFadeSlideItemState();
}

class _MotionFadeSlideItemState extends State<MotionFadeSlideItem>
    with SingleTickerProviderStateMixin {
  AnimationController? _ctr;
  Animation<double>? _fade;
  Animation<double>? _scale;
  Animation<Offset>? _slide;
  Timer? _delayTimer;
  bool _completed = false;

  bool get _shouldAnimate =>
      AppMotion.listAnimation && AppMotion.listStyle != MotionListStyle.none;

  Object? get _effectiveTrackKey =>
      widget.trackKey ??
      (widget.key is ValueKey ? (widget.key as ValueKey).value : null);

  @override
  void initState() {
    super.initState();
    final tk = _effectiveTrackKey;
    if (_shouldAnimate && !MotionFadeSlideItem._hasPlayed(tk)) {
      MotionFadeSlideItem._markPlayed(tk);
      final duration = AppMotion.scaleDuration(
        const Duration(milliseconds: 210),
        minMs: 70,
        maxMs: 310,
      );
      if (duration > Duration.zero) {
        final ctr = AnimationController(vsync: this, duration: duration);
        _ctr = ctr;
        final curved = CurvedAnimation(
          parent: ctr,
          curve: AppMotion.decelerateCurve,
        );
        _fade = Tween<double>(begin: 0.0, end: 1.0).animate(
          CurvedAnimation(
            parent: ctr,
            curve: const Interval(0.0, 0.50, curve: Curves.easeOut),
          ),
        );
        _scale = Tween<double>(begin: 0.96, end: 1.0).animate(
          CurvedAnimation(
            parent: ctr,
            curve: AppMotion.popCurve,
          ),
        );
        _slide = Tween<Offset>(
          begin: const Offset(0.0, 0.03),
          end: Offset.zero,
        ).animate(curved);

        ctr.addStatusListener((status) {
          if (status == AnimationStatus.completed && mounted) {
            setState(() => _completed = true);
          }
        });

        final delay = widget.stagger
            ? computeStaggerDelay(widget.index, stepMs: 14, capSlots: 4)
            : Duration.zero;
        if (delay == Duration.zero) {
          ctr.forward();
        } else {
          _delayTimer = Timer(delay, () {
            if (mounted) {
              _ctr?.forward();
            }
          });
        }
      }
    } else {
      _completed = true;
    }
  }

  @override
  void dispose() {
    _delayTimer?.cancel();
    _ctr?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ctr = _ctr;
    if (_completed || ctr == null || !_shouldAnimate) {
      return widget.child;
    }
    return switch (AppMotion.listStyle) {
      MotionListStyle.none => widget.child,
      MotionListStyle.fadeOnly => FadeTransition(
        opacity: _fade!,
        child: widget.child,
      ),
      MotionListStyle.scaleFade => FadeTransition(
        opacity: _fade!,
        child: ScaleTransition(
          scale: _scale!,
          child: widget.child,
        ),
      ),
      MotionListStyle.fadeSlide => FadeTransition(
        opacity: _fade!,
        child: SlideTransition(
          position: _slide!,
          child: widget.child,
        ),
      ),
    };
  }
}

/// 轻快跟手的触控微按压缩放（使用 [Listener]，不抢占子控件手势竞技场）。
class MotionPressScale extends StatefulWidget {
  const MotionPressScale({
    super.key,
    required this.child,
    this.pressedScale = 0.972,
    this.enabled = true,
  });

  final Widget child;
  final double pressedScale;
  final bool enabled;

  @override
  State<MotionPressScale> createState() => _MotionPressScaleState();
}

class _MotionPressScaleState extends State<MotionPressScale> {
  bool _pressed = false;

  void _setPressed(bool next) {
    if (_pressed == next || !mounted) return;
    setState(() => _pressed = next);
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled || !AppMotion.microInteraction) {
      return widget.child;
    }
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) => _setPressed(true),
      onPointerUp: (_) => _setPressed(false),
      onPointerCancel: (_) => _setPressed(false),
      child: AnimatedScale(
        scale: _pressed ? widget.pressedScale : 1.0,
        duration: AppMotion.scaleDuration(
          Duration(milliseconds: _pressed ? 60 : 195),
          minMs: 30,
          maxMs: 260,
        ),
        curve: _pressed ? Curves.easeOutCubic : AppMotion.popCurve,
        child: widget.child,
      ),
    );
  }
}

/// 统一的页面内原生轻切换组件（带 ClipRect 裁剪与迅速实体化显影，无重影溢出）
class MotionSwitcher extends StatelessWidget {
  const MotionSwitcher({
    super.key,
    required this.child,
    this.duration,
    this.slideOffset = const Offset(0.0, 0.08),
    this.useScale = false,
  });

  final Widget child;
  final Duration? duration;
  final Offset slideOffset;
  final bool useScale;

  @override
  Widget build(BuildContext context) {
    final effectiveDuration = duration ?? AppMotion.mediumDuration;
    if (!AppMotion.enabled || effectiveDuration <= Duration.zero) {
      return child;
    }
    return ClipRect(
      child: AnimatedSwitcher(
        duration: effectiveDuration,
        reverseDuration: AppMotion.scaleDuration(
          Duration(
            milliseconds: (effectiveDuration.inMilliseconds * 0.28).round(),
          ),
          minMs: 18,
          maxMs: 85,
        ),
        switchInCurve: Curves.linear,
        switchOutCurve: Curves.linear,
        layoutBuilder: (currentChild, previousChildren) => Stack(
          alignment: Alignment.topCenter,
          children: [
            if (previousChildren.isNotEmpty) previousChildren.last,
            ?currentChild,
          ],
        ),
        transitionBuilder: (widget, animation) {
          return AnimatedBuilder(
            animation: animation,
            child: widget,
            builder: (context, child) {
              final double v = animation.value.clamp(0.0, 1.0);
              final bool isReversing =
                  animation.status == AnimationStatus.reverse;
              if (AppMotion.isReduced) {
                final double op = isReversing
                    ? v
                    : ((v - 0.28) / 0.72).clamp(0.0, 1.0);
                return Opacity(opacity: op, child: child);
              }
              // 严格分时门控：旧视图前 28% 彻底退出，新视图在 28% 之后淡入，杜绝文字双影重叠
              final double fade = isReversing
                  ? Curves.easeOut.transform(v)
                  : Curves.easeOutCubic.transform(
                      ((v - 0.28) / 0.48).clamp(0.0, 1.0),
                    );
              final double moveT = isReversing
                  ? AppMotion.crispExit.transform(v)
                  : AppMotion.popCurve.transform(
                      ((v - 0.24) / 0.76).clamp(0.0, 1.0),
                    );
              Widget res = child!;
              if (useScale) {
                res = Transform.scale(scale: 0.955 + 0.045 * moveT, child: res);
              } else if (slideOffset != Offset.zero) {
                res = FractionalTranslation(
                  translation: Offset(
                    slideOffset.dx * (1.0 - moveT),
                    slideOffset.dy * (1.0 - moveT),
                  ),
                  child: res,
                );
              }
              return Opacity(opacity: fade.clamp(0.0, 1.0), child: res);
            },
          );
        },
        child: child,
      ),
    );
  }
}

/// 用于点赞/投币/收藏/关注与导航栏激活状态的利落微弹图标动画（消除双影重叠闪烁）
class MotionIconPop extends StatelessWidget {
  const MotionIconPop({
    super.key,
    required this.child,
  });

  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (!AppMotion.microInteraction) {
      return child;
    }
    return AnimatedSwitcher(
      duration: AppMotion.scaleDuration(
        const Duration(milliseconds: 165),
        minMs: 55,
        maxMs: 240,
      ),
      reverseDuration: AppMotion.scaleDuration(
        const Duration(milliseconds: 65),
        minMs: 25,
        maxMs: 110,
      ),
      switchInCurve: Curves.linear,
      switchOutCurve: Curves.linear,
      transitionBuilder: (widget, animation) {
        return AnimatedBuilder(
          animation: animation,
          child: widget,
          builder: (context, child) {
            final double v = animation.value.clamp(0.0, 1.0);
            final bool isReversing = animation.status == AnimationStatus.reverse;
            final double scale = isReversing
                ? 0.82 + 0.18 * AppMotion.crispExit.transform(v)
                : 0.80 + 0.20 * AppMotion.popCurve.transform(v);
            final double opacity = isReversing
                ? (v / 0.65).clamp(0.0, 1.0)
                : Curves.easeOut.transform((v / 0.45).clamp(0.0, 1.0));
            return Opacity(
              opacity: opacity.clamp(0.0, 1.0),
              child: Transform.scale(
                scale: scale,
                child: child,
              ),
            );
          },
        );
      },
      child: child,
    );
  }
}
