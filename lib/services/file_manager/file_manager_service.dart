import 'dart:io';
import 'dart:isolate';

import 'package:PiliPlus/services/file_manager/file_bridge_server.dart';
import 'package:PiliPlus/utils/path_utils.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:archive/archive_io.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:mime/mime.dart';
import 'package:path/path.dart' as p;
import 'package:url_launcher/url_launcher.dart';

enum FileSortField {
  name('名称'),
  type('扩展名'),
  size('大小'),
  modified('修改时间');

  const FileSortField(this.label);
  final String label;
}

enum FileClipboardMode { copy, cut }

class FileClipboardState {
  final FileClipboardMode mode;
  final List<String> sourcePaths;

  const FileClipboardState({
    required this.mode,
    required this.sourcePaths,
  });

  bool get isEmpty => sourcePaths.isEmpty;
}

class FileDirectoryStats {
  final int fileCount;
  final int folderCount;
  final int totalBytes;

  const FileDirectoryStats({
    required this.fileCount,
    required this.folderCount,
    required this.totalBytes,
  });
}

class FileChecksums {
  final String crc32Hex;
  final String md5Hex;
  final String sha1Hex;
  final String sha256Hex;

  const FileChecksums({
    required this.crc32Hex,
    required this.md5Hex,
    required this.sha1Hex,
    required this.sha256Hex,
  });
}

/// 仿质感文件 (`Material Files`) 的 PiliPlus 全功能跨平台文件管理内核
abstract final class FileManagerService {
  static const MethodChannel _externalChannel = MethodChannel(
    'com.example.piliplus/file_external',
  );

  static final FileBridgeServer bridgeServer = FileBridgeServer();

  static List<FileBridgeRoot> defaultRoots({String? customWorkspaceRoot}) {
    String safeDir(String raw, String fallbackSub) {
      if (raw.isNotEmpty) return raw;
      return p.join(Directory.systemTemp.path, 'piliplus_files', fallbackSub);
    }

    final supportBase = safeDir(appSupportDirPath, 'support');
    final roots = <FileBridgeRoot>[
      FileBridgeRoot(
        id: 'agent_workspace',
        label: 'AI 工作区',
        path: customWorkspaceRoot?.isNotEmpty == true
            ? customWorkspaceRoot!
            : p.join(supportBase, 'agent_workspace'),
      ),
      FileBridgeRoot(
        id: 'mall_attachments',
        label: '小店/工坊附件',
        path: p.join(supportBase, 'mall_attachments'),
      ),
      FileBridgeRoot(
        id: 'downloads',
        label: '离线缓存与下载',
        path: safeDir(defDownloadPath, 'downloads'),
      ),
      FileBridgeRoot(
        id: 'screenshots',
        label: '海报与临时文件',
        path: p.join(safeDir(tmpDirPath, 'tmp'), 'share_posters'),
      ),
      FileBridgeRoot(
        id: 'app_root',
        label: '应用数据根目录',
        path: supportBase,
      ),
    ];
    return roots;
  }

  static List<String> getSavedBookmarks() {
    final raw = GStorage.localCache.get('fm_bookmarks');
    if (raw is List) {
      return raw.map((e) => e.toString()).where((e) => e.isNotEmpty).toList();
    }
    return const [];
  }

  static Future<void> toggleBookmark(String dirPath) async {
    final list = getSavedBookmarks().toList();
    if (list.contains(dirPath)) {
      list.remove(dirPath);
    } else {
      list.add(dirPath);
    }
    await GStorage.localCache.put('fm_bookmarks', list);
  }

  static bool get isSafProviderEnabled =>
      GStorage.setting.get(
        SettingBoxKey.enableDocProvider,
        defaultValue: false,
      ) ==
      true;

  static int compareNatural(String a, String b) {
    final re = RegExp(r'(\d+|\D+)');
    final ma = re.allMatches(a.toLowerCase()).map((m) => m.group(0)!).toList();
    final mb = re.allMatches(b.toLowerCase()).map((m) => m.group(0)!).toList();
    final minLen = ma.length < mb.length ? ma.length : mb.length;
    for (int i = 0; i < minLen; i++) {
      final pa = ma[i];
      final pb = mb[i];
      final na = int.tryParse(pa);
      final nb = int.tryParse(pb);
      if (na != null && nb != null) {
        final cmp = na.compareTo(nb);
        if (cmp != 0) return cmp;
      } else {
        final cmp = pa.compareTo(pb);
        if (cmp != 0) return cmp;
      }
    }
    return ma.length.compareTo(mb.length);
  }

  static List<FileSystemEntity> listDirectory(
    Directory dir, {
    FileSortField sortField = FileSortField.name,
    bool ascending = true,
    bool directoriesFirst = true,
    bool showHidden = false,
  }) {
    final raw = dir.listSync(followLinks: false);
    final filtered = raw.where((e) {
      if (showHidden) return true;
      return !p.basename(e.path).startsWith('.');
    }).toList();

    final statMap = <String, FileStat>{};
    for (final e in filtered) {
      try {
        statMap[e.path] = e.statSync();
      } catch (_) {}
    }

    filtered.sort((a, b) {
      final da = a is Directory;
      final db = b is Directory;
      if (directoriesFirst && da != db) {
        return da ? -1 : 1;
      }
      int cmp = 0;
      switch (sortField) {
        case FileSortField.name:
          cmp = compareNatural(p.basename(a.path), p.basename(b.path));
        case FileSortField.type:
          cmp = compareNatural(
            p.extension(a.path).toLowerCase(),
            p.extension(b.path).toLowerCase(),
          );
          if (cmp == 0) {
            cmp = compareNatural(p.basename(a.path), p.basename(b.path));
          }
        case FileSortField.size:
          final sa = da ? -1 : (statMap[a.path]?.size ?? 0);
          final sb = db ? -1 : (statMap[b.path]?.size ?? 0);
          cmp = sa.compareTo(sb);
        case FileSortField.modified:
          final ma = statMap[a.path]?.modified ?? DateTime(1970);
          final mb = statMap[b.path]?.modified ?? DateTime(1970);
          cmp = ma.compareTo(mb);
      }
      return ascending ? cmp : -cmp;
    });

    return filtered;
  }

  /// Asynchronous counterpart used by the page. Directory enumeration and
  /// stat calls can be surprisingly expensive on removable/network drives;
  /// keep them off the synchronous widget build path.
  static Future<List<FileSystemEntity>> listDirectoryAsync(
    Directory dir, {
    FileSortField sortField = FileSortField.name,
    bool ascending = true,
    bool directoriesFirst = true,
    bool showHidden = false,
  }) async => (await directorySnapshot(
    dir,
    sortField: sortField,
    ascending: ascending,
    directoriesFirst: directoriesFirst,
    showHidden: showHidden,
  )).entries;

  static Future<({List<FileSystemEntity> entries, Map<String, FileStat> stats})>
  directorySnapshot(
    Directory dir, {
    FileSortField sortField = FileSortField.name,
    bool ascending = true,
    bool directoriesFirst = true,
    bool showHidden = false,
  }) async {
    final raw = await dir.list(followLinks: false).toList();
    final filtered = raw.where((e) {
      return showHidden || !p.basename(e.path).startsWith('.');
    }).toList();
    final stats = await statEntries(filtered);

    filtered.sort((a, b) {
      final da = a is Directory;
      final db = b is Directory;
      if (directoriesFirst && da != db) return da ? -1 : 1;
      int cmp;
      switch (sortField) {
        case FileSortField.name:
          cmp = compareNatural(p.basename(a.path), p.basename(b.path));
        case FileSortField.type:
          cmp = compareNatural(
            p.extension(a.path).toLowerCase(),
            p.extension(b.path).toLowerCase(),
          );
          if (cmp == 0) {
            cmp = compareNatural(p.basename(a.path), p.basename(b.path));
          }
        case FileSortField.size:
          cmp = (da ? -1 : (stats[a.path]?.size ?? 0)).compareTo(
            db ? -1 : (stats[b.path]?.size ?? 0),
          );
        case FileSortField.modified:
          cmp = (stats[a.path]?.modified ?? DateTime(1970)).compareTo(
            stats[b.path]?.modified ?? DateTime(1970),
          );
      }
      return ascending ? cmp : -cmp;
    });
    return (entries: filtered, stats: stats);
  }

  static Future<Map<String, FileStat>> statEntries(
    Iterable<FileSystemEntity> entries,
  ) async {
    final stats = <String, FileStat>{};
    // Bound outstanding filesystem requests when browsing large directories.
    final batch = <Future<void>>[];
    Future<void> load(FileSystemEntity entry) async {
      try {
        final stat = await entry.stat();
        if (stat.type != FileSystemEntityType.notFound)
          stats[entry.path] = stat;
      } on FileSystemException {
        /* The entry may have disappeared. */
      }
    }

    for (final entry in entries) {
      batch.add(load(entry));
      if (batch.length == 32) {
        await Future.wait(batch);
        batch.clear();
      }
    }
    await Future.wait(batch);
    return stats;
  }

  static List<FileSystemEntity> searchRecursive(
    Directory root,
    String query, {
    int maxResults = 200,
    bool showHidden = false,
  }) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty || !root.existsSync()) return const [];
    final out = <FileSystemEntity>[];
    final queue = <Directory>[root];
    while (queue.isNotEmpty && out.length < maxResults) {
      final cur = queue.removeAt(0);
      List<FileSystemEntity> children;
      try {
        children = cur.listSync(followLinks: false);
      } catch (_) {
        continue;
      }
      for (final ent in children) {
        final name = p.basename(ent.path);
        if (!showHidden && name.startsWith('.')) continue;
        if (name.toLowerCase().contains(q)) {
          out.add(ent);
          if (out.length >= maxResults) break;
        }
        if (ent is Directory) {
          queue.add(ent);
        }
      }
    }
    return out;
  }

  static Future<List<FileSystemEntity>> searchRecursiveAsync(
    Directory root,
    String query, {
    int maxResults = 200,
    bool showHidden = false,
    bool Function()? isCurrent,
  }) async {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return const [];
    final out = <FileSystemEntity>[];
    final queue = <Directory>[root];
    var index = 0;
    while (index < queue.length && out.length < maxResults) {
      if (isCurrent?.call() == false) return const [];
      final current = queue[index++];
      List<FileSystemEntity> children;
      try {
        children = await current.list(followLinks: false).toList();
      } on FileSystemException {
        if (current == root) rethrow;
        continue;
      }
      for (final entity in children) {
        final name = p.basename(entity.path);
        if (!showHidden && name.startsWith('.')) continue;
        if (name.toLowerCase().contains(q)) {
          out.add(entity);
          if (out.length >= maxResults) break;
        }
        if (entity is Directory) queue.add(entity);
      }
    }
    return out;
  }

  static String uniqueTargetPath(
    String desiredPath, {
    bool isDirectory = false,
  }) {
    final dir = p.dirname(desiredPath);
    final base = isDirectory
        ? p.basename(desiredPath)
        : p.basenameWithoutExtension(desiredPath);
    final ext = isDirectory ? '' : p.extension(desiredPath);
    String candidate = desiredPath;
    int idx = 1;
    while (FileSystemEntity.typeSync(candidate, followLinks: false) !=
        FileSystemEntityType.notFound) {
      candidate = p.join(dir, '$base ($idx)$ext');
      idx++;
    }
    return candidate;
  }

  static Future<int> pasteClipboard(
    FileClipboardState clipboard,
    Directory destDir,
  ) async {
    if (!await destDir.exists()) await destDir.create(recursive: true);
    final destination = await destDir.resolveSymbolicLinks();
    int done = 0;
    for (final srcPath in clipboard.sourcePaths) {
      final source = p.normalize(p.absolute(srcPath));
      final type = await FileSystemEntity.type(source, followLinks: false);
      if (type != FileSystemEntityType.file &&
          type != FileSystemEntityType.directory) {
        throw FileSystemException('只能复制或移动现有文件和目录', source);
      }
      final name = p.basename(srcPath);
      final isDir = type == FileSystemEntityType.directory;
      if (isDir) {
        final resolved = await Directory(source).resolveSymbolicLinks();
        if (p.equals(resolved, destination) ||
            p.isWithin(resolved, destination)) {
          throw StateError('不能将文件夹复制或移动到自身或其子目录中');
        }
      }
      final rawDest = p.join(destDir.path, name);
      if (p.equals(source, p.absolute(rawDest)) &&
          clipboard.mode == FileClipboardMode.cut) {
        continue;
      }
      final target = uniqueTargetPath(rawDest, isDirectory: isDir);
      if (clipboard.mode == FileClipboardMode.cut) {
        try {
          if (isDir) {
            await Directory(srcPath).rename(target);
          } else {
            await File(srcPath).rename(target);
          }
          done++;
          continue;
        } catch (_) {
          // Cross-volume fallback: copy then delete
          await _copyEntity(srcPath, target, isDir);
          await deleteEntity(srcPath);
          done++;
          continue;
        }
      } else {
        await _copyEntity(srcPath, target, isDir);
        done++;
      }
    }
    return done;
  }

  static Future<void> _copyEntity(
    String srcPath,
    String destPath,
    bool isDir,
  ) async {
    if (!isDir) {
      await File(srcPath).copy(destPath);
      return;
    }
    final srcDir = Directory(srcPath);
    final dstDir = Directory(destPath);
    if (!await dstDir.exists()) await dstDir.create(recursive: true);
    for (final child in await srcDir.list(followLinks: false).toList()) {
      if (child is Link) throw FileSystemException('无法复制符号链接', child.path);
      final childDest = p.join(destPath, p.basename(child.path));
      await _copyEntity(child.path, childDest, child is Directory);
    }
  }

  static Future<void> deleteEntity(String path) async {
    final type = FileSystemEntity.typeSync(path, followLinks: false);
    if (type == FileSystemEntityType.link) {
      await Link(path).delete();
    } else if (type == FileSystemEntityType.directory) {
      await Directory(path).delete(recursive: true);
    } else if (type == FileSystemEntityType.file) {
      await File(path).delete();
    }
  }

  static Future<String> compressToZip(
    List<String> paths,
    String destZipPath,
  ) async {
    final outPath = uniqueTargetPath(destZipPath);
    final encoder = ZipFileEncoder()..create(outPath);
    for (final srcPath in paths) {
      final type = FileSystemEntity.typeSync(srcPath);
      if (type == FileSystemEntityType.directory) {
        await encoder.addDirectory(Directory(srcPath));
      } else if (type == FileSystemEntityType.file) {
        await encoder.addFile(File(srcPath));
      }
    }
    await encoder.close();
    return outPath;
  }

  static List<({String name, int size, bool isFile})> listZipEntries(
    File zipFile,
  ) {
    final bytes = zipFile.readAsBytesSync();
    final archive = ZipDecoder().decodeBytes(bytes);
    return archive.files
        .map(
          (f) => (name: f.name, size: f.size, isFile: f.isFile),
        )
        .toList();
  }

  static int extractZip(File zipFile, Directory destDir) {
    if (!destDir.existsSync()) destDir.createSync(recursive: true);
    final bytes = zipFile.readAsBytesSync();
    final archive = ZipDecoder().decodeBytes(bytes);
    final destRoot = destDir.resolveSymbolicLinksSync();
    int count = 0;
    for (final f in archive) {
      final name = f.name.replaceAll('\\', '/');
      if (f.isSymbolicLink ||
          p.windows.rootPrefix(name).isNotEmpty ||
          p.posix.isAbsolute(name))
        continue;
      final target = p.normalize(p.join(destRoot, name));
      // Archives commonly include an explicit './' directory entry.
      if (p.equals(destRoot, target) && !f.isFile) continue;
      if (!p.isWithin(destRoot, target)) continue;
      var current = destRoot;
      for (final part in p.split(p.relative(target, from: destRoot))) {
        current = p.join(current, part);
        if (FileSystemEntity.isLinkSync(current)) {
          throw FileSystemException('目标路径含有符号链接', current);
        }
      }
      if (f.isFile) {
        final outFile = File(target);
        outFile.parent.createSync(recursive: true);
        outFile.writeAsBytesSync(f.content as List<int>);
        count++;
      } else {
        Directory(target).createSync(recursive: true);
      }
    }
    return count;
  }

  static Future<FileDirectoryStats> directoryStatsAsync(Directory dir) =>
      Isolate.run(() => computeDirectoryStats(dir));

  static Future<List<({String name, int size, bool isFile})>> zipEntriesAsync(
    File file,
  ) => Isolate.run(() => listZipEntries(file));

  static Future<int> extractZipAsync(File file, Directory target) =>
      Isolate.run(() => extractZip(file, target));

  static FileDirectoryStats computeDirectoryStats(Directory dir) {
    int files = 0;
    int folders = 0;
    int bytes = 0;
    if (!dir.existsSync()) {
      return const FileDirectoryStats(
        fileCount: 0,
        folderCount: 0,
        totalBytes: 0,
      );
    }
    for (final ent in dir.listSync(recursive: true, followLinks: false)) {
      if (ent is File) {
        files++;
        try {
          bytes += ent.lengthSync();
        } catch (_) {}
      } else if (ent is Directory) {
        folders++;
      }
    }
    return FileDirectoryStats(
      fileCount: files,
      folderCount: folders,
      totalBytes: bytes,
    );
  }

  static Future<FileChecksums> computeChecksums(File file) async {
    final bytes = await file.readAsBytes();
    final crc = getCrc32(bytes).toRadixString(16).toUpperCase().padLeft(8, '0');
    return FileChecksums(
      crc32Hex: crc,
      md5Hex: md5.convert(bytes).toString(),
      sha1Hex: sha1.convert(bytes).toString(),
      sha256Hex: sha256.convert(bytes).toString(),
    );
  }

  static Future<({bool ok, String message})> openWithExternalApp(
    String targetPath, {
    bool revealFolderOnly = false,
  }) async {
    if (Platform.isAndroid || Platform.isIOS) {
      try {
        final mime = lookupMimeType(targetPath) ?? '*/*';
        await _externalChannel.invokeMethod<String>(
          revealFolderOnly ? 'shareFileExternal' : 'openFileExternal',
          {'path': targetPath, 'mimeType': mime},
        );
        return (ok: true, message: '已调用外部应用打开');
      } catch (e) {
        return (ok: false, message: '无法调用外部应用: $e');
      }
    }
    if (Platform.isWindows) {
      try {
        final normalized = targetPath.replaceAll('/', '\\');
        if (revealFolderOnly) {
          await Process.run('explorer.exe', ['/select,', normalized]);
          return (ok: true, message: '已在资源管理器定位文件');
        }
        if (FileSystemEntity.typeSync(normalized) ==
            FileSystemEntityType.directory) {
          await Process.run('explorer.exe', [normalized]);
          return (ok: true, message: '已在资源管理器打开文件夹');
        }
        final launched = await launchUrl(Uri.file(normalized));
        if (!launched) {
          await Process.run('explorer.exe', ['/select,', normalized]);
        }
        return (ok: true, message: '已使用系统默认程序打开');
      } catch (e) {
        return (ok: false, message: '系统打开失败: $e');
      }
    }
    if (Platform.isMacOS || Platform.isLinux) {
      try {
        if (Platform.isMacOS) {
          await Process.run(
            'open',
            revealFolderOnly ? ['-R', targetPath] : [targetPath],
          );
        } else {
          await Process.run('xdg-open', [
            revealFolderOnly ? p.dirname(targetPath) : targetPath,
          ]);
        }
        return (ok: true, message: '已呼出系统文件管理器');
      } catch (e) {
        return (ok: false, message: '系统打开失败: $e');
      }
    }
    return (ok: false, message: '当前平台暂不支持外部直接呼出，可使用 HTTP/WebDAV 服务访问');
  }

  static Future<({bool ok, String message})> shareToExternalApp(
    String targetPath,
  ) async {
    if (Platform.isAndroid || Platform.isIOS) {
      try {
        final mime = lookupMimeType(targetPath) ?? '*/*';
        await _externalChannel.invokeMethod<String>('shareFileExternal', {
          'path': targetPath,
          'mimeType': mime,
        });
        return (ok: true, message: '已唤起外部应用分享通道');
      } catch (e) {
        return (ok: false, message: '分享失败: $e');
      }
    }
    return openWithExternalApp(targetPath, revealFolderOnly: true);
  }

  static String formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    if (bytes < 1024 * 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(2)} MB';
    }
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
  }
}
