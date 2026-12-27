import 'dart:math' as math;

import 'package:PiliPlus/utils/app_theme_icons.dart';
import 'package:PiliPlus/utils/design_style.dart';
import 'package:PiliPlus/utils/motion_utils.dart';
import 'package:material_ui/material_ui.dart';

/// PC 消息右侧分栏通用顶栏与内容宽屏收敛包装
class EmbeddedMsgPaneShell extends StatelessWidget {
  const EmbeddedMsgPaneShell({
    super.key,
    required this.title,
    this.subtitle,
    this.leading,
    this.leadingIcon,
    this.actions = const [],
    required this.child,
    this.maxBodyWidth,
  });

  final Widget title;
  final String? subtitle;
  final Widget? leading;
  final Widget? leadingIcon;
  final List<Widget> actions;
  final Widget child;
  // 保留兼容参数；外层滚动视图始终撑满宽度，避免滚动条与滚轮区域缩在中间。
  final double? maxBodyWidth;

  @override
  Widget build(BuildContext context) {
    final tokens = AppDesign.of(context);
    final cs = Theme.of(context).colorScheme;
    final hasSubtitle = subtitle != null && subtitle!.isNotEmpty;
    return DecoratedBox(
      decoration: BoxDecoration(color: tokens.canvasColor),
      child: Column(
        children: [
          Container(
            height: hasSubtitle ? 62 : 56,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            decoration: BoxDecoration(
              color: tokens.cardColor.withValues(
                alpha: tokens.isFluent ? 0.88 : 0.74,
              ),
              border: Border(
                bottom: BorderSide(
                  color: tokens.isMaterial
                      ? cs.outlineVariant.withValues(alpha: 0.28)
                      : tokens.hairlineColor,
                ),
              ),
            ),
            child: Row(
              children: [
                if (leading != null) ...[
                  leading!,
                  const SizedBox(width: 8),
                ] else if (leadingIcon != null) ...[
                  Container(
                    width: 34,
                    height: 34,
                    alignment: Alignment.center,
                    decoration: ShapeDecoration(
                      color: tokens.isFluent
                          ? cs.primary.withValues(alpha: 0.14)
                          : cs.primaryContainer.withValues(alpha: 0.72),
                      shape: tokens.cardShape(
                        radius: tokens.controlRadius,
                        borderColor: tokens.isFluent
                            ? cs.primary.withValues(alpha: 0.24)
                            : Colors.transparent,
                      ),
                    ),
                    child: IconTheme(
                      data: IconThemeData(size: 18, color: cs.primary),
                      child: leadingIcon!,
                    ),
                  ),
                  const SizedBox(width: 10),
                ],
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      DefaultTextStyle.merge(
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 15.5,
                          fontWeight: FontWeight.w600,
                          color: cs.onSurface,
                          height: 1.2,
                        ),
                        child: title,
                      ),
                      if (hasSubtitle) ...[
                        const SizedBox(height: 2),
                        Text(
                          subtitle!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11.5,
                            color: cs.onSurfaceVariant.withValues(alpha: 0.82),
                            height: 1.2,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                if (actions.isNotEmpty) ...[
                  const SizedBox(width: 8),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (var i = 0; i < actions.length; i++) ...[
                        if (i > 0) const SizedBox(width: 4),
                        actions[i],
                      ],
                    ],
                  ),
                ],
              ],
            ),
          ),
          Expanded(child: child),
        ],
      ),
    );
  }
}

/// 保持外层滚动视图占满整页宽度（滚轮与滚动条贴右边缘），仅在内部收敛卡片水平留白
EdgeInsets msgFeedHorizontalPadding(
  double availableWidth, {
  double maxWidth = 880,
  double minPadding = 16,
  double top = 0,
  double bottom = 0,
}) {
  final extra = (availableWidth - maxWidth) / 2;
  final horizontal = math.max(minPadding, extra);
  return EdgeInsets.fromLTRB(horizontal, top, horizontal, bottom);
}

/// 在宽屏独立页面中收敛内容（保持滚动条在边缘，由各列表使用 [msgFeedHorizontalPadding]）
Widget constrainWideMsgBody(
  BuildContext context,
  Widget child, {
  double maxWidth = 880,
}) {
  return child;
}

/// 跨设计体系消息通知卡片容器（自适应 Material / Miuix / Fluent 与悬停/右键交互）
class MsgFeedCard extends StatelessWidget {
  const MsgFeedCard({
    super.key,
    required this.child,
    this.onTap,
    this.onLongPress,
    this.onSecondaryTap,
    this.padding = const EdgeInsets.all(14),
    this.borderColor,
    this.color,
  });

  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final VoidCallback? onSecondaryTap;
  final EdgeInsetsGeometry padding;
  final Color? borderColor;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final card = DesignSurfaceCard(
      padding: padding,
      color: color,
      borderColor: borderColor,
      onTap: onTap,
      onLongPress: onLongPress,
      child: child,
    );
    if (onSecondaryTap == null) return card;
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onSecondaryTap: onSecondaryTap,
      child: card,
    );
  }
}

/// 轻量级消息类型/计数标签胶囊
class MsgFeedTagPill extends StatelessWidget {
  const MsgFeedTagPill({
    super.key,
    required this.label,
    this.highlighted = false,
    this.icon,
  });

  final String label;
  final bool highlighted;
  final Widget? icon;

  @override
  Widget build(BuildContext context) {
    final tokens = AppDesign.of(context);
    final cs = Theme.of(context).colorScheme;
    final bg = highlighted
        ? cs.primary.withValues(alpha: tokens.isFluent ? 0.16 : 0.12)
        : cs.surfaceContainerHighest.withValues(
            alpha: tokens.isFluent ? 0.55 : 0.65,
          );
    final fg = highlighted ? cs.primary : cs.onSurfaceVariant;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
      decoration: ShapeDecoration(
        color: bg,
        shape: tokens.cardShape(
          radius: tokens.isFluent ? 4 : 8,
          borderColor: highlighted && tokens.isFluent
              ? cs.primary.withValues(alpha: 0.28)
              : (tokens.isFluent ? tokens.hairlineColor : Colors.transparent),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            IconTheme(
              data: IconThemeData(size: 12, color: fg),
              child: icon!,
            ),
            const SizedBox(width: 3),
          ],
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w500,
              color: fg,
              height: 1.15,
            ),
          ),
        ],
      ),
    );
  }
}

/// 通知卡片底部轻量快捷操作按钮（赞 / 回复）
class MsgFeedActionButton extends StatelessWidget {
  const MsgFeedActionButton({
    super.key,
    required this.label,
    required this.iconRole,
    required this.onTap,
    this.primary = false,
  });

  final String label;
  final AppIconRole iconRole;
  final VoidCallback onTap;
  final bool primary;

  @override
  Widget build(BuildContext context) {
    final tokens = AppDesign.of(context);
    final cs = Theme.of(context).colorScheme;
    final fg = primary ? cs.primary : cs.onSurfaceVariant;
    final bg = primary
        ? cs.primary.withValues(alpha: tokens.isFluent ? 0.14 : 0.1)
        : tokens.elevatedFillColor.withValues(alpha: 0.65);
    return DesignInteractive(
      onTap: onTap,
      enablePressScale: tokens.isMiuix,
      backgroundColor: bg,
      shape: tokens.cardShape(
        radius: tokens.controlRadius,
        borderColor: primary && tokens.isFluent
            ? cs.primary.withValues(alpha: 0.3)
            : (tokens.isFluent ? tokens.hairlineColor : Colors.transparent),
      ),
      child: AnimatedContainer(
        duration: AppMotion.shortDuration,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            DesignThemeIcon(role: iconRole, size: 13.5, color: fg),
            const SizedBox(width: 4),
            Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: primary ? FontWeight.w600 : FontWeight.w500,
                color: fg,
                height: 1.15,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 通知卡片内的引用内容块（替代纯文本竖线 "| " 前缀）
class MsgFeedQuoteBox extends StatelessWidget {
  const MsgFeedQuoteBox({
    super.key,
    required this.lines,
    this.accent = false,
  });

  final List<String> lines;
  final bool accent;

  @override
  Widget build(BuildContext context) {
    final tokens = AppDesign.of(context);
    final cs = Theme.of(context).colorScheme;
    final valid = lines.where((e) => e.trim().isNotEmpty).toList();
    if (valid.isEmpty) return const SizedBox.shrink();
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: cs.surfaceContainerHighest.withValues(
          alpha: tokens.isFluent ? 0.36 : 0.44,
        ),
        borderRadius: BorderRadius.circular(tokens.controlRadius),
        border: Border(
          left: BorderSide(
            color: accent
                ? cs.primary.withValues(alpha: 0.65)
                : cs.outlineVariant.withValues(alpha: 0.8),
            width: 2.5,
          ),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (var i = 0; i < valid.length; i++) ...[
            if (i > 0) const SizedBox(height: 3),
            Text(
              valid[i],
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12.5,
                height: 1.4,
                color: cs.onSurfaceVariant.withValues(
                  alpha: i == 0 ? 0.88 : 0.72,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

final RegExp _atTokenRegExp = RegExp(r'@[^\s@]+');

/// 高亮正文中的 @用户 提及，使大段 @ 列表更易读
InlineSpan buildAtHighlightedSpan(
  BuildContext context,
  String text, {
  TextStyle? baseStyle,
}) {
  final cs = Theme.of(context).colorScheme;
  final mentionStyle = (baseStyle ?? const TextStyle()).copyWith(
    color: cs.primary,
    fontWeight: FontWeight.w500,
  );
  final spans = <InlineSpan>[];
  text.splitMapJoin(
    _atTokenRegExp,
    onMatch: (match) {
      spans.add(TextSpan(text: match[0], style: mentionStyle));
      return '';
    },
    onNonMatch: (nonMatch) {
      if (nonMatch.isNotEmpty) {
        spans.add(TextSpan(text: nonMatch, style: baseStyle));
      }
      return '';
    },
  );
  return TextSpan(children: spans, style: baseStyle);
}

/// 通知卡片骨架屏（匹配 MsgFeedCard 圆角卡片形态）
class MsgFeedCardSkeleton extends StatelessWidget {
  const MsgFeedCardSkeleton({
    super.key,
    this.showAvatar = true,
    this.lines = 2,
  });

  final bool showAvatar;
  final int lines;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final bar = cs.surfaceContainerHighest.withValues(alpha: 0.65);
    return DesignSurfaceCard(
      padding: const EdgeInsets.all(14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (showAvatar) ...[
            Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(shape: BoxShape.circle, color: bar),
            ),
            const SizedBox(width: 12),
          ] else ...[
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(10),
                color: bar,
              ),
            ),
            const SizedBox(width: 12),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 120,
                      height: 13,
                      decoration: BoxDecoration(
                        color: bar,
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                    const Spacer(),
                    Container(
                      width: 48,
                      height: 11,
                      decoration: BoxDecoration(
                        color: bar,
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                  ],
                ),
                for (var i = 0; i < lines; i++) ...[
                  const SizedBox(height: 8),
                  FractionallySizedBox(
                    widthFactor: i == lines - 1 ? 0.68 : 0.94,
                    child: Container(
                      height: 12,
                      decoration: BoxDecoration(
                        color: bar,
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
