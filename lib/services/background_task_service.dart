import 'dart:async';
import 'dart:io';

import 'package:PiliPlus/common/widgets/multitask/mini_window_route_scope.dart';
import 'package:PiliPlus/models_new/creator/creator_models.dart';
import 'package:PiliPlus/models_new/download/bili_download_entry_info.dart';
import 'package:PiliPlus/services/download/download_service.dart';
import 'package:PiliPlus/services/multitask_window_manager.dart';
import 'package:PiliPlus/services/upload/upos_upload_service.dart';
import 'package:PiliPlus/utils/app_theme_icons.dart';
import 'package:PiliPlus/utils/design_style.dart';
import 'package:collection/collection.dart' show IterableExtension;
import 'package:dio/dio.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

/// 后台可挂起任务类型。
enum BackgroundTaskKind {
  videoUpload('视频上传', Icons.cloud_upload_rounded, 0xFFFB7299),
  download('文件下载', Icons.download_rounded, 0xFF00A1D6),
  cache('视频缓存', Icons.downloading_rounded, 0xFF26A69A),
  exportVideo('视频导出', Icons.video_file_rounded, 0xFF42A5F5),
  fileOperation('文件处理', Icons.folder_zip_rounded, 0xFF66BB6A),
  webdavSync('WebDAV 同步', Icons.cloud_sync_rounded, 0xFF7E57C2),
  batchUpdate('批量更新', Icons.system_update_alt_rounded, 0xFFFF7043),
  general('后台任务', Icons.sync_rounded, 0xFF29B6F6);

  const BackgroundTaskKind(this.label, this.icon, this.accentColorValue);

  final String label;
  final IconData icon;
  final int accentColorValue;
}

/// 后台任务生命周期状态。
enum BackgroundTaskStatus {
  queued('排队中'),
  running('进行中'),
  completed('已完成'),
  failed('失败'),
  cancelled('已取消');

  const BackgroundTaskStatus(this.label);

  final String label;

  bool get isActive =>
      this == BackgroundTaskStatus.queued ||
      this == BackgroundTaskStatus.running;

  bool get isFinished => !isActive;
}

/// 提供给受追踪任务内部使用的进度与取消控制器。
class BackgroundTaskController {
  BackgroundTaskController({
    required this.entry,
    required this.cancelToken,
  });

  final BackgroundTaskEntry entry;
  final CancelToken cancelToken;

  bool get isCancelled =>
      entry.status.value == BackgroundTaskStatus.cancelled ||
      cancelToken.isCancelled;

  bool get isSuspended => entry.isSuspended.value;

  void update({
    double? progress,
    String? title,
    String? subtitle,
    String? detailText,
    BackgroundTaskStatus? status,
  }) {
    if (progress != null) entry.progress.value = progress;
    if (title != null) entry.title.value = title;
    if (subtitle != null) entry.subtitle.value = subtitle;
    if (detailText != null) entry.detailText.value = detailText;
    if (status != null) entry.status.value = status;
  }
}

/// 后台持续运行中的任务条目。
class BackgroundTaskEntry {
  BackgroundTaskEntry({
    required this.id,
    required this.kind,
    required String title,
    String subtitle = '',
    double progress = -1.0,
    String detailText = '',
    BackgroundTaskStatus status = BackgroundTaskStatus.running,
    bool isSuspended = false,
    this.returnRoute,
    this.returnArguments,
    this.returnParameters,
    this.onReturn,
    this.onCancel,
    this.onPauseOrResume,
    this.isDownloadQueueMirror = false,
    this.downloadCid,
    this.sourceFilePath,
    DateTime? createdAt,
  })  : title = title.obs,
        subtitle = subtitle.obs,
        progress = progress.obs,
        detailText = detailText.obs,
        status = status.obs,
        isSuspended = isSuspended.obs,
        errorMessage = RxnString(),
        createdAt = createdAt ?? DateTime.now();

  final String id;
  final BackgroundTaskKind kind;
  final RxString title;
  final RxString subtitle;

  /// `0.0..1.0` 表示确定进度，`< 0` 表示不确定进度。
  final RxDouble progress;
  final RxString detailText;
  final Rx<BackgroundTaskStatus> status;
  final RxBool isSuspended;
  final RxnString errorMessage;

  String? returnRoute;
  Object? returnArguments;
  Map<String, String>? returnParameters;
  VoidCallback? onReturn;
  VoidCallback? onCancel;

  /// 可选的暂停/继续回调（主要用于离线缓存队列条目）。
  VoidCallback? onPauseOrResume;
  final RxnString pauseResumeLabel = RxnString();

  final bool isDownloadQueueMirror;
  final int? downloadCid;
  final String? sourceFilePath;
  final DateTime createdAt;
  DateTime? finishedAt;

  UposUploadResult? uploadResult;
  ArchiveVideoPart? completedVideoPart;
  Future<void>? future;

  double? get clampedProgress {
    final v = progress.value;
    if (v.isNaN || v < 0) return null;
    return v.clamp(0.0, 1.0).toDouble();
  }

  String get percentLabel {
    final p = clampedProgress;
    if (p == null) {
      return status.value.label;
    }
    return '${(p * 100).round()}%';
  }

  void disposeRx() {
    title.close();
    subtitle.close();
    progress.close();
    detailText.close();
    status.close();
    isSuspended.close();
    errorMessage.close();
    pauseResumeLabel.close();
  }
}

/// 由 [BackgroundTaskService.startTrackedTask] 返回句柄。
class BackgroundTaskHandle<T> {
  const BackgroundTaskHandle({
    required this.entry,
    required this.cancelToken,
    required this.future,
  });

  final BackgroundTaskEntry entry;
  final CancelToken cancelToken;
  final Future<T?> future;
}

/// 全局后台挂起任务与进度调度中心。
///
/// 负责将需要等待的操作（UPOS 上传、离线缓存队列、视频导出、压缩/解压/校验、
/// WebDAV 同步与批量更新）脱离页面 `State` 生命周期运行，支持一键挂起至多任务悬浮球、
/// 实时查看进度、取消任务与一键返回原操作页面。
class BackgroundTaskService extends GetxService {
  static BackgroundTaskService? _activeInstance;

  static BackgroundTaskService? get maybeInstance => _activeInstance;

  static BackgroundTaskService get to =>
      _activeInstance ??
      (Get.isRegistered<BackgroundTaskService>()
          ? Get.find<BackgroundTaskService>()
          : Get.put(BackgroundTaskService(), permanent: true));

  final RxList<BackgroundTaskEntry> tasks = <BackgroundTaskEntry>[].obs;
  final RxList<BackgroundTaskEntry> downloadQueueTasks =
      <BackgroundTaskEntry>[].obs;

  int _seq = 0;
  Worker? _waitQueueWorker;
  Worker? _curDownloadWorker;
  DownloadService? _boundDownloadService;

  static const int _maxFinishedHistory = 12;

  @override
  void onInit() {
    super.onInit();
    _activeInstance = this;
    final download = DownloadService.maybeInstance;
    if (download != null) {
      bindDownloadService(download);
    }
  }

  @override
  void onClose() {
    if (identical(_activeInstance, this)) {
      _activeInstance = null;
    }
    _waitQueueWorker?.dispose();
    _curDownloadWorker?.dispose();
    for (final entry in tasks) {
      entry.disposeRx();
    }
    for (final entry in downloadQueueTasks) {
      entry.disposeRx();
    }
    super.onClose();
  }

  List<BackgroundTaskEntry> get allTasks => <BackgroundTaskEntry>[
        ...tasks,
        ...downloadQueueTasks,
      ];

  List<BackgroundTaskEntry> get activeTasks =>
      allTasks.where((e) => e.status.value.isActive).toList(growable: false);

  List<BackgroundTaskEntry> get finishedTasks =>
      allTasks.where((e) => e.status.value.isFinished).toList(growable: false);

  int get activeCount =>
      tasks.where((e) => e.status.value.isActive).length +
      downloadQueueTasks.where((e) => e.status.value.isActive).length;

  /// 返回当前所有活跃任务的聚合进度：
  /// - 无活跃任务返回 `null`
  /// - 全为不确定进度任务返回 `-1.0`
  /// - 否则返回已知进度的均值 `0.0..1.0`
  double? get aggregateProgress {
    final active = activeTasks;
    if (active.isEmpty) return null;
    var sum = 0.0;
    var count = 0;
    for (final entry in active) {
      final clamped = entry.clampedProgress;
      if (clamped != null) {
        sum += clamped;
        count++;
      }
    }
    if (count == 0) return -1.0;
    return (sum / count).clamp(0.0, 1.0).toDouble();
  }

  /// 绑定 [DownloadService] 以实时同步进行中与排队中的离线缓存任务。
  void bindDownloadService(DownloadService service) {
    if (identical(_boundDownloadService, service)) return;
    _boundDownloadService = service;
    _waitQueueWorker?.dispose();
    _curDownloadWorker?.dispose();
    _waitQueueWorker = ever(
      service.waitDownloadQueue,
      (_) => syncWithDownloadService(service),
    );
    _curDownloadWorker = ever(
      service.curDownload,
      (_) => syncWithDownloadService(service),
    );
    syncWithDownloadService(service);
  }

  /// 将 [DownloadService] 当前活跃队列镜像至 [downloadQueueTasks]。
  void syncWithDownloadService([DownloadService? service]) {
    final target = service ??
        _boundDownloadService ??
        DownloadService.maybeInstance;
    if (target == null) return;

    final entries = <BiliDownloadEntryInfo>[...target.waitDownloadQueue];
    final cur = target.curDownload.value;
    if (cur != null && entries.every((e) => e.cid != cur.cid)) {
      entries.insert(0, cur);
    }

    final existingByCid = <int, BackgroundTaskEntry>{
      for (final item in downloadQueueTasks)
        if (item.downloadCid != null) item.downloadCid!: item,
    };

    final updated = <BackgroundTaskEntry>[];
    for (final d in entries) {
      if (d.isCompleted && d.status == DownloadStatus.completed) {
        continue;
      }
      final cid = d.cid;
      final existing = existingByCid.remove(cid);
      final total = d.totalBytes > 0 ? d.totalBytes : d.guessedTotalBytes;
      final progress = total > 0
          ? (d.downloadedBytes / total).clamp(0.0, 1.0).toDouble()
          : -1.0;
      final mappedStatus = switch (d.status) {
        DownloadStatus.downloading ||
        DownloadStatus.audioDownloading ||
        DownloadStatus.getDanmaku ||
        DownloadStatus.getPlayUrl =>
          BackgroundTaskStatus.running,
        DownloadStatus.completed => BackgroundTaskStatus.completed,
        DownloadStatus.failDownload ||
        DownloadStatus.failDownloadAudio ||
        DownloadStatus.failDanmaku ||
        DownloadStatus.failPlayUrl =>
          BackgroundTaskStatus.failed,
        DownloadStatus.pause || DownloadStatus.wait => BackgroundTaskStatus.queued,
      };
      final detail = total > 0
          ? '${d.status.message} · ${formatBytes(d.downloadedBytes)} / ${formatBytes(total)}'
          : d.status.message;
      final pauseLabel = d.status.isDownloading ? '暂停' : '继续';

      final taskEntry = existing ??
          BackgroundTaskEntry(
            id: 'cache_cid_$cid',
            kind: BackgroundTaskKind.cache,
            title: d.showTitle.isNotEmpty ? d.showTitle : d.title,
            subtitle: d.title != d.showTitle ? d.title : '离线视频缓存',
            progress: progress,
            detailText: detail,
            status: mappedStatus,
            isSuspended: true,
            returnRoute: '/download',
            isDownloadQueueMirror: true,
            downloadCid: cid,
          );

      taskEntry.title.value = d.showTitle.isNotEmpty ? d.showTitle : d.title;
      taskEntry.subtitle.value =
          d.title != d.showTitle ? d.title : '离线视频缓存';
      taskEntry.progress.value = progress;
      taskEntry.detailText.value = detail;
      taskEntry.status.value = mappedStatus;
      taskEntry.pauseResumeLabel.value = pauseLabel;
      taskEntry.onPauseOrResume = () {
        if (d.status.isDownloading && target.curDownload.value?.cid == cid) {
          target.cancelDownload(isDelete: false, downloadNext: false);
        } else {
          target.queueDownload(d);
        }
      };
      taskEntry.onCancel = () {
        target.deleteDownload(entry: d, removeList: true);
      };
      updated.add(taskEntry);
    }

    for (final stale in existingByCid.values) {
      stale.disposeRx();
    }
    downloadQueueTasks.assignAll(updated);
  }

  /// 查询指定 ID 的任务条目。
  BackgroundTaskEntry? findTaskById(String? id) {
    if (id == null || id.isEmpty) return null;
    return tasks.firstWhereOrNull((t) => t.id == id) ??
        downloadQueueTasks.firstWhereOrNull((t) => t.id == id);
  }

  /// 启动一个独立于页面 `State` 的视频上传任务。
  BackgroundTaskEntry startVideoUploadTask({
    required File file,
    ArchiveVideoPart? targetPart,
    String? partTitle,
    int partIndex = 1,
    String returnRoute = '/publishVideo',
    Object? returnArguments,
    Map<String, String>? returnParameters,
    UposUploadService? uploader,
    VoidCallback? onReturn,
    bool showToastOnBackgroundDone = true,
  }) {
    final id = 'upload_${++_seq}_${DateTime.now().millisecondsSinceEpoch}';
    final cancelToken = CancelToken();
    final fileName = file.uri.pathSegments.isNotEmpty
        ? file.uri.pathSegments.last
        : file.path;
    final resolvedTitle =
        (partTitle != null && partTitle.trim().isNotEmpty)
            ? partTitle.trim()
            : (fileName.contains('.')
                ? fileName.substring(0, fileName.lastIndexOf('.'))
                : fileName);
    final mergedArgs = _attachUploadTaskArg(returnArguments, id);

    final entry = BackgroundTaskEntry(
      id: id,
      kind: BackgroundTaskKind.videoUpload,
      title: '上传分P · $resolvedTitle',
      subtitle: fileName,
      progress: 0.0,
      detailText: '准备预上传...',
      status: BackgroundTaskStatus.running,
      returnRoute: returnRoute,
      returnArguments: mergedArgs,
      returnParameters: returnParameters,
      onReturn: onReturn,
      sourceFilePath: file.path,
      onCancel: () {
        if (!cancelToken.isCancelled) {
          cancelToken.cancel('用户取消上传');
        }
      },
    );

    _insertTask(entry);

    final service = uploader ?? UposUploadService();
    final future = () async {
      try {
        final result = await service.uploadVideoFile(
          file,
          cancelToken: cancelToken,
          onProgress: (p) {
            final phaseText = switch (p.phase) {
              UposUploadPhase.preupload => '预检分片信息...',
              UposUploadPhase.init => '初始化 UPOS 上传...',
              UposUploadPhase.uploadingChunks =>
                '分片 ${p.currentChunk}/${p.totalChunks} · ${formatSpeed(p.speedBytesPerSec)}',
              UposUploadPhase.merging => '正在合并视频分片...',
              UposUploadPhase.completed => '上传完成',
            };
            entry.progress.value = p.fraction.clamp(0.0, 1.0).toDouble();
            entry.detailText.value = p.totalBytes > 0
                ? '$phaseText · ${formatBytes(p.uploadedBytes)} / ${formatBytes(p.totalBytes)}'
                : phaseText;
          },
        );
        entry.uploadResult = result;
        entry.completedVideoPart = ArchiveVideoPart(
          cid: targetPart?.cid ?? 0,
          filename: result.filename,
          title: resolvedTitle,
          desc: targetPart?.desc ?? '',
          index: partIndex,
        );
        entry.progress.value = 1.0;
        entry.detailText.value = '上传成功 · ${result.filename}';
        entry.status.value = BackgroundTaskStatus.completed;
        entry.finishedAt = DateTime.now();
        _trimFinishedHistory();
        if (showToastOnBackgroundDone && entry.isSuspended.value) {
          _safeToast('后台上传已完成：${entry.title.value}');
        }
      } on DioException catch (e) {
        if (CancelToken.isCancel(e) || cancelToken.isCancelled) {
          entry.status.value = BackgroundTaskStatus.cancelled;
          entry.detailText.value = '上传已取消';
          entry.finishedAt = DateTime.now();
          _trimFinishedHistory();
          if (showToastOnBackgroundDone && entry.isSuspended.value) {
            _safeToast('后台上传已取消：${entry.title.value}');
          }
        } else {
          entry.errorMessage.value = e.message ?? e.toString();
          entry.detailText.value = '上传失败：${entry.errorMessage.value}';
          entry.status.value = BackgroundTaskStatus.failed;
          entry.finishedAt = DateTime.now();
          _trimFinishedHistory();
          if (showToastOnBackgroundDone && entry.isSuspended.value) {
            _safeToast('后台上传失败：${entry.title.value}');
          }
        }
      } catch (e) {
        if (cancelToken.isCancelled) {
          entry.status.value = BackgroundTaskStatus.cancelled;
          entry.detailText.value = '上传已取消';
        } else {
          entry.errorMessage.value = e.toString();
          entry.detailText.value = '上传失败：$e';
          entry.status.value = BackgroundTaskStatus.failed;
          if (showToastOnBackgroundDone && entry.isSuspended.value) {
            _safeToast('后台上传失败：${entry.title.value}');
          }
        }
        entry.finishedAt = DateTime.now();
        _trimFinishedHistory();
      }
    }();
    entry.future = future;
    return entry;
  }

  /// 启动一个通用的受追踪后台任务（不会在原页面 `dispose` 时被中断）。
  BackgroundTaskHandle<T> startTrackedTask<T>({
    required String title,
    String subtitle = '',
    BackgroundTaskKind kind = BackgroundTaskKind.general,
    double initialProgress = -1.0,
    String initialDetail = '正在处理...',
    String? returnRoute,
    Object? returnArguments,
    Map<String, String>? returnParameters,
    VoidCallback? onReturn,
    bool cancellable = true,
    bool showToastOnBackgroundDone = true,
    required Future<T> Function(BackgroundTaskController ctx) task,
  }) {
    final id = 'task_${++_seq}_${DateTime.now().millisecondsSinceEpoch}';
    final cancelToken = CancelToken();
    final entry = BackgroundTaskEntry(
      id: id,
      kind: kind,
      title: title,
      subtitle: subtitle,
      progress: initialProgress,
      detailText: initialDetail,
      status: BackgroundTaskStatus.running,
      returnRoute: returnRoute,
      returnArguments: returnArguments,
      returnParameters: returnParameters,
      onReturn: onReturn,
      onCancel: cancellable
          ? () {
              if (!cancelToken.isCancelled) {
                cancelToken.cancel('用户取消任务');
              }
            }
          : null,
    );
    _insertTask(entry);
    final controller = BackgroundTaskController(
      entry: entry,
      cancelToken: cancelToken,
    );
    final completer = Completer<T?>();
    final runFuture = () async {
      try {
        final result = await task(controller);
        if (cancelToken.isCancelled ||
            entry.status.value == BackgroundTaskStatus.cancelled) {
          entry.status.value = BackgroundTaskStatus.cancelled;
          entry.detailText.value = '已取消';
          entry.finishedAt = DateTime.now();
          _trimFinishedHistory();
          if (!completer.isCompleted) completer.complete(null);
          return;
        }
        entry.progress.value = 1.0;
        if (entry.detailText.value.isEmpty ||
            entry.detailText.value == initialDetail) {
          entry.detailText.value = '已完成';
        }
        entry.status.value = BackgroundTaskStatus.completed;
        entry.finishedAt = DateTime.now();
        _trimFinishedHistory();
        if (showToastOnBackgroundDone && entry.isSuspended.value) {
          _safeToast('后台任务已完成：${entry.title.value}');
        }
        if (!completer.isCompleted) completer.complete(result);
      } on DioException catch (e) {
        if (CancelToken.isCancel(e) || cancelToken.isCancelled) {
          entry.status.value = BackgroundTaskStatus.cancelled;
          entry.detailText.value = '已取消';
          entry.finishedAt = DateTime.now();
          _trimFinishedHistory();
          if (!completer.isCompleted) completer.complete(null);
        } else {
          entry.errorMessage.value = e.message ?? e.toString();
          entry.detailText.value = '失败：${entry.errorMessage.value}';
          entry.status.value = BackgroundTaskStatus.failed;
          entry.finishedAt = DateTime.now();
          _trimFinishedHistory();
          if (showToastOnBackgroundDone && entry.isSuspended.value) {
            _safeToast('后台任务失败：${entry.title.value}');
          }
          if (!completer.isCompleted) completer.completeError(e);
        }
      } catch (e, st) {
        if (cancelToken.isCancelled) {
          entry.status.value = BackgroundTaskStatus.cancelled;
          entry.detailText.value = '已取消';
          entry.finishedAt = DateTime.now();
          _trimFinishedHistory();
          if (!completer.isCompleted) completer.complete(null);
        } else {
          entry.errorMessage.value = e.toString();
          entry.detailText.value = '失败：$e';
          entry.status.value = BackgroundTaskStatus.failed;
          entry.finishedAt = DateTime.now();
          _trimFinishedHistory();
          if (showToastOnBackgroundDone && entry.isSuspended.value) {
            _safeToast('后台任务失败：${entry.title.value}');
          }
          if (!completer.isCompleted) completer.completeError(e, st);
        }
      }
    }();
    entry.future = runFuture;

    return BackgroundTaskHandle<T>(
      entry: entry,
      cancelToken: cancelToken,
      future: completer.future,
    );
  }

  /// 显示支持「一键挂起后台持续运行」的实时进度对话框。
  ///
  /// - 若用户在完成前点击「挂起后台」，对话框立即关闭，返回值解析为 `null`，
  ///   任务则在后台持续执行并在多任务悬浮球显示进度，完成后自动弹出提示。
  /// - 若任务在挂起前完成，返回任务结果 [T]。
  Future<T?> showSuspendableProgressDialog<T>({
    required String title,
    String subtitle = '',
    BackgroundTaskKind kind = BackgroundTaskKind.general,
    double initialProgress = -1.0,
    String initialDetail = '正在执行，可随时挂起至后台...',
    String? returnRoute,
    Object? returnArguments,
    Map<String, String>? returnParameters,
    VoidCallback? onReturn,
    void Function(T result)? onCompleted,
    void Function(Object error)? onError,
    bool cancellable = true,
    bool barrierDismissible = false,
    required Future<T> Function(BackgroundTaskController ctx) task,
  }) async {
    final handle = startTrackedTask<T>(
      title: title,
      subtitle: subtitle,
      kind: kind,
      initialProgress: initialProgress,
      initialDetail: initialDetail,
      returnRoute: returnRoute,
      returnArguments: returnArguments,
      returnParameters: returnParameters,
      onReturn: onReturn,
      cancellable: cancellable,
      task: task,
    );

    final entry = handle.entry;
    final tag = 'bg_task_${entry.id}';
    final uiCompleter = Completer<T?>();

    void dismissDialog() {
      try {
        SmartDialog.dismiss(tag: tag);
      } catch (_) {}
    }

    unawaited(
      handle.future.then(
        (result) {
          if (result != null) {
            onCompleted?.call(result);
          }
          dismissDialog();
          if (!uiCompleter.isCompleted) {
            uiCompleter.complete(result);
          }
        },
        onError: (Object error, StackTrace _) {
          onError?.call(error);
          dismissDialog();
          if (!uiCompleter.isCompleted) {
            uiCompleter.completeError(error);
          }
        },
      ),
    );

    try {
      await SmartDialog.show<void>(
        tag: tag,
        backType: barrierDismissible ? SmartBackType.normal : SmartBackType.block,
        clickMaskDismiss: barrierDismissible,
        onDismiss: () {
          if (!uiCompleter.isCompleted && entry.status.value.isActive) {
            suspendTask(
              entry.id,
              showToast: false,
            );
            uiCompleter.complete(null);
          }
        },
        builder: (dialogCtx) {
          final theme = Theme.of(dialogCtx);
          final cs = theme.colorScheme;
          final tokens = AppDesign.of(dialogCtx);
          final accent = Color(entry.kind.accentColorValue);
          return DesignAlertDialog(
            maxWidth: 380,
            minWidth: 260,
            contentPadding: const EdgeInsets.fromLTRB(22, 6, 22, 14),
            title: Obx(
              () => Row(
                children: [
                  Container(
                    width: 34,
                    height: 34,
                    decoration: ShapeDecoration(
                      color: accent.withValues(alpha: 0.14),
                      shape: tokens.isFluent
                          ? RoundedRectangleBorder(
                              borderRadius: const BorderRadius.all(
                                Radius.circular(6),
                              ),
                              side: BorderSide(color: tokens.hairlineColor),
                            )
                          : const RoundedSuperellipseBorder(
                              borderRadius: BorderRadius.all(
                                Radius.circular(11),
                              ),
                            ),
                    ),
                    child: Center(
                      child: DesignThemeIcon(
                        icon: entry.kind.icon,
                        color: accent,
                        size: 18,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          entry.title.value,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        if (entry.subtitle.value.isNotEmpty)
                          Text(
                            entry.subtitle.value,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: cs.onSurfaceVariant,
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            content: Obx(() {
              final progressVal = entry.clampedProgress;
              return Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const SizedBox(height: 6),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: LinearProgressIndicator(
                      value: progressVal,
                      minHeight: 7,
                      backgroundColor: cs.surfaceContainerHighest,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          entry.detailText.value.isNotEmpty
                              ? entry.detailText.value
                              : entry.status.value.label,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        entry.percentLabel,
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: accent,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ],
              );
            }),
            actions: [
              if (cancellable)
                TextButton(
                  onPressed: () {
                    cancelTask(entry.id);
                    dismissDialog();
                    if (!uiCompleter.isCompleted) {
                      uiCompleter.complete(null);
                    }
                  },
                  child: const Text('取消任务'),
                ),
              FilledButton.tonalIcon(
                onPressed: () {
                  suspendTask(
                    entry.id,
                    returnRoute: returnRoute,
                    returnArguments: returnArguments,
                    returnParameters: returnParameters,
                    onReturn: onReturn,
                  );
                  dismissDialog();
                  if (!uiCompleter.isCompleted) {
                    uiCompleter.complete(null);
                  }
                },
                icon: const DesignThemeIcon(
                  role: AppIconRole.pip,
                  size: 16,
                ),
                label: const Text('挂起后台'),
              ),
            ],
          );
        },
      );
    } catch (_) {
      // 无 UI 上下文时静默降级为纯后台运行
    }

    return uiCompleter.future;
  }

  /// 将指定任务标记为后台挂起状态，并可选更新其返回原页面的目标路由。
  bool suspendTask(
    String id, {
    String? returnRoute,
    Object? returnArguments,
    Map<String, String>? returnParameters,
    VoidCallback? onReturn,
    bool showToast = true,
  }) {
    final entry = findTaskById(id);
    if (entry == null) return false;
    if (returnRoute != null) entry.returnRoute = returnRoute;
    if (returnArguments != null) {
      entry.returnArguments = entry.kind == BackgroundTaskKind.videoUpload
          ? _attachUploadTaskArg(returnArguments, entry.id)
          : returnArguments;
    }
    if (returnParameters != null) entry.returnParameters = returnParameters;
    if (onReturn != null) entry.onReturn = onReturn;
    entry.isSuspended.value = true;
    if (showToast) {
      _safeToast('已挂起「${entry.title.value}」至后台运行，可在悬浮球查看进度');
    }
    return true;
  }

  /// 取消指定任务。
  bool cancelTask(String id) {
    final entry = findTaskById(id);
    if (entry == null) return false;
    if (entry.onCancel == null) return false;
    if (entry.isDownloadQueueMirror) {
      entry.onCancel?.call();
      return true;
    }
    if (entry.status.value.isFinished) return false;
    entry.status.value = BackgroundTaskStatus.cancelled;
    entry.detailText.value = '已取消';
    entry.finishedAt = DateTime.now();
    entry.onCancel?.call();
    _trimFinishedHistory();
    return true;
  }

  /// 移除单条已完成/失败/取消的任务记录。
  void removeTask(String id) {
    final idx = tasks.indexWhere((e) => e.id == id);
    if (idx != -1) {
      final removed = tasks.removeAt(idx);
      removed.disposeRx();
    }
  }

  /// 清理全部已完成/失败/取消的任务记录。
  void clearFinishedTasks() {
    final toRemove = tasks.where((e) => e.status.value.isFinished).toList();
    tasks.removeWhere((e) => e.status.value.isFinished);
    for (final entry in toRemove) {
      entry.disposeRx();
    }
  }

  /// 从多任务面板一键返回任务的来源页面。
  Future<void> openTaskOrigin(
    BackgroundTaskEntry entry, {
    BuildContext? context,
  }) async {
    MultitaskWindowManager.maybeInstance?.isDockExpanded.value = false;
    if (entry.onReturn != null) {
      entry.onReturn!();
      return;
    }
    final route = entry.returnRoute;
    if (route == null || route.isEmpty) {
      _safeToast('该后台任务暂未绑定可返回页面');
      return;
    }
    final clean = route.split('?').first;
    final resolvedArgs = entry.kind == BackgroundTaskKind.videoUpload
        ? _attachUploadTaskArg(entry.returnArguments, entry.id)
        : entry.returnArguments;

    if (context != null && RouteScope.isInMiniWindow(context)) {
      await RouteScope.pushNamed(
        context,
        clean,
        arguments: resolvedArgs,
        parameters: entry.returnParameters,
      );
      return;
    }

    await Get.toNamed(
      clean,
      arguments: resolvedArgs,
      parameters: entry.returnParameters,
      preventDuplicates: false,
    );
  }

  Object? _attachUploadTaskArg(Object? rawArgs, String taskId) {
    if (rawArgs == null) {
      return <String, dynamic>{'uploadTaskId': taskId};
    }
    if (rawArgs is Map) {
      return <String, dynamic>{
        ...rawArgs.map((k, v) => MapEntry(k.toString(), v)),
        'uploadTaskId': taskId,
      };
    }
    return rawArgs;
  }

  void _insertTask(BackgroundTaskEntry entry) {
    tasks.insert(0, entry);
  }

  void _trimFinishedHistory() {
    final finished = tasks.where((e) => e.status.value.isFinished).toList();
    if (finished.length <= _maxFinishedHistory) return;
    final excess = finished.sublist(_maxFinishedHistory);
    for (final item in excess) {
      tasks.remove(item);
      item.disposeRx();
    }
  }

  static void _safeToast(String msg) {
    try {
      SmartDialog.showToast(msg);
    } catch (_) {}
  }

  static String formatBytes(int bytes) {
    if (bytes <= 0) return '0 B';
    const units = ['B', 'KB', 'MB', 'GB', 'TB'];
    var value = bytes.toDouble();
    var unitIdx = 0;
    while (value >= 1024 && unitIdx < units.length - 1) {
      value /= 1024;
      unitIdx++;
    }
    return unitIdx == 0
        ? '${value.round()} B'
        : '${value.toStringAsFixed(value >= 100 ? 0 : 1)} ${units[unitIdx]}';
  }

  static String formatSpeed(double bytesPerSec) {
    if (!bytesPerSec.isFinite || bytesPerSec <= 0) return '计算速度中';
    return '${formatBytes(bytesPerSec.round())}/s';
  }
}
