import 'dart:convert';
import 'dart:io';

import 'package:PiliPlus/ai_agent/models/agent_models.dart';
import 'package:PiliPlus/ai_agent/prompts/agent_prompts.dart';
import 'package:PiliPlus/ai_agent/runtime/agent_runtime.dart';
import 'package:PiliPlus/ai_agent/tools/bili_agent_tools.dart';
import 'package:PiliPlus/ai_agent/tools/workspace_file_tools.dart';
import 'package:PiliPlus/http/workshop.dart';
import 'package:PiliPlus/models_new/workshop/workshop_square.dart';
import 'package:PiliPlus/services/file_manager/file_bridge_server.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hive_ce/hive.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tempDir;

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('piliplus-agent-full-');
    Hive.init(tempDir.path);
    GStorage.regAdapter();
    GStorage.setting = await Hive.openBox('setting');
    GStorage.video = await Hive.openBox('video');
    GStorage.localCache = await Hive.openBox('localCache');
  });

  tearDownAll(() async {
    await Hive.close();
    if (tempDir.existsSync()) {
      tempDir.deleteSync(recursive: true);
    }
  });

  setUp(() async {
    Get.testMode = true;
    await GStorage.setting.clear();
  });

  tearDown(() {
    if (Get.isRegistered<AiAgentController>()) {
      Get.delete<AiAgentController>(force: true);
    }
    Get.reset();
  });

  AgentToolRuntimeCallbacks createStubCallbacks({
    List<String>? auditActions,
    List<String>? guardedTools,
    List<AgentAuditEntry>? auditEntries,
    bool allowGuard = true,
    Future<({bool allowed, String? reason})> Function(
      String policyKind,
      String summary,
    )? checkAutonomousPolicy,
    Future<String?> Function(String toolName, Map<String, dynamic> arguments)?
        onSandboxIntercept,
    void Function(List<AgentPlanStep> steps)? onUpdatePlan,
    Future<String> Function(Map<String, dynamic> args)? manageSchedule,
    Future<String> Function(Map<String, dynamic> args)? manageCustomSkill,
  }) {
    final mem = <String, String>{};
    return AgentToolRuntimeCallbacks(
      useSkill: (name) async => jsonEncode({'name': name}),
      memoryRead: (key) async =>
          jsonEncode(key == null ? mem : {'key': key, 'value': mem[key]}),
      memoryWrite: (key, value, tags) async {
        mem[key] = value;
        return jsonEncode({'saved': true, 'key': key});
      },
      memorySearch: (q) async => jsonEncode(
        mem.entries
            .where((e) => e.key.contains(q) || e.value.contains(q))
            .map((e) => {'key': e.key, 'value': e.value})
            .toList(),
      ),
      spawnSubagent: ({
        required String task,
        required String role,
        String? modelTier,
        bool allowWrite = false,
        bool background = false,
      }) async =>
          jsonEncode({'role': role, 'task': task}),
      checkSubagent: (id) async => jsonEncode({'id': id, 'status': 'done'}),
      dispatchBurstReplies: ({
        required List<String> sources,
        int maxItems = 40,
        int concurrency = 4,
        String extraInstruction = '',
      }) async =>
          jsonEncode({'sources': sources, 'dispatched': true}),
      guardWriteAction: ({
        required String toolName,
        required String dedupKey,
        required String summary,
        bool isHighRisk = false,
      }) async {
        guardedTools?.add('$toolName:$dedupKey');
        return (
          allowed: allowGuard,
          reason: allowGuard ? null : 'blocked_by_test',
        );
      },
      onSandboxIntercept: onSandboxIntercept,
      recordAudit: ({
        required String action,
        required String summary,
        String? targetId,
        bool success = true,
        String? detail,
      }) {
        auditActions?.add(action);
      },
      isEventProcessed: (_) => false,
      checkAutonomousPolicy: checkAutonomousPolicy,
      getAuditLogs: auditEntries == null
          ? null
          : ({int limit = 60}) => auditEntries.take(limit).toList(),
      onUpdatePlan: onUpdatePlan,
      manageSchedule: manageSchedule,
      manageCustomSkill: manageCustomSkill,
    );
  }

  group('Workshop integer schema & operation cards', () {
    test('parses integer source tabs and resolves source codes accurately', () {
      expect(WorkshopTabItem.defaults.length, 4);
      expect(WorkshopTabItem.defaults.map((e) => e.parsedSourceInt).toList(), [
        903,
        902,
        901,
        900,
      ]);

      final integerTab = WorkshopTabItem.fromJson({
        'tabKey': 'draw',
        'title': '绘画工房',
        'source': 903,
        'subSource': 90301,
        'url': '//mall.bilibili.com/neul-next/index.html',
      });
      expect(integerTab.tabId, 'draw');
      expect(integerTab.source, '903');
      expect(integerTab.parsedSourceInt, 903);
      expect(integerTab.parsedSubSourceInt, 90301);

      expect(WorkshopHttp.resolveSourceInt('903'), 903);
      expect(WorkshopHttp.resolveSourceInt('bilibili://mall/tab3/draw'), 903);
      expect(WorkshopHttp.resolveSourceInt('bilibili://mall/tab3/diy'), 902);
      expect(WorkshopHttp.resolveSourceInt('bilibili://mall/tab3/hyg'), 901);
      expect(WorkshopHttp.resolveSourceInt('bilibili://mall/tab3/recommend'), 900);
      expect(WorkshopHttp.resolveSourceInt('unknown_slug'), 903);

      expect(
        normalizeWorkshopUrl('//i0.hdslb.com/bfs/mall/a.png'),
        'https://i0.hdslb.com/bfs/mall/a.png',
      );
      expect(
        normalizeWorkshopUrl('https://mall.bilibili.com/detail'),
        'https://mall.bilibili.com/detail',
      );
      expect(normalizeWorkshopUrl(''), isNull);
    });

    test('parses tab3_home operations, weekly rank & DIY demand cards', () {
      final page = WorkshopSquarePageData.fromJson({
        'cards': <dynamic>[],
        'operations': [
          {
            'operationId': 'op_rank',
            'source': 903,
            'subSource': 90302,
            'cardType': 102,
            'rankImg': '//i0.hdslb.com/bfs/mall/rank.png',
            'linkUrl': '//mall.bilibili.com/neul-next/index.html?page=rank',
            'danmus': [
              {'text': '每周画师榜'},
              {'text': '人气作品一览'},
            ],
          },
          {
            'operationId': 'op_diy',
            'source': 902,
            'subSource': 90208,
            'cardType': 108,
            'title': '',
            'demandInfos': [
              {
                'projectId': 8801,
                'mid': 12345,
                'nick': '装机老哥',
                'suffix': '预算6000整机',
                'face': '//i0.hdslb.com/bfs/face/demo.jpg',
                'applyCountText': '5人应征',
                'jumpUrl': '//mall.bilibili.com/diy/demand/8801',
                'demandDetailInfos': [
                  {'text': 'RTX 4060 / 13600KF'},
                  {'text': '静音风冷优先'},
                ],
              },
            ],
          },
        ],
      });

      expect(page.cards, isEmpty);
      expect(page.operations, hasLength(2));

      final rankOp = page.operations.first;
      expect(rankOp.displayTitle, '每周画廊热门榜单');
      expect(rankOp.displaySubtitle, '每周画师榜 · 人气作品一览');
      expect(rankOp.displayImage, 'https://i0.hdslb.com/bfs/mall/rank.png');
      expect(
        rankOp.linkUrl,
        'https://mall.bilibili.com/neul-next/index.html?page=rank',
      );
      expect(rankOp.hasRenderableContent, isTrue);

      final diyOp = page.operations.last;
      expect(diyOp.displayTitle, '装机需求广场');
      expect(diyOp.demandInfos, hasLength(1));
      final demand = diyOp.demandInfos.first;
      expect(demand.nick, '装机老哥');
      expect(demand.face, 'https://i0.hdslb.com/bfs/face/demo.jpg');
      expect(demand.detailInfos.map((d) => d.text).toList(), [
        'RTX 4060 / 13600KF',
        '静音风冷优先',
      ]);
    });
  });

  group('BiliAgentTools full-client schemas & headless execution safety', () {
    test('exposes all read, write, client-control, subagent and burst schemas', () {
      final tools = BiliAgentTools();
      final schemas = tools.getSchemas(
        allowWrite: true,
        allowSubagent: true,
        allowBurst: true,
        includeMcp: false,
      );
      final names = schemas.map((e) => e.name).toSet();

      for (final expected in const [
        // 8 added full-client read tools
        'bili_get_watch_later',
        'bili_get_watch_history',
        'bili_get_fav_folders_and_items',
        'bili_get_user_space',
        'bili_get_live_status_and_following',
        'bili_get_workshop_and_garb',
        'bili_get_blacklist',
        'bili_get_client_state',
        // 7 added full-client write/control tools
        'bili_manage_watch_later',
        'bili_manage_history',
        'bili_manage_fav_folders',
        'bili_interact_dynamic_and_danmaku',
        'bili_send_live_danmaku',
        'bili_manage_relation',
        'bili_control_client',
        // Subagent & multi-thread burst
        'spawn_subagent',
        'check_subagent',
        'dispatch_burst_replies',
      ]) {
        expect(names, contains(expected), reason: 'Missing schema $expected');
      }

      final readOnlyNames = tools
          .getSchemas(
            allowWrite: false,
            allowSubagent: false,
            allowBurst: false,
            includeMcp: false,
          )
          .map((e) => e.name)
          .toSet();
      expect(readOnlyNames, contains('bili_get_client_state'));
      expect(readOnlyNames, isNot(contains('bili_control_client')));
      expect(readOnlyNames, isNot(contains('bili_manage_watch_later')));
    });

    test('executes client state & control tools safely in headless mode', () async {
      final tools = BiliAgentTools();
      final audits = <String>[];
      final guards = <String>[];
      final cb = createStubCallbacks(auditActions: audits, guardedTools: guards);

      final stateRes = await tools.execute(
        toolName: 'bili_get_client_state',
        arguments: const {},
        callbacks: cb,
        allowWrite: false,
        allowSubagent: false,
        allowBurst: false,
      );
      expect(stateRes.isError, isFalse);
      final stateMap = jsonDecode(stateRes.text) as Map<String, dynamic>;
      expect(stateMap['logged_in'], isFalse);
      expect(stateMap.containsKey('theme_mode'), isTrue);
      expect(stateMap['player'], isNull);

      final navRes = await tools.execute(
        toolName: 'bili_control_client',
        arguments: const {'command': 'navigate_route', 'route': '/workshop'},
        callbacks: cb,
        allowWrite: true,
        allowSubagent: false,
        allowBurst: false,
      );
      expect(navRes.isError, isFalse);
      final navMap = jsonDecode(navRes.text) as Map<String, dynamic>;
      expect(navMap['success'], isTrue);
      expect(navMap['route'], '/workshop');
      expect(navMap['ui_mounted'], isFalse);
      expect(guards, isNotEmpty);

      final blockedRes = await tools.execute(
        toolName: 'bili_manage_watch_later',
        arguments: const {'action': 'add', 'bvid': 'BV1xx411c7mD'},
        callbacks: cb,
        allowWrite: false,
        allowSubagent: false,
        allowBurst: false,
      );
      expect(blockedRes.isError, isTrue);

      final unauthRes = await tools.execute(
        toolName: 'bili_manage_relation',
        arguments: const {'mid': 2, 'action': 'follow'},
        callbacks: cb,
        allowWrite: true,
        allowSubagent: false,
        allowBurst: false,
      );
      expect(unauthRes.isError, isTrue);
      expect(unauthRes.text, contains('未登录'));
    });
  });

  group('AiAgentController headless background runtime', () {
    test('initializes cleanly without UI, configures key, and executes multi-step background tools', () async {
      var turn = 0;
      List<dynamic>? capturedTools;
      List<String>? turn2ToolOutputs;
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() async => server.close(force: true));

      server.listen((req) async {
        try {
          final rawBody = await utf8.decoder.bind(req).join();
          final decoded = jsonDecode(rawBody) as Map<String, dynamic>;
          capturedTools ??= decoded['tools'] as List<dynamic>?;
          turn += 1;

          req.response.statusCode = 200;
          req.response.headers.contentType = ContentType.json;
          if (turn == 1) {
            req.response.write(
              jsonEncode({
                'id': 'cmpl-1',
                'model': 'qwen3.7-plus',
                'choices': [
                  {
                    'index': 0,
                    'finish_reason': 'tool_calls',
                    'message': {
                      'role': 'assistant',
                      'content': '',
                      'tool_calls': [
                        {
                          'id': 'call_state',
                          'type': 'function',
                          'function': {
                            'name': 'bili_get_client_state',
                            'arguments': '{}',
                          },
                        },
                        {
                          'id': 'call_ctrl',
                          'type': 'function',
                          'function': {
                            'name': 'bili_control_client',
                            'arguments': jsonEncode({
                              'command': 'navigate_route',
                              'route': '/story',
                            }),
                          },
                        },
                        {
                          'id': 'call_mem',
                          'type': 'function',
                          'function': {
                            'name': 'memory_write',
                            'arguments': jsonEncode({
                              'key': 'bg_status',
                              'value': 'headless_ok',
                              'tags': ['smoke'],
                            }),
                          },
                        },
                      ],
                    },
                  },
                ],
                'usage': {
                  'prompt_tokens': 120,
                  'completion_tokens': 35,
                },
              }),
            );
          } else {
            final msgs = decoded['messages'] as List<dynamic>;
            turn2ToolOutputs = msgs
                .whereType<Map>()
                .where((m) => m['role'] == 'tool')
                .map((m) => m['content']?.toString() ?? '')
                .toList();
            req.response.write(
              jsonEncode({
                'id': 'cmpl-2',
                'model': 'qwen3.7-plus',
                'choices': [
                  {
                    'index': 0,
                    'finish_reason': 'stop',
                    'message': {
                      'role': 'assistant',
                      'content': '后台全权巡检完成，状态与记忆已写入',
                    },
                  },
                ],
                'usage': {
                  'prompt_tokens': 240,
                  'completion_tokens': 20,
                },
              }),
            );
          }
        } finally {
          await req.response.close();
        }
      });

      final ctr = Get.put(AiAgentController());
      // Synchronous placeholder exists immediately before ensureReady completes
      expect(ctr.sessions, hasLength(1));
      expect(ctr.sessions.single.id, 'default');
      expect(ctr.processedEventCount, 0);

      await ctr.ensureReady();
      expect(ctr.isSubsystemReady.value, isTrue);
      expect(ctr.sessions.map((s) => s.id).toSet().length, ctr.sessions.length);
      expect(ctr.hasRunnableApiKey, isFalse);

      await ctr.quickConfigureOpenAiKey(
        apiKey: 'local-loopback-key-placeholder',
        baseUrl: 'http://127.0.0.1:${server.port}/v1',
        primaryModelId: 'qwen3.7-plus',
      );
      expect(ctr.hasRunnableApiKey, isTrue);

      final prevOverrides = HttpOverrides.current;
      HttpOverrides.global = null;
      late String resultText;
      try {
        resultText = await ctr.runBackgroundInstruction(
          '请在后台检查客户端状态并沉淀记忆',
        );
      } finally {
        HttpOverrides.global = prevOverrides;
      }

      expect(turn, 2);
      expect(resultText, '后台全权巡检完成，状态与记忆已写入');
      expect(turn2ToolOutputs, isNotNull);
      expect(turn2ToolOutputs!.any((t) => t.contains('"logged_in":false')), isTrue);
      expect(turn2ToolOutputs!.any((t) => t.contains('"ui_mounted":false')), isTrue);
      expect(turn2ToolOutputs!.any((t) => t.contains('"saved":true')), isTrue);
      expect(capturedTools, isNotNull);
      final sentToolNames = capturedTools!
          .whereType<Map>()
          .map((t) => (t['function'] as Map?)?['name'])
          .toSet();
      expect(sentToolNames, contains('bili_get_client_state'));
      expect(sentToolNames, contains('bili_control_client'));
      expect(
        ctr.memoryEntries.any((m) => m.key == 'bg_status' && m.value == 'headless_ok'),
        isTrue,
      );
      expect(
        ctr.auditLogs.any((a) => a.action == 'background_instruction'),
        isTrue,
      );
    });

    test('real-time tool schemas, live system prompt injection, and workstation session controls', () async {
      final ctr = Get.put(AiAgentController());
      await ctr.ensureReady();

      final schemas = ctr.biliTools.getSchemas();
      final names = schemas.map((e) => e.name).toSet();
      expect(names, contains('bili_get_hot_and_partition_videos'));
      expect(names, contains('bili_get_video_danmaku_and_subtitle'));

      final snap = ctr.buildLiveClientSnapshot();
      expect(() => jsonEncode(snap), returnsNormally);
      expect(snap['current_route'], isNotNull);

      final prompt = AgentPrompts.buildCoreSystemPrompt(
        config: const AutonomousConfig(),
        availableSkills: ctr.skillRegistry.skills,
        recentMemories: ctr.memoryEntries,
        isAutonomousTurn: false,
        liveClientSnapshot: snap,
      );
      expect(prompt, contains('当前系统时间'));
      expect(prompt, contains('实时客户端现场'));
      expect(prompt, contains('bili_get_hot_and_partition_videos'));
      expect(prompt, contains('bili_get_video_danmaku_and_subtitle'));

      ctr.createNewSession('临时测试会话');
      final createdId = ctr.activeSessionId.value;
      expect(ctr.activeSession.title, '临时测试会话');
      ctr.renameSession(createdId, '已重命名会话');
      expect(ctr.activeSession.title, '已重命名会话');

      final target = AgentRouteTarget(
        channelId: ctr.channels.first.id,
        modelId: ctr.channels.first.models.first.modelId,
      );
      ctr.setPrimaryRoute(target);
      expect(ctr.routingPolicy.value.primaryRoute, target);

      ctr.cancelActiveTurn();
      expect(ctr.isGenerating.value, isFalse);

      ctr.deleteSession(createdId);
      expect(ctr.sessions.any((s) => s.id == createdId), isFalse);
    });

    test('reply/dynamic deletion tools, action history filtering, and autonomous permission defaults', () async {
      final tools = BiliAgentTools();
      final allNames = tools
          .getSchemas(
            allowWrite: true,
            allowSubagent: false,
            allowBurst: false,
            includeMcp: false,
          )
          .map((e) => e.name)
          .toSet();
      expect(allNames, contains('bili_delete_reply'));
      expect(allNames, contains('bili_delete_dynamic'));
      expect(allNames, contains('bili_get_agent_action_history'));

      final roNames = tools
          .getSchemas(
            allowWrite: false,
            allowSubagent: false,
            allowBurst: false,
            includeMcp: false,
          )
          .map((e) => e.name)
          .toSet();
      expect(roNames, contains('bili_get_agent_action_history'));
      expect(roNames, isNot(contains('bili_delete_reply')));
      expect(roNames, isNot(contains('bili_delete_dynamic')));

      final commentsSchema = tools.getSchemas().firstWhere(
        (s) => s.name == 'bili_get_comments',
      );
      final commentProps =
          (commentsSchema.parameters['properties'] as Map).keys.toSet();
      expect(commentProps, contains('root'));
      expect(commentProps, contains('rpid'));

      // Autonomous permission flags default to false so heartbeat does not spam comments/dynamics
      const defaultCfg = AutonomousConfig();
      expect(defaultCfg.heartbeatAllowSurfComment, isFalse);
      expect(defaultCfg.heartbeatAllowThirdPartyReply, isFalse);
      expect(defaultCfg.heartbeatAllowPublishDynamic, isFalse);

      final roundTrip = AutonomousConfig.fromJson(
        defaultCfg
            .copyWith(
              heartbeatAllowSurfComment: true,
              heartbeatAllowThirdPartyReply: true,
              heartbeatAllowPublishDynamic: true,
            )
            .toJson(),
      );
      expect(roundTrip.heartbeatAllowSurfComment, isTrue);
      expect(roundTrip.heartbeatAllowThirdPartyReply, isTrue);
      expect(roundTrip.heartbeatAllowPublishDynamic, isTrue);

      final autoPrompt = AgentPrompts.buildCoreSystemPrompt(
        config: defaultCfg,
        availableSkills: const [],
        recentMemories: const [],
        isAutonomousTurn: true,
      );
      expect(autoPrompt, contains('bili_delete_reply'));
      expect(autoPrompt, contains('bili_get_agent_action_history'));
      expect(autoPrompt, contains('heartbeatAllowSurfComment'));
      expect(autoPrompt, contains('heartbeatAllowThirdPartyReply'));

      // Action history merges structured reply/dynamic records and hides deleted items by default
      final sampleAudits = [
        AgentAuditEntry(
          id: 'a3',
          timestampMs: 3000,
          category: 'tool',
          action: 'delete_reply',
          summary: '已删评论 rpid=2001',
          targetId: '2001',
          detail: jsonEncode({'oid': 1001, 'bvid': 'BV1xx411c7mD', 'type': 1, 'rpid': 2001}),
        ),
        AgentAuditEntry(
          id: 'a2',
          timestampMs: 2000,
          category: 'autonomous',
          action: 'send_reply',
          summary: '心跳评论 rpid=2002',
          targetId: '2002',
          detail: jsonEncode({'oid': 1002, 'bvid': 'BV1yy411c7mD', 'type': 1, 'rpid': 2002, 'message': '测试主评'}),
        ),
        AgentAuditEntry(
          id: 'a1',
          timestampMs: 1000,
          category: 'autonomous',
          action: 'send_reply',
          summary: '心跳评论 rpid=2001',
          targetId: '2001',
          detail: jsonEncode({'oid': 1001, 'bvid': 'BV1xx411c7mD', 'type': 1, 'rpid': 2001, 'message': '将被删评论'}),
        ),
      ];
      final cb = createStubCallbacks(auditEntries: sampleAudits);

      final activeOnly = await tools.execute(
        toolName: 'bili_get_agent_action_history',
        arguments: {'action': 'send_reply', 'include_client_sent_replies': false},
        callbacks: cb,
        allowWrite: false,
        allowSubagent: false,
        allowBurst: false,
      );
      final activeJson = jsonDecode(activeOnly.text) as Map<String, dynamic>;
      expect(activeJson['count'], 1);
      expect((activeJson['records'] as List).first['rpid'], 2002);
      expect((activeJson['records'] as List).first['source'], 'autonomous');

      final withDeleted = await tools.execute(
        toolName: 'bili_get_agent_action_history',
        arguments: {
          'action': 'send_reply',
          'include_deleted': true,
          'include_client_sent_replies': false,
        },
        callbacks: cb,
        allowWrite: false,
        allowSubagent: false,
        allowBurst: false,
      );
      final allJson = jsonDecode(withDeleted.text) as Map<String, dynamic>;
      expect(allJson['count'], 2);
      final rec2001 = (allJson['records'] as List).firstWhere((e) => e['rpid'] == 2001);
      expect(rec2001['deleted'], isTrue);
    });
  });

  group('6-Pillar Agent Power Upgrade: Workspace, Plan, Cron, Skills & Deep Client Tools', () {
    test('exposes all new tool schemas and strictly enforces read-only boundaries', () async {
      final tools = BiliAgentTools();
      final fullNames = tools
          .getSchemas(
            allowWrite: true,
            allowSubagent: true,
            allowBurst: true,
            includeMcp: false,
          )
          .map((e) => e.name)
          .toSet();

      for (final name in const [
        'update_plan',
        'workspace_list_files',
        'workspace_read_file',
        'workspace_write_file',
        'workspace_file_ops',
        'schedule_agent_task',
        'manage_custom_skill',
        'bili_read_article_or_dynamic',
        'bili_pgc_bangumi',
        'bili_mall_query',
        'bili_get_follow_and_fans',
        'bili_download_video',
        'bili_generate_share_card',
      ]) {
        expect(fullNames, contains(name), reason: 'Missing $name');
      }

      final roNames = tools
          .getSchemas(
            allowWrite: false,
            allowSubagent: false,
            allowBurst: false,
            includeMcp: false,
          )
          .map((e) => e.name)
          .toSet();
      expect(roNames, containsAll([
        'update_plan',
        'workspace_list_files',
        'workspace_read_file',
        'bili_read_article_or_dynamic',
        'bili_mall_query',
        'bili_get_follow_and_fans',
        'bili_generate_share_card',
      ]));
      expect(roNames, isNot(contains('workspace_write_file')));
      expect(roNames, isNot(contains('workspace_file_ops')));
      expect(roNames, isNot(contains('schedule_agent_task')));
      expect(roNames, isNot(contains('manage_custom_skill')));
      expect(roNames, isNot(contains('bili_pgc_bangumi')));
      expect(roNames, isNot(contains('bili_download_video')));

      // Subtitle transcript saving is guarded against read-only & sandbox bypass
      final intercepts = <String>[];
      final cbSandbox = createStubCallbacks(
        onSandboxIntercept: (name, args) async {
          intercepts.add(name);
          return jsonEncode({'queued_sandbox': true, 'tool': name});
        },
      );
      final blockedSave = await tools.execute(
        toolName: 'bili_get_video_danmaku_and_subtitle',
        arguments: {
          'bvid': 'BV1xx411c7mD',
          'save_transcript_path': 'workspace://out.md',
        },
        callbacks: cbSandbox,
        allowWrite: false,
        allowSubagent: false,
        allowBurst: false,
      );
      expect(blockedSave.isError, isTrue);

      final sandboxedSave = await tools.execute(
        toolName: 'bili_get_video_danmaku_and_subtitle',
        arguments: {
          'bvid': 'BV1xx411c7mD',
          'save_transcript_path': 'workspace://out.md',
        },
        callbacks: cbSandbox,
        allowWrite: true,
        allowSubagent: false,
        allowBurst: false,
      );
      expect(intercepts, contains('bili_get_video_danmaku_and_subtitle'));
      expect(jsonDecode(sandboxedSave.text)['queued_sandbox'], isTrue);
    });

    test('WorkspaceFileTools prevents path traversal and supports write/read/zip/bridge', () async {
      final wsDir = Directory('${tempDir.path}/test_ws')..createSync(recursive: true);
      final dlDir = Directory('${tempDir.path}/test_dl')..createSync(recursive: true);
      WorkspaceFileTools.testRootsOverride = [
        FileBridgeRoot(id: 'agent_workspace', label: 'AI 工作区', path: wsDir.path),
        FileBridgeRoot(id: 'downloads', label: '下载区', path: dlDir.path),
      ];
      addTearDown(() => WorkspaceFileTools.testRootsOverride = null);

      final tools = BiliAgentTools();
      final audits = <String>[];
      final cb = createStubCallbacks(auditActions: audits);

      // Traversal / forbidden root rejection
      expect(WorkspaceFileTools.resolveSafePath('workspace://../../secret.txt'), isNull);
      expect(WorkspaceFileTools.resolveSafePath('unknown://abc.txt'), isNull);
      expect(WorkspaceFileTools.resolveSafePath(Platform.isWindows ? r'C:\Windows\win.ini' : '/etc/passwd'), isNull);

      // Write, append, read line slices & query
      final writeRes = await tools.execute(
        toolName: 'workspace_write_file',
        arguments: {
          'path': 'workspace://notes/report.md',
          'content': '# Title\nline alpha\nline beta\n',
        },
        callbacks: cb,
        allowWrite: true,
        allowSubagent: false,
        allowBurst: false,
      );
      final writeJson = jsonDecode(writeRes.text) as Map<String, dynamic>;
      expect(writeJson['success'], isTrue);
      expect(writeJson['uri'], 'agent_workspace://notes/report.md');
      expect((writeJson['sha256'] as String).length, 64);

      await tools.execute(
        toolName: 'workspace_write_file',
        arguments: {
          'path': 'workspace://notes/report.md',
          'content': 'line gamma\n',
          'mode': 'append',
        },
        callbacks: cb,
        allowWrite: true,
        allowSubagent: false,
        allowBurst: false,
      );

      final readRange = await tools.execute(
        toolName: 'workspace_read_file',
        arguments: {'path': 'workspace://notes/report.md', 'start_line': 2, 'end_line': 4},
        callbacks: cb,
        allowWrite: false,
        allowSubagent: false,
        allowBurst: false,
      );
      final rangeJson = jsonDecode(readRange.text) as Map<String, dynamic>;
      expect(rangeJson['content'], contains('line alpha'));
      expect(rangeJson['content'], contains('line gamma'));

      final queryRead = await tools.execute(
        toolName: 'workspace_read_file',
        arguments: {'path': 'workspace://notes/report.md', 'query': 'beta'},
        callbacks: cb,
        allowWrite: false,
        allowSubagent: false,
        allowBurst: false,
      );
      final qJson = jsonDecode(queryRead.text) as Map<String, dynamic>;
      expect(qJson['match_count'], 1);

      // List + zip + unzip + delete
      final listRes = await tools.execute(
        toolName: 'workspace_list_files',
        arguments: {'path': 'workspace://', 'recursive': true},
        callbacks: cb,
        allowWrite: false,
        allowSubagent: false,
        allowBurst: false,
      );
      final listJson = jsonDecode(listRes.text) as Map<String, dynamic>;
      expect(listJson['count'], greaterThanOrEqualTo(2));

      final zipRes = await tools.execute(
        toolName: 'workspace_file_ops',
        arguments: {
          'action': 'zip_pack',
          'path': 'workspace://notes',
          'dest_path': 'downloads://bundle.zip',
        },
        callbacks: cb,
        allowWrite: true,
        allowSubagent: false,
        allowBurst: false,
      );
      expect(jsonDecode(zipRes.text)['success'], isTrue);

      final unzipRes = await tools.execute(
        toolName: 'workspace_file_ops',
        arguments: {
          'action': 'unzip',
          'path': 'downloads://bundle.zip',
          'dest_path': 'workspace://restored',
        },
        callbacks: cb,
        allowWrite: true,
        allowSubagent: false,
        allowBurst: false,
      );
      final unzipJson = jsonDecode(unzipRes.text) as Map<String, dynamic>;
      expect(unzipJson['success'], isTrue);
      expect(unzipJson['extracted_files'], greaterThanOrEqualTo(1));

      expect(audits, contains('workspace_write_file'));
      expect(audits, contains('workspace_file_zip_pack'));
    });

    test('update_plan, schedule_agent_task, manage_custom_skill and headless client controls work end-to-end', () async {
      final ctr = Get.put(AiAgentController(), permanent: true);
      await ctr.ensureReady();
      // Reset any leftover test API keys persisted by previous tests
      for (final ch in ctr.channels.toList()) {
        if (ch.apiKeys.isNotEmpty) {
          ctr.upsertChannel(ch.copyWith(apiKeys: const []));
        }
      }
      addTearDown(() async {
        for (final t in ctr.scheduledTasks.toList()) {
          await ctr.deleteScheduledTask(t.id);
        }
        await ctr.skillRegistry.deleteUserSkill('unit-test-skill');
      });

      final tools = BiliAgentTools(mcpManager: ctr.mcpManager);
      List<AgentPlanStep> capturedPlan = const [];
      final cb = AgentToolRuntimeCallbacks(
        useSkill: (name) async => jsonEncode({'name': name}),
        memoryRead: (_) async => '{}',
        memoryWrite: (_, _, _) async => '{}',
        memorySearch: (_) async => '[]',
        spawnSubagent: ({
          required String task,
          required String role,
          String? modelTier,
          bool allowWrite = false,
          bool background = false,
        }) async => '{}',
        checkSubagent: (_) async => '{}',
        dispatchBurstReplies: ({
          required List<String> sources,
          int maxItems = 40,
          int concurrency = 4,
          String extraInstruction = '',
        }) async => '{}',
        guardWriteAction: ({
          required String toolName,
          required String dedupKey,
          required String summary,
          bool isHighRisk = false,
        }) async => (allowed: true, reason: null),
        recordAudit: ({
          required String action,
          required String summary,
          String? targetId,
          bool success = true,
          String? detail,
        }) {},
        isEventProcessed: (_) => false,
        onUpdatePlan: (steps) {
          capturedPlan = steps;
          ctr.currentPlanSteps.assignAll(steps);
        },
        manageSchedule: ctr.runtime.manageSchedule,
        manageCustomSkill: ctr.runtime.manageCustomSkill,
      );

      // Plan tracker works even when allowWrite=false
      final planOut = await tools.execute(
        toolName: 'update_plan',
        arguments: {
          'steps': [
            {'id': '1', 'title': '读取字幕', 'status': 'done'},
            {'id': '2', 'title': '生成总结', 'status': 'in_progress', 'note': '进行中'},
          ],
        },
        callbacks: cb,
        allowWrite: false,
        allowSubagent: false,
        allowBurst: false,
      );
      expect(jsonDecode(planOut.text)['done'], 1);
      expect(capturedPlan.length, 2);
      expect(ctr.currentPlanSteps.length, 2);

      // Cron schedule tool: create -> list -> toggle -> run_now (graceful skip w/o key) -> delete
      final createRes = await tools.execute(
        toolName: 'schedule_agent_task',
        arguments: {
          'action': 'create',
          'name': '单测定时任务',
          'prompt': '检查热门列表',
          'interval_minutes': 15,
        },
        callbacks: cb,
        allowWrite: true,
        allowSubagent: false,
        allowBurst: false,
      );
      final taskId = jsonDecode(createRes.text)['task']['id'] as String;
      expect(ctr.scheduledTasks.any((t) => t.id == taskId), isTrue);

      final listRes = await tools.execute(
        toolName: 'schedule_agent_task',
        arguments: {'action': 'list'},
        callbacks: cb,
        allowWrite: false,
        allowSubagent: false,
        allowBurst: false,
      );
      expect(jsonDecode(listRes.text)['count'], 1);

      final runRes = await tools.execute(
        toolName: 'schedule_agent_task',
        arguments: {'action': 'run_now', 'id': taskId},
        callbacks: cb,
        allowWrite: true,
        allowSubagent: false,
        allowBurst: false,
      );
      final runJson = jsonDecode(runRes.text) as Map<String, dynamic>;
      expect(runJson['success'], isTrue);
      expect(runJson['summary']?.toString(), contains('未配置可用模型'));

      final toggleRes = await tools.execute(
        toolName: 'schedule_agent_task',
        arguments: {'action': 'toggle', 'id': taskId, 'enabled': false},
        callbacks: cb,
        allowWrite: true,
        allowSubagent: false,
        allowBurst: false,
      );
      expect(jsonDecode(toggleRes.text)['enabled'], isFalse);
      expect(ctr.scheduledTasks.firstWhere((t) => t.id == taskId).enabled, isFalse);

      await tools.execute(
        toolName: 'schedule_agent_task',
        arguments: {'action': 'delete', 'id': taskId},
        callbacks: cb,
        allowWrite: true,
        allowSubagent: false,
        allowBurst: false,
      );
      expect(ctr.scheduledTasks.where((t) => t.id == taskId), isEmpty);

      // Self-authoring custom skill: save -> verify -> delete
      final saveSkillRes = await tools.execute(
        toolName: 'manage_custom_skill',
        arguments: {
          'action': 'save',
          'name': 'unit-test-skill',
          'description': '单元测试自定义技能',
          'instructions': '1. 先查数据\n2. 再做对比结论',
        },
        callbacks: cb,
        allowWrite: true,
        allowSubagent: false,
        allowBurst: false,
      );
      expect(jsonDecode(saveSkillRes.text)['success'], isTrue);
      expect(ctr.skillRegistry.findByName('unit-test-skill'), isNotNull);

      final delSkillRes = await tools.execute(
        toolName: 'manage_custom_skill',
        arguments: {'action': 'delete', 'name': 'unit-test-skill'},
        callbacks: cb,
        allowWrite: true,
        allowSubagent: false,
        allowBurst: false,
      );
      expect(jsonDecode(delSkillRes.text)['success'], isTrue);
      expect(ctr.skillRegistry.findByName('unit-test-skill'), isNull);

      // Headless theme toggle + PiP / Mini-window graceful responses + prompt check
      final themeOut = await tools.execute(
        toolName: 'bili_control_client',
        arguments: {'command': 'toggle_theme', 'theme_mode': 'dark'},
        callbacks: cb,
        allowWrite: true,
        allowSubagent: false,
        allowBurst: false,
      );
      expect(jsonDecode(themeOut.text)['theme_mode'], 'dark');

      final pipOut = await tools.execute(
        toolName: 'bili_control_client',
        arguments: {'command': 'enter_pip'},
        callbacks: cb,
        allowWrite: true,
        allowSubagent: false,
        allowBurst: false,
      );
      expect(pipOut.isError, isFalse);

      final prompt = AgentPrompts.buildCoreSystemPrompt(
        config: const AutonomousConfig(),
        availableSkills: const [],
        recentMemories: const [],
        isAutonomousTurn: false,
      );
      expect(prompt, contains('update_plan'));
      expect(prompt, contains('workspace_write_file'));
      expect(prompt, contains('schedule_agent_task'));
      expect(prompt, contains('manage_custom_skill'));
    });
  });
}
