import 'package:PiliPlus/utils/design_style.dart';
import 'package:PiliPlus/utils/platform_utils.dart';
import 'package:material_ui/material_ui.dart';

class SearchText extends StatelessWidget {
  final String text;
  final ValueChanged<String>? onTap;
  final ValueChanged<String>? onLongPress;
  final double? fontSize;
  final Color? bgColor;
  final Color? textColor;
  final TextAlign? textAlign;
  final double? height;
  final EdgeInsets padding;
  final BorderRadius borderRadius;
  final int? maxLines;
  final TextOverflow? overflow;

  const SearchText({
    super.key,
    required this.text,
    this.onTap,
    this.onLongPress,
    this.fontSize,
    this.bgColor,
    this.textColor,
    this.textAlign,
    this.height,
    this.padding = const .symmetric(horizontal: 11, vertical: 5),
    this.borderRadius = const .all(.circular(6)),
    this.maxLines,
    this.overflow,
  });

  @override
  Widget build(BuildContext context) {
    late final colorScheme = ColorScheme.of(context);
    final tokens = AppDesign.of(context);
    final hasLongPress = onLongPress != null;
    final Color defaultBg = tokens.isFluent
        ? tokens.sidebarColor
        : (tokens.isMiuix
              ? tokens.elevatedFillColor
              : colorScheme.onInverseSurface);
    final ShapeBorder? chipShape = tokens.isFluent
        ? RoundedRectangleBorder(
            borderRadius: borderRadius,
            side: BorderSide(color: tokens.hairlineColor),
          )
        : (tokens.useSquircle
              ? RoundedSuperellipseBorder(borderRadius: borderRadius)
              : null);
    return Semantics(
      button: onTap != null,
      child: DesignInteractive(
        backgroundColor: bgColor ?? defaultBg,
        borderRadius: borderRadius,
        shape: chipShape,
        onTap: onTap == null ? null : () => onTap?.call(text),
        onLongPress: hasLongPress ? () => onLongPress!(text) : null,
        onSecondaryTap: hasLongPress && !PlatformUtils.isMobile
            ? () => onLongPress!(text)
            : null,
        child: Padding(
          padding: padding,
          child: Text(
            text,
            maxLines: maxLines,
            overflow: overflow,
            textAlign: textAlign,
            style: TextStyle(
              fontSize: fontSize,
              height: height,
              color: textColor ?? colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      ),
    );
  }
}
