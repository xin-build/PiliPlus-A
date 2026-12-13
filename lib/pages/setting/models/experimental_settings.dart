import 'dart:math' as math;

import 'package:PiliPlus/models/common/video/in_app_pip_position.dart';
import 'package:PiliPlus/pages/setting/models/model.dart';
import 'package:PiliPlus/pages/setting/widgets/select_dialog.dart';
import 'package:PiliPlus/services/multitask_window_manager.dart';
import 'package:PiliPlus/utils/app_theme_icons.dart';
import 'package:PiliPlus/utils/design_style.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

String danmakuMergeSensitivityLabel(int level) => switch (level) {
  0 => '严格（标点与大小写归一）',
  2 => '强力聚合（编辑距离 + 拼音近似）',
  _ => '均衡推荐（符号折叠 + 同义与拼音）',
};

List<SettingsModel> get experimentalSettings => [
  const SectionModel(
    title: '多任务与小窗模式',
    subtitle: '仅应用内自由小窗、桌面/系统置顶小窗与画中画协调',
    leading: Icon(Icons.picture_in_picture_alt_rounded),
  ),
  NormalModel(
    title: '小窗运行模式',
    leading: const Icon(Icons.layers_outlined),
    getSubtitle: () {
      final mode = Get.isRegistered<MultitaskWindowManager>()
          ? MultitaskWindowManager.to.windowMode.value
          : MultitaskWindowMode.inApp;
      return '当前：${mode.label} · ${mode.desc}';
    },
    onTap: _showWindowModeDialog,
  ),
  SwitchModel(
    title: '边缘多任务停靠入口',
    subtitle: '在屏幕侧边保留多任务停靠入口，便于随时切回暂存页面或应用内小窗',
    leading: const Icon(Icons.dock_outlined),
    setKey: SettingBoxKey.enableMultitaskDock,
    defaultVal: true,
    onChanged: (value) {
      if (Get.isRegistered<MultitaskWindowManager>()) {
        MultitaskWindowManager.to.setDockTriggerEnabled(value);
      }
    },
  ),
  NormalModel(
    title: '应用内画中画位置与大小',
    leading: const Icon(Icons.picture_in_picture_alt_outlined),
    getSubtitle: () =>
        '当前：${Pref.inAppPipPosition.desc} · 大小 ${(Pref.inAppPipScale * 100).round()}%',
    onTap: showInAppPipPositionDialog,
  ),
  const SwitchModel(
    title: '系统与桌面画中画自动回退',
    subtitle: '当系统 PiP 不可用或受限时，自动平滑回退为应用内可拖拽缩放画中画',
    leading: Icon(Icons.swap_horiz_rounded),
    setKey: SettingBoxKey.autoFallbackPip,
    defaultVal: true,
  ),
  NormalModel(
    title: '管理多任务暂存区与小窗',
    leading: const Icon(Icons.auto_awesome_motion_outlined),
    getSubtitle: () {
      if (!Get.isRegistered<MultitaskWindowManager>()) {
        return '点击展开多任务控制面板';
      }
      final mgr = MultitaskWindowManager.to;
      return '已暂存 ${mgr.dockedTasks.length} 个页面 · 活动小窗 ${mgr.miniWindows.length} 个';
    },
    onTap: (context, setState) {
      if (!Get.isRegistered<MultitaskWindowManager>()) {
        SmartDialog.showToast('多任务管理器尚未初始化');
        return;
      }
      final mgr = MultitaskWindowManager.to;
      showDesignDialog<void>(
        context: context,
        builder: (ctx) => DesignAlertDialog(
          titleIconRole: AppIconRole.multitask,
          title: const Text('多任务与小窗管理'),
          content: SingleChildScrollView(
            child: Text(
              '当前已暂存 ${mgr.dockedTasks.length} 个页面，开启了 ${mgr.miniWindows.length} 个悬浮小窗。',
            ),
          ),
          actions: [
            TextButton(
              onPressed: () {
                mgr.closeAllMiniWindows();
                Navigator.pop(ctx);
                setState();
                SmartDialog.showToast('已关闭全部活动小窗');
              },
              child: const Text('关闭活动小窗'),
            ),
            TextButton(
              onPressed: () {
                Navigator.pop(ctx);
                mgr.isDockExpanded.value = true;
              },
              child: const Text('打开面板'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('完成'),
            ),
          ],
        ),
      );
    },
  ),
  const SectionModel(
    title: 'Pakku 风格弹幕智能合并',
    subtitle: '需配合「弹幕设置 -> 合并弹幕」开启，按时间窗口、字符归一与拼音近似聚合刷屏弹幕',
    leading: Icon(Icons.merge_type_rounded),
  ),
  const SwitchModel(
    title: '启用智能相似弹幕合并',
    subtitle: '自动识别并合并「前方高能」「哈哈」等高频重复弹幕，并在末尾标注合并计数',
    leading: Icon(Icons.auto_fix_high_outlined),
    setKey: SettingBoxKey.danmakuMergeSmart,
    defaultVal: true,
  ),
  NormalModel(
    title: '弹幕合并时间窗口',
    leading: const Icon(Icons.timelapse_outlined),
    getSubtitle: () => '当前窗口：${Pref.danmakuMergeWindowSec} 秒内的相似弹幕将被聚合并计数',
    onTap: _showDanmakuWindowDialog,
  ),
  NormalModel(
    title: '弹幕相似匹配敏感度',
    leading: const Icon(Icons.tune_rounded),
    getSubtitle: () => danmakuMergeSensitivityLabel(Pref.danmakuMergeSensitivity),
    onTap: _showDanmakuSensitivityDialog,
  ),
  const SwitchModel(
    title: '拼音近似音合并',
    subtitle: '针对短词启用普通话声韵母及近音识别，增强谐音重复弹幕聚合效果',
    leading: Icon(Icons.record_voice_over_outlined),
    setKey: SettingBoxKey.danmakuMergeEnablePinyin,
    defaultVal: true,
  ),
  const SectionModel(
    title: 'AI 与实验性功能',
    subtitle: '管理视频 AI 摘要、智能体服务与实验性特性',
    leading: Icon(Icons.psychology_outlined),
  ),
  const SwitchModel(
    title: '启用AI总结',
    subtitle: '视频详情页开启AI总结',
    leading: Icon(Icons.engineering_outlined),
    setKey: SettingBoxKey.enableAi,
    defaultVal: false,
  ),
];

Future<void> _showWindowModeDialog(
  BuildContext context,
  VoidCallback setState,
) async {
  final mgr = MultitaskWindowManager.to;
  final selected = await showDesignDialog<MultitaskWindowMode>(
    context: context,
    builder: (ctx) => SelectDialog<MultitaskWindowMode>(
      title: '选择小窗运行模式',
      value: mgr.windowMode.value,
      values: MultitaskWindowMode.values
          .map((e) => (e, '${e.label} · ${e.desc}'))
          .toList(),
    ),
  );
  if (selected != null) {
    mgr.setWindowMode(selected);
    setState();
    SmartDialog.showToast('已切换为「${selected.label}」');
  }
}

Future<void> _showDanmakuWindowDialog(
  BuildContext context,
  VoidCallback setState,
) async {
  final selected = await showDesignDialog<int>(
    context: context,
    builder: (ctx) => SelectDialog<int>(
      title: '弹幕合并时间窗口',
      value: Pref.danmakuMergeWindowSec,
      values: const [
        (10, '10 秒（短窗口）'),
        (20, '20 秒（标准窗口，推荐）'),
        (30, '30 秒（扩展窗口）'),
        (60, '60 秒（长窗口，适用高密度场景）'),
      ],
    ),
  );
  if (selected != null) {
    await GStorage.setting.put(SettingBoxKey.danmakuMergeWindowSec, selected);
    setState();
  }
}

Future<void> _showDanmakuSensitivityDialog(
  BuildContext context,
  VoidCallback setState,
) async {
  final selected = await showDesignDialog<int>(
    context: context,
    builder: (ctx) => SelectDialog<int>(
      title: '弹幕相似匹配敏感度',
      value: Pref.danmakuMergeSensitivity,
      values: [
        for (int i = 0; i <= 2; i++) (i, danmakuMergeSensitivityLabel(i)),
      ],
    ),
  );
  if (selected != null) {
    await GStorage.setting.put(
      SettingBoxKey.danmakuMergeSensitivity,
      selected,
    );
    setState();
  }
}

/// 交互式预览 + 角落 preset + 自由拖放定位 + 55%~220% 尺寸调节对话框
Future<void> showInAppPipPositionDialog(
  BuildContext context,
  VoidCallback setState,
) async {
  var selectedPos = Pref.inAppPipPosition;
  var scale = Pref.inAppPipScale.clamp(0.55, 2.2);
  var customX = Pref.inAppPipCustomXRatio.clamp(0.0, 1.0);
  var customY = Pref.inAppPipCustomYRatio.clamp(0.0, 1.0);

  final saved = await showDesignDialog<bool>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setDialogState) {
        final theme = Theme.of(ctx);
        final cs = theme.colorScheme;
        final (dotX, dotY) = switch (selectedPos) {
          InAppPipPosition.topLeft => (0.04, 0.08),
          InAppPipPosition.topRight => (0.96, 0.08),
          InAppPipPosition.bottomLeft => (0.04, 0.92),
          InAppPipPosition.bottomRight => (0.96, 0.92),
          InAppPipPosition.rememberLast => (
            customX.clamp(0.04, 0.96),
            customY.clamp(0.08, 0.92),
          ),
        };

        Widget cornerBtn(InAppPipPosition pos, String label, Alignment align) {
          final active = selectedPos == pos;
          return Align(
            alignment: align,
            child: InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: () => setDialogState(() {
                selectedPos = pos;
                customX = pos.isLeft ? 0.0 : 1.0;
                customY = pos.isTop ? 0.0 : 1.0;
              }),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 160),
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: active ? cs.primary : cs.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: active ? cs.primary : cs.outlineVariant,
                  ),
                ),
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                    color: active ? cs.onPrimary : cs.onSurface,
                  ),
                ),
              ),
            ),
          );
        }

        const double previewHeight = 160.0;
        final double boxW = (58 * scale).clamp(38.0, 124.0);
        final double boxH = (34 * scale).clamp(24.0, 72.0);
        final double maxDialogW = math.min(
          368.0,
          math.max(200.0, MediaQuery.sizeOf(ctx).width - 128.0),
        );
        final double usableW = (maxDialogW - 22.0 - boxW).clamp(1.0, 600.0);
        final double usableH = (previewHeight - 22.0 - boxH).clamp(1.0, 300.0);

        return DesignAlertDialog(
          titleIconRole: AppIconRole.pip,
          title: const Text('应用内画中画位置与大小'),
          content: SizedBox(
            width: maxDialogW,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    '点击角落停靠预设，或直接拖动预览框任意定位（同步支持画中画四边/四角拖拽缩放与捏合/滚轮缩放）',
                    style: theme.textTheme.bodySmall?.copyWith(color: cs.outline),
                  ),
                  const SizedBox(height: 12),
                  Container(
                    height: previewHeight,
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: cs.surfaceContainerLow,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: cs.outlineVariant),
                    ),
                    child: Stack(
                      children: [
                        cornerBtn(
                          InAppPipPosition.topLeft,
                          '左上角',
                          Alignment.topLeft,
                        ),
                        cornerBtn(
                          InAppPipPosition.topRight,
                          '右上角',
                          Alignment.topRight,
                        ),
                        cornerBtn(
                          InAppPipPosition.bottomLeft,
                          '左下角',
                          Alignment.bottomLeft,
                        ),
                        cornerBtn(
                          InAppPipPosition.bottomRight,
                          '右下角',
                          Alignment.bottomRight,
                        ),
                        Positioned(
                          left: ((dotX - 0.04) / 0.92).clamp(0.0, 1.0) * usableW,
                          top: ((dotY - 0.08) / 0.84).clamp(0.0, 1.0) * usableH,
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onPanUpdate: (d) {
                              final nx = (customX + d.delta.dx / usableW)
                                  .clamp(0.0, 1.0);
                              final ny = (customY + d.delta.dy / usableH)
                                  .clamp(0.0, 1.0);
                              setDialogState(() {
                                selectedPos = InAppPipPosition.rememberLast;
                                customX = nx;
                                customY = ny;
                              });
                            },
                            child: Container(
                              width: boxW,
                              height: boxH,
                              decoration: BoxDecoration(
                                color: cs.primaryContainer,
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                  color: cs.primary,
                                  width: 1.8,
                                ),
                                boxShadow: [
                                  BoxShadow(
                                    color: Colors.black.withValues(
                                      alpha: 0.16,
                                    ),
                                    blurRadius: 6,
                                    offset: const Offset(0, 2),
                                  ),
                                ],
                              ),
                              alignment: Alignment.center,
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.open_with_rounded,
                                    size: 13,
                                    color: cs.primary,
                                  ),
                                  const SizedBox(width: 2),
                                  Icon(
                                    Icons.play_arrow_rounded,
                                    size: 16,
                                    color: cs.primary,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    title: const Text('记住上次拖动位置'),
                    subtitle: Text(
                      selectedPos == InAppPipPosition.rememberLast
                          ? '松手即停留在自由位置，并在下次打开时恢复'
                          : '每次打开画中画时停靠到选定角落',
                      style: theme.textTheme.bodySmall,
                    ),
                    value: selectedPos == InAppPipPosition.rememberLast,
                    onChanged: (val) => setDialogState(() {
                      selectedPos = val
                          ? InAppPipPosition.rememberLast
                          : InAppPipPosition.bottomRight;
                    }),
                  ),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      const Text('小窗尺寸'),
                      const Spacer(),
                      Text(
                        '${(scale * 100).round()}%',
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: cs.primary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                  Slider(
                    min: 0.55,
                    max: 2.2,
                    divisions: 33,
                    value: scale.clamp(0.55, 2.2),
                    label: '${(scale * 100).round()}%',
                    onChanged: (v) => setDialogState(() => scale = v),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () {
                setDialogState(() {
                  selectedPos = InAppPipPosition.bottomRight;
                  scale = 1.0;
                  customX = 1.0;
                  customY = 1.0;
                });
              },
              child: const Text('恢复默认'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(
                '取消',
                style: TextStyle(color: cs.outline),
              ),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('保存'),
            ),
          ],
        );
      },
    ),
  );

  if (saved == true) {
    final safeScale = scale.clamp(0.55, 2.2);
    await GStorage.setting.put(SettingBoxKey.inAppPipPosition, selectedPos.index);
    await GStorage.setting.put(SettingBoxKey.inAppPipScale, safeScale);
    await GStorage.setting.put(SettingBoxKey.inAppPipCustomXRatio, customX);
    await GStorage.setting.put(SettingBoxKey.inAppPipCustomYRatio, customY);
    if (Get.isRegistered<MultitaskWindowManager>()) {
      final mgr = Get.find<MultitaskWindowManager>();
      await mgr.reloadInAppPipPrefs();
      final vp = context.mounted ? MediaQuery.sizeOf(context) : null;
      await mgr.setInAppPipScale(safeScale, viewportSize: vp);
      await mgr.setInAppPipPositionPreset(selectedPos, viewportSize: vp);
    }
    setState();
  }
}
