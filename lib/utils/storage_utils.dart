import 'dart:io' show Directory, File, Platform;
import 'dart:typed_data' show Uint8List;

import 'package:PiliPlus/common/constants.dart';
import 'package:PiliPlus/models_new/download/bili_download_entry_info.dart';
import 'package:PiliPlus/services/background_task_service.dart';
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
  }) async {
    try {
      final path = await FilePicker.saveFile(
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

    // 先由用户确认导出路径，再进入可一键挂起后台的音视频合并与写入流程
    Uri? targetSaveUri;
    if (!Platform.isIOS) {
      try {
        targetSaveUri = await FilePicker.saveFile(
          dialogTitle: '选择导出路径',
          fileName: defaultFileName,
          type: FileType.custom,
          allowedExtensions: ['mp4'],
          bytes: Uint8List(0),
        );
      } catch (_) {
        targetSaveUri = null;
      }
      if (targetSaveUri == null) {
        SmartDialog.showToast('已取消导出');
        return;
      }
    }

    try {
      final resultMsg = await BackgroundTaskService.to
          .showSuspendableProgressDialog<String>(
        title: '导出视频 · ${entry.showTitle}',
        subtitle: defaultFileName,
        kind: BackgroundTaskKind.exportVideo,
        initialProgress: 0.1,
        initialDetail: '准备导出缓存介质...',
        returnRoute: '/download',
        cancellable: false,
        task: (ctx) async {
          File sourceMp4 = videoMp4;
          if (!hasMergedMp4) {
            if (hasVideoM4s) {
              ctx.update(progress: 0.25, detailText: '正在合并音视频轨道...');
              final muxed = await Mp4Muxer.muxToMp4(
                videoM4sPath: videoM4s.path,
                audioM4sPath: hasAudioM4s ? audioM4s.path : null,
                outputMp4Path: videoMp4.path,
              );
              if (muxed && videoMp4.existsSync() && videoMp4.lengthSync() > 0) {
                sourceMp4 = videoMp4;
              } else {
                sourceMp4 = videoM4s;
              }
            } else if (blvFiles.isNotEmpty) {
              sourceMp4 = blvFiles.first;
            }
          }

          ctx.update(progress: 0.65, detailText: '正在写入目标文件...');

          if (Platform.isIOS) {
            final saveResult = await SaverGallery.saveFile(
              filePath: sourceMp4.path,
              fileName: defaultFileName,
              albumPath: Constants.appName,
              skipIfExists: false,
            );
            if (saveResult.isSuccess) {
              return '已导出至系统相册';
            }
            throw Exception(saveResult.errorMessage ?? '未知错误');
          }

          if (Platform.isAndroid) {
            final saveUri = targetSaveUri!;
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
              return '导出成功';
            }
            ctx.update(progress: 0.85, detailText: '正在写入系统相册...');
            final galleryRes = await SaverGallery.saveFile(
              filePath: sourceMp4.path,
              fileName: defaultFileName,
              albumPath: 'Movies/${Constants.appName}',
              skipIfExists: false,
            );
            if (galleryRes.isSuccess) {
              return '已导出至相册 Movies/${Constants.appName}';
            }
            throw Exception(galleryRes.errorMessage ?? '写入失败');
          }

          final outPath = targetSaveUri!.toFilePath();
          await sourceMp4.copy(outPath);
          return '导出成功';
        },
      );
      if (resultMsg != null) {
        SmartDialog.showToast(resultMsg);
      }
    } catch (e) {
      SmartDialog.showToast('导出失败: $e');
    }
  }
}
