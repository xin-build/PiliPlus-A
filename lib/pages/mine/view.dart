import 'dart:async';

import 'package:PiliPlus/common/assets.dart';
import 'package:PiliPlus/common/widgets/flutter/list_tile.dart';
import 'package:PiliPlus/common/widgets/flutter/refresh_indicator.dart';
import 'package:PiliPlus/common/widgets/image/network_img_layer.dart';
import 'package:PiliPlus/common/widgets/player_bar.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/models/common/mine_tab_type.dart';
import 'package:PiliPlus/models/common/nav_bar_config.dart';
import 'package:PiliPlus/models/common/theme/theme_type.dart';
import 'package:PiliPlus/pages/common/common_page.dart';
import 'package:PiliPlus/pages/home/view.dart';
import 'package:PiliPlus/pages/login/controller.dart';
import 'package:PiliPlus/pages/main/controller.dart';
import 'package:PiliPlus/pages/mine/controller.dart';
import 'package:PiliPlus/pages/mine/widgets/fav_item.dart';
import 'package:PiliPlus/pages/mine/widgets/history_item.dart';
import 'package:PiliPlus/pages/mine/widgets/later_item.dart';
import 'package:PiliPlus/pages/mine/widgets/sub_item.dart';
import 'package:PiliPlus/utils/app_theme_icons.dart';
import 'package:PiliPlus/utils/bili_utils.dart';
import 'package:PiliPlus/utils/design_style.dart';
import 'package:PiliPlus/utils/extension/get_ext.dart';
import 'package:PiliPlus/utils/extension/num_ext.dart';
import 'package:PiliPlus/utils/extension/theme_ext.dart';
import 'package:PiliPlus/utils/platform_utils.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:flutter_svg/svg.dart';
import 'package:get/get.dart';
import 'package:material_design_icons_flutter/material_design_icons_flutter.dart';
import 'package:material_ui/material_ui.dart' hide ListTile;

class MinePage extends StatefulWidget {
  const MinePage({super.key, this.showBackBtn = false});

  final bool showBackBtn;

  @override
  State<MinePage> createState() => _MediaPageState();
}

class _MediaPageState extends CommonPageState<MinePage>
    with AutomaticKeepAliveClientMixin {
  final MineController controller = Get.putOrFind(MineController.new);
  late final MainController _mainController = Get.find<MainController>();
  late ThemeData theme;

  @override
  bool get wantKeepAlive => true;

  bool get checkPage =>
      !widget.showBackBtn &&
      _mainController.currentNav != NavigationBarType.mine;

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

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    theme = Theme.of(context);
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final secondary = theme.colorScheme.secondary;
    return Column(
      children: [
        Padding(
          padding: const .symmetric(vertical: 10),
          child: _buildHeaderActions,
        ),
        Expanded(
          child: Material(
            type: .transparency,
            child: refreshIndicator(
              onRefresh: controller.onRefresh,
              child: onBuild(
                ListView(
                  padding: const .only(bottom: 150),
                  physics: const AlwaysScrollableScrollPhysics(),
                  children: [
                    _buildUserInfo(theme, secondary),
                    _buildActions(secondary),
                    for (final tab in controller.mineTabs)
                      switch (tab) {
                        .favorite => Obx(_buildFav),
                        .history => Obx(_buildHistory),
                        .later => Obx(_buildLater),
                        .sub => Obx(_buildSub),
                      },
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildActions(Color primary) {
    final tokens = AppDesign.of(context);
    final row = Row(
      mainAxisAlignment: .spaceEvenly,
      children: controller.list
          .map(
            (e) => Flexible(
              child: DesignInteractive(
                onTap: e.onTap,
                borderRadius: BorderRadius.all(
                  Radius.circular(tokens.controlRadius),
                ),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 80),
                  child: AspectRatio(
                    aspectRatio: 1,
                    child: Column(
                      spacing: 6,
                      mainAxisSize: .min,
                      mainAxisAlignment: .center,
                      children: [
                        DesignThemeIcon(icon: e.icon, color: primary),
                        Text(
                          e.title,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: tokens.isMiuix
                                ? FontWeight.w600
                                : FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          )
          .toList(),
    );
    if (tokens.isMaterial) return row;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
      child: Container(
        decoration: ShapeDecoration(
          color: tokens.cardColor,
          shape: tokens.cardShape(),
        ),
        clipBehavior: Clip.antiAlias,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: row,
        ),
      ),
    );
  }

  Widget get _buildHeaderActions {
    const iconSize = 21.0;
    final tokens = AppDesign.of(context);
    return PlayerBar(
      left: widget.showBackBtn
          ? Padding(
              padding: const EdgeInsets.only(left: 8),
              child: tokens.isMaterial
                  ? const BackButton()
                  : DesignIconTile(
                      tooltip: '返回',
                      onTap: Get.back,
                      icon: const Icon(Icons.arrow_back_rounded, size: 20),
                    ),
            )
          : const SizedBox.shrink(),
      right: Row(
        spacing: 5,
        mainAxisSize: .min,
        children: [
          if (!_mainController.hasHome) ...[
            DesignIconTile(
              tooltip: '搜索',
              onTap: () => Get.toNamed('/search'),
              icon: const Icon(Icons.search, size: iconSize),
            ),
            msgBadge(_mainController),
          ],
          if (GStorage.reply != null)
            DesignIconTile(
              tooltip: '评论记录',
              onTap: () => Get.toNamed('/myReply'),
              icon: const Icon(Icons.message_outlined, size: iconSize),
            ),
          Obx(
            () {
              final anonymity = MineController.anonymity.value;
              return DesignIconTile(
                tooltip: "${anonymity ? '退出' : '进入'}无痕模式",
                filled: !tokens.isMaterial && anonymity,
                onTap: MineController.onChangeAnonymity,
                icon: Icon(
                  anonymity ? MdiIcons.incognito : MdiIcons.incognitoOff,
                  size: iconSize,
                ),
              );
            },
          ),
          DesignIconTile(
            tooltip: '切换账号',
            onTap: () => LoginPageController.switchAccountDialog(context),
            icon: const Icon(Icons.switch_account_outlined, size: iconSize),
          ),
          Obx(() {
            final t = controller.themeType.value;
            return DesignIconTile(
              tooltip: '切换至${controller.nextThemeType.label}主题',
              filled: !tokens.isMaterial && t != ThemeType.system,
              onTap: controller.onChangeTheme,
              icon: DesignThemeIcon(
                role: t.iconRole,
                selected: t != ThemeType.system,
                size: iconSize,
              ),
            );
          }),
          DesignIconTile(
            tooltip: '设置',
            onTap: () => Get.toNamed('/setting', preventDuplicates: false),
            icon: const Icon(Icons.settings_outlined, size: iconSize),
          ),
          const SizedBox(width: 16),
        ],
      ),
    );
  }

  Widget _buildUserInfo(ThemeData theme, Color secondary) {
    final style = TextStyle(
      fontSize: theme.textTheme.titleMedium!.fontSize,
      fontWeight: FontWeight.bold,
    );
    final labelStyle = theme.textTheme.labelMedium!.copyWith(
      color: theme.colorScheme.outline,
    );
    final coinLabelStyle = TextStyle(
      fontSize: theme.textTheme.labelMedium!.fontSize,
      color: theme.colorScheme.outline,
    );
    final coinValStyle = TextStyle(
      fontSize: theme.textTheme.labelMedium!.fontSize,
      fontWeight: FontWeight.bold,
      color: secondary,
    );
    return Obx(() {
      final userInfo = controller.userInfo.value;
      final levelInfo = userInfo.levelInfo;
      final hasLevel = levelInfo != null;
      final isVip = userInfo.vipStatus != null && userInfo.vipStatus! > 0;
      final userStat = controller.userStat.value;
      final tokens = AppDesign.of(context);
      Widget buildQuickService({
        required IconData icon,
        required String label,
        required VoidCallback onTap,
      }) {
        if (tokens.isMaterial) {
          return ActionChip(
            avatar: DesignThemeIcon(icon: icon, size: 16),
            label: Text(label),
            onPressed: onTap,
            visualDensity: VisualDensity.compact,
          );
        }
        return DesignInteractive(
          onTap: onTap,
          shape: tokens.isFluent
              ? RoundedRectangleBorder(
                  borderRadius: const BorderRadius.all(Radius.circular(4)),
                  side: BorderSide(color: tokens.hairlineColor),
                )
              : const RoundedSuperellipseBorder(
                  borderRadius: BorderRadius.all(Radius.circular(12)),
                ),
          backgroundColor: tokens.isFluent
              ? tokens.cardColor
              : tokens.elevatedFillColor,
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: tokens.isFluent ? 10 : 12,
              vertical: tokens.isFluent ? 6 : 7,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                DesignThemeIcon(
                  icon: icon,
                  size: 15,
                  color: tokens.isMiuix
                      ? theme.colorScheme.primary
                      : theme.colorScheme.onSurfaceVariant,
                ),
                const SizedBox(width: 5),
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: tokens.isMiuix
                        ? FontWeight.w600
                        : FontWeight.w500,
                    color: theme.colorScheme.onSurface,
                  ),
                ),
              ],
            ),
          ),
        );
      }

      final profileHeader = Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          GestureDetector(
            behavior: .opaque,
            onTap: controller.onLogin,
            onLongPress: () {
              Feedback.forLongPress(context);
              controller.onLogin(true);
            },
            onSecondaryTap: PlatformUtils.isMobile
                ? null
                : () => controller.onLogin(true),
            child: Row(
              mainAxisSize: .min,
              children: [
                SizedBox(width: tokens.isMaterial ? 20 : 14),
                userInfo.face != null
                    ? Stack(
                        clipBehavior: .none,
                        children: [
                          NetworkImgLayer(
                            src: userInfo.face,
                            type: .avatar,
                            width: 55,
                            height: 55,
                          ),
                          if (isVip)
                            Positioned(
                              right: -1,
                              bottom: -2,
                              child: SvgPicture.asset(
                                Assets.vipIcon,
                                height: 19,
                                semanticsLabel: "大会员",
                              ),
                            ),
                        ],
                      )
                    : ClipOval(
                        child: Image.asset(
                          width: 55,
                          height: 55,
                          cacheHeight: 55.cacheSize(context),
                          Assets.avatarPlaceHolder,
                          semanticLabel: "默认头像",
                        ),
                      ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    mainAxisSize: .min,
                    mainAxisAlignment: .center,
                    crossAxisAlignment: .start,
                    children: [
                      Row(
                        spacing: 6,
                        children: [
                          Flexible(
                            child: Text(
                              userInfo.uname ?? '点击登录',
                              style: theme.textTheme.titleMedium!.copyWith(
                                height: 1,
                                fontWeight: FontWeight.w700,
                                color: isVip && userInfo.vipType == 2
                                    ? theme.colorScheme.vipColor
                                    : null,
                              ),
                              maxLines: 1,
                              overflow: .ellipsis,
                            ),
                          ),
                          BiliUtils.levelPicture(
                            levelInfo?.currentLevel ?? 0,
                            isSeniorMember: userInfo.isSeniorMember == 1,
                            height: 10,
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text.rich(
                        TextSpan(
                          children: [
                            TextSpan(
                              text: '硬币 ',
                              style: coinLabelStyle,
                            ),
                            TextSpan(
                              text: userInfo.money?.toString() ?? '-',
                              style: coinValStyle,
                            ),
                            TextSpan(
                              text: "      经验 ",
                              style: coinLabelStyle,
                            ),
                            TextSpan(
                              text: levelInfo?.currentExp?.toString() ?? '-',
                              style: coinValStyle,
                            ),
                            TextSpan(
                              text: "/${levelInfo?.nextExp ?? '-'}",
                              style: coinLabelStyle,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 4),
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 225),
                        child: LinearProgressIndicator(
                          minHeight: tokens.isMiuix ? 3.5 : 2.5,
                          borderRadius: BorderRadius.all(
                            Radius.circular(tokens.isFluent ? 2 : 99),
                          ),
                          value: hasLevel
                              ? levelInfo.currentExp! / levelInfo.nextExp!
                              : 0,
                          backgroundColor: theme.colorScheme.outline.withValues(
                            alpha: tokens.isMaterial ? 0.4 : 0.22,
                          ),
                          valueColor: AlwaysStoppedAnimation<Color>(secondary),
                          stopIndicatorColor: Colors.transparent,
                        ),
                      ),
                    ],
                  ),
                ),
                SizedBox(width: tokens.isMaterial ? 20 : 14),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Row(
            mainAxisAlignment: .spaceEvenly,
            children: [
              _btn(
                count: userStat.dynamicCount,
                countStyle: style,
                name: '动态',
                labelStyle: labelStyle,
                onTap: () => controller.push('memberDynamics'),
              ),
              _btn(
                count: userStat.following,
                countStyle: style,
                name: '关注',
                labelStyle: labelStyle,
                onTap: () => controller.push('follow'),
              ),
              _btn(
                count: userStat.follower,
                countStyle: style,
                name: '粉丝',
                labelStyle: labelStyle,
                onTap: () => controller.push('fan'),
              ),
            ],
          ),
        ],
      );

      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (tokens.isMaterial)
            profileHeader
          else
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 2, 14, 8),
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 14),
                decoration: ShapeDecoration(
                  color: tokens.cardColor,
                  shape: tokens.cardShape(radius: tokens.isFluent ? 8 : 22),
                ),
                child: profileHeader,
              ),
            ),
          const SizedBox(height: 6),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Wrap(
              spacing: 8,
              runSpacing: 6,
              alignment: WrapAlignment.center,
              children: [
                buildQuickService(
                  icon: Icons.storefront_outlined,
                  label: '工坊集市',
                  onTap: () => Get.toNamed('/workshop'),
                ),
                buildQuickService(
                  icon: Icons.shopping_bag_outlined,
                  label: '会员购·小店',
                  onTap: () => Get.toNamed('/mall'),
                ),
                buildQuickService(
                  icon: Icons.groups_outlined,
                  label: '一起看',
                  onTap: () => Get.toNamed('/mall?tab=4'),
                ),
                buildQuickService(
                  icon: Icons.auto_awesome_outlined,
                  label: 'AI Agent',
                  onTap: () => Get.toNamed('/aiAgent'),
                ),
                buildQuickService(
                  icon: Icons.bar_chart_rounded,
                  label: '创作中心',
                  onTap: () {
                    if (controller.isLogin) {
                      Get.toNamed('/creator');
                    } else {
                      controller.onLogin();
                    }
                  },
                ),
                buildQuickService(
                  icon: Icons.video_call_outlined,
                  label: '发布视频',
                  onTap: () {
                    if (controller.isLogin) {
                      Get.toNamed('/publishVideo');
                    } else {
                      controller.onLogin();
                    }
                  },
                ),
                buildQuickService(
                  icon: Icons.smart_display_outlined,
                  label: '短视频模式',
                  onTap: () => Get.toNamed('/story'),
                ),
                buildQuickService(
                  icon: Icons.podcasts_outlined,
                  label: '听视频广场',
                  onTap: () => Get.toNamed('/podcast'),
                ),
                buildQuickService(
                  icon: Icons.folder_open_rounded,
                  label: '文件管家',
                  onTap: () => Get.toNamed('/fileManager'),
                ),
                buildQuickService(
                  icon: Icons.checkroom_outlined,
                  label: '空间装扮',
                  onTap: () {
                    final mid = userInfo.mid;
                    if (controller.isLogin && mid != null) {
                      Get.toNamed('/spaceGarb?mid=$mid');
                    } else {
                      controller.onLogin();
                    }
                  },
                ),
              ],
            ),
          ),
        ],
      );
    });
  }

  Widget _btn({
    required int? count,
    required TextStyle countStyle,
    required String name,
    required TextStyle? labelStyle,
    required VoidCallback onTap,
  }) {
    final tokens = AppDesign.of(context);
    return Flexible(
      child: DesignInteractive(
        onTap: onTap,
        borderRadius: BorderRadius.all(Radius.circular(tokens.controlRadius)),
        enablePressScale: tokens.isMiuix,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 80),
          child: AspectRatio(
            aspectRatio: 1,
            child: Column(
              spacing: 4,
              mainAxisSize: .min,
              mainAxisAlignment: .center,
              children: [
                Text(
                  count?.toString() ?? '-',
                  style: countStyle,
                ),
                Text(
                  name,
                  style: labelStyle,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _autoRefresh(MineRefreshMixin tabCtr) => Timer(
    const Duration(milliseconds: 150),
    () => tabCtr.onRefresh(isManual: false),
  );

  Widget _buildFav() {
    return _buildTab(
      .favorite,
      controller.favCtr!,
      itemBuilder: (element) => FavFolderItem(
        item: element,
        onPop: () => _autoRefresh(controller.favCtr!),
      ),
      onPushDetail: () => Get.toNamed(
        '/fav',
      )?.whenComplete(() => _autoRefresh(controller.favCtr!)),
    );
  }

  Widget _buildHistory() {
    return _buildTab(
      .history,
      controller.historyCtr!,
      itemBuilder: (element) => MineHistoryItem(
        item: element,
        onPop: () => _autoRefresh(controller.historyCtr!),
      ),
      onPushDetail: () => Get.toNamed(
        '/history',
      )?.whenComplete(() => _autoRefresh(controller.historyCtr!)),
    );
  }

  Widget _buildLater() {
    return _buildTab(
      .later,
      controller.laterCtr!,
      itemBuilder: (element) => MineLaterItem(
        item: element,
        onPop: () => _autoRefresh(controller.laterCtr!),
      ),
      onPushDetail: () => Get.toNamed(
        '/later',
      )?.whenComplete(() => _autoRefresh(controller.laterCtr!)),
    );
  }

  Widget _buildSub() {
    return _buildTab(
      .sub,
      controller.subCtr!,
      itemBuilder: (element) => MineSubItem(
        item: element,
        onPop: () => _autoRefresh(controller.subCtr!),
      ),
      onPushDetail: () => Get.toNamed(
        '/subscription',
      )?.whenComplete(() => _autoRefresh(controller.subCtr!)),
    );
  }

  Widget _buildTab<R, T>(
    MineTabType tab,
    MineRefreshMixin<R, T> tabCtr, {
    required Widget Function(T element) itemBuilder,
    required VoidCallback onPushDetail,
  }) {
    final Widget child;
    switch (tabCtr.loadingState.value) {
      case Loading():
        return const SizedBox.shrink();
      case Success(:final response):
        if (response == null || response.isEmpty) {
          return const SizedBox.shrink();
        }
        child = SizedBox(
          height: 180,
          child: ListView.separated(
            itemCount: response.length,
            controller: tabCtr.scrollController,
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const .only(left: 20, top: 10, right: 20),
            itemBuilder: (context, index) {
              if (index == response.length - 1) {
                tabCtr.onLoadMore();
              }
              return SizedBox(width: 180, child: itemBuilder(response[index]));
            },
            scrollDirection: .horizontal,
            separatorBuilder: (_, _) => const SizedBox(width: 14),
          ),
        );
      case Error(:final errMsg):
        if (errMsg == null) return const SizedBox.shrink();
        child = SizedBox(
          height: 160,
          child: Center(child: Text(errMsg, textAlign: .center)),
        );
    }
    final secondary = theme.colorScheme.secondary;
    final tokens = AppDesign.of(context);
    if (!tokens.isMaterial) {
      return Padding(
        padding: EdgeInsets.fromLTRB(
          tokens.isFluent ? 16 : 14,
          6,
          tokens.isFluent ? 16 : 14,
          6,
        ),
        child: Container(
          decoration: ShapeDecoration(
            color: tokens.cardColor,
            shape: tokens.cardShape(radius: tokens.isFluent ? 6.0 : 20.0),
          ),
          clipBehavior: Clip.antiAlias,
          padding: const EdgeInsets.only(top: 10, bottom: 12),
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 10, 4),
                child: Row(
                  children: [
                    Expanded(
                      child: DesignInteractive(
                        onTap: onPushDetail,
                        borderRadius: BorderRadius.all(
                          Radius.circular(tokens.controlRadius),
                        ),
                        enablePressScale: tokens.isMiuix,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 4,
                            vertical: 4,
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                tab.label,
                                style: TextStyle(
                                  fontSize: tokens.isFluent ? 15 : 16.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              if (tabCtr.count != null) ...[
                                const SizedBox(width: 8),
                                Text(
                                  '${tabCtr.count}',
                                  style: TextStyle(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w600,
                                    color: secondary,
                                  ),
                                ),
                              ],
                              const SizedBox(width: 4),
                              DesignThemeIcon(
                                role: AppIconRole.chevronRight,
                                size: 19,
                                color: secondary,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    DesignIconTile(
                      tooltip: '刷新',
                      onTap: tabCtr.onRefresh,
                      icon: const Icon(Icons.refresh, size: 19),
                    ),
                  ],
                ),
              ),
              child,
            ],
          ),
        ),
      );
    }

    return Column(
      children: [
        Divider(
          height: 20,
          color: theme.colorScheme.outline.withValues(alpha: 0.1),
        ),
        ListTile(
          dense: true,
          onTap: onPushDetail,
          title: Padding(
            padding: const EdgeInsets.only(left: 10),
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: '${tab.label}  ',
                    style: const TextStyle(fontSize: 16, fontWeight: .bold),
                  ),
                  if (tabCtr.count != null)
                    TextSpan(
                      text: '${tabCtr.count}  ',
                      style: TextStyle(color: secondary),
                    ),
                  WidgetSpan(
                    child: DesignThemeIcon(
                      role: AppIconRole.chevronRight,
                      size: 18,
                      color: secondary,
                    ),
                  ),
                ],
              ),
            ),
          ),
          trailing: DesignIconTile(
            tooltip: '刷新',
            onTap: tabCtr.onRefresh,
            icon: const DesignThemeIcon(role: AppIconRole.refresh, size: 20),
          ),
        ),
        child,
      ],
    );
  }
}
