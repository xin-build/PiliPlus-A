import 'dart:io';
import 'dart:math' show max, min;

import 'package:PiliPlus/common/style.dart';
import 'package:PiliPlus/common/widgets/flutter/pop_scope.dart';
import 'package:PiliPlus/common/widgets/image/network_img_layer.dart';
import 'package:PiliPlus/common/widgets/main_layout.dart';
import 'package:PiliPlus/common/widgets/motion_widgets.dart';
import 'package:PiliPlus/common/widgets/multitask/mini_window_route_scope.dart';
import 'package:PiliPlus/common/widgets/route_aware_mixin.dart';
import 'package:PiliPlus/models/common/nav_bar_config.dart';
import 'package:PiliPlus/models/common/theme/ui_design_style.dart';
import 'package:PiliPlus/pages/home/view.dart';
import 'package:PiliPlus/pages/main/controller.dart';
import 'package:PiliPlus/utils/android/bindings.g.dart';
import 'package:PiliPlus/utils/app_scheme.dart';
import 'package:PiliPlus/utils/app_theme_icons.dart';
import 'package:PiliPlus/utils/design_style.dart';
import 'package:PiliPlus/utils/desktop/tray_controller.dart';
import 'package:PiliPlus/utils/desktop/window_controller.dart';
import 'package:PiliPlus/utils/extension/theme_ext.dart';
import 'package:PiliPlus/utils/mobile_observer.dart';
import 'package:PiliPlus/utils/motion_utils.dart';
import 'package:PiliPlus/utils/platform_utils.dart';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nativeapi/nativeapi.dart' as nativeapi;

/// Desktop uses the PC bottom-navigation layout by default; the explicit
/// sidebar preference remains an override on every form factor.
@visibleForTesting
bool shouldUseBottomNavigationBar({
  required bool useSideBar,
  required bool isDesktop,
  required bool isPortrait,
}) => !useSideBar && (isDesktop || isPortrait);

class MainApp extends StatefulWidget {
  const MainApp({super.key});

  @override
  State<MainApp> createState() => _MainAppState();
}

class _MainAppState extends PopScopeState<MainApp>
    with RouteAware, RouteAwareMixin, WidgetsBindingObserver {
  final _mainController = Get.put(MainController());
  late EdgeInsets _padding;
  late ColorScheme _colorScheme;
  Brightness? _brightness;

  @override
  bool get initCanPop => false;

  @override
  void initState() {
    super.initState();
    addObserverMobile(this);
    if (PlatformUtils.isDesktop) {
      HardwareKeyboard.instance.addHandler(_handleKeyEvent);
    }
    if (PlatformUtils.isDesktop) {
      WindowController.instance.init();
      TrayController.instance.init();
    }
    if (!Platform.isMacOS) {
      PiliScheme.init();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _padding = MediaQuery.viewPaddingOf(context);
    _colorScheme = ColorScheme.of(context);
    final brightness = _colorScheme.brightness;
    NetworkImgLayer.reduce =
        NetworkImgLayer.reduceLuxColor != null && brightness.isDark;
    if (PlatformUtils.isDesktop) {
      if (_brightness != brightness) {
        _brightness = brightness;
        nativeapi.Application.instance.setBrightness(
          brightness == .dark ? .dark : .light,
        );
      }
    }
    _mainController.useBottomNav = shouldUseBottomNavigationBar(
      useSideBar: _mainController.useSideBar,
      isDesktop: PlatformUtils.isDesktop,
      isPortrait: MediaQuery.isPortraitOf(context),
    );
  }

  @override
  void didPopNext() {
    addObserverMobile(this);
    _mainController
      ..checkUnreadDynamic()
      ..checkDefaultSearch(true)
      ..checkUnread(_mainController.useBottomNav);
    super.didPopNext();
  }

  @override
  void didPushNext() {
    removeObserverMobile(this);
    super.didPushNext();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _mainController
        ..checkUnreadDynamic()
        ..checkDefaultSearch(true)
        ..checkUnread(_mainController.useBottomNav);
    }
  }

  @override
  void dispose() {
    if (PlatformUtils.isDesktop) {
      HardwareKeyboard.instance.removeHandler(_handleKeyEvent);
    }
    if (PlatformUtils.isDesktop) {
      WindowController.instance.dispose();
      TrayController.instance.dispose();
    }
    removeObserverMobile(this);
    PiliScheme.listener?.cancel();
    // Other routes still use app-wide storage after the home page unmounts.
    super.dispose();
  }

  bool _handleKeyEvent(KeyEvent event) {
    final isPrimaryModifier = Platform.isMacOS
        ? HardwareKeyboard.instance.isMetaPressed
        : HardwareKeyboard.instance.isControlPressed;
    return event is KeyDownEvent &&
        event.logicalKey == LogicalKeyboardKey.keyR &&
        isPrimaryModifier &&
        _mainController.refreshRecommendations();
  }

  @pragma('vm:prefer-inline')
  static void _onBack() {
    if (Platform.isAndroid) {
      AndroidHelper.back();
    }
  }

  @override
  void onPopInvokedWithResult(bool didPop, Object? result) {
    if (_mainController.directExitOnBack) {
      _onBack();
    } else {
      if (_mainController.selectedIndex.value != 0) {
        _mainController
          ..setIndex(0)
          ..barOffset?.value = 0.0
          ..showBottomBar?.value = true
          ..setSearchBar();
      } else {
        _onBack();
      }
    }
  }

  Widget? get _bottomNav {
    Widget? bottomNav;
    final tokens = AppDesign.of(context);
    if (_mainController.navigationBars.length > 1) {
      if (_mainController.floatingNavBar) {
        bottomNav = _buildSlidingFloatingNav(tokens);
      } else {
        bottomNav = _buildSlidingDockedBottomNav(tokens);
      }

      if (_mainController.hideBottomBar) {
        if (_mainController.barOffset case final barOffset?) {
          return Obx(
            () => FractionalTranslation(
              translation: Offset(
                0.0,
                barOffset.value / Style.topBarHeight,
              ),
              child: bottomNav,
            ),
          );
        }
        if (_mainController.showBottomBar case final showBottomBar?) {
          return Obx(
            () => AnimatedSlide(
              curve: AppMotion.decelerateCurve,
              duration: AppMotion.scaleDuration(
                const Duration(milliseconds: 240),
                minMs: 70,
              ),
              offset: Offset(0, showBottomBar.value ? 0 : 1),
              child: bottomNav,
            ),
          );
        }
      }
    }

    return bottomNav;
  }

  Widget _buildSlidingFloatingNav(AppDesignTokens tokens) {
    return Obx(() {
      final bars = _mainController.navigationBars;
      final selIdx = _mainController.selectedIndex.value.clamp(
        0,
        bars.length - 1,
      );
      final padBottom = MediaQuery.viewPaddingOf(context).bottom;
      final availW = max(180.0, MediaQuery.sizeOf(context).width - 44.0);
      final double itemW = min(74.0, availW / bars.length);
      const double itemH = 50.0;
      final dur = AppMotion.navIndicatorDuration;

      final ShapeBorder outerShape = switch (tokens.style) {
        UiDesignStyle.miuix => const RoundedSuperellipseBorder(
          borderRadius: BorderRadius.all(Radius.circular(24)),
        ),
        UiDesignStyle.fluent => RoundedRectangleBorder(
          borderRadius: const BorderRadius.all(Radius.circular(8)),
          side: BorderSide(color: tokens.hairlineColor),
        ),
        UiDesignStyle.material => RoundedRectangleBorder(
          borderRadius: const BorderRadius.all(Radius.circular(999)),
          side: BorderSide(
            color: _colorScheme.outlineVariant.withValues(alpha: 0.35),
          ),
        ),
      };

      final ShapeBorder itemShape = switch (tokens.style) {
        UiDesignStyle.miuix => const RoundedSuperellipseBorder(
          borderRadius: BorderRadius.all(Radius.circular(18)),
        ),
        UiDesignStyle.fluent => const RoundedRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(4)),
        ),
        UiDesignStyle.material => const StadiumBorder(),
      };

      final Color plateColor = switch (tokens.style) {
        UiDesignStyle.miuix => _colorScheme.primary.withValues(alpha: 0.12),
        UiDesignStyle.fluent => tokens.elevatedFillColor,
        UiDesignStyle.material => _colorScheme.secondaryContainer,
      };

      return Padding(
        padding: EdgeInsets.fromLTRB(16, 0, 16, padBottom + 10),
        child: DecoratedBox(
          decoration: ShapeDecoration(
            color: tokens.isMiuix
                ? tokens.cardColor.withValues(alpha: 0.96)
                : (tokens.isFluent
                      ? tokens.cardColor
                      : _colorScheme.surfaceContainerHigh),
            shape: outerShape,
            shadows: [
              BoxShadow(
                color: Colors.black.withValues(
                  alpha: tokens.isFluent ? 0.12 : 0.10,
                ),
                blurRadius: tokens.isFluent ? 16 : 18,
                offset: Offset(0, tokens.isFluent ? 4 : 6),
              ),
            ],
          ),
          child: Padding(
            padding: tokens.isFluent
                ? const EdgeInsets.all(4)
                : const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
            child: SizedBox(
              width: itemW * bars.length,
              height: itemH,
              child: Stack(
                children: [
                  AnimatedPositioned(
                    duration: dur,
                    curve: AppMotion.popCurve,
                    left: selIdx * itemW,
                    top: 0,
                    width: itemW,
                    height: itemH,
                    child: DecoratedBox(
                      decoration: ShapeDecoration(
                        color: plateColor,
                        shape: itemShape,
                      ),
                    ),
                  ),
                  AnimatedPositioned(
                    duration: dur,
                    curve: AppMotion.popCurve,
                    left: selIdx * itemW + (itemW - 20) / 2,
                    bottom: 2.5,
                    width: 20,
                    height: 2.5,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: _colorScheme.primary,
                        borderRadius: BorderRadius.all(
                          Radius.circular(tokens.isFluent ? 1.5 : 999),
                        ),
                      ),
                    ),
                  ),
                  Row(
                    children: List.generate(bars.length, (i) {
                      final e = bars[i];
                      final selected = i == selIdx;
                      final Color activeFg = tokens.isMaterial
                          ? _colorScheme.onSecondaryContainer
                          : (tokens.isFluent
                                ? _colorScheme.onSurface
                                : _colorScheme.primary);
                      return SizedBox(
                        width: itemW,
                        height: itemH,
                        child: DesignInteractive(
                          shape: itemShape,
                          enablePressScale: tokens.isMiuix,
                          onTap: () => _mainController.setIndex(i),
                          child: Center(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                IconTheme(
                                  data: IconThemeData(
                                    size: tokens.isFluent ? 20 : 21,
                                    color: selected
                                        ? (tokens.isFluent
                                              ? _colorScheme.primary
                                              : activeFg)
                                        : _colorScheme.onSurfaceVariant,
                                  ),
                                  child: _buildIcon(
                                    type: e,
                                    selected: selected,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                AnimatedDefaultTextStyle(
                                  duration: AppMotion.shortDuration,
                                  style: TextStyle(
                                    fontSize: tokens.isFluent ? 11 : 10.5,
                                    fontWeight: selected
                                        ? FontWeight.w700
                                        : FontWeight.w500,
                                    color: selected
                                        ? activeFg
                                        : _colorScheme.onSurfaceVariant,
                                  ),
                                  child: Text(
                                    e.label,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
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
            ),
          ),
        ),
      );
    });
  }

  Widget _buildSlidingDockedBottomNav(AppDesignTokens tokens) {
    return Obx(() {
      final bars = _mainController.navigationBars;
      final selIdx = _mainController.selectedIndex.value.clamp(
        0,
        bars.length - 1,
      );
      final padBottom = MediaQuery.viewPaddingOf(context).bottom;
      final dur = AppMotion.navIndicatorDuration;
      final double barH = tokens.isFluent ? 54.0 : 52.0;

      final Color plateColor = switch (tokens.style) {
        UiDesignStyle.fluent => tokens.cardColor,
        UiDesignStyle.miuix => _colorScheme.primary.withValues(alpha: 0.11),
        UiDesignStyle.material => _colorScheme.secondaryContainer,
      };

      final ShapeBorder itemShape = switch (tokens.style) {
        UiDesignStyle.fluent => RoundedRectangleBorder(
          borderRadius: const BorderRadius.all(Radius.circular(4)),
          side: BorderSide(color: tokens.hairlineColor),
        ),
        UiDesignStyle.miuix => const RoundedSuperellipseBorder(
          borderRadius: BorderRadius.all(Radius.circular(14)),
        ),
        UiDesignStyle.material => const StadiumBorder(),
      };

      return DecoratedBox(
        decoration: BoxDecoration(
          color: tokens.isFluent
              ? tokens.sidebarColor
              : (tokens.isMiuix
                    ? tokens.cardColor
                    : _colorScheme.surfaceContainer),
          border: Border(
            top: BorderSide(
              color: tokens.isMaterial
                  ? _colorScheme.outlineVariant.withValues(alpha: 0.25)
                  : tokens.hairlineColor,
            ),
          ),
        ),
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            tokens.isMiuix ? 6 : 8,
            5,
            tokens.isMiuix ? 6 : 8,
            padBottom + 5,
          ),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final double slotW = constraints.maxWidth / bars.length;
              final double inset = tokens.isMiuix ? 5.0 : 2.0;
              final double indicatorW = tokens.isFluent ? 20.0 : 22.0;
              return SizedBox(
                height: barH,
                child: Stack(
                  children: [
                    AnimatedPositioned(
                      duration: dur,
                      curve: AppMotion.popCurve,
                      left: selIdx * slotW + inset,
                      top: tokens.isFluent ? 0 : 2,
                      width: (slotW - inset * 2).clamp(24.0, double.infinity),
                      height: tokens.isFluent ? barH : barH - 4,
                      child: DecoratedBox(
                        decoration: ShapeDecoration(
                          color: plateColor,
                          shape: itemShape,
                        ),
                      ),
                    ),
                    AnimatedPositioned(
                      duration: dur,
                      curve: AppMotion.popCurve,
                      left: selIdx * slotW + (slotW - indicatorW) / 2,
                      bottom: tokens.isFluent ? 3 : 2.5,
                      width: indicatorW,
                      height: 2.5,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: _colorScheme.primary,
                          borderRadius: BorderRadius.all(
                            Radius.circular(tokens.isFluent ? 1.5 : 999),
                          ),
                        ),
                      ),
                    ),
                    Row(
                      children: List.generate(bars.length, (i) {
                        final e = bars[i];
                        final selected = i == selIdx;
                        final Color activeLabelFg = tokens.isMaterial
                            ? _colorScheme.onSecondaryContainer
                            : (tokens.isFluent
                                  ? _colorScheme.onSurface
                                  : _colorScheme.primary);
                        return Expanded(
                          child: DesignInteractive(
                            shape: itemShape,
                            enablePressScale: tokens.isMiuix,
                            onTap: () => _mainController.setIndex(i),
                            child: Center(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  IconTheme(
                                    data: IconThemeData(
                                      size: tokens.isFluent ? 20 : 21,
                                      color: selected
                                          ? (tokens.isFluent
                                                ? _colorScheme.primary
                                                : activeLabelFg)
                                          : _colorScheme.onSurfaceVariant,
                                    ),
                                    child: _buildIcon(
                                      type: e,
                                      selected: selected,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  AnimatedDefaultTextStyle(
                                    duration: AppMotion.shortDuration,
                                    style: TextStyle(
                                      fontSize: tokens.isFluent ? 11 : 10.5,
                                      fontWeight: selected
                                          ? FontWeight.w700
                                          : FontWeight.w500,
                                      color: selected
                                          ? activeLabelFg
                                          : _colorScheme.onSurfaceVariant,
                                    ),
                                    child: Text(
                                      e.label,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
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
      );
    });
  }

  Widget _sideBar() {
    final tokens = AppDesign.of(context);
    if (_mainController.navigationBars.length > 1) {
      if (tokens.isMaterial &&
          MediaQuery.isTabletOf(context) &&
          _mainController.optTabletNav) {
        return Padding(
          padding: EdgeInsets.only(top: _padding.top + 8),
          child: MediaQuery.removePadding(
            context: context,
            removeRight: true,
            child: Obx(
              () => DrawerTheme(
                data: DrawerThemeData(
                  width:
                      (_mainController.hideSideBarLabel ? 80 : 130) +
                      _padding.left,
                ),
                child: NavigationDrawer(
                  /// apply `lib/scripts/navigation_drawer.patch`
                  flex: 5,
                  backgroundColor: Colors.transparent,
                  onDestinationSelected: _mainController.setIndex,
                  selectedIndex: _mainController.selectedIndex.value,
                  header: Expanded(flex: 4, child: userAndSearchVertical()),
                  tilePadding: const .symmetric(vertical: 5, horizontal: 12),
                  indicatorShape: _mainController.hideSideBarLabel
                      ? const RoundedRectangleBorder(
                          borderRadius: .all(.circular(12)),
                        )
                      : const RoundedRectangleBorder(
                          borderRadius: .all(.circular(16)),
                        ),
                  children: _mainController.navigationBars
                      .map(
                        (e) => NavigationDrawerDestination(
                          label: _mainController.hideSideBarLabel
                              ? Semantics(
                                  label: e.label,
                                  child: const SizedBox.shrink(),
                                )
                              : Text(e.label),
                          icon: _buildIcon(type: e),
                          selectedIcon: _buildIcon(
                            type: e,
                            selected: true,
                          ),
                        ),
                      )
                      .toList(),
                ),
              ),
            ),
          ),
        );
      }

      // 全设计体系（Fluent / Miuix / Material）统一双层 AnimatedPositioned 滑行侧栏
      final compact = _mainController.hideSideBarLabel;
      final bool useRowTile = tokens.isFluent;
      final double itemH = useRowTile ? 40.0 : (compact ? 52.0 : 62.0);
      final double itemGap = useRowTile ? 4.0 : 8.0;
      final double stride = itemH + itemGap;
      final dur = AppMotion.navIndicatorDuration;
      final double paneW = useRowTile
          ? (compact ? 58.0 : 156.0)
          : (compact ? 74.0 : 92.0);

      final ShapeBorder itemShape = switch (tokens.style) {
        UiDesignStyle.fluent => RoundedRectangleBorder(
          borderRadius: const BorderRadius.all(Radius.circular(4)),
          side: BorderSide(color: tokens.hairlineColor),
        ),
        UiDesignStyle.miuix => const RoundedSuperellipseBorder(
          borderRadius: BorderRadius.all(Radius.circular(16)),
        ),
        UiDesignStyle.material => const StadiumBorder(),
      };

      final Color plateColor = switch (tokens.style) {
        UiDesignStyle.fluent => tokens.cardColor,
        UiDesignStyle.miuix => _colorScheme.primary.withValues(alpha: 0.13),
        UiDesignStyle.material => _colorScheme.secondaryContainer,
      };

      return Container(
        width: paneW,
        padding: EdgeInsets.fromLTRB(
          8,
          _padding.top + (useRowTile ? 12 : 14),
          8,
          _padding.bottom + (useRowTile ? 12 : 14),
        ),
        child: LayoutBuilder(
          builder: (context, constraints) => SingleChildScrollView(
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: constraints.maxHeight),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  userAndSearchVertical(),
                  const SizedBox(height: 12),
                  Obx(() {
                    final bars = _mainController.navigationBars;
                    final selIdx = _mainController.selectedIndex.value.clamp(
                      0,
                      bars.length - 1,
                    );
                    const double indicatorH = 18.0;
                    return SizedBox(
                      height:
                          bars.length * itemH + (bars.length - 1) * itemGap,
                      child: Stack(
                        children: [
                          AnimatedPositioned(
                            duration: dur,
                            curve: AppMotion.popCurve,
                            left: 0,
                            right: 0,
                            top: selIdx * stride,
                            height: itemH,
                            child: DecoratedBox(
                              decoration: ShapeDecoration(
                                color: plateColor,
                                shape: itemShape,
                              ),
                            ),
                          ),
                          AnimatedPositioned(
                            duration: dur,
                            curve: AppMotion.popCurve,
                            left: useRowTile ? 2 : 2.5,
                            top: selIdx * stride + (itemH - indicatorH) / 2,
                            width: 3.2,
                            height: indicatorH,
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                color: _colorScheme.primary,
                                borderRadius: BorderRadius.all(
                                  Radius.circular(tokens.isFluent ? 2 : 999),
                                ),
                              ),
                            ),
                          ),
                          Column(
                            mainAxisSize: MainAxisSize.min,
                            children: List.generate(bars.length, (i) {
                              final e = bars[i];
                              final selected = i == selIdx;
                              final Color activeFg = tokens.isMaterial
                                  ? _colorScheme.onSecondaryContainer
                                  : _colorScheme.primary;
                              return Padding(
                                padding: EdgeInsets.only(
                                  bottom: i == bars.length - 1 ? 0 : itemGap,
                                ),
                                child: SizedBox(
                                  height: itemH,
                                  width: double.infinity,
                                  child: DesignInteractive(
                                    shape: itemShape,
                                    enablePressScale: tokens.isMiuix,
                                    onTap: () => _mainController.setIndex(i),
                                    child: Padding(
                                      padding: EdgeInsets.symmetric(
                                        horizontal: useRowTile
                                            ? (compact ? 0 : 12)
                                            : 4,
                                      ),
                                      child: useRowTile
                                          ? (compact
                                                ? Center(
                                                    child: IconTheme(
                                                      data: IconThemeData(
                                                        size: 18,
                                                        color: selected
                                                            ? _colorScheme
                                                                  .primary
                                                            : _colorScheme
                                                                  .onSurfaceVariant,
                                                      ),
                                                      child: _buildIcon(
                                                        type: e,
                                                        selected: selected,
                                                      ),
                                                    ),
                                                  )
                                                : Row(
                                                    children: [
                                                      const SizedBox(width: 4),
                                                      IconTheme(
                                                        data: IconThemeData(
                                                          size: 18,
                                                          color: selected
                                                              ? _colorScheme
                                                                    .primary
                                                              : _colorScheme
                                                                    .onSurfaceVariant,
                                                        ),
                                                        child: _buildIcon(
                                                          type: e,
                                                          selected: selected,
                                                        ),
                                                      ),
                                                      const SizedBox(width: 10),
                                                      Expanded(
                                                        child:
                                                            AnimatedDefaultTextStyle(
                                                          duration: AppMotion
                                                              .shortDuration,
                                                          style: TextStyle(
                                                            fontSize: 13.5,
                                                            fontWeight: selected
                                                                ? FontWeight
                                                                      .w600
                                                                : FontWeight
                                                                      .w400,
                                                            color: _colorScheme
                                                                .onSurface,
                                                          ),
                                                          child: Text(
                                                            e.label,
                                                            maxLines: 1,
                                                            overflow:
                                                                TextOverflow
                                                                    .ellipsis,
                                                          ),
                                                        ),
                                                      ),
                                                    ],
                                                  ))
                                          : Center(
                                              child: Column(
                                                mainAxisSize: MainAxisSize.min,
                                                children: [
                                                  IconTheme(
                                                    data: IconThemeData(
                                                      size: 22,
                                                      color: selected
                                                          ? activeFg
                                                          : _colorScheme
                                                                .onSurfaceVariant,
                                                    ),
                                                    child: _buildIcon(
                                                      type: e,
                                                      selected: selected,
                                                    ),
                                                  ),
                                                  if (!compact) ...[
                                                    const SizedBox(height: 3),
                                                    AnimatedDefaultTextStyle(
                                                      duration: AppMotion
                                                          .shortDuration,
                                                      style: TextStyle(
                                                        fontSize: 11,
                                                        fontWeight: selected
                                                            ? FontWeight.w700
                                                            : FontWeight.w500,
                                                        color: selected
                                                            ? activeFg
                                                            : _colorScheme
                                                                  .onSurfaceVariant,
                                                      ),
                                                      child: Text(
                                                        e.label,
                                                        maxLines: 1,
                                                        overflow:
                                                            TextOverflow
                                                                .ellipsis,
                                                      ),
                                                    ),
                                                  ],
                                                ],
                                              ),
                                            ),
                                    ),
                                  ),
                                ),
                              );
                            }),
                          ),
                        ],
                      ),
                    );
                  }),
                  const SizedBox(height: 12),
                ],
              ),
            ),
          ),
        ),
      );
    }
    return Container(
      width: 80,
      margin: .only(top: 12 + _padding.top, left: _padding.left),
      child: userAndSearchVertical(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AppDesign.of(context);
    final Widget child = Obx(
      () => MainTabViewport(
        selectedIndex: _mainController.selectedIndex.value,
        transitionSeq: _mainController.navSwitchSeq.value,
        tabs: _mainController.navigationBars,
        isVertical: !_mainController.useBottomNav,
        useStrongSlide: _mainController.mainTabBarView,
      ),
    );

    Widget? sideBar;
    Widget? bottomNav;
    final EdgeInsets padding;
    if (_mainController.useBottomNav) {
      bottomNav = _bottomNav;
      if (bottomNav != null) {
        bottomNav = MediaQuery.removePadding(
          context: context,
          removeTop: true,
          child: bottomNav,
        );
      }
      padding = _padding.copyWith(bottom: 0);
    } else {
      sideBar = DecoratedBox(
        decoration: BoxDecoration(
          color: tokens.isMaterial ? null : tokens.sidebarColor,
          border: tokens.isFluent || tokens.isMiuix
              ? null
              : Border(
                  right: BorderSide(
                    color: _colorScheme.outline.withValues(alpha: 0.06),
                  ),
                ),
        ),
        child: _sideBar(),
      );
      padding = .only(top: _padding.top, right: _padding.right);
    }

    // 始终维持单一稳定的 Container -> Padding 结构，切换 Fluent/Miuix/Material 或缩放窗口时绝不卸载内容视口
    final bool useFluentFrame = tokens.isFluent && sideBar != null;
    final Widget framedBody = Container(
      margin: useFluentFrame
          ? EdgeInsets.only(top: _padding.top > 0 ? 0 : 4)
          : EdgeInsets.zero,
      decoration: useFluentFrame
          ? BoxDecoration(
              color: tokens.canvasColor,
              borderRadius: const BorderRadius.only(topLeft: Radius.circular(8)),
              border: Border(
                top: BorderSide(color: tokens.hairlineColor),
                left: BorderSide(color: tokens.hairlineColor),
              ),
            )
          : null,
      clipBehavior: useFluentFrame ? Clip.antiAlias : Clip.none,
      child: Padding(
        padding: useFluentFrame
            ? EdgeInsets.only(right: _padding.right)
            : padding,
        child: child,
      ),
    );

    final Widget shell = Material(
      color: useFluentFrame ? tokens.sidebarColor : tokens.canvasColor,
      child: MainLayout(
        sideBar: sideBar,
        bottomNav: bottomNav,
        body: framedBody,
      ),
    );

    if (PlatformUtils.isMobile) {
      return AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle(
          statusBarColor: Colors.transparent,
          statusBarBrightness: _colorScheme.brightness,
          statusBarIconBrightness: _colorScheme.brightness.reverse,
          systemStatusBarContrastEnforced: false,
          systemNavigationBarColor: Colors.transparent,
          systemNavigationBarIconBrightness: _colorScheme.brightness.reverse,
        ),
        child: shell,
      );
    }

    return shell;
  }

  Widget _buildIcon({required NavigationBarType type, bool selected = false}) {
    final icon = MotionIconPop(
      child: KeyedSubtree(
        key: ValueKey('${type.name}_$selected'),
        child: DesignThemeIcon(
          role: type.iconRole,
          selected: selected,
        ),
      ),
    );
    return type == .dynamics
        ? Obx(
            () {
              final dynCount = _mainController.dynCount.value;
              return Badge(
                isLabelVisible: dynCount > 0,
                label: _mainController.dynamicBadgeMode == .number
                    ? Text(dynCount.toString())
                    : null,
                padding: const .symmetric(horizontal: 6),
                child: icon,
              );
            },
          )
        : icon;
  }

  Widget userAndSearchVertical() {
    final tokens = AppDesign.of(context);
    final Widget searchBtn = DesignIconTile(
      tooltip: '搜索',
      filled: tokens.isMiuix,
      size: 36,
      onTap: () => RouteScope.pushNamed(context, '/search'),
      icon: const DesignThemeIcon(
        role: AppIconRole.search,
        size: 20,
        semanticLabel: '搜索',
      ),
    );
    return Column(
      children: [
        userAvatar(colorScheme: _colorScheme, mainController: _mainController),
        const SizedBox(height: 8),
        msgBadge(_mainController),
        searchBtn,
      ],
    );
  }
}

/// 主框架单一真相源内容视口：
/// - 由外部唯一状态 [selectedIndex] 直接驱动，不再使用独立的 PageController / TabBarView；
/// - 懒加载首次访问的页面并永久保活在固定槽位，避免任何异步跳转/列表互换导致的画面与导航栏失步或卡死；
/// - 支持按横/竖导航轴向的共享轴切换过渡动画，并保证退出层在动画期间自动屏蔽点击与焦点。
@visibleForTesting
class MainTabViewport extends StatefulWidget {
  const MainTabViewport({
    super.key,
    required this.selectedIndex,
    required this.tabs,
    required this.isVertical,
    this.transitionSeq = 0,
    this.useStrongSlide = false,
  });

  final int selectedIndex;
  final int transitionSeq;
  final List<NavigationBarType> tabs;
  final bool isVertical;
  final bool useStrongSlide;

  @override
  State<MainTabViewport> createState() => _MainTabViewportState();
}

class _MainTabViewportState extends State<MainTabViewport>
    with SingleTickerProviderStateMixin {
  late final AnimationController _anim;
  late List<NavigationBarType> _slotTabs;
  late List<bool> _mounted;
  late int _currentIndex;
  int? _exitingIndex;
  int _direction = 1;

  int _clampIndex(int raw, int len) {
    if (len <= 0) return 0;
    if (raw < 0) return 0;
    if (raw >= len) return len - 1;
    return raw;
  }

  @override
  void initState() {
    super.initState();
    _slotTabs = List<NavigationBarType>.of(widget.tabs, growable: false);
    _currentIndex = _clampIndex(widget.selectedIndex, _slotTabs.length);
    _mounted = List<bool>.generate(
      _slotTabs.length,
      (i) => i == _currentIndex,
      growable: false,
    );
    _anim = AnimationController(
      vsync: this,
      value: 1.0,
      duration: AppMotion.tabDuration,
    );
    _anim.addStatusListener((status) {
      if (status == AnimationStatus.completed &&
          mounted &&
          _exitingIndex != null) {
        setState(() => _exitingIndex = null);
      }
    });
  }

  @override
  void didUpdateWidget(covariant MainTabViewport oldWidget) {
    super.didUpdateWidget(oldWidget);

    if (!listEquals(_slotTabs, widget.tabs)) {
      final previouslyMounted = <NavigationBarType>{
        for (int i = 0; i < _slotTabs.length; i++)
          if (_mounted[i]) _slotTabs[i],
      };
      _slotTabs = List<NavigationBarType>.of(widget.tabs, growable: false);
      _currentIndex = _clampIndex(widget.selectedIndex, _slotTabs.length);
      _mounted = List<bool>.generate(
        _slotTabs.length,
        (i) => i == _currentIndex || previouslyMounted.contains(_slotTabs[i]),
        growable: false,
      );
      _exitingIndex = null;
      _anim.value = 1.0;
      return;
    }

    final int nextIdx = _clampIndex(widget.selectedIndex, _slotTabs.length);
    if (nextIdx != _currentIndex) {
      final int prevIdx = _currentIndex;
      _currentIndex = nextIdx;
      if (nextIdx < _mounted.length) {
        _mounted[nextIdx] = true;
      }

      final Duration dur = widget.useStrongSlide
          ? AppMotion.scaleDuration(
              const Duration(milliseconds: 255),
              minMs: 85,
              maxMs: 420,
            )
          : AppMotion.tabDuration;
      final bool animate =
          AppMotion.navTabTransition &&
          !AppMotion.isReduced &&
          dur > Duration.zero;
      if (animate && prevIdx < _mounted.length && _mounted[prevIdx]) {
        _exitingIndex = prevIdx;
        _direction = nextIdx >= prevIdx ? 1 : -1;
        _anim
          ..duration = dur
          ..forward(from: 0.0);
      } else {
        _exitingIndex = null;
        _anim.value = 1.0;
      }
    }
  }

  @override
  void dispose() {
    _anim.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_slotTabs.isEmpty) {
      return const SizedBox.shrink();
    }
    final designStyle = AppDesign.of(context).style;
    return ClipRect(
      child: AnimatedBuilder(
        animation: _anim,
        builder: (context, _) {
          final bool transitioning =
              _exitingIndex != null && _anim.status != AnimationStatus.completed;
          final double raw = _anim.value;

          return Stack(
            fit: StackFit.expand,
            children: [
              for (int i = 0; i < _slotTabs.length; i++)
                KeyedSubtree(
                  key: ValueKey<String>('main_tab_${_slotTabs[i].name}'),
                  child: _buildSlot(
                    index: i,
                    tab: _slotTabs[i],
                    transitioning: transitioning,
                    raw: raw,
                    style: designStyle,
                  ),
                ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildSlot({
    required int index,
    required NavigationBarType tab,
    required bool transitioning,
    required double raw,
    required UiDesignStyle style,
  }) {
    if (!_mounted[index]) {
      return const SizedBox.shrink();
    }

    final bool isEntering = index == _currentIndex;
    final bool isExiting = !isEntering && transitioning && index == _exitingIndex;
    final bool isVisible = isEntering || isExiting;

    double opacity = 1.0;
    double scale = 1.0;
    Offset offset = Offset.zero;
    if (transitioning && isVisible) {
      final double dir = _direction.toDouble();

      if (isExiting) {
        // 前 24% 干净退场隐去，绝不与进入页形成双层半透明文字重影
        final double exitProgress = (raw / 0.24).clamp(0.0, 1.0);
        final double exitEase = AppMotion.crispExit.transform(exitProgress);
        opacity = (1.0 - exitEase).clamp(0.0, 1.0);
        if (!AppMotion.isReduced) {
          scale = 1.0 - 0.018 * exitEase;
          final double exitShift = switch (style) {
            UiDesignStyle.fluent => 0.0,
            UiDesignStyle.miuix =>
              (widget.useStrongSlide ? 12.0 : 8.0) * exitEase * dir,
            UiDesignStyle.material =>
              (widget.useStrongSlide ? 8.0 : 5.0) * exitEase * dir,
          };
          if (style == UiDesignStyle.fluent && widget.isVertical) {
            offset = Offset(0.0, -6.0 * exitEase);
          } else {
            offset = widget.isVertical
                ? Offset(0.0, -exitShift)
                : Offset(-exitShift, 0.0);
          }
        }
      } else {
        // 严格分时接棒：退出页在 24% 处完全归零后，进入页于 24% 起步并附带微幅回弹稳停
        final double moveProgress = ((raw - 0.22) / 0.78).clamp(0.0, 1.0);
        final double fadeProgress = ((raw - 0.24) / 0.36).clamp(0.0, 1.0);
        final Curve enterCurve = AppMotion.panelReboundCurve(style);
        final double moveEase = enterCurve.transform(moveProgress);
        final double fadeEase = Curves.easeOutCubic.transform(fadeProgress);
        opacity = fadeEase.clamp(0.0, 1.0);
        if (!AppMotion.isReduced) {
          switch (style) {
            case UiDesignStyle.fluent:
              final double rise =
                  (widget.useStrongSlide ? 20.0 : 14.0) * (1.0 - moveEase);
              offset = widget.isVertical
                  ? Offset(0.0, rise)
                  : Offset(
                      (widget.useStrongSlide ? 18.0 : 12.0) *
                          (1.0 - moveEase) *
                          dir,
                      0.0,
                    );
              scale = 1.0;
            case UiDesignStyle.miuix:
              final double travel =
                  (widget.useStrongSlide ? 22.0 : 14.0) *
                  (1.0 - moveEase) *
                  dir;
              offset = widget.isVertical
                  ? Offset(0.0, travel)
                  : Offset(travel, 0.0);
              scale = 0.976 + 0.024 * moveEase;
            case UiDesignStyle.material:
              final double travel =
                  (widget.useStrongSlide ? 14.0 : 9.0) *
                  (1.0 - moveEase) *
                  dir;
              offset = widget.isVertical
                  ? Offset(0.0, travel)
                  : Offset(travel, 0.0);
              scale = 0.970 + 0.030 * moveEase;
          }
        }
      }
    }

    // 始终保持固定不变的包壳层级，绝不因 transitioning 开关增删子节点而重挂载或销毁状态
    final Matrix4 matrix = Matrix4.identity()
      ..translateByDouble(offset.dx, offset.dy, 0.0, 1.0)
      ..scaleByDouble(scale, scale, 1.0, 1.0);

    return Offstage(
      offstage: !isVisible,
      child: IgnorePointer(
        ignoring: !isEntering,
        child: ExcludeFocus(
          excluding: !isEntering,
          child: Opacity(
            opacity: opacity,
            child: Transform(
              alignment: Alignment.center,
              transform: matrix,
              child: tab.page,
            ),
          ),
        ),
      ),
    );
  }
}
