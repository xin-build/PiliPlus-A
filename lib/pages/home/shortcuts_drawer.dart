import 'package:PiliPlus/common/widgets/image/network_img_layer.dart';
import 'package:PiliPlus/pages/main/controller.dart';
import 'package:PiliPlus/utils/app_theme_icons.dart';
import 'package:PiliPlus/utils/design_style.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

class HomeShortcutsDrawer extends StatefulWidget {
  const HomeShortcutsDrawer({super.key, required this.controller});
  final MainController controller;

  static const storageKey = 'home_drawer_shortcuts_v1';
  static const entries = <String, (String, IconData)>{
    '/history': ('观看历史', Icons.history_rounded),
    '/fav': ('我的收藏', Icons.bookmark_outline_rounded),
    '/later': ('稍后再看', Icons.watch_later_outlined),
    '/download': ('离线缓存', Icons.download_outlined),
    '/fileManager': ('文件管理', Icons.folder_open_rounded),
    '/aiAgent': ('AI 助手', Icons.auto_awesome_outlined),
    '/search': ('搜索', Icons.search_rounded),
    '/whisper': ('私信', Icons.mail_outline_rounded),
    '/dynamics': ('动态', Icons.dynamic_feed_outlined),
  };
  static List<String> decode(Object? stored) => stored is List
      ? stored.whereType<String>().where(entries.containsKey).toSet().toList()
      : entries.keys.take(6).toList();

  @override
  State<HomeShortcutsDrawer> createState() => _HomeShortcutsDrawerState();
}

class _HomeShortcutsDrawerState extends State<HomeShortcutsDrawer> {
  late final List<String> _routes = HomeShortcutsDrawer.decode(
    GStorage.setting.get(HomeShortcutsDrawer.storageKey),
  );
  bool _editing = false;

  void _go(String route) {
    Scaffold.of(context).closeDrawer();
    Get.toNamed(route);
  }

  void _toggleRoute(String route, bool selected) {
    setState(() {
      if (selected) {
        if (!_routes.contains(route)) _routes.add(route);
      } else {
        _routes.remove(route);
      }
    });
    GStorage.setting.put(HomeShortcutsDrawer.storageKey, _routes.toList());
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final tokens = AppDesign.of(context);
    final account = widget.controller.accountService;
    const entries = HomeShortcutsDrawer.entries;
    final drawerShape = tokens.isFluent
        ? RoundedRectangleBorder(
            borderRadius: BorderRadius.zero,
            side: BorderSide(color: tokens.hairlineColor),
          )
        : (tokens.isMiuix
              ? const RoundedSuperellipseBorder(
                  borderRadius: BorderRadius.horizontal(
                    right: Radius.circular(24),
                  ),
                )
              : null);

    return Drawer(
      backgroundColor: tokens.sidebarColor,
      surfaceTintColor: Colors.transparent,
      shape: drawerShape,
      child: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(12, 14, 12, 12),
                children: [
                  Obx(() {
                    final signedIn = account.isLogin.value;
                    final info = signedIn ? Pref.userInfoCache : null;
                    return DesignSurfaceCard(
                      padding: const EdgeInsets.all(12),
                      onTap: () {
                        Scaffold.of(context).closeDrawer();
                        widget.controller.toMinePage();
                      },
                      child: Row(
                        children: [
                          if (signedIn && account.face.value.isNotEmpty)
                            NetworkImgLayer(
                              type: .avatar,
                              width: 44,
                              height: 44,
                              src: account.face.value,
                            )
                          else
                            Container(
                              width: 44,
                              height: 44,
                              alignment: Alignment.center,
                              decoration: ShapeDecoration(
                                color: cs.primaryContainer.withValues(
                                  alpha: 0.72,
                                ),
                                shape: tokens.cardShape(
                                  radius: tokens.isFluent ? 8 : 22,
                                  borderColor: Colors.transparent,
                                ),
                              ),
                              child: DesignThemeIcon(
                                role: AppIconRole.mine,
                                size: 22,
                                color: cs.primary,
                              ),
                            ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  info?.uname ?? (signedIn ? '个人中心' : '登录账号'),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.titleSmall?.copyWith(
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  info?.mid != null
                                      ? 'UID ${info!.mid}'
                                      : '我的主页',
                                  maxLines: 1,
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
                            size: 18,
                            color: cs.outline,
                          ),
                        ],
                      ),
                    );
                  }),
                  const SizedBox(height: 16),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Row(
                      children: [
                        Container(
                          width: 3,
                          height: 13,
                          decoration: BoxDecoration(
                            color: cs.primary,
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                        const SizedBox(width: 7),
                        Text(
                          '常用功能',
                          style: theme.textTheme.labelLarge?.copyWith(
                            fontWeight: FontWeight.w600,
                            color: cs.onSurface,
                          ),
                        ),
                        const Spacer(),
                        DesignInteractive(
                          onTap: () => setState(() => _editing = !_editing),
                          enablePressScale: tokens.isMiuix,
                          backgroundColor: _editing
                              ? cs.primary.withValues(alpha: 0.14)
                              : tokens.elevatedFillColor.withValues(
                                  alpha: 0.72,
                                ),
                          shape: tokens.cardShape(
                            radius: tokens.controlRadius,
                            borderColor: tokens.isFluent
                                ? (_editing
                                      ? cs.primary.withValues(alpha: 0.35)
                                      : tokens.hairlineColor)
                                : Colors.transparent,
                          ),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 4,
                            ),
                            child: Text(
                              _editing ? '完成' : '自定义',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: _editing
                                    ? cs.primary
                                    : cs.onSurfaceVariant,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                  if (_editing)
                    for (final entry in entries.entries)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 4),
                        child: DesignSurfaceCard(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 6,
                          ),
                          onTap: () => _toggleRoute(
                            entry.key,
                            !_routes.contains(entry.key),
                          ),
                          child: Row(
                            children: [
                              DesignThemeIcon.adapt(
                                Icon(
                                  entry.value.$2,
                                  size: 19,
                                  color: _routes.contains(entry.key)
                                      ? cs.primary
                                      : cs.onSurfaceVariant,
                                ),
                                selected: _routes.contains(entry.key),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Text(
                                  entry.value.$1,
                                  style: theme.textTheme.bodyMedium?.copyWith(
                                    fontWeight: _routes.contains(entry.key)
                                        ? FontWeight.w600
                                        : FontWeight.w400,
                                  ),
                                ),
                              ),
                              DesignThemeIcon(
                                role: _routes.contains(entry.key)
                                    ? AppIconRole.checkboxChecked
                                    : AppIconRole.checkboxUnchecked,
                                selected: _routes.contains(entry.key),
                                size: 20,
                                color: _routes.contains(entry.key)
                                    ? cs.primary
                                    : cs.outline,
                              ),
                            ],
                          ),
                        ),
                      )
                  else
                    for (final route in _routes)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 4),
                        child: DesignInteractive(
                          onTap: () => _go(route),
                          enablePressScale: tokens.isMiuix,
                          shape: tokens.cardShape(
                            radius: tokens.navRadius,
                            borderColor: Colors.transparent,
                          ),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 10,
                            ),
                            child: Row(
                              children: [
                                Container(
                                  width: 32,
                                  height: 32,
                                  alignment: Alignment.center,
                                  decoration: ShapeDecoration(
                                    color: tokens.elevatedFillColor.withValues(
                                      alpha: 0.72,
                                    ),
                                    shape: tokens.cardShape(
                                      radius: tokens.controlRadius,
                                      borderColor: tokens.isFluent
                                          ? tokens.hairlineColor
                                          : Colors.transparent,
                                    ),
                                  ),
                                  child: DesignThemeIcon.adapt(
                                    Icon(
                                      entries[route]!.$2,
                                      size: 17,
                                      color: cs.primary,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Text(
                                    entries[route]!.$1,
                                    style: theme.textTheme.bodyMedium?.copyWith(
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                ),
                                DesignThemeIcon(
                                  role: AppIconRole.chevronRight,
                                  size: 16,
                                  color: cs.outline.withValues(alpha: 0.7),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                ],
              ),
            ),
            Container(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
              decoration: BoxDecoration(
                border: Border(
                  top: BorderSide(
                    color: tokens.isMaterial
                        ? cs.outlineVariant.withValues(alpha: 0.25)
                        : tokens.hairlineColor,
                  ),
                ),
              ),
              child: DesignSurfaceCard(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                onTap: () => _go('/setting'),
                child: Row(
                  children: [
                    DesignThemeIcon(
                      role: AppIconRole.settings,
                      size: 19,
                      color: cs.onSurfaceVariant,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        '设置',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                    DesignThemeIcon(
                      role: AppIconRole.chevronRight,
                      size: 16,
                      color: cs.outline,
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
}
