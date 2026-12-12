import 'dart:math' as math;

import 'package:PiliPlus/ai_agent/models/agent_models.dart';
import 'package:PiliPlus/ai_agent/runtime/agent_runtime.dart';
import 'package:PiliPlus/common/widgets/share/analytics_share_poster.dart';
import 'package:PiliPlus/utils/app_theme_icons.dart';
import 'package:PiliPlus/utils/design_style.dart';
import 'package:PiliPlus/utils/utils.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

/// AI Agent Token 消耗、延迟统计、成本分析与多维度调用仪表盘
class AgentUsageDashboardTab extends StatefulWidget {
  const AgentUsageDashboardTab({
    super.key,
    required this.controller,
    required this.isDesktop,
  });

  final AiAgentController controller;
  final bool isDesktop;

  @override
  State<AgentUsageDashboardTab> createState() => _AgentUsageDashboardTabState();
}

class _AgentUsageDashboardTabState extends State<AgentUsageDashboardTab> {
  int _rangeDays = 0; // 0=全部, 1=24h, 7=7d, 30=30d
  String? _sourceFilter;

  String _fmtTime(int tsMs) {
    final dt = DateTime.fromMillisecondsSinceEpoch(tsMs);
    return '${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')} '
        '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}:${dt.second.toString().padLeft(2, '0')}';
  }

  String _sourceLabel(String src) => switch (src) {
        'chat' => '前台对话',
        'heartbeat' => '自主心跳',
        'burst' => '并发批处理',
        'subagent' => '子代理',
        'compactor' => '上下文压缩',
        'cron' => '定时任务',
        _ => src.isEmpty ? '其他' : src,
      };

  List<AgentUsageRecord> _filterRecords(List<AgentUsageRecord> all) {
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final cutoff = _rangeDays > 0 ? nowMs - _rangeDays * 86400000 : 0;
    return all.where((r) {
      if (_rangeDays > 0 && r.timestampMs < cutoff) return false;
      if (_sourceFilter != null && r.source != _sourceFilter) return false;
      return true;
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final tokens = AppDesign.of(context);

    return Obx(() {
      final allRecords = widget.controller.usageRecords.toList();
      final records = _filterRecords(allRecords);

      int prompt = 0;
      int comp = 0;
      int cached = 0;
      int toolsCount = 0;
      double totalCost = 0;
      double totalUncachedCost = 0;
      int latencySum = 0;
      int successCount = 0;
      final latencies = <int>[];
      final sourceMap = <String, int>{};
      final modelAccum = <String, List<AgentUsageRecord>>{};

      for (final r in records) {
        prompt += r.promptTokens;
        comp += r.completionTokens;
        cached += r.cachedTokens;
        toolsCount += r.toolCallsCount;
        totalCost += r.estimatedCostUsd;
        totalUncachedCost += AgentRuntime.estimateCostUsd(
          r.modelId,
          r.promptTokens,
          r.completionTokens,
          cachedTokens: 0,
        );
        latencySum += r.latencyMs;
        latencies.add(r.latencyMs);
        if (r.success) successCount++;
        final mKey = r.modelId.isNotEmpty ? r.modelId : 'unknown';
        modelAccum.putIfAbsent(mKey, () => <AgentUsageRecord>[]).add(r);
        sourceMap[r.source] = (sourceMap[r.source] ?? 0) + r.totalTokens;
      }

      latencies.sort();
      final p95Ms = latencies.isEmpty
          ? 0
          : latencies[((latencies.length - 1) * 0.95).round()];
      final avgLatMs = records.isEmpty ? 0.0 : latencySum / records.length;
      final totalTok = prompt + comp;
      final cacheHitRate = prompt > 0 ? (cached / prompt).clamp(0.0, 1.0) : 0.0;
      final cacheSavedUsd = math.max(0.0, totalUncachedCost - totalCost);
      final successRate = records.isEmpty
          ? 100.0
          : (successCount / records.length * 100.0);
      final totalSec = latencySum / 1000.0;
      final outTokPerSec = totalSec > 0 ? (comp / totalSec) : 0.0;

      final byModel = <
        String,
        ({
          int requests,
          int tokens,
          int promptTokens,
          int completionTokens,
          int cachedTokens,
          double cost,
          int avgLatencyMs,
        })
      >{};
      for (final e in modelAccum.entries) {
        final list = e.value;
        int mTok = 0;
        int mPrompt = 0;
        int mComp = 0;
        int mCached = 0;
        double mCost = 0;
        int mLat = 0;
        for (final x in list) {
          mTok += x.totalTokens;
          mPrompt += x.promptTokens;
          mComp += x.completionTokens;
          mCached += x.cachedTokens;
          mCost += x.estimatedCostUsd;
          mLat += x.latencyMs;
        }
        byModel[e.key] = (
          requests: list.length,
          tokens: mTok,
          promptTokens: mPrompt,
          completionTokens: mComp,
          cachedTokens: mCached,
          cost: mCost,
          avgLatencyMs: list.isEmpty ? 0 : (mLat ~/ list.length),
        );
      }

      final modelEntries = byModel.entries.toList()
        ..sort((a, b) => b.value.tokens.compareTo(a.value.tokens));
      final sourceEntries = sourceMap.entries.where((e) => e.value > 0).toList()
        ..sort((a, b) => b.value.compareTo(a.value));
      final maxPosterTok = sourceEntries.isEmpty
          ? 1.0
          : sourceEntries.fold<double>(
              1.0,
              (acc, e) => math.max(acc, e.value.toDouble()),
            );

      final palette = [
        cs.primary,
        cs.tertiary,
        cs.secondary,
        cs.primary.withValues(alpha: 0.65),
        Colors.amber.shade700,
        cs.error,
      ];

      final chronoRecent = records.take(24).toList().reversed.toList();

      return ListView(
        padding: EdgeInsets.fromLTRB(
          16,
          16,
          16,
          MediaQuery.viewPaddingOf(context).bottom + 24,
        ),
        children: [
          Wrap(
            spacing: 10,
            runSpacing: 10,
            crossAxisAlignment: WrapCrossAlignment.center,
            alignment: WrapAlignment.spaceBetween,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '使用数据与模型遥测账本',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text(
                    '覆盖对话、心跳、并发回复、子代理、压缩与定时任务的实时 Token、P95 延迟与缓存节省分析。',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: cs.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  OutlinedButton.icon(
                    onPressed: records.isEmpty
                        ? null
                        : () {
                            AnalyticsSharePosterDialog.show(
                              context,
                              data: AnalyticsSharePosterData(
                                badge: 'AI Agent 遥测战报',
                                title: 'PiliPlus AI 智能体多维运行账本',
                                subtitle:
                                    '成功率 ${successRate.toStringAsFixed(1)}% · P95 $p95Ms ms · 缓存省 \$${cacheSavedUsd.toStringAsFixed(4)}',
                                metrics: [
                                  AnalyticsPosterMetric(
                                    label: '推理轮次 / 工具',
                                    value: '${records.length} 次 · $toolsCount 工具',
                                    delta: '成功率 ${successRate.toStringAsFixed(0)}%',
                                  ),
                                  AnalyticsPosterMetric(
                                    label: '累计 Tokens',
                                    value: '${(totalTok / 1000).toStringAsFixed(1)}K',
                                    delta: '入 ${(prompt / 1000).toStringAsFixed(1)}K',
                                  ),
                                  AnalyticsPosterMetric(
                                    label: '估算成本',
                                    value: '\$${totalCost.toStringAsFixed(4)}',
                                    delta: '省 \$${cacheSavedUsd.toStringAsFixed(4)}',
                                  ),
                                  AnalyticsPosterMetric(
                                    label: '缓存命中 / P95',
                                    value: '${(cacheHitRate * 100).toStringAsFixed(1)}%',
                                    delta: '$p95Ms ms',
                                  ),
                                ],
                                bars: sourceEntries.take(4).map((e) {
                                  return AnalyticsPosterBar(
                                    label: _sourceLabel(e.key),
                                    ratio: (e.value / maxPosterTok).clamp(0.04, 1.0),
                                    valueText: '${(e.value / 1000).toStringAsFixed(1)}K',
                                  );
                                }).toList(),
                                filePrefix: 'piliplus_agent_usage',
                              ),
                            );
                          },
                    icon: const DesignThemeIcon(
                      role: AppIconRole.share,
                      size: 16,
                    ),
                    label: const Text('生成分享图'),
                  ),
                  OutlinedButton.icon(
                    onPressed: allRecords.isEmpty
                        ? null
                        : () {
                            Utils.copyText(widget.controller.exportUsageJson());
                            SmartDialog.showToast('已复制完整 JSON 用量账本');
                          },
                    icon: const DesignThemeIcon(
                      role: AppIconRole.download,
                      size: 16,
                    ),
                    label: const Text('导出 JSON'),
                  ),
                  TextButton.icon(
                    onPressed: allRecords.isEmpty
                        ? null
                        : widget.controller.clearUsageRecords,
                    icon: const DesignThemeIcon(
                      role: AppIconRole.clean,
                      size: 16,
                    ),
                    label: const Text('清空账本'),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 10,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              DesignChoiceStrip<int>(
                padding: EdgeInsets.zero,
                value: _rangeDays,
                options: const [
                  DesignSegmentedOption<int>(value: 0, label: '全部'),
                  DesignSegmentedOption<int>(value: 1, label: '24小时'),
                  DesignSegmentedOption<int>(value: 7, label: '近7天'),
                  DesignSegmentedOption<int>(value: 30, label: '近30天'),
                ],
                onChanged: (v) => setState(() => _rangeDays = v),
              ),
              DesignChoiceChip(
                selected: _sourceFilter == null,
                label: const Text('全场景'),
                onSelected: (_) => setState(() => _sourceFilter = null),
              ),
              for (final src in const [
                'chat',
                'heartbeat',
                'burst',
                'subagent',
                'compactor',
                'cron',
              ])
                DesignChoiceChip(
                  selected: _sourceFilter == src,
                  label: Text(_sourceLabel(src)),
                  onSelected: (_) => setState(
                    () => _sourceFilter = _sourceFilter == src ? null : src,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 14),
          LayoutBuilder(
            builder: (_, c) {
              final tileWidth = widget.isDesktop && c.maxWidth >= 820
                  ? (c.maxWidth - 20) / 3
                  : (c.maxWidth < 320 ? c.maxWidth : (c.maxWidth - 10) / 2);
              return Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  _UsageKpiCard(
                    width: tileWidth,
                    icon: Icons.bolt_rounded,
                    label: '推理轮次 / 成功率 / 工具',
                    value:
                        '${records.length} 次 · ${successRate.toStringAsFixed(0)}% · $toolsCount 工具',
                    cs: cs,
                    theme: theme,
                  ),
                  _UsageKpiCard(
                    width: tileWidth,
                    icon: Icons.token_outlined,
                    label: '累计 Tokens (入/出)',
                    value:
                        '${(totalTok / 1000).toStringAsFixed(1)}K (${(prompt / 1000).toStringAsFixed(1)}K/${(comp / 1000).toStringAsFixed(1)}K)',
                    cs: cs,
                    theme: theme,
                  ),
                  _UsageKpiCard(
                    width: tileWidth,
                    icon: Icons.attach_money_rounded,
                    label: '实际估算成本 / 缓存省下',
                    value:
                        '\$${totalCost.toStringAsFixed(4)} (省 \$${cacheSavedUsd.toStringAsFixed(4)})',
                    cs: cs,
                    theme: theme,
                  ),
                  _UsageKpiCard(
                    width: tileWidth,
                    icon: Icons.cached_rounded,
                    label: 'Prompt 缓存命中率',
                    value:
                        '${(cacheHitRate * 100).toStringAsFixed(1)}% · ${(cached / 1000).toStringAsFixed(1)}K',
                    cs: cs,
                    theme: theme,
                  ),
                  _UsageKpiCard(
                    width: tileWidth,
                    icon: Icons.speed_rounded,
                    label: '平均延迟 / P95 尾延迟',
                    value: '${avgLatMs.round()} ms / $p95Ms ms',
                    cs: cs,
                    theme: theme,
                  ),
                  _UsageKpiCard(
                    width: tileWidth,
                    icon: Icons.timeline_rounded,
                    label: '平均输出速率 / 单轮 Token',
                    value:
                        '${outTokPerSec.toStringAsFixed(1)} tok/s · ${records.isEmpty ? 0 : (totalTok / records.length).round()}',
                    cs: cs,
                    theme: theme,
                  ),
                ],
              );
            },
          ),
          const SizedBox(height: 16),
          if (chronoRecent.length >= 2) ...[
            DesignSurfaceCard(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(
                        '近期调用 Token 走势 (${chronoRecent.length} 轮)',
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const Spacer(),
                      _LegendDot(color: cs.primary, label: '总 Token'),
                      const SizedBox(width: 10),
                      _LegendDot(color: cs.tertiary, label: '命中缓存'),
                    ],
                  ),
                  const SizedBox(height: 12),
                  RepaintBoundary(
                    child: SizedBox(
                      height: 168,
                      child: LineChart(
                        LineChartData(
                          minY: 0,
                          maxY: math.max(
                            100.0,
                            chronoRecent.fold<double>(
                                  0.0,
                                  (acc, e) => math.max(
                                    acc,
                                    e.totalTokens.toDouble(),
                                  ),
                                ) *
                                1.2,
                          ),
                          gridData: FlGridData(
                            show: true,
                            drawVerticalLine: false,
                            getDrawingHorizontalLine: (_) => FlLine(
                              color: tokens.hairlineColor,
                              strokeWidth: 0.7,
                              dashArray: const [3, 4],
                            ),
                          ),
                          borderData: FlBorderData(show: false),
                          lineTouchData: LineTouchData(
                            touchTooltipData: LineTouchTooltipData(
                              getTooltipColor: (_) => cs.inverseSurface,
                              getTooltipItems: (spots) => spots.map((sp) {
                                final r = chronoRecent[sp.spotIndex];
                                final isMain = sp.barIndex == 0;
                                return LineTooltipItem(
                                  isMain
                                      ? '${r.modelId.isNotEmpty ? r.modelId : 'Agent'}\n${r.totalTokens} tok · ${r.latencyMs}ms'
                                      : '缓存 ${r.cachedTokens} tok',
                                  TextStyle(
                                    color: cs.onInverseSurface,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                  ),
                                );
                              }).toList(),
                            ),
                          ),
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
                                reservedSize: 42,
                                getTitlesWidget: (v, _) => Text(
                                  v >= 1000
                                      ? '${(v / 1000).toStringAsFixed(1)}K'
                                      : '${v.round()}',
                                  style: theme.textTheme.labelSmall?.copyWith(
                                    color: cs.outline,
                                    fontSize: 10,
                                  ),
                                ),
                              ),
                            ),
                            bottomTitles: AxisTitles(
                              sideTitles: SideTitles(
                                showTitles: true,
                                interval: math.max(
                                  1,
                                  (chronoRecent.length / 5).floorToDouble(),
                                ),
                                getTitlesWidget: (v, _) {
                                  final i = v.toInt();
                                  if (i < 0 || i >= chronoRecent.length) {
                                    return const SizedBox.shrink();
                                  }
                                  final dt = DateTime.fromMillisecondsSinceEpoch(
                                    chronoRecent[i].timestampMs,
                                  );
                                  return Padding(
                                    padding: const EdgeInsets.only(top: 5),
                                    child: Text(
                                      '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}',
                                      style: theme.textTheme.labelSmall?.copyWith(
                                        fontSize: 10,
                                        color: cs.outline,
                                      ),
                                    ),
                                  );
                                },
                              ),
                            ),
                          ),
                          lineBarsData: [
                            LineChartBarData(
                              isCurved: true,
                              curveSmoothness: 0.28,
                              color: cs.primary,
                              barWidth: 2.5,
                              dotData: FlDotData(show: chronoRecent.length <= 16),
                              belowBarData: BarAreaData(
                                show: true,
                                color: cs.primary.withValues(alpha: 0.14),
                              ),
                              spots: List.generate(
                                chronoRecent.length,
                                (i) => FlSpot(
                                  i.toDouble(),
                                  chronoRecent[i].totalTokens.toDouble(),
                                ),
                              ),
                            ),
                            LineChartBarData(
                              isCurved: true,
                              curveSmoothness: 0.28,
                              color: cs.tertiary,
                              barWidth: 2.0,
                              dotData: const FlDotData(show: false),
                              spots: List.generate(
                                chronoRecent.length,
                                (i) => FlSpot(
                                  i.toDouble(),
                                  chronoRecent[i].cachedTokens.toDouble(),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
          ],
          if (sourceMap.isNotEmpty) ...[
            DesignSurfaceCard(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '场景分布与结构拆解',
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 10),
                  if (totalTok > 0) ...[
                    RepaintBoundary(
                      child: SizedBox(
                        height: 156,
                        child: Row(
                          children: [
                            Expanded(
                              child: PieChart(
                                PieChartData(
                                  sectionsSpace: 2,
                                  centerSpaceRadius: 28,
                                  sections: List.generate(sourceEntries.length, (i) {
                                    final e = sourceEntries[i];
                                    final pct = (e.value / totalTok * 100);
                                    return PieChartSectionData(
                                      value: e.value.toDouble(),
                                      color: palette[i % palette.length],
                                      radius: 26,
                                      title: pct >= 8 ? '${pct.round()}%' : '',
                                      titleStyle: TextStyle(
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.w700,
                                        color: cs.onPrimary,
                                      ),
                                    );
                                  }),
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: BarChart(
                                BarChartData(
                                  alignment: BarChartAlignment.spaceAround,
                                  minY: 0,
                                  maxY: [
                                        prompt.toDouble(),
                                        comp.toDouble(),
                                        cached.toDouble(),
                                        1.0,
                                      ].reduce(math.max) *
                                      1.2,
                                  gridData: const FlGridData(show: false),
                                  borderData: FlBorderData(show: false),
                                  barTouchData: BarTouchData(
                                    enabled: true,
                                    touchTooltipData: BarTouchTooltipData(
                                      getTooltipColor: (_) => cs.inverseSurface,
                                      tooltipBorderRadius: BorderRadius.circular(8),
                                      getTooltipItem: (g, gi, r, ri) {
                                        const labels = ['输入', '输出', '缓存'];
                                        final label = g.x >= 0 && g.x < labels.length
                                            ? labels[g.x]
                                            : '';
                                        return BarTooltipItem(
                                          '$label ${(r.toY / 1000).toStringAsFixed(1)}K',
                                          TextStyle(
                                            color: cs.onInverseSurface,
                                            fontSize: 11,
                                          ),
                                        );
                                      },
                                    ),
                                  ),
                                  titlesData: FlTitlesData(
                                    topTitles: const AxisTitles(
                                      sideTitles: SideTitles(showTitles: false),
                                    ),
                                    rightTitles: const AxisTitles(
                                      sideTitles: SideTitles(showTitles: false),
                                    ),
                                    leftTitles: const AxisTitles(
                                      sideTitles: SideTitles(showTitles: false),
                                    ),
                                    bottomTitles: AxisTitles(
                                      sideTitles: SideTitles(
                                        showTitles: true,
                                        reservedSize: 22,
                                        getTitlesWidget: (v, _) {
                                          const labels = ['输入', '输出', '缓存'];
                                          final idx = v.toInt();
                                          if (idx < 0 || idx >= labels.length) {
                                            return const SizedBox.shrink();
                                          }
                                          return Text(
                                            labels[idx],
                                            style: theme.textTheme.labelSmall,
                                          );
                                        },
                                      ),
                                    ),
                                  ),
                                  barGroups: [
                                    BarChartGroupData(
                                      x: 0,
                                      barRods: [
                                        BarChartRodData(
                                          toY: prompt.toDouble(),
                                          width: 16,
                                          color: cs.primary,
                                          borderRadius: const BorderRadius.vertical(
                                            top: Radius.circular(5),
                                          ),
                                        ),
                                      ],
                                    ),
                                    BarChartGroupData(
                                      x: 1,
                                      barRods: [
                                        BarChartRodData(
                                          toY: comp.toDouble(),
                                          width: 16,
                                          color: cs.tertiary,
                                          borderRadius: const BorderRadius.vertical(
                                            top: Radius.circular(5),
                                          ),
                                        ),
                                      ],
                                    ),
                                    BarChartGroupData(
                                      x: 2,
                                      barRods: [
                                        BarChartRodData(
                                          toY: cached.toDouble(),
                                          width: 16,
                                          color: cs.secondary,
                                          borderRadius: const BorderRadius.vertical(
                                            top: Radius.circular(5),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],
                  for (int i = 0; i < sourceEntries.length; i++) ...[
                    Builder(
                      builder: (_) {
                        final e = sourceEntries[i];
                        final pct = totalTok > 0 ? e.value / totalTok * 100 : 0.0;
                        final col = palette[i % palette.length];
                        return Row(
                          children: [
                            Container(
                              width: 8,
                              height: 8,
                              margin: const EdgeInsets.only(right: 6),
                              decoration: BoxDecoration(
                                color: col,
                                shape: BoxShape.circle,
                              ),
                            ),
                            SizedBox(
                              width: 82,
                              child: Text(
                                _sourceLabel(e.key),
                                style: theme.textTheme.labelMedium,
                              ),
                            ),
                            Expanded(
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(6),
                                child: LinearProgressIndicator(
                                  minHeight: 8,
                                  color: col,
                                  value: totalTok > 0 && e.value > 0
                                      ? (e.value / totalTok).clamp(0.015, 1.0)
                                      : 0.0,
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Text(
                              '${(e.value / 1000).toStringAsFixed(1)}K (${pct.toStringAsFixed(1)}%)',
                              style: theme.textTheme.labelMedium?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        );
                      },
                    ),
                    const SizedBox(height: 8),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 12),
          ],
          if (modelEntries.isNotEmpty) ...[
            DesignSurfaceCard(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(
                        '多模型 Token 对比与拆分',
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const Spacer(),
                      _LegendDot(color: cs.primary, label: '未缓存输入'),
                      const SizedBox(width: 8),
                      _LegendDot(color: cs.secondary, label: '缓存命中'),
                      const SizedBox(width: 8),
                      _LegendDot(color: cs.tertiary, label: '输出'),
                    ],
                  ),
                  const SizedBox(height: 12),
                  RepaintBoundary(
                    child: SizedBox(
                      height: 152,
                      child: BarChart(
                        BarChartData(
                          alignment: BarChartAlignment.spaceAround,
                          minY: 0,
                          maxY: math.max(
                            10.0,
                            modelEntries.take(6).fold<double>(
                                  0.0,
                                  (acc, e) => math.max(
                                    acc,
                                    e.value.tokens.toDouble(),
                                  ),
                                ) *
                                1.2,
                          ),
                          gridData: FlGridData(
                            show: true,
                            drawVerticalLine: false,
                            getDrawingHorizontalLine: (_) => FlLine(
                              color: tokens.hairlineColor,
                              strokeWidth: 0.7,
                              dashArray: const [3, 4],
                            ),
                          ),
                          borderData: FlBorderData(show: false),
                          barTouchData: BarTouchData(
                            enabled: true,
                            touchTooltipData: BarTouchTooltipData(
                              getTooltipColor: (_) => cs.inverseSurface,
                              getTooltipItem: (g, gi, r, ri) {
                                final m = modelEntries[g.x];
                                return BarTooltipItem(
                                  '${m.key}\n${(m.value.tokens / 1000).toStringAsFixed(1)}K tok · \$${m.value.cost.toStringAsFixed(4)}',
                                  TextStyle(
                                    color: cs.onInverseSurface,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                  ),
                                );
                              },
                            ),
                          ),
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
                                getTitlesWidget: (v, _) => Text(
                                  v >= 1000
                                      ? '${(v / 1000).toStringAsFixed(1)}K'
                                      : '${v.round()}',
                                  style: theme.textTheme.labelSmall?.copyWith(
                                    color: cs.outline,
                                    fontSize: 10,
                                  ),
                                ),
                              ),
                            ),
                            bottomTitles: AxisTitles(
                              sideTitles: SideTitles(
                                showTitles: true,
                                reservedSize: 26,
                                getTitlesWidget: (v, _) {
                                  final i = v.toInt();
                                  final shown = modelEntries.take(6).toList();
                                  if (i < 0 || i >= shown.length) {
                                    return const SizedBox.shrink();
                                  }
                                  final k = shown[i].key;
                                  return Padding(
                                    padding: const EdgeInsets.only(top: 4),
                                    child: Text(
                                      k.length > 10 ? '${k.substring(0, 9)}…' : k,
                                      style: theme.textTheme.labelSmall?.copyWith(
                                        fontSize: 10,
                                      ),
                                    ),
                                  );
                                },
                              ),
                            ),
                          ),
                          barGroups: List.generate(
                            math.min(6, modelEntries.length),
                            (i) {
                              final v = modelEntries[i].value;
                              final uncached = math
                                  .max(0, v.promptTokens - v.cachedTokens)
                                  .toDouble();
                              final cachedD = v.cachedTokens.toDouble();
                              final compD = v.completionTokens.toDouble();
                              final totalD = uncached + cachedD + compD;
                              return BarChartGroupData(
                                x: i,
                                barRods: [
                                  BarChartRodData(
                                    toY: totalD,
                                    width: 22,
                                    borderRadius: const BorderRadius.vertical(
                                      top: Radius.circular(5),
                                    ),
                                    rodStackItems: [
                                      BarChartRodStackItem(0, uncached, cs.primary),
                                      BarChartRodStackItem(
                                        uncached,
                                        uncached + cachedD,
                                        cs.secondary,
                                      ),
                                      BarChartRodStackItem(
                                        uncached + cachedD,
                                        totalD,
                                        cs.tertiary,
                                      ),
                                    ],
                                  ),
                                ],
                              );
                            },
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  for (final m in modelEntries)
                    ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: DesignThemeIcon(
                        role: AppIconRole.memory,
                        color: cs.primary,
                      ),
                      title: Text(
                        m.key,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      subtitle: Text(
                        '调用 ${m.value.requests} 次 · 平均 ${m.value.avgLatencyMs}ms · 成本 \$${m.value.cost.toStringAsFixed(4)}',
                      ),
                      trailing: DesignActionChip(
                        compact: true,
                        label: Text(
                          '${(m.value.tokens / 1000).toStringAsFixed(1)}K tok',
                        ),
                        onPressed: null,
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 12),
          ],
          DesignSurfaceCard(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '近期推理流水明细 (${records.length})',
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 8),
                if (records.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 20),
                    child: Center(
                      child: Text(
                        allRecords.isEmpty
                            ? '尚无调用记录，发送一条消息或触发心跳后将实时在此展示明细'
                            : '当前筛选范围暂无调用记录',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                    ),
                  )
                else
                  for (final r in records.take(30))
                    ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: DesignThemeIcon(
                        role: !r.success
                            ? AppIconRole.error
                            : (r.source == 'heartbeat'
                                  ? AppIconRole.heart
                                  : AppIconRole.comment),
                        size: 18,
                        color: r.success ? cs.primary : cs.error,
                      ),
                      title: Text(
                        '${r.modelId.isNotEmpty ? r.modelId : r.channelName} · ${_sourceLabel(r.source)}${r.success ? '' : ' [失败]'}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: r.success ? null : TextStyle(color: cs.error),
                      ),
                      subtitle: Text(
                        '${r.taskTitle.isNotEmpty ? '${r.taskTitle} · ' : ''}${_fmtTime(r.timestampMs)} · 命中 ${r.cacheHitPercentText} · 入:${r.promptTokens} 缓存:${r.cachedTokens} 出:${r.completionTokens} · ${r.latencyMs}ms · 工具:${r.toolCallsCount}',
                        style: const TextStyle(fontSize: 11.5),
                      ),
                      trailing: Text(
                        '\$${r.estimatedCostUsd.toStringAsFixed(4)}',
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: r.success ? cs.primary : cs.error,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
              ],
            ),
          ),
        ],
      );
    });
  }
}

class _LegendDot extends StatelessWidget {
  const _LegendDot({required this.color, required this.label});

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 4),
        Text(
          label,
          style: Theme.of(context).textTheme.labelSmall?.copyWith(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}

class _UsageKpiCard extends StatelessWidget {
  const _UsageKpiCard({
    required this.width,
    required this.icon,
    required this.label,
    required this.value,
    required this.cs,
    required this.theme,
  });

  final double width;
  final IconData icon;
  final String label;
  final String value;
  final ColorScheme cs;
  final ThemeData theme;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: width,
      child: DesignSurfaceCard(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                DesignThemeIcon(icon: icon, size: 16, color: cs.primary),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: cs.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
