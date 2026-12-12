import 'package:PiliPlus/ai_agent/runtime/agent_runtime.dart';
import 'package:PiliPlus/common/widgets/share/analytics_share_poster.dart';
import 'package:PiliPlus/utils/app_theme_icons.dart';
import 'package:PiliPlus/utils/utils.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

/// AI Agent Token 消耗、延迟统计、成本分析与多维度调用仪表盘
class AgentUsageDashboardTab extends StatelessWidget {
  const AgentUsageDashboardTab({
    super.key,
    required this.controller,
    required this.isDesktop,
  });

  final AiAgentController controller;
  final bool isDesktop;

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
        _ => src,
      };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    return Obx(() {
      final records = controller.usageRecords.toList();
      final s = controller.buildUsageSummary();
      final totalTok = s.totalPromptTokens + s.totalCompletionTokens;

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
                    '本地精确记录每次推理的输入/输出 Token、缓存命中、延迟与估算费用。',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: cs.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
              Wrap(
                spacing: 8,
                children: [
                  OutlinedButton.icon(
                    onPressed: records.isEmpty
                        ? null
                        : () {
                            AnalyticsSharePosterDialog.show(
                              context,
                              data: AnalyticsSharePosterData(
                                badge: 'AI Agent 遥测战报',
                                title: 'PiliPlus AI 智能体运行账本总览',
                                subtitle:
                                    '涵盖对话推理、自主心跳、并发批处理与工具调用统计',
                                metrics: [
                                  AnalyticsPosterMetric(
                                    label: '推理轮次 / 工具',
                                    value: '${s.totalRequests} 次 · ${s.totalToolCalls} 调用',
                                  ),
                                  AnalyticsPosterMetric(
                                    label: '累计 Tokens',
                                    value: '${(totalTok / 1000).toStringAsFixed(1)}K',
                                    delta: '入 ${(s.totalPromptTokens / 1000).toStringAsFixed(1)}K',
                                  ),
                                  AnalyticsPosterMetric(
                                    label: '估算成本',
                                    value: '\$${s.totalCostUsd.toStringAsFixed(4)}',
                                  ),
                                  AnalyticsPosterMetric(
                                    label: '缓存命中率',
                                    value: '${(s.cacheHitRate * 100).toStringAsFixed(1)}%',
                                    delta: '${s.avgLatencyMs.round()} ms',
                                  ),
                                ],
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
                    onPressed: records.isEmpty
                        ? null
                        : () {
                            Utils.copyText(controller.exportUsageJson());
                            SmartDialog.showToast('已复制完整 JSON 用量账本');
                          },
                    icon: const DesignThemeIcon(
                      role: AppIconRole.download,
                      size: 16,
                    ),
                    label: const Text('导出 JSON'),
                  ),
                  TextButton.icon(
                    onPressed:
                        records.isEmpty ? null : controller.clearUsageRecords,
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
          const SizedBox(height: 14),
          LayoutBuilder(
            builder: (_, c) {
              final tileWidth = isDesktop && c.maxWidth >= 820
                  ? (c.maxWidth - 30) / 4
                  : (c.maxWidth < 320 ? c.maxWidth : (c.maxWidth - 10) / 2);
              return Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  _UsageKpiCard(
                    width: tileWidth,
                    icon: Icons.bolt_rounded,
                    label: '总推理轮次 / 工具',
                    value: '${s.totalRequests} 次 · ${s.totalToolCalls} 调用',
                    cs: cs,
                    theme: theme,
                  ),
                  _UsageKpiCard(
                    width: tileWidth,
                    icon: Icons.token_outlined,
                    label: '累计 Tokens (入/出)',
                    value:
                        '${(totalTok / 1000).toStringAsFixed(1)}K (${(s.totalPromptTokens / 1000).toStringAsFixed(1)}K/${(s.totalCompletionTokens / 1000).toStringAsFixed(1)}K)',
                    cs: cs,
                    theme: theme,
                  ),
                  _UsageKpiCard(
                    width: tileWidth,
                    icon: Icons.attach_money_rounded,
                    label: '估算累计成本',
                    value: '\$${s.totalCostUsd.toStringAsFixed(4)}',
                    cs: cs,
                    theme: theme,
                  ),
                  _UsageKpiCard(
                    width: tileWidth,
                    icon: Icons.cached_rounded,
                    label: 'Prompt 缓存命中率',
                    value:
                        '${(s.cacheHitRate * 100).toStringAsFixed(1)}% · ${(s.totalCachedTokens / 1000).toStringAsFixed(1)}K',
                    cs: cs,
                    theme: theme,
                  ),
                  _UsageKpiCard(
                    width: tileWidth,
                    icon: Icons.speed_rounded,
                    label: '平均单轮耗时',
                    value: '${s.avgLatencyMs.round()} ms',
                    cs: cs,
                    theme: theme,
                  ),
                ],
              );
            },
          ),
          const SizedBox(height: 16),
          if (s.bySource.isNotEmpty) ...[
            Card(
              color: cs.surfaceContainerLow,
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
                side: BorderSide(
                  color: cs.outlineVariant.withValues(alpha: 0.45),
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '场景 Token 占比分布',
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 10),
                    if (totalTok > 0) ...[
                      RepaintBoundary(
                        child: SizedBox(
                          height: 150,
                          child: Row(
                            children: [
                              Expanded(
                                child: PieChart(
                                  PieChartData(
                                    sectionsSpace: 2,
                                    centerSpaceRadius: 30,
                                    sections: () {
                                      final palette = [
                                        cs.primary,
                                        cs.tertiary,
                                        cs.secondary,
                                        cs.primary.withValues(alpha: 0.65),
                                        cs.error,
                                      ];
                                      final entries = s.bySource.entries
                                          .where((e) => e.value > 0)
                                          .toList(growable: false);
                                      return List.generate(entries.length, (i) {
                                        final e = entries[i];
                                        final pct = (e.value / totalTok * 100);
                                        return PieChartSectionData(
                                          value: e.value.toDouble(),
                                          color: palette[i % palette.length],
                                          radius: 28,
                                          title: pct >= 8
                                              ? '${pct.round()}%'
                                              : '',
                                          titleStyle: TextStyle(
                                            fontSize: 10.5,
                                            fontWeight: FontWeight.w700,
                                            color: cs.onPrimary,
                                          ),
                                        );
                                      });
                                    }(),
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
                                          s.totalPromptTokens.toDouble(),
                                          s.totalCompletionTokens.toDouble(),
                                          s.totalCachedTokens.toDouble(),
                                          1.0,
                                        ].reduce((a, b) => a > b ? a : b) *
                                        1.2,
                                    gridData: const FlGridData(show: false),
                                    borderData: FlBorderData(show: false),
                                    barTouchData: BarTouchData(
                                      enabled: true,
                                      touchTooltipData: BarTouchTooltipData(
                                        getTooltipColor: (_) =>
                                            cs.inverseSurface,
                                        tooltipBorderRadius:
                                            BorderRadius.circular(8),
                                        getTooltipItem: (g, gi, r, ri) {
                                          const labels = ['输入', '输出', '缓存'];
                                          final label =
                                              g.x >= 0 && g.x < labels.length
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
                                        sideTitles: SideTitles(
                                          showTitles: false,
                                        ),
                                      ),
                                      rightTitles: const AxisTitles(
                                        sideTitles: SideTitles(
                                          showTitles: false,
                                        ),
                                      ),
                                      leftTitles: const AxisTitles(
                                        sideTitles: SideTitles(
                                          showTitles: false,
                                        ),
                                      ),
                                      bottomTitles: AxisTitles(
                                        sideTitles: SideTitles(
                                          showTitles: true,
                                          reservedSize: 22,
                                          getTitlesWidget: (v, _) {
                                            const labels = ['输入', '输出', '缓存'];
                                            final idx = v.toInt();
                                            if (idx < 0 ||
                                                idx >= labels.length) {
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
                                            toY: s.totalPromptTokens.toDouble(),
                                            width: 16,
                                            color: cs.primary,
                                            borderRadius:
                                                const BorderRadius.vertical(
                                              top: Radius.circular(5),
                                            ),
                                          ),
                                        ],
                                      ),
                                      BarChartGroupData(
                                        x: 1,
                                        barRods: [
                                          BarChartRodData(
                                            toY: s.totalCompletionTokens
                                                .toDouble(),
                                            width: 16,
                                            color: cs.tertiary,
                                            borderRadius:
                                                const BorderRadius.vertical(
                                              top: Radius.circular(5),
                                            ),
                                          ),
                                        ],
                                      ),
                                      BarChartGroupData(
                                        x: 2,
                                        barRods: [
                                          BarChartRodData(
                                            toY: s.totalCachedTokens.toDouble(),
                                            width: 16,
                                            color: cs.secondary,
                                            borderRadius:
                                                const BorderRadius.vertical(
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
                    for (final e in s.bySource.entries) ...[
                      Row(
                        children: [
                          SizedBox(
                            width: 90,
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
                                value: totalTok > 0 && e.value > 0
                                    ? (e.value / totalTok).clamp(0.015, 1.0)
                                    : 0.0,
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Text(
                            '${(e.value / 1000).toStringAsFixed(1)}K',
                            style: theme.textTheme.labelMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                    ],
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
          ],
          if (s.byModel.isNotEmpty) ...[
            Card(
              color: cs.surfaceContainerLow,
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
                side: BorderSide(
                  color: cs.outlineVariant.withValues(alpha: 0.45),
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '按模型拆分统计',
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 8),
                    for (final m in s.byModel.entries)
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
                        trailing: Chip(
                          label: Text(
                            '${(m.value.tokens / 1000).toStringAsFixed(1)}K tok',
                          ),
                          visualDensity: VisualDensity.compact,
                        ),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
          ],
          Card(
            color: cs.surfaceContainerLow,
            elevation: 0,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
              side: BorderSide(
                color: cs.outlineVariant.withValues(alpha: 0.45),
              ),
            ),
            child: Padding(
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
                          '尚无调用记录，发送一条消息或触发心跳后将实时在此展示明细',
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
                          role: r.source == 'heartbeat'
                              ? AppIconRole.heart
                              : AppIconRole.comment,
                          size: 18,
                          color: cs.primary,
                        ),
                        title: Text(
                          '${r.modelId.isNotEmpty ? r.modelId : r.channelName} · ${_sourceLabel(r.source)}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: Text(
                          '${r.taskTitle.isNotEmpty ? '${r.taskTitle} · ' : ''}${_fmtTime(r.timestampMs)} · 命中 ${r.cacheHitPercentText} · 入:${r.promptTokens} 缓存:${r.cachedTokens} 出:${r.completionTokens} · ${r.latencyMs}ms · 工具:${r.toolCallsCount}',
                          style: const TextStyle(fontSize: 11.5),
                        ),
                        trailing: Text(
                          '\$${r.estimatedCostUsd.toStringAsFixed(4)}',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: cs.primary,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                ],
              ),
            ),
          ),
        ],
      );
    });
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
    return Container(
      width: width,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: cs.surfaceContainerLow,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: cs.outlineVariant.withValues(alpha: 0.45)),
      ),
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
    );
  }
}
