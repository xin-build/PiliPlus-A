import 'dart:convert';
import 'dart:typed_data';

import 'package:PiliPlus/models/common/setting_type.dart';
import 'package:PiliPlus/models/dynamics/result.dart';
import 'package:PiliPlus/models_new/pgc/pgc_timeline/episode.dart';
import 'package:PiliPlus/models_new/pgc/pgc_timeline/result.dart';
import 'package:PiliPlus/models_new/video/video_play_info/subtitle.dart';
import 'package:PiliPlus/pages/setting/models/dyn_settings.dart';
import 'package:PiliPlus/pages/setting/models/extra_settings.dart';
import 'package:PiliPlus/pages/setting/models/model.dart';
import 'package:PiliPlus/pages/setting/models/play_settings.dart';
import 'package:PiliPlus/pages/setting/models/style_settings.dart';
import 'package:PiliPlus/pages/setting/widgets/switch_item.dart';
import 'package:PiliPlus/pages/video/controller.dart';
import 'package:PiliPlus/services/shutdown_timer_service.dart';
import 'package:PiliPlus/utils/num_utils.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:PiliPlus/utils/subtitle_utils.dart';
import 'package:PiliPlus/utils/zh_converter.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    GStorage.setting = await Hive.openBox('setting', bytes: Uint8List(0));
    GStorage.video = await Hive.openBox('video', bytes: Uint8List(0));
  });

  setUp(() async {
    await GStorage.setting.clear();
    await GStorage.video.clear();
    NumUtils.useExactFormat = false;
    DynamicsDataModel.filterDynBlocked = false;
    DynamicsDataModel.filterDynReservation = false;
    DynamicsDataModel.antiGoodsDyn = false;
    shutdownTimerService.resetSleepReminderSession();
  });

  tearDownAll(() async {
    await Hive.close();
  });

  group('Storage keys & preferences', () {
    test('new APK feature prefs expose expected defaults and clamping', () async {
      expect(Pref.pgcTimelineNightMode, isFalse);
      expect(Pref.exactNumberFormat, isFalse);
      expect(Pref.autoLikeVideo, isFalse);
      expect(Pref.filterDynBlocked, isFalse);
      expect(Pref.filterDynReservation, isFalse);
      expect(Pref.liveDoubleTapPause, isFalse);
      expect(Pref.autoConvertSubtitleT2S, isFalse);
      expect(Pref.enableSleepReminder, isFalse);
      expect(Pref.sleepReminderStart, 23 * 60);
      expect(Pref.sleepReminderEnd, 7 * 60);

      await GStorage.setting.put(SettingBoxKey.sleepReminderStart, -10);
      await GStorage.setting.put(SettingBoxKey.sleepReminderEnd, 2000);
      expect(Pref.sleepReminderStart, 0);
      expect(Pref.sleepReminderEnd, 1439);
    });

    test('new setting items are registered cleanly without key collisions', () {
      const settingTypes = [
        SettingType.privacySetting,
        SettingType.recommendSetting,
        SettingType.videoSetting,
        SettingType.playSetting,
        SettingType.dmSetting,
        SettingType.replySetting,
        SettingType.dynSetting,
        SettingType.styleSetting,
        SettingType.experimentalSetting,
        SettingType.extraSetting,
      ];
      final allKeys = <String>[];
      for (final type in settingTypes) {
        for (final item in type.settings) {
          final key = switch (item) {
            SwitchModel(:final setKey) => setKey,
            SplitModel(:final switchModel) => switchModel.setKey,
            _ => null,
          };
          if (key != null) {
            expect(allKeys, isNot(contains(key)), reason: 'Duplicate key: $key');
            allKeys.add(key);
          }
        }
      }

      expect(
        extraSettings.any((e) => e.effectiveTitle == '追番时间表修仙模式'),
        isTrue,
      );
      expect(
        styleSettings.any((e) => e.effectiveTitle == '数量精确展示'),
        isTrue,
      );
      expect(
        dynSettings.any((e) => e.effectiveTitle == '屏蔽无权查看/充电专属动态'),
        isTrue,
      );
      expect(
        dynSettings.any((e) => e.effectiveTitle == '屏蔽直播预约/抽奖推广动态'),
        isTrue,
      );
      expect(
        playSettings.any((e) => e.effectiveTitle == '进入视频自动点赞'),
        isTrue,
      );
      expect(
        playSettings.any((e) => e.effectiveTitle == '直播间双击暂停/播放'),
        isTrue,
      );
      expect(
        playSettings.any((e) => e.effectiveTitle == '睡眠提醒'),
        isTrue,
      );
      expect(
        playSettings.any((e) => e.effectiveTitle == '繁体字幕自动繁转简'),
        isTrue,
      );
    });
  });

  group('Feature 1: PGC timeline night mode (修仙模式)', () {
    test('shifts 00:00-05:59 episodes to previous day as 24:xx-29:xx', () {
      final day0 = TimelineResult(
        date: '11-26',
        dateTs: 1000,
        episodes: [
          Episode(episodeId: 1, title: 'Day0 early', pubTime: '00:15'),
          Episode(episodeId: 2, title: 'Day0 prime', pubTime: '22:00'),
        ],
      );
      final day1 = TimelineResult(
        date: '11-27',
        dateTs: 2000,
        episodes: [
          Episode(episodeId: 3, title: 'Midnight ep', pubTime: '00:00'),
          Episode(episodeId: 4, title: 'Late ep', pubTime: '01:30'),
          Episode(episodeId: 5, title: 'Dawn ep', pubTime: '05:59'),
          Episode(episodeId: 6, title: 'Morning ep', pubTime: '06:00'),
          Episode(episodeId: 7, title: 'Noon ep', pubTime: '12:00'),
        ],
      );

      final result = TimelineResult.applyNightMode([day0, day1]);

      // Day 0 keeps its own episodes and receives 00:00-05:59 from Day 1
      expect(
        result[0].episodes!.map((e) => (e.episodeId, e.pubTime)).toList(),
        [
          (1, '00:15'),
          (2, '22:00'),
          (3, '24:00'),
          (4, '25:30'),
          (5, '29:59'),
        ],
      );

      // Day 1 retains >= 06:00 episodes only
      expect(
        result[1].episodes!.map((e) => (e.episodeId, e.pubTime)).toList(),
        [
          (6, '06:00'),
          (7, '12:00'),
        ],
      );

      // Original model objects remain unmutated
      expect(day0.episodes!.length, 2);
      expect(day1.episodes!.length, 5);
      expect(day1.episodes![1].pubTime, '01:30');
    });
  });

  group('Feature 2: Sleep reminder window', () {
    test('handles cross-midnight, same-day, equal bounds, and formatting', () {
      expect(ShutdownTimerService.formatMinutesOfDay(-5), '00:00');
      expect(ShutdownTimerService.formatMinutesOfDay(7 * 60 + 5), '07:05');
      expect(ShutdownTimerService.formatMinutesOfDay(9999), '23:59');

      // Cross-midnight 23:00 -> 07:00
      expect(
        ShutdownTimerService.isInSleepWindow(
          DateTime(2026, 11, 26, 22, 59),
          startMinutes: 23 * 60,
          endMinutes: 7 * 60,
        ),
        isFalse,
      );
      expect(
        ShutdownTimerService.isInSleepWindow(
          DateTime(2026, 11, 26, 23, 0),
          startMinutes: 23 * 60,
          endMinutes: 7 * 60,
        ),
        isTrue,
      );
      expect(
        ShutdownTimerService.isInSleepWindow(
          DateTime(2026, 11, 27, 2, 15),
          startMinutes: 23 * 60,
          endMinutes: 7 * 60,
        ),
        isTrue,
      );
      expect(
        ShutdownTimerService.isInSleepWindow(
          DateTime(2026, 11, 27, 7, 0),
          startMinutes: 23 * 60,
          endMinutes: 7 * 60,
        ),
        isFalse,
      );

      // Same-day 13:00 -> 14:30
      expect(
        ShutdownTimerService.isInSleepWindow(
          DateTime(2026, 11, 26, 13, 30),
          startMinutes: 13 * 60,
          endMinutes: 14 * 60 + 30,
        ),
        isTrue,
      );
      expect(
        ShutdownTimerService.isInSleepWindow(
          DateTime(2026, 11, 26, 15, 0),
          startMinutes: 13 * 60,
          endMinutes: 14 * 60 + 30,
        ),
        isFalse,
      );
    });

    test('deduplicates reminders per active sleep window and resets cleanly', () {
      var remindCount = 0;

      // Disabled -> never triggers
      expect(
        shutdownTimerService.checkSleepReminder(
          enabled: false,
          now: DateTime(2026, 11, 26, 23, 30),
          startMinutes: 23 * 60,
          endMinutes: 7 * 60,
          onRemind: () => remindCount++,
        ),
        isFalse,
      );
      expect(remindCount, 0);

      // First trigger at 23:30 on Nov 26
      expect(
        shutdownTimerService.checkSleepReminder(
          enabled: true,
          now: DateTime(2026, 11, 26, 23, 30),
          startMinutes: 23 * 60,
          endMinutes: 7 * 60,
          onRemind: () => remindCount++,
        ),
        isTrue,
      );
      expect(remindCount, 1);

      // Same overnight window at 01:15 on Nov 27 -> suppressed
      expect(
        shutdownTimerService.checkSleepReminder(
          enabled: true,
          now: DateTime(2026, 11, 27, 1, 15),
          startMinutes: 23 * 60,
          endMinutes: 7 * 60,
          onRemind: () => remindCount++,
        ),
        isFalse,
      );
      expect(remindCount, 1);

      // Resetting session allows reminding again in same window
      shutdownTimerService.resetSleepReminderSession();
      expect(
        shutdownTimerService.checkSleepReminder(
          enabled: true,
          now: DateTime(2026, 11, 27, 1, 20),
          startMinutes: 23 * 60,
          endMinutes: 7 * 60,
          onRemind: () => remindCount++,
        ),
        isTrue,
      );
      expect(remindCount, 2);

      // Next night's window (Nov 27 23:10) triggers as new window
      expect(
        shutdownTimerService.checkSleepReminder(
          enabled: true,
          now: DateTime(2026, 11, 27, 23, 10),
          startMinutes: 23 * 60,
          endMinutes: 7 * 60,
          onRemind: () => remindCount++,
        ),
        isTrue,
      );
      expect(remindCount, 3);
    });
  });

  group('Feature 3: Exact number formatting', () {
    test('switches between compact 万/亿 and exact numbers', () {
      expect(NumUtils.numFormat(null), '0');
      expect(NumUtils.numFormat('--'), '--');
      expect(NumUtils.numFormat(12345, exact: false), '1.2万');
      expect(NumUtils.numFormat(12345, exact: true), '12345');
      expect(NumUtils.numFormat('123456789', exact: true), '123456789');

      NumUtils.useExactFormat = true;
      expect(NumUtils.numFormat(98765), '98765');

      NumUtils.useExactFormat = false;
      expect(NumUtils.numFormat(98765), '9.9万');
    });
  });

  group('Feature 4: Advanced dynamics filters', () {
    DynamicItemModel makeDynItem({
      bool noPrivilege = false,
      bool hasModuleBlocked = false,
      String? majorType,
      String? additionalType,
      Map<String, dynamic>? origJson,
    }) {
      final modules = <String, dynamic>{
        if (hasModuleBlocked)
          'module_blocked': {'title': '无权查看', 'blocked_type': 1},
        'module_dynamic': {
          if (majorType != null)
            'major': {
              'type': majorType,
              if (majorType == 'MAJOR_TYPE_BLOCKED')
                'blocked': {'title': '已锁定'},
              if (majorType == 'MAJOR_TYPE_UPOWER_COMMON')
                'upower_common': {'title': '充电专属'},
            },
          if (additionalType != null)
            'additional': {
              'type': additionalType,
              if (additionalType == 'ADDITIONAL_TYPE_RESERVE')
                'reserve': {'title': '直播预约'},
              if (additionalType == 'ADDITIONAL_TYPE_UPOWER_LOTTERY')
                'upower_lottery': {'title': '充电抽奖'},
            },
        },
      };
      return DynamicItemModel.fromJson({
        'id_str': '10001',
        'type': 'DYNAMIC_TYPE_WORD',
        if (noPrivilege)
          'basic': {
            'only_fans_property': {'has_privilege': false},
          },
        'modules': modules,
        'orig': ?origJson,
      });
    }

    test('filters blocked, upower, reservation, and forwarded items', () {
      final normalItem = makeDynItem(majorType: 'MAJOR_TYPE_ARCHIVE');
      final noPrivItem = makeDynItem(noPrivilege: true);
      final moduleBlockedItem = makeDynItem(hasModuleBlocked: true);
      final majorBlockedItem = makeDynItem(majorType: 'MAJOR_TYPE_BLOCKED');
      final upowerCommonItem = makeDynItem(majorType: 'MAJOR_TYPE_UPOWER_COMMON');
      final reserveItem = makeDynItem(additionalType: 'ADDITIONAL_TYPE_RESERVE');
      final lotteryItem =
          makeDynItem(additionalType: 'ADDITIONAL_TYPE_UPOWER_LOTTERY');
      final forwardedBlocked = makeDynItem(
        origJson: {
          'id_str': '999',
          'modules': {
            'module_blocked': {'title': '充电专属'},
          },
        },
      );

      expect(
        DynamicsDataModel.shouldFilterItem(
          normalItem,
          filterBlocked: true,
          filterReservation: true,
        ),
        isFalse,
      );
      expect(
        DynamicsDataModel.shouldFilterItem(noPrivItem, filterBlocked: true),
        isTrue,
      );
      expect(
        DynamicsDataModel.shouldFilterItem(
          moduleBlockedItem,
          filterBlocked: true,
        ),
        isTrue,
      );
      expect(
        DynamicsDataModel.shouldFilterItem(
          majorBlockedItem,
          filterBlocked: true,
        ),
        isTrue,
      );
      expect(
        DynamicsDataModel.shouldFilterItem(
          upowerCommonItem,
          filterBlocked: true,
        ),
        isTrue,
      );
      expect(
        DynamicsDataModel.shouldFilterItem(
          forwardedBlocked,
          filterBlocked: true,
        ),
        isTrue,
      );
      expect(
        DynamicsDataModel.shouldFilterItem(
          reserveItem,
          filterReservation: true,
        ),
        isTrue,
      );
      expect(
        DynamicsDataModel.shouldFilterItem(
          lotteryItem,
          filterReservation: true,
        ),
        isTrue,
      );
    });

    test('DynamicsDataModel.fromJson sets loadNext when all items filtered', () {
      DynamicsDataModel.filterDynBlocked = true;
      DynamicsDataModel.filterDynReservation = true;

      final model = DynamicsDataModel.fromJson({
        'has_more': true,
        'offset': 'cursor_2',
        'items': [
          {
            'id_str': '1',
            'modules': {
              'module_blocked': {'title': 'locked'},
            },
          },
          {
            'id_str': '2',
            'modules': {
              'module_dynamic': {
                'additional': {
                  'type': 'ADDITIONAL_TYPE_RESERVE',
                  'reserve': {'title': 'live'},
                },
              },
            },
          },
        ],
      });

      expect(model.items, isEmpty);
      expect(model.loadNext, isTrue);
    });
  });

  group('Feature 5: Traditional to Simplified subtitle pipeline', () {
    test('ZhConverter converts common Traditional text and subtitle terms', () {
      expect(ZhConverter.tradToSimp(''), '');
      expect(
        ZhConverter.tradToSimp('後臺螢幕與預設網路軟體資訊影片'),
        '后台屏幕与默认网络软件信息视频',
      );
      expect(ZhConverter.tradToSimp('Hello 简体 123'), 'Hello 简体 123');
    });

    test('SubtitleUtils converts VTT, SRT, and JSON bytes to Simplified', () {
      final body = [
        {'from': 1.0, 'to': 3.5, 'content': '歡迎來到後臺螢幕設定'},
      ];

      final vtt = SubtitleUtils.json2VttSimp(body);
      expect(vtt, contains('WEBVTT'));
      expect(vtt, contains('欢迎来到后台屏幕设'));

      final srt = SubtitleUtils.json2SrtSimp(body);
      expect(srt, contains('1\n00:00:01,000 --> 00:00:03,500'));
      expect(srt, contains('欢迎来到后台屏幕设'));

      final rawBytes = Uint8List.fromList(
        utf8.encode(jsonEncode({'body': body})),
      );
      final converted = SubtitleUtils.convertJsonBytesToSimp(rawBytes);
      final decoded = jsonDecode(utf8.decode(converted)) as Map<String, dynamic>;
      final content = (decoded['body'] as List).first['content'] as String;
      expect(content, contains('欢迎来到后台屏幕'));

      // Invalid bytes fallback safely
      final garbage = Uint8List.fromList([0xFF, 0xFE, 0x00]);
      expect(SubtitleUtils.convertJsonBytesToSimp(garbage), garbage);
    });

    test('VideoDetailController.withT2SGenerated injects synthetic Simplified track cleanly', () {
      final tradOnly = [
        Subtitle(
          id: 100,
          lan: 'zh-Hant',
          lanDoc: '中文（繁体）',
          subtitleUrl: 'https://i0.hdslb.com/bfs/subtitle/trad.json',
          type: 0,
        ),
      ];

      // Disabled -> untouched
      expect(
        VideoDetailController.withT2SGenerated(tradOnly, enableT2S: false),
        same(tradOnly),
      );

      // Enabled -> inserts synthetic zh-Hans at index 0
      final injected =
          VideoDetailController.withT2SGenerated(tradOnly, enableT2S: true);
      expect(injected.length, 2);
      expect(injected.first.lan, 'zh-Hans');
      expect(injected.first.lanDoc, '简中（繁转简）');
      expect(injected.first.convertToSimp, isTrue);
      expect(injected.first.subtitleUrl, tradOnly.first.subtitleUrl);

      // Idempotent when called twice
      expect(
        VideoDetailController.withT2SGenerated(injected, enableT2S: true).length,
        2,
      );

      // Already has human zh-CN -> does not inject
      final hasSimp = [
        Subtitle(
          id: 200,
          lan: 'zh-CN',
          lanDoc: '中文（简体）',
          subtitleUrl: 'https://i0.hdslb.com/bfs/subtitle/simp.json',
          type: 0,
        ),
        ...tradOnly,
      ];
      expect(
        VideoDetailController.withT2SGenerated(hasSimp, enableT2S: true).length,
        2,
      );

      // Has AI zh + human zh-TW -> still injects human T2S track
      final aiSimpAndTrad = [
        Subtitle(
          id: 300,
          lan: 'ai-zh',
          lanDoc: '中文（自动生成）',
          subtitleUrl: 'https://i0.hdslb.com/bfs/subtitle/ai.json',
          type: 1,
          isAi: true,
        ),
        Subtitle(
          id: 301,
          lan: 'zh-TW',
          lanDoc: '中文（台湾）',
          subtitleUrl: 'https://i0.hdslb.com/bfs/subtitle/tw.json',
          type: 0,
        ),
      ];
      final resWithAi = VideoDetailController.withT2SGenerated(
        aiSimpAndTrad,
        enableT2S: true,
      );
      expect(resWithAi.length, 3);
      expect(resWithAi.first.convertToSimp, isTrue);
      expect(resWithAi.first.isAi, isFalse);
    });
  });

  group('Widget acceptance: Settings switches and Sleep Reminder dialog', () {
    SettingsModel findSetting(List<SettingsModel> list, String title) =>
        list.firstWhere((e) => e.effectiveTitle == title);

    testWidgets('toggling new switches updates Hive and runtime state', (
      tester,
    ) async {
      final items = [
        findSetting(extraSettings, '追番时间表修仙模式'),
        findSetting(styleSettings, '数量精确展示'),
        findSetting(dynSettings, '屏蔽无权查看/充电专属动态'),
        findSetting(dynSettings, '屏蔽直播预约/抽奖推广动态'),
        findSetting(playSettings, '进入视频自动点赞'),
        findSetting(playSettings, '直播间双击暂停/播放'),
        findSetting(playSettings, '繁体字幕自动繁转简'),
        findSetting(playSettings, '睡眠提醒'),
      ];

      await tester.pumpWidget(
        MaterialApp(
          builder: FlutterSmartDialog.init(),
          home: Scaffold(
            body: ListView(
              children: items.map((e) => e.widget).toList(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      Future<void> toggleRow(String title) async {
        final itemFinder = find.widgetWithText(SetSwitchItem, title);
        await tester.ensureVisible(itemFinder);
        final switchFinder = find.descendant(
          of: itemFinder,
          matching: find.byType(Switch),
        );
        await tester.tap(switchFinder.first);
        await tester.pumpAndSettle();
      }

      await toggleRow('数量精确展示');
      expect(Pref.exactNumberFormat, isTrue);
      expect(NumUtils.useExactFormat, isTrue);

      await toggleRow('屏蔽无权查看/充电专属动态');
      expect(Pref.filterDynBlocked, isTrue);
      expect(DynamicsDataModel.filterDynBlocked, isTrue);

      await toggleRow('屏蔽直播预约/抽奖推广动态');
      expect(Pref.filterDynReservation, isTrue);
      expect(DynamicsDataModel.filterDynReservation, isTrue);

      await toggleRow('进入视频自动点赞');
      expect(Pref.autoLikeVideo, isTrue);

      await toggleRow('直播间双击暂停/播放');
      expect(Pref.liveDoubleTapPause, isTrue);

      await toggleRow('繁体字幕自动繁转简');
      expect(Pref.autoConvertSubtitleT2S, isTrue);

      await toggleRow('追番时间表修仙模式');
      expect(Pref.pgcTimelineNightMode, isTrue);

      // Toggle Sleep Reminder split switch and open dialog
      await toggleRow('睡眠提醒');
      expect(Pref.enableSleepReminder, isTrue);
      expect(find.text('时段：23:00 - 07:00，期间播放视频将温和提醒休息'), findsOneWidget);

      await tester.ensureVisible(find.text('睡眠提醒'));
      await tester.tap(find.text('睡眠提醒'));
      await tester.pumpAndSettle();
      expect(find.text('睡眠提醒时段'), findsOneWidget);
      expect(find.text('23:00'), findsOneWidget);
      expect(find.text('07:00'), findsOneWidget);

      // Verify start time picker opens cleanly and dismisses without error
      await tester.tap(find.text('开始时间'));
      await tester.pumpAndSettle();
      expect(find.byType(TimePickerDialog), findsOneWidget);
      await tester.tap(
        find
            .descendant(
              of: find.byType(TimePickerDialog),
              matching: find.byType(TextButton),
            )
            .first,
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('确定'));
      await tester.pumpAndSettle();
      expect(find.text('睡眠提醒时段'), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    });
  });
}
