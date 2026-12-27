import 'package:PiliPlus/common/assets.dart';
import 'package:PiliPlus/common/widgets/image/network_img_layer.dart';
import 'package:PiliPlus/common/widgets/motion_widgets.dart';
import 'package:PiliPlus/models/common/dynamic/up_panel_position.dart';
import 'package:PiliPlus/models/dynamics/up.dart';
import 'package:PiliPlus/pages/dynamics/controller.dart';
import 'package:PiliPlus/pages/live_follow/view.dart';
import 'package:PiliPlus/router/app_page.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/app_theme_icons.dart';
import 'package:PiliPlus/utils/design_style.dart';
import 'package:PiliPlus/utils/extension/num_ext.dart';
import 'package:PiliPlus/utils/feed_back.dart';
import 'package:PiliPlus/utils/motion_utils.dart';
import 'package:PiliPlus/utils/page_utils.dart';
import 'package:PiliPlus/utils/platform_utils.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

class UpPanel extends StatefulWidget {
  const UpPanel({
    super.key,
    required this.upData,
    required this.dynamicsController,
    this.onExpandAll,
  });

  final FollowUpModel upData;
  final DynamicsController dynamicsController;
  final VoidCallback? onExpandAll;

  @override
  State<UpPanel> createState() => _UpPanelState();
}

class _UpPanelState extends State<UpPanel> {
  late final controller = widget.dynamicsController;
  bool get isTop => controller.upPanelPosition == UpPanelPosition.top;

  void toFollowPage() => pushPage(const LiveFollowPage());

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final upData = widget.upData;
    final upList = upData.upList;
    final liveList = upData.liveUsers?.items;
    return CustomScrollView(
      scrollDirection: isTop ? .horizontal : .vertical,
      physics: const AlwaysScrollableScrollPhysics(),
      controller: controller.scrollController,
      slivers: [
        SliverToBoxAdapter(
          child: InkWell(
            onTap: () => setState(() {
              controller.showLiveUp = !controller.showLiveUp;
            }),
            onLongPress: toFollowPage,
            onSecondaryTap: PlatformUtils.isMobile ? null : toFollowPage,
            child: Container(
              alignment: .center,
              height: isTop ? 76 : 60,
              padding: isTop ? const .only(left: 12, right: 6) : null,
              child: Text.rich(
                textAlign: .center,
                style: TextStyle(
                  fontSize: 13,
                  color: theme.colorScheme.primary,
                ),
                TextSpan(
                  children: [
                    TextSpan(
                      text: 'Live(${upData.liveUsers?.count ?? 0})',
                    ),
                    if (!isTop) ...[
                      const TextSpan(text: '\n'),
                      WidgetSpan(
                        alignment: .middle,
                        child: AnimatedRotation(
                          turns: controller.showLiveUp ? 0.5 : 0.0,
                          duration: AppMotion.shortDuration,
                          curve: AppMotion.decelerateCurve,
                          child: DesignThemeIcon(
                            role: AppIconRole.chevronDown,
                            size: 14,
                            color: theme.colorScheme.primary,
                          ),
                        ),
                      ),
                    ] else
                      WidgetSpan(
                        alignment: .middle,
                        child: AnimatedRotation(
                          turns: controller.showLiveUp ? 0.5 : 0.0,
                          duration: AppMotion.shortDuration,
                          curve: AppMotion.decelerateCurve,
                          child: DesignThemeIcon(
                            role: AppIconRole.chevronLeft,
                            color: theme.colorScheme.primary,
                            size: 14,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
        if (controller.showLiveUp && liveList != null && liveList.isNotEmpty)
          SliverList.builder(
            itemCount: liveList.length,
            itemBuilder: (context, index) {
              return MotionFadeSlideItem(
                index: index,
                child: upItemBuild(theme, liveList[index]),
              );
            },
          ),
        SliverToBoxAdapter(
          child: upItemBuild(theme, UpItem(face: '', uname: '全部动态', mid: -1)),
        ),
        SliverToBoxAdapter(
          child: Obx(
            () => upItemBuild(
              theme,
              UpItem(
                uname: '我',
                face: controller.accountService.face.value,
                mid: Accounts.main.mid,
              ),
            ),
          ),
        ),
        if (upList != null && upList.isNotEmpty)
          SliverList.builder(
            itemCount: upList.length,
            itemBuilder: (context, index) {
              return upItemBuild(theme, upList[index]);
            },
          ),
        SliverToBoxAdapter(child: _buildFooter(theme)),
      ],
    );
  }

  Widget _buildFooter(ThemeData theme) {
    return Obx(() {
      final isLoading = controller.isLoadingMoreUp.value;
      final hasMore = controller.hasMoreFollowUp.value;
      final allLoaded = controller.allFollowingsLoaded.value;
      final error = controller.upLoadError.value;
      final count = widget.upData.upList?.length ?? 0;

      if (isTop) {
        return Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: const BorderRadius.all(Radius.circular(12)),
            onTap: () {
              feedBack();
              controller.ensureLoadMoreUp(forceAllFollowings: true);
              widget.onExpandAll?.call();
            },
            child: SizedBox(
              width: 62,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      color: theme.colorScheme.secondaryContainer.withValues(
                        alpha: 0.78,
                      ),
                      shape: BoxShape.circle,
                    ),
                    child: Center(
                      child: isLoading
                          ? SizedBox(
                              width: 17,
                              height: 17,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: theme.colorScheme.primary,
                              ),
                            )
                          : DesignThemeIcon(
                              role: hasMore
                                  ? AppIconRole.chevronDown
                                  : AppIconRole.grid,
                              size: 20,
                              color: theme.colorScheme.onSecondaryContainer,
                            ),
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    isLoading ? '加载中' : (hasMore ? '展开更多' : '全部($count)'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 10.5,
                      color: theme.colorScheme.primary,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      }

      return Padding(
        padding: const EdgeInsets.fromLTRB(4, 10, 4, 160),
        child: Center(
          child: isLoading
              ? const Padding(
                  padding: EdgeInsets.symmetric(vertical: 8),
                  child: SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                )
              : error.isNotEmpty
              ? InkWell(
                  onTap: () =>
                      controller.ensureLoadMoreUp(forceAllFollowings: true),
                  borderRadius: const BorderRadius.all(Radius.circular(10)),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 4,
                      vertical: 8,
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        DesignThemeIcon(
                          role: AppIconRole.refresh,
                          size: 18,
                          color: theme.colorScheme.error,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '重试',
                          style: TextStyle(
                            fontSize: 10,
                            color: theme.colorScheme.error,
                          ),
                        ),
                      ],
                    ),
                  ),
                )
              : !allLoaded
              ? InkWell(
                  onTap: () =>
                      controller.ensureLoadMoreUp(forceAllFollowings: true),
                  borderRadius: const BorderRadius.all(Radius.circular(10)),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 4,
                      vertical: 8,
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        DesignThemeIcon(
                          role: AppIconRole.chevronDown,
                          size: 20,
                          color: theme.colorScheme.primary,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '展开剩余',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 10,
                            color: theme.colorScheme.primary,
                          ),
                        ),
                      ],
                    ),
                  ),
                )
              : Text(
                  '共$count位',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 10,
                    color: theme.colorScheme.outline,
                  ),
                ),
        ),
      );
    });
  }

  void _onSelect(UpItem item) {
    item.hasUpdate = false;
    controller.onSelectUp(item.mid, name: item.uname);
    setState(() {});
  }

  Widget upItemBuild(ThemeData theme, UpItem item) {
    final currentMid = controller.currentMid;
    final isLive = item is LiveUserItem;
    final isCurrent = isLive || currentMid == item.mid || currentMid == -1;

    final isAll = item.mid == -1;
    void toMemberPage() => Get.toNamed('/member?mid=${item.mid}');

    Widget avatar;
    if (isAll) {
      avatar = DecoratedBox(
        decoration: const BoxDecoration(
          shape: .circle,
          color: Color(0xFF5CB67B),
        ),
        child: Image.asset(
          width: 38,
          height: 38,
          cacheWidth: 38.cacheSize(context),
          Assets.logo2,
          color: Colors.white,
        ),
      );
    } else {
      avatar = Padding(
        padding: const .symmetric(horizontal: 4),
        child: NetworkImgLayer(
          width: 38,
          height: 38,
          src: item.face,
          type: .avatar,
        ),
      );
      if (isLive) {
        avatar = Stack(
          clipBehavior: .none,
          children: [
            avatar,
            Positioned(
              top: isLive && !isTop ? -5 : 0,
              right: -6,
              child: Badge(
                label: const Text(' Live '),
                textColor: theme.colorScheme.onSecondaryContainer,
                backgroundColor: theme.colorScheme.secondaryContainer
                    .withValues(alpha: 0.75),
              ),
            ),
          ],
        );
      } else if (item.hasUpdate ?? false) {
        avatar = Stack(
          clipBehavior: .none,
          children: [
            avatar,
            Positioned(
              top: 0,
              right: 4,
              child: Badge(
                smallSize: 8,
                backgroundColor: theme.colorScheme.primary,
              ),
            ),
          ],
        );
      }
    }

    final isSelectedExact = !isLive && currentMid == item.mid && currentMid != -1;
    return SizedBox(
      height: 76,
      width: isTop ? 70 : null,
      child: AnimatedContainer(
        duration: AppMotion.navIndicatorDuration,
        curve: AppMotion.decelerateCurve,
        margin: isTop
            ? const EdgeInsets.symmetric(horizontal: 2, vertical: 3)
            : const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
        decoration: BoxDecoration(
          color: isSelectedExact
              ? theme.colorScheme.primary.withValues(alpha: 0.12)
              : Colors.transparent,
          borderRadius: const BorderRadius.all(Radius.circular(12)),
        ),
        child: Material(
          type: MaterialType.transparency,
          borderRadius: const BorderRadius.all(Radius.circular(12)),
          child: InkWell(
            borderRadius: const BorderRadius.all(Radius.circular(12)),
            onTap: () {
              feedBack();
              if (isLive) {
                PageUtils.toLiveRoom(item.roomId);
              } else {
                _onSelect(item);
              }
            },
            // onDoubleTap: isLive ? () => _onSelect(data) : null,
            onLongPress: !isAll ? toMemberPage : null,
            onSecondaryTap: !isAll && !PlatformUtils.isMobile
                ? toMemberPage
                : null,
            child: AnimatedOpacity(
              opacity: isCurrent ? 1 : 0.6,
              duration: AppMotion.shortDuration,
              child: Column(
                spacing: 4,
                mainAxisSize: .min,
                mainAxisAlignment: .center,
                children: [
                  AnimatedScale(
                    scale: isSelectedExact ? 1.07 : 1.0,
                    duration: AppMotion.shortDuration,
                    curve: AppMotion.decelerateCurve,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: isSelectedExact
                              ? theme.colorScheme.primary
                              : Colors.transparent,
                          width: isSelectedExact ? 1.8 : 0,
                        ),
                      ),
                      child: avatar,
                    ),
                  ),
                  Padding(
                    padding: const .symmetric(horizontal: 4),
                    child: Text(
                      isTop ? '${item.uname}\n' : item.uname!,
                      maxLines: 2,
                      textAlign: .center,
                      overflow: .ellipsis,
                      style: TextStyle(
                        fontWeight: isSelectedExact
                            ? FontWeight.w700
                            : FontWeight.w400,
                        color: currentMid == item.mid
                            ? theme.colorScheme.primary
                            : theme.colorScheme.outline,
                        height: 1.1,
                        fontSize: 12.5,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 展示所有已关注 UP 主的可搜索宫格弹窗（支持移动端下滑 top 关注条或点击“展开更多”唤醒，并自动加载剩余关注）
Future<void> showAllFollowedUpSheet(
  BuildContext context,
  DynamicsController controller,
) {
  controller.ensureLoadMoreUp(forceAllFollowings: true);
  return showDesignBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    wrapInDesignSheet: false,
    builder: (_) => _AllFollowedUpSheet(controller: controller),
  );
}

class _AllFollowedUpSheet extends StatefulWidget {
  const _AllFollowedUpSheet({required this.controller});

  final DynamicsController controller;

  @override
  State<_AllFollowedUpSheet> createState() => _AllFollowedUpSheetState();
}

class _AllFollowedUpSheetState extends State<_AllFollowedUpSheet> {
  final TextEditingController _searchController = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.72,
      minChildSize: 0.45,
      maxChildSize: 0.94,
      builder: (context, scrollController) {
        return Column(
          children: [
            const SizedBox(height: 8),
            Container(
              width: 36,
              height: 4,
              decoration: BoxDecoration(
                color: cs.outlineVariant,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 8, 6),
              child: Row(
                children: [
                  Expanded(
                    child: Obx(() {
                      final total =
                          widget.controller.loadingState.value.dataOrNull?.upList
                              ?.length ??
                          0;
                      final loading = widget.controller.isLoadingMoreUp.value;
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '全部关注 UP 主 ($total)',
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          Text(
                            loading
                                ? '正在加载剩余关注列表...'
                                : '点按查看单人动态，长按进入个人空间',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: cs.outline,
                            ),
                          ),
                        ],
                      );
                    }),
                  ),
                  Obx(
                    () => widget.controller.hasMoreFollowUp.value
                        ? TextButton.icon(
                            onPressed: widget.controller.isLoadingMoreUp.value
                                ? null
                                : () => widget.controller.ensureLoadMoreUp(
                                    forceAllFollowings: true,
                                  ),
                            icon: const DesignThemeIcon(
                              role: AppIconRole.download,
                              size: 18,
                            ),
                            label: const Text('加载剩余'),
                          )
                        : const SizedBox.shrink(),
                  ),
                  IconButton(
                    tooltip: '关闭',
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const DesignThemeIcon(role: AppIconRole.close),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 2, 16, 8),
              child: TextField(
                controller: _searchController,
                onChanged: (v) => setState(() => _query = v.trim().toLowerCase()),
                decoration: InputDecoration(
                  hintText: '搜索已关注 UP 主昵称...',
                  prefixIcon: const DesignThemeIcon(
                    role: AppIconRole.search,
                    size: 20,
                  ),
                  suffixIcon: _query.isNotEmpty
                      ? IconButton(
                          icon: const DesignThemeIcon(
                            role: AppIconRole.close,
                            size: 18,
                          ),
                          onPressed: () {
                            _searchController.clear();
                            setState(() => _query = '');
                          },
                        )
                      : null,
                  isDense: true,
                  filled: true,
                  fillColor: cs.surfaceContainerHighest.withValues(alpha: 0.45),
                  border: const OutlineInputBorder(
                    borderRadius: BorderRadius.all(Radius.circular(14)),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
            ),
            Expanded(
              child: Obx(() {
                final upData = widget.controller.loadingState.value.dataOrNull;
                final isLoadingMore = widget.controller.isLoadingMoreUp.value;
                final hasMore = widget.controller.hasMoreFollowUp.value;
                final error = widget.controller.upLoadError.value;
                final selectedMid = widget.controller.selectedUpMid.value;

                final rawLive = upData?.liveUsers?.items ?? const <LiveUserItem>[];
                final rawUps = upData?.upList ?? const <UpItem>[];

                final filteredLive = _query.isEmpty
                    ? rawLive
                    : rawLive
                          .where(
                            (e) =>
                                (e.uname ?? '').toLowerCase().contains(_query),
                          )
                          .toList();
                final filteredUps = _query.isEmpty
                    ? rawUps
                    : rawUps
                          .where(
                            (e) =>
                                (e.uname ?? '').toLowerCase().contains(_query),
                          )
                          .toList();

                final items = <UpItem>[
                  if (_query.isEmpty)
                    UpItem(face: '', uname: '全部动态', mid: -1),
                  if (_query.isEmpty && Accounts.main.mid != 0)
                    UpItem(
                      uname: '我',
                      face: widget.controller.accountService.face.value,
                      mid: Accounts.main.mid,
                    ),
                  ...filteredUps,
                ];

                return NotificationListener<ScrollNotification>(
                  onNotification: (notification) {
                    final shouldLoad =
                        notification is ScrollUpdateNotification ||
                        notification is ScrollEndNotification ||
                        notification is OverscrollNotification;
                    if (shouldLoad &&
                        notification.metrics.extentAfter < 220) {
                      widget.controller.ensureLoadMoreUp(
                        forceAllFollowings: true,
                      );
                    }
                    return false;
                  },
                  child: CustomScrollView(
                    controller: scrollController,
                    slivers: [
                      if (filteredLive.isNotEmpty) ...[
                        SliverToBoxAdapter(
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(16, 4, 16, 6),
                            child: Text(
                              '正在直播 (${filteredLive.length})',
                              style: theme.textTheme.labelMedium?.copyWith(
                                color: cs.primary,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ),
                        SliverToBoxAdapter(
                          child: SizedBox(
                            height: 80,
                            child: ListView.separated(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                              ),
                              scrollDirection: Axis.horizontal,
                              itemCount: filteredLive.length,
                              separatorBuilder: (_, _) =>
                                  const SizedBox(width: 10),
                              itemBuilder: (context, idx) {
                                final live = filteredLive[idx];
                                return InkWell(
                                  borderRadius: BorderRadius.circular(12),
                                  onTap: () {
                                    Navigator.of(context).pop();
                                    PageUtils.toLiveRoom(live.roomId);
                                  },
                                  child: SizedBox(
                                    width: 64,
                                    child: Column(
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      children: [
                                        Stack(
                                          clipBehavior: Clip.none,
                                          children: [
                                            NetworkImgLayer(
                                              width: 42,
                                              height: 42,
                                              src: live.face,
                                              type: .avatar,
                                            ),
                                            Positioned(
                                              right: -4,
                                              top: -2,
                                              child: Badge(
                                                label: const Text('Live'),
                                                backgroundColor:
                                                    cs.primaryContainer,
                                                textColor:
                                                    cs.onPrimaryContainer,
                                              ),
                                            ),
                                          ],
                                        ),
                                        const SizedBox(height: 4),
                                        Text(
                                          live.uname ?? '',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(fontSize: 11),
                                        ),
                                      ],
                                    ),
                                  ),
                                );
                              },
                            ),
                          ),
                        ),
                      ],
                      if (items.isEmpty)
                        SliverFillRemaining(
                          hasScrollBody: false,
                          child: Center(
                            child: Text(
                              '未找到匹配的已关注 UP 主',
                              style: TextStyle(color: cs.outline),
                            ),
                          ),
                        )
                      else
                        SliverPadding(
                          padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
                          sliver: SliverGrid(
                            gridDelegate:
                                const SliverGridDelegateWithMaxCrossAxisExtent(
                                  maxCrossAxisExtent: 88,
                                  mainAxisSpacing: 10,
                                  crossAxisSpacing: 6,
                                  mainAxisExtent: 86,
                                ),
                            delegate: SliverChildBuilderDelegate(
                              (context, index) {
                                final item = items[index];
                                final isAll = item.mid == -1;
                                final isSelected =
                                    selectedMid == item.mid ||
                                    (selectedMid == -1 && isAll);
                                return InkWell(
                                  borderRadius: BorderRadius.circular(12),
                                  onTap: () {
                                    feedBack();
                                    item.hasUpdate = false;
                                    widget.controller.onSelectUp(
                                      item.mid,
                                      name: item.uname,
                                    );
                                    Navigator.of(context).pop();
                                  },
                                  onLongPress: !isAll
                                      ? () {
                                          Navigator.of(context).pop();
                                          Get.toNamed('/member?mid=${item.mid}');
                                        }
                                      : null,
                                  child: DecoratedBox(
                                    decoration: BoxDecoration(
                                      color: isSelected
                                          ? cs.primaryContainer.withValues(
                                              alpha: 0.42,
                                            )
                                          : null,
                                      borderRadius: BorderRadius.circular(12),
                                      border: isSelected
                                          ? Border.all(
                                              color: cs.primary.withValues(
                                                alpha: 0.6,
                                              ),
                                            )
                                          : null,
                                    ),
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 4,
                                        vertical: 6,
                                      ),
                                      child: Column(
                                        mainAxisAlignment:
                                            MainAxisAlignment.center,
                                        children: [
                                          Stack(
                                            clipBehavior: Clip.none,
                                            children: [
                                              if (isAll)
                                                DecoratedBox(
                                                  decoration:
                                                      const BoxDecoration(
                                                        shape: BoxShape.circle,
                                                        color: Color(
                                                          0xFF5CB67B,
                                                        ),
                                                      ),
                                                  child: Image.asset(
                                                    width: 40,
                                                    height: 40,
                                                    Assets.logo2,
                                                    color: Colors.white,
                                                  ),
                                                )
                                              else
                                                NetworkImgLayer(
                                                  width: 40,
                                                  height: 40,
                                                  src: item.face,
                                                  type: .avatar,
                                                ),
                                              if (!isAll &&
                                                  (item.hasUpdate ?? false))
                                                Positioned(
                                                  top: 0,
                                                  right: 0,
                                                  child: Badge(
                                                    smallSize: 8,
                                                    backgroundColor: cs.primary,
                                                  ),
                                                ),
                                            ],
                                          ),
                                          const SizedBox(height: 5),
                                          Text(
                                            item.uname ?? '',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            textAlign: TextAlign.center,
                                            style: TextStyle(
                                              fontSize: 12,
                                              fontWeight: isSelected
                                                  ? FontWeight.w600
                                                  : FontWeight.normal,
                                              color: isSelected
                                                  ? cs.primary
                                                  : cs.onSurface,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                );
                              },
                              childCount: items.length,
                            ),
                          ),
                        ),
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: EdgeInsets.fromLTRB(
                            16,
                            6,
                            16,
                            16 + MediaQuery.viewPaddingOf(context).bottom,
                          ),
                          child: Center(
                            child: isLoadingMore
                                ? const Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      SizedBox(
                                        width: 16,
                                        height: 16,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                        ),
                                      ),
                                      SizedBox(width: 8),
                                      Text('正在加载剩余关注...'),
                                    ],
                                  )
                                : error.isNotEmpty
                                ? OutlinedButton.icon(
                                    onPressed: () => widget.controller
                                        .ensureLoadMoreUp(
                                          forceAllFollowings: true,
                                        ),
                                    icon: const DesignThemeIcon(
                                      role: AppIconRole.refresh,
                                    ),
                                    label: Text('加载失败 ($error)，点击重试'),
                                  )
                                : hasMore
                                ? OutlinedButton.icon(
                                    onPressed: () => widget.controller
                                        .ensureLoadMoreUp(
                                          forceAllFollowings: true,
                                        ),
                                    icon: const DesignThemeIcon(
                                      role: AppIconRole.chevronDown,
                                    ),
                                    label: const Text('展开并加载剩余关注 UP 主'),
                                  )
                                : Text(
                                    '已全部显示 ${rawUps.length} 位关注 UP 主',
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      color: cs.outline,
                                    ),
                                  ),
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              }),
            ),
          ],
        );
      },
    );
  }
}
