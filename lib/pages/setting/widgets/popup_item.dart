import 'dart:ui' show PointerDeviceKind;

import 'package:PiliPlus/common/widgets/flutter/list_tile.dart';
import 'package:PiliPlus/models/common/enum_with_label.dart';
import 'package:PiliPlus/utils/app_theme_icons.dart';
import 'package:PiliPlus/utils/design_style.dart';
import 'package:PiliPlus/utils/motion_utils.dart';
import 'package:PiliPlus/utils/platform_utils.dart';
import 'package:material_ui/material_ui.dart' hide ListTile;

typedef PopupMenuItemSelected<T> = void Function(
  T value,
  VoidCallback setState,
);

List<PopupMenuEntry<T>> enumItemBuilder<T extends EnumWithLabel>(
  Iterable<T> items,
) => items.map((e) => PopupMenuItem(value: e, child: Text(e.label))).toList();

enum DescPosType { subtitle, title, trailing }

class PopupListTile<T> extends StatefulWidget {
  const PopupListTile({
    super.key,
    this.dense,
    this.safeArea = true,
    this.enabled = true,
    this.leading,
    required this.title,
    this.descPosType = .subtitle,
    required this.value,
    required this.itemBuilder,
    required this.onSelected,
    this.titleStyle,
    this.descStyle,
  });

  final bool? dense;
  final bool safeArea;
  final bool enabled;
  final Widget? leading;
  final Widget title;

  final DescPosType descPosType;
  final ValueGetter<(T, String)> value;
  final PopupMenuItemBuilder<T> itemBuilder;
  final PopupMenuItemSelected<T> onSelected;
  final TextStyle? titleStyle;
  final TextStyle? descStyle;

  @override
  State<PopupListTile<T>> createState() => _PopupListTileState<T>();
}

class _PopupListTileState<T> extends State<PopupListTile<T>> {
  final _key = PlatformUtils.isDesktop ? null : GlobalKey();
  TapUpDetails? _lastTapUp;

  void _showButtonMenu(TapUpDetails details, T value) {
    final thisOffset = details.globalPosition - details.localPosition;
    final double dx;
    if (PlatformUtils.isDesktop) {
      dx = details.globalPosition.dx + 1;
    } else {
      final thisBox = context.findRenderObject();
      final titleBox = _key!.currentContext!.findRenderObject() as RenderBox;
      final titleOffset = titleBox.localToGlobal(.zero, ancestor: thisBox);
      dx = thisOffset.dx + titleOffset.dx;
    }
    showMenu<T>(
      context: context,
      position: RelativeRect.fromLTRB(dx, thisOffset.dy + 5, dx, 0),
      popUpAnimationStyle: AppMotion.popupAnimStyle,
      items: widget.itemBuilder(context),
      initialValue: value,
      requestFocus: false,
    ).then<void>((newValue) {
      if (!mounted) return;
      if (newValue == null || newValue == value) return;
      widget.onSelected(newValue, _refresh);
    });
  }

  void _refresh() {
    if (mounted) {
      setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final (value, descStr) = widget.value();
    Widget title = KeyedSubtree(key: _key, child: widget.title);
    Widget? subtitle;
    Widget? trailing;
    final desc = Text(
      descStr,
      style: (widget.descStyle ?? theme.textTheme.labelMedium!).copyWith(
        color: widget.enabled ? cs.secondary : theme.disabledColor,
      ),
    );
    final tokens = AppDesign.of(context);
    final Widget trailingIcon = DesignThemeIcon(
      role: AppIconRole.unfoldMore,
      size: tokens.isFluent ? 15 : 17,
      color: widget.enabled ? cs.onSurfaceVariant : cs.outline,
    );
    switch (widget.descPosType) {
      case DescPosType.subtitle:
        subtitle = desc;
        trailing = trailingIcon;
      case DescPosType.title:
        title = Row(
          spacing: 12,
          mainAxisSize: .min,
          children: [title, desc],
        );
      case DescPosType.trailing:
        trailing = Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            desc,
            const SizedBox(width: 4),
            DesignThemeIcon(
              role: AppIconRole.unfoldMore,
              size: 16,
              color: widget.enabled ? cs.secondary : theme.disabledColor,
            ),
          ],
        );
    }
    final IconData? leadingData = widget.leading == null
        ? null
        : DesignThemeIcon.extractIconData(widget.leading!);
    final leadingIcon = widget.leading == null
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
                        size: tokens.isFluent ? 18 : 20,
                        color: cs.onSurfaceVariant,
                      ),
                      child: DesignThemeIcon.adapt(widget.leading!),
                    ),
                  ),
                ));
    if (!tokens.isMaterial) {
      return Builder(
        builder: (itemCtx) => GestureDetector(
          behavior: HitTestBehavior.translucent,
          onTapUp: widget.enabled ? (d) => _lastTapUp = d : null,
          child: DesignInteractive(
            borderRadius: BorderRadius.all(Radius.circular(tokens.controlRadius)),
            enablePressScale: true,
            onTap: widget.enabled
                ? () {
                    final details = _lastTapUp ??
                        (() {
                          final box = itemCtx.findRenderObject() as RenderBox?;
                          final gp = box != null
                              ? box.localToGlobal(
                                  Offset(box.size.width * 0.5, box.size.height),
                                )
                              : Offset.zero;
                          return TapUpDetails(
                            kind: PointerDeviceKind.touch,
                            globalPosition: gp,
                            localPosition: Offset.zero,
                          );
                        })();
                    _lastTapUp = null;
                    _showButtonMenu(details, value);
                  }
                : null,
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: tokens.isMiuix ? 18 : 16,
                vertical: tokens.isMiuix ? 13 : 11,
              ),
              child: Row(
                children: [
                  if (leadingIcon != null) ...[
                    leadingIcon,
                    SizedBox(width: tokens.isMiuix ? 14 : 12),
                  ],
                  Expanded(
                    child: widget.descPosType == DescPosType.subtitle &&
                            subtitle != null
                        ? Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              DefaultTextStyle(
                                style:
                                    widget.titleStyle ??
                                    theme.textTheme.titleMedium!.copyWith(
                                      fontSize: tokens.isMiuix ? 15.5 : 14,
                                      fontWeight: FontWeight.w500,
                                    ),
                                child: title,
                              ),
                              const SizedBox(height: 2),
                              subtitle,
                            ],
                          )
                        : DefaultTextStyle(
                            style:
                                widget.titleStyle ??
                                theme.textTheme.titleMedium!.copyWith(
                                  fontSize: tokens.isMiuix ? 15.5 : 14,
                                  fontWeight: FontWeight.w500,
                                ),
                            child: title,
                          ),
                  ),
                  if (trailing != null) ...[
                    const SizedBox(width: 10),
                    trailing,
                  ],
                ],
              ),
            ),
          ),
        ),
      );
    }
    return ListTile(
      dense: widget.dense,
      safeArea: widget.safeArea,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      enabled: widget.enabled,
      onTapUp: (details) => _showButtonMenu(details, value),
      leading: leadingIcon,
      title: title,
      titleTextStyle:
          widget.titleStyle ??
          theme.textTheme.titleMedium?.copyWith(
            fontSize: 15,
            fontWeight: FontWeight.w500,
          ),
      subtitle: subtitle,
      trailing: trailing,
    );
  }
}
