import 'dart:math' as math;

import 'package:PiliPlus/common/widgets/flutter/refresh_indicator.dart';

import 'package:PiliPlus/common/widgets/image/network_img_layer.dart';
import 'package:PiliPlus/common/widgets/loading_widget/http_error.dart';
import 'package:PiliPlus/common/widgets/motion_widgets.dart';
import 'package:PiliPlus/common/widgets/multitask/mini_window_route_scope.dart';
import 'package:PiliPlus/common/widgets/multitask/multitask_overlay.dart';
import 'package:PiliPlus/common/widgets/share/analytics_share_poster.dart';
import 'package:PiliPlus/http/creator.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/models_new/creator/creator_models.dart';
import 'package:PiliPlus/utils/app_theme_icons.dart';
import 'package:PiliPlus/utils/design_style.dart';
import 'package:PiliPlus/utils/num_utils.dart';
import 'package:PiliPlus/utils/page_utils.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:material_ui/material_ui.dart';

/// 创作中心首页（数据总览 + 稿件入口 + 发布视频 + H5 数据中心）
class CreatorCenterPage extends StatefulWidget {
  const CreatorCenterPage({super.key});

  @override
  State<CreatorCenterPage> createState() => _CreatorCenterPageState();
}

class _CreatorCenterPageState extends State<CreatorCenterPage> {
  LoadingState<CreatorIndexData> _state = LoadingState.loading();
  bool _expandStats = false;
  bool _showThirtyDayChart = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _state = LoadingState.loading());
    final res = await CreatorHttp.indexV4();
    if (!mounted) return;
    setState(() => _state = res);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('创作中心'),
        actions: [
          IconButton(
            tooltip: '发布视频',
            onPressed: () => RouteScope.pushNamed(context, '/publishVideo'),
            icon: const DesignThemeIcon(role: AppIconRole.publish),
          ),
          IconButton(
            tooltip: '稿件管理',
            onPressed: () => RouteScope.pushNamed(context, '/manuscripts'),
            icon: const DesignThemeIcon(role: AppIconRole.video),
          ),
          const MultitaskAppBarAction(
            title: '创作中心',
            icon: Icons.bar_chart_rounded,
          ),
          if (_state case Success(:final response))
            IconButton(
              tooltip: '生成数据分享图',
              onPressed: () => _openCreatorSharePoster(response),
              icon: const DesignThemeIcon(role: AppIconRole.share),
            ),
          IconButton(
            tooltip: '刷新',
            onPressed: _load,
            icon: const DesignThemeIcon(role: AppIconRole.refresh),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: MotionSwitcher(
          child: switch (_state) {
            Loading() => const Center(
              key: ValueKey('loading'),
              child: CircularProgressIndicator(),
            ),
            Error(:final errMsg) => CustomScrollView(
              key: const ValueKey('error'),
              slivers: [
                HttpError(errMsg: errMsg, onReload: _load),
              ],
            ),
            Success(:final response) => refreshIndicator(
              key: const ValueKey('ready'),
              onRefresh: _load,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 36),
                children: [
                  _buildQuickActions(cs),
                  const SizedBox(height: 16),
                  _buildDataCenterSection(theme, cs, response),
                  if (response.latestArchive != null) ...[
                    const SizedBox(height: 16),
                    _buildLatestArchiveCard(theme, cs, response.latestArchive!),
                  ],
                  const SizedBox(height: 16),
                  _buildH5CenterLinks(theme, cs, response),
                ],
              ),
            ),
          },
        ),
      ),
    );
  }

  Widget _buildQuickActions(ColorScheme cs) {
    return Row(
      children: [
        Expanded(
          child: FilledButton.icon(
            onPressed: () => RouteScope.pushNamed(context, '/publishVideo'),
            icon: const DesignThemeIcon(role: AppIconRole.upload),
            label: const Text('发布新视频'),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: FilledButton.tonalIcon(
            onPressed: () => RouteScope.pushNamed(context, '/manuscripts'),
            icon: const DesignThemeIcon(role: AppIconRole.edit),
            label: const Text('稿件管理/编辑'),
          ),
        ),
      ],
    );
  }

  void _openCreatorSharePoster(CreatorIndexData data) {
    final metrics = data.stats;
    final latest = data.latestArchive;
    final maxThirty = metrics.fold<double>(
      1.0,
      (acc, m) => math.max(acc, m.thirtyNum.toDouble()),
    );
    AnalyticsSharePosterDialog.show(
      context,
      data: AnalyticsSharePosterData(
        badge: '创作中心 · 30日数据战报',
        title: latest != null && latest.title.isNotEmpty
            ? '创作者数据大盘 · ${latest.title}'
            : 'B 站创作者近 30 日数据大盘',
        subtitle: '共统计 ${metrics.length} 项核心维度 · 昨日实时增量汇总',
        coverUrl: latest != null && latest.cover.isNotEmpty ? latest.cover : null,
        metrics: metrics.take(6).map((m) {
          final sign = m.lastNum > 0 ? '+' : '';
          return AnalyticsPosterMetric(
            label: m.title,
            value: NumUtils.numFormat(m.thirtyNum),
            delta: m.lastNum == 0 ? null : '昨日 $sign${NumUtils.numFormat(m.lastNum)}',
            positive: m.lastNum >= 0,
          );
        }).toList(),
        bars: metrics.take(6).map((m) {
          final v = _showThirtyDayChart ? m.thirtyNum : m.lastNum;
          final base = _showThirtyDayChart
              ? maxThirty
              : metrics.fold<double>(
                  1.0,
                  (acc, x) => math.max(acc, x.lastNum.abs().toDouble()),
                );
          return AnalyticsPosterBar(
            label: m.title,
            ratio: v <= 0 ? 0.04 : (v / base).clamp(0.04, 1.0),
            valueText: _showThirtyDayChart
                ? NumUtils.numFormat(m.thirtyNum)
                : '${m.lastNum >= 0 ? '+' : ''}${NumUtils.numFormat(m.lastNum)}',
          );
        }).toList(),
        filePrefix: 'piliplus_creator_stats',
      ),
    );
  }

  List<({String label, String value})> _deriveCreatorInsights(
    List<CreatorStatMetric> metrics,
  ) {
    int findMetric(List<String> keywords) {
      for (final m in metrics) {
        for (final k in keywords) {
          if (m.title.contains(k)) return m.thirtyNum;
        }
      }
      return 0;
    }

    final plays = findMetric(const ['播放', '观看']);
    final likes = findMetric(const ['点赞', '赞']);
    final coins = findMetric(const ['硬币', '投币']);
    final favs = findMetric(const ['收藏']);
    final replies = findMetric(const ['评论']);
    final fans = findMetric(const ['粉丝', '净增']);
    final out = <({String label, String value})>[];
    if (plays > 0) {
      final totalEngage = likes + coins + favs + replies;
      if (totalEngage > 0) {
        out.add((
          label: '30日综合互动率',
          value: '${(totalEngage * 100 / plays).toStringAsFixed(2)}%',
        ));
      }
      if (likes > 0) {
        out.add((
          label: '点赞转化率',
          value: '${(likes * 100 / plays).toStringAsFixed(2)}%',
        ));
      }
      if (coins + favs > 0) {
        out.add((
          label: '投币+收藏比',
          value: '${((coins + favs) * 100 / plays).toStringAsFixed(2)}%',
        ));
      }
      if (fans != 0) {
        out.add((
          label: '每千播放净涨粉',
          value: (fans * 1000 / plays).toStringAsFixed(2),
        ));
      }
    }
    return out;
  }

  Widget _buildDataCenterSection(
    ThemeData theme,
    ColorScheme cs,
    CreatorIndexData data,
  ) {
    final tokens = AppDesign.of(context);
    final metrics = data.stats;
    final visibleMetrics =
        _expandStats || metrics.length <= 4 ? metrics : metrics.sublist(0, 4);
    final insights = _deriveCreatorInsights(metrics);

    return DesignSurfaceCard(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              DesignThemeIcon(
                role: AppIconRole.analytics,
                color: cs.primary,
                size: 20,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  '近30日数据总览与昨日增量',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              TextButton(
                onPressed: metrics.isEmpty
                    ? null
                    : () => _openCreatorSharePoster(data),
                child: const Text('生成分享图'),
              ),
              TextButton(
                onPressed: () => PageUtils.handleWebview(
                  data.dataCenterMoreUrl ??
                      'https://member.bilibili.com/studio/gabriel/data-center/overview',
                  inApp: true,
                ),
                child: const Text('详细大盘 >'),
              ),
            ],
          ),
          if (metrics.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 16),
              child: Text('暂无创作者数据，可能尚未开通或尚未投稿'),
            )
          else ...[
            if (insights.isNotEmpty) ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final ins in insights)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: tokens.isFluent
                            ? tokens.sidebarColor
                            : tokens.elevatedFillColor,
                        borderRadius: BorderRadius.circular(tokens.controlRadius),
                        border: tokens.isFluent
                            ? Border.all(color: tokens.hairlineColor)
                            : null,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            ins.label,
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: cs.onSurfaceVariant,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Text(
                            ins.value,
                            style: theme.textTheme.labelMedium?.copyWith(
                              color: cs.primary,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ],
            const SizedBox(height: 10),
            GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: visibleMetrics.length,
              gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: 185,
                mainAxisExtent: 92,
                mainAxisSpacing: 8,
                crossAxisSpacing: 8,
              ),
              itemBuilder: (context, idx) {
                final m = visibleMetrics[idx];
                final isNeg = m.lastNum < 0;
                final sign = m.lastNum > 0 ? '+' : '';
                return DesignSurfaceCard(
                  padding: EdgeInsets.zero,
                  radius: tokens.controlRadius,
                  color: tokens.isFluent
                      ? tokens.sidebarColor
                      : tokens.elevatedFillColor,
                  onTap: m.url?.isNotEmpty == true
                      ? () => PageUtils.handleWebview(m.url!, inApp: true)
                      : null,
                  child: Padding(
                    padding: const EdgeInsets.all(10),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          m.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                        Text(
                          NumUtils.numFormat(m.thirtyNum),
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          '昨日 $sign${NumUtils.numFormat(m.lastNum)}',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: isNeg
                                ? cs.error
                                : (m.lastNum > 0 ? cs.primary : cs.outline),
                            fontWeight: m.lastNum != 0
                                ? FontWeight.w600
                                : FontWeight.w400,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
            if (metrics.length > 4)
              Align(
                alignment: Alignment.center,
                child: TextButton.icon(
                  onPressed: () => setState(() => _expandStats = !_expandStats),
                  icon: DesignThemeIcon(
                    role: _expandStats
                        ? AppIconRole.chevronUp
                        : AppIconRole.chevronDown,
                  ),
                  label: Text(_expandStats ? '收起部分指标' : '展开全部指标 (${metrics.length})'),
                ),
              ),
            const SizedBox(height: 10),
            Row(
              children: [
                Text(
                  '指标分布图表',
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: cs.onSurfaceVariant,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const Spacer(),
                DesignChoiceStrip<bool>(
                  padding: EdgeInsets.zero,
                  value: _showThirtyDayChart,
                  options: const [
                    DesignSegmentedOption<bool>(value: false, label: '昨日增量'),
                    DesignSegmentedOption<bool>(value: true, label: '30日总量'),
                  ],
                  onChanged: (v) => setState(() => _showThirtyDayChart = v),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Builder(
              builder: (_) {
                final values = [
                  for (final m in visibleMetrics)
                    (_showThirtyDayChart ? m.thirtyNum : m.lastNum).toDouble(),
                ];
                final allZero = values.every((v) => v == 0);
                final hasNegative = values.any((v) => v < 0);
                final rawMax = values.fold<double>(0.0, math.max);
                final rawMin = values.fold<double>(0.0, math.min);
                final chartMaxY = rawMax > 0
                    ? rawMax * 1.18
                    : (hasNegative ? 1.0 : 4.0);
                final chartMinY = rawMin < 0 ? rawMin * 1.18 : 0.0;
                final span = math.max(1.0, chartMaxY - chartMinY);
                final yInterval = math.max(1.0, (span / 3).ceilToDouble());
                final seenYLabels = <int>{};
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (allZero)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: Text(
                          _showThirtyDayChart
                              ? '近 30 日暂无活跃数据'
                              : '昨日增量为 0，可切换「30日总量」对比整体规模',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                      ),
                    RepaintBoundary(
                      child: SizedBox(
                        height: 164,
                        child: BarChart(
                          BarChartData(
                            alignment: BarChartAlignment.spaceAround,
                            minY: chartMinY,
                            maxY: chartMaxY,
                            extraLinesData: hasNegative
                                ? ExtraLinesData(
                                    horizontalLines: [
                                      HorizontalLine(
                                        y: 0,
                                        color: cs.outline.withValues(alpha: 0.45),
                                        strokeWidth: 1,
                                        dashArray: const [4, 4],
                                      ),
                                    ],
                                  )
                                : null,
                            barTouchData: BarTouchData(
                              enabled: true,
                              touchTooltipData: BarTouchTooltipData(
                                getTooltipColor: (_) => cs.inverseSurface,
                                tooltipBorderRadius: BorderRadius.circular(8),
                                getTooltipItem: (group, groupIndex, rod, rodIndex) {
                                  final item = visibleMetrics[group.x];
                                  final val = _showThirtyDayChart
                                      ? item.thirtyNum
                                      : item.lastNum;
                                  final sign =
                                      (!_showThirtyDayChart && val > 0) ? '+' : '';
                                  return BarTooltipItem(
                                    '${item.title}\n$sign${NumUtils.numFormat(val)}',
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
                              horizontalInterval: yInterval,
                              getDrawingHorizontalLine: (_) => FlLine(
                                color: cs.outlineVariant.withValues(alpha: 0.3),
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
                                  reservedSize: 44,
                                  interval: yInterval,
                                  getTitlesWidget: (v, meta) {
                                    final rounded = v.round();
                                    if (!seenYLabels.add(rounded)) {
                                      return const SizedBox.shrink();
                                    }
                                    return SideTitleWidget(
                                      meta: meta,
                                      child: Text(
                                        NumUtils.numFormat(rounded),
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
                                  reservedSize: 30,
                                  getTitlesWidget: (v, _) {
                                    final idx = v.toInt();
                                    if (idx < 0 || idx >= visibleMetrics.length) {
                                      return const SizedBox.shrink();
                                    }
                                    final t = visibleMetrics[idx].title;
                                    return Padding(
                                      padding: const EdgeInsets.only(top: 6),
                                      child: Text(
                                        t.length > 6 ? t.substring(0, 6) : t,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: theme.textTheme.labelSmall
                                            ?.copyWith(fontSize: 10.5),
                                      ),
                                    );
                                  },
                                ),
                              ),
                            ),
                            barGroups: List.generate(visibleMetrics.length, (i) {
                              final val = values[i];
                              final isNeg = val < 0;
                              return BarChartGroupData(
                                x: i,
                                barRods: [
                                  BarChartRodData(
                                    fromY: 0,
                                    toY: val,
                                    width: visibleMetrics.length > 6 ? 14 : 18,
                                    color: isNeg ? cs.error : cs.primary,
                                    borderRadius: isNeg
                                        ? const BorderRadius.vertical(
                                            bottom: Radius.circular(6),
                                          )
                                        : const BorderRadius.vertical(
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
                  ],
                );
              },
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildLatestArchiveCard(
    ThemeData theme,
    ColorScheme cs,
    CreatorManuscriptItem item,
  ) {
    return DesignSurfaceCard(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '最新投稿动态',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              TextButton(
                onPressed: () => RouteScope.pushNamed(context, '/manuscripts'),
                child: const Text('全部稿件 >'),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              NetworkImgLayer(
                width: 120,
                height: 75,
                src: item.cover,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '播放 ${NumUtils.numFormat(item.stat.view)} · 弹幕 ${NumUtils.numFormat(item.stat.danmaku)} · 评论 ${NumUtils.numFormat(item.stat.reply)}',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: cs.outline,
                      ),
                    ),
                    if (item.stateDesc.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        item.stateDesc,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: item.isRejected ? cs.error : cs.primary,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            children: [
              OutlinedButton.icon(
                onPressed: () => RouteScope.pushNamed(
                  context,
                  '/editVideo',
                  arguments: {'aid': item.aid},
                ),
                icon: const DesignThemeIcon(role: AppIconRole.edit, size: 16),
                label: const Text('编辑信息'),
              ),
              OutlinedButton.icon(
                onPressed: () => PageUtils.handleWebview(
                  item.statsUrl ??
                      'https://member.bilibili.com/studio/gabriel/data-center/detail?aid=${item.aid}',
                  inApp: true,
                ),
                icon: const DesignThemeIcon(
                  role: AppIconRole.analytics,
                  size: 16,
                ),
                label: const Text('单稿详细数据'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildH5CenterLinks(
    ThemeData theme,
    ColorScheme cs,
    CreatorIndexData data,
  ) {
    final fixedTools = [
      (
        '数据中心',
        'https://member.bilibili.com/studio/gabriel/data-center/overview',
        Icons.query_stats,
      ),
      (
        '粉丝管理',
        'https://member.bilibili.com/studio/gabriel/fans-manage/overview',
        Icons.groups_outlined,
      ),
      (
        '互动管理',
        'https://member.bilibili.com/studio/gabriel/inc-mgmt',
        Icons.forum_outlined,
      ),
      (
        '收益中心',
        'https://member.bilibili.com/york/excitation/h5/income/summary',
        Icons.account_balance_wallet_outlined,
      ),
    ];

    return DesignSurfaceCard(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '官方创作工具扩展 (WebView 鉴权直达)',
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final (title, url, icon) in fixedTools)
                DesignActionChip(
                  avatar: DesignThemeIcon.adapt(Icon(icon, size: 15)),
                  label: Text(title),
                  onPressed: () => PageUtils.handleWebview(url, inApp: true),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
