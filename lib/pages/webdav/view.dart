import 'package:PiliPlus/common/style.dart';
import 'package:PiliPlus/common/widgets/multitask/multitask_overlay.dart';
import 'package:PiliPlus/common/widgets/scaffold/simple_scaffold.dart';
import 'package:PiliPlus/common/widgets/view_insets_safe_area.dart';
import 'package:PiliPlus/pages/webdav/webdav.dart';
import 'package:PiliPlus/services/background_task_service.dart';
import 'package:PiliPlus/utils/app_theme_icons.dart';
import 'package:PiliPlus/utils/design_style.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:material_ui/material_ui.dart';

class WebDavSettingPage extends StatefulWidget {
  const WebDavSettingPage({
    super.key,
    this.showAppBar = true,
  });

  final bool showAppBar;

  @override
  State<WebDavSettingPage> createState() => _WebDavSettingPageState();
}

class _WebDavSettingPageState extends State<WebDavSettingPage> {
  final _uriCtr = TextEditingController(text: Pref.webdavUri);
  final _usernameCtr = TextEditingController(text: Pref.webdavUsername);
  final _passwordCtr = TextEditingController(text: Pref.webdavPassword);
  final _directoryCtr = TextEditingController(text: Pref.webdavDirectory);
  bool _obscureText = true;

  @override
  void dispose() {
    _uriCtr.dispose();
    _usernameCtr.dispose();
    _passwordCtr.dispose();
    _directoryCtr.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final showAppBar = widget.showAppBar;
    final padding = MediaQuery.viewPaddingOf(context);
    return SimpleScaffold(
      appBar: showAppBar
          ? AppBar(
              title: const Text('WebDAV 设置'),
              actions: const [MultitaskAppBarAction(), SizedBox(width: 6)],
            )
          : null,
      body: ViewInsetsSafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final theme = Theme.of(context);
            final cs = theme.colorScheme;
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
                showAppBar ? 12 : 20,
                rPad,
                padding.bottom + 100,
              ),
              children: [
                Card(
                  elevation: 0,
                  margin: EdgeInsets.zero,
                  color: cs.surfaceContainerLow,
                  shape: RoundedRectangleBorder(
                    borderRadius: const BorderRadius.all(Radius.circular(18)),
                    side: BorderSide(
                      color: cs.outlineVariant.withValues(alpha: 0.35),
                    ),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            DesignThemeIcon(
                              role: AppIconRole.webdav,
                              color: cs.primary,
                            ),
                            const SizedBox(width: 8),
                            Text(
                              'WebDAV 服务器凭据',
                              style: theme.textTheme.titleSmall?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        TextField(
                          controller: _uriCtr,
                          decoration: const InputDecoration(
                            labelText: '地址',
                            prefixIcon: DesignThemeIcon(role: AppIconRole.link),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.all(
                                Radius.circular(12),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 14),
                        TextField(
                          controller: _usernameCtr,
                          decoration: const InputDecoration(
                            labelText: '用户',
                            prefixIcon: DesignThemeIcon(role: AppIconRole.mine),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.all(
                                Radius.circular(12),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 14),
                        TextField(
                          controller: _passwordCtr,
                          autofillHints: const [AutofillHints.password],
                          decoration: InputDecoration(
                            labelText: '密码',
                            prefixIcon: const DesignThemeIcon(
                              role: AppIconRole.lock,
                            ),
                            border: const OutlineInputBorder(
                              borderRadius: BorderRadius.all(
                                Radius.circular(12),
                              ),
                            ),
                            suffixIcon: IconButton(
                              onPressed: () =>
                                  setState(() => _obscureText = !_obscureText),
                              icon: DesignThemeIcon(
                                role: _obscureText
                                    ? AppIconRole.visibility
                                    : AppIconRole.visibilityOff,
                                selected: _obscureText,
                              ),
                            ),
                          ),
                          obscureText: _obscureText,
                        ),
                        const SizedBox(height: 14),
                        TextField(
                          controller: _directoryCtr,
                          decoration: const InputDecoration(
                            labelText: '路径',
                            prefixIcon: DesignThemeIcon(
                              role: AppIconRole.folder,
                            ),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.all(
                                Radius.circular(12),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Card(
                  elevation: 0,
                  margin: EdgeInsets.zero,
                  color: cs.surfaceContainerLow,
                  shape: RoundedRectangleBorder(
                    borderRadius: const BorderRadius.all(Radius.circular(18)),
                    side: BorderSide(
                      color: cs.outlineVariant.withValues(alpha: 0.35),
                    ),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            DesignThemeIcon(
                              role: AppIconRole.sync,
                              color: cs.primary,
                            ),
                            const SizedBox(width: 8),
                            Text(
                              '云端同步与恢复',
                              style: theme.textTheme.titleSmall?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Expanded(
                              child: FilledButton.tonalIcon(
                                style: FilledButton.styleFrom(
                                  shape: const RoundedRectangleBorder(
                                    borderRadius: Style.mdRadius,
                                  ),
                                ),
                                onPressed: () async {
                                  try {
                                    await BackgroundTaskService.to
                                        .showSuspendableProgressDialog<void>(
                                      title: '备份设置至 WebDAV',
                                      kind: BackgroundTaskKind.webdavSync,
                                      initialDetail: '正在打包并上传本地配置...',
                                      returnRoute: '/webdav',
                                      cancellable: false,
                                      task: (_) => WebDav().backup(),
                                    );
                                  } catch (_) {}
                                },
                                icon: const DesignThemeIcon(
                                  role: AppIconRole.upload,
                                  size: 18,
                                ),
                                label: const Text('备份设置'),
                              ),
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              child: FilledButton.tonalIcon(
                                style: FilledButton.styleFrom(
                                  shape: const RoundedRectangleBorder(
                                    borderRadius: Style.mdRadius,
                                  ),
                                ),
                                onPressed: () async {
                                  try {
                                    await BackgroundTaskService.to
                                        .showSuspendableProgressDialog<void>(
                                      title: '从 WebDAV 恢复设置',
                                      kind: BackgroundTaskKind.webdavSync,
                                      initialDetail: '正在拉取云端备份配置...',
                                      returnRoute: '/webdav',
                                      cancellable: false,
                                      task: (_) => WebDav().restore(),
                                    );
                                  } catch (_) {}
                                },
                                icon: const DesignThemeIcon(
                                  role: AppIconRole.download,
                                  size: 18,
                                ),
                                label: const Text('恢复设置'),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
      fab: Padding(
        padding: .only(
          right: kFloatingActionButtonMargin + (showAppBar ? padding.right : 0),
          bottom: kFloatingActionButtonMargin + padding.bottom,
        ),
        child: ViewInsetsSafeArea(
          child: DesignFab(
            tooltip: '保存',
            child: const DesignThemeIcon(role: AppIconRole.storage),
            onPressed: () async {
              await GStorage.setting.putAll({
                SettingBoxKey.webdavUri: _uriCtr.text,
                SettingBoxKey.webdavUsername: _usernameCtr.text,
                SettingBoxKey.webdavPassword: _passwordCtr.text,
                SettingBoxKey.webdavDirectory: _directoryCtr.text,
              });
              if (_uriCtr.text.isEmpty) {
                return;
              }
              try {
                final res = await BackgroundTaskService.to
                    .showSuspendableProgressDialog(
                  title: '连接 WebDAV 服务器',
                  subtitle: _uriCtr.text.trim(),
                  kind: BackgroundTaskKind.webdavSync,
                  initialDetail: '正在校验账号与云端目录...',
                  returnRoute: '/webdav',
                  cancellable: false,
                  task: (_) => WebDav().init(),
                );
                if (res == null) return;
                if (res.first) {
                  SmartDialog.showToast('配置成功');
                } else {
                  SmartDialog.showToast('配置失败: ${res.second}');
                }
              } catch (e) {
                SmartDialog.showToast('配置失败: ${e.toString()}');
                return;
              }
            },
          ),
        ),
      ),
    );
  }
}
