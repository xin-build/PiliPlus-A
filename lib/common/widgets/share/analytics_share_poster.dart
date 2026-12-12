import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:PiliPlus/common/constants.dart';
import 'package:PiliPlus/utils/app_theme_icons.dart';
import 'package:PiliPlus/utils/design_style.dart';
import 'package:PiliPlus/utils/image_utils.dart';
import 'package:PiliPlus/utils/platform_utils.dart';
import 'package:PiliPlus/utils/share_utils.dart';
import 'package:PiliPlus/utils/utils.dart';
import 'package:cached_network_image_ce/cached_network_image.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pretty_qr_code/pretty_qr_code.dart';

/// 分享海报预设视觉风格
enum PosterThemeStyle {
  auroraDark('曜黑极光', Color(0xFF0D141C), Color(0xFF2DD4BF)),
  biliSakura('樱粉元气', Color(0xFFFFF5F8), Color(0xFFFB7299)),
  obsidianGold('流金黑金', Color(0xFF14110D), Color(0xFFFBBF24)),
  cleanPaper('清透晨白', Color(0xFFF8FAFC), Color(0xFF2563EB));

  const PosterThemeStyle(this.label, this.previewBg, this.previewAccent);

  final String label;
  final Color previewBg;
  final Color previewAccent;
}

class _PosterPalette {
  const _PosterPalette({
    required this.isDark,
    required this.bgTop,
    required this.bgMid,
    required this.bgBottom,
    required this.glowPrimary,
    required this.glowSecondary,
    required this.outerBorder,
    required this.cardBg,
    required this.cardBorder,
    required this.spotlightTop,
    required this.spotlightBottom,
    required this.spotlightBorder,
    required this.textPrimary,
    required this.textSecondary,
    required this.accent,
    required this.accentSecondary,
    required this.accentTertiary,
    required this.trackBg,
    required this.deltaUp,
    required this.deltaDown,
    required this.dockBg,
  });

  final bool isDark;
  final Color bgTop;
  final Color bgMid;
  final Color bgBottom;
  final Color glowPrimary;
  final Color glowSecondary;
  final Color outerBorder;
  final Color cardBg;
  final Color cardBorder;
  final Color spotlightTop;
  final Color spotlightBottom;
  final Color spotlightBorder;
  final Color textPrimary;
  final Color textSecondary;
  final Color accent;
  final Color accentSecondary;
  final Color accentTertiary;
  final Color trackBg;
  final Color deltaUp;
  final Color deltaDown;
  final Color dockBg;

  static _PosterPalette of(PosterThemeStyle style) {
    return switch (style) {
      PosterThemeStyle.auroraDark => const _PosterPalette(
          isDark: true,
          bgTop: Color(0xFF0B1117),
          bgMid: Color(0xFF101923),
          bgBottom: Color(0xFF0D141C),
          glowPrimary: Color(0xFF2DD4BF),
          glowSecondary: Color(0xFF38BDF8),
          outerBorder: Color(0x4D2DD4BF),
          cardBg: Color(0xE615202B),
          cardBorder: Color(0x80273849),
          spotlightTop: Color(0xFF122C31),
          spotlightBottom: Color(0xFF131F2C),
          spotlightBorder: Color(0x702DD4BF),
          textPrimary: Color(0xFFF8FAFC),
          textSecondary: Color(0xFF94A3B8),
          accent: Color(0xFF2DD4BF),
          accentSecondary: Color(0xFF38BDF8),
          accentTertiary: Color(0xFFA78BFA),
          trackBg: Color(0xFF233242),
          deltaUp: Color(0xFF34D399),
          deltaDown: Color(0xFFFB7185),
          dockBg: Color(0xD9111B24),
        ),
      PosterThemeStyle.biliSakura => const _PosterPalette(
          isDark: false,
          bgTop: Color(0xFFFFF5F8),
          bgMid: Color(0xFFFFFCFD),
          bgBottom: Color(0xFFF2F8FF),
          glowPrimary: Color(0xFFFB7299),
          glowSecondary: Color(0xFF23ADE5),
          outerBorder: Color(0x66FB7299),
          cardBg: Color(0xF2FFFFFF),
          cardBorder: Color(0xFFF5D0DE),
          spotlightTop: Color(0xFFFFEEF4),
          spotlightBottom: Color(0xFFFFFFFF),
          spotlightBorder: Color(0x88FB7299),
          textPrimary: Color(0xFF1F1A24),
          textSecondary: Color(0xFF6B6575),
          accent: Color(0xFFFB7299),
          accentSecondary: Color(0xFF23ADE5),
          accentTertiary: Color(0xFFF59E0B),
          trackBg: Color(0xFFF3E2E9),
          deltaUp: Color(0xFFE11D48),
          deltaDown: Color(0xFFDC2626),
          dockBg: Color(0xECFFFFFF),
        ),
      PosterThemeStyle.obsidianGold => const _PosterPalette(
          isDark: true,
          bgTop: Color(0xFF110F0B),
          bgMid: Color(0xFF19150E),
          bgBottom: Color(0xFF12100C),
          glowPrimary: Color(0xFFF59E0B),
          glowSecondary: Color(0xFFFDE68A),
          outerBorder: Color(0x5CFBBF24),
          cardBg: Color(0xE6201A12),
          cardBorder: Color(0x80423523),
          spotlightTop: Color(0xFF2C2111),
          spotlightBottom: Color(0xFF1E1810),
          spotlightBorder: Color(0x7AFBBF24),
          textPrimary: Color(0xFFFEFCE8),
          textSecondary: Color(0xFFB5A996),
          accent: Color(0xFFFBBF24),
          accentSecondary: Color(0xFFF97316),
          accentTertiary: Color(0xFFA3E635),
          trackBg: Color(0xFF33291C),
          deltaUp: Color(0xFFFBBF24),
          deltaDown: Color(0xFFF87171),
          dockBg: Color(0xD917130D),
        ),
      PosterThemeStyle.cleanPaper => const _PosterPalette(
          isDark: false,
          bgTop: Color(0xFFF8FAFC),
          bgMid: Color(0xFFFFFFFF),
          bgBottom: Color(0xFFEFF6FF),
          glowPrimary: Color(0xFF2563EB),
          glowSecondary: Color(0xFF06B6D4),
          outerBorder: Color(0x4D2563EB),
          cardBg: Color(0xFAFFFFFF),
          cardBorder: Color(0xFFE2E8F0),
          spotlightTop: Color(0xFFEFF6FF),
          spotlightBottom: Color(0xFFFFFFFF),
          spotlightBorder: Color(0x662563EB),
          textPrimary: Color(0xFF0F172A),
          textSecondary: Color(0xFF64748B),
          accent: Color(0xFF2563EB),
          accentSecondary: Color(0xFF0EA5E9),
          accentTertiary: Color(0xFF8B5CF6),
          trackBg: Color(0xFFE2E8F0),
          deltaUp: Color(0xFF059669),
          deltaDown: Color(0xFFDC2626),
          dockBg: Color(0xF5F8FAFC),
        ),
    };
  }
}

class AnalyticsPosterMetric {
  const AnalyticsPosterMetric({
    required this.label,
    required this.value,
    this.delta,
    this.positive = true,
  });

  final String label;
  final String value;
  final String? delta;
  final bool positive;
}

class AnalyticsPosterBar {
  const AnalyticsPosterBar({
    required this.label,
    required this.ratio,
    required this.valueText,
  });

  final String label;
  final double ratio;
  final String valueText;
}

class AnalyticsSharePosterData {
  const AnalyticsSharePosterData({
    required this.badge,
    required this.title,
    this.subtitle,
    this.coverUrl,
    this.authorName,
    this.authorAvatar,
    this.tags = const [],
    required this.metrics,
    this.bars = const [],
    this.qrUrl,
    this.footerNote,
    this.shareText,
    this.filePrefix = 'piliplus_analytics',
  });

  final String badge;
  final String title;
  final String? subtitle;
  final String? coverUrl;
  final String? authorName;
  final String? authorAvatar;
  final List<String> tags;
  final List<AnalyticsPosterMetric> metrics;
  final List<AnalyticsPosterBar> bars;
  final String? qrUrl;
  final String? footerNote;
  final String? shareText;
  final String filePrefix;

  String buildSummaryText() {
    final buf = StringBuffer()..writeln('【$badge】$title');
    if (authorName != null && authorName!.trim().isNotEmpty) {
      buf.writeln('UP主：${authorName!.trim()}');
    }
    if (subtitle != null && subtitle!.trim().isNotEmpty) {
      buf.writeln(subtitle!.trim());
    }
    for (final m in metrics) {
      final deltaStr =
          m.delta != null && m.delta!.isNotEmpty ? ' (${m.delta})' : '';
      buf.writeln('- ${m.label}: ${m.value}$deltaStr');
    }
    for (final b in bars) {
      buf.writeln('- ${b.label}: ${b.valueText}');
    }
    if (qrUrl != null && qrUrl!.trim().isNotEmpty) {
      buf.writeln('🔗 ${qrUrl!.trim()}');
    }
    if (shareText != null && shareText!.trim().isNotEmpty) {
      buf.writeln(shareText!.trim());
    }
    return buf.toString().trim();
  }
}

/// 数据分析高清分享海报卡片（支持视频详细数据、创作中心数据大盘、AI 遥测账单生成与保存分享）
class AnalyticsSharePosterCard extends StatelessWidget {
  const AnalyticsSharePosterCard({
    super.key,
    required this.data,
    this.style = PosterThemeStyle.auroraDark,
    this.showCover = true,
  });

  final AnalyticsSharePosterData data;
  final PosterThemeStyle style;
  final bool showCover;

  @override
  Widget build(BuildContext context) {
    final tokens = AppDesign.of(context);
    final palette = _PosterPalette.of(style);
    final generatedAt = DateFormat('yyyy-MM-dd HH:mm').format(DateTime.now());
    final maxBarRatio = data.bars.fold<double>(
      0.01,
      (acc, b) => math.max(acc, b.ratio.isFinite ? b.ratio : 0.0),
    );
    final hasCover =
        showCover && data.coverUrl != null && data.coverUrl!.trim().isNotEmpty;
    final hasAuthor =
        data.authorName != null && data.authorName!.trim().isNotEmpty;
    final useHeroSpotlight =
        data.metrics.length.isOdd && data.metrics.length >= 3;
    final heroMetric = useHeroSpotlight ? data.metrics.first : null;
    final gridMetrics = useHeroSpotlight
        ? data.metrics.skip(1).toList(growable: false)
        : data.metrics;
    final outerRadius = tokens.isFluent ? 14.0 : 22.0;

    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(outerRadius),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [palette.bgTop, palette.bgMid, palette.bgBottom],
        ),
        border: Border.all(color: palette.outerBorder, width: 1.2),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: palette.isDark ? 0.34 : 0.08),
            blurRadius: 18,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(outerRadius - 1),
        child: Stack(
          children: [
            Positioned(
              top: -54,
              right: -36,
              child: IgnorePointer(
                child: Container(
                  width: 170,
                  height: 170,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: RadialGradient(
                      colors: [
                        palette.glowPrimary.withValues(
                          alpha: palette.isDark ? 0.22 : 0.16,
                        ),
                        palette.glowPrimary.withValues(alpha: 0),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              bottom: -60,
              left: -40,
              child: IgnorePointer(
                child: Container(
                  width: 160,
                  height: 160,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: RadialGradient(
                      colors: [
                        palette.glowSecondary.withValues(
                          alpha: palette.isDark ? 0.16 : 0.12,
                        ),
                        palette.glowSecondary.withValues(alpha: 0),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (hasCover)
                  _PosterCoverHeader(
                    coverUrl: ImageUtils.thumbnailUrl(data.coverUrl, 6),
                    badge: data.badge,
                    authorName: data.authorName,
                    authorAvatar: data.authorAvatar,
                    palette: palette,
                  ),
                Padding(
                  padding: EdgeInsets.fromLTRB(
                    18,
                    hasCover ? 10 : 18,
                    18,
                    16,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (!hasCover) ...[
                        _PosterTopBar(
                          badge: data.badge,
                          palette: palette,
                        ),
                        if (hasAuthor) ...[
                          const SizedBox(height: 8),
                          _PosterAuthorStrip(
                            authorName: data.authorName!,
                            authorAvatar: data.authorAvatar,
                            palette: palette,
                          ),
                        ],
                        const SizedBox(height: 12),
                      ] else if (hasAuthor) ...[
                        _PosterAuthorStrip(
                          authorName: data.authorName!,
                          authorAvatar: data.authorAvatar,
                          palette: palette,
                        ),
                        const SizedBox(height: 8),
                      ],
                      Text(
                        data.title,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: palette.textPrimary,
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                          height: 1.32,
                          letterSpacing: -0.2,
                        ),
                      ),
                      if (data.subtitle != null &&
                          data.subtitle!.trim().isNotEmpty) ...[
                        const SizedBox(height: 6),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            Container(
                              width: 3,
                              height: 12,
                              decoration: BoxDecoration(
                                color: palette.accent,
                                borderRadius: BorderRadius.circular(99),
                              ),
                            ),
                            const SizedBox(width: 7),
                            Expanded(
                              child: Text(
                                data.subtitle!,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: palette.textSecondary,
                                  fontSize: 12,
                                  height: 1.35,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                      if (data.tags.isNotEmpty) ...[
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 6,
                          runSpacing: 5,
                          children: data.tags
                              .take(6)
                              .map(
                                (t) => Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 9,
                                    vertical: 3,
                                  ),
                                  decoration: BoxDecoration(
                                    color: palette.cardBg.withValues(alpha: 0.72),
                                    borderRadius: BorderRadius.circular(999),
                                    border: Border.all(
                                      color: palette.cardBorder.withValues(
                                        alpha: 0.75,
                                      ),
                                    ),
                                  ),
                                  child: Text(
                                    t,
                                    style: TextStyle(
                                      color: palette.textSecondary,
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              )
                              .toList(),
                        ),
                      ],
                      const SizedBox(height: 14),
                      if (heroMetric != null) ...[
                        _PosterHeroMetricCard(
                          metric: heroMetric,
                          palette: palette,
                        ),
                        const SizedBox(height: 9),
                      ],
                      if (gridMetrics.isNotEmpty)
                        LayoutBuilder(
                          builder: (_, box) {
                            final cols = box.maxWidth >= 260 ? 2 : 1;
                            final cardW = cols == 2
                                ? (box.maxWidth - 9) / 2
                                : box.maxWidth;
                            return Wrap(
                              spacing: 9,
                              runSpacing: 9,
                              children: [
                                for (int i = 0; i < gridMetrics.length; i++)
                                  _PosterMetricTile(
                                    metric: gridMetrics[i],
                                    width: cardW,
                                    highlight: !useHeroSpotlight && i == 0,
                                    palette: palette,
                                  ),
                              ],
                            );
                          },
                        ),
                      if (data.bars.isNotEmpty) ...[
                        const SizedBox(height: 12),
                        Container(
                          padding: const EdgeInsets.fromLTRB(12, 11, 12, 11),
                          decoration: BoxDecoration(
                            color: palette.cardBg,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: palette.cardBorder),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              for (int i = 0; i < data.bars.length; i++) ...[
                                if (i > 0) const SizedBox(height: 9),
                                _PosterBarRow(
                                  bar: data.bars[i],
                                  normalizedRatio:
                                      (data.bars[i].ratio / maxBarRatio).clamp(
                                    0.06,
                                    1.0,
                                  ),
                                  barColors: _barColorsForIndex(i, palette),
                                  palette: palette,
                                ),
                              ],
                            ],
                          ),
                        ),
                      ],
                      const SizedBox(height: 13),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: palette.dockBg,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: palette.cardBorder.withValues(alpha: 0.72),
                          ),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Container(
                                        width: 6,
                                        height: 6,
                                        decoration: BoxDecoration(
                                          color: palette.accent,
                                          shape: BoxShape.circle,
                                        ),
                                      ),
                                      const SizedBox(width: 6),
                                      Flexible(
                                        child: Text(
                                          data.footerNote ??
                                              '统计时间：$generatedAt',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            color: palette.textSecondary,
                                            fontSize: 11,
                                            fontWeight: FontWeight.w500,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                  if (data.qrUrl != null &&
                                      data.qrUrl!.trim().isNotEmpty) ...[
                                    const SizedBox(height: 4),
                                    Text(
                                      data.qrUrl!,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: palette.accent,
                                        fontSize: 11,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                            if (data.qrUrl != null &&
                                data.qrUrl!.trim().isNotEmpty) ...[
                              const SizedBox(width: 10),
                              Container(
                                width: 54,
                                height: 54,
                                padding: const EdgeInsets.all(4.5),
                                decoration: BoxDecoration(
                                  color: Colors.white,
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(
                                    color: palette.accent.withValues(alpha: 0.35),
                                  ),
                                ),
                                child: PrettyQrView.data(
                                  data: data.qrUrl!,
                                  decoration: const PrettyQrDecoration(
                                    shape: PrettyQrSmoothSymbol(
                                      color: Color(0xFF0F172A),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  List<Color> _barColorsForIndex(int idx, _PosterPalette p) {
    return switch (idx % 4) {
      0 => [p.accent, p.accentSecondary],
      1 => [p.accentSecondary, Color.lerp(p.accentSecondary, p.accent, 0.45)!],
      2 => [p.accentTertiary, p.accentSecondary],
      _ => [
          Color.lerp(p.accent, p.textPrimary, 0.12)!,
          p.accentTertiary,
        ],
    };
  }
}

class _PosterTopBar extends StatelessWidget {
  const _PosterTopBar({
    required this.badge,
    required this.palette,
  });

  final String badge;
  final _PosterPalette palette;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Flexible(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4.5),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [palette.accent, palette.accentSecondary],
              ),
              borderRadius: BorderRadius.circular(999),
            ),
            child: Text(
              badge,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: palette.isDark ? const Color(0xFF081018) : Colors.white,
                fontSize: 11.5,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.2,
              ),
            ),
          ),
        ),
        const SizedBox(width: 8),
        const Spacer(),
        _BrandWordmark(palette: palette),
      ],
    );
  }
}

class _PosterCoverHeader extends StatelessWidget {
  const _PosterCoverHeader({
    required this.coverUrl,
    required this.badge,
    this.authorName,
    this.authorAvatar,
    required this.palette,
  });

  final String coverUrl;
  final String badge;
  final String? authorName;
  final String? authorAvatar;
  final _PosterPalette palette;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 112,
      child: Stack(
        fit: StackFit.expand,
        children: [
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  palette.accent.withValues(alpha: 0.24),
                  palette.bgMid,
                ],
              ),
            ),
            child: CachedNetworkImage(
              imageUrl: coverUrl,
              fit: BoxFit.cover,
              placeholder: (_, _) => const SizedBox.shrink(),
              errorBuilder: (_, _, _) => const SizedBox.shrink(),
            ),
          ),
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Colors.black.withValues(alpha: 0.42),
                  palette.bgTop.withValues(alpha: 0.35),
                  palette.bgTop,
                ],
                stops: const [0.0, 0.56, 1.0],
              ),
            ),
          ),
          Positioned(
            top: 13,
            left: 16,
            right: 16,
            child: Row(
              children: [
                Flexible(
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4.5,
                    ),
                    decoration: BoxDecoration(
                      color: palette.accent,
                      borderRadius: BorderRadius.circular(999),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.24),
                          blurRadius: 8,
                          offset: const Offset(0, 2),
                        ),
                      ],
                    ),
                    child: Text(
                      badge,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: palette.isDark
                            ? const Color(0xFF081018)
                            : Colors.white,
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ),
                const Spacer(),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3.5,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.45),
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.2),
                    ),
                  ),
                  child: const Text(
                    Constants.appName,
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _PosterAuthorStrip extends StatelessWidget {
  const _PosterAuthorStrip({
    required this.authorName,
    this.authorAvatar,
    required this.palette,
  });

  final String authorName;
  final String? authorAvatar;
  final _PosterPalette palette;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        _PosterAuthorChip(
          authorName: authorName,
          authorAvatar: authorAvatar,
          palette: palette,
        ),
      ],
    );
  }
}

class _PosterAuthorChip extends StatelessWidget {
  const _PosterAuthorChip({
    required this.authorName,
    this.authorAvatar,
    required this.palette,
  });

  final String authorName;
  final String? authorAvatar;
  final _PosterPalette palette;

  @override
  Widget build(BuildContext context) {
    final hasAvatar = authorAvatar != null && authorAvatar!.trim().isNotEmpty;
    return Container(
      padding: const EdgeInsets.fromLTRB(4, 3, 9, 3),
      decoration: BoxDecoration(
        color: palette.cardBg,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: palette.cardBorder),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (hasAvatar) ...[
            ClipOval(
              child: SizedBox(
                width: 18,
                height: 18,
                child: CachedNetworkImage(
                  imageUrl: ImageUtils.thumbnailUrl(authorAvatar, 1),
                  fit: BoxFit.cover,
                  placeholder: (_, _) => Container(
                    color: palette.accent.withValues(alpha: 0.25),
                  ),
                  errorBuilder: (_, _, _) => Icon(
                    Icons.person_rounded,
                    size: 13,
                    color: palette.accent,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 6),
          ],
          Flexible(
            child: Text(
              'UP · $authorName',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: palette.textSecondary,
                fontSize: 11,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _BrandWordmark extends StatelessWidget {
  const _BrandWordmark({required this.palette});

  final _PosterPalette palette;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3.5),
      decoration: BoxDecoration(
        color: palette.cardBg,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: palette.cardBorder),
      ),
      child: Text(
        Constants.appName,
        style: TextStyle(
          color: palette.accent,
          fontSize: 11,
          fontWeight: FontWeight.w800,
          letterSpacing: 0.2,
        ),
      ),
    );
  }
}

class _PosterHeroMetricCard extends StatelessWidget {
  const _PosterHeroMetricCard({
    required this.metric,
    required this.palette,
  });

  final AnalyticsPosterMetric metric;
  final _PosterPalette palette;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [palette.spotlightTop, palette.spotlightBottom],
        ),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: palette.spotlightBorder),
      ),
      child: Row(
        children: [
          Container(
            width: 4,
            height: 40,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [palette.accent, palette.accentSecondary],
              ),
              borderRadius: BorderRadius.circular(99),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  metric.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: palette.textSecondary,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  metric.value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: palette.textPrimary,
                    fontSize: 23,
                    fontWeight: FontWeight.w900,
                    height: 1.15,
                    fontFeatures: const [ui.FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          ),
          if (metric.delta != null && metric.delta!.isNotEmpty)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
              decoration: BoxDecoration(
                color: (metric.positive ? palette.deltaUp : palette.deltaDown)
                    .withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(999),
                border: Border.all(
                  color: (metric.positive ? palette.deltaUp : palette.deltaDown)
                      .withValues(alpha: 0.45),
                ),
              ),
              child: Text(
                metric.delta!,
                style: TextStyle(
                  color: metric.positive ? palette.deltaUp : palette.deltaDown,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w800,
                  fontFeatures: const [ui.FontFeature.tabularFigures()],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _PosterMetricTile extends StatelessWidget {
  const _PosterMetricTile({
    required this.metric,
    required this.width,
    required this.highlight,
    required this.palette,
  });

  final AnalyticsPosterMetric metric;
  final double width;
  final bool highlight;
  final _PosterPalette palette;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: width,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        gradient: highlight
            ? LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [palette.spotlightTop, palette.spotlightBottom],
              )
            : null,
        color: highlight ? null : palette.cardBg,
        borderRadius: BorderRadius.circular(13),
        border: Border.all(
          color: highlight ? palette.spotlightBorder : palette.cardBorder,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  metric.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: palette.textSecondary,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              if (metric.delta != null && metric.delta!.isNotEmpty)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 1.5,
                  ),
                  decoration: BoxDecoration(
                    color: (metric.positive
                            ? palette.deltaUp
                            : palette.deltaDown)
                        .withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    metric.delta!,
                    style: TextStyle(
                      color:
                          metric.positive ? palette.deltaUp : palette.deltaDown,
                      fontSize: 10.5,
                      fontWeight: FontWeight.w800,
                      fontFeatures: const [ui.FontFeature.tabularFigures()],
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 5),
          Text(
            metric.value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: palette.textPrimary,
              fontSize: 17,
              fontWeight: FontWeight.w800,
              fontFeatures: const [ui.FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}

class _PosterBarRow extends StatelessWidget {
  const _PosterBarRow({
    required this.bar,
    required this.normalizedRatio,
    required this.barColors,
    required this.palette,
  });

  final AnalyticsPosterBar bar;
  final double normalizedRatio;
  final List<Color> barColors;
  final _PosterPalette palette;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        SizedBox(
          width: 62,
          child: Text(
            bar.label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: palette.textSecondary,
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        Expanded(
          child: SizedBox(
            height: 8,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: ColoredBox(
                color: palette.trackBg,
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: FractionallySizedBox(
                    widthFactor: normalizedRatio,
                    heightFactor: 1.0,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(999),
                        gradient: LinearGradient(colors: barColors),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 10),
        SizedBox(
          width: 56,
          child: Text(
            bar.valueText,
            textAlign: TextAlign.right,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: palette.textPrimary,
              fontSize: 11.5,
              fontWeight: FontWeight.w800,
              fontFeatures: const [ui.FontFeature.tabularFigures()],
            ),
          ),
        ),
      ],
    );
  }
}

class AnalyticsSharePosterDialog extends StatefulWidget {
  const AnalyticsSharePosterDialog({
    super.key,
    required this.data,
  });

  final AnalyticsSharePosterData data;

  static Future<void> show(
    BuildContext context, {
    required AnalyticsSharePosterData data,
  }) {
    return showDialog<void>(
      context: context,
      builder: (_) => AnalyticsSharePosterDialog(data: data),
    );
  }

  @override
  State<AnalyticsSharePosterDialog> createState() =>
      _AnalyticsSharePosterDialogState();
}

class _AnalyticsSharePosterDialogState
    extends State<AnalyticsSharePosterDialog> {
  final GlobalKey _posterKey = GlobalKey();
  bool _exporting = false;
  late PosterThemeStyle _style;
  bool _showCover = true;
  bool _didInitStyle = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_didInitStyle) {
      _didInitStyle = true;
      final isDark = Theme.of(context).brightness == Brightness.dark;
      _style = isDark
          ? PosterThemeStyle.auroraDark
          : PosterThemeStyle.biliSakura;
    }
  }

  Future<Uint8List?> _renderPosterPng() async {
    final ctx = _posterKey.currentContext;
    final boundary = ctx?.findRenderObject() as RenderRepaintBoundary?;
    if (boundary == null) {
      SmartDialog.showToast('海报尚未渲染完成');
      return null;
    }
    if (boundary.debugNeedsPaint) {
      await WidgetsBinding.instance.endOfFrame;
    }
    final image = await boundary.toImage(pixelRatio: 3.0);
    final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
    return byteData?.buffer.asUint8List();
  }

  Future<void> _saveImage() async {
    if (_exporting) return;
    setState(() => _exporting = true);
    try {
      final bytes = await _renderPosterPng();
      if (bytes == null) return;
      final ts = DateTime.now().millisecondsSinceEpoch;
      await ImageUtils.saveByteImg(
        bytes: bytes,
        fileName: '${widget.data.filePrefix}_$ts',
        ext: 'png',
      );
    } catch (e) {
      SmartDialog.showToast('保存数据海报失败: $e');
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  Future<void> _shareImage() async {
    if (_exporting) return;
    setState(() => _exporting = true);
    try {
      final bytes = await _renderPosterPng();
      if (bytes == null) return;
      final ts = DateTime.now().millisecondsSinceEpoch;
      await ShareUtils.shareImageBytes(
        bytes,
        fileName: '${widget.data.filePrefix}_$ts.png',
        text: widget.data.buildSummaryText(),
      );
    } catch (e) {
      SmartDialog.showToast('分享数据海报失败: $e');
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final hasCover = widget.data.coverUrl != null &&
        widget.data.coverUrl!.trim().isNotEmpty;

    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
      backgroundColor: cs.surfaceContainerHigh,
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 468),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  DesignThemeIcon(
                    role: AppIconRole.analytics,
                    size: 20,
                    color: cs.primary,
                  ),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Text(
                      '数据战报分享图预览',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: '关闭',
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const DesignThemeIcon(role: AppIconRole.close),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  for (final preset in PosterThemeStyle.values)
                    InkWell(
                      borderRadius: BorderRadius.circular(999),
                      onTap: () => setState(() => _style = preset),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 160),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: _style == preset
                              ? cs.primaryContainer
                              : cs.surfaceContainerLowest,
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(
                            color: _style == preset
                                ? cs.primary
                                : cs.outlineVariant.withValues(alpha: 0.6),
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 12,
                              height: 12,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: preset.previewBg,
                                border: Border.all(
                                  color: preset.previewAccent,
                                  width: 2.2,
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                            Text(
                              preset.label,
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: _style == preset
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                                color: _style == preset
                                    ? cs.onPrimaryContainer
                                    : cs.onSurface,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  if (hasCover)
                    InkWell(
                      borderRadius: BorderRadius.circular(999),
                      onTap: () => setState(() => _showCover = !_showCover),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 160),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: _showCover
                              ? cs.secondaryContainer
                              : cs.surfaceContainerLowest,
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(
                            color: _showCover
                                ? cs.secondary
                                : cs.outlineVariant.withValues(alpha: 0.6),
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              _showCover
                                  ? Icons.image_rounded
                                  : Icons.hide_image_outlined,
                              size: 13,
                              color: _showCover
                                  ? cs.onSecondaryContainer
                                  : cs.onSurfaceVariant,
                            ),
                            const SizedBox(width: 5),
                            Text(
                              '封面背景',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: _showCover
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                                color: _showCover
                                    ? cs.onSecondaryContainer
                                    : cs.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 10),
              RepaintBoundary(
                key: _posterKey,
                child: AnalyticsSharePosterCard(
                  data: widget.data,
                  style: _style,
                  showCover: _showCover,
                ),
              ),
              const SizedBox(height: 14),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                alignment: WrapAlignment.end,
                children: [
                  OutlinedButton.icon(
                    onPressed: () {
                      Utils.copyText(widget.data.buildSummaryText());
                    },
                    icon: const DesignThemeIcon(
                      role: AppIconRole.copy,
                      size: 16,
                    ),
                    label: const Text('复制文本简报'),
                  ),
                  if (!PlatformUtils.isDesktop)
                    FilledButton.tonalIcon(
                      onPressed: _exporting ? null : _shareImage,
                      icon: const DesignThemeIcon(
                        role: AppIconRole.share,
                        size: 16,
                      ),
                      label: Text(_exporting ? '处理中...' : '分享图片'),
                    ),
                  FilledButton.icon(
                    onPressed: _exporting ? null : _saveImage,
                    icon: const DesignThemeIcon(
                      role: AppIconRole.download,
                      size: 16,
                    ),
                    label: Text(_exporting ? '导出中...' : '保存 PNG 海报'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
