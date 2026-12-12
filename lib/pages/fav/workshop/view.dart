import 'package:PiliPlus/common/style.dart';
import 'package:PiliPlus/common/widgets/badge.dart';
import 'package:PiliPlus/common/widgets/dialog/dialog.dart';
import 'package:PiliPlus/common/widgets/flutter/refresh_indicator.dart';
import 'package:PiliPlus/common/widgets/image/network_img_layer.dart';
import 'package:PiliPlus/common/widgets/loading_widget/http_error.dart';
import 'package:PiliPlus/common/widgets/multitask/mini_window_route_scope.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/models/common/badge_type.dart';
import 'package:PiliPlus/models/common/image_type.dart';
import 'package:PiliPlus/models_new/workshop/workshop_good.dart';
import 'package:PiliPlus/pages/fav/workshop/controller.dart';
import 'package:PiliPlus/pages/workshop/controller.dart';
import 'package:PiliPlus/utils/extension/theme_ext.dart';
import 'package:PiliPlus/utils/grid.dart'
    hide SliverGridDelegateWithMaxCrossAxisExtent;
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

class FavWorkshopPage extends StatefulWidget {
  const FavWorkshopPage({super.key});

  @override
  State<FavWorkshopPage> createState() => _FavWorkshopPageState();
}

class _FavWorkshopPageState extends State<FavWorkshopPage>
    with AutomaticKeepAliveClientMixin, GridMixin {
  late final FavWorkshopController _controller;

  @override
  void initState() {
    super.initState();
    _controller = RouteScope.putScoped(context, FavWorkshopController.new);
  }

  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final theme = Theme.of(context);
    return refreshIndicator(
      onRefresh: _controller.onRefresh,
      child: CustomScrollView(
        controller: _controller.scrollController,
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(
                Style.safeSpace,
                10,
                Style.safeSpace,
                4,
              ),
              child: Material(
                color: theme.colorScheme.secondaryContainer.withValues(
                  alpha: 0.45,
                ),
                borderRadius: Style.mdRadius,
                child: InkWell(
                  borderRadius: Style.mdRadius,
                  onTap: () => Get.toNamed('/workshop'),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 12,
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.storefront_outlined,
                          color: theme.colorScheme.primary,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '逛一逛工房集市',
                                style: theme.textTheme.titleSmall?.copyWith(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              Obx(() {
                                final total = _controller.totalCount.value;
                                return Text(
                                  total > 0
                                      ? '已收藏 $total 件工坊好物 · 前往发掘定制与周边'
                                      : '探索画师工房、定制周边与潮流好物',
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: theme.colorScheme.outline,
                                  ),
                                );
                              }),
                            ],
                          ),
                        ),
                        Icon(
                          Icons.arrow_forward_ios,
                          size: 16,
                          color: theme.colorScheme.outline,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          SliverPadding(
            padding: EdgeInsets.only(
              top: 4,
              bottom: MediaQuery.viewPaddingOf(context).bottom + 100,
            ),
            sliver: Obx(
              () => _buildBody(theme, _controller.loadingState.value),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBody(
    ThemeData theme,
    LoadingState<List<WorkshopGoodItem>?> loadingState,
  ) {
    return switch (loadingState) {
      Loading() => gridSkeleton,
      Success(:final response) =>
        response != null && response.isNotEmpty
            ? SliverGrid.builder(
                gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
                  maxCrossAxisExtent: 520,
                  mainAxisSpacing: 8,
                  crossAxisSpacing: 8,
                  mainAxisExtent:
                      122 *
                      MediaQuery.textScalerOf(context).scale(1.0).clamp(
                        1.0,
                        1.35,
                      ),
                ),
                itemBuilder: (context, index) {
                  if (index == response.length - 1) {
                    _controller.onLoadMore();
                  }
                  final item = response[index];
                  return _FavWorkshopCard(
                    item: item,
                    onRemove: item.itemsId == null
                        ? null
                        : () => showConfirmDialog(
                              context: context,
                              title: const Text('确定取消收藏该工坊商品？'),
                              onConfirm: () =>
                                  _controller.onRemove(index, item.itemsId!),
                            ),
                  );
                },
                itemCount: response.length,
              )
            : HttpError(onReload: _controller.onReload),
      Error(:final errMsg) => HttpError(
          errMsg: errMsg,
          onReload: _controller.onReload,
        ),
    };
  }
}

class _FavWorkshopCard extends StatelessWidget {
  const _FavWorkshopCard({
    required this.item,
    this.onRemove,
  });

  final WorkshopGoodItem item;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final price = item.displayPrice;
    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        onTap: () => WorkshopController.openWorkshopUrl(item.itemsDetailJumpUrl),
        onLongPress: onRemove,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: Style.safeSpace,
            vertical: 5,
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AspectRatio(
                aspectRatio: 1,
                child: LayoutBuilder(
                  builder: (context, constraints) => Stack(
                    children: [
                      NetworkImgLayer(
                        src: item.primaryCover,
                        width: constraints.maxWidth,
                        height: constraints.maxHeight,
                      ),
                      if (!item.isShow)
                        const PBadge(
                          text: '已下架',
                          top: 4,
                          left: 4,
                          size: PBadgeSize.small,
                          type: PBadgeType.gray,
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.name ?? '未命名工坊商品',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        height: 1.3,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    const SizedBox(height: 4),
                    if (item.cateTagList.isNotEmpty)
                      Text(
                        item.cateTagList.take(3).join(' · '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          color: colorScheme.outline,
                        ),
                      ),
                    const Spacer(),
                    Row(
                      children: [
                        if (item.shopInfo?.shopUserFace != null) ...[
                          NetworkImgLayer(
                            src: item.shopInfo!.shopUserFace,
                            width: 16,
                            height: 16,
                            type: ImageType.avatar,
                          ),
                          const SizedBox(width: 4),
                        ],
                        Expanded(
                          child: Text(
                            item.shopInfo?.shopUserNickName ?? '',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12,
                              color: colorScheme.outline,
                            ),
                          ),
                        ),
                        if (price.isNotEmpty)
                          Text(
                            price,
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              color: colorScheme.vipColor,
                            ),
                          ),
                          if (onRemove != null)
                            IconButton(
                              tooltip: '取消收藏',
                              onPressed: onRemove,
                              visualDensity: VisualDensity.compact,
                              padding: EdgeInsets.zero,
                              constraints: const BoxConstraints(
                                minWidth: 36,
                                minHeight: 36,
                              ),
                              icon: Icon(
                                Icons.delete_outline,
                                size: 18,
                                color: colorScheme.outline,
                              ),
                            ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
