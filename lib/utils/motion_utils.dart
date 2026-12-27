import 'dart:math' as math;

import 'package:PiliPlus/common/widgets/scroll_physics.dart'
    show kSpringDescription;
import 'package:PiliPlus/models/common/enum_with_label.dart';
import 'package:PiliPlus/models/common/theme/ui_design_style.dart';
import 'package:PiliPlus/utils/design_style.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:flutter/gestures.dart'
    show
        kPrimaryButton,
        DragEndDetails,
        DragStartDetails,
        DragUpdateDetails,
        HorizontalDragGestureRecognizer,
        PointerDeviceKind;
import 'package:flutter/services.dart' show PredictiveBackEvent, SwipeEdge;
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

/// 全局动效风格预设
enum AppMotionPreset implements EnumWithLabel {
  snappy('标准轻快', '默认推荐 · 平衡即时响应与平滑减速过渡', 1.0),
  bouncy('灵动弹性', '引入适度弹性缓冲曲线，增强交互反馈层次', 1.08),
  smooth('平滑舒缓', '采用柔和指数减速曲线，过渡平稳自然', 1.24),
  minimal('极速响应', '缩短动画耗时，减少页面等待延迟', 0.65),
  reduced('减弱动效', '停用大幅位移与缩放，仅保留轻量淡入', 0.45);

  @override
  final String label;
  final String desc;
  final double durationFactor;

  const AppMotionPreset(this.label, this.desc, this.durationFactor);
}

/// 系统页面转场视觉模式
enum MotionRouteStyle implements EnumWithLabel {
  fadeForwards('横向滑入 (Fade-Forwards)', 'Material 3 规范 · 横向推进配合轻量视差切换'),
  depthZoom('层级缩放 (Depth Zoom)', '沿深度轴轻量缩放并揭示目标页面'),
  fadeUpwards('垂直淡入 (Fade-Upwards)', '小幅向上位移叠加平滑淡入过渡');

  @override
  final String label;
  final String desc;

  const MotionRouteStyle(this.label, this.desc);
}

/// 列表/卡片入场动效模式
enum MotionListStyle implements EnumWithLabel {
  fadeSlide('渐显上移', '淡入叠加微幅上移过渡'),
  scaleFade('柔和缩放', '淡入叠加轻量缩放过渡'),
  fadeOnly('平滑淡入', '仅保留透明度平滑过渡'),
  none('停用列表动效', '不启用入场动画，直接呈现内容');

  @override
  final String label;
  final String desc;

  const MotionListStyle(this.label, this.desc);
}

/// 弹窗与底栏弹出动效样式
enum MotionDialogStyle implements EnumWithLabel {
  scaleFade('缩放淡入', '由中心轻量放大并渐显'),
  slideUp('底部滑入', '自底部平稳上滑弹出'),
  spring('弹性弹出', '采用柔和回弹曲线显现弹窗'),
  none('停用弹窗动效', '直接显示弹窗，不播放过渡动画');

  @override
  final String label;
  final String desc;

  const MotionDialogStyle(this.label, this.desc);
}

/// 滚动弹簧快捷预设
enum MotionSpringPreset implements EnumWithLabel {
  crisp('轻快回弹', '0.24s · 快速收敛并抑制多余余震', 1.0, 685.39, 52.36),
  standard('标准顺滑', '0.30s · 均衡阻尼曲线', 1.0, 438.65, 41.89),
  elastic('弹性曲线', '0.36s · 适度弹性回弹', 1.0, 304.62, 29.69),
  damped('高阻尼稳定', '0.38s · 强阻尼平稳停止', 1.0, 273.39, 36.41);

  @override
  final String label;
  final String desc;
  final double mass;
  final double stiffness;
  final double damping;

  const MotionSpringPreset(
    this.label,
    this.desc,
    this.mass,
    this.stiffness,
    this.damping,
  );
}

/// 全局统一动效与原生 Android M3 过渡调度中心
abstract final class AppMotion {
  /// 当任意动效配置变更时递增，供预览、主题和根路由监听刷新
  static final ValueNotifier<int> version = ValueNotifier<int>(0);

  /// 指数级瞬启缓停曲线（初段响应干脆、尾段极度丝滑收停）
  static const Curve hyperDecelerate = Cubic(0.16, 1.0, 0.30, 1.0);

  /// WinUI 3 Fluent 敏捷减速曲线
  static const Curve fluentDecelerate = Cubic(0.10, 0.90, 0.20, 1.0);

  /// Material 3 Android 强调减速曲线（长尾收停）
  static const Curve emphasizedDecelerate = Cubic(0.05, 0.70, 0.10, 1.0);

  /// 干脆退场曲线（响应灵敏不拖泥）
  static const Curve emphasizedAccelerate = Cubic(0.30, 0.0, 0.80, 0.15);

  /// 利落清场曲线（前段迅速、末段干脆归零）
  static const Curve crispExit = Cubic(0.40, 0.0, 1.0, 1.0);

  /// Material 3 对称标准过渡曲线
  static const Curve standardEasing = Cubic(0.25, 0.10, 0.25, 1.0);

  /// 克制轻弹曲线（~3% 细腻过冲回弹，适合点赞、指示条、弹窗与选项卡滑移微回弹）
  static const Curve overshootCrisp = Cubic(0.16, 1.02, 0.28, 1.075);

  /// 柔和微弹稳停曲线（~2% 轻量过冲，用于页面/侧栏切换收尾，生动而不夸张）
  static const Curve softRebound = Cubic(0.20, 0.98, 0.30, 1.045);

  /// 灵动弹性曲线（~5.5% Q 弹回弹，用于弹性预设与图标微弹）
  static const Curve bouncyRebound = Cubic(0.14, 1.04, 0.22, 1.115);

  static bool _safeReadBool(bool Function() reader, bool fallback) {
    try {
      return reader();
    } catch (_) {
      return fallback;
    }
  }

  static int _safeReadInt(int Function() reader, int fallback) {
    try {
      return reader();
    } catch (_) {
      return fallback;
    }
  }

  static double _safeReadDouble(double Function() reader, double fallback) {
    try {
      return reader();
    } catch (_) {
      return fallback;
    }
  }

  static bool get enabled => _safeReadBool(() => Pref.motionEnabled, true);

  static AppMotionPreset get preset {
    final idx = _safeReadInt(() => Pref.motionPreset, 0);
    return AppMotionPreset.values[idx.clamp(
      0,
      AppMotionPreset.values.length - 1,
    )];
  }

  static MotionRouteStyle get routeStyle {
    final idx = _safeReadInt(() => Pref.motionRouteStyle, 0);
    return MotionRouteStyle.values[idx.clamp(
      0,
      MotionRouteStyle.values.length - 1,
    )];
  }

  static double get scale => _safeReadDouble(() => Pref.motionScale, 0.85);

  static int get pageDurationMs =>
      _safeReadInt(() => Pref.pageTransitionDurationMs, 220);

  static bool get heroEnabled =>
      enabled &&
      !isReduced &&
      _safeReadBool(() => Pref.motionHeroEnabled, true);

  static bool get navTabTransition =>
      enabled && _safeReadBool(() => Pref.motionNavTabTransition, true);

  static bool get listAnimation =>
      enabled &&
      !isReduced &&
      listStyle != MotionListStyle.none &&
      _safeReadBool(() => Pref.motionListAnimation, true);

  static MotionListStyle get listStyle {
    final idx = _safeReadInt(() => Pref.motionListStyle, 0);
    return MotionListStyle.values[idx.clamp(
      0,
      MotionListStyle.values.length - 1,
    )];
  }

  static bool get microInteraction =>
      enabled &&
      !isReduced &&
      _safeReadBool(() => Pref.motionMicroInteraction, true);

  static MotionDialogStyle get dialogStyle {
    final idx = _safeReadInt(() => Pref.motionDialogStyle, 0);
    return MotionDialogStyle.values[idx.clamp(
      0,
      MotionDialogStyle.values.length - 1,
    )];
  }

  static int get imageFadeMs => _safeReadInt(() => Pref.motionImageFadeMs, 100);

  static bool get predictiveBackEnabled =>
      enabled &&
      scale > 0.01 &&
      !isReduced &&
      _safeReadBool(() => Pref.motionPredictiveBack, true);

  static bool get edgeSwipeBackEnabled =>
      predictiveBackEnabled &&
      _safeReadBool(() => Pref.motionEdgeSwipeBack, true);

  static bool get isReduced =>
      !enabled || scale <= 0.01 || preset == AppMotionPreset.reduced;

  static UiDesignStyle get designStyle {
    try {
      return Pref.uiDesignStyle;
    } catch (_) {
      return UiDesignStyle.material;
    }
  }

  /// 是否在列表、卡片容器上启用灵动弹簧回弹物理（Miuix 风格或灵动弹性预设）
  static bool get preferBouncingScroll =>
      enabled &&
      scale > 0.01 &&
      !isReduced &&
      (designStyle == UiDesignStyle.miuix || preset == AppMotionPreset.bouncy);

  static Duration scaleDuration(
    Duration base, {
    int minMs = 0,
    int maxMs = 900,
    bool allowInReduced = true,
  }) {
    if (!enabled || scale <= 0.01 || base <= Duration.zero) {
      return Duration.zero;
    }
    final p = preset;
    if (p == AppMotionPreset.reduced) {
      if (!allowInReduced) return Duration.zero;
      final ms = (base.inMilliseconds * 0.4 * scale).round().clamp(40, 100);
      return Duration(milliseconds: ms);
    }
    final raw = (base.inMilliseconds * p.durationFactor * scale).round();
    return Duration(milliseconds: raw.clamp(minMs, maxMs));
  }

  static Duration get shortDuration =>
      scaleDuration(const Duration(milliseconds: 155), minMs: 45, maxMs: 280);

  static Duration get mediumDuration =>
      scaleDuration(const Duration(milliseconds: 210), minMs: 65, maxMs: 380);

  /// 选项卡指示条与内容页签切换统一时长
  static Duration get tabDuration => !enabled || scale <= 0.01
      ? Duration.zero
      : scaleDuration(
          const Duration(milliseconds: 235),
          minMs: 75,
          maxMs: 420,
        );

  /// 底部/侧边导航栏选中胶囊切换时长
  static Duration get navIndicatorDuration => !enabled || scale <= 0.01
      ? Duration.zero
      : scaleDuration(
          const Duration(milliseconds: 225),
          minMs: 70,
          maxMs: 360,
        );

  static Duration get routeDuration {
    if (!enabled || scale <= 0.01) return Duration.zero;
    if (preset == AppMotionPreset.reduced) {
      return const Duration(milliseconds: 90);
    }
    final ms = (pageDurationMs * preset.durationFactor * scale).round().clamp(
      75,
      650,
    );
    return Duration(milliseconds: ms);
  }

  /// Android 页面返回通常比进入更快，带来干脆跟手、不拖泥带水的退出手感。
  static Duration get reverseRouteDuration {
    final forward = routeDuration;
    if (forward <= Duration.zero) return Duration.zero;
    if (preset == AppMotionPreset.reduced) {
      return const Duration(milliseconds: 70);
    }
    final ms = (forward.inMilliseconds * 0.80).round().clamp(55, 520);
    return Duration(milliseconds: ms);
  }

  static Duration get imageFadeDuration {
    if (!enabled || scale <= 0.01 || imageFadeMs <= 0) {
      return Duration.zero;
    }
    final ms = (imageFadeMs * scale).round().clamp(0, 500);
    return Duration(milliseconds: ms);
  }

  static Curve get standardCurve => switch (preset) {
    AppMotionPreset.snappy => standardEasing,
    AppMotionPreset.bouncy => overshootCrisp,
    AppMotionPreset.smooth => Curves.easeInOutCubicEmphasized,
    AppMotionPreset.minimal => Curves.easeOutQuad,
    AppMotionPreset.reduced => Curves.linear,
  };

  static Curve get decelerateCurve => switch (preset) {
    AppMotionPreset.snappy => hyperDecelerate,
    AppMotionPreset.bouncy => hyperDecelerate,
    AppMotionPreset.smooth => emphasizedDecelerate,
    AppMotionPreset.minimal => fluentDecelerate,
    AppMotionPreset.reduced => Curves.linear,
  };

  static Curve get accelerateCurve => switch (preset) {
    AppMotionPreset.snappy => emphasizedAccelerate,
    AppMotionPreset.bouncy => emphasizedAccelerate,
    AppMotionPreset.smooth => Curves.easeInCubic,
    AppMotionPreset.minimal => crispExit,
    AppMotionPreset.reduced => Curves.linear,
  };

  static Curve get popCurve => switch (preset) {
    AppMotionPreset.snappy => overshootCrisp,
    AppMotionPreset.bouncy => bouncyRebound,
    AppMotionPreset.smooth => softRebound,
    AppMotionPreset.minimal => Curves.easeOut,
    AppMotionPreset.reduced => Curves.linear,
  };

  /// 内容面板入场轻弹曲线（始终安全，Fluent/Material 仅做极轻微 1~2% 缓冲，Miuix 略更灵动）
  static Curve panelReboundCurve(UiDesignStyle style) {
    if (isReduced) return Curves.linear;
    return switch (preset) {
      AppMotionPreset.bouncy => overshootCrisp,
      AppMotionPreset.smooth => softRebound,
      AppMotionPreset.minimal => Curves.easeOutQuad,
      AppMotionPreset.reduced => Curves.linear,
      AppMotionPreset.snappy =>
        style == UiDesignStyle.miuix ? overshootCrisp : softRebound,
    };
  }

  static AnimationStyle get sheetAnimStyle {
    if (!enabled || scale <= 0.01) return AnimationStyle.noAnimation;
    final style = designStyle;
    if (isReduced) {
      return AnimationStyle(
        duration: scaleDuration(const Duration(milliseconds: 95), minMs: 40),
        reverseDuration: scaleDuration(
          const Duration(milliseconds: 75),
          minMs: 35,
        ),
        curve: Curves.easeOut,
        reverseCurve: Curves.easeIn,
      );
    }
    return switch (style) {
      UiDesignStyle.fluent => AnimationStyle(
        duration: scaleDuration(const Duration(milliseconds: 165), minMs: 45),
        reverseDuration: scaleDuration(
          const Duration(milliseconds: 125),
          minMs: 35,
        ),
        curve: fluentDecelerate,
        reverseCurve: crispExit,
      ),
      UiDesignStyle.miuix => AnimationStyle(
        duration: scaleDuration(const Duration(milliseconds: 235), minMs: 60),
        reverseDuration: scaleDuration(
          const Duration(milliseconds: 175),
          minMs: 45,
        ),
        curve: preset == AppMotionPreset.bouncy
            ? overshootCrisp
            : hyperDecelerate,
        reverseCurve: accelerateCurve,
      ),
      UiDesignStyle.material => AnimationStyle(
        duration: scaleDuration(const Duration(milliseconds: 210), minMs: 55),
        reverseDuration: scaleDuration(
          const Duration(milliseconds: 165),
          minMs: 45,
        ),
        curve: decelerateCurve,
        reverseCurve: accelerateCurve,
      ),
    };
  }

  static AnimationStyle get popupAnimStyle {
    if (!enabled || scale <= 0.01) return AnimationStyle.noAnimation;
    final style = designStyle;
    if (isReduced) {
      return AnimationStyle(
        duration: scaleDuration(const Duration(milliseconds: 80), minMs: 35),
        reverseDuration: scaleDuration(
          const Duration(milliseconds: 60),
          minMs: 30,
        ),
        curve: Curves.easeOut,
        reverseCurve: Curves.easeIn,
      );
    }
    return switch (style) {
      UiDesignStyle.fluent => AnimationStyle(
        duration: scaleDuration(const Duration(milliseconds: 125), minMs: 35),
        reverseDuration: scaleDuration(
          const Duration(milliseconds: 90),
          minMs: 30,
        ),
        curve: fluentDecelerate,
        reverseCurve: crispExit,
      ),
      UiDesignStyle.miuix => AnimationStyle(
        duration: scaleDuration(const Duration(milliseconds: 175), minMs: 45),
        reverseDuration: scaleDuration(
          const Duration(milliseconds: 120),
          minMs: 35,
        ),
        curve: overshootCrisp,
        reverseCurve: accelerateCurve,
      ),
      UiDesignStyle.material => AnimationStyle(
        duration: scaleDuration(const Duration(milliseconds: 150), minMs: 45),
        reverseDuration: scaleDuration(
          const Duration(milliseconds: 110),
          minMs: 35,
        ),
        curve: decelerateCurve,
        reverseCurve: accelerateCurve,
      ),
    };
  }

  static Future<void> setEnabled(bool value) async {
    await GStorage.setting.put(SettingBoxKey.motionEnabled, value);
    notifyChanged();
  }

  static Future<void> setPreset(AppMotionPreset value) async {
    await GStorage.setting.put(SettingBoxKey.motionPreset, value.index);
    notifyChanged();
  }

  static Future<void> setRouteStyle(MotionRouteStyle value) async {
    await GStorage.setting.put(SettingBoxKey.motionRouteStyle, value.index);
    notifyChanged();
  }

  static Future<void> setPredictiveBackEnabled(bool value) async {
    await GStorage.setting.put(SettingBoxKey.motionPredictiveBack, value);
    notifyChanged();
  }

  static Future<void> setEdgeSwipeBackEnabled(bool value) async {
    await GStorage.setting.put(SettingBoxKey.motionEdgeSwipeBack, value);
    notifyChanged();
  }

  static Future<void> setScale(double value) async {
    await GStorage.setting.put(
      SettingBoxKey.motionScale,
      value.clamp(0.0, 2.0),
    );
    notifyChanged();
  }

  static Future<void> setPageDurationMs(int value) async {
    await GStorage.setting.put(
      SettingBoxKey.pageTransitionDurationMs,
      value.clamp(80, 600),
    );
    notifyChanged();
  }

  static Future<void> applySpringPreset(MotionSpringPreset preset) async {
    final res = <double>[preset.mass, preset.stiffness, preset.damping];
    await GStorage.setting.put(SettingBoxKey.springDescription, res);
    kSpringDescription = SpringDescription(
      mass: res[0],
      stiffness: res[1],
      damping: res[2],
    );
    notifyChanged();
  }

  static Future<void> resetAll() async {
    await GStorage.setting.deleteAll(const [
      SettingBoxKey.motionEnabled,
      SettingBoxKey.motionPreset,
      SettingBoxKey.motionRouteStyle,
      SettingBoxKey.motionScale,
      SettingBoxKey.pageTransitionDurationMs,
      SettingBoxKey.motionHeroEnabled,
      SettingBoxKey.motionNavTabTransition,
      SettingBoxKey.motionListAnimation,
      SettingBoxKey.motionListStyle,
      SettingBoxKey.motionMicroInteraction,
      SettingBoxKey.motionDialogStyle,
      SettingBoxKey.motionImageFadeMs,
      SettingBoxKey.pageTransition,
      SettingBoxKey.springDescription,
    ]);
    const defSpring = [1.0, 438.64908449286037, 41.88790204786391];
    kSpringDescription = SpringDescription(
      mass: defSpring[0],
      stiffness: defSpring[1],
      damping: defSpring[2],
    );
    notifyChanged();
  }

  /// 将全局 SmartDialog 配置（Toast / Loading / Notify / Custom / Attach）与当前设计风格及动效参数同步
  static void syncSmartDialogConfig() {
    try {
      final bool animOn = enabled && scale > 0.01;
      final style = designStyle;
      final Duration dialogTime = !animOn
          ? Duration.zero
          : (style == UiDesignStyle.fluent
                ? scaleDuration(
                    const Duration(milliseconds: 155),
                    minMs: 45,
                    maxMs: 260,
                  )
                : scaleDuration(
                    const Duration(milliseconds: 205),
                    minMs: 60,
                    maxMs: 340,
                  ));
      final Duration tipTime = !animOn
          ? Duration.zero
          : (style == UiDesignStyle.fluent
                ? scaleDuration(
                    const Duration(milliseconds: 135),
                    minMs: 40,
                    maxMs: 220,
                  )
                : shortDuration);
      final SmartAnimationType dialogAnimType = (!animOn || isReduced)
          ? SmartAnimationType.fade
          : (style == UiDesignStyle.fluent
                ? SmartAnimationType.centerFade_otherSlide
                : SmartAnimationType.centerScale_otherSlide);

      SmartDialog.config.custom = SmartConfigCustom(
        animationTime: dialogTime,
        animationType: dialogAnimType,
        useAnimation: animOn,
      );
      SmartDialog.config.attach = SmartConfigAttach(
        animationTime: tipTime,
        animationType: (!animOn || isReduced)
            ? SmartAnimationType.fade
            : SmartAnimationType.centerScale_otherSlide,
        useAnimation: animOn,
      );
      SmartDialog.config.loading = SmartConfigLoading(
        animationTime: tipTime,
        animationType: SmartAnimationType.fade,
        useAnimation: animOn,
      );
      SmartDialog.config.notify = SmartConfigNotify(
        animationTime: tipTime,
        animationType: SmartAnimationType.fade,
        useAnimation: animOn,
      );
      SmartDialog.config.toast = SmartConfigToast(
        displayType: SmartToastType.onlyRefresh,
        animationTime: tipTime,
        animationType: SmartAnimationType.fade,
        useAnimation: animOn,
      );
    } catch (_) {}
  }

  static void notifyChanged() {
    syncSmartDialogConfig();
    try {
      if (Get.isRegistered<GetMaterialController>()) {
        Get.rootController.defaultTransition = Pref.pageTransition;
      }
    } catch (_) {}
    version.value++;
  }

  /// 统一带自定义过渡风格的弹窗入口（按当前设计风格与偏好适配入场曲线与回弹感）
  static Future<T?> showAnimatedDialog<T>({
    required BuildContext context,
    required WidgetBuilder builder,
    bool barrierDismissible = true,
  }) {
    final style = dialogStyle;
    if (!enabled || style == MotionDialogStyle.none || scale <= 0.01) {
      return showGeneralDialog<T>(
        context: context,
        barrierDismissible: barrierDismissible,
        barrierLabel: MaterialLocalizations.of(context)
            .modalBarrierDismissLabel,
        transitionDuration: Duration.zero,
        pageBuilder: (ctx, _, _) => builder(ctx),
      );
    }
    final uiStyle = designStyle;
    final Duration duration = uiStyle == UiDesignStyle.fluent
        ? scaleDuration(
            const Duration(milliseconds: 165),
            minMs: 55,
            maxMs: 280,
          )
        : (uiStyle == UiDesignStyle.miuix || style == MotionDialogStyle.spring
              ? scaleDuration(
                  const Duration(milliseconds: 225),
                  minMs: 70,
                  maxMs: 390,
                )
              : mediumDuration);
    return showGeneralDialog<T>(
      context: context,
      barrierDismissible: barrierDismissible,
      barrierColor: Colors.black54,
      barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
      transitionDuration: duration,
      pageBuilder: (ctx, _, _) => builder(ctx),
      transitionBuilder: (ctx, anim, secondary, child) {
        if (isReduced) {
          return FadeTransition(
            opacity: anim.drive(CurveTween(curve: Curves.easeOut)),
            child: child,
          );
        }
        final bool useSpring =
            style == MotionDialogStyle.spring ||
            (style == MotionDialogStyle.scaleFade &&
                uiStyle == UiDesignStyle.miuix);
        final Curve activeCurve = switch ((style, uiStyle)) {
          (MotionDialogStyle.slideUp, UiDesignStyle.fluent) => fluentDecelerate,
          (MotionDialogStyle.slideUp, _) => decelerateCurve,
          (_, UiDesignStyle.miuix) || (MotionDialogStyle.spring, _) =>
            preset == AppMotionPreset.bouncy ? Curves.easeOutBack : popCurve,
          (_, UiDesignStyle.fluent) => fluentDecelerate,
          _ => decelerateCurve,
        };
        final curved = anim.drive(CurveTween(curve: activeCurve));
        // 快速实体淡入，避免弹窗大半程都在半透明漂浮
        final fadeAnim = anim.drive(
          CurveTween(
            curve: Interval(
              0.0,
              uiStyle == UiDesignStyle.fluent ? 0.30 : 0.38,
              curve: Curves.easeOut,
            ),
          ),
        );
        if (style == MotionDialogStyle.slideUp) {
          return FadeTransition(
            opacity: fadeAnim,
            child: SlideTransition(
              position: Tween<Offset>(
                begin: Offset(
                  0,
                  uiStyle == UiDesignStyle.fluent ? 0.028 : 0.045,
                ),
                end: Offset.zero,
              ).animate(curved),
              child: child,
            ),
          );
        }
        if (useSpring) {
          return FadeTransition(
            opacity: fadeAnim,
            child: SlideTransition(
              position: Tween<Offset>(
                begin: const Offset(0, 0.022),
                end: Offset.zero,
              ).animate(curved),
              child: ScaleTransition(
                scale: Tween<double>(
                  begin: 0.90,
                  end: 1.0,
                ).animate(curved),
                child: child,
              ),
            ),
          );
        }
        if (uiStyle == UiDesignStyle.fluent) {
          return FadeTransition(
            opacity: fadeAnim,
            child: SlideTransition(
              position: Tween<Offset>(
                begin: const Offset(0, 0.014),
                end: Offset.zero,
              ).animate(curved),
              child: ScaleTransition(
                scale: Tween<double>(
                  begin: 0.96,
                  end: 1.0,
                ).animate(curved),
                child: child,
              ),
            ),
          );
        }
        return FadeTransition(
          opacity: fadeAnim,
          child: ScaleTransition(
            scale: Tween<double>(
              begin: 0.935,
              end: 1.0,
            ).animate(curved),
            child: child,
          ),
        );
      },
    );
  }
}

/// 原生质感页面路由转场器（无半透明重影透底 + 景深压暗遮罩 + 左边缘轻投影 + 全平台预见式返回）。
class AppPageTransitionsBuilder extends PageTransitionsBuilder {
  const AppPageTransitionsBuilder();

  @override
  DelegatedTransitionBuilder? get delegatedTransition =>
      delegatedPageTransition;

  static Widget? delegatedPageTransition(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    bool allowSnapshotting,
    Widget? child,
  ) {
    if (child == null ||
        !AppMotion.enabled ||
        AppMotion.scale <= 0.01 ||
        AppMotion.isReduced) {
      return child;
    }

    Widget buildScrimmed(Widget body, double maxAlpha) => Stack(
      fit: StackFit.passthrough,
      children: [
        RepaintBoundary(child: body),
        Positioned.fill(
          child: IgnorePointer(
            child: FadeTransition(
              opacity: Tween<double>(begin: 0.0, end: maxAlpha).animate(
                secondaryAnimation,
              ),
              child: const ColoredBox(color: Colors.black),
            ),
          ),
        ),
      ],
    );

    switch (AppMotion.routeStyle) {
      case MotionRouteStyle.fadeForwards:
        final slideOut = Tween<Offset>(
          begin: Offset.zero,
          end: const Offset(-0.075, 0.0),
        ).animate(secondaryAnimation);
        return SlideTransition(
          position: slideOut,
          child: buildScrimmed(child, 0.16),
        );
      case MotionRouteStyle.depthZoom:
        // 仅加柔和景深遮罩与微移，避免对含海量图片的底层滚动列表触发昂贵重采样缩放
        final microOut = Tween<Offset>(
          begin: Offset.zero,
          end: const Offset(-0.03, 0.0),
        ).animate(secondaryAnimation);
        return SlideTransition(
          position: microOut,
          child: buildScrimmed(child, 0.20),
        );
      case MotionRouteStyle.fadeUpwards:
        return buildScrimmed(child, 0.11);
    }
  }

  /// 支持自定义非 native 路由转场同时挂载全平台预见式返回手势宿主
  Widget buildTransitionsWithFallback<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child, {
    required Widget Function() fallback,
  }) {
    if (!AppMotion.enabled || AppMotion.scale <= 0.01) {
      return child;
    }
    if (!AppMotion.predictiveBackEnabled) {
      return fallback();
    }
    return _PredictiveBackHost<T>(
      route: route,
      builder:
          (
            context,
            phase,
            dragNotifier,
            commitStartValue,
            commitProgress,
          ) {
            if (route.popGestureInProgress &&
                phase != _PredictiveBackPhase.idle) {
              return _PredictiveBackTransform(
                animation: animation,
                commitProgress: commitProgress,
                phase: phase,
                dragNotifier: dragNotifier,
                commitStartValue: commitStartValue,
                child: child,
              );
            }
            return fallback();
          },
    );
  }

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    if (!AppMotion.enabled || AppMotion.scale <= 0.01) {
      return child;
    }

    if (AppMotion.isReduced) {
      return FadeTransition(
        opacity: animation.drive(
          CurveTween(
            curve: const Interval(0.0, 0.85, curve: Curves.easeOut),
          ),
        ),
        child: child,
      );
    }

    return buildTransitionsWithFallback<T>(
      route,
      context,
      animation,
      secondaryAnimation,
      child,
      fallback: () => _buildStandardTransition(
        context: context,
        animation: animation,
        child: child,
      ),
    );
  }

  Widget _buildStandardTransition({
    required BuildContext context,
    required Animation<double> animation,
    required Widget child,
  }) {
    final uiStyle = AppMotion.designStyle;
    // Keep the same value mapping while reversing. A direction-aware curve
    // changes the transformed value at the instant a push is interrupted.
    final primary = animation.drive(
      CurveTween(
        curve: uiStyle == UiDesignStyle.fluent
            ? AppMotion.fluentDecelerate
            : AppMotion.decelerateCurve,
      ),
    );
    // Complete the small fade near the start; keep the mapping reversible.
    final fadeInOut = animation.drive(
      CurveTween(
        curve: Interval(
          0.0,
          uiStyle == UiDesignStyle.fluent ? 0.22 : 0.28,
          curve: Curves.easeOut,
        ),
      ),
    );

    switch (AppMotion.routeStyle) {
      case MotionRouteStyle.fadeForwards:
        final enterSlide = Tween<Offset>(
          begin: Offset(uiStyle == UiDesignStyle.fluent ? 0.11 : 0.16, 0.0),
          end: Offset.zero,
        ).animate(primary);
        // Do not blur/shadow the entire route surface on every frame. A
        // full-screen BoxShadow forces a costly composited layer and was one
        // of the main causes of dropped frames on feed/detail transitions.
        final Widget surfacedChild = child;
        return SlideTransition(
          position: enterSlide,
          child: FadeTransition(
            opacity: fadeInOut,
            child: surfacedChild,
          ),
        );

      case MotionRouteStyle.depthZoom:
        final enterScale = Tween<double>(
          begin: 0.925,
          end: 1.0,
        ).animate(primary);
        final enterRise = Tween<Offset>(
          begin: const Offset(0.0, 0.025),
          end: Offset.zero,
        ).animate(primary);
        return SlideTransition(
          position: enterRise,
          child: ScaleTransition(
            scale: enterScale,
            child: FadeTransition(
              opacity: fadeInOut,
              child: child,
            ),
          ),
        );

      case MotionRouteStyle.fadeUpwards:
        final enterUp = Tween<Offset>(
          begin: const Offset(0.0, 0.04),
          end: Offset.zero,
        ).animate(primary);
        return SlideTransition(
          position: enterUp,
          child: FadeTransition(
            opacity: fadeInOut,
            child: child,
          ),
        );
    }
  }
}

enum _PredictiveBackPhase { idle, start, update, commit, cancel }

class _PredictiveBackHost<T> extends StatefulWidget {
  const _PredictiveBackHost({
    required this.route,
    required this.builder,
  });

  final PageRoute<T> route;
  final Widget Function(
    BuildContext context,
    _PredictiveBackPhase phase,
    ValueNotifier<_PredictiveBackDragSnapshot> dragNotifier,
    double commitStartValue,
    Animation<double> commitProgress,
  )
  builder;

  @override
  State<_PredictiveBackHost<T>> createState() => _PredictiveBackHostState<T>();
}

class _PredictiveBackDragSnapshot {
  const _PredictiveBackDragSnapshot({
    this.startEvent,
    this.currentEvent,
  });

  final _PredictiveBackDragData? startEvent;
  final _PredictiveBackDragData? currentEvent;
}

class _PredictiveBackDragData {
  const _PredictiveBackDragData({
    required this.swipeEdge,
    required this.touchOffset,
  });

  factory _PredictiveBackDragData.fromPlatform(PredictiveBackEvent event) =>
      _PredictiveBackDragData(
        swipeEdge: event.swipeEdge,
        touchOffset: event.touchOffset,
      );

  final SwipeEdge swipeEdge;
  final Offset? touchOffset;
}

class _PredictiveBackHostState<T> extends State<_PredictiveBackHost<T>>
    with WidgetsBindingObserver, SingleTickerProviderStateMixin {
  _PredictiveBackPhase _phase = _PredictiveBackPhase.idle;
  final ValueNotifier<_PredictiveBackDragSnapshot> _dragNotifier =
      ValueNotifier< _PredictiveBackDragSnapshot>(
        const _PredictiveBackDragSnapshot(),
      );
  double _commitStartValue = 1.0;
  late final AnimationController _commitProgress;
  AnimationStatusListener? _settleListener;

  HorizontalDragGestureRecognizer? _edgeDragRecognizer;
  bool _edgeDragging = false;
  double _edgeAccumDx = 0.0;
  double _edgeStartX = 0.0;
  double _edgeStartY = 0.0;
  double _edgeCurY = 0.0;
  bool _edgeFromRight = false;

  bool get _canHostPredictiveBack {
    return mounted &&
        widget.route.isCurrent &&
        widget.route.popGestureEnabled &&
        widget.route.popDisposition == RoutePopDisposition.pop;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _commitProgress = AnimationController(
      vsync: this,
      value: 0,
      duration: AppMotion.reverseRouteDuration,
    );
    _edgeDragRecognizer = HorizontalDragGestureRecognizer(debugOwner: this)
      ..onStart = _onEdgeDragStart
      ..onUpdate = _onEdgeDragUpdate
      ..onEnd = _onEdgeDragEnd
      ..onCancel = _onEdgeDragCancel;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (_settleListener != null) {
      widget.route.animation?.removeStatusListener(_settleListener!);
    }
    _commitProgress.dispose();
    _dragNotifier.dispose();
    _edgeDragRecognizer?.dispose();
    _edgeDragRecognizer = null;
    super.dispose();
  }

  @override
  bool handleStartBackGesture(PredictiveBackEvent backEvent) {
    if (backEvent.isButtonEvent || !_canHostPredictiveBack || _edgeDragging) {
      return false;
    }
    final needsRebuild = _phase != _PredictiveBackPhase.start;
    if (_settleListener != null) {
      widget.route.animation?.removeStatusListener(_settleListener!);
      _settleListener = null;
    }
    _phase = _PredictiveBackPhase.start;
    _commitProgress.value = 0;
    final platformData = _PredictiveBackDragData.fromPlatform(backEvent);
    _dragNotifier.value = _PredictiveBackDragSnapshot(
      startEvent: platformData,
      currentEvent: platformData,
    );
    widget.route.handleStartBackGesture(
      progress: (1.0 - backEvent.progress).clamp(0.0, 1.0),
    );
    if (needsRebuild && mounted) setState(() {});
    return true;
  }

  @override
  void handleUpdateBackGestureProgress(PredictiveBackEvent backEvent) {
    if (!_edgeDragging && _phase != _PredictiveBackPhase.idle) {
      _phase = _PredictiveBackPhase.update;
      final platformData = _PredictiveBackDragData.fromPlatform(backEvent);
      _dragNotifier.value = _PredictiveBackDragSnapshot(
        startEvent: _dragNotifier.value.startEvent,
        currentEvent: platformData,
      );
      widget.route.handleUpdateBackGestureProgress(
        progress: (1.0 - backEvent.progress).clamp(0.0, 1.0),
      );
    }
  }

  @override
  void handleCancelBackGesture() {
    if (_edgeDragging) return;
    _phase = _PredictiveBackPhase.cancel;
    widget.route.handleCancelBackGesture();
    _clearGestureWhenSettled();
    if (mounted) setState(() {});
  }

  @override
  void handleCommitBackGesture() {
    if (_edgeDragging) return;
    _commitStartValue = widget.route.animation?.value ?? 1.0;
    _phase = _PredictiveBackPhase.commit;
    _commitProgress.duration = AppMotion.reverseRouteDuration;
    _commitProgress.forward(from: 0);
    widget.route.handleCommitBackGesture();
    _clearGestureWhenSettled();
    if (mounted) setState(() {});
  }

  void _handlePointerDown(PointerDownEvent event) {
    if (!AppMotion.edgeSwipeBackEnabled || !_canHostPredictiveBack) return;
    // Only intercept touch edge drags so desktop mouse drags near panes,
    // scrollbars, or closed drawers never trigger predictive-back remounts.
    if (event.kind != PointerDeviceKind.touch ||
        event.buttons != kPrimaryButton ||
        _edgeDragging ||
        _phase == _PredictiveBackPhase.start ||
        _phase == _PredictiveBackPhase.update ||
        Scaffold.maybeOf(context)?.isDrawerOpen == true ||
        Scaffold.maybeOf(context)?.hasDrawer == true) {
      return;
    }

    final mq = MediaQuery.of(context);
    final width = mq.size.width;
    if (width <= 0) return;

    final isRtl = Directionality.of(context) == TextDirection.rtl;
    final leftZone = 22.0 + mq.viewPadding.left;
    final rightZone = width - 22.0 - mq.viewPadding.right;
    final x = event.position.dx;
    final inLeft = !isRtl && x <= leftZone;
    final inRight = isRtl && x >= rightZone;
    if (!inLeft && !inRight) return;

    _edgeFromRight = inRight;
    _edgeStartX = x;
    _edgeStartY = event.position.dy;
    _edgeCurY = _edgeStartY;
    _edgeAccumDx = 0.0;
    _edgeDragRecognizer?.addPointer(event);
  }

  void _onEdgeDragStart(DragStartDetails details) {
    if (!_canHostPredictiveBack) return;
    final needsRebuild = _phase != _PredictiveBackPhase.start;
    if (_settleListener != null) {
      widget.route.animation?.removeStatusListener(_settleListener!);
      _settleListener = null;
    }
    _edgeDragging = true;
    _edgeAccumDx = 0.0;
    _edgeCurY = details.globalPosition.dy;
    final edge = _edgeFromRight ? SwipeEdge.right : SwipeEdge.left;
    final synthetic = _PredictiveBackDragData(
      swipeEdge: edge,
      touchOffset: Offset(_edgeStartX, _edgeStartY),
    );
    _phase = _PredictiveBackPhase.start;
    _commitProgress.value = 0;
    _dragNotifier.value = _PredictiveBackDragSnapshot(
      startEvent: synthetic,
      currentEvent: synthetic,
    );
    widget.route.handleStartBackGesture(progress: 1.0);
    if (needsRebuild && mounted) setState(() {});
  }

  void _onEdgeDragUpdate(DragUpdateDetails details) {
    if (!_edgeDragging) return;
    final width = MediaQuery.sizeOf(context).width;
    if (width <= 0) return;
    final delta = _edgeFromRight ? -details.delta.dx : details.delta.dx;
    _edgeAccumDx = math.max(0.0, _edgeAccumDx + delta);
    _edgeCurY = details.globalPosition.dy;
    final dragProgress = (_edgeAccumDx / (width * 0.62)).clamp(0.0, 1.0);
    final edge = _edgeFromRight ? SwipeEdge.right : SwipeEdge.left;
    _phase = _PredictiveBackPhase.update;
    _dragNotifier.value = _PredictiveBackDragSnapshot(
      startEvent: _dragNotifier.value.startEvent,
      currentEvent: _PredictiveBackDragData(
        swipeEdge: edge,
        touchOffset: Offset(details.globalPosition.dx, _edgeCurY),
      ),
    );
    widget.route.handleUpdateBackGestureProgress(
      progress: (1.0 - dragProgress).clamp(0.0, 1.0),
    );
  }

  void _onEdgeDragEnd(DragEndDetails details) {
    if (!_edgeDragging) return;
    _edgeDragging = false;
    final width = MediaQuery.sizeOf(context).width;
    final dragProgress = width > 0
        ? (_edgeAccumDx / (width * 0.62)).clamp(0.0, 1.0)
        : 0.0;
    final vel = _edgeFromRight
        ? -(details.primaryVelocity ?? 0.0)
        : (details.primaryVelocity ?? 0.0);
    // A deliberate reverse fling cancels even after the distance threshold.
    if (vel > -460 && (dragProgress >= 0.34 || vel >= 460.0)) {
      _commitStartValue = widget.route.animation?.value ?? 1.0;
      _phase = _PredictiveBackPhase.commit;
      _commitProgress.duration = AppMotion.reverseRouteDuration;
      _commitProgress.forward(from: 0);
      widget.route.handleCommitBackGesture();
    } else {
      _phase = _PredictiveBackPhase.cancel;
      widget.route.handleCancelBackGesture();
    }
    _clearGestureWhenSettled();
    if (mounted) setState(() {});
  }

  void _onEdgeDragCancel() {
    if (!_edgeDragging) return;
    _edgeDragging = false;
    _phase = _PredictiveBackPhase.cancel;
    widget.route.handleCancelBackGesture();
    _clearGestureWhenSettled();
    if (mounted) setState(() {});
  }

  void _clearGestureWhenSettled() {
    final routeAnimation = widget.route.animation;
    if (routeAnimation == null) return;
    if (_settleListener != null) {
      routeAnimation.removeStatusListener(_settleListener!);
    }
    _settleListener = (status) {
      final settled = _phase == _PredictiveBackPhase.cancel
          ? status == AnimationStatus.completed
          : status == AnimationStatus.dismissed;
      if (!settled) return;
      routeAnimation.removeStatusListener(_settleListener!);
      _settleListener = null;
      _dragNotifier.value = const _PredictiveBackDragSnapshot();
      _phase = _PredictiveBackPhase.idle;
      if (mounted) setState(() {});
    };
    routeAnimation.addStatusListener(_settleListener!);
    final status = routeAnimation.status;
    if ((_phase == _PredictiveBackPhase.cancel &&
            status == AnimationStatus.completed) ||
        (_phase == _PredictiveBackPhase.commit &&
            status == AnimationStatus.dismissed)) {
      _settleListener!(status);
    }
  }

  @override
  Widget build(BuildContext context) {
    final effectivePhase = widget.route.popGestureInProgress
        ? _phase
        : _PredictiveBackPhase.idle;
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: _handlePointerDown,
      child: widget.builder(
        context,
        effectivePhase,
        _dragNotifier,
        _commitStartValue,
        _commitProgress,
      ),
    );
  }
}

class _PredictiveBackTransform extends StatefulWidget {
  const _PredictiveBackTransform({
    required this.animation,
    required this.commitProgress,
    required this.phase,
    required this.dragNotifier,
    required this.commitStartValue,
    required this.child,
  });

  final Animation<double> animation;
  final Animation<double> commitProgress;
  final _PredictiveBackPhase phase;
  final ValueNotifier<_PredictiveBackDragSnapshot> dragNotifier;
  final double commitStartValue;
  final Widget child;

  @override
  State<_PredictiveBackTransform> createState() =>
      _PredictiveBackTransformState();
}

class _PredictiveBackTransformState extends State<_PredictiveBackTransform> {
  late Listenable _merged;
  late Animation<double> _routeOpacity;
  final Matrix4 _matrix = Matrix4.identity();
  double _lastCornerRadius = -1;
  UiDesignStyle? _lastUiStyle;
  BorderRadius? _cachedBorderRadius;
  Widget? _isolatedChild;

  @override
  void initState() {
    super.initState();
    _isolatedChild = RepaintBoundary(child: widget.child);
    _rebuildListenables();
  }

  void _rebuildListenables() {
    _merged = Listenable.merge([
      widget.animation,
      widget.commitProgress,
      widget.dragNotifier,
    ]);
    _routeOpacity = _PredictiveBackOpacityAnim(
      widget.commitProgress,
      () => widget.phase == _PredictiveBackPhase.commit,
      isShadow: false,
    );
  }

  @override
  void didUpdateWidget(covariant _PredictiveBackTransform oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.child, widget.child)) {
      _isolatedChild = RepaintBoundary(child: widget.child);
    }
    if (!identical(oldWidget.animation, widget.animation) ||
        !identical(oldWidget.commitProgress, widget.commitProgress) ||
        !identical(oldWidget.dragNotifier, widget.dragNotifier)) {
      _rebuildListenables();
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AppDesign.of(context);
    final size = MediaQuery.sizeOf(context);
    final displayRadii = MediaQuery.maybeDisplayCornerRadiiOf(context);
    final uiStyle = AppMotion.designStyle;

    return AnimatedBuilder(
      animation: _merged,
      child: _isolatedChild,
      builder: (context, body) {
        final animVal = widget.animation.value.clamp(0.0, 1.0);
        final isCommit = widget.phase == _PredictiveBackPhase.commit;
        final commitT = isCommit
            ? widget.commitProgress.value.clamp(0.0, 1.0)
            : 0.0;
        final commitEase = Curves.easeOutCubic.transform(commitT);
        final snapshot = widget.dragNotifier.value;

        final dragPull = (1.0 - widget.commitStartValue).clamp(0.0, 1.0);
        final pull = isCommit
            ? dragPull * (1.0 - commitEase)
            : (1.0 - animVal).clamp(0.0, 1.0);
        final isRightEdge = snapshot.currentEvent?.swipeEdge == SwipeEdge.right;
        final xFactor = uiStyle == UiDesignStyle.fluent ? 0.14 : 0.05;
        final maxXShift = math.max(8.0, size.width * xFactor - 8.0);
        final startDx = isRightEdge
            ? -maxXShift * dragPull
            : maxXShift * dragPull;
        final baseDx = isRightEdge ? -maxXShift * pull : maxXShift * pull;
        final targetDx = isRightEdge ? -size.width * 0.16 : size.width * 0.16;
        final dx = isCommit
            ? startDx * (1.0 - commitEase) + targetDx * commitEase
            : baseDx;

        final startY = snapshot.startEvent?.touchOffset?.dy ?? 0.0;
        final curY = snapshot.currentEvent?.touchOffset?.dy ?? startY;
        final rawDy = curY - startY;
        final maxYShift = math.max(6.0, size.height / 20.0 - 8.0);
        final easedDy =
            Curves.easeOut.transform(
              size.height > 0
                  ? (rawDy.abs() / size.height).clamp(0.0, 1.0)
                  : 0.0,
            ) *
            rawDy.sign *
            maxYShift *
            (isCommit ? (1.0 - commitEase) : 1.0);

        final minScale = switch (uiStyle) {
          UiDesignStyle.fluent => 0.955,
          UiDesignStyle.miuix => 0.915,
          UiDesignStyle.material => 0.90,
        };
        final scale = 1.0 - (1.0 - minScale) * pull;

        final maxCorner = switch (uiStyle) {
          UiDesignStyle.fluent => 10.0,
          UiDesignStyle.miuix => 24.0,
          UiDesignStyle.material => 32.0,
        };
        final cornerRadius = maxCorner * pull;
        if ((cornerRadius - _lastCornerRadius).abs() >= 0.1 ||
            _cachedBorderRadius == null ||
            _lastUiStyle != uiStyle) {
          _lastCornerRadius = cornerRadius;
          _lastUiStyle = uiStyle;
          _cachedBorderRadius = BorderRadius.circular(cornerRadius);
        }
        final borderRadius = _cachedBorderRadius!;
        final effectiveRadius = displayRadii ?? borderRadius;

        // Use ClipRRect during active drag to avoid rebuilding expensive
        // superellipse path clippers and full-viewport BoxShadow saveLayers.
        final Widget framed = ClipRRect(
          borderRadius: effectiveRadius,
          child: body,
        );

        final showDecor = pull > 0.02;
        final Widget decorated = DecoratedBox(
          position: DecorationPosition.foreground,
          decoration: BoxDecoration(
            borderRadius: effectiveRadius,
            border: showDecor
                ? Border.all(
                    color: uiStyle == UiDesignStyle.fluent
                        ? tokens.hairlineColor
                        : Colors.black.withValues(alpha: 0.14),
                    width: 1,
                  )
                : null,
          ),
          child: framed,
        );

        _matrix
          ..setIdentity()
          ..translateByDouble(dx, easedDy, 0.0, 1.0)
          ..scaleByDouble(scale, scale, 1.0, 1.0);

        return FadeTransition(
          opacity: _routeOpacity,
          child: Transform(
            alignment: Alignment.center,
            transform: _matrix,
            child: decorated,
          ),
        );
      },
    );
  }
}

class _PredictiveBackOpacityAnim extends Animation<double>
    with AnimationWithParentMixin<double> {
  _PredictiveBackOpacityAnim(
    this.parent,
    this._isCommit, {
    required this.isShadow,
  });

  @override
  final Animation<double> parent;
  final bool Function() _isCommit;
  final bool isShadow;

  @override
  double get value {
    if (!_isCommit()) return 1.0;
    final commitT = parent.value.clamp(0.0, 1.0);
    if (isShadow) {
      return (1.0 - Curves.easeOutCubic.transform(commitT)).clamp(0.0, 1.0);
    }
    return (1.0 - Curves.easeIn.transform((commitT / 0.78).clamp(0.0, 1.0)))
        .clamp(0.0, 1.0);
  }
}

/// 计算交错动画延迟（严格限制上界，避免长列表快速滑动积压延迟）
Duration computeStaggerDelay(int index, {int stepMs = 14, int capSlots = 4}) {
  if (index <= 0 || !AppMotion.listAnimation) return Duration.zero;
  final slot = math.min(index, capSlots);
  return AppMotion.scaleDuration(Duration(milliseconds: slot * stepMs));
}
