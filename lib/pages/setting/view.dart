import 'dart:math' as math;

import 'package:PiliPlus/common/widgets/custom_icon.dart';
import 'package:PiliPlus/common/widgets/scaffold/simple_scaffold.dart';
import 'package:PiliPlus/common/widgets/view_safe_area.dart';
import 'package:PiliPlus/http/login.dart';
import 'package:PiliPlus/models/common/setting_type.dart';
import 'package:PiliPlus/models/common/theme/theme_type.dart';
import 'package:PiliPlus/models/common/theme/ui_design_style.dart';
import 'package:PiliPlus/pages/about/view.dart';
import 'package:PiliPlus/pages/login/controller.dart';
import 'package:PiliPlus/pages/mine/controller.dart';
import 'package:PiliPlus/pages/setting/common_setting.dart';
import 'package:PiliPlus/pages/setting/pages/color_select.dart';
import 'package:PiliPlus/pages/setting/pages/motion_setting.dart';
import 'package:PiliPlus/pages/setting/widgets/multi_select_dialog.dart';
import 'package:PiliPlus/pages/settings_search/view.dart';
import 'package:PiliPlus/pages/webdav/view.dart';
import 'package:PiliPlus/router/app_page.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/accounts/account.dart';
import 'package:PiliPlus/utils/app_theme_icons.dart';
import 'package:PiliPlus/utils/design_style.dart';
import 'package:PiliPlus/utils/motion_utils.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:PiliPlus/utils/theme_utils.dart';
import 'package:PiliPlus/utils/utils.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:material_design_icons_flutter/material_design_icons_flutter.dart';
import 'package:material_ui/material_ui.dart' hide ListTile;

class _SettingsModel {
  final SettingType type;
  final String? subtitle;
  final Icon icon;

  const _SettingsModel({
    required this.type,
    this.subtitle,
    required this.icon,
  });
}

class SettingPage extends StatefulWidget {
  const SettingPage({super.key});

  @override
  State<SettingPage> createState() => _SettingPageState();
}

class _SettingPageState extends State<SettingPage> {
  late SettingType _type = .styleSetting;
  int _prevTypeIndex = SettingType.styleSetting.index;
  final RxBool _noAccount = Accounts.account.isEmpty.obs;
  late ThemeData theme;

  static const double _splitBreakpoint = 720.0;

  static const List<_SettingsModel> _items = [
    _SettingsModel(
      type: .privacySetting,
      subtitle: '账号安全、黑名单管理',
      icon: Icon(Icons.privacy_tip_outlined),
    ),
    _SettingsModel(
      type: .recommendSetting,
      subtitle: '推荐来源（App / Web / PC）、刷新策略、过滤器',
      icon: Icon(Icons.explore_outlined),
    ),
    _SettingsModel(
      type: .videoSetting,
      subtitle: '画质、音质、解码、CDN 测速、音频输出',
      icon: Icon(Icons.video_settings_outlined),
    ),
    _SettingsModel(
      type: .playSetting,
      subtitle: '倍速/手势、全屏、后台播放、睡眠提醒、字幕与直播间',
      icon: Icon(Icons.touch_app_outlined),
    ),
    _SettingsModel(
      type: .dmSetting,
      subtitle: '弹幕交互、字体行高、彩色与屏蔽规则',
      icon: Icon(CustomIcons.dm_settings),
    ),
    _SettingsModel(
      type: .replySetting,
      subtitle: '评论过滤、关键词屏蔽、AI与反诈检测',
      icon: Icon(Icons.comment_outlined),
    ),
    _SettingsModel(
      type: .dynSetting,
      subtitle: '动态过滤、预约/充电屏蔽、展示样式',
      icon: Icon(CustomIcons.motion_photos_on_outlined),
    ),
    _SettingsModel(
      type: .styleSetting,
      subtitle: '横屏适配、侧栏导航、卡片列宽、主题色、动效与帧率',
      icon: Icon(Icons.style_outlined),
    ),
    _SettingsModel(
      type: .experimentalSetting,
      subtitle: '多任务小窗、应用内画中画、智能弹幕合并、AI 代理自治',
      icon: Icon(Icons.science_outlined),
    ),
    _SettingsModel(
      type: .extraSetting,
      subtitle: '存储路径、分享卡片、会员福利、空降助手、代理与更新',
      icon: Icon(Icons.extension_outlined),
    ),
    _SettingsModel(
      type: .webdavSetting,
      subtitle: '云端配置备份与跨设备自动同步恢复',
      icon: Icon(MdiIcons.databaseCogOutline),
    ),
    _SettingsModel(
      type: .about,
      subtitle: '版本信息、开源致谢、反馈通道与诊断日志',
      icon: Icon(Icons.info_outline),
    ),
  ];

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    theme = Theme.of(context);
  }

  void _openMotionSetting() {
    Navigator.of(context).push(
      AppPageRoute<void>(builder: (_) => const MotionSettingPage()),
    );
  }

  void _openColorSelect() {
    Navigator.of(context).push(
      AppPageRoute<void>(builder: (_) => const ColorSelectPage()),
    );
  }

  void _openSettingsSearch() {
    Navigator.of(context).push(
      AppPageRoute<void>(builder: (_) => const SettingsSearchPage()),
    );
  }

  void _setThemeType(ThemeType value) {
    try {
      Get.find<MineController>().themeType.value = value;
    } catch (_) {}
    GStorage.setting.put(SettingBoxKey.themeMode, value.index);
    Get.changeThemeMode(ThemeUtils.themeMode = value.toThemeMode);
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final isWideScreen = MediaQuery.sizeOf(context).width >= _splitBreakpoint;
    final tokens = AppDesign.of(context);
    return SimpleScaffold(
      backgroundColor: tokens.canvasColor,
      appBar: AppBar(
        backgroundColor: tokens.isFluent
            ? tokens.sidebarColor
            : (tokens.isMiuix ? tokens.canvasColor : null),
        surfaceTintColor: tokens.isMaterial ? null : Colors.transparent,
        scrolledUnderElevation: tokens.isMaterial ? null : 0,
        leading: tokens.isMaterial
            ? null
            : DesignIconTile(
                tooltip: '返回',
                onTap: () => Navigator.of(context).maybePop(),
                icon: const Icon(Icons.arrow_back_rounded, size: 20),
              ),
        title: Text(
          isWideScreen ? '设置 · ${_type.title}' : '设置',
          style: tokens.isFluent
              ? const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)
              : null,
        ),
        actions: [
          DesignIconTile(
            tooltip: '搜索设置项',
            onTap: _openSettingsSearch,
            icon: const Icon(Icons.search_outlined, size: 20),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: ViewSafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final useSplit = constraints.maxWidth >= _splitBreakpoint;
            if (!useSplit) {
              return _buildList(theme, useSplit: false);
            }
            final sidebarWidth = tokens.isFluent
                ? math
                      .min(310.0, math.max(256.0, constraints.maxWidth * 0.28))
                      .toDouble()
                : math
                      .min(360.0, math.max(280.0, constraints.maxWidth * 0.34))
                      .toDouble();
            return ColoredBox(
              color: tokens.isFluent ? tokens.sidebarColor : tokens.canvasColor,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: sidebarWidth,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: tokens.isMiuix
                            ? tokens.canvasColor
                            : tokens.sidebarColor,
                      ),
                      child: _buildList(theme, useSplit: true),
                    ),
                  ),
                  if (!tokens.isFluent)
                    VerticalDivider(
                      width: 1,
                      color: tokens.isMiuix
                          ? tokens.hairlineColor
                          : theme.colorScheme.outline.withValues(alpha: 0.14),
                    ),
                  Expanded(
                    child: Container(
                      margin: tokens.isFluent
                          ? const EdgeInsets.only(top: 2)
                          : EdgeInsets.zero,
                      decoration: tokens.isFluent
                          ? BoxDecoration(
                              color: tokens.canvasColor,
                              borderRadius: const BorderRadius.only(
                                topLeft: Radius.circular(8),
                              ),
                              border: Border(
                                top: BorderSide(color: tokens.hairlineColor),
                                left: BorderSide(color: tokens.hairlineColor),
                              ),
                            )
                          : null,
                      clipBehavior: tokens.isFluent ? Clip.antiAlias : Clip.none,
                      child: DesignSplitContentSwitcher(
                        childKey: ValueKey(_type),
                        direction: _type.index >= _prevTypeIndex ? 1 : -1,
                        child: switch (_type) {
                          .webdavSetting => const WebDavSettingPage(
                            showAppBar: false,
                          ),
                          .about => const AboutPage(showAppBar: false),
                          _ => CommonSetting(
                            settingType: _type,
                            showAppBar: false,
                          ),
                        },
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  @override
  void dispose() {
    _noAccount.close();
    super.dispose();
  }

  void _toPage(SettingType type, {required bool useSplit}) {
    if (!useSplit) {
      Navigator.of(context).push(
        AppPageRoute<void>(
          builder: (_) => switch (type) {
            .webdavSetting => const WebDavSettingPage(),
            .about => const AboutPage(),
            _ => CommonSetting(settingType: type),
          },
        ),
      );
    } else {
      if (_type == type) return;
      _prevTypeIndex = _type.index;
      _type = type;
      setState(() {});
    }
  }

  _SettingsModel _itemOf(SettingType type) =>
      _items.firstWhere((e) => e.type == type);

  Widget _buildGroupSection(
    ThemeData theme, {
    required String header,
    required List<SettingType> types,
    required bool useSplit,
  }) {
    final cs = theme.colorScheme;
    final tokens = AppDesign.of(context);

    // Fluent 桌面分栏左侧遵循 WinUI 3 NavigationView：扁平直接排列 + 简洁 12px 分组标题 + 左侧竖线，无外层圆角 Card 嵌套
    if (useSplit && tokens.isFluent) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(10, 10, 10, 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 2, 10, 6),
              child: Text(
                header,
                style: theme.textTheme.labelMedium?.copyWith(
                  color: cs.onSurfaceVariant,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            for (final t in types) ...[
              Builder(
                builder: (_) {
                  final item = _itemOf(t);
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 2),
                    child: DesignAnimatedNavTile(
                      selected: item.type == _type,
                      icon: item.icon.icon ?? Icons.settings_outlined,
                      title: item.type.title,
                      dense: true,
                      onTap: () => _toPage(item.type, useSplit: true),
                    ),
                  );
                },
              ),
            ],
          ],
        ),
      );
    }

    final titleStyle = theme.textTheme.titleMedium!.copyWith(
      fontSize: tokens.isMiuix ? 15.5 : 15,
      fontWeight: FontWeight.w500,
    );
    final subTitleStyle = theme.textTheme.labelMedium!.copyWith(
      color: cs.outline,
    );
    return Padding(
      padding: EdgeInsets.fromLTRB(12, tokens.isMiuix ? 8 : 6, 12, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: EdgeInsets.only(
              left: tokens.isMiuix ? 12 : 8,
              bottom: 6,
            ),
            child: Text(
              header,
              style: tokens.isMiuix
                  ? theme.textTheme.labelMedium?.copyWith(
                      color: cs.onSurfaceVariant,
                      fontWeight: FontWeight.w600,
                    )
                  : tokens.isFluent
                  ? theme.textTheme.labelLarge?.copyWith(
                      color: cs.onSurface,
                      fontWeight: FontWeight.w600,
                    )
                  : theme.textTheme.labelLarge?.copyWith(
                      color: cs.primary,
                      fontWeight: FontWeight.w700,
                    ),
            ),
          ),
          if (!useSplit && tokens.isFluent)
            Column(
              children: [
                for (int i = 0; i < types.length; i++) ...[
                  Builder(
                    builder: (_) {
                      final item = _itemOf(types[i]);
                      return DecoratedBox(
                        decoration: ShapeDecoration(
                          color: tokens.cardColor,
                          shape: tokens.cardShape(radius: 6.0),
                        ),
                        child: DesignInteractive(
                          borderRadius: const BorderRadius.all(
                            Radius.circular(6),
                          ),
                          enablePressScale: false,
                          onTap: () => _toPage(item.type, useSplit: false),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 12,
                            ),
                            child: Row(
                              children: [
                                DesignSettingIconBadge(
                                  icon:
                                      item.icon.icon ?? Icons.settings_outlined,
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        item.type.title,
                                        style: titleStyle.copyWith(
                                          fontSize: 14,
                                        ),
                                      ),
                                      if (item.subtitle != null)
                                        Text(
                                          item.subtitle!,
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                          style: subTitleStyle,
                                        ),
                                    ],
                                  ),
                                ),
                                DesignThemeIcon(
                                  role: AppIconRole.chevronRight,
                                  color: cs.outline,
                                  size: 16,
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                  if (i != types.length - 1) const SizedBox(height: 4),
                ],
              ],
            )
          else
            Card(
              elevation: 0,
              margin: EdgeInsets.zero,
              color: tokens.cardColor,
              shape: tokens.cardShape(),
              clipBehavior: Clip.antiAlias,
              child: Column(
                children: [
                  for (int i = 0; i < types.length; i++) ...[
                    Builder(
                      builder: (context) {
                        final item = _itemOf(types[i]);
                        final selected = useSplit && item.type == _type;
                        final rowBg = selected
                            ? (tokens.isMiuix
                                  ? cs.primary.withValues(alpha: 0.11)
                                  : cs.secondaryContainer.withValues(alpha: 0.55))
                            : Colors.transparent;
                        final Widget rowChild = Padding(
                          padding: EdgeInsets.symmetric(
                            horizontal: tokens.isMiuix ? 18 : 16,
                            vertical: tokens.isMiuix ? 12 : 10,
                          ),
                          child: Row(
                            children: [
                              tokens.isMiuix
                                  ? DesignSettingIconBadge(
                                      icon: item.icon.icon ??
                                          Icons.settings_outlined,
                                      active: selected,
                                    )
                                  : SizedBox(
                                      width: 28,
                                      child: Center(
                                        child: AnimatedScale(
                                          scale: selected ? 1.12 : 1.0,
                                          duration: AppMotion.shortDuration,
                                          curve: AppMotion.decelerateCurve,
                                          child: DesignThemeIcon(
                                            icon: item.icon.icon,
                                            selected: selected,
                                            size: 21,
                                            color: selected
                                                ? cs.primary
                                                : cs.onSurfaceVariant,
                                          ),
                                        ),
                                      ),
                                    ),
                              SizedBox(width: tokens.isMiuix ? 14 : 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    AnimatedDefaultTextStyle(
                                      duration: AppMotion.shortDuration,
                                      style: titleStyle.copyWith(
                                        fontWeight: selected
                                            ? FontWeight.w700
                                            : FontWeight.w500,
                                        color: selected
                                            ? cs.primary
                                            : cs.onSurface,
                                      ),
                                      child: Text(item.type.title),
                                    ),
                                    if (item.subtitle != null)
                                      Text(
                                        item.subtitle!,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: subTitleStyle,
                                      ),
                                  ],
                                ),
                              ),
                              if (!useSplit)
                                DesignThemeIcon(
                                  role: AppIconRole.chevronRight,
                                  color: cs.outline,
                                  size: tokens.isFluent ? 16 : 20,
                                ),
                            ],
                          ),
                        );
                        return AnimatedContainer(
                          duration: AppMotion.navIndicatorDuration,
                          curve: AppMotion.decelerateCurve,
                          color: rowBg,
                          child: Stack(
                            children: [
                              DesignInteractive(
                                enablePressScale: true,
                                onTap: () =>
                                    _toPage(item.type, useSplit: useSplit),
                                child: rowChild,
                              ),
                              if (useSplit && !tokens.isMiuix)
                                Positioned(
                                  left: 0,
                                  top: 0,
                                  bottom: 0,
                                  child: Center(
                                    child: AnimatedContainer(
                                      duration: AppMotion.shortDuration,
                                      curve: AppMotion.decelerateCurve,
                                      width: selected ? 3.5 : 0,
                                      height: selected ? 22 : 0,
                                      decoration: BoxDecoration(
                                        color: cs.primary,
                                        borderRadius:
                                            const BorderRadius.horizontal(
                                              right: Radius.circular(4),
                                            ),
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        );
                      },
                    ),
                    if (i != types.length - 1)
                      Divider(
                        height: 1,
                        indent: tokens.isFluent ? 0 : (tokens.isMiuix ? 62 : 56),
                        endIndent: tokens.isFluent ? 0 : (tokens.isMiuix ? 18 : 16),
                        color: tokens.isFluent
                            ? tokens.hairlineColor
                            : cs.outlineVariant.withValues(alpha: 0.16),
                      ),
                  ],
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildAccountCard(ThemeData theme) {
    final cs = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 2, 12, 8),
      child: Obx(() {
        final loggedOut = _noAccount.value;
        final mainAcc = Accounts.main;
        final count = Accounts.account.length;
        final tokens = AppDesign.of(context);
        return Card(
          elevation: 0,
          margin: EdgeInsets.zero,
          color: tokens.cardColor,
          shape: tokens.cardShape(),
          clipBehavior: Clip.antiAlias,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final narrow = constraints.maxWidth < 340;
              final avatar = tokens.isMaterial
                  ? CircleAvatar(
                      radius: 18,
                      backgroundColor: cs.primary.withValues(alpha: 0.14),
                      child: DesignThemeIcon(
                        role: loggedOut
                            ? AppIconRole.mine
                            : AppIconRole.verified,
                        selected: !loggedOut,
                        size: 20,
                        color: cs.primary,
                      ),
                    )
                  : DesignSettingIconBadge(
                      icon: loggedOut
                          ? Icons.person_outline_rounded
                          : Icons.verified_user_outlined,
                      active: !loggedOut,
                    );
              final accountText = Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    loggedOut
                        ? '当前未登录账号'
                        : '当前主账号 MID ${mainAcc.mid}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text(
                    loggedOut
                        ? '点击按钮登录或导入会话'
                        : '已保存 $count 个登录凭证 · 支持多账号热切换',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: cs.onSurfaceVariant,
                    ),
                  ),
                ],
              );
              final actions = tokens.isMaterial
                  ? Wrap(
                      spacing: 4,
                      children: [
                        TextButton(
                          onPressed: () =>
                              LoginPageController.switchAccountDialog(context),
                          child: Text(loggedOut ? '登录' : '切换'),
                        ),
                        if (!loggedOut)
                          TextButton(
                            onPressed: () => _logoutDialog(context),
                            child: Text(
                              '退出',
                              style: TextStyle(color: cs.error),
                            ),
                          ),
                      ],
                    )
                  : Wrap(
                      spacing: 6,
                      children: [
                        DesignInteractive(
                          onTap: () =>
                              LoginPageController.switchAccountDialog(context),
                          enablePressScale: tokens.isMiuix,
                          backgroundColor: tokens.elevatedFillColor,
                          shape: tokens.isFluent
                              ? RoundedRectangleBorder(
                                  borderRadius: const BorderRadius.all(
                                    Radius.circular(4),
                                  ),
                                  side: BorderSide(color: tokens.hairlineColor),
                                )
                              : const RoundedSuperellipseBorder(
                                  borderRadius: BorderRadius.all(
                                    Radius.circular(10),
                                  ),
                                ),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 5,
                            ),
                            child: Text(
                              loggedOut ? '登录' : '切换',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: cs.primary,
                              ),
                            ),
                          ),
                        ),
                        if (!loggedOut)
                          DesignInteractive(
                            onTap: () => _logoutDialog(context),
                            enablePressScale: tokens.isMiuix,
                            backgroundColor: cs.error.withValues(alpha: 0.1),
                            shape: tokens.isFluent
                                ? RoundedRectangleBorder(
                                    borderRadius: const BorderRadius.all(
                                      Radius.circular(4),
                                    ),
                                    side: BorderSide(
                                      color: cs.error.withValues(alpha: 0.3),
                                    ),
                                  )
                                : const RoundedSuperellipseBorder(
                                    borderRadius: BorderRadius.all(
                                      Radius.circular(10),
                                    ),
                                  ),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 5,
                              ),
                              child: Text(
                                '退出',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: cs.error,
                                ),
                              ),
                            ),
                          ),
                      ],
                    );
              return Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 10,
                ),
                child: narrow
                    ? Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              avatar,
                              const SizedBox(width: 12),
                              Expanded(child: accountText),
                            ],
                          ),
                          const SizedBox(height: 8),
                          actions,
                        ],
                      )
                    : Row(
                        children: [
                          avatar,
                          const SizedBox(width: 12),
                          Expanded(child: accountText),
                          const SizedBox(width: 8),
                          actions,
                        ],
                      ),
              );
            },
          ),
        );
      }),
    );
  }

  Widget _buildQuickHubCard(ThemeData theme) {
    final cs = theme.colorScheme;
    final currentThemeType = Pref.themeType;
    final tokens = AppDesign.of(context);
    final activeStyle = tokens.style;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 2, 12, 8),
      child: ValueListenableBuilder<int>(
        valueListenable: AppMotion.version,
        builder: (context, _, _) {
          return Card(
            elevation: 0,
            margin: EdgeInsets.zero,
            color: tokens.cardColor,
            shape: tokens.cardShape(),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      if (!tokens.isMiuix) ...[
                        DesignThemeIcon(
                          role: AppIconRole.tune,
                          size: 16,
                          color: tokens.isFluent ? cs.onSurface : cs.primary,
                        ),
                        const SizedBox(width: 6),
                      ],
                      Text(
                        '快捷控制',
                        style: theme.textTheme.labelLarge?.copyWith(
                          color: tokens.isMiuix
                              ? cs.onSurfaceVariant
                              : (tokens.isFluent ? cs.onSurface : cs.primary),
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  DesignSegmented<ThemeType>(
                    compact: true,
                    value: currentThemeType,
                    onChanged: _setThemeType,
                    options: ThemeType.values
                        .map(
                          (t) => DesignSegmentedOption<ThemeType>(
                            value: t,
                            label: t.label,
                            icon: switch (t) {
                              ThemeType.light => Icons.light_mode_outlined,
                              ThemeType.dark => Icons.dark_mode_outlined,
                              ThemeType.system =>
                                Icons.brightness_auto_outlined,
                            },
                          ),
                        )
                        .toList(),
                  ),
                  const SizedBox(height: 6),
                  DesignSegmented<UiDesignStyle>(
                    compact: true,
                    value: activeStyle,
                    onChanged: (s) {
                      if (s != activeStyle) {
                        AppDesign.setStyle(s);
                        if (mounted) setState(() {});
                      }
                    },
                    options: UiDesignStyle.values
                        .map(
                          (s) => DesignSegmentedOption<UiDesignStyle>(
                            value: s,
                            label: switch (s) {
                              UiDesignStyle.material => 'Material',
                              UiDesignStyle.miuix => 'Miuix',
                              UiDesignStyle.fluent => 'Fluent',
                            },
                            icon: s.icon,
                          ),
                        )
                        .toList(),
                  ),
                  const SizedBox(height: 8),
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final motionTile = _QuickShortcutTile(
                        icon: Icons.auto_awesome_motion_outlined,
                        title: '动效与过渡',
                        subtitle: AppMotion.enabled
                            ? '${AppMotion.preset.label} · ${AppMotion.scale.toStringAsFixed(2)}x'
                            : '已关闭',
                        onTap: _openMotionSetting,
                      );
                      final colorTile = _QuickShortcutTile(
                        icon: Icons.palette_outlined,
                        title: '主题配色',
                        subtitle: '自定义种子色与取色',
                        onTap: _openColorSelect,
                      );
                      if (constraints.maxWidth < 310) {
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            motionTile,
                            const SizedBox(height: 8),
                            colorTile,
                          ],
                        );
                      }
                      return Row(
                        children: [
                          Expanded(child: motionTile),
                          const SizedBox(width: 8),
                          Expanded(child: colorTile),
                        ],
                      );
                    },
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildList(ThemeData theme, {required bool useSplit}) {
    final padding = MediaQuery.viewPaddingOf(context);
    final tokens = AppDesign.of(context);
    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildSearchItem(theme),
        _buildAccountCard(theme),
        _buildQuickHubCard(theme),
        _buildGroupSection(
          theme,
          header: '播放与内容体验',
          useSplit: useSplit,
          types: const [
            SettingType.playSetting,
            SettingType.videoSetting,
            SettingType.dmSetting,
            SettingType.recommendSetting,
            SettingType.replySetting,
            SettingType.dynSetting,
          ],
        ),
        _buildGroupSection(
          theme,
          header: '外观、多任务与实验能力',
          useSplit: useSplit,
          types: const [
            SettingType.styleSetting,
            SettingType.experimentalSetting,
          ],
        ),
        _buildGroupSection(
          theme,
          header: '隐私、拓展工具与系统',
          useSplit: useSplit,
          types: const [
            SettingType.privacySetting,
            SettingType.extraSetting,
            SettingType.webdavSetting,
            SettingType.about,
          ],
        ),
      ],
    );
    return SingleChildScrollView(
      padding: EdgeInsets.only(bottom: padding.bottom + 88),
      child: useSplit && tokens.isFluent
          ? DesignSlidingNavContainer(child: content)
          : content,
    );
  }

  Future<void> _removeAccounts(Set<LoginAccount> accounts) async {
    await Accounts.deleteAll(accounts);
    if (mounted) _noAccount.value = Accounts.account.isEmpty;
  }

  static Future<LoginAccount?> _logoutWrapper(LoginAccount account) async {
    try {
      final res = await LoginHttp.logout(account);
      return res.isSuccess ? account : null;
    } catch (e, s) {
      Utils.reportError(e, s);
      return null;
    }
  }

  Future<void> _logoutDialog(BuildContext context) async {
    final result = await showDialog<Set<LoginAccount>>(
      context: context,
      builder: (context) => MultiSelectDialog<LoginAccount>(
        title: '选择要登出的账号uid',
        initValues: const Iterable.empty(),
        values: {
          for (final i in Accounts.account.values) i: i.mid.toString(),
        },
      ),
    );
    if (!context.mounted || result == null || result.isEmpty) return;

    showDialog(
      context: context,
      builder: (dialogContext) {
        return DesignAlertDialog(
          title: const Text('提示'),
          content: Text(
            "确认要退出以下账号登录吗\n\n${result.map((i) => i.mid).join('\n')}",
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: Text(
                '点错了',
                style: TextStyle(color: theme.colorScheme.outline),
              ),
            ),
            TextButton(
              onPressed: () {
                Navigator.of(dialogContext).pop();
                _removeAccounts(result);
              },
              child: Text(
                '仅登出',
                style: TextStyle(color: theme.colorScheme.error),
              ),
            ),
            FilledButton(
              onPressed: () async {
                SmartDialog.showLoading();
                final res = await Future.wait(result.map(_logoutWrapper));
                SmartDialog.dismiss();
                final logoutAccounts = res.nonNulls.toSet();
                if (logoutAccounts.isEmpty) {
                  SmartDialog.showToast('所选账号均退出登录失败');
                } else {
                  if (dialogContext.mounted) {
                    Navigator.of(dialogContext).pop();
                  }
                  _removeAccounts(logoutAccounts);
                  if (logoutAccounts.length != result.length) {
                    result.removeWhere(logoutAccounts.contains);
                    SmartDialog.showToast(
                      '账号 ${result.map((i) => i.mid).join(",")} 退出登录失败',
                    );
                  }
                }
              },
              child: const Text('确认'),
            ),
          ],
        );
      },
    );
  }

  Widget _buildSearchItem(ThemeData theme) {
    final tokens = AppDesign.of(context);
    void openSearch() => Navigator.of(context).push(
      AppPageRoute<void>(builder: (_) => const SettingsSearchPage()),
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (tokens.isMiuix)
            Padding(
              padding: const EdgeInsets.fromLTRB(6, 2, 6, 10),
              child: Text(
                '设置',
                style: theme.textTheme.headlineMedium?.copyWith(
                  fontSize: 27,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.4,
                  color: theme.colorScheme.onSurface,
                ),
              ),
            ),
          DesignSearchBox(
            hintText: '搜索设置项、功能开关与参数...',
            height: tokens.isFluent ? 36 : (tokens.isMiuix ? 42 : 48),
            onTap: openSearch,
          ),
        ],
      ),
    );
  }
}

class _QuickShortcutTile extends StatelessWidget {
  const _QuickShortcutTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final tokens = AppDesign.of(context);
    return DesignInteractive(
      backgroundColor: tokens.isMaterial
          ? cs.surfaceContainerHighest.withValues(alpha: 0.42)
          : tokens.elevatedFillColor,
      shape: tokens.isFluent
          ? RoundedRectangleBorder(
              borderRadius: const BorderRadius.all(Radius.circular(4)),
              side: BorderSide(color: tokens.hairlineColor),
            )
          : (tokens.useSquircle
                ? const RoundedSuperellipseBorder(
                    borderRadius: BorderRadius.all(Radius.circular(14)),
                  )
                : const RoundedRectangleBorder(
                    borderRadius: BorderRadius.all(Radius.circular(12)),
                  )),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
        child: Row(
          children: [
            DesignThemeIcon(
              icon: icon,
              size: tokens.isFluent ? 16 : 18,
              color: tokens.isMiuix ? cs.primary : cs.onSurfaceVariant,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: cs.outline,
                      fontSize: 10.5,
                    ),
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
