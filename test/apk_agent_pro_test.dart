import 'dart:io';

import 'package:PiliPlus/ai_agent/models/agent_models.dart';
import 'package:PiliPlus/ai_agent/prompts/agent_prompts.dart';
import 'package:PiliPlus/ai_agent/runtime/agent_runtime.dart';
import 'package:PiliPlus/ai_agent/tools/bili_agent_tools.dart';
import 'package:PiliPlus/common/widgets/share/bili_share_sheet.dart';
import 'package:PiliPlus/models/user/info.dart';
import 'package:PiliPlus/models_new/mall/mall_models.dart';
import 'package:PiliPlus/models_new/story/story_models.dart';
import 'package:PiliPlus/pages/ai_agent/view.dart';
import 'package:PiliPlus/pages/ai_agent/widgets/composer_autocomplete_overlay.dart';
import 'package:PiliPlus/pages/mall/view.dart';
import 'package:PiliPlus/pages/story/controller.dart';
import 'package:PiliPlus/pages/story/view.dart';
import 'package:PiliPlus/services/account_service.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/partition_utils.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hive_ce/hive.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pretty_qr_code/pretty_qr_code.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tempDir;

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('piliplus-pro-suite-');
    Hive.init(tempDir.path);
    GStorage.regAdapter();
    GStorage.userInfo = await Hive.openBox<UserInfoData>(
      'userInfo',
      bytes: Uint8List(0),
    );
    GStorage.setting = await Hive.openBox('setting', bytes: Uint8List(0));
    GStorage.video = await Hive.openBox('video', bytes: Uint8List(0));
    GStorage.localCache = await Hive.openBox('localCache', bytes: Uint8List(0));
    GStorage.historyWord = await Hive.openBox(
      'historyWord',
      bytes: Uint8List(0),
    );
    GStorage.watchProgress = await Hive.openBox<int>(
      'watchProgress',
      bytes: Uint8List(0),
    );
    await Hive.openBox<dynamic>('ai_agent', bytes: Uint8List(0));
    await Accounts.init();
  });

  tearDownAll(() async {
    debugPrint('[PRO TEST] tearDownAll -> hive close');
    try {
      await Hive.close().timeout(const Duration(seconds: 2), onTimeout: () {});
    } catch (_) {}
    if (tempDir.existsSync()) {
      try {
        tempDir.deleteSync(recursive: true);
      } catch (_) {}
    }
    debugPrint('[PRO TEST] tearDownAll done');
  });

  setUp(() async {
    Get.testMode = true;
    Get.reset();
    await GStorage.setting.clear();
    if (Hive.isBoxOpen('ai_agent')) {
      await Hive.box<dynamic>('ai_agent').clear();
    }
    Get.put(AccountService(), permanent: true);
  });

  tearDown(() {
    Get.reset();
  });

  group('Mall, TogetherWatch & Share Models + UI', () {
    test('MallGoodsItem, MallOrderItem & TogetherWatchRoomInfo parse APK JSON accurately', () {
      final good = MallGoodsItem.fromJson({
        'itemsId': 889900,
        'itemsName': '初音未来 15周年 景品手办',
        'itemsImg': '//i0.hdslb.com/bfs/mall/sample.jpg',
        'price': 12900,
        'shopVO': {'shopId': 42, 'name': '良笑官方小店'},
        'likeNum': 1520,
        'likeStatus': 1,
        'tags': ['定金预售', '包邮'],
      });
      expect(good.itemsId, 889900);
      expect(good.priceDesc, '129');
      expect(good.priceYuan, 129.0);
      expect(good.coverUrl, 'https://i0.hdslb.com/bfs/mall/sample.jpg');
      expect(good.shopId, 42);
      expect(good.shopName, '良笑官方小店');
      expect(good.isWished, isTrue);
      expect(good.tags, containsAll(['定金预售', '包邮']));

      final order = MallOrderItem.fromJson({
        'orderId': 776655,
        'statusName': '待发货',
        'payMoney': 25800,
        'merchantName': '哔哩哔哩会员购自营',
        'items': [
          {'name': '2233娘立牌', 'img': '//i0.hdslb.com/bfs/a.png'},
        ],
      });
      expect(order.orderId, 776655);
      expect(order.statusDesc, '待发货');
      expect(order.totalMoneyDesc, '¥258.00');
      expect(order.itemCount, 1);

      final room = TogetherWatchRoomInfo.fromJson({
        'room_info': {
          'room_id': 912345,
          'title': '孤独摇滚 全集一起看',
          'owner_name': '吉他英雄',
          'online_num': 38,
          'season_id': 43164,
          'episode_id': 742100,
        },
      });
      expect(room.roomId, 912345);
      expect(room.title, '孤独摇滚 全集一起看');
      expect(room.ownerName, '吉他英雄');
      expect(room.onlineCount, 38);
      expect(room.seasonId, 43164);
      expect(room.episodeId, 742100);
    });

    testWidgets('MallPage renders 5 tabs including Goods & TogetherWatch cleanly', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        GetMaterialApp(
          theme: ThemeData.dark(useMaterial3: true),
          builder: FlutterSmartDialog.init(),
          home: MallPage(
            injectedFeed: const [
              MallGoodsItem(
                itemsId: 101,
                name: '2233 周边手办测试款',
                priceDesc: '199',
                shopName: '自营官方小店',
                shopId: 10,
                tags: ['现货包邮'],
              ),
            ],
            injectedCart: const MallCartSummary(totalCount: 1, items: []),
            injectedOrders: const [
              MallOrderItem(
                orderId: 9001,
                title: '2233 限定卫衣',
                statusDesc: '已签收',
                totalMoneyDesc: '¥299.00',
              ),
            ],
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('会员购 · 小店与一起看'), findsOneWidget);
      expect(find.text('2233 周边手办测试款'), findsOneWidget);
      expect(find.text('一起看放映厅'), findsOneWidget);

      await tester.tap(find.text('一起看放映厅'));
      await tester.pumpAndSettle();
      expect(find.textContaining('输入放映室 Room ID'), findsOneWidget);
      expect(find.text('创建放映室并同步'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 100));
    });

    testWidgets('BiliShareSheet renders QR poster & live timestamp link switch', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1024, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        GetMaterialApp(
          theme: ThemeData.dark(useMaterial3: true),
          builder: FlutterSmartDialog.init(),
          home: const Scaffold(
            body: BiliShareSheet(
              payload: BiliSharePayload(
                type: BiliShareType.video,
                title: 'PiliPlus 全栈重构实战分享',
                subtitle: 'UP主: 架构师',
                url: 'https://www.bilibili.com/video/BV1test',
                timestampSuffix: '?t=128',
                badgeLabel: 'Bilibili 视频',
                statsText: '播放 5.2万 · 点赞 4800',
              ),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.byType(PrettyQrView), findsOneWidget);
      expect(find.text('https://www.bilibili.com/video/BV1test'), findsOneWidget);
      expect(find.text('保存海报'), findsOneWidget);
      expect(find.text('官方短链'), findsOneWidget);

      // Toggle timestamp anchor ON -> URL updates live to include ?t=128
      await tester.tap(find.byType(Switch));
      await tester.pump();
      expect(
        find.text('https://www.bilibili.com/video/BV1test?t=128'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 100));
    });
  });

  group('Story Mode Animations, Audio-Only & Partition Resolution', () {
    test('PartitionUtils parses V2 labels cleanly and avoids duplicate display', () {
      expect(PartitionUtils.resolveDisplayName(tid: 2300073, tname: '塔露拉'), '塔露拉');
      expect(PartitionUtils.resolveDisplayName(tid: 21, tname: ''), isNotNull);
    });

    testWidgets('StoryPage audio-only vinyl disc, drag snap & triple burst render cleanly', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final ctr = StoryController(
        enablePlayer: false,
        initialItems: [
          StoryItem(
            aid: 501,
            cid: 601,
            bvid: 'BV1s1',
            title: '短视频物理丝滑拖拽测试',
            ownerName: '演示创作者',
            ownerMid: 1,
            tid: 160,
            tname: '生活',
            like: 100,
          ),
          StoryItem(
            aid: 502,
            cid: 602,
            bvid: 'BV1s2',
            title: '第二条短视频',
            ownerName: '第二个UP',
            ownerMid: 2,
          ),
        ],
      );
      Get.put(ctr);

      await tester.pumpWidget(
        GetMaterialApp(
          theme: ThemeData.dark(useMaterial3: true),
          builder: FlutterSmartDialog.init(),
          home: StoryPage(controller: ctr),
        ),
      );
      await tester.pump(const Duration(milliseconds: 250));

      // Short 180px mouse drag switches cleanly (< 50% threshold bug fixed!)
      final center = tester.getCenter(find.byType(PageView));
      final drag = await tester.startGesture(center, kind: PointerDeviceKind.mouse);
      await drag.moveBy(const Offset(0, -30));
      await tester.pump();
      await drag.moveBy(const Offset(0, -160));
      await tester.pump();
      await drag.up();
      await tester.pumpAndSettle();
      expect(ctr.currentIndex.value, 1);

      // Toggle onlyAudioMode via keyboard A -> centered vinyl mode pill appears
      await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
      await tester.pump(const Duration(milliseconds: 250));
      expect(ctr.onlyAudioMode.value, isTrue);
      expect(find.textContaining('正在听视频'), findsOneWidget);
      expect(tester.takeException(), isNull);
      // Flush SmartDialog 2s toast timer cleanly before dispose
      await tester.pump(const Duration(seconds: 3));
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 100));
    });

    testWidgets('VideoPartitionChip renders crisp compact pill without overflow', (
      tester,
    ) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: Row(
              children: [
                Flexible(
                  child: VideoPartitionChip(tname: '塔露拉', tid: 2300073, compact: true),
                ),
                SizedBox(width: 8),
                Text('1人在看'),
              ],
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.text('塔露拉'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('AI Agent Pro Workbench: Branching, Recall, Fork, Usage, Sandbox, Workspace & Autonomy', () {
    test('Agent controller branching (< 1/2 >), edit, recall, fork, usage & workspace work end-to-end', () async {
      final ctr = Get.put(AiAgentController(), permanent: true);
      await ctr.ensureReady();

      final sid = ctr.activeSession.id;
      final sIdx = ctr.sessions.indexWhere((s) => s.id == sid);
      ctr.sessions[sIdx] = ctr.sessions[sIdx].copyWith(
        messages: [
          AgentMessage(
            id: 'u1',
            role: AgentMessageRole.user,
            createdAtMs: 1000,
            parts: [AgentMessagePart.text('原版提问：帮我看一下这个视频')],
          ),
          AgentMessage(
            id: 'a1',
            role: AgentMessageRole.assistant,
            createdAtMs: 2000,
            modelUsed: 'qwen3.7-plus',
            latencyMs: 1450,
            parts: [AgentMessagePart.text('原版回复：已帮你看完第一遍')],
          ),
        ],
      );

      // 1. Branch & Edit user message -> preserves old branch & switches < 1/2 >
      await ctr.editUserMessageAndBranch(
        'u1',
        '修改后的提问：重点分析片尾字幕',
        resend: false,
      );
      expect(ctr.activeSession.messages.length, 1);
      expect(ctr.activeSession.messages.first.plainText, '修改后的提问：重点分析片尾字幕');
      final br = ctr.branchGroupForMessage(ctr.activeSession.messages.first.id);
      expect(br, isNotNull);
      expect(br!.variants.length, 2);
      expect(br.activeIndex, 1);

      // Switch back to branch 0 -> restores both u1 + a1!
      ctr.switchBranch(br.id, 0);
      expect(ctr.activeSession.messages.length, 2);
      expect(ctr.activeSession.messages.first.id, 'u1');
      expect(ctr.activeSession.messages.last.plainText, '原版回复：已帮你看完第一遍');

      // 2. Edit assistant message in place
      ctr.editAssistantMessageInPlace('a1', '手工微调后的精准回复');
      expect(ctr.activeSession.messages.last.plainText, '手工微调后的精准回复');
      expect(ctr.activeSession.messages.last.editedAtMs, isNotNull);

      // 3. Fork independent session from u1
      ctr.forkSessionFromMessage('u1');
      expect(ctr.sessions.length, greaterThanOrEqualTo(2));
      expect(ctr.activeSession.forkedFromMessageId, 'u1');
      expect(ctr.activeSession.messages.length, 1);

      // 4. Recall last turn back into composer
      final recalled = ctr.recallLastTurn();
      expect(recalled, isNotNull);
      expect(recalled!.text, '原版提问：帮我看一下这个视频');
      expect(ctr.activeSession.messages, isEmpty);

      // 5. Usage summary aggregation
      ctr.recordUsage(
        const AgentUsageRecord(
          id: 'u_test_1',
          timestampMs: 5000,
          modelId: 'qwen3.7-plus',
          source: 'chat',
          promptTokens: 1200,
          completionTokens: 400,
          latencyMs: 900,
          toolCallsCount: 2,
          estimatedCostUsd: 0.0019,
        ),
      );
      final usageSummary = ctr.buildUsageSummary();
      expect(usageSummary.totalRequests, greaterThanOrEqualTo(1));
      expect(usageSummary.totalPromptTokens, greaterThanOrEqualTo(1200));
      expect(usageSummary.byModel.containsKey('qwen3.7-plus'), isTrue);

      // 6. Workspace SOUL.md & HEARTBEAT.md persistence
      final files = ctr.listWorkspaceFiles();
      final soul = files.firstWhere((f) => f.id == 'ws_soul');
      await ctr.writeWorkspaceFile(soul, '我是严谨客气的测试分身');
      expect(await ctr.readWorkspaceFile(soul), '我是严谨客气的测试分身');
      final autoPrompt = AgentPrompts.buildCoreSystemPrompt(
        config: ctr.autonomousConfig.value,
        availableSkills: const [],
        recentMemories: const [],
        isAutonomousTurn: true,
      );
      expect(autoPrompt, contains('我是严谨客气的测试分身'));
      expect(autoPrompt, contains('高自主行动准则'));

      // 7. Sandbox Dry-Run intercepts write tools before hitting live Bilibili APIs
      ctr.updateAutonomousConfig(
        ctr.autonomousConfig.value.copyWith(sandboxDryRun: true),
      );
      final res = await ctr.biliTools.execute(
        toolName: 'bili_publish_dynamic',
        arguments: {'text': '测试动态不应真实发出'},
        allowWrite: true,
        allowSubagent: false,
        allowBurst: false,
        callbacks: AgentToolRuntimeCallbacks(
          useSkill: (_) async => '{}',
          memoryRead: (_) async => '{}',
          memoryWrite: (_, _, _) async => '{}',
          memorySearch: (_) async => '[]',
          spawnSubagent: ({
            required String task,
            required String role,
            String? modelTier,
            bool allowWrite = false,
            bool background = false,
          }) async =>
              '{}',
          checkSubagent: (_) async => '{}',
          dispatchBurstReplies: ({
            required List<String> sources,
            int maxItems = 40,
            int concurrency = 4,
            String extraInstruction = '',
          }) async =>
              '{}',
          guardWriteAction: ({
            required String toolName,
            required String dedupKey,
            required String summary,
            bool isHighRisk = false,
          }) async =>
              (allowed: true, reason: null),
          onSandboxIntercept: (name, args) =>
              ctr.runtime.onSandboxIntercept!(name, args, 'test'),
          recordAudit: ({
            required String action,
            required String summary,
            String? targetId,
            bool success = true,
            String? detail,
          }) {},
          isEventProcessed: (_) => false,
        ),
      );
      expect(res.text, contains('sandbox_intercepted'));
      expect(ctr.pendingSandboxCount, 1);
      expect(ctr.sandboxQueue.first.toolName, 'bili_publish_dynamic');
      ctr.rejectSandboxAction(ctr.sandboxQueue.first.id);
      expect(ctr.pendingSandboxCount, 0);
    });

    testWidgets('AiAgentPage renders Slash/Mention popup, Branch switcher, Usage & Workspace tabs', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final ctr = Get.put(AiAgentController(), permanent: true);
      await tester.runAsync(() => ctr.ensureReady());
      ctr.recordUsage(
        const AgentUsageRecord(
          id: 'ui_u1',
          timestampMs: 10000,
          modelId: 'glm-5.3-flash',
          source: 'heartbeat',
          promptTokens: 3200,
          completionTokens: 850,
          latencyMs: 650,
          toolCallsCount: 3,
          estimatedCostUsd: 0.001,
        ),
      );

      await tester.pumpWidget(
        GetMaterialApp(
          theme: ThemeData.dark(useMaterial3: true),
          builder: FlutterSmartDialog.init(),
          home: const AiAgentPage(),
        ),
      );
      await tester.pump(const Duration(milliseconds: 250));

      // Verify Slash command overlay appears immediately when typing `/`
      await tester.enterText(find.byType(TextField).first, '/');
      await tester.pump();
      expect(find.byType(ComposerAutocompleteOverlay), findsOneWidget);
      expect(find.text('/undo 撤回上一轮'), findsOneWidget);

      await tester.enterText(find.byType(TextField).first, '/sch');
      await tester.pump();
      expect(find.text('/schedule 查看或创建定时任务'), findsOneWidget);

      await tester.enterText(find.byType(TextField).first, '/fil');
      await tester.pump();
      expect(find.text('/files 打开文件管家与外部桥'), findsOneWidget);

      await tester.enterText(find.byType(TextField).first, '/sub');
      await tester.pump();
      expect(find.text('/subtitles 提取当前或指定视频字幕全文'), findsOneWidget);

      // Verify live plan checklist renders in streaming bubble
      ctr.currentPlanSteps.assignAll(const [
        AgentPlanStep(id: '1', title: '拉取完整字幕', status: 'done'),
        AgentPlanStep(id: '2', title: '导出工作区笔记', status: 'in_progress', note: '写入中'),
      ]);
      ctr.isGenerating.value = true;
      await tester.pump();
      expect(find.text('实时任务规划 (1/2)'), findsOneWidget);
      expect(find.text('拉取完整字幕'), findsOneWidget);
      expect(find.text('导出工作区笔记 · 写入中'), findsOneWidget);
      ctr.isGenerating.value = false;
      ctr.currentPlanSteps.clear();
      await tester.pump();

      // Verify Mention autocomplete appears when typing `@`
      await tester.enterText(find.byType(TextField).first, '@');
      await tester.pump();
      expect(find.text('@当前视频'), findsOneWidget);

      // Navigate to Usage tab (index 4)
      await tester.tap(find.text('使用数据与账单'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.text('使用数据与模型遥测账本'), findsOneWidget);
      expect(find.text('glm-5.3-flash'), findsOneWidget);

      // Navigate to Workspace & Sandbox tab (index 5)
      await tester.tap(find.text('工作区与沙箱'));
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 60)),
      );
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.text('沙箱 Dry-Run 拦截队列'), findsOneWidget);
      expect(find.text('SOUL.md'), findsOneWidget);

      // Navigate to Autonomous Takeover & Heartbeat tab (index 2)
      await tester.tap(find.text('自主接管 · 心跳 · 并发'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.text('心跳冲浪允许主动发表主评论'), findsOneWidget);
      expect(find.text('允许自动回复第三方视频楼中楼'), findsOneWidget);
      expect(find.text('心跳巡检允许主动发布动态'), findsOneWidget);

      await tester.drag(find.byType(ListView).last, const Offset(0, -320));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.text('心跳冲浪允许主动发表主评论'));
      await tester.pump();
      expect(ctr.autonomousConfig.value.heartbeatAllowSurfComment, isTrue);

      // Scroll further down to Cron card and verify live task addition renders
      await tester.drag(find.byType(ListView).last, const Offset(0, -450));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('定时自动化任务 (Cron · 0)'), findsOneWidget);
      expect(find.text('新建定时任务'), findsOneWidget);
      await tester.runAsync(
        () => ctr.createScheduledTask(
          name: '每日番剧推送',
          prompt: '查询今日番剧更新写入 workspace://anime.md',
          intervalMinutes: 120,
        ),
      );
      await tester.pump();
      expect(find.text('定时自动化任务 (Cron · 1)'), findsOneWidget);
      expect(find.textContaining('每日番剧推送 · 每 120 分钟'), findsOneWidget);

      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 100));
    });
  });
}
