import 'package:PiliPlus/common/widgets/image/network_img_layer.dart';
import 'package:PiliPlus/common/widgets/loading_widget/http_error.dart';
import 'package:PiliPlus/http/creator.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/models_new/creator/creator_models.dart';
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
            onPressed: () => Get.toNamed('/publishVideo'),
            icon: const Icon(Icons.video_call_outlined),
          ),
          IconButton(
            tooltip: '稿件管理',
            onPressed: () => Get.toNamed('/manuscripts'),
            icon: const Icon(Icons.video_library_outlined),
          ),
          IconButton(
            tooltip: '刷新',
            onPressed: _load,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: switch (_state) {
        Loading() => const Center(child: CircularProgressIndicator()),
        Error(:final errMsg) => CustomScrollView(
          slivers: [
            HttpError(errMsg: errMsg, onReload: _load),
          ],
        ),
        Success(:final response) => RefreshIndicator(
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
    );
  }

  Widget _buildQuickActions(ColorScheme cs) {
    return Row(
      children: [
        Expanded(
          child: FilledButton.icon(
            onPressed: () => Get.toNamed('/publishVideo'),
            icon: const Icon(Icons.cloud_upload_outlined),
            label: const Text('发布新视频'),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: FilledButton.tonalIcon(
            onPressed: () => Get.toNamed('/manuscripts'),
            icon: const Icon(Icons.edit_note_rounded),
            label: const Text('稿件管理/编辑'),
          ),
        ),
      ],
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
              Icon(Icons.bar_chart_rounded, color: cs.primary, size: 20),
              const SizedBox(width: 6),
              Text(
                '近30日数据总览与昨日增量',
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const Spacer(),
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
                  icon: Icon(
                    _expandStats ? Icons.expand_less : Icons.expand_more,
                  ),
                  label: Text(_expandStats ? '收起部分指标' : '展开全部指标 (${metrics.length})'),
                ),
              ),
            const SizedBox(height: 10),
            SizedBox(
              height: 130,
              child: BarChart(
                BarChartData(
                  alignment: BarChartAlignment.spaceAround,
                  gridData: const FlGridData(show: false),
                  borderData: FlBorderData(show: false),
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
                    return BarChartGroupData(
                      x: i,
                      barRods: [
                        BarChartRodData(
                          toY: visibleMetrics[i].lastNum.abs().toDouble(),
                          width: 18,
                          color: visibleMetrics[i].lastNum >= 0
                              ? cs.primary
                              : cs.error,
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
              Text(
                '最新投稿动态',
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const Spacer(),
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
                icon: const Icon(Icons.edit_outlined, size: 16),
                label: const Text('编辑信息'),
              ),
              OutlinedButton.icon(
                onPressed: () => PageUtils.handleWebview(
                  item.statsUrl ??
                      'https://member.bilibili.com/studio/gabriel/data-center/detail?aid=${item.aid}',
                  inApp: true,
                ),
                icon: const Icon(Icons.insights_outlined, size: 16),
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
                  avatar: Icon(icon, size: 16),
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
