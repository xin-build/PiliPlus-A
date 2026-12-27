import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

abstract final class Mp4Muxer {
  static const MethodChannel _channel = MethodChannel(
    'com.example.piliplus/media_export',
  );

  static Future<Uri?> chooseAndroidDestination(String filename) async {
    final uri = await _channel.invokeMethod<String>('createVideoDocument', {
      'filename': filename,
    });
    return uri == null ? null : Uri.parse(uri);
  }

  /// Never expose half-written MP4s to playback or replace a source track.
  static Future<bool> muxToMp4({
    required String videoM4sPath,
    String? audioM4sPath,
    required String outputMp4Path,
  }) async {
    final output = File(outputMp4Path);
    Directory? staging;
    try {
      if (output.existsSync()) return false;
      for (final path in [videoM4sPath, ?audioM4sPath]) {
        final input = File(path);
        if (!input.existsSync() ||
            input.lengthSync() == 0 ||
            p.equals(input.absolute.path, output.absolute.path))
          return false;
      }
      staging = await output.parent.createTemp('.mux-');
      final temp = File(p.join(staging.path, 'output.mp4'));
      if (Platform.isAndroid || Platform.isIOS) {
        final ok = await _channel.invokeMethod<bool>('muxDashToMp4', {
          'videoPath': videoM4sPath,
          'audioPath': audioM4sPath,
          'outputPath': temp.path,
        });
        if (ok != true) return false;
      } else {
        final result = await Process.run('ffmpeg', [
          '-nostdin',
          '-v',
          'error',
          '-n',
          '-i',
          videoM4sPath,
          if (audioM4sPath != null) ...['-i', audioM4sPath],
          '-map',
          '0:v:0',
          '-map',
          audioM4sPath != null ? '1:a:0' : '0:a:0?',
          '-c',
          'copy',
          temp.path,
        ]);
        if (result.exitCode != 0) return false;
      }
      if (!temp.existsSync() || temp.lengthSync() == 0 || output.existsSync())
        return false;
      await temp.rename(output.path);
      return true;
    } catch (_) {
      return false;
    } finally {
      if (staging != null) {
        try {
          await staging.delete(recursive: true);
        } on FileSystemException {
          /* Best effort. */
        }
      }
    }
  }

  /// Reserve a new filename exclusively, even when two exports run in parallel.
  static Future<File> copyToDirectory(
    File source,
    Directory directory,
    String filename,
  ) async {
    if (filename != p.basename(filename) ||
        filename.isEmpty ||
        !source.existsSync() ||
        source.lengthSync() == 0) {
      throw const FileSystemException('无效的源文件或导出名称');
    }
    for (var n = 0; n < 1000; n++) {
      final name = n == 0
          ? filename
          : '${p.basenameWithoutExtension(filename)} ($n)${p.extension(filename)}';
      final target = File(p.join(directory.path, name));
      try {
        await target.create(exclusive: true);
      } on FileSystemException {
        if (target.existsSync()) continue;
        rethrow;
      }
      try {
        final length = source.lengthSync();
        await source.openRead().pipe(target.openWrite());
        if (target.lengthSync() != length)
          throw const FileSystemException('导出文件不完整');
        return target;
      } catch (_) {
        if (target.existsSync()) await target.delete();
        rethrow;
      }
    }
    throw const FileSystemException('同名文件过多，请选择其他目录');
  }

  /// Copies a local file to an Android SAF content:// URI via ContentResolver.
  static Future<bool> copyFileToContentUri({
    required String sourcePath,
    required String contentUri,
  }) async {
    if (Platform.isAndroid) {
      try {
        final result = await _channel.invokeMethod<bool>(
          'copyFileToContentUri',
          {
            'sourcePath': sourcePath,
            'contentUri': contentUri,
          },
        );
        return result ?? false;
      } catch (_) {
        return false;
      }
    }

    try {
      final uri = Uri.tryParse(contentUri);
      if (uri != null && uri.isScheme('file')) {
        final targetPath = uri.toFilePath();
        await File(sourcePath).copy(targetPath);
        final targetFile = File(targetPath);
        return targetFile.existsSync() && targetFile.lengthSync() > 0;
      }
    } catch (_) {}

    return false;
  }
}
