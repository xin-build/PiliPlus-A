import 'dart:math';

import 'package:PiliPlus/common/widgets/flutter/list_tile.dart';
import 'package:PiliPlus/common/widgets/scaffold/simple_scaffold.dart';
import 'package:PiliPlus/pages/setting/widgets/setting_ui_kit.dart';
import 'package:PiliPlus/pages/setting/widgets/switch_item.dart';
import 'package:PiliPlus/utils/app_theme_icons.dart';
import 'package:PiliPlus/utils/design_style.dart';
import 'package:PiliPlus/utils/filtering_text.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:hive_ce/hive.dart';
import 'package:material_ui/material_ui.dart' hide ListTile;

class PlaySpeedPage extends StatefulWidget {
  const PlaySpeedPage({super.key});

  @override
  State<PlaySpeedPage> createState() => _PlaySpeedPageState();
}

class _PlaySpeedPageState extends State<PlaySpeedPage> {
  late double playSpeedDefault = Pref.playSpeedDefault;
  late double longPressSpeedDefault = Pref.longPressSpeedDefault;
  late List<double> speedList = Pref.speedList;
  late bool enableAutoLongPressSpeed = Pref.enableAutoLongPressSpeed;
  List<({int id, String title, Icon icon})> sheetMenu = [
    (
      id: 1,
      title: '设置为默认倍速',
      icon: const Icon(Icons.speed, size: 21),
    ),
    (
      id: 2,
      title: '设置为默认长按倍速',
      icon: const Icon(Icons.speed_sharp, size: 21),
    ),
    (
      id: -1,
      title: '删除该项',
      icon: const Icon(Icons.delete_outline, size: 21),
    ),
  ];

  Box video = GStorage.video;

  void onAddSpeed() {
    String initialValue = '';
    showDesignDialog(
      context: context,
      builder: (context) => DesignAlertDialog(
        titleIconRole: AppIconRole.speed,
        title: const Text('添加倍速'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 8),
            TextFormField(
              autofocus: true,
              initialValue: initialValue,
              keyboardType: const .numberWithOptions(decimal: true),
              decoration: const InputDecoration(
                labelText: '自定义倍速 (0.1 ~ 16.0)',
                border: OutlineInputBorder(),
                isDense: true,
              ),
              onChanged: (value) => initialValue = value,
              inputFormatters: FilteringText.decimal,
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: Get.back,
            child: Text(
              '取消',
              style: TextStyle(color: Theme.of(context).colorScheme.outline),
            ),
          ),
          FilledButton(
            onPressed: () {
              final val = double.tryParse(initialValue.trim());
              if (val == null || !val.isFinite || val <= 0 || val > 16.0) {
                SmartDialog.showToast('请输入 0 ~ 16 之间的有效倍速');
                return;
              }
              if (speedList.contains(val)) {
                SmartDialog.showToast('该倍速已存在');
              } else {
                Get.back();
                speedList
                  ..add(val)
                  ..sort();
                video.put(VideoBoxKey.speedsList, speedList);
                setState(() {});
              }
            },
            child: const Text('确认'),
          ),
        ],
      ),
    );
  }

  void showBottomSheet(ThemeData theme, int index) {
    showModalBottomSheet(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      clipBehavior: Clip.hardEdge,
      constraints: BoxConstraints(
        maxWidth: min(640, MediaQuery.shortestSideOf(context)),
      ),
      builder: (context) {
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 10),
            ...sheetMenu.map(
              (item) => ListTile(
                enabled: !(enableAutoLongPressSpeed && item.id == 2),
                onTap: () {
                  Get.back();
                  menuAction(index, item.id);
                },
                minLeadingWidth: 0,
                iconColor: theme.colorScheme.onSurface,
                leading: item.icon,
                title: Text(
                  item.title,
                  style: const TextStyle(fontSize: 14),
                ),
              ),
            ),
            SizedBox(height: 25 + MediaQuery.viewPaddingOf(context).bottom),
          ],
        );
      },
    );
  }

  void menuAction(int index, int id) {
    final double speed = speedList[index];
    if (id == 1) {
      playSpeedDefault = speed;
      video.put(VideoBoxKey.playSpeedDefault, playSpeedDefault);
    } else if (id == 2) {
      longPressSpeedDefault = speed;
      video.put(VideoBoxKey.longPressSpeedDefault, longPressSpeedDefault);
    } else if (id == -1) {
      if ([1.0, playSpeedDefault, longPressSpeedDefault].contains(speed)) {
        SmartDialog.showToast('不支持删除默认倍速');
        return;
      }
      speedList.removeAt(index);
      video.put(VideoBoxKey.speedsList, speedList);
    }
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return SimpleScaffold(
      appBar: AppBar(
        title: const Text('倍速设置'),
        actions: [
          TextButton(
            onPressed: () async {
              await video.delete(VideoBoxKey.speedsList);
              speedList = Pref.speedList;
              setState(() {});
            },
            child: const Text('重置'),
          ),
          const SizedBox(width: 12),
        ],
      ),
      body: SettingResponsiveBody(
        children: [
          const SettingBannerCard(
            icon: Icons.speed_rounded,
            title: '播放速度与手势快放配置',
            subtitle: '点击下方任意倍速标签即可设置为默认倍速、长按倍速或移除自定义倍速项。',
          ),
          const SettingSectionHeader(
            title: '默认与手势倍速',
            icon: Icons.tune_rounded,
          ),
          SettingGroupCard(
            children: [
              ListTile(
                leading: const SettingIconBadge(icon: Icons.play_circle_outline),
                title: const Text('默认倍速'),
                trailing: Text(
                  '${playSpeedDefault}x',
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: cs.primary,
                  ),
                ),
              ),
              SetSwitchItem(
                title: '动态长按倍速',
                subtitle: '根据默认倍速长按时自动双倍',
                setKey: SettingBoxKey.enableAutoLongPressSpeed,
                defaultVal: enableAutoLongPressSpeed,
                onChanged: (val) =>
                    setState(() => enableAutoLongPressSpeed = val),
              ),
              SetSwitchItem(
                title: '上滑锁定倍速',
                subtitle: '长按视频快放期间手指上滑即可锁定当前倍速，松手保持不恢复',
                setKey: SettingBoxKey.enableSwipeUpSpeedLock,
                defaultVal: Pref.enableSwipeUpSpeedLock,
              ),
              if (!enableAutoLongPressSpeed)
                ListTile(
                  leading: const SettingIconBadge(icon: Icons.fast_forward_rounded),
                  title: const Text('默认长按倍速'),
                  trailing: Text(
                    '${longPressSpeedDefault}x',
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: cs.primary,
                    ),
                  ),
                ),
            ],
          ),
          SettingSectionHeader(
            title: '可选倍速预设 (${speedList.length})',
            icon: Icons.playlist_play_rounded,
            trailing: FilledButton.tonalIcon(
              onPressed: onAddSpeed,
              icon: const Icon(Icons.add, size: 17),
              label: const Text('添加'),
              style: FilledButton.styleFrom(
                visualDensity: VisualDensity.compact,
              ),
            ),
          ),
          SettingGroupCard(
            padding: const EdgeInsets.all(14),
            showDividers: false,
            children: [
              Wrap(
                alignment: WrapAlignment.start,
                spacing: 8,
                runSpacing: 8,
                children: List.generate(
                  speedList.length,
                  (index) {
                    final sp = speedList[index];
                    final isDefault = sp == playSpeedDefault;
                    return ActionChip(
                      avatar: isDefault
                          ? Icon(Icons.star_rounded, size: 16, color: cs.primary)
                          : null,
                      backgroundColor: isDefault
                          ? cs.primaryContainer.withValues(alpha: 0.65)
                          : null,
                      label: Text('${sp}x'),
                      onPressed: () => showBottomSheet(theme, index),
                    );
                  },
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
