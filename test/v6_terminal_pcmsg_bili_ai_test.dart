import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data' show Uint8List;

import 'package:PiliPlus/ai_agent/container/container_models.dart';
import 'package:PiliPlus/ai_agent/container/debian_container_service.dart';
import 'package:PiliPlus/common/widgets/ai_account_badge.dart';
import 'package:PiliPlus/http/init.dart';
import 'package:PiliPlus/models/common/theme/ui_design_style.dart';
import 'package:PiliPlus/models/member/info.dart';
import 'package:PiliPlus/models/user/info.dart';
import 'package:PiliPlus/models_new/space/space/card.dart';
import 'package:PiliPlus/models_new/space/space/data.dart';
import 'package:PiliPlus/models_new/space/space/sys_notice.dart';
import 'package:PiliPlus/pages/ai_agent/widgets/container_terminal.dart';
import 'package:PiliPlus/pages/whisper/view.dart';
import 'package:PiliPlus/services/account_service.dart';
import 'package:PiliPlus/services/ai_account_flag_service.dart';
import 'package:PiliPlus/services/msg_notice_service.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/design_style.dart';
import 'package:PiliPlus/utils/path_utils.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/theme_utils.dart';
import 'package:dio/dio.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hive_ce/hive.dart';
import 'package:material_ui/material_ui.dart';

class _MockDioAdapter implements HttpClientAdapter {
  _MockDioAdapter(this.handler);

  final FutureOr<ResponseBody> Function(RequestOptions options) handler;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async =>
      handler(options);

  @override
  void close({bool force = false}) {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tempDir;

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('pili_v6_tests_');
    appSupportDirPath = tempDir.path;
    tmpDirPath = tempDir.path;
    Hive.init(tempDir.path);
    GStorage.regAdapter();
    GStorage.userInfo = await Hive.openBox<UserInfoData>(
      'userInfo',
      bytes: Uint8List(0),
    );
    GStorage.historyWord = await Hive.openBox<dynamic>(
      'historyWord',
      bytes: Uint8List(0),
    );
    GStorage.localCache = await Hive.openBox<dynamic>(
      'localCache',
      bytes: Uint8List(0),
    );
    GStorage.setting = await Hive.openBox<dynamic>(
      'setting',
      bytes: Uint8List(0),
    );
    GStorage.video = await Hive.openBox<dynamic>(
      'video',
      bytes: Uint8List(0),
    );
    GStorage.watchProgress = await Hive.openBox<int>(
      'watchProgress',
      bytes: Uint8List(0),
    );
    await Accounts.init();
    await GStorage.setting.put(SettingBoxKey.enableNoticePolling, false);
    Get.testMode = true;
    Get.put(AccountService(), permanent: true);
    Get.put(MessageNoticeService(), permanent: true);
    Request();
    Request.dio.httpClientAdapter = _MockDioAdapter(
      (_) => ResponseBody.fromString(
        jsonEncode({'code': -400, 'message': 'offline_test'}),
        200,
        headers: {
          Headers.contentTypeHeader: ['application/json; charset=utf-8'],
        },
      ),
    );
  });

  tearDown(() async {
    DebianContainerService.testExecutorOverride = null;
    AiAccountFlagService.testFetcherOverride = null;
    AiAccountFlagService.instance.resetForTest();
    await DebianContainerService.instance.setEnabled(false);
    await AppDesign.setStyle(UiDesignStyle.material);
  });

  group('Container Multi-Session Terminal & ANSI Parser', () {
    test('tracks persistent cwd/env across commands and manages multiple sessions', () async {
      final svc = DebianContainerService.instance;
      await svc.setEnabled(true);

      final recordedCwds = <String?>[];
      final recordedEnvs = <Map<String, String>>[];
      DebianContainerService.testExecutorOverride = (
        cmd, {
        env = const {},
        timeout = const Duration(seconds: 60),
        workingDir,
      }) async {
        recordedCwds.add(workingDir);
        recordedEnvs.add(env);
        return ContainerExecResult(
          exitCode: 0,
          stdout: 'cwd=$workingDir|FOO=${env['FOO'] ?? ''}|cmd=$cmd',
          stderr: '',
          durationMs: 2,
          backendUsed: 'mock',
        );
      };

      final s1 = svc.activeTerminalSession;
      await svc.runTerminalCommand('cd /', sessionId: s1.id);
      expect(svc.activeTerminalSession.workingDir, '/');

      await svc.runTerminalCommand(
        'export FOO=bar && ls -la',
        sessionId: s1.id,
      );
      expect(recordedCwds.last, '/');
      await svc.runTerminalCommand('env', sessionId: s1.id);
      expect(recordedEnvs.last['FOO'], 'bar');

      // 新建第二个会话应拥有独立目录与环境，不与会话 #1 串台
      final s2 = svc.createTerminalSession(
        title: '构建日志',
        workingDir: '/root/workspace',
      );
      expect(svc.activeTerminalSession.id, s2.id);
      expect(svc.activeTerminalSession.title, '构建日志');
      expect(svc.activeTerminalSession.workingDir, '/root/workspace');

      svc.renameTerminalSession(s2.id, 'ACP 调试');
      expect(svc.activeTerminalSession.title, 'ACP 调试');

      await svc.restartTerminalSession(s1.id);
      final s1AfterRestart = svc.terminalSessions.firstWhere(
        (e) => e.id == s1.id,
      );
      expect(s1AfterRestart.sessionEnv, isEmpty);

      await svc.closeTerminalSession(s2.id);
      expect(svc.terminalSessions.any((e) => e.id == s2.id), isFalse);
    });

    test('decodes Chinese UTF-16LE without BOM and parses ANSI SGR colors', () {
      // 无 BOM 纯中文 UTF-16LE ("测试")，验证不会退化成乱码
      const chinese = '没有已安装的发行版';
      final utf16Bytes = <int>[];
      for (final unit in chinese.codeUnits) {
        utf16Bytes
          ..add(unit & 0xFF)
          ..add((unit >> 8) & 0xFF);
      }
      expect(
        DebianContainerService.decodeWslBytesForTest(utf16Bytes),
        chinese,
      );

      final spans = TerminalAnsiParser.parseLine(
        '\x1B[1;32mOK\x1B[0m plain \x1B[38;5;208morange\x1B[0m',
        const TextStyle(color: Colors.white),
      );
      expect(spans.map((s) => s.text).join(), 'OK plain orange');
      expect(spans.first.style?.fontWeight, FontWeight.w700);
      expect(spans.first.style?.color, const Color(0xFF4ADE80));
    });

    testWidgets('ContainerTerminalPanel supports tab switching and command execution', (
      tester,
    ) async {
      final svc = DebianContainerService.instance;
      await svc.setEnabled(true);
      DebianContainerService.testExecutorOverride = (
        cmd, {
        env = const {},
        timeout = const Duration(seconds: 60),
        workingDir,
      }) async =>
          ContainerExecResult(
            exitCode: 0,
            stdout: 'ran:$cmd@$workingDir',
            stderr: '',
            durationMs: 1,
          );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: ContainerTerminalPanel(service: svc),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('新建会话'));
      await tester.pumpAndSettle();
      expect(svc.terminalSessions.length, greaterThanOrEqualTo(2));

      await tester.enterText(find.byType(TextField), 'pwd');
      await tester.tap(find.text('执行'));
      await tester.pumpAndSettle();
      expect(find.textContaining('ran:pwd'), findsOneWidget);
    });
  });

  group('Button & Nav Indicator Radii', () {
    test('Material & Miuix buttons and nav indicators use crisp rounded corners instead of StadiumBorder', () async {
      final scheme = ColorScheme.fromSeed(seedColor: const Color(0xFF00877D));

      for (final style in [
        UiDesignStyle.material,
        UiDesignStyle.miuix,
        UiDesignStyle.fluent,
      ]) {
        await AppDesign.setStyle(style);
        final theme = ThemeUtils.getThemeData(
          colorScheme: scheme,
          isDynamic: false,
          isDark: true,
        );
        final tokens = theme.extension<AppDesignTokens>()!;
        expect(tokens.controlRadius, lessThanOrEqualTo(10.0));
        expect(tokens.navRadius, lessThanOrEqualTo(12.0));

        final filledShape = theme.filledButtonTheme.style?.shape?.resolve({});
        final outlinedShape = theme.outlinedButtonTheme.style?.shape?.resolve({});
        expect(filledShape, isNot(isA<StadiumBorder>()));
        expect(outlinedShape, isNot(isA<StadiumBorder>()));
        expect(theme.navigationBarTheme.indicatorShape, isNot(isA<StadiumBorder>()));
      }
    });
  });

  group('PC Master-Detail Messages Layout', () {
    testWidgets('renders left master pane + right detail pane on desktop width and allows category switch', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1280, 820);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        GetMaterialApp(
          builder: FlutterSmartDialog.init(),
          home: const WhisperPage(),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('PC 消息工作台'), findsOneWidget);
      expect(find.text('回复我的'), findsAtLeastNWidgets(1));
      expect(find.text('@我'), findsAtLeastNWidgets(1));
      expect(find.text('系统通知'), findsAtLeastNWidgets(1));
      expect(find.text('筛选私信或摘要...'), findsOneWidget);

      await tester.tap(find.text('系统通知').first);
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('PC 消息工作台'), findsNothing);
      expect(find.text('系统通知'), findsAtLeastNWidgets(1));

      // 窄屏（手机竖屏）应保留传统单栏顶部四宫格交互而非分栏占位
      tester.view.physicalSize = const Size(390, 844);
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('PC 消息工作台'), findsNothing);
      await tester.pump(const Duration(seconds: 3));
      await SmartDialog.dismiss();
    });
  });

  group('Bilibili Web AI Account Marking Adaptation', () {
    test('parses real Bilibili /x/space/wbi/acc/info sys_notice & relaxed space_tag', () {
      final model = MemberInfoModel.fromJson({
        'mid': 3747574487977083,
        'name': '小琰琰大肥鱼版',
        'level': 2,
        'sign': '一只住在电脑里的小鱼',
        'vip': {'type': 0, 'status': 0},
        'sys_notice': {
          'id': 78,
          'content': '此账号疑为AI账号，请注意甄别内容真实性',
          'url': '',
          'notice_type': 1,
          'icon': 'https://i0.hdslb.com/bfs/space/7a89f7ed04b98458b23863846bd2539a90ff1153.png',
          'text_color': '#FFB112',
          'bg_color': '#FFF3DB',
        },
      });
      expect(model.sysNotice, isNotNull);
      expect(model.sysNotice!.id, 78);
      expect(model.sysNotice!.isAiAccountNotice, isTrue);
      expect(
        model.sysNotice!.content,
        '此账号疑为AI账号，请注意甄别内容真实性',
      );

      final normalModel = MemberInfoModel.fromJson({
        'mid': 123,
        'name': '普通用户',
        'vip': {'type': 0, 'status': 0},
        'sys_notice': <String, dynamic>{},
      });
      expect(normalModel.sysNotice, isNull);

      final spaceData = SpaceData.fromJson({
        'sys_notice': {
          'id': 78,
          'content': '此账号疑为AI账号，请注意甄别内容真实性',
        },
        'card': {
          'mid': '1967026720',
          'name': '颗流星-大肥鱼版',
          'space_tag': [
            {'type': 'ai_account', 'title': 'AI账号'},
            {'type': 'location', 'title': 'IP属地：上海'},
          ],
        },
      });
      expect(spaceData.card, isA<SpaceCard>());
      expect(spaceData.sysNotice?.isAiAccountNotice, isTrue);
      expect(spaceData.card?.spaceTag?.length, 2);
      expect(spaceData.card?.hasAiSpaceTag, isTrue);
    });

    test('AiAccountFlagService records, caches, deduplicates, and separates official vs self-declared flags', () async {
      final svc = AiAccountFlagService.instance;
      var fetchCount = 0;
      AiAccountFlagService.testFetcherOverride = (mid) async {
        fetchCount++;
        if (mid == 3747583335861204) {
          return MemberInfoModel(
            mid: mid,
            name: '诺艾尔-大肥鱼版本',
            sysNotice: const SpaceSysNotice(
              id: 78,
              content: '此账号疑为AI账号，请注意甄别内容真实性',
              noticeType: 1,
            ),
          );
        }
        return null;
      };

      final flagged = await svc.ensureChecked(3747583335861204);
      expect(flagged?.isOfficialAiFlag, isTrue);
      expect(flagged?.displayLabel, 'AI账号');
      await svc.ensureChecked(3747583335861204);
      expect(fetchCount, 1);

      final snippet = svc.recordProfileSnippet(
        mid: 998877,
        name: '普通昵称',
        sign: '此账号为AI账号 @主人',
      );
      expect(snippet?.isOfficialAiFlag, isFalse);
      expect(snippet?.isSelfDeclaredAi, isTrue);
      expect(snippet?.displayLabel, '自述AI');
    });

    testWidgets('SpaceNoticeBanner and AiAccountBadge render Bilibili AI account warning cleanly', (
      tester,
    ) async {
      const notice = SpaceSysNotice(
        id: 78,
        content: '此账号疑为AI账号，请注意甄别内容真实性',
        noticeType: 1,
        textColor: '#FFB112',
        bgColor: '#FFF3DB',
      );
      final flag = AiAccountFlagInfo(
        mid: 3747574487977083,
        isOfficialAiFlag: true,
        officialNotice: notice,
        updatedAtMs: 1,
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.dark(),
          home: Scaffold(
            body: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AiAccountBadge(flag: flag, compact: false),
                const SpaceNoticeBanner(notice: notice),
              ],
            ),
          ),
        ),
      );

      expect(find.text('AI账号'), findsOneWidget);
      expect(find.text('此账号疑为AI账号，请注意甄别内容真实性'), findsOneWidget);
    });
  });
}
