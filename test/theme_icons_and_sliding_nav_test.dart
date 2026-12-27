import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:PiliPlus/common/widgets/custom_icon.dart';
import 'package:PiliPlus/common/widgets/custom_toast.dart';
import 'package:PiliPlus/common/widgets/scroll_behavior.dart';
import 'package:PiliPlus/models/common/nav_bar_config.dart';
import 'package:PiliPlus/models/common/theme/theme_type.dart';
import 'package:PiliPlus/models/common/theme/ui_design_style.dart';
import 'package:PiliPlus/pages/setting/widgets/dual_slider_dialog.dart';
import 'package:PiliPlus/pages/setting/widgets/multi_select_dialog.dart';
import 'package:PiliPlus/pages/setting/widgets/select_dialog.dart';
import 'package:PiliPlus/utils/app_theme_icons.dart';
import 'package:PiliPlus/utils/design_style.dart';
import 'package:PiliPlus/utils/motion_utils.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/theme_utils.dart';
import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/rendering.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:hive_ce/hive.dart';
import 'package:material_ui/material_ui.dart';

ThemeData _themedFor(UiDesignStyle style, {Brightness brightness = Brightness.light}) {
  final cs = ColorScheme.fromSeed(
    seedColor: const Color(0xFF0078D4),
    brightness: brightness,
  );
  return ThemeData(
    useMaterial3: true,
    colorScheme: cs,
    brightness: brightness,
    extensions: <ThemeExtension<dynamic>>[
      AppDesignTokens.fromStyle(
        style: style,
        colorScheme: cs,
        isDark: brightness == Brightness.dark,
      ),
    ],
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    GStorage.setting = await Hive.openBox(
      'theme_icons_and_sliding_nav_test_setting',
      bytes: Uint8List(0),
    );
  });

  tearDownAll(() async {
    try {
      await AppDesign.setStyle(UiDesignStyle.material);
    } catch (_) {}
    try {
      await Hive.close().timeout(const Duration(seconds: 2), onTimeout: () {});
    } catch (_) {}
  });

  group('Multi-theme icon differentiation & DesignThemeIcon', () {
    test('enum icon roles & reverse mapping resolve expected AppIconRole values', () {
      expect(NavigationBarType.home.iconRole, AppIconRole.home);
      expect(NavigationBarType.dynamics.iconRole, AppIconRole.dynamics);
      expect(NavigationBarType.mine.iconRole, AppIconRole.mine);

      expect(ThemeType.light.iconRole, AppIconRole.themeLight);
      expect(ThemeType.dark.iconRole, AppIconRole.themeDark);
      expect(ThemeType.system.iconRole, AppIconRole.themeSystem);

      expect(UiDesignStyle.material.iconRole, AppIconRole.styleMaterial);
      expect(UiDesignStyle.miuix.iconRole, AppIconRole.styleMiuix);
      expect(UiDesignStyle.fluent.iconRole, AppIconRole.styleFluent);

      expect(AppThemeIcons.roleForIconData(Icons.home_outlined), AppIconRole.home);
      expect(AppThemeIcons.roleForIconData(Icons.settings_outlined), AppIconRole.settings);
      expect(AppThemeIcons.roleForIconData(Icons.palette_outlined), AppIconRole.palette);

      // Material and Miuix Cupertino mappings should differ rather than reusing identical glyphs
      expect(
        AppThemeIcons.cupertinoFor(AppIconRole.home, selected: false),
        isNot(AppThemeIcons.materialFor(AppIconRole.home, selected: false)),
      );
      expect(
        AppThemeIcons.cupertinoFor(AppIconRole.settings, selected: false),
        isNot(AppThemeIcons.materialFor(AppIconRole.settings, selected: false)),
      );
      expect(AppThemeIcons.hasCustomMiuixGlyph(AppIconRole.dynamics), isTrue);

      // Previously overlapping role pairs must produce distinct glyphs in Miuix/Fluent
      expect(
        AppThemeIcons.cupertinoFor(AppIconRole.menu),
        isNot(AppThemeIcons.cupertinoFor(AppIconRole.styleMiuix)),
      );
      expect(
        AppThemeIcons.cupertinoFor(AppIconRole.message),
        isNot(AppThemeIcons.cupertinoFor(AppIconRole.comment)),
      );
      expect(
        AppThemeIcons.cupertinoFor(AppIconRole.workshop),
        isNot(AppThemeIcons.cupertinoFor(AppIconRole.mall)),
      );
      expect(
        AppThemeIcons.cupertinoFor(AppIconRole.switchAccount),
        isNot(AppThemeIcons.cupertinoFor(AppIconRole.together)),
      );
      expect(
        AppThemeIcons.cupertinoFor(AppIconRole.palette),
        isNot(AppThemeIcons.cupertinoFor(AppIconRole.dressUp)),
      );
      expect(
        AppThemeIcons.cupertinoFor(AppIconRole.creator),
        isNot(AppThemeIcons.cupertinoFor(AppIconRole.analytics)),
      );
      expect(
        AppThemeIcons.cupertinoFor(AppIconRole.play),
        isNot(AppThemeIcons.cupertinoFor(AppIconRole.shortVideo)),
      );
      expect(
        AppThemeIcons.cupertinoFor(AppIconRole.webdav),
        isNot(AppThemeIcons.cupertinoFor(AppIconRole.cloud)),
      );
      expect(
        AppThemeIcons.cupertinoFor(AppIconRole.about),
        isNot(AppThemeIcons.cupertinoFor(AppIconRole.help)),
      );
      expect(
        AppThemeIcons.hasCustomMiuixGlyph(AppIconRole.danmaku),
        isTrue,
      );
      expect(
        AppThemeIcons.hasCustomMiuixGlyph(AppIconRole.danmakuOff),
        isTrue,
      );
      expect(
        AppThemeIcons.hasCustomMiuixGlyph(AppIconRole.subtitles),
        isTrue,
      );
      expect(
        AppThemeIcons.hasCustomMiuixGlyph(AppIconRole.subtitleOff),
        isTrue,
      );
      expect(
        AppThemeIcons.hasCustomMiuixGlyph(AppIconRole.history),
        isTrue,
      );
      expect(
        AppThemeIcons.hasCustomMiuixGlyph(AppIconRole.later),
        isTrue,
      );
      expect(
        AppThemeIcons.hasCustomMiuixGlyph(AppIconRole.lock),
        isTrue,
      );
      expect(
        AppThemeIcons.hasCustomMiuixGlyph(AppIconRole.unlock),
        isTrue,
      );
      expect(
        AppIconRole.values.where(AppThemeIcons.hasCustomMiuixGlyph).length,
        greaterThanOrEqualTo(75),
      );
      expect(
        AppThemeIcons.cupertinoFor(AppIconRole.lock),
        isNot(AppThemeIcons.cupertinoFor(AppIconRole.unlock)),
      );
      expect(
        AppThemeIcons.cupertinoFor(AppIconRole.incognitoOff),
        isNot(AppThemeIcons.cupertinoFor(AppIconRole.visibilityOff)),
      );

      // FontAwesome / Cupertino / CustomIcon tokens previously unmapped
      expect(
        AppThemeIcons.roleForIconData(FontAwesomeIcons.thumbsUp),
        AppIconRole.thumbUp,
      );
      expect(
        AppThemeIcons.roleForIconData(FontAwesomeIcons.solidThumbsUp),
        AppIconRole.thumbUp,
      );
      expect(
        AppThemeIcons.roleForIconData(FontAwesomeIcons.thumbsDown),
        AppIconRole.thumbDown,
      );
      expect(
        AppThemeIcons.roleForIconData(FontAwesomeIcons.solidThumbsDown),
        AppIconRole.thumbDown,
      );
      expect(AppThemeIcons.roleForIconData(FontAwesomeIcons.b), AppIconRole.coin);
      expect(
        AppThemeIcons.roleForIconData(FontAwesomeIcons.star),
        AppIconRole.favorite,
      );
      expect(
        AppThemeIcons.roleForIconData(FontAwesomeIcons.solidStar),
        AppIconRole.favorite,
      );
      expect(
        AppThemeIcons.roleForIconData(FontAwesomeIcons.clock),
        AppIconRole.later,
      );
      expect(
        AppThemeIcons.roleForIconData(FontAwesomeIcons.solidClock),
        AppIconRole.later,
      );
      expect(
        AppThemeIcons.roleForIconData(FontAwesomeIcons.comment),
        AppIconRole.comment,
      );
      expect(
        AppThemeIcons.roleForIconData(FontAwesomeIcons.solidComment),
        AppIconRole.comment,
      );
      expect(
        AppThemeIcons.roleForIconData(FontAwesomeIcons.shareFromSquare),
        AppIconRole.share,
      );
      expect(
        AppThemeIcons.roleForIconData(FontAwesomeIcons.download),
        AppIconRole.download,
      );
      expect(
        AppThemeIcons.roleForIconData(FontAwesomeIcons.circleDown),
        AppIconRole.download,
      );
      expect(
        AppThemeIcons.roleForIconData(FontAwesomeIcons.circlePlay),
        AppIconRole.play,
      );
      expect(
        AppThemeIcons.roleForIconData(FontAwesomeIcons.arrowLeft),
        AppIconRole.back,
      );
      expect(
        AppThemeIcons.roleForIconData(FontAwesomeIcons.house),
        AppIconRole.home,
      );
      expect(
        AppThemeIcons.roleForIconData(FontAwesomeIcons.ghost),
        AppIconRole.incognito,
      );
      expect(
        AppThemeIcons.roleForIconData(FontAwesomeIcons.lock),
        AppIconRole.lock,
      );
      expect(
        AppThemeIcons.roleForIconData(FontAwesomeIcons.lockOpen),
        AppIconRole.unlock,
      );
      expect(
        AppThemeIcons.roleForIconData(CupertinoIcons.clear_thick_circled),
        AppIconRole.close,
      );
      expect(
        AppThemeIcons.roleForIconData(CustomIcons.dm_on),
        AppIconRole.danmaku,
      );
      expect(
        AppThemeIcons.roleForIconData(CustomIcons.dm_off),
        AppIconRole.danmakuOff,
      );

      // High-coverage check across common UI & setting icons
      expect(AppThemeIcons.roleForIconData(Icons.keyboard_arrow_right), AppIconRole.chevronRight);
      expect(AppThemeIcons.roleForIconData(Icons.sort), AppIconRole.sort);
      expect(AppThemeIcons.roleForIconData(Icons.bolt_rounded), AppIconRole.bolt);
      expect(AppThemeIcons.roleForIconData(Icons.speed), AppIconRole.speed);
      expect(AppThemeIcons.roleForIconData(Icons.open_in_full_rounded), AppIconRole.expandFull);
      expect(AppThemeIcons.roleForIconData(Icons.speaker_group_outlined), AppIconRole.speakerGroup);
      expect(AppThemeIcons.roleForIconData(Icons.visibility), AppIconRole.visibility);
      expect(AppThemeIcons.roleForIconData(Icons.edit_note), AppIconRole.edit);
      expect(AppThemeIcons.roleForIconData(Icons.thumb_up_outlined), AppIconRole.thumbUp);
      expect(AppThemeIcons.roleForIconData(Icons.system_update_rounded), AppIconRole.systemUpdate);
      expect(AppThemeIcons.roleForIconData(Icons.cleaning_services_outlined), AppIconRole.clean);
      expect(AppThemeIcons.roleForIconData(Icons.timer_outlined), AppIconRole.timer);
      expect(AppThemeIcons.roleForIconData(Icons.bedtime_outlined), AppIconRole.sleep);
      expect(AppThemeIcons.roleForIconData(Icons.translate), AppIconRole.translate);
    });

    testWidgets('DesignThemeIcon.adapt unwraps Transform & Badge and preserves unmapped IconData instead of tune sliders', (tester) async {
      final rotated = Transform(
        transform: Matrix4.identity(),
        child: const Icon(Icons.open_in_full_rounded, size: 17),
      );
      expect(DesignThemeIcon.extractIconData(rotated), Icons.open_in_full_rounded);
      final adaptedRotated = DesignThemeIcon.adapt(rotated);
      expect(adaptedRotated, isA<Transform>());
      expect((adaptedRotated as Transform).child, isA<DesignThemeIcon>());

      const rotatedBox = RotatedBox(
        quarterTurns: 1,
        child: Icon(Icons.bolt_rounded, size: 16),
      );
      expect(DesignThemeIcon.extractIconData(rotatedBox), Icons.bolt_rounded);
      final adaptedBox = DesignThemeIcon.adapt(rotatedBox);
      expect(adaptedBox, isA<RotatedBox>());
      expect((adaptedBox as RotatedBox).child, isA<DesignThemeIcon>());

      const badged = Badge(
        isLabelVisible: true,
        label: Text('3'),
        child: Icon(Icons.notifications_none, size: 20),
      );
      final adaptedBadged = DesignThemeIcon.adapt(badged);
      expect(adaptedBadged, isA<Badge>());
      expect((adaptedBadged as Badge).child, isA<DesignThemeIcon>());

      // Unmapped exotic codepoint under Fluent must fall back to original Icon rather than tune sliders
      const exoticIcon = IconData(0xF0FFF, fontFamily: 'MaterialIcons');
      await tester.pumpWidget(
        MaterialApp(
          key: const ValueKey('exotic_fluent'),
          theme: _themedFor(UiDesignStyle.fluent),
          home: const Scaffold(
            body: Center(
              child: DesignThemeIcon(icon: exoticIcon, size: 20),
            ),
          ),
        ),
      );
      final rendered = tester.widget<Icon>(find.byType(Icon));
      expect(rendered.icon, exoticIcon);
    });

    testWidgets('DesignThemeIcon switches representation per UiDesignStyle and inherits IconTheme', (tester) async {
      // Material -> Icons.*
      await tester.pumpWidget(
        MaterialApp(
          key: const ValueKey('icon_material'),
          theme: _themedFor(UiDesignStyle.material),
          home: const Scaffold(
            body: Center(
              child: IconTheme(
                data: IconThemeData(size: 19, color: Colors.teal),
                child: DesignThemeIcon(role: AppIconRole.home, selected: false),
              ),
            ),
          ),
        ),
      );
      final materialIcon = tester.widget<Icon>(find.byType(Icon));
      expect(materialIcon.icon, AppThemeIcons.materialFor(AppIconRole.home, selected: false));
      expect(materialIcon.size, 19);
      expect(materialIcon.color, Colors.teal);

      // Miuix -> continuous vector painter for all roles (avoids CupertinoIcons □ fallback)
      await tester.pumpWidget(
        MaterialApp(
          key: const ValueKey('icon_miuix_vector'),
          theme: _themedFor(UiDesignStyle.miuix),
          home: const Scaffold(
            body: Center(
              child: IconTheme(
                data: IconThemeData(size: 21, color: Colors.orange),
                child: DesignThemeIcon(role: AppIconRole.link, selected: true),
              ),
            ),
          ),
        ),
      );
      expect(find.byType(Icon), findsNothing);
      expect(find.byType(CustomPaint), findsWidgets);
      final miuixVectorBox = tester.widget<SizedBox>(
        find
            .descendant(
              of: find.byType(DesignThemeIcon),
              matching: find.byType(SizedBox),
            )
            .first,
      );
      expect(miuixVectorBox.width, 21);
      expect(miuixVectorBox.height, 21);

      // Miuix custom continuous squircle glyph (e.g. home & dynamics) uses CustomPaint
      await tester.pumpWidget(
        MaterialApp(
          key: const ValueKey('icon_miuix_custom'),
          theme: _themedFor(UiDesignStyle.miuix),
          home: const Scaffold(
            body: Center(
              child: DesignThemeIcon(
                role: AppIconRole.dynamics,
                selected: true,
                size: 22,
              ),
            ),
          ),
        ),
      );
      expect(find.byType(Icon), findsNothing);
      expect(find.byType(CustomPaint), findsWidgets);

      // Fluent -> WinUI 3 geometric vector painter (never falls back to MD Icon widgets)
      await tester.pumpWidget(
        MaterialApp(
          key: const ValueKey('icon_fluent'),
          theme: _themedFor(UiDesignStyle.fluent),
          home: const Scaffold(
            body: Center(
              child: IconTheme(
                data: IconThemeData(size: 18, color: Color(0xFF0078D4)),
                child: DesignThemeIcon(role: AppIconRole.settings, selected: true),
              ),
            ),
          ),
        ),
      );
      expect(find.byType(Icon), findsNothing);
      final vectorBox = tester.widget<SizedBox>(
        find.descendant(
          of: find.byType(DesignThemeIcon),
          matching: find.byType(SizedBox),
        ).first,
      );
      expect(vectorBox.width, 18);
      expect(vectorBox.height, 18);

      // Live style switch from Material -> Fluent updates icon renderer cleanly after theme animation
      UiDesignStyle liveStyle = UiDesignStyle.material;
      late void Function(VoidCallback) setLiveState;
      await tester.pumpWidget(
        StatefulBuilder(
          builder: (context, setState) {
            setLiveState = setState;
            return MaterialApp(
              key: const ValueKey('icon_live_switch'),
              theme: _themedFor(liveStyle),
              home: const Scaffold(
                body: Center(
                  child: DesignThemeIcon(role: AppIconRole.settings),
                ),
              ),
            );
          },
        ),
      );
      expect(find.byType(Icon), findsOneWidget);
      setLiveState(() => liveStyle = UiDesignStyle.fluent);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.byType(Icon), findsNothing);
      expect(find.byType(CustomPaint), findsWidgets);
    });
  });

  group('Fluent sliding plate & accent bar animations across controls', () {
    testWidgets(
      'DesignSegmented glides active plate and accent bar on selection change without overflow',
      (tester) async {
        for (final viewportSize in const [Size(1000, 720), Size(360, 780)]) {
          await tester.binding.setSurfaceSize(viewportSize);
          addTearDown(() => tester.binding.setSurfaceSize(null));

          for (final style in UiDesignStyle.values) {
            int current = 0;
            await tester.pumpWidget(
              MaterialApp(
                key: ValueKey('seg_${style.name}_${viewportSize.width}'),
                theme: _themedFor(style),
                home: Scaffold(
                  body: StatefulBuilder(
                    builder: (context, setState) {
                      return Center(
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: DesignSegmented<int>(
                            value: current,
                            onChanged: (v) => setState(() => current = v),
                            options: const [
                              DesignSegmentedOption<int>(
                                value: 0,
                                label: '浅色',
                                iconRole: AppIconRole.themeLight,
                              ),
                              DesignSegmentedOption<int>(
                                value: 1,
                                label: '深色',
                                iconRole: AppIconRole.themeDark,
                              ),
                              DesignSegmentedOption<int>(
                                value: 2,
                                label: '跟随系统',
                                iconRole: AppIconRole.themeSystem,
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ),
            );
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 60));

            final animFinder = find.descendant(
              of: find.byType(DesignSegmented<int>),
              matching: find.byType(AnimatedPositioned),
            );
            expect(animFinder, findsWidgets);
            final initialLeft =
                tester.widget<AnimatedPositioned>(animFinder.first).left ?? 0;

            await tester.tap(find.text('跟随系统'));
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 60));
            expect(current, 2);

            final nextLeft =
                tester.widget<AnimatedPositioned>(animFinder.first).left ?? 0;
            expect(nextLeft, greaterThan(initialLeft));
            await tester.pump(const Duration(milliseconds: 280));
            expect(tester.takeException(), isNull);
          }
        }
      },
    );

    testWidgets(
      'DesignChoiceStrip & DesignChoiceChip animate selection across mobile and desktop widths',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(360, 780));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        String sortKey = 'hot';
        bool enabledMotion = false;

        await tester.pumpWidget(
          MaterialApp(
            theme: _themedFor(UiDesignStyle.fluent),
            home: Scaffold(
              body: StatefulBuilder(
                builder: (context, setState) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const SizedBox(height: 16),
                      DesignChoiceStrip<String>(
                        value: sortKey,
                        onChanged: (v) => setState(() => sortKey = v),
                        options: const [
                          DesignSegmentedOption(value: 'hot', label: '热门'),
                          DesignSegmentedOption(value: 'new', label: '最新'),
                          DesignSegmentedOption(value: 'fav', label: '推荐'),
                          DesignSegmentedOption(value: 'all', label: '全部'),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        child: DesignChoiceChip(
                          selected: enabledMotion,
                          iconRole: AppIconRole.motion,
                          label: const Text('强弹性动效'),
                          onSelected: (v) => setState(() => enabledMotion = v),
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 60));

        await tester.tap(find.text('推荐'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 260));
        expect(sortKey, 'fav');

        await tester.tap(find.text('强弹性动效'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 220));
        expect(enabledMotion, isTrue);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'DesignSlidingNavContainer slides plate and accent indicator across Material, Miuix, and Fluent',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1000, 720));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        for (final style in UiDesignStyle.values) {
          int activeIndex = 0;
          await tester.pumpWidget(
            MaterialApp(
              key: ValueKey('nav_container_${style.name}'),
              theme: _themedFor(style, brightness: Brightness.dark),
              home: Scaffold(
                body: SizedBox(
                  width: 300,
                  child: StatefulBuilder(
                    builder: (context, setState) {
                      return SingleChildScrollView(
                        child: DesignSlidingNavContainer(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              const Padding(
                                padding: EdgeInsets.all(8),
                                child: Text('播放与内容'),
                              ),
                              DesignAnimatedNavTile(
                                selected: activeIndex == 0,
                                icon: Icons.play_circle_outline,
                                title: '播放器设置',
                                subtitle: '硬解与倍速',
                                onTap: () => setState(() => activeIndex = 0),
                              ),
                              DesignAnimatedNavTile(
                                selected: activeIndex == 1,
                                icon: Icons.subtitles_outlined,
                                title: '弹幕设置',
                                onTap: () => setState(() => activeIndex = 1),
                              ),
                              const Padding(
                                padding: EdgeInsets.all(8),
                                child: Text('外观与实验'),
                              ),
                              DesignAnimatedNavTile(
                                selected: activeIndex == 2,
                                icon: Icons.palette_outlined,
                                title: '外观设置',
                                onTap: () => setState(() => activeIndex = 2),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ),
            ),
          );
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 80));

          final slidingFind = find.descendant(
            of: find.byType(DesignSlidingNavContainer),
            matching: find.byType(TweenAnimationBuilder<Rect?>),
          );
          final paintFind = find.descendant(
            of: slidingFind,
            matching: find.byType(CustomPaint),
          );
          expect(slidingFind, findsOneWidget);
          expect(paintFind, findsOneWidget);
          final firstTop =
              tester.widget<TweenAnimationBuilder<Rect?>>(slidingFind)
                  .tween
                  .end!
                  .top;

          await tester.tap(find.text('外观设置'));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 80));
          expect(activeIndex, 2);

          final thirdTop =
              tester.widget<TweenAnimationBuilder<Rect?>>(slidingFind)
                  .tween
                  .end!
                  .top;
          expect(thirdTop, greaterThan(firstTop));

          await tester.pump(const Duration(milliseconds: 280));
          expect(tester.takeException(), isNull);
        }
      },
    );

    testWidgets(
      'DesignTabBar slides AnimatedPositioned plate when switching tabs across Material, Fluent, and Miuix',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(360, 780));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        for (final style in UiDesignStyle.values) {
          await tester.pumpWidget(
            MaterialApp(
              key: ValueKey('tabbar_${style.name}'),
              theme: _themedFor(style),
              home: DefaultTabController(
                length: 4,
                child: Scaffold(
                  body: Builder(
                    builder: (context) => DesignTabBar(
                      controller: DefaultTabController.of(context),
                      labels: const ['全部', '投稿', '收藏', '追番'],
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 80));

          final tabPos = find.descendant(
            of: find.byType(DesignTabBar),
            matching: find.byType(AnimatedPositioned),
          );
          expect(tabPos, findsWidgets);
          final startLeft =
              tester.widget<AnimatedPositioned>(tabPos.first).left ?? 0;

          await tester.tap(find.text('追番'));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 280));

          final endLeft =
              tester.widget<AnimatedPositioned>(tabPos.first).left ?? 0;
          expect(endLeft, greaterThan(startLeft));
          expect(tester.takeException(), isNull);
        }
      },
    );
  });

  group('Multi-style prompt dialogs, toasts, loading & warning cards', () {
    testWidgets(
      'DesignAlertDialog, CustomToast, LoadingWidget, and NotifyWarning render cleanly across styles and viewports',
      (tester) async {
        for (final viewportSize in const [Size(1000, 720), Size(360, 780)]) {
          await tester.binding.setSurfaceSize(viewportSize);
          addTearDown(() => tester.binding.setSurfaceSize(null));

          for (final style in UiDesignStyle.values) {
            await tester.pumpWidget(
              MaterialApp(
                key: ValueKey('prompt_${style.name}_${viewportSize.width}'),
                theme: _themedFor(style),
                home: Scaffold(
                  body: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        DesignAlertDialog(
                          titleIconRole: AppIconRole.systemUpdate,
                          title: const Text('发现新版本'),
                          badge: const Text('预览版'),
                          content: const Text('已修复图标与弹窗动效适配。'),
                          actions: [
                            TextButton(
                              onPressed: () {},
                              child: const Text('取消'),
                            ),
                            FilledButton.tonal(
                              onPressed: () {},
                              child: const Text('确定'),
                            ),
                          ],
                        ),
                        const CustomToast('已切换至新风格'),
                        const LoadingWidget('正在加载数据'),
                        const NotifyWarning('网络连接受限'),
                      ],
                    ),
                  ),
                ),
              ),
            );
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 220));

            expect(find.text('发现新版本'), findsOneWidget);
            expect(find.text('已切换至新风格'), findsOneWidget);
            expect(find.text('正在加载数据'), findsOneWidget);
            expect(find.text('网络连接受限'), findsOneWidget);
            expect(tester.takeException(), isNull);
          }
        }
      },
    );
  });

  group('Full AppThemeIcons & ThemeUtils multi-style coverage', () {
    test('every AppIconRole provides valid Material and Cupertino icons', () {
      for (final role in AppIconRole.values) {
        final matNormal = AppThemeIcons.materialFor(role, selected: false);
        final matSelected = AppThemeIcons.materialFor(role, selected: true);
        final cupNormal = AppThemeIcons.cupertinoFor(role, selected: false);
        final cupSelected = AppThemeIcons.cupertinoFor(role, selected: true);
        expect(matNormal.codePoint, isNonZero, reason: '${role.name} mat');
        expect(matSelected.codePoint, isNonZero, reason: '${role.name} matSel');
        expect(cupNormal.codePoint, isNonZero, reason: '${role.name} cup');
        expect(cupSelected.codePoint, isNonZero, reason: '${role.name} cupSel');
      }
    });

    testWidgets(
      'every AppIconRole renders in DesignThemeIcon under Material, Miuix, and Fluent',
      (tester) async {
        for (final style in UiDesignStyle.values) {
          await tester.pumpWidget(
            MaterialApp(
              key: ValueKey('all_roles_${style.name}'),
              theme: _themedFor(style),
              home: Scaffold(
                body: SingleChildScrollView(
                  child: Wrap(
                    spacing: 4,
                    runSpacing: 4,
                    children: [
                      for (final role in AppIconRole.values)
                        DesignThemeIcon(
                          role: role,
                          selected: role.index.isOdd,
                          size: 18,
                        ),
                    ],
                  ),
                ),
              ),
            ),
          );
          await tester.pump();
          if (style == UiDesignStyle.fluent) {
            expect(find.byType(Icon), findsOneWidget);
            expect(find.byIcon(FontAwesomeIcons.b), findsOneWidget);
            expect(
              find.byType(CustomPaint),
              findsAtLeastNWidgets(AppIconRole.values.length - 1),
            );
          }
          expect(tester.takeException(), isNull);
        }
      },
    );

    test(
      'ThemeUtils.getThemeData customizes slider, checkbox, radio, fab, and switch themes per style',
      () async {
        final lightScheme = ColorScheme.fromSeed(
          seedColor: const Color(0xFF0078D4),
          brightness: Brightness.light,
        );
        final darkScheme = ColorScheme.fromSeed(
          seedColor: const Color(0xFF0078D4),
          brightness: Brightness.dark,
        );

        await AppDesign.setStyle(UiDesignStyle.material);
        final mat = ThemeUtils.getThemeData(
          colorScheme: lightScheme,
          isDynamic: false,
          isDark: false,
        );
        expect(mat.sliderTheme.trackHeight, isNull);
        expect(mat.checkboxTheme.shape, isNull);
        expect(mat.radioTheme.splashRadius, isNull);
        expect(mat.floatingActionButtonTheme.shape, isNull);
        expect(
          mat.switchTheme.thumbIcon?.resolve({WidgetState.selected})?.icon,
          Icons.done,
        );

        await AppDesign.setStyle(UiDesignStyle.miuix);
        final miuix = ThemeUtils.getThemeData(
          colorScheme: lightScheme,
          isDynamic: false,
          isDark: false,
        );
        expect(miuix.sliderTheme.trackHeight, 5.5);
        expect(miuix.sliderTheme.thumbColor, Colors.white);
        expect(miuix.checkboxTheme.shape, isA<RoundedSuperellipseBorder>());
        expect(miuix.checkboxTheme.splashRadius, 0);
        expect(miuix.radioTheme.splashRadius, 0);
        expect(
          miuix.floatingActionButtonTheme.shape,
          isA<RoundedSuperellipseBorder>(),
        );
        expect(miuix.floatingActionButtonTheme.elevation, 0);
        expect(miuix.switchTheme.thumbColor?.resolve(const {}), Colors.white);
        expect(
          miuix.bottomSheetTheme.shape,
          isA<RoundedSuperellipseBorder>(),
        );

        await AppDesign.setStyle(UiDesignStyle.fluent);
        final fluentLight = ThemeUtils.getThemeData(
          colorScheme: lightScheme,
          isDynamic: false,
          isDark: false,
        );
        final fluentDark = ThemeUtils.getThemeData(
          colorScheme: darkScheme,
          isDynamic: false,
          isDark: true,
        );
        expect(fluentLight.sliderTheme.trackHeight, 4.0);
        expect(
          fluentLight.sliderTheme.thumbColor,
          fluentLight.colorScheme.primary,
        );
        expect(fluentLight.checkboxTheme.shape, isA<RoundedRectangleBorder>());
        expect(fluentLight.checkboxTheme.splashRadius, 14);
        expect(fluentLight.radioTheme.splashRadius, 14);
        expect(
          fluentLight.floatingActionButtonTheme.shape,
          isA<RoundedRectangleBorder>(),
        );
        expect(fluentLight.floatingActionButtonTheme.elevation, 2);
        expect(fluentLight.switchTheme.thumbIcon, isNull);
        expect(
          fluentDark.chipTheme.side?.color,
          fluentDark.extension<AppDesignTokens>()!.hairlineColor,
        );

        await AppDesign.setStyle(UiDesignStyle.material);
      },
    );
  });

  group('Design controls, popup menus, cards, FABs & bottom sheets', () {
    testWidgets(
      'DesignSurfaceCard, DesignSwitchListTile, DesignActionChip, and DesignFab work across styles and viewports',
      (tester) async {
        for (final viewportSize in const [Size(360, 780), Size(1000, 720)]) {
          await tester.binding.setSurfaceSize(viewportSize);
          addTearDown(() => tester.binding.setSurfaceSize(null));

          for (final style in UiDesignStyle.values) {
            bool switchVal = false;
            int cardTaps = 0;
            int chipTaps = 0;
            int fabTaps = 0;
            int extFabTaps = 0;

            await tester.pumpWidget(
              MaterialApp(
                key: ValueKey('ctrl_${style.name}_${viewportSize.width}'),
                theme: _themedFor(style),
                home: Scaffold(
                  body: StatefulBuilder(
                    builder: (context, setState) {
                      return ListView(
                        padding: const EdgeInsets.all(12),
                        children: [
                          DesignSurfaceCard(
                            padding: const EdgeInsets.all(12),
                            onTap: () => setState(() => cardTaps++),
                            child: const Text('卡片容器'),
                          ),
                          const SizedBox(height: 8),
                          DesignSwitchListTile(
                            secondary: const Icon(Icons.notifications_outlined),
                            title: const Text('后台持续运行'),
                            subtitle: const Text('挂起下载/上传任务'),
                            value: switchVal,
                            onChanged: (v) => setState(() => switchVal = v),
                          ),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              DesignActionChip(
                                avatar: const Icon(Icons.tune_outlined),
                                label: const Text('重置筛选'),
                                onPressed: () => setState(() => chipTaps++),
                              ),
                              DesignFab(
                                heroTag: 'ext_${style.name}_${viewportSize.width}',
                                onPressed: () => setState(() => extFabTaps++),
                                label: const Text('发布投稿'),
                                child: const Icon(Icons.add),
                              ),
                            ],
                          ),
                        ],
                      );
                    },
                  ),
                  floatingActionButton: DesignFab(
                    heroTag: 'mini_${style.name}_${viewportSize.width}',
                    tooltip: '刷新列表',
                    onPressed: () => fabTaps++,
                    child: const Icon(Icons.refresh),
                  ),
                ),
              ),
            );
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 120));

            await tester.tap(find.text('卡片容器'));
            await tester.pump();
            expect(cardTaps, 1);

            await tester.tap(find.text('后台持续运行'));
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 220));
            expect(switchVal, isTrue);

            await tester.tap(find.text('重置筛选'));
            await tester.pump();
            expect(chipTaps, 1);

            await tester.tap(find.text('发布投稿'));
            await tester.pump();
            expect(extFabTaps, 1);

            await tester.tap(find.byTooltip('刷新列表'));
            await tester.pump();
            expect(fabTaps, 1);
            expect(tester.takeException(), isNull);
          }
        }
      },
    );

    testWidgets(
      'DesignPopupMenuButton opens adapted menu and invokes selection across styles',
      (tester) async {
        for (final style in UiDesignStyle.values) {
          String? picked;
          await tester.pumpWidget(
            MaterialApp(
              key: ValueKey('popup_${style.name}'),
              theme: _themedFor(style),
              home: Scaffold(
                appBar: AppBar(
                  title: const Text('菜单测试'),
                  actions: [
                    DesignPopupMenuButton<String>(
                      tooltip: '更多操作',
                      icon: const Icon(Icons.more_vert),
                      onSelected: (v) => picked = v,
                      itemBuilder: (_) => const [
                        PopupMenuItem(value: 'share', child: Text('分享')),
                        PopupMenuItem(value: 'report', child: Text('举报')),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          );
          await tester.pump();

          await tester.tap(find.byType(DesignPopupMenuButton<String>));
          await tester.pumpAndSettle();
          expect(find.text('分享'), findsOneWidget);

          await tester.tap(find.text('分享'));
          await tester.pumpAndSettle();
          expect(picked, 'share');
          expect(tester.takeException(), isNull);
        }
      },
    );

    testWidgets(
      'showDesignBottomSheet & DesignBottomSheet work across styles and viewports',
      (tester) async {
        for (final viewportSize in const [Size(360, 780), Size(1000, 720)]) {
          await tester.binding.setSurfaceSize(viewportSize);
          addTearDown(() => tester.binding.setSurfaceSize(null));

          for (final style in UiDesignStyle.values) {
            await tester.pumpWidget(
              MaterialApp(
                key: ValueKey('sheet_${style.name}_${viewportSize.width}'),
                theme: _themedFor(style),
                home: Scaffold(
                  body: Builder(
                    builder: (ctx) => Center(
                      child: FilledButton(
                        onPressed: () {
                          showDesignBottomSheet<void>(
                            context: ctx,
                            isScrollControlled: true,
                            title: const Text('筛选面板'),
                            builder: (_) => const Padding(
                              padding: EdgeInsets.all(16),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  ListTile(title: Text('按时间排序')),
                                  ListTile(title: Text('按热度排序')),
                                ],
                              ),
                            ),
                          );
                        },
                        child: const Text('打开面板'),
                      ),
                    ),
                  ),
                ),
              ),
            );
            await tester.pump();

            await tester.tap(find.text('打开面板'));
            await tester.pumpAndSettle();
            expect(find.byType(DesignBottomSheet), findsOneWidget);
            expect(find.text('筛选面板'), findsOneWidget);
            expect(find.text('按时间排序'), findsOneWidget);

            if (style == UiDesignStyle.fluent) {
              expect(find.byTooltip('关闭'), findsOneWidget);
              await tester.tap(find.byTooltip('关闭'));
            } else {
              await tester.tapAt(const Offset(10, 10));
            }
            await tester.pumpAndSettle();
            expect(find.byType(DesignBottomSheet), findsNothing);
            expect(tester.takeException(), isNull);
          }
        }
      },
    );
  });

  group('Migrated dialogs multi-style smoke tests', () {
    testWidgets(
      'SelectDialog, MultiSelectDialog, and DualSliderDialog render and update across styles',
      (tester) async {
        for (final viewportSize in const [Size(360, 780), Size(1000, 720)]) {
          await tester.binding.setSurfaceSize(viewportSize);
          addTearDown(() => tester.binding.setSurfaceSize(null));

          for (final style in UiDesignStyle.values) {
            int? selectedRadio;
            Set<int>? selectedMulti;

            await tester.pumpWidget(
              MaterialApp(
                key: ValueKey('migrated_${style.name}_${viewportSize.width}'),
                theme: _themedFor(style),
                home: Scaffold(
                  body: Builder(
                    builder: (ctx) => Column(
                      children: [
                        TextButton(
                          onPressed: () async {
                            selectedRadio = await showDesignDialog<int>(
                              context: ctx,
                              builder: (_) => const SelectDialog<int>(
                                title: '画质选择',
                                value: 1,
                                values: [(1, '1080P 高清'), (2, '720P 流畅')],
                              ),
                            );
                          },
                          child: const Text('单选弹窗'),
                        ),
                        TextButton(
                          onPressed: () async {
                            selectedMulti = await showDesignDialog<Set<int>>(
                              context: ctx,
                              builder: (_) => const MultiSelectDialog<int>(
                                title: '屏蔽规则',
                                initValues: [1],
                                values: {1: '顶部弹幕', 2: '底部弹幕'},
                              ),
                            );
                          },
                          child: const Text('多选弹窗'),
                        ),
                        TextButton(
                          onPressed: () {
                            showDesignDialog<void>(
                              context: ctx,
                              builder: (_) => const DualSliderDialog(
                                title: Text('缩放调节'),
                                description1: Text('字体比例'),
                                description2: Text('行高比例'),
                                value1: 1.0,
                                value2: 1.2,
                                min: 0.5,
                                max: 2.0,
                              ),
                            );
                          },
                          child: const Text('双滑块弹窗'),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
            await tester.pump();

            await tester.tap(find.text('单选弹窗'));
            await tester.pumpAndSettle();
            expect(find.byType(DesignAlertDialog), findsOneWidget);
            await tester.tap(find.text('720P 流畅'));
            await tester.pumpAndSettle();
            expect(selectedRadio, 2);

            await tester.tap(find.text('多选弹窗'));
            await tester.pumpAndSettle();
            await tester.tap(find.text('底部弹幕'));
            await tester.pump();
            await tester.tap(find.text('确定'));
            await tester.pumpAndSettle();
            expect(selectedMulti, {1, 2});

            await tester.tap(find.text('双滑块弹窗'));
            await tester.pumpAndSettle();
            expect(find.byType(Slider), findsNWidgets(2));
            await tester.tap(find.text('取消'));
            await tester.pumpAndSettle();

            expect(tester.takeException(), isNull);
          }
        }
      },
    );

    testWidgets(
      'Fluent selected vs unselected glyphs render distinct pixel output',
      (tester) async {
        Future<Uint8List> captureGlyph(AppIconRole role, bool selected) async {
          final key = GlobalKey();
          await tester.pumpWidget(
            MaterialApp(
              theme: _themedFor(UiDesignStyle.fluent),
              home: Scaffold(
                body: Center(
                  child: RepaintBoundary(
                    key: key,
                    child: Container(
                      color: Colors.white,
                      padding: const EdgeInsets.all(4),
                      child: DesignThemeIcon(
                        role: role,
                        selected: selected,
                        size: 28,
                        color: Colors.black,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pump();
          final boundary =
              key.currentContext!.findRenderObject() as RenderRepaintBoundary;
          final bytes = await tester.runAsync(() async {
            final img = await boundary.toImage(pixelRatio: 1.0);
            final data = await img.toByteData(
              format: ui.ImageByteFormat.rawRgba,
            );
            img.dispose();
            return data!.buffer.asUint8List();
          });
          return bytes!;
        }

        for (final role in const [
          AppIconRole.thumbUp,
          AppIconRole.heart,
          AppIconRole.robot,
          AppIconRole.danmaku,
          AppIconRole.danmakuOff,
          AppIconRole.notificationsOff,
          AppIconRole.bookmark,
          AppIconRole.visibilityOff,
          AppIconRole.incognitoOff,
        ]) {
          final offBytes = await captureGlyph(role, false);
          final onBytes = await captureGlyph(role, true);
          expect(onBytes, isNot(equals(offBytes)), reason: '$role selected state should differ');
        }
      },
    );

    testWidgets(
      'LoadingWidget, NotifyWarning, SmartDialog sync, and Bouncing overscroll work across styles',
      (tester) async {
        await GStorage.setting.put(SettingBoxKey.motionEnabled, true);
        await GStorage.setting.put(
          SettingBoxKey.uiDesignStyle,
          UiDesignStyle.miuix.index,
        );
        AppMotion.syncSmartDialogConfig();
        expect(SmartDialog.config.custom.useAnimation, isTrue);
        expect(AppMotion.preferBouncingScroll, isTrue);

        await tester.pumpWidget(
          MaterialApp(
            theme: _themedFor(UiDesignStyle.miuix),
            scrollBehavior: const CustomScrollBehavior(),
            home: Scaffold(
              body: Builder(
                builder: (ctx) {
                  final physics = ScrollConfiguration.of(ctx).getScrollPhysics(ctx);
                  expect(physics, isA<BouncingScrollPhysics>());
                  return const Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      LoadingWidget('加载中'),
                      NotifyWarning('测试提醒'),
                    ],
                  );
                },
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 50));
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.text('加载中'), findsOneWidget);
        expect(find.text('测试提醒'), findsOneWidget);

        await GStorage.setting.put(SettingBoxKey.motionEnabled, false);
        AppMotion.syncSmartDialogConfig();
        expect(SmartDialog.config.custom.useAnimation, isFalse);
        expect(SmartDialog.config.toast.animationTime, Duration.zero);

        await GStorage.setting.put(SettingBoxKey.motionEnabled, true);
        await GStorage.setting.put(
          SettingBoxKey.uiDesignStyle,
          UiDesignStyle.material.index,
        );
        AppMotion.syncSmartDialogConfig();
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'DesignTabBar tap transition and DesignInteractive Fluent press scale work cleanly',
      (tester) async {
        await GStorage.setting.put(SettingBoxKey.motionEnabled, true);
        await GStorage.setting.put(
          SettingBoxKey.motionMicroInteraction,
          true,
        );

        await tester.pumpWidget(
          MaterialApp(
            theme: _themedFor(UiDesignStyle.fluent),
            home: DefaultTabController(
              length: 3,
              child: Scaffold(
                body: Column(
                  children: [
                    const DesignTabBar(
                      tabs: [
                        Tab(text: '推荐'),
                        Tab(text: '热门'),
                        Tab(text: '动态'),
                      ],
                    ),
                    DesignInteractive(
                      enablePressScale: true,
                      onTap: () {},
                      child: const Padding(
                        padding: EdgeInsets.all(12),
                        child: Text('Fluent按压回弹'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        expect(
          find.descendant(
            of: find.byType(DesignInteractive),
            matching: find.byType(AnimatedScale),
          ),
          findsOneWidget,
        );

        await tester.tap(find.text('动态'));
        await tester.pump(const Duration(milliseconds: 60));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );
  });
}
