import 'package:PiliPlus/models_new/space/space/sys_notice.dart';
import 'package:PiliPlus/services/ai_account_flag_service.dart';
import 'package:PiliPlus/utils/app_scheme.dart';
import 'package:PiliPlus/utils/design_style.dart';
import 'package:cached_network_image_ce/cached_network_image.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:material_ui/material_ui.dart';

/// 紧凑型 AI 账号身份角标（用于 UP 主名称旁、评论区作者旁、动态流卡片旁）
class AiAccountBadge extends StatelessWidget {
  const AiAccountBadge({
    super.key,
    required this.flag,
    this.compact = true,
  });

  final AiAccountFlagInfo flag;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    if (!flag.isAnyAiFlag) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final tokens = AppDesign.of(context);
    final official = flag.isOfficialAiFlag;

    final Color fg = official
        ? (isDark ? const Color(0xFFFFC247) : const Color(0xFFB45309))
        : (isDark ? const Color(0xFF93C5FD) : const Color(0xFF1D4ED8));
    final Color bg = official
        ? (isDark ? const Color(0x33FFB112) : const Color(0xFFFFF3DB))
        : (isDark ? const Color(0x2E3B82F6) : const Color(0xFFEFF6FF));
    final Color border = official
        ? fg.withValues(alpha: isDark ? 0.55 : 0.45)
        : fg.withValues(alpha: isDark ? 0.5 : 0.35);

    return Tooltip(
      message: flag.displayTitle,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => SmartDialog.showToast(
          '${official ? "B站官方标识" : "账号签名声明"}：${flag.displayTitle}',
        ),
        child: Container(
          padding: EdgeInsets.symmetric(
            horizontal: compact ? 5 : 7,
            vertical: compact ? 1.5 : 2.5,
          ),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(
              tokens.isFluent ? 3.0 : (compact ? 5.0 : 7.0),
            ),
            border: Border.all(color: border, width: 0.9),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                official
                    ? Icons.warning_amber_rounded
                    : Icons.smart_toy_outlined,
                size: compact ? 11 : 13,
                color: fg,
              ),
              const SizedBox(width: 2.5),
              Text(
                compact ? (official ? 'AI' : '自述AI') : flag.displayLabel,
                strutStyle: StrutStyle(
                  height: 1,
                  leading: 0,
                  fontSize: compact ? 9.5 : 10.5,
                ),
                style: TextStyle(
                  fontSize: compact ? 9.5 : 10.5,
                  height: 1,
                  fontWeight: FontWeight.w700,
                  color: fg,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 个人空间 / UP 主名片中的 B 站官方系统警告横幅（还原 Web 端 `SpaceNotice` / `sys_notice` 视觉）
class SpaceNoticeBanner extends StatelessWidget {
  const SpaceNoticeBanner({
    super.key,
    required this.notice,
    this.margin = const EdgeInsets.only(left: 20, top: 8, right: 20),
  });

  final SpaceSysNotice notice;
  final EdgeInsetsGeometry margin;

  @override
  Widget build(BuildContext context) {
    if (!notice.isValid ||
        (notice.isAiAccountNotice && !AiAccountFlagService.instance.isEnabled)) {
      return const SizedBox.shrink();
    }
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final tokens = AppDesign.of(context);

    final Color defaultTextColor = isDark
        ? const Color(0xFFFFC247)
        : const Color(0xFF9A5B00);
    final Color defaultBgColor = isDark
        ? const Color(0x2BFFB112)
        : (notice.resolveBgColor() ?? const Color(0xFFFFF3DB));

    final Color fg = isDark
        ? defaultTextColor
        : (notice.resolveTextColor() != null
              ? Color.lerp(
                      notice.resolveTextColor()!,
                      const Color(0xFF78350F),
                      0.45,
                    ) ??
                    defaultTextColor
              : defaultTextColor);
    final Color accent = notice.resolveTextColor() ?? const Color(0xFFFFB112);

    final hasUrl = notice.url != null && notice.url!.trim().isNotEmpty;
    final hasIconUrl = notice.icon != null && notice.icon!.trim().isNotEmpty;

    return Container(
      width: double.infinity,
      margin: margin,
      child: Material(
        color: defaultBgColor,
        shape: tokens.cardShape(
          radius: tokens.controlRadius,
          borderColor: accent.withValues(alpha: isDark ? 0.45 : 0.5),
          borderWidth: 1,
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: hasUrl ? () => PiliScheme.routePushFromUrl(notice.url!) : null,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                if (hasIconUrl)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: CachedNetworkImage(
                      imageUrl: notice.icon!,
                      width: 17,
                      height: 17,
                      errorWidget: (_, _, _) => Icon(
                        Icons.warning_amber_rounded,
                        size: 17,
                        color: accent,
                      ),
                    ),
                  )
                else
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: Icon(
                      Icons.warning_amber_rounded,
                      size: 17,
                      color: accent,
                    ),
                  ),
                Expanded(
                  child: Text(
                    notice.content!,
                    style: TextStyle(
                      fontSize: 12.5,
                      height: 1.3,
                      fontWeight: FontWeight.w600,
                      color: fg,
                    ),
                  ),
                ),
                if (hasUrl) ...[
                  const SizedBox(width: 4),
                  Icon(Icons.chevron_right_rounded, size: 16, color: fg),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
