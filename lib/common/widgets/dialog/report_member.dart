import 'package:PiliPlus/common/widgets/button/icon_button.dart';
import 'package:PiliPlus/http/member.dart';
import 'package:PiliPlus/utils/app_theme_icons.dart';
import 'package:PiliPlus/utils/design_style.dart';
import 'package:PiliPlus/utils/extension/theme_ext.dart';
import 'package:PiliPlus/utils/theme_utils.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:material_design_icons_flutter/material_design_icons_flutter.dart';
import 'package:material_ui/material_ui.dart';

const _reason = ['头像违规', '昵称违规', '签名违规'];

const _reasonV2 = ['色情低俗', '不实信息', '违禁', '人身攻击', '赌博诈骗', '违规引流外链'];

Future<void> showMemberReportDialog(
  BuildContext context, {
  required Object? name,
  required Object mid,
}) {
  final Set<int> reason = {};
  int? reasonV2;

  return showDesignDialog(
    context: context,
    builder: (context) {
      final theme = Theme.of(context);
      return DesignAlertDialog(
        contentPadding: const EdgeInsets.symmetric(vertical: 16),
        title: Row(
          crossAxisAlignment: .start,
          children: [
            Expanded(
              child: Column(
                spacing: 4,
                crossAxisAlignment: .start,
                children: [
                  Text(
                    '举报: $name',
                    style: const TextStyle(fontSize: 18),
                  ),
                  Text('uid: $mid', style: theme.textTheme.bodyMedium),
                ],
              ),
            ),
            iconButton(
              iconSize: 21,
              tooltip: '网页举报',
              onPressed: () => Get.toNamed(
                '/webview',
                parameters: {
                  'url':
                      'https://account.bilibili.com/h5/account-h5/gr/report?navhide=1&targetmid=$mid&${ThemeUtils.themeUrl(theme.isDark)}',
                },
              ),
              icon: DesignThemeIcon.adapt(const Icon(MdiIcons.web)),
            ),
          ],
        ),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: .min,
            crossAxisAlignment: .start,
            children: [
              const Padding(
                padding: .only(left: 18),
                child: Text('举报内容（必选，可多选）'),
              ),
              ...List.generate(
                3,
                (index) => Builder(
                  builder: (context) {
                    final checked = reason.contains(index + 1);
                    return ListTile(
                      dense: true,
                      minTileHeight: 40,
                      onTap: () {
                        if (!checked) {
                          reason.add(index + 1);
                        } else {
                          reason.remove(index + 1);
                        }
                        (context as Element).markNeedsBuild();
                      },
                      title: Row(
                        spacing: 8,
                        children: [
                          DesignThemeIcon(
                            role: checked
                                ? AppIconRole.checkboxChecked
                                : AppIconRole.checkboxUnchecked,
                            selected: checked,
                            size: 22,
                            icon: checked
                                ? Icons.check_box
                                : Icons.check_box_outline_blank,
                            color: checked
                                ? theme.colorScheme.primary
                                : theme.colorScheme.onSurfaceVariant,
                          ),
                          Expanded(
                            child: Text(
                              _reason[index],
                              style: const TextStyle(fontSize: 14),
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
              const Padding(
                padding: .only(left: 18),
                child: Text('举报理由（单选，非必选）'),
              ),
              Builder(
                builder: (context) => Column(
                  crossAxisAlignment: .start,
                  children: List.generate(
                    _reasonV2.length,
                    (index) {
                      final checked = index == reasonV2;
                      return ListTile(
                        dense: true,
                        minTileHeight: 40,
                        onTap: () {
                          if (checked) {
                            reasonV2 = null;
                          } else {
                            reasonV2 = index;
                          }
                          (context as Element).markNeedsBuild();
                        },
                        title: Row(
                          spacing: 8,
                          children: [
                            DesignThemeIcon(
                              role: checked ? AppIconRole.radioChecked : null,
                              selected: checked,
                              size: 22,
                              icon: checked
                                  ? Icons.radio_button_checked
                                  : Icons.radio_button_off,
                              color: checked
                                  ? theme.colorScheme.primary
                                  : theme.colorScheme.onSurfaceVariant,
                            ),
                            Expanded(
                              child: Text(
                                _reasonV2[index],
                                style: const TextStyle(fontSize: 14),
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: Get.back,
            child: Text(
              '取消',
              style: TextStyle(color: theme.colorScheme.outline),
            ),
          ),
          TextButton(
            onPressed: () {
              if (reason.isEmpty) {
                SmartDialog.showToast('至少选择一项作为举报内容');
              } else {
                Get.back();
                MemberHttp.reportMember(
                  mid,
                  reason: reason.join(','),
                  reasonV2: reasonV2 != null ? reasonV2! + 1 : null,
                );
              }
            },
            child: const Text('确定'),
          ),
        ],
      );
    },
  );
}
