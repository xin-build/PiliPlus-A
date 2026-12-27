import 'package:PiliPlus/common/widgets/multitask/mini_window_route_scope.dart';
import 'package:PiliPlus/common/widgets/scroll_physics.dart' show tabBarView;
import 'package:PiliPlus/models/dynamics/dyn_filter.dart';
import 'package:PiliPlus/utils/motion_utils.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/models/common/dynamic/dynamics_type.dart';
import 'package:PiliPlus/models/common/dynamic/up_panel_position.dart';
import 'package:PiliPlus/models/dynamics/up.dart';
import 'package:PiliPlus/pages/common/common_page.dart';
import 'package:PiliPlus/pages/dynamics/controller.dart';
import 'package:PiliPlus/pages/dynamics/submission_feed.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:PiliPlus/pages/dynamics/widgets/up_panel.dart';
import 'package:PiliPlus/pages/dynamics_create/view.dart';
import 'package:PiliPlus/pages/dynamics_tab/view.dart';
import 'package:PiliPlus/pages/main/controller.dart';
import 'package:PiliPlus/utils/app_theme_icons.dart';
import 'package:PiliPlus/utils/design_style.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart' hide DraggableScrollableSheet;

class DynamicsPage extends StatefulWidget {
  const DynamicsPage({super.key});

  @override
  State<DynamicsPage> createState() => _DynamicsPageState();
}

class _DynamicsPageState extends CommonPageState<DynamicsPage>
    with AutomaticKeepAliveClientMixin {
  late final DynamicsController _dynamicsController;
  UpPanelPosition get upPanelPosition => _dynamicsController.upPanelPosition;
  late final MainController? _mainController =
      Get.isRegistered<MainController>() ? Get.find<MainController>() : null;

  @override
  void initState() {
    super.initState();
    _dynamicsController = RouteScope.putOrFindScoped(
      context,
      DynamicsController.new,
    );
  }

  @override
  bool get wantKeepAlive => true;

  Widget _createDynamicBtn(ColorScheme colorScheme, {bool isRight = true}) {
    final tokens = AppDesign.of(context);
    final items = <PopupMenuEntry<String>>[
      PopupMenuItem(
        value: 'dyn',
        child: ListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          leading: DesignThemeIcon.adapt(const Icon(Icons.edit_note_rounded)),
          title: const Text('发布图文 / 投票动态'),
        ),
      ),
      PopupMenuItem(
        value: 'video',
        child: ListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          leading: DesignThemeIcon.adapt(const Icon(Icons.video_call_outlined)),
          title: const Text('投稿发布视频'),
        ),
      ),
      PopupMenuItem(
        value: 'creator',
        child: ListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          leading: DesignThemeIcon.adapt(const Icon(Icons.analytics_outlined)),
          title: const Text('打开创作中心'),
        ),
      ),
    ];

    void handleSelect(String v) {
      if (v == 'dyn') {
        CreateDynPanel.onCreateDyn(context);
      } else if (v == 'video') {
        Get.toNamed('/publishVideo');
      } else if (v == 'creator') {
        Get.toNamed('/creator');
      }
    }

    if (!tokens.isMaterial) {
      return Padding(
        padding: isRight
            ? const .only(right: 12, left: 2)
            : const .only(left: 12, right: 2),
        child: DesignIconMenuButton<String>(
          tooltip: '发布动态 / 投稿视频',
          filled: true,
          size: 32,
          onSelected: handleSelect,
          itemBuilder: (_) => items,
          icon: DesignThemeIcon(
            role: AppIconRole.add,
            size: 18,
            icon: Icons.add_rounded,
            color: tokens.isMiuix ? colorScheme.primary : colorScheme.onSurface,
          ),
        ),
      );
    }

    return Container(
      width: 34,
      height: 34,
      margin: isRight ? const .only(right: 16) : const .only(left: 16),
      child: DesignPopupMenuButton<String>(
        tooltip: '发布动态 / 投稿视频',
        padding: EdgeInsets.zero,
        onSelected: handleSelect,
        itemBuilder: (_) => items,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: colorScheme.secondaryContainer,
            shape: BoxShape.circle,
          ),
          child: DesignThemeIcon(
            role: AppIconRole.add,
            size: 18,
            color: colorScheme.onSecondaryContainer,
          ),
        ),
      ),
    );
  }

  Widget upPanelPart(ColorScheme colorScheme) {
    final isTop = upPanelPosition == .top;
    final needBg = upPanelPosition.index > 2;
    Widget panel = NotificationListener<ScrollNotification>(
      onNotification: (notification) {
        final shouldLoadMore =
            notification is ScrollEndNotification ||
            notification is ScrollUpdateNotification ||
            notification is OverscrollNotification;
        if (shouldLoadMore && notification.metrics.extentAfter < 260) {
          _dynamicsController.ensureLoadMoreUp();
        }
        return false;
      },
      child: Obx(
        () => _buildUpPanel(_dynamicsController.loadingState.value),
      ),
    );
    if (isTop) {
      panel = _TopUpDragExpandWrapper(
        onExpand: () => showAllFollowedUpSheet(context, _dynamicsController),
        child: Column(
          children: [
            Expanded(child: panel),
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => showAllFollowedUpSheet(context, _dynamicsController),
              child: SizedBox(
                height: 10,
                width: double.infinity,
                child: Center(
                  child: Container(
                    width: 28,
                    height: 3,
                    decoration: BoxDecoration(
                      color: colorScheme.outlineVariant.withValues(alpha: 0.75),
                      borderRadius: const BorderRadius.all(Radius.circular(2)),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      );
    }
    return Material(
      type: needBg ? .canvas : .transparency,
      color: needBg ? colorScheme.surface : null,
      child: SizedBox(
        width: isTop ? null : 64,
        height: isTop ? 86 : null,
        child: panel,
      ),
    );
  }

  Widget _buildUpPanel(LoadingState<FollowUpModel> upState) {
    final isTop = upPanelPosition == .top;
    return switch (upState) {
      Loading() => const SizedBox.shrink(),
      Success(:final response) => UpPanel(
        upData: response,
        dynamicsController: _dynamicsController,
        onExpandAll: isTop
            ? () => showAllFollowedUpSheet(context, _dynamicsController)
            : null,
      ),
      Error() => Center(
        child: DesignIconTile(
          icon: const DesignThemeIcon(role: AppIconRole.refresh, size: 20),
          onTap: _dynamicsController.onReload,
        ),
      ),
    };
  }

  bool get checkPage =>
      _mainController != null && _mainController.currentNav != .dynamics;

  @override
  bool onNotificationType1(UserScrollNotification notification) {
    if (checkPage) {
      return false;
    }
    return super.onNotificationType1(notification);
  }

  @override
  bool onNotificationType2(ScrollNotification notification) {
    if (checkPage) {
      return false;
    }
    return super.onNotificationType2(notification);
  }

  Widget _buildFilterBadgeButton() {
    return Obx(() {
      final count = _dynamicsController.filterCriteria.value.activeCount;
      final open = _dynamicsController.showFilterBar.value;
      return DesignIconTile(
        tooltip: '筛选与查找',
        filled: open || count > 0,
        onTap: _dynamicsController.toggleFilterBar,
        icon: Badge.count(
          count: count,
          isLabelVisible: count > 0,
          child: DesignThemeIcon.adapt(
            Icon(
              open ? Icons.filter_alt : Icons.filter_alt_outlined,
              size: 20,
            ),
            selected: open || count > 0,
          ),
        ),
      );
    });
  }

  Widget _buildQuickSettingsMenu(ColorScheme colorScheme) {
    return Obx(() {
      final isWaterfall = _dynamicsController.waterfallFlow.value;
      final isCompact = _dynamicsController.compactMode.value;
      final hideRepost = _dynamicsController.filterCriteria.value.hideRepost;
      return DesignIconMenuButton<String>(
        tooltip: '视图与高级选项',
        icon: const DesignThemeIcon(role: AppIconRole.tune, size: 20),
        onSelected: (value) {
          switch (value) {
            case 'immersive':
              final source = _dynamicsController.controller;
              if (source == null ||
                  source.dynamicsType != DynamicsTabType.video) {
                SmartDialog.showToast('请先切到投稿页');
                return;
              }
              final feed = SubmissionFeed(source);
              if (feed.items.isEmpty) {
                SmartDialog.showToast('当前筛选下没有可播放的投稿');
                return;
              }
              RouteScope.pushNamed(context, '/story', arguments: feed);
            case 'waterfall':
              _dynamicsController.toggleWaterfallFlow();
            case 'compact':
              _dynamicsController.toggleCompactMode();
            case 'hideRepost':
              _dynamicsController.toggleHideRepost();
            case 'allUps':
              showAllFollowedUpSheet(context, _dynamicsController);
            case 'advancedFilter':
              _showAdvancedFilterSheet(context, _dynamicsController);
          }
        },
        itemBuilder: (_) => [
          if (_dynamicsController.tabController.index ==
              DynamicsTabType.video.index)
            const PopupMenuItem(
              value: 'immersive',
              child: ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: Icon(Icons.swipe_vertical_rounded, size: 20),
                title: Text('沉浸播放投稿 · 上下滑动'),
              ),
            ),
          PopupMenuItem(
            value: 'waterfall',
            child: ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              leading: DesignThemeIcon.adapt(
                Icon(
                  isWaterfall
                      ? Icons.view_agenda_outlined
                      : Icons.grid_view_rounded,
                  size: 19,
                ),
              ),
              title: Text(isWaterfall ? '切换为单列布局' : '切换为双列瀑布流'),
            ),
          ),
          PopupMenuItem(
            value: 'compact',
            child: ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              leading: DesignThemeIcon.adapt(
                Icon(
                  isCompact
                      ? Icons.unfold_more_rounded
                      : Icons.compress_rounded,
                  size: 19,
                ),
              ),
              title: Text(isCompact ? '切换为舒适间距' : '切换为紧凑密度'),
            ),
          ),
          PopupMenuItem(
            value: 'hideRepost',
            child: ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              leading: DesignThemeIcon.adapt(
                Icon(
                  hideRepost
                      ? Icons.visibility_rounded
                      : Icons.visibility_off_outlined,
                  size: 19,
                ),
              ),
              title: Text(hideRepost ? '显示转发动态' : '仅看非转发内容'),
            ),
          ),
          const PopupMenuDivider(),
          PopupMenuItem(
            value: 'allUps',
            child: ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              leading: DesignThemeIcon.adapt(
                const Icon(Icons.people_alt_outlined, size: 19),
              ),
              title: const Text('展开全部关注 UP 主'),
            ),
          ),
          PopupMenuItem(
            value: 'advancedFilter',
            child: ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              leading: DesignThemeIcon.adapt(
                const Icon(Icons.manage_search_rounded, size: 19),
              ),
              title: const Text('高级筛选与搜索面板'),
            ),
          ),
        ],
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final colorScheme = ColorScheme.of(context);

    Widget? drawer;
    Widget? endDrawer;

    Widget? leading;
    Widget actions;

    Widget child = tabBarView(
      controller: _dynamicsController.tabController,
      children: DynamicsTabType.values
          .map(
            (e) => KeyedSubtree(
              key: ValueKey<String>('dyn_tab_${e.name}'),
              child: DynamicsTabPage(dynamicsType: e),
            ),
          )
          .toList(growable: false),
    );

    child = Column(
      children: [
        _DynamicFilterStrip(controller: _dynamicsController),
        Expanded(child: child),
      ],
    );

    switch (upPanelPosition) {
      case .top:
        child = Column(
          children: [
            upPanelPart(colorScheme),
            Expanded(child: child),
          ],
        );
        actions = Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _buildFilterBadgeButton(),
            _buildQuickSettingsMenu(colorScheme),
            _createDynamicBtn(colorScheme),
          ],
        );
      case .leftFixed:
        child = Row(
          children: [
            upPanelPart(colorScheme),
            Expanded(child: child),
          ],
        );
        actions = Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _buildFilterBadgeButton(),
            _buildQuickSettingsMenu(colorScheme),
            _createDynamicBtn(colorScheme),
          ],
        );
      case .rightFixed:
        child = Row(
          children: [
            Expanded(child: child),
            upPanelPart(colorScheme),
          ],
        );
        actions = Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _buildFilterBadgeButton(),
            _buildQuickSettingsMenu(colorScheme),
            _createDynamicBtn(colorScheme),
          ],
        );
      case .leftDrawer:
        drawer = upPanelPart(colorScheme);
        actions = Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _buildFilterBadgeButton(),
            _buildQuickSettingsMenu(colorScheme),
            _createDynamicBtn(colorScheme),
          ],
        );
        leading = const DrawerButton();
      case .rightDrawer:
        endDrawer = upPanelPart(colorScheme);
        leading = _createDynamicBtn(colorScheme, isRight: false);
        actions = Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _buildFilterBadgeButton(),
            _buildQuickSettingsMenu(colorScheme),
            const EndDrawerButton(),
          ],
        );
    }

    final tokens = AppDesign.of(context);
    return Scaffold(
      primary: false,
      resizeToAvoidBottomInset: false,
      backgroundColor: Colors.transparent,
      appBar: PreferredSize(
        preferredSize: Size.fromHeight(tokens.isFluent ? 46 : 50),
        child: DecoratedBox(
          decoration: tokens.isFluent
              ? BoxDecoration(
                  color: tokens.sidebarColor.withValues(alpha: 0.45),
                  border: Border(
                    bottom: BorderSide(color: tokens.hairlineColor),
                  ),
                )
              : const BoxDecoration(),
          child: Row(
            children: [
              ?leading,
              Expanded(
                child: DesignTabBar(
                  controller: _dynamicsController.tabController,
                  labels: DynamicsTabType.values
                      .map((e) => e.label)
                      .toList(growable: false),
                  onSameTabTap: (_) => _dynamicsController.animateToTop(),
                ),
              ),
              actions,
            ],
          ),
        ),
      ),
      drawer: drawer,
      endDrawer: endDrawer,
      body: onBuild(child),
    );
  }
}

class _TopUpDragExpandWrapper extends StatefulWidget {
  const _TopUpDragExpandWrapper({
    required this.onExpand,
    required this.child,
  });

  final VoidCallback onExpand;
  final Widget child;

  @override
  State<_TopUpDragExpandWrapper> createState() =>
      _TopUpDragExpandWrapperState();
}

class _TopUpDragExpandWrapperState extends State<_TopUpDragExpandWrapper> {
  double _dragDy = 0;
  bool _triggered = false;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onVerticalDragStart: (_) {
        _dragDy = 0;
        _triggered = false;
      },
      onVerticalDragUpdate: (details) {
        _dragDy += details.delta.dy;
        if (!_triggered && _dragDy > 34) {
          _triggered = true;
          widget.onExpand();
        }
      },
      onVerticalDragEnd: (details) {
        final vy = details.primaryVelocity ?? 0;
        if (!_triggered && (_dragDy > 24 || vy > 260)) {
          _triggered = true;
          widget.onExpand();
        }
      },
      child: widget.child,
    );
  }
}

class _DynamicFilterStrip extends StatefulWidget {
  const _DynamicFilterStrip({required this.controller});

  final DynamicsController controller;

  @override
  State<_DynamicFilterStrip> createState() => _DynamicFilterStripState();
}

class _DynamicFilterStripState extends State<_DynamicFilterStrip> {
  bool _searchExpanded = false;
  late final TextEditingController _searchCtr;

  @override
  void initState() {
    super.initState();
    _searchCtr = TextEditingController(
      text: widget.controller.filterCriteria.value.keyword,
    );
  }

  @override
  void dispose() {
    _searchCtr.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final tokens = AppDesign.of(context);

    Widget buildTag({
      required String label,
      IconData? icon,
      bool selected = false,
      VoidCallback? onTap,
      VoidCallback? onDelete,
    }) {
      if (tokens.isMaterial) {
        if (onDelete != null) {
          return InputChip(
            visualDensity: VisualDensity.compact,
            avatar: icon != null
                ? DesignThemeIcon.adapt(Icon(icon, size: 16))
                : null,
            label: Text(label),
            onDeleted: onDelete,
            selected: selected,
          );
        }
        return FilterChip(
          visualDensity: VisualDensity.compact,
          avatar: icon != null
              ? DesignThemeIcon.adapt(Icon(icon, size: 16))
              : null,
          label: Text(label),
          selected: selected,
          showCheckmark: onDelete == null && icon == null && selected,
          onSelected: onTap == null ? null : (_) => onTap(),
        );
      }

      final ShapeBorder shape = tokens.isFluent
          ? RoundedRectangleBorder(
              borderRadius: const BorderRadius.all(Radius.circular(4)),
              side: BorderSide(
                color: selected ? cs.primary : tokens.hairlineColor,
              ),
            )
          : const RoundedSuperellipseBorder(
              borderRadius: BorderRadius.all(Radius.circular(12)),
            );

      final Color bg = selected
          ? (tokens.isMiuix
                ? cs.primary.withValues(alpha: 0.14)
                : tokens.cardColor)
          : (tokens.isFluent ? tokens.cardColor : tokens.elevatedFillColor);

      final Color fg = selected
          ? (tokens.isFluent ? cs.primary : cs.primary)
          : cs.onSurface;

      return DesignInteractive(
        onTap: onTap ?? onDelete,
        enablePressScale: tokens.isMiuix,
        backgroundColor: bg,
        shape: shape,
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: tokens.isFluent ? 9 : 11,
            vertical: tokens.isFluent ? 5 : 6,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                DesignThemeIcon.adapt(
                  Icon(
                    icon,
                    size: 14.5,
                    color: selected ? cs.primary : cs.onSurfaceVariant,
                  ),
                  selected: selected,
                ),
                const SizedBox(width: 4),
              ],
              Text(
                label,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                  color: fg,
                ),
              ),
              if (onDelete != null) ...[
                const SizedBox(width: 4),
                DesignThemeIcon(role: AppIconRole.close, size: 13.5, color: fg),
              ],
            ],
          ),
        ),
      );
    }

    return Obx(() {
      final showBar = widget.controller.showFilterBar.value;
      final criteria = widget.controller.filterCriteria.value;
      final selectedUpMid = widget.controller.selectedUpMid.value;
      final selectedUpName = widget.controller.selectedUpName.value;
      final isVisible =
          showBar ||
          criteria.hasActiveFilters ||
          selectedUpMid != -1 ||
          _searchExpanded;

      return AnimatedSize(
        duration: AppMotion.shortDuration,
        curve: AppMotion.decelerateCurve,
        alignment: Alignment.topCenter,
        child: !isVisible
            ? const SizedBox(width: double.infinity, height: 0)
            : DecoratedBox(
                decoration: BoxDecoration(
                  color: tokens.isMaterial
                      ? cs.surfaceContainerLow.withValues(alpha: 0.55)
                      : (tokens.isFluent
                            ? tokens.sidebarColor.withValues(alpha: 0.5)
                            : tokens.canvasColor),
                  border: Border(
                    bottom: BorderSide(
                      color: tokens.isMaterial
                          ? cs.outlineVariant.withValues(alpha: 0.28)
                          : tokens.hairlineColor,
                      width: tokens.isMaterial ? 0.6 : 1.0,
                    ),
                  ),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (_searchExpanded || criteria.keyword.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(12, 8, 12, 2),
                        child: !tokens.isMaterial
                            ? DesignSearchBox(
                                controller: _searchCtr,
                                hintText: '搜索动态内容、标题、话题或 UP 主...',
                                onChanged: (v) =>
                                    widget.controller.updateFilter(
                                      criteria.copyWith(keyword: v),
                                    ),
                                onClear: () {
                                  _searchCtr.clear();
                                  widget.controller.updateFilter(
                                    criteria.copyWith(keyword: ''),
                                  );
                                },
                              )
                            : TextField(
                                controller: _searchCtr,
                                onChanged: (v) =>
                                    widget.controller.updateFilter(
                                      criteria.copyWith(keyword: v),
                                    ),
                                decoration: InputDecoration(
                                  hintText: '搜索动态内容、标题、话题或 UP 主...',
                                  prefixIcon: const DesignThemeIcon(
                                    role: AppIconRole.search,
                                    size: 18,
                                  ),
                                  suffixIcon: IconButton(
                                    tooltip: '收起或清空搜索',
                                    icon: DesignThemeIcon.adapt(
                                      Icon(
                                        _searchCtr.text.isNotEmpty
                                            ? Icons.clear_rounded
                                            : Icons.keyboard_arrow_up_rounded,
                                        size: 18,
                                      ),
                                    ),
                                    onPressed: () {
                                      if (_searchCtr.text.isNotEmpty) {
                                        _searchCtr.clear();
                                        widget.controller.updateFilter(
                                          criteria.copyWith(keyword: ''),
                                        );
                                      } else {
                                        setState(() => _searchExpanded = false);
                                      }
                                    },
                                  ),
                                  isDense: true,
                                  contentPadding: const EdgeInsets.symmetric(
                                    vertical: 8,
                                  ),
                                  filled: true,
                                  fillColor: cs.surface.withValues(alpha: 0.85),
                                  border: const OutlineInputBorder(
                                    borderRadius: BorderRadius.all(
                                      Radius.circular(12),
                                    ),
                                    borderSide: BorderSide.none,
                                  ),
                                ),
                              ),
                      ),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      child: Row(
                        children: [
                          if (selectedUpMid != -1)
                            Padding(
                              padding: const EdgeInsets.only(right: 6),
                              child: buildTag(
                                icon: Icons.person_outline_rounded,
                                label: selectedUpName.isNotEmpty
                                    ? selectedUpName
                                    : 'UP:$selectedUpMid',
                                selected: true,
                                onDelete: () =>
                                    widget.controller.onSelectUp(-1),
                              ),
                            ),
                          if (criteria.onlyUpMid != null)
                            Padding(
                              padding: const EdgeInsets.only(right: 6),
                              child: buildTag(
                                icon: Icons.filter_alt_rounded,
                                label:
                                    '仅看 ${criteria.onlyUpName?.isNotEmpty == true ? criteria.onlyUpName : criteria.onlyUpMid}',
                                selected: true,
                                onDelete: () => widget.controller.updateFilter(
                                  criteria.copyWith(clearOnlyUp: true),
                                ),
                              ),
                            ),
                          Padding(
                            padding: const EdgeInsets.only(right: 6),
                            child: buildTag(
                              icon: Icons.search_rounded,
                              label: '搜索',
                              selected: _searchExpanded,
                              onTap: () {
                                setState(
                                  () => _searchExpanded = !_searchExpanded,
                                );
                              },
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.only(right: 6),
                            child: buildTag(
                              label:
                                  criteria.mediaType ==
                                      DynamicFilterMediaType.all
                                  ? '全部类型'
                                  : criteria.mediaType.label,
                              selected:
                                  criteria.mediaType !=
                                  DynamicFilterMediaType.all,
                              onTap: () => _showAdvancedFilterSheet(
                                context,
                                widget.controller,
                              ),
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.only(right: 6),
                            child: buildTag(
                              label: '隐藏转发',
                              selected: criteria.hideRepost,
                              onTap: widget.controller.toggleHideRepost,
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.only(right: 6),
                            child: buildTag(
                              label: '屏蔽带货',
                              selected: criteria.hideGoods,
                              onTap: () => widget.controller.updateFilter(
                                criteria.copyWith(
                                  hideGoods: !criteria.hideGoods,
                                ),
                              ),
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.only(right: 6),
                            child: buildTag(
                              label:
                                  criteria.timeRange ==
                                      DynamicFilterTimeRange.all
                                  ? '时间范围'
                                  : criteria.timeRange.label,
                              selected:
                                  criteria.timeRange !=
                                  DynamicFilterTimeRange.all,
                              onTap: () {
                                const values = DynamicFilterTimeRange.values;
                                final nextIdx =
                                    (criteria.timeRange.index + 1) %
                                    values.length;
                                widget.controller.updateFilter(
                                  criteria.copyWith(timeRange: values[nextIdx]),
                                );
                              },
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.only(right: 6),
                            child: buildTag(
                              icon: Icons.tune_rounded,
                              label: '更多筛选',
                              onTap: () => _showAdvancedFilterSheet(
                                context,
                                widget.controller,
                              ),
                            ),
                          ),
                          if (criteria.hasActiveFilters)
                            buildTag(
                              icon: Icons.clear_all_rounded,
                              label: '重置',
                              onTap: () {
                                _searchCtr.clear();
                                widget.controller.resetFilters();
                              },
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
      );
    });
  }
}

Future<void> _showAdvancedFilterSheet(
  BuildContext context,
  DynamicsController controller,
) {
  return showDesignBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (ctx) => _AdvancedFilterSheet(controller: controller),
  );
}

class _AdvancedFilterSheet extends StatefulWidget {
  const _AdvancedFilterSheet({required this.controller});

  final DynamicsController controller;

  @override
  State<_AdvancedFilterSheet> createState() => _AdvancedFilterSheetState();
}

class _AdvancedFilterSheetState extends State<_AdvancedFilterSheet> {
  late DynamicFilterCriteria _draft;
  late final TextEditingController _kwController;

  @override
  void initState() {
    super.initState();
    _draft = widget.controller.filterCriteria.value;
    _kwController = TextEditingController(text: _draft.keyword);
  }

  @override
  void dispose() {
    _kwController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          16,
          12,
          16,
          16 + MediaQuery.viewPaddingOf(context).bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    '动态高级筛选器',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                TextButton(
                  onPressed: () {
                    _kwController.clear();
                    setState(() => _draft = _draft.reset());
                  },
                  child: const Text('重置全部'),
                ),
              ],
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _kwController,
              onChanged: (v) => _draft = _draft.copyWith(keyword: v),
              decoration: InputDecoration(
                hintText: '输入关键词（支持空格分隔多词与 UP 主名匹配）',
                prefixIcon: const DesignThemeIcon(role: AppIconRole.search),
                isDense: true,
                filled: true,
                fillColor: cs.surfaceContainerHighest.withValues(alpha: 0.45),
                border: const OutlineInputBorder(
                  borderRadius: BorderRadius.all(Radius.circular(14)),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
            const SizedBox(height: 16),
            Text(
              '内容类型',
              style: theme.textTheme.labelLarge?.copyWith(
                color: cs.primary,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: DynamicFilterMediaType.values.map((t) {
                return DesignChoiceChip(
                  label: Text(t.label),
                  selected: _draft.mediaType == t,
                  onSelected: (_) => setState(
                    () => _draft = _draft.copyWith(mediaType: t),
                  ),
                );
              }).toList(),
            ),
            const SizedBox(height: 16),
            Text(
              '发布时间范围',
              style: theme.textTheme.labelLarge?.copyWith(
                color: cs.primary,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: DynamicFilterTimeRange.values.map((r) {
                return DesignChoiceChip(
                  label: Text(r.label),
                  selected: _draft.timeRange == r,
                  onSelected: (_) => setState(
                    () => _draft = _draft.copyWith(timeRange: r),
                  ),
                );
              }).toList(),
            ),
            const SizedBox(height: 12),
            DesignSwitchListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: const Text('仅看原创动态（屏蔽所有转发）'),
              value: _draft.originalOnly,
              onChanged: (v) => setState(
                () => _draft = _draft.copyWith(
                  originalOnly: v,
                  hideRepost: v ? true : _draft.hideRepost,
                ),
              ),
            ),
            DesignSwitchListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: const Text('屏蔽商品 / 带货橱窗动态'),
              value: _draft.hideGoods,
              onChanged: (v) => setState(
                () => _draft = _draft.copyWith(hideGoods: v),
              ),
            ),
            if (_draft.onlyUpMid != null)
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: DesignThemeIcon.adapt(
                  const Icon(Icons.person_search_outlined),
                ),
                title: Text(
                  '限定仅看 UP 主：${_draft.onlyUpName ?? _draft.onlyUpMid}',
                ),
                trailing: TextButton(
                  onPressed: () => setState(
                    () => _draft = _draft.copyWith(clearOnlyUp: true),
                  ),
                  child: const Text('取消'),
                ),
              ),
            const SizedBox(height: 14),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: () {
                  widget.controller.updateFilter(
                    _draft.copyWith(keyword: _kwController.text),
                  );
                  Navigator.of(context).pop();
                },
                child: const Text('应用筛选'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
