import 'dart:io' show Directory, File, Platform;
import 'dart:typed_data' show Uint8List;

import 'package:PiliPlus/common/constants.dart';
import 'package:PiliPlus/models_new/download/bili_download_entry_info.dart';
import 'package:PiliPlus/utils/mp4_muxer.dart';
import 'package:PiliPlus/utils/path_utils.dart';
import 'package:PiliPlus/utils/platform_utils.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:path/path.dart' as p;
import 'package:saver_gallery/saver_gallery.dart';

abstract final class StorageUtils {
  static Future<void> saveBytes2File({
    required String name,
    required Uint8List bytes,
    required List<String> allowedExtensions,
    FileType type = FileType.custom,
  }) async {
    try {
      final path = await FilePicker.saveFile(
        allowedExtensions: allowedExtensions,
        type: type,
        fileName: name,
        bytes: PlatformUtils.isDesktop ? Uint8List(0) : bytes,
      );
      if (path == null) {
        SmartDialog.showToast("取消保存");
        return;
      }
      if (PlatformUtils.isDesktop) {
        await File(path.toFilePath()).writeAsBytes(bytes);
      }
      SmartDialog.showToast("已保存");
    } catch (e) {
      SmartDialog.showToast("保存失败: $e");
    }
  }

  static Future<void> exportVideo(BiliDownloadEntryInfo entry) async {
    final videoDir = p.join(entry.entryDirPath, entry.typeTag ?? '');
    final videoDirObj = Directory(videoDir);
    if (!videoDirObj.existsSync()) {
      SmartDialog.showToast('缓存目录不存在');
      return;
    }

    final videoM4s = File(p.join(videoDir, PathUtils.videoNameType2));
    final audioM4s = File(p.join(videoDir, PathUtils.audioNameType2));
    final videoMp4 = File(p.join(videoDir, PathUtils.videoNameType1));
    final blvFiles = videoDirObj
        .listSync()
        .whereType<File>()
        .where(
          (f) =>
              f.path.toLowerCase().endsWith('.blv') ||
              f.path.toLowerCase().endsWith('.mp4'),
        )
        .toList();

    final hasMergedMp4 = videoMp4.existsSync() && videoMp4.lengthSync() > 0;
    final hasVideoM4s = videoM4s.existsSync() && videoM4s.lengthSync() > 0;
    final hasAudioM4s = audioM4s.existsSync() && audioM4s.lengthSync() > 0;

    if (!hasMergedMp4 && !hasVideoM4s && blvFiles.isEmpty) {
      SmartDialog.showToast('未找到缓存媒体文件');
      return;
    }

    final sanitizedTitle = entry.showTitle
        .replaceAll(RegExp(r'[\\/:*?"<>|]'), '_')
        .trim();
    final defaultFileName =
        '${sanitizedTitle.isEmpty ? 'video_${entry.cid}' : sanitizedTitle}.mp4';

    try {
      // Step 1: Ensure we have a valid muxed MP4 file in the cache directory first
      File sourceMp4 = videoMp4;
      if (!hasMergedMp4) {
        if (hasVideoM4s) {
          SmartDialog.showLoading(msg: '正在合并音视频轨道...');
          final muxed = await Mp4Muxer.muxToMp4(
            videoM4sPath: videoM4s.path,
            audioM4sPath: hasAudioM4s ? audioM4s.path : null,
            outputMp4Path: videoMp4.path,
          );
          SmartDialog.dismiss();
          if (muxed && videoMp4.existsSync() && videoMp4.lengthSync() > 0) {
            sourceMp4 = videoMp4;
          } else {
            sourceMp4 = videoM4s;
          }
        } else if (blvFiles.isNotEmpty) {
          sourceMp4 = blvFiles.first;
        }
      }

      // Step 2: Export the prepared MP4 file according to platform capabilities
      if (Platform.isIOS) {
        SmartDialog.showLoading(msg: '正在导出至系统相册...');
        final saveResult = await SaverGallery.saveFile(
          filePath: sourceMp4.path,
          fileName: defaultFileName,
          albumPath: Constants.appName,
          skipIfExists: false,
        );
        SmartDialog.dismiss();
        if (saveResult.isSuccess) {
          SmartDialog.showToast('已导出至系统相册');
        } else {
          SmartDialog.showToast('导出失败: ${saveResult.errorMessage ?? '未知错误'}');
        }
        return;
      }

      if (Platform.isAndroid) {
        Uri? saveUri;
        try {
          saveUri = await FilePicker.saveFile(
            dialogTitle: '选择导出路径',
            fileName: defaultFileName,
            type: FileType.custom,
            allowedExtensions: ['mp4'],
            bytes: Uint8List(0),
          );
        } catch (_) {
          saveUri = null;
        }

        if (saveUri != null) {
          SmartDialog.showLoading(msg: '正在写入视频文件...');
          bool exported = false;
          if (saveUri.scheme == 'content') {
            exported = await Mp4Muxer.copyFileToContentUri(
              sourcePath: sourceMp4.path,
              contentUri: saveUri.toString(),
            );
          } else if (saveUri.scheme == 'file' || saveUri.scheme.isEmpty) {
            final targetPath = saveUri.toFilePath();
            await sourceMp4.copy(targetPath);
            exported = File(targetPath).existsSync() &&
                File(targetPath).lengthSync() > 0;
          }

          if (exported) {
            SmartDialog.dismiss();
            SmartDialog.showToast('导出成功');
            return;
          }

          // Fallback to MediaStore (Movies/PiliPlus) if SAF content URI stream failed
          final galleryRes = await SaverGallery.saveFile(
            filePath: sourceMp4.path,
            fileName: defaultFileName,
            albumPath: 'Movies/${Constants.appName}',
            skipIfExists: false,
          );
          SmartDialog.dismiss();
          if (galleryRes.isSuccess) {
            SmartDialog.showToast('已导出至相册 Movies/${Constants.appName}');
          } else {
            SmartDialog.showToast('导出失败: ${galleryRes.errorMessage ?? '写入失败'}');
          }
          return;
        } else {
          SmartDialog.showToast('已取消导出');
          return;
        }
      }

      // Desktop (Windows / macOS / Linux)
      final saveUri = await FilePicker.saveFile(
        dialogTitle: '选择导出路径',
        fileName: defaultFileName,
        type: FileType.custom,
        allowedExtensions: ['mp4'],
        bytes: Uint8List(0),
      );

      if (saveUri == null) {
        SmartDialog.showToast('已取消导出');
        return;
      }

      final outPath = saveUri.toFilePath();
      SmartDialog.showLoading(msg: '正在导出视频...');
      await sourceMp4.copy(outPath);
      SmartDialog.dismiss();
      SmartDialog.showToast('导出成功');
    } catch (e) {
      SmartDialog.dismiss();
      SmartDialog.showToast('导出失败: $e');
    }
  }
}
