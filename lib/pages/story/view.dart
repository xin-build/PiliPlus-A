import 'dart:async';

import 'package:PiliPlus/router/media_workspace.dart';
import 'package:PiliPlus/common/widgets/custom_arc.dart';
import 'package:PiliPlus/common/widgets/custom_icon.dart';
import 'package:PiliPlus/common/widgets/image/network_img_layer.dart';
import 'package:PiliPlus/common/widgets/multitask/mini_window_route_scope.dart';
import 'package:PiliPlus/models/common/image_type.dart';
import 'package:PiliPlus/models/common/video/cdn_type.dart';
import 'package:PiliPlus/models_new/story/story_models.dart';
import 'package:PiliPlus/pages/danmaku/view.dart';
import 'package:PiliPlus/pages/setting/widgets/select_dialog.dart';
import 'package:PiliPlus/pages/story/controller.dart';
import 'package:PiliPlus/pages/story/widgets/story_reply_sheet.dart';
import 'package:PiliPlus/utils/app_theme_icons.dart';
import 'package:PiliPlus/utils/date_utils.dart';
import 'package:PiliPlus/utils/design_style.dart';
import 'package:PiliPlus/utils/feed_back.dart';
import 'package:PiliPlus/utils/desktop/window_controller.dart';
import 'package:PiliPlus/plugin/pl_player/controller.dart';
import 'package:PiliPlus/utils/id_utils.dart';
import 'package:PiliPlus/utils/motion_utils.dart';
import 'package:PiliPlus/utils/num_utils.dart';
import 'package:PiliPlus/utils/page_utils.dart';
import 'package:PiliPlus/utils/partition_utils.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/video_utils.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit_video/media_kit_video.dart';

/// 沉浸式短视频剧院（支持 PC 宽屏左右分栏 + 可停靠非阻塞评论与连播抽屉 + 适应横竖屏画布 + 丝滑切流物理学 + 鼠标/滚轮/快捷键 + 移动端全屏手势）
class StoryPage extends StatefulWidget {
  const StoryPage({super.key, this.controller});

  final StoryController? controller;

  @override
  State<StoryPage> createState() => _StoryPageState();
}

/// 解析短视频翻页松手后的目标页索引（相对起滑页判定，彻底修复翻过 50% 后反向回弹的 Bug）
@visibleForTesting
double resolveStorySnapTargetPage({
  required double currentPage,
  double? originPage,
  required double velocity,
  double minFlingVelocity = 160.0,
  double threshold = 0.16,
}) {
  if (velocity < -minFlingVelocity) {
    return currentPage.floorToDouble();
  }
  if (velocity > minFlingVelocity) {
    return currentPage.ceilToDouble();
  }
  if (originPage != null && (currentPage - originPage).abs() <= 1.0) {
    final deltaFromOrigin = currentPage - originPage;
    if (deltaFromOrigin > threshold) {
      return originPage + 1.0;
    }
    if (deltaFromOrigin < -threshold) {
      return originPage - 1.0;
    }
    return originPage;
  }
  return currentPage.roundToDouble();
}

class _StoryDragOriginHolder {
  double? page;
}

double _storyPanelRadius(AppDesignTokens tokens) =>
    tokens.isFluent ? 8.0 : (tokens.isMiuix ? 20.0 : 16.0);

double _storyPillRadius(AppDesignTokens tokens) =>
    tokens.isFluent ? 4.0 : (tokens.isMiuix ? 10.0 : 999.0);

OutlinedBorder _storyPillShape(
  AppDesignTokens tokens, {
  required BorderSide side,
}) {
  if (tokens.isMaterial) return StadiumBorder(side: side);
  final r = _storyPillRadius(tokens);
  if (tokens.useSquircle) {
    return RoundedSuperellipseBorder(
      borderRadius: BorderRadius.all(Radius.circular(r)),
      side: side,
    );
  }
  return RoundedRectangleBorder(
    borderRadius: BorderRadius.all(Radius.circular(r)),
    side: side,
  );
}

OutlinedBorder _storyActionTileShape(
  AppDesignTokens tokens, {
  required BorderSide side,
}) {
  if (tokens.isMaterial) return CircleBorder(side: side);
  final r = tokens.isFluent ? 6.0 : 12.0;
  if (tokens.useSquircle) {
    return RoundedSuperellipseBorder(
      borderRadius: BorderRadius.all(Radius.circular(r)),
      side: side,
    );
  }
  return RoundedRectangleBorder(
    borderRadius: BorderRadius.all(Radius.circular(r)),
    side: side,
  );
}

/// 定制短视频翻页物理特性：滑动超过起滑页 16% 屏高或轻甩 (>160px/s) 即干脆翻页，阻尼干爽不回弹抖动
class _StoryPageScrollPhysics extends PageScrollPhysics {
  const _StoryPageScrollPhysics({
    super.parent,
    this.originHolder,
  });

  final _StoryDragOriginHolder? originHolder;

  @override
  _StoryPageScrollPhysics applyTo(ScrollPhysics? ancestor) {
    return _StoryPageScrollPhysics(
      parent: buildParent(ancestor),
      originHolder: originHolder,
    );
  }

  @override
  double get minFlingVelocity => 160.0;

  @override
  double get dragStartDistanceMotionThreshold => 8.0;

  @override
  SpringDescription get spring => SpringDescription.withDampingRatio(
    mass: 0.82,
    stiffness: 360.0,
    ratio: 1.06,
  );

  @override
  Simulation? createBallisticSimulation(
    ScrollMetrics position,
    double velocity,
  ) {
    if ((velocity <= 0.0 && position.pixels <= position.minScrollExtent) ||
        (velocity >= 0.0 && position.pixels >= position.maxScrollExtent)) {
      return super.createBallisticSimulation(position, velocity);
    }
    final Tolerance tol = toleranceFor(position);
    final double dim = position.viewportDimension;
    if (dim <= 0) return super.createBallisticSimulation(position, velocity);
    final double currentPage = position.pixels / dim;
    final double targetPage = resolveStorySnapTargetPage(
      currentPage: currentPage,
      originPage: originHolder?.page,
      velocity: velocity,
      minFlingVelocity: minFlingVelocity,
    );
    final double target = (targetPage * dim).clamp(
      position.minScrollExtent,
      position.maxScrollExtent,
    );
    if (target != position.pixels) {
      return ScrollSpringSimulation(
        spring,
        position.pixels,
        target,
        velocity,
        tolerance: tol,
      );
    }
    return null;
  }
}

class _StoryPageState extends State<StoryPage> {
  late final StoryController _ctr;
  late final bool _ownsController;
  final FocusNode _focusNode = FocusNode();
  final _StoryDragOriginHolder _dragOrigin = _StoryDragOriginHolder();
  bool? _settledIsLandscape;

  DateTime _lastWheelTrigger = DateTime.fromMillisecondsSinceEpoch(0);
  DateTime _lastWheelEventAt = DateTime.fromMillisecondsSinceEpoch(0);
  double _wheelAccum = 0.0;

  StoryReplyController? _pcReplyCtr;
  late final String _pcReplyTag =
      'story_pc_reply_${DateTime.now().microsecondsSinceEpoch}';
  Worker? _indexWorker;
  Worker? _drawerWorker;
  Size? _lastLayoutSize;

  late final String? _scopedControllerTag;
  int? _rotationAnchor;
  int _layoutEpoch = 0;

  @override
  void initState() {
    super.initState();
    final scope = RouteScope.scopeTagOf(context);
    final scopedTag = _scopedControllerTag = scope == null
        ? null
        : 'story_$scope';
    if (widget.controller != null) {
      _ctr = widget.controller!;
      if (scopedTag != null) {
        if (!Get.isRegistered<StoryController>(tag: scopedTag)) {
          Get.put<StoryController>(_ctr, tag: scopedTag);
          _ownsController = true;
        } else {
          _ownsController = false;
        }
      } else if (!Get.isRegistered<StoryController>()) {
        Get.put<StoryController>(_ctr);
        _ownsController = true;
      } else {
        _ownsController = false;
      }
    } else if (scopedTag != null) {
      _ctr = RouteScope.runWithContext(
        context,
        () => Get.put(StoryController(), tag: scopedTag),
      );
      _ownsController = true;
    } else {
      if (Get.isRegistered<StoryController>()) {
        final existing = Get.find<StoryController>();
        if (existing.isClosed) {
          Get.delete<StoryController>(force: true);
        }
      }
      _ctr = Get.put(StoryController());
      _ownsController = true;
    }

    _indexWorker = ever<int>(_ctr.currentIndex, (_) {
      _syncPcReplySubject();
      _precacheNeighborCovers();
    });
    _drawerWorker = ever<bool>(_ctr.isRightDrawerOpen, (open) {
      if (open && _ctr.rightDrawerTab.value == 0) {
        _syncPcReplySubject();
      }
    });
  }

  void _precacheNeighborCovers() {
    if (!mounted) return;
    final idx = _ctr.currentIndex.value;
    final mq = MediaQuery.maybeOf(context);
    final dpr = mq?.devicePixelRatio ?? 1.0;
    // Preload only the next/previous display cover at a bounded size. The old
    // code used an unscaled NetworkImage for three items and could retain
    // several full-resolution portrait frames beside the video surface.
    final cacheWidth = ((mq?.size.width ?? 720) * dpr).round().clamp(320, 960);
    for (final offset in const [-1, 1]) {
      final target = idx + offset;
      if (target < 0 || target >= _ctr.items.length) continue;
      final cover = _ctr.items[target].displayCover;
      if (cover.isEmpty) continue;
      final image = ResizeImage(NetworkImage(cover), width: cacheWidth);
      precacheImage(image, context).catchError((_) {});
    }
  }

  StoryReplyController _ensurePcReplyController() {
    final existing = _pcReplyCtr;
    if (existing != null &&
        Get.isRegistered<StoryReplyController>(tag: _pcReplyTag)) {
      return existing;
    }
    final cur = _ctr.currentItem;
    final bvid = cur == null
        ? ''
        : (cur.bvid.isNotEmpty ? cur.bvid : IdUtils.av2bv(cur.aid));
    final created = Get.put(
      StoryReplyController(
        aid: cur?.aid ?? 0,
        bvid: bvid,
        ownerMid: cur?.ownerMid ?? 0,
        onCountSynced: (n) {
          final targetAid = _ctr.currentItem?.aid;
          if (targetAid != null && targetAid > 0) {
            _ctr.updateReplyCount(targetAid, n);
          }
        },
        autoLoad: false,
      ),
      tag: _pcReplyTag,
    );
    _pcReplyCtr = created;
    return created;
  }

  void _syncPcReplySubject() {
    if (!_ctr.isRightDrawerOpen.value) return;
    final cur = _ctr.currentItem;
    if (cur == null || cur.aid <= 0) return;
    final bvid = cur.bvid.isNotEmpty ? cur.bvid : IdUtils.av2bv(cur.aid);
    final replyCtr = _ensurePcReplyController();
    replyCtr.switchSubject(
      aid: cur.aid,
      bvid: bvid,
      ownerMid: cur.ownerMid,
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final size = MediaQuery.sizeOf(context);
    final previous = _lastLayoutSize;
    _lastLayoutSize = size;
    if (previous == null ||
        ((previous.width - size.width).abs() < 1 &&
            (previous.height - size.height).abs() < 1)) {
      return;
    }
    // Snapshot before a new viewport can emit a transient page zero.
    _rotationAnchor ??= _ctr.currentIndex.value;
    final epoch = ++_layoutEpoch;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || epoch != _layoutEpoch) return;
      final target = _rotationAnchor!;
      if (_ctr.pageController.hasClients && _ctr.items.isNotEmpty) {
        _ctr.pageController.jumpToPage(target.clamp(0, _ctr.items.length - 1));
      }
      _rotationAnchor = null;
      _ctr.setScrollingPage(false);
    });
  }

  @override
  void dispose() {
    _indexWorker?.dispose();
    _drawerWorker?.dispose();
    if (Get.isRegistered<StoryReplyController>(tag: _pcReplyTag)) {
      Get.delete<StoryReplyController>(tag: _pcReplyTag);
    }
    _focusNode.dispose();
    final scopedTag = _scopedControllerTag;
    if (_ownsController && scopedTag != null) {
      if (Get.isRegistered<StoryController>(tag: scopedTag) &&
          identical(Get.find<StoryController>(tag: scopedTag), _ctr)) {
        Get.delete<StoryController>(tag: scopedTag, force: true);
      }
    } else if (_ownsController &&
        Get.isRegistered<StoryController>() &&
        identical(Get.find<StoryController>(), _ctr)) {
      Get.delete<StoryController>(force: true);
    }
    super.dispose();
  }

  void _handlePointerSignal(PointerSignalEvent event) {
    if (event is! PointerScrollEvent) return;
    GestureBinding.instance.pointerSignalResolver.register(event, (resolved) {
      final scroll = resolved as PointerScrollEvent;
      final dy = scroll.scrollDelta.dy;
      if (dy.abs() < 0.5) return;
      final now = DateTime.now();
      // 若停顿超过 260ms 才滚动，清零旧残余累加量；刚切完一条后的 240ms 内吞掉余震惯性
      if (now.difference(_lastWheelTrigger).inMilliseconds < 250) {
        _wheelAccum = 0;
        _lastWheelEventAt = now;
        return;
      }
      if (now.difference(_lastWheelEventAt).inMilliseconds > 260 ||
          (_wheelAccum != 0 && _wheelAccum.sign != dy.sign)) {
        _wheelAccum = 0;
      }
      _lastWheelEventAt = now;
      _wheelAccum += dy;

      // 鼠标单格滚轮一般 >=18~120，触控板微滑需累计 >=42
      final threshold = dy.abs() >= 28 ? 20.0 : 42.0;
      if (_wheelAccum >= threshold) {
        _wheelAccum = 0;
        _lastWheelTrigger = now;
        _ctr.nextPage();
      } else if (_wheelAccum <= -threshold) {
        _wheelAccum = 0;
        _lastWheelTrigger = now;
        _ctr.previousPage();
      }
    });
  }

  bool _isTypingInTextField() {
    final primary = FocusManager.instance.primaryFocus;
    final ctx = primary?.context;
    if (ctx == null) return false;
    if (ctx.widget is EditableText) return true;
    return ctx.findAncestorWidgetOfExactType<EditableText>() != null;
  }

  KeyEventResult _handleKeyEvent(FocusNode _, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    if (_isTypingInTextField()) return KeyEventResult.ignored;
    switch (event.logicalKey) {
      case LogicalKeyboardKey.escape:
        if (_ctr.showShortcutsHelp.value) {
          _ctr.showShortcutsHelp.value = false;
          return KeyEventResult.handled;
        }
        _ctr.switchBackToTraditional();
        return KeyEventResult.handled;
      case LogicalKeyboardKey.arrowDown:
      case LogicalKeyboardKey.pageDown:
      case LogicalKeyboardKey.keyS:
        _ctr.nextPage();
        return KeyEventResult.handled;
      case LogicalKeyboardKey.arrowUp:
      case LogicalKeyboardKey.pageUp:
      case LogicalKeyboardKey.keyW:
        _ctr.previousPage();
        return KeyEventResult.handled;
      case LogicalKeyboardKey.space:
        _ctr.togglePlayPause();
        return KeyEventResult.handled;
      case LogicalKeyboardKey.arrowLeft:
        _ctr.seekBySeconds(-5);
        return KeyEventResult.handled;
      case LogicalKeyboardKey.arrowRight:
        _ctr.seekBySeconds(5);
        return KeyEventResult.handled;
      case LogicalKeyboardKey.keyM:
        _ctr.toggleMute();
        return KeyEventResult.handled;
      case LogicalKeyboardKey.keyD:
        _ctr.toggleDanmaku();
        return KeyEventResult.handled;
      case LogicalKeyboardKey.keyC:
        _ctr.toggleCleanMode();
        return KeyEventResult.handled;
      case LogicalKeyboardKey.keyL:
        _ctr.toggleLike(_ctr.currentIndex.value);
        return KeyEventResult.handled;
      case LogicalKeyboardKey.keyA:
        _ctr.toggleOnlyAudio();
        return KeyEventResult.handled;
      case LogicalKeyboardKey.keyP:
        _ctr.enterStoryPip();
        return KeyEventResult.handled;
      case LogicalKeyboardKey.keyR:
        _ctr.toggleRightDrawer(0);
        return KeyEventResult.handled;
      case LogicalKeyboardKey.keyI:
        _ctr.toggleRightDrawer(1);
        return KeyEventResult.handled;
      case LogicalKeyboardKey.slash:
        _ctr.showShortcutsHelp.toggle();
        return KeyEventResult.handled;
      default:
        return KeyEventResult.ignored;
    }
  }

  String _fmtDuration(Duration d) {
    final s = d.inSeconds.clamp(0, 359999);
    final m = (s ~/ 60).toString().padLeft(2, '0');
    final r = (s % 60).toString().padLeft(2, '0');
    return '$m:$r';
  }

  void _showSpeedPicker(BuildContext context, ColorScheme cs) {
    const speeds = [0.5, 0.75, 1.0, 1.25, 1.5, 2.0];
    showDesignBottomSheet<void>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                '播放倍速（长按画面可临时 2.0x）',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 12),
              Obx(
                () => Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: speeds
                      .map(
                        (s) => DesignChoiceChip(
                          label: Text('${s}x'),
                          selected: (_ctr.playbackSpeed.value - s).abs() < 0.05,
                          onSelected: (_) {
                            _ctr.setPermanentSpeed(s);
                            Navigator.of(ctx).pop();
                          },
                        ),
                      )
                      .toList(),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _showQualityPicker(BuildContext context) {
    final formats = _ctr.availableQualities;
    if (formats.isEmpty) return;
    showDesignBottomSheet<void>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Text(
                '选择清晰度',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
              ),
            ),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                children: formats
                    .map(
                      (q) => Obx(
                        () => ListTile(
                          title: Text(q.desc),
                          trailing: _ctr.selectedQn.value == q.qn
                              ? const DesignThemeIcon(role: AppIconRole.check)
                              : null,
                          onTap: () {
                            Navigator.of(ctx).pop();
                            _ctr.switchQuality(q.qn);
                          },
                        ),
                      ),
                    )
                    .toList(),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showSendDanmakuDialog(BuildContext context) async {
    final dmCtr = TextEditingController();
    final sent = await showDesignDialog<bool>(
      context: context,
      builder: (ctx) => DesignAlertDialog(
        titleIconRole: AppIconRole.danmaku,
        title: const Text('发送弹幕'),
        content: TextField(
          controller: dmCtr,
          autofocus: true,
          maxLength: 100,
          decoration: const InputDecoration(
            hintText: '输入弹幕内容，回车发送...',
            border: OutlineInputBorder(),
          ),
          onSubmitted: (_) => Navigator.of(ctx).pop(true),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('发送'),
          ),
        ],
      ),
    );
    if (sent == true && dmCtr.text.trim().isNotEmpty) {
      await _ctr.sendInlineDanmaku(dmCtr.text);
    }
    dmCtr.dispose();
  }

  void _showMoreSettingsSheet(BuildContext context, ColorScheme cs) {
    final idx = _ctr.currentIndex.value;
    final item = _ctr.currentItem;
    showDesignBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: Obx(() {
          final isAuto = _ctr.autoPlayNext.value;
          final showDm = _ctr.showDanmaku.value;
          final clean = _ctr.isCleanMode.value;
          final audioOnly = _ctr.onlyAudioMode.value;
          final qDesc = _ctr.activeQualityLabel.value;
          final speed = _ctr.playbackSpeed.value;
          return ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(ctx).height * 0.72,
            ),
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
              children: [
                const Padding(
                  padding: EdgeInsets.fromLTRB(8, 2, 8, 10),
                  child: Text(
                    '短视频控制与二级功能',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                  ),
                ),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    DesignActionChip(
                      label: Row(
                        mainAxisSize: MainAxisSize.min,
                        spacing: 5,
                        children: [
                          DesignThemeIcon.adapt(
                            Icon(
                              isAuto
                                  ? Icons.playlist_play_rounded
                                  : Icons.repeat_one_rounded,
                              size: 16,
                            ),
                          ),
                          Text(isAuto ? '播完自动下一条' : '单条循环播放'),
                        ],
                      ),
                      onPressed: _ctr.toggleAutoPlayNext,
                    ),
                    DesignActionChip(
                      label: Row(
                        mainAxisSize: MainAxisSize.min,
                        spacing: 5,
                        children: [
                          DesignThemeIcon.adapt(
                            Icon(
                              showDm ? CustomIcons.dm_on : CustomIcons.dm_off,
                              size: 16,
                            ),
                          ),
                          Text(showDm ? '弹幕：开' : '弹幕：关'),
                        ],
                      ),
                      onPressed: _ctr.toggleDanmaku,
                    ),
                    DesignActionChip(
                      label: Row(
                        mainAxisSize: MainAxisSize.min,
                        spacing: 5,
                        children: [
                          DesignThemeIcon.adapt(
                            Icon(
                              audioOnly
                                  ? Icons.headphones_rounded
                                  : Icons.headphones_outlined,
                              size: 16,
                            ),
                          ),
                          Text(audioOnly ? '关闭听视频' : '听视频模式'),
                        ],
                      ),
                      onPressed: () {
                        Navigator.of(ctx).pop();
                        _ctr.toggleOnlyAudio();
                      },
                    ),
                    DesignActionChip(
                      label: Row(
                        mainAxisSize: MainAxisSize.min,
                        spacing: 5,
                        children: [
                          DesignThemeIcon.adapt(
                            Icon(
                              clean
                                  ? Icons.visibility_off_outlined
                                  : Icons.visibility_outlined,
                              size: 16,
                            ),
                          ),
                          Text(clean ? '退出清屏' : '纯净清屏 (C)'),
                        ],
                      ),
                      onPressed: () {
                        Navigator.of(ctx).pop();
                        _ctr.toggleCleanMode();
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                const Divider(),
                ListTile(
                  leading: DesignThemeIcon.adapt(
                    const Icon(Icons.open_in_full_rounded),
                  ),
                  title: const Text('切入完整视频详情页'),
                  subtitle: const Text('保留当前播放秒数继续看分P / 选集 / 评论'),
                  onTap: () {
                    Navigator.of(ctx).pop();
                    _ctr.openCurrentInTraditionalDetail();
                  },
                ),
                ListTile(
                  leading: DesignThemeIcon.adapt(
                    const Icon(Icons.speed_rounded),
                  ),
                  title: const Text('播放倍速'),
                  trailing: Text('${speed}x'),
                  onTap: () {
                    Navigator.of(ctx).pop();
                    _showSpeedPicker(context, cs);
                  },
                ),
                if (_ctr.availableQualities.isNotEmpty)
                  ListTile(
                    leading: DesignThemeIcon.adapt(
                      const Icon(Icons.hd_outlined),
                    ),
                    title: const Text('切换画质 / 清晰度'),
                    trailing: Text(qDesc.isNotEmpty ? qDesc : '自动'),
                    onTap: () {
                      Navigator.of(ctx).pop();
                      _showQualityPicker(context);
                    },
                  ),
                ListTile(
                  leading: DesignThemeIcon.adapt(
                    const Icon(Icons.dns_outlined),
                  ),
                  title: const Text('切换视频源 CDN 线路'),
                  subtitle: const Text('实时测速优选流畅节点'),
                  onTap: () async {
                    Navigator.of(ctx).pop();
                    if (!mounted) return;
                    final result = await showDesignDialog<CDNService>(
                      context: context,
                      builder: (_) => const CdnSelectDialog(),
                    );
                    if (result != null) {
                      VideoUtils.cdnService = result;
                      GStorage.setting.put(
                        SettingBoxKey.CDNService,
                        result.name,
                      );
                      SmartDialog.showToast('已设置为 ${result.desc}');
                      _ctr.reloadAfterCdnChange();
                    }
                  },
                ),
                ListTile(
                  leading: DesignThemeIcon.adapt(
                    const Icon(Icons.picture_in_picture_alt_rounded),
                  ),
                  title: const Text('开启画中画 (P)'),
                  onTap: () {
                    Navigator.of(ctx).pop();
                    _ctr.enterStoryPip();
                  },
                ),
                if (item != null) ...[
                  ListTile(
                    leading: const DesignThemeIcon(role: AppIconRole.sparkle),
                    title: const Text('让 AI 智能体帮我看这段视频'),
                    onTap: () {
                      Navigator.of(ctx).pop();
                      _ctr.askAiToInspectCurrent(idx);
                    },
                  ),
                  ListTile(
                    leading: DesignThemeIcon.adapt(
                      const Icon(Icons.analytics_outlined),
                    ),
                    title: const Text('详细实时数据与热度榜单'),
                    onTap: () {
                      Navigator.of(ctx).pop();
                      _ctr.openStatsSheet(context, idx);
                    },
                  ),
                  ListTile(
                    leading: const DesignThemeIcon(
                      role: AppIconRole.download,
                      size: 18,
                    ),
                    title: const Text('加入离线缓存'),
                    onTap: () {
                      Navigator.of(ctx).pop();
                      _ctr.cacheCurrentVideo(idx);
                    },
                  ),
                  ListTile(
                    leading: const DesignThemeIcon(role: AppIconRole.image),
                    title: const Text('保存视频封面'),
                    onTap: () {
                      Navigator.of(ctx).pop();
                      _ctr.saveCurrentCover(idx);
                    },
                  ),
                  ListTile(
                    leading: DesignThemeIcon.adapt(
                      const Icon(Icons.thumb_down_off_alt_outlined),
                    ),
                    title: const Text('不感兴趣 / 减少此类推荐'),
                    onTap: () {
                      Navigator.of(ctx).pop();
                      _ctr.dislikeCurrent(idx);
                    },
                  ),
                  ListTile(
                    leading: DesignThemeIcon.adapt(
                      const Icon(Icons.flag_outlined),
                    ),
                    title: const Text('举报 / 申诉'),
                    onTap: () {
                      Navigator.of(ctx).pop();
                      PageUtils.reportVideo(item.aid);
                    },
                  ),
                ],
                if (MediaQuery.sizeOf(context).width >= 900)
                  ListTile(
                    leading: DesignThemeIcon.adapt(
                      const Icon(Icons.keyboard_outlined),
                    ),
                    title: const Text('快捷键说明 (?)'),
                    onTap: () {
                      Navigator.of(ctx).pop();
                      _ctr.showShortcutsHelp.value = true;
                    },
                  ),
              ],
            ),
          );
        }),
      ),
    );
  }

  double _currentScrollPage() {
    final pc = _ctr.pageController;
    if (pc.hasClients && pc.positions.length == 1) {
      final pos = pc.position;
      if (pos.haveDimensions && pos.viewportDimension > 0) {
        return pos.pixels / pos.viewportDimension;
      }
    }
    return _ctr.currentIndex.value.toDouble();
  }

  double _currentPageViewportHeight(double fallback) {
    final pc = _ctr.pageController;
    if (pc.hasClients && pc.positions.length == 1) {
      final pos = pc.position;
      if (pos.haveDimensions && pos.viewportDimension > 0) {
        return pos.viewportDimension;
      }
    }
    return fallback;
  }

  @override
  Widget build(BuildContext context) {
    final appTheme = Theme.of(context);
    final appTokens = AppDesign.of(context);
    final accentColor = appTheme.colorScheme.primary;
    final theaterDarkScheme = ColorScheme.fromSeed(
      seedColor: accentColor,
      brightness: Brightness.dark,
    );
    final darkTokens = AppDesignTokens.fromStyle(
      style: appTokens.style,
      colorScheme: theaterDarkScheme,
      isDark: true,
    );
    final darkExtensions = appTheme.extensions.values.toList(growable: true)
      ..removeWhere((ext) => ext is AppDesignTokens)
      ..add(darkTokens);
    final theaterTheme = appTheme.copyWith(
      brightness: Brightness.dark,
      colorScheme: theaterDarkScheme,
      scaffoldBackgroundColor: darkTokens.canvasColor,
      extensions: darkExtensions,
    );

    return WorkspacePlayback(
      pause: () {
        _ctr.isPausedByUser.value = true;
        _ctr.player?.pause();
      },
      child: Scaffold(
        backgroundColor: appTokens.canvasColor,
        body: Focus(
          focusNode: _focusNode,
          autofocus: true,
          onKeyEvent: _handleKeyEvent,
          child: Obx(() {
            if (PlPlayerController.desktopPipActive && _ctr.player != null) {
              return Theme(
                data: theaterTheme,
                child: _buildDesktopPip(),
              );
            }
            return LayoutBuilder(
              builder: (context, constraints) {
                final isDesktop = constraints.maxWidth >= 900;
                _ctr.useRightDrawerLayout = isDesktop;
                if (isDesktop) {
                  return _buildDesktopTheater(
                    context,
                    appTheme,
                    theaterTheme,
                    theaterDarkScheme,
                    constraints,
                  );
                }
                return Theme(
                  data: theaterTheme,
                  child: _buildMobileTheater(
                    context,
                    theaterDarkScheme,
                    constraints,
                  ),
                );
              },
            );
          }),
        ),
      ),
    );
  }

  Widget _buildDesktopPip() {
    final player = _ctr.player!;
    return Material(
      color: Colors.black,
      child: Stack(
        fit: StackFit.expand,
        children: [
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: _ctr.togglePlayPause,
            onPanStart: (_) =>
                WindowController.instance.window?.startDragging(),
            child: Obx(() {
              final vc = player.rxVideoController.value;
              if (vc == null || _ctr.onlyAudioMode.value) {
                return const Center(
                  child: DesignThemeIcon(
                    role: AppIconRole.music,
                    color: Colors.white70,
                  ),
                );
              }
              return Transform.flip(
                flipX: player.flipX.value,
                flipY: player.flipY.value,
                child: RotatedBox(
                  quarterTurns:
                      ((player.videoRotation.value ~/ 90) % 4 + 4) % 4,
                  child: Video(
                    controller: vc,
                    fit: BoxFit.contain,
                    controls: NoVideoControls,
                  ),
                ),
              );
            }),
          ),
          Align(
            alignment: Alignment.bottomCenter,
            child: Material(
              color: Colors.black54,
              borderRadius: BorderRadius.circular(24),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Obx(
                    () => IconButton(
                      tooltip: _ctr.isPlaying.value ? '暂停' : '播放',
                      onPressed: _ctr.togglePlayPause,
                      icon: DesignThemeIcon.adapt(
                        Icon(
                          _ctr.isPlaying.value ? Icons.pause : Icons.play_arrow,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: '返回原窗口',
                    onPressed: player.exitDesktopPip,
                    icon: DesignThemeIcon.adapt(
                      const Icon(
                        Icons.open_in_full_rounded,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ==================== PC 桌面宽屏双栏剧院布局 ====================

  Widget _buildDesktopTheater(
    BuildContext context,
    ThemeData appTheme,
    ThemeData theaterTheme,
    ColorScheme videoCs,
    BoxConstraints constraints,
  ) {
    final appCs = appTheme.colorScheme;
    final appTokens = AppDesign.of(context);
    final isDark = appTheme.brightness == Brightness.dark;
    final stageShape = appTokens.cardShape(
      radius: _storyPanelRadius(appTokens),
      borderColor: appTokens.hairlineColor,
      borderWidth: appTokens.isFluent ? 1.0 : (isDark ? 0.8 : 1.0),
    );

    return Stack(
      fit: StackFit.expand,
      children: [
        // 1. 桌面宽屏柔光封面氛围背板（随浅/深色与当前设计体系自然融合）
        _buildAmbientBackdrop(constraints, appTokens, isDark: isDark),

        // 2. 主结构：顶部剧院工具栏 + 下方 [居中视频舞台 + 侧边操纵柱] | [可收起右侧评论与队列抽屉]
        Column(
          children: [
            Obx(
              () => AnimatedSwitcher(
                duration: AppMotion.shortDuration,
                switchInCurve: AppMotion.decelerateCurve,
                switchOutCurve: AppMotion.crispExit,
                transitionBuilder: (child, animation) => SizeTransition(
                  sizeFactor: animation,
                  axisAlignment: -1.0,
                  child: FadeTransition(opacity: animation, child: child),
                ),
                child: _ctr.isCleanMode.value
                    ? const SizedBox.shrink(key: ValueKey('clean_top'))
                    : KeyedSubtree(
                        key: const ValueKey('desktop_top'),
                        child: _buildDesktopTopBar(
                          context,
                          appTheme,
                          appCs,
                          appTokens,
                          isDark: isDark,
                        ),
                      ),
              ),
            ),
            Expanded(
              child: Obx(() {
                final drawerOpen = _ctr.isRightDrawerOpen.value;
                final drawerWidth = (constraints.maxWidth * 0.34).clamp(
                  360.0,
                  430.0,
                );
                final topBarH = _ctr.isCleanMode.value ? 0.0 : 54.0;
                final canvasH = (constraints.maxHeight - topBarH).clamp(
                  240.0,
                  4000.0,
                );
                final canvasW = drawerOpen
                    ? (constraints.maxWidth - drawerWidth - 1).clamp(
                        320.0,
                        4000.0,
                      )
                    : constraints.maxWidth;

                final curItem = _ctr.currentItem;
                final itemIsLandscape =
                    curItem != null &&
                    curItem.width > 0 &&
                    curItem.height > 0 &&
                    curItem.width > curItem.height;
                // 拖拽过程中锁定舞台横竖比例，松手落定后再平滑过渡宽高，避免拖一半画布突变
                final isLandscape = _ctr.isScrollingPage.value
                    ? (_settledIsLandscape ?? itemIsLandscape)
                    : (_settledIsLandscape = itemIsLandscape);
                final railReserved = _ctr.isCleanMode.value ? 32.0 : 128.0;
                final maxStageW = (canvasW - railReserved).clamp(300.0, 1100.0);
                final double targetStageWidth;
                if (isLandscape) {
                  targetStageWidth = (canvasW * 0.84).clamp(380.0, maxStageW);
                } else {
                  targetStageWidth = ((canvasH - 28) * 0.5625).clamp(
                    340.0,
                    maxStageW,
                  );
                }
                final stageHeight = (canvasH - 24).clamp(220.0, canvasH);

                return Row(
                  children: [
                    Expanded(
                      child: Center(
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            TweenAnimationBuilder<double>(
                              tween: Tween<double>(end: targetStageWidth),
                              duration: AppMotion.isReduced
                                  ? Duration.zero
                                  : const Duration(milliseconds: 220),
                              curve: AppMotion.decelerateCurve,
                              // Hoist live Video/PageView subtree out of the tween
                              // tick callback and clip with ClipRRect instead of
                              // forcing Skia superellipse path masking per frame.
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(
                                  _storyPanelRadius(appTokens),
                                ),
                                child: ColoredBox(
                                  color: Colors.black,
                                  child: Theme(
                                    data: theaterTheme,
                                    child: _buildStageBody(
                                      context,
                                      videoCs,
                                      Size(targetStageWidth, stageHeight),
                                      isDesktop: true,
                                    ),
                                  ),
                                ),
                              ),
                              builder: (_, stageWidth, stageChild) {
                                final clampedW = stageWidth.clamp(
                                  300.0,
                                  maxStageW,
                                );
                                return SizedBox(
                                  width: clampedW,
                                  height: stageHeight,
                                  child: DecoratedBox(
                                    position: DecorationPosition.foreground,
                                    decoration: ShapeDecoration(
                                      shape: stageShape,
                                    ),
                                    child: stageChild,
                                  ),
                                );
                              },
                            ),
                            if (!_ctr.isCleanMode.value) ...[
                              const SizedBox(width: 14),
                              ConstrainedBox(
                                constraints: BoxConstraints(
                                  maxHeight: stageHeight,
                                ),
                                child: _buildDesktopSideRail(
                                  context,
                                  appCs,
                                  appTokens,
                                  isDark: isDark,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                    if (drawerOpen) ...[
                      VerticalDivider(
                        width: 1,
                        color: appTokens.hairlineColor,
                      ),
                      SizedBox(
                        width: drawerWidth,
                        height: canvasH,
                        child: _buildPcRightDrawer(
                          context,
                          appTheme,
                          appCs,
                          appTokens,
                          isDark: isDark,
                        ),
                      ),
                    ],
                  ],
                );
              }),
            ),
          ],
        ),

        // 3. 清屏模式下的顶部悬浮退出胶囊
        Obx(() {
          if (!_ctr.isCleanMode.value) return const SizedBox.shrink();
          return Positioned(
            top: 14,
            right: 16,
            child: _StoryTopPill(
              icon: Icons.visibility_outlined,
              label: '退出清屏',
              accent: appCs.primary,
              onVideoSurface: false,
              onTap: _ctr.toggleCleanMode,
            ),
          );
        }),

        // 4. 快捷键速查浮窗
        Obx(() {
          if (!_ctr.showShortcutsHelp.value) return const SizedBox.shrink();
          return _buildShortcutOverlay(appCs, appTokens, isDark: isDark);
        }),
      ],
    );
  }

  Widget _buildDesktopTopBar(
    BuildContext context,
    ThemeData theme,
    ColorScheme cs,
    AppDesignTokens tokens, {
    required bool isDark,
  }) {
    final item = _ctr.currentItem;
    return Container(
      height: 52,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      decoration: BoxDecoration(
        color: tokens.sidebarColor.withValues(alpha: isDark ? 0.90 : 0.94),
        border: Border(
          bottom: BorderSide(color: tokens.hairlineColor),
        ),
      ),
      child: Row(
        children: [
          _StoryTopPill(
            icon: Icons.arrow_back_rounded,
            label: '切回传统页面',
            accent: cs.primary,
            onTap: _ctr.switchBackToTraditional,
          ),
          const SizedBox(width: 8),
          Tooltip(
            message: '刷新推荐流',
            child: IconButton(
              visualDensity: VisualDensity.compact,
              onPressed: _ctr.loadInitial,
              icon: DesignThemeIcon(
                role: AppIconRole.refresh,
                color: cs.onSurfaceVariant,
                size: 19,
              ),
            ),
          ),
          const Spacer(),
          if (item != null) ...[
            _StoryTopPill(
              icon: FontAwesomeIcons.comment,
              label: '评论 (${NumUtils.numFormat(item.reply)})',
              active:
                  _ctr.isRightDrawerOpen.value &&
                  _ctr.rightDrawerTab.value == 0,
              accent: cs.primary,
              onTap: () => _ctr.toggleRightDrawer(0),
            ),
            const SizedBox(width: 8),
            _StoryTopPill(
              icon: Icons.queue_music_rounded,
              label: '详情与队列',
              active:
                  _ctr.isRightDrawerOpen.value &&
                  _ctr.rightDrawerTab.value == 1,
              accent: cs.primary,
              onTap: () => _ctr.toggleRightDrawer(1),
            ),
            const SizedBox(width: 8),
          ],
          _StoryTopPill(
            icon: _ctr.onlyAudioMode.value
                ? Icons.headphones_rounded
                : Icons.headphones_outlined,
            label: _ctr.onlyAudioMode.value ? '切回画面' : '听视频',
            active: _ctr.onlyAudioMode.value,
            accent: cs.primary,
            onTap: _ctr.toggleOnlyAudio,
          ),
          const SizedBox(width: 8),
          _StoryTopPill(
            icon: Icons.picture_in_picture_rounded,
            label: '应用内小窗',
            onTap: () => _ctr.enterStoryInAppPip(MediaQuery.sizeOf(context)),
          ),
          const SizedBox(width: 8),
          _StoryTopPill(
            icon: Icons.picture_in_picture_alt_rounded,
            label: '画中画',
            onTap: _ctr.enterStoryPip,
          ),
          const SizedBox(width: 6),
          Tooltip(
            message: '更多控制与二级功能',
            child: IconButton(
              visualDensity: VisualDensity.compact,
              onPressed: () => _showMoreSettingsSheet(context, cs),
              icon: DesignThemeIcon(
                role: AppIconRole.moreHoriz,
                color: cs.onSurface,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPcRightDrawer(
    BuildContext context,
    ThemeData theme,
    ColorScheme cs,
    AppDesignTokens tokens, {
    required bool isDark,
  }) {
    final tabIdx = _ctr.rightDrawerTab.value;
    final item = _ctr.currentItem;
    final replyCountText = item != null
        ? ' (${NumUtils.numFormat(item.reply)})'
        : '';

    return DecoratedBox(
      decoration: BoxDecoration(
        color: tokens.sidebarColor.withValues(alpha: isDark ? 0.96 : 0.98),
      ),
      child: Column(
        children: [
          Container(
            height: 48,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            decoration: BoxDecoration(
              color: tokens.cardColor,
              border: Border(
                bottom: BorderSide(color: tokens.hairlineColor),
              ),
            ),
            child: Row(
              children: [
                DesignChoiceChip(
                  selected: tabIdx == 0,
                  label: Text('评论区$replyCountText'),
                  onSelected: (_) {
                    _ctr.rightDrawerTab.value = 0;
                    _syncPcReplySubject();
                  },
                ),
                const SizedBox(width: 8),
                DesignChoiceChip(
                  selected: tabIdx == 1,
                  label: Text('详情与队列 (${_ctr.items.length})'),
                  onSelected: (_) => _ctr.rightDrawerTab.value = 1,
                ),
                const Spacer(),
                IconButton(
                  tooltip: '关闭右侧栏 (R)',
                  onPressed: () => _ctr.isRightDrawerOpen.value = false,
                  icon: const DesignThemeIcon(
                    role: AppIconRole.close,
                    size: 20,
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: tabIdx == 0
                ? StoryReplyPanel(
                    controller: _ensurePcReplyController(),
                    heroTag: _pcReplyTag,
                    isSidePanel: true,
                    onClose: null,
                  )
                : _buildPcInfoAndQueueTab(context, theme, cs),
          ),
        ],
      ),
    );
  }

  Widget _buildPcInfoAndQueueTab(
    BuildContext context,
    ThemeData theme,
    ColorScheme cs,
  ) {
    return Obx(() {
      final idx = _ctr.currentIndex.value;
      final item = _ctr.currentItem;
      final list = _ctr.items;
      return ListView(
        padding: const EdgeInsets.all(14),
        children: [
          if (item != null) ...[
            Row(
              children: [
                NetworkImgLayer(
                  width: 42,
                  height: 42,
                  type: ImageType.avatar,
                  src: item.ownerFace,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        item.ownerName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        'UID ${item.ownerMid} · ${item.bvid.isNotEmpty ? item.bvid : IdUtils.av2bv(item.aid)}',
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                if (item.ownerMid > 0)
                  FilledButton.tonalIcon(
                    onPressed: () => _ctr.toggleFollow(idx),
                    icon: DesignThemeIcon(
                      role: item.isFollowed
                          ? AppIconRole.check
                          : AppIconRole.add,
                      size: 16,
                    ),
                    label: Text(item.isFollowed ? '已关注' : '关注'),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              item.title,
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w700,
                height: 1.38,
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                if (PartitionUtils.resolveDisplayName(
                      tid: item.tid,
                      tname: item.tname,
                    )
                    case final tname?)
                  VideoPartitionChip(
                    tname: tname,
                    tid: item.tid,
                    compact: false,
                  ),
                Chip(
                  visualDensity: VisualDensity.compact,
                  avatar: DesignThemeIcon.adapt(
                    const Icon(Icons.play_arrow_outlined, size: 15),
                  ),
                  label: Text('${NumUtils.numFormat(item.view)} 播放'),
                ),
                Chip(
                  visualDensity: VisualDensity.compact,
                  avatar: DesignThemeIcon.adapt(
                    const Icon(Icons.subtitles_outlined, size: 15),
                  ),
                  label: Text('${NumUtils.numFormat(item.danmaku)} 弹幕'),
                ),
                if (item.pubdate > 0)
                  Chip(
                    visualDensity: VisualDensity.compact,
                    label: Text(DateFormatUtils.dateFormat(item.pubdate)),
                  ),
              ],
            ),
            if (item.desc.trim().isNotEmpty) ...[
              const SizedBox(height: 10),
              Builder(
                builder: (ctx) {
                  final tokens = AppDesign.of(ctx);
                  return Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: tokens.elevatedFillColor,
                      borderRadius: BorderRadius.circular(tokens.controlRadius),
                    ),
                    child: SelectableText(
                      item.desc.trim(),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: cs.onSurfaceVariant,
                        height: 1.45,
                      ),
                    ),
                  );
                },
              ),
            ],
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: FilledButton.tonalIcon(
                    onPressed: () => _ctr.openStatsSheet(context, idx),
                    icon: DesignThemeIcon.adapt(
                      const Icon(Icons.analytics_outlined, size: 17),
                    ),
                    label: const Text('详细实时数据'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _ctr.openCurrentInTraditionalDetail,
                    icon: const DesignThemeIcon(
                      role: AppIconRole.openExternal,
                      size: 17,
                    ),
                    label: const Text('传统详情页'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Divider(color: AppDesign.of(context).hairlineColor),
            const SizedBox(height: 10),
          ],
          Text(
            '连播队列 (${list.length})',
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          for (int i = 0; i < list.length; i++)
            Builder(
              builder: (ctx) {
                final tokens = AppDesign.of(ctx);
                final qRadius = BorderRadius.circular(tokens.controlRadius);
                final thumbRadius = BorderRadius.circular(
                  tokens.isFluent ? 4.0 : 7.0,
                );
                return Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: InkWell(
                    borderRadius: qRadius,
                    onTap: () => _ctr.jumpToIndex(i),
                    child: Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: i == idx
                            ? cs.primaryContainer.withValues(alpha: 0.45)
                            : tokens.cardColor,
                        borderRadius: qRadius,
                        border: Border.all(
                          color: i == idx ? cs.primary : tokens.hairlineColor,
                        ),
                      ),
                      child: Row(
                        children: [
                          ClipRRect(
                            borderRadius: thumbRadius,
                        child: Stack(
                          children: [
                            NetworkImgLayer(
                              src: list[i].cover,
                              width: 92,
                              height: 58,
                            ),
                            if (i == idx)
                              Positioned(
                                left: 4,
                                top: 4,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 5,
                                    vertical: 1,
                                  ),
                                  decoration: BoxDecoration(
                                    color: cs.primary,
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                  child: Text(
                                    '当前',
                                    style: TextStyle(
                                      fontSize: 10,
                                      fontWeight: FontWeight.w700,
                                      color: cs.onPrimary,
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              list[i].title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodySmall?.copyWith(
                                fontWeight: i == idx
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              '@${list[i].ownerName} · ${_fmtDuration(Duration(seconds: list[i].duration))}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: cs.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
                );
              },
            ),
        ],
      );
    });
  }

  Widget _buildShortcutOverlay(
    ColorScheme cs,
    AppDesignTokens tokens, {
    required bool isDark,
  }) {
    const shortcuts = [
      ('↑ / ↓ / W / S / 滚轮 / 拖拽', '丝滑切换上 / 下一条短视频'),
      ('Space / 单击画面', '播放 / 暂停'),
      ('← / →', '快退 / 快进 5 秒'),
      ('长按画面', '临时 2.0x 倍速播放'),
      ('L / 双击画面', '点赞并触发粒子比心'),
      ('A', '切换「听视频」纯净音频碟片模式'),
      ('P', '开启 / 退出桌面或系统画中画'),
      ('R', '打开 / 收起 PC 评论侧边栏'),
      ('I', '打开 / 收起详情与连播队列'),
      ('D', '开启 / 关闭弹幕'),
      ('M', '静音 / 恢复声音'),
      ('C', '进入 / 退出纯净清屏'),
      ('Esc', '关闭帮助或一键切回传统页面'),
    ];
    return ColoredBox(
      color: Colors.black.withValues(alpha: isDark ? 0.62 : 0.36),
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: SizedBox(
            width: 440,
            child: Material(
              color: tokens.cardColor,
              shape: tokens.cardShape(
                radius: _storyPanelRadius(tokens),
                borderColor: tokens.hairlineColor,
                borderWidth: tokens.isFluent ? 1.0 : 0.8,
              ),
              clipBehavior: Clip.antiAlias,
              child: Padding(
                padding: const EdgeInsets.all(18),
                child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  DesignThemeIcon.adapt(
                    Icon(Icons.keyboard_outlined, color: cs.primary),
                  ),
                  const SizedBox(width: 8),
                  const Text(
                    'PC 短视频剧院快捷键',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                  ),
                  const Spacer(),
                  IconButton(
                    onPressed: () => _ctr.showShortcutsHelp.value = false,
                    icon: const DesignThemeIcon(role: AppIconRole.close),
                  ),
                ],
              ),
              const Divider(),
              for (final s in shortcuts)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: cs.primaryContainer,
                          borderRadius: BorderRadius.circular(
                            tokens.controlRadius,
                          ),
                        ),
                        child: Text(
                          s.$1,
                          style: TextStyle(
                            color: cs.onPrimaryContainer,
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          s.$2,
                          style: const TextStyle(fontSize: 13),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        ),
        ),
      ),
    );
  }

  // ==================== 移动端全屏沉浸布局 ====================

  Widget _buildMobileTheater(
    BuildContext context,
    ColorScheme cs,
    BoxConstraints constraints,
  ) {
    final stageWidth = constraints.maxWidth;
    final stageHeight = constraints.maxHeight;

    return ColoredBox(
      color: Colors.black,
      child: Stack(
        fit: StackFit.expand,
        children: [
        _buildStageBody(
          context,
          cs,
          Size(stageWidth, stageHeight),
          isDesktop: false,
        ),
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: SafeArea(
            bottom: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(10, 10, 10, 4),
              child: Obx(() {
                if (_ctr.isCleanMode.value) {
                  return Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      _StoryTopPill(
                        icon: Icons.visibility_outlined,
                        label: '退出清屏',
                        accent: cs.primary,
                        onVideoSurface: true,
                        onTap: _ctr.toggleCleanMode,
                      ),
                    ],
                  );
                }
                final compactTopBar = stageWidth < 420;
                return Row(
                  children: [
                    _StoryTopPill(
                      icon: Icons.arrow_back_rounded,
                      label: compactTopBar ? '返回' : '切回传统页面',
                      accent: cs.primary,
                      onVideoSurface: true,
                      onTap: _ctr.switchBackToTraditional,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Align(
                        alignment: Alignment.centerRight,
                        child: SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          reverse: true,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              _StoryTopPill(
                                icon: Icons.headphones_rounded,
                                label: _ctr.onlyAudioMode.value
                                    ? '切回画面'
                                    : '听视频',
                                active: _ctr.onlyAudioMode.value,
                                accent: cs.primary,
                                onVideoSurface: true,
                                onTap: _ctr.toggleOnlyAudio,
                              ),
                              const SizedBox(width: 6),
                              if (_ctr.activeQualityLabel.value.isNotEmpty) ...[
                                _StoryTopPill(
                                  icon: Icons.hd_outlined,
                                  label: _ctr.activeQualityLabel.value,
                                  onVideoSurface: true,
                                  onTap: () => _showQualityPicker(context),
                                ),
                                const SizedBox(width: 6),
                              ],
                              _StoryTopPill(
                                icon: Icons.more_horiz_rounded,
                                label: '更多',
                                onVideoSurface: true,
                                onTap: () =>
                                    _showMoreSettingsSheet(context, cs),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                );
              }),
            ),
          ),
        ),
      ],
      ),
    );
  }

  Widget _buildAmbientBackdrop(
    BoxConstraints constraints,
    AppDesignTokens tokens, {
    required bool isDark,
  }) {
    return Obx(() {
      final cur = _ctr.currentItem;
      final theaterBg = tokens.canvasColor;
      final base = ColoredBox(color: theaterBg);
      if (cur == null || cur.cover.isEmpty) return base;
      final coverOpacity = isDark
          ? (tokens.isMaterial ? 0.22 : 0.16)
          : (tokens.isMaterial ? 0.12 : 0.08);
      return RepaintBoundary(
        child: Stack(
          fit: StackFit.expand,
          children: [
            Opacity(
              opacity: coverOpacity,
              child: NetworkImgLayer(
                src: cur.cover,
                width: constraints.maxWidth,
                height: constraints.maxHeight,
                cacheMaxDimension: 480,
                fit: BoxFit.cover,
              ),
            ),
            ColoredBox(color: theaterBg.withValues(alpha: isDark ? 0.80 : 0.86)),
          ],
        ),
      );
    });
  }

  Widget _buildStageBody(
    BuildContext context,
    ColorScheme cs,
    Size stageSize, {
    required bool isDesktop,
  }) {
    return Obx(() {
      if (_ctr.isLoading.value) {
        return Center(child: CircularProgressIndicator(color: cs.primary));
      }
      if (_ctr.errorMsg.value != null && _ctr.items.isEmpty) {
        return _buildEmptyError(cs);
      }
      return _buildTheaterStage(context, cs, stageSize, isDesktop: isDesktop);
    });
  }

  Widget _buildEmptyError(ColorScheme cs) {
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          DesignThemeIcon.adapt(
            Icon(Icons.smart_display_outlined, size: 52, color: cs.primary),
          ),
          const SizedBox(height: 12),
          Text(
            _ctr.errorMsg.value ?? '暂无可播放短视频',
            textAlign: TextAlign.center,
            style: const TextStyle(color: Colors.white70),
          ),
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: _ctr.loadInitial,
            icon: const DesignThemeIcon(role: AppIconRole.refresh),
            label: const Text('重试加载'),
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: _ctr.switchBackToTraditional,
            icon: DesignThemeIcon.adapt(const Icon(Icons.view_quilt_outlined)),
            label: const Text('切回传统页面'),
          ),
        ],
      ),
    );
  }

  Widget _buildTheaterStage(
    BuildContext context,
    ColorScheme cs,
    Size stageSize, {
    required bool isDesktop,
  }) {
    final scrollBehavior = ScrollConfiguration.of(context).copyWith(
      dragDevices: const {
        PointerDeviceKind.touch,
        PointerDeviceKind.mouse,
        PointerDeviceKind.trackpad,
        PointerDeviceKind.stylus,
      },
      scrollbars: false,
    );

    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerSignal: _handlePointerSignal,
      child: Stack(
        fit: StackFit.expand,
        children: [
          // 1. 单例视频表面（与 videoOwnerIndex 对应的页面同步垂直位移，杜绝上滑时画面静止残留与封面闪烁）
          Obx(() {
            final ownerIdx = _ctr.videoOwnerIndex.value;
            final audioOnly = _ctr.onlyAudioMode.value;
            final vc = _ctr.player?.rxVideoController.value;
            if (ownerIdx < 0 || audioOnly || vc == null) {
              return const SizedBox.shrink();
            }
            final flipX = _ctr.player?.flipX.value ?? false;
            final flipY = _ctr.player?.flipY.value ?? false;
            final quarterTurns =
                (((_ctr.player?.videoRotation.value ?? 0) ~/ 90) % 4 + 4) % 4;
            final videoChild = Transform.flip(
              flipX: flipX,
              flipY: flipY,
              child: RotatedBox(
                quarterTurns: quarterTurns,
                child: Video(
                  controller: vc,
                  fit: BoxFit.contain,
                  controls: NoVideoControls,
                ),
              ),
            );
            return Positioned.fill(
              child: ClipRect(
                child: AnimatedBuilder(
                  animation: _ctr.pageController,
                  child: videoChild,
                  builder: (_, child) {
                    final page = _currentScrollPage();
                    final pageH = _currentPageViewportHeight(stageSize.height);
                    return Transform.translate(
                      offset: Offset(0, (ownerIdx - page) * pageH),
                      child: child,
                    );
                  },
                ),
              ),
            );
          }),

          // 2. PiliPlus 弹幕层（严格绑定 videoOwnerIndex / videoOwnerCid，随视频一同滑出）
          Obx(() {
            final ownerIdx = _ctr.videoOwnerIndex.value;
            final cid = _ctr.videoOwnerCid.value;
            final player = _ctr.player;
            if (!_ctr.showDanmaku.value ||
                _ctr.isCleanMode.value ||
                _ctr.onlyAudioMode.value ||
                player == null ||
                ownerIdx < 0 ||
                cid <= 0) {
              return const SizedBox.shrink();
            }
            final dmChild = Padding(
              padding: EdgeInsets.only(top: isDesktop ? 16 : 56),
              child: Align(
                alignment: Alignment.topCenter,
                child: SizedBox(
                  width: stageSize.width,
                  height: stageSize.height * 0.45,
                  child: IgnorePointer(
                    child: PlDanmaku(
                      key: ValueKey('story_dm_$cid'),
                      cid: cid,
                      playerController: player,
                      isFullScreen: false,
                      isFileSource: false,
                      size: Size(stageSize.width, stageSize.height * 0.45),
                    ),
                  ),
                ),
              ),
            );
            return Positioned.fill(
              child: ClipRect(
                child: AnimatedBuilder(
                  animation: _ctr.pageController,
                  child: dmChild,
                  builder: (_, child) {
                    final page = _currentScrollPage();
                    final pageH = _currentPageViewportHeight(stageSize.height);
                    return Transform.translate(
                      offset: Offset(0, (ownerIdx - page) * pageH),
                      child: child,
                    );
                  },
                ),
              ),
            );
          }),

          // 3. 丝滑切流 PageView（相对起滑页判定翻页 + 像素同步画面 + 无缝封面）
          NotificationListener<ScrollNotification>(
            onNotification: (n) {
              if (n.depth != 0) return false;
              if (n is ScrollStartNotification) {
                if (n.dragDetails != null &&
                    n.metrics.viewportDimension > 0) {
                  _dragOrigin.page =
                      (n.metrics.pixels / n.metrics.viewportDimension)
                          .roundToDouble();
                }
                _ctr.setScrollingPage(true);
              } else if (n is ScrollEndNotification) {
                _dragOrigin.page = null;
                _ctr.setScrollingPage(false);
                if (_rotationAnchor == null && _ctr.items.isNotEmpty) {
                  final settled = _currentScrollPage().round().clamp(
                    0,
                    _ctr.items.length - 1,
                  );
                  if (settled != _ctr.currentIndex.value) {
                    _ctr.onPageChanged(settled);
                  }
                }
              }
              return false;
            },
            child: ScrollConfiguration(
              behavior: scrollBehavior,
              child: PageView.builder(
                controller: _ctr.pageController,
                scrollDirection: Axis.vertical,
                pageSnapping: false,
                dragStartBehavior: DragStartBehavior.start,
                scrollBehavior: scrollBehavior,
                physics: _StoryPageScrollPhysics(
                  parent: const AlwaysScrollableScrollPhysics(),
                  originHolder: _dragOrigin,
                ),
                itemCount: _ctr.items.length,
                onPageChanged: (index) {
                  // Commit active item only on settle to avoid mid-drag double reload/pause.
                  if (!_ctr.isScrollingPage.value &&
                      _rotationAnchor == null &&
                      index != _ctr.currentIndex.value) {
                    _ctr.onPageChanged(index);
                  }
                },
                itemBuilder: (ctx, index) => Listener(
                  behavior: HitTestBehavior.translucent,
                  onPointerSignal: _handlePointerSignal,
                  child: _StorySlideOverlay(
                    ctr: _ctr,
                    item: _ctr.items[index],
                    index: index,
                    cs: cs,
                    stageSize: stageSize,
                    isDesktop: isDesktop,
                    fmtDuration: _fmtDuration,
                    onPickSpeed: () => _showSpeedPicker(context, cs),
                    onPickQuality: () => _showQualityPicker(context),
                    onSendDanmaku: () => _showSendDanmakuDialog(context),
                  ),
                ),
              ),
            ),
          ),

          // 4. 双击红心粒子动效
          Obx(() {
            final tick = _ctr.heartBurstTick.value;
            if (tick == 0) return const SizedBox.shrink();
            return _DoubleTapHeartOverlay(
              key: ValueKey('heart_$tick'),
              color: cs.primary,
              globalPosition: _ctr.heartBurstOffset.value,
            );
          }),

          // 5. 一键三连 / 投币高光爆发动画
          Obx(() {
            final tick = _ctr.tripleBurstTick.value;
            if (tick == 0) return const SizedBox.shrink();
            return _TripleBurstOverlay(
              key: ValueKey('triple_$tick'),
              accent: cs.primary,
            );
          }),
          Obx(() {
            final tick = _ctr.coinBurstTick.value;
            if (tick == 0) return const SizedBox.shrink();
            return _CoinBurstOverlay(
              key: ValueKey('coin_$tick'),
              accent: const Color(0xFFFFB74D),
            );
          }),

          // 6. 首尾切流轻提示
          Obx(() {
            final tip = _ctr.edgeToast.value;
            if (tip == null || tip.isEmpty) return const SizedBox.shrink();
            return Positioned(
              top: isDesktop ? 16 : 64,
              left: 0,
              right: 0,
              child: IgnorePointer(
                child: Center(
                  child: _StoryEdgeToast(
                    key: ValueKey(tip),
                    tip: tip,
                    onEnd: () {
                      if (_ctr.edgeToast.value == tip) {
                        _ctr.edgeToast.value = null;
                      }
                    },
                  ),
                ),
              ),
            );
          }),
        ],
      ),
    );
  }

  Widget _buildDesktopSideRail(
    BuildContext context,
    ColorScheme cs,
    AppDesignTokens tokens, {
    required bool isDark,
  }) {
    return Obx(() {
      final hasPrev = _ctr.canGoPrevious;
      final hasNext = _ctr.canGoNext;
      final idx = _ctr.currentIndex.value;
      final cur = idx + 1;
      final total = _ctr.items.length;
      final item = _ctr.currentItem;
      final isLater = item != null && _ctr.isWatchLater(item.aid);
      final navBtnShape = _storyActionTileShape(
        tokens,
        side: tokens.isFluent
            ? BorderSide(color: tokens.hairlineColor)
            : BorderSide.none,
      );

      return SingleChildScrollView(
        child: Container(
          width: 72,
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
          decoration: ShapeDecoration(
            color: tokens.cardColor.withValues(alpha: isDark ? 0.92 : 0.96),
            shape: tokens.cardShape(
              radius: _storyPanelRadius(tokens),
              borderColor: tokens.hairlineColor,
              borderWidth: tokens.isFluent ? 1.0 : (isDark ? 0.8 : 1.0),
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Tooltip(
                message: '上一条 (↑ / W / 滚轮上)',
                child: IconButton.filledTonal(
                  style: IconButton.styleFrom(
                    minimumSize: const Size(36, 36),
                    padding: EdgeInsets.zero,
                    backgroundColor: tokens.elevatedFillColor,
                    foregroundColor: cs.onSurface,
                    shape: navBtnShape,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  iconSize: 20,
                  onPressed: hasPrev ? _ctr.previousPage : null,
                  icon: DesignThemeIcon.adapt(
                    const Icon(Icons.keyboard_arrow_up_rounded),
                  ),
                ),
              ),
              const SizedBox(height: 4),
              Text(
                '$cur/$total',
                style: TextStyle(
                  color: cs.onSurfaceVariant,
                  fontSize: 10.5,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              const SizedBox(height: 4),
              Tooltip(
                message: '下一条 (↓ / S / 滚轮下)',
                child: IconButton.filledTonal(
                  style: IconButton.styleFrom(
                    minimumSize: const Size(36, 36),
                    padding: EdgeInsets.zero,
                    backgroundColor: tokens.elevatedFillColor,
                    foregroundColor: cs.onSurface,
                    shape: navBtnShape,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  iconSize: 20,
                  onPressed: hasNext ? _ctr.nextPage : null,
                  icon: DesignThemeIcon.adapt(
                    const Icon(Icons.keyboard_arrow_down_rounded),
                  ),
                ),
              ),
              if (item != null) ...[
                Divider(height: 16, color: tokens.hairlineColor),
                _StoryRailAvatarBtn(
                  item: item,
                  accent: cs.primary,
                  onVideo: false,
                  onTapAvatar: () {
                    if (item.ownerMid > 0) {
                      Get.toNamed('/member?mid=${item.ownerMid}');
                    }
                  },
                  onTapFollow: () => _ctr.toggleFollow(idx),
                ),
                const SizedBox(height: 12),
                _StoryLikeTripleBtn(
                  active: item.isLiked,
                  label: NumUtils.numFormat(item.like),
                  accent: cs.primary,
                  compact: true,
                  onVideo: false,
                  onTap: () => _ctr.toggleLike(idx),
                  onTriple: () => _ctr.giveTriple(idx),
                ),
                const SizedBox(height: 6),
                _AnimatedStoryActionBtn(
                  icon: FontAwesomeIcons.b,
                  activeIcon: FontAwesomeIcons.b,
                  active: item.isCoined,
                  accent: cs.primary,
                  compact: true,
                  onVideo: false,
                  label: NumUtils.numFormat(item.coin),
                  onTap: () => _ctr.openCoinDialog(context, idx),
                ),
                const SizedBox(height: 6),
                _AnimatedStoryActionBtn(
                  icon: FontAwesomeIcons.star,
                  activeIcon: FontAwesomeIcons.solidStar,
                  active: item.isFav,
                  accent: cs.primary,
                  compact: true,
                  onVideo: false,
                  label: NumUtils.numFormat(item.favorite),
                  onTap: () => _ctr.openFavDialog(context, idx),
                ),
                const SizedBox(height: 6),
                _AnimatedStoryActionBtn(
                  icon: FontAwesomeIcons.comment,
                  activeIcon: FontAwesomeIcons.solidComment,
                  active:
                      _ctr.isRightDrawerOpen.value &&
                      _ctr.rightDrawerTab.value == 0,
                  accent: cs.primary,
                  compact: true,
                  onVideo: false,
                  label: NumUtils.numFormat(item.reply),
                  onTap: () => _ctr.openComments(context, idx),
                ),
                const SizedBox(height: 6),
                _AnimatedStoryActionBtn(
                  icon: FontAwesomeIcons.clock,
                  activeIcon: FontAwesomeIcons.solidClock,
                  active: isLater,
                  accent: cs.primary,
                  compact: true,
                  onVideo: false,
                  label: isLater ? '已加' : '稍后',
                  onTap: () => _ctr.addWatchLater(idx),
                ),
                const SizedBox(height: 6),
                _AnimatedStoryActionBtn(
                  icon: FontAwesomeIcons.shareFromSquare,
                  activeIcon: FontAwesomeIcons.shareFromSquare,
                  accent: cs.primary,
                  compact: true,
                  onVideo: false,
                  label: item.share > 0 ? NumUtils.numFormat(item.share) : '分享',
                  onTap: () => _ctr.shareCurrent(idx, context),
                ),
                const SizedBox(height: 6),
                _AnimatedStoryActionBtn(
                  icon: Icons.more_horiz_rounded,
                  activeIcon: Icons.more_horiz_rounded,
                  accent: cs.primary,
                  compact: true,
                  onVideo: false,
                  label: '更多',
                  onTap: () => _showMoreSettingsSheet(context, cs),
                ),
                const SizedBox(height: 10),
                _SpinningVinylDisc(
                  faceUrl: item.ownerFace.isNotEmpty
                      ? item.ownerFace
                      : item.cover,
                  isPlaying: _ctr.enablePlayer && _ctr.isPlaying.value,
                  accent: cs.primary,
                  size: 38,
                  onTap: _ctr.toggleOnlyAudio,
                ),
              ],
            ],
          ),
        ),
      );
    });
  }
}

class _StoryRailAvatarBtn extends StatelessWidget {
  const _StoryRailAvatarBtn({
    required this.item,
    required this.accent,
    required this.onTapAvatar,
    required this.onTapFollow,
    this.onVideo = true,
  });

  final StoryItem item;
  final Color accent;
  final VoidCallback onTapAvatar;
  final VoidCallback onTapFollow;
  final bool onVideo;

  @override
  Widget build(BuildContext context) {
    final tokens = AppDesign.of(context);
    final cs = Theme.of(context).colorScheme;
    return GestureDetector(
      onTap: onTapAvatar,
      child: Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.bottomCenter,
        children: [
          Container(
            decoration: BoxDecoration(
              color: onVideo ? Colors.white10 : tokens.elevatedFillColor,
              shape: BoxShape.circle,
              border: Border.all(
                color: onVideo ? Colors.white70 : cs.outlineVariant,
                width: 1.5,
              ),
            ),
            child: NetworkImgLayer(
              width: 38,
              height: 38,
              type: ImageType.avatar,
              src: item.ownerFace,
            ),
          ),
          if (!item.isFollowed && item.ownerMid > 0)
            Positioned(
              bottom: -7,
              child: GestureDetector(
                onTap: onTapFollow,
                child: Container(
                  width: 18,
                  height: 18,
                  decoration: BoxDecoration(
                    color: accent,
                    shape: BoxShape.circle,
                  ),
                  child: DesignThemeIcon(
                    role: AppIconRole.add,
                    size: 12,
                    color:
                        ThemeData.estimateBrightnessForColor(accent) ==
                            Brightness.dark
                        ? Colors.white
                        : Colors.black87,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _StoryTopPill extends StatelessWidget {
  const _StoryTopPill({
    required this.icon,
    required this.label,
    required this.onTap,
    this.active = false,
    this.accent,
    this.onVideoSurface = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool active;
  final Color? accent;
  final bool onVideoSurface;

  @override
  Widget build(BuildContext context) {
    final tokens = AppDesign.of(context);
    final cs = Theme.of(context).colorScheme;
    final resolvedAccent = accent ?? cs.primary;
    final Color bg;
    final Color border;
    final Color fg;
    if (onVideoSurface) {
      bg = active
          ? resolvedAccent.withValues(alpha: 0.30)
          : Colors.black.withValues(alpha: 0.56);
      border = active ? resolvedAccent : Colors.white24;
      fg = Colors.white;
    } else {
      bg = active
          ? cs.primaryContainer
          : (tokens.isMaterial ? tokens.elevatedFillColor : tokens.cardColor);
      border = active ? resolvedAccent.withValues(alpha: 0.65) : tokens.hairlineColor;
      fg = active ? cs.onPrimaryContainer : cs.onSurface;
    }
    final shape = _storyPillShape(
      tokens,
      side: BorderSide(color: border, width: tokens.isFluent ? 1.0 : 0.9),
    );
    return Material(
      color: bg,
      shape: shape,
      child: InkWell(
        customBorder: shape,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              DesignThemeIcon.adapt(
                Icon(icon, size: 15, color: fg),
              ),
              const SizedBox(width: 4),
              Text(
                label,
                style: TextStyle(
                  color: fg,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _StorySlideOverlay extends StatelessWidget {
  const _StorySlideOverlay({
    required this.ctr,
    required this.item,
    required this.index,
    required this.cs,
    required this.stageSize,
    required this.isDesktop,
    required this.fmtDuration,
    required this.onPickSpeed,
    required this.onPickQuality,
    required this.onSendDanmaku,
  });

  final StoryController ctr;
  final StoryItem item;
  final int index;
  final ColorScheme cs;
  final Size stageSize;
  final bool isDesktop;
  final String Function(Duration) fmtDuration;
  final VoidCallback onPickSpeed;
  final VoidCallback onPickQuality;
  final VoidCallback onSendDanmaku;

  @override
  Widget build(BuildContext context) {
    final tokens = AppDesign.of(context);
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onTap: ctr.togglePlayPause,
      onDoubleTapDown: (details) =>
          ctr.triggerDoubleTapLike(index, details.globalPosition),
      onLongPressStart: (_) {
        if (!ctr.isScrollingPage.value) {
          ctr.startTempSpeed(2.0);
        }
      },
      onLongPressEnd: (_) => ctr.endTempSpeed(),
      onLongPressCancel: ctr.endTempSpeed,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (item.displayCover.isNotEmpty)
            Obx(() {
              final isCurrent = ctr.currentIndex.value == index;
              final isVideoOwner = ctr.videoOwnerIndex.value == index;
              final hasVideoSurface =
                  ctr.player?.rxVideoController.value != null;
              // 不再依赖 isScrollingPage，杜绝拖动时播放画面闪出半透明封面重影；
              // 切回封面瞬时遮挡（0ms），新视频首帧就绪后再平滑淡出揭幕。
              final showCover =
                  !isVideoOwner ||
                  ctr.onlyAudioMode.value ||
                  !hasVideoSurface ||
                  (isCurrent &&
                      (ctr.isBuffering.value || ctr.playError.value != null));
              return IgnorePointer(
                child: AnimatedOpacity(
                  opacity: showCover ? 1.0 : 0.0,
                  duration: showCover || AppMotion.isReduced
                      ? Duration.zero
                      : const Duration(milliseconds: 180),
                  curve: Curves.easeOutCubic,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      NetworkImgLayer(
                        src: item.displayCover,
                        width: stageSize.width,
                        height: stageSize.height,
                        fit: BoxFit.contain,
                      ),
                      if (isCurrent && ctr.onlyAudioMode.value)
                        ColoredBox(
                          color: Colors.black.withValues(alpha: 0.56),
                        ),
                    ],
                  ),
                ),
              );
            }),

          Obx(
            () => ctr.isCleanMode.value
                ? const SizedBox.shrink()
                : const IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            Color(0x55000000),
                            Colors.transparent,
                            Colors.transparent,
                            Color(0xD9000000),
                          ],
                          stops: [0.0, 0.14, 0.56, 1.0],
                        ),
                      ),
                    ),
                  ),
          ),

          // 听视频模式中央旋转黑胶碟盘
          Obx(() {
            final showVinyl =
                ctr.currentIndex.value == index && ctr.onlyAudioMode.value;
            if (!showVinyl) return const SizedBox.shrink();
            return Center(
              child: GestureDetector(
                onTap: ctr.toggleOnlyAudio,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _SpinningVinylDisc(
                      faceUrl: item.ownerFace.isNotEmpty
                          ? item.ownerFace
                          : item.cover,
                      isPlaying: ctr.enablePlayer && ctr.isPlaying.value,
                      accent: cs.primary,
                      size: 136,
                      onTap: ctr.togglePlayPause,
                    ),
                    const SizedBox(height: 14),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 6,
                      ),
                      decoration: ShapeDecoration(
                        color: Colors.black.withValues(alpha: 0.65),
                        shape: _storyPillShape(
                          tokens,
                          side: BorderSide(
                            color: cs.primary.withValues(alpha: 0.6),
                          ),
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          DesignThemeIcon(
                            role: AppIconRole.headphones,
                            size: 14,
                            color: cs.primary,
                          ),
                          const SizedBox(width: 6),
                          const Text(
                            '正在听视频 · 点击切回画面',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            );
          }),

          // 中央状态提示（2x / 暂停 / 缓冲 / 错误重试）
          Obx(() {
            if (ctr.currentIndex.value != index) {
              return const SizedBox.shrink();
            }
            if (ctr.isTempSpeedActive.value) {
              return Align(
                alignment: Alignment.topCenter,
                child: SafeArea(
                  child: Container(
                    margin: const EdgeInsets.only(top: 56),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 6,
                    ),
                    decoration: ShapeDecoration(
                      color: cs.primary.withValues(alpha: 0.88),
                      shape: _storyPillShape(tokens, side: BorderSide.none),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        DesignThemeIcon(
                          icon: Icons.fast_forward_rounded,
                          size: 15,
                          color: cs.onPrimary,
                        ),
                        const SizedBox(width: 5),
                        Text(
                          '2.0x 倍速快进中',
                          style: TextStyle(
                            color: cs.onPrimary,
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            }
            if (ctr.playError.value != null) {
              return Center(
                child: Container(
                  padding: const EdgeInsets.all(16),
                  decoration: ShapeDecoration(
                    color: Colors.black.withValues(alpha: 0.74),
                    shape: tokens.cardShape(
                      radius: _storyPanelRadius(tokens),
                      borderColor: Colors.white12,
                      borderWidth: 1.0,
                    ),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const DesignThemeIcon(
                        role: AppIconRole.error,
                        color: Colors.white70,
                        size: 32,
                      ),
                      const SizedBox(height: 8),
                      Text(
                        ctr.playError.value!,
                        style: const TextStyle(
                          color: Colors.white70,
                          fontSize: 12.5,
                        ),
                      ),
                      const SizedBox(height: 10),
                      FilledButton.tonalIcon(
                        onPressed: ctr.retryCurrent,
                        icon: const DesignThemeIcon(
                          role: AppIconRole.refresh,
                          size: 16,
                        ),
                        label: const Text('重试播放'),
                      ),
                    ],
                  ),
                ),
              );
            }
            Widget statusChild = const SizedBox.shrink();
            if (ctr.isPausedByUser.value && !ctr.onlyAudioMode.value) {
              statusChild = Container(
                key: const ValueKey('story_paused'),
                width: 72,
                height: 72,
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.46),
                  shape: BoxShape.circle,
                  border: Border.all(color: Colors.white24, width: 1.2),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.35),
                      blurRadius: 16,
                    ),
                  ],
                ),
                child: const DesignThemeIcon(
                  role: AppIconRole.play,
                  selected: true,
                  size: 48,
                  color: Colors.white,
                ),
              );
            } else if (ctr.isBuffering.value && ctr.enablePlayer) {
              statusChild = SizedBox(
                key: const ValueKey('story_buffering'),
                width: 34,
                height: 34,
                child: CircularProgressIndicator(
                  strokeWidth: 2.5,
                  color: cs.primary,
                ),
              );
            }
            return Center(
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 180),
                switchInCurve: Curves.easeOutBack,
                switchOutCurve: Curves.easeIn,
                transitionBuilder: (child, anim) => ScaleTransition(
                  scale: Tween<double>(begin: 0.78, end: 1.0).animate(anim),
                  child: FadeTransition(opacity: anim, child: child),
                ),
                child: statusChild,
              ),
            );
          }),

          Obx(() {
            if (ctr.isCleanMode.value) return const SizedBox.shrink();
            return Stack(
              fit: StackFit.expand,
              children: [
                if (!isDesktop)
                  Positioned(
                    right: 12,
                    top: 62,
                    bottom: 84,
                    child: SafeArea(
                      top: false,
                      left: false,
                      bottom: false,
                      child: Align(
                        alignment: Alignment.bottomCenter,
                        child: SingleChildScrollView(
                          child: _buildMobileActionColumn(context),
                        ),
                      ),
                    ),
                  ),
                Positioned(
                  left: 14,
                  right: isDesktop ? 14 : 78,
                  bottom: isDesktop ? 10 : 14,
                  child: SafeArea(
                    top: false,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: GestureDetector(
                                onTap: item.ownerMid > 0
                                    ? () => Get.toNamed(
                                        '/member?mid=${item.ownerMid}',
                                      )
                                    : null,
                                child: Text(
                                  '@${item.ownerName}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 15,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ),
                            if (PartitionUtils.resolveDisplayName(
                                  tid: item.tid,
                                  tname: item.tname,
                                )
                                case final resolvedTname?) ...[
                              const SizedBox(width: 8),
                              VideoPartitionChip(
                                tname: resolvedTname,
                                tid: item.tid,
                                compact: true,
                              ),
                            ],
                          ],
                        ),
                        const SizedBox(height: 5),
                        Text(
                          item.title,
                          maxLines: isDesktop ? 2 : 3,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 13.5,
                            height: 1.32,
                          ),
                        ),
                        if (item.rcmdReason != null &&
                            item.rcmdReason!.isNotEmpty) ...[
                          const SizedBox(height: 4),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: cs.primary.withValues(alpha: 0.78),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              item.rcmdReason!,
                              style: TextStyle(
                                color: cs.onPrimary,
                                fontSize: 11,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                        ],
                        const SizedBox(height: 6),
                        if (isDesktop)
                          _buildDesktopBottomDock(context)
                        else
                          _buildMobileProgressRow(context),
                      ],
                    ),
                  ),
                ),
              ],
            );
          }),
        ],
      ),
    );
  }

  Widget _buildMobileActionColumn(BuildContext context) {
    final isLater = ctr.isWatchLater(item.aid);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        GestureDetector(
          onTap: () {
            if (item.ownerMid > 0) {
              Get.toNamed('/member?mid=${item.ownerMid}');
            }
          },
          child: Stack(
            clipBehavior: Clip.none,
            alignment: Alignment.bottomCenter,
            children: [
              Container(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: Colors.white, width: 1.5),
                ),
                child: NetworkImgLayer(
                  width: 44,
                  height: 44,
                  type: ImageType.avatar,
                  src: item.ownerFace,
                ),
              ),
              if (!item.isFollowed && item.ownerMid > 0)
                Positioned(
                  bottom: -8,
                  child: GestureDetector(
                    onTap: () => ctr.toggleFollow(index),
                    child: Container(
                      width: 20,
                      height: 20,
                      decoration: BoxDecoration(
                        color: cs.primary,
                        shape: BoxShape.circle,
                      ),
                      child: DesignThemeIcon(
                        role: AppIconRole.add,
                        size: 14,
                        color: cs.onPrimary,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        _StoryLikeTripleBtn(
          active: item.isLiked,
          label: NumUtils.numFormat(item.like),
          accent: cs.primary,
          onTap: () => ctr.toggleLike(index),
          onTriple: () => ctr.giveTriple(index),
        ),
        const SizedBox(height: 10),
        _AnimatedStoryActionBtn(
          icon: FontAwesomeIcons.b,
          activeIcon: FontAwesomeIcons.b,
          active: item.isCoined,
          accent: cs.primary,
          label: NumUtils.numFormat(item.coin),
          onTap: () => ctr.openCoinDialog(context, index),
        ),
        const SizedBox(height: 10),
        _AnimatedStoryActionBtn(
          icon: FontAwesomeIcons.star,
          activeIcon: FontAwesomeIcons.solidStar,
          active: item.isFav,
          accent: cs.primary,
          label: NumUtils.numFormat(item.favorite),
          onTap: () => ctr.openFavDialog(context, index),
        ),
        const SizedBox(height: 10),
        _AnimatedStoryActionBtn(
          icon: FontAwesomeIcons.comment,
          activeIcon: FontAwesomeIcons.solidComment,
          accent: cs.primary,
          label: NumUtils.numFormat(item.reply),
          onTap: () => ctr.openComments(context, index, forceModal: true),
        ),
        const SizedBox(height: 10),
        _AnimatedStoryActionBtn(
          icon: FontAwesomeIcons.clock,
          activeIcon: FontAwesomeIcons.solidClock,
          active: isLater,
          accent: cs.primary,
          label: isLater ? '已加' : '稍后',
          onTap: () => ctr.addWatchLater(index),
        ),
        const SizedBox(height: 10),
        _AnimatedStoryActionBtn(
          icon: FontAwesomeIcons.shareFromSquare,
          activeIcon: FontAwesomeIcons.shareFromSquare,
          accent: cs.primary,
          label: item.share > 0 ? NumUtils.numFormat(item.share) : '分享',
          onTap: () => ctr.shareCurrent(index, context),
        ),
        const SizedBox(height: 14),
        _SpinningVinylDisc(
          faceUrl: item.ownerFace.isNotEmpty ? item.ownerFace : item.cover,
          isPlaying: ctr.enablePlayer && ctr.isPlaying.value,
          accent: cs.primary,
          size: 38,
          onTap: ctr.toggleOnlyAudio,
        ),
      ],
    );
  }

  Widget _buildMobileProgressRow(BuildContext context) {
    return Obx(() {
      if (ctr.currentIndex.value != index) {
        return const SizedBox(height: 18);
      }
      final pos = ctr.position.value;
      final dur = ctr.duration.value;
      final ratio = dur.inMilliseconds > 0
          ? (pos.inMilliseconds / dur.inMilliseconds).clamp(0.0, 1.0)
          : 0.0;
      return Row(
        children: [
          Expanded(
            child: SliderTheme(
              data: SliderTheme.of(context).copyWith(
                trackHeight: 2.8,
                thumbShape: const RoundSliderThumbShape(
                  enabledThumbRadius: 5.5,
                ),
                overlayShape: const RoundSliderOverlayShape(
                  overlayRadius: 11,
                ),
                activeTrackColor: cs.primary,
                inactiveTrackColor: Colors.white24,
                thumbColor: Colors.white,
              ),
              child: Slider(
                value: ratio,
                onChanged: ctr.seekToRatio,
              ),
            ),
          ),
          const SizedBox(width: 6),
          Text(
            '${fmtDuration(pos)} / ${fmtDuration(dur)}',
            style: const TextStyle(color: Colors.white70, fontSize: 11),
          ),
          const SizedBox(width: 8),
          GestureDetector(
            onTap: onPickSpeed,
            child: Text(
              '${ctr.playbackSpeed.value}x',
              style: TextStyle(
                color: cs.primary,
                fontSize: 11,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      );
    });
  }

  Widget _buildDesktopBottomDock(BuildContext context) {
    return GestureDetector(
      onTap: () {}, // 拦截点击，避免触发画面播放暂停
      child: LayoutBuilder(
        builder: (context, dockConstraints) => Obx(() {
          if (ctr.currentIndex.value != index) {
            return const SizedBox(height: 44);
          }
          final pos = ctr.position.value;
          final dur = ctr.duration.value;
          final ratio = dur.inMilliseconds > 0
              ? (pos.inMilliseconds / dur.inMilliseconds).clamp(0.0, 1.0)
              : 0.0;
          final vol = ctr.isMuted.value ? 0.0 : ctr.volumeLevel.value;

          final compactDock = dockConstraints.maxWidth < 560;
        final btnSize = compactDock ? 28.0 : 34.0;
        final iconBtnStyle = IconButton.styleFrom(
          minimumSize: Size.square(btnSize),
          fixedSize: Size.square(btnSize),
          padding: EdgeInsets.zero,
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        );

        Widget buildScrubSlider() {
          return SliderTheme(
            data: SliderTheme.of(context).copyWith(
              trackHeight: 3.0,
              thumbShape: const RoundSliderThumbShape(
                enabledThumbRadius: 5.0,
              ),
              overlayShape: const RoundSliderOverlayShape(
                overlayRadius: 9,
              ),
              activeTrackColor: cs.primary,
              inactiveTrackColor: Colors.white24,
              thumbColor: Colors.white,
            ),
            child: Slider(
              value: ratio,
              onChanged: ctr.seekToRatio,
            ),
          );
        }

        final timeLabel = Text(
          '${fmtDuration(pos)} / ${fmtDuration(dur)}',
          style: const TextStyle(
            color: Colors.white70,
            fontSize: 11,
            fontFeatures: [FontFeature.tabularFigures()],
          ),
        );

        final playBtn = IconButton(
          tooltip: '播放 / 暂停 (Space)',
          style: iconBtnStyle,
          iconSize: 19,
          onPressed: ctr.togglePlayPause,
          icon: DesignThemeIcon.adapt(
            Icon(
              ctr.isPausedByUser.value
                  ? Icons.play_arrow_rounded
                  : Icons.pause_rounded,
              color: Colors.white,
            ),
          ),
        );

        final muteAndVolume = <Widget>[
          IconButton(
            tooltip: '静音 (M)',
            style: iconBtnStyle,
            iconSize: 17,
            onPressed: ctr.toggleMute,
            icon: DesignThemeIcon.adapt(
              Icon(
                ctr.isMuted.value || vol <= 0.01
                    ? Icons.volume_off_rounded
                    : Icons.volume_up_rounded,
                color: Colors.white,
              ),
            ),
          ),
          SizedBox(
            width: compactDock ? 50 : 68,
            child: SliderTheme(
              data: SliderTheme.of(context).copyWith(
                trackHeight: 2.2,
                thumbShape: const RoundSliderThumbShape(
                  enabledThumbRadius: 4.5,
                ),
                overlayShape: const RoundSliderOverlayShape(
                  overlayRadius: 8,
                ),
                activeTrackColor: Colors.white,
                inactiveTrackColor: Colors.white24,
                thumbColor: Colors.white,
              ),
              child: Slider(
                value: vol,
                onChanged: ctr.setVolumeLevel,
              ),
            ),
          ),
        ];

        final actionControls = <Widget>[
          if (compactDock)
            IconButton(
              tooltip: '发送弹幕',
              style: iconBtnStyle,
              iconSize: 17,
              onPressed: onSendDanmaku,
              icon: DesignThemeIcon.adapt(
                const Icon(
                  Icons.edit_note_rounded,
                  color: Colors.white,
                ),
              ),
            )
          else
            TextButton.icon(
              style: TextButton.styleFrom(
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(horizontal: 6),
                minimumSize: const Size(0, 30),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              onPressed: onSendDanmaku,
              icon: DesignThemeIcon.adapt(
                const Icon(Icons.edit_note_rounded, size: 16),
              ),
              label: const Text('发弹幕', style: TextStyle(fontSize: 11.5)),
            ),
          IconButton(
            tooltip: '弹幕开关 (D)',
            style: iconBtnStyle,
            iconSize: 17,
            onPressed: ctr.toggleDanmaku,
            icon: DesignThemeIcon.adapt(
              Icon(
                ctr.showDanmaku.value
                    ? Icons.subtitles_rounded
                    : Icons.subtitles_off_outlined,
                color: ctr.showDanmaku.value ? cs.primary : Colors.white60,
              ),
            ),
          ),
          TextButton(
            style: TextButton.styleFrom(
              foregroundColor: cs.primary,
              padding: EdgeInsets.symmetric(horizontal: compactDock ? 4 : 6),
              minimumSize: const Size(0, 28),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            onPressed: onPickSpeed,
            child: Text(
              '${ctr.playbackSpeed.value}x',
              style: const TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          if (ctr.activeQualityLabel.value.isNotEmpty)
            TextButton(
              style: TextButton.styleFrom(
                foregroundColor: Colors.white70,
                padding: const EdgeInsets.symmetric(horizontal: 4),
                minimumSize: const Size(0, 28),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              onPressed: onPickQuality,
              child: Text(
                ctr.activeQualityLabel.value,
                style: const TextStyle(fontSize: 11),
              ),
            ),
          IconButton(
            tooltip: '实时详细数据透视',
            style: iconBtnStyle,
            iconSize: 17,
            onPressed: () => ctr.openStatsSheet(context, index),
            icon: DesignThemeIcon.adapt(
              const Icon(
                Icons.analytics_outlined,
                color: Colors.white70,
              ),
            ),
          ),
        ];

        return Container(
          padding: const EdgeInsets.fromLTRB(8, 3, 8, 5),
          decoration: ShapeDecoration(
            color: Colors.black.withValues(alpha: 0.60),
            shape: AppDesign.of(context).cardShape(
              radius: AppDesign.of(context).isFluent
                  ? 6.0
                  : (AppDesign.of(context).isMiuix ? 14.0 : 12.0),
              borderColor: Colors.white12,
              borderWidth: 1.0,
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: compactDock
                ? [
                    Row(
                      children: [
                        playBtn,
                        Expanded(child: buildScrubSlider()),
                        const SizedBox(width: 4),
                        timeLabel,
                      ],
                    ),
                    Row(
                      children: [
                        ...muteAndVolume,
                        const SizedBox(width: 4),
                        Expanded(
                          child: Align(
                            alignment: Alignment.centerRight,
                            child: SingleChildScrollView(
                              scrollDirection: Axis.horizontal,
                              reverse: true,
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: actionControls,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ]
                : [
                    buildScrubSlider(),
                    Row(
                      children: [
                        playBtn,
                        timeLabel,
                        const SizedBox(width: 4),
                        ...muteAndVolume,
                        const SizedBox(width: 4),
                        Expanded(
                          child: Align(
                            alignment: Alignment.centerRight,
                            child: SingleChildScrollView(
                              scrollDirection: Axis.horizontal,
                              reverse: true,
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: actionControls,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
          ),
        );
      }),
      ),
    );
  }
}

class _DoubleTapHeartOverlay extends StatefulWidget {
  const _DoubleTapHeartOverlay({
    super.key,
    required this.color,
    this.globalPosition,
  });

  final Color color;
  final Offset? globalPosition;

  @override
  State<_DoubleTapHeartOverlay> createState() => _DoubleTapHeartOverlayState();
}

class _DoubleTapHeartOverlayState extends State<_DoubleTapHeartOverlay>
    with SingleTickerProviderStateMixin {
  late final AnimationController _anim;

  @override
  void initState() {
    super.initState();
    _anim = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 620),
    )..forward();
  }

  @override
  void dispose() {
    _anim.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final global = widget.globalPosition;
    final ownBox = context.findRenderObject() as RenderBox?;
    final renderBox = (ownBox != null && ownBox.hasSize)
        ? ownBox
        : context.findAncestorRenderObjectOfType<RenderBox>();
    Offset? local;
    if (global != null && renderBox != null && renderBox.hasSize) {
      local = renderBox.globalToLocal(global);
    }

    return IgnorePointer(
      child: RepaintBoundary(
        child: AnimatedBuilder(
          animation: _anim,
          builder: (_, _) {
            final v = _anim.value;
            final popScale = v < 0.25
                ? 0.5 + v * 3.0
                : 1.25 - (v - 0.25) * 0.25;
            final opacity = (1.0 - ((v - 0.45) / 0.55).clamp(0.0, 1.0)).clamp(
              0.0,
              1.0,
            );
            final ringScale = 0.6 + v * 1.4;
            final ringOpacity = (1.0 - v * 1.35).clamp(0.0, 0.7);
            final tilt = -0.14 * (1.0 - v);
            final burst = Transform.translate(
              offset: Offset(0, -v * 34),
              child: Stack(
                alignment: Alignment.center,
                children: [
                  Transform.scale(
                    scale: ringScale,
                    child: Container(
                      width: 82,
                      height: 82,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: widget.color.withValues(
                            alpha: (ringOpacity * opacity).clamp(0.0, 1.0),
                          ),
                          width: 2.5,
                        ),
                      ),
                    ),
                  ),
                  Transform.rotate(
                    angle: tilt,
                    child: Transform.scale(
                      scale: popScale,
                      child: DesignThemeIcon(
                        role: AppIconRole.heart,
                        selected: true,
                        size: 86,
                        color: widget.color.withValues(alpha: opacity),
                      ),
                    ),
                  ),
                ],
              ),
            );
            if (local == null) {
              return Center(child: burst);
            }
            return Stack(
              children: [
                Positioned(
                  left: local.dx - 50,
                  top: local.dy - 50,
                  child: burst,
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _StoryEdgeToast extends StatefulWidget {
  const _StoryEdgeToast({
    super.key,
    required this.tip,
    required this.onEnd,
  });

  final String tip;
  final VoidCallback onEnd;

  @override
  State<_StoryEdgeToast> createState() => _StoryEdgeToastState();
}

class _StoryEdgeToastState extends State<_StoryEdgeToast>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  late final Animation<double> _opacity;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    );
    _opacity = Tween<double>(begin: 1.0, end: 0.0).animate(_ctrl);
    _ctrl.addStatusListener((status) {
      if (status == AnimationStatus.completed) {
        widget.onEnd();
      }
    });
    _ctrl.forward();
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AppDesign.of(context);
    return FadeTransition(
      opacity: _opacity,
      child: RepaintBoundary(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          decoration: ShapeDecoration(
            color: Colors.black.withValues(alpha: 0.68),
            shape: _storyPillShape(
              tokens,
              side: const BorderSide(color: Colors.white24),
            ),
          ),
          child: Text(
            widget.tip,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ),
    );
  }
}

class _BurstRingPainter extends CustomPainter {
  _BurstRingPainter({
    required Animation<double> animation,
    required this.color,
  }) : _animation = animation,
       super(repaint: animation);

  final Animation<double> _animation;
  final Color color;
  final Paint _paint = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = 2.5;

  @override
  void paint(Canvas canvas, Size size) {
    final v = _animation.value;
    final ease = Curves.easeOutCubic.transform(v);
    final alpha = (1.0 - v).clamp(0.0, 0.7);
    if (alpha <= 0.001) return;
    _paint.color = color.withValues(alpha: alpha);
    final radius = (112.0 + 44.0 * ease) / 2.0 - 1.25;
    canvas.drawCircle(size.center(Offset.zero), radius, _paint);
  }

  @override
  bool shouldRepaint(covariant _BurstRingPainter oldDelegate) =>
      oldDelegate.color != color ||
      !identical(oldDelegate._animation, _animation);
}

class _BurstOpacityAnim extends Animation<double>
    with AnimationWithParentMixin<double> {
  _BurstOpacityAnim(this.parent, {required this.fadeStart});

  @override
  final Animation<double> parent;
  final double fadeStart;

  @override
  double get value {
    final v = parent.value;
    if (v < 0.2) return (v / 0.2).clamp(0.0, 1.0);
    return (1.0 - ((v - fadeStart) / (1.0 - fadeStart))).clamp(0.0, 1.0);
  }
}

class _TripleBurstOverlay extends StatefulWidget {
  const _TripleBurstOverlay({
    super.key,
    required this.accent,
  });

  final Color accent;

  @override
  State<_TripleBurstOverlay> createState() => _TripleBurstOverlayState();
}

class _TripleBurstOverlayState extends State<_TripleBurstOverlay>
    with SingleTickerProviderStateMixin {
  late final AnimationController _anim;
  late final Animation<double> _opacity;
  late final Widget _pill;
  late final Widget _likeBadge;
  late final Widget _coinBadge;
  late final Widget _favBadge;

  @override
  void initState() {
    super.initState();
    _anim = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 850),
    )..forward();
    _opacity = _BurstOpacityAnim(_anim, fadeStart: 0.6);
    _likeBadge = _buildBurstBadgeCircle(
      FontAwesomeIcons.solidThumbsUp,
      const Color(0xFFFF6699),
    );
    _coinBadge = _buildBurstBadgeCircle(
      FontAwesomeIcons.b,
      const Color(0xFFFFB74D),
    );
    _favBadge = _buildBurstBadgeCircle(
      CustomIcons.star_favorite_solid,
      const Color(0xFFFFCA28),
    );
    _pill = Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.7),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: widget.accent),
      ),
      child: const Text(
        '一键三连成功!',
        style: TextStyle(
          color: Colors.white,
          fontSize: 13,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }

  @override
  void dispose() {
    _anim.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Center(
        child: RepaintBoundary(
          child: FadeTransition(
            opacity: _opacity,
            child: AnimatedBuilder(
              animation: _anim,
              child: _pill,
              builder: (_, pill) {
                final ease = Curves.easeOutCubic.transform(_anim.value);
                return Transform.translate(
                  offset: Offset(0, -40 * ease),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SizedBox(
                        width: 156,
                        height: 156,
                        child: Stack(
                          alignment: Alignment.center,
                          children: [
                            Positioned.fill(
                              child: CustomPaint(
                                painter: _BurstRingPainter(
                                  animation: _anim,
                                  color: widget.accent,
                                ),
                              ),
                            ),
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Transform.translate(
                                  offset: Offset(-12 * ease, 6 * (1 - ease)),
                                  child: _likeBadge,
                                ),
                                const SizedBox(width: 12),
                                Transform.translate(
                                  offset: Offset(0, -14 * ease),
                                  child: _coinBadge,
                                ),
                                const SizedBox(width: 12),
                                Transform.translate(
                                  offset: Offset(12 * ease, 6 * (1 - ease)),
                                  child: _favBadge,
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 10),
                      pill!,
                    ],
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

class _CoinBurstOverlay extends StatefulWidget {
  const _CoinBurstOverlay({
    super.key,
    required this.accent,
  });

  final Color accent;

  @override
  State<_CoinBurstOverlay> createState() => _CoinBurstOverlayState();
}

class _CoinBurstOverlayState extends State<_CoinBurstOverlay>
    with SingleTickerProviderStateMixin {
  late final AnimationController _anim;
  late final Animation<double> _opacity;
  late final Widget _coinBadge;
  late final Widget _pill;

  @override
  void initState() {
    super.initState();
    _anim = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 780),
    )..forward();
    _opacity = _BurstOpacityAnim(_anim, fadeStart: 0.58);
    _coinBadge = _buildBurstBadgeCircle(FontAwesomeIcons.b, widget.accent);
    _pill = Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.72),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: widget.accent),
      ),
      child: const Text(
        '投币成功!',
        style: TextStyle(
          color: Colors.white,
          fontSize: 12,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }

  @override
  void dispose() {
    _anim.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Center(
        child: RepaintBoundary(
          child: FadeTransition(
            opacity: _opacity,
            child: AnimatedBuilder(
              animation: _anim,
              child: _pill,
              builder: (_, pill) {
                final ease = Curves.easeOutCubic.transform(_anim.value);
                return Transform.translate(
                  offset: Offset(0, -34 * ease),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Transform.translate(
                        offset: Offset(0, -10 * ease),
                        child: _coinBadge,
                      ),
                      const SizedBox(height: 8),
                      pill!,
                    ],
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

Widget _buildBurstBadgeCircle(IconData icon, Color color) => RepaintBoundary(
  child: Container(
    width: 44,
    height: 44,
    decoration: BoxDecoration(
      color: color.withValues(alpha: 0.24),
      shape: BoxShape.circle,
      border: Border.all(color: color, width: 1.6),
      boxShadow: [
        BoxShadow(color: color.withValues(alpha: 0.4), blurRadius: 12),
      ],
    ),
    child: DesignThemeIcon.adapt(Icon(icon, color: color, size: 22)),
  ),
);

class _SpinningVinylDisc extends StatefulWidget {
  const _SpinningVinylDisc({
    required this.faceUrl,
    required this.isPlaying,
    required this.accent,
    this.size = 38,
    this.onTap,
  });

  final String faceUrl;
  final bool isPlaying;
  final Color accent;
  final double size;
  final VoidCallback? onTap;

  @override
  State<_SpinningVinylDisc> createState() => _SpinningVinylDiscState();
}

class _SpinningVinylDiscState extends State<_SpinningVinylDisc>
    with SingleTickerProviderStateMixin {
  late final AnimationController _spinCtrl;

  @override
  void initState() {
    super.initState();
    _spinCtrl = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 10),
    );
    if (widget.isPlaying) {
      _spinCtrl.repeat();
    }
  }

  @override
  void didUpdateWidget(covariant _SpinningVinylDisc oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isPlaying && !_spinCtrl.isAnimating) {
      _spinCtrl.repeat();
    } else if (!widget.isPlaying && _spinCtrl.isAnimating) {
      _spinCtrl.stop(canceled: false);
    }
  }

  @override
  void dispose() {
    _spinCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.size;
    final coreSize = (s * 0.56).clamp(18.0, 80.0);
    return GestureDetector(
      onTap: widget.onTap,
      child: Tooltip(
        message: '听视频 / 原声唱片',
        child: RepaintBoundary(
          child: RotationTransition(
            turns: _spinCtrl,
            child: RepaintBoundary(
              child: Container(
            width: s,
            height: s,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: const SweepGradient(
                colors: [
                  Color(0xFF14141A),
                  Color(0xFF2B2B36),
                  Color(0xFF14141A),
                  Color(0xFF333340),
                  Color(0xFF14141A),
                ],
              ),
              border: Border.all(
                color: widget.accent.withValues(alpha: 0.65),
                width: 1.5,
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.45),
                  blurRadius: 8,
                ),
              ],
            ),
            child: Center(
              child: Container(
                width: coreSize,
                height: coreSize,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: Colors.white24, width: 1),
                ),
                clipBehavior: Clip.antiAlias,
                child: widget.faceUrl.isNotEmpty
                    ? NetworkImgLayer(
                        src: widget.faceUrl,
                        width: coreSize,
                        height: coreSize,
                        type: ImageType.avatar,
                      )
                    : DesignThemeIcon(
                        role: AppIconRole.music,
                        size: coreSize * 0.6,
                        color: Colors.white70,
                      ),
              ),
            ),
          ),
        ),
      ),
      ),
      ),
    );
  }
}

class _AnimatedStoryActionBtn extends StatefulWidget {
  const _AnimatedStoryActionBtn({
    required this.icon,
    this.activeIcon,
    required this.label,
    required this.onTap,
    required this.accent,
    this.active = false,
    this.compact = false,
    this.onVideo = true,
  });

  final IconData icon;
  final IconData? activeIcon;
  final String label;
  final VoidCallback onTap;
  final Color accent;
  final bool active;
  final bool compact;
  final bool onVideo;

  @override
  State<_AnimatedStoryActionBtn> createState() =>
      _AnimatedStoryActionBtnState();
}

class _AnimatedStoryActionBtnState extends State<_AnimatedStoryActionBtn>
    with SingleTickerProviderStateMixin {
  late final AnimationController _bounceCtrl;
  late final Animation<double> _scaleAnim;

  @override
  void initState() {
    super.initState();
    _bounceCtrl = AnimationController(
      vsync: this,
      duration: AppMotion.scaleDuration(
        const Duration(milliseconds: 240),
        minMs: 90,
        maxMs: 360,
      ),
    );
    _scaleAnim = TweenSequence<double>([
      TweenSequenceItem(
        tween: Tween(
          begin: 1.0,
          end: 1.24,
        ).chain(CurveTween(curve: Curves.easeOutCubic)),
        weight: 45,
      ),
      TweenSequenceItem(
        tween: Tween(
          begin: 1.24,
          end: 0.94,
        ).chain(CurveTween(curve: Curves.easeInOut)),
        weight: 30,
      ),
      TweenSequenceItem(
        tween: Tween(
          begin: 0.94,
          end: 1.0,
        ).chain(CurveTween(curve: Curves.easeOut)),
        weight: 25,
      ),
    ]).animate(_bounceCtrl);
  }

  @override
  void didUpdateWidget(covariant _AnimatedStoryActionBtn oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!oldWidget.active && widget.active) {
      _bounceCtrl.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _bounceCtrl.dispose();
    super.dispose();
  }

  void _handleTap() {
    _bounceCtrl.forward(from: 0);
    widget.onTap();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AppDesign.of(context);
    final cs = Theme.of(context).colorScheme;
    final active = widget.active;
    final onVideo = widget.onVideo;
    final color = active
        ? widget.accent
        : (onVideo ? Colors.white : cs.onSurface);
    final haloSize = widget.compact ? 36.0 : 42.0;
    final iconSize = widget.compact ? 18.0 : 21.0;
    final tileBg = active
        ? widget.accent.withValues(alpha: onVideo ? 0.24 : 0.16)
        : (onVideo ? Colors.black.withValues(alpha: 0.34) : tokens.elevatedFillColor);
    final tileBorder = active
        ? widget.accent.withValues(alpha: onVideo ? 0.72 : 0.55)
        : (onVideo ? Colors.white.withValues(alpha: 0.16) : tokens.hairlineColor);
    final tileShape = _storyActionTileShape(
      tokens,
      side: BorderSide(color: tileBorder, width: 1),
    );

    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(
          tokens.isFluent ? 6.0 : (tokens.isMiuix ? 12.0 : 14.0),
        ),
        onTap: _handleTap,
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: widget.compact ? 4 : 5,
            vertical: widget.compact ? 2 : 3,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ScaleTransition(
                scale: _scaleAnim,
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  width: haloSize,
                  height: haloSize,
                  decoration: ShapeDecoration(
                    shape: tileShape,
                    color: tileBg,
                  ),
                  child: Center(
                    child: DesignThemeIcon(
                      icon: active
                          ? (widget.activeIcon ?? widget.icon)
                          : widget.icon,
                      selected: active,
                      size: iconSize,
                      color: color,
                    ),
                  ),
                ),
              ),
              SizedBox(height: widget.compact ? 2 : 3),
              Text(
                widget.label,
                style: TextStyle(
                  color: color,
                  fontSize: widget.compact ? 10 : 11,
                  fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                  shadows: onVideo
                      ? const [Shadow(blurRadius: 4, color: Colors.black54)]
                      : null,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 长按渐满环形三连进度 + 点赞弹性按钮（对齐主站 ActionItem 交互手感）
class _StoryLikeTripleBtn extends StatefulWidget {
  const _StoryLikeTripleBtn({
    required this.active,
    required this.label,
    required this.accent,
    required this.onTap,
    required this.onTriple,
    this.compact = false,
    this.onVideo = true,
  });

  final bool active;
  final String label;
  final Color accent;
  final VoidCallback onTap;
  final VoidCallback onTriple;
  final bool compact;
  final bool onVideo;

  @override
  State<_StoryLikeTripleBtn> createState() => _StoryLikeTripleBtnState();
}

class _StoryLikeTripleBtnState extends State<_StoryLikeTripleBtn>
    with TickerProviderStateMixin {
  late final AnimationController _ringCtrl;
  late final AnimationController _bounceCtrl;
  late final Animation<double> _scaleAnim;
  Timer? _holdDelayTimer;
  bool _isTripling = false;

  @override
  void initState() {
    super.initState();
    _ringCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1100),
      reverseDuration: const Duration(milliseconds: 300),
    );
    _bounceCtrl = AnimationController(
      vsync: this,
      duration: AppMotion.scaleDuration(
        const Duration(milliseconds: 220),
        minMs: 85,
        maxMs: 320,
      ),
    );
    _scaleAnim = TweenSequence<double>([
      TweenSequenceItem(tween: Tween(begin: 1.0, end: 1.24), weight: 45),
      TweenSequenceItem(tween: Tween(begin: 1.24, end: 0.94), weight: 30),
      TweenSequenceItem(tween: Tween(begin: 0.94, end: 1.0), weight: 25),
    ]).animate(_bounceCtrl);
  }

  @override
  void didUpdateWidget(covariant _StoryLikeTripleBtn oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!oldWidget.active && widget.active) {
      _bounceCtrl.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _holdDelayTimer?.cancel();
    _ringCtrl.dispose();
    _bounceCtrl.dispose();
    super.dispose();
  }

  void _onDown(TapDownDetails _) {
    _holdDelayTimer?.cancel();
    _isTripling = false;
    _holdDelayTimer = Timer(const Duration(milliseconds: 210), () {
      if (!mounted) return;
      _isTripling = true;
      feedBack();
      _ringCtrl.forward(from: 0).whenComplete(() {
        if (!mounted || !_isTripling) return;
        _isTripling = false;
        _ringCtrl.reset();
        _bounceCtrl.forward(from: 0);
        widget.onTriple();
      });
    });
  }

  void _onUp([TapUpDetails? _]) {
    final pending = _holdDelayTimer?.isActive == true;
    _holdDelayTimer?.cancel();
    _holdDelayTimer = null;
    if (_isTripling) {
      _isTripling = false;
      if (_ringCtrl.status == AnimationStatus.forward) {
        _ringCtrl.reverse();
      }
      return;
    }
    if (pending) {
      _bounceCtrl.forward(from: 0);
      widget.onTap();
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AppDesign.of(context);
    final cs = Theme.of(context).colorScheme;
    final active = widget.active;
    final onVideo = widget.onVideo;
    final color = active
        ? widget.accent
        : (onVideo ? Colors.white : cs.onSurface);
    final haloSize = widget.compact ? 36.0 : 42.0;
    final iconSize = widget.compact ? 18.0 : 21.0;
    final tileBg = active
        ? widget.accent.withValues(alpha: onVideo ? 0.24 : 0.16)
        : (onVideo ? Colors.black.withValues(alpha: 0.34) : tokens.elevatedFillColor);
    final tileBorder = active
        ? widget.accent.withValues(alpha: onVideo ? 0.72 : 0.55)
        : (onVideo ? Colors.white.withValues(alpha: 0.16) : tokens.hairlineColor);
    final tileShape = _storyActionTileShape(
      tokens,
      side: BorderSide(color: tileBorder, width: 1),
    );
    return Tooltip(
      message: '单击点赞 · 长按一键三连',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: _onDown,
        onTapUp: _onUp,
        onTapCancel: () => _onUp(),
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: widget.compact ? 4 : 5,
            vertical: widget.compact ? 2 : 3,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ScaleTransition(
                scale: _scaleAnim,
                child: SizedBox(
                  width: haloSize + 6,
                  height: haloSize + 6,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 200),
                        width: haloSize,
                        height: haloSize,
                        decoration: ShapeDecoration(
                          shape: tileShape,
                          color: tileBg,
                        ),
                        child: Center(
                          child: DesignThemeIcon(
                            role: AppIconRole.thumbUp,
                            selected: active,
                            size: iconSize,
                            color: color,
                          ),
                        ),
                      ),
                      AnimatedBuilder(
                        animation: _ringCtrl,
                        builder: (_, _) => _ringCtrl.value <= 0.01
                            ? const SizedBox.shrink()
                            : IgnorePointer(
                                child: Arc(
                                  size: haloSize + 4,
                                  color: widget.accent,
                                  progress: -_ringCtrl.value,
                                ),
                              ),
                      ),
                    ],
                  ),
                ),
              ),
              SizedBox(height: widget.compact ? 2 : 3),
              Text(
                widget.label,
                style: TextStyle(
                  color: color,
                  fontSize: widget.compact ? 10 : 11,
                  fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                  shadows: onVideo
                      ? const [Shadow(blurRadius: 4, color: Colors.black54)]
                      : null,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
