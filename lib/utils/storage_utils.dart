import 'dart:io' show Directory, File, FileSystemException, Platform;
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
    final hasVideoM4s = videoM4s.existsSync() && videoM4s.lengthSync() > 0;
    final hasAudioM4s = audioM4s.existsSync() && audioM4s.lengthSync() > 0;
    final hasMp4 = videoMp4.existsSync() && videoMp4.lengthSync() > 0;
    if (!entry.isCompleted ||
        (hasVideoM4s &&
            (entry.hasDashAudio || audioM4s.existsSync()) &&
            !hasAudioM4s)) {
      SmartDialog.showToast('缓存不完整，请完成下载后再导出');
      return;
    }
    final sanitizedTitle = entry.showTitle
        .replaceAll(RegExp(r'[\\/:*?"<>|]'), '_')
        .trim();
    final defaultFileName =
        '${sanitizedTitle.isEmpty ? 'video_${entry.cid}' : sanitizedTitle}.mp4';

    try {
      final destination = PlatformUtils.isDesktop
          ? await FilePicker.pickDirectory(dialogTitle: '选择视频导出目录')
          : null;
      if (PlatformUtils.isDesktop && destination == null) return;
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
              // The dialog may be dismissed while the background copy is active.
              Directory? staging;
              try {
                File sourceMp4;
                if (hasVideoM4s) {
                  // Older builds saved a video-only fallback to 0.mp4 even with a separate audio track.
                  ctx.update(progress: 0.25, detailText: '正在合并音视频轨道…');
                  staging = await Directory.systemTemp.createTemp(
                    'piliplus-export-',
                  );
                  sourceMp4 = File(p.join(staging.path, 'export.mp4'));
                  final ok = await Mp4Muxer.muxToMp4(
                    videoM4sPath: videoM4s.path,
                    audioM4sPath: hasAudioM4s ? audioM4s.path : null,
                    outputMp4Path: sourceMp4.path,
                  );
                  if (!ok)
                    throw StateError(
                      PlatformUtils.isDesktop
                          ? '音视频合并失败，请检查 FFmpeg 和缓存文件'
                          : '系统无法合并此格式的音视频轨道',
                    );
                } else if (hasMp4) {
                  sourceMp4 = videoMp4;
                } else {
                  final candidates = videoDirObj
                      .listSync(followLinks: false)
                      .whereType<File>()
                      .where(
                        (f) =>
                            p.extension(f.path).toLowerCase() == '.mp4' &&
                            f.lengthSync() > 0,
                      )
                      .toList();
                  if (candidates.length != 1)
                    throw StateError('未找到完整 MP4，暂不支持分段 BLV 导出');
                  sourceMp4 = candidates.single;
                }
                ctx.update(progress: 0.65, detailText: '正在写入目标文件…');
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
                  final saveUri = await Mp4Muxer.chooseAndroidDestination(
                    defaultFileName,
                  );
                  if (saveUri == null) return '已取消导出';
                  final ok = await Mp4Muxer.copyFileToContentUri(
                    sourcePath: sourceMp4.path,
                    contentUri: saveUri.toString(),
                  );
                  if (!ok) throw const FileSystemException('无法写入所选位置');
                  return '导出成功';
                }
                final result = await Mp4Muxer.copyToDirectory(
                  sourceMp4,
                  Directory.fromUri(destination!),
                  defaultFileName,
                );
                return '已导出：${p.basename(result.path)}';
              } finally {
                try {
                  await staging?.delete(recursive: true);
                } on FileSystemException {
                  /* Best effort. */
                }
              }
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
