import 'package:PiliPlus/common/style.dart';
import 'package:PiliPlus/models/common/theme/ui_design_style.dart';
import 'package:PiliPlus/utils/app_theme_icons.dart';
import 'package:PiliPlus/utils/design_style.dart';
import 'package:PiliPlus/utils/extension/theme_ext.dart';
import 'package:PiliPlus/utils/font_utils.dart';
import 'package:PiliPlus/utils/motion_utils.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoThemeData;
import 'package:flutter/foundation.dart' show PlatformDispatcher;
import 'package:material_ui/material_ui.dart';

abstract final class ThemeUtils {
  static late ThemeData lightTheme;

  static late ThemeData darkTheme;

  static late ThemeMode themeMode;

  static ThemeData get theme {
    if (themeMode == .dark ||
        (themeMode == .system &&
            PlatformDispatcher.instance.platformBrightness == .dark)) {
      return darkTheme;
    }
    return lightTheme;
  }

  static bool get isDarkMode => theme.isDark;

  static String themeUrl(bool isDark) =>
      'native.theme=${isDark ? 2 : 1}&night=${isDark ? 1 : 0}';

  static ThemeData getThemeData({
    required ColorScheme colorScheme,
    required bool isDynamic,
    bool isDark = false,
  }) {
    final fontWeight = Pref.appFontWeight;
    final fontFamily = FontUtils.fontFamily;
    final designStyle = AppDesign.currentStyle;
    final baseTokens = AppDesignTokens.fromStyle(
      style: designStyle,
      colorScheme: colorScheme,
      isDark: isDark,
    );

    final ColorScheme effectiveScheme = switch (designStyle) {
      UiDesignStyle.miuix => colorScheme.copyWith(
        surface: baseTokens.canvasColor,
        surfaceContainerLowest: baseTokens.canvasColor,
        surfaceContainerLow: baseTokens.cardColor,
        surfaceContainer: baseTokens.cardColor,
        surfaceContainerHigh: baseTokens.elevatedFillColor,
        surfaceContainerHighest: baseTokens.elevatedFillColor,
        surfaceTint: Colors.transparent,
        outlineVariant: baseTokens.hairlineColor,
      ),
      UiDesignStyle.fluent => colorScheme.copyWith(
        surface: baseTokens.canvasColor,
        surfaceContainerLowest: baseTokens.sidebarColor,
        surfaceContainerLow: baseTokens.cardColor,
        surfaceContainer: baseTokens.cardColor,
        surfaceContainerHigh: baseTokens.elevatedFillColor,
        surfaceContainerHighest: baseTokens.elevatedFillColor,
        surfaceTint: Colors.transparent,
        outlineVariant: isDark
            ? const Color(0xFF404040)
            : const Color(0xFFD6D6D6),
      ),
      UiDesignStyle.material => colorScheme,
    };

    TextTheme? textTheme;
    if (fontWeight != .normal) {
      final textStyle = TextStyle(fontWeight: fontWeight);
      textTheme = TextTheme(
        displayLarge: textStyle,
        displayMedium: textStyle,
        displaySmall: textStyle,
        headlineLarge: textStyle,
        headlineMedium: textStyle,
        headlineSmall: textStyle,
        titleLarge: textStyle,
        titleMedium: textStyle,
        titleSmall: textStyle,
        bodyLarge: textStyle,
        bodyMedium: textStyle,
        bodySmall: textStyle,
        labelLarge: textStyle,
        labelMedium: textStyle,
        labelSmall: textStyle,
      );
    }

    final shapeButtonStyle = switch (designStyle) {
      UiDesignStyle.fluent => ButtonStyle(
        splashFactory: NoSplash.splashFactory,
        shadowColor: const WidgetStatePropertyAll(Colors.transparent),
        overlayColor: WidgetStatePropertyAll(
          isDark ? const Color(0x12FFFFFF) : const Color(0x0B000000),
        ),
        shape: WidgetStatePropertyAll(
          RoundedRectangleBorder(
            borderRadius: BorderRadius.all(
              Radius.circular(baseTokens.controlRadius),
            ),
          ),
        ),
      ),
      UiDesignStyle.miuix => ButtonStyle(
        splashFactory: NoSplash.splashFactory,
        shadowColor: const WidgetStatePropertyAll(Colors.transparent),
        overlayColor: WidgetStatePropertyAll(
          isDark ? const Color(0x12FFFFFF) : const Color(0x0A000000),
        ),
        shape: WidgetStatePropertyAll(
          RoundedSuperellipseBorder(
            borderRadius: BorderRadius.all(
              Radius.circular(baseTokens.controlRadius),
            ),
          ),
        ),
      ),
      UiDesignStyle.material => ButtonStyle(
        shadowColor: const WidgetStatePropertyAll(Colors.transparent),
        shape: WidgetStatePropertyAll(
          RoundedRectangleBorder(
            borderRadius: BorderRadius.all(
              Radius.circular(baseTokens.controlRadius),
            ),
          ),
        ),
      ),
    };

    final subtleButtonStyle = switch (designStyle) {
      UiDesignStyle.fluent => ButtonStyle(
        splashFactory: NoSplash.splashFactory,
        overlayColor: WidgetStatePropertyAll(
          isDark ? const Color(0x14FFFFFF) : const Color(0x0C000000),
        ),
        shape: WidgetStatePropertyAll(
          RoundedRectangleBorder(
            borderRadius: BorderRadius.all(
              Radius.circular(baseTokens.controlRadius),
            ),
          ),
        ),
      ),
      UiDesignStyle.miuix => ButtonStyle(
        splashFactory: NoSplash.splashFactory,
        overlayColor: WidgetStatePropertyAll(
          isDark ? const Color(0x12FFFFFF) : const Color(0x0A000000),
        ),
        shape: WidgetStatePropertyAll(
          RoundedSuperellipseBorder(
            borderRadius: BorderRadius.all(
              Radius.circular(baseTokens.controlRadius),
            ),
          ),
        ),
      ),
      UiDesignStyle.material => ButtonStyle(
        shape: WidgetStatePropertyAll(
          RoundedRectangleBorder(
            borderRadius: BorderRadius.all(
              Radius.circular(baseTokens.controlRadius),
            ),
          ),
        ),
      ),
    };

    final theme = ThemeData(
      useMaterial3: true,
      colorScheme: effectiveScheme,
      canvasColor: baseTokens.canvasColor,
      scaffoldBackgroundColor: baseTokens.canvasColor,
      splashFactory: designStyle == UiDesignStyle.material
          ? InkRipple.splashFactory
          : NoSplash.splashFactory,
      splashColor: designStyle == UiDesignStyle.material
          ? null
          : Colors.transparent,
      highlightColor: switch (designStyle) {
        UiDesignStyle.fluent =>
          isDark ? const Color(0x16FFFFFF) : const Color(0x0F000000),
        UiDesignStyle.miuix =>
          isDark ? const Color(0x14FFFFFF) : const Color(0x0B000000),
        UiDesignStyle.material => null,
      },
      hoverColor: switch (designStyle) {
        UiDesignStyle.fluent =>
          isDark ? const Color(0x10FFFFFF) : const Color(0x0A000000),
        UiDesignStyle.miuix =>
          isDark ? const Color(0x08FFFFFF) : const Color(0x05000000),
        UiDesignStyle.material => null,
      },
      fontFamily: fontFamily,
      textTheme: textTheme,
      extensions: [baseTokens],
      actionIconTheme: ActionIconThemeData(
        backButtonIconBuilder: (_) =>
            const DesignThemeIcon(role: AppIconRole.back, size: 20),
        closeButtonIconBuilder: (_) =>
            const DesignThemeIcon(role: AppIconRole.close, size: 19),
        drawerButtonIconBuilder: (_) =>
            const DesignThemeIcon(role: AppIconRole.menu, size: 20),
        endDrawerButtonIconBuilder: (_) =>
            const DesignThemeIcon(role: AppIconRole.menu, size: 20),
      ),
      appBarTheme: AppBarTheme(
        elevation: 0,
        titleSpacing: designStyle == UiDesignStyle.miuix ? 4 : 0,
        centerTitle: false,
        scrolledUnderElevation: 0,
        backgroundColor: baseTokens.canvasColor,
        surfaceTintColor: Colors.transparent,
        shape: designStyle == UiDesignStyle.fluent
            ? Border(bottom: BorderSide(color: baseTokens.hairlineColor))
            : null,
        titleTextStyle: TextStyle(
          fontSize: designStyle == UiDesignStyle.miuix ? 17.5 : 16,
          fontWeight: designStyle == UiDesignStyle.material
              ? fontWeight
              : FontWeight.w600,
          fontFamily: fontFamily,
          color: effectiveScheme.onSurface,
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: designStyle == UiDesignStyle.material
            ? null
            : baseTokens.cardColor,
        surfaceTintColor: designStyle == UiDesignStyle.material
            ? (isDark ? effectiveScheme.surfaceContainerHighest : null)
            : Colors.transparent,
        indicatorColor: designStyle == UiDesignStyle.miuix
            ? Colors.transparent
            : null,
        indicatorShape: switch (designStyle) {
          UiDesignStyle.fluent => RoundedRectangleBorder(
            borderRadius: BorderRadius.all(
              Radius.circular(baseTokens.navRadius),
            ),
          ),
          UiDesignStyle.miuix => RoundedSuperellipseBorder(
            borderRadius: BorderRadius.all(
              Radius.circular(baseTokens.navRadius),
            ),
          ),
          UiDesignStyle.material => RoundedRectangleBorder(
            borderRadius: BorderRadius.all(
              Radius.circular(baseTokens.navRadius),
            ),
          ),
        },
      ),
      navigationRailTheme: NavigationRailThemeData(
        backgroundColor: designStyle == UiDesignStyle.fluent
            ? baseTokens.sidebarColor
            : Colors.transparent,
        indicatorColor: designStyle == UiDesignStyle.miuix
            ? effectiveScheme.primary.withValues(alpha: 0.12)
            : null,
        indicatorShape: RoundedRectangleBorder(
          borderRadius: BorderRadius.all(
            Radius.circular(baseTokens.navRadius),
          ),
        ),
      ),
      tabBarTheme: TabBarThemeData(
        indicatorSize: TabBarIndicatorSize.label,
        indicatorAnimation: TabIndicatorAnimation.elastic,
        dividerColor: Colors.transparent,
        indicator: switch (designStyle) {
          UiDesignStyle.miuix => UnderlineTabIndicator(
            borderRadius: const BorderRadius.all(Radius.circular(999)),
            borderSide: BorderSide(
              width: 3.5,
              color: effectiveScheme.primary,
            ),
            insets: const EdgeInsets.symmetric(horizontal: 10),
          ),
          UiDesignStyle.fluent => UnderlineTabIndicator(
            borderRadius: const BorderRadius.all(Radius.circular(1.5)),
            borderSide: BorderSide(
              width: 3.0,
              color: effectiveScheme.primary,
            ),
            insets: const EdgeInsets.symmetric(horizontal: 2),
          ),
          UiDesignStyle.material => null,
        },
        splashBorderRadius: BorderRadius.all(
          Radius.circular(baseTokens.controlRadius),
        ),
        splashFactory: designStyle == UiDesignStyle.material
            ? InkRipple.splashFactory
            : NoSplash.splashFactory,
        overlayColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.pressed) ||
              states.contains(WidgetState.hovered)) {
            return switch (designStyle) {
              UiDesignStyle.fluent =>
                isDark ? const Color(0x10FFFFFF) : const Color(0x09000000),
              UiDesignStyle.miuix => Colors.transparent,
              UiDesignStyle.material =>
                effectiveScheme.primary.withValues(alpha: 0.08),
            };
          }
          return null;
        }),
        labelColor: switch (designStyle) {
          UiDesignStyle.miuix => effectiveScheme.onSurface,
          UiDesignStyle.fluent => effectiveScheme.onSurface,
          UiDesignStyle.material => null,
        },
        unselectedLabelColor: switch (designStyle) {
          UiDesignStyle.miuix =>
            effectiveScheme.onSurfaceVariant.withValues(alpha: 0.72),
          UiDesignStyle.fluent => effectiveScheme.onSurfaceVariant,
          UiDesignStyle.material => null,
        },
        labelStyle: TextStyle(
          fontSize: designStyle == UiDesignStyle.miuix ? 16.0 : 14.0,
          fontWeight: designStyle == UiDesignStyle.miuix
              ? FontWeight.w700
              : FontWeight.w600,
        ),
        unselectedLabelStyle: TextStyle(
          fontSize: designStyle == UiDesignStyle.miuix ? 15.0 : 14.0,
          fontWeight: FontWeight.w500,
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: designStyle == UiDesignStyle.material
            ? null
            : SnackBarBehavior.floating,
        elevation: designStyle == UiDesignStyle.material ? 20 : 6,
        shape: switch (designStyle) {
          UiDesignStyle.fluent => RoundedRectangleBorder(
            borderRadius: const BorderRadius.all(Radius.circular(6)),
            side: BorderSide(color: baseTokens.hairlineColor),
          ),
          UiDesignStyle.miuix => const RoundedSuperellipseBorder(
            borderRadius: BorderRadius.all(Radius.circular(16)),
          ),
          UiDesignStyle.material => RoundedRectangleBorder(
            borderRadius: BorderRadius.all(
              Radius.circular(baseTokens.controlRadius),
            ),
          ),
        },
        actionTextColor: effectiveScheme.primary,
        closeIconColor: effectiveScheme.secondary,
        backgroundColor: designStyle == UiDesignStyle.material
            ? effectiveScheme.secondaryContainer
            : baseTokens.cardColor,
        contentTextStyle: TextStyle(
          fontFamily: fontFamily,
          fontWeight: fontWeight,
          color: designStyle == UiDesignStyle.material
              ? effectiveScheme.onSecondaryContainer
              : effectiveScheme.onSurface,
        ),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: designStyle == UiDesignStyle.material
            ? null
            : baseTokens.cardColor,
        surfaceTintColor: designStyle == UiDesignStyle.material
            ? (isDark ? effectiveScheme.surfaceContainerHighest : null)
            : Colors.transparent,
        shape: baseTokens.cardShape(radius: baseTokens.controlRadius + 2),
      ),
      cardTheme: CardThemeData(
        elevation: designStyle == UiDesignStyle.material ? 1 : 0,
        margin: EdgeInsets.zero,
        color: designStyle == UiDesignStyle.material
            ? null
            : baseTokens.cardColor,
        shadowColor: Colors.transparent,
        surfaceTintColor: designStyle == UiDesignStyle.material
            ? (isDark ? effectiveScheme.onSurfaceVariant : null)
            : Colors.transparent,
        shape: baseTokens.cardShape(),
      ),
      dividerTheme: DividerThemeData(
        space: 1,
        thickness: designStyle == UiDesignStyle.fluent ? 1.0 : 0.6,
        indent: designStyle == UiDesignStyle.miuix ? 18.0 : 0.0,
        endIndent: designStyle == UiDesignStyle.miuix ? 18.0 : 0.0,
        color: baseTokens.hairlineColor,
      ),
      progressIndicatorTheme: isDark
          ? ProgressIndicatorThemeData(
              // ignore: deprecated_member_use
              year2023: false,
              refreshBackgroundColor: effectiveScheme.onInverseSurface,
            )
          // ignore: deprecated_member_use
          : const ProgressIndicatorThemeData(year2023: false),
      dialogTheme: DialogThemeData(
        titleTextStyle: TextStyle(
          fontSize: 18,
          fontWeight: designStyle == UiDesignStyle.material
              ? fontWeight
              : FontWeight.w600,
          fontFamily: fontFamily,
          color: effectiveScheme.onSurface,
        ),
        backgroundColor: designStyle == UiDesignStyle.material
            ? effectiveScheme.surface
            : baseTokens.cardColor,
        surfaceTintColor: Colors.transparent,
        shape: baseTokens.cardShape(
          radius: designStyle == UiDesignStyle.fluent
              ? 8
              : (designStyle == UiDesignStyle.miuix ? 24 : 20),
        ),
        constraints: const BoxConstraints(minWidth: 280, maxWidth: 420),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: designStyle == UiDesignStyle.material
            ? effectiveScheme.surface
            : baseTokens.cardColor,
        surfaceTintColor: Colors.transparent,
        shape: designStyle == UiDesignStyle.miuix
            ? const RoundedSuperellipseBorder(
                borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
              )
            : RoundedRectangleBorder(
                borderRadius: designStyle == UiDesignStyle.fluent
                    ? const BorderRadius.vertical(top: Radius.circular(8))
                    : Style.bottomSheetRadius,
              ),
      ),
      // ignore: deprecated_member_use
      sliderTheme: switch (designStyle) {
        UiDesignStyle.miuix => SliderThemeData(
          // ignore: deprecated_member_use
          year2023: false,
          trackHeight: 5.5,
          activeTrackColor: effectiveScheme.primary,
          inactiveTrackColor: baseTokens.elevatedFillColor,
          thumbColor: Colors.white,
          overlayColor: effectiveScheme.primary.withValues(alpha: 0.14),
          thumbShape: const RoundSliderThumbShape(
            enabledThumbRadius: 9,
            elevation: 2,
          ),
          overlayShape: const RoundSliderOverlayShape(overlayRadius: 18),
        ),
        UiDesignStyle.fluent => SliderThemeData(
          // ignore: deprecated_member_use
          year2023: false,
          trackHeight: 4.0,
          activeTrackColor: effectiveScheme.primary,
          inactiveTrackColor: baseTokens.hairlineColor,
          thumbColor: effectiveScheme.primary,
          overlayColor: effectiveScheme.primary.withValues(alpha: 0.12),
          thumbShape: const RoundSliderThumbShape(
            enabledThumbRadius: 7.5,
            elevation: 1,
          ),
          overlayShape: const RoundSliderOverlayShape(overlayRadius: 15),
          tickMarkShape: SliderTickMarkShape.noTickMark,
        ),
        // ignore: deprecated_member_use
        UiDesignStyle.material => const SliderThemeData(year2023: false),
      },
      checkboxTheme: switch (designStyle) {
        UiDesignStyle.miuix => CheckboxThemeData(
          shape: const RoundedSuperellipseBorder(
            borderRadius: BorderRadius.all(Radius.circular(6)),
          ),
          side: BorderSide(
            width: 1.4,
            color: effectiveScheme.outline.withValues(alpha: 0.72),
          ),
          splashRadius: 0,
        ),
        UiDesignStyle.fluent => CheckboxThemeData(
          shape: const RoundedRectangleBorder(
            borderRadius: BorderRadius.all(Radius.circular(4)),
          ),
          side: BorderSide(
            width: 1.4,
            color: effectiveScheme.outline.withValues(alpha: 0.78),
          ),
          splashRadius: 14,
        ),
        UiDesignStyle.material => null,
      },
      radioTheme: switch (designStyle) {
        UiDesignStyle.miuix => const RadioThemeData(splashRadius: 0),
        UiDesignStyle.fluent => const RadioThemeData(splashRadius: 14),
        UiDesignStyle.material => null,
      },
      floatingActionButtonTheme: switch (designStyle) {
        UiDesignStyle.miuix => FloatingActionButtonThemeData(
          elevation: 0,
          focusElevation: 0,
          hoverElevation: 0,
          highlightElevation: 0,
          shape: const RoundedSuperellipseBorder(
            borderRadius: BorderRadius.all(Radius.circular(18)),
          ),
          backgroundColor: effectiveScheme.primary,
          foregroundColor: effectiveScheme.onPrimary,
        ),
        UiDesignStyle.fluent => FloatingActionButtonThemeData(
          elevation: 2,
          focusElevation: 3,
          hoverElevation: 3,
          highlightElevation: 1,
          shape: RoundedRectangleBorder(
            borderRadius: const BorderRadius.all(Radius.circular(8)),
            side: BorderSide(color: baseTokens.hairlineColor),
          ),
          backgroundColor: baseTokens.cardColor,
          foregroundColor: effectiveScheme.primary,
        ),
        UiDesignStyle.material => null,
      },
      scrollbarTheme: switch (designStyle) {
        UiDesignStyle.fluent => ScrollbarThemeData(
          thickness: WidgetStateProperty.resolveWith(
            (s) =>
                s.contains(WidgetState.hovered) ||
                    s.contains(WidgetState.dragged)
                ? 8.0
                : 4.0,
          ),
          radius: const Radius.circular(2),
          thumbColor: WidgetStatePropertyAll(
            effectiveScheme.onSurfaceVariant.withValues(alpha: 0.42),
          ),
        ),
        UiDesignStyle.miuix => ScrollbarThemeData(
          thickness: const WidgetStatePropertyAll(4.5),
          radius: const Radius.circular(999),
          thumbColor: WidgetStatePropertyAll(
            effectiveScheme.onSurfaceVariant.withValues(alpha: 0.34),
          ),
        ),
        UiDesignStyle.material => null,
      },
      drawerTheme: designStyle == UiDesignStyle.material
          ? null
          : DrawerThemeData(
              backgroundColor: baseTokens.sidebarColor,
              surfaceTintColor: Colors.transparent,
              shape: designStyle == UiDesignStyle.fluent
                  ? Border(right: BorderSide(color: baseTokens.hairlineColor))
                  : const RoundedSuperellipseBorder(
                      borderRadius: BorderRadius.horizontal(
                        right: Radius.circular(24),
                      ),
                    ),
            ),
      tooltipTheme: TooltipThemeData(
        textStyle: TextStyle(
          fontSize: 12.5,
          color: designStyle == UiDesignStyle.fluent
              ? effectiveScheme.onSurface
              : Colors.white,
          fontFamily: fontFamily,
          fontWeight: fontWeight,
        ),
        decoration: switch (designStyle) {
          UiDesignStyle.fluent => ShapeDecoration(
            color: baseTokens.cardColor,
            shape: RoundedRectangleBorder(
              borderRadius: const BorderRadius.all(Radius.circular(4)),
              side: BorderSide(color: baseTokens.hairlineColor),
            ),
            shadows: [
              BoxShadow(
                color: Colors.black.withValues(alpha: isDark ? 0.34 : 0.14),
                blurRadius: 10,
                offset: const Offset(0, 3),
              ),
            ],
          ),
          UiDesignStyle.miuix => ShapeDecoration(
            color: isDark
                ? const Color(0xEB2C2C2E)
                : const Color(0xEB1C1C1E),
            shape: const RoundedSuperellipseBorder(
              borderRadius: BorderRadius.all(Radius.circular(12)),
            ),
            shadows: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.16),
                blurRadius: 10,
                offset: const Offset(0, 3),
              ),
            ],
          ),
          UiDesignStyle.material => const BoxDecoration(
            color: Color(0xE6616161),
            borderRadius: BorderRadius.all(Radius.circular(6)),
          ),
        },
      ),
      cupertinoOverrideTheme: CupertinoThemeData(
        selectionHandleColor: effectiveScheme.primary,
      ),
      switchTheme: switch (designStyle) {
        UiDesignStyle.miuix => SwitchThemeData(
          padding: .zero,
          materialTapTargetSize: .shrinkWrap,
          trackOutlineWidth: const WidgetStatePropertyAll(0),
          trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
          thumbColor: const WidgetStatePropertyAll(Colors.white),
          trackColor: WidgetStateProperty.resolveWith(
            (s) => s.contains(WidgetState.selected)
                ? effectiveScheme.primary
                : (isDark
                      ? const Color(0xFF434343)
                      : const Color(0xFFDCDCE2)),
          ),
          thumbIcon: const WidgetStatePropertyAll(null),
        ),
        UiDesignStyle.fluent => SwitchThemeData(
          padding: .zero,
          materialTapTargetSize: .shrinkWrap,
          trackOutlineWidth: const WidgetStatePropertyAll(1.2),
          trackOutlineColor: WidgetStateProperty.resolveWith(
            (s) => s.contains(WidgetState.selected)
                ? effectiveScheme.primary
                : effectiveScheme.onSurfaceVariant.withValues(alpha: 0.62),
          ),
          trackColor: WidgetStateProperty.resolveWith(
            (s) => s.contains(WidgetState.selected)
                ? effectiveScheme.primary
                : (isDark
                      ? const Color(0xFF282828)
                      : const Color(0xFFF5F5F5)),
          ),
          thumbColor: WidgetStateProperty.resolveWith(
            (s) => s.contains(WidgetState.selected)
                ? effectiveScheme.onPrimary
                : effectiveScheme.onSurfaceVariant.withValues(alpha: 0.85),
          ),
          thumbIcon: null,
        ),
        UiDesignStyle.material => SwitchThemeData(
          padding: .zero,
          materialTapTargetSize: .shrinkWrap,
          thumbIcon: WidgetStateProperty<Icon?>.fromMap(
            const <WidgetStatesConstraint, Icon?>{
              WidgetState.selected: Icon(Icons.done),
              WidgetState.any: null,
            },
          ),
        ),
      },
      expansionTileTheme: const ExpansionTileThemeData(
        shape: Border(),
        collapsedShape: Border(),
      ),
      listTileTheme: ListTileThemeData(
        controlAffinity: .leading,
        shape: designStyle == UiDesignStyle.material
            ? null
            : baseTokens.cardShape(radius: baseTokens.controlRadius),
      ),
      filledButtonTheme: FilledButtonThemeData(style: shapeButtonStyle),
      elevatedButtonTheme: ElevatedButtonThemeData(style: shapeButtonStyle),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: designStyle == UiDesignStyle.fluent
            ? shapeButtonStyle.copyWith(
                side: WidgetStatePropertyAll(
                  BorderSide(color: baseTokens.hairlineColor),
                ),
              )
            : shapeButtonStyle,
      ),
      textButtonTheme: TextButtonThemeData(style: subtleButtonStyle),
      iconButtonTheme: IconButtonThemeData(style: subtleButtonStyle),
      chipTheme: ChipThemeData(
        backgroundColor: designStyle == UiDesignStyle.miuix
            ? baseTokens.elevatedFillColor
            : baseTokens.cardColor,
        selectedColor: effectiveScheme.primary.withValues(alpha: 0.14),
        side: designStyle == UiDesignStyle.material
            ? BorderSide(
                color: effectiveScheme.outlineVariant.withValues(alpha: 0.45),
              )
            : (designStyle == UiDesignStyle.fluent
                  ? BorderSide(color: baseTokens.hairlineColor)
                  : BorderSide.none),
        shape: designStyle == UiDesignStyle.miuix
            ? RoundedSuperellipseBorder(
                borderRadius: BorderRadius.all(
                  Radius.circular(baseTokens.controlRadius),
                ),
              )
            : RoundedRectangleBorder(
                borderRadius: BorderRadius.all(
                  Radius.circular(baseTokens.controlRadius),
                ),
              ),
      ),
      inputDecorationTheme: designStyle == UiDesignStyle.material
          ? InputDecorationTheme(
              border: OutlineInputBorder(
                borderRadius: BorderRadius.all(
                  Radius.circular(baseTokens.controlRadius),
                ),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.all(
                  Radius.circular(baseTokens.controlRadius),
                ),
                borderSide: BorderSide(
                  color: effectiveScheme.outlineVariant.withValues(alpha: 0.6),
                ),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.all(
                  Radius.circular(baseTokens.controlRadius),
                ),
                borderSide: BorderSide(
                  color: effectiveScheme.primary,
                  width: 1.5,
                ),
              ),
            )
          : InputDecorationTheme(
              filled: true,
              fillColor: designStyle == UiDesignStyle.miuix
                  ? baseTokens.elevatedFillColor
                  : baseTokens.cardColor,
              enabledBorder: designStyle == UiDesignStyle.miuix
                  ? OutlineInputBorder(
                      borderRadius: BorderRadius.all(
                        Radius.circular(baseTokens.controlRadius),
                      ),
                      borderSide: BorderSide.none,
                    )
                  : OutlineInputBorder(
                      borderRadius: BorderRadius.all(
                        Radius.circular(baseTokens.controlRadius),
                      ),
                      borderSide: BorderSide(color: baseTokens.hairlineColor),
                    ),
              focusedBorder: designStyle == UiDesignStyle.miuix
                  ? OutlineInputBorder(
                      borderRadius: BorderRadius.all(
                        Radius.circular(baseTokens.controlRadius),
                      ),
                      borderSide: BorderSide(
                        color: effectiveScheme.primary.withValues(alpha: 0.55),
                        width: 1.5,
                      ),
                    )
                  : OutlineInputBorder(
                      borderRadius: BorderRadius.all(
                        Radius.circular(baseTokens.controlRadius),
                      ),
                      borderSide: BorderSide(
                        color: effectiveScheme.primary,
                        width: 1.5,
                      ),
                    ),
            ),
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.android: AppPageTransitionsBuilder(),
          TargetPlatform.iOS: AppPageTransitionsBuilder(),
          TargetPlatform.macOS: AppPageTransitionsBuilder(),
          TargetPlatform.windows: AppPageTransitionsBuilder(),
          TargetPlatform.linux: AppPageTransitionsBuilder(),
          TargetPlatform.fuchsia: AppPageTransitionsBuilder(),
        },
      ),
    );
    if (isDark && Pref.isPureBlackTheme) {
      return darkenTheme(theme);
    }
    return theme;
  }

  static ThemeData darkenTheme(ThemeData theme) {
    final colorScheme = theme.colorScheme;
    final color = colorScheme.surfaceContainerHighest.darken(0.7);
    return theme.copyWith(
      canvasColor: Colors.black,
      scaffoldBackgroundColor: Colors.black,
      appBarTheme: theme.appBarTheme.copyWith(
        backgroundColor: Colors.black,
      ),
      cardTheme: theme.cardTheme.copyWith(
        color: colorScheme.surfaceContainer.darken(0.75),
      ),
      dialogTheme: theme.dialogTheme.copyWith(backgroundColor: color),
      bottomSheetTheme: theme.bottomSheetTheme.copyWith(
        backgroundColor: color,
      ),
      bottomNavigationBarTheme: theme.bottomNavigationBarTheme.copyWith(
        backgroundColor: color,
      ),
      navigationBarTheme: theme.navigationBarTheme.copyWith(
        backgroundColor: color,
      ),
      navigationRailTheme: theme.navigationRailTheme.copyWith(
        backgroundColor: Colors.black,
      ),
      popupMenuTheme: theme.popupMenuTheme.copyWith(color: color),
      colorScheme: colorScheme.copyWith(
        primary: colorScheme.primary.darken(0.1),
        onPrimary: colorScheme.onPrimary.darken(0.1),
        primaryContainer: colorScheme.primaryContainer.darken(0.1),
        onPrimaryContainer: colorScheme.onPrimaryContainer.darken(0.1),
        inversePrimary: colorScheme.inversePrimary.darken(0.1),
        secondary: colorScheme.secondary.darken(0.05),
        onSecondary: colorScheme.onSecondary.darken(0.05),
        secondaryContainer: colorScheme.secondaryContainer.darken(0.05),
        onSecondaryContainer: colorScheme.onSecondaryContainer.darken(0.05),
        error: colorScheme.error.darken(0.05),
        surface: Colors.black,
        onSurface: colorScheme.onSurface.darken(0.15),
        surfaceTint: colorScheme.surfaceTint.darken(),
        inverseSurface: colorScheme.inverseSurface.darken(),
        onInverseSurface: colorScheme.onInverseSurface.darken(),
        surfaceContainer: colorScheme.surfaceContainer.darken(),
        surfaceContainerHigh: colorScheme.surfaceContainerHigh.darken(),
        surfaceContainerHighest: colorScheme.surfaceContainerHighest.darken(
          0.4,
        ),
      ),
    );
  }
}
