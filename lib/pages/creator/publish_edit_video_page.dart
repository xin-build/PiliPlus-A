import 'dart:async' show unawaited;
import 'dart:convert' show jsonDecode, jsonEncode;
import 'dart:io' show File, Platform, Process;

import 'package:PiliPlus/common/widgets/image/network_img_layer.dart';
import 'package:PiliPlus/common/widgets/multitask/mini_window_route_scope.dart';
import 'package:PiliPlus/common/widgets/multitask/multitask_overlay.dart';
import 'package:PiliPlus/http/creator.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/models_new/creator/creator_models.dart';
import 'package:PiliPlus/services/background_task_service.dart';
import 'package:PiliPlus/utils/app_theme_icons.dart';
import 'package:PiliPlus/utils/design_style.dart';
import 'package:PiliPlus/utils/partition_utils.dart';
import 'package:PiliPlus/utils/path_utils.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:collection/collection.dart' show IterableExtension;
import 'package:file_picker/file_picker.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

/// 视频投稿发布 & 已有视频信息全量编辑页面 (`/publishVideo` & `/editVideo`)
class PublishEditVideoPage extends StatefulWidget {
  const PublishEditVideoPage({super.key, this.editAid});

  final int? editAid;

  @override
  State<PublishEditVideoPage> createState() => _PublishEditVideoPageState();
}

class _PublishEditVideoPageState extends State<PublishEditVideoPage> {
  static const _draftCacheKey = 'creator_video_publish_draft_v1';

  int? _resolvedAid;
  String? _initialUploadTaskId;
  bool _routeArgsInitialized = false;

  int? get _aid => widget.editAid ?? _resolvedAid;
  bool get isEditMode => (_aid ?? 0) > 0;

  final _titleController = TextEditingController();
  final _descController = TextEditingController();
  final _dynamicController = TextEditingController();
  final _sourceController = TextEditingController();
  final _tagInputController = TextEditingController();

  bool _loadingMeta = true;
  bool _submitting = false;
  bool _usingFallbackPartitions = false;
  String? _loadError;

  static final List<ArchivePartitionNode> _fallbackPartitions = [
    ArchivePartitionNode(
      id: 1,
      name: '动画',
      children: [
        ArchivePartitionNode(id: 24, name: 'MAD·AMV'),
        ArchivePartitionNode(id: 25, name: 'MMD·3D'),
        ArchivePartitionNode(id: 27, name: '综合'),
        ArchivePartitionNode(id: 47, name: '短片·手书'),
      ],
    ),
    ArchivePartitionNode(
      id: 3,
      name: '音乐',
      children: [
        ArchivePartitionNode(id: 28, name: '原创音乐'),
        ArchivePartitionNode(id: 31, name: '翻唱'),
        ArchivePartitionNode(id: 59, name: '演奏'),
        ArchivePartitionNode(id: 30, name: 'VOCALOID·UTAU'),
        ArchivePartitionNode(id: 130, name: '音乐综合'),
      ],
    ),
    ArchivePartitionNode(
      id: 4,
      name: '游戏',
      children: [
        ArchivePartitionNode(id: 17, name: '单机游戏'),
        ArchivePartitionNode(id: 171, name: '电子竞技'),
        ArchivePartitionNode(id: 172, name: '手机游戏'),
        ArchivePartitionNode(id: 65, name: '网络游戏'),
        ArchivePartitionNode(id: 121, name: 'GMV'),
      ],
    ),
    ArchivePartitionNode(
      id: 36,
      name: '知识',
      children: [
        ArchivePartitionNode(id: 201, name: '科学科普'),
        ArchivePartitionNode(id: 124, name: '社科·法律·心理'),
        ArchivePartitionNode(id: 228, name: '人文历史'),
        ArchivePartitionNode(id: 208, name: '校园学习'),
        ArchivePartitionNode(id: 209, name: '职业职场'),
      ],
    ),
    ArchivePartitionNode(
      id: 188,
      name: '科技',
      children: [
        ArchivePartitionNode(id: 95, name: '数码'),
        ArchivePartitionNode(id: 230, name: '软件应用'),
        ArchivePartitionNode(id: 231, name: '计算机技术'),
        ArchivePartitionNode(id: 232, name: '极客DIY'),
      ],
    ),
    ArchivePartitionNode(
      id: 160,
      name: '生活',
      children: [
        ArchivePartitionNode(id: 138, name: '搞笑'),
        ArchivePartitionNode(id: 21, name: '日常'),
        ArchivePartitionNode(id: 250, name: '出行'),
        ArchivePartitionNode(id: 251, name: '三农'),
      ],
    ),
    ArchivePartitionNode(
      id: 211,
      name: '美食',
      children: [
        ArchivePartitionNode(id: 76, name: '美食制作'),
        ArchivePartitionNode(id: 212, name: '美食侦探'),
        ArchivePartitionNode(id: 215, name: '田园美食'),
      ],
    ),
    ArchivePartitionNode(
      id: 217,
      name: '动物圈',
      children: [
        ArchivePartitionNode(id: 218, name: '喵星人'),
        ArchivePartitionNode(id: 219, name: '汪星人'),
        ArchivePartitionNode(id: 75, name: '动物综合'),
      ],
    ),
    ArchivePartitionNode(
      id: 181,
      name: '影视',
      children: [
        ArchivePartitionNode(id: 182, name: '影视杂谈'),
        ArchivePartitionNode(id: 183, name: '影视剪辑'),
        ArchivePartitionNode(id: 85, name: '短片'),
      ],
    ),
    ArchivePartitionNode(
      id: 5,
      name: '娱乐',
      children: [
        ArchivePartitionNode(id: 71, name: '综艺'),
        ArchivePartitionNode(id: 241, name: '娱乐杂谈'),
        ArchivePartitionNode(id: 242, name: '粉丝创作'),
      ],
    ),
    ArchivePartitionNode(
      id: 155,
      name: '时尚',
      children: [
        ArchivePartitionNode(id: 157, name: '美妆护肤'),
        ArchivePartitionNode(id: 252, name: '仿妆cos'),
        ArchivePartitionNode(id: 158, name: '穿搭'),
      ],
    ),
    ArchivePartitionNode(
      id: 234,
      name: '运动',
      children: [
        ArchivePartitionNode(id: 235, name: '篮球'),
        ArchivePartitionNode(id: 249, name: '足球'),
        ArchivePartitionNode(id: 164, name: '健身'),
      ],
    ),
    ArchivePartitionNode(
      id: 223,
      name: '汽车',
      children: [
        ArchivePartitionNode(id: 240, name: '赛车'),
        ArchivePartitionNode(id: 227, name: '购车攻略'),
      ],
    ),
  ];

  List<ArchivePartitionNode> _typeList = [];
  List<PartitionSuggestion> _partitionSuggestions = const [];
  int _selectedTid = 0;
  String _selectedTypeName = '请选择投稿分区';

  int _copyright = 1; // 1:自制, 2:转载
  bool _noReprint = false;
  bool _upCloseDanmu = false;
  bool _upCloseReply = false;
  bool _upSelectionReply = false;
  DateTime? _scheduledTime;

  String _coverUrl = '';
  String? _localCoverPreviewPath;
  bool _uploadingCover = false;

  final List<String> _tags = [];
  List<String> _recommendedTags = [];

  final List<ArchiveVideoPart> _videos = [];
  String? _pendingVideoFilePath;
  BackgroundTaskEntry? _uploadTask;
  Worker? _uploadStatusWorker;

  @override
  void initState() {
    super.initState();
    _titleController.addListener(_refreshPartitionSuggestions);
    _descController.addListener(_refreshPartitionSuggestions);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_routeArgsInitialized) return;
    _routeArgsInitialized = true;
    final args = RouteScope.argumentsOf(context);
    if (args is Map) {
      final rawAid = args['aid'];
      _resolvedAid = rawAid is int
          ? rawAid
          : int.tryParse(rawAid?.toString() ?? '');
      _initialUploadTaskId = args['uploadTaskId']?.toString();
    }
    _initData();
    _restoreAttachedUploadIfAny();
  }

  void _restoreAttachedUploadIfAny() {
    final bg = BackgroundTaskService.maybeInstance;
    if (bg == null) return;
    BackgroundTaskEntry? candidate = bg.findTaskById(_initialUploadTaskId);
    candidate ??= bg.allTasks.firstWhereOrNull(
      (t) =>
          t.kind == BackgroundTaskKind.videoUpload &&
          t.status.value.isActive,
    );
    if (candidate != null) {
      _attachUploadTask(candidate);
    }
  }

  void _attachUploadTask(BackgroundTaskEntry entry) {
    _uploadStatusWorker?.dispose();
    _uploadStatusWorker = null;
    if (entry.status.value == BackgroundTaskStatus.completed) {
      _applyCompletedUpload(entry, showToast: false);
      return;
    }
    if (!mounted) return;
    setState(() {
      _uploadTask = entry;
      _pendingVideoFilePath ??= entry.sourceFilePath;
    });
    _uploadStatusWorker = ever<BackgroundTaskStatus>(entry.status, (st) {
      if (!mounted) return;
      if (st == BackgroundTaskStatus.completed) {
        _applyCompletedUpload(entry, showToast: true);
      } else if (st == BackgroundTaskStatus.failed) {
        setState(() => _uploadTask = null);
        SmartDialog.showToast(
          '上传失败：${entry.errorMessage.value ?? entry.detailText.value}',
        );
      } else if (st == BackgroundTaskStatus.cancelled) {
        setState(() => _uploadTask = null);
      }
    });
  }

  void _applyCompletedUpload(
    BackgroundTaskEntry entry, {
    required bool showToast,
  }) {
    final completedPart = entry.completedVideoPart;
    if (!mounted) return;
    setState(() {
      if (completedPart != null &&
          _videos.every((v) => v.filename != completedPart.filename)) {
        _videos.add(
          ArchiveVideoPart(
            cid: completedPart.cid,
            filename: completedPart.filename,
            title: completedPart.title,
            desc: completedPart.desc,
            index: _videos.length + 1,
          ),
        );
      }
      if (_uploadTask?.id == entry.id) {
        _uploadTask = null;
      }
    });
    unawaited(_saveDraft(silent: true));
    if (showToast && completedPart != null && !entry.isSuspended.value) {
      SmartDialog.showToast('分 P 上传完成 (${completedPart.filename})');
    }
  }

  @override
  void dispose() {
    _titleController.removeListener(_refreshPartitionSuggestions);
    _descController.removeListener(_refreshPartitionSuggestions);
    _uploadStatusWorker?.dispose();
    _titleController.dispose();
    _descController.dispose();
    _dynamicController.dispose();
    _sourceController.dispose();
    _tagInputController.dispose();
    super.dispose();
  }

  void _refreshPartitionSuggestions() {
    final next = PartitionCatalog.predictPartitions(
      title: _titleController.text.trim(),
      desc: _descController.text.trim(),
      tags: _tags,
      candidateTree: _typeList,
    );
    if (!mounted) return;
    final changed = next.length != _partitionSuggestions.length ||
        List.generate(next.length, (i) => next[i].tid)
                .join(',') !=
            List.generate(_partitionSuggestions.length, (i) => _partitionSuggestions[i].tid)
                .join(',');
    if (changed) {
      setState(() => _partitionSuggestions = next);
    }
  }

  Future<void> _initData() async {
    setState(() {
      _loadingMeta = true;
      _loadError = null;
    });
    if (isEditMode) {
      final res = await CreatorHttp.archiveView(_aid!);
      if (!mounted) return;
      switch (res) {
        case Success(:final response):
          if (response.typeList.isNotEmpty) {
            _typeList = response.typeList;
            PartitionCatalog.absorbTree(response.typeList);
            _usingFallbackPartitions = false;
          } else {
            final live = await PartitionUtils.syncLivePartitions();
            _typeList = live.isNotEmpty ? live : _fallbackPartitions;
            _usingFallbackPartitions = live.isEmpty;
          }
          _selectedTid = response.tid;
          _selectedTypeName =
              _findPartitionName(response.tid) ??
              PartitionCatalog.resolveFullPath(tid: response.tid) ??
              '分区 #${response.tid}';
          _titleController.text = response.title;
          _descController.text = response.desc;
          _dynamicController.text = response.dynamicText;
          _copyright = response.copyright;
          _sourceController.text = response.source;
          _noReprint = response.noReprint == 1;
          _upCloseDanmu = response.upCloseDanmu;
          _upCloseReply = response.upCloseReply;
          _upSelectionReply = response.upSelectionReply;
          _coverUrl = response.cover;
          _tags
            ..clear()
            ..addAll(response.tags);
          final localAdditions = _videos
              .where(
                (v) =>
                    v.filename.isNotEmpty &&
                    response.videos.every((rv) => rv.filename != v.filename),
              )
              .toList();
          _videos
            ..clear()
            ..addAll(response.videos);
          for (final add in localAdditions) {
            _videos.add(
              ArchiveVideoPart(
                cid: add.cid,
                filename: add.filename,
                title: add.title,
                desc: add.desc,
                index: _videos.length + 1,
              ),
            );
          }
          if (response.dTime > 0) {
            _scheduledTime =
                DateTime.fromMillisecondsSinceEpoch(response.dTime * 1000);
          }
          _refreshPartitionSuggestions();
          setState(() => _loadingMeta = false);
        case Error(:final errMsg):
          setState(() {
            _loadingMeta = false;
            _loadError = errMsg;
          });
        case Loading():
          break;
      }
    } else {
      final res = await CreatorHttp.prePublishV2();
      if (!mounted) return;
      if (res case Success(:final response) when response.typeList.isNotEmpty) {
        _typeList = response.typeList;
        PartitionCatalog.absorbTree(response.typeList);
        _usingFallbackPartitions = false;
      } else {
        final live = await PartitionUtils.syncLivePartitions();
        if (!mounted) return;
        if (live.isNotEmpty) {
          _typeList = live;
          _usingFallbackPartitions = false;
        } else {
          _typeList = _fallbackPartitions;
          _usingFallbackPartitions = true;
        }
      }
      _restoreDraftIfPresent();
      _refreshPartitionSuggestions();
      setState(() => _loadingMeta = false);
    }
  }

  String? _findPartitionName(int tid) {
    for (final parent in _typeList) {
      if (parent.id == tid) return parent.name;
      for (final child in parent.children) {
        if (child.id == tid) return '${parent.name} · ${child.name}';
      }
    }
    return null;
  }

  void _restoreDraftIfPresent() {
    try {
      final raw = GStorage.localCache.get(_draftCacheKey) as String?;
      if (raw == null || raw.isEmpty) return;
      final map = jsonDecode(raw) as Map<String, dynamic>;
      _titleController.text = map['title']?.toString() ?? '';
      _descController.text = map['desc']?.toString() ?? '';
      _dynamicController.text = map['dynamic']?.toString() ?? '';
      _selectedTid = (map['tid'] as num?)?.toInt() ?? 0;
      if (_selectedTid > 0) {
        _selectedTypeName =
            _findPartitionName(_selectedTid) ?? '分区 #$_selectedTid';
      }
      final savedTags = map['tags'];
      if (savedTags is List) {
        _tags
          ..clear()
          ..addAll(savedTags.map((e) => e.toString()));
      }
      _copyright = (map['copyright'] as num?)?.toInt() ?? 1;
      _sourceController.text = map['source']?.toString() ?? '';
      _noReprint = map['noReprint'] == true;
      _upCloseDanmu = map['upCloseDanmu'] == true;
      _upCloseReply = map['upCloseReply'] == true;
      _upSelectionReply = map['upSelectionReply'] == true;
      final schedMs = (map['scheduledTimeMs'] as num?)?.toInt();
      if (schedMs != null && schedMs > 0) {
        _scheduledTime = DateTime.fromMillisecondsSinceEpoch(schedMs);
      }
      _coverUrl = map['cover']?.toString() ?? '';
      _localCoverPreviewPath = map['localCoverPath']?.toString();
      _pendingVideoFilePath = map['pendingVideoPath']?.toString();
      final savedVideos = map['videos'];
      if (savedVideos is List && _videos.isEmpty) {
        for (final item in savedVideos) {
          if (item is Map) {
            _videos.add(
              ArchiveVideoPart.fromJson(Map<String, dynamic>.from(item)),
            );
          }
        }
      }
    } catch (_) {}
  }

  Future<void> _saveDraft({bool silent = false}) async {
    if (isEditMode) return;
    await GStorage.localCache.put(
      _draftCacheKey,
      jsonEncode({
        'title': _titleController.text.trim(),
        'desc': _descController.text.trim(),
        'dynamic': _dynamicController.text.trim(),
        'tid': _selectedTid,
        'tags': _tags,
        'copyright': _copyright,
        'source': _sourceController.text.trim(),
        'noReprint': _noReprint,
        'upCloseDanmu': _upCloseDanmu,
        'upCloseReply': _upCloseReply,
        'upSelectionReply': _upSelectionReply,
        if (_scheduledTime != null)
          'scheduledTimeMs': _scheduledTime!.millisecondsSinceEpoch,
        'cover': _coverUrl,
        if (_localCoverPreviewPath != null)
          'localCoverPath': _localCoverPreviewPath,
        if (_pendingVideoFilePath != null)
          'pendingVideoPath': _pendingVideoFilePath,
        'videos': _videos
            .map(
              (v) => {
                'cid': v.cid,
                'filename': v.filename,
                'title': v.title,
                'desc': v.desc,
                'index': v.index,
              },
            )
            .toList(growable: false),
      }),
    );
    if (!silent) {
      SmartDialog.showToast('已保存本地草稿');
    }
  }

  Future<void> _pickAndUploadVideoPart() async {
    final files = await FilePicker.pickFiles(
      type: FileType.video,
    );
    final filePath = files.firstOrNull?.path;
    if (filePath == null || filePath.isEmpty) return;

    final file = File(filePath);
    if (!file.existsSync()) {
      SmartDialog.showToast('所选视频文件不存在');
      return;
    }

    _pendingVideoFilePath = filePath;
    if (_titleController.text.trim().isEmpty) {
      _titleController.text = p.basenameWithoutExtension(filePath);
    }

    final partTitle = _videos.isEmpty
        ? (_titleController.text.trim().isNotEmpty
            ? _titleController.text.trim()
            : p.basenameWithoutExtension(filePath))
        : p.basenameWithoutExtension(filePath);

    await _saveDraft(silent: true);

    final entry = BackgroundTaskService.to.startVideoUploadTask(
      file: file,
      partTitle: partTitle,
      partIndex: _videos.length + 1,
      returnRoute: isEditMode ? '/editVideo' : '/publishVideo',
      returnArguments: {
        if (_aid != null) 'aid': _aid,
      },
    );
    _attachUploadTask(entry);
  }

  Future<void> _pickAndUploadCover() async {
    final picker = ImagePicker();
    final xfile = await picker.pickImage(source: ImageSource.gallery);
    if (xfile == null) return;
    await _uploadCoverFile(File(xfile.path));
  }

  Future<void> _extractCoverWithFfmpeg() async {
    final videoPath = _pendingVideoFilePath;
    if (videoPath == null || !File(videoPath).existsSync()) {
      SmartDialog.showToast('请先选择本地视频文件');
      return;
    }
    if (!Platform.isWindows && !Platform.isLinux && !Platform.isMacOS) {
      SmartDialog.showToast('移动端请直接从相册选择封面');
      return;
    }
    try {
      final outPath = p.join(
        tmpDirPath,
        'cover_extract_${DateTime.now().millisecondsSinceEpoch}.jpg',
      );
      final proc = await Process.run('ffmpeg', [
        '-y',
        '-ss',
        '00:00:02',
        '-i',
        videoPath,
        '-vframes',
        '1',
        '-q:v',
        '2',
        outPath,
      ]);
      if (proc.exitCode == 0 && File(outPath).existsSync()) {
        await _uploadCoverFile(File(outPath));
      } else {
        SmartDialog.showToast('未检测到可用 ffmpeg 或抽帧失败，请手动选封面');
      }
    } catch (e) {
      SmartDialog.showToast('提取封面失败：$e');
    }
  }

  Future<void> _uploadCoverFile(File file) async {
    setState(() {
      _localCoverPreviewPath = file.path;
      _uploadingCover = true;
    });
    final res = await CreatorHttp.uploadCover(file);
    if (!mounted) return;
    setState(() => _uploadingCover = false);
    if (res case Success(:final response)) {
      setState(() => _coverUrl = response);
      SmartDialog.showToast('封面上传成功');
    } else {
      res.toast();
    }
  }

  Future<void> _fetchRecommendedTags() async {
    if (_selectedTid <= 0 || _titleController.text.trim().isEmpty) {
      SmartDialog.showToast('请先选择分区并填写标题');
      return;
    }
    final res = await CreatorHttp.recommendTags(
      typeId: _selectedTid,
      title: _titleController.text.trim(),
      filename: _videos.isNotEmpty ? _videos.first.filename : '',
      desc: _descController.text.trim(),
      cover: _coverUrl,
    );
    if (!mounted) return;
    if (res case Success(:final response)) {
      setState(() => _recommendedTags = response);
    }
  }

  Future<void> _showPartitionPicker() async {
    if (_typeList.isEmpty) {
      SmartDialog.showToast('未获取到分区列表');
      return;
    }
    var query = '';
    await showDesignBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          final q = query.trim().toLowerCase();
          final filteredParents = <ArchivePartitionNode>[];
          for (final parent in _typeList) {
            if (q.isEmpty || parent.name.toLowerCase().contains(q)) {
              filteredParents.add(parent);
            } else {
              final kids = parent.children
                  .where((c) => c.name.toLowerCase().contains(q))
                  .toList();
              if (kids.isNotEmpty) {
                filteredParents.add(
                  ArchivePartitionNode(
                    id: parent.id,
                    name: parent.name,
                    desc: parent.desc,
                    children: kids,
                  ),
                );
              }
            }
          }
          return FractionallySizedBox(
            heightFactor: 0.78,
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Text(
                            '选择投稿分区',
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const Spacer(),
                          TextButton.icon(
                            onPressed: () async {
                              await PartitionUtils.syncLivePartitions(force: true);
                              if (!mounted) return;
                              if (PartitionCatalog.liveTree.isNotEmpty) {
                                setState(() {
                                  _typeList = PartitionCatalog.liveTree;
                                  _usingFallbackPartitions = false;
                                });
                                setSheetState(() {});
                                SmartDialog.showToast('已刷新线上实时分区目录');
                              }
                            },
                            icon: const DesignThemeIcon(
                              role: AppIconRole.sync,
                              icon: Icons.sync,
                              size: 16,
                            ),
                            label: const Text('实时同步'),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      TextField(
                        autofocus: false,
                        decoration: InputDecoration(
                          hintText: '搜索分区名称（如 计算机、数码、翻唱、单机...）',
                          prefixIcon: const DesignThemeIcon(
                            role: AppIconRole.search,
                            icon: Icons.search,
                            size: 18,
                          ),
                          isDense: true,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                        onChanged: (v) => setSheetState(() => query = v),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                    children: [
                      if (_partitionSuggestions.isNotEmpty && q.isEmpty) ...[
                        Text(
                          '智能识别推荐分区',
                          style: Theme.of(context).textTheme.labelLarge?.copyWith(
                            color: Theme.of(context).colorScheme.primary,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          children: [
                            for (final s in _partitionSuggestions)
                              DesignActionChip(
                                label: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  spacing: 5,
                                  children: [
                                    const DesignThemeIcon(
                                      role: AppIconRole.sparkle,
                                      icon: Icons.auto_awesome,
                                      size: 14,
                                    ),
                                    Text('${s.displayLabel} (匹配:${s.matchedHint})'),
                                  ],
                                ),
                                onPressed: () {
                                  setState(() {
                                    _selectedTid = s.tid;
                                    _selectedTypeName = s.displayLabel;
                                  });
                                  Navigator.pop(ctx);
                                },
                              ),
                          ],
                        ),
                        const Divider(height: 20),
                      ],
                      for (final parent in filteredParents) ...[
                        Text(
                          parent.name,
                          style: Theme.of(context).textTheme.titleSmall?.copyWith(
                            color: Theme.of(context).colorScheme.primary,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          children: [
                            if (parent.children.isEmpty)
                              DesignChoiceChip(
                                label: Text(parent.name),
                                selected: _selectedTid == parent.id,
                                onSelected: (_) {
                                  setState(() {
                                    _selectedTid = parent.id;
                                    _selectedTypeName = parent.name;
                                  });
                                  Navigator.pop(ctx);
                                },
                              ),
                            for (final child in parent.children)
                              DesignChoiceChip(
                                label: Text(child.name),
                                selected: _selectedTid == child.id,
                                onSelected: (_) {
                                  setState(() {
                                    _selectedTid = child.id;
                                    _selectedTypeName =
                                        '${parent.name} · ${child.name}';
                                  });
                                  Navigator.pop(ctx);
                                },
                              ),
                          ],
                        ),
                        const Divider(height: 20),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Future<void> _submit() async {
    final title = _titleController.text.trim();
    if (title.isEmpty) {
      SmartDialog.showToast('请填写视频标题');
      return;
    }
    if (_selectedTid <= 0) {
      SmartDialog.showToast('请选择投稿分区');
      return;
    }
    if (_videos.isEmpty) {
      SmartDialog.showToast('请先选择并上传至少一个视频分 P');
      return;
    }
    if (_tags.isEmpty) {
      SmartDialog.showToast('请至少添加 1 个标签');
      return;
    }
    if (_copyright == 2 && _sourceController.text.trim().isEmpty) {
      SmartDialog.showToast('转载稿件请填写来源地址');
      return;
    }

    setState(() => _submitting = true);
    final dTime = _scheduledTime != null
        ? _scheduledTime!.millisecondsSinceEpoch ~/ 1000
        : 0;
    final tagStr = _tags.join(',');

    final LoadingState res;
    if (isEditMode) {
      res = await CreatorHttp.submitArchiveEdit(
        aid: _aid!,
        title: title,
        tid: _selectedTid,
        tag: tagStr,
        desc: _descController.text.trim(),
        videos: _videos,
        cover: _coverUrl,
        copyright: _copyright,
        source: _sourceController.text.trim(),
        noReprint: _noReprint ? 1 : 0,
        dynamicText: _dynamicController.text.trim(),
        dTime: dTime,
        upCloseDanmu: _upCloseDanmu,
        upCloseReply: _upCloseReply,
        upSelectionReply: _upSelectionReply,
      );
    } else {
      res = await CreatorHttp.submitArchiveAdd(
        title: title,
        tid: _selectedTid,
        tag: tagStr,
        desc: _descController.text.trim(),
        videos: _videos,
        cover: _coverUrl,
        copyright: _copyright,
        source: _sourceController.text.trim(),
        noReprint: _noReprint ? 1 : 0,
        dynamicText: _dynamicController.text.trim(),
        dTime: dTime,
        upCloseDanmu: _upCloseDanmu,
        upCloseReply: _upCloseReply,
        upSelectionReply: _upSelectionReply,
      );
    }

    if (!mounted) return;
    setState(() => _submitting = false);
    if (res.isSuccess) {
      if (!isEditMode) {
        await GStorage.localCache.delete(_draftCacheKey);
      }
      SmartDialog.showToast(isEditMode ? '稿件信息修改已提交！' : '视频投稿发布成功！');
      Navigator.of(context).maybePop(true);
    } else {
      res.toast();
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: Text(isEditMode ? '编辑视频信息 (av$_aid)' : '发布视频'),
        actions: [
          if (!isEditMode)
            TextButton(
              onPressed: _saveDraft,
              child: const Text('存草稿'),
            ),
          const SizedBox(width: 4),
          FilledButton(
            onPressed: (_loadingMeta || _submitting) ? null : _submit,
            child: Text(_submitting
                ? '提交中…'
                : (isEditMode ? '保存修改' : '立即投稿')),
          ),
          const MultitaskAppBarAction(),
          const SizedBox(width: 6),
        ],
      ),
      body: SafeArea(
        top: false,
        child: _loadingMeta
            ? const Center(child: CircularProgressIndicator())
            : _loadError != null
                ? Center(child: Text('加载失败：$_loadError'))
                : ListView(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 40),
                  children: [
                    if (_usingFallbackPartitions) ...[
                      Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: DesignSurfaceCard(
                          color: cs.secondaryContainer.withValues(alpha: 0.65),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 10,
                          ),
                          child: Row(
                            children: [
                              DesignThemeIcon(
                                role: AppIconRole.about,
                                icon: Icons.info_outline,
                                size: 18,
                                color: cs.onSecondaryContainer,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  '当前未登录或暂未获取到在线分区配置，已启用内置标准分区（正式上传/投稿需先登录）',
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: cs.onSecondaryContainer,
                                  ),
                                ),
                              ),
                              TextButton(
                                onPressed: _initData,
                                child: const Text('刷新配置'),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                    _buildVideoUploadSection(theme, cs),
                    const SizedBox(height: 16),
                    _buildCoverSection(theme, cs),
                    const SizedBox(height: 16),
                    TextField(
                      controller: _titleController,
                      maxLength: 80,
                      decoration: const InputDecoration(
                        labelText: '视频标题 *',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 10),
                    ListTile(
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                        side: BorderSide(color: cs.outlineVariant),
                      ),
                      leading: DesignThemeIcon.adapt(
                        const Icon(Icons.category_outlined),
                      ),
                      title: const Text('投稿分区 *'),
                      subtitle: Text(
                        _selectedTid > 0
                            ? '$_selectedTypeName (tid: $_selectedTid)'
                            : _selectedTypeName,
                      ),
                      trailing: const DesignThemeIcon(
                        role: AppIconRole.chevronRight,
                        icon: Icons.chevron_right,
                      ),
                      onTap: _showPartitionPicker,
                    ),
                    if (_partitionSuggestions.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          DesignThemeIcon(
                            role: AppIconRole.sparkle,
                            icon: Icons.auto_awesome,
                            size: 15,
                            color: cs.primary,
                          ),
                          Text(
                            '分区智能识别：',
                            style: theme.textTheme.labelMedium?.copyWith(
                              color: cs.primary,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          for (final s in _partitionSuggestions)
                            DesignActionChip(
                              label: Row(
                                mainAxisSize: MainAxisSize.min,
                                spacing: 5,
                                children: [
                                  if (_selectedTid == s.tid)
                                    DesignThemeIcon(
                                      role: AppIconRole.check,
                                      icon: Icons.check,
                                      size: 14,
                                      color: cs.primary,
                                    ),
                                  Text('${s.displayLabel} #${s.tid}'),
                                ],
                              ),
                              onPressed: () {
                                setState(() {
                                  _selectedTid = s.tid;
                                  _selectedTypeName = s.displayLabel;
                                });
                              },
                            ),
                        ],
                      ),
                    ],
                    const SizedBox(height: 12),
                    _buildTypeCopyrightSection(cs),
                    const SizedBox(height: 12),
                    _buildTagsSection(theme, cs),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _descController,
                      minLines: 3,
                      maxLines: 6,
                      maxLength: 2000,
                      decoration: const InputDecoration(
                        labelText: '视频简介',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: _dynamicController,
                      maxLines: 3,
                      decoration: const InputDecoration(
                        labelText: '粉丝动态文案 (可选)',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 12),
                    _buildAdvancedSwitches(),
                  ],
                ),
      ),
    );
  }

  Widget _buildVideoUploadSection(ThemeData theme, ColorScheme cs) {
    final task = _uploadTask;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: cs.surfaceContainerLow,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '视频文件分 P (${_videos.length})',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              FilledButton.tonalIcon(
                onPressed: task != null ? null : _pickAndUploadVideoPart,
                icon: const DesignThemeIcon(
                  role: AppIconRole.upload,
                  icon: Icons.file_upload_outlined,
                  size: 18,
                ),
                label: Text(_videos.isEmpty ? '选择视频并上传' : '追加分 P'),
              ),
            ],
          ),
          if (task != null)
            Obx(() {
              if (task.status.value.isFinished) {
                return const SizedBox.shrink();
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const SizedBox(height: 10),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LinearProgressIndicator(
                      value: task.clampedProgress,
                      minHeight: 5,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          '${task.detailText.value} · ${task.percentLabel}',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall,
                        ),
                      ),
                      const SizedBox(width: 4),
                      TextButton.icon(
                        onPressed: () {
                          unawaited(_saveDraft(silent: true));
                          BackgroundTaskService.to.suspendTask(
                            task.id,
                            returnRoute:
                                isEditMode ? '/editVideo' : '/publishVideo',
                            returnArguments: {
                              if (_aid != null) 'aid': _aid,
                              'uploadTaskId': task.id,
                            },
                          );
                          Navigator.of(context).maybePop();
                        },
                        icon: const DesignThemeIcon(
                          role: AppIconRole.pip,
                          icon: Icons.picture_in_picture_alt_outlined,
                          size: 15,
                        ),
                        label: const Text('挂起后台'),
                      ),
                      TextButton(
                        onPressed: () {
                          BackgroundTaskService.to.cancelTask(task.id);
                          setState(() => _uploadTask = null);
                        },
                        child: const Text('取消'),
                      ),
                    ],
                  ),
                ],
              );
            }),
          for (var i = 0; i < _videos.length; i++) ...[
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: cs.surface,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                children: [
                  Text('P${i + 1} '),
                  Expanded(
                    flex: 3,
                    child: TextFormField(
                      initialValue: _videos[i].title,
                      decoration: const InputDecoration(
                        isDense: true,
                        labelText: '分 P 标题',
                        border: InputBorder.none,
                      ),
                      onChanged: (v) => _videos[i].title = v,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Flexible(
                    flex: 2,
                    child: Text(
                      _videos[i].filename,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelSmall?.copyWith(color: cs.outline),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildCoverSection(ThemeData theme, ColorScheme cs) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: cs.surfaceContainerLow,
        borderRadius: BorderRadius.circular(14),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final isNarrow = constraints.maxWidth < 360;
          final coverPreview = ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: _localCoverPreviewPath != null
                ? Image.file(
                    File(_localCoverPreviewPath!),
                    width: isNarrow ? 160 : 128,
                    height: isNarrow ? 100 : 80,
                    fit: BoxFit.cover,
                  )
                : _coverUrl.isNotEmpty
                    ? NetworkImgLayer(
                        width: isNarrow ? 160 : 128,
                        height: isNarrow ? 100 : 80,
                        src: _coverUrl,
                      )
                    : Container(
                        width: isNarrow ? 160 : 128,
                        height: isNarrow ? 100 : 80,
                        color: cs.surfaceContainerHighest,
                        child: const DesignThemeIcon(
                          role: AppIconRole.image,
                          icon: Icons.image_outlined,
                          size: 32,
                        ),
                      ),
          );
          final coverActions = Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                _uploadingCover
                    ? '封面上传中…'
                    : (_coverUrl.isNotEmpty ? '封面已就绪' : '暂未设置封面'),
                style: theme.textTheme.titleSmall,
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  OutlinedButton.icon(
                    onPressed: _uploadingCover ? null : _pickAndUploadCover,
                    icon: DesignThemeIcon.adapt(
                      const Icon(Icons.photo_library_outlined, size: 16),
                    ),
                    label: const Text('选图上传'),
                  ),
                  OutlinedButton.icon(
                    onPressed: _uploadingCover ? null : _extractCoverWithFfmpeg,
                    icon: DesignThemeIcon.adapt(
                      const Icon(Icons.movie_filter_outlined, size: 16),
                    ),
                    label: const Text('视频抽帧作封面'),
                  ),
                ],
              ),
            ],
          );
          if (isNarrow) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                coverPreview,
                const SizedBox(height: 10),
                coverActions,
              ],
            );
          }
          return Row(
            children: [
              coverPreview,
              const SizedBox(width: 12),
              Expanded(child: coverActions),
            ],
          );
        },
      ),
    );
  }

  Widget _buildTypeCopyrightSection(ColorScheme cs) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        DesignSegmented<int>(
          expand: false,
          compact: true,
          value: _copyright,
          onChanged: (v) => setState(() => _copyright = v),
          options: const [
            DesignSegmentedOption(value: 1, label: '自制'),
            DesignSegmentedOption(value: 2, label: '转载'),
          ],
        ),
        if (_copyright == 2) ...[
          const SizedBox(height: 10),
          TextField(
            controller: _sourceController,
            decoration: const InputDecoration(
              labelText: '转载来源 URL 或出处说明 *',
              border: OutlineInputBorder(),
            ),
          ),
        ] else
          DesignSwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('未经作者授权禁止转载'),
            value: _noReprint,
            onChanged: (v) => setState(() => _noReprint = v),
          ),
      ],
    );
  }

  Widget _buildTagsSection(ThemeData theme, ColorScheme cs) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        LayoutBuilder(
          builder: (context, constraints) {
            final field = TextField(
              controller: _tagInputController,
              decoration: const InputDecoration(
                labelText: '添加标签 (回车或点添加)',
                isDense: true,
                border: OutlineInputBorder(),
              ),
              onSubmitted: (v) => _addTag(v),
            );
            final addBtn = FilledButton.tonal(
              onPressed: () => _addTag(_tagInputController.text),
              child: const Text('添加'),
            );
            final recBtn = TextButton(
              onPressed: _fetchRecommendedTags,
              child: const Text('智能推荐'),
            );
            if (constraints.maxWidth < 360) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  field,
                  const SizedBox(height: 6),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [recBtn, const SizedBox(width: 6), addBtn],
                  ),
                ],
              );
            }
            return Row(
              children: [
                Expanded(child: field),
                const SizedBox(width: 8),
                addBtn,
                const SizedBox(width: 6),
                recBtn,
              ],
            );
          },
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final t in _tags)
              InputChip(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(
                    AppDesign.of(context).cardRadius,
                  ),
                  side: BorderSide(color: AppDesign.of(context).hairlineColor),
                ),
                label: Text(t),
                onDeleted: () => setState(() => _tags.remove(t)),
              ),
          ],
        ),
        if (_recommendedTags.isNotEmpty) ...[
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            children: [
              for (final rec in _recommendedTags.where((e) => !_tags.contains(e)))
                DesignActionChip(
                  label: Text('+ $rec'),
                  onPressed: () => _addTag(rec),
                ),
            ],
          ),
        ],
      ],
    );
  }

  void _addTag(String raw) {
    final clean = raw.trim();
    if (clean.isEmpty) return;
    if (_tags.length >= 10) {
      SmartDialog.showToast('最多添加 10 个标签');
      return;
    }
    if (!_tags.contains(clean)) {
      setState(() {
        _tags.add(clean);
        _tagInputController.clear();
      });
      _refreshPartitionSuggestions();
    }
  }

  Widget _buildAdvancedSwitches() {
    return Column(
      children: [
        DesignSwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('关闭弹幕'),
          value: _upCloseDanmu,
          onChanged: (v) => setState(() => _upCloseDanmu = v),
        ),
        DesignSwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('关闭评论'),
          value: _upCloseReply,
          onChanged: (v) => setState(() => _upCloseReply = v),
        ),
        DesignSwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('开启精选评论'),
          value: _upSelectionReply,
          onChanged: (v) => setState(() => _upSelectionReply = v),
        ),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const DesignThemeIcon(
            role: AppIconRole.timer,
            icon: Icons.schedule,
          ),
          title: const Text('定时发布'),
          subtitle: Text(
            _scheduledTime == null
                ? '立即发布（未设定时间）'
                : _scheduledTime!.toLocal().toString().substring(0, 16),
          ),
          trailing: _scheduledTime != null
              ? IconButton(
                  onPressed: () => setState(() => _scheduledTime = null),
                  icon: const DesignThemeIcon(
                    role: AppIconRole.close,
                    icon: Icons.clear,
                  ),
                )
              : null,
          onTap: () async {
            final now = DateTime.now().add(const Duration(hours: 2));
            final date = await showDatePicker(
              context: context,
              initialDate: now,
              firstDate: now,
              lastDate: now.add(const Duration(days: 14)),
            );
            if (date == null || !mounted) return;
            final time = await showTimePicker(
              context: context,
              initialTime: TimeOfDay.fromDateTime(now),
            );
            if (time == null || !mounted) return;
            setState(() {
              _scheduledTime = DateTime(
                date.year,
                date.month,
                date.day,
                time.hour,
                time.minute,
              );
            });
          },
        ),
      ],
    );
  }
}
