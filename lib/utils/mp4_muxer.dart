import 'dart:io';
import 'package:flutter/services.dart';

abstract final class Mp4Muxer {
  static const MethodChannel _channel =
      MethodChannel('com.example.piliplus/media_export');

  /// Mux video and audio streams (m4s/mp4) into a single MP4 container.
  /// On Android, uses native Android MediaMuxer via MethodChannel.
  /// On Desktop, attempts to use `ffmpeg` CLI if available, with a fallback copy.
  static Future<bool> muxToMp4({
    required String videoM4sPath,
    String? audioM4sPath,
    required String outputMp4Path,
  }) async {
    if (Platform.isAndroid) {
      try {
        final result = await _channel.invokeMethod<bool>(
          'muxDashToMp4',
          {
            'videoPath': videoM4sPath,
            'audioPath': audioM4sPath,
            'outputPath': outputMp4Path,
          },
        );
        return result ?? false;
      } catch (_) {
        return false;
      }
    }

    // Desktop or other platforms: attempt ffmpeg copy mux
    try {
      final hasAudio = audioM4sPath != null &&
          audioM4sPath.isNotEmpty &&
          File(audioM4sPath).existsSync();
      final args = <String>[
        '-y',
        '-i',
        videoM4sPath,
        if (hasAudio) ...[
          '-i',
          audioM4sPath,
        ],
        '-c',
        'copy',
        outputMp4Path,
      ];
      final processResult = await Process.run('ffmpeg', args);
      if (processResult.exitCode == 0) {
        final outFile = File(outputMp4Path);
        if (outFile.existsSync() && outFile.lengthSync() > 0) {
          return true;
        }
      }
    } catch (_) {}

    // Fallback: If only video or ffmpeg not present, copy video stream directly
    try {
      if (videoM4sPath != outputMp4Path) {
        await File(videoM4sPath).copy(outputMp4Path);
        final outFile = File(outputMp4Path);
        return outFile.existsSync() && outFile.lengthSync() > 0;
      }
      return File(outputMp4Path).existsSync();
    } catch (_) {
      return false;
    }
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
