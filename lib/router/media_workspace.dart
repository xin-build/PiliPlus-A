import 'dart:ui' show DisplayFeatureState, DisplayFeatureType;

import 'package:PiliPlus/utils/design_style.dart';
import 'package:flutter/scheduler.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

/// The two routes share geometry, not a Navigator or a copy of the feed. A
/// detail pushed from another detail replaces only the visible right pane.
class WorkspacePane extends ChangeNotifier {
  WorkspacePane({this.detail = false});

  static const destinations = {
    '/videoV',
    '/liveRoom',
    '/dynamicDetail',
    '/story',
  };
  final bool detail;
  WorkspacePane? _next;
  WorkspacePane get front => _next?.front ?? this;
  bool get covered => _next != null;
  double fraction = .25;
  bool expanded = false;
  bool collapsed = false;
  bool thirdColumn = false;
  bool fullscreen = false;
  VoidCallback? pause;
  int? _resizeFrame;
  double? _pendingLeft;

  // Several pointer packets can arrive between two layout passes. Accumulate
  // from the pending edge, not the last rendered split (which is stale).
  void resizeBy(MediaQueryData mq, double left, double dx) {
    final inset = mq.viewPadding.left;
    final width = mq.size.width - mq.viewPadding.horizontal;
    final next = ((_pendingLeft ?? left) + dx).clamp(
      inset + 300,
      inset + width - 400,
    );
    if (next == (_pendingLeft ?? left)) return;
    _pendingLeft = next;
    _resizeFrame ??= SchedulerBinding.instance.scheduleFrameCallback((_) {
      final x = _pendingLeft!;
      _resizeFrame = null;
      _pendingLeft = null;
      if (x != left) update(() => fraction = (x - inset) / width);
    });
  }

  void _cancelResize() {
    if (_resizeFrame case final id?) {
      SchedulerBinding.instance.cancelFrameCallbackWithId(id);
      _resizeFrame = null;
      _pendingLeft = null;
    }
  }

  void follow(WorkspacePane? next) {
    if (identical(_next, next)) return;
    _cancelResize();
    _next?.removeListener(notifyListeners);
    _next = next?..addListener(notifyListeners);
    notifyListeners();
  }

  void update(VoidCallback change) {
    _cancelResize();
    change();
    notifyListeners();
  }

  @override
  void dispose() {
    _cancelResize();
    _next?.removeListener(notifyListeners);
    super.dispose();
  }
}

/// Returns the right edge of the feed and left edge of the player. A hinge
/// wins over saved ratios; never put the resize target over a physical gap.
({double left, double right, bool hinged})? workspaceSplit(
  MediaQueryData media,
  double fraction,
) {
  final size = media.size;
  if (!size.isFinite || size.isEmpty) return null;
  final safe = media.viewPadding.deflateRect(Offset.zero & size);
  for (final feature in media.displayFeatures) {
    if (feature.type != DisplayFeatureType.hinge &&
        !(feature.type == DisplayFeatureType.fold &&
            feature.state == DisplayFeatureState.postureHalfOpened)) {
      continue;
    }
    final gap = feature.bounds;
    if (gap.height >= safe.height &&
        gap.left - safe.left >= 280 &&
        safe.right - gap.right >= 320) {
      return (left: gap.left, right: gap.right, hinged: true);
    }
    return null;
  }
  if (size.shortestSide < 600 || safe.width < 720 || safe.height < 500) {
    return null;
  }
  final x =
      safe.left +
      (safe.width * (fraction.isFinite ? fraction : .25)).clamp(
        300.0,
        safe.width - 400.0,
      );
  return (left: x, right: x + 1, hinged: false);
}

class MediaWorkspaceScope extends InheritedWidget {
  const MediaWorkspaceScope({
    required this.pane,
    required this.split,
    required this.thirdColumn,
    required super.child,
    super.key,
  });
  final WorkspacePane pane;
  final bool split;
  final bool thirdColumn;

  static MediaWorkspaceScope? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<MediaWorkspaceScope>();

  @override
  bool updateShouldNotify(MediaWorkspaceScope oldWidget) =>
      pane != oldWidget.pane ||
      split != oldWidget.split ||
      thirdColumn != oldWidget.thirdColumn;
}

/// Register the *local* player. Do not pause a detached PiP or a different
/// route's playback when the user suspends this pane.
class WorkspacePlayback extends StatefulWidget {
  const WorkspacePlayback({
    super.key,
    required this.child,
    required this.pause,
    this.fullscreen,
  });
  final Widget child;
  final VoidCallback pause;
  final RxBool? fullscreen;
  @override
  State<WorkspacePlayback> createState() => _WorkspacePlaybackState();
}

class _WorkspacePlaybackState extends State<WorkspacePlayback> {
  Worker? _worker;
  WorkspacePane? _pane;
  void _sync(bool value) {
    final pane = _pane;
    if (pane != null && pane.fullscreen != value) {
      pane.update(() => pane.fullscreen = value);
    }
  }

  void _bind(WorkspacePane? pane) {
    _worker?.dispose();
    _worker = null;
    _pane?.pause = null;
    _pane = pane;
    if (pane == null) return;
    pane.pause = () => widget.pause();
    if (widget.fullscreen case final flag?) {
      _worker = ever<bool>(flag, _sync);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && flag == widget.fullscreen) _sync(flag.value);
      });
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final pane = MediaWorkspaceScope.of(context)?.pane;
    if (_pane != pane) _bind(pane);
  }

  @override
  void didUpdateWidget(WorkspacePlayback oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(widget.fullscreen, oldWidget.fullscreen)) _bind(_pane);
  }

  @override
  void dispose() {
    _bind(null);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

class MediaWorkspaceFrame extends StatelessWidget {
  const MediaWorkspaceFrame({
    required this.pane,
    required this.child,
    super.key,
  });
  final WorkspacePane pane;
  final Widget child;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: pane,
    child: child,
    builder: (context, body) {
      final mq = MediaQuery.of(context);
      final active = pane.front;
      final split = active.detail ? workspaceSplit(mq, active.fraction) : null;
      final detail = pane.detail;
      final showControls = detail && split != null && !pane.fullscreen;
      final hideDetail = showControls && pane.collapsed;
      final hideFeed =
          !detail &&
          active.detail &&
          (split == null ||
              active.fullscreen ||
              (!active.collapsed && active.expanded));
      final left = !showControls || pane.expanded ? 0.0 : split.right;
      final right = detail || split == null || active.collapsed
          ? 0.0
          : mq.size.width - split.left;
      final top = showControls ? mq.viewPadding.top + 44 : 0.0;
      final hidden = hideFeed || (detail && (hideDetail || pane.covered));
      final bounds = Rect.fromLTRB(
        left,
        top,
        mq.size.width - right,
        mq.size.height,
      );
      final local = mq
          .removeDisplayFeatures(bounds)
          .copyWith(size: bounds.size);
      final tokens = AppDesign.of(context);
      final name = ModalRoute.settingsOf(context)?.name?.split('?').first;
      final canSplitVideo =
          name == '/videoV' && bounds.width >= 660 && bounds.height >= 520;
      return Stack(
        fit: StackFit.expand,
        children: [
          Positioned.fromRect(
            rect: bounds,
            child: Offstage(
              offstage: hidden,
              child: TickerMode(
                enabled: !hidden,
                child: ClipRect(
                  child: MediaQuery(
                    data: local,
                    child: Listener(
                      behavior: HitTestBehavior.opaque,
                      child: MediaWorkspaceScope(
                        pane: pane,
                        split: showControls,
                        thirdColumn: canSplitVideo && pane.thirdColumn,
                        child: body!,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          if (showControls && !pane.covered && !hideDetail) ...[
            Positioned(
              left: left,
              right: 0,
              top: 0,
              height: top,
              child: Material(
                color: tokens.cardColor,
                child: Padding(
                  padding: EdgeInsets.only(
                    top: mq.viewPadding.top,
                    right: mq.viewPadding.right,
                  ),
                  child: Row(
                    children: [
                      IconButton(
                        tooltip: pane.expanded ? '显示左侧' : '折叠左侧',
                        icon: Icon(
                          pane.expanded
                              ? Icons.view_sidebar_outlined
                              : Icons.vertical_split_rounded,
                        ),
                        onPressed: () =>
                            pane.update(() => pane.expanded = !pane.expanded),
                      ),
                      Expanded(
                        child: Text(
                          switch (name) {
                            '/liveRoom' => '直播',
                            '/dynamicDetail' => '动态',
                            '/story' => '沉浸播放',
                            _ => '视频',
                          },
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.titleSmall,
                        ),
                      ),
                      PopupMenuButton<String>(
                        tooltip: '布局与播放',
                        icon: const Icon(Icons.tune_rounded),
                        itemBuilder: (_) => [
                          if (!split.hinged) ...[
                            const PopupMenuItem(
                              value: 'default',
                              child: Text('内容优先 · 1:3'),
                            ),
                            const PopupMenuItem(
                              value: 'equal',
                              child: Text('左右等宽'),
                            ),
                          ],
                          if (canSplitVideo)
                            CheckedPopupMenuItem(
                              value: 'third',
                              checked: pane.thirdColumn,
                              child: const Text('视频与详情分栏'),
                            ),
                          if (name != '/dynamicDetail')
                            const PopupMenuItem(
                              value: 'pause',
                              child: Text('暂停并挂起'),
                            ),
                          const PopupMenuItem(
                            value: 'hide',
                            child: Text('收起到后台'),
                          ),
                        ],
                        onSelected: (action) {
                          if (!context.mounted) return;
                          if (action == 'pause') pane.pause?.call();
                          pane.update(() {
                            switch (action) {
                              case 'default':
                              case 'equal':
                                pane.expanded = false;
                                pane.fraction = action == 'equal' ? .5 : .25;
                              case 'third':
                                pane.thirdColumn = !pane.thirdColumn;
                              default:
                                pane.collapsed = true;
                            }
                          });
                        },
                      ),
                      IconButton(
                        tooltip: '收起到后台',
                        icon: const Icon(Icons.remove_rounded),
                        onPressed: () =>
                            pane.update(() => pane.collapsed = true),
                      ),
                      IconButton(
                        tooltip: '关闭右侧',
                        icon: const Icon(Icons.close_rounded),
                        onPressed: () => Navigator.of(context).maybePop(),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            if (!pane.expanded && !split.hinged)
              Positioned(
                left: left - 12,
                top: 0,
                bottom: 0,
                width: 24,
                child: GestureDetector(
                  behavior: HitTestBehavior.translucent,
                  onDoubleTap: () => pane.update(() => pane.fraction = .25),
                  onHorizontalDragUpdate: (event) =>
                      pane.resizeBy(mq, split.left, event.delta.dx),
                  child: Center(
                    child: Container(
                      width: 4,
                      height: 48,
                      decoration: BoxDecoration(
                        color: ColorScheme.of(context).outline,
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                  ),
                ),
              ),
          ],
          if (hideDetail && !pane.covered)
            Positioned(
              right: mq.viewPadding.right + 12,
              bottom: mq.viewPadding.bottom + 76,
              child: Material(
                color: tokens.cardColor,
                shape: tokens.cardShape(),
                elevation: 3,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      tooltip: '恢复右侧',
                      icon: const Icon(Icons.vertical_split_rounded),
                      onPressed: () =>
                          pane.update(() => pane.collapsed = false),
                    ),
                    IconButton(
                      tooltip: '关闭右侧',
                      icon: const Icon(Icons.close_rounded),
                      onPressed: () => Navigator.of(context).maybePop(),
                    ),
                  ],
                ),
              ),
            ),
        ],
      );
    },
  );
}
