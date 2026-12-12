import 'package:PiliPlus/common/widgets/motion_widgets.dart';
import 'package:PiliPlus/pages/setting/models/model.dart';
import 'package:PiliPlus/pages/setting/widgets/select_dialog.dart';
import 'package:PiliPlus/utils/app_theme_icons.dart';
import 'package:PiliPlus/utils/design_style.dart';
import 'package:PiliPlus/utils/motion_utils.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:flutter/services.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

/// 动效与过渡高级设置搜索索引项（与 SettingType 独立，避免 SwitchModel 键冲突）
List<SettingsModel> get motionSettingSearchEntries => [
  NormalModel(
    title: '动效与过渡总控 · 高级动画配置',
    subtitle: '全局动画开关、风格预设、倍速倍率、页面/列表/弹窗与物理弹簧参数 (motionEnabled)',
    leading: const Icon(Icons.auto_awesome_motion_outlined),
    onTap: (context, setState) => Get.toNamed('/motionSetting'),
  ),
  NormalModel(
    title: '动效风格预设与倍速倍率',
    subtitle: '轻快流畅 / 灵动弹性 / 丝滑优雅 / 极速极简 / 减弱动效 (motionPreset / motionScale)',
    leading: const Icon(Icons.speed_outlined),
    onTap: (context, setState) => Get.toNamed('/motionSetting'),
  ),
  NormalModel(
    title: '列表卡片入场与微弹交互动效',
    subtitle: '控制信息流首现渐入样式、按压缩放与点赞弹窗轻弹效果 (motionListStyle / motionMicroInteraction)',
    leading: const Icon(Icons.view_carousel_outlined),
    onTap: (context, setState) => Get.toNamed('/motionSetting'),
  ),
  NormalModel(
    title: '弹窗过渡与共享元素 Hero 动画',
    subtitle: '自定义弹窗进入动效、底部抽屉动画与图片查看共享元素过渡 (motionDialogStyle / motionHeroEnabled)',
    leading: const Icon(Icons.layers_outlined),
    onTap: (context, setState) => Get.toNamed('/motionSetting'),
  ),
  NormalModel(
    title: '滚动回弹物理弹簧预设',
    subtitle: '轻快回弹 / 标准顺滑 / 灵动弹性 / 稳重阻尼及精确 mass/stiffness/damping',
    leading: const Icon(Icons.waves_outlined),
    onTap: (context, setState) => Get.toNamed('/motionSetting'),
  ),
];

/// 全方位动效与高级过渡设置页面
class MotionSettingPage extends StatefulWidget {
  const MotionSettingPage({super.key});

  @override
  State<MotionSettingPage> createState() => _MotionSettingPageState();
}

class _MotionSettingPageState extends State<MotionSettingPage> {
  int _previewSeed = 0;
  bool _previewLiked = false;

  Future<void> _updatePref(String key, Object value) async {
    await GStorage.setting.put(key, value);
    AppMotion.notifyChanged();
    if (mounted) setState(() {});
  }

  Future<void> _pickRouteTransition() async {
    final res = await showDialog<Transition>(
      context: context,
      builder: (ctx) => SelectDialog<Transition>(
        title: '页面路由过渡动画',
        value: Pref.pageTransition,
        values: Transition.values.map((e) => (e, _transitionLabel(e))).toList(),
      ),
    );
    if (res != null) {
      await _updatePref(SettingBoxKey.pageTransition, res.index);
    }
  }

  String _transitionLabel(Transition t) => switch (t) {
    Transition.native => 'native (智能轻快 M3 共享轴推荐)',
    Transition.fadeIn => 'fadeIn (纯净淡入)',
    Transition.fade => 'fade (双页交叠渐显)',
    Transition.cupertino => 'cupertino (iOS 左右推入)',
    Transition.rightToLeftWithFade => 'rightToLeftWithFade (右进淡入)',
    Transition.zoom => 'zoom (缩放过渡)',
    Transition.noTransition => 'noTransition (无过渡)',
    _ => t.name,
  };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final enabled = AppMotion.enabled;
    final preset = AppMotion.preset;
    final scale = AppMotion.scale;
    final listStyle = AppMotion.listStyle;
    final dialogStyle = AppMotion.dialogStyle;
    final pageMs = AppMotion.pageDurationMs;
    final imageFadeMs = AppMotion.imageFadeMs;
    final spring = Pref.springDescription;

    return Scaffold(
      appBar: AppBar(
        title: const Text('动效与过渡设置'),
        actions: [
          TextButton.icon(
            onPressed: () async {
              await AppMotion.resetAll();
              if (mounted) {
                setState(() => _previewSeed++);
              }
              SmartDialog.showToast('已恢复默认轻快动效配置');
            },
            icon: const DesignThemeIcon(role: AppIconRole.restore, size: 18),
            label: const Text('恢复默认'),
          ),
          const SizedBox(width: 6),
        ],
      ),
      body: SafeArea(
        top: false,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final horizontalPad = constraints.maxWidth >= 820
                ? (constraints.maxWidth - 760) / 2
                : 12.0;
            return ListView(
              padding: EdgeInsets.fromLTRB(
                horizontalPad,
                10,
                horizontalPad,
                MediaQuery.viewPaddingOf(context).bottom + 28,
              ),
              children: [
                _buildLivePreviewCard(theme, cs),
                const SizedBox(height: 12),

                _buildSectionCard(
                  theme,
                  cs,
                  title: '全局总控与风格预设',
                  icon: Icons.auto_awesome_outlined,
                  children: [
                    DesignSwitchListTile(
                      title: const Text('开启界面与交互动效'),
                      subtitle: Text(
                        enabled
                            ? '当前生效：${preset.label} · 路由 ${AppMotion.routeDuration.inMilliseconds}ms'
                            : '已全面关闭应用内非必要动画，零延迟直达',
                      ),
                      value: enabled,
                      onChanged: (v) async {
                        await AppMotion.setEnabled(v);
                        if (mounted) setState(() => _previewSeed++);
                      },
                    ),
                    const Divider(height: 1),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '动效性格预设',
                            style: theme.textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            preset.desc,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: cs.onSurfaceVariant,
                            ),
                          ),
                          const SizedBox(height: 10),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: AppMotionPreset.values.map((p) {
                              return DesignChoiceChip(
                                selected: preset == p,
                                enabled: enabled,
                                label: Text(p.label),
                                onSelected: enabled
                                    ? (_) async {
                                        await AppMotion.setPreset(p);
                                        if (mounted) {
                                          setState(() => _previewSeed++);
                                        }
                                      }
                                    : null,
                              );
                            }).toList(),
                          ),
                        ],
                      ),
                    ),
                    const Divider(height: 1),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              const Expanded(
                                child: Text(
                                  '全局动效倍速倍率',
                                  style: TextStyle(fontWeight: FontWeight.w600),
                                ),
                              ),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 3,
                                ),
                                decoration: BoxDecoration(
                                  color: cs.primaryContainer,
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: Text(
                                  scale <= 0.01
                                      ? '0.00x (关闭)'
                                      : '${scale.toStringAsFixed(2)}x',
                                  style: theme.textTheme.labelMedium?.copyWith(
                                    color: cs.onPrimaryContainer,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          Slider(
                            value: scale,
                            min: 0.0,
                            max: 2.0,
                            divisions: 40,
                            onChanged: enabled
                                ? (v) => AppMotion.setScale(v).whenComplete(() {
                                    if (mounted) setState(() {});
                                  })
                                : null,
                          ),
                          Wrap(
                            spacing: 8,
                            runSpacing: 6,
                            children: [
                              for (final (label, val) in const [
                                ('0.50x 极速', 0.5),
                                ('0.85x 轻快推荐', 0.85),
                                ('1.00x 标准', 1.0),
                                ('1.35x 舒缓', 1.35),
                              ])
                                DesignActionChip(
                                  compact: true,
                                  label: Text(label),
                                  onPressed: enabled
                                      ? () async {
                                          await AppMotion.setScale(val);
                                          if (mounted) {
                                            setState(() => _previewSeed++);
                                          }
                                        }
                                      : null,
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),

                _buildSectionCard(
                  theme,
                  cs,
                  title: '页面与导航过渡',
                  icon: Icons.swipe_rounded,
                  children: [
                    ListTile(
                      leading: const DesignThemeIcon(
                        role: AppIconRole.motion,
                        size: 22,
                      ),
                      title: const Text('页面路由切换样式'),
                      subtitle: Text(_transitionLabel(Pref.pageTransition)),
                      trailing: const DesignThemeIcon(
                        role: AppIconRole.chevronRight,
                        size: 20,
                      ),
                      onTap: _pickRouteTransition,
                    ),
                    if (enabled && Pref.pageTransition == Transition.native) ...[
                      const Divider(height: 1),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '原生安卓转场视觉风格',
                              style: theme.textTheme.bodyMedium?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              AppMotion.routeStyle.desc,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: cs.onSurfaceVariant,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 8,
                              runSpacing: 6,
                              children: MotionRouteStyle.values.map((rs) {
                                return DesignChoiceChip(
                                  selected: AppMotion.routeStyle == rs,
                                  label: Text(rs.label),
                                  onSelected: (_) async {
                                    await AppMotion.setRouteStyle(rs);
                                    if (mounted) setState(() {});
                                  },
                                );
                              }).toList(),
                            ),
                          ],
                        ),
                      ),
                    ],
                    const Divider(height: 1),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              const Expanded(
                                child: Text(
                                  '页面切换基准时长',
                                  style: TextStyle(fontWeight: FontWeight.w600),
                                ),
                              ),
                              Text(
                                '${pageMs}ms (实际 ${AppMotion.routeDuration.inMilliseconds}ms)',
                                style: theme.textTheme.labelMedium?.copyWith(
                                  color: cs.primary,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                          Slider(
                            value: pageMs.toDouble(),
                            min: 80,
                            max: 600,
                            divisions: 26,
                            onChanged: enabled
                                ? (v) => AppMotion.setPageDurationMs(v.round())
                                      .whenComplete(() {
                                        if (mounted) setState(() {});
                                      })
                                : null,
                          ),
                        ],
                      ),
                    ),
                    const Divider(height: 1),
                    DesignSwitchListTile(
                      title: const Text('导航栏与设置分栏平滑过渡'),
                      subtitle: const Text('切换底部导航、首页/动态顶部标签或设置右侧面板时启用轻柔渐变切换'),
                      value: AppMotion.navTabTransition,
                      onChanged: enabled
                          ? (v) => _updatePref(
                              SettingBoxKey.motionNavTabTransition,
                              v,
                            )
                          : null,
                    ),
                    const Divider(height: 1),
                    DesignSwitchListTile(
                      title: const Text('预见式返回动画 (Android 14+ & 全端)'),
                      subtitle: const Text('系统手势与子页返回时呈现跟手缩放圆角与底层视差透视'),
                      value: AppMotion.predictiveBackEnabled,
                      onChanged: enabled
                          ? (v) => _updatePref(
                              SettingBoxKey.motionPredictiveBack,
                              v,
                            )
                          : null,
                    ),
                    if (enabled && AppMotion.predictiveBackEnabled) ...[
                      const Divider(height: 1),
                      DesignSwitchListTile(
                        title: const Text('屏幕左边缘侧滑预见返回'),
                        subtitle: const Text('在子页面左边缘向右拖滑直接触发线性跟手缩放返回预览'),
                        value: AppMotion.edgeSwipeBackEnabled,
                        onChanged: (v) => _updatePref(
                          SettingBoxKey.motionEdgeSwipeBack,
                          v,
                        ),
                      ),
                    ],
                    const Divider(height: 1),
                    DesignSwitchListTile(
                      title: const Text('共享元素 Hero 动画'),
                      subtitle: const Text('点击看图及画廊放大时平滑衔接原位置缩放过渡'),
                      value: Pref.motionHeroEnabled,
                      onChanged: enabled
                          ? (v) => _updatePref(
                              SettingBoxKey.motionHeroEnabled,
                              v,
                            )
                          : null,
                    ),
                  ],
                ),
                const SizedBox(height: 12),

                _buildSectionCard(
                  theme,
                  cs,
                  title: '控件、卡片与微交互细节',
                  icon: Icons.touch_app_outlined,
                  children: [
                    DesignSwitchListTile(
                      title: const Text('列表与卡片首现入场动画'),
                      subtitle: const Text('视频流/动态流首次显现时轻盈呈现，自动限制延迟上限不拖慢快滑'),
                      value: Pref.motionListAnimation,
                      onChanged: enabled
                          ? (v) => _updatePref(
                              SettingBoxKey.motionListAnimation,
                              v,
                            ).whenComplete(() => setState(() => _previewSeed++))
                          : null,
                    ),
                    if (enabled && Pref.motionListAnimation) ...[
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              listStyle.desc,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: cs.onSurfaceVariant,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 8,
                              runSpacing: 6,
                              children: MotionListStyle.values.map((s) {
                                return DesignChoiceChip(
                                  selected: listStyle == s,
                                  label: Text(s.label),
                                  onSelected: (_) async {
                                    await _updatePref(
                                      SettingBoxKey.motionListStyle,
                                      s.index,
                                    );
                                    if (mounted) {
                                      setState(() => _previewSeed++);
                                    }
                                  },
                                );
                              }).toList(),
                            ),
                          ],
                        ),
                      ),
                    ],
                    const Divider(height: 1),
                    DesignSwitchListTile(
                      title: const Text('控件按压回弹与图标微交互'),
                      subtitle: const Text('卡片点击微缩放、点赞/关注图标状态轻弹切换'),
                      value: Pref.motionMicroInteraction,
                      onChanged: enabled
                          ? (v) => _updatePref(
                              SettingBoxKey.motionMicroInteraction,
                              v,
                            )
                          : null,
                    ),
                    const Divider(height: 1),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              const Expanded(
                                child: Text(
                                  '弹窗与菜单弹出效果',
                                  style: TextStyle(fontWeight: FontWeight.w600),
                                ),
                              ),
                              TextButton.icon(
                                onPressed: () {
                                  showDesignDialog<void>(
                                    context: context,
                                    builder: (ctx) => DesignAlertDialog(
                                      titleIconRole: AppIconRole.motion,
                                      title: Text('弹窗过渡 · ${dialogStyle.label}'),
                                      content: Text(
                                        '当前预设：${preset.label} (${scale.toStringAsFixed(2)}x)\n'
                                        '弹出效果可通过上方选项实时调整。',
                                      ),
                                      actions: [
                                        FilledButton(
                                          onPressed: () =>
                                              Navigator.of(ctx).pop(),
                                          child: const Text('关闭预览'),
                                        ),
                                      ],
                                    ),
                                  );
                                },
                                icon: const DesignThemeIcon(
                                  role: AppIconRole.openExternal,
                                  size: 16,
                                ),
                                label: const Text('测试弹窗'),
                              ),
                            ],
                          ),
                          Text(
                            dialogStyle.desc,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: cs.onSurfaceVariant,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 8,
                            runSpacing: 6,
                            children: MotionDialogStyle.values.map((s) {
                              return DesignChoiceChip(
                                selected: dialogStyle == s,
                                enabled: enabled,
                                label: Text(s.label),
                                onSelected: enabled
                                    ? (_) => _updatePref(
                                        SettingBoxKey.motionDialogStyle,
                                        s.index,
                                      )
                                    : null,
                              );
                            }).toList(),
                          ),
                        ],
                      ),
                    ),
                    const Divider(height: 1),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              const Expanded(
                                child: Text(
                                  '图片加载渐显时长',
                                  style: TextStyle(fontWeight: FontWeight.w600),
                                ),
                              ),
                              Text(
                                '${imageFadeMs}ms',
                                style: theme.textTheme.labelMedium?.copyWith(
                                  color: cs.primary,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                          Slider(
                            value: imageFadeMs.toDouble(),
                            min: 0,
                            max: 400,
                            divisions: 20,
                            onChanged: enabled
                                ? (v) => _updatePref(
                                    SettingBoxKey.motionImageFadeMs,
                                    v.round(),
                                  )
                                : null,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),

                _buildSectionCard(
                  theme,
                  cs,
                  title: '高级滚动物理与弹簧参数',
                  icon: Icons.waves_rounded,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '当前物理参数：mass=${spring[0].toStringAsFixed(2)}, '
                            'stiffness=${spring[1].toStringAsFixed(1)}, '
                            'damping=${spring[2].toStringAsFixed(2)}',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: cs.onSurfaceVariant,
                              fontFamily: 'monospace',
                            ),
                          ),
                          const SizedBox(height: 10),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: MotionSpringPreset.values.map((sp) {
                              final selected =
                                  (spring[1] - sp.stiffness).abs() < 2.0 &&
                                  (spring[2] - sp.damping).abs() < 1.0;
                              return DesignChoiceChip(
                                selected: selected,
                                label: Text('${sp.label} (${sp.desc})'),
                                onSelected: (_) async {
                                  await AppMotion.applySpringPreset(sp);
                                  if (mounted) setState(() {});
                                  SmartDialog.showToast('已应用弹簧预设：${sp.label}');
                                },
                              );
                            }).toList(),
                          ),
                          const SizedBox(height: 10),
                          OutlinedButton.icon(
                            onPressed: _showCustomSpringDialog,
                            icon: const DesignThemeIcon(
                              role: AppIconRole.tune,
                              size: 17,
                            ),
                            label: const Text('自定义精确物理参数 (mass/stiffness/damping)'),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildLivePreviewCard(ThemeData theme, ColorScheme cs) {
    final tokens = AppDesign.of(context);
    return Card(
      elevation: 0,
      color: tokens.cardColor,
      shape: tokens.cardShape(),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                DesignThemeIcon(
                  role: AppIconRole.play,
                  size: 20,
                  color: cs.primary,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '实时动效预览舞台',
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                FilledButton.tonalIcon(
                  onPressed: () => setState(() => _previewSeed++),
                  style: FilledButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                  ),
                  icon: const DesignThemeIcon(
                    role: AppIconRole.refresh,
                    size: 16,
                  ),
                  label: const Text('重播入场'),
                ),
              ],
            ),
            const SizedBox(height: 10),
            MotionFadeSlideItem(
              key: ValueKey('motion_preview_$_previewSeed'),
              index: 1,
              child: MotionPressScale(
                child: DesignInteractive(
                  backgroundColor: tokens.elevatedFillColor,
                  shape: tokens.cardShape(
                    radius: tokens.isFluent ? 6.0 : (tokens.isMiuix ? 16.0 : 14.0),
                  ),
                  onTap: () => setState(() => _previewLiked = !_previewLiked),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 12,
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 44,
                          height: 44,
                          decoration: BoxDecoration(
                            color: cs.secondaryContainer,
                            borderRadius: BorderRadius.circular(
                              tokens.isFluent ? 6 : 12,
                            ),
                          ),
                          child: MotionIconPop(
                            child: DesignThemeIcon(
                              key: ValueKey(_previewLiked),
                              role: AppIconRole.heart,
                              selected: _previewLiked,
                              size: 22,
                              color: _previewLiked
                                  ? const Color(0xFFFB7299)
                                  : cs.onSecondaryContainer,
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '点击体验微弹反馈与切换过渡',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.titleSmall?.copyWith(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const SizedBox(height: 2),
                              MotionSwitcher(
                                child: Text(
                                  _previewLiked
                                      ? '已激活弹性微交互 · 当前预设「${AppMotion.preset.label}」'
                                      : '长按体验缩放感 · 当前列表动效「${AppMotion.listStyle.label}」',
                                  key: ValueKey(_previewLiked),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: cs.onSurfaceVariant,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSectionCard(
    ThemeData theme,
    ColorScheme cs, {
    required String title,
    required IconData icon,
    required List<Widget> children,
  }) {
    final tokens = AppDesign.of(context);
    return Card(
      elevation: 0,
      margin: EdgeInsets.zero,
      color: tokens.cardColor,
      shape: tokens.cardShape(),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
            child: Row(
              children: [
                DesignThemeIcon(icon: icon, size: 18, color: cs.primary),
                const SizedBox(width: 8),
                Text(
                  title,
                  style: theme.textTheme.titleSmall?.copyWith(
                    color: cs.primary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
          ...children,
        ],
      ),
    );
  }

  void _showCustomSpringDialog() {
    final s = Pref.springDescription;
    final massCtr = TextEditingController(text: s[0].toString());
    final stiffCtr = TextEditingController(text: s[1].toString());
    final dampCtr = TextEditingController(text: s[2].toString());

    showDesignDialog<void>(
      context: context,
      builder: (ctx) => DesignAlertDialog(
        titleIconRole: AppIconRole.tune,
        title: const Text('自定义物理弹簧参数'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final (label, ctr) in [
                ('mass (质量)', massCtr),
                ('stiffness (刚度)', stiffCtr),
                ('damping (阻尼)', dampCtr),
              ]) ...[
                TextField(
                  controller: ctr,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(RegExp(r'[\d\.]')),
                  ],
                  decoration: InputDecoration(
                    labelText: label,
                    border: const OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 10),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () async {
              final m = double.tryParse(massCtr.text.trim());
              final k = double.tryParse(stiffCtr.text.trim());
              final d = double.tryParse(dampCtr.text.trim());
              if (m == null ||
                  k == null ||
                  d == null ||
                  !m.isFinite ||
                  !k.isFinite ||
                  !d.isFinite ||
                  m <= 0 ||
                  k <= 0 ||
                  d <= 0) {
                SmartDialog.showToast('请输入大于 0 的有限数值');
                return;
              }
              await GStorage.setting.put(
                SettingBoxKey.springDescription,
                <double>[m, k, d],
              );
              AppMotion.notifyChanged();
              if (ctx.mounted) Navigator.of(ctx).pop();
              if (mounted) setState(() {});
              SmartDialog.showToast('已更新弹簧物理参数');
            },
            child: const Text('保存'),
          ),
        ],
      ),
    ).whenComplete(() {
      massCtr.dispose();
      stiffCtr.dispose();
      dampCtr.dispose();
    });
  }
}
