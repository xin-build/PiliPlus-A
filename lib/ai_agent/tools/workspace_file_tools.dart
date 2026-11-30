import 'dart:convert';
import 'dart:io';

import 'package:PiliPlus/services/file_manager/file_bridge_server.dart';
import 'package:PiliPlus/services/file_manager/file_manager_service.dart';
import 'package:path/path.dart' as p;

/// 为 AI Agent 提供的安全沙盒化工作区与文件管家工具内核（严格限制在应用安全根目录内）
abstract final class WorkspaceFileTools {
  static List<FileBridgeRoot>? testRootsOverride;

  static List<FileBridgeRoot> allowedRoots() {
    if (testRootsOverride != null) return testRootsOverride!;
    try {
      return FileManagerService.defaultRoots();
    } catch (_) {
      final base = p.join(Directory.systemTemp.path, 'piliplus_files');
      return [
        FileBridgeRoot(
          id: 'agent_workspace',
          label: 'AI 工作区',
          path: p.join(base, 'agent_workspace'),
        ),
        FileBridgeRoot(
          id: 'mall_attachments',
          label: '小店/工坊附件',
          path: p.join(base, 'mall_attachments'),
        ),
        FileBridgeRoot(
          id: 'downloads',
          label: '离线缓存与下载',
          path: p.join(base, 'downloads'),
        ),
        FileBridgeRoot(
          id: 'screenshots',
          label: '视频截屏与帧图像',
          path: p.join(base, 'screenshots'),
        ),
      ];
    }
  }

  static ({FileBridgeRoot root, String fullPath, String relativePath})?
  resolveSafePath(String rawPath, {String defaultRootId = 'agent_workspace'}) {
    final roots = allowedRoots();
    final cleaned = rawPath.trim().replaceAll('\\', '/');
    FileBridgeRoot? targetRoot;
    String sub = cleaned;

    final schemeMatch = RegExp(r'^([a-zA-Z0-9_]+)://(.*)$').firstMatch(cleaned);
    if (schemeMatch != null) {
      final rid = schemeMatch.group(1)!;
      sub = schemeMatch.group(2) ?? '';
      for (final r in roots) {
        if (r.id == rid ||
            (rid == 'workspace' && r.id == 'agent_workspace') ||
            (rid == 'attachments' && r.id == 'mall_attachments')) {
          targetRoot = r;
          break;
        }
      }
      if (targetRoot == null) return null;
    } else {
      // 检查是否直接传入了某允许根目录下的绝对路径
      final normalizedInput = p.normalize(p.absolute(cleaned));
      for (final r in roots) {
        final normRoot = p.normalize(p.absolute(r.path));
        if (p.equals(normRoot, normalizedInput) ||
            p.isWithin(normRoot, normalizedInput)) {
          return (
            root: r,
            fullPath: normalizedInput,
            relativePath: p.equals(normRoot, normalizedInput)
                ? ''
                : p.relative(normalizedInput, from: normRoot).replaceAll('\\', '/'),
          );
        }
      }
      targetRoot = roots.firstWhere(
        (r) => r.id == defaultRootId,
        orElse: () => roots.first,
      );
    }

    final baseDir = p.normalize(p.absolute(targetRoot.path));
    final trimmedSub = sub.replaceAll(RegExp(r'^/+'), '');
    final resolved = trimmedSub.isEmpty
        ? baseDir
        : p.normalize(p.join(baseDir, trimmedSub));
    if (!p.equals(baseDir, resolved) && !p.isWithin(baseDir, resolved)) {
      return null;
    }
    final rel = p.equals(baseDir, resolved)
        ? ''
        : p.relative(resolved, from: baseDir).replaceAll('\\', '/');
    return (root: targetRoot, fullPath: resolved, relativePath: rel);
  }

  static Future<String> listFiles(Map<String, dynamic> args) async {
    final rawPath = args['path']?.toString() ?? 'workspace://';
    final recursive = args['recursive'] as bool? ?? false;
    final pattern = args['pattern']?.toString().trim().toLowerCase() ?? '';
    final limit = ((args['limit'] as num?)?.toInt() ?? 80).clamp(1, 200);

    final target = resolveSafePath(rawPath.isEmpty ? 'workspace://' : rawPath);
    if (target == null) {
      return jsonEncode({
        'error': '路径越界或不被允许：仅允许访问应用安全根目录 (workspace://, downloads://, attachments://, screenshots://)',
      });
    }

    final dir = Directory(target.fullPath);
    if (!dir.existsSync()) {
      dir.createSync(recursive: true);
    }

    final entries = <Map<String, dynamic>>[];
    final rawList = dir.listSync(recursive: recursive, followLinks: false);
    for (final e in rawList) {
      final name = p.basename(e.path);
      if (name.startsWith('.')) continue;
      if (pattern.isNotEmpty && !e.path.toLowerCase().contains(pattern)) {
        continue;
      }
      final stat = e.statSync();
      final isDir = e is Directory;
      final rel = p
          .relative(e.path, from: p.normalize(p.absolute(target.root.path)))
          .replaceAll('\\', '/');
      entries.add({
        'name': name,
        'uri': '${target.root.id}://$rel',
        'is_dir': isDir,
        if (!isDir) 'size_bytes': stat.size,
        if (!isDir) 'size_human': FileManagerService.formatBytes(stat.size),
        'modified': stat.modified.toIso8601String(),
      });
      if (entries.length >= limit) break;
    }

    final bridge = FileManagerService.bridgeServer;
    return jsonEncode({
      'root_id': target.root.id,
      'root_label': target.root.label,
      'current_uri': '${target.root.id}://${target.relativePath}',
      'count': entries.length,
      'entries': entries,
      'roots': allowedRoots()
          .map((r) => {'id': r.id, 'label': r.label, 'uri': '${r.id}://'})
          .toList(),
      'bridge': {
        'running': bridge.isRunning,
        if (bridge.isRunning) 'http_url': bridge.httpUrl,
        if (bridge.isRunning) 'webdav_url': bridge.webDavUrl,
        'read_only': bridge.readOnly,
      },
    });
  }

  static Future<String> readFile(Map<String, dynamic> args) async {
    final rawPath = args['path']?.toString() ?? '';
    if (rawPath.trim().isEmpty) {
      return jsonEncode({'error': '请提供文件路径，如 workspace://report.md'});
    }
    final target = resolveSafePath(rawPath);
    if (target == null) {
      return jsonEncode({'error': '路径越界或不允许访问: $rawPath'});
    }
    final file = File(target.fullPath);
    if (!file.existsSync()) {
      return jsonEncode({'error': '文件不存在: ${target.root.id}://${target.relativePath}'});
    }
    final stat = file.statSync();
    if (stat.size > 2 * 1024 * 1024) {
      return jsonEncode({
        'error': '文件过大 (${FileManagerService.formatBytes(stat.size)})，请使用行范围读取或压缩后通过 WebDAV 查看',
      });
    }

    final rawText = utf8.decode(file.readAsBytesSync(), allowMalformed: true);
    final lines = const LineSplitter().convert(rawText);
    final query = args['query']?.toString().trim().toLowerCase() ?? '';
    if (query.isNotEmpty) {
      final matches = <Map<String, dynamic>>[];
      for (int i = 0; i < lines.length; i++) {
        if (lines[i].toLowerCase().contains(query)) {
          matches.add({'line': i + 1, 'text': lines[i]});
          if (matches.length >= 80) break;
        }
      }
      return jsonEncode({
        'uri': '${target.root.id}://${target.relativePath}',
        'total_lines': lines.length,
        'match_count': matches.length,
        'matches': matches,
      });
    }

    final startLine = ((args['start_line'] as num?)?.toInt() ?? 1).clamp(1, lines.isEmpty ? 1 : lines.length);
    final endLine = ((args['end_line'] as num?)?.toInt() ?? (startLine + 199))
        .clamp(startLine, lines.isEmpty ? 1 : lines.length);
    final slice = lines.isEmpty
        ? const <String>[]
        : lines.sublist(startLine - 1, endLine);
    return jsonEncode({
      'uri': '${target.root.id}://${target.relativePath}',
      'total_lines': lines.length,
      'start_line': startLine,
      'end_line': lines.isEmpty ? 0 : endLine,
      'size_bytes': stat.size,
      'content': slice.join('\n'),
    });
  }

  static Future<String> writeFile(Map<String, dynamic> args) async {
    final rawPath = args['path']?.toString() ?? '';
    final content = args['content']?.toString() ?? '';
    final mode = args['mode']?.toString() ?? 'overwrite';
    if (rawPath.trim().isEmpty) {
      return jsonEncode({'error': '请提供目标文件路径（如 workspace://notes.md）'});
    }
    final target = resolveSafePath(rawPath);
    if (target == null) {
      return jsonEncode({'error': '路径越界：仅允许写入应用安全目录'});
    }
    if (target.root.id == 'app_root') {
      return jsonEncode({'error': '为保护系统数据库安全，禁止直接覆盖 app_root；请写入 workspace:// 或 downloads://'});
    }
    final file = File(target.fullPath);
    file.parent.createSync(recursive: true);
    if (mode == 'append' && file.existsSync()) {
      file.writeAsStringSync(content, mode: FileMode.append);
    } else {
      file.writeAsStringSync(content);
    }
    final checksums = await FileManagerService.computeChecksums(file);
    return jsonEncode({
      'success': true,
      'uri': '${target.root.id}://${target.relativePath}',
      'path': file.path,
      'size_bytes': file.lengthSync(),
      'sha256': checksums.sha256Hex,
    });
  }

  static Future<String> manageFile(Map<String, dynamic> args) async {
    final action = args['action']?.toString() ?? 'bridge_status';
    final bridge = FileManagerService.bridgeServer;

    if (action == 'bridge_status') {
      return jsonEncode({
        'running': bridge.isRunning,
        if (bridge.isRunning) 'http_url': bridge.httpUrl,
        if (bridge.isRunning) 'webdav_url': bridge.webDavUrl,
        'read_only': bridge.readOnly,
      });
    }
    if (action == 'start_bridge') {
      final allowLan = args['allow_lan'] as bool? ?? false;
      final readOnly = args['read_only'] as bool? ?? false;
      final requireToken = args['require_token'] as bool? ?? true;
      await bridge.start(
        roots: allowedRoots(),
        allowLan: allowLan,
        readOnly: readOnly,
        requireToken: requireToken,
      );
      return jsonEncode({
        'success': true,
        'running': bridge.isRunning,
        'http_url': bridge.httpUrl,
        'webdav_url': bridge.webDavUrl,
        'token': bridge.authToken,
        'allow_lan': allowLan,
        'read_only': bridge.readOnly,
      });
    }
    if (action == 'stop_bridge') {
      await bridge.stop();
      return jsonEncode({'success': true, 'running': false});
    }

    final rawPath = args['path']?.toString() ?? '';
    final target = resolveSafePath(rawPath);
    if (target == null || target.root.id == 'app_root') {
      return jsonEncode({'error': '路径越界或受保护，仅支持 workspace:// / downloads:// / screenshots://'});
    }

    switch (action) {
      case 'mkdir':
        Directory(target.fullPath).createSync(recursive: true);
        return jsonEncode({
          'success': true,
          'uri': '${target.root.id}://${target.relativePath}',
        });

      case 'delete':
        if (!File(target.fullPath).existsSync() &&
            !Directory(target.fullPath).existsSync()) {
          return jsonEncode({'error': '目标不存在'});
        }
        await FileManagerService.deleteEntity(target.fullPath);
        return jsonEncode({
          'success': true,
          'deleted_uri': '${target.root.id}://${target.relativePath}',
        });

      case 'rename':
        final destRaw = args['dest_path']?.toString() ?? '';
        final dest = resolveSafePath(destRaw);
        if (dest == null || dest.root.id == 'app_root') {
          return jsonEncode({'error': '目标路径不合法'});
        }
        if (File(target.fullPath).existsSync()) {
          File(target.fullPath).renameSync(dest.fullPath);
        } else if (Directory(target.fullPath).existsSync()) {
          Directory(target.fullPath).renameSync(dest.fullPath);
        } else {
          return jsonEncode({'error': '源文件或目录不存在'});
        }
        return jsonEncode({
          'success': true,
          'new_uri': '${dest.root.id}://${dest.relativePath}',
        });

      case 'checksums':
        final f = File(target.fullPath);
        if (!f.existsSync()) return jsonEncode({'error': '文件不存在'});
        final c = await FileManagerService.computeChecksums(f);
        return jsonEncode({
          'uri': '${target.root.id}://${target.relativePath}',
          'size_bytes': f.lengthSync(),
          'crc32': c.crc32Hex,
          'md5': c.md5Hex,
          'sha1': c.sha1Hex,
          'sha256': c.sha256Hex,
        });

      case 'zip_pack':
        final destRaw = args['dest_path']?.toString() ??
            '${target.root.id}://${target.relativePath}.zip';
        final dest = resolveSafePath(destRaw);
        if (dest == null || dest.root.id == 'app_root') {
          return jsonEncode({'error': '目标 ZIP 路径不合法'});
        }
        final outPath = await FileManagerService.compressToZip(
          [target.fullPath],
          dest.fullPath,
        );
        return jsonEncode({
          'success': true,
          'zip_path': outPath,
          'size_bytes': File(outPath).lengthSync(),
        });

      case 'unzip':
        final f = File(target.fullPath);
        if (!f.existsSync()) return jsonEncode({'error': 'ZIP 文件不存在'});
        final destRaw = args['dest_path']?.toString() ??
            '${target.root.id}://${p.basenameWithoutExtension(target.fullPath)}_extracted';
        final dest = resolveSafePath(destRaw);
        if (dest == null || dest.root.id == 'app_root') {
          return jsonEncode({'error': '解压目标路径不合法'});
        }
        final count = await FileManagerService.extractZipAsync(
          f,
          Directory(dest.fullPath),
        );
        return jsonEncode({
          'success': true,
          'extracted_files': count,
          'dest_uri': '${dest.root.id}://${dest.relativePath}',
        });

      default:
        return jsonEncode({'error': '不支持的文件操作: $action'});
    }
  }
}
