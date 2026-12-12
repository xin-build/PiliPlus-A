import 'dart:math' as math;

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
import 'package:PiliPlus/utils/num_utils.dart';
import 'package:PiliPlus/utils/page_utils.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:get/get.dart';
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
            Success(:final response) => RefreshIndicator(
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
            onPressed: () => Get.toNamed('/publishVideo'),
            icon: const DesignThemeIcon(role: AppIconRole.upload),
            label: const Text('发布新视频'),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: FilledButton.tonalIcon(
            onPressed: () => Get.toNamed('/manuscripts'),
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
        bars: metrics.take(4).map((m) {
          return AnalyticsPosterBar(
            label: m.title,
            ratio: m.thirtyNum <= 0 ? 0.05 : m.thirtyNum / maxThirty,
            valueText: NumUtils.numFormat(m.thirtyNum),
          );
        }).toList(),
        filePrefix: 'piliplus_creator_stats',
      ),
    );
  }

  Widget _buildDataCenterSection(
    ThemeData theme,
    ColorScheme cs,
    CreatorIndexData data,
  ) {
    final metrics = data.stats;
    final visibleMetrics =
        _expandStats || metrics.length <= 4 ? metrics : metrics.sublist(0, 4);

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
            const SizedBox(height: 8),
            GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: visibleMetrics.length,
              gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: 175,
                mainAxisExtent: 86,
                mainAxisSpacing: 8,
                crossAxisSpacing: 8,
              ),
              itemBuilder: (context, idx) {
                final m = visibleMetrics[idx];
                return InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: m.url?.isNotEmpty == true
                      ? () => PageUtils.handleWebview(m.url!, inApp: true)
                      : null,
                  child: Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: cs.surface,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          m.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: cs.outline,
                          ),
                        ),
                        Text(
                          NumUtils.numFormat(m.thirtyNum),
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          '昨日 ${m.lastNum >= 0 ? '+${m.lastNum}' : '${m.lastNum}'}',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: m.lastNum > 0 ? cs.primary : cs.outline,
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
            Builder(
              builder: (_) {
                final hasNegative = visibleMetrics.any((m) => m.lastNum < 0);
                final rawMax = visibleMetrics.fold<double>(
                  0.0,
                  (acc, m) => math.max(acc, m.lastNum.toDouble()),
                );
                final rawMin = visibleMetrics.fold<double>(
                  0.0,
                  (acc, m) => math.min(acc, m.lastNum.toDouble()),
                );
                final chartMaxY = rawMax > 0
                    ? rawMax * 1.18
                    : (hasNegative ? 1.0 : 10.0);
                final chartMinY = rawMin < 0 ? rawMin * 1.18 : 0.0;
                final span = math.max(1.0, chartMaxY - chartMinY);
                return RepaintBoundary(
                  child: SizedBox(
                    height: 150,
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
                              final delta = item.lastNum;
                              final sign = delta > 0 ? '+' : '';
                              return BarTooltipItem(
                                '${item.title}\n$sign${NumUtils.numFormat(delta)}',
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
                          horizontalInterval: span / 3,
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
                              reservedSize: 40,
                              interval: span / 2,
                              getTitlesWidget: (v, meta) {
                                return SideTitleWidget(
                                  meta: meta,
                                  child: Text(
                                    NumUtils.numFormat(v.round()),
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
                              reservedSize: 26,
                              getTitlesWidget: (v, _) {
                                final idx = v.toInt();
                                if (idx < 0 || idx >= visibleMetrics.length) {
                                  return const SizedBox.shrink();
                                }
                                final t = visibleMetrics[idx].title;
                                return Padding(
                                  padding: const EdgeInsets.only(top: 6),
                                  child: Text(
                                    t.length > 4 ? t.substring(0, 4) : t,
                                    style: theme.textTheme.labelSmall,
                                  ),
                                );
                              },
                            ),
                          ),
                        ),
                        barGroups: List.generate(visibleMetrics.length, (i) {
                          final delta = visibleMetrics[i].lastNum.toDouble();
                          final isNeg = delta < 0;
                          return BarChartGroupData(
                            x: i,
                            barRods: [
                              BarChartRodData(
                                fromY: 0,
                                toY: delta,
                                width: 18,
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
                onPressed: () => Get.toNamed('/manuscripts'),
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
                onPressed: () =>
                    Get.toNamed('/editVideo', arguments: {'aid': item.aid}),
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
                ActionChip(
                  avatar: DesignThemeIcon(icon: icon, size: 16),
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
