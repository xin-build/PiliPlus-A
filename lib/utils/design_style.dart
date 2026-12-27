import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:PiliPlus/common/widgets/motion_widgets.dart';
import 'package:PiliPlus/models/common/theme/ui_design_style.dart';
import 'package:PiliPlus/utils/app_theme_icons.dart';
import 'package:PiliPlus/utils/extension/get_ext.dart';
import 'package:PiliPlus/utils/feed_back.dart';
import 'package:PiliPlus/utils/motion_utils.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

/// 全局设计体系控制器与跨风格原生组件集
abstract final class AppDesign {
  static UiDesignStyle get currentStyle {
    try {
      return Pref.uiDesignStyle;
    } catch (_) {
      return UiDesignStyle.material;
    }
  }

  static Future<void> setStyle(UiDesignStyle style) async {
    final writeFuture = GStorage.setting.put(
      SettingBoxKey.uiDesignStyle,
      style.index,
    );
    AppMotion.notifyChanged();
    try {
      if (Get.isRegistered<GetMaterialController>()) {
        Get.updateMyAppTheme();
      }
    } catch (_) {}
    await writeFuture;
  }

  static AppDesignTokens of(BuildContext context) {
    final ext = Theme.of(context).extension<AppDesignTokens>();
    if (ext != null) return ext;
    final theme = Theme.of(context);
    return AppDesignTokens.fromStyle(
      style: currentStyle,
      colorScheme: theme.colorScheme,
      isDark: theme.brightness == Brightness.dark,
    );
  }
}

/// 绑定在 [ThemeData.extensions] 中的设计规范令牌
@immutable
class AppDesignTokens extends ThemeExtension<AppDesignTokens> {
  const AppDesignTokens({
    required this.style,
    required this.canvasColor,
    required this.sidebarColor,
    required this.cardColor,
    required this.elevatedFillColor,
    required this.hairlineColor,
    required this.cardRadius,
    required this.controlRadius,
    required this.navRadius,
    required this.cardBorderWidth,
    required this.useSquircle,
    required this.useLargeHeader,
    required this.useCardNavWrapper,
  });

  final UiDesignStyle style;
  final Color canvasColor;
  final Color sidebarColor;
  final Color cardColor;
  final Color elevatedFillColor;
  final Color hairlineColor;
  final double cardRadius;
  final double controlRadius;
  final double navRadius;
  final double cardBorderWidth;
  final bool useSquircle;
  final bool useLargeHeader;
  final bool useCardNavWrapper;

  bool get isMaterial => style == UiDesignStyle.material;
  bool get isMiuix => style == UiDesignStyle.miuix;
  bool get isFluent => style == UiDesignStyle.fluent;

  factory AppDesignTokens.fromStyle({
    required UiDesignStyle style,
    required ColorScheme colorScheme,
    required bool isDark,
  }) {
    switch (style) {
      case UiDesignStyle.miuix:
        // 纯味 Xiaomi HyperOS（对齐 compose-miuix-ui/miuix）：中性纯黑/浅灰画布 + #242424/#FFFFFF 16dp 超椭圆卡片 + #393939/#E0E0E0 细分隔线
        return AppDesignTokens(
          style: UiDesignStyle.miuix,
          canvasColor: isDark
              ? const Color(0xFF000000)
              : const Color(0xFFF7F7F7),
          sidebarColor: isDark
              ? const Color(0xFF0A0A0D)
              : const Color(0xFFF3F4F6),
          cardColor: isDark ? const Color(0xFF242424) : Colors.white,
          elevatedFillColor: isDark
              ? const Color(0xFF292929)
              : const Color(0xFFF0F0F0),
          hairlineColor: isDark
              ? const Color(0xFF393939)
              : const Color(0xFFE0E0E0),
          cardRadius: 16.0,
          controlRadius: 10.0,
          navRadius: 12.0,
          cardBorderWidth: 0.0,
          useSquircle: true,
          useLargeHeader: true,
          useCardNavWrapper: true,
        );

      case UiDesignStyle.fluent:
        // 纯味 WinUI 3 Fluent（对齐 bdlukaa/fluent_ui & WinUI-Gallery）：Mica 底板 + Layer 内容板 + 4px/8px 利落圆角与 CardStroke 描边
        return AppDesignTokens(
          style: UiDesignStyle.fluent,
          canvasColor: Color.alphaBlend(
            colorScheme.primary.withValues(alpha: isDark ? 0.014 : 0.010),
            isDark ? const Color(0xFF272727) : const Color(0xFFF9F9F9),
          ),
          sidebarColor: Color.alphaBlend(
            colorScheme.primary.withValues(alpha: isDark ? 0.022 : 0.016),
            isDark ? const Color(0xFF202020) : const Color(0xFFF3F3F3),
          ),
          cardColor: isDark ? const Color(0xFF2D2D2D) : Colors.white,
          elevatedFillColor: isDark
              ? const Color(0xFF373737)
              : const Color(0xFFF3F3F3),
          hairlineColor: isDark
              ? const Color(0x16FFFFFF)
              : const Color(0x14000000),
          cardRadius: 8.0,
          controlRadius: 4.0,
          navRadius: 4.0,
          cardBorderWidth: 1.0,
          useSquircle: false,
          useLargeHeader: true,
          useCardNavWrapper: false,
        );

      case UiDesignStyle.material:
        return AppDesignTokens(
          style: UiDesignStyle.material,
          canvasColor: colorScheme.surface,
          sidebarColor: colorScheme.surfaceContainerLowest.withValues(
            alpha: 0.72,
          ),
          cardColor: colorScheme.surfaceContainerLow,
          elevatedFillColor: colorScheme.surfaceContainerHighest,
          hairlineColor: colorScheme.outlineVariant.withValues(alpha: 0.22),
          cardRadius: 14.0,
          controlRadius: 10.0,
          navRadius: 10.0,
          cardBorderWidth: 1.0,
          useSquircle: false,
          useLargeHeader: false,
          useCardNavWrapper: true,
        );
    }
  }

  /// 按当前设计体系生成容器 Shape（Miuix 连续超椭圆、Fluent 1px 棱角描边）
  ShapeBorder cardShape({
    double? radius,
    Color? borderColor,
    double? borderWidth,
  }) {
    final r = radius ?? cardRadius;
    final bw = borderWidth ?? cardBorderWidth;
    final side = bw > 0
        ? BorderSide(color: borderColor ?? hairlineColor, width: bw)
        : BorderSide.none;
    if (useSquircle) {
      return RoundedSuperellipseBorder(
        borderRadius: BorderRadius.all(Radius.circular(r)),
        side: side,
      );
    }
    return RoundedRectangleBorder(
      borderRadius: BorderRadius.all(Radius.circular(r)),
      side: side,
    );
  }

  BorderRadius borderRadius([double? radius]) =>
      BorderRadius.all(Radius.circular(radius ?? cardRadius));

  @override
  AppDesignTokens copyWith({
    UiDesignStyle? style,
    Color? canvasColor,
    Color? sidebarColor,
    Color? cardColor,
    Color? elevatedFillColor,
    Color? hairlineColor,
    double? cardRadius,
    double? controlRadius,
    double? navRadius,
    double? cardBorderWidth,
    bool? useSquircle,
    bool? useLargeHeader,
    bool? useCardNavWrapper,
  }) {
    return AppDesignTokens(
      style: style ?? this.style,
      canvasColor: canvasColor ?? this.canvasColor,
      sidebarColor: sidebarColor ?? this.sidebarColor,
      cardColor: cardColor ?? this.cardColor,
      elevatedFillColor: elevatedFillColor ?? this.elevatedFillColor,
      hairlineColor: hairlineColor ?? this.hairlineColor,
      cardRadius: cardRadius ?? this.cardRadius,
      controlRadius: controlRadius ?? this.controlRadius,
      navRadius: navRadius ?? this.navRadius,
      cardBorderWidth: cardBorderWidth ?? this.cardBorderWidth,
      useSquircle: useSquircle ?? this.useSquircle,
      useLargeHeader: useLargeHeader ?? this.useLargeHeader,
      useCardNavWrapper: useCardNavWrapper ?? this.useCardNavWrapper,
    );
  }

  @override
  AppDesignTokens lerp(ThemeExtension<AppDesignTokens>? other, double t) {
    if (other is! AppDesignTokens) return this;
    return t < 0.5 ? this : other;
  }
}

extension DesignContextExt on BuildContext {
  AppDesignTokens get design => AppDesign.of(this);
}

/// 跨体系原生交互反馈容器：
/// - Material：M3 InkWell 涟漪
/// - Miuix：零水波纹 + 按下轻缩放回弹 + 柔和遮罩
/// - Fluent：零水波纹 + SubtleFill 悬停态高亮与按压微态
class DesignInteractive extends StatefulWidget {
  const DesignInteractive({
    super.key,
    required this.child,
    this.onTap,
    this.onLongPress,
    this.onSecondaryTap,
    this.borderRadius,
    this.shape,
    this.backgroundColor,
    this.enablePressScale = true,
  });

  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final VoidCallback? onSecondaryTap;
  final BorderRadius? borderRadius;
  final ShapeBorder? shape;
  final Color? backgroundColor;
  final bool enablePressScale;

  @override
  State<DesignInteractive> createState() => _DesignInteractiveState();
}

class _DesignInteractiveState extends State<DesignInteractive> {
  bool _hovered = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final tokens = AppDesign.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final effectiveRadius =
        widget.borderRadius ??
        BorderRadius.all(Radius.circular(tokens.controlRadius));

    if (tokens.isMaterial) {
      return Material(
        color: widget.backgroundColor ?? Colors.transparent,
        shape: widget.shape,
        borderRadius: widget.shape == null ? effectiveRadius : null,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: widget.onTap,
          onLongPress: widget.onLongPress,
          onSecondaryTap: widget.onSecondaryTap,
          borderRadius: effectiveRadius,
          customBorder: widget.shape,
          child: widget.child,
        ),
      );
    }

    final Color overlayColor;
    if (tokens.isMiuix) {
      overlayColor = _pressed
          ? (isDark
                ? Colors.white.withValues(alpha: 0.08)
                : Colors.black.withValues(alpha: 0.055))
          : (_hovered
                ? (isDark
                      ? Colors.white.withValues(alpha: 0.03)
                      : Colors.black.withValues(alpha: 0.025))
                : Colors.transparent);
    } else {
      // Fluent WinUI 3 SubtleFill states
      overlayColor = _pressed
          ? (isDark
                ? Colors.white.withValues(alpha: 0.095)
                : Colors.black.withValues(alpha: 0.065))
          : (_hovered
                ? (isDark
                      ? Colors.white.withValues(alpha: 0.055)
                      : Colors.black.withValues(alpha: 0.038))
                : Colors.transparent);
    }

    final Decoration boxDeco = widget.shape != null
        ? ShapeDecoration(
            color: Color.alphaBlend(
              overlayColor,
              widget.backgroundColor ?? Colors.transparent,
            ),
            shape: widget.shape!,
          )
        : (tokens.useSquircle
              ? ShapeDecoration(
                  color: Color.alphaBlend(
                    overlayColor,
                    widget.backgroundColor ?? Colors.transparent,
                  ),
                  shape: RoundedSuperellipseBorder(
                    borderRadius: effectiveRadius,
                  ),
                )
              : BoxDecoration(
                  color: Color.alphaBlend(
                    overlayColor,
                    widget.backgroundColor ?? Colors.transparent,
                  ),
                  borderRadius: effectiveRadius,
                ));

    Widget surface = AnimatedContainer(
      duration: AppMotion.scaleDuration(
        const Duration(milliseconds: 90),
        minMs: 30,
        maxMs: 140,
      ),
      decoration: boxDeco,
      // Provide a transparent Material above the painted DecoratedBox so nested
      // ListTiles / InkWells render ripples visibly without debugCheckHasMaterial errors.
      child: Material(
        type: MaterialType.transparency,
        child: widget.child,
      ),
    );

    if (!tokens.isMaterial &&
        widget.enablePressScale &&
        AppMotion.microInteraction) {
      surface = AnimatedScale(
        scale: _pressed ? (tokens.isFluent ? 0.986 : 0.974) : 1.0,
        duration: AppMotion.scaleDuration(
          Duration(
            milliseconds: _pressed
                ? (tokens.isFluent ? 42 : 55)
                : (tokens.isFluent ? 115 : 140),
          ),
          minMs: 25,
          maxMs: 200,
        ),
        curve: _pressed
            ? Curves.easeOutCubic
            : (tokens.isFluent
                  ? AppMotion.fluentDecelerate
                  : AppMotion.popCurve),
        child: surface,
      );
    }

    return MouseRegion(
      cursor: widget.onTap != null
          ? SystemMouseCursors.click
          : SystemMouseCursors.basic,
      onEnter: (_) {
        if (mounted && !_hovered) setState(() => _hovered = true);
      },
      onExit: (_) {
        if (mounted && (_hovered || _pressed)) {
          setState(() {
            _hovered = false;
            _pressed = false;
          });
        }
      },
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: widget.onTap == null
            ? null
            : (_) {
                if (mounted) setState(() => _pressed = true);
              },
        onTapUp: widget.onTap == null
            ? null
            : (_) {
                if (mounted) setState(() => _pressed = false);
              },
        onTapCancel: widget.onTap == null
            ? null
            : () {
                if (mounted) setState(() => _pressed = false);
              },
        onTap: widget.onTap,
        onLongPress: widget.onLongPress,
        onSecondaryTap: widget.onSecondaryTap,
        child: surface,
      ),
    );
  }
}

/// 跨体系自适应开关：Material 原生 M3、Miuix 澎湃胶囊、Fluent WinUI 3 ToggleSwitch
class DesignSwitch extends StatelessWidget {
  const DesignSwitch({
    super.key,
    required this.value,
    required this.onChanged,
    this.compact = false,
  });

  final bool value;
  final ValueChanged<bool>? onChanged;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final tokens = AppDesign.of(context);
    final cs = Theme.of(context).colorScheme;
    final dur = AppMotion.scaleDuration(
      const Duration(milliseconds: 195),
      minMs: 60,
      maxMs: 290,
    );

    if (tokens.isMaterial) {
      final sw = Switch(
        value: value,
        onChanged: onChanged,
        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
      );
      return compact
          ? Transform.scale(
              scale: 0.86,
              alignment: Alignment.centerRight,
              child: sw,
            )
          : sw;
    }

    if (tokens.isMiuix) {
      // 澎湃 HyperOS 胶囊开关（对齐 miuix_switch.kt）：49x28 轨道 + 20dp 纯白悬浮圆滑块（零勾号图标）
      final w = compact ? 44.0 : 49.0;
      final h = compact ? 25.0 : 28.0;
      final knob = compact ? 18.0 : 20.0;
      final isDark = Theme.of(context).brightness == Brightness.dark;
      final trackOff = isDark
          ? const Color(0xFF434343)
          : const Color(0xFFD6D6D6);
      return Semantics(
        toggled: value,
        enabled: onChanged != null,
        child: MouseRegion(
          cursor: onChanged != null
              ? SystemMouseCursors.click
              : SystemMouseCursors.basic,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onChanged == null ? null : () => onChanged!(!value),
            child: AnimatedOpacity(
              duration: dur,
              opacity: onChanged == null ? 0.45 : 1.0,
              child: AnimatedContainer(
                duration: dur,
                curve: AppMotion.decelerateCurve,
                width: w,
                height: h,
                padding: EdgeInsets.all(compact ? 3.5 : 4.0),
                decoration: BoxDecoration(
                  color: value ? cs.primary : trackOff,
                  borderRadius: const BorderRadius.all(Radius.circular(999)),
                ),
                child: AnimatedAlign(
                  duration: dur,
                  curve: AppMotion.popCurve,
                  alignment: value
                      ? Alignment.centerRight
                      : Alignment.centerLeft,
                  child: Container(
                    width: knob,
                    height: knob,
                    decoration: BoxDecoration(
                      color: Colors.white,
                      shape: BoxShape.circle,
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.16),
                          blurRadius: 4,
                          offset: const Offset(0, 1.5),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    // 纯味 WinUI 3 Fluent ToggleSwitch：40x20 描边胶囊 + 实心小圆点
    final w = compact ? 36.0 : 40.0;
    final h = compact ? 18.0 : 20.0;
    final knob = value ? (compact ? 11.0 : 12.0) : (compact ? 10.0 : 12.0);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Semantics(
      toggled: value,
      enabled: onChanged != null,
      child: MouseRegion(
        cursor: onChanged != null
            ? SystemMouseCursors.click
            : SystemMouseCursors.basic,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onChanged == null ? null : () => onChanged!(!value),
          child: AnimatedOpacity(
            duration: dur,
            opacity: onChanged == null ? 0.45 : 1.0,
            child: AnimatedContainer(
              duration: dur,
              curve: AppMotion.decelerateCurve,
              width: w,
              height: h,
              padding: const EdgeInsets.symmetric(horizontal: 3.5),
              decoration: BoxDecoration(
                color: value
                    ? cs.primary
                    : (isDark
                          ? const Color(0xFF1F1F1F)
                          : const Color(0xFFF3F3F3)),
                borderRadius: const BorderRadius.all(Radius.circular(999)),
                border: Border.all(
                  width: 1.0,
                  color: value
                      ? cs.primary
                      : (isDark
                            ? const Color(0x99FFFFFF)
                            : const Color(0x99000000)),
                ),
              ),
              child: AnimatedAlign(
                duration: dur,
                curve: AppMotion.decelerateCurve,
                alignment: value ? Alignment.centerRight : Alignment.centerLeft,
                child: AnimatedContainer(
                  duration: dur,
                  curve: AppMotion.decelerateCurve,
                  width: knob,
                  height: knob,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: value
                        ? cs.onPrimary
                        : cs.onSurfaceVariant.withValues(alpha: 0.85),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

BoxDecoration _slidingTrackDecoration(
  AppDesignTokens tokens,
  ColorScheme cs, {
  double? radius,
}) {
  return switch (tokens.style) {
    UiDesignStyle.miuix => BoxDecoration(
      color: tokens.elevatedFillColor,
      borderRadius: BorderRadius.all(Radius.circular(radius ?? 14)),
    ),
    UiDesignStyle.fluent => BoxDecoration(
      color: tokens.sidebarColor,
      borderRadius: BorderRadius.all(Radius.circular(radius ?? 4)),
      border: Border.all(color: tokens.hairlineColor),
    ),
    UiDesignStyle.material => BoxDecoration(
      color: cs.surfaceContainerHighest.withValues(alpha: 0.5),
      borderRadius: BorderRadius.all(Radius.circular(radius ?? 999)),
    ),
  };
}

BoxDecoration _activePlateDecoration(
  AppDesignTokens tokens,
  ColorScheme cs, {
  double? radius,
}) {
  if (tokens.isMiuix) {
    return BoxDecoration(
      color: tokens.cardColor,
      borderRadius: BorderRadius.all(Radius.circular(radius ?? 11)),
      boxShadow: [
        BoxShadow(
          color: Colors.black.withValues(alpha: 0.07),
          blurRadius: 6,
          offset: const Offset(0, 1.5),
        ),
      ],
    );
  }
  if (tokens.isFluent) {
    return BoxDecoration(
      color: tokens.cardColor,
      borderRadius: BorderRadius.all(Radius.circular(radius ?? 3)),
      border: Border.all(color: tokens.hairlineColor),
    );
  }
  return BoxDecoration(
    color: cs.secondaryContainer,
    borderRadius: BorderRadius.all(Radius.circular(radius ?? 999)),
  );
}

/// 跨体系原生分段控制器：
/// - Material：M3 Tonal 滑行分段胶囊
/// - Miuix：HyperOS 无描边滑动悬浮胶囊滑块
/// - Fluent：WinUI 3 SelectorBar（滑行抬起卡片底板 + 底部滑行主色指示线 + 图标弹跳）
class DesignSegmentedOption<T> {
  const DesignSegmentedOption({
    required this.value,
    required this.label,
    this.icon,
    this.iconRole,
  });

  final T value;
  final String label;
  final IconData? icon;
  final AppIconRole? iconRole;
}

class DesignSegmented<T> extends StatelessWidget {
  const DesignSegmented({
    super.key,
    required this.options,
    required this.value,
    required this.onChanged,
    this.compact = false,
    this.expand = true,
  });

  final List<DesignSegmentedOption<T>> options;
  final T value;
  final ValueChanged<T> onChanged;
  final bool compact;
  final bool expand;

  @override
  Widget build(BuildContext context) {
    final tokens = AppDesign.of(context);
    final cs = Theme.of(context).colorScheme;
    final double innerRadius = switch (tokens.style) {
      UiDesignStyle.fluent => 3.0,
      UiDesignStyle.miuix => 11.0,
      UiDesignStyle.material => 999.0,
    };

    return DecoratedBox(
      decoration: _slidingTrackDecoration(tokens, cs),
      child: Padding(
        padding: const EdgeInsets.all(3),
        child: _MeasuredSlidingBar<T>(
          options: options,
          value: value,
          onChanged: onChanged,
          compact: compact,
          expand: expand,
          scrollable: false,
          innerRadius: innerRadius,
        ),
      ),
    );
  }
}

/// 跨体系滑动指示横向选择条（用于筛选条件、排序、视图模式等横向选项，复刻 Fluent 滑行卡片 + 主色指示条手感）
class DesignChoiceStrip<T> extends StatelessWidget {
  const DesignChoiceStrip({
    super.key,
    required this.options,
    required this.value,
    required this.onChanged,
    this.compact = true,
    this.padding = const EdgeInsets.symmetric(horizontal: 12),
    this.showTrack = true,
  });

  final List<DesignSegmentedOption<T>> options;
  final T value;
  final ValueChanged<T> onChanged;
  final bool compact;
  final EdgeInsetsGeometry padding;
  final bool showTrack;

  @override
  Widget build(BuildContext context) {
    final tokens = AppDesign.of(context);
    final cs = Theme.of(context).colorScheme;
    final double innerRadius = switch (tokens.style) {
      UiDesignStyle.fluent => 4.0,
      UiDesignStyle.miuix => 12.0,
      UiDesignStyle.material => 20.0,
    };

    final inner = _MeasuredSlidingBar<T>(
      options: options,
      value: value,
      onChanged: onChanged,
      compact: compact,
      expand: false,
      scrollable: true,
      innerRadius: innerRadius,
    );

    if (!showTrack) {
      return Padding(padding: padding, child: inner);
    }

    return Padding(
      padding: padding,
      child: DecoratedBox(
        decoration: _slidingTrackDecoration(
          tokens,
          cs,
          radius: innerRadius + 2,
        ),
        child: Padding(padding: const EdgeInsets.all(3), child: inner),
      ),
    );
  }
}

class _MeasuredSlidingBar<T> extends StatefulWidget {
  const _MeasuredSlidingBar({
    required this.options,
    required this.value,
    required this.onChanged,
    required this.compact,
    required this.expand,
    required this.scrollable,
    required this.innerRadius,
  });

  final List<DesignSegmentedOption<T>> options;
  final T value;
  final ValueChanged<T> onChanged;
  final bool compact;
  final bool expand;
  final bool scrollable;
  final double innerRadius;

  @override
  State<_MeasuredSlidingBar<T>> createState() => _MeasuredSlidingBarState<T>();
}

class _MeasuredSlidingBarState<T> extends State<_MeasuredSlidingBar<T>> {
  final GlobalKey _stackKey = GlobalKey();
  late List<GlobalKey> _itemKeys;
  (double left, double width)? _activeRect;
  bool _postFrameScheduled = false;

  @override
  void initState() {
    super.initState();
    _syncKeys();
  }

  void _syncKeys() {
    _itemKeys = List<GlobalKey>.generate(
      widget.options.length,
      (_) => GlobalKey(),
      growable: false,
    );
    _scheduleMeasure();
  }

  void _scheduleMeasure({bool ensureVisible = false}) {
    if (_postFrameScheduled) return;
    _postFrameScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _postFrameScheduled = false;
      if (!mounted) return;
      final idx = widget.options.indexWhere((o) => o.value == widget.value);
      final rect = idx >= 0 ? _measureRect(idx) : null;
      if (rect != _activeRect) {
        setState(() => _activeRect = rect);
      }
      if (ensureVisible &&
          widget.scrollable &&
          idx >= 0 &&
          idx < _itemKeys.length) {
        final ctx = _itemKeys[idx].currentContext;
        if (ctx != null) {
          Scrollable.ensureVisible(
            ctx,
            duration: AppMotion.shortDuration,
            curve: AppMotion.decelerateCurve,
            alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
          );
        }
      }
    });
  }

  @override
  void didUpdateWidget(covariant _MeasuredSlidingBar<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.options.length != widget.options.length) {
      _syncKeys();
    } else if (oldWidget.value != widget.value) {
      _scheduleMeasure(ensureVisible: true);
    } else {
      _scheduleMeasure();
    }
  }

  (double left, double width)? _measureRect(int index) {
    if (index < 0 || index >= _itemKeys.length) return null;
    final stackObj = _stackKey.currentContext?.findRenderObject();
    final itemObj = _itemKeys[index].currentContext?.findRenderObject();
    if (stackObj is! RenderBox ||
        itemObj is! RenderBox ||
        !stackObj.hasSize ||
        !itemObj.hasSize ||
        !stackObj.attached ||
        !itemObj.attached) {
      return null;
    }
    final offset = itemObj.localToGlobal(Offset.zero, ancestor: stackObj);
    return (offset.dx, itemObj.size.width);
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AppDesign.of(context);
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final dur = AppMotion.navIndicatorDuration;
    final selIdx = widget.options.indexWhere((o) => o.value == widget.value);

    return LayoutBuilder(
      builder: (context, constraints) {
        final bool canExpand =
            widget.expand &&
            !widget.scrollable &&
            constraints.hasBoundedWidth &&
            widget.options.isNotEmpty;

        double? plateLeft;
        double? plateWidth;
        if (canExpand && selIdx >= 0) {
          final slotW = constraints.maxWidth / widget.options.length;
          plateLeft = selIdx * slotW;
          plateWidth = slotW;
        } else if (selIdx >= 0) {
          final measured = _activeRect;
          if (measured != null) {
            plateLeft = measured.$1;
            plateWidth = measured.$2;
          } else {
            _scheduleMeasure();
          }
        }

        final row = Row(
          mainAxisSize: canExpand ? MainAxisSize.max : MainAxisSize.min,
          children: List.generate(widget.options.length, (i) {
            final opt = widget.options[i];
            final active = i == selIdx;
            final Color fg = active
                ? (tokens.isFluent
                      ? cs.onSurface
                      : (tokens.isMiuix ? cs.primary : cs.onSecondaryContainer))
                : cs.onSurfaceVariant;

            final itemContent = DesignInteractive(
              borderRadius: BorderRadius.all(
                Radius.circular(widget.innerRadius),
              ),
              enablePressScale: false,
              onTap: () => widget.onChanged(opt.value),
              child: Container(
                padding: EdgeInsets.fromLTRB(
                  canExpand ? 4 : (widget.compact ? 11 : 13),
                  widget.compact ? 6 : 7,
                  canExpand ? 4 : (widget.compact ? 11 : 13),
                  widget.compact
                      ? (tokens.isFluent ? 8 : 6)
                      : (tokens.isFluent ? 9 : 7),
                ),
                decoration: (plateLeft == null && active)
                    ? _activePlateDecoration(
                        tokens,
                        cs,
                        radius: widget.innerRadius,
                      )
                    : null,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (opt.iconRole != null || opt.icon != null) ...[
                      MotionIconPop(
                        child: KeyedSubtree(
                          key: ValueKey('seg_${opt.value}_$active'),
                          child: DesignThemeIcon(
                            role: opt.iconRole,
                            icon: opt.icon,
                            selected: active,
                            size: widget.compact ? 13.5 : 15,
                            color: fg,
                          ),
                        ),
                      ),
                      const SizedBox(width: 4),
                    ],
                    Flexible(
                      fit: canExpand ? FlexFit.loose : FlexFit.tight,
                      child: AnimatedDefaultTextStyle(
                        duration: AppMotion.shortDuration,
                        style:
                            (widget.compact
                                    ? theme.textTheme.labelSmall
                                    : theme.textTheme.labelMedium)!
                                .copyWith(
                                  fontWeight: active
                                      ? FontWeight.w700
                                      : FontWeight.w500,
                                  color: fg,
                                ),
                        child: Text(
                          opt.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.center,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );

            if (canExpand) {
              return Expanded(
                child: KeyedSubtree(key: _itemKeys[i], child: itemContent),
              );
            }
            return Padding(
              key: _itemKeys[i],
              padding: EdgeInsets.only(
                right: i == widget.options.length - 1 ? 0 : 2,
              ),
              child: IntrinsicWidth(child: itemContent),
            );
          }),
        );

        final double accentWidth = plateWidth == null
            ? 14.0
            : math.min(
                tokens.isMaterial ? 20.0 : 18.0,
                math.max(8.0, plateWidth - 8),
              );
        final stack = Stack(
          key: _stackKey,
          alignment: Alignment.centerLeft,
          children: [
            if (plateLeft != null && plateWidth != null)
              AnimatedPositioned(
                duration: dur,
                curve: AppMotion.popCurve,
                left: plateLeft,
                top: 0,
                bottom: 0,
                width: math.max(12.0, plateWidth),
                child: DecoratedBox(
                  decoration: _activePlateDecoration(
                    tokens,
                    cs,
                    radius: widget.innerRadius,
                  ),
                ),
              ),
            row,
            if (plateLeft != null && plateWidth != null)
              AnimatedPositioned(
                duration: dur,
                curve: AppMotion.popCurve,
                left: plateLeft + math.max(0.0, (plateWidth - accentWidth) / 2),
                bottom: tokens.isFluent ? 2 : 1.5,
                width: accentWidth,
                height: tokens.isMiuix ? 2.6 : (tokens.isMaterial ? 2.5 : 2.2),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: cs.primary,
                    borderRadius: BorderRadius.all(
                      Radius.circular(tokens.isFluent ? 1.5 : 999),
                    ),
                  ),
                ),
              ),
          ],
        );

        if (widget.scrollable) {
          return SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: stack,
          );
        }
        return stack;
      },
    );
  }
}

/// 跨体系独立单选/多选标签芯片（用于 Wrap 多行条件筛选与标签切换，适配 Fluent 4px 底部主色条与 Miuix 超椭圆卡片）
class DesignChoiceChip extends StatelessWidget {
  const DesignChoiceChip({
    super.key,
    required this.selected,
    required this.label,
    required this.onSelected,
    this.icon,
    this.iconRole,
    this.enabled = true,
  });

  final bool selected;
  final Widget label;
  final ValueChanged<bool>? onSelected;
  final IconData? icon;
  final AppIconRole? iconRole;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final tokens = AppDesign.of(context);
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final dur = AppMotion.shortDuration;

    final double radius = switch (tokens.style) {
      UiDesignStyle.fluent => 4.0,
      UiDesignStyle.miuix => 12.0,
      UiDesignStyle.material => 999.0,
    };

    final Color bg = selected
        ? (tokens.isFluent
              ? tokens.cardColor
              : (tokens.isMiuix
                    ? cs.primary.withValues(alpha: 0.14)
                    : cs.secondaryContainer))
        : (tokens.isFluent
              ? tokens.sidebarColor
              : (tokens.isMiuix
                    ? tokens.elevatedFillColor
                    : cs.surfaceContainerHighest.withValues(alpha: 0.45)));

    final Color fg = !enabled
        ? theme.disabledColor
        : (selected
              ? (tokens.isFluent
                    ? cs.onSurface
                    : (tokens.isMiuix ? cs.primary : cs.onSecondaryContainer))
              : cs.onSurfaceVariant);

    final ShapeBorder shape = tokens.useSquircle
        ? RoundedSuperellipseBorder(
            borderRadius: BorderRadius.all(Radius.circular(radius)),
            side: selected
                ? BorderSide(color: cs.primary.withValues(alpha: 0.35))
                : BorderSide.none,
          )
        : RoundedRectangleBorder(
            borderRadius: BorderRadius.all(Radius.circular(radius)),
            side: BorderSide(
              color: selected && tokens.isFluent
                  ? cs.primary.withValues(alpha: 0.45)
                  : (tokens.isFluent
                        ? tokens.hairlineColor
                        : Colors.transparent),
            ),
          );

    return Opacity(
      opacity: enabled ? 1.0 : 0.5,
      child: AnimatedScale(
        scale: selected && tokens.isMiuix && AppMotion.microInteraction
            ? 1.02
            : 1.0,
        duration: dur,
        curve: AppMotion.popCurve,
        child: DesignInteractive(
          onTap: enabled && onSelected != null
              ? () => onSelected!(!selected)
              : null,
          enablePressScale: tokens.isMiuix,
          shape: shape,
          backgroundColor: bg,
          child: Stack(
            alignment: Alignment.bottomCenter,
            children: [
              Padding(
                padding: EdgeInsets.fromLTRB(
                  11,
                  6,
                  11,
                  selected ? 8 : 6,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (iconRole != null || icon != null) ...[
                      MotionIconPop(
                        child: KeyedSubtree(
                          key: ValueKey('chip_${label.hashCode}_$selected'),
                          child: DesignThemeIcon(
                            role: iconRole,
                            icon: icon,
                            selected: selected,
                            size: 14.5,
                            color: fg,
                          ),
                        ),
                      ),
                      const SizedBox(width: 5),
                    ],
                    Flexible(
                      child: DefaultTextStyle(
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style:
                            (theme.textTheme.labelMedium ?? const TextStyle())
                                .copyWith(
                                  fontSize: 12.5,
                                  fontWeight: selected
                                      ? FontWeight.w700
                                      : FontWeight.w500,
                                  color: fg,
                                ),
                        child: label,
                      ),
                    ),
                  ],
                ),
              ),
              AnimatedOpacity(
                opacity: selected ? 1.0 : 0.0,
                duration: AppMotion.shortDuration,
                curve: AppMotion.decelerateCurve,
                child: AnimatedScale(
                  scale: selected ? 1.0 : 0.0,
                  duration: AppMotion.navIndicatorDuration,
                  curve: AppMotion.popCurve,
                  child: Container(
                    width: tokens.isMaterial ? 16 : 14,
                    height: tokens.isMiuix ? 2.6 : 2.2,
                    margin: const EdgeInsets.only(bottom: 2),
                    decoration: BoxDecoration(
                      color: cs.primary,
                      borderRadius: BorderRadius.all(
                        Radius.circular(tokens.isFluent ? 1.5 : 999),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 跨体系独立搜索栏：
/// - Material：M3 圆角药丸搜索框
/// - Miuix：HyperOS 极简灰底无框超椭圆输入/按钮栏（左侧放大镜）
/// - Fluent：WinUI 3 AutoSuggestBox（4px 锐利方框 + 右侧放大镜 + 底部 1.5px 主题强调线）
class DesignSearchBox extends StatefulWidget {
  const DesignSearchBox({
    super.key,
    required this.hintText,
    this.onTap,
    this.controller,
    this.onChanged,
    this.onSubmitted,
    this.onClear,
    this.focusNode,
    this.autofocus = false,
    this.textInputAction = TextInputAction.search,
    this.iconRole = AppIconRole.search,
    this.height,
  });

  final String hintText;
  final VoidCallback? onTap;
  final TextEditingController? controller;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final VoidCallback? onClear;
  final FocusNode? focusNode;
  final bool autofocus;
  final TextInputAction textInputAction;
  final AppIconRole iconRole;
  final double? height;

  @override
  State<DesignSearchBox> createState() => _DesignSearchBoxState();
}

class _DesignSearchBoxState extends State<DesignSearchBox> {
  FocusNode? _ownedFocus;
  bool _focused = false;

  FocusNode get _effectiveFocus =>
      widget.focusNode ?? (_ownedFocus ??= FocusNode());

  @override
  void initState() {
    super.initState();
    _effectiveFocus.addListener(_onFocusChanged);
    _focused = _effectiveFocus.hasFocus;
  }

  @override
  void didUpdateWidget(covariant DesignSearchBox oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.focusNode != widget.focusNode) {
      (oldWidget.focusNode ?? _ownedFocus)?.removeListener(_onFocusChanged);
      _effectiveFocus.addListener(_onFocusChanged);
      _focused = _effectiveFocus.hasFocus;
    }
  }

  void _onFocusChanged() {
    if (mounted) {
      setState(() => _focused = _effectiveFocus.hasFocus);
    }
  }

  @override
  void dispose() {
    (widget.focusNode ?? _ownedFocus)?.removeListener(_onFocusChanged);
    _ownedFocus?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AppDesign.of(context);
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final h =
        widget.height ??
        (tokens.isFluent ? 34.0 : (tokens.isMiuix ? 40.0 : 44.0));
    final radius = tokens.isFluent ? 4.0 : (tokens.isMiuix ? 20.0 : 24.0);

    final Widget inner;
    if (widget.controller == null) {
      inner = Row(
        children: [
          if (!tokens.isFluent) ...[
            const SizedBox(width: 14),
            DesignThemeIcon(
              role: widget.iconRole,
              size: tokens.isMiuix ? 18 : 20,
              color: cs.onSurfaceVariant,
            ),
            const SizedBox(width: 8),
          ] else
            const SizedBox(width: 12),
          Expanded(
            child: Text(
              widget.hintText,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodyMedium?.copyWith(
                fontSize: tokens.isFluent ? 13 : 14,
                color: cs.onSurfaceVariant.withValues(alpha: 0.8),
              ),
            ),
          ),
          if (tokens.isFluent) ...[
            DesignThemeIcon(
              role: widget.iconRole,
              size: 16,
              color: cs.onSurfaceVariant,
            ),
            const SizedBox(width: 10),
          ] else
            const SizedBox(width: 10),
        ],
      );
    } else {
      inner = ValueListenableBuilder<TextEditingValue>(
        valueListenable: widget.controller!,
        builder: (context, value, _) {
          final hasText = value.text.isNotEmpty;
          return TextField(
            controller: widget.controller,
            focusNode: _effectiveFocus,
            autofocus: widget.autofocus,
            textInputAction: widget.textInputAction,
            onChanged: widget.onChanged,
            onSubmitted: widget.onSubmitted,
            style: theme.textTheme.bodyMedium?.copyWith(
              fontSize: tokens.isFluent ? 13 : 14,
            ),
            decoration: InputDecoration(
              hintText: widget.hintText,
              hintStyle: TextStyle(
                fontSize: tokens.isFluent ? 13 : 14,
                color: cs.onSurfaceVariant.withValues(alpha: 0.75),
              ),
              prefixIcon: tokens.isFluent
                  ? null
                  : Padding(
                      padding: const EdgeInsets.all(11),
                      child: DesignThemeIcon(
                        role: widget.iconRole,
                        selected: _focused || hasText,
                        size: 18,
                        color: _focused ? cs.primary : cs.onSurfaceVariant,
                      ),
                    ),
              suffixIcon: hasText
                  ? IconButton(
                      tooltip: '清空',
                      icon: const DesignThemeIcon(
                        role: AppIconRole.close,
                        size: 16,
                      ),
                      onPressed:
                          widget.onClear ??
                          () {
                            widget.controller!.clear();
                            widget.onChanged?.call('');
                          },
                    )
                  : (tokens.isFluent
                        ? Padding(
                            padding: const EdgeInsets.all(8),
                            child: DesignThemeIcon(
                              role: widget.iconRole,
                              selected: _focused,
                              size: 16,
                              color: _focused
                                  ? cs.primary
                                  : cs.onSurfaceVariant,
                            ),
                          )
                        : null),
              isDense: true,
              border: InputBorder.none,
              enabledBorder: InputBorder.none,
              focusedBorder: InputBorder.none,
              contentPadding: EdgeInsets.symmetric(
                horizontal: tokens.isFluent ? 12 : 4,
                vertical: tokens.isFluent ? 7 : 9,
              ),
            ),
          );
        },
      );
    }

    final Color bg = switch (tokens.style) {
      UiDesignStyle.fluent => tokens.cardColor,
      UiDesignStyle.miuix => tokens.elevatedFillColor,
      UiDesignStyle.material => cs.surfaceContainerHighest.withValues(
        alpha: 0.55,
      ),
    };

    final ShapeBorder shape = tokens.isFluent
        ? RoundedRectangleBorder(
            borderRadius: BorderRadius.all(Radius.circular(radius)),
            side: BorderSide(color: tokens.hairlineColor),
          )
        : (tokens.useSquircle
              ? RoundedSuperellipseBorder(
                  borderRadius: BorderRadius.all(Radius.circular(radius)),
                )
              : RoundedRectangleBorder(
                  borderRadius: BorderRadius.all(Radius.circular(radius)),
                ));

    final Widget box = Container(
      height: h,
      decoration: ShapeDecoration(color: bg, shape: shape),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        alignment: Alignment.center,
        children: [
          inner,
          if (tokens.isFluent)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: AnimatedContainer(
                duration: AppMotion.shortDuration,
                height: _focused ? 2.0 : 1.0,
                color: _focused ? cs.primary : tokens.hairlineColor,
              ),
            ),
        ],
      ),
    );

    if (widget.onTap != null && widget.controller == null) {
      return DesignInteractive(
        onTap: widget.onTap,
        shape: shape,
        borderRadius: BorderRadius.all(Radius.circular(radius)),
        child: box,
      );
    }
    return box;
  }
}

/// 跨体系原生设置图标容器：
/// - Miuix：澎湃 HyperOS 圆润彩色微底方块徽章（30x30 squircle）
/// - Fluent：无外框纯净 18px WinUI 单色线性图标
/// - Material：M3 21px 原生图标
class DesignSettingIconBadge extends StatelessWidget {
  const DesignSettingIconBadge({
    super.key,
    required this.icon,
    this.iconRole,
    this.active = false,
    this.accentColor,
    this.boxed = true,
  });

  final IconData icon;
  final AppIconRole? iconRole;
  final bool active;
  final Color? accentColor;
  final bool boxed;

  Widget _buildIcon({required double size, required Color color}) {
    return MotionIconPop(
      child: KeyedSubtree(
        key: ValueKey('badge_${iconRole?.name ?? icon.codePoint}_$active'),
        child: DesignThemeIcon(
          role: iconRole,
          icon: icon,
          selected: active,
          size: size,
          color: color,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AppDesign.of(context);
    final cs = Theme.of(context).colorScheme;
    final accent = accentColor ?? cs.primary;

    if (tokens.isMiuix) {
      if (!boxed) {
        return SizedBox(
          width: 24,
          height: 24,
          child: Center(
            child: _buildIcon(
              size: 19,
              color: active ? accent : cs.onSurfaceVariant,
            ),
          ),
        );
      }
      final bg = active ? accent : accent.withValues(alpha: 0.13);
      final fg = active ? cs.onPrimary : accent;
      return AnimatedContainer(
        duration: AppMotion.shortDuration,
        curve: AppMotion.decelerateCurve,
        width: 28,
        height: 28,
        decoration: ShapeDecoration(
          color: bg,
          shape: const RoundedSuperellipseBorder(
            borderRadius: BorderRadius.all(Radius.circular(8)),
          ),
        ),
        child: Center(
          child: _buildIcon(size: 16.5, color: fg),
        ),
      );
    }

    if (tokens.isFluent) {
      return SizedBox(
        width: 24,
        height: 24,
        child: Center(
          child: _buildIcon(
            size: 18,
            color: active ? cs.primary : cs.onSurfaceVariant,
          ),
        ),
      );
    }

    return SizedBox(
      width: 28,
      height: 28,
      child: Center(
        child: _buildIcon(
          size: 21,
          color: active ? cs.primary : cs.onSurfaceVariant,
        ),
      ),
    );
  }
}

/// 侧边选项切换内容过渡容器（单子树常驻动画，避免双 ScrollController / Key 冲突卡死）
class DesignSplitContentSwitcher extends StatefulWidget {
  const DesignSplitContentSwitcher({
    super.key,
    required this.childKey,
    required this.child,
    this.direction = 1,
    this.horizontal = false,
    this.preserveChild = false,
  });

  final Key childKey;
  final bool preserveChild;
  final Widget child;
  final int direction;
  final bool horizontal;

  @override
  State<DesignSplitContentSwitcher> createState() =>
      _DesignSplitContentSwitcherState();
}

class _DesignSplitContentSwitcherState extends State<DesignSplitContentSwitcher>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctr = AnimationController(
    vsync: this,
    value: 1.0,
    duration: AppMotion.tabDuration,
  );
  int _dir = 1;

  @override
  void didUpdateWidget(DesignSplitContentSwitcher oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.childKey != oldWidget.childKey) {
      _dir = widget.direction >= 0 ? 1 : -1;
      final dur = AppMotion.tabDuration;
      if (AppMotion.enabled &&
          !MediaQuery.disableAnimationsOf(context) &&
          dur > Duration.zero) {
        _ctr
          ..duration = dur
          ..forward(from: 0.0);
      } else {
        _ctr.value = 1.0;
      }
    }
  }

  @override
  void dispose() {
    _ctr.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final keyed = widget.preserveChild
        ? widget.child
        : KeyedSubtree(key: widget.childKey, child: widget.child);
    final style = AppDesign.of(context).style;
    final travel = (style == UiDesignStyle.fluent ? 12.0 : 15.0) * _dir;
    return ClipRect(
      child: PanelEntrance(
        animation: _ctr,
        travel: AppMotion.isReduced
            ? Offset.zero
            : widget.horizontal
            ? Offset(travel, 0)
            : Offset(0, travel),
        curve: AppMotion.panelReboundCurve(style),
        child: keyed,
      ),
    );
  }
}

class _DesignSlidingNavScope extends InheritedWidget {
  const _DesignSlidingNavScope({
    required this.reportSelected,
    required super.child,
  });

  final void Function(GlobalKey key, bool dense) reportSelected;

  static _DesignSlidingNavScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_DesignSlidingNavScope>();

  @override
  bool updateShouldNotify(covariant _DesignSlidingNavScope oldWidget) =>
      oldWidget.reportSelected != reportSelected;
}

/// 侧边选项连续滑行轨道容器：
/// 追踪当前选中的 [DesignAnimatedNavTile] 边界，并以 Fluent 主页同款双层
/// `AnimatedPositioned` + `AppMotion.popCurve` 实现卡片底板与 3px 主色指示条跨分组丝滑滑行。
class DesignSlidingNavContainer extends StatefulWidget {
  const DesignSlidingNavContainer({
    super.key,
    required this.child,
  });

  final Widget child;

  @override
  State<DesignSlidingNavContainer> createState() =>
      _DesignSlidingNavContainerState();
}

class _DesignSlidingNavContainerState extends State<DesignSlidingNavContainer> {
  final GlobalKey _stackKey = GlobalKey();
  GlobalKey? _activeTileKey;
  bool _activeDense = false;
  Rect? _activeRect;
  bool _measureScheduled = false;

  void _onTileSelected(GlobalKey key, bool dense) {
    final keyChanged = _activeTileKey != key || _activeDense != dense;
    _activeTileKey = key;
    _activeDense = dense;
    if (keyChanged || _activeRect == null) {
      _scheduleMeasure();
    }
  }

  void _scheduleMeasure() {
    if (_measureScheduled) return;
    _measureScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _measureScheduled = false;
      if (!mounted) return;
      final rect = _measureActiveTile();
      if (rect != _activeRect) {
        setState(() => _activeRect = rect);
      }
    });
  }

  Rect? _measureActiveTile() {
    final tileKey = _activeTileKey;
    if (tileKey == null) return null;
    final stackObj = _stackKey.currentContext?.findRenderObject();
    final tileObj = tileKey.currentContext?.findRenderObject();
    if (stackObj is! RenderBox ||
        tileObj is! RenderBox ||
        !stackObj.hasSize ||
        !tileObj.hasSize ||
        !stackObj.attached ||
        !tileObj.attached) {
      return null;
    }
    final offset = tileObj.localToGlobal(Offset.zero, ancestor: stackObj);
    return offset & tileObj.size;
  }

  @override
  void didUpdateWidget(covariant DesignSlidingNavContainer oldWidget) {
    super.didUpdateWidget(oldWidget);
    _scheduleMeasure();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final tokens = AppDesign.of(context);
    final dur = AppMotion.navIndicatorDuration;
    final radius = tokens.navRadius;
    final rect = _activeRect;

    final Color plateBg = switch (tokens.style) {
      UiDesignStyle.fluent =>
        theme.brightness == Brightness.dark
            ? const Color(0xFF2F2F2F)
            : Colors.white,
      UiDesignStyle.miuix => cs.primary.withValues(alpha: 0.12),
      UiDesignStyle.material => cs.secondaryContainer.withValues(alpha: 0.65),
    };

    final double barH = _activeDense ? 16.0 : 18.0;

    return _DesignSlidingNavScope(
      reportSelected: _onTileSelected,
      child: Stack(
        key: _stackKey,
        children: [
          if (rect != null && rect.width > 0 && rect.height > 0)
            Positioned.fill(
              child: IgnorePointer(
                child: RepaintBoundary(
                  child: TweenAnimationBuilder<Rect?>(
                    duration: dur,
                    curve: AppMotion.popCurve,
                    tween: RectTween(begin: rect, end: rect),
                    builder: (context, animRect, _) {
                      if (animRect == null ||
                          animRect.width <= 0 ||
                          animRect.height <= 0) {
                        return const SizedBox.shrink();
                      }
                      return CustomPaint(
                        painter: _SlidingNavPlatePainter(
                          rect: animRect,
                          plateColor: plateBg,
                          borderColor: tokens.isFluent
                              ? tokens.hairlineColor
                              : null,
                          accentColor: cs.primary,
                          radius: radius,
                          useSquircle: tokens.useSquircle,
                          barLeftInset: tokens.isFluent
                              ? 3
                              : (tokens.isMiuix ? 3 : 2),
                          barWidth: tokens.isMiuix ? 3.5 : 3.2,
                          barHeight: barH,
                        ),
                      );
                    },
                  ),
                ),
              ),
            ),
          NotificationListener<SizeChangedLayoutNotification>(
            onNotification: (_) {
              _scheduleMeasure();
              return false;
            },
            child: SizeChangedLayoutNotifier(child: widget.child),
          ),
        ],
      ),
    );
  }
}

class _SlidingNavPlatePainter extends CustomPainter {
  _SlidingNavPlatePainter({
    required this.rect,
    required this.plateColor,
    required this.borderColor,
    required this.accentColor,
    required this.radius,
    required this.useSquircle,
    required this.barLeftInset,
    required this.barWidth,
    required this.barHeight,
  });

  final Rect rect;
  final Color plateColor;
  final Color? borderColor;
  final Color accentColor;
  final double radius;
  final bool useSquircle;
  final double barLeftInset;
  final double barWidth;
  final double barHeight;

  static final Paint _fillPaint = Paint()..style = PaintingStyle.fill;
  static final Paint _strokePaint = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = 1.0;

  @override
  void paint(Canvas canvas, Size size) {
    final rr = BorderRadius.all(Radius.circular(radius)).toRRect(rect);
    _fillPaint.color = plateColor;
    if (useSquircle) {
      canvas.drawRSuperellipse(
        BorderRadius.all(Radius.circular(radius)).toRSuperellipse(rect),
        _fillPaint,
      );
    } else {
      canvas.drawRRect(rr, _fillPaint);
      if (borderColor != null) {
        _strokePaint.color = borderColor!;
        canvas.drawRRect(rr.deflate(0.5), _strokePaint);
      }
    }
    final barTop = rect.top + (rect.height - barHeight) / 2;
    final barRect = Rect.fromLTWH(
      rect.left + barLeftInset,
      barTop,
      barWidth,
      barHeight,
    );
    _fillPaint.color = accentColor;
    canvas.drawRRect(
      RRect.fromRectAndRadius(barRect, const Radius.circular(999)),
      _fillPaint,
    );
  }

  @override
  bool shouldRepaint(covariant _SlidingNavPlatePainter oldDelegate) =>
      oldDelegate.rect != rect ||
      oldDelegate.plateColor != plateColor ||
      oldDelegate.borderColor != borderColor ||
      oldDelegate.accentColor != accentColor ||
      oldDelegate.radius != radius ||
      oldDelegate.useSquircle != useSquircle ||
      oldDelegate.barLeftInset != barLeftInset ||
      oldDelegate.barWidth != barWidth ||
      oldDelegate.barHeight != barHeight;
}

/// 跨页面的统一动画侧边导航项（自动匹配 M3 胶囊、Miuix 超椭圆高亮、Fluent 左侧竖线）
class DesignAnimatedNavTile extends StatefulWidget {
  const DesignAnimatedNavTile({
    super.key,
    required this.selected,
    required this.icon,
    this.iconRole,
    required this.title,
    this.subtitle,
    required this.onTap,
    this.trailing,
    this.dense = false,
  });

  final bool selected;
  final IconData icon;
  final AppIconRole? iconRole;
  final String title;
  final String? subtitle;
  final VoidCallback onTap;
  final Widget? trailing;
  final bool dense;

  @override
  State<DesignAnimatedNavTile> createState() => _DesignAnimatedNavTileState();
}

class _DesignAnimatedNavTileState extends State<DesignAnimatedNavTile> {
  final GlobalKey _tileKey = GlobalKey();
  bool _reported = false;

  void _syncWithScope() {
    final scope = _DesignSlidingNavScope.maybeOf(context);
    if (scope != null && widget.selected) {
      scope.reportSelected(_tileKey, widget.dense);
      _reported = true;
    } else {
      _reported = scope != null;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncWithScope();
  }

  @override
  void didUpdateWidget(covariant DesignAnimatedNavTile oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncWithScope();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final tokens = AppDesign.of(context);
    final dur = AppMotion.navIndicatorDuration;
    final radius = tokens.navRadius;
    final hasSlidingContainer = _DesignSlidingNavScope.maybeOf(context) != null;
    if (hasSlidingContainer && widget.selected && !_reported) {
      _syncWithScope();
    }

    final Color bg = hasSlidingContainer
        ? Colors.transparent
        : switch (tokens.style) {
            UiDesignStyle.fluent =>
              widget.selected
                  ? (theme.brightness == Brightness.dark
                        ? const Color(0xFF2F2F2F)
                        : Colors.white)
                  : Colors.transparent,
            UiDesignStyle.miuix =>
              widget.selected
                  ? cs.primary.withValues(alpha: 0.12)
                  : Colors.transparent,
            UiDesignStyle.material =>
              widget.selected
                  ? cs.secondaryContainer.withValues(alpha: 0.65)
                  : Colors.transparent,
          };

    final Border? border =
        !hasSlidingContainer && tokens.isFluent && widget.selected
        ? Border.all(color: tokens.hairlineColor)
        : null;

    return KeyedSubtree(
      key: _tileKey,
      child: AnimatedContainer(
        duration: dur,
        curve: AppMotion.popCurve,
        decoration: ShapeDecoration(
          color: bg,
          shape: tokens.useSquircle
              ? RoundedSuperellipseBorder(
                  borderRadius: BorderRadius.all(Radius.circular(radius)),
                )
              : RoundedRectangleBorder(
                  borderRadius: BorderRadius.all(Radius.circular(radius)),
                  side: border?.top ?? BorderSide.none,
                ),
        ),
        child: DesignInteractive(
          borderRadius: BorderRadius.all(Radius.circular(radius)),
          enablePressScale: !tokens.isMaterial,
          onTap: widget.onTap,
          child: Stack(
            children: [
              Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: widget.dense ? 7 : 10,
                ),
                child: Row(
                  children: [
                    SizedBox(width: tokens.isFluent ? 6 : 2),
                    MotionIconPop(
                      child: KeyedSubtree(
                        key: ValueKey('nav_${widget.title}_${widget.selected}'),
                        child: DesignThemeIcon(
                          role: widget.iconRole,
                          icon: widget.icon,
                          selected: widget.selected,
                          size: widget.dense ? 18 : 20,
                          color: widget.selected
                              ? cs.primary
                              : cs.onSurfaceVariant,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          AnimatedDefaultTextStyle(
                            duration: AppMotion.shortDuration,
                            style:
                                (theme.textTheme.bodyMedium ??
                                        const TextStyle())
                                    .copyWith(
                                      fontSize: widget.dense ? 13.5 : 14.5,
                                      fontWeight: widget.selected
                                          ? FontWeight.w700
                                          : FontWeight.w500,
                                      color: widget.selected && !tokens.isFluent
                                          ? cs.primary
                                          : cs.onSurface,
                                    ),
                            child: Text(
                              widget.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          if (widget.subtitle != null &&
                              widget.subtitle!.isNotEmpty &&
                              !tokens.isFluent)
                            Text(
                              widget.subtitle!,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: cs.outline,
                              ),
                            ),
                        ],
                      ),
                    ),
                    ?widget.trailing,
                  ],
                ),
              ),
              if (!hasSlidingContainer &&
                  (tokens.isFluent || tokens.isMaterial))
                Positioned(
                  left: tokens.isFluent ? 3 : 0,
                  top: 0,
                  bottom: 0,
                  child: Center(
                    child: AnimatedContainer(
                      duration: AppMotion.navIndicatorDuration,
                      curve: AppMotion.popCurve,
                      width: widget.selected ? 3.2 : 0,
                      height: widget.selected ? (widget.dense ? 16 : 18) : 0,
                      decoration: BoxDecoration(
                        color: cs.primary,
                        borderRadius: const BorderRadius.all(
                          Radius.circular(999),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 跨体系原生顶部选项卡栏：
/// - Material：原生 M3 TabBar
/// - Miuix：HyperOS 编辑感字重缩放胶囊 Tab（无下划线边框、无水波纹）
/// - Fluent：WinUI 3 SelectorBar（点击采用主页同款 `AnimatedPositioned` + `popCurve` 滑行卡片与主色条，滑动手势实时跟手）
class DesignTabBar extends StatefulWidget {
  const DesignTabBar({
    super.key,
    this.controller,
    this.labels,
    this.tabs,
    this.onSameTabTap,
    this.onTap,
    this.centerWhenMaterialDesktop = false,
    this.padding = const EdgeInsets.symmetric(horizontal: 8),
    this.labelPadding,
    this.isScrollable = true,
    this.showIndicator = true,
    this.height,
  }) : assert(labels != null || tabs != null);

  final TabController? controller;
  final List<String>? labels;
  final List<Widget>? tabs;
  final ValueChanged<int>? onSameTabTap;
  final ValueChanged<int>? onTap;
  final bool centerWhenMaterialDesktop;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry? labelPadding;
  final bool isScrollable;
  final bool showIndicator;
  final double? height;

  int get itemCount => tabs?.length ?? labels!.length;

  @override
  State<DesignTabBar> createState() => _DesignTabBarState();
}

class _DesignTabBarState extends State<DesignTabBar> {
  final GlobalKey _stackKey = GlobalKey();
  late List<GlobalKey> _itemKeys;
  TabController? _controller;
  int? _lastEnsuredIndex;
  UiDesignStyle? _lastStyle;
  bool _postFrameScheduled = false;
  bool _isTapTransition = false;
  double _tapStartPos = 0.0;

  @override
  void initState() {
    super.initState();
    _syncKeys();
  }

  void _attachController() {
    final next = widget.controller ?? DefaultTabController.maybeOf(context);
    assert(
      next != null,
      'DesignTabBar requires either an explicit controller or an ancestor DefaultTabController.',
    );
    if (_controller != next) {
      _controller?.removeListener(_onTabChange);
      _controller = next;
      _controller?.addListener(_onTabChange);
      _isTapTransition = false;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _attachController();
  }

  List<(double left, double width)?> _cachedRects = const [];

  void _syncKeys() {
    _itemKeys = List<GlobalKey>.generate(
      widget.itemCount,
      (_) => GlobalKey(),
      growable: false,
    );
    _cachedRects = List<(double, double)?>.filled(widget.itemCount, null);
    _scheduleMeasureIfNeeded();
  }

  (double left, double width)? _computeLiveRect(int index) {
    if (index < 0 || index >= _itemKeys.length) return null;
    final stackObj = _stackKey.currentContext?.findRenderObject();
    final itemObj = _itemKeys[index].currentContext?.findRenderObject();
    if (stackObj is! RenderBox ||
        itemObj is! RenderBox ||
        !stackObj.hasSize ||
        !itemObj.hasSize ||
        !stackObj.attached ||
        !itemObj.attached) {
      return null;
    }
    final offset = itemObj.localToGlobal(Offset.zero, ancestor: stackObj);
    return (offset.dx, itemObj.size.width);
  }

  void _scheduleMeasureIfNeeded() {
    if (_postFrameScheduled) return;
    _postFrameScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _postFrameScheduled = false;
      if (!mounted) return;
      final next = List<(double, double)?>.generate(
        _itemKeys.length,
        _computeLiveRect,
        growable: false,
      );
      var changed = next.length != _cachedRects.length;
      if (!changed) {
        for (int i = 0; i < next.length; i++) {
          if (next[i] != _cachedRects[i]) {
            changed = true;
            break;
          }
        }
      }
      if (changed) {
        setState(() => _cachedRects = next);
      }
    });
  }

  void _onTabChange() {
    final ctr = _controller;
    if (ctr == null) return;
    if (!ctr.indexIsChanging && _isTapTransition) {
      _isTapTransition = false;
    }
    final idx = ctr.index;
    if (_lastEnsuredIndex == idx || idx < 0 || idx >= _itemKeys.length) {
      return;
    }
    _lastEnsuredIndex = idx;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || idx >= _itemKeys.length || _controller?.index != idx)
        return;
      final ctx = _itemKeys[idx].currentContext;
      if (ctx != null) {
        Scrollable.ensureVisible(
          ctx,
          duration: AppMotion.shortDuration,
          curve: AppMotion.decelerateCurve,
          alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
        );
      }
    });
  }

  @override
  void didUpdateWidget(covariant DesignTabBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      _attachController();
    }
    if (oldWidget.itemCount != widget.itemCount) {
      _syncKeys();
    }
  }

  @override
  void dispose() {
    _controller?.removeListener(_onTabChange);
    super.dispose();
  }

  (double left, double width)? _measureRect(int index) {
    if (index < 0 || index >= _cachedRects.length) return null;
    return _cachedRects[index];
  }

  (double left, double width, double frac)? _interpolateTabSpan(
    double animPos,
  ) {
    final len = _itemKeys.length;
    if (len == 0) return null;
    final clamped = animPos.clamp(0.0, (len - 1).toDouble());
    final int floorIdx = clamped.floor().clamp(0, len - 1);
    final int ceilIdx = clamped.ceil().clamp(0, len - 1);
    final rect0 = _measureRect(floorIdx);
    final rect1 = _measureRect(ceilIdx);
    if (rect0 == null || rect1 == null) {
      return null;
    }
    final double frac = (clamped - floorIdx).clamp(0.0, 1.0);
    final double left = lerpDouble(rect0.$1, rect1.$1, frac) ?? rect0.$1;
    final double width = lerpDouble(rect0.$2, rect1.$2, frac) ?? rect0.$2;
    return (left, width, frac);
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AppDesign.of(context);
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    if (_lastStyle != tokens.style) {
      _lastStyle = tokens.style;
      _scheduleMeasureIfNeeded();
    }

    final ctr = _controller;
    if (ctr == null) return const SizedBox.shrink();

    final reduce =
        AppMotion.isReduced || MediaQuery.disableAnimationsOf(context);
    final Listenable animListenable = ctr.animation ?? ctr;

    return AnimatedBuilder(
      animation: animListenable,
      builder: (context, _) {
        final double animPos = ctr.animation?.value ?? ctr.index.toDouble();
        final int curIdx = ctr.index.clamp(
          0,
          math.max(0, widget.itemCount - 1),
        );
        final bool useTapSpring =
            _isTapTransition &&
            !reduce &&
            AppMotion.enabled &&
            AppMotion.navIndicatorDuration > Duration.zero;
        final span = useTapSpring
            ? (() {
                final target = _measureRect(curIdx);
                if (target == null) return null;
                final double dist = (curIdx - _tapStartPos).abs();
                final double frac = dist < 0.01
                    ? 0.0
                    : ((animPos - _tapStartPos).abs() / dist).clamp(0.0, 1.0);
                return (target.$1, target.$2, frac);
              })()
            : _interpolateTabSpan(animPos);
        if (span == null) {
          _scheduleMeasureIfNeeded();
        }

        void handleTap(int i) {
          feedBack();
          widget.onTap?.call(i);
          if (ctr.index == i) {
            widget.onSameTabTap?.call(i);
          } else {
            _isTapTransition = true;
            _tapStartPos = animPos;
            ctr.animateTo(
              i,
              duration: reduce ? Duration.zero : AppMotion.tabDuration,
              curve: AppMotion.decelerateCurve,
            );
          }
        }

        final Duration slideDur = useTapSpring
            ? AppMotion.navIndicatorDuration
            : Duration.zero;

        Widget buildLabel(int i, Color textColor, bool isSelected) {
          if (widget.tabs != null) {
            final rawTab = widget.tabs![i];
            final Widget resolvedTab;
            if (rawTab is Tab) {
              if (rawTab.icon != null &&
                  (rawTab.text != null || rawTab.child != null)) {
                resolvedTab = Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    DesignThemeIcon.adapt(
                      rawTab.icon!,
                      size: 17,
                      color: textColor,
                      selected: isSelected,
                    ),
                    const SizedBox(width: 5),
                    Flexible(
                      child:
                          rawTab.child ??
                          Text(
                            rawTab.text!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                    ),
                  ],
                );
              } else if (rawTab.icon != null) {
                resolvedTab = DesignThemeIcon.adapt(
                  rawTab.icon!,
                  size: 19,
                  color: textColor,
                  selected: isSelected,
                );
              } else {
                resolvedTab = rawTab.child ?? Text(rawTab.text ?? '');
              }
            } else {
              resolvedTab = rawTab;
            }
            return IconTheme.merge(
              data: IconThemeData(color: textColor),
              child: DefaultTextStyle(
                style: TextStyle(
                  fontSize: tokens.isMiuix
                      ? 14.5
                      : (tokens.isMaterial ? 14.0 : 13.5),
                  fontWeight: FontWeight.w600,
                  color: textColor,
                ),
                child: DesignThemeIcon.adapt(
                  resolvedTab,
                  color: textColor,
                  selected: isSelected,
                ),
              ),
            );
          }
          return Text(
            widget.labels![i],
            style: TextStyle(
              fontSize: tokens.isMiuix
                  ? 15.0
                  : (tokens.isMaterial ? 14.0 : 13.5),
              fontWeight: FontWeight.w600,
              color: textColor,
            ),
          );
        }

        final items = List.generate(widget.itemCount, (i) {
          final double proximity = useTapSpring
              ? (i == curIdx ? 1.0 : 0.0)
              : (1.0 - (animPos - i).abs()).clamp(0.0, 1.0);
          final Widget child;
          if (tokens.isMiuix) {
            final Color textColor =
                Color.lerp(
                  cs.onSurfaceVariant.withValues(alpha: 0.72),
                  cs.onSurface,
                  proximity,
                ) ??
                cs.onSurface;
            child = Padding(
              key: _itemKeys[i],
              padding: const EdgeInsets.symmetric(horizontal: 2),
              child: DesignInteractive(
                borderRadius: const BorderRadius.all(Radius.circular(12)),
                onTap: () => handleTap(i),
                child: Padding(
                  padding:
                      widget.labelPadding ??
                      const EdgeInsets.fromLTRB(11, 5, 11, 9),
                  child: AnimatedScale(
                    scale: reduce
                        ? 1
                        : 1.0 + 0.068 * AppMotion.popCurve.transform(proximity),
                    duration: useTapSpring
                        ? AppMotion.shortDuration
                        : Duration.zero,
                    curve: AppMotion.popCurve,
                    child: Center(
                      widthFactor: widget.isScrollable ? 1.0 : null,
                      child: SizeChangedLayoutNotifier(
                        child: buildLabel(i, textColor, i == curIdx),
                      ),
                    ),
                  ),
                ),
              ),
            );
          } else if (tokens.isMaterial) {
            final Color textColor =
                Color.lerp(
                  cs.onSurfaceVariant,
                  widget.showIndicator ? cs.primary : cs.onSurface,
                  proximity,
                ) ??
                cs.onSurface;
            child = Padding(
              key: _itemKeys[i],
              padding: const EdgeInsets.symmetric(horizontal: 2),
              child: DesignInteractive(
                borderRadius: BorderRadius.all(
                  Radius.circular(tokens.controlRadius),
                ),
                enablePressScale: false,
                onTap: () => handleTap(i),
                child: Padding(
                  padding:
                      widget.labelPadding ??
                      const EdgeInsets.fromLTRB(12, 6, 12, 9),
                  child: AnimatedScale(
                    scale: reduce
                        ? 1
                        : 1.0 + 0.045 * AppMotion.popCurve.transform(proximity),
                    duration: useTapSpring
                        ? AppMotion.shortDuration
                        : Duration.zero,
                    curve: AppMotion.popCurve,
                    child: Center(
                      widthFactor: widget.isScrollable ? 1.0 : null,
                      child: SizeChangedLayoutNotifier(
                        child: buildLabel(i, textColor, i == curIdx),
                      ),
                    ),
                  ),
                ),
              ),
            );
          } else {
            final Color textColor =
                Color.lerp(cs.onSurfaceVariant, cs.onSurface, proximity) ??
                cs.onSurface;
            child = Padding(
              key: _itemKeys[i],
              padding: const EdgeInsets.symmetric(horizontal: 2),
              child: DesignInteractive(
                borderRadius: const BorderRadius.all(Radius.circular(4)),
                enablePressScale: false,
                onTap: () => handleTap(i),
                child: Padding(
                  padding:
                      widget.labelPadding ??
                      const EdgeInsets.fromLTRB(12, 6, 12, 8),
                  child: Center(
                    widthFactor: widget.isScrollable ? 1.0 : null,
                    child: SizeChangedLayoutNotifier(
                      child: buildLabel(i, textColor, i == curIdx),
                    ),
                  ),
                ),
              ),
            );
          }

          return widget.isScrollable ? child : Expanded(child: child);
        });

        final double elasticW = span == null
            ? 18.0
            : (18.0 +
                  math.sin(span.$3 * math.pi) * (tokens.isMiuix ? 16.0 : 12.0));

        final stack = SizedBox(
          height: widget.height ?? (tokens.isFluent ? 36 : 40),
          child: Stack(
            key: _stackKey,
            alignment: Alignment.centerLeft,
            children: [
              if (widget.showIndicator && span != null)
                AnimatedPositioned(
                  duration: slideDur,
                  curve: AppMotion.popCurve,
                  left: span.$1 + 2,
                  top: tokens.isFluent ? 1 : 2,
                  bottom: tokens.isFluent ? 1 : 2,
                  width: math.max(12.0, span.$2 - 4),
                  child: RepaintBoundary(
                    child: DecoratedBox(
                      decoration: tokens.isFluent
                          ? _activePlateDecoration(tokens, cs, radius: 4)
                          : (tokens.isMiuix
                                ? ShapeDecoration(
                                    color: cs.primary.withValues(alpha: 0.08),
                                    shape: const RoundedSuperellipseBorder(
                                      borderRadius: BorderRadius.all(
                                        Radius.circular(12),
                                      ),
                                    ),
                                  )
                                : BoxDecoration(
                                    color: cs.secondaryContainer.withValues(
                                      alpha: 0.42,
                                    ),
                                    borderRadius: BorderRadius.all(
                                      Radius.circular(tokens.controlRadius),
                                    ),
                                  )),
                    ),
                  ),
                ),
              NotificationListener<SizeChangedLayoutNotification>(
                onNotification: (_) {
                  _scheduleMeasureIfNeeded();
                  return false;
                },
                child: SizeChangedLayoutNotifier(
                  child: RepaintBoundary(
                    child: Row(
                      mainAxisSize: widget.isScrollable
                          ? MainAxisSize.min
                          : MainAxisSize.max,
                      children: items,
                    ),
                  ),
                ),
              ),
              if (widget.showIndicator && span != null)
                AnimatedPositioned(
                  duration: slideDur,
                  curve: AppMotion.popCurve,
                  bottom: tokens.isFluent ? 3 : 2,
                  left: span.$1,
                  width: math.max(18.0, span.$2),
                  height: tokens.isMiuix
                      ? 3.5
                      : (tokens.isMaterial ? 3.0 : 2.5),
                  child: RepaintBoundary(
                    child: Align(
                      alignment: Alignment.center,
                      child: Container(
                        width: math.min(math.max(18.0, span.$2), elasticW),
                        height: tokens.isMiuix
                            ? 3.5
                            : (tokens.isMaterial ? 3.0 : 2.5),
                        decoration: BoxDecoration(
                          color: cs.primary,
                          borderRadius: BorderRadius.all(
                            Radius.circular(tokens.isFluent ? 1.5 : 999),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        );

        if (widget.isScrollable) {
          if (widget.centerWhenMaterialDesktop && tokens.isMaterial) {
            return Padding(
              padding: EdgeInsets.zero,
              child: LayoutBuilder(
                builder: (context, constraints) => SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      minWidth: constraints.maxWidth.isFinite
                          ? constraints.maxWidth
                          : 0,
                    ),
                    child: Center(child: stack),
                  ),
                ),
              ),
            );
          }
          return SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: widget.padding,
            child: stack,
          );
        }
        return Padding(padding: widget.padding, child: stack);
      },
    );
  }
}

Widget _adaptTileIconWidget(Widget icon, {bool selected = false}) =>
    DesignThemeIcon.adapt(icon, selected: selected);

/// 跨体系原生轻量化图标按钮：Material 用 M3 IconButton；Miuix/Fluent 用无水波纹交互板并自动切换图标体系
class DesignIconTile extends StatelessWidget {
  const DesignIconTile({
    super.key,
    required this.icon,
    required this.onTap,
    this.tooltip,
    this.filled = false,
    this.size = 34.0,
  });

  final Widget icon;
  final VoidCallback? onTap;
  final String? tooltip;
  final bool filled;
  final double size;

  @override
  Widget build(BuildContext context) {
    final tokens = AppDesign.of(context);
    final cs = Theme.of(context).colorScheme;
    final adaptedIcon = _adaptTileIconWidget(icon, selected: filled);
    if (tokens.isMaterial) {
      if (filled) {
        return IconButton.filledTonal(
          tooltip: tooltip,
          visualDensity: VisualDensity.compact,
          onPressed: onTap,
          icon: adaptedIcon,
        );
      }
      return IconButton(
        tooltip: tooltip,
        visualDensity: VisualDensity.compact,
        onPressed: onTap,
        icon: adaptedIcon,
      );
    }

    final Widget tile = DesignInteractive(
      onTap: onTap,
      enablePressScale: tokens.isMiuix,
      backgroundColor: filled
          ? (tokens.isFluent
                ? cs.primary.withValues(alpha: 0.14)
                : cs.primaryContainer.withValues(alpha: 0.72))
          : Colors.transparent,
      shape: tokens.isFluent
          ? RoundedRectangleBorder(
              borderRadius: const BorderRadius.all(Radius.circular(4)),
              side: BorderSide(
                color: filled
                    ? cs.primary.withValues(alpha: 0.45)
                    : Colors.transparent,
              ),
            )
          : const RoundedSuperellipseBorder(
              borderRadius: BorderRadius.all(Radius.circular(11)),
            ),
      child: SizedBox(
        width: size,
        height: size,
        child: Center(
          child: IconTheme.merge(
            data: IconThemeData(
              color: filled
                  ? cs.primary
                  : (IconTheme.of(context).color ?? cs.onSurfaceVariant),
            ),
            child: adaptedIcon,
          ),
        ),
      ),
    );

    if (tooltip != null && tooltip!.isNotEmpty) {
      return Tooltip(message: tooltip!, child: tile);
    }
    return tile;
  }
}

/// 跨体系原生弹出菜单图标按钮：Material 用 M3 PopupMenuButton；Miuix/Fluent 移除水波纹并适配图标体系、菜单圆角与描边
class DesignIconMenuButton<T> extends StatelessWidget {
  const DesignIconMenuButton({
    super.key,
    required this.icon,
    required this.itemBuilder,
    this.onSelected,
    this.tooltip,
    this.filled = false,
    this.size = 34.0,
  });

  final Widget icon;
  final PopupMenuItemBuilder<T> itemBuilder;
  final PopupMenuItemSelected<T>? onSelected;
  final String? tooltip;
  final bool filled;
  final double size;

  @override
  Widget build(BuildContext context) {
    final tokens = AppDesign.of(context);
    final cs = Theme.of(context).colorScheme;
    final adaptedIcon = _adaptTileIconWidget(icon, selected: filled);
    if (tokens.isMaterial) {
      return PopupMenuButton<T>(
        tooltip: tooltip,
        popUpAnimationStyle: AppMotion.popupAnimStyle,
        onSelected: onSelected,
        itemBuilder: itemBuilder,
        style: filled
            ? ButtonStyle(
                backgroundColor: WidgetStatePropertyAll(cs.secondaryContainer),
                foregroundColor: WidgetStatePropertyAll(
                  cs.onSecondaryContainer,
                ),
              )
            : null,
        icon: adaptedIcon,
      );
    }

    final ShapeBorder btnShape = tokens.isFluent
        ? RoundedRectangleBorder(
            borderRadius: const BorderRadius.all(Radius.circular(4)),
            side: BorderSide(
              color: filled
                  ? cs.primary.withValues(alpha: 0.45)
                  : Colors.transparent,
            ),
          )
        : const RoundedSuperellipseBorder(
            borderRadius: BorderRadius.all(Radius.circular(11)),
          );

    return Theme(
      data: Theme.of(context).copyWith(splashFactory: NoSplash.splashFactory),
      child: PopupMenuButton<T>(
        tooltip: tooltip ?? '',
        popUpAnimationStyle: AppMotion.popupAnimStyle,
        padding: EdgeInsets.zero,
        color: tokens.cardColor,
        elevation: tokens.isFluent ? 4 : 8,
        surfaceTintColor: Colors.transparent,
        shape: tokens.cardShape(radius: tokens.isFluent ? 6.0 : 18.0),
        style: ButtonStyle(
          splashFactory: NoSplash.splashFactory,
          minimumSize: WidgetStatePropertyAll(Size(size, size)),
          fixedSize: WidgetStatePropertyAll(Size(size, size)),
          padding: const WidgetStatePropertyAll(EdgeInsets.zero),
          backgroundColor: WidgetStatePropertyAll(
            filled
                ? (tokens.isFluent
                      ? cs.primary.withValues(alpha: 0.14)
                      : cs.primaryContainer.withValues(alpha: 0.72))
                : Colors.transparent,
          ),
          shape: WidgetStatePropertyAll(
            btnShape is OutlinedBorder
                ? btnShape
                : const RoundedRectangleBorder(
                    borderRadius: BorderRadius.all(Radius.circular(8)),
                  ),
          ),
        ),
        onSelected: onSelected,
        itemBuilder: itemBuilder,
        icon: IconTheme.merge(
          data: IconThemeData(
            color: filled
                ? cs.primary
                : (IconTheme.of(context).color ?? cs.onSurfaceVariant),
          ),
          child: adaptedIcon,
        ),
      ),
    );
  }
}

/// 跨设计体系统一提示框容器（Material M3 / Miuix HyperOS 连续超椭圆 / Fluent WinUI 3 ContentDialog）
class DesignAlertDialog extends StatelessWidget {
  const DesignAlertDialog({
    super.key,
    this.title,
    this.titleIconRole,
    this.titleIcon,
    this.badge,
    this.content,
    this.actions,
    this.insetPadding,
    this.contentPadding,
    this.minWidth = 280,
    this.maxWidth = 420,
    this.centerMiuixTitle = false,
  });

  final Widget? title;
  final AppIconRole? titleIconRole;
  final IconData? titleIcon;
  final Widget? badge;
  final Widget? content;
  final List<Widget>? actions;
  final EdgeInsets? insetPadding;
  final EdgeInsetsGeometry? contentPadding;
  final double minWidth;
  final double maxWidth;
  final bool centerMiuixTitle;

  @override
  Widget build(BuildContext context) {
    final tokens = AppDesign.of(context);
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final screenW = MediaQuery.sizeOf(context).width;
    final double boundedMaxW = math.min(
      maxWidth,
      math.max(240.0, screenW - 36.0),
    );
    final double boundedMinW = math.min(minWidth, boundedMaxW);

    Widget? buildHeaderIcon({double size = 20, bool withPill = false}) {
      if (titleIconRole == null && titleIcon == null) return null;
      final glyph = DesignThemeIcon(
        role: titleIconRole,
        icon: titleIcon,
        selected: true,
        size: size,
        color: cs.primary,
      );
      if (!withPill) return glyph;
      return Container(
        width: 34,
        height: 34,
        decoration: ShapeDecoration(
          color: cs.primary.withValues(alpha: 0.12),
          shape: const RoundedSuperellipseBorder(
            borderRadius: BorderRadius.all(Radius.circular(11)),
          ),
        ),
        child: Center(child: glyph),
      );
    }

    if (tokens.isFluent) {
      final headerIcon = buildHeaderIcon(size: 20);
      return Dialog(
        backgroundColor: tokens.cardColor,
        surfaceTintColor: Colors.transparent,
        insetPadding:
            insetPadding ??
            const EdgeInsets.symmetric(horizontal: 20, vertical: 20),
        shape: tokens.cardShape(radius: 8),
        clipBehavior: Clip.antiAlias,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            minWidth: boundedMinW,
            maxWidth: boundedMaxW,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (title != null || headerIcon != null || badge != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(22, 18, 22, 10),
                  child: Row(
                    children: [
                      if (headerIcon != null) ...[
                        headerIcon,
                        const SizedBox(width: 10),
                      ],
                      if (title != null)
                        Expanded(
                          child: DefaultTextStyle(
                            style: theme.textTheme.titleMedium!.copyWith(
                              fontSize: 17.5,
                              fontWeight: FontWeight.w600,
                              color: cs.onSurface,
                            ),
                            child: title!,
                          ),
                        ),
                      if (badge != null) ...[
                        const SizedBox(width: 8),
                        badge!,
                      ],
                    ],
                  ),
                ),
              if (content != null)
                Flexible(
                  child: Padding(
                    padding:
                        contentPadding ??
                        const EdgeInsets.fromLTRB(22, 2, 22, 18),
                    child: DefaultTextStyle(
                      style: theme.textTheme.bodyMedium!.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                      child: content!,
                    ),
                  ),
                ),
              if (actions != null && actions!.isNotEmpty)
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: tokens.sidebarColor,
                    border: Border(
                      top: BorderSide(color: tokens.hairlineColor),
                    ),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(18, 12, 18, 12),
                    child: Wrap(
                      alignment: WrapAlignment.end,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 8,
                      runSpacing: 8,
                      children: actions!,
                    ),
                  ),
                ),
            ],
          ),
        ),
      );
    }

    if (tokens.isMiuix) {
      final headerIcon = buildHeaderIcon(size: 19, withPill: true);
      return Dialog(
        backgroundColor: tokens.cardColor,
        surfaceTintColor: Colors.transparent,
        insetPadding:
            insetPadding ??
            const EdgeInsets.symmetric(horizontal: 20, vertical: 20),
        shape: const RoundedSuperellipseBorder(
          borderRadius: BorderRadius.all(Radius.circular(26)),
        ),
        clipBehavior: Clip.antiAlias,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            minWidth: boundedMinW,
            maxWidth: boundedMaxW,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (title != null || headerIcon != null || badge != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(22, 20, 22, 10),
                  child: Row(
                    mainAxisAlignment: centerMiuixTitle
                        ? MainAxisAlignment.center
                        : MainAxisAlignment.start,
                    children: [
                      if (headerIcon != null) ...[
                        headerIcon,
                        const SizedBox(width: 10),
                      ],
                      if (title != null)
                        Flexible(
                          child: DefaultTextStyle(
                            style: theme.textTheme.titleMedium!.copyWith(
                              fontSize: 17.5,
                              fontWeight: FontWeight.w700,
                              color: cs.onSurface,
                            ),
                            textAlign: centerMiuixTitle
                                ? TextAlign.center
                                : TextAlign.start,
                            child: title!,
                          ),
                        ),
                      if (badge != null) ...[
                        const SizedBox(width: 8),
                        badge!,
                      ],
                    ],
                  ),
                ),
              if (content != null)
                Flexible(
                  child: Padding(
                    padding:
                        contentPadding ??
                        const EdgeInsets.fromLTRB(22, 2, 22, 14),
                    child: DefaultTextStyle(
                      style: theme.textTheme.bodyMedium!.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                      child: content!,
                    ),
                  ),
                ),
              if (actions != null && actions!.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 4, 18, 16),
                  child: Wrap(
                    alignment: WrapAlignment.end,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 8,
                    runSpacing: 8,
                    children: actions!,
                  ),
                ),
            ],
          ),
        ),
      );
    }

    final headerIcon = buildHeaderIcon(size: 21);
    final Widget? resolvedTitle =
        (title == null && headerIcon == null && badge == null)
        ? null
        : Row(
            children: [
              if (headerIcon != null) ...[
                headerIcon,
                const SizedBox(width: 8),
              ],
              if (title != null) Flexible(child: title!),
              if (badge != null) ...[
                const SizedBox(width: 8),
                badge!,
              ],
            ],
          );

    return AlertDialog(
      insetPadding:
          insetPadding ??
          const EdgeInsets.symmetric(horizontal: 20, vertical: 20),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(22)),
      ),
      constraints: BoxConstraints(
        minWidth: boundedMinW,
        maxWidth: boundedMaxW,
      ),
      titlePadding: const EdgeInsets.fromLTRB(22, 18, 22, 8),
      contentPadding:
          contentPadding ?? const EdgeInsets.fromLTRB(22, 4, 22, 14),
      actionsPadding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
      actionsOverflowButtonSpacing: 8,
      title: resolvedTitle,
      content: content,
      actions: actions,
    );
  }
}

/// 统一自带弹簧过渡动画与三套风格外壳的对话框入口
Future<T?> showDesignDialog<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool barrierDismissible = true,
}) {
  return AppMotion.showAnimatedDialog<T>(
    context: context,
    barrierDismissible: barrierDismissible,
    builder: builder,
  );
}

/// 跨设计体系卡片容器（Material  hairline / Miuix 超椭圆 / Fluent 8px + 1px 描边）
class DesignSurfaceCard extends StatelessWidget {
  const DesignSurfaceCard({
    super.key,
    required this.child,
    this.padding,
    this.margin,
    this.color,
    this.radius,
    this.borderColor,
    this.onTap,
    this.onLongPress,
  });

  final Widget child;
  final EdgeInsetsGeometry? padding;
  final EdgeInsetsGeometry? margin;
  final Color? color;
  final double? radius;
  final Color? borderColor;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final tokens = AppDesign.of(context);
    final cs = Theme.of(context).colorScheme;
    final r = radius ?? tokens.cardRadius;
    final ShapeBorder shape = tokens.isMaterial
        ? RoundedRectangleBorder(
            borderRadius: BorderRadius.all(Radius.circular(r)),
            side: BorderSide(
              color: borderColor ?? cs.outlineVariant.withValues(alpha: 0.24),
            ),
          )
        : tokens.cardShape(radius: r, borderColor: borderColor);
    final Color bg = color ?? tokens.cardColor;
    final body = padding == null
        ? child
        : Padding(padding: padding!, child: child);

    Widget card;
    if (onTap != null || onLongPress != null) {
      card = DesignInteractive(
        onTap: onTap,
        onLongPress: onLongPress,
        shape: shape,
        borderRadius: BorderRadius.all(Radius.circular(r)),
        backgroundColor: bg,
        child: body,
      );
    } else {
      card = Material(
        color: bg,
        shape: shape,
        clipBehavior: Clip.antiAlias,
        child: body,
      );
    }

    if (margin != null) {
      return Padding(padding: margin!, child: card);
    }
    return card;
  }
}

/// 跨设计体系开关列表项：在 Material / Miuix / Fluent 下均使用对应原生 [DesignSwitch] 与交互态
class DesignSwitchListTile extends StatelessWidget {
  const DesignSwitchListTile({
    super.key,
    required this.title,
    this.subtitle,
    required this.value,
    required this.onChanged,
    this.secondary,
    this.contentPadding,
    this.dense = false,
  });

  final Widget title;
  final Widget? subtitle;
  final bool value;
  final ValueChanged<bool>? onChanged;
  final Widget? secondary;
  final EdgeInsetsGeometry? contentPadding;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final tokens = AppDesign.of(context);
    final cs = Theme.of(context).colorScheme;
    final bool enabled = onChanged != null;
    final adaptedSecondary = secondary == null
        ? null
        : DesignThemeIcon.adapt(secondary!, selected: value);

    return DesignInteractive(
      enablePressScale: tokens.isMiuix,
      borderRadius: BorderRadius.all(Radius.circular(tokens.controlRadius)),
      onTap: enabled ? () => onChanged!(!value) : null,
      child: Opacity(
        opacity: enabled ? 1.0 : 0.55,
        child: Padding(
          padding:
              contentPadding ??
              EdgeInsets.symmetric(
                horizontal: 16,
                vertical: dense ? 8 : (tokens.isMiuix ? 12 : 10),
              ),
          child: Row(
            children: [
              if (adaptedSecondary != null) ...[
                IconTheme.merge(
                  data: IconThemeData(
                    size: tokens.isFluent ? 19 : 21,
                    color: value ? cs.primary : cs.onSurfaceVariant,
                  ),
                  child: adaptedSecondary,
                ),
                const SizedBox(width: 14),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    DefaultTextStyle(
                      style:
                          (Theme.of(context).textTheme.bodyLarge ??
                                  const TextStyle())
                              .copyWith(
                                fontSize: dense ? 14 : 15,
                                fontWeight: tokens.isFluent
                                    ? FontWeight.w500
                                    : FontWeight.w400,
                                color: cs.onSurface,
                              ),
                      child: title,
                    ),
                    if (subtitle != null) ...[
                      const SizedBox(height: 2),
                      DefaultTextStyle(
                        style:
                            (Theme.of(context).textTheme.bodySmall ??
                                    const TextStyle())
                                .copyWith(color: cs.outline),
                        child: subtitle!,
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 12),
              DesignSwitch(
                value: value,
                onChanged: onChanged,
                compact: dense,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 跨设计体系轻量动作标签（替代原始 [ActionChip]）
class DesignActionChip extends StatelessWidget {
  const DesignActionChip({
    super.key,
    required this.label,
    this.avatar,
    this.onPressed,
    this.tooltip,
    this.compact = false,
    this.selected = false,
  });

  final Widget label;
  final Widget? avatar;
  final VoidCallback? onPressed;
  final String? tooltip;
  final bool compact;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final tokens = AppDesign.of(context);
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final adaptedAvatar = avatar == null
        ? null
        : DesignThemeIcon.adapt(avatar!, size: 15, selected: selected);

    if (tokens.isMaterial) {
      return ActionChip(
        avatar: adaptedAvatar,
        label: label,
        onPressed: onPressed,
        tooltip: tooltip,
        backgroundColor: selected ? cs.secondaryContainer : null,
        side: selected
            ? BorderSide(color: cs.primary.withValues(alpha: 0.45))
            : null,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.all(
            Radius.circular(tokens.controlRadius),
          ),
        ),
        visualDensity: compact ? VisualDensity.compact : VisualDensity.standard,
      );
    }

    final radius = tokens.controlRadius;
    final ShapeBorder shape = tokens.useSquircle
        ? RoundedSuperellipseBorder(
            borderRadius: BorderRadius.all(Radius.circular(radius)),
            side: selected
                ? BorderSide(color: cs.primary.withValues(alpha: 0.5))
                : BorderSide.none,
          )
        : RoundedRectangleBorder(
            borderRadius: BorderRadius.all(Radius.circular(radius)),
            side: BorderSide(
              color: selected
                  ? cs.primary.withValues(alpha: 0.55)
                  : tokens.hairlineColor,
            ),
          );

    Widget chip = Opacity(
      opacity: onPressed == null ? 0.5 : 1.0,
      child: DesignInteractive(
        onTap: onPressed,
        enablePressScale: tokens.isMiuix,
        shape: shape,
        backgroundColor: selected
            ? cs.primaryContainer.withValues(alpha: 0.72)
            : (tokens.isFluent ? tokens.cardColor : tokens.elevatedFillColor),
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: compact ? 10 : 12,
            vertical: compact ? 5 : 7,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (adaptedAvatar != null) ...[
                IconTheme.merge(
                  data: IconThemeData(
                    size: 15,
                    color: selected ? cs.primary : cs.onSurfaceVariant,
                  ),
                  child: adaptedAvatar,
                ),
                const SizedBox(width: 6),
              ],
              Flexible(
                child: DefaultTextStyle(
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: (theme.textTheme.labelMedium ?? const TextStyle())
                      .copyWith(
                        fontSize: 12.5,
                        fontWeight: selected
                            ? FontWeight.w600
                            : FontWeight.w500,
                        color: selected ? cs.onPrimaryContainer : cs.onSurface,
                      ),
                  child: label,
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (tooltip != null && tooltip!.isNotEmpty) {
      chip = Tooltip(message: tooltip!, child: chip);
    }
    return chip;
  }
}

/// 跨设计体系浮动操作按钮：自动适配 Miuix 超椭圆纯平微弹与 Fluent WinUI 8px 描边卡面
class DesignFab extends StatelessWidget {
  const DesignFab({
    super.key,
    required this.onPressed,
    required this.child,
    this.tooltip,
    this.heroTag,
    this.mini = false,
    this.label,
  });

  final VoidCallback? onPressed;
  final Widget child;
  final String? tooltip;
  final Object? heroTag;
  final bool mini;
  final Widget? label;

  @override
  Widget build(BuildContext context) {
    final adaptedChild = DesignThemeIcon.adapt(child, selected: true);
    if (label != null) {
      return FloatingActionButton.extended(
        heroTag: heroTag,
        tooltip: tooltip,
        onPressed: onPressed,
        icon: adaptedChild,
        label: label!,
      );
    }
    return FloatingActionButton(
      heroTag: heroTag,
      tooltip: tooltip,
      mini: mini,
      onPressed: onPressed,
      child: adaptedChild,
    );
  }
}

/// 跨设计体系通用弹出菜单按钮（支持 child 或 icon，自动适配图标、菜单圆角、Miuix 超椭圆与 Fluent 描边）
class DesignPopupMenuButton<T> extends StatelessWidget {
  const DesignPopupMenuButton({
    super.key,
    required this.itemBuilder,
    this.onSelected,
    this.onOpened,
    this.onCanceled,
    this.initialValue,
    this.tooltip,
    this.child,
    this.icon,
    this.iconColor,
    this.iconSize,
    this.padding = const EdgeInsets.all(8.0),
    this.position,
    this.offset = Offset.zero,
    this.elevation,
    this.enabled = true,
  });

  final PopupMenuItemBuilder<T> itemBuilder;
  final PopupMenuItemSelected<T>? onSelected;
  final VoidCallback? onOpened;
  final PopupMenuCanceled? onCanceled;
  final T? initialValue;
  final String? tooltip;
  final Widget? child;
  final Widget? icon;
  final Color? iconColor;
  final double? iconSize;
  final EdgeInsetsGeometry padding;
  final PopupMenuPosition? position;
  final Offset offset;
  final double? elevation;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final tokens = AppDesign.of(context);
    final adaptedIcon = icon == null ? null : DesignThemeIcon.adapt(icon!);
    final adaptedChild = child == null ? null : DesignThemeIcon.adapt(child!);
    if (tokens.isMaterial) {
      return PopupMenuButton<T>(
        itemBuilder: itemBuilder,
        onSelected: onSelected,
        onOpened: onOpened,
        onCanceled: onCanceled,
        initialValue: initialValue,
        tooltip: tooltip,
        popUpAnimationStyle: AppMotion.popupAnimStyle,
        icon: adaptedIcon,
        iconColor: iconColor,
        iconSize: iconSize,
        padding: padding,
        position: position,
        offset: offset,
        elevation: elevation,
        enabled: enabled,
        child: adaptedChild,
      );
    }
    return Theme(
      data: Theme.of(context).copyWith(splashFactory: NoSplash.splashFactory),
      child: PopupMenuButton<T>(
        itemBuilder: itemBuilder,
        onSelected: onSelected,
        onOpened: onOpened,
        onCanceled: onCanceled,
        initialValue: initialValue,
        tooltip: tooltip ?? '',
        popUpAnimationStyle: AppMotion.popupAnimStyle,
        color: tokens.cardColor,
        elevation: elevation ?? (tokens.isFluent ? 4 : 8),
        surfaceTintColor: Colors.transparent,
        shape: tokens.cardShape(radius: tokens.isFluent ? 6.0 : 18.0),
        icon: adaptedIcon,
        iconColor: iconColor,
        iconSize: iconSize,
        padding: padding,
        position: position,
        offset: offset,
        enabled: enabled,
        child: adaptedChild,
      ),
    );
  }
}

/// 跨设计体系底部弹窗容器：
/// - Material：M3 拖动手柄 + 标准表层
/// - Miuix：26px 连续超椭圆顶圆角 + HyperOS 柔和悬浮胶囊把手
/// - Fluent：WinUI 3 顶部 8px 圆角卡面 + 1px 描边 + 紧凑标题栏与原生关闭按钮
class DesignBottomSheet extends StatelessWidget {
  const DesignBottomSheet({
    super.key,
    required this.child,
    this.title,
    this.trailing,
    this.showDragHandle = true,
    this.padding = EdgeInsets.zero,
    this.maxWidth = 640,
  });

  final Widget child;
  final Widget? title;
  final Widget? trailing;
  final bool showDragHandle;
  final EdgeInsetsGeometry padding;
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    final tokens = AppDesign.of(context);
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    final ShapeBorder shape = tokens.isMiuix
        ? const RoundedSuperellipseBorder(
            borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
          )
        : (tokens.isFluent
              ? RoundedRectangleBorder(
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(8),
                  ),
                  side: BorderSide(color: tokens.hairlineColor),
                )
              : const RoundedRectangleBorder(
                  borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
                ));

    return SafeArea(
      top: false,
      child: Center(
        heightFactor: 1.0,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxWidth),
          child: Material(
            color: tokens.cardColor,
            surfaceTintColor: Colors.transparent,
            shape: shape,
            clipBehavior: Clip.antiAlias,
            child: Padding(
              padding: padding,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (showDragHandle && !tokens.isFluent) ...[
                    const SizedBox(height: 10),
                    Center(
                      child: Container(
                        width: tokens.isMiuix ? 42 : 34,
                        height: 4,
                        decoration: BoxDecoration(
                          color: cs.onSurfaceVariant.withValues(alpha: 0.34),
                          borderRadius: const BorderRadius.all(
                            Radius.circular(999),
                          ),
                        ),
                      ),
                    ),
                  ],
                  if (title != null || trailing != null)
                    Padding(
                      padding: EdgeInsets.fromLTRB(
                        18,
                        tokens.isFluent ? 12 : 10,
                        12,
                        6,
                      ),
                      child: Row(
                        children: [
                          if (title != null)
                            Expanded(
                              child: DefaultTextStyle(
                                style:
                                    (theme.textTheme.titleMedium ??
                                            const TextStyle())
                                        .copyWith(
                                          fontWeight: FontWeight.w600,
                                          color: cs.onSurface,
                                        ),
                                child: title!,
                              ),
                            ),
                          ?trailing,
                          if (tokens.isFluent && trailing == null)
                            DesignIconTile(
                              size: 30,
                              tooltip: '关闭',
                              icon: const DesignThemeIcon(
                                role: AppIconRole.close,
                                size: 16,
                              ),
                              onTap: () => Navigator.of(context).maybePop(),
                            ),
                        ],
                      ),
                    ),
                  if (tokens.isFluent && (title != null || trailing != null))
                    Divider(height: 1, color: tokens.hairlineColor),
                  Flexible(
                    child:
                        (!AppMotion.enabled ||
                            AppMotion.isReduced ||
                            tokens.isMaterial)
                        ? child
                        : _SheetContentEntrance(
                            duration: AppMotion.scaleDuration(
                              Duration(
                                milliseconds: tokens.isFluent ? 115 : 150,
                              ),
                              minMs: 35,
                              maxMs: 220,
                            ),
                            curve: tokens.isFluent
                                ? AppMotion.fluentDecelerate
                                : AppMotion.hyperDecelerate,
                            child: child,
                          ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SheetContentEntrance extends StatefulWidget {
  const _SheetContentEntrance({
    required this.duration,
    required this.curve,
    required this.child,
  });

  final Duration duration;
  final Curve curve;
  final Widget child;

  @override
  State<_SheetContentEntrance> createState() => _SheetContentEntranceState();
}

class _SheetContentEntranceState extends State<_SheetContentEntrance>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _curved;
  late final Animation<double> _fadeAnim;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this, duration: widget.duration);
    _curved = _controller.drive(CurveTween(curve: widget.curve));
    _fadeAnim = _SheetFadeAnim(_curved);
    _controller.forward();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: _fadeAnim,
      child: AnimatedBuilder(
        animation: _curved,
        child: RepaintBoundary(child: widget.child),
        builder: (context, inner) => Transform.translate(
          offset: Offset(0, 6.0 * (1.0 - _curved.value)),
          child: inner,
        ),
      ),
    );
  }
}

class _SheetFadeAnim extends Animation<double>
    with AnimationWithParentMixin<double> {
  _SheetFadeAnim(this.parent);

  @override
  final Animation<double> parent;

  @override
  double get value => (0.76 + 0.24 * parent.value).clamp(0.0, 1.0);
}

/// 统一自带设计体系底部外壳、动画时长与风格语义的 ModalBottomSheet 入口
Future<T?> showDesignBottomSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  Widget? title,
  Widget? trailing,
  bool isScrollControlled = false,
  bool useSafeArea = true,
  bool isDismissible = true,
  bool enableDrag = true,
  bool showDragHandle = true,
  bool wrapInDesignSheet = true,
  Color? backgroundColor,
  BoxConstraints? constraints,
}) {
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: isScrollControlled,
    useSafeArea: useSafeArea,
    isDismissible: isDismissible,
    enableDrag: enableDrag,
    constraints: constraints,
    sheetAnimationStyle: AppMotion.sheetAnimStyle,
    backgroundColor:
        backgroundColor ?? (wrapInDesignSheet ? Colors.transparent : null),
    elevation: wrapInDesignSheet ? 0 : null,
    builder: (ctx) {
      final inner = builder(ctx);
      if (!wrapInDesignSheet) return inner;
      return DesignBottomSheet(
        title: title,
        trailing: trailing,
        showDragHandle: showDragHandle,
        child: inner,
      );
    },
  );
}
