import 'dart:async';

import 'package:PiliPlus/common/widgets/flutter/refresh_indicator.dart';
import 'package:PiliPlus/common/widgets/loading_widget/http_error.dart';
import 'package:PiliPlus/common/widgets/motion_widgets.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/models/common/dynamic/dynamics_type.dart';
import 'package:PiliPlus/models/dynamics/dyn_filter.dart';
import 'package:PiliPlus/models/dynamics/result.dart';
import 'package:PiliPlus/pages/dynamics/controller.dart';
import 'package:PiliPlus/pages/dynamics/widgets/dynamic_panel.dart';
import 'package:PiliPlus/pages/dynamics_tab/controller.dart';
import 'package:PiliPlus/utils/extension/get_ext.dart';
import 'package:PiliPlus/utils/waterfall.dart';
import 'package:flutter_staggered_grid_view/flutter_staggered_grid_view.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

class DynamicsTabPage extends StatefulWidget {
  const DynamicsTabPage({super.key, required this.dynamicsType});

  final DynamicsTabType dynamicsType;

  @override
  State<DynamicsTabPage> createState() => _DynamicsTabPageState();
}

class _DynamicsTabPageState extends State<DynamicsTabPage>
    with AutomaticKeepAliveClientMixin, DynMixin {
  final dynamicsController = Get.putOrFind(DynamicsController.new);
  late final DynamicsTabController controller;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    controller = Get.putOrFind(
      () => DynamicsTabController(dynamicsType: widget.dynamicsType),
      tag: widget.dynamicsType.name,
    );
    super.initState();
  }

  Future<void> onRefresh() {
    dynamicsController.singleRefresh();
    return controller.onRefresh();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return refreshIndicator(
      key: controller.refreshKey,
      onRefresh: onRefresh,
      child: CustomScrollView(
        cacheExtent: 600,
        physics: const AlwaysScrollableScrollPhysics(),
        controller: controller.scrollController,
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.only(bottom: 100),
            sliver: buildPage(
              Obx(
                () => _buildBody(
                  controller.loadingState.value,
                  dynamicsController.filterCriteria.value,
                  dynamicsController.waterfallFlow.value,
                  dynamicsController.compactMode.value,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBody(
    LoadingState<List<DynamicItemModel>?> loadingState,
    DynamicFilterCriteria criteria,
    bool waterfall,
    bool compact,
  ) {
    return switch (loadingState) {
      Loading() => dynSkeleton,
      Success(:final response) => () {
        if (response == null || response.isEmpty) {
          return HttpError(onReload: controller.onReload);
        }
        final visible = criteria.apply(response);
        if (visible.isEmpty) {
          return SliverFillRemaining(
            hasScrollBody: false,
            child: _FilterEmptyState(
              rawCount: response.length,
              isEnd: controller.isEnd,
              onResetFilters: dynamicsController.resetFilters,
              onLoadMore: controller.onLoadMore,
            ),
          );
        }
        return waterfall
            ? SliverMasonryGrid(
                crossAxisSpacing: compact ? 4 : 6,
                gridDelegate: dynGridDelegate,
                delegate: SliverChildBuilderDelegate(
                  (context, index) => _itemBuilder(
                    visible,
                    index,
                    waterfall: waterfall,
                    compact: compact,
                  ),
                  childCount: visible.length,
                ),
              )
            : SliverList.builder(
                itemBuilder: (context, index) => _itemBuilder(
                  visible,
                  index,
                  waterfall: waterfall,
                  compact: compact,
                ),
                itemCount: visible.length,
              );
      }(),
      Error(:final errMsg) => HttpError(
        errMsg: errMsg,
        onReload: controller.onReload,
      ),
    };
  }

  Widget _itemBuilder(
    List<DynamicItemModel> list,
    int index, {
    required bool waterfall,
    required bool compact,
  }) {
    if (index == list.length - 1) {
      controller.onLoadMore();
    }
    final item = list[index];
    return DynamicPanel(
      item: item,
      compact: compact,
      isWaterfall: waterfall,
      onRemove: (idStr) => controller.onRemove(index, idStr, item: item),
      onBlock: () => controller.onBlock(index, item: item),
      onUnfold: () => controller.onUnfold(item, index),
    );
  }
}

class _FilterEmptyState extends StatelessWidget {
  const _FilterEmptyState({
    required this.rawCount,
    required this.isEnd,
    required this.onResetFilters,
    required this.onLoadMore,
  });

  final int rawCount;
  final bool isEnd;
  final VoidCallback onResetFilters;
  final VoidCallback onLoadMore;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return MotionFadeSlideItem(
      stagger: false,
      child: Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 56,
                height: 56,
                decoration: BoxDecoration(
                  color: cs.secondaryContainer.withValues(alpha: 0.65),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  Icons.filter_alt_off_outlined,
                  size: 28,
                  color: cs.onSecondaryContainer,
                ),
              ),
              const SizedBox(height: 12),
              Text(
                '当前筛选条件下暂无匹配动态',
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                '已缓存 $rawCount 条动态，可清除筛选或加载更早内容。',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: cs.outline,
                ),
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 10,
                runSpacing: 8,
                alignment: WrapAlignment.center,
                children: [
                  FilledButton.tonalIcon(
                    onPressed: onResetFilters,
                    icon: const Icon(Icons.clear_all_rounded, size: 18),
                    label: const Text('清空筛选'),
                  ),
                  if (!isEnd)
                    OutlinedButton.icon(
                      onPressed: onLoadMore,
                      icon: const Icon(Icons.expand_more_rounded, size: 18),
                      label: const Text('继续加载更早动态'),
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
