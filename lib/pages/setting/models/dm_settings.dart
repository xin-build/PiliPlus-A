import 'dart:math' show max;

import 'package:PiliPlus/common/widgets/custom_icon.dart';
import 'package:PiliPlus/pages/setting/common_setting.dart';
import 'package:PiliPlus/models/common/setting_type.dart';
import 'package:PiliPlus/pages/setting/models/model.dart';
import 'package:PiliPlus/router/app_page.dart';
import 'package:PiliPlus/utils/app_theme_icons.dart';
import 'package:PiliPlus/utils/design_style.dart';
import 'package:PiliPlus/utils/extension/num_ext.dart';
import 'package:PiliPlus/utils/filtering_text.dart';
import 'package:PiliPlus/utils/platform_utils.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:material_design_icons_flutter/material_design_icons_flutter.dart';
import 'package:material_ui/material_ui.dart' hide RefreshIndicator;

List<SettingsModel> get dmSettings => [
  const SectionModel(
    title: '显示与交互',
    leading: Icon(CustomIcons.dm_settings),
  ),
  const SwitchModel(
    title: '弹幕开关',
    subtitle: '是否展示弹幕',
    leading: Icon(CustomIcons.dm_settings),
    setKey: SettingBoxKey.enableShowDanmaku,
    defaultVal: true,
  ),
  const SwitchModel(
    title: '启用点击弹幕',
    subtitle: '点击弹幕悬停，支持点赞、复制、举报操作（移动端与 PC 端均支持）',
    leading: Icon(Icons.touch_app_outlined),
    setKey: SettingBoxKey.enableTapDm,
    defaultVal: true,
  ),
  if (PlatformUtils.isMobile)
    const SwitchModel(
      title: '双指双击开关弹幕',
      subtitle: '播放页双指双击屏幕快捷开启或关闭弹幕',
      leading: Icon(CustomIcons.dm_settings),
      setKey: SettingBoxKey.enableTwoFingerDoubleTapDm,
      defaultVal: true,
    ),
  const SectionModel(
    title: '样式与智能合并（Pakku）',
    leading: Icon(Icons.merge),
  ),
  NormalModel(
    title: '弹幕行高',
    subtitle: '默认1.6',
    leading: const Icon(CustomIcons.dm_settings),
    getTrailing: (theme) => Text(
      Pref.danmakuLineHeight.toString(),
      style: theme.textTheme.titleSmall,
    ),
    onTap: _showDmHeightDialog,
  ),
  const SwitchModel(
    title: '显示会员彩色弹幕',
    leading: Icon(MdiIcons.gradientHorizontal),
    setKey: SettingBoxKey.showVipDanmaku,
    defaultVal: true,
  ),
  const SwitchModel(
    title: '合并弹幕',
    subtitle: '聚合并计数时间窗口内的相同/相似弹幕（支持 Pakku 智能合并与拼音匹配）',
    leading: Icon(Icons.merge),
    setKey: SettingBoxKey.mergeDanmaku,
    defaultVal: false,
  ),
  NormalModel(
    title: 'Pakku 弹幕合并高阶规则',
    leading: const Icon(Icons.science_outlined),
    getSubtitle: () =>
        '${Pref.danmakuMergeSmart ? '智能合并已开启' : '仅精确相同匹配'} · 窗口 ${Pref.danmakuMergeWindowSec}s · ${Pref.danmakuMergeEnablePinyin ? '含拼音相似' : '不含拼音'}',
    onTap: (context, setState) => pushPage(
      () => const CommonSetting(settingType: SettingType.experimentalSetting),
    )?.whenComplete(setState),
  ),
];

void _showDmHeightDialog(BuildContext context, VoidCallback setState) {
  String danmakuLineHeight = Pref.danmakuLineHeight.toString();
  showDesignDialog(
    context: context,
    builder: (context) => DesignAlertDialog(
      titleIconRole: AppIconRole.danmaku,
      title: const Text('弹幕行高'),
      content: TextFormField(
        autofocus: true,
        initialValue: danmakuLineHeight,
        keyboardType: const .numberWithOptions(decimal: true),
        onChanged: (value) => danmakuLineHeight = value,
        inputFormatters: FilteringText.decimal,
      ),
      actions: [
        TextButton(
          onPressed: Get.back,
          child: Text(
            '取消',
            style: TextStyle(color: ColorScheme.of(context).outline),
          ),
        ),
        TextButton(
          onPressed: () async {
            final parsed = double.tryParse(danmakuLineHeight.trim());
            if (parsed == null || !parsed.isFinite || parsed < 1.0 || parsed > 5.0) {
              SmartDialog.showToast('请输入 1.0~5.0 之间的数值');
              return;
            }
            final val = max(1.0, parsed.toPrecision(1));
            Get.back();
            await GStorage.setting.put(SettingBoxKey.danmakuLineHeight, val);
            setState();
          },
          child: const Text('确定'),
        ),
      ],
    ),
  );
}
