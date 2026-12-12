import 'package:PiliPlus/common/widgets/dialog/dialog.dart';
import 'package:PiliPlus/common/widgets/flutter/list_tile.dart';
import 'package:PiliPlus/utils/app_theme_icons.dart';
import 'package:PiliPlus/utils/design_style.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:material_ui/material_ui.dart' hide ListTile;

class SetSwitchItem extends StatefulWidget {
  final String title;
  final String? subtitle;
  final ValueGetter<String>? getSubtitle;
  final String setKey;
  final bool defaultVal;
  final ValueChanged<bool>? onChanged;
  final bool needReboot;
  final Widget? leading;
  final void Function(BuildContext context)? onTap;
  final EdgeInsetsGeometry? contentPadding;
  final TextStyle? titleStyle;
  final bool isSplit;

  const SetSwitchItem({
    super.key,
    required this.title,
    this.subtitle,
    this.getSubtitle,
    required this.setKey,
    this.defaultVal = false,
    this.onChanged,
    this.needReboot = false,
    this.leading,
    this.onTap,
    this.contentPadding,
    this.titleStyle,
    this.isSplit = false,
  });

  @override
  State<SetSwitchItem> createState() => _SetSwitchItemState();
}

class _SetSwitchItemState extends State<SetSwitchItem> {
  late bool val;

  void _setVal() {
    final raw = GStorage.setting.get(
      widget.setKey,
      defaultValue: widget.defaultVal,
    );
    val = raw is bool ? raw : widget.defaultVal;
  }

  @override
  void didUpdateWidget(SetSwitchItem oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.setKey != widget.setKey) {
      _setVal();
    }
  }

  @override
  void initState() {
    super.initState();
    _setVal();
  }

  Future<void> switchChange([bool? value]) async {
    val = value ?? !val;

    if (val && widget.setKey == SettingBoxKey.badCertificateCallback) {
      val = await showConfirmDialog(
        context: context,
        title: const Text('确定禁用 SSL 证书验证？'),
        content: const Text('禁用容易受到中间人攻击'),
      );
      if (!val) return;
    }

    await GStorage.setting.put(widget.setKey, val);

    widget.onChanged?.call(val);
    if (widget.needReboot) SmartDialog.showToast('重启生效');
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final titleStyle =
        widget.titleStyle ??
        theme.textTheme.titleMedium!.copyWith(
          fontSize: 15,
          fontWeight: FontWeight.w500,
          color: widget.onTap != null && !val ? cs.outline : null,
        );
    final subTitleStyle = theme.textTheme.labelMedium!.copyWith(
      color: cs.outline,
    );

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
                  color: val ? cs.primary : cs.onSurfaceVariant,
                ),
                child: DesignThemeIcon.adapt(widget.leading!, selected: val),
              ),
            ),
          );

    final tokens = AppDesign.of(context);
    final switchBtn = DesignSwitch(
      value: val,
      onChanged: switchChange,
      compact: true,
    );

    final subtitle = widget.getSubtitle?.call() ?? widget.subtitle;
    final hasSubAction = widget.onTap != null;

    Widget child(Widget? trailing) {
      if (!tokens.isMaterial) {
        final effectiveTrailing =
            trailing ??
            (widget.isSplit && hasSubAction
                ? DesignThemeIcon(
                    role: AppIconRole.tune,
                    size: tokens.isFluent ? 16 : 18,
                    color: val ? cs.primary : cs.outline,
                  )
                : null);
        final Widget? styledLeading = widget.leading == null
            ? null
            : (leadingData != null
                  ? DesignSettingIconBadge(
                      icon: leadingData,
                      active: val,
                      boxed: false,
                    )
                  : SizedBox(
                      width: 24,
                      child: Center(
                        child: IconTheme(
                          data: IconThemeData(
                            size: tokens.isFluent ? 18 : 19,
                            color: val ? cs.primary : cs.onSurfaceVariant,
                          ),
                          child: DesignThemeIcon.adapt(
                            widget.leading!,
                            selected: val,
                          ),
                        ),
                      ),
                    ));
        return DesignInteractive(
          onTap: hasSubAction ? () => widget.onTap!(context) : switchChange,
          borderRadius: BorderRadius.all(
            Radius.circular(tokens.controlRadius),
          ),
          enablePressScale: true,
          child: Padding(
            padding:
                widget.contentPadding ??
                EdgeInsets.symmetric(
                  horizontal: tokens.isMiuix ? 18 : 16,
                  vertical: tokens.isMiuix ? 12 : 10,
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
                      Text(
                        widget.title,
                        style: titleStyle.copyWith(
                          fontSize: tokens.isMiuix
                              ? 15.5
                              : (tokens.isFluent ? 14 : 15),
                        ),
                      ),
                      if (subtitle != null) ...[
                        const SizedBox(height: 2),
                        Text(subtitle, style: subTitleStyle),
                      ],
                    ],
                  ),
                ),
                if (effectiveTrailing != null) ...[
                  const SizedBox(width: 10),
                  effectiveTrailing,
                ],
              ],
            ),
          ),
        );
      }

      return ListTile(
        contentPadding:
            widget.contentPadding ??
            const EdgeInsets.symmetric(horizontal: 16),
        enabled: true,
        onTap: hasSubAction ? () => widget.onTap!(context) : switchChange,
        title: Text(widget.title, style: titleStyle),
        subtitle: subtitle != null
            ? Text(subtitle, style: subTitleStyle)
            : null,
        leading: leadingIcon,
        trailing:
            trailing ??
            (widget.isSplit && hasSubAction
                ? DesignThemeIcon(
                    role: AppIconRole.tune,
                    selected: val,
                    size: 18,
                    color: val ? cs.primary : cs.outline,
                  )
                : null),
      );
    }

    if (widget.isSplit) {
      return Row(
        children: [
          Expanded(child: child(null)),
          SizedBox(
            height: 28,
            child: VerticalDivider(
              width: 1,
              color: cs.outline.withValues(alpha: .3),
            ),
          ),
          Padding(
            padding: const .only(left: 10, right: 14),
            child: switchBtn,
          ),
        ],
      );
    }

    return child(switchBtn);
  }
}
