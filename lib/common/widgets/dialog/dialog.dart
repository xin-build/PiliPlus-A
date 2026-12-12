import 'package:PiliPlus/utils/app_theme_icons.dart';
import 'package:PiliPlus/utils/design_style.dart';
import 'package:PiliPlus/utils/motion_utils.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

Future<bool> showConfirmDialog({
  required BuildContext context,
  required Widget title,
  Widget? content,
  // @Deprecated('use `bool result = await showConfirmDialog()` instead')
  VoidCallback? onConfirm,
}) async {
  return await showDesignDialog<bool>(
        context: context,
        builder: (context) {
          final tokens = AppDesign.of(context);
          final cs = Theme.of(context).colorScheme;
          void cancel() => Get.back<bool>();
          void confirm() {
            Get.back<bool>(result: true);
            onConfirm?.call();
          }

          final List<Widget> actions;
          if (tokens.isMiuix) {
            actions = [
              SizedBox(
                width: 112,
                child: DesignInteractive(
                  onTap: cancel,
                  backgroundColor: tokens.elevatedFillColor,
                  shape: const RoundedSuperellipseBorder(
                    borderRadius: BorderRadius.all(Radius.circular(14)),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    child: Center(
                      child: Text(
                        '取消',
                        style: TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w600,
                          color: cs.onSurface,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              SizedBox(
                width: 112,
                child: DesignInteractive(
                  onTap: confirm,
                  backgroundColor: cs.primary,
                  shape: const RoundedSuperellipseBorder(
                    borderRadius: BorderRadius.all(Radius.circular(14)),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    child: Center(
                      child: Text(
                        '确认',
                        style: TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w600,
                          color: cs.onPrimary,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ];
          } else if (tokens.isFluent) {
            actions = [
              DesignInteractive(
                onTap: confirm,
                backgroundColor: cs.primary,
                shape: const RoundedRectangleBorder(
                  borderRadius: BorderRadius.all(Radius.circular(4)),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 20,
                    vertical: 7,
                  ),
                  child: Text(
                    '确认',
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: cs.onPrimary,
                    ),
                  ),
                ),
              ),
              DesignInteractive(
                onTap: cancel,
                backgroundColor: tokens.cardColor,
                shape: RoundedRectangleBorder(
                  borderRadius: const BorderRadius.all(Radius.circular(4)),
                  side: BorderSide(color: tokens.hairlineColor),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 20,
                    vertical: 7,
                  ),
                  child: Text(
                    '取消',
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w500,
                      color: cs.onSurface,
                    ),
                  ),
                ),
              ),
            ];
          } else {
            actions = [
              TextButton(
                onPressed: cancel,
                child: Text('取消', style: TextStyle(color: cs.outline)),
              ),
              TextButton(onPressed: confirm, child: const Text('确认')),
            ];
          }

          return DesignAlertDialog(
            title: title,
            content: content,
            centerMiuixTitle: true,
            maxWidth: tokens.isMiuix ? 380 : 420,
            actions: actions,
          );
        },
      ) ??
      false;
}

Widget _statusItem({
  required bool enabled,
  required String text,
  required VoidCallback onTap,
}) {
  return Builder(
    builder: (context) {
      final cs = ColorScheme.of(context);
      return ListTile(
        dense: true,
        enabled: enabled,
        title: Padding(
          padding: const EdgeInsets.only(left: 10),
          child: Text(
            '标记为 $text',
            style: const TextStyle(fontSize: 14),
          ),
        ),
        trailing: !enabled
            ? DesignThemeIcon(
                role: AppIconRole.check,
                size: 20,
                color: cs.primary,
              )
            : null,
        onTap: onTap,
      );
    },
  );
}

void showPgcFollowDialog({
  required BuildContext context,
  required String type,
  required int followStatus,
  required ValueChanged<int> onUpdateStatus,
}) {
  AppMotion.showAnimatedDialog(
    context: context,
    builder: (context) {
      final tokens = AppDesign.of(context);
      return SimpleDialog(
        clipBehavior: Clip.hardEdge,
        backgroundColor: tokens.isMaterial ? null : tokens.cardColor,
        surfaceTintColor: Colors.transparent,
        shape: tokens.cardShape(
          radius: tokens.isFluent ? 8 : (tokens.isMiuix ? 24 : 20),
        ),
        contentPadding: const EdgeInsets.symmetric(vertical: 12),
        children: [
          ...const [
            (followStatus: 3, title: '看过'),
            (followStatus: 2, title: '在看'),
            (followStatus: 1, title: '想看'),
          ].map(
            (item) => _statusItem(
              enabled: followStatus != item.followStatus,
              text: item.title,
              onTap: () {
                Get.back();
                onUpdateStatus(item.followStatus);
              },
            ),
          ),
          ListTile(
            dense: true,
            title: Padding(
              padding: const EdgeInsets.only(left: 10),
              child: Text(
                '取消$type',
                style: const TextStyle(fontSize: 14),
              ),
            ),
            onTap: () {
              Get.back();
              onUpdateStatus(-1);
            },
          ),
        ],
      );
    },
  );
}
