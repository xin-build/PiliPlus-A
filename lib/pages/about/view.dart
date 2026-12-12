import 'dart:async';
import 'dart:io';

import 'package:PiliPlus/build_config.dart';
import 'package:PiliPlus/common/assets.dart';
import 'package:PiliPlus/common/constants.dart';
import 'package:PiliPlus/common/widgets/dialog/dialog.dart';
import 'package:PiliPlus/common/widgets/dialog/export_import.dart';
import 'package:PiliPlus/common/widgets/dialog/simple_dialog_option.dart';
import 'package:PiliPlus/common/widgets/flutter/list_tile.dart';
import 'package:PiliPlus/common/widgets/scaffold/simple_scaffold.dart';
import 'package:PiliPlus/pages/setting/widgets/setting_ui_kit.dart';
import 'package:PiliPlus/services/logger.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/android/bindings.g.dart';
import 'package:PiliPlus/utils/app_scheme.dart';
import 'package:PiliPlus/utils/app_theme_icons.dart';
import 'package:PiliPlus/utils/cache_manager.dart';
import 'package:PiliPlus/utils/date_utils.dart';
import 'package:PiliPlus/utils/design_style.dart';
import 'package:PiliPlus/utils/device_utils.dart';
import 'package:PiliPlus/utils/extension/num_ext.dart';
import 'package:PiliPlus/utils/page_utils.dart';
import 'package:PiliPlus/utils/platform_utils.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/update.dart';
import 'package:PiliPlus/utils/utils.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart' hide ListTile;

class AboutPage extends StatefulWidget {
  const AboutPage({super.key, this.showAppBar = true});

  final bool showAppBar;

  @override
  State<AboutPage> createState() => _AboutPageState();
}

class _AboutPageState extends State<AboutPage> {
  String currentVersion = BuildConfig.versionName == 'SNAPSHOT'
      ? '读取版本中...'
      : '${BuildConfig.versionName}+${BuildConfig.versionCode}';
  RxString cacheSize = ''.obs;

  late int _pressCount = 0;

  @override
  void initState() {
    super.initState();
    getCacheSize();
    _resolveVersion();
  }

  Future<void> _resolveVersion() async {
    final info = await Update.resolveCurrentVersionInfo();
    final resolved = '${info.version}+${info.buildCode}';
    if (mounted && resolved != currentVersion) {
      setState(() => currentVersion = resolved);
    }
  }

  @override
  void dispose() {
    cacheSize.close();
    super.dispose();
  }

  void getCacheSize() {
    CacheManager.loadApplicationCache().then((res) {
      if (mounted) {
        cacheSize.value = res.formatSize;
      }
    });
  }

  void _showDialog() => showDesignDialog(
    context: context,
    builder: (context) => DesignAlertDialog(
      titleIconRole: AppIconRole.link,
      title: const Text('跳转指定页面'),
      content: TextField(
        autofocus: true,
        onSubmitted: (value) {
          Get.back();
          if (value.isNotEmpty) {
            PiliScheme.routePushFromUrl(value);
          }
        },
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    const style = TextStyle(fontSize: 15);
    final outline = cs.outline;
    final subTitleStyle = TextStyle(fontSize: 13, color: outline);
    final showAppBar = widget.showAppBar;
    final padding = MediaQuery.viewPaddingOf(context);
    return SimpleScaffold(
      appBar: showAppBar ? AppBar(title: const Text('关于')) : null,
      body: LayoutBuilder(
        builder: (context, constraints) {
          final isWide = constraints.maxWidth >= 820;
          final hPad = isWide
              ? (constraints.maxWidth - 760) / 2
              : 12.0 + (showAppBar ? padding.left : 0);
          final rPad = isWide
              ? (constraints.maxWidth - 760) / 2
              : 12.0 + (showAppBar ? padding.right : 0);
          return ListView(
            padding: EdgeInsets.fromLTRB(
              hPad,
              showAppBar ? 8 : 16,
              rPad,
              padding.bottom + 100,
            ),
            children: [
              SettingGroupCard(
                showDividers: false,
                children: [
                    const SizedBox(height: 12),
                    GestureDetector(
                      onTap: () {
                        if (++_pressCount == 5) {
                          _pressCount = 0;
                          _showDialog();
                        }
                      },
                      onSecondaryTap: PlatformUtils.isDesktop
                          ? _showDialog
                          : null,
                      child: Image.asset(
                        width: 124,
                        height: 124,
                        excludeFromSemantics: true,
                        cacheWidth: 124.cacheSize(context),
                        Assets.logo,
                      ),
                    ),
                    ListTile(
                      title: Text(
                        Constants.appName,
                        textAlign: TextAlign.center,
                        style: theme.textTheme.titleMedium!.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      subtitle: Wrap(
                        alignment: WrapAlignment.center,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 4,
                        children: [
                          Text(
                            '使用Flutter开发的B站第三方客户端',
                            style: TextStyle(color: outline),
                            semanticsLabel: '与你一起，发现不一样的世界',
                          ),
                          const DesignThemeIcon(
                            role: AppIconRole.privacy,
                            semanticLabel: "无障碍适配",
                            size: 16,
                          ),
                        ],
                      ),
                    ),
                    Divider(
                      height: 1,
                      indent: 16,
                      endIndent: 16,
                      color: cs.outlineVariant.withValues(alpha: 0.28),
                    ),
                    ListTile(
                      onTap: () => Update.checkUpdate(false),
                      onLongPress: () => Utils.copyText(currentVersion),
                      onSecondaryTap: PlatformUtils.isMobile
                          ? null
                          : () => Utils.copyText(currentVersion),
                      title: const Text('当前版本'),
                      subtitle: Text('点击从 GitHub Release 检查更新', style: subTitleStyle),
                      leading: const DesignThemeIcon(role: AppIconRole.systemUpdate),
                      trailing: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: cs.primaryContainer.withValues(alpha: 0.65),
                          borderRadius: const BorderRadius.all(
                            Radius.circular(999),
                          ),
                        ),
                        child: Text(
                          currentVersion,
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: cs.onPrimaryContainer,
                          ),
                        ),
                      ),
                    ),
                    ListTile(
                      title: Text(
                        '''
Build Time: ${BuildConfig.buildTime > 0 ? DateFormatUtils.format(BuildConfig.buildTime, format: DateFormatUtils.longFormatDs) : '本地构建'}
Commit Hash: ${BuildConfig.commitHash}''',
                        style: const TextStyle(fontSize: 13.5),
                      ),
                      leading: const DesignThemeIcon(role: AppIconRole.about),
                      onTap: BuildConfig.commitHash != 'N/A' &&
                              BuildConfig.commitHash.isNotEmpty
                          ? () => PageUtils.launchURL(
                              '${Constants.sourceCodeUrl}/commit/${BuildConfig.commitHash}',
                            )
                          : null,
                      onLongPress: () => Utils.copyText(BuildConfig.commitHash),
                      onSecondaryTap: PlatformUtils.isMobile
                          ? null
                          : () => Utils.copyText(BuildConfig.commitHash),
                    ),
                ],
              ),
              const SizedBox(height: 14),
              SettingGroupCard(
                children: [
                    ListTile(
                      onTap: () => PageUtils.launchURL(Update.releasesUrl),
                      leading: const DesignThemeIcon(role: AppIconRole.about),
                      title: const Text('Releases 发布页'),
                      subtitle: Text(
                        Update.releasesUrl,
                        style: subTitleStyle,
                      ),
                      trailing: DesignThemeIcon(
                        role: AppIconRole.chevronRight,
                        size: 18,
                        color: outline,
                      ),
                    ),
                    ListTile(
                      onTap: () => PageUtils.launchURL(Constants.sourceCodeUrl),
                      leading: const DesignThemeIcon(role: AppIconRole.terminal),
                      title: const Text('Source Code'),
                      subtitle: Text(
                        Constants.sourceCodeUrl,
                        style: subTitleStyle,
                      ),
                    ),
                    if (Platform.isAndroid)
                      ListTile(
                        onTap: AndroidHelper.openLinkVerifySettings,
                        leading: const DesignThemeIcon(role: AppIconRole.link),
                        title: const Text('打开受支持的链接'),
                        trailing: DesignThemeIcon(
                          role: AppIconRole.chevronRight,
                          size: 18,
                          color: outline,
                        ),
                      ),
                    ListTile(
                      onTap: () => PageUtils.launchURL(
                        '${Constants.sourceCodeUrl}/issues',
                      ),
                      leading: const DesignThemeIcon(role: AppIconRole.forum),
                      title: const Text('问题反馈'),
                      trailing: DesignThemeIcon(
                        role: AppIconRole.chevronRight,
                        size: 18,
                        color: outline,
                      ),
                    ),
                    ListTile(
                      onTap: () => Get.toNamed('/logs'),
                      onLongPress: LoggerUtils.clearLogs,
                      onSecondaryTap: PlatformUtils.isMobile
                          ? null
                          : LoggerUtils.clearLogs,
                      leading: const DesignThemeIcon(role: AppIconRole.bug),
                      title: const Text('错误日志'),
                      subtitle: Text('长按清除日志', style: subTitleStyle),
                      trailing: DesignThemeIcon(
                        role: AppIconRole.chevronRight,
                        size: 18,
                        color: outline,
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 14),
              SettingGroupCard(
                children: [
                    ListTile(
                      onTap: () {
                        if (cacheSize.value.isNotEmpty) {
                          showConfirmDialog(
                            context: context,
                            title: const Text('提示'),
                            content: const Text('该操作将清除图片及网络请求缓存数据，确认清除？'),
                            onConfirm: () async {
                              SmartDialog.showLoading(msg: '正在清除...');
                              try {
                                await CacheManager.clearLibraryCache();
                                SmartDialog.showToast('清除成功');
                              } catch (err) {
                                SmartDialog.showToast(err.toString());
                              } finally {
                                SmartDialog.dismiss();
                              }
                              getCacheSize();
                            },
                          );
                        }
                      },
                      leading: const DesignThemeIcon(role: AppIconRole.delete),
                      title: const Text('清除缓存'),
                      subtitle: Obx(
                        () => Text(
                          '图片及网络缓存 ${cacheSize.value}',
                          style: subTitleStyle,
                        ),
                      ),
                    ),
                    ListTile(
                      title: const Text('导入/导出登录信息'),
                      leading: const DesignThemeIcon(role: AppIconRole.swap),
                      onTap: () => showImportExportDialog<Map<String, dynamic>>(
                        context,
                        title: '登录信息',
                        localFileName: () => 'account',
                        onExport: () =>
                            Utils.jsonEncoder.convert(Accounts.account.toMap()),
                        onImport: Accounts.importJsonAccount,
                      ),
                    ),
                    ListTile(
                      title: const Text('导入/导出设置'),
                      dense: false,
                      leading: const DesignThemeIcon(role: AppIconRole.swap),
                      onTap: () => showImportExportDialog<Map<String, dynamic>>(
                        context,
                        title: '设置',
                        localFileName: () =>
                            'setting_${DeviceUtils.platformName}',
                        onExport: GStorage.exportAllSettings,
                        onImport: GStorage.importAllJsonSettings,
                      ),
                    ),
                    ListTile(
                      title: const Text('导入/导出所有数据'),
                      dense: false,
                      leading: const DesignThemeIcon(role: AppIconRole.archive),
                      onTap: () => showDataImportExportDialog(context),
                    ),
                    ListTile(
                      title: const Text('重置所有设置'),
                      leading: const DesignThemeIcon(role: AppIconRole.restore),
                      onTap: () => showDesignDialog(
                        context: context,
                        builder: (context) {
                          return DesignAlertDialog(
                            titleIconRole: AppIconRole.restore,
                            title: const Text('是否重置所有设置？'),
                            contentPadding: const EdgeInsets.symmetric(vertical: 8),
                            content: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                DialogOption(
                                  onPressed: () async {
                                    Get.back();
                                    await Future.wait([
                                      GStorage.setting.clear(),
                                      GStorage.video.clear(),
                                    ]);
                                    SmartDialog.showToast('重置成功');
                                  },
                                  child: const Text('重置可导出的设置', style: style),
                                ),
                                DialogOption(
                                  onPressed: () async {
                                    Get.back();
                                    await GStorage.clear();
                                    SmartDialog.showToast('重置成功');
                                  },
                                  child: const Text(
                                    '重置所有数据（含登录信息）',
                                    style: style,
                                  ),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                    ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }
}
