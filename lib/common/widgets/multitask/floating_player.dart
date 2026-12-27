import 'dart:async';
import 'dart:math' show max, min;

import 'package:PiliPlus/models/common/video/in_app_pip_position.dart';
import 'package:PiliPlus/pages/danmaku/view.dart';
import 'package:PiliPlus/plugin/pl_player/controller.dart';
import 'package:PiliPlus/plugin/pl_player/models/play_repeat.dart';
import 'package:PiliPlus/plugin/pl_player/models/play_status.dart';
import 'package:PiliPlus/plugin/pl_player/models/speed_lock_hint.dart';
import 'package:PiliPlus/plugin/pl_player/widgets/speed_lock_arrows.dart';
import 'package:PiliPlus/services/multitask_window_manager.dart';
import 'package:PiliPlus/utils/design_style.dart';
import 'package:PiliPlus/utils/duration_utils.dart';
import 'package:PiliPlus/utils/motion_utils.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:flutter/gestures.dart'
    show
        DragStartBehavior,
        LongPressGestureRecognizer,
        PointerScrollEvent,
        ScaleGestureRecognizer,
        TapGestureRecognizer;
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit_video/media_kit_video.dart';

/// One interaction at a time. Pointer coordinates stay in window space even
/// while the frame underneath the pointer is moving. A second finger changes
/// the anchor, not the current size. Only the final rect is persisted.
class PipManipulation {
  PipManipulation(this.rect, this.anchor, {this.corner});
  Rect rect;
  Offset anchor;
  final Alignment? corner;
  int fingers = 1;
  double scale = 1;
  bool resized = false;
  bool? stashRight;

  Rect apply(Offset point, int count, double zoom, Size screen, Rect visible) {
    if (!point.isFinite || !zoom.isFinite || zoom <= 0) return visible;
    if (count != fingers) {
      rect = visible;
      fingers = count;
      anchor = point;
      scale = zoom;
      stashRight = null;
      return rect;
    }
    final delta = point - anchor;
    final grip = corner;
    if (grip == null && count == 1) {
      final next = rect.shift(delta);
      final threshold = min(rect.width * .32, 80.0);
      stashRight = next.left < -threshold
          ? false
          : next.right > screen.width + threshold
          ? true
          : null;
      return next;
    }
    resized = true;
    final aspect = rect.width / rect.height;
    final horizontal = delta.dx * (grip?.x ?? 0);
    final vertical = delta.dy * aspect * (grip?.y ?? 0);
    final requested = grip == null
        ? rect.width * zoom / scale
        : rect.width +
              (horizontal.abs() > vertical.abs() ? horizontal : vertical);
    final limit = max(
      1.0,
      min(screen.width - 16, (screen.height - 54) * aspect),
    );
    final w = requested
        .clamp(min(limit, max(132.0, 112.0 * aspect)), limit)
        .toDouble();
    final h = w / aspect;
    final center = grip == null
        ? point + (rect.center - anchor) * (w / rect.width)
        : rect.center +
              Offset(
                grip.x * (w - rect.width) / 2,
                grip.y * (h - rect.height) / 2,
              );
    return Rect.fromCenter(center: center, width: w, height: h);
  }
}

class FloatingPlayer extends StatefulWidget {
  const FloatingPlayer({
    required this.win,
    required this.mgr,
    required this.viewport,
    required this.isTopMost,
    super.key,
  });
  final FloatingMiniWindow win;
  final MultitaskWindowManager mgr;
  final Size viewport;
  final bool isTopMost;
  @override
  State<FloatingPlayer> createState() => _FloatingPlayerState();
}

enum _Panel { none, controls, actions }

class _FloatingPlayerState extends State<FloatingPlayer> {
  _Panel panel = _Panel.none;
  Timer? hideTimer;
  Timer? feedbackTimer;
  String? feedback;
  bool hover = false;
  bool crop = false;
  double beforeMute = 1;
  double? seeking;
  Offset? lastTap;
  Duration? lastTapTime;
  PipManipulation? gesture;
  Rect? preview;
  final _origin = ValueNotifier<Offset?>(null);
  PlPlayerController? held;
  String get id => widget.win.id;
  MultitaskWindowManager get manager => widget.mgr;
  PlPlayerController? get player => manager.getAdoptedPlayer(id);
  Rect get bounds => manager.clampPipBoundsToViewport(
    preview ?? widget.win.bounds,
    widget.viewport,
  );
  void expand() => manager.expandMiniWindowToFullPage(id);
  void minimize() => manager.minimizeToBubble(id);
  void close() => manager.closeMiniWindow(id);

  void show(_Panel next) {
    hideTimer?.cancel();
    setState(() => panel = next);
    if (!hover && next == _Panel.controls && seeking == null) {
      hideTimer = Timer(const Duration(seconds: 3), () {
        if (mounted) show(_Panel.none);
      });
    }
  }

  void hint(String text) {
    feedbackTimer?.cancel();
    setState(() => feedback = text);
    feedbackTimer = Timer(const Duration(milliseconds: 740), () {
      if (mounted) setState(() => feedback = null);
    });
  }

  @override
  void didUpdateWidget(FloatingPlayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.viewport != oldWidget.viewport) {
      gesture = null;
      preview = null;
      _origin.value = null;
    }
  }

  @override
  void dispose() {
    hideTimer?.cancel();
    feedbackTimer?.cancel();
    release(cancelled: true);
    _origin.dispose();
    super.dispose();
  }

  void release({bool cancelled = false}) {
    final p = held;
    held = null;
    if (p == null) return;
    if (!cancelled && p.isSwipeUpReadyToLock.value) {
      p.lockLongPressSpeed();
    } else {
      p.setLongPressStatus(false);
      p.resetSwipeUpHint();
    }
  }

  void drag(Offset point, {int fingers = 1, double zoom = 1}) {
    final current = gesture;
    if (current == null) return;
    final previous = preview ?? bounds;
    final wasStashing = current.stashRight != null;
    final next = current.apply(point, fingers, zoom, widget.viewport, previous);
    final clamped = manager.clampPipBoundsToViewport(next, widget.viewport);
    preview = clamped;
    _origin.value = clamped.topLeft;
    // Translation does not invalidate video, danmaku, controls or Stack layout.
    // Rebuild only for real size changes and when crossing the stash threshold.
    if ((clamped.width - previous.width).abs() > .001 ||
        (clamped.height - previous.height).abs() > .001 ||
        wasStashing != (current.stashRight != null)) {
      setState(() {});
    }
  }

  void endDrag({bool cancel = false}) {
    final current = gesture;
    final next = preview;
    _origin.value = null;
    setState(() {
      gesture = null;
      preview = null;
    });
    if (cancel || current == null || next == null) return;
    if (current.stashRight case final right?) {
      manager.minimizeToBubble(id, onRight: right);
    } else if (current.resized) {
      manager.updateInAppPipResizedBounds(
        id,
        next,
        widget.viewport,
        commit: true,
      );
    } else {
      manager.updateInAppPipDraggedBounds(
        id,
        next,
        widget.viewport,
        commit: true,
      );
    }
  }

  void wheel(PointerScrollEvent e) {
    if (gesture != null || e.scrollDelta.dy == 0) return;
    final box = bounds;
    final resize = PipManipulation(box, box.center)..fingers = 2;
    final target = resize.apply(
      box.center,
      2,
      (1 - e.scrollDelta.dy / 1100).clamp(.65, 1.35),
      widget.viewport,
      box,
    );
    manager.updateInAppPipResizedBounds(
      id,
      target,
      widget.viewport,
      commit: true,
    );
    hint('缩放 ${(manager.inAppPipScale.value * 100).round()}%');
  }

  void skip(PlPlayerController p, int delta) {
    final t = (p.position.value + delta).clamp(0, max(0, p.duration.value));
    p.seekTo(Duration(seconds: t.toInt()));
    hint(delta > 0 ? '+$delta 秒' : '$delta 秒');
  }

  void tap(TapUpDetails d) {
    final t = Duration(microseconds: DateTime.now().microsecondsSinceEpoch);
    final pos = d.localPosition;
    if (lastTapTime != null &&
        (t - lastTapTime!).inMilliseconds < 270 &&
        (pos - lastTap!).distance < 36) {
      lastTapTime = null;
      final p = player;
      final x = pos.dx / bounds.width;
      if (p != null && !p.isLive && (x < .3 || x > .7)) {
        skip(p, x < .3 ? -10 : 10);
      } else {
        expand();
      }
      return;
    }
    lastTapTime = t;
    lastTap = pos;
    show(panel == _Panel.none ? _Panel.controls : _Panel.none);
  }

  void mute(PlPlayerController p) {
    final volume = p.volume.value;
    if (volume > 0) beforeMute = volume;
    p.setVolume(volume > 0 ? 0 : beforeMute, showIndicator: false);
  }

  void rotate(PlPlayerController p) =>
      p.videoRotation.value = (p.videoRotation.value + 90) % 360;

  void toggle(PlPlayerController p) {
    if (p.playerStatus.isPlaying) {
      p.pause();
    } else {
      p.play(repeat: p.playerStatus.isCompleted);
    }
  }

  // One command source for both touch and the desktop secondary button. The
  // menu lives inside this frame: the app overlay is above the root Navigator.
  Map<String, VoidCallback> actions(
    PlPlayerController? p, {
    bool desktop = false,
  }) => {
    if (p != null) ...{
      if (desktop) p.playerStatus.isPlaying ? '暂停播放' : '继续播放': () => toggle(p),
      crop ? '完整显示' : '铺满裁切': () => setState(() => crop = !crop),
      desktop ? '顺时针旋转 90°' : '旋转90°': () => rotate(p),
      p.onlyPlayAudio.value ? '恢复视频' : '纯音频': p.onlyPlayAudio.toggle,
      if (!p.isLive)
        p.playRepeat == PlayRepeat.singleCycle ? '取消循环' : '单曲循环': () {
          p.setPlayRepeat(
            p.playRepeat == PlayRepeat.singleCycle
                ? PlayRepeat.pause
                : PlayRepeat.singleCycle,
          );
          setState(() {});
        },
      if (!p.isFileSource && !p.isLive)
        p.enableShowDanmakuAdaptive.value && p.showDanmaku
            ? '关闭弹幕'
            : '开启弹幕': () {
          final next = !(p.enableShowDanmakuAdaptive.value && p.showDanmaku);
          p.showDanmaku = next;
          p.enableShowDanmakuAdaptive.value = next;
        },
      p.volume.value > 0 ? '静音' : '取消静音': () => mute(p),
    },
    '关闭画中画': close,
    for (final pos in InAppPipPosition.values)
      '${desktop && pos != InAppPipPosition.rememberLast ? '停靠' : ''}${pos.desc.replaceAll('（默认）', '')}':
          () {
            manager.setInAppPipPositionPreset(
              pos,
              viewportSize: widget.viewport,
            );
            show(_Panel.none);
          },
    '返回原页面': expand,
  };

  bool secondary = false;
  Widget surface(PlPlayerController? p) => RawGestureDetector(
    behavior: HitTestBehavior.opaque,
    gestures: {
      TapGestureRecognizer:
          GestureRecognizerFactoryWithHandlers<TapGestureRecognizer>(
            TapGestureRecognizer.new,
            (r) {
              r
                ..onTapUp = tap
                ..onSecondaryTapUp = (_) {
                  secondary = true;
                  show(_Panel.actions);
                };
            },
          ),
      LongPressGestureRecognizer:
          GestureRecognizerFactoryWithHandlers<LongPressGestureRecognizer>(
            () => LongPressGestureRecognizer(
              duration: const Duration(milliseconds: 300),
            ),
            (r) {
              r
                ..onLongPressStart = (_) {
                  if (p == null || p.isLive || !p.playerStatus.isPlaying)
                    return;
                  held = p;
                  p.setLongPressStatus(true);
                  show(_Panel.none);
                }
                ..onLongPressMoveUpdate = (d) {
                  held?.updateSwipeUpLockProgress(d.offsetFromOrigin.dy);
                }
                ..onLongPressEnd = (_) {
                  release();
                }
                ..onLongPressCancel = () => release(cancelled: true);
            },
          ),
      ScaleGestureRecognizer:
          GestureRecognizerFactoryWithHandlers<ScaleGestureRecognizer>(
            ScaleGestureRecognizer.new,
            (r) {
              r
                ..dragStartBehavior = DragStartBehavior.down
                ..onStart = (d) {
                  gesture = PipManipulation(bounds, d.focalPoint)
                    ..fingers = d.pointerCount;
                  lastTapTime = null;
                }
                ..onUpdate = (d) {
                  drag(d.focalPoint, fingers: d.pointerCount, zoom: d.scale);
                }
                ..onEnd = (_) => endDrag();
            },
          ),
    },
    child: p == null
        ? const SizedBox.expand()
        : IgnorePointer(
            child: RepaintBoundary(
              child: Obx(() {
                final controller = p.rxVideoController.value;
                if (p.onlyPlayAudio.value)
                  return const Center(
                    child: Icon(Icons.headphones, color: Colors.white),
                  );
                if (controller == null)
                  return const Center(
                    child: Icon(Icons.movie_outlined, color: Colors.white38),
                  );
                return Stack(
                  fit: StackFit.expand,
                  children: [
                    FittedBox(
                      fit: crop ? BoxFit.cover : BoxFit.contain,
                      clipBehavior: Clip.hardEdge,
                      child: RotatedBox(
                        quarterTurns: p.videoRotation.value ~/ 90,
                        child: Transform.flip(
                          flipX: p.flipX.value,
                          flipY: p.flipY.value,
                          child: SimpleVideo(
                            controller: controller,
                            fill: Colors.black,
                          ),
                        ),
                      ),
                    ),
                    if (!p.isLive &&
                        !p.isFileSource &&
                        p.enableShowDanmakuAdaptive.value &&
                        p.showDanmaku &&
                        !Pref.pipNoDanmaku &&
                        (p.cid ?? 0) > 0)
                      LayoutBuilder(
                        builder: (_, c) => PlDanmaku(
                          key: ValueKey(p.cid),
                          cid: p.cid!,
                          playerController: p,
                          isPipMode: true,
                          isFullScreen: false,
                          isFileSource: false,
                          size: c.biggest,
                        ),
                      ),
                  ],
                );
              }),
            ),
          ),
  );

  Widget button(String label, IconData icon, VoidCallback onTap) => IconButton(
    tooltip: label,
    color: Colors.white,
    icon: Icon(icon, size: 19),
    padding: EdgeInsets.zero,
    constraints: const BoxConstraints.tightFor(width: 36, height: 36),
    style: IconButton.styleFrom(
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      minimumSize: Size.zero,
    ),
    onPressed: onTap,
  );

  Widget chip(String label, VoidCallback action) => Material(
    color: Colors.white12,
    borderRadius: BorderRadius.circular(8),
    child: InkWell(
      onTap: action,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
        child: Text(
          label,
          style: const TextStyle(fontSize: 12, color: Colors.white),
        ),
      ),
    ),
  );

  Widget menu(PlPlayerController? p) {
    Widget list() {
      final commands = actions(p, desktop: secondary);
      return SingleChildScrollView(
        primary: false,
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        child: Wrap(
          alignment: WrapAlignment.center,
          spacing: 5,
          runSpacing: 5,
          children: [
            for (final entry in commands.entries) chip(entry.key, entry.value),
          ],
        ),
      );
    }

    return ColoredBox(
      color: Colors.black87,
      child: p == null ? list() : Obx(list),
    );
  }

  Widget controls(PlPlayerController p, double width) => ColoredBox(
    color: Colors.black54,
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            if (width >= 340 && !p.isLive)
              button('快退 10 秒', Icons.replay_10, () => skip(p, -10)),
            _Transport(player: p, buildButton: button, onTap: () => toggle(p)),
            if (width >= 340 && !p.isLive)
              button('快进 10 秒', Icons.forward_10, () => skip(p, 10)),
            Expanded(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: p.isLive
                    ? const Text('直播中', style: TextStyle(color: Colors.white))
                    : Obx(() {
                        final current = p.position.value;
                        final end = p.duration.value;
                        return Text(
                          '${DurationUtils.formatDuration(seeking?.round() ?? current)} / ${DurationUtils.formatDuration(end)}',
                          style: const TextStyle(
                            fontSize: 12,
                            color: Colors.white,
                          ),
                        );
                      }),
              ),
            ),
            if (width >= 210 && !p.isLive)
              TextButton(
                onPressed: () {
                  if (p.isSpeedLocked.value) {
                    p.unlockSpeed();
                  } else {
                    p.setPlaybackSpeed(
                      const [1.0, 1.25, 1.5, 2.0].firstWhere(
                        (v) => v > p.playbackSpeed + .01,
                        orElse: () => 1.0,
                      ),
                    );
                  }
                  setState(() {});
                },
                child: Obx(
                  () => Text(
                    p.isSpeedLocked.value ? '解锁' : '${p.playbackSpeed}×',
                    style: const TextStyle(color: Colors.white, fontSize: 12),
                  ),
                ),
              ),
            Obx(
              () => button(
                p.volume.value > 0 ? '静音' : '取消静音',
                p.volume.value > 0
                    ? Icons.volume_up_rounded
                    : Icons.volume_off_rounded,
                () => mute(p),
              ),
            ),
          ],
        ),
        if (!p.isLive && bounds.height >= 132)
          SizedBox(
            height: 22,
            child: Obx(() {
              final duration = p.duration.value.toDouble();
              final value = p.position.value;
              return Slider(
                min: 0,
                max: max(1.0, duration),
                value: (seeking ?? value.toDouble()).clamp(
                  0.0,
                  max(1.0, duration),
                ),
                onChanged: duration <= 0
                    ? null
                    : (v) {
                        hideTimer?.cancel();
                        setState(() => seeking = v);
                      },
                onChangeEnd: (v) {
                  p.seekTo(Duration(seconds: v.round()));
                  seeking = null;
                  show(_Panel.controls);
                },
              );
            }),
          ),
      ],
    ),
  );

  Widget grip(Alignment a) => Align(
    alignment: a,
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      dragStartBehavior: DragStartBehavior.down,
      onPanStart: (d) =>
          gesture = PipManipulation(bounds, d.globalPosition, corner: a),
      onPanUpdate: (d) => drag(d.globalPosition),
      onPanEnd: (_) => endDrag(),
      onPanCancel: () => endDrag(cancel: true),
      child: const SizedBox.square(dimension: 14),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final box = bounds;
    final p = player;
    final tokens = AppDesign.of(context);
    final actionsOpen = panel == _Panel.actions;
    final visible = panel != _Panel.none || hover;
    final compact = box.width < 255 || box.height < 135;
    return Positioned(
      left: 0,
      top: 0,
      width: box.width,
      height: box.height,
      child: ValueListenableBuilder<Offset?>(
        valueListenable: _origin,
        builder: (_, origin, child) => Transform.translate(
          offset: origin ?? box.topLeft,
          child: child,
        ),
        child: RepaintBoundary(
          child: Listener(
            onPointerDown: (_) {
              if (!widget.isTopMost) manager.bringToFront(id);
              if (visible && !actionsOpen) show(_Panel.controls);
            },
            onPointerCancel: (_) {
              release(cancelled: true);
              if (gesture != null) endDrag(cancel: true);
            },
            onPointerSignal: (e) {
              if (e is PointerScrollEvent && !actionsOpen) wheel(e);
            },
            child: MouseRegion(
              onEnter: (_) {
                hover = true;
                if (!actionsOpen) show(_Panel.controls);
              },
              onExit: (_) {
                hover = false;
                show(panel);
              },
              child: Opacity(
                opacity: widget.win.opacity,
                child: Material(
                  animationDuration: MediaQuery.disableAnimationsOf(context)
                      ? Duration.zero
                      : AppMotion.shortDuration,
                  key: Key('in_app_pip_$id'),
                  color: Colors.black,
                  elevation: widget.isTopMost ? 8 : 3,
                  shape: tokens.cardShape(
                    borderColor: gesture?.stashRight == null
                        ? Colors.white24
                        : ColorScheme.of(context).primary,
                    borderWidth: 1,
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      surface(p),
                      if (p == null && !actionsOpen)
                        Positioned(
                          left: 4,
                          right: 4,
                          bottom: 6,
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Row(
                              spacing: 6,
                              children: [
                                if (widget.win.task.route == '/videoV' ||
                                    widget.win.task.route == '/liveRoom')
                                  chip('小窗内播放', () {
                                    final task = widget.win.task;
                                    close();
                                    manager.openTaskAsMiniWindow(task);
                                  }),
                                chip('返回原页面', expand),
                              ],
                            ),
                          ),
                        ),
                      if (p != null)
                        Positioned(
                          left: 6,
                          right: 6,
                          top: 30,
                          child: Obx(() {
                            final locked = p.isSpeedLocked.value;
                            if (!locked && !p.longPressStatus.value)
                              return const SizedBox.shrink();
                            final phase = locked
                                ? SpeedLockPhase.locked
                                : p.isSwipeUpReadyToLock.value
                                ? SpeedLockPhase.readyToLock
                                : SpeedLockPhase.swipingUp;
                            return FittedBox(
                              fit: BoxFit.scaleDown,
                              child: SpeedLockOverlay(
                                state: SpeedLockHintState(
                                  phase: phase,
                                  speed: p.playbackSpeed,
                                  progress: locked
                                      ? 1
                                      : p.swipeUpLockProgress.value,
                                ),
                                onUnlock: p.unlockSpeed,
                              ),
                            );
                          }),
                        ),
                      if (visible)
                        Positioned(
                          top: 0,
                          left: 0,
                          right: 0,
                          height: 38,
                          child: ColoredBox(
                            color: Colors.black54,
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  button(
                                    '展开播放',
                                    Icons.open_in_full_rounded,
                                    expand,
                                  ),
                                  button(
                                    '最小化气泡',
                                    Icons.remove_rounded,
                                    minimize,
                                  ),
                                  button(
                                    '更多小窗操作',
                                    actionsOpen
                                        ? Icons.keyboard_arrow_up_rounded
                                        : compact
                                        ? Icons.more_horiz
                                        : Icons.my_location_rounded,
                                    () {
                                      secondary = false;
                                      show(
                                        actionsOpen
                                            ? _Panel.controls
                                            : _Panel.actions,
                                      );
                                    },
                                  ),
                                  button('关闭画中画', Icons.close_rounded, close),
                                ],
                              ),
                            ),
                          ),
                        ),
                      if (actionsOpen)
                        Positioned.fill(top: 38, child: menu(p))
                      else if (visible && p != null)
                        Positioned(
                          left: 0,
                          right: 0,
                          bottom: 0,
                          child: controls(p, box.width),
                        ),
                      if (feedback != null || gesture?.stashRight != null)
                        IgnorePointer(
                          child: Center(
                            child: Material(
                              color: Colors.black87,
                              borderRadius: BorderRadius.circular(8),
                              child: Padding(
                                padding: const EdgeInsets.all(6),
                                child: Text(
                                  gesture?.stashRight != null
                                      ? '松手收起'
                                      : feedback!,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 12,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      for (final a in const [
                        Alignment.topLeft,
                        Alignment.topRight,
                        Alignment.bottomLeft,
                        Alignment.bottomRight,
                      ])
                        grip(a),
                    ],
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

class _Transport extends StatefulWidget {
  const _Transport({
    required this.player,
    required this.buildButton,
    required this.onTap,
  });
  final PlPlayerController player;
  final Widget Function(String, IconData, VoidCallback) buildButton;
  final VoidCallback onTap;
  @override
  State<_Transport> createState() => _TransportState();
}

class _TransportState extends State<_Transport> {
  void changed(PlayerStatus status) {
    if (mounted) setState(() {});
  }

  @override
  void initState() {
    super.initState();
    widget.player.addStatusLister(changed);
  }

  @override
  void didUpdateWidget(_Transport oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.player != widget.player) {
      oldWidget.player.removeStatusLister(changed);
      widget.player.addStatusLister(changed);
    }
  }

  @override
  void dispose() {
    widget.player.removeStatusLister(changed);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final status = widget.player.playerStatus;
    final (label, icon) = status.isCompleted
        ? ('重播', Icons.replay_rounded)
        : status.isPlaying
        ? ('暂停', Icons.pause_rounded)
        : ('播放', Icons.play_arrow_rounded);
    return widget.buildButton(label, icon, widget.onTap);
  }
}
