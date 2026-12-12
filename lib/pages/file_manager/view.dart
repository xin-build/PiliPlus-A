import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui';

import 'package:PiliPlus/common/widgets/motion_widgets.dart';
import 'package:PiliPlus/common/widgets/multitask/multitask_overlay.dart';
import 'package:PiliPlus/pages/ai_agent/widgets/markdown_message_view.dart';
import 'package:PiliPlus/services/background_task_service.dart';
import 'package:PiliPlus/services/file_manager/file_bridge_server.dart';
import 'package:PiliPlus/services/file_manager/file_manager_service.dart';
import 'package:PiliPlus/utils/android/bindings.g.dart';
import 'package:PiliPlus/utils/app_theme_icons.dart';
import 'package:PiliPlus/utils/design_style.dart';
import 'package:PiliPlus/utils/motion_utils.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/utils.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:url_launcher/url_launcher.dart';

/// 仿质感文件 (`Material Files`) 跨平台文件管理中心 & 外部应用访问桥
class FileManagerPage extends StatefulWidget {
  const FileManagerPage({
    super.key,
    this.embedded = false,
    this.customWorkspaceRoot,
    this.initialRootId,
  });

  final bool embedded;
  final String? customWorkspaceRoot;
  final String? initialRootId;

  @override
  State<FileManagerPage> createState() => _FileManagerPageState();
}

class _FileManagerPageState extends State<FileManagerPage> {
  late List<FileBridgeRoot> _roots;
  late FileBridgeRoot _activeRoot;
  late Directory _currentDir;

  List<FileSystemEntity> _entries = const [];
  int _cachedFolderCount = 0;
  int _cachedFileCount = 0;
  int _cachedTotalBytes = 0;
  Map<String, FileStat> _stats = const {};
  bool _loading = true;
  String? _loadError;
  int _request = 0;
  Timer? _searchTimer;
  final Set<String> _selectedPaths = {};
  List<String> _bookmarks = const [];

  FileSortField _sortField = FileSortField.name;
  bool _sortAsc = true;
  bool _foldersFirst = true;
  bool _showHidden = false;
  bool _gridView = false;

  String _searchQuery = '';
  final TextEditingController _searchCtr = TextEditingController();
  bool _searchVisible = false;

  FileClipboardState? _clipboard;

  bool _bridgeRunning = false;
  bool _bridgeAllowLan = false;
  bool _bridgeReadOnly = false;
  bool _bridgeRequireToken = false;
  int _bridgePort = 0;
  bool _safEnabled = false;

  static const _kBridgeAllowLan = 'file_bridge_allow_lan';
  static const _kBridgeReadOnly = 'file_bridge_read_only';
  static const _kBridgeRequireToken = 'file_bridge_require_token';
  static const _kBridgePort = 'file_bridge_port';

  void _onBridgeServerChanged() {
    if (!mounted) return;
    final running = FileManagerService.bridgeServer.isRunning;
    if (_bridgeRunning != running) {
      setState(() => _bridgeRunning = running);
    }
  }

  @override
  void initState() {
    super.initState();
    _roots = FileManagerService.defaultRoots(
      customWorkspaceRoot: widget.customWorkspaceRoot,
    );
    _activeRoot = _roots.firstWhere(
      (r) => r.id == widget.initialRootId,
      orElse: () => _roots.first,
    );
    _currentDir = Directory(_activeRoot.path);
    _bookmarks = FileManagerService.getSavedBookmarks();
    final bridge = FileManagerService.bridgeServer;
    _bridgeRunning = bridge.isRunning;
    _bridgeAllowLan = GStorage.setting.get(_kBridgeAllowLan) as bool? ?? bridge.allowLan;
    _bridgeReadOnly = GStorage.setting.get(_kBridgeReadOnly) as bool? ?? bridge.readOnly;
    _bridgeRequireToken = GStorage.setting.get(_kBridgeRequireToken) as bool? ?? (bridge.authToken != null);
    _bridgePort = (GStorage.setting.get(_kBridgePort) as num?)?.toInt() ?? 0;
    bridge.runningNotifier.addListener(_onBridgeServerChanged);
    _safEnabled = FileManagerService.isSafProviderEnabled;
    _reloadDirectory();
  }

  @override
  void dispose() {
    FileManagerService.bridgeServer.runningNotifier.removeListener(
      _onBridgeServerChanged,
    );
    _searchTimer?.cancel();
    _searchCtr.dispose();
    super.dispose();
  }

  Future<void> _reloadDirectory({bool debounce = false}) async {
    if (!mounted) return;
    _searchTimer?.cancel();
    final request = ++_request;
    bool current() => mounted && request == _request;
    setState(() {
      _selectedPaths.clear();
      _entries = const [];
      _stats = const {};
      _cachedFolderCount = 0;
      _cachedFileCount = 0;
      _cachedTotalBytes = 0;
      _loadError = null;
      _loading = true;
    });
    Future<void> load() async {
      try {
        final query = _searchQuery.trim();
        final List<FileSystemEntity> entries;
        final Map<String, FileStat> stats;
        if (query.isEmpty) {
          final listing = await FileManagerService.directorySnapshot(
            _currentDir,
            sortField: _sortField,
            ascending: _sortAsc,
            directoriesFirst: _foldersFirst,
            showHidden: _showHidden,
          );
          entries = listing.entries;
          stats = listing.stats;
        } else {
          entries = await FileManagerService.searchRecursiveAsync(
            _currentDir,
            query,
            showHidden: _showHidden,
            isCurrent: current,
          );
          if (!current()) return;
          stats = await FileManagerService.statEntries(entries);
        }
        if (!current()) return;
        var folderCount = 0;
        var fileCount = 0;
        var totalBytes = 0;
        for (final ent in entries) {
          if (ent is Directory) {
            folderCount++;
          } else {
            fileCount++;
            totalBytes += stats[ent.path]?.size ?? 0;
          }
        }
        setState(() {
          _entries = entries;
          _stats = stats;
          _cachedFolderCount = folderCount;
          _cachedFileCount = fileCount;
          _cachedTotalBytes = totalBytes;
          _loading = false;
        });
      } on FileSystemException catch (e) {
        if (!current()) return;
        setState(() {
          _loadError = e.osError?.message ?? e.message;
          _loading = false;
        });
      }
    }

    if (debounce) {
      _searchTimer = Timer(const Duration(milliseconds: 250), load);
    } else {
      await load();
    }
  }

  void _switchRoot(FileBridgeRoot root) {
    _activeRoot = root;
    _currentDir = Directory(root.path);
    _searchQuery = '';
    _searchCtr.clear();
    _searchVisible = false;
    _reloadDirectory();
  }

  void _queueSelection(FileClipboardMode mode) {
    setState(() {
      _clipboard = FileClipboardState(
        mode: mode,
        sourcePaths: _selectedPaths.toList(),
      );
      _selectedPaths.clear();
    });
    SmartDialog.showToast(
      mode == FileClipboardMode.cut ? '已加入移动队列' : '已加入复制队列',
    );
  }

  void _navigateToDir(Directory dir) {
    // Choose the deepest matching root when following a cross-root bookmark.
    for (final root in _roots) {
      if (p.equals(root.path, dir.path) || p.isWithin(root.path, dir.path)) {
        if (!p.isWithin(_activeRoot.path, dir.path) ||
            p.isWithin(_activeRoot.path, root.path)) {
          _activeRoot = root;
        }
      }
    }
    _currentDir = dir;
    _searchQuery = '';
    _searchCtr.clear();
    _reloadDirectory();
  }

  void _goUp() {
    final rootNorm = p.normalize(_activeRoot.path);
    final curNorm = p.normalize(_currentDir.path);
    if (curNorm == rootNorm) return;
    final parent = _currentDir.parent;
    if (parent.path == _currentDir.path) return;
    _navigateToDir(parent);
  }

  List<({String label, String path})> _breadcrumbs() {
    final rootNorm = p.normalize(_activeRoot.path);
    final curNorm = p.normalize(_currentDir.path);
    final out = <({String label, String path})>[
      (label: _activeRoot.label, path: rootNorm),
    ];
    if (curNorm == rootNorm) return out;
    if (p.isWithin(rootNorm, curNorm)) {
      final rel = p.relative(curNorm, from: rootNorm);
      var acc = rootNorm;
      for (final seg in p.split(rel)) {
        if (seg.isEmpty || seg == '.') continue;
        acc = p.join(acc, seg);
        out.add((label: seg, path: acc));
      }
    } else {
      out.add((label: curNorm, path: curNorm));
    }
    return out;
  }

  Future<void> _toggleBridge(bool enable) async {
    if (enable) {
      try {
        final url = await FileManagerService.bridgeServer.start(
          roots: _roots,
          port: _bridgePort.clamp(0, 65535),
          allowLan: _bridgeAllowLan,
          readOnly: _bridgeReadOnly,
          requireToken: _bridgeRequireToken,
        );
        if (!mounted) return;
        setState(() => _bridgeRunning = true);
        SmartDialog.showToast('外部访问桥已开启: $url');
      } catch (e) {
        SmartDialog.showToast('启动桥接服务失败: $e');
      }
    } else {
      await FileManagerService.bridgeServer.stop();
      if (!mounted) return;
      setState(() => _bridgeRunning = false);
      SmartDialog.showToast('外部访问桥已停止');
    }
  }

  Future<void> _saveBridgePref(String key, dynamic val) async {
    try {
      await GStorage.setting.put(key, val);
    } catch (_) {}
  }

  Future<void> _editBridgePortDialog() async {
    final ctr = TextEditingController(
      text: _bridgePort == 0 ? '' : _bridgePort.toString(),
    );
    final res = await showDesignDialog<int>(
      context: context,
      builder: (ctx) => DesignAlertDialog(
        titleIconRole: AppIconRole.tune,
        title: const Text('设置 HTTP / WebDAV 监听端口'),
        content: TextField(
          controller: ctr,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(
            labelText: '端口号 (0 或留空为系统自动分配)',
            hintText: '例如 8765',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () {
              final raw = ctr.text.trim();
              final parsed = raw.isEmpty ? 0 : (int.tryParse(raw) ?? -1);
              if (parsed < 0 || parsed > 65535) {
                SmartDialog.showToast('请输入 0–65535 之间的有效端口号');
                return;
              }
              Navigator.of(ctx).pop(parsed);
            },
            child: const Text('保存'),
          ),
        ],
      ),
    );
    ctr.dispose();
    if (res != null && mounted) {
      setState(() => _bridgePort = res);
      unawaited(_saveBridgePref(_kBridgePort, res));
    }
  }

  Future<void> _toggleSaf(bool val) async {
    await GStorage.setting.put(SettingBoxKey.enableDocProvider, val);
    if (Platform.isAndroid) {
      try {
        final engineId = PlatformDispatcher.instance.engineId;
        if (engineId != null) {
          AndroidHelper.updateDocProvider(engineId, val);
        }
      } catch (_) {}
    }
    if (!mounted) return;
    setState(() => _safEnabled = val);
    SmartDialog.showToast(
      val
          ? '已开启 Android SAF DocumentsProvider（外部文件管理器可直接挂载本应用目录）'
          : '已关闭 Android SAF DocumentsProvider',
    );
  }

  Future<void> _createItem({required bool isFolder}) async {
    var input = '';
    final name = await showDesignDialog<String>(
      context: context,
      builder: (ctx) => DesignAlertDialog(
        titleIconRole: AppIconRole.folder,
        title: Text(isFolder ? '新建文件夹' : '新建文本/代码文件'),
        content: TextFormField(
          initialValue: input,
          onChanged: (value) => input = value,
          autofocus: true,
          decoration: InputDecoration(
            hintText: isFolder ? '输入文件夹名称' : '如 notes.md 或 config.json',
            border: const OutlineInputBorder(),
          ),
          onFieldSubmitted: (v) => Navigator.of(ctx).pop(v),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(input),
            child: const Text('创建'),
          ),
        ],
      ),
    );
    if (name == null || name.trim().isEmpty) return;
    final clean = name.trim().replaceAll(RegExp(r'[\\/:*?"<>|]+'), '_');
    if (clean == '.' || clean == '..') return;
    final target = p.join(_currentDir.path, clean);
    try {
      if (isFolder) {
        await Directory(target).create(recursive: true);
      } else {
        await File(target).create(recursive: true);
      }
      _reloadDirectory();
    } catch (e) {
      SmartDialog.showToast('创建失败: $e');
    }
  }

  Future<void> _renameEntity(FileSystemEntity entity) async {
    final oldName = p.basename(entity.path);
    var input = oldName;
    final newName = await showDesignDialog<String>(
      context: context,
      builder: (ctx) => DesignAlertDialog(
        titleIconRole: AppIconRole.edit,
        title: const Text('重命名'),
        content: TextFormField(
          initialValue: input,
          onChanged: (value) => input = value,
          autofocus: true,
          decoration: const InputDecoration(border: OutlineInputBorder()),
          onFieldSubmitted: (v) => Navigator.of(ctx).pop(v),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(input),
            child: const Text('确定'),
          ),
        ],
      ),
    );
    if (newName == null ||
        newName.trim().isEmpty ||
        newName.trim() == oldName) {
      return;
    }
    final clean = newName.trim().replaceAll(RegExp(r'[\\/:*?"<>|]+'), '_');
    if (clean == '.' || clean == '..') return;
    final target = p.join(p.dirname(entity.path), clean);
    try {
      if (!p.equals(target, entity.path) &&
          await FileSystemEntity.type(target, followLinks: false) !=
              FileSystemEntityType.notFound) {
        SmartDialog.showToast('同名项目已存在');
        return;
      }
      await entity.rename(target);
      _reloadDirectory();
    } catch (e) {
      SmartDialog.showToast('重命名失败: $e');
    }
  }

  Future<void> _deleteEntities(List<String> paths) async {
    if (paths.isEmpty) return;
    final ok = await showDesignDialog<bool>(
      context: context,
      builder: (ctx) => DesignAlertDialog(
        titleIconRole: AppIconRole.delete,
        title: const Text('确认删除'),
        content: Text('确定永久删除所选的 ${paths.length} 个项目？此操作不可撤销。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(ctx).colorScheme.error,
              foregroundColor: Theme.of(ctx).colorScheme.onError,
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    final failures = <String>[];
    for (final pt in paths) {
      try {
        await FileManagerService.deleteEntity(pt);
      } on FileSystemException {
        failures.add(p.basename(pt));
      }
    }
    if (failures.isNotEmpty)
      SmartDialog.showToast('删除失败：${failures.join('、')}');
    _reloadDirectory();
  }

  Future<void> _pasteHere() async {
    final cb = _clipboard;
    if (cb == null || cb.isEmpty) return;
    final destDir = _currentDir;
    try {
      final cnt = await BackgroundTaskService.to
          .showSuspendableProgressDialog<int>(
        title: cb.mode == FileClipboardMode.cut ? '移动文件至此处' : '复制粘贴文件',
        subtitle: p.basename(destDir.path),
        kind: BackgroundTaskKind.fileOperation,
        initialDetail: '正在处理 ${cb.sourcePaths.length} 项...',
        returnRoute: '/fileManager',
        cancellable: false,
        onCompleted: (n) {
          if (!mounted) return;
          setState(() {
            if (cb.mode == FileClipboardMode.cut) _clipboard = null;
          });
          _reloadDirectory();
          SmartDialog.showToast('已完成 $n 项粘贴');
        },
        task: (_) => FileManagerService.pasteClipboard(cb, destDir),
      );
      if (cnt == null) return;
    } catch (e) {
      SmartDialog.showToast('粘贴失败: $e');
    }
  }

  Future<void> _compressPaths(List<String> paths) async {
    if (paths.isEmpty) return;
    final defaultName = paths.length == 1
        ? '${p.basenameWithoutExtension(paths.first)}.zip'
        : 'archive_${DateTime.now().millisecondsSinceEpoch}.zip';
    final dest = p.join(_currentDir.path, defaultName);
    try {
      final created = await BackgroundTaskService.to
          .showSuspendableProgressDialog<String>(
        title: '压缩为 ZIP',
        subtitle: defaultName,
        kind: BackgroundTaskKind.fileOperation,
        initialDetail: '正在打包 ${paths.length} 个项目...',
        returnRoute: '/fileManager',
        cancellable: false,
        onCompleted: (out) {
          if (mounted) _reloadDirectory();
          SmartDialog.showToast('已压缩为 ${p.basename(out)}');
        },
        task: (_) => FileManagerService.compressToZip(paths, dest),
      );
      if (created == null) return;
    } catch (e) {
      SmartDialog.showToast('压缩失败: $e');
    }
  }

  Future<void> _importLocalFiles() async {
    try {
      final files = await FilePicker.pickFiles(
        dialogTitle: '选择要导入的文件',
      );
      if (files.isEmpty) return;
      if (!_currentDir.existsSync()) {
        _currentDir.createSync(recursive: true);
      }
      int imported = 0;
      for (final pf in files) {
        final rawPath = pf.path;
        if (rawPath == null || rawPath.isEmpty) continue;
        final src = File(rawPath);
        if (!src.existsSync()) continue;
        final baseName = p.basenameWithoutExtension(pf.name);
        final ext = p.extension(pf.name);
        var targetPath = p.join(_currentDir.path, pf.name);
        int dup = 1;
        while (FileSystemEntity.typeSync(targetPath) !=
            FileSystemEntityType.notFound) {
          targetPath = p.join(_currentDir.path, '$baseName ($dup)$ext');
          dup++;
        }
        await src.copy(targetPath);
        imported++;
      }
      if (imported > 0) {
        _reloadDirectory();
        SmartDialog.showToast('已导入 $imported 个文件到当前目录');
      }
    } catch (e) {
      SmartDialog.showToast('导入文件失败: $e');
    }
  }

  String? _buildBridgeRawUrl(File file) {
    final bridge = FileManagerService.bridgeServer;
    if (!bridge.isRunning) return null;
    for (final r in _roots) {
      final normRoot = p.normalize(p.absolute(r.path));
      final normFile = p.normalize(p.absolute(file.path));
      if (p.isWithin(normRoot, normFile)) {
        final rel = p
            .relative(normFile, from: normRoot)
            .replaceAll('\\', '/');
        final base = Uri.parse(bridge.httpUrl);
        final params = <String, String>{
          'root': r.id,
          'path': rel,
          if (bridge.authToken != null && bridge.authToken!.isNotEmpty)
            'token': bridge.authToken!,
        };
        return base.replace(path: '/raw', queryParameters: params).toString();
      }
    }
    return null;
  }

  Future<void> _quickExtractZip(File zipFile) async {
    final folderName = p.basenameWithoutExtension(zipFile.path);
    final destDir = Directory(p.join(p.dirname(zipFile.path), folderName));
    try {
      final count = await BackgroundTaskService.to
          .showSuspendableProgressDialog<int>(
        title: '解压 ZIP · $folderName',
        subtitle: p.basename(zipFile.path),
        kind: BackgroundTaskKind.fileOperation,
        initialDetail: '正在解压缩文件...',
        returnRoute: '/fileManager',
        cancellable: false,
        onCompleted: (n) {
          if (mounted) _reloadDirectory();
          SmartDialog.showToast('已解压 $n 个文件到 $folderName/');
        },
        task: (_) => FileManagerService.extractZipAsync(zipFile, destDir),
      );
      if (count == null) return;
    } catch (e) {
      SmartDialog.showToast('解压失败: $e');
    }
  }

  void _selectAllEntries() {
    setState(() {
      _selectedPaths
        ..clear()
        ..addAll(_entries.map((e) => e.path));
    });
  }

  void _invertSelectionEntries() {
    setState(() {
      final all = _entries.map((e) => e.path).toSet();
      final next = all.difference(_selectedPaths);
      _selectedPaths
        ..clear()
        ..addAll(next);
    });
  }

  Future<void> _openEntity(FileSystemEntity entity) async {
    if (entity is Directory) {
      _navigateToDir(entity);
      return;
    }
    if (entity is! File) return;
    final ext = p.extension(entity.path).toLowerCase();
    if (ext == '.zip') {
      await _openZipDialog(entity);
      return;
    }
    if (const {
      '.png',
      '.jpg',
      '.jpeg',
      '.webp',
      '.gif',
      '.bmp',
    }.contains(ext)) {
      await showDesignDialog<void>(
        context: context,
        builder: (ctx) {
          final tokens = AppDesign.of(ctx);
          return Dialog(
            backgroundColor: tokens.isMaterial ? null : tokens.cardColor,
            surfaceTintColor: Colors.transparent,
            shape: tokens.cardShape(
              radius: tokens.isMaterial ? 24.0 : tokens.cardRadius,
            ),
            clipBehavior: Clip.antiAlias,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                AppBar(
                  automaticallyImplyLeading: false,
                  title: Text(p.basename(entity.path)),
                  actions: [
                    IconButton(
                      tooltip: '外部应用打开',
                      onPressed: () =>
                          FileManagerService.openWithExternalApp(entity.path),
                      icon: const DesignThemeIcon(role: AppIconRole.openExternal),
                    ),
                    IconButton(
                      onPressed: () => Navigator.of(ctx).pop(),
                      icon: const DesignThemeIcon(role: AppIconRole.close),
                    ),
                  ],
                ),
                Flexible(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: math.min(
                        720.0,
                        math.max(240.0, MediaQuery.sizeOf(ctx).width - 40),
                      ),
                      maxHeight: math.min(
                        540.0,
                        math.max(180.0, MediaQuery.sizeOf(ctx).height * 0.72),
                      ),
                    ),
                    child: InteractiveViewer(
                      child: Image.file(
                        entity,
                        fit: BoxFit.contain,
                        errorBuilder: (_, _, _) => const Text('无法预览此图片'),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      );
      return;
    }
    if (const {
      '.txt',
      '.md',
      '.markdown',
      '.json',
      '.yaml',
      '.yml',
      '.xml',
      '.csv',
      '.log',
      '.dart',
      '.py',
      '.js',
      '.ts',
      '.html',
      '.css',
      '.ini',
      '.conf',
    }.contains(ext)) {
      String text = '';
      try {
        if (await entity.length() > 2 * 1024 * 1024) {
          SmartDialog.showToast('文本超过 2 MB，请使用外部程序打开');
          return;
        }
        text = await entity.readAsString();
      } catch (e) {
        SmartDialog.showToast('读取文件失败: $e');
        return;
      }
      if (!mounted) return;
      final isMarkdown = ext == '.md' || ext == '.markdown';
      var previewMode = isMarkdown;
      await showDesignDialog<void>(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, setD) {
            final sz = MediaQuery.sizeOf(ctx);
            final maxW = math.min(680.0, math.max(240.0, sz.width - 48));
            final maxH = math.min(440.0, math.max(180.0, sz.height * 0.56));
            return DesignAlertDialog(
              maxWidth: maxW + 48,
              title: Text(
                p.basename(entity.path),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              content: SizedBox(
                width: maxW,
                height: maxH,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (isMarkdown) ...[
                      Align(
                        alignment: Alignment.centerLeft,
                        child: DesignSegmented<bool>(
                          compact: true,
                          expand: false,
                          value: previewMode,
                          onChanged: (v) => setD(() => previewMode = v),
                          options: const [
                            DesignSegmentedOption(value: true, label: '预览'),
                            DesignSegmentedOption(value: false, label: '编辑'),
                          ],
                        ),
                      ),
                      const SizedBox(height: 8),
                    ],
                    Expanded(
                      child: AnimatedSwitcher(
                        duration: AppMotion.shortDuration,
                        child: previewMode
                            ? SingleChildScrollView(
                                key: const ValueKey('md_preview'),
                                padding: const EdgeInsets.all(6),
                                child: AgentMarkdownView(
                                  data: text.isEmpty ? '_空白 Markdown 文档_' : text,
                                ),
                              )
                            : TextFormField(
                                key: const ValueKey('md_edit'),
                                initialValue: text,
                                onChanged: (value) => text = value,
                                maxLines: null,
                                expands: true,
                                style: const TextStyle(
                                  fontFamily: 'monospace',
                                  fontSize: 12.5,
                                ),
                                decoration: const InputDecoration(
                                  border: OutlineInputBorder(),
                                  contentPadding: EdgeInsets.all(10),
                                ),
                              ),
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Utils.copyText(text),
                  child: const Text('复制全部'),
                ),
                TextButton(
                  onPressed: () =>
                      FileManagerService.openWithExternalApp(entity.path),
                  child: const Text('外部程序打开'),
                ),
                TextButton(
                  onPressed: () => Navigator.of(ctx).pop(),
                  child: const Text('关闭'),
                ),
                FilledButton(
                  onPressed: () async {
                    try {
                      await entity.writeAsString(text);
                    } on FileSystemException catch (e) {
                      SmartDialog.showToast('保存失败: $e');
                      return;
                    }
                    if (ctx.mounted) Navigator.of(ctx).pop();
                    _reloadDirectory();
                    SmartDialog.showToast('已保存修改');
                  },
                  child: const Text('保存修改'),
                ),
              ],
            );
          },
        ),
      );
      return;
    }
    final res = await FileManagerService.openWithExternalApp(entity.path);
    SmartDialog.showToast(res.message);
  }

  Future<void> _openZipDialog(File zipFile) async {
    final List<({String name, int size, bool isFile})> entries;
    try {
      entries = await FileManagerService.zipEntriesAsync(zipFile);
    } catch (e) {
      SmartDialog.showToast('无法读取 ZIP: $e');
      return;
    }
    if (!mounted) return;
    await showDesignDialog<void>(
      context: context,
      builder: (ctx) {
        final sz = MediaQuery.sizeOf(ctx);
        final maxW = math.min(480.0, math.max(240.0, sz.width - 48));
        final maxH = math.min(360.0, math.max(180.0, sz.height * 0.52));
        return DesignAlertDialog(
          titleIconRole: AppIconRole.folder,
          maxWidth: maxW + 48,
          title: Text(
            'ZIP 压缩包 · ${p.basename(zipFile.path)}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          content: SizedBox(
            width: maxW,
            height: maxH,
            child: ListView.builder(
            itemCount: entries.length,
            itemBuilder: (_, i) {
              final e = entries[i];
              return ListTile(
                dense: true,
                leading: DesignThemeIcon.adapt(
                  Icon(
                    e.isFile
                        ? Icons.insert_drive_file_outlined
                        : Icons.folder_outlined,
                    size: 18,
                  ),
                ),
                title: Text(
                  e.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                trailing: Text(
                  e.isFile ? FileManagerService.formatBytes(e.size) : '目录',
                  style: const TextStyle(fontSize: 11),
                ),
              );
            },
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('关闭'),
          ),
          FilledButton.icon(
            onPressed: () async {
              final outSub = FileManagerService.uniqueTargetPath(
                p.join(
                  _currentDir.path,
                  p.basenameWithoutExtension(zipFile.path),
                ),
                isDirectory: true,
              );
              Navigator.of(ctx).pop();
              try {
                final extracted = await BackgroundTaskService.to
                    .showSuspendableProgressDialog<int>(
                  title: '解压到 ${p.basename(outSub)}',
                  subtitle: p.basename(zipFile.path),
                  kind: BackgroundTaskKind.fileOperation,
                  initialDetail: '正在解压缩文件...',
                  returnRoute: '/fileManager',
                  cancellable: false,
                  onCompleted: (n) {
                    if (mounted) _reloadDirectory();
                    SmartDialog.showToast(
                      '已解压 $n 个文件到 ${p.basename(outSub)}/',
                    );
                  },
                  task: (_) => FileManagerService.extractZipAsync(
                    zipFile,
                    Directory(outSub),
                  ),
                );
                if (extracted == null) return;
              } catch (e) {
                SmartDialog.showToast('解压失败: $e');
              }
            },
            icon: DesignThemeIcon.adapt(
              const Icon(Icons.unarchive_outlined, size: 18),
            ),
            label: const Text('解压到同名目录'),
          ),
        ],
      );
      },
    );
  }

  Future<void> _showPropertiesDialog(FileSystemEntity entity) async {
    final isDir = entity is Directory;
    final FileStat stat;
    final FileDirectoryStats? dirStats;
    try {
      stat = await entity.stat();
      if (stat.type == FileSystemEntityType.notFound)
        throw FileSystemException('项目不存在', entity.path);
      dirStats = isDir
          ? await FileManagerService.directoryStatsAsync(entity)
          : null;
    } on FileSystemException catch (e) {
      SmartDialog.showToast('无法读取属性: $e');
      return;
    }
    if (!mounted) return;
    FileChecksums? checksums;
    bool computing = false;

    await showDesignDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => DesignAlertDialog(
          titleIconRole: AppIconRole.about,
          title: Text('属性与校验 · ${p.basename(entity.path)}'),
          content: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _propRow('完整路径', entity.path),
                  _propRow(
                    '类型',
                    isDir ? '文件夹' : p.extension(entity.path).toUpperCase(),
                  ),
                  _propRow(
                    '修改时间',
                    DateFormat('yyyy-MM-dd HH:mm:ss').format(stat.modified),
                  ),
                  if (dirStats != null) ...[
                    _propRow(
                      '递归统计',
                      '${dirStats.fileCount} 文件, ${dirStats.folderCount} 文件夹 · ${FileManagerService.formatBytes(dirStats.totalBytes)}',
                    ),
                  ] else ...[
                    _propRow(
                      '文件大小',
                      '${FileManagerService.formatBytes(stat.size)} (${stat.size} B)',
                    ),
                    const Divider(height: 18),
                    if (entity is File && checksums == null)
                      FilledButton.tonalIcon(
                        onPressed: computing
                            ? null
                            : () async {
                                setD(() => computing = true);
                                try {
                                  final handle = BackgroundTaskService.to
                                      .startTrackedTask<FileChecksums>(
                                    title: '校验文件 · ${p.basename(entity.path)}',
                                    kind: BackgroundTaskKind.fileOperation,
                                    initialDetail: '正在计算 CRC32 / MD5 / SHA...',
                                    returnRoute: '/fileManager',
                                    cancellable: false,
                                    task: (_) => FileManagerService.computeChecksums(
                                      entity,
                                    ),
                                  );
                                  final result = await handle.future;
                                  if (ctx.mounted && result != null) {
                                    setD(() => checksums = result);
                                  }
                                } on FileSystemException catch (e) {
                                  SmartDialog.showToast('校验失败: $e');
                                } finally {
                                  if (ctx.mounted)
                                    setD(() => computing = false);
                                }
                              },
                        icon: computing
                            ? const SizedBox(
                                width: 14,
                                height: 14,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : DesignThemeIcon.adapt(
                                const Icon(Icons.fingerprint_rounded, size: 18),
                              ),
                        label: Text(
                          computing ? '计算中...' : '计算 CRC32 / MD5 / SHA 校验值',
                        ),
                      )
                    else if (checksums != null) ...[
                      _propRow('CRC32', checksums!.crc32Hex),
                      _propRow('MD5', checksums!.md5Hex),
                      _propRow('SHA-1', checksums!.sha1Hex),
                      _propRow('SHA-256', checksums!.sha256Hex),
                    ],
                  ],
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () {
                Utils.copyText(entity.path);
              },
              child: const Text('复制路径'),
            ),
            TextButton(
              onPressed: () =>
                  FileManagerService.openWithExternalApp(entity.path),
              child: const Text('外部打开'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('关闭'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _propRow(String k, String v) => Builder(
    builder: (context) => Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            k,
            style: TextStyle(
              fontSize: 11,
              color: Theme.of(context).colorScheme.outline,
            ),
          ),
          const SizedBox(height: 2),
          SelectableText(
            v,
            style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
          ),
        ],
      ),
    ),
  );

  Widget _buildSidebar(ThemeData theme, ColorScheme cs) {
    final bridge = FileManagerService.bridgeServer;
    final tokens = AppDesign.of(context);
    return SingleChildScrollView(
      padding: const EdgeInsets.all(10),
      child: DesignSlidingNavContainer(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 2, 8, 6),
          child: Text(
            '质感文件 · 存储根目录',
            style: theme.textTheme.labelMedium?.copyWith(
              color: tokens.isMiuix
                  ? cs.onSurfaceVariant
                  : (tokens.isFluent ? cs.onSurface : cs.primary),
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        for (final r in _roots)
          Padding(
            padding: const EdgeInsets.only(bottom: 3),
            child: DesignAnimatedNavTile(
              dense: true,
              selected:
                  (r.id == _activeRoot.id &&
                      p.isWithin(_activeRoot.path, _currentDir.path)) ||
                  p.normalize(_currentDir.path) == p.normalize(r.path),
              icon: r.id == 'agent_workspace'
                  ? Icons.smart_toy_outlined
                  : r.id == 'mall_attachments'
                  ? Icons.shopping_bag_outlined
                  : r.id == 'downloads'
                  ? Icons.download_outlined
                  : Icons.folder_special_outlined,
              title: r.label,
              onTap: () => _switchRoot(r),
            ),
          ),
        if (_bookmarks.isNotEmpty) ...[
          Divider(height: 18, color: tokens.hairlineColor),
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 0, 8, 4),
            child: Text(
              '收藏目录书签',
              style: theme.textTheme.labelMedium?.copyWith(
                color: cs.outline,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          for (final bm in _bookmarks)
            Padding(
              padding: const EdgeInsets.only(bottom: 2),
              child: DesignAnimatedNavTile(
                dense: true,
                selected: p.normalize(_currentDir.path) == p.normalize(bm),
                icon: Icons.bookmark_outline_rounded,
                title: p.basename(bm),
                trailing: IconButton(
                  iconSize: 15,
                  visualDensity: VisualDensity.compact,
                  onPressed: () async {
                    await FileManagerService.toggleBookmark(bm);
                    setState(
                      () => _bookmarks = FileManagerService.getSavedBookmarks(),
                    );
                  },
                  icon: const DesignThemeIcon(role: AppIconRole.close),
                ),
                onTap: () => _navigateToDir(Directory(bm)),
              ),
            ),
        ],
        Divider(height: 20, color: tokens.hairlineColor),
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 0, 8, 6),
          child: Text(
            '外部应用直接访问',
            style: theme.textTheme.labelMedium?.copyWith(
              color: tokens.isMiuix
                  ? cs.onSurfaceVariant
                  : (tokens.isFluent ? cs.onSurface : cs.primary),
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        Card(
          elevation: 0,
          margin: EdgeInsets.zero,
          color: tokens.cardColor,
          shape: tokens.cardShape(),
          clipBehavior: Clip.antiAlias,
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                DesignSwitchListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: const Text(
                    'HTTP / WebDAV 服务',
                    style: TextStyle(fontSize: 12.5),
                  ),
                  subtitle: Text(
                    _bridgeRunning
                        ? '运行中 · 端口 ${bridge.port}'
                        : '开启后可外部浏览器/资源管理器挂载',
                    style: const TextStyle(fontSize: 11),
                  ),
                  value: _bridgeRunning,
                  onChanged: _toggleBridge,
                ),
                DesignSwitchListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: const Text('允许局域网访问', style: TextStyle(fontSize: 12)),
                  value: _bridgeAllowLan,
                  onChanged: _bridgeRunning
                      ? null
                      : (v) {
                          setState(() => _bridgeAllowLan = v);
                          unawaited(_saveBridgePref(_kBridgeAllowLan, v));
                        },
                ),
                DesignSwitchListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: const Text('只读保护模式', style: TextStyle(fontSize: 12)),
                  value: _bridgeReadOnly,
                  onChanged: _bridgeRunning
                      ? null
                      : (v) {
                          setState(() => _bridgeReadOnly = v);
                          unawaited(_saveBridgePref(_kBridgeReadOnly, v));
                        },
                ),
                DesignSwitchListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Token 访问鉴权', style: TextStyle(fontSize: 12)),
                  value: _bridgeRequireToken,
                  onChanged: _bridgeRunning
                      ? null
                      : (v) {
                          setState(() => _bridgeRequireToken = v);
                          unawaited(_saveBridgePref(_kBridgeRequireToken, v));
                        },
                ),
                InkWell(
                  borderRadius: BorderRadius.circular(tokens.controlRadius),
                  onTap: _bridgeRunning ? null : _editBridgePortDialog,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            '监听端口',
                            style: TextStyle(
                              fontSize: 12,
                              color: _bridgeRunning
                                  ? cs.outline
                                  : cs.onSurface,
                            ),
                          ),
                        ),
                        Text(
                          _bridgePort == 0 ? '随机端口' : ':$_bridgePort',
                          style: TextStyle(
                            fontFamily: 'monospace',
                            fontSize: 11.5,
                            color: _bridgeRunning
                                ? cs.outline
                                : cs.primary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                if (_bridgeRunning) ...[
                  const SizedBox(height: 6),
                  SelectableText(
                    '本机 Web: ${bridge.httpUrl}\n本机 DAV: ${bridge.webDavUrl}'
                    '${bridge.lanWebDavUrls.isNotEmpty ? '\n局域网 DAV: ${bridge.lanWebDavUrls.join(', ')}' : ''}'
                    '${bridge.authToken != null ? '\nToken (WebDAV 用户名任意，密码填 Token): ${bridge.authToken}' : ''}',
                    style: const TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 10.5,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                        ),
                        onPressed: () => Utils.copyText(bridge.webDavUrl),
                        icon: const DesignThemeIcon(
                          role: AppIconRole.copy,
                          size: 14,
                        ),
                        label: const Text(
                          '复制 WebDAV',
                          style: TextStyle(fontSize: 11),
                        ),
                      ),
                      FilledButton.tonalIcon(
                        style: FilledButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                        ),
                        onPressed: () {
                          launchUrl(
                            Uri.parse(bridge.httpUrl),
                            mode: LaunchMode.externalApplication,
                          );
                        },
                        icon: DesignThemeIcon.adapt(
                          const Icon(
                            Icons.open_in_browser_rounded,
                            size: 14,
                          ),
                        ),
                        label: const Text(
                          '浏览器打开',
                          style: TextStyle(fontSize: 11),
                        ),
                      ),
                    ],
                  ),
                ],
                if (Platform.isAndroid) ...[
                  const Divider(height: 14),
                  DesignSwitchListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: const Text(
                      'Android SAF 共享暴露',
                      style: TextStyle(fontSize: 12),
                    ),
                    subtitle: const Text(
                      '供 MT管理器 / 系统文件直接访问本应用数据',
                      style: TextStyle(fontSize: 10.5),
                    ),
                    value: _safEnabled,
                    onChanged: _toggleSaf,
                  ),
                ],
                const SizedBox(height: 4),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.tonalIcon(
                    onPressed: () => FileManagerService.openWithExternalApp(
                      _currentDir.path,
                      revealFolderOnly: Platform.isWindows,
                    ),
                    icon: const DesignThemeIcon(
                      role: AppIconRole.folder,
                      size: 16,
                    ),
                    label: const Text(
                      '用系统外部管理器打开当前目录',
                      style: TextStyle(fontSize: 11.5),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        ],
      ),
    ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final crumbs = _breadcrumbs();
    final isBookmarked = _bookmarks.contains(_currentDir.path);
    final multiSelect = _selectedPaths.isNotEmpty;

    Future<void> toggleBookmark() async {
      await FileManagerService.toggleBookmark(_currentDir.path);
      if (mounted)
        setState(() => _bookmarks = FileManagerService.getSavedBookmarks());
    }

    Widget buildBody({required bool showRootPicker}) => LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth < 480;
        final menuRefresh = showRootPicker && constraints.maxWidth < 300;
        return Column(
          children: [
            // Top Toolbar + Search
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: cs.surfaceContainerLow,
                border: Border(bottom: BorderSide(color: cs.outlineVariant)),
              ),
              child: Row(
                children: [
                  if (multiSelect) ...[
                    Flexible(
                      child: Text(
                        '已选 ${_selectedPaths.length} 项',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelLarge?.copyWith(
                          color: cs.primary,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    if (compact)
                      PopupMenuButton<String>(
                        tooltip: '所选文件操作',
                        onSelected: (action) {
                          switch (action) {
                            case 'select_all':
                              _selectAllEntries();
                            case 'invert':
                              _invertSelectionEntries();
                            case 'copy':
                              _queueSelection(FileClipboardMode.copy);
                            case 'cut':
                              _queueSelection(FileClipboardMode.cut);
                            case 'zip':
                              unawaited(
                                _compressPaths(_selectedPaths.toList()),
                              );
                            case 'delete':
                              unawaited(
                                _deleteEntities(_selectedPaths.toList()),
                              );
                          }
                        },
                        itemBuilder: (_) => const [
                          PopupMenuItem(value: 'select_all', child: Text('全选当前目录')),
                          PopupMenuItem(value: 'invert', child: Text('反选')),
                          PopupMenuDivider(),
                          PopupMenuItem(value: 'copy', child: Text('复制')),
                          PopupMenuItem(value: 'cut', child: Text('剪切/移动')),
                          PopupMenuItem(value: 'zip', child: Text('压缩为 ZIP')),
                          PopupMenuItem(value: 'delete', child: Text('删除所选')),
                        ],
                      )
                    else ...[
                      IconButton(
                        tooltip: '全选',
                        onPressed: _selectAllEntries,
                        icon: DesignThemeIcon.adapt(
                          const Icon(Icons.select_all_rounded, size: 19),
                        ),
                      ),
                      IconButton(
                        tooltip: '反选',
                        onPressed: _invertSelectionEntries,
                        icon: DesignThemeIcon.adapt(
                          const Icon(Icons.flip_rounded, size: 19),
                        ),
                      ),
                      IconButton(
                        tooltip: '复制',
                        onPressed: () =>
                            _queueSelection(FileClipboardMode.copy),
                        icon: const DesignThemeIcon(
                          role: AppIconRole.copy,
                          size: 19,
                        ),
                      ),
                      IconButton(
                        tooltip: '剪切/移动',
                        onPressed: () => _queueSelection(FileClipboardMode.cut),
                        icon: DesignThemeIcon.adapt(
                          const Icon(Icons.content_cut_rounded, size: 19),
                        ),
                      ),
                      IconButton(
                        tooltip: '压缩为 ZIP',
                        onPressed: () =>
                            _compressPaths(_selectedPaths.toList()),
                        icon: DesignThemeIcon.adapt(
                          const Icon(Icons.archive_outlined, size: 19),
                        ),
                      ),
                      IconButton(
                        tooltip: '删除所选',
                        onPressed: () =>
                            _deleteEntities(_selectedPaths.toList()),
                        icon: DesignThemeIcon(
                          role: AppIconRole.delete,
                          size: 19,
                          color: cs.error,
                        ),
                      ),
                      const Spacer(),
                    ],
                    if (!compact)
                      TextButton(
                        onPressed: () => setState(() => _selectedPaths.clear()),
                        child: const Text('取消选择'),
                      )
                    else
                      IconButton(
                        tooltip: '取消选择',
                        icon: const DesignThemeIcon(role: AppIconRole.close),
                        onPressed: () => setState(() => _selectedPaths.clear()),
                      ),
                  ] else ...[
                    if (_searchVisible)
                      Expanded(
                        child: SizedBox(
                          height: 36,
                          child: TextField(
                            controller: _searchCtr,
                            autofocus: true,
                            decoration: InputDecoration(
                              hintText: '递归搜索当前目录及子目录...',
                              isDense: true,
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 8,
                              ),
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(18),
                              ),
                              suffixIcon: IconButton(
                                iconSize: 16,
                                onPressed: () {
                                  setState(() {
                                    _searchVisible = false;
                                    _searchQuery = '';
                                    _searchCtr.clear();
                                  });
                                  _reloadDirectory();
                                },
                                icon: const DesignThemeIcon(
                                  role: AppIconRole.close,
                                ),
                              ),
                            ),
                            onChanged: (v) {
                              _searchQuery = v;
                              _reloadDirectory(debounce: v.trim().isNotEmpty);
                            },
                          ),
                        ),
                      )
                    else ...[
                      if (showRootPicker) ...[
                        PopupMenuButton<FileBridgeRoot>(
                          tooltip: '切换根目录',
                          icon: const DesignThemeIcon(
                            role: AppIconRole.folder,
                            size: 19,
                          ),
                          onSelected: _switchRoot,
                          itemBuilder: (_) => [
                            for (final root in _roots)
                              CheckedPopupMenuItem(
                                value: root,
                                checked: root.id == _activeRoot.id,
                                child: Text(root.label),
                              ),
                          ],
                        ),
                        IconButton(
                          tooltip: '外部共享桥与书签面板',
                          onPressed: () {
                            showDesignBottomSheet<void>(
                              context: context,
                              isScrollControlled: true,
                              useSafeArea: true,
                              builder: (sheetCtx) => StatefulBuilder(
                                builder: (_, setSheetState) {
                                  return DraggableScrollableSheet(
                                    expand: false,
                                    initialChildSize: 0.72,
                                    maxChildSize: 0.92,
                                    builder: (_, _) => SafeArea(
                                      child: ValueListenableBuilder<bool>(
                                        valueListenable: FileManagerService
                                            .bridgeServer
                                            .runningNotifier,
                                        builder: (_, _, _) => _buildSidebar(theme, cs),
                                      ),
                                    ),
                                  );
                                },
                              ),
                            );
                          },
                          icon: DesignThemeIcon.adapt(
                            Icon(
                              _bridgeRunning
                                  ? Icons.wifi_tethering
                                  : Icons.hub_outlined,
                              size: 19,
                              color: _bridgeRunning ? cs.primary : null,
                            ),
                            selected: _bridgeRunning,
                          ),
                        ),
                      ],
                      if (!showRootPicker ||
                          !p.equals(_currentDir.path, _activeRoot.path))
                        IconButton(
                          tooltip: '返回上级目录',
                          onPressed: _goUp,
                          icon: DesignThemeIcon.adapt(
                            const Icon(
                              Icons.arrow_upward_rounded,
                              size: 19,
                            ),
                          ),
                        ),
                      Expanded(
                        child: SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(
                            children: [
                              for (int i = 0; i < crumbs.length; i++) ...[
                                if (i > 0)
                                  DesignThemeIcon(
                                    role: AppIconRole.chevronRight,
                                    size: 16,
                                    color: cs.outline,
                                  ),
                                InkWell(
                                  borderRadius: BorderRadius.circular(8),
                                  onTap: () =>
                                      _navigateToDir(Directory(crumbs[i].path)),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 6,
                                      vertical: 4,
                                    ),
                                    child: Text(
                                      crumbs[i].label,
                                      style: theme.textTheme.labelLarge
                                          ?.copyWith(
                                            fontWeight: i == crumbs.length - 1
                                                ? FontWeight.w700
                                                : FontWeight.w500,
                                            color: i == crumbs.length - 1
                                                ? cs.primary
                                                : cs.onSurface,
                                          ),
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: '递归搜索文件',
                        onPressed: () => setState(() => _searchVisible = true),
                        icon: const DesignThemeIcon(
                          role: AppIconRole.search,
                          size: 19,
                        ),
                      ),
                    ],
                    if (!compact)
                      IconButton(
                        tooltip: isBookmarked ? '取消收藏目录' : '收藏目录书签',
                        onPressed: toggleBookmark,
                        icon: DesignThemeIcon.adapt(
                          Icon(
                            isBookmarked
                                ? Icons.bookmark_rounded
                                : Icons.bookmark_border_rounded,
                            size: 19,
                            color: isBookmarked ? cs.primary : null,
                          ),
                        ),
                      ),
                    if (!compact)
                      IconButton(
                        tooltip: _gridView ? '切换列表视图' : '切换网格视图',
                        onPressed: () => setState(() => _gridView = !_gridView),
                        icon: DesignThemeIcon.adapt(
                          Icon(
                            _gridView
                                ? Icons.view_list_rounded
                                : Icons.grid_view_rounded,
                            size: 19,
                          ),
                        ),
                      ),
                    PopupMenuButton<String>(
                      tooltip: '排序与选项',
                      icon: DesignThemeIcon.adapt(
                        const Icon(Icons.sort_rounded, size: 19),
                      ),
                      onSelected: (v) {
                        if (v == 'bookmark') {
                          toggleBookmark();
                          return;
                        }
                        if (v == 'view') {
                          setState(() => _gridView = !_gridView);
                          return;
                        }
                        if (v.startsWith('sort_')) {
                          final name = v.substring(5);
                          _sortField = FileSortField.values.firstWhere(
                            (e) => e.name == name,
                          );
                        } else if (v == 'toggle_asc') {
                          _sortAsc = !_sortAsc;
                        } else if (v == 'toggle_folders') {
                          _foldersFirst = !_foldersFirst;
                        } else if (v == 'toggle_hidden') {
                          _showHidden = !_showHidden;
                        } else if (v == 'new_dir') {
                          unawaited(_createItem(isFolder: true));
                          return;
                        } else if (v == 'new_file') {
                          unawaited(_createItem(isFolder: false));
                          return;
                        } else if (v == 'import_files') {
                          unawaited(_importLocalFiles());
                          return;
                        }
                        _reloadDirectory();
                      },
                      itemBuilder: (_) => [
                        if (menuRefresh)
                          const PopupMenuItem(
                            value: 'refresh',
                            child: Text('刷新目录'),
                          ),
                        if (compact) ...[
                          PopupMenuItem(
                            value: 'bookmark',
                            child: Text(isBookmarked ? '取消收藏目录' : '收藏目录书签'),
                          ),
                          PopupMenuItem(
                            value: 'view',
                            child: Text(_gridView ? '切换列表视图' : '切换网格视图'),
                          ),
                        ],
                        for (final sf in FileSortField.values)
                          CheckedPopupMenuItem(
                            value: 'sort_${sf.name}',
                            checked: _sortField == sf,
                            child: Text('按${sf.label}排序'),
                          ),
                        const PopupMenuDivider(),
                        CheckedPopupMenuItem(
                          value: 'toggle_asc',
                          checked: _sortAsc,
                          child: const Text('升序排列'),
                        ),
                        CheckedPopupMenuItem(
                          value: 'toggle_folders',
                          checked: _foldersFirst,
                          child: const Text('文件夹优先置顶'),
                        ),
                        CheckedPopupMenuItem(
                          value: 'toggle_hidden',
                          checked: _showHidden,
                          child: const Text('显示隐藏文件 (.)'),
                        ),
                        const PopupMenuDivider(),
                        const PopupMenuItem(
                          value: 'new_dir',
                          child: Text('新建文件夹'),
                        ),
                        const PopupMenuItem(
                          value: 'new_file',
                          child: Text('新建文件'),
                        ),
                        const PopupMenuItem(
                          value: 'import_files',
                          child: Text('导入本地文件'),
                        ),
                      ],
                    ),
                    if (!menuRefresh)
                      IconButton(
                        tooltip: '刷新目录',
                        onPressed: _reloadDirectory,
                        icon: const DesignThemeIcon(
                          role: AppIconRole.refresh,
                          size: 19,
                        ),
                      ),
                  ],
                ],
              ),
            ),
            if (!_loading && _loadError == null)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 5,
                ),
                color: cs.surfaceContainerLowest,
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        '$_cachedFolderCount 个目录 · $_cachedFileCount 个文件 · 共 ${FileManagerService.formatBytes(_cachedTotalBytes)}'
                        '${_searchQuery.isNotEmpty ? '（搜索过滤）' : ''}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                    ),
                    if (_bridgeRunning)
                      Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: cs.primaryContainer,
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              'HTTP/DAV :${FileManagerService.bridgeServer.port}',
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: cs.onPrimaryContainer,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                  ],
                ),
              ),
            Expanded(
              child: MotionSwitcher(
                duration: AppMotion.shortDuration,
                slideOffset: const Offset(0.0, 0.03),
                child: _loading
                    ? const Center(
                        key: ValueKey('fm_loading'),
                        child: CircularProgressIndicator(),
                      )
                    : _loadError != null
                    ? Center(
                        key: const ValueKey('fm_error'),
                        child: SingleChildScrollView(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Text('无法读取目录'),
                              Text(_loadError!, textAlign: TextAlign.center),
                              TextButton(
                                onPressed: _reloadDirectory,
                                child: const Text('重试'),
                              ),
                              if (p.equals(_currentDir.path, _activeRoot.path))
                                TextButton(
                                  onPressed: () async {
                                    try {
                                      await _currentDir.create(recursive: true);
                                      await _reloadDirectory();
                                    } on FileSystemException catch (e) {
                                      SmartDialog.showToast('创建目录失败: $e');
                                    }
                                  },
                                  child: const Text('创建根目录'),
                                ),
                            ],
                          ),
                        ),
                      )
                    : _entries.isEmpty
                    ? Center(
                        key: ValueKey('fm_empty_${_currentDir.path}'),
                        child: SingleChildScrollView(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              DesignThemeIcon(
                                role: AppIconRole.folder,
                                size: 48,
                                color: cs.outline,
                              ),
                              const SizedBox(height: 8),
                              Text(
                                _searchQuery.isNotEmpty ? '未搜索到匹配文件' : '当前目录为空',
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  color: cs.onSurfaceVariant,
                                ),
                              ),
                              const SizedBox(height: 12),
                              Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                alignment: WrapAlignment.center,
                                children: [
                                  OutlinedButton.icon(
                                    onPressed: () =>
                                        _createItem(isFolder: true),
                                    icon: DesignThemeIcon.adapt(
                                      const Icon(
                                        Icons.create_new_folder_outlined,
                                        size: 16,
                                      ),
                                    ),
                                    label: const Text('新建文件夹'),
                                  ),
                                  FilledButton.tonalIcon(
                                    onPressed: () =>
                                        _createItem(isFolder: false),
                                    icon: DesignThemeIcon.adapt(
                                      const Icon(
                                        Icons.note_add_outlined,
                                        size: 16,
                                      ),
                                    ),
                                    label: const Text('新建文件'),
                                  ),
                                  OutlinedButton.icon(
                                    onPressed: _importLocalFiles,
                                    icon: DesignThemeIcon.adapt(
                                      const Icon(
                                        Icons.upload_file_outlined,
                                        size: 16,
                                      ),
                                    ),
                                    label: const Text('导入本地文件'),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      )
                    : _gridView
                    ? LayoutBuilder(
                        key: ValueKey('fm_grid_${_currentDir.path}'),
                        builder: (_, box) {
                          final cols = (box.maxWidth / 150).floor().clamp(1, 6);
                          return GridView.builder(
                            cacheExtent: 400,
                            padding: EdgeInsets.fromLTRB(
                              12,
                              12,
                              12,
                              MediaQuery.viewPaddingOf(context).bottom + 16,
                            ),
                            gridDelegate:
                                SliverGridDelegateWithFixedCrossAxisCount(
                                  crossAxisCount: cols,
                                  mainAxisSpacing: 10,
                                  crossAxisSpacing: 10,
                                  childAspectRatio:
                                      box.maxWidth < 380 ? 0.9 : 1.05,
                                ),
                            itemCount: _entries.length,
                            itemBuilder: (_, i) => RepaintBoundary(
                              child: _buildGridCard(_entries[i], theme, cs),
                            ),
                          );
                        },
                      )
                    : ListView.separated(
                        key: ValueKey('fm_list_${_currentDir.path}'),
                        cacheExtent: 400,
                        padding: EdgeInsets.only(
                          top: 4,
                          bottom: MediaQuery.viewPaddingOf(context).bottom + 16,
                        ),
                        itemCount: _entries.length,
                        separatorBuilder: (_, _) => const Divider(height: 1),
                        itemBuilder: (_, i) => RepaintBoundary(
                          child: _buildListRow(_entries[i], theme, cs),
                        ),
                      ),
              ),
            ),
            // Material Files 风格持久底部粘贴/剪切栏
            AnimatedSize(
              duration: AppMotion.shortDuration,
              curve: AppMotion.decelerateCurve,
              child: (_clipboard != null && !_clipboard!.isEmpty)
                  ? SafeArea(
                      top: false,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: cs.secondaryContainer,
                          border: Border(
                            top: BorderSide(color: cs.outlineVariant),
                          ),
                        ),
                        child: Row(
                          children: [
                            DesignThemeIcon.adapt(
                              Icon(
                                _clipboard!.mode == FileClipboardMode.cut
                                    ? Icons.content_cut_rounded
                                    : Icons.copy_rounded,
                                size: 18,
                                color: cs.onSecondaryContainer,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                '已${_clipboard!.mode == FileClipboardMode.cut ? '剪切' : '复制'} ${_clipboard!.sourcePaths.length} 项',
                                style: theme.textTheme.labelLarge?.copyWith(
                                  color: cs.onSecondaryContainer,
                                ),
                              ),
                            ),
                            if (compact) ...[
                              IconButton(
                                tooltip: '取消粘贴',
                                onPressed: () =>
                                    setState(() => _clipboard = null),
                                icon: const DesignThemeIcon(
                                  role: AppIconRole.close,
                                ),
                              ),
                              IconButton(
                                tooltip: '粘贴到此处',
                                onPressed: _pasteHere,
                                icon: DesignThemeIcon.adapt(
                                  const Icon(Icons.paste_rounded),
                                ),
                              ),
                            ] else ...[
                              TextButton(
                                onPressed: () =>
                                    setState(() => _clipboard = null),
                                child: const Text('取消'),
                              ),
                              const SizedBox(width: 6),
                              FilledButton.icon(
                                onPressed: _pasteHere,
                                icon: DesignThemeIcon.adapt(
                                  const Icon(Icons.paste_rounded, size: 16),
                                ),
                                label: const Text('粘贴到此处'),
                              ),
                            ],
                          ],
                        ),
                      ),
                    )
                  : const SizedBox(width: double.infinity),
            ),
          ],
        );
      },
    );

    return LayoutBuilder(
      builder: (context, box) {
        // embedded: true 时外层已有 AI 智能体侧边栏，避免再出现双侧边栏嵌套挤压视图
        final wide = !widget.embedded && box.maxWidth >= 820;
        final tokens = AppDesign.of(context);
        final body = buildBody(showRootPicker: widget.embedded || !wide);
        final scaffoldBody = wide
            ? Row(
                children: [
                  SizedBox(
                    width: 248,
                    child: DecoratedBox(
                      decoration: BoxDecoration(color: tokens.sidebarColor),
                      child: _buildSidebar(theme, cs),
                    ),
                  ),
                  VerticalDivider(width: 1, color: tokens.hairlineColor),
                  Expanded(child: body),
                ],
              )
            : (widget.embedded
                  ? Column(
                      children: [
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: tokens.sidebarColor.withValues(alpha: 0.6),
                            border: Border(
                              bottom: BorderSide(color: tokens.hairlineColor),
                            ),
                          ),
                          child: SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: Row(
                              children: [
                                for (final r in _roots)
                                  Padding(
                                    padding: const EdgeInsets.only(right: 6),
                                    child: DesignChoiceChip(
                                      selected: r.id == _activeRoot.id,
                                      label: Text(r.label),
                                      onSelected: (_) => _switchRoot(r),
                                    ),
                                  ),
                                const SizedBox(width: 6),
                                DesignActionChip(
                                  compact: true,
                                  selected: _bridgeRunning,
                                  avatar: DesignThemeIcon.adapt(
                                    Icon(
                                      _bridgeRunning
                                          ? Icons.wifi_tethering
                                          : Icons.wifi_tethering_off,
                                      size: 15,
                                      color: _bridgeRunning
                                          ? cs.primary
                                          : cs.onSurfaceVariant,
                                    ),
                                    selected: _bridgeRunning,
                                  ),
                                  label: Text(
                                    _bridgeRunning
                                        ? '外部桥 :${FileManagerService.bridgeServer.port}'
                                        : '外部访问桥',
                                  ),
                                  onPressed: () {
                                    showDesignBottomSheet<void>(
                                      context: context,
                                      isScrollControlled: true,
                                      useSafeArea: true,
                                      builder: (_) => DraggableScrollableSheet(
                                        expand: false,
                                        initialChildSize: 0.72,
                                        maxChildSize: 0.92,
                                        builder: (_, _) => SafeArea(
                                          child: ValueListenableBuilder<bool>(
                                            valueListenable: FileManagerService
                                                .bridgeServer
                                                .runningNotifier,
                                            builder: (_, _, _) =>
                                                _buildSidebar(theme, cs),
                                          ),
                                        ),
                                      ),
                                    );
                                  },
                                ),
                              ],
                            ),
                          ),
                        ),
                        Expanded(child: body),
                      ],
                    )
                  : body);

        if (widget.embedded) {
          return SafeArea(top: false, child: scaffoldBody);
        }
        return Scaffold(
          appBar: AppBar(
            title: Text(
              '文件管家 · ${_activeRoot.label}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            actions: [
              IconButton(
                tooltip: '新建文件夹',
                onPressed: () => _createItem(isFolder: true),
                icon: DesignThemeIcon.adapt(
                  const Icon(Icons.create_new_folder_outlined),
                ),
              ),
              IconButton(
                tooltip: '导入本地文件',
                onPressed: _importLocalFiles,
                icon: DesignThemeIcon.adapt(
                  const Icon(Icons.upload_file_outlined),
                ),
              ),
              const MultitaskAppBarAction(
                title: '文件管家',
                subtitle: '文件与外部共享',
              ),
              IconButton(
                tooltip: '开启/关闭外部访问桥',
                onPressed: () => _toggleBridge(!_bridgeRunning),
                icon: DesignThemeIcon.adapt(
                  Icon(
                    _bridgeRunning
                        ? Icons.wifi_tethering
                        : Icons.wifi_tethering_off,
                    color: _bridgeRunning ? cs.primary : null,
                  ),
                ),
              ),
            ],
          ),
          drawer: wide
              ? null
              : Drawer(child: SafeArea(child: _buildSidebar(theme, cs))),
          body: SafeArea(child: scaffoldBody),
        );
      },
    );
  }

  Widget _buildListRow(FileSystemEntity ent, ThemeData theme, ColorScheme cs) {
    final isDir = ent is Directory;
    final name = p.basename(ent.path);
    final selected = _selectedPaths.contains(ent.path);
    final stat = _stats[ent.path];
    final sizeText = isDir
        ? '目录'
        : FileManagerService.formatBytes(stat?.size ?? 0);
    final timeText = stat != null
        ? DateFormat('MM-dd HH:mm').format(stat.modified)
        : '';
    final extColor = isDir ? cs.primary : _iconColorForExt(ent.path, cs);

    return AnimatedContainer(
      duration: AppMotion.shortDuration,
      curve: AppMotion.decelerateCurve,
      color: selected
          ? cs.primaryContainer.withValues(alpha: 0.35)
          : Colors.transparent,
      child: Material(
        type: MaterialType.transparency,
        child: ListTile(
          dense: true,
          selected: selected,
          leading: GestureDetector(
            onTap: () {
              setState(() {
                if (selected) {
                  _selectedPaths.remove(ent.path);
                } else {
                  _selectedPaths.add(ent.path);
                }
              });
            },
            child: AnimatedContainer(
              duration: AppMotion.shortDuration,
              curve: AppMotion.decelerateCurve,
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: selected
                    ? cs.primary
                    : (isDir
                          ? cs.primaryContainer.withValues(alpha: 0.72)
                          : extColor.withValues(alpha: 0.14)),
              ),
              child: MotionIconPop(
                child: DesignThemeIcon.adapt(
                  Icon(
                    selected
                        ? Icons.check_rounded
                        : (isDir ? Icons.folder_rounded : _iconForExt(ent.path)),
                    key: ValueKey('icon_${ent.path}_$selected'),
                    size: 19,
                    color: selected ? cs.onPrimary : extColor,
                  ),
                ),
              ),
            ),
          ),
          title: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
          subtitle: Text(
            '$sizeText${timeText.isNotEmpty ? ' · $timeText' : ''}',
            style: theme.textTheme.labelSmall?.copyWith(color: cs.outline),
          ),
          onTap: () {
            if (_selectedPaths.isNotEmpty) {
              setState(() {
                if (selected) {
                  _selectedPaths.remove(ent.path);
                } else {
                  _selectedPaths.add(ent.path);
                }
              });
            } else {
              _openEntity(ent);
            }
          },
          onLongPress: () => setState(() => _selectedPaths.add(ent.path)),
          trailing: _entityMenu(ent),
        ),
      ),
    );
  }

  Widget _buildGridCard(FileSystemEntity ent, ThemeData theme, ColorScheme cs) {
    final isDir = ent is Directory;
    final name = p.basename(ent.path);
    final selected = _selectedPaths.contains(ent.path);
    final extColor = isDir ? cs.primary : _iconColorForExt(ent.path, cs);
    final tokens = AppDesign.of(context);
    final shape = tokens.cardShape(
      radius: tokens.isFluent ? 6 : (tokens.isMiuix ? 18 : 14),
      borderColor: selected ? cs.primary : null,
      borderWidth: selected ? 1.5 : null,
    );
    return AnimatedContainer(
      duration: AppMotion.shortDuration,
      curve: AppMotion.decelerateCurve,
      decoration: ShapeDecoration(
        color: selected
            ? cs.primaryContainer.withValues(alpha: 0.38)
            : (tokens.isMaterial ? cs.surfaceContainerLow : tokens.cardColor),
        shape: shape,
      ),
      clipBehavior: Clip.antiAlias,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: () {
            if (_selectedPaths.isEmpty) {
              _openEntity(ent);
            } else {
              setState(
                () => selected
                    ? _selectedPaths.remove(ent.path)
                    : _selectedPaths.add(ent.path),
              );
            }
          },
          onLongPress: () => setState(() {
            if (selected) {
              _selectedPaths.remove(ent.path);
            } else {
              _selectedPaths.add(ent.path);
            }
          }),
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Align(
                  alignment: Alignment.topRight,
                  child: _entityMenu(ent),
                ),
                Expanded(
                  child: Center(
                    child: CircleAvatar(
                      radius: 26,
                      backgroundColor: selected
                          ? cs.primary
                          : (isDir
                                ? cs.primaryContainer.withValues(alpha: 0.72)
                                : extColor.withValues(alpha: 0.14)),
                      child: MotionIconPop(
                        child: DesignThemeIcon.adapt(
                          Icon(
                            selected
                                ? Icons.check_rounded
                                : (isDir
                                      ? Icons.folder_rounded
                                      : _iconForExt(ent.path)),
                            key: ValueKey<String>(
                              'grid_icon_${selected}_${isDir}_${ent.path}',
                            ),
                            size: 28,
                            color: selected ? cs.onPrimary : extColor,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  name,
                  maxLines: 2,
                  textAlign: TextAlign.center,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _entityMenu(FileSystemEntity ent) {
    final isZip = ent is File && p.extension(ent.path).toLowerCase() == '.zip';
    final rawUrl = ent is File ? _buildBridgeRawUrl(ent) : null;
    return PopupMenuButton<String>(
      icon: DesignThemeIcon.adapt(const Icon(Icons.more_vert_rounded, size: 18)),
      onSelected: (act) async {
        switch (act) {
          case 'open':
            await _openEntity(ent);
          case 'ext_open':
            final r = await FileManagerService.openWithExternalApp(ent.path);
            SmartDialog.showToast(r.message);
          case 'ext_share':
            final r = await FileManagerService.shareToExternalApp(ent.path);
            SmartDialog.showToast(r.message);
          case 'bridge_url':
            if (rawUrl != null) {
              Utils.copyText(rawUrl);
              SmartDialog.showToast('已复制局域网直链 URL');
            }
          case 'copy':
            setState(() {
              _clipboard = FileClipboardState(
                mode: FileClipboardMode.copy,
                sourcePaths: [ent.path],
              );
            });
            SmartDialog.showToast('已复制，请导航到目标目录点击粘贴');
          case 'cut':
            setState(() {
              _clipboard = FileClipboardState(
                mode: FileClipboardMode.cut,
                sourcePaths: [ent.path],
              );
            });
            SmartDialog.showToast('已剪切，请导航到目标目录点击粘贴');
          case 'rename':
            await _renameEntity(ent);
          case 'zip':
            await _compressPaths([ent.path]);
          case 'unzip':
            await _openZipDialog(ent as File);
          case 'quick_unzip':
            await _quickExtractZip(ent as File);
          case 'props':
            await _showPropertiesDialog(ent);
          case 'delete':
            await _deleteEntities([ent.path]);
        }
      },
      itemBuilder: (_) => [
        const PopupMenuItem(value: 'open', child: Text('内部打开 / 预览')),
        const PopupMenuItem(value: 'ext_open', child: Text('使用外部应用打开')),
        const PopupMenuItem(value: 'ext_share', child: Text('发送给外部应用')),
        if (rawUrl != null)
          const PopupMenuItem(
            value: 'bridge_url',
            child: Text('复制局域网直链 URL'),
          ),
        const PopupMenuDivider(),
        const PopupMenuItem(value: 'copy', child: Text('复制')),
        const PopupMenuItem(value: 'cut', child: Text('剪切 / 移动')),
        const PopupMenuItem(value: 'rename', child: Text('重命名')),
        const PopupMenuItem(value: 'zip', child: Text('压缩为 .zip')),
        if (isZip) ...[
          const PopupMenuItem(value: 'unzip', child: Text('查看并解压 .zip')),
          const PopupMenuItem(
            value: 'quick_unzip',
            child: Text('一键解压到同名目录'),
          ),
        ],
        const PopupMenuDivider(),
        const PopupMenuItem(value: 'props', child: Text('属性与 Hash 校验')),
        const PopupMenuItem(value: 'delete', child: Text('删除')),
      ],
    );
  }

  Color _iconColorForExt(String path, ColorScheme cs) {
    final ext = p.extension(path).toLowerCase();
    return switch (ext) {
      '.png' || '.jpg' || '.jpeg' || '.webp' || '.gif' || '.bmp' =>
        cs.secondary,
      '.mp4' || '.mkv' || '.mov' || '.m4v' => cs.primary,
      '.mp3' || '.m4a' || '.flac' || '.wav' => cs.tertiary,
      '.zip' || '.tar' || '.gz' || '.7z' =>
        Color.lerp(cs.tertiary, cs.primary, 0.45) ?? cs.tertiary,
      '.json' ||
      '.yaml' ||
      '.yml' ||
      '.dart' ||
      '.py' ||
      '.md' ||
      '.markdown' => cs.primary.withValues(alpha: 0.85),
      '.pdf' => cs.error,
      _ => cs.onSurfaceVariant,
    };
  }

  IconData _iconForExt(String path) {
    final ext = p.extension(path).toLowerCase();
    return switch (ext) {
      '.png' || '.jpg' || '.jpeg' || '.webp' || '.gif' || '.bmp' =>
        Icons.image_outlined,
      '.mp4' || '.mkv' || '.mov' || '.m4v' => Icons.movie_outlined,
      '.mp3' || '.m4a' || '.flac' || '.wav' => Icons.audiotrack_outlined,
      '.zip' || '.tar' || '.gz' || '.7z' => Icons.folder_zip_outlined,
      '.json' ||
      '.yaml' ||
      '.yml' ||
      '.dart' ||
      '.py' ||
      '.md' ||
      '.markdown' => Icons.code_rounded,
      '.pdf' => Icons.picture_as_pdf_outlined,
      _ => Icons.insert_drive_file_outlined,
    };
  }
}
