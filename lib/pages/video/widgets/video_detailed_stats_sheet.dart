import 'dart:async' show Timer;
import 'dart:math' show max;

import 'package:PiliPlus/common/widgets/share/analytics_share_poster.dart';
import 'package:PiliPlus/http/creator.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/http/user.dart';
import 'package:PiliPlus/http/video.dart';
import 'package:PiliPlus/models/common/search/search_type.dart';
import 'package:PiliPlus/models_new/creator/creator_models.dart';
import 'package:PiliPlus/models_new/video/video_detail/data.dart';
import 'package:PiliPlus/models_new/video/video_tag/data.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/app_theme_icons.dart';
import 'package:PiliPlus/utils/date_utils.dart';
import 'package:PiliPlus/utils/duration_utils.dart';
import 'package:PiliPlus/utils/motion_utils.dart';
import 'package:PiliPlus/utils/page_utils.dart';
import 'package:PiliPlus/utils/partition_utils.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

/// 查看视频详细数据面板（实时在看人数 + 实时统计刷新 + 互动率透视 + 作者专属诊断）
class VideoDetailedStatsSheet extends StatefulWidget {
  const VideoDetailedStatsSheet({
    super.key,
    required this.analytics,
    this.ownerMid,
    this.cid,
  });

  final VideoDetailedAnalytics analytics;
  final int? ownerMid;
  final int? cid;

  static Future<void> show(
    BuildContext context, {
    required VideoDetailData videoDetail,
  }) {
    final analytics = VideoDetailedAnalytics.fromVideoDetail(videoDetail);
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      sheetAnimationStyle: AppMotion.sheetAnimStyle,
      builder: (_) => FractionallySizedBox(
        heightFactor: 0.86,
        child: VideoDetailedStatsSheet(
          analytics: analytics,
          ownerMid: videoDetail.owner?.mid,
          cid: videoDetail.cid ?? videoDetail.pages?.firstOrNull?.cid,
        ),
      ),
    );
  }

  @override
  State<VideoDetailedStatsSheet> createState() =>
      _VideoDetailedStatsSheetState();
}

class _VideoDetailedStatsSheetState extends State<VideoDetailedStatsSheet> {
  static final NumberFormat _exactFormat = NumberFormat('#,##0');

  late VideoDetailedAnalytics _liveAnalytics;
  late final VideoDetailedAnalytics _baselineAnalytics;
  int? _cid;
  String? _onlineTotal;
  String? _onlineCount;
  List<VideoTagItem> _tags = const [];
  bool _refreshingLive = false;
  bool _autoRefresh = true;
  DateTime? _lastSyncedAt;
  Timer? _liveTimer;

  bool _loadingOwnerExtra = false;
  List<String>? _limitReasons;
  Map<String, dynamic>? _aiStatus;

  bool get _isOwner =>
      Accounts.main.isLogin &&
      widget.ownerMid != null &&
      widget.ownerMid == Accounts.main.mid;

  @override
  void initState() {
    super.initState();
    _liveAnalytics = widget.analytics;
    _baselineAnalytics = widget.analytics;
    _cid = widget.cid;
    if (widget.analytics.bvid.isNotEmpty || widget.analytics.aid > 0) {
      _refreshLiveTelemetry();
      _restartLiveTimer();
    }
    if (_isOwner && widget.analytics.aid > 0) {
      _loadOwnerDiagnostics();
    }
  }

  @override
  void dispose() {
    _liveTimer?.cancel();
    super.dispose();
  }

  void _restartLiveTimer() {
    _liveTimer?.cancel();
    _liveTimer = null;
    if (!_autoRefresh) return;
    _liveTimer = Timer.periodic(
      const Duration(seconds: 15),
      (_) => _refreshLiveTelemetry(),
    );
  }

  Future<void> _refreshLiveTelemetry() async {
    if (_refreshingLive) return;
    final bvid = _liveAnalytics.bvid;
    if (bvid.isEmpty) return;
    setState(() => _refreshingLive = true);
    try {
      final introRes = await VideoHttp.videoIntro(bvid: bvid);
      VideoDetailedAnalytics nextAnalytics = _liveAnalytics;
      int? effectiveCid = _cid;
      if (introRes case Success(:final response)) {
        nextAnalytics = VideoDetailedAnalytics.fromVideoDetail(response);
        effectiveCid ??= response.cid ?? response.pages?.firstOrNull?.cid;
      }

      String? onlineTotal = _onlineTotal;
      String? onlineCount = _onlineCount;
      List<VideoTagItem> nextTags = _tags;

      final futures = <Future<void>>[];
      if (effectiveCid != null && effectiveCid > 0) {
        futures.add(
          VideoHttp.onlineTotalDetailed(
            aid: nextAnalytics.aid > 0 ? nextAnalytics.aid : null,
            bvid: bvid,
            cid: effectiveCid,
          ).then((r) {
            if (r case Success(:final response)) {
              onlineTotal = response.total;
              onlineCount = response.count;
            }
          }).catchError((_) {}),
        );
      }
      if (_tags.isEmpty) {
        futures.add(
          UserHttp.videoTags(
            bvid: bvid,
            cid: effectiveCid,
          ).then((r) {
            if (r case Success(:final response) when response != null) {
              nextTags = response
                  .where((e) => e.tagName?.isNotEmpty == true)
                  .toList();
            }
          }).catchError((_) {}),
        );
      }
      if (futures.isNotEmpty) {
        await Future.wait(futures);
      }

      if (!mounted) return;
      setState(() {
        _liveAnalytics = nextAnalytics;
        _cid = effectiveCid;
        _onlineTotal = onlineTotal;
        _onlineCount = onlineCount;
        _tags = nextTags;
        _lastSyncedAt = DateTime.now();
        _refreshingLive = false;
      });
    } catch (_) {
      if (mounted) {
        setState(() => _refreshingLive = false);
      }
    }
  }

  Future<void> _loadOwnerDiagnostics() async {
    setState(() => _loadingOwnerExtra = true);
    final results = await Future.wait([
      CreatorHttp.limitReasons(widget.analytics.aid),
      CreatorHttp.videoAiStatus(widget.analytics.aid),
    ]);
    if (!mounted) return;
    final limitRes = results[0] as LoadingState<List<String>>;
    final aiRes = results[1] as LoadingState<Map<String, dynamic>>;
    setState(() {
      _loadingOwnerExtra = false;
      _limitReasons = limitRes.dataOrNull;
      _aiStatus = aiRes.dataOrNull;
    });
  }

  void _openSharePoster(
    VideoDetailedAnalytics a,
    String? resolvedTname,
  ) {
    final b = _baselineAnalytics;
    String? fmtDelta(int cur, int base) {
      final d = cur - base;
      return d > 0 ? '+$d' : null;
    }

    final tags = <String>[
      if (resolvedTname != null && resolvedTname.isNotEmpty) resolvedTname,
      if (a.bvid.isNotEmpty) a.bvid,
      if (_onlineTotal != null && _onlineTotal!.isNotEmpty)
        '实时在看 $_onlineTotal',
      if (a.nowRank > 0) '榜第 ${a.nowRank} 名',
      if (a.hisRank > 0) '最高第 ${a.hisRank} 名',
      ..._tags.take(3).map((t) => '#${t.tagName}'),
    ];
    final maxRate = [
      a.likeRate,
      a.coinRate,
      a.favRate,
      a.shareRate,
      a.replyRate,
    ].fold<double>(0.01, max);

    AnalyticsSharePosterDialog.show(
      context,
      data: AnalyticsSharePosterData(
        badge: '视频数据战报',
        title: a.title.isNotEmpty ? a.title : '哔哩哔哩视频详细数据',
        subtitle:
            '时长 ${DurationUtils.formatDuration(a.durationSec)} · 总互动率 ${a.engagementRate.toStringAsFixed(2)}% · 弹幕密度 ${a.danmakuPerMinute.toStringAsFixed(1)}/分',
        coverUrl: a.coverUrl.isNotEmpty ? a.coverUrl : null,
        authorName: a.authorName.isNotEmpty ? a.authorName : null,
        authorAvatar: a.authorAvatar.isNotEmpty ? a.authorAvatar : null,
        tags: tags,
        metrics: [
          AnalyticsPosterMetric(
            label: '播放量',
            value: _exactFormat.format(a.view),
            delta: fmtDelta(a.view, b.view),
          ),
          AnalyticsPosterMetric(
            label: '点赞数',
            value: _exactFormat.format(a.like),
            delta: fmtDelta(a.like, b.like),
          ),
          AnalyticsPosterMetric(
            label: '投币数',
            value: _exactFormat.format(a.coin),
            delta: fmtDelta(a.coin, b.coin),
          ),
          AnalyticsPosterMetric(
            label: '收藏数',
            value: _exactFormat.format(a.favorite),
            delta: fmtDelta(a.favorite, b.favorite),
          ),
          AnalyticsPosterMetric(
            label: '分享数',
            value: _exactFormat.format(a.share),
            delta: fmtDelta(a.share, b.share),
          ),
          AnalyticsPosterMetric(
            label: '评论数',
            value: _exactFormat.format(a.reply),
            delta: fmtDelta(a.reply, b.reply),
          ),
          AnalyticsPosterMetric(
            label: '弹幕数',
            value: _exactFormat.format(a.danmaku),
            delta: fmtDelta(a.danmaku, b.danmaku),
          ),
        ],
        bars: [
          AnalyticsPosterBar(
            label: '点赞率',
            ratio: a.likeRate / maxRate,
            valueText: '${a.likeRate.toStringAsFixed(2)}%',
          ),
          AnalyticsPosterBar(
            label: '投币率',
            ratio: a.coinRate / maxRate,
            valueText: '${a.coinRate.toStringAsFixed(2)}%',
          ),
          AnalyticsPosterBar(
            label: '收藏率',
            ratio: a.favRate / maxRate,
            valueText: '${a.favRate.toStringAsFixed(2)}%',
          ),
          AnalyticsPosterBar(
            label: '总互动',
            ratio: 1.0,
            valueText: '${a.engagementRate.toStringAsFixed(2)}%',
          ),
        ],
        qrUrl: a.bvid.isNotEmpty
            ? 'https://www.bilibili.com/video/${a.bvid}'
            : null,
        filePrefix: 'piliplus_video_stats_${a.bvid.isNotEmpty ? a.bvid : a.aid}',
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final a = _liveAnalytics;
    final resolvedTname = PartitionUtils.resolveDisplayName(
      tid: a.tid,
      tname: a.tname,
    );

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 28),
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                '视频实时详细数据',
                style: theme.textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            if (_refreshingLive)
              const SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            IconButton(
              tooltip: _autoRefresh ? '已开启 15s 实时自动刷新' : '已暂停自动刷新',
              onPressed: () {
                setState(() => _autoRefresh = !_autoRefresh);
                _restartLiveTimer();
              },
              icon: DesignThemeIcon(
                icon: _autoRefresh
                    ? Icons.sync_rounded
                    : Icons.sync_disabled_rounded,
                role: AppIconRole.sync,
                selected: _autoRefresh,
                size: 20,
                color: _autoRefresh ? cs.primary : cs.outline,
              ),
            ),
            IconButton(
              tooltip: '生成数据分享图',
              onPressed: () => _openSharePoster(a, resolvedTname),
              icon: const DesignThemeIcon(role: AppIconRole.share, size: 20),
            ),
            IconButton(
              tooltip: '立即刷新实时数据',
              onPressed: _refreshingLive ? null : _refreshLiveTelemetry,
              icon: const DesignThemeIcon(role: AppIconRole.refresh, size: 20),
            ),
          ],
        ),
        if (_onlineTotal != null || _lastSyncedAt != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Wrap(
              spacing: 8,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (_onlineTotal != null)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: cs.primaryContainer.withValues(alpha: 0.7),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        DesignThemeIcon(
                          role: AppIconRole.live,
                          size: 14,
                          color: cs.primary,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          '实时在看 $_onlineTotal${_onlineCount != null && _onlineCount != '0' && _onlineCount != _onlineTotal ? '（网页 $_onlineCount）' : ''}',
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: cs.onPrimaryContainer,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                if (_lastSyncedAt != null)
                  Text(
                    '实时同步于 ${DateFormat('HH:mm:ss').format(_lastSyncedAt!)}',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: cs.outline,
                    ),
                  ),
              ],
            ),
          ),
        Text(
          a.title,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            if (resolvedTname != null && resolvedTname.isNotEmpty)
              VideoPartitionChip(tname: resolvedTname, tid: a.tid),
            if (a.bvid.isNotEmpty)
              Chip(
                label: Text(a.bvid),
                visualDensity: VisualDensity.compact,
              ),
            Chip(
              label: Text('av${a.aid}'),
              visualDensity: VisualDensity.compact,
            ),
            Chip(
              label: Text(a.copyright == 2 ? '转载' : '自制'),
              visualDensity: VisualDensity.compact,
            ),
            if (a.nowRank > 0)
              Chip(
                avatar: DesignThemeIcon(
                  role: AppIconRole.trending,
                  size: 16,
                  color: cs.primary,
                ),
                label: Text('当前榜第 ${a.nowRank} 名'),
                visualDensity: VisualDensity.compact,
              ),
            if (a.hisRank > 0)
              Chip(
                avatar: const DesignThemeIcon(role: AppIconRole.badge, size: 16),
                label: Text('全站最高第 ${a.hisRank} 名'),
                visualDensity: VisualDensity.compact,
              ),
          ],
        ),
        const SizedBox(height: 14),
        _buildExactGrid(theme, a),
        const SizedBox(height: 16),
        _buildConversionChartCard(theme, cs, a),
        if (_tags.isNotEmpty) ...[
          const SizedBox(height: 14),
          _buildTagsSection(theme, cs),
        ],
        const SizedBox(height: 14),
        _buildMetaSection(theme, cs, a, resolvedTname),
        if (_isOwner) ...[
          const SizedBox(height: 14),
          _buildOwnerStudioCard(theme, cs, a),
        ],
      ],
    );
  }

  Widget _buildExactGrid(ThemeData theme, VideoDetailedAnalytics a) {
    final b = _baselineAnalytics;
    final items = [
      ('播放量', a.view, a.view - b.view, Icons.play_circle_outline),
      ('点赞数', a.like, a.like - b.like, Icons.thumb_up_outlined),
      ('投币数', a.coin, a.coin - b.coin, Icons.monetization_on_outlined),
      ('收藏数', a.favorite, a.favorite - b.favorite, Icons.star_border_rounded),
      ('分享数', a.share, a.share - b.share, Icons.share_outlined),
      ('评论数', a.reply, a.reply - b.reply, Icons.comment_outlined),
      ('弹幕数', a.danmaku, a.danmaku - b.danmaku, Icons.subtitles_outlined),
      (
        '弹幕密度',
        -1,
        0,
        Icons.speed_outlined,
      ),
    ];

    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: items.length,
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 175,
        mainAxisExtent: 76,
        mainAxisSpacing: 8,
        crossAxisSpacing: 8,
      ),
      itemBuilder: (context, idx) {
        final (label, numVal, delta, icon) = items[idx];
        final value = numVal >= 0
            ? _exactFormat.format(numVal)
            : '${a.danmakuPerMinute.toStringAsFixed(1)}/分';
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: theme.colorScheme.surfaceContainerLow,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  DesignThemeIcon(
                    icon: icon,
                    size: 15,
                    color: theme.colorScheme.primary,
                  ),
                  const SizedBox(width: 5),
                  Expanded(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: theme.colorScheme.outline,
                      ),
                    ),
                  ),
                  if (delta > 0)
                    Text(
                      '+$delta',
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        color: theme.colorScheme.primary,
                      ),
                    ),
                ],
              ),
              Text(
                value,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildTagsSection(ThemeData theme, ColorScheme cs) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: cs.surfaceContainerLow,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '实时标签与话题 (${_tags.length})',
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: _tags
                .map(
                  (t) => ActionChip(
                    visualDensity: VisualDensity.compact,
                    label: Text('# ${t.tagName}'),
                    onPressed: () {
                      Get.toNamed(
                        '/searchResult',
                        parameters: {
                          'keyword': t.tagName!,
                          'searchType': SearchType.video.index.toString(),
                        },
                      );
                    },
                  ),
                )
                .toList(),
          ),
        ],
      ),
    );
  }

  Widget _buildConversionChartCard(
    ThemeData theme,
    ColorScheme cs,
    VideoDetailedAnalytics a,
  ) {
    final shareColor = HSLColor.fromColor(cs.primary)
        .withHue((HSLColor.fromColor(cs.primary).hue + 145) % 360)
        .withSaturation(0.62)
        .toColor();
    final replyColor = HSLColor.fromColor(cs.primary)
        .withHue((HSLColor.fromColor(cs.primary).hue + 40) % 360)
        .withSaturation(0.68)
        .toColor();
    final rates = [
      ('点赞率', a.likeRate, cs.primary),
      ('投币率', a.coinRate, cs.tertiary),
      ('收藏率', a.favRate, cs.secondary),
      ('分享率', a.shareRate, shareColor),
      ('评论率', a.replyRate, replyColor),
    ];
    final maxRate = rates.map((e) => e.$2).fold<double>(0.0, max);
    final chartMaxY = maxRate > 0 ? maxRate * 1.22 : 5.0;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: cs.surfaceContainerLow,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                '互动转化率透视',
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              const Spacer(),
              Text(
                '总互动率 ${a.engagementRate.toStringAsFixed(2)}%',
                style: theme.textTheme.labelLarge?.copyWith(
                  color: cs.primary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          RepaintBoundary(
            child: SizedBox(
              height: 164,
              child: BarChart(
                BarChartData(
                  alignment: BarChartAlignment.spaceAround,
                  minY: 0,
                  maxY: chartMaxY,
                  barTouchData: BarTouchData(
                    enabled: true,
                    touchTooltipData: BarTouchTooltipData(
                      getTooltipColor: (_) => cs.inverseSurface,
                      tooltipBorderRadius: BorderRadius.circular(8),
                      getTooltipItem: (group, groupIndex, rod, rodIndex) {
                        final item = rates[group.x];
                        return BarTooltipItem(
                          '${item.$1}\n${item.$2.toStringAsFixed(2)}%',
                          TextStyle(
                            color: cs.onInverseSurface,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                          ),
                        );
                      },
                    ),
                  ),
                  gridData: FlGridData(
                    show: true,
                    drawVerticalLine: false,
                    horizontalInterval: max(0.5, chartMaxY / 3),
                    getDrawingHorizontalLine: (_) => FlLine(
                      color: cs.outlineVariant.withValues(alpha: 0.35),
                      strokeWidth: 0.8,
                      dashArray: const [3, 4],
                    ),
                  ),
                  borderData: FlBorderData(show: false),
                  titlesData: FlTitlesData(
                    topTitles: const AxisTitles(
                      sideTitles: SideTitles(showTitles: false),
                    ),
                    rightTitles: const AxisTitles(
                      sideTitles: SideTitles(showTitles: false),
                    ),
                    leftTitles: AxisTitles(
                      sideTitles: SideTitles(
                        showTitles: true,
                        reservedSize: 38,
                        interval: max(0.5, chartMaxY / 3),
                        getTitlesWidget: (val, meta) {
                          return SideTitleWidget(
                            meta: meta,
                            child: Text(
                              '${val.toStringAsFixed(1)}%',
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: cs.outline,
                                fontSize: 10,
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                    bottomTitles: AxisTitles(
                      sideTitles: SideTitles(
                        showTitles: true,
                        reservedSize: 28,
                        getTitlesWidget: (val, _) {
                          final idx = val.toInt();
                          if (idx < 0 || idx >= rates.length) {
                            return const SizedBox.shrink();
                          }
                          return Padding(
                            padding: const EdgeInsets.only(top: 6),
                            child: Text(
                              rates[idx].$1,
                              style: theme.textTheme.labelSmall,
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                  barGroups: List.generate(rates.length, (i) {
                    return BarChartGroupData(
                      x: i,
                      barRods: [
                        BarChartRodData(
                          toY: rates[i].$2,
                          width: 22,
                          color: rates[i].$3,
                          borderRadius: const BorderRadius.vertical(
                            top: Radius.circular(6),
                          ),
                        ),
                      ],
                    );
                  }),
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 12,
            runSpacing: 6,
            children: [
              for (final (name, rate, color) in rates)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        color: color,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 5),
                    Text(
                      '$name ${rate.toStringAsFixed(2)}%',
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              Text(
                '币赞比 ${a.coinToLikeRatio.toStringAsFixed(1)}%',
                style: theme.textTheme.labelMedium?.copyWith(
                  color: cs.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildMetaSection(
    ThemeData theme,
    ColorScheme cs,
    VideoDetailedAnalytics a,
    String? resolvedTname,
  ) {
    final fullPath = PartitionCatalog.resolveFullPath(
      tid: a.tid,
      tname: resolvedTname,
    );
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: cs.surfaceContainerLow,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '稿件档案',
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            '投稿分区：${fullPath ?? resolvedTname ?? '未识别'}${a.tid != null ? ' (tid: ${a.tid})' : ''}',
          ),
          Text('视频时长：${DurationUtils.formatDuration(a.durationSec)}（共 ${a.partCount} P）'),
          if (a.pubDate > 0)
            Text('发布时间：${DateFormatUtils.longFormatDs.format(DateTime.fromMillisecondsSinceEpoch(a.pubDate * 1000))}'),
        ],
      ),
    );
  }

  Widget _buildOwnerStudioCard(
    ThemeData theme,
    ColorScheme cs,
    VideoDetailedAnalytics a,
  ) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: cs.primaryContainer.withValues(alpha: 0.35),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: cs.primary.withValues(alpha: 0.25)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.analytics_outlined, color: cs.primary, size: 18),
              const SizedBox(width: 6),
              Text(
                '创作者专属诊断与快捷管理',
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: cs.primary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (_loadingOwnerExtra)
            const LinearProgressIndicator()
          else ...[
            if (_limitReasons != null && _limitReasons!.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(
                  '审核/推荐诊断提示：${_limitReasons!.join('；')}',
                  style: TextStyle(color: cs.error),
                ),
              )
            else
              const Text('未检测到公开限流/异常锁定记录。'),
            if (_aiStatus != null && _aiStatus!.isNotEmpty)
              Text(
                'AI 审核状态：${_aiStatus!['status_desc'] ?? _aiStatus!['state'] ?? '正常'}',
                style: theme.textTheme.bodySmall,
              ),
          ],
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton.tonalIcon(
                onPressed: () {
                  Get.back();
                  Get.toNamed('/editVideo', arguments: {'aid': a.aid});
                },
                icon: const Icon(Icons.edit_outlined, size: 18),
                label: const Text('编辑稿件信息'),
              ),
              OutlinedButton.icon(
                onPressed: () {
                  PageUtils.handleWebview(
                    'https://member.bilibili.com/studio/gabriel/data-center/detail?aid=${a.aid}',
                    inApp: true,
                  );
                },
                icon: const Icon(Icons.open_in_new, size: 18),
                label: const Text('H5 数据中心详情'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
