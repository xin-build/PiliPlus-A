import 'package:PiliPlus/common/style.dart';
import 'package:PiliPlus/common/widgets/badge.dart';
import 'package:PiliPlus/common/widgets/flutter/refresh_indicator.dart';
import 'package:PiliPlus/common/widgets/image/network_img_layer.dart';
import 'package:PiliPlus/common/widgets/loading_widget/http_error.dart';
import 'package:PiliPlus/common/widgets/multitask/mini_window_route_scope.dart';
import 'package:PiliPlus/common/widgets/multitask/multitask_overlay.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/http/mall.dart';
import 'package:PiliPlus/http/workshop.dart';
import 'package:PiliPlus/models/common/badge_type.dart';
import 'package:PiliPlus/models/common/fav_type.dart';
import 'package:PiliPlus/models/common/image_type.dart';
import 'package:PiliPlus/models_new/mall/mall_models.dart';
import 'package:PiliPlus/models_new/workshop/workshop_square.dart';
import 'package:PiliPlus/pages/mall/widgets/mall_detail_checkout_sheet.dart';
import 'package:PiliPlus/pages/workshop/controller.dart';
import 'package:PiliPlus/utils/app_theme_icons.dart';
import 'package:PiliPlus/utils/design_style.dart';
import 'package:PiliPlus/utils/grid.dart';
import 'package:PiliPlus/utils/utils.dart';
import 'package:collection/collection.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:flutter_staggered_grid_view/flutter_staggered_grid_view.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

class WorkshopPage extends StatefulWidget {
  const WorkshopPage({super.key, this.controller, this.controllerTag});

  final WorkshopController? controller;
  final String? controllerTag;

  @override
  State<WorkshopPage> createState() => _WorkshopPageState();
}

class _WorkshopPageState extends State<WorkshopPage> {
  late WorkshopController _controller;
  late String _controllerTag;
  bool _initialized = false;
  MiniWindowRouteData? _routeScopeData;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_initialized) return;
    _initialized = true;
    _routeScopeData = MiniWindowRouteScope.maybeOf(context);
    final src = RouteScope.parametersOf(context)['source'];
    final baseTag = widget.controllerTag ?? src ?? 'workshop_default';
    _controllerTag = RouteScope.tagOf(context, baseTag);
    _controller = widget.controller != null
        ? RouteScope.putScoped<WorkshopController>(
            context,
            () => widget.controller!,
            baseTag: baseTag,
          )
        : RouteScope.putScoped<WorkshopController>(
            context,
            () => WorkshopController(initialSource: src),
            baseTag: baseTag,
          );
  }

  @override
  void dispose() {
    if (widget.controllerTag != null && _routeScopeData == null) {
      Get.delete<WorkshopController>(tag: _controllerTag, force: true);
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        titleSpacing: ModalRoute.of(context)?.impliesAppBarDismissal == true
            ? 0
            : 16,
        title: const Text('工坊集市'),
        actions: [
          IconButton(
            tooltip: '会员购与商家小店',
            onPressed: () => RouteScope.pushNamed(context, '/mall'),
            icon: DesignThemeIcon.adapt(
              const Icon(Icons.shopping_bag_outlined),
            ),
          ),
          IconButton(
            tooltip: '我的工坊收藏',
            onPressed: () => RouteScope.pushNamed(
              context,
              '/fav',
              arguments: FavTabType.workshop.index,
            ),
            icon: DesignThemeIcon.adapt(
              const Icon(Icons.collections_bookmark_outlined),
            ),
          ),
          const MultitaskAppBarAction(
            title: '工坊集市',
            subtitle: '画师企划与定制',
          ),
          IconButton(
            tooltip: '在原网页打开工坊',
            onPressed: () => RouteScope.pushNamed(
              context,
              '/webview',
              parameters: const {
                'url':
                    'https://mall.bilibili.com/neul-next/index.html?noTitleBar=1&page=mall-up_market&marketType=PAINT',
              },
            ),
            icon: DesignThemeIcon.adapt(
              const Icon(Icons.open_in_browser_outlined),
            ),
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            _buildTopTabs(theme),
            _buildSearchBar(theme),
            _buildSubFilters(theme),
            Expanded(
              child: refreshIndicator(
                onRefresh: () async {
                  if (_controller.isSearchMode) {
                    await _controller.applySearch(_controller.searchQuery.value);
                  } else {
                    await _controller.onRefresh();
                  }
                },
                child: CustomScrollView(
                  controller: _controller.scrollController,
                  physics: const AlwaysScrollableScrollPhysics(),
                  slivers: [
                    Obx(() {
                      if (_controller.isSearchMode) {
                        return const SliverToBoxAdapter(child: SizedBox.shrink());
                      }
                      return SliverToBoxAdapter(
                        child: _buildOperationsSection(theme),
                      );
                    }),
                    SliverPadding(
                      padding: EdgeInsets.fromLTRB(
                        Style.safeSpace,
                        8,
                        Style.safeSpace,
                        MediaQuery.viewPaddingOf(context).bottom + 32,
                      ),
                      sliver: Obx(
                        () => _controller.isSearchMode
                            ? _buildSearchBody(theme)
                            : _buildBody(theme, _controller.loadingState.value),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSearchBar(ThemeData theme) {
    final cs = theme.colorScheme;
    const presets = ['约稿', '立绘', 'Live2D', 'DIY装机', '键鼠外设', '手办'];
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 2, 12, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: SizedBox(
                  height: 38,
                  child: Obx(() {
                    final hasQuery = _controller.searchQuery.value.isNotEmpty;
                    return TextField(
                      controller: _controller.searchTextController,
                      textInputAction: TextInputAction.search,
                      style: theme.textTheme.bodySmall,
                      decoration: InputDecoration(
                        hintText: '搜索工坊画作 / 约稿 / 装机 / 商品关键词',
                        hintStyle: theme.textTheme.bodySmall?.copyWith(
                          color: cs.outline,
                        ),
                        prefixIcon: const DesignThemeIcon(
                          role: AppIconRole.search,
                          icon: Icons.search,
                          size: 18,
                        ),
                        suffixIcon: hasQuery
                            ? IconButton(
                                tooltip: '清空搜索',
                                onPressed: _controller.clearSearch,
                                icon: const DesignThemeIcon(
                                  role: AppIconRole.close,
                                  icon: Icons.close,
                                  size: 16,
                                ),
                              )
                            : null,
                        isDense: true,
                        filled: true,
                        fillColor: cs.surfaceContainerHighest.withValues(
                          alpha: 0.65,
                        ),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 8,
                        ),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(18),
                          borderSide: BorderSide.none,
                        ),
                      ),
                      onSubmitted: _controller.applySearch,
                    );
                  }),
                ),
              ),
              const SizedBox(width: 8),
              FilledButton.tonal(
                onPressed: () => _controller.applySearch(
                  _controller.searchTextController.text,
                ),
                style: FilledButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                ),
                child: const Text('搜索'),
              ),
            ],
          ),
          const SizedBox(height: 6),
          SizedBox(
            height: 38,
            child: Obx(() {
              final q = _controller.searchQuery.value;
              final sort = _controller.searchSort.value;
              return ListView(
                scrollDirection: Axis.horizontal,
                children: [
                  if (_controller.isSearchMode) ...[
                    for (final entry in const [
                      ('totalrank', '综合'),
                      ('sale', '销量'),
                      ('price_asc', '价格↑'),
                    ])
                      Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: DesignChoiceChip(
                          label: Text(
                            entry.$2,
                            style: const TextStyle(fontSize: 11),
                          ),
                          selected: sort == entry.$1,
                          onSelected: (_) => _controller.applySearch(
                            q,
                            sortType: entry.$1,
                          ),
                        ),
                      ),
                    const VerticalDivider(width: 10, indent: 4, endIndent: 4),
                  ],
                  for (final kw in presets)
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: DesignActionChip(
                        label: Text(
                          kw,
                          style: TextStyle(
                            fontSize: 11,
                            color: q == kw ? cs.primary : null,
                          ),
                        ),
                        onPressed: () {
                          _controller.searchTextController.text = kw;
                          _controller.applySearch(kw);
                        },
                      ),
                    ),
                ],
              );
            }),
          ),
        ],
      ),
    );
  }

  Widget _buildTopTabs(ThemeData theme) {
    return Obx(() {
      final tabs = _controller.tabs;
      final selected = _controller.selectedTabIndex.value;
      if (tabs.isEmpty) {
        return const SizedBox.shrink();
      }
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Align(
          alignment: Alignment.centerLeft,
          child: DesignChoiceStrip<int>(
            value: selected,
            onChanged: _controller.onSelectTab,
            options: [
              for (int i = 0; i < tabs.length; i++)
                DesignSegmentedOption<int>(
                  value: i,
                  label: tabs[i].title ?? tabs[i].tabId ?? '精选',
                ),
            ],
          ),
        ),
      );
    });
  }

  Widget _buildSubFilters(ThemeData theme) {
    return Obx(() {
      final subs = _controller.subNavigates;
      if (subs.isEmpty) {
        return const SizedBox.shrink();
      }
      final current = _controller.selectedSubSource.value;
      return SizedBox(
        height: 40,
        child: ListView.separated(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          scrollDirection: Axis.horizontal,
          itemCount: subs.length + 1,
          separatorBuilder: (_, _) => const SizedBox(width: 6),
          itemBuilder: (context, index) {
            if (index == 0) {
              return DesignChoiceChip(
                label: const Text('全部'),
                selected: current.isEmpty,
                onSelected: (_) => _controller.onSelectSubNavigate(''),
              );
            }
            final sub = subs[index - 1];
            final key = sub.subSource ?? sub.effectiveSource;
            return DesignChoiceChip(
              label: Text(sub.title ?? key),
              selected: current == key,
              onSelected: (_) => _controller.onSelectSubNavigate(key),
            );
          },
        ),
      );
    });
  }

  Widget _buildSearchBody(ThemeData theme) {
    final cs = theme.colorScheme;
    final onlineState = _controller.searchResultsState.value;
    final allLocal = _controller.loadingState.value.dataOrNull ?? const [];
    final localMatches = _controller.filterLocalCards(allLocal);

    return SliverMainAxisGroup(
      slivers: [
        if (localMatches.isNotEmpty) ...[
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                '当前工坊匹配（${localMatches.length}）',
                style: theme.textTheme.labelMedium?.copyWith(
                  color: cs.primary,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
          SliverLayoutBuilder(
            builder: (context, constraints) {
              final width = constraints.crossAxisExtent;
              final count = (width / 250).floor().clamp(2, 5);
              return SliverMasonryGrid.count(
                key: ValueKey('workshop_local_search_$count'),
                crossAxisCount: count,
                mainAxisSpacing: Style.cardSpace,
                crossAxisSpacing: Style.cardSpace,
                childCount: localMatches.length,
                itemBuilder: (context, index) => _WorkshopFeedCardView(
                  item: localMatches[index],
                  controller: _controller,
                  onTap: () => _openCard(context, localMatches[index]),
                ),
              );
            },
          ),
          const SliverToBoxAdapter(child: SizedBox(height: 16)),
        ],
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              '全站商品与约稿搜索“${_controller.searchQuery.value}”',
              style: theme.textTheme.labelMedium?.copyWith(
                color: cs.onSurfaceVariant,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ),
        switch (onlineState) {
          Loading() => const SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.symmetric(vertical: 32),
                child: Center(child: CircularProgressIndicator()),
              ),
            ),
          Error(:final errMsg) =>
            localMatches.isNotEmpty
                ? const SliverToBoxAdapter(child: SizedBox.shrink())
                : HttpError(
                    errMsg: errMsg,
                    onReload: () =>
                        _controller.applySearch(_controller.searchQuery.value),
                  ),
          Success(:final response) =>
            response.isEmpty && localMatches.isEmpty
                ? HttpError(
                    errMsg: '未找到“${_controller.searchQuery.value}”相关工坊作品或商品',
                    onReload: () =>
                        _controller.applySearch(_controller.searchQuery.value),
                  )
                : SliverMainAxisGroup(
                    slivers: [
                      SliverLayoutBuilder(
                        builder: (context, constraints) {
                          final width = constraints.crossAxisExtent;
                          final count = (width / 240).floor().clamp(2, 5);
                          return SliverMasonryGrid.count(
                            key: ValueKey('workshop_online_search_$count'),
                            crossAxisCount: count,
                            mainAxisSpacing: Style.cardSpace,
                            crossAxisSpacing: Style.cardSpace,
                            childCount: response.length,
                            itemBuilder: (context, index) {
                              if (index == response.length - 1) {
                                _controller.loadMoreSearch();
                              }
                              return _WorkshopSearchGoodsCard(
                                item: response[index],
                                controller: _controller,
                                onTap: () => MallItemDetailPanel.showSheet(
                                  context,
                                  item: response[index],
                                  onOpenShop: (sid, sname) =>
                                      WorkshopController.openShop(
                                        sid,
                                        shopName: sname,
                                        context: context,
                                      ),
                                ),
                              );
                            },
                          );
                        },
                      ),
                      if (response.isNotEmpty)
                        SliverToBoxAdapter(
                          child: Obx(() {
                            if (_controller.loadingMoreSearch.value) {
                              return const Padding(
                                padding: EdgeInsets.symmetric(vertical: 14),
                                child: Center(
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                ),
                              );
                            }
                            if (_controller.searchHasMore.value) {
                              return Padding(
                                padding: const EdgeInsets.only(top: 10),
                                child: Center(
                                  child: OutlinedButton(
                                    onPressed: _controller.loadMoreSearch,
                                    child: const Text('加载更多搜索结果'),
                                  ),
                                ),
                              );
                            }
                            return const SizedBox.shrink();
                          }),
                        ),
                    ],
                  ),
        },
      ],
    );
  }

  Widget _buildOperationsSection(ThemeData theme) {
    final ops = _controller.operations;
    final cs = theme.colorScheme;
    final sourceInt = _controller.currentSourceInt;

    final shortcuts =
        <(String title, String sub, IconData icon, String keyword, String? url)>[
          if (sourceInt == 903) ...[
            (
              '绘画约稿集市',
              '原生检索接单画师与成品橱窗',
              Icons.brush_outlined,
              '约稿',
              'https://mall.bilibili.com/neul-next/index.html?noTitleBar=1&page=mall-up_market&marketType=PAINT',
            ),
            (
              '每周画廊热门榜',
              '筛选高人气原创同人画作排行',
              Icons.emoji_events_outlined,
              '立绘',
              'https://mall.bilibili.com/neul-next/index.html?noTitleBar=1&page=mall-up_workList&tab=WEEKLY',
            ),
          ] else if (sourceInt == 902) ...[
            (
              'B站 DIY 装机工坊',
              '浏览装机整机与硬件定制方案',
              Icons.computer_outlined,
              'DIY装机',
              'https://mall.bilibili.com/neul-next/index.html?page=custom-made_hub&noTitleBar=1',
            ),
          ] else ...[
            (
              'B站会员购首页',
              '前往手办 / 周边 / 漫展票务专区',
              Icons.shopping_bag_outlined,
              '',
              null,
            ),
          ],
        ];

    if (ops.isEmpty && shortcuts.isEmpty) {
      return const SizedBox.shrink();
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(Style.safeSpace, 8, Style.safeSpace, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (ops.isNotEmpty)
            for (final op in ops) ...[
              if (op.demandInfos.isNotEmpty) ...[
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Row(
                    children: [
                      DesignThemeIcon.adapt(
                        Icon(
                          Icons.build_circle_outlined,
                          size: 18,
                          color: cs.primary,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        op.displayTitle,
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const Spacer(),
                      TextButton(
                        onPressed: () => _showDemandSquareSheet(context, op),
                        child: Text('查看全部 (${op.demandInfos.length})'),
                      ),
                    ],
                  ),
                ),
                LayoutBuilder(
                  builder: (context, constraints) {
                    final cols = constraints.maxWidth >= 900
                        ? 3
                        : (constraints.maxWidth >= 560 ? 2 : 1);
                    final w = (constraints.maxWidth - (cols - 1) * 10) / cols;
                    return Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      children: op.demandInfos
                          .map(
                            (d) => SizedBox(
                              width: w,
                              child: _WorkshopDemandCard(
                                demand: d,
                                onTap: () => _showSingleDemandSheet(context, d),
                              ),
                            ),
                          )
                          .toList(),
                    );
                  },
                ),
                const SizedBox(height: 10),
              ] else if ((op.displayImage?.isNotEmpty ?? false) ||
                  (op.linkUrl?.isNotEmpty ?? false)) ...[
                Card(
                  margin: const EdgeInsets.only(bottom: 10),
                  clipBehavior: Clip.antiAlias,
                  color: AppDesign.of(context).cardColor,
                  shape: AppDesign.of(context).cardShape(),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(
                      AppDesign.of(context).cardRadius,
                    ),
                    onTap: () => _openOperation(context, op),
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Row(
                        children: [
                          if (op.displayImage != null) ...[
                            ClipRRect(
                              borderRadius: Style.borderRadius6,
                              child: NetworkImgLayer(
                                src: op.displayImage!,
                                width: 96,
                                height: 54,
                                fit: BoxFit.cover,
                              ),
                            ),
                            const SizedBox(width: 12),
                          ] else ...[
                            CircleAvatar(
                              backgroundColor: cs.primaryContainer,
                              child: DesignThemeIcon.adapt(
                                Icon(
                                  Icons.auto_awesome_mosaic_outlined,
                                  color: cs.onPrimaryContainer,
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                          ],
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  op.displayTitle,
                                  style: theme.textTheme.titleSmall?.copyWith(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  op.displaySubtitle,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: cs.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          DesignThemeIcon(
                            role: AppIconRole.chevronRight,
                            icon: Icons.arrow_forward_ios,
                            size: 15,
                            color: cs.outline,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ],
          if (ops.isEmpty && shortcuts.isNotEmpty)
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: shortcuts
                  .map(
                    (s) => SizedBox(
                      width: 280,
                      child: Card(
                        margin: EdgeInsets.zero,
                        color: AppDesign.of(context).cardColor,
                        shape: AppDesign.of(context).cardShape(),
                        child: ListTile(
                          leading: DesignThemeIcon.adapt(
                            Icon(s.$3, color: cs.primary),
                          ),
                          title: Text(s.$1),
                          subtitle: Text(
                            s.$2,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          trailing: s.$4.isNotEmpty
                              ? const DesignThemeIcon(
                                  role: AppIconRole.search,
                                  icon: Icons.search_rounded,
                                  size: 16,
                                )
                              : const DesignThemeIcon(
                                  role: AppIconRole.chevronRight,
                                  icon: Icons.arrow_forward_ios,
                                  size: 16,
                                ),
                          onTap: () {
                            if (s.$4.isNotEmpty) {
                              _controller.searchTextController.text = s.$4;
                              _controller.applySearch(s.$4);
                            } else {
                              RouteScope.pushNamed(context, '/mall');
                            }
                          },
                        ),
                      ),
                    ),
                  )
                  .toList(),
            ),
        ],
      ),
    );
  }

  Widget _buildBody(
    ThemeData theme,
    LoadingState<List<WorkshopFeedCard>?> loadingState,
  ) {
    return switch (loadingState) {
      Loading() => const SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.symmetric(vertical: 48),
            child: Center(child: CircularProgressIndicator()),
          ),
        ),
      Success(:final response) =>
        response != null && response.isNotEmpty
            ? SliverLayoutBuilder(
                builder: (context, constraints) {
                  final width = constraints.crossAxisExtent;
                  final cellWidth = Grid.smallCardWidth > 180
                      ? Grid.smallCardWidth.clamp(220.0, 280.0)
                      : 250.0;
                  final count = (width / cellWidth).floor().clamp(2, 5);
                  return SliverMasonryGrid.count(
                    key: ValueKey('workshop_grid_$count'),
                    crossAxisCount: count,
                    mainAxisSpacing: Style.cardSpace,
                    crossAxisSpacing: Style.cardSpace,
                    childCount: response.length,
                    itemBuilder: (context, index) {
                      if (index == response.length - 1) {
                        _controller.onLoadMore();
                      }
                      final card = response[index];
                      return _WorkshopFeedCardView(
                        item: card,
                        controller: _controller,
                        onTap: () => _openCard(context, card),
                      );
                    },
                  );
                },
              )
            : _controller.operations.isNotEmpty
                ? SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      child: Center(
                        child: Text(
                          '点击上方官方专题、需求卡片或搜索关键词即可查看实时画作与定制工单',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.outline,
                          ),
                        ),
                      ),
                    ),
                  )
                : HttpError(
                    errMsg: '暂无工坊内容，请切换分类、搜索关键词或下拉刷新',
                    onReload: _controller.onReload,
                  ),
      Error(:final errMsg) =>
        _controller.operations.isNotEmpty
            ? const SliverToBoxAdapter(child: SizedBox.shrink())
            : HttpError(
                errMsg: errMsg,
                onReload: _controller.onReload,
              ),
    };
  }

  Future<void> _openCard(BuildContext context, WorkshopFeedCard card) async {
    final itemsId = WorkshopController.resolveItemsId(card);
    if (itemsId != null && itemsId > 0) {
      await WorkshopController.openWorkshopUrl(
        card.cardUrl,
        card: card,
        context: context,
      );
      return;
    }
    await _showWorkshopCardSheet(context, card);
  }

  Future<void> _openOperation(
    BuildContext context,
    WorkshopOperationItem op,
  ) async {
    if (op.demandInfos.isNotEmpty) {
      await _showDemandSquareSheet(context, op);
      return;
    }
    final itemsId = WorkshopHttp.parseItemsId(op.linkUrl);
    if (itemsId != null && itemsId > 0) {
      await WorkshopController.openWorkshopUrl(op.linkUrl, context: context);
      return;
    }
    final matchedSub = _controller.subNavigates.firstWhereOrNull(
      (s) =>
          op.subSource != null && s.parsedSubSourceInt == op.subSource,
    );
    if (matchedSub != null) {
      _controller.onSelectSubNavigate(
        matchedSub.subSource ?? matchedSub.effectiveSource,
      );
      return;
    }
    await _showOperationNativeSheet(context, op);
  }

  Future<void> _showOperationNativeSheet(
    BuildContext context,
    WorkshopOperationItem op,
  ) {
    final kw = switch (op.subSource) {
      90302 => '画作',
      90303 => '约稿',
      90208 => 'DIY装机',
      90202 => '键鼠',
      _ => op.displayTitle,
    };
    return showDesignBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(
            16,
            4,
            16,
            24 + MediaQuery.viewInsetsOf(ctx).bottom,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (op.displayImage != null) ...[
                ClipRRect(
                  borderRadius: Style.mdRadius,
                  child: AspectRatio(
                    aspectRatio: 16 / 9,
                    child: LayoutBuilder(
                      builder: (context, constraints) => NetworkImgLayer(
                        src: op.displayImage!,
                        width: constraints.maxWidth,
                        height: constraints.maxHeight,
                        fit: BoxFit.cover,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
              ],
              Text(
                op.displayTitle,
                style: Theme.of(ctx).textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                op.displaySubtitle,
                style: Theme.of(ctx).textTheme.bodySmall?.copyWith(
                  color: Theme.of(ctx).colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  FilledButton.icon(
                    onPressed: () {
                      Navigator.of(ctx).pop();
                      _controller.searchTextController.text = kw;
                      _controller.applySearch(kw);
                    },
                    icon: const DesignThemeIcon(
                      role: AppIconRole.search,
                      icon: Icons.search_rounded,
                    ),
                    label: Text('原生检索“$kw”'),
                  ),
                  OutlinedButton.icon(
                    onPressed: () {
                      Navigator.of(ctx).pop();
                      RouteScope.pushNamed(
                        context,
                        '/mall',
                        parameters: {'keyword': kw},
                      );
                    },
                    icon: DesignThemeIcon.adapt(
                      const Icon(Icons.shopping_bag_outlined),
                    ),
                    label: const Text('去小店/商城看看'),
                  ),
                  if (op.linkUrl != null && op.linkUrl!.isNotEmpty)
                    TextButton.icon(
                      onPressed: () {
                        Navigator.of(ctx).pop();
                        RouteScope.pushNamed(
                          context,
                          '/webview',
                          parameters: {'url': op.linkUrl!},
                        );
                      },
                      icon: DesignThemeIcon.adapt(
                        const Icon(Icons.open_in_browser_outlined),
                      ),
                      label: const Text('原网页查看'),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _showDemandSquareSheet(
    BuildContext context,
    WorkshopOperationItem op,
  ) {
    return showDesignBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => FractionallySizedBox(
        heightFactor: 0.85,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '${op.displayTitle}（${op.demandInfos.length} 条定制需求）',
                      style: Theme.of(ctx).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  if (op.linkUrl != null)
                    TextButton.icon(
                      onPressed: () {
                        Navigator.of(ctx).pop();
                        RouteScope.pushNamed(
                          context,
                          '/webview',
                          parameters: {'url': op.linkUrl!},
                        );
                      },
                      icon: DesignThemeIcon.adapt(
                        const Icon(Icons.open_in_browser, size: 16),
                      ),
                      label: const Text('原网页'),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              Expanded(
                child: ListView.separated(
                  itemCount: op.demandInfos.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 10),
                  itemBuilder: (_, i) {
                    final d = op.demandInfos[i];
                    return _WorkshopDemandCard(
                      demand: d,
                      onTap: () {
                        Navigator.of(ctx).pop();
                        _showSingleDemandSheet(context, d);
                      },
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _showSingleDemandSheet(
    BuildContext context,
    WorkshopDemandItem demand,
  ) {
    final kw = demand.detailInfos
        .map((e) => e.text ?? '')
        .firstWhereOrNull((t) => t.trim().isNotEmpty) ??
        '定制';
    return showDesignBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(
            16,
            4,
            16,
            24 + MediaQuery.viewInsetsOf(ctx).bottom,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  if (demand.face != null && demand.face!.isNotEmpty)
                    NetworkImgLayer(
                      src: demand.face,
                      width: 40,
                      height: 40,
                      type: ImageType.avatar,
                    ),
                  if (demand.face != null && demand.face!.isNotEmpty)
                    const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${demand.nick ?? '用户'}${demand.suffix ?? '的需求'}',
                          style: Theme.of(ctx).textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        if (demand.applyCountText != null)
                          Text(
                            demand.applyCountText!,
                            style: Theme.of(ctx).textTheme.bodySmall?.copyWith(
                              color: Theme.of(ctx).colorScheme.primary,
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
              if (demand.detailInfos.isNotEmpty) ...[
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: demand.detailInfos
                      .map(
                        (d) => Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            color: AppDesign.of(ctx).elevatedFillColor,
                            borderRadius: BorderRadius.circular(
                              AppDesign.of(ctx).isMaterial
                                  ? 8
                                  : AppDesign.of(ctx).cardRadius,
                            ),
                            border: Border.all(
                              color: AppDesign.of(ctx).hairlineColor,
                            ),
                          ),
                          child: Text(
                            d.text ?? '',
                            style: Theme.of(ctx).textTheme.labelMedium,
                          ),
                        ),
                      )
                      .toList(),
                ),
              ],
              const SizedBox(height: 16),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  if (demand.mid != null && demand.mid! > 0)
                    FilledButton.tonalIcon(
                      onPressed: () {
                        Navigator.of(ctx).pop();
                        WorkshopController.openMemberSpace(
                          demand.mid!,
                          context: context,
                        );
                      },
                      icon: const DesignThemeIcon(
                        role: null,
                        icon: Icons.person_outline,
                      ),
                      label: const Text('发起人主页'),
                    ),
                  FilledButton.icon(
                    onPressed: () {
                      Navigator.of(ctx).pop();
                      _controller.searchTextController.text = kw;
                      _controller.applySearch(kw);
                    },
                    icon: const DesignThemeIcon(
                      role: AppIconRole.search,
                      icon: Icons.search_rounded,
                    ),
                    label: const Text('搜同类服务与接单'),
                  ),
                  if (demand.jumpUrl != null && demand.jumpUrl!.isNotEmpty)
                    OutlinedButton.icon(
                      onPressed: () {
                        Navigator.of(ctx).pop();
                        WorkshopController.openWorkshopUrl(
                          demand.jumpUrl,
                          context: context,
                        );
                      },
                      icon: const DesignThemeIcon(
                        role: AppIconRole.openExternal,
                        icon: Icons.open_in_new_outlined,
                      ),
                      label: const Text('查看原需求贴'),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _showWorkshopCardSheet(
    BuildContext context,
    WorkshopFeedCard card,
  ) {
    final coverUrl = card.cover?.url;
    final itemsId = WorkshopController.resolveItemsId(card);
    final mid = card.resolvedMid;
    final shopId = WorkshopHttp.parseShopId(card.cardUrl);
    final priceText = card.netPrice?.netPrice?.isNotEmpty == true
        ? '${card.netPrice!.pricePrefix?.isNotEmpty == true ? '${card.netPrice!.pricePrefix} ' : ''}${card.netPrice!.priceSymbol ?? '¥'}${card.netPrice!.netPrice}'
        : '';

    return showDesignBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => FractionallySizedBox(
        heightFactor: 0.86,
        child: _WorkshopCardDetailSheet(
          card: card,
          coverUrl: coverUrl,
          itemsId: itemsId,
          mid: mid,
          shopId: shopId,
          priceText: priceText,
          controller: _controller,
          parentContext: context,
        ),
      ),
    );
  }
}

class _WorkshopCardDetailSheet extends StatefulWidget {
  const _WorkshopCardDetailSheet({
    required this.card,
    required this.coverUrl,
    required this.itemsId,
    required this.mid,
    required this.shopId,
    required this.priceText,
    required this.controller,
    required this.parentContext,
  });

  final WorkshopFeedCard card;
  final String? coverUrl;
  final int? itemsId;
  final int? mid;
  final int? shopId;
  final String priceText;
  final WorkshopController controller;
  final BuildContext parentContext;

  @override
  State<_WorkshopCardDetailSheet> createState() =>
      _WorkshopCardDetailSheetState();
}

class _WorkshopCardDetailSheetState extends State<_WorkshopCardDetailSheet> {
  bool _savingImage = false;

  Future<void> _downloadCover() async {
    final url = widget.coverUrl;
    if (url == null || url.isEmpty || _savingImage) return;
    setState(() => _savingImage = true);
    final title = (widget.card.title ?? 'workshop_art')
        .replaceAll(RegExp(r'\s+'), '_');
    final res = await MallHttp.downloadAttachment(
      MallFileAttachment(
        name: title,
        url: url,
        fileType: 'png',
      ),
    );
    if (!mounted) return;
    setState(() => _savingImage = false);
    if (res case Success(:final response)) {
      SmartDialog.showToast('已保存原图到: $response');
    } else if (res case Error(:final errMsg)) {
      SmartDialog.showToast(errMsg ?? '保存原图失败');
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final card = widget.card;
    return Column(
      children: [
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (widget.coverUrl != null && widget.coverUrl!.isNotEmpty)
                  ClipRRect(
                    borderRadius: Style.mdRadius,
                    child: AspectRatio(
                      aspectRatio: card.cover?.aspectRatio ?? 1.25,
                      child: InteractiveViewer(
                        maxScale: 4,
                        child: LayoutBuilder(
                          builder: (context, constraints) => NetworkImgLayer(
                            src: widget.coverUrl!,
                            width: constraints.maxWidth,
                            height: constraints.maxHeight,
                            fit: BoxFit.contain,
                          ),
                        ),
                      ),
                    ),
                  ),
                const SizedBox(height: 12),
                if (card.title != null && card.title!.isNotEmpty)
                  Text(
                    card.title!,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                if (widget.priceText.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text(
                    widget.priceText,
                    style: theme.textTheme.titleLarge?.copyWith(
                      color: cs.error,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],
                if (card.gfUpInfoVO?.text != null &&
                    card.gfUpInfoVO!.text!.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: cs.primaryContainer.withValues(alpha: 0.6),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      card.gfUpInfoVO!.text!,
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: cs.onPrimaryContainer,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
                if (card.belowLabels.isNotEmpty ||
                    card.topLeftLabels.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      ...card.topLeftLabels.map(
                        (l) => Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: AppDesign.of(context).elevatedFillColor,
                            borderRadius: BorderRadius.circular(
                              AppDesign.of(context).isMaterial
                                  ? 8
                                  : AppDesign.of(context).cardRadius,
                            ),
                            border: Border.all(
                              color: AppDesign.of(context).hairlineColor,
                            ),
                          ),
                          child: Text(
                            l.title ?? '',
                            style: theme.textTheme.labelSmall,
                          ),
                        ),
                      ),
                      ...card.belowLabels.map(
                        (l) => Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: AppDesign.of(context).elevatedFillColor,
                            borderRadius: BorderRadius.circular(
                              AppDesign.of(context).isMaterial
                                  ? 8
                                  : AppDesign.of(context).cardRadius,
                            ),
                            border: Border.all(
                              color: AppDesign.of(context).hairlineColor,
                            ),
                          ),
                          child: Text(
                            l.title ?? '',
                            style: theme.textTheme.labelSmall,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
                if ((card.salesDesc?.isNotEmpty ?? false) ||
                    (card.publishTimeDesc?.isNotEmpty ?? false)) ...[
                  const SizedBox(height: 8),
                  Text(
                    [
                      if (card.salesDesc?.isNotEmpty ?? false) card.salesDesc!,
                      if (card.publishTimeDesc?.isNotEmpty ?? false)
                        card.publishTimeDesc!,
                    ].join(' · '),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: cs.outline,
                    ),
                  ),
                ],
                if (card.userInfo != null) ...[
                  const SizedBox(height: 12),
                  Card(
                    margin: EdgeInsets.zero,
                    color: AppDesign.of(context).cardColor,
                    shape: AppDesign.of(context).cardShape(),
                    child: ListTile(
                      leading: NetworkImgLayer(
                        src: card.userInfo!.avatar,
                        width: 40,
                        height: 40,
                        type: ImageType.avatar,
                      ),
                      title: Text(card.userInfo!.uname ?? '工坊创作者'),
                      subtitle: Text(
                        widget.mid != null ? 'UID: ${widget.mid}' : '工坊认证创作者',
                      ),
                      trailing: widget.mid != null
                          ? FilledButton.tonal(
                              onPressed: () {
                                Navigator.of(context).pop();
                                WorkshopController.openMemberSpace(
                                  widget.mid!,
                                  context: widget.parentContext,
                                );
                              },
                              child: const Text('TA的空间'),
                            )
                          : null,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        Container(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
          decoration: BoxDecoration(
            color: AppDesign.of(context).cardColor,
            border: Border(
              top: BorderSide(color: AppDesign.of(context).hairlineColor),
            ),
          ),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (widget.coverUrl != null && widget.coverUrl!.isNotEmpty)
                OutlinedButton.icon(
                  onPressed: _savingImage ? null : _downloadCover,
                  icon: _savingImage
                      ? const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const DesignThemeIcon(
                          role: AppIconRole.download,
                          icon: Icons.download_rounded,
                          size: 18,
                        ),
                  label: Text(_savingImage ? '保存中...' : '保存原图'),
                ),
              if (card.cardUrl != null && card.cardUrl!.isNotEmpty)
                OutlinedButton.icon(
                  onPressed: () => Utils.copyText(card.cardUrl!),
                  icon: const DesignThemeIcon(
                    role: AppIconRole.link,
                    icon: Icons.link_rounded,
                    size: 18,
                  ),
                  label: const Text('复制链接'),
                ),
              if (widget.itemsId != null)
                Obx(() {
                  final faved =
                      widget.controller.favItemsIds.contains(widget.itemsId);
                  return OutlinedButton.icon(
                    onPressed: () =>
                        widget.controller.toggleItemsFav(widget.itemsId!),
                    icon: DesignThemeIcon(
                      role: AppIconRole.heart,
                      selected: faved,
                      icon:
                          faved ? Icons.favorite_rounded : Icons.favorite_border,
                      size: 18,
                      color: faved ? cs.error : null,
                    ),
                    label: Text(faved ? '已收藏' : '收藏'),
                  );
                }),
              if (widget.shopId != null)
                FilledButton.tonalIcon(
                  onPressed: () {
                    Navigator.of(context).pop();
                    WorkshopController.openShop(
                      widget.shopId!,
                      shopName: card.userInfo?.uname ?? '',
                      context: widget.parentContext,
                    );
                  },
                  icon: DesignThemeIcon.adapt(
                    const Icon(Icons.storefront_outlined, size: 18),
                  ),
                  label: const Text('逛TA的小店'),
                ),
              if (card.cardUrl != null && card.cardUrl!.isNotEmpty)
                FilledButton.icon(
                  onPressed: () {
                    Navigator.of(context).pop();
                    WorkshopController.openWorkshopUrl(
                      card.cardUrl,
                      card: card,
                      context: widget.parentContext,
                    );
                  },
                  icon: const DesignThemeIcon(
                    role: AppIconRole.openExternal,
                    icon: Icons.open_in_new_rounded,
                    size: 18,
                  ),
                  label: const Text('打开原详情'),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _WorkshopDemandCard extends StatelessWidget {
  const _WorkshopDemandCard({
    required this.demand,
    required this.onTap,
  });

  final WorkshopDemandItem demand;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final tokens = AppDesign.of(context);
    return Card(
      margin: EdgeInsets.zero,
      color: tokens.cardColor,
      shape: tokens.cardShape(),
      child: InkWell(
        borderRadius: BorderRadius.circular(tokens.cardRadius),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  if (demand.face != null && demand.face!.isNotEmpty)
                    NetworkImgLayer(
                      src: demand.face,
                      width: 28,
                      height: 28,
                      type: ImageType.avatar,
                    )
                  else
                    CircleAvatar(
                      radius: 14,
                      backgroundColor: cs.secondaryContainer,
                      child: DesignThemeIcon(
                        role: null,
                        icon: Icons.person_outline,
                        size: 16,
                        color: cs.onSecondaryContainer,
                      ),
                    ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '${demand.nick ?? '用户'}${demand.suffix ?? '的需求'}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  if (demand.applyCountText != null)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: cs.primaryContainer,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        demand.applyCountText!,
                        style: TextStyle(
                          fontSize: 11,
                          color: cs.onPrimaryContainer,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                ],
              ),
              if (demand.detailInfos.isNotEmpty) ...[
                const SizedBox(height: 10),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: demand.detailInfos
                      .map(
                        (d) => Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: cs.surfaceContainerHighest,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            d.text ?? '',
                            style: theme.textTheme.labelSmall,
                          ),
                        ),
                      )
                      .toList(),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _WorkshopSearchGoodsCard extends StatelessWidget {
  const _WorkshopSearchGoodsCard({
    required this.item,
    required this.controller,
    required this.onTap,
  });

  final MallGoodsItem item;
  final WorkshopController controller;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final tokens = AppDesign.of(context);
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      color: tokens.cardColor,
      shape: tokens.cardShape(),
      child: InkWell(
        borderRadius: BorderRadius.circular(tokens.cardRadius),
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AspectRatio(
              aspectRatio: 1.0,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (item.coverUrl.isNotEmpty)
                    LayoutBuilder(
                      builder: (context, constraints) => NetworkImgLayer(
                        src: item.coverUrl,
                        width: constraints.maxWidth,
                        height: constraints.maxHeight,
                      ),
                    )
                  else
                    ColoredBox(
                      color: cs.surfaceContainerHighest,
                      child: DesignThemeIcon.adapt(
                        Icon(
                          Icons.shopping_bag_outlined,
                          size: 36,
                          color: cs.outline,
                        ),
                      ),
                    ),
                  if (item.itemsId > 0)
                    Positioned(
                      top: 6,
                      right: 6,
                      child: Obx(() {
                        final faved =
                            controller.favItemsIds.contains(item.itemsId);
                        final busy =
                            controller.favBusyIds.contains(item.itemsId);
                        return Material(
                          color: Colors.black.withValues(alpha: 0.45),
                          shape: const CircleBorder(),
                          child: InkWell(
                            customBorder: const CircleBorder(),
                            onTap: busy
                                ? null
                                : () => controller.toggleItemsFav(item.itemsId),
                            child: Padding(
                              padding: const EdgeInsets.all(6),
                              child: DesignThemeIcon(
                                role: AppIconRole.heart,
                                selected: faved,
                                icon: faved
                                    ? Icons.favorite_rounded
                                    : Icons.favorite_border_rounded,
                                size: 16,
                                color: faved ? cs.error : Colors.white,
                              ),
                            ),
                          ),
                        );
                      }),
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  if (item.tags.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: 4,
                      runSpacing: 4,
                      children: item.tags
                          .take(3)
                          .map(
                            (t) => Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 5,
                                vertical: 1,
                              ),
                              decoration: BoxDecoration(
                                color: cs.secondaryContainer,
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: Text(
                                t,
                                style: TextStyle(
                                  fontSize: 10,
                                  color: cs.onSecondaryContainer,
                                ),
                              ),
                            ),
                          )
                          .toList(),
                    ),
                  ],
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      if (item.priceDesc.isNotEmpty || item.priceYuan > 0)
                        Flexible(
                          child: Text(
                            item.priceDesc.isNotEmpty
                                ? '${item.pricePrefix}${item.priceDesc}'
                                : '${item.pricePrefix}${item.priceYuan.toStringAsFixed(item.priceYuan % 1 == 0 ? 0 : 2)}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleSmall?.copyWith(
                              color: cs.error,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      if (item.shopName.isNotEmpty) ...[
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            item.shopName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.end,
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: cs.outline,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _WorkshopFeedCardView extends StatelessWidget {
  const _WorkshopFeedCardView({
    required this.item,
    required this.controller,
    required this.onTap,
  });

  final WorkshopFeedCard item;
  final WorkshopController controller;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final cover = item.cover;
    final itemsId = WorkshopController.resolveItemsId(item);
    final mid = item.resolvedMid;
    final tokens = AppDesign.of(context);
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      color: tokens.cardColor,
      shape: tokens.cardShape(),
      child: InkWell(
        borderRadius: BorderRadius.circular(tokens.cardRadius),
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AspectRatio(
              aspectRatio: cover?.aspectRatio ?? 1.33,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (cover?.url != null && cover!.url!.isNotEmpty)
                    LayoutBuilder(
                      builder: (context, constraints) => NetworkImgLayer(
                        src: cover.url,
                        width: constraints.maxWidth,
                        height: constraints.maxHeight,
                      ),
                    )
                  else
                    ColoredBox(
                      color: colorScheme.surfaceContainerHighest,
                      child: DesignThemeIcon.adapt(
                        Icon(
                          Icons.palette_outlined,
                          size: 36,
                          color: colorScheme.outline,
                        ),
                      ),
                    ),
                  if (item.topLeftLabels.isNotEmpty &&
                      item.topLeftLabels.first.title != null)
                    PBadge(
                      text: item.topLeftLabels.first.title,
                      top: 6,
                      left: 6,
                      size: PBadgeSize.small,
                      type: PBadgeType.primary,
                    ),
                  if (itemsId != null)
                    Positioned(
                      top: 6,
                      right: 6,
                      child: Obx(() {
                        final faved = controller.favItemsIds.contains(itemsId);
                        final busy = controller.favBusyIds.contains(itemsId);
                        return Material(
                          color: Colors.black.withValues(alpha: 0.45),
                          shape: const CircleBorder(),
                          child: InkWell(
                            customBorder: const CircleBorder(),
                            onTap: busy
                                ? null
                                : () => controller.toggleItemsFav(itemsId),
                            child: Padding(
                              padding: const EdgeInsets.all(6),
                              child: DesignThemeIcon(
                                role: AppIconRole.heart,
                                selected: faved,
                                icon: faved
                                    ? Icons.favorite_rounded
                                    : Icons.favorite_border_rounded,
                                size: 16,
                                color: faved
                                    ? colorScheme.error
                                    : Colors.white,
                              ),
                            ),
                          ),
                        );
                      }),
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (item.title != null && item.title!.isNotEmpty)
                    Text(
                      item.title!,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  if (item.gfUpInfoVO?.text != null &&
                      item.gfUpInfoVO!.text!.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    GestureDetector(
                      onTap: item.gfUpInfoVO?.url != null
                          ? () => WorkshopController.openWorkshopUrl(
                                item.gfUpInfoVO!.url,
                                context: context,
                              )
                          : null,
                      child: Text(
                        item.gfUpInfoVO!.text!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: colorScheme.primary,
                        ),
                      ),
                    ),
                  ],
                  if (item.belowLabels.isNotEmpty) ...[
                    const SizedBox(height: 5),
                    Wrap(
                      spacing: 4,
                      runSpacing: 4,
                      children: item.belowLabels
                          .take(3)
                          .map(
                            (l) => Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 5,
                                vertical: 1,
                              ),
                              decoration: BoxDecoration(
                                color: colorScheme.secondaryContainer,
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: Text(
                                l.title ?? '',
                                style: TextStyle(
                                  fontSize: 10,
                                  color: colorScheme.onSecondaryContainer,
                                ),
                              ),
                            ),
                          )
                          .toList(),
                    ),
                  ],
                  if ((item.salesDesc?.isNotEmpty ?? false) ||
                      (item.publishTimeDesc?.isNotEmpty ?? false)) ...[
                    const SizedBox(height: 4),
                    Text(
                      [
                        if (item.salesDesc?.isNotEmpty ?? false)
                          item.salesDesc!,
                        if (item.publishTimeDesc?.isNotEmpty ?? false)
                          item.publishTimeDesc!,
                      ].join(' · '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelSmall?.copyWith(
                        fontSize: 10,
                        color: colorScheme.outline,
                      ),
                    ),
                  ],
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      if (item.netPrice?.netPrice != null &&
                          item.netPrice!.netPrice!.isNotEmpty)
                        Flexible(
                          child: Text(
                            '${item.netPrice!.pricePrefix?.isNotEmpty == true ? '${item.netPrice!.pricePrefix} ' : ''}${item.netPrice!.priceSymbol ?? '¥'}${item.netPrice!.netPrice}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleSmall?.copyWith(
                              color: colorScheme.error,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      if (item.userInfo != null) ...[
                        const SizedBox(width: 6),
                        Expanded(
                          child: InkWell(
                            borderRadius: BorderRadius.circular(10),
                            onTap: mid != null
                                ? () => WorkshopController.openMemberSpace(
                                    mid,
                                    context: context,
                                  )
                                : null,
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 2,
                                vertical: 1,
                              ),
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.end,
                                children: [
                                  NetworkImgLayer(
                                    src: item.userInfo!.avatar,
                                    width: 18,
                                    height: 18,
                                    type: ImageType.avatar,
                                  ),
                                  const SizedBox(width: 4),
                                  Flexible(
                                    child: Text(
                                      item.userInfo!.uname ?? '',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: theme.textTheme.labelSmall
                                          ?.copyWith(
                                            color: colorScheme.outline,
                                          ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
