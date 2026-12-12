import 'package:PiliPlus/common/widgets/flutter/list_tile.dart';
import 'package:PiliPlus/utils/app_theme_icons.dart';
import 'package:PiliPlus/utils/design_style.dart';
import 'package:material_ui/material_ui.dart' hide ListTile;

class NormalItem extends StatefulWidget {
  final String? title;
  final ValueGetter<String>? getTitle;
  final String? subtitle;
  final ValueGetter<String>? getSubtitle;
  final Widget? leading;
  final Widget Function(ThemeData theme)? getTrailing;
  final void Function(BuildContext context, VoidCallback setState)? onTap;
  final EdgeInsetsGeometry? contentPadding;
  final TextStyle? titleStyle;

  const NormalItem({
    this.title,
    this.getTitle,
    this.subtitle,
    this.getSubtitle,
    this.leading,
    this.getTrailing,
    this.onTap,
    this.contentPadding,
    this.titleStyle,
    super.key,
  }) : assert(title != null || getTitle != null);

  @override
  State<NormalItem> createState() => _NormalItemState();
}

class _NormalItemState extends State<NormalItem> {
  @override
  Widget build(BuildContext context) {
    late final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final tokens = AppDesign.of(context);
    Widget? subtitle;
    if ((widget.subtitle ?? widget.getSubtitle?.call()) case final text?) {
      subtitle = Text(
        text,
        style: theme.textTheme.labelMedium!.copyWith(
          color: cs.outline,
        ),
      );
    }
    final IconData? leadingData = widget.leading == null
        ? null
        : DesignThemeIcon.extractIconData(widget.leading!);
    final leadingIcon = widget.leading == null
        ? null
        : SizedBox(
            width: 28,
            child: Center(
              child: IconTheme(
                data: IconThemeData(
                  size: 21,
                  color: cs.onSurfaceVariant,
                ),
                child: DesignThemeIcon.adapt(widget.leading!),
              ),
            ),
          );
    final titleWidget = Text(
      widget.title ?? widget.getTitle!(),
      style:
          widget.titleStyle ??
          theme.textTheme.titleMedium!.copyWith(
            fontSize: tokens.isMiuix ? 15.5 : (tokens.isFluent ? 14 : 15),
            fontWeight: FontWeight.w500,
          ),
    );

    final trailingWidget =
        widget.getTrailing?.call(theme) ??
        (widget.onTap != null
            ? DesignThemeIcon(
                role: AppIconRole.chevronRight,
                size: tokens.isFluent ? 15 : 19,
                color: cs.outline,
              )
            : null);

    if (!tokens.isMaterial) {
      final Widget? styledLeading = widget.leading == null
          ? null
          : (leadingData != null
                ? DesignSettingIconBadge(
                    icon: leadingData,
                    boxed: false,
                  )
                : SizedBox(
                    width: 24,
                    child: Center(
                      child: IconTheme(
                        data: IconThemeData(
                          size: tokens.isFluent ? 18 : 19,
                          color: cs.onSurfaceVariant,
                        ),
                        child: DesignThemeIcon.adapt(widget.leading!),
                      ),
                    ),
                  ));
      return DesignInteractive(
        onTap: widget.onTap == null ? null : () => widget.onTap!(context, refresh),
        borderRadius: BorderRadius.all(Radius.circular(tokens.controlRadius)),
        enablePressScale: true,
        child: Padding(
          padding:
              widget.contentPadding ??
              EdgeInsets.symmetric(
                horizontal: tokens.isMiuix ? 18 : 16,
                vertical: tokens.isMiuix ? 13 : 11,
              ),
          child: Row(
            children: [
              if (styledLeading != null) ...[
                styledLeading,
                SizedBox(width: tokens.isMiuix ? 14 : 12),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    titleWidget,
                    if (subtitle != null) ...[
                      const SizedBox(height: 2),
                      subtitle,
                    ],
                  ],
                ),
              ),
              if (trailingWidget != null) ...[
                const SizedBox(width: 10),
                trailingWidget,
              ],
            ],
          ),
        ),
      );
    }

    return ListTile(
      contentPadding:
          widget.contentPadding ??
          const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      onTap: widget.onTap == null
          ? null
          : () => widget.onTap!(context, refresh),
      title: titleWidget,
      subtitle: subtitle,
      leading: leadingIcon,
      trailing: trailingWidget,
    );
  }

  void refresh() {
    if (mounted) {
      setState(() {});
    }
  }
}
