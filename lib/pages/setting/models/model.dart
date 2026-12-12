import 'package:PiliPlus/models/common/enum_with_label.dart';
import 'package:PiliPlus/pages/setting/widgets/normal_item.dart';
import 'package:PiliPlus/pages/setting/widgets/popup_item.dart';
import 'package:PiliPlus/pages/setting/widgets/select_dialog.dart';
import 'package:PiliPlus/pages/setting/widgets/switch_item.dart';
import 'package:PiliPlus/utils/app_theme_icons.dart';
import 'package:PiliPlus/utils/design_style.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:flutter/services.dart' show FilteringTextInputFormatter;
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:material_ui/material_ui.dart' hide PopupMenuItemSelected;

@immutable
sealed class SettingsModel {
  final String? subtitle;
  final Widget? leading;
  final EdgeInsetsGeometry? contentPadding;
  final TextStyle? titleStyle;

  String? get title;
  Widget get widget;
  String get effectiveTitle;
  String? get effectiveSubtitle;

  const SettingsModel({
    this.subtitle,
    this.leading,
    this.contentPadding,
    this.titleStyle,
  });
}

/// 分组小标题：用于对设置页内部功能块做清晰视觉分区
class SectionModel extends SettingsModel {
  @override
  final String title;

  const SectionModel({
    required this.title,
    super.subtitle,
    super.leading,
    super.contentPadding,
    super.titleStyle,
  });

  @override
  String get effectiveTitle => title;

  @override
  String? get effectiveSubtitle => subtitle;

  @override
  Widget get widget => Builder(
        builder: (context) {
          final theme = Theme.of(context);
          final cs = theme.colorScheme;
          return Padding(
            padding: contentPadding ?? const EdgeInsets.fromLTRB(16, 16, 16, 4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Divider(
                  height: 1,
                  thickness: 0.6,
                  color: cs.outlineVariant.withValues(alpha: 0.45),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    if (leading != null) ...[
                      IconTheme(
                        data: IconThemeData(size: 16, color: cs.primary),
                        child: DesignThemeIcon.adapt(
                          leading!,
                          size: 16,
                          color: cs.primary,
                        ),
                      ),
                      const SizedBox(width: 6),
                    ],
                    Expanded(
                      child: Text(
                        title,
                        style:
                            titleStyle ??
                            theme.textTheme.labelLarge?.copyWith(
                              color: cs.primary,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 0.3,
                            ),
                      ),
                    ),
                  ],
                ),
                if (subtitle != null && subtitle!.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    subtitle!,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: cs.outline,
                    ),
                  ),
                ],
              ],
            ),
          );
        },
      );
}

class SplitModel extends SettingsModel {
  const SplitModel({
    super.contentPadding,
    super.titleStyle,
    required this.normalModel,
    required this.switchModel,
  });

  @override
  String? get effectiveSubtitle => normalModel.effectiveSubtitle;

  @override
  String get effectiveTitle => normalModel.effectiveTitle;

  @override
  String? get title => normalModel.title;

  final NormalModel normalModel;

  final SwitchModel switchModel;

  @override
  Widget get widget => SetSwitchItem(
    title: effectiveTitle,
    subtitle: normalModel.subtitle,
    getSubtitle: normalModel.getSubtitle,
    setKey: switchModel.setKey,
    defaultVal: switchModel.defaultVal,
    onChanged: switchModel.onChanged,
    needReboot: switchModel.needReboot,
    leading: normalModel.leading,
    onTap: switchModel.onTap,
    contentPadding: contentPadding,
    titleStyle: titleStyle,
    isSplit: true,
  );
}

class PopupModel<T extends EnumWithLabel> extends SettingsModel {
  const PopupModel({
    required this.title,
    super.leading,
    super.contentPadding,
    super.titleStyle,
    required this.value,
    required this.items,
    required this.onSelected,
  });

  @override
  String? get effectiveSubtitle => null;

  @override
  String get effectiveTitle => title;

  @override
  final String title;

  final ValueGetter<T> value;
  final Iterable<T> items;
  final PopupMenuItemSelected<T> onSelected;

  @override
  Widget get widget => PopupListTile<T>(
    safeArea: false,
    leading: leading,
    title: Text(title),
    value: () {
      final v = value();
      return (v, v.label);
    },
    itemBuilder: (_) => enumItemBuilder(items),
    onSelected: onSelected,
  );
}

class NormalModel extends SettingsModel {
  @override
  final String? title;
  final ValueGetter<String>? getTitle;
  final ValueGetter<String>? getSubtitle;
  final Widget Function(ThemeData theme)? getTrailing;
  final void Function(BuildContext context, VoidCallback setState)? onTap;

  const NormalModel({
    super.subtitle,
    super.leading,
    super.contentPadding,
    super.titleStyle,
    this.title,
    this.getTitle,
    this.getSubtitle,
    this.getTrailing,
    this.onTap,
  }) : assert(title != null || getTitle != null);

  const NormalModel.split({
    super.subtitle,
    super.leading,
    super.contentPadding,
    super.titleStyle,
    this.title,
    this.getTitle,
    this.getSubtitle,
    this.getTrailing,
  }) : onTap = null,
       assert(title != null || getTitle != null);

  @override
  String get effectiveTitle => title ?? getTitle!();
  @override
  String? get effectiveSubtitle => subtitle ?? getSubtitle?.call();

  @override
  Widget get widget => NormalItem(
    title: title,
    getTitle: getTitle,
    subtitle: subtitle,
    getSubtitle: getSubtitle,
    leading: leading,
    getTrailing: getTrailing,
    onTap: onTap,
    contentPadding: contentPadding,
    titleStyle: titleStyle,
  );
}

class SwitchModel extends SettingsModel {
  @override
  final String? title;
  final String setKey;
  final bool defaultVal;
  final ValueChanged<bool>? onChanged;
  final bool needReboot;
  final void Function(BuildContext context)? onTap;

  const SwitchModel({
    super.subtitle,
    super.leading,
    super.contentPadding,
    super.titleStyle,
    required String this.title,
    required this.setKey,
    this.defaultVal = false,
    this.onChanged,
    this.needReboot = false,
    this.onTap,
  });

  const SwitchModel.split({
    required this.setKey,
    this.defaultVal = false,
    this.needReboot = false,
    this.onChanged,
    this.onTap,
  }) : title = null;

  @override
  String get effectiveTitle => title!;
  @override
  String? get effectiveSubtitle => subtitle;

  @override
  Widget get widget => SetSwitchItem(
    title: title!,
    subtitle: subtitle,
    setKey: setKey,
    defaultVal: defaultVal,
    onChanged: onChanged,
    needReboot: needReboot,
    leading: leading,
    onTap: onTap,
    contentPadding: contentPadding,
    titleStyle: titleStyle,
  );
}

SettingsModel getBanWordModel({
  required String title,
  required String key,
  required ValueChanged<RegExp> onChanged,
  String? banScope,
}) {
  String banWord = GStorage.setting.get(key, defaultValue: '');
  return NormalModel(
    leading: const Icon(Icons.filter_alt_outlined),
    title: title,
    getSubtitle: () {
      final subtitle = banWord.isEmpty ? "点击添加" : banWord;
      if (banScope != null) {
        return '作用域: $banScope\n$subtitle';
      }
      return subtitle;
    },
    onTap: (context, setState) {
      String editValue = banWord;
      showDesignDialog(
        context: context,
        builder: (dialogCtx) => DesignAlertDialog(
          titleIconRole: AppIconRole.filter,
          title: Text(title),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('使用|隔开，如：尝试|测试'),
                TextFormField(
                  autofocus: true,
                  initialValue: editValue,
                  textInputAction: TextInputAction.newline,
                  minLines: 1,
                  maxLines: 4,
                  onChanged: (value) => editValue = value,
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: Navigator.of(dialogCtx).pop,
              child: Text(
                '取消',
                style: TextStyle(color: ColorScheme.of(dialogCtx).outline),
              ),
            ),
            TextButton(
              child: const Text('保存'),
              onPressed: () {
                final RegExp regExp;
                try {
                  regExp = RegExp(editValue, caseSensitive: false);
                } catch (e) {
                  SmartDialog.showToast('正则表达式格式错误: $e');
                  return;
                }
                Navigator.of(dialogCtx).pop();
                banWord = editValue;
                setState();
                onChanged(regExp);
                SmartDialog.showToast('已保存');
                GStorage.setting.put(key, banWord);
              },
            ),
          ],
        ),
      );
    },
  );
}

SettingsModel getVideoFilterSelectModel({
  required String title,
  String? subtitle,
  String? suffix,
  String Function()? getSuffix,
  required String key,
  required List<int> values,
  int defaultValue = 0,
  bool isFilter = true,
  String? filterScope,
  ValueChanged<int>? onChanged,
}) {
  assert(!isFilter || onChanged != null);
  final raw = GStorage.setting.get(key, defaultValue: defaultValue);
  int value = raw is num ? raw.toInt() : defaultValue;
  String effectiveSuffix() => getSuffix?.call() ?? suffix ?? '';
  return NormalModel(
    title: '$title${isFilter ? '过滤' : ''}',
    leading: const Icon(Icons.timelapse_outlined),
    subtitle: subtitle,
    getSubtitle: subtitle == null
        ? () {
            final curSuffix = effectiveSuffix();
            if (isFilter) {
              final subtitle = '过滤掉$title小于「$value$curSuffix」的视频';
              if (filterScope != null) {
                return '作用域: $filterScope\n$subtitle';
              }
              return subtitle;
            }
            return '当前$title:「$value$curSuffix」';
          }
        : null,
    onTap: (context, setState) async {
      final curSuffix = effectiveSuffix();
      final options = values.toList();
      if (!options.contains(value)) {
        options.add(value);
      }
      options.sort();
      var result = await showDesignDialog<int>(
        context: context,
        builder: (context) => SelectDialog<int>(
          title: '选择$title${isFilter ? '（0即不过滤）' : ''}',
          value: value,
          values: options
              .map(
                (e) => (e, curSuffix.isEmpty ? e.toString() : '$e $curSuffix'),
              )
              .toList()
            ..add((-1, '自定义')),
        ),
      );
      if (result != null) {
        if (result == -1 && context.mounted) {
          String valueStr = '';
          await showDesignDialog(
            context: context,
            builder: (dialogCtx) => DesignAlertDialog(
              titleIconRole: AppIconRole.tune,
              title: Text('自定义$title'),
              content: SingleChildScrollView(
                child: TextField(
                  autofocus: true,
                  onChanged: (value) => valueStr = value,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: InputDecoration(
                    suffixText: curSuffix.isEmpty ? null : curSuffix,
                  ),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: Navigator.of(dialogCtx).pop,
                  child: Text(
                    '取消',
                    style: TextStyle(color: ColorScheme.of(dialogCtx).outline),
                  ),
                ),
                TextButton(
                  onPressed: () {
                    final parsed = int.tryParse(valueStr.trim());
                    if (parsed == null || (isFilter ? parsed < 0 : parsed <= 0)) {
                      SmartDialog.showToast(
                        isFilter ? '请输入非负整数' : '请输入大于0的整数',
                      );
                      return;
                    }
                    result = parsed;
                    Navigator.of(dialogCtx).pop();
                  },
                  child: const Text('确定'),
                ),
              ],
            ),
          );
        }
        if (result != -1) {
          value = result!;
          setState();
          onChanged?.call(value);
          GStorage.setting.put(key, value);
        }
      }
    },
  );
}
