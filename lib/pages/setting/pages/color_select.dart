import 'dart:io' show Platform;
import 'dart:math' as math;

import 'package:PiliPlus/common/style.dart';
import 'package:PiliPlus/common/widgets/animated_height.dart';
import 'package:PiliPlus/common/widgets/color_palette.dart';
import 'package:PiliPlus/common/widgets/scaffold/simple_scaffold.dart';
import 'package:PiliPlus/main.dart' show MyApp;
import 'package:PiliPlus/models/common/home_tab_type.dart';
import 'package:PiliPlus/models/common/nav_bar_config.dart';
import 'package:PiliPlus/models/common/theme/theme_color_type.dart';
import 'package:PiliPlus/models/common/theme/theme_type.dart';
import 'package:PiliPlus/models/common/theme/ui_design_style.dart';
import 'package:PiliPlus/pages/mine/controller.dart';
import 'package:PiliPlus/pages/setting/slide_color_picker.dart';
import 'package:PiliPlus/pages/setting/widgets/popup_item.dart';
import 'package:PiliPlus/pages/setting/widgets/setting_ui_kit.dart';
import 'package:PiliPlus/utils/app_theme_icons.dart';
import 'package:PiliPlus/utils/design_style.dart';
import 'package:PiliPlus/utils/extension/get_ext.dart';
import 'package:PiliPlus/utils/extension/theme_ext.dart';
import 'package:PiliPlus/utils/motion_utils.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:PiliPlus/utils/theme_utils.dart';
import 'package:collection/collection.dart';
import 'package:flex_seed_scheme/flex_seed_scheme.dart';
import 'package:flutter/foundation.dart' show kReleaseMode;
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

class ColorSelectPage extends StatefulWidget {
  const ColorSelectPage({super.key});

  @override
  State<ColorSelectPage> createState() => _ColorSelectPageState();
}

class Item {
  Item({
    required this.expandedValue,
    required this.headerValue,
    this.isExpanded = false,
  });

  String expandedValue;
  String headerValue;
  bool isExpanded;
}

class _ColorSelectPageState extends State<ColorSelectPage> {
  late final String _tag = 'color_sel_${identityHashCode(this)}';
  late final _ColorSelectController ctr = Get.put(
    _ColorSelectController(),
    tag: _tag,
  );
  FlexSchemeVariant _dynamicSchemeVariant = Pref.schemeVariant;

  @override
  void dispose() {
    Get.delete<_ColorSelectController>(tag: _tag, force: true);
    super.dispose();
  }

  Future<void> _onChanged([bool? val]) async {
    val ??= !ctr.dynamicColor.value;
    if (val && !await MyApp.initPlatformState()) {
      SmartDialog.showToast('设备可能不支持动态取色');
      if (kReleaseMode) {
        return;
      }
    }
    ctr.dynamicColor.value = val;
    await GStorage.setting.put(SettingBoxKey.dynamicColor, val);
    Get.updateMyAppTheme();
  }

  late ThemeData theme;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    theme = Theme.of(context);
  }

  @override
  Widget build(BuildContext context) {
    final titleStyle = theme.textTheme.titleMedium!;
    final subTitleStyle = theme.textTheme.labelMedium!.copyWith(
      color: theme.colorScheme.outline,
    );
    return SimpleScaffold(
      appBar: AppBar(title: const Text('选择应用主题')),
      body: SettingResponsiveBody(
        children: [
          const SettingBannerCard(
            icon: Icons.palette_outlined,
            title: '界面设计体系、主题模式与色彩定制',
            subtitle: '在原生 Material You、纯味澎湃 Miuix 与 WinUI 3 Fluent 之间切换整套界面架构、控件规范与排版，并支持实时交互预览。',
          ),
          const SettingSectionHeader(
            title: '界面设计规范（结构与布局切换）',
            icon: Icons.design_services_outlined,
          ),
          SettingGroupCard(
            padding: const EdgeInsets.all(12),
            showDividers: false,
            children: [
              LayoutBuilder(
                builder: (context, constraints) {
                  final activeStyle = AppDesign.currentStyle;
                  final isCompact = constraints.maxWidth < 520;
                  Widget buildStyleCard(UiDesignStyle s) {
                    final selected = s == activeStyle;
                    final cs = theme.colorScheme;
                    return InkWell(
                      borderRadius: BorderRadius.circular(
                        s == UiDesignStyle.fluent
                            ? 8
                            : (s == UiDesignStyle.miuix ? 18 : 14),
                      ),
                      onTap: () {
                        if (selected) return;
                        AppDesign.setStyle(s);
                        setState(() {});
                      },
                      child: AnimatedContainer(
                        duration: AppMotion.shortDuration,
                        curve: AppMotion.decelerateCurve,
                        padding: const EdgeInsets.all(12),
                        decoration: ShapeDecoration(
                          color: selected
                              ? cs.primary.withValues(alpha: 0.11)
                              : cs.surfaceContainerHighest.withValues(
                                  alpha: 0.36,
                                ),
                          shape: s == UiDesignStyle.miuix
                              ? RoundedSuperellipseBorder(
                                  borderRadius: BorderRadius.circular(18),
                                  side: BorderSide(
                                    color: selected
                                        ? cs.primary
                                        : Colors.transparent,
                                    width: selected ? 1.5 : 0,
                                  ),
                                )
                              : RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(
                                    s == UiDesignStyle.fluent ? 8 : 14,
                                  ),
                                  side: BorderSide(
                                    color: selected
                                        ? cs.primary
                                        : cs.outlineVariant.withValues(
                                            alpha: 0.25,
                                          ),
                                    width: selected ? 1.5 : 1,
                                  ),
                                ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                DesignThemeIcon(
                                  icon: s.icon,
                                  selected: selected,
                                  size: 18,
                                  color: selected
                                      ? cs.primary
                                      : cs.onSurfaceVariant,
                                ),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Text(
                                    s.label,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 13.5,
                                      fontWeight: selected
                                          ? FontWeight.w700
                                          : FontWeight.w600,
                                      color: selected
                                          ? cs.primary
                                          : cs.onSurface,
                                    ),
                                  ),
                                ),
                                if (selected)
                                  DesignThemeIcon(
                                    role: AppIconRole.checkCircle,
                                    selected: true,
                                    size: 16,
                                    color: cs.primary,
                                  ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Text(
                              s.desc,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11.5,
                                height: 1.32,
                                color: cs.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  }

                  if (isCompact) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (int i = 0; i < UiDesignStyle.values.length; i++) ...[
                          buildStyleCard(UiDesignStyle.values[i]),
                          if (i != UiDesignStyle.values.length - 1)
                            const SizedBox(height: 8),
                        ],
                      ],
                    );
                  }
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (int i = 0; i < UiDesignStyle.values.length; i++) ...[
                        Expanded(child: buildStyleCard(UiDesignStyle.values[i])),
                        if (i != UiDesignStyle.values.length - 1)
                          const SizedBox(width: 8),
                      ],
                    ],
                  );
                },
              ),
            ],
          ),
          const SettingSectionHeader(
            title: '主题与色彩引擎',
            icon: Icons.tune_rounded,
          ),
          SettingGroupCard(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        DesignThemeIcon(
                          role: AppIconRole.brightness,
                          size: 20,
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text('主题模式', style: titleStyle),
                        ),
                        Obx(
                          () => Text(
                            ctr.themeType.value.label,
                            style: subTitleStyle.copyWith(
                              color: theme.colorScheme.primary,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Obx(() {
                      void onThemeSelected(ThemeType result) {
                        try {
                          Get.find<MineController>().themeType.value = result;
                        } catch (_) {}
                        ctr.themeType.value = result;
                        GStorage.setting.put(
                          SettingBoxKey.themeMode,
                          result.index,
                        );
                        Get.changeThemeMode(
                          ThemeUtils.themeMode = result.toThemeMode,
                        );
                      }

                      return DesignSegmented<ThemeType>(
                        value: ctr.themeType.value,
                        onChanged: onThemeSelected,
                        options: ThemeType.values
                            .map(
                              (t) => DesignSegmentedOption<ThemeType>(
                                value: t,
                                label: t.label,
                                iconRole: t.iconRole,
                              ),
                            )
                            .toList(),
                      );
                    }),
                  ],
                ),
              ),
              Obx(
                () => PopupListTile<FlexSchemeVariant>(
                  enabled: !ctr.dynamicColor.value,
                  leading: const Icon(Icons.palette_outlined),
                  title: const Text('调色板风格'),
                  value: () =>
                      (_dynamicSchemeVariant, _dynamicSchemeVariant.variantName),
                  itemBuilder: (_) => FlexSchemeVariant.values
                      .map(
                        (e) => PopupMenuItem(value: e, child: Text(e.variantName)),
                      )
                      .toList(),
                  onSelected: (value, setState) {
                    _dynamicSchemeVariant = value;
                    GStorage.setting
                        .put(SettingBoxKey.schemeVariant, value.index)
                        .whenComplete(Get.updateMyAppTheme);
                  },
                ),
              ),
              Obx(() {
                final tokens = AppDesign.of(context);
                void onPureBlackChanged(bool val) {
                  ctr.pureBlack.value = val;
                  GStorage.setting
                      .put(SettingBoxKey.isPureBlackTheme, val)
                      .whenComplete(Get.updateMyAppTheme);
                }

                if (!tokens.isMaterial) {
                  return DesignInteractive(
                    onTap: () => onPureBlackChanged(!ctr.pureBlack.value),
                    borderRadius: BorderRadius.all(
                      Radius.circular(tokens.controlRadius),
                    ),
                    enablePressScale: false,
                    child: Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: tokens.isMiuix ? 18 : 16,
                        vertical: tokens.isMiuix ? 12 : 10,
                      ),
                      child: Row(
                        children: [
                          DesignSettingIconBadge(
                            icon: Icons.nightlight_outlined,
                            iconRole: AppIconRole.themeDark,
                            active: ctr.pureBlack.value,
                          ),
                          SizedBox(width: tokens.isMiuix ? 14 : 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text('纯黑深色模式 (AMOLED)', style: titleStyle),
                                Text(
                                  '深色模式下使用纯黑底色降低 OLED 功耗',
                                  style: subTitleStyle,
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 10),
                          DesignSwitch(
                            value: ctr.pureBlack.value,
                            onChanged: onPureBlackChanged,
                            compact: true,
                          ),
                        ],
                      ),
                    ),
                  );
                }
                return DesignSwitchListTile(
                  secondary: const Icon(Icons.nightlight_outlined),
                  title: const Text('纯黑深色模式 (AMOLED)'),
                  subtitle: Text(
                    '深色模式下使用纯黑底色降低 OLED 功耗',
                    style: subTitleStyle,
                  ),
                  value: ctr.pureBlack.value,
                  onChanged: onPureBlackChanged,
                );
              }),
              if (!Platform.isIOS)
                Obx(() {
                  final tokens = AppDesign.of(context);
                  if (!tokens.isMaterial) {
                    return DesignInteractive(
                      onTap: () => _onChanged(!ctr.dynamicColor.value),
                      borderRadius: BorderRadius.all(
                        Radius.circular(tokens.controlRadius),
                      ),
                      enablePressScale: false,
                      child: Padding(
                        padding: EdgeInsets.symmetric(
                          horizontal: tokens.isMiuix ? 18 : 16,
                          vertical: tokens.isMiuix ? 12 : 10,
                        ),
                        child: Row(
                          children: [
                            DesignSettingIconBadge(
                              icon: Icons.colorize_rounded,
                              iconRole: AppIconRole.palette,
                              active: ctr.dynamicColor.value,
                            ),
                            SizedBox(width: tokens.isMiuix ? 14 : 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '动态取色 (Material You)',
                                    style: titleStyle,
                                  ),
                                  Text(
                                    '从系统壁纸或桌面主题自动提取主色调',
                                    style: subTitleStyle,
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 10),
                            DesignSwitch(
                              value: ctr.dynamicColor.value,
                              onChanged: _onChanged,
                              compact: true,
                            ),
                          ],
                        ),
                      ),
                    );
                  }
                  return DesignSwitchListTile(
                    secondary: const Icon(Icons.colorize_rounded),
                    title: const Text('动态取色 (Material You)'),
                    subtitle: Text(
                      '从系统壁纸或桌面主题自动提取主色调',
                      style: subTitleStyle,
                    ),
                    value: ctr.dynamicColor.value,
                    onChanged: _onChanged,
                  );
                }),
            ],
          ),
          const SettingSectionHeader(
            title: '品牌主题色',
            icon: Icons.color_lens_outlined,
          ),
          SettingGroupCard(
            padding: const .all(14),
            showDividers: false,
            children: [
              Obx(_buildColorPanel),
            ],
          ),
          const SettingSectionHeader(
            title: '实时交互预览',
            icon: Icons.preview_outlined,
          ),
          const SettingGroupCard(
            padding: .symmetric(horizontal: 12, vertical: 12),
            showDividers: false,
            children: [_Preview()],
          ),
        ],
      ),
    );
  }

  Widget _buildColorPanel() {
    final currentColor = ctr.currentColor.value;
    return AnimatedHeightWidgetExt(
      expand: !ctr.dynamicColor.value,
      duration: const Duration(milliseconds: 200),
      child: Wrap(
        spacing: 22,
        runSpacing: 18,
        alignment: .center,
        children: [
          Builder(
            builder: (context) {
              final isCurr =
                  currentColor < 0 || currentColor >= colorThemeTypes.length;
              final color = isCurr
                  ? Color(currentColor)
                  : colorThemeTypes[currentColor].color;
              return GestureDetector(
                behavior: .opaque,
                onTap: () {
                  showDesignDialog(
                    context: context,
                    builder: (context) => DesignAlertDialog(
                      titleIconRole: AppIconRole.palette,
                      contentPadding: const .symmetric(vertical: 14),
                      title: const Text('自定义主题色'),
                      content: SlideColorPicker(
                        color: color,
                        onChanged: (Color? color) {
                          if (color != null) {
                            final res = color.toARGB32();
                            ctr.currentColor.value = res;
                            GStorage.setting
                                .put(SettingBoxKey.customColor, res)
                                .whenComplete(Get.updateMyAppTheme);
                          }
                        },
                      ),
                    ),
                  );
                },
                child: Column(
                  spacing: 3,
                  children: [
                    ColorPalette(
                      colorScheme: color.asColorSchemeSeed(
                        _dynamicSchemeVariant,
                        theme.brightness,
                      ),
                      selected: isCurr,
                    ),
                    Text(
                      '自定义',
                      style: TextStyle(
                        fontSize: 12,
                        color: isCurr
                            ? null
                            : theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
          ...colorThemeTypes.mapIndexed(
            (i, e) {
              final color = e.color;
              final isCurr = currentColor == i;
              return GestureDetector(
                behavior: .opaque,
                onTap: () {
                  ctr.currentColor.value = i;
                  GStorage.setting
                      .put(SettingBoxKey.customColor, i)
                      .whenComplete(Get.updateMyAppTheme);
                },
                child: Column(
                  spacing: 3,
                  children: [
                    ColorPalette(
                      colorScheme: color.asColorSchemeSeed(
                        _dynamicSchemeVariant,
                        theme.brightness,
                      ),
                      selected: isCurr,
                    ),
                    Text(
                      e.label,
                      style: TextStyle(
                        fontSize: 12,
                        color: isCurr ? null : theme.colorScheme.outline,
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}

class _ColorSelectController extends GetxController {
  final RxBool dynamicColor = Pref.dynamicColor.obs;
  final RxInt currentColor = Pref.customColor.obs;
  final Rx<ThemeType> themeType = Pref.themeType.obs;
  final RxBool pureBlack = Pref.isPureBlackTheme.obs;
}

class _Preview extends StatefulWidget {
  const _Preview();

  @override
  State<_Preview> createState() => _PreviewState();
}

class _PreviewState extends State<_Preview> {
  int _tabIndex = 1;
  int _navIndex = 0;
  bool _gridLayout = false;
  bool _sampleSwitch = true;
  double _sampleProgress = 0.62;

  String _hexColor(Color c) {
    final v = c.toARGB32() & 0xFFFFFF;
    return '#${v.toRadixString(16).toUpperCase().padLeft(6, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final tokens = AppDesign.of(context);
    const sampleTitles = [
      'Material 3 动态配色与高帧率动画实机体验',
      '【4K HDR】夜晚城市漫游延时摄影合集',
    ];

    Widget buildThumbCard({
      required String title,
      required String up,
      required String stats,
      required String duration,
      bool vertical = false,
    }) {
      final double coverRadius = tokens.isFluent
          ? 6
          : (tokens.isMiuix ? 14 : 10);
      final cover = AspectRatio(
        aspectRatio: Style.aspectRatio,
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.all(Radius.circular(coverRadius)),
            gradient: LinearGradient(
              colors: [
                cs.primaryContainer.withValues(alpha: 0.85),
                cs.tertiaryContainer.withValues(alpha: 0.78),
              ],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
          ),
          child: Stack(
            children: [
              Center(
                child: DesignThemeIcon(
                  role: AppIconRole.play,
                  selected: true,
                  size: vertical ? 28 : 30,
                  color: cs.primary.withValues(alpha: 0.85),
                ),
              ),
              Positioned(
                right: 6,
                bottom: 6,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.58),
                    borderRadius: const BorderRadius.all(Radius.circular(4)),
                  ),
                  child: Text(
                    duration,
                    style: const TextStyle(
                      fontSize: 10,
                      color: Colors.white,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      );

      final double miniRadius = tokens.isFluent
          ? 8
          : (tokens.isMiuix ? 16 : 12);
      final Color miniCardColor = tokens.isMaterial
          ? cs.surfaceContainer
          : tokens.cardColor;

      if (vertical) {
        return DesignSurfaceCard(
          color: miniCardColor,
          radius: miniRadius,
          padding: const EdgeInsets.all(6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              cover,
              const SizedBox(height: 6),
              Text(
                title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: cs.onSurface,
                  height: 1.25,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                up,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 10.5, color: cs.outline),
              ),
            ],
          ),
        );
      }

      return DesignSurfaceCard(
        color: miniCardColor,
        radius: miniRadius,
        padding: const EdgeInsets.all(8),
        child: Row(
          children: [
              SizedBox(width: tokens.isFluent ? 94 : 112, child: cover),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: cs.onSurface,
                        height: 1.28,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Flexible(
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 5,
                              vertical: 1,
                            ),
                            decoration: BoxDecoration(
                              color: tokens.isFluent
                                  ? cs.primary.withValues(alpha: 0.12)
                                  : cs.secondaryContainer,
                              borderRadius: BorderRadius.all(
                                Radius.circular(tokens.isFluent ? 4 : 6),
                              ),
                            ),
                            child: Text(
                              up,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w600,
                                color: tokens.isFluent
                                    ? cs.primary
                                    : cs.onSecondaryContainer,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            stats,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 10.5, color: cs.outline),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
      );
    }

    final swatches = <(String label, Color bg, Color fg)>[
      ('Primary', cs.primary, cs.onPrimary),
      ('Container', cs.primaryContainer, cs.onPrimaryContainer),
      ('Secondary', cs.secondary, cs.onSecondary),
      ('Tertiary', cs.tertiary, cs.onTertiary),
      ('Surface', cs.surfaceContainerHighest, cs.onSurface),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                '可点击标签、卡片切换与控件测试当前配色对比度',
                style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
              ),
            ),
            const SizedBox(width: 8),
            SizedBox(
              width: 112,
              child: DesignSegmented<bool>(
                compact: true,
                value: _gridLayout,
                onChanged: (v) => setState(() => _gridLayout = v),
                options: const [
                  DesignSegmentedOption(value: false, label: '列表'),
                  DesignSegmentedOption(value: true, label: '网格'),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: DecoratedBox(
              decoration: ShapeDecoration(
                color: tokens.canvasColor,
                shape: tokens.isMaterial
                    ? RoundedRectangleBorder(
                        borderRadius: const BorderRadius.all(
                          Radius.circular(18),
                        ),
                        side: BorderSide(
                          color: cs.outlineVariant.withValues(alpha: 0.35),
                        ),
                      )
                    : tokens.cardShape(
                        radius: tokens.isFluent ? 8 : 22,
                        borderColor: tokens.isMiuix
                            ? cs.outlineVariant.withValues(alpha: 0.18)
                            : tokens.hairlineColor,
                        borderWidth: 1,
                      ),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.all(
                  Radius.circular(tokens.isFluent ? 7 : (tokens.isMiuix ? 21 : 17)),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (tokens.isMiuix)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(14, 12, 14, 2),
                        child: Row(
                          children: [
                            Text(
                              '澎湃视界',
                              style: TextStyle(
                                fontSize: 17,
                                fontWeight: FontWeight.w700,
                                color: cs.onSurface,
                              ),
                            ),
                            const Spacer(),
                            DesignThemeIcon(
                              role: AppIconRole.tune,
                              size: 16,
                              color: cs.onSurfaceVariant,
                            ),
                          ],
                        ),
                      ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
                      child: Row(
                        children: [
                          Expanded(
                            child: DesignSearchBox(
                              height: 34,
                              hintText: '搜索视频、番剧或 UP 主',
                              onTap: () {},
                            ),
                          ),
                          const SizedBox(width: 8),
                          CircleAvatar(
                            radius: 16,
                            backgroundColor: cs.primaryContainer,
                            child: DesignThemeIcon(
                              role: AppIconRole.mine,
                              selected: true,
                              size: 18,
                              color: cs.onPrimaryContainer,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      child: Row(
                        children: List.generate(
                          math.min(4, HomeTabType.values.length),
                          (i) {
                            final tab = HomeTabType.values[i];
                            final active = _tabIndex == i;
                            return Expanded(
                              child: InkWell(
                                borderRadius: BorderRadius.circular(8),
                                onTap: () => setState(() => _tabIndex = i),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 6,
                                  ),
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Text(
                                        tab.label,
                                        style: TextStyle(
                                          fontSize: 12.5,
                                          fontWeight: active
                                              ? FontWeight.w700
                                              : FontWeight.w500,
                                          color: active
                                              ? cs.primary
                                              : cs.onSurfaceVariant,
                                        ),
                                      ),
                                      const SizedBox(height: 3),
                                      AnimatedContainer(
                                        duration: const Duration(
                                          milliseconds: 140,
                                        ),
                                        height: tokens.isMiuix ? 3.2 : 2.5,
                                        width: active
                                            ? (tokens.isMiuix ? 16 : 22)
                                            : 0,
                                        decoration: BoxDecoration(
                                          color: cs.primary,
                                          borderRadius:
                                              BorderRadius.circular(99),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    ),
                    if (tokens.isFluent)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(10, 4, 10, 8),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            // WinUI 3 Fluent 迷你左侧导航条示意
                            Container(
                              width: 58,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 4,
                                vertical: 6,
                              ),
                              decoration: BoxDecoration(
                                color: tokens.sidebarColor,
                                borderRadius: BorderRadius.circular(6),
                                border: Border.all(
                                  color: tokens.hairlineColor,
                                ),
                              ),
                              child: Column(
                                children: List.generate(3, (idx) {
                                  final sel = _navIndex == idx;
                                  final item = NavigationBarType.values[idx];
                                  return GestureDetector(
                                    onTap: () => setState(() => _navIndex = idx),
                                    child: AnimatedContainer(
                                      duration: AppMotion.shortDuration,
                                      margin: const EdgeInsets.only(bottom: 4),
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 4,
                                        vertical: 5,
                                      ),
                                      decoration: BoxDecoration(
                                        color: sel
                                            ? tokens.cardColor
                                            : Colors.transparent,
                                        borderRadius: BorderRadius.circular(4),
                                        border: sel
                                            ? Border.all(
                                                color: tokens.hairlineColor,
                                              )
                                            : null,
                                      ),
                                      child: Row(
                                        children: [
                                          Container(
                                            width: 2.5,
                                            height: sel ? 12 : 0,
                                            color: cs.primary,
                                          ),
                                          const SizedBox(width: 4),
                                          Expanded(
                                            child: Text(
                                              item.label,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                fontSize: 10,
                                                fontWeight: sel
                                                    ? FontWeight.w700
                                                    : FontWeight.w500,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  );
                                }),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: _gridLayout
                                  ? Row(
                                      children: [
                                        Expanded(
                                          child: buildThumbCard(
                                            title: sampleTitles[0],
                                            up: 'UP 示范频道',
                                            stats: '12.5万',
                                            duration: '08:42',
                                            vertical: true,
                                          ),
                                        ),
                                        const SizedBox(width: 6),
                                        Expanded(
                                          child: buildThumbCard(
                                            title: sampleTitles[1],
                                            up: '创意实验室',
                                            stats: '6.8万',
                                            duration: '04:19',
                                            vertical: true,
                                          ),
                                        ),
                                      ],
                                    )
                                  : Column(
                                      children: [
                                        buildThumbCard(
                                          title: sampleTitles[0],
                                          up: 'UP 示范频道',
                                          stats: '12.5万播放 · 1.2万赞',
                                          duration: '08:42',
                                        ),
                                        const SizedBox(height: 6),
                                        buildThumbCard(
                                          title: sampleTitles[1],
                                          up: '创意实验室',
                                          stats: '6.8万播放 · 4.1千收藏',
                                          duration: '04:19',
                                        ),
                                      ],
                                    ),
                            ),
                          ],
                        ),
                      )
                    else
                      Padding(
                        padding: const EdgeInsets.fromLTRB(10, 4, 10, 8),
                        child: _gridLayout
                            ? Row(
                                children: [
                                  Expanded(
                                    child: buildThumbCard(
                                      title: sampleTitles[0],
                                      up: 'UP 示范频道',
                                      stats: '12.5万播放',
                                      duration: '08:42',
                                      vertical: true,
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: buildThumbCard(
                                      title: sampleTitles[1],
                                      up: '创意实验室',
                                      stats: '6.8万播放',
                                      duration: '04:19',
                                      vertical: true,
                                    ),
                                  ),
                                ],
                              )
                            : Column(
                                children: [
                                  buildThumbCard(
                                    title: sampleTitles[0],
                                    up: 'UP 示范频道',
                                    stats: '12.5万播放 · 1.2万赞',
                                    duration: '08:42',
                                  ),
                                  const SizedBox(height: 6),
                                  buildThumbCard(
                                    title: sampleTitles[1],
                                    up: '创意实验室',
                                    stats: '6.8万播放 · 4.1千收藏',
                                    duration: '04:19',
                                  ),
                                ],
                              ),
                      ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(10, 0, 10, 6),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 8,
                        ),
                        decoration: ShapeDecoration(
                          color: tokens.cardColor,
                          shape: tokens.cardShape(radius: tokens.isFluent ? 8 : 16),
                        ),
                        child: Column(
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Flexible(
                                  child: Wrap(
                                    spacing: 8,
                                    runSpacing: 6,
                                    children: [
                                      FilledButton.tonal(
                                        style: FilledButton.styleFrom(
                                          visualDensity: VisualDensity.compact,
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 10,
                                          ),
                                        ),
                                        onPressed: () => setState(
                                          () => _sampleSwitch = !_sampleSwitch,
                                        ),
                                        child: Text(
                                          _sampleSwitch ? '已关注 UP' : '+ 关注',
                                          style: const TextStyle(fontSize: 12),
                                        ),
                                      ),
                                      FilledButton(
                                        style: FilledButton.styleFrom(
                                          visualDensity: VisualDensity.compact,
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 10,
                                          ),
                                        ),
                                        onPressed: () {},
                                        child: const Text(
                                          '立即播放',
                                          style: TextStyle(fontSize: 12),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 8),
                                DesignSwitch(
                                  value: _sampleSwitch,
                                  onChanged: (v) =>
                                      setState(() => _sampleSwitch = v),
                                ),
                              ],
                            ),
                            Slider(
                              value: _sampleProgress,
                              onChanged: (v) =>
                                  setState(() => _sampleProgress = v),
                            ),
                          ],
                        ),
                      ),
                    ),
                    if (tokens.isMaterial)
                      NavigationBar(
                        height: 58,
                        selectedIndex: _navIndex,
                        onDestinationSelected: (i) =>
                            setState(() => _navIndex = i),
                        destinations: NavigationBarType.values
                            .take(3)
                            .map(
                              (item) => NavigationDestination(
                                icon: item.icon,
                                selectedIcon: item.selectIcon,
                                label: item.label,
                              ),
                            )
                            .toList(),
                      )
                    else
                      DecoratedBox(
                        decoration: BoxDecoration(
                          color: tokens.isFluent
                              ? tokens.sidebarColor
                              : tokens.cardColor,
                          border: Border(
                            top: BorderSide(color: tokens.hairlineColor),
                          ),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 6,
                          ),
                          child: LayoutBuilder(
                            builder: (context, constraints) {
                              final slotW = constraints.maxWidth / 3;
                              final dur = AppMotion.navIndicatorDuration;
                              return SizedBox(
                                height: 44,
                                child: Stack(
                                  children: [
                                    AnimatedPositioned(
                                      duration: dur,
                                      curve: AppMotion.popCurve,
                                      left: _navIndex * slotW + 2,
                                      top: 0,
                                      bottom: 0,
                                      width: math.max(24.0, slotW - 4),
                                      child: DecoratedBox(
                                        decoration: ShapeDecoration(
                                          color: tokens.isFluent
                                              ? tokens.cardColor
                                              : cs.primary.withValues(alpha: 0.12),
                                          shape: tokens.useSquircle
                                              ? const RoundedSuperellipseBorder(
                                                  borderRadius: BorderRadius.all(
                                                    Radius.circular(14),
                                                  ),
                                                )
                                              : RoundedRectangleBorder(
                                                  borderRadius: BorderRadius.all(
                                                    Radius.circular(
                                                      tokens.navRadius,
                                                    ),
                                                  ),
                                                  side: tokens.isFluent
                                                      ? BorderSide(
                                                          color: tokens
                                                              .hairlineColor,
                                                        )
                                                      : BorderSide.none,
                                                ),
                                        ),
                                      ),
                                    ),
                                    if (tokens.isFluent)
                                      AnimatedPositioned(
                                        duration: dur,
                                        curve: AppMotion.popCurve,
                                        left: _navIndex * slotW + (slotW - 16) / 2,
                                        bottom: 2,
                                        width: 16,
                                        height: 2.2,
                                        child: DecoratedBox(
                                          decoration: BoxDecoration(
                                            color: cs.primary,
                                            borderRadius: const BorderRadius.all(
                                              Radius.circular(1.5),
                                            ),
                                          ),
                                        ),
                                      ),
                                    Row(
                                      children: List.generate(3, (i) {
                                        final item = NavigationBarType.values[i];
                                        final sel = _navIndex == i;
                                        return Expanded(
                                          child: DesignInteractive(
                                            onTap: () =>
                                                setState(() => _navIndex = i),
                                            borderRadius: BorderRadius.all(
                                              Radius.circular(tokens.navRadius),
                                            ),
                                            enablePressScale: false,
                                            child: Center(
                                              child: Column(
                                                mainAxisSize: MainAxisSize.min,
                                                children: [
                                                  DesignThemeIcon(
                                                    role: item.iconRole,
                                                    selected: sel,
                                                    size: 18,
                                                    color: sel
                                                        ? cs.primary
                                                        : cs.onSurfaceVariant,
                                                  ),
                                                  const SizedBox(height: 1),
                                                  Text(
                                                    item.label,
                                                    style: TextStyle(
                                                      fontSize: 10.5,
                                                      fontWeight: sel
                                                          ? FontWeight.w700
                                                          : FontWeight.w500,
                                                      color: sel
                                                          ? (tokens.isFluent
                                                                ? cs.onSurface
                                                                : cs.primary)
                                                          : cs.onSurfaceVariant,
                                                    ),
                                                  ),
                                                  if (tokens.isFluent)
                                                    const SizedBox(height: 3),
                                                ],
                                              ),
                                            ),
                                          ),
                                        );
                                      }),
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
            ),
          ),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          alignment: WrapAlignment.center,
          children: swatches
              .map(
                (s) => Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 9,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: s.$2,
                    borderRadius: const BorderRadius.all(Radius.circular(8)),
                  ),
                  child: Text(
                    '${s.$1} ${_hexColor(s.$2)}',
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w600,
                      color: s.$3,
                    ),
                  ),
                ),
              )
              .toList(),
        ),
      ],
    );
  }
}
