import 'dart:convert';
import 'dart:io' show HttpClient, Platform;

import 'package:PiliPlus/ai_agent/proxy/agent_proxy_service.dart';
import 'package:PiliPlus/build_config.dart';
import 'package:PiliPlus/common/constants.dart';
import 'package:PiliPlus/http/api.dart';
import 'package:PiliPlus/utils/app_theme_icons.dart';
import 'package:PiliPlus/utils/design_style.dart';
import 'package:PiliPlus/utils/page_utils.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:dio/dio.dart';
import 'package:dio/io.dart';
import 'package:flutter/foundation.dart' show kDebugMode, visibleForTesting;
import 'package:flutter/gestures.dart' show TapGestureRecognizer;
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';

typedef UpdateFetcher = Future<Response<dynamic>> Function(String url);

abstract final class Update {
  static const String releasesUrl = '${Constants.sourceCodeUrl}/releases';
  static const String latestReleaseWebUrl = '$releasesUrl/latest';
  static const String releasesAtomUrl = '$releasesUrl.atom';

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
    final bool useSystemProxy =
        Pref.enableSystemProxy &&
        Pref.systemProxyHost.isNotEmpty &&
        int.tryParse(Pref.systemProxyPort) != null;
    dio.httpClientAdapter = IOHttpClientAdapter(
      createHttpClient: () {
        final client = HttpClient()..idleTimeout = const Duration(seconds: 10);
        client.findProxy = (uri) {
          if (useSystemProxy) {
            return 'PROXY ${Pref.systemProxyHost}:${Pref.systemProxyPort}';
          }
          return AgentProxyService.instance.resolveProxyDirective(uri);
        };
        if (useSystemProxy || Pref.badCertificateCallback) {
          client.badCertificateCallback = (_, _, _) => true;
        }
        return client;
      },
    );
    return dio;
  }

  static const String _flutterBuildName =
      String.fromEnvironment('FLUTTER_BUILD_NAME');
  static const String _flutterBuildNumber =
      String.fromEnvironment('FLUTTER_BUILD_NUMBER');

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
      resolveCurrentVersionInfo({
    String? buildConfigName,
    int? buildConfigCode,
    int? buildConfigTime,
    String? flutterBuildName,
    String? flutterBuildNumber,
    Future<PackageInfo> Function()? packageInfoLoader,
  }) async {
    if (testCurrentVersionLoader case final override?) {
      return override;
    }
    String ver = (buildConfigName ?? BuildConfig.versionName).trim();
    int code = buildConfigCode ?? BuildConfig.versionCode;
    final int buildTime = buildConfigTime ?? BuildConfig.buildTime;
    final String envName = (flutterBuildName ?? _flutterBuildName).trim();
    final String envNum = (flutterBuildNumber ?? _flutterBuildNumber).trim();

    if (ver.isEmpty || ver == 'SNAPSHOT') {
      ({String version, int buildCode})? envNorm;
      if (envName.isNotEmpty) {
        envNorm = normalizePlatformVersion(
          envName,
          envNum,
          fallbackCode: code,
        );
        if (envNorm.version != 'SNAPSHOT') {
          ver = envNorm.version;
          code = envNorm.buildCode;
        }
      }
      try {
        final info = await (packageInfoLoader ?? PackageInfo.fromPlatform)();
        final pkgNorm = normalizePlatformVersion(
          info.version,
          info.buildNumber,
          fallbackCode: code,
        );
        // Flutter on Windows resets 4-part --build-name values (e.g. 2.2.1.1)
        // to Win32 PE VERSIONINFO "1.0.0+0". Refuse that synthetic downgrade
        // when FLUTTER_BUILD_NAME carries a real version string.
        final isWinPeFallback = pkgNorm.version == '1.0.0' &&
            envNorm != null &&
            envNorm.version != 'SNAPSHOT' &&
            envNorm.version != '1.0.0';
        if (!isWinPeFallback && pkgNorm.version != 'SNAPSHOT') {
          if (ver.isEmpty ||
              ver == 'SNAPSHOT' ||
              parseSemverParts(pkgNorm.version).length >=
                  parseSemverParts(ver).length) {
            ver = pkgNorm.version;
          }
        }
        final parsedPkgBuild = int.tryParse(info.buildNumber.trim());
        if (parsedPkgBuild != null && parsedPkgBuild > 0) {
          if (!isWinPeFallback || parsedPkgBuild > code) {
            code = parsedPkgBuild;
          }
        }
      } catch (_) {}
    } else if (ver.contains('+')) {
      final normalized = normalizePlatformVersion(ver, '$code', fallbackCode: code);
      ver = normalized.version;
      code = normalized.buildCode;
    }
    return (
      version: ver.isEmpty ? 'SNAPSHOT' : ver,
      buildCode: code,
      buildTime: buildTime,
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

  static final RegExp _numericEntityDecimal = RegExp(r'&#(\d+);');
  static final RegExp _numericEntityHex =
      RegExp(r'&#x([0-9a-fA-F]+);', caseSensitive: false);

  static String _decodeHtmlEntities(String input) {
    String decodePass(String text) {
      var out = text
          .replaceAll('&lt;', '<')
          .replaceAll('&gt;', '>')
          .replaceAll('&quot;', '"')
          .replaceAll('&#39;', "'")
          .replaceAll('&apos;', "'")
          .replaceAll('&nbsp;', ' ')
          .replaceAll('&mdash;', '—')
          .replaceAll('&ndash;', '–')
          .replaceAll('&hellip;', '…')
          .replaceAll('&bull;', '•')
          .replaceAll('&middot;', '·')
          .replaceAll('&rarr;', '→')
          .replaceAll('&larr;', '←')
          .replaceAll('&times;', '×')
          .replaceAll('&copy;', '©')
          .replaceAll('&amp;', '&');
      out = out.replaceAllMapped(_numericEntityDecimal, (m) {
        final code = int.tryParse(m.group(1)!);
        if (code == null || code <= 0 || code > 0x10FFFF) return m.group(0)!;
        return String.fromCharCode(code);
      });
      out = out.replaceAllMapped(_numericEntityHex, (m) {
        final code = int.tryParse(m.group(1)!, radix: 16);
        if (code == null || code <= 0 || code > 0x10FFFF) return m.group(0)!;
        return String.fromCharCode(code);
      });
      return out;
    }

    // Run a second pass only to unwrap double-escaped entities like `&amp;gt;`.
    var result = decodePass(input);
    if (result != input && result.contains('&')) {
      result = decodePass(result);
    }
    return result;
  }

  static String _stripInlineTags(String html) {
    return _decodeHtmlEntities(
      html
          .replaceAll(
            RegExp(r'<(script|style|svg)\b[^>]*>[\s\S]*?</\1>',
                caseSensitive: false),
            '',
          )
          .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), ' ')
          .replaceAll(RegExp(r'<[^>]+>'), ''),
    ).replaceAll(RegExp(r'[ \t]+'), ' ').trim();
  }

  static String _formatHtmlTables(String html) {
    return html.replaceAllMapped(
      RegExp(r'<table\b[^>]*>([\s\S]*?)</table>', caseSensitive: false),
      (tableMatch) {
        final tableHtml = tableMatch.group(1) ?? '';
        final rowRegex = RegExp(r'<tr\b[^>]*>([\s\S]*?)</tr>', caseSensitive: false);
        final cellRegex = RegExp(r'<t[hd]\b[^>]*>([\s\S]*?)</t[hd]>', caseSensitive: false);
        final thRegex = RegExp(r'<th\b', caseSensitive: false);
        final rows = <String>[];
        for (final rowMatch in rowRegex.allMatches(tableHtml)) {
          final rowInner = rowMatch.group(1) ?? '';
          final isHeader = thRegex.hasMatch(rowInner) &&
              !RegExp(r'<td\b', caseSensitive: false).hasMatch(rowInner);
          final cells = <String>[];
          for (final cellMatch in cellRegex.allMatches(rowInner)) {
            final text = _stripInlineTags(cellMatch.group(1) ?? '');
            if (text.isNotEmpty) {
              cells.add(text);
            }
          }
          if (cells.isEmpty) continue;
          if (isHeader) {
            rows.add('【${cells.join(' · ')}】');
          } else if (cells.length >= 3) {
            rows.add('• ${cells.first} · ${cells[1]} — ${cells.sublist(2).join(' · ')}');
          } else if (cells.length == 2) {
            rows.add('• ${cells[0]}：${cells[1]}');
          } else {
            rows.add('• ${cells.first}');
          }
        }
        return rows.isEmpty ? '' : '\n${rows.join('\n')}\n';
      },
    );
  }

  static String _stripAtomHtml(String escapedHtml) {
    var decoded = _decodeHtmlEntities(escapedHtml).trim();
    if (decoded.isEmpty || decoded.toLowerCase() == 'no content.') {
      return '';
    }
    decoded = decoded.replaceAll(
      RegExp(r'<(script|style|svg)\b[^>]*>[\s\S]*?</\1>', caseSensitive: false),
      '',
    );
    decoded = _formatHtmlTables(decoded);
    decoded = decoded
        .replaceAll(RegExp(r'<hr\s*/?>', caseSensitive: false), '\n\n')
        .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n')
        .replaceAllMapped(
          RegExp(r'<h[1-6][^>]*>([\s\S]*?)</h[1-6]>', caseSensitive: false),
          (m) {
            final title = _stripInlineTags(m.group(1) ?? '');
            return title.isEmpty ? '' : '\n\n$title\n';
          },
        )
        .replaceAll(
          RegExp(r'</(p|div|li|tr|blockquote|pre)>', caseSensitive: false),
          '\n',
        )
        .replaceAll(RegExp(r'<li[^>]*>', caseSensitive: false), '• ')
        .replaceAll(RegExp(r'<[^>]+>'), '');
    decoded = _decodeHtmlEntities(decoded);

    final lines = <String>[];
    for (final rawLine in decoded.split('\n')) {
      final cleaned = rawLine.replaceAll(RegExp(r'[ \t]+'), ' ').trim();
      if (cleaned == '•' || cleaned == '-') {
        continue;
      }
      lines.add(cleaned);
    }
    var normalized = lines
        .join('\n')
        .replaceAll(RegExp(r'\n{3,}'), '\n\n')
        .trim();
    if (normalized.toLowerCase() == 'no content.') {
      return '';
    }
    return normalized;
  }

  static final RegExp _htmlTagRegExp =
      RegExp(r'</?[a-zA-Z][a-zA-Z0-9-]*(?:\s+[^>]*)?>');

  static bool _looksLikeAtomEscapedHtml(String raw) {
    return raw.contains(RegExp(r'&lt;/?[a-zA-Z]')) &&
        !raw.contains(
          RegExp(
            r'<(?:p|div|h[1-6]|table|ul|ol|li|blockquote|pre|br|hr|details|g-emoji)\b',
            caseSensitive: false,
          ),
        );
  }

  static String _cleanHtmlCellMarkdown(String html) {
    final out = html
        .replaceAllMapped(
          RegExp(r'<g-emoji\b[^>]*>([\s\S]*?)</g-emoji>', caseSensitive: false),
          (m) => m.group(1) ?? '',
        )
        .replaceAllMapped(
          RegExp(r'''<a\b[^>]*href=["']([^"']+)["'][^>]*>([\s\S]*?)</a>''',
              caseSensitive: false),
          (m) {
            final href = _decodeHtmlEntities(m.group(1)?.trim() ?? '');
            final inner = _stripInlineTags(m.group(2) ?? '');
            if (href.isEmpty) return inner;
            if (inner.isEmpty) {
              return href.startsWith('#') ? '' : href;
            }
            return '[$inner]($href)';
          },
        )
        .replaceAllMapped(
          RegExp(r'<(?:code|kbd)\b[^>]*>([\s\S]*?)</(?:code|kbd)>', caseSensitive: false),
          (m) {
            final code = _stripInlineTags(m.group(1) ?? '').replaceAll('`', r'\`');
            return code.isEmpty ? '' : '`$code`';
          },
        )
        .replaceAllMapped(
          RegExp(r'<(?:strong|b)\b[^>]*>([\s\S]*?)</(?:strong|b)>', caseSensitive: false),
          (m) {
            final bold = _stripInlineTags(m.group(1) ?? '');
            return bold.isEmpty ? '' : '**$bold**';
          },
        )
        .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), ' ')
        .replaceAll(_htmlTagRegExp, '');
    return _decodeHtmlEntities(out)
        .replaceAll('|', r'\|')
        .replaceAll(RegExp(r'[ \t]+'), ' ')
        .trim();
  }

  static String _htmlToMarkdown(String raw, {bool? atomEscaped}) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty || trimmed.toLowerCase() == 'no content.') {
      return '';
    }
    final isAtomEscaped = atomEscaped ?? _looksLikeAtomEscapedHtml(trimmed);
    var working = trimmed.replaceAll('\r\n', '\n');

    final protectedCode = <String>[];
    String protectCode(String snippet) {
      final token = '\uE000CODE_${protectedCode.length}\uE001';
      protectedCode.add(snippet);
      return token;
    }

    if (isAtomEscaped) {
      working = working
          .replaceAll('&lt;', '<')
          .replaceAll('&gt;', '>')
          .replaceAll('&quot;', '"')
          .replaceAll('&apos;', "'")
          .replaceAll('&#39;', "'")
          .replaceAll('&amp;', '&');
    } else {
      working = working.replaceAllMapped(
        RegExp(r'```[\s\S]*?```'),
        (m) => protectCode(m.group(0)!),
      );
      working = working.replaceAllMapped(
        RegExp(r'`[^`\n]+`'),
        (m) => protectCode(m.group(0)!),
      );
    }

    working = working
        .replaceAll(
          RegExp(r'<(script|style|svg)\b[^>]*>[\s\S]*?</\1>', caseSensitive: false),
          '',
        )
        .replaceAll(RegExp(r'<!--[\s\S]*?-->'), '');

    working = working.replaceAllMapped(
      RegExp(
        r'<pre\b[^>]*>\s*<code\b([^>]*)>([\s\S]*?)</code>\s*</pre>',
        caseSensitive: false,
      ),
      (m) {
        final attrs = m.group(1) ?? '';
        final langMatch = RegExp(r'language-([a-zA-Z0-9_+-]+)').firstMatch(attrs);
        final lang = langMatch?.group(1) ?? '';
        final code = _decodeHtmlEntities(
          (m.group(2) ?? '').replaceAll(_htmlTagRegExp, ''),
        ).trimRight();
        return '\n\n${protectCode('```$lang\n$code\n```')}\n\n';
      },
    );

    working = working.replaceAllMapped(
      RegExp(r'<table\b[^>]*>([\s\S]*?)</table>', caseSensitive: false),
      (tableMatch) {
        final tableHtml = tableMatch.group(1) ?? '';
        final rowRegex = RegExp(r'<tr\b[^>]*>([\s\S]*?)</tr>', caseSensitive: false);
        final cellRegex = RegExp(r'<t[hd]\b[^>]*>([\s\S]*?)</t[hd]>', caseSensitive: false);
        final parsedRows = <({bool isHeader, List<String> cells})>[];
        var maxCols = 0;
        for (final rowMatch in rowRegex.allMatches(tableHtml)) {
          final rowInner = rowMatch.group(1) ?? '';
          final isHeader = RegExp(r'<th\b', caseSensitive: false).hasMatch(rowInner) &&
              !RegExp(r'<td\b', caseSensitive: false).hasMatch(rowInner);
          final cells = <String>[];
          for (final cellMatch in cellRegex.allMatches(rowInner)) {
            cells.add(_cleanHtmlCellMarkdown(cellMatch.group(1) ?? ''));
          }
          if (cells.every((c) => c.isEmpty)) continue;
          if (cells.length > maxCols) maxCols = cells.length;
          parsedRows.add((isHeader: isHeader, cells: cells));
        }
        if (parsedRows.isEmpty || maxCols == 0) return '';
        final mdRows = <String>[];
        var emittedSeparator = false;
        for (int i = 0; i < parsedRows.length; i++) {
          final row = parsedRows[i];
          final padded = [
            ...row.cells,
            for (int k = row.cells.length; k < maxCols; k++) '',
          ];
          mdRows.add('| ${padded.join(' | ')} |');
          if (i == 0 && !emittedSeparator) {
            mdRows.add('| ${List.filled(maxCols, '---').join(' | ')} |');
            emittedSeparator = true;
          }
        }
        return '\n\n${mdRows.join('\n')}\n\n';
      },
    );

    working = working
        .replaceAllMapped(
          RegExp(r'<g-emoji\b[^>]*>([\s\S]*?)</g-emoji>', caseSensitive: false),
          (m) => m.group(1) ?? '',
        )
        .replaceAllMapped(
          RegExp(r'<img\b[^>]*alt="([^"]*)"[^>]*>', caseSensitive: false),
          (m) {
            final alt = _decodeHtmlEntities(m.group(1)?.trim() ?? '');
            if (alt.isEmpty ||
                RegExp(r'badge|shield|status|build|license', caseSensitive: false)
                    .hasMatch(alt)) {
              return '';
            }
            return '[$alt]';
          },
        )
        .replaceAll(RegExp(r'<img\b[^>]*>', caseSensitive: false), '')
        .replaceAllMapped(
          RegExp(r'''<a\b[^>]*href=["']([^"']+)["'][^>]*>([\s\S]*?)</a>''',
              caseSensitive: false),
          (m) {
            final href = _decodeHtmlEntities(m.group(1)?.trim() ?? '');
            final rawInner = (m.group(2) ?? '')
                .replaceAllMapped(
                  RegExp(r'<(?:code|kbd)\b[^>]*>([\s\S]*?)</(?:code|kbd)>',
                      caseSensitive: false),
                  (innerMatch) => innerMatch.group(1) ?? '',
                )
                .replaceAll(_htmlTagRegExp, '');
            final inner = _decodeHtmlEntities(rawInner)
                .replaceAll(RegExp(r'\s+'), ' ')
                .trim();
            if (href.isEmpty) return inner;
            if (inner.isEmpty) {
              return href.startsWith('#') ? '' : href;
            }
            return '[$inner]($href)';
          },
        )
        .replaceAllMapped(
          RegExp(r'<h([1-6])\b[^>]*>([\s\S]*?)</h\1>', caseSensitive: false),
          (m) {
            final level = (int.tryParse(m.group(1) ?? '2') ?? 2).clamp(1, 6);
            final title = _cleanHtmlCellMarkdown(m.group(2) ?? '').replaceAll(r'\|', '|');
            return title.isEmpty ? '' : '\n\n${'#' * level} $title\n\n';
          },
        )
        .replaceAllMapped(
          RegExp(r'<summary\b[^>]*>([\s\S]*?)</summary>', caseSensitive: false),
          (m) {
            final summary = _stripInlineTags(m.group(1) ?? '');
            return summary.isEmpty ? '\n' : '\n\n**$summary**\n\n';
          },
        )
        .replaceAllMapped(
          RegExp(r'<(?:strong|b)\b[^>]*>([\s\S]*?)</(?:strong|b)>', caseSensitive: false),
          (m) {
            final inner = (m.group(1) ?? '').replaceAll(_htmlTagRegExp, '').trim();
            return inner.isEmpty ? '' : '**$inner**';
          },
        )
        .replaceAllMapped(
          RegExp(r'<(?:code|kbd)\b[^>]*>([\s\S]*?)</(?:code|kbd)>', caseSensitive: false),
          (m) {
            final inner = _decodeHtmlEntities((m.group(1) ?? '').replaceAll(_htmlTagRegExp, ''))
                .trim();
            return inner.isEmpty ? '' : protectCode('`$inner`');
          },
        )
        .replaceAllMapped(
          RegExp(r'<(?:em|i)\b[^>]*>([\s\S]*?)</(?:em|i)>', caseSensitive: false),
          (m) {
            final inner = (m.group(1) ?? '').replaceAll(_htmlTagRegExp, '').trim();
            return inner.isEmpty ? '' : '*$inner*';
          },
        )
        .replaceAllMapped(
          RegExp(r'<(?:del|s)\b[^>]*>([\s\S]*?)</(?:del|s)>', caseSensitive: false),
          (m) {
            final inner = (m.group(1) ?? '').replaceAll(_htmlTagRegExp, '').trim();
            return inner.isEmpty ? '' : '~~$inner~~';
          },
        )
        .replaceAllMapped(
          RegExp(r'<blockquote\b[^>]*>([\s\S]*?)</blockquote>', caseSensitive: false),
          (m) {
            final inner = (m.group(1) ?? '')
                .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n')
                .replaceAll(RegExp(r'</(p|div|li)>', caseSensitive: false), '\n')
                .replaceAll(_htmlTagRegExp, '');
            final lines = inner
                .split('\n')
                .map((l) => l.trim())
                .where((l) => l.isNotEmpty)
                .map((l) => l.startsWith('>') ? l : '> $l')
                .toList();
            return lines.isEmpty ? '' : '\n\n${lines.join('\n')}\n\n';
          },
        )
        .replaceAll(RegExp(r'<hr\s*/?>', caseSensitive: false), '\n\n---\n\n')
        .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n')
        .replaceAll(RegExp(r'<li\b[^>]*>', caseSensitive: false), '\n- ')
        .replaceAll(
          RegExp(r'</?(?:p|div|details|section|article|ul|ol|header|footer|sub|sup|span|li)\b[^>]*>',
              caseSensitive: false),
          '\n',
        )
        .replaceAll(_htmlTagRegExp, '');

    working = _decodeHtmlEntities(working);
    for (int i = 0; i < protectedCode.length; i++) {
      working = working.replaceAll('\uE000CODE_$i\uE001', protectedCode[i]);
    }

    final lines = <String>[];
    for (final line in working.split('\n')) {
      final trimmedRight = line.trimRight();
      if (trimmedRight.trim().isEmpty) {
        lines.add('');
        continue;
      }
      final leadMatch = RegExp(r'^([ \t]*)([\s\S]*)$').firstMatch(trimmedRight)!;
      final indent = (leadMatch.group(1) ?? '').replaceAll('\t', '  ');
      final body = (leadMatch.group(2) ?? '').replaceAll(RegExp(r'[ \t]+'), ' ').trim();
      if (body == '-' || body == '•') continue;
      lines.add(indent.length <= 8 ? '$indent$body' : body);
    }

    final normalized = lines
        .join('\n')
        .replaceAll(RegExp(r'\n{3,}'), '\n\n')
        .trim();
    if (normalized.toLowerCase() == 'no content.') {
      return '';
    }
    return normalized;
  }

  /// Normalizes release changelog bodies (REST Markdown, mixed Markdown+HTML,
  /// or HTML web/Atom content) into canonical Markdown for rich rendering.
  static String normalizeReleaseMarkdown(String rawBody) {
    return _htmlToMarkdown(rawBody);
  }

  /// Normalizes release changelog notes into clean plain text whether they
  /// originate from GitHub REST Markdown (possibly with inline HTML tags) or HTML fallbacks.
  static String formatReleaseNotes(String rawBody) {
    final normalizedMd = normalizeReleaseMarkdown(rawBody);
    if (normalizedMd.isEmpty) {
      return '';
    }

    final out = <String>[];
    var inFence = false;
    for (final rawLine in normalizedMd.split('\n')) {
      final line = rawLine.trimRight();
      final t = line.trim();
      if (t.startsWith('```')) {
        inFence = !inFence;
        continue;
      }
      if (inFence) {
        out.add(t);
        continue;
      }
      if (RegExp(r'^[-*_]{3,}$').hasMatch(t)) {
        if (out.isNotEmpty && out.last.isNotEmpty) {
          out.add('');
        }
        continue;
      }
      // Skip Markdown table separator rows (`| :--- | :--- |`).
      if (RegExp(r'^\|?[\s:\-|]+\|[\s:\-|]*$').hasMatch(t) &&
          t.contains('-')) {
        continue;
      }
      // Convert Markdown table rows (`| Platform | File | Note |`) cleanly.
      if (t.startsWith('|') && t.endsWith('|') && t.length > 2) {
        final cells = t
            .substring(1, t.length - 1)
            .split(RegExp(r'(?<!\\)\|'))
            .map((c) => _cleanInlineMarkdown(c.replaceAll(r'\|', '|').trim()))
            .where((c) => c.isNotEmpty)
            .toList();
        if (cells.length >= 3) {
          out.add('• ${cells[0]} · ${cells[1]} — ${cells.sublist(2).join(' · ')}');
        } else if (cells.length == 2) {
          out.add('• ${cells[0]}：${cells[1]}');
        } else if (cells.length == 1) {
          out.add('• ${cells.first}');
        }
        continue;
      }
      var clean = line.trimRight();
      final trimmedStart = clean.trimLeft();
      final indentCount = clean.length - trimmedStart.length;
      if (trimmedStart.startsWith(RegExp(r'#{1,6}\s+'))) {
        clean = trimmedStart.replaceFirst(RegExp(r'^#{1,6}\s+'), '');
      } else if (trimmedStart.startsWith('>')) {
        clean = trimmedStart.replaceFirst(RegExp(r'^>\s*'), '▍ ');
      } else if (RegExp(r'^[-*+]\s+').hasMatch(trimmedStart)) {
        final prefixIndent = indentCount >= 2 ? '  ' : '';
        clean = '$prefixIndent• ${trimmedStart.replaceFirst(RegExp(r'^[-*+]\s+'), '')}';
      } else {
        clean = trimmedStart;
      }
      final leadSpaces = clean.startsWith('  • ') ? '  ' : '';
      final cleanedInline = _cleanInlineMarkdown(clean.trimLeft());
      out.add('$leadSpaces$cleanedInline');
    }

    return out.join('\n').replaceAll(RegExp(r'\n{3,}'), '\n\n').trim();
  }

  static String _cleanInlineMarkdown(String text) {
    return text
        .replaceAllMapped(
          RegExp(r'!\[([^\]]*)\]\([^)]+\)'),
          (m) => m.group(1) ?? '',
        )
        .replaceAllMapped(
          RegExp(r'\[([^\]]+)\]\([^)]+\)'),
          (m) => m.group(1) ?? '',
        )
        .replaceAllMapped(
          RegExp(r'`([^`]+)`'),
          (m) => m.group(1) ?? '',
        )
        .replaceAllMapped(
          RegExp(r'~~([^~]+)~~'),
          (m) => m.group(1) ?? '',
        )
        .replaceAll('**', '')
        .replaceAll('__', '')
        .replaceAllMapped(
          RegExp(r'(?<!\w)\*([^*\n]+)\*(?!\w)'),
          (m) => m.group(1) ?? '',
        )
        .replaceAll(RegExp(r'[ \t]+'), ' ')
        .trim();
  }

  /// Parses GitHub `/releases/tag/<tag>` web HTML into a release map when REST API
  /// is rate-limited or `releases.atom` contains truncated/`No content.` entries.
  static Map<String, dynamic>? parseReleaseTagHtml(
    String html, {
    String? fallbackTag,
    String? releaseUrl,
  }) {
    if (html.trim().isEmpty) return null;

    String tag = (fallbackTag ?? '').trim();
    final ogUrlMatch = RegExp(
      r'<(?:meta[^>]+property="og:url"[^>]+content|link[^>]+rel="canonical"[^>]+href)="([^"]*/releases/tag/[^"]+)"',
      caseSensitive: false,
    ).firstMatch(html);
    final canonicalHref = ogUrlMatch?.group(1)?.trim() ?? '';
    if (canonicalHref.isNotEmpty) {
      final uri = Uri.tryParse(_decodeHtmlEntities(canonicalHref));
      if (uri != null && uri.pathSegments.isNotEmpty) {
        final parsedTag = Uri.decodeComponent(uri.pathSegments.last).trim();
        if (parsedTag.isNotEmpty) {
          tag = parsedTag;
        }
      }
    }
    if (tag.isEmpty) {
      final tagLink = RegExp(
        r'/releases/tag/([^"/?#<>]+)',
        caseSensitive: false,
      ).firstMatch(html);
      if (tagLink != null) {
        tag = Uri.decodeComponent(tagLink.group(1)!).trim();
      }
    }
    if (tag.isEmpty) return null;

    final h1Match = RegExp(
      r'<h1\b[^>]*>([\s\S]*?)</h1>',
      caseSensitive: false,
    ).firstMatch(html);
    final title = _stripInlineTags(h1Match?.group(1) ?? '');

    final timeMatch = RegExp(
      r'<relative-time[^>]+datetime="([^"]+)"',
      caseSensitive: false,
    ).firstMatch(html);
    final publishedAt = timeMatch?.group(1)?.trim() ?? '';

    final mdIdx = html.indexOf('class="markdown-body');
    String body = '';
    String bodyMarkdown = '';
    if (mdIdx >= 0) {
      final start = html.indexOf('>', mdIdx);
      if (start >= 0) {
        final sub = html.substring(start + 1);
        final divToken = RegExp(r'<(/?)div\b', caseSensitive: false);
        var depth = 1;
        int? matchedEnd;
        for (final m in divToken.allMatches(sub)) {
          if (m.group(1) == '/') {
            depth--;
            if (depth == 0) {
              matchedEnd = m.start;
              break;
            }
          } else {
            depth++;
          }
        }
        final int end;
        if (matchedEnd != null && matchedEnd > 0) {
          end = matchedEnd;
        } else {
          final endCandidates = [
            sub.indexOf('<!-- /releases/show'),
            sub.indexOf('<div class="Box Box--condensed'),
            sub.indexOf('<details'),
            sub.indexOf('</main>'),
          ].where((i) => i > 0).toList();
          end = endCandidates.isEmpty
              ? sub.length
              : (endCandidates..sort()).first;
        }
        final rawSection = sub.substring(0, end);
        body = _stripAtomHtml(rawSection);
        bodyMarkdown = _htmlToMarkdown(rawSection, atomEscaped: false);
      }
    }

    final isPrerelease = _hasPrereleaseTag(tag) ||
        RegExp(r'>\s*Pre-release\s*<', caseSensitive: false).hasMatch(html);
    final assets = parseExpandedAssetsHtml(html);

    final resolvedHtmlUrl = (releaseUrl != null &&
            releaseUrl.isNotEmpty &&
            releaseUrl.contains('/releases/'))
        ? releaseUrl
        : '$releasesUrl/tag/${Uri.encodeComponent(tag)}';

    return <String, dynamic>{
      'tag_name': tag,
      'name': title.isNotEmpty ? title : tag,
      'draft': false,
      'prerelease': isPrerelease,
      'published_at': publishedAt,
      'created_at': publishedAt,
      'html_url': resolvedHtmlUrl,
      'body': body,
      'body_markdown': bodyMarkdown,
      'assets': assets,
    };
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
      final bodyMarkdown = rawContent.isNotEmpty
          ? _htmlToMarkdown(rawContent, atomEscaped: true)
          : '';
      final htmlUrl = href.contains('/releases/')
          ? href
          : '$releasesUrl/tag/${Uri.encodeComponent(tag)}';

      out.add(<String, dynamic>{
        'tag_name': tag,
        'name': title.isNotEmpty ? title : tag,
        'draft': false,
        'prerelease': _hasPrereleaseTag(tag),
        'published_at': updated,
        'created_at': updated,
        'html_url': htmlUrl,
        'body': body,
        'body_markdown': bodyMarkdown,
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
    final currentIsPre = _hasPrereleaseTag(currentVersion);
    final latestIsPre = isLatestPrerelease || _hasPrereleaseTag(latestTag);

    if (lParts.isNotEmpty && cParts.isNotEmpty) {
      final cmp = _compareSemverLists(cParts, lParts);
      if (cmp > 0) return true;
      if (cmp < 0) {
        // pubspec.yaml restricts Flutter/Dart apps to 3-part SemVer (X.Y.Z+code),
        // while hotfix tags can be 4-part (e.g., v2.2.1.1+40). Monotonic buildCode
        // breaks ties so the same/newer build never triggers a false update prompt.
        final isThreePartForFourPartHotfix = !currentIsPre &&
            cParts.length == 3 &&
            lParts.length >= 4 &&
            cParts[0] == lParts[0] &&
            cParts[1] == lParts[1] &&
            cParts[2] == lParts[2];
        if (!currentIsPre &&
            latestBuildCode > 0 &&
            currentBuildCode > latestBuildCode) {
          return true;
        }
        if (isThreePartForFourPartHotfix) {
          if (latestBuildCode > 0 && currentBuildCode >= latestBuildCode) {
            return true;
          }
          if (latestBuildCode == 0 &&
              currentBuildTime > 0 &&
              latestTime > 0 &&
              currentBuildTime >= latestTime) {
            return true;
          }
        }
        return false;
      }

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
    if (latestBuildCode > 0 && currentBuildCode > 0) {
      return currentBuildCode >= latestBuildCode;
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
          (platLower == 'windows' &&
              (lower.contains('win64') ||
                  lower.contains('win_x64') ||
                  lower.contains('win-x64'))) ||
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

      // 1. Prefer /latest first; only probe ?per_page=20 if not rate-limited.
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
            data = Map<String, dynamic>.from(parsed.release!);
            break;
          }
          lastErrorMessage = parsed.errorMessage;
          if (attempt.statusCode == 403 || attempt.statusCode == 429) {
            break;
          }
        } catch (e) {
          lastError = e;
        }
      }

      // 2. Fallback to GitHub Releases web endpoints (/releases/latest first,
      //    then releases.atom + /releases/tag/<tag>) & expanded_assets HTML when
      //    REST API is rate-limited or unreachable.
      if (data == null) {
        // 2a. Prefer GitHub's canonical /releases/latest page directly so we always
        //     follow the authoritative published Release rather than guessing from feeds.
        try {
          final latestWebRes = await fetchUrl(
            latestReleaseWebUrl,
            isWebFallback: true,
          );
          if ((latestWebRes.statusCode ?? 0) >= 200 &&
              (latestWebRes.statusCode ?? 0) < 300) {
            final latestRelease = parseReleaseTagHtml(
              latestWebRes.data?.toString() ?? '',
            );
            if (latestRelease != null) {
              data = Map<String, dynamic>.from(latestRelease);
            }
          }
        } catch (e) {
          lastError ??= e;
        }

        // 2b. Fallback to releases.atom if /releases/latest didn't yield a tag release.
        if (data == null) {
          try {
            final atomRes = await fetchUrl(releasesAtomUrl, isWebFallback: true);
            if ((atomRes.statusCode ?? 0) >= 200 &&
                (atomRes.statusCode ?? 0) < 300) {
              final atomReleases = parseAtomReleases(
                atomRes.data?.toString() ?? '',
              );
              final parsedAtom = pickLatestRelease(atomReleases, statusCode: 200);
              if (parsedAtom.release != null) {
                data = Map<String, dynamic>.from(parsedAtom.release!);
              } else {
                lastErrorMessage ??= parsedAtom.errorMessage;
              }
            }
          } catch (e) {
            lastError ??= e;
          }

          // If Atom gave no body or missing metadata, enrich from /releases/tag/<tag>.
          final atomTag = (data?['tag_name']?.toString() ?? '').trim();
          final atomBody = (data?['body']?.toString() ?? '').trim();
          if ((data == null || atomBody.isEmpty) && atomTag.isNotEmpty) {
            try {
              final tagPageUrl = '$releasesUrl/tag/${Uri.encodeComponent(atomTag)}';
              final webRes = await fetchUrl(tagPageUrl, isWebFallback: true);
              if ((webRes.statusCode ?? 0) >= 200 &&
                  (webRes.statusCode ?? 0) < 300) {
                final tagRelease = parseReleaseTagHtml(
                  webRes.data?.toString() ?? '',
                  fallbackTag: atomTag,
                  releaseUrl: tagPageUrl,
                );
                if (tagRelease != null) {
                  if (data == null) {
                    data = tagRelease;
                  } else {
                    if (atomBody.isEmpty &&
                        (tagRelease['body']?.toString() ?? '').isNotEmpty) {
                      data['body'] = tagRelease['body'];
                    }
                    if ((data['body_markdown']?.toString() ?? '').trim().isEmpty &&
                        (tagRelease['body_markdown']?.toString() ?? '').isNotEmpty) {
                      data['body_markdown'] = tagRelease['body_markdown'];
                    }
                    if (tagRelease['prerelease'] == true) {
                      data['prerelease'] = true;
                    }
                    final tagTime = tagRelease['published_at']?.toString() ?? '';
                    if ((data['published_at']?.toString() ?? '').isEmpty &&
                        tagTime.isNotEmpty) {
                      data['published_at'] = tagTime;
                      data['created_at'] = tagTime;
                    }
                    final existingAssets = data['assets'];
                    final parsedTagAssets = tagRelease['assets'];
                    if ((existingAssets is! List || existingAssets.isEmpty) &&
                        parsedTagAssets is List &&
                        parsedTagAssets.isNotEmpty) {
                      data['assets'] = parsedTagAssets;
                    }
                  }
                }
              }
            } catch (e) {
              lastError ??= e;
            }
          }
        }

        final tag = (data?['tag_name']?.toString() ?? '').trim();
        final currentAssets = data?['assets'];
        if (data != null &&
            tag.isNotEmpty &&
            (currentAssets is! List || currentAssets.isEmpty)) {
          try {
            final assetsUrl =
                '$releasesUrl/expanded_assets/${Uri.encodeComponent(tag)}';
            final assetsRes = await fetchUrl(assetsUrl, isWebFallback: true);
            if ((assetsRes.statusCode ?? 0) >= 200 &&
                (assetsRes.statusCode ?? 0) < 300) {
              final expanded = parseExpandedAssetsHtml(
                assetsRes.data?.toString() ?? '',
              );
              if (expanded.isNotEmpty) {
                data['assets'] = expanded;
              }
            }
          } catch (_) {}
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

      final String rawMarkdownSource =
          (data['body_markdown'] as String?)?.trim().isNotEmpty == true
              ? data['body_markdown'] as String
              : (data['body'] as String? ?? '');
      final String richMarkdownBody =
          normalizeReleaseMarkdown(rawMarkdownSource);
      final String formattedBody = formatReleaseNotes(
        data['body'] as String? ?? '',
      );
      final rawHtmlUrl = data['html_url']?.toString().trim() ?? '';
      final String releaseUrl = rawHtmlUrl.contains('/releases/')
          ? rawHtmlUrl
          : (latestTag.isNotEmpty
              ? '$releasesUrl/tag/${Uri.encodeComponent(latestTag)}'
              : releasesUrl);
      final rawPublished =
          (data['published_at'] ?? data['created_at'])?.toString() ?? '';
      final parsedDt = DateTime.tryParse(rawPublished)?.toLocal();
      String twoDigits(int n) => n < 10 ? '0$n' : '$n';
      final String publishedDate = parsedDt == null
          ? ''
          : '${parsedDt.year}-${twoDigits(parsedDt.month)}-${twoDigits(parsedDt.day)} ${twoDigits(parsedDt.hour)}:${twoDigits(parsedDt.minute)}';
      final matchedAssetUrl = selectAssetUrl(
        data,
        operatingSystem: Platform.operatingSystem,
      );
      final matchedAssetName = matchedAssetUrl != null &&
              matchedAssetUrl.isNotEmpty
          ? Uri.tryParse(matchedAssetUrl)?.pathSegments.lastOrNull ?? ''
          : '';
      final releaseData = data;

      SmartDialog.show(
        animationType: SmartAnimationType.centerFade_otherSlide,
        builder: (context) {
          final theme = Theme.of(context);
          final colorScheme = theme.colorScheme;
          final tokens = AppDesign.of(context);
          final mq = MediaQuery.sizeOf(context);
          final maxDialogW = (mq.width - 40).clamp(240.0, 560.0);
          final maxDialogH = (mq.height * 0.62).clamp(200.0, 500.0);
          Widget downloadBtn(String text, {String? ext}) => FilledButton.tonal(
                onPressed: () => onDownload(releaseData, ext: ext),
                style: FilledButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                ),
                child: Text(text),
              );
          final Widget? previewBadge = isPrerelease
              ? Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 2,
                  ),
                  decoration: ShapeDecoration(
                    color: colorScheme.tertiaryContainer,
                    shape: tokens.isMiuix
                        ? const RoundedSuperellipseBorder(
                            borderRadius: BorderRadius.all(
                              Radius.circular(10),
                            ),
                          )
                        : RoundedRectangleBorder(
                            borderRadius: BorderRadius.all(
                              Radius.circular(tokens.isFluent ? 4 : 999),
                            ),
                          ),
                  ),
                  child: Text(
                    '预览版',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: colorScheme.onTertiaryContainer,
                    ),
                  ),
                )
              : null;
          return DesignAlertDialog(
            maxWidth: maxDialogW,
            titleIconRole: AppIconRole.systemUpdate,
            badge: previewBadge,
            title: const Text(
              '发现新版本',
              overflow: TextOverflow.ellipsis,
            ),
            contentPadding: const EdgeInsets.fromLTRB(22, 4, 22, 14),
            content: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: maxDialogW,
                maxHeight: maxDialogH,
              ),
              child: SizedBox(
                width: maxDialogW,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      decoration: ShapeDecoration(
                        color: tokens.isMaterial
                            ? colorScheme.surfaceContainerHighest.withValues(
                                alpha: 0.55,
                              )
                            : tokens.elevatedFillColor,
                        shape: tokens.cardShape(radius: tokens.controlRadius),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            spacing: 8,
                            runSpacing: 4,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text(
                                '$latestTag${latestBuildCode > 0 ? '+$latestBuildCode' : ''}',
                                style: theme.textTheme.titleMedium?.copyWith(
                                  fontWeight: FontWeight.w700,
                                  color: colorScheme.primary,
                                ),
                              ),
                              Text(
                                '当前 ${current.version}+${current.buildCode}',
                                style: TextStyle(
                                  fontSize: 12.5,
                                  color: colorScheme.outline,
                                ),
                              ),
                              if (publishedDate.isNotEmpty)
                                Text(
                                  publishedDate,
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: colorScheme.outline,
                                  ),
                                ),
                            ],
                          ),
                          if (matchedAssetName.isNotEmpty) ...[
                            const SizedBox(height: 4),
                            Text(
                              '适用安装包：$matchedAssetName',
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12,
                                color: colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),
                    Flexible(
                      child: SingleChildScrollView(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (richMarkdownBody.isNotEmpty ||
                                formattedBody.isNotEmpty)
                              _ReleaseNotesMarkdownView(
                                data: richMarkdownBody.isNotEmpty
                                    ? richMarkdownBody
                                    : formattedBody,
                              )
                            else
                              Text(
                                '暂无详细更新日志，请前往发布页查看。',
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  height: 1.45,
                                  color: colorScheme.onSurfaceVariant,
                                ),
                              ),
                            const SizedBox(height: 10),
                            TextButton.icon(
                              onPressed: () => PageUtils.launchURL(releaseUrl),
                              icon: const DesignThemeIcon(
                                role: AppIconRole.openExternal,
                                size: 16,
                              ),
                              label: const Text('前往 GitHub Release 发布页'),
                              style: TextButton.styleFrom(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 4,
                                ),
                                visualDensity: VisualDensity.compact,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              if (!notifyUser())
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
    final rawHtmlUrl = data['html_url']?.toString().trim() ?? '';
    final tag = (data['tag_name']?.toString() ?? '').trim();
    final fallbackUrl = rawHtmlUrl.contains('/releases/')
        ? rawHtmlUrl
        : (tag.isNotEmpty
            ? '$releasesUrl/tag/${Uri.encodeComponent(tag)}'
            : latestReleaseWebUrl);
    await PageUtils.launchURL(fallbackUrl);
  }
}

class _ReleaseNotesMarkdownView extends StatefulWidget {
  const _ReleaseNotesMarkdownView({required this.data});

  final String data;

  @override
  State<_ReleaseNotesMarkdownView> createState() =>
      _ReleaseNotesMarkdownViewState();
}

class _ReleaseNotesMarkdownViewState extends State<_ReleaseNotesMarkdownView> {
  static final _inlinePattern = RegExp(
    r'(!\[[^\]]*\]\([^)]+\)|`[^`\n]+`|\*\*[^*\n]+\*\*|__[^_\n]+__|~~[^~\n]+~~|\[[^\]]+\]\([^)]+\)|https?://[^\s)\]>]+)',
  );
  static final _dividerRegExp = RegExp(r'^[-*_]{3,}$');
  static final _headingRegExp = RegExp(r'^(#{1,6})\s+(.+)$');
  static final _bulletRegExp = RegExp(r'^(\s*)[-*•+]\s+(.+)$');
  static final _numRegExp = RegExp(r'^(\s*)(\d+\.)\s+(.+)$');
  static final _tableSepRegExp = RegExp(r'^\|?[\s:\-|]+\|[\s:\-|]*$');

  final List<TapGestureRecognizer> _recognizers = [];
  String? _cachedParsedData;
  List<_ReleaseMdBlock>? _cachedBlocks;

  String? _cachedRenderData;
  TextStyle? _cachedBodyMedium;
  ColorScheme? _cachedScheme;
  Widget? _cachedContent;

  void _disposeRecognizers() {
    for (final r in _recognizers) {
      r.dispose();
    }
    _recognizers.clear();
  }

  TapGestureRecognizer _trackRecognizer(VoidCallback onTap) {
    final r = TapGestureRecognizer()..onTap = onTap;
    _recognizers.add(r);
    return r;
  }

  @override
  void dispose() {
    _disposeRecognizers();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final bodyMedium = theme.textTheme.bodyMedium;

    if (_cachedContent != null &&
        _cachedRenderData == widget.data &&
        _cachedBodyMedium == bodyMedium &&
        _cachedScheme == cs) {
      return _cachedContent!;
    }

    if (_cachedParsedData != widget.data || _cachedBlocks == null) {
      _cachedParsedData = widget.data;
      _cachedBlocks = _parseBlocks(widget.data);
    }
    final blocks = _cachedBlocks!;
    final baseStyle = (bodyMedium ?? const TextStyle(fontSize: 13.5)).copyWith(
      fontSize: 13.5,
      color: cs.onSurface,
      height: 1.5,
    );

    _disposeRecognizers();

    final Widget built;
    if (blocks.isEmpty) {
      built = SelectableText(widget.data, style: baseStyle);
    } else {
      built = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (int i = 0; i < blocks.length; i++) ...[
            if (i > 0)
              SizedBox(
                height: blocks[i].kind == _ReleaseMdKind.heading ? 10 : 6,
              ),
            _buildBlock(theme, cs, baseStyle, blocks[i]),
          ],
        ],
      );
    }

    _cachedRenderData = widget.data;
    _cachedBodyMedium = bodyMedium;
    _cachedScheme = cs;
    _cachedContent = built;
    return built;
  }

  Widget _buildBlock(
    ThemeData theme,
    ColorScheme cs,
    TextStyle baseStyle,
    _ReleaseMdBlock block,
  ) {
    switch (block.kind) {
      case _ReleaseMdKind.heading:
        final size = switch (block.level) {
          1 => 16.0,
          2 => 14.8,
          3 => 13.8,
          _ => 13.2,
        };
        return _buildRichText(
          block.text,
          baseStyle.copyWith(
            fontSize: size,
            fontWeight: FontWeight.w700,
            height: 1.35,
            color: block.level <= 2 ? cs.primary : cs.onSurface,
          ),
          cs,
        );

      case _ReleaseMdKind.quote:
        return Container(
          padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
          decoration: BoxDecoration(
            color: cs.surfaceContainerLow.withValues(alpha: 0.72),
            border: Border(
              left: BorderSide(color: cs.primary, width: 3),
            ),
            borderRadius: const BorderRadius.horizontal(
              right: Radius.circular(8),
            ),
          ),
          child: _buildRichText(
            block.text,
            baseStyle.copyWith(
              fontSize: 13,
              color: cs.onSurfaceVariant,
            ),
            cs,
          ),
        );

      case _ReleaseMdKind.divider:
        return Divider(
          height: 10,
          color: cs.outlineVariant.withValues(alpha: 0.5),
        );

      case _ReleaseMdKind.listItem:
        final leftIndent = (block.indentLevel * 14.0).clamp(0.0, 42.0);
        return Padding(
          padding: EdgeInsets.only(left: leftIndent),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: Text(
                  block.prefix,
                  style: baseStyle.copyWith(
                    color: block.indentLevel > 0
                        ? cs.onSurfaceVariant
                        : cs.primary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              Expanded(child: _buildRichText(block.text, baseStyle, cs)),
            ],
          ),
        );

      case _ReleaseMdKind.code:
        return Container(
          width: double.infinity,
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: cs.surfaceContainerLowest,
            borderRadius: const BorderRadius.all(Radius.circular(10)),
            border: Border.all(
              color: cs.outlineVariant.withValues(alpha: 0.4),
            ),
          ),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: SelectableText(
              block.text,
              style: TextStyle(
                fontFamily: 'monospace',
                fontSize: 12.2,
                height: 1.45,
                color: cs.onSurface,
              ),
            ),
          ),
        );

      case _ReleaseMdKind.table:
        return _buildTable(cs, baseStyle, block.rows);

      case _ReleaseMdKind.paragraph:
        return _buildRichText(block.text, baseStyle, cs);
    }
  }

  Widget _buildTable(
    ColorScheme cs,
    TextStyle baseStyle,
    List<List<String>> rows,
  ) {
    if (rows.isEmpty) return const SizedBox.shrink();
    final colCount = rows.fold<int>(
      0,
      (prev, r) => r.length > prev ? r.length : prev,
    );
    if (colCount == 0) return const SizedBox.shrink();

    return Container(
      decoration: BoxDecoration(
        color: cs.surfaceContainerLow.withValues(alpha: 0.55),
        borderRadius: const BorderRadius.all(Radius.circular(10)),
        border: Border.all(color: cs.outlineVariant.withValues(alpha: 0.45)),
      ),
      clipBehavior: Clip.antiAlias,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Table(
          defaultColumnWidth: const IntrinsicColumnWidth(),
          border: TableBorder.symmetric(
            inside: BorderSide(
              color: cs.outlineVariant.withValues(alpha: 0.35),
              width: 0.8,
            ),
          ),
          children: [
            for (int r = 0; r < rows.length; r++)
              TableRow(
                decoration: r == 0
                    ? BoxDecoration(
                        color: cs.surfaceContainerHighest.withValues(alpha: 0.6),
                      )
                    : null,
                children: [
                  for (int c = 0; c < colCount; c++)
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 7,
                      ),
                      child: _buildRichText(
                        c < rows[r].length ? rows[r][c] : '',
                        baseStyle.copyWith(
                          fontSize: 12.5,
                          fontWeight: r == 0 ? FontWeight.w600 : FontWeight.w400,
                        ),
                        cs,
                      ),
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildRichText(String raw, TextStyle baseStyle, ColorScheme cs) {
    return SelectableText.rich(
      TextSpan(children: _parseInline(raw, baseStyle, cs)),
    );
  }

  List<InlineSpan> _parseInline(
    String text,
    TextStyle baseStyle,
    ColorScheme cs,
  ) {
    final spans = <InlineSpan>[];
    var cursor = 0;

    for (final m in _inlinePattern.allMatches(text)) {
      if (m.start > cursor) {
        spans.add(
          TextSpan(text: text.substring(cursor, m.start), style: baseStyle),
        );
      }
      final tok = m.group(0)!;
      if (tok.startsWith('![') && tok.contains('](') && tok.endsWith(')')) {
        final sep = tok.indexOf('](');
        final alt = tok.substring(2, sep).trim();
        if (alt.isNotEmpty) {
          spans.add(TextSpan(text: alt, style: baseStyle));
        }
      } else if (tok.startsWith('`') && tok.endsWith('`') && tok.length >= 2) {
        spans.add(
          TextSpan(
            text: ' ${tok.substring(1, tok.length - 1)} ',
            style: baseStyle.copyWith(
              fontFamily: 'monospace',
              fontSize: (baseStyle.fontSize ?? 13.5) - 1,
              backgroundColor: cs.secondaryContainer.withValues(alpha: 0.6),
              color: cs.onSecondaryContainer,
            ),
          ),
        );
      } else if (tok.startsWith('**') &&
          tok.endsWith('**') &&
          tok.length >= 4) {
        final inner = tok.substring(2, tok.length - 2);
        final boldStyle = baseStyle.copyWith(fontWeight: FontWeight.w700);
        spans.addAll(_parseInline(inner, boldStyle, cs));
      } else if (tok.startsWith('__') &&
          tok.endsWith('__') &&
          tok.length >= 4) {
        final inner = tok.substring(2, tok.length - 2);
        final boldStyle = baseStyle.copyWith(fontWeight: FontWeight.w700);
        spans.addAll(_parseInline(inner, boldStyle, cs));
      } else if (tok.startsWith('~~') &&
          tok.endsWith('~~') &&
          tok.length >= 4) {
        final inner = tok.substring(2, tok.length - 2);
        spans.add(
          TextSpan(
            text: inner,
            style: baseStyle.copyWith(decoration: TextDecoration.lineThrough),
          ),
        );
      } else if (tok.startsWith('[') &&
          tok.contains('](') &&
          tok.endsWith(')')) {
        final sep = tok.indexOf('](');
        final rawLabel = tok.substring(1, sep);
        final cleanLabel = rawLabel
            .replaceAll('`', '')
            .replaceAll('**', '')
            .replaceAll('__', '');
        final url = tok.substring(sep + 2, tok.length - 1).trim();
        final isCodeLink = rawLabel.contains('`');
        spans.add(
          TextSpan(
            text: cleanLabel.isEmpty ? url : cleanLabel,
            style: baseStyle.copyWith(
              fontFamily: isCodeLink ? 'monospace' : baseStyle.fontFamily,
              fontSize: isCodeLink
                  ? (baseStyle.fontSize ?? 13.5) - 0.8
                  : baseStyle.fontSize,
              color: cs.primary,
              decoration: TextDecoration.underline,
              decorationColor: cs.primary.withValues(alpha: 0.7),
            ),
            recognizer: _trackRecognizer(() => PageUtils.launchURL(url)),
          ),
        );
      } else if (tok.startsWith('http://') || tok.startsWith('https://')) {
        spans.add(
          TextSpan(
            text: tok,
            style: baseStyle.copyWith(
              color: cs.primary,
              decoration: TextDecoration.underline,
              decorationColor: cs.primary.withValues(alpha: 0.7),
            ),
            recognizer: _trackRecognizer(() => PageUtils.launchURL(tok)),
          ),
        );
      } else {
        spans.add(TextSpan(text: tok, style: baseStyle));
      }
      cursor = m.end;
    }

    if (cursor < text.length) {
      spans.add(TextSpan(text: text.substring(cursor), style: baseStyle));
    }
    return spans;
  }

  List<String> _splitTableRow(String line) {
    var inner = line.trim();
    if (inner.startsWith('|')) inner = inner.substring(1);
    if (inner.endsWith('|')) inner = inner.substring(0, inner.length - 1);
    return inner
        .split(RegExp(r'(?<!\\)\|'))
        .map((c) => c.replaceAll(r'\|', '|').trim())
        .toList();
  }

  List<_ReleaseMdBlock> _parseBlocks(String input) {
    final lines = input.replaceAll('\r\n', '\n').split('\n');
    final out = <_ReleaseMdBlock>[];
    final paraBuf = <String>[];
    final quoteBuf = <String>[];

    void flushPara() {
      if (paraBuf.isNotEmpty) {
        out.add(_ReleaseMdBlock.paragraph(paraBuf.join('\n')));
        paraBuf.clear();
      }
    }

    void flushQuote() {
      if (quoteBuf.isNotEmpty) {
        out.add(_ReleaseMdBlock.quote(quoteBuf.join('\n')));
        quoteBuf.clear();
      }
    }

    var inCode = false;
    final codeBuf = <String>[];

    for (int i = 0; i < lines.length; i++) {
      final line = lines[i].trimRight();
      final trimmed = line.trim();

      if (trimmed.startsWith('```')) {
        flushPara();
        flushQuote();
        if (!inCode) {
          inCode = true;
          codeBuf.clear();
        } else {
          out.add(_ReleaseMdBlock.code(codeBuf.join('\n')));
          inCode = false;
          codeBuf.clear();
        }
        continue;
      }

      if (inCode) {
        codeBuf.add(lines[i]);
        continue;
      }

      if (trimmed.isEmpty) {
        flushPara();
        flushQuote();
        continue;
      }

      if (trimmed.startsWith('>')) {
        flushPara();
        final quoteLine = trimmed.replaceFirst(RegExp(r'^>\s?'), '');
        if (quoteLine.isNotEmpty || quoteBuf.isNotEmpty) {
          quoteBuf.add(quoteLine);
        }
        continue;
      }
      flushQuote();

      if (_dividerRegExp.hasMatch(trimmed)) {
        flushPara();
        out.add(const _ReleaseMdBlock.divider());
        continue;
      }

      // Markdown table: `| ... |`
      if (trimmed.startsWith('|') && trimmed.endsWith('|') && trimmed.length > 2) {
        flushPara();
        final rows = <List<String>>[];
        while (i < lines.length) {
          final rowTrimmed = lines[i].trim();
          if (!rowTrimmed.startsWith('|') || rowTrimmed.length <= 2) {
            i--;
            break;
          }
          if (_tableSepRegExp.hasMatch(rowTrimmed) && rowTrimmed.contains('-')) {
            i++;
            continue;
          }
          rows.add(_splitTableRow(rowTrimmed));
          i++;
        }
        if (rows.isNotEmpty) {
          out.add(_ReleaseMdBlock.table(rows));
        }
        continue;
      }

      final hMatch = _headingRegExp.firstMatch(trimmed);
      if (hMatch != null) {
        flushPara();
        out.add(_ReleaseMdBlock.heading(hMatch.group(2)!, hMatch.group(1)!.length));
        continue;
      }

      final bulletMatch = _bulletRegExp.firstMatch(line);
      if (bulletMatch != null) {
        flushPara();
        final indentLen = (bulletMatch.group(1) ?? '').replaceAll('\t', '  ').length;
        final depth = (indentLen ~/ 2).clamp(0, 3);
        out.add(
          _ReleaseMdBlock.listItem(
            depth > 0 ? '◦' : '•',
            bulletMatch.group(2)!,
            indentLevel: depth,
          ),
        );
        continue;
      }

      final numMatch = _numRegExp.firstMatch(line);
      if (numMatch != null) {
        flushPara();
        final indentLen = (numMatch.group(1) ?? '').replaceAll('\t', '  ').length;
        final depth = (indentLen ~/ 2).clamp(0, 3);
        out.add(
          _ReleaseMdBlock.listItem(
            numMatch.group(2)!,
            numMatch.group(3)!,
            indentLevel: depth,
          ),
        );
        continue;
      }

      paraBuf.add(trimmed);
    }

    if (inCode && codeBuf.isNotEmpty) {
      out.add(_ReleaseMdBlock.code(codeBuf.join('\n')));
    }
    flushQuote();
    flushPara();
    return out;
  }
}

enum _ReleaseMdKind {
  paragraph,
  heading,
  code,
  listItem,
  quote,
  divider,
  table,
}

class _ReleaseMdBlock {
  final _ReleaseMdKind kind;
  final String text;
  final String prefix;
  final int level;
  final int indentLevel;
  final List<List<String>> rows;

  const _ReleaseMdBlock._({
    required this.kind,
    this.text = '',
    this.prefix = '',
    this.level = 1,
    this.indentLevel = 0,
    this.rows = const [],
  });

  factory _ReleaseMdBlock.paragraph(String text) =>
      _ReleaseMdBlock._(kind: _ReleaseMdKind.paragraph, text: text);
  factory _ReleaseMdBlock.code(String text) =>
      _ReleaseMdBlock._(kind: _ReleaseMdKind.code, text: text);
  factory _ReleaseMdBlock.heading(String text, int level) =>
      _ReleaseMdBlock._(kind: _ReleaseMdKind.heading, text: text, level: level);
  factory _ReleaseMdBlock.listItem(
    String prefix,
    String text, {
    int indentLevel = 0,
  }) =>
      _ReleaseMdBlock._(
        kind: _ReleaseMdKind.listItem,
        prefix: prefix,
        text: text,
        indentLevel: indentLevel,
      );
  factory _ReleaseMdBlock.quote(String text) =>
      _ReleaseMdBlock._(kind: _ReleaseMdKind.quote, text: text);
  factory _ReleaseMdBlock.table(List<List<String>> rows) =>
      _ReleaseMdBlock._(kind: _ReleaseMdKind.table, rows: rows);
  const _ReleaseMdBlock.divider() : this._(kind: _ReleaseMdKind.divider);
}
