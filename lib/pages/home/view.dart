import 'package:PiliPlus/common/style.dart';
import 'package:PiliPlus/common/widgets/custom_height_widget.dart';
import 'package:PiliPlus/common/widgets/image/network_img_layer.dart';
import 'package:PiliPlus/common/widgets/multitask/multitask_overlay.dart';
import 'package:PiliPlus/common/widgets/scroll_physics.dart' show tabBarView;
import 'package:PiliPlus/models/common/nav_bar_config.dart';
import 'package:PiliPlus/pages/common/common_page.dart';
import 'package:PiliPlus/pages/home/controller.dart';
import 'package:PiliPlus/pages/main/controller.dart';
import 'package:PiliPlus/pages/mine/controller.dart';
import 'package:PiliPlus/utils/app_theme_icons.dart';
import 'package:PiliPlus/utils/design_style.dart';
import 'package:PiliPlus/utils/extension/get_ext.dart';
import 'package:PiliPlus/utils/motion_utils.dart';
import 'package:PiliPlus/utils/platform_utils.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends CommonPageState<HomePage>
    with AutomaticKeepAliveClientMixin {
  late ColorScheme _colorScheme;
  final _homeController = Get.putOrFind(HomeController.new);
  final _mainController = Get.find<MainController>();

  @override
  bool get needsCorrection => _homeController.hideTopBar;

  @override
  bool get wantKeepAlive => true;

  bool get _isInactiveTab =>
      _mainController.currentNav != NavigationBarType.home;

  @override
  bool onNotificationType1(UserScrollNotification notification) {
    if (_isInactiveTab) return false;
    return super.onNotificationType1(notification);
  }

  @override
  bool onNotificationType2(ScrollNotification notification) {
    if (_isInactiveTab) return false;
    return super.onNotificationType2(notification);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _colorScheme = ColorScheme.of(context);
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    Widget tabBar;
    final tokens = AppDesign.of(context);
    if (_homeController.tabs.length > 1) {
      final isCompactMobile = MediaQuery.sizeOf(context).width < 500;
      final Widget shortVideoBtn = isCompactMobile
          ? DesignIconTile(
              tooltip: '短视频',
              onTap: () => Get.toNamed('/story'),
              icon: const Icon(Icons.smart_display_outlined, size: 19),
            )
          : (tokens.isMaterial
                ? Padding(
                    padding: const EdgeInsets.only(right: 4),
                    child: ActionChip(
                      avatar: const DesignThemeIcon(
                        role: AppIconRole.shortVideo,
                        size: 15,
                      ),
                      label: const Text('短视频', style: TextStyle(fontSize: 12)),
                      visualDensity: VisualDensity.compact,
                      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      onPressed: () => Get.toNamed('/story'),
                    ),
                  )
                : Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: DesignInteractive(
                      onTap: () => Get.toNamed('/story'),
                      shape: tokens.isFluent
                          ? RoundedRectangleBorder(
                              borderRadius: const BorderRadius.all(
                                Radius.circular(4),
                              ),
                              side: BorderSide(color: tokens.hairlineColor),
                            )
                          : const RoundedSuperellipseBorder(
                              borderRadius: BorderRadius.all(
                                Radius.circular(12),
                              ),
                            ),
                      backgroundColor: tokens.isFluent
                          ? tokens.cardColor
                          : tokens.elevatedFillColor,
                      child: Padding(
                        padding: EdgeInsets.symmetric(
                          horizontal: tokens.isFluent ? 10 : 12,
                          vertical: tokens.isFluent ? 5 : 6,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            DesignThemeIcon(
                              role: AppIconRole.shortVideo,
                              size: 15,
                              color: tokens.isMiuix
                                  ? _colorScheme.primary
                                  : _colorScheme.onSurface,
                            ),
                            const SizedBox(width: 5),
                            Text(
                              '短视频',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: _colorScheme.onSurface,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ));
      tabBar = Container(
        height: tokens.isFluent ? 46 : 48,
        width: double.infinity,
        padding: EdgeInsets.only(top: tokens.isMiuix ? 4 : 2),
        decoration: tokens.isFluent
            ? BoxDecoration(
                color: tokens.sidebarColor.withValues(alpha: 0.45),
                border: Border(
                  bottom: BorderSide(color: tokens.hairlineColor),
                ),
              )
            : null,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(
              child: DesignTabBar(
                controller: _homeController.tabController,
                labels: _homeController.tabs
                    .map((e) => e.label)
                    .toList(growable: false),
                centerWhenMaterialDesktop:
                    !isCompactMobile && tokens.isMaterial,
                padding: EdgeInsets.symmetric(
                  horizontal: isCompactMobile || tokens.isFluent ? 8 : 6,
                ),
                onSameTabTap: (_) => _homeController.animateToTop(),
              ),
            ),
            shortVideoBtn,
            const MultitaskAppBarAction(
              title: '首页推荐',
              subtitle: '多任务停靠与小窗',
            ),
            DesignIconMenuButton<String>(
              tooltip: '快速创作与服务',
              icon: const Icon(Icons.add_circle_outline_rounded, size: 20),
              onSelected: Get.toNamed,
              itemBuilder: (_) => const [
                PopupMenuItem(
                  value: '/publishVideo',
                  child: ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: DesignThemeIcon(
                      role: AppIconRole.publish,
                      size: 20,
                    ),
                    title: Text('投稿发布视频'),
                  ),
                ),
                PopupMenuItem(
                  value: '/creator',
                  child: ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: DesignThemeIcon(
                      role: AppIconRole.creator,
                      size: 20,
                    ),
                    title: Text('创作中心'),
                  ),
                ),
                PopupMenuItem(
                  value: '/workshop',
                  child: ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: DesignThemeIcon(
                      role: AppIconRole.workshop,
                      size: 20,
                    ),
                    title: Text('工坊集市'),
                  ),
                ),
                PopupMenuItem(
                  value: '/mall',
                  child: ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: DesignThemeIcon(role: AppIconRole.mall, size: 20),
                    title: Text('会员购 · 小店'),
                  ),
                ),
                PopupMenuItem(
                  value: '/fileManager',
                  child: ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: DesignThemeIcon(
                      role: AppIconRole.folder,
                      size: 20,
                    ),
                    title: Text('文件管家'),
                  ),
                ),
                PopupMenuItem(
                  value: '/aiAgent',
                  child: ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: DesignThemeIcon(
                      role: AppIconRole.aiAgent,
                      size: 20,
                    ),
                    title: Text('AI 智能体工作台'),
                  ),
                ),
              ],
            ),
            if (_mainController.useSideBar ||
                (!PlatformUtils.isDesktop && !MediaQuery.isPortraitOf(context)))
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: DesignIconTile(
                  tooltip: 'AI 助手',
                  onTap: () => Get.toNamed('/aiAgent'),
                  icon: const Icon(Icons.auto_awesome_outlined, size: 19),
                ),
              ),
          ],
        ),
      );
      if (_homeController.hideTopBar &&
          _mainController.barHideType == .instant) {
        tabBar = Material(
          color: _colorScheme.surface,
          child: tabBar,
        );
      }
    } else {
      tabBar = const SizedBox(height: 6);
    }
    return Column(
      children: [
        if (!_mainController.useSideBar &&
            (PlatformUtils.isDesktop || MediaQuery.isPortraitOf(context)))
          customAppBar(),
        tabBar,
        Expanded(
          child: onBuild(
            tabBarView(
              controller: _homeController.tabController,
              children: _homeController.tabs
                  .map(
                    (e) => KeyedSubtree(
                      key: ValueKey<String>('home_tab_${e.name}'),
                      child: e.page,
                    ),
                  )
                  .toList(growable: false),
            ),
          ),
        ),
      ],
    );
  }

  Widget customAppBar() {
    const padding = EdgeInsets.fromLTRB(14, 6, 14, 0);
    final child = Row(
      children: [
        userAvatar(colorScheme: _colorScheme, mainController: _mainController),
        const SizedBox(width: 10),
        searchBar(),
        const SizedBox(width: 4),
        DesignIconTile(
          tooltip: 'AI Agent 控制台',
          onTap: () => Get.toNamed('/aiAgent'),
          icon: const Icon(Icons.auto_awesome_outlined, size: 20),
        ),
        msgBadge(_mainController),
      ],
    );
    final barContent = RepaintBoundary(
      child: Padding(padding: padding, child: child),
    );
    if (_homeController.hideTopBar) {
      if (_mainController.barOffset case final barOffset?) {
        return Obx(
          () {
            final offset = barOffset.value;
            return CustomHeightWidget(
              offset: Offset(0, -offset),
              height: Style.topBarHeight - offset,
              child: barContent,
            );
          },
        );
      }
      if (_homeController.showTopBar case final showTopBar?) {
        return Obx(() {
          final showSearchBar = showTopBar.value;
          return AnimatedContainer(
            clipBehavior: Clip.hardEdge,
            curve: AppMotion.decelerateCurve,
            duration: AppMotion.mediumDuration,
            height: showSearchBar ? Style.topBarHeight : 0,
            child: OverflowBox(
              minHeight: Style.topBarHeight,
              maxHeight: Style.topBarHeight,
              alignment: Alignment.topCenter,
              child: AnimatedOpacity(
                opacity: showSearchBar ? 1 : 0,
                duration: AppMotion.shortDuration,
                curve: showSearchBar
                    ? Curves.easeOut
                    : AppMotion.accelerateCurve,
                child: barContent,
              ),
            ),
          );
        });
      }
    }
    return SizedBox(
      height: Style.topBarHeight,
      child: barContent,
    );
  }

  Widget searchBar() {
    final tokens = AppDesign.of(context);
    if (!tokens.isMaterial) {
      return Expanded(
        child: Obx(
          () => DesignSearchBox(
            hintText: _homeController.defaultSearch.value,
            onTap: () => Get.toNamed(
              '/search',
              parameters: _homeController.enableSearchWord
                  ? {'hintText': _homeController.defaultSearch.value}
                  : null,
            ),
          ),
        ),
      );
    }
    const double r = 25.0;
    const borderRadius = BorderRadius.all(Radius.circular(r));
    return Expanded(
      child: SizedBox(
        height: 44,
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: borderRadius,
            color: _colorScheme.onSecondaryContainer.withValues(alpha: 0.05),
          ),
          child: Material(
            type: MaterialType.transparency,
            borderRadius: borderRadius,
            child: InkWell(
              borderRadius: borderRadius,
              splashColor: _colorScheme.primaryContainer.withValues(
                alpha: 0.3,
              ),
              onTap: () => Get.toNamed(
                '/search',
                parameters: _homeController.enableSearchWord
                    ? {'hintText': _homeController.defaultSearch.value}
                    : null,
              ),
              child: Center(
                child: Row(
                  children: [
                    const SizedBox(width: 14),
                    Icon(
                      Icons.search_outlined,
                      size: 22,
                      color: _colorScheme.onSecondaryContainer,
                      semanticLabel: '搜索',
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Obx(
                        () => Text(
                          _homeController.defaultSearch.value,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: _colorScheme.outline),
                        ),
                      ),
                    ),
                    const SizedBox(width: 5),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

Widget userAvatar({
  required ColorScheme colorScheme,
  required MainController mainController,
}) {
  void openMenu(BuildContext ctx) {
    final shell = Scaffold.maybeOf(ctx);
    if (shell != null && shell.hasDrawer) {
      shell.openDrawer();
    } else {
      mainController.toMinePage();
    }
  }

  return Semantics(
    label: '个人中心与快捷入口',
    child: Obx(
      () {
        if (mainController.accountService.isLogin.value) {
          return Stack(
            clipBehavior: .none,
            children: [
              NetworkImgLayer(
                type: .avatar,
                width: 34,
                height: 34,
                src: mainController.accountService.face.value,
              ),
              Positioned.fill(
                child: Builder(
                  builder: (ctx) {
                    final tokens = AppDesign.of(ctx);
                    if (tokens.isMaterial) {
                      return Material(
                        type: .transparency,
                        child: InkWell(
                          onTap: () => openMenu(ctx),
                          splashColor: colorScheme.primaryContainer.withValues(
                            alpha: 0.3,
                          ),
                          customBorder: const CircleBorder(),
                        ),
                      );
                    }
                    return DesignInteractive(
                      shape: const CircleBorder(),
                      enablePressScale: tokens.isMiuix,
                      onTap: () => openMenu(ctx),
                      child: const SizedBox.expand(),
                    );
                  },
                ),
              ),
              Positioned(
                right: -4,
                bottom: -4,
                child: Obx(
                  () => MineController.anonymity.value
                      ? IgnorePointer(
                          child: Container(
                            padding: const .all(2),
                            decoration: BoxDecoration(
                              shape: .circle,
                              color: colorScheme.secondaryContainer,
                            ),
                            child: DesignThemeIcon(
                              role: AppIconRole.incognito,
                              size: 14,
                              color: colorScheme.onSecondaryContainer,
                            ),
                          ),
                        )
                      : const SizedBox.shrink(),
                ),
              ),
            ],
          );
        }
        return Builder(
          builder: (ctx) {
            final tokens = AppDesign.of(ctx);
            if (!tokens.isMaterial) {
              return Tooltip(
                message: '个人中心与快捷入口',
                child: DesignInteractive(
                  backgroundColor: tokens.isFluent
                      ? tokens.cardColor
                      : tokens.elevatedFillColor,
                  shape: tokens.isFluent
                      ? RoundedRectangleBorder(
                          borderRadius: const BorderRadius.all(
                            Radius.circular(6),
                          ),
                          side: BorderSide(color: tokens.hairlineColor),
                        )
                      : const RoundedSuperellipseBorder(
                          borderRadius: BorderRadius.all(Radius.circular(14)),
                        ),
                  enablePressScale: tokens.isMiuix,
                  onTap: () => openMenu(ctx),
                  child: SizedBox(
                    width: 36,
                    height: 36,
                    child: DesignThemeIcon(
                      role: AppIconRole.mine,
                      size: 21,
                      color: colorScheme.primary,
                    ),
                  ),
                ),
              );
            }
            return SizedBox(
              width: 38,
              height: 38,
              child: IconButton(
                tooltip: '个人中心与快捷入口',
                style: IconButton.styleFrom(
                  padding: .zero,
                  backgroundColor: colorScheme.onInverseSurface,
                ),
                onPressed: () => openMenu(ctx),
                icon: DesignThemeIcon(
                  role: AppIconRole.mine,
                  size: 22,
                  color: colorScheme.primary,
                ),
              ),
            );
          },
        );
      },
    ),
  );
}

Widget msgBadge(MainController mainController) {
  return Obx(
    () {
      if (mainController.accountService.isLogin.value) {
        final count = mainController.msgUnReadCount.value;
        final isNumBadge = mainController.msgBadgeMode == .number;
        return DesignIconTile(
          tooltip: '消息',
          onTap: () {
            mainController
              ..clearUnreadMsg()
              ..lastCheckUnreadAt = DateTime.now().millisecondsSinceEpoch;
            Get.toNamed('/whisper');
          },
          icon: Badge(
            isLabelVisible:
                mainController.msgBadgeMode != .hidden && count != null,
            alignment: isNumBadge
                ? const Alignment(0.65, -0.85)
                : const Alignment(1.0, -0.85),
            label: isNumBadge && count != null ? Text(count) : null,
            child: const DesignThemeIcon(
              role: AppIconRole.notifications,
              size: 21,
            ),
          ),
        );
      }
      return const SizedBox.shrink();
    },
  );
}
