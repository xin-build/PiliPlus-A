import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data' show Uint8List;

import 'package:PiliPlus/ai_agent/container/container_models.dart';
import 'package:PiliPlus/ai_agent/container/debian_container_service.dart';
import 'package:PiliPlus/ai_agent/models/agent_models.dart';
import 'package:PiliPlus/ai_agent/prompts/agent_prompts.dart';
import 'package:PiliPlus/ai_agent/runtime/agent_runtime.dart';
import 'package:PiliPlus/common/widgets/ai_account_badge.dart';
import 'package:PiliPlus/common/widgets/custom_icon.dart';
import 'package:PiliPlus/common/widgets/share/analytics_share_poster.dart';
import 'package:PiliPlus/http/init.dart';
import 'package:PiliPlus/http/share.dart';
import 'package:PiliPlus/models/common/theme/ui_design_style.dart';
import 'package:PiliPlus/models/member/info.dart';
import 'package:PiliPlus/models/user/info.dart';
import 'package:PiliPlus/models_new/mall/mall_models.dart';
import 'package:PiliPlus/models_new/search/search_trending/list.dart';
import 'package:PiliPlus/models_new/space/space/card.dart';
import 'package:PiliPlus/models_new/space/space/data.dart';
import 'package:PiliPlus/models_new/space/space/pr_info.dart';
import 'package:PiliPlus/models_new/space/space/sys_notice.dart';
import 'package:PiliPlus/pages/ai_agent/widgets/container_terminal.dart';
import 'package:PiliPlus/pages/search/widgets/hot_keyword.dart';
import 'package:PiliPlus/pages/whisper/view.dart';
import 'package:PiliPlus/plugin/pl_player/models/speed_lock_hint.dart';
import 'package:PiliPlus/plugin/pl_player/widgets/speed_lock_arrows.dart';
import 'package:PiliPlus/services/account_service.dart';
import 'package:PiliPlus/services/ai_account_flag_service.dart';
import 'package:PiliPlus/services/msg_notice_service.dart';
import 'package:PiliPlus/services/share_card_service.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/app_theme_icons.dart';
import 'package:PiliPlus/utils/design_style.dart';
import 'package:PiliPlus/utils/motion_utils.dart';
import 'package:PiliPlus/utils/path_utils.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:PiliPlus/utils/theme_utils.dart';
import 'package:dio/dio.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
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

  group('Round-2 Regressions: WSL Path, Virtual Keys, SearchBox, AI Queue & Miuix/Fluent Fidelity', () {
    test('ContainerConfig persists wslInstallPath & DebianContainerService resolves target dir cleanly', () {
      const cfg = ContainerConfig(
        wslDistroName: 'PiliPlus-Debian',
        wslInstallPath: r'D:\WSLStorage',
      );
      final roundTrip = ContainerConfig.fromJson(cfg.toJson());
      expect(roundTrip.wslInstallPath, r'D:\WSLStorage');

      final svc = DebianContainerService.instance;
      expect(
        svc.resolveWslDistroDirFor(cfg, 'PiliPlus-Debian'),
        contains('PiliPlus-Debian'),
      );
      final directCfg = ContainerConfig(
        wslDistroName: 'PiliPlus-Debian',
        wslInstallPath: r'D:\WSLStorage\PiliPlus-Debian',
      );
      expect(
        svc.resolveWslDistroDirFor(directCfg, 'PiliPlus-Debian'),
        r'D:\WSLStorage\PiliPlus-Debian',
      );
    });

    test('installAntigravityInContainer uses official native installer instead of npm @google/antigravity', () async {
      final svc = DebianContainerService.instance;
      final ran = <String>[];
      DebianContainerService.testExecutorOverride = (
        cmd, {
        env = const {},
        timeout = const Duration(seconds: 60),
        workingDir,
      }) async {
        ran.add(cmd);
        return const ContainerExecResult(
          exitCode: 0,
          stdout: 'agy 1.5.30',
          stderr: '',
          durationMs: 10,
          backendUsed: 'mock',
        );
      };
      await svc.setEnabled(true);
      final rootEtc = Directory('${svc.rootfsDir}${Platform.pathSeparator}etc')
        ..createSync(recursive: true);
      File('${rootEtc.path}${Platform.pathSeparator}os-release')
          .writeAsStringSync('ID=debian\n');
      await svc.startContainer();

      final installRes = await svc.installAntigravityInContainer();
      expect(installRes.ok, isTrue);
      expect(ran.any((c) => c.contains('antigravity.google/cli/install.sh')), isTrue);
      expect(ran.any((c) => c.contains('npm install -g')), isFalse);
    });

    test('AiAccountFlagService parses prInfo, defaults autoProbe true, and resolves >2 queued probes without dropping', () async {
      expect(Pref.autoProbeReplyAiAccount, isTrue);
      final svc = AiAccountFlagService.instance;

      // prInfo on SpaceCard should record official AI flag without needing web /acc/info
      final fromPr = svc.recordSpaceData(
        SpaceData(
          card: SpaceCard(
            mid: '3747574756411841',
            name: '汐光与星汐',
            prInfo: SpacePrInfo(
              '此账号疑为AI账号，请注意甄别内容真实性',
              '',
              '',
              '',
              '#FFB112',
              '#FFF3DB',
              '#FFB112',
              '#FFF3DB',
            ),
          ),
        ),
      );
      expect(fromPr?.isOfficialAiFlag, isTrue);

      // Concurrent batch of 6 comment authors must ALL resolve via queue (>2 concurrency limit)
      final checkedMids = <int>[];
      AiAccountFlagService.testFetcherOverride = (mid) async {
        await Future<void>.delayed(const Duration(milliseconds: 12));
        checkedMids.add(mid);
        return MemberInfoModel(
          mid: mid,
          name: 'User$mid',
          sysNotice: mid.isEven
              ? const SpaceSysNotice(
                  id: 78,
                  content: '此账号疑为AI账号，请注意甄别内容真实性',
                  noticeType: 1,
                )
              : null,
        );
      };

      // Even if recordProfileSnippet ran first, checkedOfficialAtMs==0 allows probing official notice
      svc.recordProfileSnippet(
        mid: 1002,
        name: 'User1002',
        sign: '此账号为 AI 智能体账号',
      );
      final results = await Future.wait([
        for (final id in [1001, 1002, 1003, 1004, 1005, 1006])
          svc.ensureChecked(id),
      ]);
      expect(checkedMids.toSet(), {1001, 1002, 1003, 1004, 1005, 1006});
      expect(results[1]?.isOfficialAiFlag, isTrue);
      expect(results[3]?.isOfficialAiFlag, isTrue);
      expect(results[5]?.isOfficialAiFlag, isTrue);
    });

    testWidgets('ContainerTerminalPanel virtual key strip toggles and inserts characters on mobile width', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final svc = DebianContainerService.instance;
      await svc.setEnabled(true);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: ContainerTerminalPanel(service: svc),
            ),
          ),
        ),
      );

      expect(find.text('Esc'), findsOneWidget);
      expect(find.text('Ctrl'), findsOneWidget);
      expect(find.text('/'), findsOneWidget);
      expect(find.text('^C'), findsOneWidget);

      await tester.ensureVisible(find.text('/'));
      await tester.tap(find.text('/'));
      await tester.ensureVisible(find.text('~'));
      await tester.tap(find.text('~'));
      await tester.pump();
      final tf = tester.widget<TextField>(find.byType(TextField));
      expect(tf.controller?.text, '/~');
    });

    testWidgets('SpeedLockOverlay compact mode renders visibly smaller pill on mobile', (
      tester,
    ) async {
      const hint = SpeedLockHintState(
        phase: SpeedLockPhase.swipingUp,
        progress: 0.4,
        speed: 2.0,
      );
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: Center(
              child: SpeedLockOverlay(state: hint, compact: true),
            ),
          ),
        ),
      );
      final compactSize = tester.getSize(find.byType(SpeedLockOverlay));

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: Center(
              child: SpeedLockOverlay(state: hint, compact: false),
            ),
          ),
        ),
      );
      final normalSize = tester.getSize(find.byType(SpeedLockOverlay));
      expect(compactSize.height, lessThan(normalSize.height));
      expect(compactSize.width, lessThan(normalSize.width));
    });

    testWidgets('DesignSearchBox defaults to search icon and updates clear button reactively', (
      tester,
    ) async {
      final ctr = TextEditingController();
      addTearDown(ctr.dispose);
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeUtils.getThemeData(
            colorScheme: ColorScheme.fromSeed(seedColor: Colors.teal),
            isDynamic: false,
            isDark: true,
          ),
          home: Scaffold(
            body: Center(
              child: DesignSearchBox(
                controller: ctr,
                hintText: '搜索关键词',
              ),
            ),
          ),
        ),
      );

      final icon = tester.widget<DesignThemeIcon>(find.byType(DesignThemeIcon).first);
      expect(icon.role, AppIconRole.search);
      expect(find.byTooltip('清空'), findsNothing);

      await tester.enterText(find.byType(TextField), 'flutter');
      await tester.pump();
      expect(find.byTooltip('清空'), findsOneWidget);

      await tester.tap(find.byTooltip('清空'));
      await tester.pump();
      expect(ctr.text, isEmpty);
    });

    test('Miuix & Fluent tokens match OSS HyperOS/WinUI specs and Miuix switch has no checkmark', () async {
      final scheme = ColorScheme.fromSeed(seedColor: const Color(0xFF00877D));
      await AppDesign.setStyle(UiDesignStyle.miuix);
      final miuixDark = ThemeUtils.getThemeData(
        colorScheme: scheme,
        isDynamic: false,
        isDark: true,
      );
      final miuixTokens = miuixDark.extension<AppDesignTokens>()!;
      expect(miuixTokens.cardColor, const Color(0xFF242424));
      expect(miuixTokens.hairlineColor, const Color(0xFF393939));
      expect(miuixTokens.cardRadius, 16.0);
      expect(
        miuixDark.switchTheme.thumbIcon?.resolve({WidgetState.selected}),
        isNull,
      );
    });

    testWidgets('Coin icon restores original FontAwesomeIcons.b across all themes', (
      tester,
    ) async {
      expect(AppThemeIcons.materialFor(AppIconRole.coin), FontAwesomeIcons.b);
      expect(AppThemeIcons.cupertinoFor(AppIconRole.coin), FontAwesomeIcons.b);
      expect(AppThemeIcons.materialFor(AppIconRole.coin), isNot(CustomIcons.identifier_circle));

      for (final style in UiDesignStyle.values) {
        await AppDesign.setStyle(style);
        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeUtils.getThemeData(
              colorScheme: ColorScheme.fromSeed(seedColor: Colors.teal),
              isDynamic: false,
              isDark: true,
            ),
            home: const Scaffold(
              body: Center(
                child: DesignThemeIcon(role: AppIconRole.coin, selected: true),
              ),
            ),
          ),
        );
        expect(find.byIcon(FontAwesomeIcons.b), findsOneWidget);
      }
    });

    testWidgets('SliverHotKeyword wraps _HotKeywordGrid in SliverToBoxAdapter and DesignTabBar tracks dynamic width', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CustomScrollView(
              slivers: [
                SliverHotKeyword(
                  hotSearchList: [
                    SearchTrendingItemModel(keyword: 'Flutter', showName: 'Flutter 3.47'),
                    SearchTrendingItemModel(keyword: 'Rust', showName: 'Rust 异步实战'),
                  ],
                  onClick: (_) {},
                ),
              ],
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      expect(find.text('Flutter 3.47'), findsOneWidget);
      expect(find.text('Rust 异步实战'), findsOneWidget);

      final countObs = (-1).obs;
      await tester.pumpWidget(
        MaterialApp(
          home: DefaultTabController(
            length: 2,
            child: Scaffold(
              body: DesignTabBar(
                isScrollable: true,
                tabs: [
                  Tab(
                    child: Obx(
                      () => Text('综合${countObs.value >= 0 ? ' ${countObs.value}+' : ''}'),
                    ),
                  ),
                  const Tab(text: '番剧'),
                ],
              ),
            ),
          ),
        ),
      );
      countObs.value = 99;
      await tester.pumpAndSettle();
      expect(find.text('综合 99+'), findsOneWidget);
    });

    test('Terminal stripAnsi, custom virtual key config, and su user stack work cleanly', () async {
      expect(
        TerminalAnsiParser.stripAnsi('\x1B[1;32mSuccess\x1B[0m \x1B[31mDone\x1B[0m'),
        'Success Done',
      );
      final cfg = const ContainerConfig(
        virtualKeyTwoRows: true,
        terminalPageSize: 160,
        customVirtualKeys: [
          TerminalVirtualKeySpec(
            id: 'k1',
            label: 'whoami',
            payload: 'whoami',
            autoSubmit: true,
          ),
        ],
      );
      final roundTrip = ContainerConfig.fromJson(cfg.toJson());
      expect(roundTrip.virtualKeyTwoRows, isTrue);
      expect(roundTrip.terminalPageSize, 160);
      expect(roundTrip.customVirtualKeys.first.label, 'whoami');

      final svc = DebianContainerService.instance;
      await svc.setEnabled(true);
      DebianContainerService.testExecutorOverride = (
        cmd, {
        env = const {},
        timeout = const Duration(seconds: 60),
        workingDir,
      }) async =>
          const ContainerExecResult(
            exitCode: 0,
            stdout: 'nobody:/nonexistent',
            stderr: '',
            durationMs: 1,
          );
      final s = svc.createTerminalSession(title: 'su-test');
      await svc.runTerminalCommand('su nobody', sessionId: s.id);
      expect(svc.activeTerminalSession.currentUser, 'nobody');
      expect(svc.activeTerminalSession.userStack, contains('root'));
      await svc.runTerminalCommand('exit', sessionId: s.id);
      expect(svc.activeTerminalSession.currentUser, 'root');
      await svc.closeTerminalSession(s.id);
    });

    test('MallOrderItem, MallOrderDetailData, PredictiveBack, AgentPrompts, and ShareCardService regressions', () async {
      final listOrder = MallOrderItem.fromJson({
        'order_id': 8001,
        'showMoneyDesc': '1件商品 合计:',
        'pay_money': 5800,
        'status_name': '已完成',
      });
      expect(listOrder.totalMoneyDesc, '¥58.00');

      final noPriceOrder = MallOrderItem.fromJson({
        'order_id': 8002,
        'showMoneyDesc': '1件商品 合计:',
      });
      expect(noPriceOrder.totalMoneyDesc, isEmpty);

      final detailOrder = MallOrderDetailData.fromJson({
        'vo': {
          'orderId': 8001,
          'showMoneyDesc': '1件商品 合计:',
          'orderBasic': {'payMoney': 1990},
        },
      });
      expect(detailOrder.totalMoneyDesc, '¥19.90');

      expect(Pref.motionPredictiveBack, isTrue);
      expect(Pref.motionEdgeSwipeBack, isTrue);
      expect(AppMotion.predictiveBackEnabled, isTrue);

      final prompt = AgentPrompts.buildCoreSystemPrompt(
        config: const AutonomousConfig(),
        availableSkills: const [],
        recentMemories: const [],
        isAutonomousTurn: false,
        selfMid: 42,
        selfName: '测试UP主',
        liveClientSnapshot: const {
          'self_name': '测试UP主',
          'session_summary': '会话1',
          'cron_summary': '1个任务',
          'sandbox_summary': '直通模式',
          'container_summary': '运行中',
          'proxy_summary': '运行中',
        },
        hasContainerEnabled: true,
        hasProxyEnabled: true,
      );
      expect(prompt, contains('测试UP主'));
      expect(prompt, contains('虚拟 Debian Linux 容器已启用'));
      expect(prompt, contains('内置代理引擎已就绪'));
      expect(AgentPromptPresets.allSlashAndWelcomePresets, isNotEmpty);
      expect(AgentRuntime.estimateCostUsd('acp-default', 5000, 1000), 0.0);
      expect(
        AgentRuntime.estimateCostUsd('claude-3-5-sonnet', 1000000, 0),
        greaterThan(2.5),
      );

      final cardRes = await ShareCardService.shareToOfficialChannel(
        channel: ShareHttp.channelWeixinMoment,
        bvid: 'BV1xx411c7mD',
        title: '测试分享标题',
        fallbackUrl: 'https://www.bilibili.com/video/BV1xx411c7mD',
        coverUrl: 'https://i0.hdslb.com/bfs/archive/test.jpg',
      );
      expect(cardRes.card, isNotNull);
      expect(
        ShareCardService.buildDesktopQqConnectUrl(cardRes.card!),
        contains('connect.qq.com/widget/shareqq/index.html'),
      );

      final posterBarData = const AnalyticsSharePosterData(
        badge: '测试战报',
        title: '互动比例验证',
        subtitle: '9.56% vs 18.50%',
        metrics: [AnalyticsPosterMetric(label: '播放', value: '1000')],
        bars: [
          AnalyticsPosterBar(
            label: '点赞率',
            ratio: 9.56 / 18.50,
            valueText: '9.56%',
          ),
          AnalyticsPosterBar(
            label: '总互动',
            ratio: 1.0,
            valueText: '18.50%',
          ),
        ],
        filePrefix: 'test_poster',
      );
      expect(
        posterBarData.bars[0].ratio,
        lessThan(posterBarData.bars[1].ratio * 0.6),
      );
    });

    test('AI Agent session recycle bin and container PATH export work cleanly', () async {
      final svc = DebianContainerService.instance;
      final env = svc.buildContainerEnv();
      expect(env['PATH'], contains('/root/.local/bin'));
      expect(env['PATH'], contains('/root/.antigravity/bin'));

      final ctr = AiAgentController();
      await ctr.ensureReady();
      ctr.createNewSession('测试回收站会话 A');
      final aId = ctr.activeSessionId.value;
      ctr.createNewSession('测试回收站会话 B');
      final bId = ctr.activeSessionId.value;

      final trashedA = ctr.deleteSession(aId);
      expect(trashedA, isNotNull);
      expect(trashedA!.deletedAtMs, isNotNull);
      expect(ctr.sessions.any((s) => s.id == aId), isFalse);
      expect(ctr.trashedSessions.any((s) => s.id == aId), isTrue);

      final restoredA = ctr.restoreTrashedSession(aId);
      expect(restoredA, isNotNull);
      expect(restoredA!.deletedAtMs, isNull);
      expect(ctr.activeSessionId.value, aId);
      expect(ctr.trashedSessions.any((s) => s.id == aId), isFalse);

      ctr.deleteSession(aId);
      ctr.deleteSession(bId);
      expect(ctr.trashedSessions.length, greaterThanOrEqualTo(2));

      ctr.purgeTrashedSession(aId);
      expect(ctr.trashedSessions.any((s) => s.id == aId), isFalse);

      final emptyCount = ctr.emptySessionTrash();
      expect(emptyCount, greaterThanOrEqualTo(1));
      expect(ctr.trashedSessions, isEmpty);

      ctr.deleteSession(ctr.activeSession.id);
      ctr.restoreAllTrashedSessions();
      expect(ctr.sessions, isNotEmpty);
    });
  });
}
