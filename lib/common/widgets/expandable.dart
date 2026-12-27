import 'package:PiliPlus/utils/motion_utils.dart';
import 'package:material_ui/material_ui.dart';

class ExpandablePanel extends StatelessWidget {
  final bool expand;

  final Widget collapsed;

  final Widget expanded;

  const ExpandablePanel({
    super.key,
    required this.expand,
    required this.collapsed,
    required this.expanded,
  });

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context) || AppMotion.isReduced) {
      return expand ? expanded : collapsed;
    }
    return AnimatedCrossFade(
      alignment: Alignment.topLeft,
      firstChild: collapsed,
      secondChild: expanded,
      sizeCurve: Curves.easeInOutCubic,
      firstCurve: const Interval(0, .6),
      secondCurve: const Interval(.25, 1, curve: Curves.easeOut),
      crossFadeState: expand ? .showSecond : .showFirst,
      duration: AppMotion.scaleDuration(const Duration(milliseconds: 280)),
      reverseDuration: AppMotion.mediumDuration,
    );
  }
}

/// Avoid layout, paint and hit tests for a collapsed description. Reversing
/// mid-transition continues from the currently displayed fraction.
class MotionDisclosure extends StatelessWidget {
  const MotionDisclosure({
    super.key,
    required this.expanded,
    required this.child,
  });
  final bool expanded;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final duration =
        MediaQuery.disableAnimationsOf(context) || AppMotion.isReduced
        ? Duration.zero
        : AppMotion.scaleDuration(Duration(milliseconds: expanded ? 290 : 210));
    final value = expanded ? 1.0 : 0.0;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: value, end: value),
      curve: Curves.easeInOutCubic,
      duration: duration,
      child: child,
      builder: (context, t, child) {
        if (t <= 0) return const SizedBox.shrink();
        return IgnorePointer(
          ignoring: !expanded,
          child: ClipRect(
            child: Align(
              alignment: Alignment.topLeft,
              heightFactor: t,
              child: Opacity(
                opacity: (t * 1.8).clamp(0, 1),
                child: Transform.translate(
                  offset: Offset(0, (1 - t) * 8),
                  child: child,
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
