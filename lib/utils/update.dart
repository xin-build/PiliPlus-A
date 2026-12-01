import 'dart:convert';
import 'dart:io' show HttpClient, Platform;

import 'package:PiliPlus/build_config.dart';
import 'package:PiliPlus/common/constants.dart';
import 'package:PiliPlus/http/api.dart';
import 'package:PiliPlus/utils/page_utils.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:dio/dio.dart';
import 'package:dio/io.dart';
import 'package:flutter/foundation.dart' show kDebugMode, visibleForTesting;
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';

typedef UpdateFetcher = Future<Response<dynamic>> Function(String url);

abstract final class Update {
  static Future<void>? _inFlightCheck;
  static bool _inFlightIsManual = false;
  static bool _promoteToManual = false;

  @visibleForTesting
  static UpdateFetcher? testFetcher;

  @visibleForTesting
  static Future<({String version, int buildCode, int buildTime})>?
      testCurrentVersionLoader;

  static Dio _createGithubDio(
    String userAgent, {
    bool isWebFallback = false,
  }) {
    final dio = Dio(
      BaseOptions(
        connectTimeout: const Duration(seconds: 8),
        receiveTimeout: const Duration(seconds: 8),
        sendTimeout: const Duration(seconds: 8),
        responseType: ResponseType.plain,
        validateStatus: (_) => true,
        headers: isWebFallback
            ? {
                'accept':
                    'application/atom+xml,application/xml,text/html,application/xhtml+xml;q=0.9,*/*;q=0.8',
                'user-agent': userAgent,
              }
            : {
                'accept': 'application/vnd.github+json',
                'x-github-api-version': '2022-11-28',
                'user-agent': userAgent,
              },
      ),
    );
    final bool useProxy =
        Pref.enableSystemProxy &&
        Pref.systemProxyHost.isNotEmpty &&
        int.tryParse(Pref.systemProxyPort) != null;
    dio.httpClientAdapter = IOHttpClientAdapter(
      createHttpClient: () {
        final client = HttpClient()..idleTimeout = const Duration(seconds: 10);
        if (useProxy) {
          client
            ..findProxy =
                ((_) => 'PROXY ${Pref.systemProxyHost}:${Pref.systemProxyPort}')
            ..badCertificateCallback = (_, _, _) => true;
        } else if (Pref.badCertificateCallback) {
          client.badCertificateCallback = (_, _, _) => true;
        }
        return client;
      },
    );
    return dio;
  }

  /// Normalizes `PackageInfo` strings so `version` never carries a duplicate `+buildCode`.
  static ({String version, int buildCode}) normalizePlatformVersion(
    String rawVersion,
    String rawBuildNumber, {
    int fallbackCode = 1,
  }) {
    final trimmed = rawVersion.trim();
    final plusIdx = trimmed.indexOf('+');
    final version =
        (plusIdx > 0 ? trimmed.substring(0, plusIdx) : trimmed).trim();
    int? parsedCode = int.tryParse(rawBuildNumber.trim());
    if (parsedCode == null && plusIdx >= 0 && plusIdx < trimmed.length - 1) {
      parsedCode = int.tryParse(trimmed.substring(plusIdx + 1).trim());
    }
    return (
      version: version.isEmpty ? 'SNAPSHOT' : version,
      buildCode: parsedCode ?? fallbackCode,
    );
  }

  /// Resolves the running app's semantic version & build code.
  static Future<({String version, int buildCode, int buildTime})>
      resolveCurrentVersionInfo() async {
    if (testCurrentVersionLoader case final override?) {
      return override;
    }
    String ver = BuildConfig.versionName.trim();
    int code = BuildConfig.versionCode;
    if (ver.isEmpty || ver == 'SNAPSHOT') {
      try {
        final info = await PackageInfo.fromPlatform();
        final normalized = normalizePlatformVersion(
          info.version,
          info.buildNumber,
          fallbackCode: code,
        );
        if (normalized.version != 'SNAPSHOT') {
          ver = normalized.version;
        }
        code = normalized.buildCode;
      } catch (_) {}
    } else if (ver.contains('+')) {
      final normalized = normalizePlatformVersion(ver, '$code', fallbackCode: code);
      ver = normalized.version;
      code = normalized.buildCode;
    }
    return (
      version: ver.isEmpty ? 'SNAPSHOT' : ver,
      buildCode: code,
      buildTime: BuildConfig.buildTime,
    );
  }

  /// Parses `v2.1.6.3-sha+28` -> numeric parts `[2, 1, 6, 3]`.
  static List<int> parseSemverParts(String raw) {
    final stripped = raw
        .trim()
        .replaceFirst(RegExp(r'^[vV]'), '')
        .split('+')
        .first
        .split('-')
        .first
        .trim();
    if (stripped.isEmpty || stripped.toUpperCase() == 'SNAPSHOT') {
      return const [];
    }
    final segments = stripped.split('.');
    final out = <int>[];
    for (final s in segments) {
      final m = RegExp(r'^\d+').firstMatch(s.trim());
      if (m == null) return const [];
      out.add(int.parse(m.group(0)!));
    }
    return out;
  }

  /// Extracts highest numeric build code from tag or release asset filenames (e.g. `+28`).
  static int extractReleaseBuildCode(Map<String, dynamic> release) {
    int maxCode = 0;
    final buildPattern = RegExp(r'\+(\d+)');

    void scan(String text) {
      for (final m in buildPattern.allMatches(text)) {
        final code = int.tryParse(m.group(1)!) ?? 0;
        if (code > maxCode) {
          maxCode = code;
        }
      }
    }

    scan(release['tag_name']?.toString() ?? '');
    final assets = release['assets'];
    if (assets is List) {
      for (final a in assets) {
        if (a is Map) {
          scan(a['name']?.toString() ?? '');
        }
      }
    }
    return maxCode;
  }

  static bool _hasPrereleaseTag(String raw) {
    final withoutBuild = raw
        .trim()
        .replaceFirst(RegExp(r'^[vV]'), '')
        .split('+')
        .first
        .trim();
    final dashIdx = withoutBuild.indexOf('-');
    if (dashIdx < 0 || dashIdx >= withoutBuild.length - 1) {
      return false;
    }
    final suffix = withoutBuild.substring(dashIdx + 1).trim();
    if (suffix.isEmpty) {
      return false;
    }
    // Ignore git commit hash suffixes embedded by release scripts (e.g. -34480981f).
    if (RegExp(r'^g?[0-9a-fA-F]{7,40}$').hasMatch(suffix)) {
      return false;
    }
    return true;
  }

  static int _compareSemverLists(List<int> a, List<int> b) {
    final maxLen = a.length > b.length ? a.length : b.length;
    for (int i = 0; i < maxLen; i++) {
      final aNum = i < a.length ? a[i] : 0;
      final bNum = i < b.length ? b[i] : 0;
      if (aNum != bNum) {
        return aNum.compareTo(bNum);
      }
    }
    return 0;
  }

  static int _compareReleasesDesc(
    Map<String, dynamic> a,
    Map<String, dynamic> b,
  ) {
    final aTag = a['tag_name']?.toString() ?? '';
    final bTag = b['tag_name']?.toString() ?? '';
    final aParts = parseSemverParts(aTag);
    final bParts = parseSemverParts(bTag);
    if (aParts.isNotEmpty && bParts.isNotEmpty) {
      final semverCmp = _compareSemverLists(bParts, aParts);
      if (semverCmp != 0) return semverCmp;

      final aPre = a['prerelease'] == true || _hasPrereleaseTag(aTag) ? 1 : 0;
      final bPre = b['prerelease'] == true || _hasPrereleaseTag(bTag) ? 1 : 0;
      if (aPre != bPre) return aPre.compareTo(bPre);

      final buildCmp =
          extractReleaseBuildCode(b).compareTo(extractReleaseBuildCode(a));
      if (buildCmp != 0) return buildCmp;
    } else if (aParts.isNotEmpty != bParts.isNotEmpty) {
      return aParts.isNotEmpty ? -1 : 1;
    }

    final aTime = DateTime.tryParse(
          (a['published_at'] ?? a['created_at'] ?? a['updated_at'])
                  ?.toString() ??
              '',
        )?.millisecondsSinceEpoch ??
        0;
    final bTime = DateTime.tryParse(
          (b['published_at'] ?? b['created_at'] ?? b['updated_at'])
                  ?.toString() ??
              '',
        )?.millisecondsSinceEpoch ??
        0;
    return bTime.compareTo(aTime);
  }

  static String _decodeHtmlEntities(String input) {
    return input
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&quot;', '"')
        .replaceAll('&#39;', "'")
        .replaceAll('&apos;', "'")
        .replaceAll('&nbsp;', ' ')
        .replaceAll('&amp;', '&');
  }

  static String _stripAtomHtml(String escapedHtml) {
    var decoded = _decodeHtmlEntities(escapedHtml);
    decoded = decoded
        .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n')
        .replaceAll(
          RegExp(r'</(p|div|li|h[1-6]|tr)>', caseSensitive: false),
          '\n',
        )
        .replaceAll(RegExp(r'<li[^>]*>', caseSensitive: false), '- ')
        .replaceAll(RegExp(r'<[^>]+>'), '');
    decoded = _decodeHtmlEntities(decoded)
        .replaceAll(RegExp(r'[ \t]+\n'), '\n')
        .replaceAll(RegExp(r'\n{3,}'), '\n\n')
        .trim();
    return decoded;
  }

  /// Parses GitHub `releases.atom` XML into release maps compatible with [pickLatestRelease].
  static List<Map<String, dynamic>> parseAtomReleases(String atomXml) {
    if (!atomXml.contains('<entry')) {
      return const [];
    }
    final out = <Map<String, dynamic>>[];
    final entryRegex = RegExp(
      r'<entry\b[^>]*>([\s\S]*?)</entry>',
      caseSensitive: false,
    );
    final hrefRegex = RegExp(
      r'<link\b[^>]*href="([^"]+)"',
      caseSensitive: false,
    );
    final titleRegex = RegExp(
      r'<title\b[^>]*>([\s\S]*?)</title>',
      caseSensitive: false,
    );
    final updatedRegex = RegExp(
      r'<updated\b[^>]*>([\s\S]*?)</updated>',
      caseSensitive: false,
    );
    final contentRegex = RegExp(
      r'<content\b[^>]*>([\s\S]*?)</content>',
      caseSensitive: false,
    );

    for (final match in entryRegex.allMatches(atomXml)) {
      final entry = match.group(1) ?? '';
      final href = _decodeHtmlEntities(
        hrefRegex.firstMatch(entry)?.group(1)?.trim() ?? '',
      );
      String tag = '';
      if (href.isNotEmpty) {
        final uri = Uri.tryParse(href);
        if (uri != null && uri.pathSegments.isNotEmpty) {
          tag = Uri.decodeComponent(uri.pathSegments.last).trim();
        }
      }
      final title = _decodeHtmlEntities(
        titleRegex.firstMatch(entry)?.group(1)?.trim() ?? '',
      );
      if (tag.isEmpty) {
        tag = title;
      }
      if (tag.isEmpty) {
        continue;
      }
      final updated = updatedRegex.firstMatch(entry)?.group(1)?.trim() ?? '';
      final rawContent = contentRegex.firstMatch(entry)?.group(1)?.trim() ?? '';
      final body = rawContent.isNotEmpty ? _stripAtomHtml(rawContent) : '';
      final htmlUrl = href.isNotEmpty
          ? href
          : '${Constants.sourceCodeUrl}/releases/tag/${Uri.encodeComponent(tag)}';

      out.add(<String, dynamic>{
        'tag_name': tag,
        'name': title.isNotEmpty ? title : tag,
        'draft': false,
        'prerelease': _hasPrereleaseTag(tag),
        'published_at': updated,
        'created_at': updated,
        'html_url': htmlUrl,
        'body': body,
        'assets': <Map<String, dynamic>>[],
      });
    }
    return out;
  }

  /// Parses GitHub `/releases/expanded_assets/<tag>` HTML fragment into asset maps.
  static List<Map<String, dynamic>> parseExpandedAssetsHtml(
    String html, {
    String baseUrl = 'https://github.com',
  }) {
    final out = <Map<String, dynamic>>[];
    final seenUrls = <String>{};
    final baseUri = Uri.parse(baseUrl);
    final hrefRegex = RegExp(
      r'href="([^"]*/releases/download/[^"]+)"',
      caseSensitive: false,
    );
    for (final m in hrefRegex.allMatches(html)) {
      final rawHref = _decodeHtmlEntities(m.group(1)?.trim() ?? '');
      if (rawHref.isEmpty) continue;
      final resolved = baseUri.resolve(rawHref);
      final url = resolved.toString();
      if (!seenUrls.add(url) || resolved.pathSegments.isEmpty) continue;
      final assetName = Uri.decodeComponent(resolved.pathSegments.last).trim();
      if (assetName.isEmpty) continue;
      out.add(<String, dynamic>{
        'name': assetName,
        'browser_download_url': url,
      });
    }
    return out;
  }

  /// Decodes raw GitHub JSON payload (`String`, `List`, or `Map`) and returns the
  /// most suitable published release, or an explicit error message.
  static ({Map<String, dynamic>? release, String? errorMessage})
      pickLatestRelease(
        dynamic rawData, {
        int? statusCode,
        bool allowPrereleaseFallback = true,
      }) {
    dynamic decoded = rawData;
    if (decoded is String) {
      final trimmed = decoded.trim();
      if (trimmed.isEmpty) {
        return (release: null, errorMessage: 'GitHub接口返回空响应');
      }
      try {
        decoded = jsonDecode(trimmed);
      } catch (_) {
        return (release: null, errorMessage: 'GitHub响应格式异常');
      }
    }

    if (decoded is Map) {
      final map = decoded.cast<String, dynamic>();
      final msg = map['message']?.toString();
      if (map.containsKey('tag_name')) {
        if (map['draft'] == true) {
          return (release: null, errorMessage: '暂无已发布的正式版本');
        }
        return (release: map, errorMessage: null);
      }
      if (statusCode == 403 || statusCode == 429) {
        return (release: null, errorMessage: 'GitHub 接口触发限流，请稍后再试');
      }
      return (
        release: null,
        errorMessage: (msg != null && msg.isNotEmpty)
            ? '检查更新失败：$msg'
            : 'GitHub接口未返回版本数据',
      );
    }

    if (decoded is List) {
      final releases = decoded
          .whereType<Map>()
          .map((e) => e.cast<String, dynamic>())
          .where((r) => r['draft'] != true)
          .toList()
        ..sort(_compareReleasesDesc);
      if (releases.isEmpty) {
        return (release: null, errorMessage: '仓库暂无已发布版本');
      }
      final stable = releases.where((r) => r['prerelease'] != true).toList();
      if (stable.isNotEmpty) {
        return (release: stable.first, errorMessage: null);
      }
      if (allowPrereleaseFallback) {
        return (release: releases.first, errorMessage: null);
      }
      return (release: null, errorMessage: '暂无正式版发布');
    }

    return (release: null, errorMessage: '检查更新失败，请检查网络连接');
  }

  /// Returns `true` when the running app is the same version as or newer than [latestTag].
  static bool isSameOrNewer({
    required String latestTag,
    required String currentVersion,
    int currentBuildCode = 0,
    int latestBuildCode = 0,
    int currentBuildTime = 0,
    int latestTime = 0,
    bool isLatestPrerelease = false,
  }) {
    final lParts = parseSemverParts(latestTag);
    final cParts = parseSemverParts(currentVersion);
    if (lParts.isNotEmpty && cParts.isNotEmpty) {
      final cmp = _compareSemverLists(cParts, lParts);
      if (cmp > 0) return true;
      if (cmp < 0) return false;

      final currentIsPre = _hasPrereleaseTag(currentVersion);
      final latestIsPre = isLatestPrerelease || _hasPrereleaseTag(latestTag);
      if (currentIsPre != latestIsPre) {
        // Stable local version satisfies a remote prerelease of the same X.Y.Z,
        // while a local prerelease should update to the published stable release.
        return !currentIsPre;
      }

      if (latestBuildCode > 0 && currentBuildCode > 0) {
        return currentBuildCode >= latestBuildCode;
      }
      return true;
    }

    final cleanLatest = latestTag.replaceFirst(RegExp(r'^[vV]'), '').trim();
    final cleanCurrent =
        currentVersion.replaceFirst(RegExp(r'^[vV]'), '').split('+').first.trim();
    if (cleanLatest.isNotEmpty && cleanLatest == cleanCurrent) {
      return true;
    }
    if (currentBuildTime > 0 && latestTime > 0) {
      return currentBuildTime >= latestTime;
    }
    return false;
  }

  /// Selects the matching downloadable asset URL for the current platform/extension.
  static String? selectAssetUrl(
    Map<String, dynamic> release, {
    required String operatingSystem,
    String? androidAbi,
    List<String>? androidAbis,
    String? ext,
  }) {
    final assets = release['assets'];
    if (assets is! List || assets.isEmpty) return null;
    final maps = assets
        .whereType<Map>()
        .map((e) => e.cast<String, dynamic>())
        .toList();
    final normalizedExt = (ext ?? '').trim().toLowerCase();
    final dotExt = normalizedExt.isEmpty
        ? ''
        : (normalizedExt.startsWith('.') ? normalizedExt : '.$normalizedExt');

    bool matchExt(String name) =>
        dotExt.isEmpty || name.toLowerCase().endsWith(dotExt);

    if (operatingSystem == 'android') {
      final candidateAbis = <String>[];
      void addAbi(String? raw) {
        final v = (raw ?? '').trim().toLowerCase();
        if (v.isNotEmpty && !candidateAbis.contains(v)) {
          candidateAbis.add(v);
        }
      }

      if (androidAbis != null) {
        for (final abi in androidAbis) {
          addAbi(abi);
        }
      }
      addAbi(androidAbi);

      for (final abi in candidateAbis) {
        for (final item in maps) {
          final name = item['name']?.toString() ?? '';
          final lower = name.toLowerCase();
          if (lower.contains(abi) && lower.endsWith('.apk') && matchExt(name)) {
            return item['browser_download_url']?.toString();
          }
        }
      }
      for (final item in maps) {
        final name = item['name']?.toString() ?? '';
        final lower = name.toLowerCase();
        if (lower.contains('arm64') &&
            lower.endsWith('.apk') &&
            matchExt(name)) {
          return item['browser_download_url']?.toString();
        }
      }
      for (final item in maps) {
        final name = item['name']?.toString() ?? '';
        if (name.toLowerCase().endsWith('.apk') && matchExt(name)) {
          return item['browser_download_url']?.toString();
        }
      }
      return null;
    }

    final platLower = operatingSystem.toLowerCase();
    for (final item in maps) {
      final name = item['name']?.toString() ?? '';
      final lower = name.toLowerCase();
      final matchesPlatform = lower.contains(platLower) ||
          (platLower == 'macos' &&
              (lower.contains('mac') || lower.contains('darwin')));
      if (matchesPlatform && matchExt(name)) {
        return item['browser_download_url']?.toString();
      }
    }
    return null;
  }

  /// 检查更新（[isAuto] 为 true 时在 Debug 模式静默跳过；手动触发始终真实检测）
  static Future<void> checkUpdate([bool isAuto = true]) {
    if (isAuto && kDebugMode) return Future<void>.value();
    if (_inFlightCheck != null) {
      if (!isAuto) {
        if (_inFlightIsManual) {
          SmartDialog.showToast('正在检查更新，请稍候...');
        } else {
          _inFlightIsManual = true;
          _promoteToManual = true;
          SmartDialog.showLoading(msg: '正在检查更新...');
        }
      }
      return _inFlightCheck!;
    }
    _inFlightIsManual = !isAuto;
    _promoteToManual = !isAuto;
    if (!isAuto) {
      SmartDialog.showLoading(msg: '正在检查更新...');
    }
    final future = _runCheckUpdate(isAuto);
    _inFlightCheck = future;
    return future;
  }

  static Future<void> _runCheckUpdate(bool isAuto) async {
    bool notifyUser() => !isAuto || _promoteToManual;

    try {
      final current = await resolveCurrentVersionInfo();
      final ua =
          'PiliPlus-A/${current.version == 'SNAPSHOT' ? 'dev' : current.version}';

      Future<Response<dynamic>> fetchUrl(
        String url, {
        bool isWebFallback = false,
      }) async {
        if (testFetcher case final fetcher?) {
          return fetcher(url);
        }
        final dio = _createGithubDio(ua, isWebFallback: isWebFallback);
        try {
          return await dio.get<dynamic>(url);
        } finally {
          dio.close(force: false);
        }
      }

      Map<String, dynamic>? data;
      String? lastErrorMessage;
      Object? lastError;

      // 1. Prefer /latest first, then ?per_page=20 (sorted by SemVer/buildCode).
      for (final url in const [
        '${Api.latestApp}/latest',
        '${Api.latestApp}?per_page=20',
      ]) {
        try {
          final attempt = await fetchUrl(url);
          final parsed = pickLatestRelease(
            attempt.data,
            statusCode: attempt.statusCode,
          );
          if (parsed.release != null) {
            data = parsed.release;
            break;
          }
          lastErrorMessage = parsed.errorMessage;
        } catch (e) {
          lastError = e;
        }
      }

      // 2. Fallback to github.com Releases Atom feed + expanded_assets HTML when
      //    REST API is rate-limited (403/429) or unreachable.
      if (data == null) {
        try {
          const atomUrl = '${Constants.sourceCodeUrl}/releases.atom';
          final atomRes = await fetchUrl(atomUrl, isWebFallback: true);
          if ((atomRes.statusCode ?? 0) >= 200 &&
              (atomRes.statusCode ?? 0) < 300) {
            final atomReleases = parseAtomReleases(
              atomRes.data?.toString() ?? '',
            );
            final parsedAtom = pickLatestRelease(atomReleases, statusCode: 200);
            if (parsedAtom.release != null) {
              data = Map<String, dynamic>.from(parsedAtom.release!);
              final tag = (data['tag_name']?.toString() ?? '').trim();
              if (tag.isNotEmpty) {
                try {
                  final assetsUrl =
                      '${Constants.sourceCodeUrl}/releases/expanded_assets/${Uri.encodeComponent(tag)}';
                  final assetsRes =
                      await fetchUrl(assetsUrl, isWebFallback: true);
                  if ((assetsRes.statusCode ?? 0) >= 200 &&
                      (assetsRes.statusCode ?? 0) < 300) {
                    data['assets'] = parseExpandedAssetsHtml(
                      assetsRes.data?.toString() ?? '',
                    );
                  }
                } catch (_) {}
              }
            } else {
              lastErrorMessage ??= parsedAtom.errorMessage;
            }
          }
        } catch (e) {
          lastError ??= e;
        }
      }

      if (notifyUser()) {
        await SmartDialog.dismiss(status: SmartStatus.loading);
      }

      if (data == null) {
        if (kDebugMode && lastError != null) {
          debugPrint('failed to check update: $lastError');
        }
        if (notifyUser()) {
          SmartDialog.showToast(
            lastErrorMessage ?? '检查更新失败，无法连接到 GitHub，请检查网络或代理',
          );
        }
        return;
      }

      final String latestTag = (data['tag_name'] as String? ?? '').trim();
      final bool isPrerelease = data['prerelease'] == true;
      final int latestBuildCode = extractReleaseBuildCode(data);
      final int latestSec =
          (DateTime.tryParse(
                    (data['published_at'] ?? data['created_at'])?.toString() ??
                        '',
                  )?.millisecondsSinceEpoch ??
                  0) ~/
              1000;

      if (isSameOrNewer(
        latestTag: latestTag,
        currentVersion: current.version,
        currentBuildCode: current.buildCode,
        latestBuildCode: latestBuildCode,
        currentBuildTime: current.buildTime,
        latestTime: latestSec,
        isLatestPrerelease: isPrerelease,
      )) {
        if (notifyUser()) {
          SmartDialog.showToast(
            '已是最新版本（当前 ${current.version}+${current.buildCode}，最新 $latestTag）',
          );
        }
        return;
      }

      final String rawBody = (data['body'] as String? ?? '').trim();
      final String releaseUrl =
          data['html_url']?.toString() ?? '${Constants.sourceCodeUrl}/releases';
      final releaseData = data;

      SmartDialog.show(
        animationType: SmartAnimationType.centerFade_otherSlide,
        builder: (context) {
          final colorScheme = ColorScheme.of(context);
          Widget downloadBtn(String text, {String? ext}) => TextButton(
                onPressed: () => onDownload(releaseData, ext: ext),
                child: Text(text),
              );
          return AlertDialog(
            title: Row(
              children: [
                const Text('🎉 发现新版本'),
                if (isPrerelease) ...[
                  const SizedBox(width: 8),
                  const Chip(
                    label: Text('预览版', style: TextStyle(fontSize: 11)),
                    visualDensity: VisualDensity.compact,
                    padding: EdgeInsets.zero,
                  ),
                ],
              ],
            ),
            content: SizedBox(
              width: 380,
              height: 280,
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '$latestTag（当前 ${current.version}+${current.buildCode}）',
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(rawBody.isNotEmpty ? rawBody : '暂无详细更新日志，请前往发布页查看。'),
                    const SizedBox(height: 8),
                    TextButton(
                      onPressed: () => PageUtils.launchURL(releaseUrl),
                      child: Text(
                        '前往 GitHub Release 发布页',
                        style: TextStyle(color: colorScheme.primary),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              if (notifyUser())
                TextButton(
                  onPressed: SmartDialog.dismiss,
                  child: Text(
                    '取消',
                    style: TextStyle(color: colorScheme.outline),
                  ),
                )
              else ...[
                TextButton(
                  onPressed: () {
                    SmartDialog.dismiss();
                    GStorage.setting.put(SettingBoxKey.autoUpdate, false);
                  },
                  child: Text(
                    '不再提醒',
                    style: TextStyle(color: colorScheme.outline),
                  ),
                ),
                TextButton(
                  onPressed: SmartDialog.dismiss,
                  child: Text(
                    '取消',
                    style: TextStyle(color: colorScheme.outline),
                  ),
                ),
              ],
              if (Platform.isWindows) ...[
                downloadBtn('便携版 zip', ext: 'zip'),
                downloadBtn('安装版 exe', ext: 'exe'),
              ] else if (Platform.isLinux) ...[
                downloadBtn('AppImage', ext: 'AppImage'),
                downloadBtn('deb', ext: 'deb'),
                downloadBtn('rpm', ext: 'rpm'),
                downloadBtn('tar.gz', ext: 'tar.gz'),
              ] else if (Platform.isMacOS) ...[
                downloadBtn('dmg', ext: 'dmg'),
                downloadBtn('zip', ext: 'zip'),
              ] else
                downloadBtn('下载安装包'),
            ],
          );
        },
      );
    } catch (e) {
      if (kDebugMode) debugPrint('failed to check update: $e');
      if (notifyUser()) {
        await SmartDialog.dismiss(status: SmartStatus.loading);
        SmartDialog.showToast('检查更新失败，请检查网络连接');
      }
    } finally {
      _inFlightCheck = null;
      _inFlightIsManual = false;
      _promoteToManual = false;
    }
  }

  /// 下载适用于当前系统的安装包，未匹配时回退至 Release 网页
  static Future<void> onDownload(
    Map<String, dynamic> data, {
    String? ext,
  }) async {
    SmartDialog.dismiss();
    try {
      String? abi;
      List<String>? abis;
      if (Platform.isAndroid) {
        final androidInfo = await DeviceInfoPlugin().androidInfo;
        abis = androidInfo.supportedAbis;
        abi = abis.firstOrNull;
      }
      final url = selectAssetUrl(
        data,
        operatingSystem: Platform.operatingSystem,
        androidAbi: abi,
        androidAbis: abis,
        ext: ext,
      );
      if (url != null && url.isNotEmpty) {
        await PageUtils.launchURL(url);
        return;
      }
    } catch (e) {
      if (kDebugMode) debugPrint('download error: $e');
    }
    final fallbackUrl =
        data['html_url']?.toString() ?? '${Constants.sourceCodeUrl}/releases/latest';
    await PageUtils.launchURL(fallbackUrl);
  }
}
