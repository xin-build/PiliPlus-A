import 'dart:convert';
import 'dart:typed_data';

import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/update.dart';
import 'package:dio/dio.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hive_ce/hive.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    GStorage.setting = await Hive.openBox('update_test_setting', bytes: Uint8List(0));
  });

  tearDown(() {
    Update.testFetcher = null;
    Update.testCurrentVersionLoader = null;
  });

  tearDownAll(Hive.close);

  group('Update release parsing, semver comparison & asset matching', () {
    test('parseSemverParts & extractReleaseBuildCode handle real GitHub tag formats', () {
      expect(Update.parseSemverParts('v2.1.6.3'), [2, 1, 6, 3]);
      expect(Update.parseSemverParts('2.3.0+37'), [2, 3, 0]);
      expect(Update.parseSemverParts('2.1.6.3-34480981f+28'), [2, 1, 6, 3]);
      expect(Update.parseSemverParts('SNAPSHOT'), isEmpty);

      expect(
        Update.extractReleaseBuildCode({
          'tag_name': 'v2.1.6.3',
          'assets': [
            {'name': 'PiliPlus_windows_2.1.6.3+28_x64_setup.exe'},
          ],
        }),
        28,
      );
    });

    test('isSameOrNewer accurately compares multi-part versions and build codes', () {
      expect(
        Update.isSameOrNewer(
          latestTag: 'v2.1.6.3',
          latestBuildCode: 28,
          currentVersion: '2.3.0',
          currentBuildCode: 37,
        ),
        isTrue,
      );
      expect(
        Update.isSameOrNewer(
          latestTag: 'v2.3.1',
          latestBuildCode: 40,
          currentVersion: '2.3.0',
          currentBuildCode: 37,
        ),
        isFalse,
      );
      expect(
        Update.isSameOrNewer(
          latestTag: 'v2.3.0',
          latestBuildCode: 38,
          currentVersion: '2.3.0',
          currentBuildCode: 37,
        ),
        isFalse,
      );
      expect(
        Update.isSameOrNewer(
          latestTag: 'v2.3.0',
          latestBuildCode: 37,
          currentVersion: '2.3.0',
          currentBuildCode: 37,
        ),
        isTrue,
      );
    });

    test('pickLatestRelease decodes raw JSON string, skips drafts & handles rate limits', () {
      final rawString = jsonEncode([
        {'tag_name': 'v9.9.9-draft', 'draft': true, 'prerelease': false},
        {'tag_name': 'v2.4.0-rc1', 'draft': false, 'prerelease': true},
        {'tag_name': 'v2.3.5', 'draft': false, 'prerelease': false},
      ]);
      final res = Update.pickLatestRelease(rawString, statusCode: 200);
      expect(res.errorMessage, isNull);
      expect(res.release?['tag_name'], 'v2.3.5');

      final rateLimited = Update.pickLatestRelease(
        jsonEncode({'message': 'API rate limit exceeded'}),
        statusCode: 403,
      );
      expect(rateLimited.release, isNull);
      expect(rateLimited.errorMessage, contains('限流'));
    });

    test('selectAssetUrl chooses exact OS + extension or ABI apk', () {
      final rel = {
        'tag_name': 'v2.1.6.3',
        'assets': [
          {
            'name': 'PiliPlus_android_2.1.6.3-34480981f+28_arm64-v8a.apk',
            'browser_download_url': 'https://example.com/arm64.apk',
          },
          {
            'name': 'PiliPlus_windows_2.1.6.3+28_x64_portable.zip',
            'browser_download_url': 'https://example.com/win.zip',
          },
          {
            'name': 'PiliPlus_windows_2.1.6.3+28_x64_setup.exe',
            'browser_download_url': 'https://example.com/win.exe',
          },
        ],
      };

      expect(
        Update.selectAssetUrl(rel, operatingSystem: 'windows', ext: 'exe'),
        'https://example.com/win.exe',
      );
      expect(
        Update.selectAssetUrl(rel, operatingSystem: 'windows', ext: 'zip'),
        'https://example.com/win.zip',
      );
      expect(
        Update.selectAssetUrl(
          rel,
          operatingSystem: 'android',
          androidAbi: 'arm64-v8a',
        ),
        'https://example.com/arm64.apk',
      );
      expect(
        Update.selectAssetUrl(
          rel,
          operatingSystem: 'android',
          androidAbi: 'armeabi-v7a',
        ),
        'https://example.com/arm64.apk',
      );
    });

    test('extractReleaseBuildCode picks max across assets and sorts list by SemVer', () {
      expect(
        Update.extractReleaseBuildCode({
          'tag_name': 'v2.1.6.2',
          'assets': [
            {'name': 'PiliPlus_android_2.1.6.2-abc1234+25_arm64-v8a.apk'},
            {'name': 'PiliPlus_windows_2.1.6.2+27_x64_setup.exe'},
          ],
        }),
        27,
      );

      final unsorted = jsonEncode([
        {
          'tag_name': 'v2.1.6.3',
          'draft': false,
          'prerelease': false,
          'published_at': '2026-10-17T03:22:55Z',
        },
        {
          'tag_name': 'v2.4.0',
          'draft': false,
          'prerelease': false,
          'published_at': '2026-10-16T03:22:55Z',
        },
        {
          'tag_name': 'v2.3.5',
          'draft': false,
          'prerelease': false,
          'published_at': '2026-10-18T03:22:55Z',
        },
      ]);
      final picked = Update.pickLatestRelease(unsorted, statusCode: 200);
      expect(picked.release?['tag_name'], 'v2.4.0');
    });

    test('isSameOrNewer handles prerelease vs stable while ignoring git commit hashes', () {
      expect(
        Update.isSameOrNewer(
          latestTag: 'v2.4.0',
          currentVersion: '2.4.0-rc.1',
          currentBuildCode: 38,
          latestBuildCode: 38,
        ),
        isFalse,
      );
      expect(
        Update.isSameOrNewer(
          latestTag: 'v2.4.0-beta.2',
          isLatestPrerelease: true,
          currentVersion: '2.4.0',
          currentBuildCode: 38,
          latestBuildCode: 39,
        ),
        isTrue,
      );
      expect(
        Update.isSameOrNewer(
          latestTag: 'v2.4.0',
          currentVersion: '2.4.0-34480981f',
          currentBuildCode: 38,
          latestBuildCode: 38,
        ),
        isTrue,
      );
    });

    test('selectAssetUrl respects androidAbis fallback order and strict extension boundary', () {
      final rel = {
        'tag_name': 'v2.4.0',
        'assets': [
          {
            'name': 'PiliPlus_android_2.4.0+38_arm64-v8a.apk',
            'browser_download_url': 'https://example.com/arm64.apk',
          },
          {
            'name': 'PiliPlus_android_2.4.0+38_armeabi-v7a.apk',
            'browser_download_url': 'https://example.com/armv7.apk',
          },
          {
            'name': 'PiliPlus_windows_2.4.0+38_x64_setup.exe.sha256',
            'browser_download_url': 'https://example.com/win.exe.sha256',
          },
          {
            'name': 'PiliPlus_windows_2.4.0+38_x64_setup.exe',
            'browser_download_url': 'https://example.com/win.exe',
          },
          {
            'name': 'PiliPlus_macos_2.4.0+38.dmg',
            'browser_download_url': 'https://example.com/mac.dmg',
          },
        ],
      };

      expect(
        Update.selectAssetUrl(
          rel,
          operatingSystem: 'android',
          androidAbis: ['x86_64', 'armeabi-v7a'],
        ),
        'https://example.com/armv7.apk',
      );
      expect(
        Update.selectAssetUrl(rel, operatingSystem: 'windows', ext: 'exe'),
        'https://example.com/win.exe',
      );
      expect(
        Update.selectAssetUrl(rel, operatingSystem: 'macos', ext: 'dmg'),
        'https://example.com/mac.dmg',
      );
    });

    test('parseAtomReleases & parseExpandedAssetsHtml parse GitHub web fallback cleanly', () {
      const atom = '''
<?xml version="1.0" encoding="UTF-8"?>
<feed xmlns="http://www.w3.org/2005/Atom">
  <entry>
    <id>tag:github.com,2008:Repository/1/v2.4.0</id>
    <updated>2026-12-01T00:00:00Z</updated>
    <link rel="alternate" type="text/html" href="https://github.com/xin-build/PiliPlus-A/releases/tag/v2.4.0"/>
    <title>Release 2.4.0</title>
    <content type="html">&lt;p&gt;Fix update &amp;amp; window&lt;/p&gt;</content>
  </entry>
</feed>
''';
      final releases = Update.parseAtomReleases(atom);
      expect(releases, hasLength(1));
      expect(releases.first['tag_name'], 'v2.4.0');
      expect(releases.first['prerelease'], isFalse);
      expect(releases.first['body'], 'Fix update & window');

      const expandedHtml = '''
<ul>
  <li><a href="/xin-build/PiliPlus-A/releases/download/v2.4.0/PiliPlus_android_2.4.0-abc1234%2B38_arm64-v8a.apk">apk</a></li>
  <li><a href="/xin-build/PiliPlus-A/releases/download/v2.4.0/PiliPlus_windows_2.4.0%2B38_x64_portable.zip">zip</a></li>
</ul>
''';
      final assets = Update.parseExpandedAssetsHtml(expandedHtml);
      expect(assets, hasLength(2));
      expect(assets.first['name'], 'PiliPlus_android_2.4.0-abc1234+38_arm64-v8a.apk');
      expect(
        Update.extractReleaseBuildCode({'tag_name': 'v2.4.0', 'assets': assets}),
        38,
      );
    });

    testWidgets(
      'checkUpdate falls back to releases.atom + expanded_assets when API returns 403 rate limit',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1000, 720));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        Update.testCurrentVersionLoader = Future.value((
          version: '2.3.0',
          buildCode: 37,
          buildTime: 0,
        ));
        Update.testFetcher = (url) async {
          if (url.contains('api.github.com')) {
            return Response<dynamic>(
              requestOptions: RequestOptions(path: url),
              statusCode: 403,
              data: jsonEncode({'message': 'API rate limit exceeded'}),
            );
          }
          if (url.endsWith('/releases.atom')) {
            return Response<dynamic>(
              requestOptions: RequestOptions(path: url),
              statusCode: 200,
              data: '''
<feed><entry>
  <link rel="alternate" href="https://github.com/xin-build/PiliPlus-A/releases/tag/v2.4.0"/>
  <title>v2.4.0</title>
  <updated>2026-12-01T00:00:00Z</updated>
  <content type="html">&lt;p&gt;Atom fallback works&lt;/p&gt;</content>
</entry></feed>
''',
            );
          }
          if (url.contains('/releases/expanded_assets/v2.4.0')) {
            return Response<dynamic>(
              requestOptions: RequestOptions(path: url),
              statusCode: 200,
              data: '<a href="/xin-build/PiliPlus-A/releases/download/v2.4.0/PiliPlus_windows_2.4.0%2B38_x64_portable.zip">zip</a>',
            );
          }
          return Response<dynamic>(
            requestOptions: RequestOptions(path: url),
            statusCode: 404,
            data: '',
          );
        };

        await tester.pumpWidget(
          GetMaterialApp(
            theme: ThemeData.dark(useMaterial3: true),
            builder: FlutterSmartDialog.init(),
            home: const Scaffold(body: SizedBox.expand()),
          ),
        );
        await tester.pump();

        Future<void> pumpUntil(Future<void> future) async {
          var done = false;
          future.whenComplete(() => done = true);
          for (int i = 0; i < 60 && !done; i++) {
            await tester.pump(const Duration(milliseconds: 50));
          }
          expect(done, isTrue);
        }

        await pumpUntil(Update.checkUpdate(false));
        await tester.pump(const Duration(milliseconds: 200));

        expect(find.text('发现新版本'), findsOneWidget);
        expect(find.textContaining('Atom fallback works'), findsOneWidget);

        await pumpUntil(SmartDialog.dismiss());
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(seconds: 3));
      },
    );

    test('parseAtomReleases & formatReleaseNotes clean HTML tables, double entities & Markdown', () {
      const atom = '''
<feed><entry>
  <link rel="alternate" href="https://github.com/xin-build/PiliPlus-A/releases/tag/v2.2.1.1"/>
  <title>PiliPlus-A v2.2.1.1</title>
  <updated>2026-12-04T23:47:43Z</updated>
  <content type="html">&lt;h2&gt;&lt;g-emoji class=&quot;g-emoji&quot;&gt;&#x1F4E6;&lt;/g-emoji&gt; 全平台产物清单&lt;/h2&gt;
&lt;p&gt;设置 -&amp;amp;gt; 数据与备份 &amp;mdash; 导出&lt;/p&gt;
&lt;table&gt;&lt;thead&gt;&lt;tr&gt;&lt;th&gt;平台&lt;/th&gt;&lt;th&gt;产物文件&lt;/th&gt;&lt;th&gt;说明&lt;/th&gt;&lt;/tr&gt;&lt;/thead&gt;
&lt;tbody&gt;&lt;tr&gt;&lt;td&gt;&lt;strong&gt;Android&lt;/strong&gt;&lt;/td&gt;&lt;td&gt;&lt;code&gt;app-arm64.apk&lt;/code&gt;&lt;/td&gt;&lt;td&gt;主流设备&lt;/td&gt;&lt;/tr&gt;&lt;/tbody&gt;&lt;/table&gt;</content>
</entry></feed>
''';
      final releases = Update.parseAtomReleases(atom);
      expect(releases, hasLength(1));
      final body = releases.first['body'] as String;
      expect(body, contains('📦 全平台产物清单'));
      expect(body, contains('设置 -> 数据与备份 — 导出'));
      expect(body, contains('• Android · app-arm64.apk — 主流设备'));
      expect(body, isNot(contains('Androidapp-arm64.apk主流设备')));

      final noContentAtom = Update.parseAtomReleases('''
<feed><entry>
  <link rel="alternate" href="https://github.com/xin-build/PiliPlus-A/releases/tag/v2.2.0"/>
  <title>v2.2.0</title>
  <updated>2026-11-20T00:00:00Z</updated>
  <content type="html">No content.</content>
</entry></feed>
''');
      expect(noContentAtom.first['body'], isEmpty);

      const md = '''
## 更新日志
- **优化** 启动速度与[动画体验](https://example.com)
| 平台 | 文件 | 说明 |
| :--- | :--- | :--- |
| Windows | `PiliPlus.zip` | 便携版 |
''';
      final formattedMd = Update.formatReleaseNotes(md);
      expect(formattedMd, contains('• 优化 启动速度与动画体验'));
      expect(formattedMd, contains('• Windows · PiliPlus.zip — 便携版'));
    });

    test('parseReleaseTagHtml extracts canonical tag, body, prerelease flag & assets', () {
      const html = '''
<html><head>
<meta property="og:url" content="https://github.com/xin-build/PiliPlus-A/releases/tag/v2.2.1.2-rc.1" />
</head><body><main>
<h1>PiliPlus-A v2.2.1.2-rc.1</h1>
<span>Pre-release</span>
<relative-time datetime="2026-12-05T10:00:00Z">Dec 5, 2026</relative-time>
<div class="markdown-body tmp-my-3"><p>Web HTML <strong>release</strong> notes</p></div>
<a href="/xin-build/PiliPlus-A/releases/download/v2.2.1.2-rc.1/PiliPlus_windows_2.2.1.2-rc.1%2B41_x64_portable.zip">zip</a>
</main></body></html>
''';
      final parsed = Update.parseReleaseTagHtml(html);
      expect(parsed, isNotNull);
      expect(parsed!['tag_name'], 'v2.2.1.2-rc.1');
      expect(parsed['prerelease'], isTrue);
      expect(parsed['body'], 'Web HTML release notes');
      expect((parsed['assets'] as List), hasLength(1));
    });

    testWidgets(
      'checkUpdate enriches empty Atom entry from web tag HTML and fits 360px mobile screen',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(360, 780));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        var restRequests = 0;
        Update.testCurrentVersionLoader = Future.value((
          version: '2.2.1',
          buildCode: 39,
          buildTime: 0,
        ));
        Update.testFetcher = (url) async {
          if (url.contains('api.github.com')) {
            restRequests++;
            return Response<dynamic>(
              requestOptions: RequestOptions(path: url),
              statusCode: 403,
              data: jsonEncode({'message': 'API rate limit exceeded'}),
            );
          }
          if (url.endsWith('/releases.atom')) {
            return Response<dynamic>(
              requestOptions: RequestOptions(path: url),
              statusCode: 200,
              data: '''
<feed><entry>
  <link rel="alternate" href="https://github.com/xin-build/PiliPlus-A/releases/tag/v2.2.1.1"/>
  <title>v2.2.1.1</title>
  <updated>2026-12-04T23:47:43Z</updated>
  <content type="html">No content.</content>
</entry></feed>
''',
            );
          }
          if (url.endsWith('/releases/tag/v2.2.1.1')) {
            return Response<dynamic>(
              requestOptions: RequestOptions(path: url),
              statusCode: 200,
              data: '''
<html><head><meta property="og:url" content="https://github.com/xin-build/PiliPlus-A/releases/tag/v2.2.1.1" /></head>
<body><main>
<relative-time datetime="2026-12-04T23:47:43Z"></relative-time>
<div class="markdown-body"><p>完整版更新日志已自动拉取</p></div>
<a href="/xin-build/PiliPlus-A/releases/download/v2.2.1.1/PiliPlus_windows_2.2.1.1%2B40_x64_portable.zip">zip</a>
</main></body></html>
''',
            );
          }
          return Response<dynamic>(
            requestOptions: RequestOptions(path: url),
            statusCode: 404,
            data: '',
          );
        };

        await tester.pumpWidget(
          GetMaterialApp(
            theme: ThemeData.dark(useMaterial3: true),
            builder: FlutterSmartDialog.init(),
            home: const Scaffold(body: SizedBox.expand()),
          ),
        );
        await tester.pump();

        Future<void> pumpUntil(Future<void> future) async {
          var done = false;
          future.whenComplete(() => done = true);
          for (int i = 0; i < 60 && !done; i++) {
            await tester.pump(const Duration(milliseconds: 50));
          }
          expect(done, isTrue);
        }

        await pumpUntil(Update.checkUpdate(false));
        await tester.pump(const Duration(milliseconds: 200));

        expect(restRequests, 1);
        expect(find.text('发现新版本'), findsOneWidget);
        expect(find.textContaining('完整版更新日志已自动拉取'), findsOneWidget);
        expect(tester.takeException(), isNull);

        await pumpUntil(SmartDialog.dismiss());
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(seconds: 3));
      },
    );

    test('normalizePlatformVersion strips duplicate +buildCode safely', () {
      expect(
        Update.normalizePlatformVersion('2.4.2+39', ''),
        (version: '2.4.2', buildCode: 39),
      );
      expect(
        Update.normalizePlatformVersion('2.4.2+39', '40'),
        (version: '2.4.2', buildCode: 40),
      );
      expect(
        Update.normalizePlatformVersion('', '', fallbackCode: 7),
        (version: 'SNAPSHOT', buildCode: 7),
      );
      expect(
        Update.isSameOrNewer(
          latestTag: 'v2.2.1.1',
          latestBuildCode: 40,
          currentVersion: '2.1.6.3-34480981f',
          currentBuildCode: 28,
        ),
        isFalse,
      );
      expect(
        Update.isSameOrNewer(
          latestTag: 'v2.2.1.1',
          latestBuildCode: 40,
          currentVersion: '2.2.1.1-abcdef123',
          currentBuildCode: 40,
        ),
        isTrue,
      );
    });

    test(
      'isSameOrNewer treats 3-part pubspec version with same or newer buildCode as up to date for 4-part hotfix tag',
      () {
        expect(
          Update.isSameOrNewer(
            latestTag: 'v2.2.1.1',
            latestBuildCode: 40,
            currentVersion: '2.2.1',
            currentBuildCode: 40,
          ),
          isTrue,
        );
        expect(
          Update.isSameOrNewer(
            latestTag: 'v2.2.1.1',
            latestBuildCode: 40,
            currentVersion: '2.2.1',
            currentBuildCode: 41,
          ),
          isTrue,
        );
        expect(
          Update.isSameOrNewer(
            latestTag: 'v2.2.1.1',
            latestBuildCode: 40,
            currentVersion: '2.2.1',
            currentBuildCode: 39,
          ),
          isFalse,
        );
        expect(
          Update.isSameOrNewer(
            latestTag: 'v2.2.1.1',
            latestBuildCode: 41,
            currentVersion: '2.2.1',
            currentBuildCode: 40,
          ),
          isFalse,
        );
        expect(
          Update.isSameOrNewer(
            latestTag: 'v2.2.1.1',
            latestBuildCode: 0,
            latestTime: 1000,
            currentVersion: '2.2.1',
            currentBuildCode: 0,
            currentBuildTime: 1000,
          ),
          isTrue,
        );
        expect(
          Update.isSameOrNewer(
            latestTag: 'v2.2.1.1',
            latestBuildCode: 40,
            currentVersion: 'SNAPSHOT',
            currentBuildCode: 40,
          ),
          isTrue,
        );
        expect(
          Update.isSameOrNewer(
            latestTag: 'v2.2.1.1',
            latestBuildCode: 40,
            currentVersion: 'SNAPSHOT',
            currentBuildCode: 39,
          ),
          isFalse,
        );
      },
    );

    testWidgets(
      'checkUpdate prefers /releases/latest HTML over atom when REST API returns 403 and enforces Release URL',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1000, 720));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final requestedUrls = <String>[];
        Update.testCurrentVersionLoader = Future.value((
          version: '2.2.1',
          buildCode: 39,
          buildTime: 0,
        ));
        Update.testFetcher = (url) async {
          requestedUrls.add(url);
          if (url.contains('api.github.com')) {
            return Response<dynamic>(
              requestOptions: RequestOptions(path: url),
              statusCode: 403,
              data: jsonEncode({'message': 'API rate limit exceeded'}),
            );
          }
          if (url.endsWith('/releases/latest')) {
            return Response<dynamic>(
              requestOptions: RequestOptions(path: url),
              statusCode: 200,
              data: '''
<html><head>
<meta property="og:url" content="/xin-build/PiliPlus-A/releases/tag/v2.2.2" />
</head><body><main>
<h1>PiliPlus-A v2.2.2</h1>
<relative-time datetime="2026-12-05T12:00:00Z"></relative-time>
<div class="markdown-body tmp-my-3"><p>直连 Release 页面获取更新日志</p></div>
</main></body></html>
''',
            );
          }
          if (url.contains('/releases/expanded_assets/v2.2.2')) {
            return Response<dynamic>(
              requestOptions: RequestOptions(path: url),
              statusCode: 200,
              data: '<a href="/xin-build/PiliPlus-A/releases/download/v2.2.2/PiliPlus_windows_2.2.2%2B41_x64_portable.zip">zip</a>',
            );
          }
          return Response<dynamic>(
            requestOptions: RequestOptions(path: url),
            statusCode: 404,
            data: '',
          );
        };

        await tester.pumpWidget(
          GetMaterialApp(
            theme: ThemeData.dark(useMaterial3: true),
            builder: FlutterSmartDialog.init(),
            home: const Scaffold(body: SizedBox.expand()),
          ),
        );
        await tester.pump();

        Future<void> pumpUntil(Future<void> future) async {
          var done = false;
          future.whenComplete(() => done = true);
          for (int i = 0; i < 60 && !done; i++) {
            await tester.pump(const Duration(milliseconds: 50));
          }
          expect(done, isTrue);
        }

        await pumpUntil(Update.checkUpdate(false));
        await tester.pump(const Duration(milliseconds: 200));

        expect(
          requestedUrls.any((u) => u.endsWith('/releases/latest')),
          isTrue,
        );
        expect(
          requestedUrls.any((u) => u == 'https://github.com/xin-build/PiliPlus-A'),
          isFalse,
        );
        expect(find.text('发现新版本'), findsOneWidget);
        expect(find.textContaining('v2.2.2+41'), findsOneWidget);
        expect(find.textContaining('直连 Release 页面获取更新日志'), findsOneWidget);

        await pumpUntil(SmartDialog.dismiss());
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(seconds: 3));
      },
    );

    test(
      'resolveCurrentVersionInfo honors FLUTTER_BUILD_NAME and rejects Win32 PE 1.0.0 fallback',
      () async {
        final fromEnvOverPeFallback = await Update.resolveCurrentVersionInfo(
          buildConfigName: 'SNAPSHOT',
          buildConfigCode: 1,
          buildConfigTime: 0,
          flutterBuildName: '2.2.1.1',
          flutterBuildNumber: '40',
          packageInfoLoader: () async => PackageInfo(
            appName: 'PiliPlus-A',
            packageName: 'PiliPlus-A',
            version: '1.0.0',
            buildNumber: '1',
          ),
        );
        expect(fromEnvOverPeFallback.version, '2.2.1.1');
        expect(fromEnvOverPeFallback.buildCode, 40);

        final fromMockPackageInfo = await Update.resolveCurrentVersionInfo(
          buildConfigName: 'SNAPSHOT',
          buildConfigCode: 1,
          buildConfigTime: 0,
          flutterBuildName: '',
          flutterBuildNumber: '',
          packageInfoLoader: () async => PackageInfo(
            appName: 'PiliPlus-A',
            packageName: 'PiliPlus-A',
            version: '2.2.1',
            buildNumber: '40',
          ),
        );
        expect(fromMockPackageInfo.version, '2.2.1');
        expect(fromMockPackageInfo.buildCode, 40);

        final fromExplicitBuildConfig = await Update.resolveCurrentVersionInfo(
          buildConfigName: '2.2.1.1',
          buildConfigCode: 40,
          buildConfigTime: 1764654000,
          flutterBuildName: '1.0.0',
          flutterBuildNumber: '1',
          packageInfoLoader: () async => PackageInfo(
            appName: 'PiliPlus-A',
            packageName: 'PiliPlus-A',
            version: '1.0.0',
            buildNumber: '1',
          ),
        );
        expect(fromExplicitBuildConfig.version, '2.2.1.1');
        expect(fromExplicitBuildConfig.buildCode, 40);
        expect(fromExplicitBuildConfig.buildTime, 1764654000);
      },
    );

    test(
      'formatReleaseNotes cleans mixed GitHub Markdown and inline HTML without leaking markers',
      () {
        const mixedBody = '''
# PiliPlus-A v2.2.1.1 (2.2.1+40)

> 基于上游 [bggRGjQaUbCoE/PiliPlus](https://github.com/bggRGjQaUbCoE/PiliPlus) `v2.2.1` ([`217fb54f5`](https://github.com/bggRGjQaUbCoE/PiliPlus/commit/217fb54f5)) 同步发布。

---

## ⚠️ Android 安装与覆盖升级说明

- **版本与签名信息**:
  - Package Name: `com.example.piliplus.a`
  - Android Manifest: `versionName = 2.2.1.1`, `versionCode = 40`

<details>
<summary>展开更新明细</summary>

- 修复 `<Tag>` 渲染与 <a href="https://example.com">发布页</a><br>支持 Windows &amp; Android

</details>
''';
        final plain = Update.formatReleaseNotes(mixedBody);
        expect(plain, contains('PiliPlus-A v2.2.1.1 (2.2.1+40)'));
        expect(plain, contains('▍ 基于上游 bggRGjQaUbCoE/PiliPlus v2.2.1 (217fb54f5) 同步发布。'));
        expect(plain, contains('⚠️ Android 安装与覆盖升级说明'));
        expect(plain, contains('• 版本与签名信息:'));
        expect(plain, contains('  • Package Name: com.example.piliplus.a'));
        expect(plain, contains('展开更新明细'));
        expect(plain, contains('• 修复 <Tag> 渲染与 发布页'));
        expect(plain, contains('支持 Windows & Android'));

        expect(plain, isNot(contains('# PiliPlus-A')));
        expect(plain, isNot(contains('## ⚠️')));
        expect(plain, isNot(contains('---')));
        expect(plain, isNot(contains('**')));
        expect(plain, isNot(contains('`')));
        expect(plain, isNot(contains('<details>')));
        expect(plain, isNot(contains('<summary>')));
        expect(plain, isNot(contains('https://github.com')));
      },
    );

    testWidgets(
      'checkUpdate dialog renders rich Markdown headings, quotes, dividers, tables & links without raw markers',
      (tester) async {
        for (final size in [const Size(1000, 720), const Size(360, 780)]) {
          await tester.binding.setSurfaceSize(size);
          addTearDown(() => tester.binding.setSurfaceSize(null));

          Update.testCurrentVersionLoader = Future.value((
            version: '2.2.0',
            buildCode: 39,
            buildTime: 0,
          ));
          Update.testFetcher = (url) async {
            if (url.contains('api.github.com')) {
              return Response<dynamic>(
                requestOptions: RequestOptions(path: url),
                statusCode: 200,
                data: jsonEncode({
                  'tag_name': 'v2.2.1.1',
                  'draft': false,
                  'prerelease': false,
                  'published_at': '2026-12-01T21:40:00Z',
                  'html_url':
                      'https://github.com/xin-build/PiliPlus-A/releases/tag/v2.2.1.1',
                  'body': '''
# PiliPlus-A v2.2.1.1 (2.2.1+40)

> 基于上游 [bggRGjQaUbCoE/PiliPlus](https://github.com/bggRGjQaUbCoE/PiliPlus) `v2.2.1` ([`217fb54f5`](https://github.com/bggRGjQaUbCoE/PiliPlus/commit/217fb54f5)) 同步发布。

---

## ⚠️ Android 安装与覆盖升级说明

- **版本与签名信息**:
  - Package Name: `com.example.piliplus.a`

| 平台 | 文件 | 说明 |
| :--- | :--- | :--- |
| Windows | `PiliPlus_windows_2.2.1.1+40_x64_portable.zip` | 便携版 |

<details>
<summary>更多改动</summary>

- 修复版本检测

</details>
''',
                  'assets': [
                    {
                      'name': 'PiliPlus_windows_2.2.1.1+40_x64_portable.zip',
                      'browser_download_url':
                          'https://example.com/PiliPlus_windows_2.2.1.1%2B40_x64_portable.zip',
                    },
                  ],
                }),
              );
            }
            return Response<dynamic>(
              requestOptions: RequestOptions(path: url),
              statusCode: 404,
              data: '',
            );
          };

          await tester.pumpWidget(
            GetMaterialApp(
              theme: ThemeData.dark(useMaterial3: true),
              builder: FlutterSmartDialog.init(),
              home: const Scaffold(body: SizedBox.expand()),
            ),
          );
          await tester.pump();

          Future<void> pumpUntil(Future<void> future) async {
            var done = false;
            future.whenComplete(() => done = true);
            for (int i = 0; i < 60 && !done; i++) {
              await tester.pump(const Duration(milliseconds: 50));
            }
            expect(done, isTrue);
          }

          await pumpUntil(Update.checkUpdate(false));
          await tester.pump(const Duration(milliseconds: 200));

          expect(find.text('发现新版本'), findsOneWidget);
          expect(find.textContaining('v2.2.1.1+40'), findsWidgets);
          expect(find.textContaining('当前 2.2.0+39'), findsOneWidget);
          expect(find.byType(Divider), findsOneWidget);
          expect(find.byType(Table), findsOneWidget);

          expect(find.textContaining('PiliPlus-A v2.2.1.1'), findsWidgets);
          expect(find.textContaining('bggRGjQaUbCoE/PiliPlus'), findsOneWidget);
          expect(find.textContaining('com.example.piliplus.a'), findsOneWidget);
          expect(find.textContaining('更多改动'), findsOneWidget);
          expect(find.textContaining('修复版本检测'), findsOneWidget);

          expect(find.textContaining('# PiliPlus-A'), findsNothing);
          expect(find.textContaining('## ⚠️'), findsNothing);
          expect(find.textContaining('**版本与签名信息**'), findsNothing);
          expect(find.textContaining('<details>'), findsNothing);
          expect(find.textContaining('](https://'), findsNothing);
          expect(tester.takeException(), isNull);

          await pumpUntil(SmartDialog.dismiss());
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pump(const Duration(seconds: 3));
        }
      },
    );
  });
}
