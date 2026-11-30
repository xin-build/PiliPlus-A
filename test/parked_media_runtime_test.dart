import 'dart:convert';
import 'dart:typed_data';

import 'package:PiliPlus/models/common/video/source_type.dart';
import 'package:PiliPlus/models/common/video/video_type.dart';
import 'package:PiliPlus/pages/video/view.dart';
import 'package:PiliPlus/router/app_pages.dart';
import 'package:PiliPlus/services/multitask_window_manager.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hive_ce/hive.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const key = 'multitask_parked_tasks_v1';
  const args = {
    'aid': 42,
    'cid': 0,
    'bvid': 'BV1xx411c7mD',
    'heroTag': 'original',
    'videoType': VideoType.ugc,
    'progress': 1000,
  };
  setUpAll(() async {
    GStorage.setting = await Hive.openBox('parked', bytes: Uint8List(0));
  });
  tearDown(Get.reset);
  tearDownAll(Hive.close);

  testWidgets(
    'restore ordinary videos and rooms after a restart and skip broken legacy records',
    (tester) async {
      final manager = MultitaskWindowManager();
      final video = manager.buildQuickRouteTask('/videoV', arguments: args);
      manager
        ..parkTask(video)
        ..parkTask(
          manager.buildQuickRouteTask(
            '/videoV',
            arguments: {...args, 'cid': 2},
          ),
        )
        ..parkTask(manager.buildQuickRouteTask('/liveRoom', arguments: 123))
        ..parkTask(
          manager.buildQuickRouteTask(
            '/videoV',
            arguments: {
              ...args,
              'cid': 3,
              'sourceType': SourceType.file,
              'entry': Object(),
            },
          ),
        );
      expect(manager.dockedTasks, hasLength(4));
      final saved = jsonDecode(GStorage.setting.get(key)) as List;
      expect(saved, hasLength(3));
      await GStorage.setting.put(
        key,
        jsonEncode([
          {'route': '/videoV', 'id': 'v1'},
          {'route': '/liveRoom', 'id': 'live'},
          {'route': '/favDetail', 'id': 'lost-args'},
          {'route': '/setting', 'id': 'settings'},
          {
            'route': '/videoV',
            'id': 'invalid',
            'version': 2,
            'payload': {'cid': 'bad'},
          },
          ...saved,
        ]),
      );
      final restarted = Get.put(MultitaskWindowManager());
      expect(restarted.dockedTasks.map((e) => e.route), [
        '/setting',
        '/liveRoom',
        '/videoV',
        '/videoV',
      ]);
      expect(restarted.dockedTasks[1].arguments, 123);
      final restored = restarted.dockedTasks.last;
      Map? received;
      Widget? page;
      final route = Routes.getPages.firstWhere((p) => p.name == '/videoV');
      await tester.pumpWidget(
        GetMaterialApp(
          home: const Scaffold(),
          getPages: [
            GetPage(
              name: '/videoV',
              page: () {
                received = Get.arguments as Map;
                page = route.page();
                return const Scaffold(body: Text('视频路由'));
              },
            ),
          ],
        ),
      );
      final navigation = restarted.restoreParkedTask(restored);
      await tester.pumpAndSettle();
      expect(page, isA<VideoDetailPageV>());
      expect(received?['heroTag'], isNot(anyOf('original', restored.id)));
      expect({...received!, 'heroTag': 'original'}, args);
      Get.back<void>();
      await tester.pumpAndSettle();
      await navigation;
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'actual media routes display an error and allow back navigation with missing arguments',
    (tester) async {
      await tester.pumpWidget(
        GetMaterialApp(
          home: const Scaffold(body: Text('起点')),
          getPages: [
            ...Routes.getPages.where(
              (p) => p.name == '/videoV' || p.name == '/liveRoom',
            ),
          ],
        ),
      );
      for (final (route, label, invalid) in [
        ('/videoV', '视频', null),
        ('/videoV', '视频', {...args, 'videoType': VideoType.pgc}),
        ('/liveRoom', '直播间', '123'),
      ]) {
        Get.toNamed<void>(route, arguments: invalid);
        await tester.pumpAndSettle();
        expect(find.text('$label信息已失效，请重新打开。'), findsOneWidget);
        await tester.pageBack();
        await tester.pumpAndSettle();
        expect(find.text('起点'), findsOneWidget);
        expect(tester.takeException(), isNull);
      }
    },
  );
}
