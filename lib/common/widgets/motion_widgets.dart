import 'dart:async';

import 'package:PiliPlus/utils/motion_utils.dart';
import 'package:material_ui/material_ui.dart';

/// Only the translation changes per frame. FadeTransition keeps the page's
/// display list below the moving transform; never rescale a full list of text.
class PanelEntrance extends StatelessWidget {
  const PanelEntrance({
    super.key,
    required this.animation,
    required this.travel,
    required this.curve,
    required this.child,
  });

  final Animation<double> animation;
  final Offset travel;
  final Curve curve;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final progress =
        MediaQuery.disableAnimationsOf(context) || !AppMotion.enabled
        ? kAlwaysCompleteAnimation
        : animation;
    return AnimatedBuilder(
      animation: progress,
      child: FadeTransition(
        opacity: progress
            .drive(
              CurveTween(
                curve: const Interval(0, .32, curve: Curves.easeOutCubic),
              ),
            )
            .drive(Tween<double>(begin: .46, end: 1)),
        child: RepaintBoundary(child: child),
      ),
      builder: (context, body) => Transform.translate(
        offset: travel * (1 - curve.transform(progress.value)),
        child: body,
      ),
    );
  }
}

/// 轻量级列表/容器首次呈现入场动效包装器（支持去重 key 避免长列表回滑重播，结束后保留原内容及其状态）。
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
  Timer? _delayTimer;
  MotionListStyle _style = MotionListStyle.none;
  bool _initialized = false;

  Object? get _effectiveTrackKey =>
      widget.trackKey ??
      (widget.key is ValueKey ? (widget.key as ValueKey).value : null);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final disabled = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (_initialized) {
      if (disabled) {
        _delayTimer?.cancel();
        _ctr?.value = 1;
      }
      return;
    }
    _initialized = true;
    final key = _effectiveTrackKey;
    if (disabled ||
        !AppMotion.listAnimation ||
        MotionFadeSlideItem._hasPlayed(key))
      return;
    final duration = AppMotion.scaleDuration(
      const Duration(milliseconds: 210),
      minMs: 70,
      maxMs: 310,
    );
    if (duration == Duration.zero) return;
    MotionFadeSlideItem._markPlayed(key);
    _style = AppMotion.listStyle;
    final ctr = _ctr = AnimationController(vsync: this, duration: duration);
    final delay = widget.stagger
        ? computeStaggerDelay(widget.index)
        : Duration.zero;
    if (delay == Duration.zero) {
      ctr.forward();
    } else {
      _delayTimer = Timer(delay, ctr.forward);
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
    if (ctr == null) return widget.child;
    // A completed controller is idle. Removing the wrappers here would dispose
    // and remount the card, including its images, focus and local state.
    final content = FadeTransition(
      opacity: ctr.drive(
        CurveTween(curve: const Interval(0, .5, curve: Curves.easeOut)),
      ),
      child: widget.child,
    );
    return switch (_style) {
      MotionListStyle.none || MotionListStyle.fadeOnly => content,
      MotionListStyle.scaleFade => ScaleTransition(
        scale: ctr
            .drive(CurveTween(curve: AppMotion.popCurve))
            .drive(Tween<double>(begin: .96, end: 1)),
        child: content,
      ),
      MotionListStyle.fadeSlide => SlideTransition(
        position: ctr
            .drive(CurveTween(curve: AppMotion.decelerateCurve))
            .drive(Tween(begin: const Offset(0, .03), end: Offset.zero)),
        child: content,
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

class _DerivedAnimation<T> extends Animation<T>
    with AnimationWithParentMixin<double> {
  _DerivedAnimation(this.parent, this._evaluate);

  @override
  final Animation<double> parent;
  final T Function(Animation<double> parent) _evaluate;

  @override
  T get value => _evaluate(parent);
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
          final isolated = RepaintBoundary(child: widget);
          final fadeAnim = _DerivedAnimation<double>(animation, (anim) {
            final v = anim.value.clamp(0.0, 1.0);
            final isReversing = anim.status == AnimationStatus.reverse;
            if (AppMotion.isReduced) {
              return isReversing ? v : ((v - 0.28) / 0.72).clamp(0.0, 1.0);
            }
            // 严格分时门控：旧视图前 28% 彻底退出，新视图在 28% 之后淡入，杜绝文字双影重叠
            return (isReversing
                    ? Curves.easeOut.transform(v)
                    : Curves.easeOutCubic.transform(
                        ((v - 0.28) / 0.48).clamp(0.0, 1.0),
                      ))
                .clamp(0.0, 1.0);
          });
          if (AppMotion.isReduced) {
            return FadeTransition(opacity: fadeAnim, child: isolated);
          }
          Widget res = isolated;
          if (useScale) {
            final scaleAnim = _DerivedAnimation<double>(animation, (anim) {
              final v = anim.value.clamp(0.0, 1.0);
              final isReversing = anim.status == AnimationStatus.reverse;
              final moveT = isReversing
                  ? AppMotion.crispExit.transform(v)
                  : AppMotion.popCurve.transform(
                      ((v - 0.24) / 0.76).clamp(0.0, 1.0),
                    );
              return 0.955 + 0.045 * moveT;
            });
            res = ScaleTransition(scale: scaleAnim, child: res);
          } else if (slideOffset != Offset.zero) {
            final offsetAnim = _DerivedAnimation<Offset>(animation, (anim) {
              final v = anim.value.clamp(0.0, 1.0);
              final isReversing = anim.status == AnimationStatus.reverse;
              final moveT = isReversing
                  ? AppMotion.crispExit.transform(v)
                  : AppMotion.popCurve.transform(
                      ((v - 0.24) / 0.76).clamp(0.0, 1.0),
                    );
              return Offset(
                slideOffset.dx * (1.0 - moveT),
                slideOffset.dy * (1.0 - moveT),
              );
            });
            res = SlideTransition(position: offsetAnim, child: res);
          }
          return FadeTransition(opacity: fadeAnim, child: res);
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
        final fadeAnim = _DerivedAnimation<double>(animation, (anim) {
          final v = anim.value.clamp(0.0, 1.0);
          final isReversing = anim.status == AnimationStatus.reverse;
          return (isReversing
                  ? (v / 0.65).clamp(0.0, 1.0)
                  : Curves.easeOut.transform((v / 0.45).clamp(0.0, 1.0)))
              .clamp(0.0, 1.0);
        });
        final scaleAnim = _DerivedAnimation<double>(animation, (anim) {
          final v = anim.value.clamp(0.0, 1.0);
          final isReversing = anim.status == AnimationStatus.reverse;
          return isReversing
              ? 0.82 + 0.18 * AppMotion.crispExit.transform(v)
              : 0.80 + 0.20 * AppMotion.popCurve.transform(v);
        });
        return FadeTransition(
          opacity: fadeAnim,
          child: ScaleTransition(
            scale: scaleAnim,
            child: widget,
          ),
        );
      },
      child: child,
    );
  }
}
