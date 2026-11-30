import 'dart:typed_data';

import 'package:PiliPlus/models/common/nav_bar_config.dart';
import 'package:PiliPlus/models_new/pgc/pgc_info_model/result.dart';
import 'package:PiliPlus/models_new/video/video_detail/data.dart';
import 'package:PiliPlus/pages/main/controller.dart';
import 'package:PiliPlus/pages/mine/controller.dart';
import 'package:PiliPlus/pages/video/controller.dart';
import 'package:PiliPlus/pages/video/introduction/pgc/controller.dart';
import 'package:PiliPlus/pages/video/introduction/pgc/view.dart';
import 'package:PiliPlus/pages/video/introduction/pgc/widgets/intro_detail.dart';
import 'package:PiliPlus/pages/video/introduction/ugc/controller.dart';
import 'package:PiliPlus/pages/video/introduction/ugc/view.dart';
import 'package:PiliPlus/plugin/pl_player/controller.dart';
import 'package:PiliPlus/services/account_service.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hive_ce/hive.dart';
import 'package:material_ui/material_ui.dart';

const _tag = 'intro-runtime';

class _Player extends Fake implements PlPlayerController {
  @override
  bool get enableSponsorBlock => false;
  @override
  bool get horizontalSeasonPanel => false;
}

class _Video extends GetxController implements VideoDetailController {
  @override
  final plPlayerController = _Player();
  @override
  final videoLabel = ''.obs;
  @override
  String bvid = 'BV1xx411c7mD';
  @override
  int aid = 1;
  @override
  bool isFileSource = false;
  int downloads = 0;
  @override
  Future<void> onDownload(BuildContext context) async {
    downloads++;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Ugc extends UgcIntroController {
  @override
  Future<void> queryVideoIntro() async {}
}

class _Pgc extends PgcIntroController {
  _Pgc(PgcInfoModel item) {
    pgcItem = item;
    heroTag = _tag;
    isPgc = true;
    hasLater = false.obs;
  }
  // The fixture supplies an already loaded season without a native player.
  @override
  // ignore: must_call_super
  void onInit() {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    GStorage.setting = await Hive.openBox('setting', bytes: Uint8List(0));
    GStorage.video = await Hive.openBox('video', bytes: Uint8List(0));
    GStorage.userInfo = await Hive.openBox('userInfo', bytes: Uint8List(0));
    MineController.anonymity = false.obs;
    await GStorage.setting.putAll({
      SettingBoxKey.enableOnlineTotal: false,
      SettingBoxKey.expandIntroPanelH: false,
    });
  });
  tearDown(() {
    Get.reset();
    Get.routing.args = null;
  });
  tearDownAll(Hive.close);

  test('navigation restores mixed legacy values in order and ignores stale selections', () async {
    Get.put(AccountService());
    final main = MainController();
    await GStorage.setting.put(SettingBoxKey.navBarSort, [
      2,
      'old',
      0,
      2,
      100,
      -1,
    ]);
    main.setNavBarConfig();
    expect(main.navigationBars, [
      NavigationBarType.mine,
      NavigationBarType.home,
    ]);
    final selected = main.selectedIndex.value;
    main
      ..setIndex(-1)
      ..setIndex(2);
    expect(main.selectedIndex.value, selected);
    await GStorage.setting.put(SettingBoxKey.navBarSort, 'obsolete');
    main.setNavBarConfig();
    expect(main.navigationBars, NavigationBarType.values);
  });

  testWidgets(
    'UGC stays interactive after partial details arrive and PC layout changes',
    (tester) async {
      final video = _Video();
      Get.put<VideoDetailController>(video, tag: _tag);
      Get.routing.args = {'heroTag': _tag};
      final intro = Get.put<UgcIntroController>(_Ugc(), tag: _tag);
      Future<void> render(Size size) async {
        await tester.binding.setSurfaceSize(size);
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: CustomScrollView(
                slivers: [
                  UgcIntroPanel(
                    heroTag: _tag,
                    showAiBottomSheet: () {},
                    showEpisodes: ({required type, episodeType}) {},
                    onShowMemberPage: (_) {},
                    isPortrait: size.height > size.width,
                    isHorizontal: size.width > size.height,
                  ),
                ],
              ),
            ),
          ),
        );
      }

      addTearDown(() => tester.binding.setSurfaceSize(null));
      await render(const Size(1280, 720));
      for (final fields in [
        <String, dynamic>{},
        {
          'stat': {'like': 4},
        },
      ]) {
        intro.videoDetail.value = VideoDetailData.fromJson({
          'bvid': video.bvid,
          'title': '回归视频',
          ...fields,
        });
        await tester.pump();
        expect(tester.takeException(), isNull);
        expect(find.text('缓存'), findsOneWidget);
        await tester.tap(find.text('缓存'));
      }
      expect(video.downloads, 2);
      await render(const Size(520, 800));
      expect(find.text('缓存'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      video.isFileSource = true;
      await render(const Size(1280, 720));
      expect(find.text('缓存'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'PGC with missing metadata opens details and exposes one download action',
    (tester) async {
      final video = _Video();
      Get.put<VideoDetailController>(video, tag: _tag);
      final item = PgcInfoModel.fromJson({
        'season_title': '测试番剧',
        'rating': <String, dynamic>{},
        'areas': [<String, dynamic>{}],
      });
      Get.put<PgcIntroController>(_Pgc(item), tag: _tag);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => CustomScrollView(
                slivers: [
                  PgcIntroPage(
                    heroTag: _tag,
                    maxWidth: 1000,
                    isPortrait: false,
                    showEpisodes: ({required type, episodeType}) {},
                    showIntroDetail: (item, tags) => showModalBottomSheet<void>(
                      context: context,
                      builder: (_) =>
                          PgcIntroPanel(item: item, enableSlide: false),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      expect(find.text('缓存'), findsOneWidget);
      await tester.tap(find.text('缓存'));
      expect(video.downloads, 1);
      await tester.tap(find.text('测试番剧'));
      await tester.pumpAndSettle();
      expect(find.text('详情'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
