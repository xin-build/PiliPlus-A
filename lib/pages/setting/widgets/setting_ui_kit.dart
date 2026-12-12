import 'dart:math' as math;

import 'package:PiliPlus/utils/app_theme_icons.dart';
import 'package:PiliPlus/utils/design_style.dart';
import 'package:material_ui/material_ui.dart';

/// 设置页统一视觉规范组件库
///
/// 统一所有设置一级/二级页面及弹层的卡片圆角、边框层级、图标徽章与响应式留白。
abstract final class SettingUiStyle {
  static const double cardRadius = 16.0;
  static const double bannerRadius = 16.0;
  static const double badgeRadius = 10.0;
  static const double maxContentWidth = 760.0;

  static RoundedRectangleBorder cardShape(
    ColorScheme colorScheme, {
    double radius = cardRadius,
    double borderAlpha = 0.18,
  }) {
    return RoundedRectangleBorder(
      borderRadius: BorderRadius.all(Radius.circular(radius)),
      side: BorderSide(
        color: colorScheme.outlineVariant.withValues(alpha: borderAlpha),
      ),
    );
  }

  static EdgeInsets responsiveHorizontalPadding(
    double availableWidth, {
    EdgeInsets viewPadding = EdgeInsets.zero,
    bool includeViewPadding = true,
    double wideBreakpoint = 820.0,
    double mobileMargin = 12.0,
  }) {
    if (availableWidth >= wideBreakpoint) {
      final side = math.max(
        mobileMargin,
        (availableWidth - maxContentWidth) / 2,
      );
      return EdgeInsets.only(left: side, right: side);
    }
    return EdgeInsets.only(
      left: mobileMargin + (includeViewPadding ? viewPadding.left : 0),
      right: mobileMargin + (includeViewPadding ? viewPadding.right : 0),
    );
  }
}

/// 响应式居中滚动容器，桌面端自动收敛至 [SettingUiStyle.maxContentWidth]。
class SettingResponsiveBody extends StatelessWidget {
  const SettingResponsiveBody({
    super.key,
    required this.children,
    this.topPadding = 10,
    this.bottomPadding = 28,
    this.includeViewPadding = true,
  });

  final List<Widget> children;
  final double topPadding;
  final double bottomPadding;
  final bool includeViewPadding;

  @override
  Widget build(BuildContext context) {
    final viewPadding = MediaQuery.viewPaddingOf(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final hPad = SettingUiStyle.responsiveHorizontalPadding(
          constraints.maxWidth,
          viewPadding: viewPadding,
          includeViewPadding: includeViewPadding,
        );
        return ListView(
          padding: EdgeInsets.fromLTRB(
            hPad.left,
            topPadding,
            hPad.right,
            bottomPadding + viewPadding.bottom,
          ),
          children: children,
        );
      },
    );
  }
}

/// 设置分组标题
class SettingSectionHeader extends StatelessWidget {
  const SettingSectionHeader({
    super.key,
    required this.title,
    this.icon,
    this.trailing,
    this.padding = const EdgeInsets.fromLTRB(6, 16, 6, 8),
  });

  final String title;
  final IconData? icon;
  final Widget? trailing;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final cs = ColorScheme.of(context);
    final tokens = AppDesign.of(context);
    final Widget headerBody;
    if (tokens.isMiuix) {
      headerBody = Row(
        children: [
          Expanded(
            child: Text(
              title,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                letterSpacing: 0.3,
                color: cs.onSurfaceVariant,
              ),
            ),
          ),
          ?trailing,
        ],
      );
    } else if (tokens.isFluent) {
      headerBody = Row(
        children: [
          if (icon != null) ...[
            DesignThemeIcon(icon: icon, size: 16, color: cs.onSurfaceVariant),
            const SizedBox(width: 8),
          ],
          Expanded(
            child: Text(
              title,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: cs.onSurface,
              ),
            ),
          ),
          ?trailing,
        ],
      );
    } else {
      headerBody = Row(
        children: [
          if (icon != null) ...[
            DesignThemeIcon(icon: icon, size: 17, color: cs.primary),
            const SizedBox(width: 8),
          ],
          Expanded(
            child: Text(
              title,
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.2,
                color: cs.primary,
              ),
            ),
          ),
          ?trailing,
        ],
      );
    }
    return Padding(
      padding: tokens.isMiuix
          ? const EdgeInsets.fromLTRB(16, 16, 12, 6)
          : padding,
      child: headerBody,
    );
  }
}

/// 统一的 Material 3 轻量原生图标容器（无多余外框底色，贴合应用原生列表视觉）
class SettingIconBadge extends StatelessWidget {
  const SettingIconBadge({
    super.key,
    required this.icon,
    this.color,
    this.size = 28,
    this.iconSize = 21,
  });

  final IconData icon;
  final Color? color;
  final double size;
  final double iconSize;

  @override
  Widget build(BuildContext context) {
    final tokens = AppDesign.of(context);
    final tint = color ?? ColorScheme.of(context).onSurfaceVariant;
    if (tokens.isMiuix && size >= 28) {
      final accent = color ?? ColorScheme.of(context).primary;
      return Container(
        width: size,
        height: size,
        decoration: ShapeDecoration(
          color: accent.withValues(alpha: 0.13),
          shape: const RoundedSuperellipseBorder(
            borderRadius: BorderRadius.all(Radius.circular(9)),
          ),
        ),
        child: Center(
          child: DesignThemeIcon(
            icon: icon,
            size: math.min(iconSize, 17.5),
            color: accent,
          ),
        ),
      );
    }
    return SizedBox(
      width: size,
      height: size,
      child: Center(
        child: DesignThemeIcon(
          icon: icon,
          size: tokens.isFluent ? math.min(iconSize, 18.5) : iconSize,
          color: tint,
        ),
      ),
    );
  }
}

/// 统一设计体系分组容器：
/// - Material：M3 圆角分组卡片 + 轻细分割线
/// - Miuix：HyperOS 无框高对比连续超椭圆块（20px）+ 对齐文字起点软微线
/// - Fluent：WinUI 3 SettingsCard 堆叠独立卡片（1px CardStroke 描边 + 4px 间距，无单卡强行粘连）
class SettingGroupCard extends StatelessWidget {
  const SettingGroupCard({
    super.key,
    required this.children,
    this.margin = EdgeInsets.zero,
    this.showDividers = true,
    this.padding = EdgeInsets.zero,
    this.color,
    this.radius = SettingUiStyle.cardRadius,
  });

  final List<Widget> children;
  final EdgeInsetsGeometry margin;
  final bool showDividers;
  final EdgeInsetsGeometry padding;
  final Color? color;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final cs = ColorScheme.of(context);
    final tokens = AppDesign.of(context);
    final double effectiveRadius = radius == SettingUiStyle.cardRadius
        ? tokens.cardRadius
        : radius;

    // Fluent 且为标准设置列表（showDividers == true）时，拆分为 Windows 11 原生堆叠独立 SettingsCard
    if (tokens.isFluent && showDividers && children.length > 1) {
      return Padding(
        padding: margin,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (int i = 0; i < children.length; i++) ...[
              DecoratedBox(
                decoration: ShapeDecoration(
                  color: color ?? tokens.cardColor,
                  shape: tokens.cardShape(radius: 6.0),
                ),
                child: ClipRRect(
                  borderRadius: const BorderRadius.all(Radius.circular(5.5)),
                  child: children[i],
                ),
              ),
              if (i != children.length - 1) const SizedBox(height: 4),
            ],
          ],
        ),
      );
    }

    final spaced = <Widget>[];
    for (int i = 0; i < children.length; i++) {
      spaced.add(children[i]);
      if (showDividers && i < children.length - 1) {
        spaced.add(
          Divider(
            height: 1,
            indent: tokens.isFluent ? 0 : (tokens.isMiuix ? 62 : 16),
            endIndent: tokens.isFluent ? 0 : (tokens.isMiuix ? 18 : 16),
            color: tokens.isFluent
                ? tokens.hairlineColor
                : cs.outlineVariant.withValues(alpha: tokens.isMiuix ? 0.14 : 0.28),
          ),
        );
      }
    }

    final body = padding == EdgeInsets.zero
        ? Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: spaced,
          )
        : Padding(
            padding: padding,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: spaced,
            ),
          );

    if (!tokens.isMaterial) {
      return Padding(
        padding: margin,
        child: DecoratedBox(
          decoration: ShapeDecoration(
            color: color ?? tokens.cardColor,
            shape: tokens.cardShape(radius: effectiveRadius),
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.all(Radius.circular(effectiveRadius)),
            child: body,
          ),
        ),
      );
    }

    return Card(
      elevation: 0,
      margin: margin,
      color: color ?? tokens.cardColor,
      shape: SettingUiStyle.cardShape(cs, radius: effectiveRadius),
      clipBehavior: Clip.antiAlias,
      child: body,
    );
  }
}

/// 顶部概要说明横幅卡片（贴合 PiliPlus 原生 M3 卡片层级）
class SettingBannerCard extends StatelessWidget {
  const SettingBannerCard({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    this.trailing,
    this.accentColor,
    this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final Widget? trailing;
  final Color? accentColor;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final cs = ColorScheme.of(context);
    final tokens = AppDesign.of(context);
    final accent = accentColor ?? cs.primary;
    final content = Stack(
      children: [
        if (tokens.isFluent)
          Positioned(
            left: 0,
            top: 8,
            bottom: 8,
            child: Container(
              width: 3.5,
              decoration: BoxDecoration(
                color: accent,
                borderRadius: const BorderRadius.all(Radius.circular(2)),
              ),
            ),
          ),
        Padding(
          padding: EdgeInsets.symmetric(
            horizontal: tokens.isMiuix ? 18 : 16,
            vertical: tokens.isMiuix ? 15 : 13,
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              if (tokens.isMiuix)
                Container(
                  width: 38,
                  height: 38,
                  decoration: ShapeDecoration(
                    color: accent.withValues(alpha: 0.12),
                    shape: const RoundedSuperellipseBorder(
                      borderRadius: BorderRadius.all(Radius.circular(12)),
                    ),
                  ),
                  child: Center(
                    child: DesignThemeIcon(
                      icon: icon,
                      size: 20,
                      color: accent,
                      selected: true,
                    ),
                  ),
                )
              else
                DesignThemeIcon(
                  icon: icon,
                  size: 22,
                  color: accent,
                  selected: true,
                ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: tokens.isMiuix ? 15 : 14.5,
                        fontWeight: FontWeight.w600,
                        color: cs.onSurface,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: TextStyle(
                        fontSize: 12.5,
                        height: 1.35,
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              if (trailing != null) ...[
                const SizedBox(width: 10),
                trailing!,
              ],
            ],
          ),
        ),
      ],
    );
    final shape = tokens.isMaterial
        ? SettingUiStyle.cardShape(
            cs,
            radius: SettingUiStyle.bannerRadius,
            borderAlpha: 0.22,
          )
        : tokens.cardShape();
    if (!tokens.isMaterial) {
      return DecoratedBox(
        decoration: ShapeDecoration(color: tokens.cardColor, shape: shape),
        child: onTap == null
            ? content
            : DesignInteractive(
                onTap: onTap,
                shape: shape,
                child: content,
              ),
      );
    }
    return Card(
      elevation: 0,
      margin: EdgeInsets.zero,
      color: tokens.cardColor,
      shape: shape,
      clipBehavior: Clip.antiAlias,
      child: onTap == null ? content : InkWell(onTap: onTap, child: content),
    );
  }
}
