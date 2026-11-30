import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:PiliPlus/ai_agent/runtime/agent_runtime.dart';
import 'package:PiliPlus/common/widgets/loading_widget/http_error.dart';
import 'package:PiliPlus/grpc/bilibili/main/community/reply/v1.pb.dart';
import 'package:PiliPlus/grpc/bilibili/pagination.pb.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/models/common/rank_type.dart';
import 'package:PiliPlus/models/common/reply/reply_sort_type.dart';
import 'package:PiliPlus/models/home/rcmd/result.dart';
import 'package:PiliPlus/models_new/creator/creator_models.dart';
import 'package:PiliPlus/models_new/msg/msg_at/content.dart';
import 'package:PiliPlus/models_new/msg/msg_reply/content.dart';
import 'package:PiliPlus/models_new/story/story_models.dart';
import 'package:PiliPlus/models_new/video/video_detail/data.dart';
import 'package:PiliPlus/models_new/video/video_detail/stat.dart';
import 'package:PiliPlus/pages/ai_agent/view.dart';
import 'package:PiliPlus/pages/story/controller.dart';
import 'package:PiliPlus/pages/story/view.dart';
import 'package:PiliPlus/pages/story/widgets/story_reply_sheet.dart';
import 'package:PiliPlus/services/msg_notice_service.dart';
import 'package:PiliPlus/services/upload/upos_upload_service.dart';
import 'package:PiliPlus/utils/partition_utils.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:fixnum/fixnum.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hive_ce/hive.dart';

class _StubStoryReplyController extends StoryReplyController {
  _StubStoryReplyController({
    required super.aid,
    super.bvid,
    super.ownerMid,
    super.onCountSynced,
    super.autoLoad = false,
    this.stubHandler,
  });

  int fetchCalls = 0;
  Future<LoadingState<MainListReply>> Function(int aid, int callIndex)?
      stubHandler;

  @override
  Future<LoadingState<MainListReply>> customGetData() async {
    fetchCalls++;
    if (stubHandler != null) {
      return stubHandler!(oid, fetchCalls);
    }
    return Success(
      MainListReply(
        cursor: CursorReply(isEnd: false, next: Int64(fetchCalls + 1)),
        paginationReply: FeedPaginationReply(nextOffset: 'cur_$fetchCalls'),
        subjectControl: SubjectControl(count: Int64(25)),
        replies: [
          ReplyInfo(
            id: Int64(9000 + fetchCalls),
            oid: Int64(oid),
            type: Int64(1),
            mid: Int64(10001),
            like: Int64(42),
            ctime: Int64(1700000000),
            count: Int64(2),
            content: Content(message: '这是一条测试评论 #$fetchCalls (00:15 精彩片段)'),
            member: Member(
              mid: Int64(10001),
              name: '测试评论用户',
              level: Int64(5),
            ),
          ),
        ],
      ),
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    GStorage.setting = await Hive.openBox('setting', bytes: Uint8List(0));
    GStorage.video = await Hive.openBox('video', bytes: Uint8List(0));
    GStorage.localCache = await Hive.openBox('localCache', bytes: Uint8List(0));
    GStorage.historyWord = await Hive.openBox('historyWord', bytes: Uint8List(0));
  });

  tearDownAll(() async {
    await Hive.close();
  });

  group('Feature A: Video Partition display & RankType mapping', () {
    test('parses tid and tname on VideoDetailData & RcmdVideoItemAppModel', () {
      final detail = VideoDetailData.fromJson({
        'aid': 10086,
        'bvid': 'BV1xx411c7mD',
        'title': '测试分区视频',
        'tid': 231,
        'tname': '计算机技术',
        'duration': 320,
      });
      expect(detail.tid, 231);
      expect(detail.tname, '计算机技术');

      final rcmd = RcmdVideoItemAppModel.fromJson({
        'param': '2001',
        'player_args': {'aid': 2001, 'cid': 3001, 'duration': 90},
        'title': '推荐页视频卡片',
        'args': {
          'tid': 36,
          'tname': '知识',
          'up_id': 99,
          'up_name': 'UP测试',
        },
      });
      expect(rcmd.tid, 36);
      expect(rcmd.tname, '知识');
    });

    test('maps common tids and names to RankType accurately', () {
      expect(PartitionUtils.resolveRankType(tid: 231), RankType.tech);
      expect(PartitionUtils.resolveRankType(tid: 201), RankType.knowledge);
      expect(PartitionUtils.resolveRankType(tid: 171), RankType.game);
      expect(PartitionUtils.resolveRankType(tname: '鬼畜'), RankType.kichiku);
      expect(PartitionUtils.resolveRankType(tname: '动物圈'), RankType.animal);
    });

    testWidgets('VideoPartitionChip renders tag name and tid cleanly', (
      tester,
    ) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: Center(
              child: VideoPartitionChip(tname: '科技科普', tid: 231),
            ),
          ),
        ),
      );
      expect(find.text('科技科普'), findsOneWidget);
      expect(find.text('#231'), findsOneWidget);
    });
  });

  group('Feature B: Creator Center & Detailed Analytics models', () {
    test('parses APK CreatorIndexData stringified sections & audits', () {
      final data = CreatorIndexData.fromJson({
        'up_type': 1,
        'modules': [
          {
            'type': 2,
            'title': '数据中心与近期稿件',
            'more_title': '更多数据',
            'url': 'https://member.bilibili.com/york/data-center',
            'data': jsonEncode({
              'stat': {
                'data': [
                  {'type': 1, 'title': '新增播放', 'last_num': 12500, 'thirty_num': 98000},
                  {'type': 2, 'title': '净增粉丝', 'last_num': 320, 'thirty_num': 1420},
                ],
              },
              'archive': {
                'audits': [
                  {
                    'Archive': {
                      'aid': 556677,
                      'bvid': 'BV1abc123456',
                      'title': '最新测试稿件',
                      'tid': 231,
                      'state': 0,
                      'state_desc': '已通过',
                    },
                    'stat': {
                      'view': 8800,
                      'like': 640,
                      'coin': 190,
                      'favorite': 410,
                      'reply': 75,
                    },
                  },
                ],
              },
            }),
          },
        ],
      });

      expect(data.upType, 1);
      expect(data.stats.length, 2);
      expect(data.stats.first.title, '新增播放');
      expect(data.stats.first.lastNum, 12500);
      expect(data.latestArchive, isNotNull);
      expect(data.latestArchive!.aid, 556677);
      expect(data.latestArchive!.stat.like, 640);
    });

    test('computes VideoDetailedAnalytics conversion rates accurately', () {
      final detail = VideoDetailData(
        aid: 999,
        bvid: 'BV1Test99999',
        title: '高互动视频',
        tid: 188,
        tname: '数码',
        duration: 120,
        stat: VideoStat.fromJson({
          'view': 10000,
          'like': 500,
          'coin': 200,
          'favorite': 300,
          'share': 50,
          'reply': 50,
          'danmaku': 240,
        }),
      );

      final analytics = VideoDetailedAnalytics.fromVideoDetail(detail);
      expect(analytics.likeRate, closeTo(5.0, 0.001));
      expect(analytics.coinRate, closeTo(2.0, 0.001));
      expect(analytics.favRate, closeTo(3.0, 0.001));
      expect(analytics.engagementRate, closeTo(11.0, 0.001));
      expect(analytics.danmakuPerMinute, closeTo(120.0, 0.001));
      expect(analytics.coinToLikeRatio, closeTo(40.0, 0.001));
    });
  });

  group('Feature C: UPOS Video Upload helpers & Archive models', () {
    test('normalizes // endpoints and extracts filename stem like official APK', () {
      expect(
        UposUploadService.buildUploadUrl(
          '//upos-sz-upcdnbda2.bilivideo.com',
          'upos://ugcupos/n261126abc123.mp4',
        ),
        'https://upos-sz-upcdnbda2.bilivideo.com/ugcupos/n261126abc123.mp4',
      );
      expect(
        UposUploadService.extractArchiveFilename('upos://ugcupos/n261126abc123.mp4'),
        'n261126abc123',
      );
    });

    test('parses ArchivePreData & ArchiveViewDetail for publish/edit', () {
      final pre = ArchivePreData.fromJson({
        'typelist': [
          {
            'id': 36,
            'name': '知识',
            'children': [
              {'id': 201, 'name': '科学科普', 'desc': '科普'},
            ],
          },
        ],
      });
      expect(pre.typeList.length, 1);
      expect(pre.typeList.first.children.first.id, 201);

      final view = ArchiveViewDetail.fromJson({
        'archive': {
          'aid': 8899,
          'bvid': 'BV1edit8899',
          'tid': 201,
          'title': '旧标题',
          'tag': 'AI,科普,效率',
        },
        'videos': [
          {'cid': 11, 'filename': 'n11', 'title': 'P1', 'index': 1},
        ],
      });
      expect(view.aid, 8899);
      expect(view.tags, ['AI', '科普', '效率']);
      expect(view.videos.first.filename, 'n11');
    });
  });

  group('Feature D: Story Short Video Feed & Notice Enhancement', () {
    test('parses StoryFeedData and filters playable items cleanly', () {
      final feed = StoryFeedData.fromJson({
        'page': {'has_more': true, 'offset': 'cursor_9'},
        'items': [
          {
            'bvid': 'BV1story0001',
            'title': '竖屏精彩剪辑',
            'duration': 45,
            'goto': 'vertical_av',
            'player_args': {'aid': 7001, 'cid': 7002, 'rid': 231, 'tname': '科技'},
            'owner': {'mid': 123, 'name': 'UP1'},
            'stat': {'view': 5000, 'like': 400},
            'req_user': {'like': 1},
          },
          {
            'title': '非视频广告卡片',
            'goto': 'ad_web',
          },
        ],
      });

      expect(feed.hasMore, isTrue);
      expect(feed.offset, 'cursor_9');
      expect(feed.items.length, 1);
      expect(feed.items.first.aid, 7001);
      expect(feed.items.first.isLiked, isTrue);
      expect(feed.items.first.tname, '科技');
    });

    test('parses MsgReplyContent & MsgAtContent ids + NoticeDeltaEvent routing', () {
      final reply = MsgReplyContent.fromJson({
        'subject_id': 111,
        'root_id': 222,
        'target_id': 333,
        'source_id': 444,
        'business_id': 1,
        'source_content': '写得真好！',
      });
      expect(reply.rootId, 222);
      expect(reply.targetId, 333);
      expect(reply.sourceId, 444);

      final at = MsgAtContent.fromJson({
        'subject_id': 555,
        'root_id': 666,
        'source_id': 777,
        'source_content': '@你快来看',
      });
      expect(at.sourceId, 777);

      final delta = NoticeDeltaEvent(
        replyDelta: 3,
        atDelta: 1,
        snapshot: NoticeSnapshot(reply: 5, at: 2, timestamp: DateTime.now()),
      );
      expect(delta.hasAny, isTrue);
      expect(delta.primaryRoute(), '/replyMe');
      expect(delta.buildSummary(), contains('回复 +3'));
      expect(delta.buildSummary(), contains('@我 +1'));
    });

    test('reads new Pref settings safely', () async {
      await GStorage.setting.put(SettingBoxKey.noticePollIntervalSec, 5);
      expect(Pref.noticePollIntervalSec, 20); // clamped >= 20
      expect(Pref.showCardPartitionBadge, isTrue);
      expect(Pref.storyAutoPlayNext, isFalse);
    });

    test('PartitionCatalog resolves V2 partitions, learns runtime entries, and predicts matches', () {
      expect(PartitionCatalog.resolveDisplayName(tid: 2025), '人工智能');
      expect(PartitionCatalog.resolveFullPath(tid: 2025), '人工智能');
      expect(PartitionCatalog.resolveDisplayName(tid: 2014), '知识');
      expect(PartitionCatalog.resolveDisplayName(tid: 231), '计算机技术');
      expect(PartitionCatalog.resolveFullPath(tid: 231), '科技 · 计算机技术');

      PartitionCatalog.learn(tid: 999888, tname: '实时测试分区', parentName: '实验专区');
      expect(PartitionCatalog.resolveDisplayName(tid: 999888), '实时测试分区');
      expect(PartitionCatalog.resolveFullPath(tid: 999888), '实验专区 · 实时测试分区');

      final suggestions = PartitionCatalog.predictPartitions(
        title: 'Python 人工智能大模型 AI 实战教程',
        tags: const ['大模型', '编程'],
      );
      expect(suggestions, isNotEmpty);
      expect(
        suggestions.any((s) => s.tid == 231),
        isTrue,
      );
    });

    test('VideoDetailData and VideoDetailedAnalytics preserve tid_v2 and nowRank/hisRank', () {
      final detail = VideoDetailData.fromJson({
        'bvid': 'BV1xx411c7mD',
        'aid': 12345,
        'tid': 188,
        'tid_v2': 2014,
        'tname': '',
        'tname_v2': '人工智能',
        'title': 'AI 实战',
        'duration': 320,
        'stat': {
          'view': 5000,
          'like': 400,
          'coin': 120,
          'favorite': 260,
          'share': 45,
          'reply': 30,
          'danmaku': 80,
          'now_rank': 3,
          'his_rank': 12,
        },
      });
      expect(detail.resolvedTid, 2014);
      expect(detail.resolvedTname, '人工智能');
      final analytics = VideoDetailedAnalytics.fromVideoDetail(detail);
      expect(analytics.nowRank, 3);
      expect(analytics.hisRank, 12);
      expect(analytics.tid, 2014);
      expect(analytics.tname, '人工智能');
    });
  });

  group('Widget Smoke: AiAgentPage Console mounts all 4 tabs cleanly', () {
    testWidgets('renders AiAgentPage and switches tabs without errors', (
      tester,
    ) async {
      Get.testMode = true;
      Get.put(AiAgentController(), permanent: true);

      await tester.pumpWidget(
        MaterialApp(
          builder: FlutterSmartDialog.init(),
          home: const AiAgentPage(),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('AI 智能体'), findsOneWidget);
      expect(find.text('智能对话台'), findsOneWidget);
      expect(find.text('渠道与多备用'), findsOneWidget);

      await tester.tap(find.text('渠道与多备用'));
      await tester.pumpAndSettle();
      expect(find.text('容灾降级流水线 (Failover Pipeline)'), findsOneWidget);

      await tester.tap(find.text('自主接管 · 心跳 · 并发'));
      await tester.pumpAndSettle();
      expect(find.text('开启 B 站账号完整自主接管模式'), findsOneWidget);

      await tester.tap(find.text('Skills · MCP · 记忆'));
      await tester.runAsync(() async {
        final ctr = Get.find<AiAgentController>();
        await ctr.skillRegistry.reload();
        ctr.skillsVersion.value++;
      });
      await tester.pumpAndSettle();
      expect(find.text('Agent Skills (5)'), findsOneWidget);
      expect(find.textContaining('bilibili-autonomous-persona'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('MCP 外部服务 (0)'),
        160,
        scrollable: find.byType(Scrollable).last,
      );
      expect(find.text('MCP 外部服务 (0)'), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    });
  });

  group('Feature G: Story PC Drawer & Comment Freeze-Prevention', () {
    tearDown(() {
      Get.reset();
    });

    test('StoryController manages PC drawer, volume, seek, queue & reply count',
        () async {
      Get.testMode = true;
      final items = <StoryItem>[
        StoryItem(
          aid: 101,
          cid: 201,
          bvid: 'BV1xx411c7mD',
          title: '竖屏测试1',
          ownerMid: 1001,
          ownerName: '测试UP1',
          width: 720,
          height: 1280,
          reply: 12,
        ),
        StoryItem(
          aid: 102,
          cid: 202,
          bvid: 'BV1yy411c8nE',
          title: '横屏测试2',
          ownerMid: 1002,
          ownerName: '测试UP2',
          width: 1920,
          height: 1080,
          reply: 34,
        ),
      ];
      final ctr = StoryController(initialItems: items, enablePlayer: false);
      Get.put(ctr);
      addTearDown(() => Get.delete<StoryController>(force: true));

      expect(ctr.isRightDrawerOpen.value, isFalse);
      ctr.toggleRightDrawer(0);
      expect(ctr.isRightDrawerOpen.value, isTrue);
      expect(ctr.rightDrawerTab.value, 0);

      ctr.toggleRightDrawer(1);
      expect(ctr.isRightDrawerOpen.value, isTrue);
      expect(ctr.rightDrawerTab.value, 1);

      ctr.toggleRightDrawer(1);
      expect(ctr.isRightDrawerOpen.value, isFalse);

      ctr.toggleRightDrawer();
      expect(ctr.isRightDrawerOpen.value, isTrue);

      await ctr.setVolumeLevel(0.35);
      expect(ctr.volumeLevel.value, closeTo(0.35, 1e-6));
      expect(ctr.isMuted.value, isFalse);

      await ctr.setVolumeLevel(0.0);
      expect(ctr.volumeLevel.value, 0.0);
      expect(ctr.isMuted.value, isTrue);

      ctr.duration.value = const Duration(seconds: 120);
      ctr.seekTo(const Duration(seconds: 45));
      expect(ctr.position.value, const Duration(seconds: 45));
      ctr.seekTo(const Duration(seconds: 999));
      expect(ctr.position.value, const Duration(seconds: 120));

      ctr.jumpToIndex(1);
      expect(ctr.currentIndex.value, 1);
      expect(ctr.activeAid.value, 102);

      ctr.updateReplyCount(102, 99);
      expect(ctr.items[1].reply, 99);
    });

    test('StoryReplyController guards concurrent loads, switches subject & sorts',
        () async {
      Get.testMode = true;
      var syncedCount = -1;
      Completer<LoadingState<MainListReply>>? pendingLoad;
      final replyCtr = _StubStoryReplyController(
        aid: 101,
        bvid: 'BV1xx411c7mD',
        ownerMid: 5001,
        onCountSynced: (v) => syncedCount = v,
        autoLoad: false,
        stubHandler: (aid, callIndex) async {
          if (pendingLoad != null) {
            return pendingLoad.future;
          }
          return Success(
            MainListReply(
              cursor: CursorReply(isEnd: false, next: Int64(callIndex + 1)),
              paginationReply: FeedPaginationReply(nextOffset: 'cur_$callIndex'),
              subjectControl: SubjectControl(count: Int64(25 + callIndex)),
              replies: [
                ReplyInfo(
                  id: Int64(8000 + callIndex),
                  oid: Int64(aid),
                  type: Int64(1),
                  mid: Int64(10001),
                  content: Content(message: '评论 #$callIndex'),
                  member: Member(
                    mid: Int64(10001),
                    name: '评论用户',
                    level: Int64(4),
                  ),
                ),
              ],
            ),
          );
        },
      );
      Get.put(replyCtr, tag: 'story_reply_unit');
      addTearDown(() => Get.delete<_StubStoryReplyController>(tag: 'story_reply_unit', force: true));

      await replyCtr.queryData();
      expect(replyCtr.fetchCalls, 1);
      expect(replyCtr.loadingState.value, isA<Success<List<ReplyInfo>?>>());
      expect(syncedCount, 26);

      // Concurrent onLoadMore calls must be guarded by isLoading without loops
      pendingLoad = Completer<LoadingState<MainListReply>>();
      final f1 = replyCtr.onLoadMore();
      final f2 = replyCtr.onLoadMore();
      final f3 = replyCtr.onLoadMore();
      expect(replyCtr.isLoading, isTrue);
      expect(replyCtr.fetchCalls, 2);
      pendingLoad.complete(
        Success(
          MainListReply(
            cursor: CursorReply(isEnd: true, next: Int64(0)),
            replies: [
              ReplyInfo(
                id: Int64(8002),
                oid: Int64(101),
                type: Int64(1),
                mid: Int64(10002),
                content: Content(message: '第二页评论'),
                member: Member(mid: Int64(10002), name: '二楼', level: Int64(3)),
              ),
            ],
          ),
        ),
      );
      pendingLoad = null;
      await Future.wait([f1, f2, f3]);
      expect(replyCtr.fetchCalls, 2);
      expect(replyCtr.isLoading, isFalse);
      expect(replyCtr.isEnd, isTrue);

      // Sort flip hot <-> time
      final beforeSort = replyCtr.sortType.value;
      replyCtr.queryBySort();
      await Future<void>.delayed(Duration.zero);
      if (beforeSort == ReplySortType.hot) {
        expect(replyCtr.sortType.value, ReplySortType.time);
      } else if (beforeSort == ReplySortType.time) {
        expect(replyCtr.sortType.value, ReplySortType.hot);
      }

      // Subject switch resets cursors & loads new aid
      await replyCtr.switchSubject(aid: 202, bvid: 'BV2zz', ownerMid: 8888);
      expect(replyCtr.oid, 202);
      expect(replyCtr.sourceId, 'BV2zz');
      expect(replyCtr.activeSubReplyRoot.value, isNull);

      // Safe headless openRichComposer when Navigator key has no state
      expect(() => replyCtr.openRichComposer(null), returnsNormally);
    });

    testWidgets(
      'StoryReplyPanel renders error, empty, and populated states without freeze',
      (tester) async {
        Get.testMode = true;
        var modeToReturn = 0; // 0: error, 1: empty, 2: populated
        final replyCtr = _StubStoryReplyController(
          aid: 505,
          bvid: 'BV1xx411c7mD',
          ownerMid: 77,
          autoLoad: false,
          stubHandler: (aid, callIndex) async {
            if (modeToReturn == 0) {
              return const Error('测试网络超时');
            }
            if (modeToReturn == 1) {
              return Success(
                MainListReply(
                  cursor: CursorReply(isEnd: true, next: Int64(0)),
                  replies: const [],
                ),
              );
            }
            return Success(
              MainListReply(
                cursor: CursorReply(isEnd: false, next: Int64(2)),
                paginationReply: FeedPaginationReply(nextOffset: 'cur_panel_2'),
                subjectControl: SubjectControl(count: Int64(18)),
                replies: [
                  ReplyInfo(
                    id: Int64(9501),
                    oid: Int64(aid),
                    type: Int64(1),
                    mid: Int64(10086),
                    like: Int64(66),
                    ctime: Int64(1700000100),
                    count: Int64(3),
                    content: Content(message: '评论渲染正常，00:12 跳转测试'),
                    member: Member(
                      mid: Int64(10086),
                      name: '视觉检查用户',
                      level: Int64(5),
                    ),
                  ),
                ],
              ),
            );
          },
        );
        Get.put<StoryReplyController>(replyCtr, tag: 'story_panel_widget');
        addTearDown(
          () => Get.delete<StoryReplyController>(
            tag: 'story_panel_widget',
            force: true,
          ),
        );

        await tester.pumpWidget(
          GetMaterialApp(
            builder: FlutterSmartDialog.init(),
            home: Scaffold(
              body: Center(
                child: SizedBox(
                  width: 396,
                  height: 680,
                  child: StoryReplyPanel(
                    controller: replyCtr,
                    heroTag: 'story_panel_widget',
                    isSidePanel: true,
                    onClose: () {},
                  ),
                ),
              ),
            ),
          ),
        );

        // 1. Error state
        await replyCtr.queryData();
        await tester.pumpAndSettle();
        expect(find.byType(HttpError), findsOneWidget);
        expect(tester.takeException(), isNull);

        // 2. Empty state
        modeToReturn = 1;
        await replyCtr.onRefresh();
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        // 3. Populated state (Verify ReplyItemGrpc & non-freezing scroll list)
        modeToReturn = 2;
        await replyCtr.onRefresh();
        await tester.pumpAndSettle();
        expect(find.textContaining('视觉检查用户'), findsOneWidget);
        expect(find.text('加载更多评论'), findsOneWidget);
        expect(tester.takeException(), isNull);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
      },
    );

    testWidgets(
      'StoryPage adapts 16:9 landscape framing on PC & toggles right drawer cleanly',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);
        Get.testMode = true;

        final ctr = StoryController(
          enablePlayer: false,
          initialItems: <StoryItem>[
            StoryItem(
              aid: 301,
              cid: 401,
              bvid: 'BV1aa411c7mD',
              title: 'PC 宽屏横版自适应测试',
              tname: '知识',
              tid: 36,
              ownerMid: 8801,
              ownerName: '科技创作者',
              width: 1920,
              height: 1080,
              duration: 180,
              like: 1200,
              reply: 88,
            ),
            StoryItem(
              aid: 302,
              cid: 402,
              bvid: 'BV1bb411c7mD',
              title: 'PC 竖版短视频测试',
              tname: '生活',
              tid: 160,
              ownerMid: 8802,
              ownerName: '生活记录者',
              width: 720,
              height: 1280,
              duration: 45,
              like: 640,
              reply: 19,
            ),
          ],
        );
        Get.put<StoryController>(ctr);
        addTearDown(() => Get.delete<StoryController>(force: true));

        await tester.pumpWidget(
          GetMaterialApp(
            theme: ThemeData.dark(useMaterial3: true),
            builder: FlutterSmartDialog.init(),
            home: StoryPage(controller: ctr),
          ),
        );
        await tester.pump(const Duration(milliseconds: 250));
        await tester.pump(const Duration(milliseconds: 250));

        expect(find.text('PC 宽屏横版自适应测试'), findsOneWidget);
        expect(find.text('切回传统页面'), findsOneWidget);
        expect(tester.takeException(), isNull);

        // Open comment drawer on wide PC without modal block or freeze
        final scaffoldEl = tester.element(find.byType(Scaffold).first);
        expect(MediaQuery.sizeOf(scaffoldEl).width, greaterThanOrEqualTo(900));
        ctr.openComments(scaffoldEl, 0);
        expect(ctr.isRightDrawerOpen.value, isTrue);
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pump(const Duration(milliseconds: 300));
        expect(ctr.isRightDrawerOpen.value, isTrue);
        expect(ctr.rightDrawerTab.value, 0);
        expect(tester.takeException(), isNull);

        // Switch to second (9:16 portrait) item while drawer stays synced
        ctr.jumpToIndex(1);
        await tester.pump(const Duration(milliseconds: 350));
        await tester.pump(const Duration(milliseconds: 250));
        expect(ctr.currentIndex.value, 1);
        expect(tester.takeException(), isNull);

        await tester.pump(const Duration(seconds: 3));
        await tester.pump(const Duration(seconds: 3));
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
      },
    );
  });
}
