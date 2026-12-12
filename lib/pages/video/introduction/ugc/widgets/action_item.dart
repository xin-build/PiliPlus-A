import 'package:PiliPlus/common/widgets/custom_arc.dart';
import 'package:PiliPlus/common/widgets/motion_widgets.dart';
import 'package:PiliPlus/utils/app_theme_icons.dart';
import 'package:PiliPlus/utils/extension/theme_ext.dart';
import 'package:PiliPlus/utils/motion_utils.dart';
import 'package:PiliPlus/utils/platform_utils.dart';
import 'package:material_ui/material_ui.dart';

class ActionItem extends StatelessWidget {
  const ActionItem({
    super.key,
    required this.icon,
    this.selectIcon,
    this.onTap,
    this.onLongPress,
    this.text,
    this.selectStatus = false,
    required this.semanticsLabel,
    this.expand = true,
    this.animation,
    this.onStartTriple,
    this.onCancelTriple,
  }) : assert(!selectStatus || selectIcon != null),
       _isThumbsUp = onStartTriple != null;

  final Widget icon;
  final Widget? selectIcon;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final String? text;
  final bool selectStatus;
  final String semanticsLabel;
  final bool expand;
  final Animation<double>? animation;
  final VoidCallback? onStartTriple;
  final void Function([bool])? onCancelTriple;
  final bool _isThumbsUp;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    late final primary = !expand && colorScheme.isLight
        ? colorScheme.inversePrimary
        : colorScheme.primary;
    final rawIcon = icon;
    final Color? explicitColor = rawIcon is Icon
        ? rawIcon.color
        : (rawIcon is DesignThemeIcon ? rawIcon.color : null);
    Widget child = MotionIconPop(
      child: KeyedSubtree(
        key: ValueKey<bool>(selectStatus),
        child: DesignThemeIcon.adapt(
          selectStatus ? selectIcon! : rawIcon,
          selected: selectStatus,
          size: 18,
          color: selectStatus ? primary : explicitColor ?? colorScheme.outline,
        ),
      ),
    );

    if (animation != null) {
      child = Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.center,
        children: [
          AnimatedBuilder(
            animation: animation!,
            builder: (context, child) =>
                Arc(size: 28, color: primary, progress: -animation!.value),
          ),
          child,
        ],
      );
    } else {
      child = SizedBox.square(dimension: 28, child: child);
    }

    child = MotionPressScale(
      pressedScale: 0.94,
      enabled: AppMotion.microInteraction,
      child: Material(
        type: .transparency,
        child: InkWell(
          borderRadius: const .all(.circular(6)),
          onTap: _isThumbsUp ? null : onTap,
          onLongPress: _isThumbsUp ? null : onLongPress,
          onSecondaryTap: PlatformUtils.isMobile || _isThumbsUp
              ? null
              : onLongPress,
          onTapDown: _isThumbsUp ? (_) => onStartTriple!() : null,
          onTapUp: _isThumbsUp ? (_) => onCancelTriple!(true) : null,
          onTapCancel: _isThumbsUp ? onCancelTriple : null,
          child: expand
              ? Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [child, _buildText(theme)],
                )
              : child,
        ),
      ),
    );
    return expand ? Expanded(child: child) : child;
  }

  Widget _buildText(ThemeData theme) {
    final hasText = text != null;
    final child = Text(
      hasText ? text! : '-',
      key: hasText ? ValueKey(text!) : null,
      style: TextStyle(
        color: selectStatus
            ? theme.colorScheme.primary
            : theme.colorScheme.outline,
        fontSize: theme.textTheme.labelSmall!.fontSize,
      ),
    );
    if (hasText) {
      return AnimatedSwitcher(
        duration: AppMotion.shortDuration,
        switchInCurve: AppMotion.popCurve,
        switchOutCurve: AppMotion.crispExit,
        transitionBuilder: (child, animation) =>
            ScaleTransition(scale: animation, child: child),
        child: child,
      );
    }
    return child;
  }
}
