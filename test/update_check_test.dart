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

        expect(find.text('🎉 发现新版本'), findsOneWidget);
        expect(find.textContaining('Atom fallback works'), findsOneWidget);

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
  });
}
