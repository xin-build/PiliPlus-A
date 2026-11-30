import 'dart:async';
import 'dart:math' show min, max;

import 'package:PiliPlus/common/widgets/multitask/mini_window_route_scope.dart';
import 'package:PiliPlus/models/common/video/in_app_pip_position.dart';
import 'package:PiliPlus/pages/podcast/view.dart';
import 'package:PiliPlus/pages/search_trending/view.dart';
import 'package:PiliPlus/pages/workshop/view.dart';
import 'package:PiliPlus/plugin/pl_player/controller.dart';
import 'package:PiliPlus/plugin/pl_player/models/play_status.dart';
import 'package:PiliPlus/plugin/pl_player/models/speed_lock_hint.dart';
import 'package:PiliPlus/plugin/pl_player/widgets/speed_lock_arrows.dart';
import 'package:PiliPlus/router/app_pages.dart';
import 'package:PiliPlus/services/multitask_window_manager.dart';
import 'package:PiliPlus/utils/duration_utils.dart';
import 'package:collection/collection.dart';
import 'package:flutter/gestures.dart'
    show
        DragStartBehavior,
        LongPressGestureRecognizer,
        PointerScrollEvent,
        ScaleGestureRecognizer,
        TapGestureRecognizer;
import 'package:flutter/services.dart'
    show Clipboard, ClipboardData, HapticFeedback;
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit_video/media_kit_video.dart';

/// 全局多任务停靠区 + 双模自由小窗覆盖层（融合 米窗 + crDroid + 三星 One UI 弹出视图）
class MultitaskOverlayLayer extends StatelessWidget {
  const MultitaskOverlayLayer({super.key, this.hideWhenEmpty = false});

  /// 部分单元测试未注入完整 GetX 路由栈时仍可挂载，默认显示微光边缘停靠胶囊
  final bool hideWhenEmpty;

  @override
  Widget build(BuildContext context) {
    final mgr = MultitaskWindowManager.to;
    final stage = _MultitaskStage(mgr: mgr, hideWhenEmpty: hideWhenEmpty);
    // In the app builder the navigator (and its Overlay) is a sibling.
    // Sliders and tooltips need an overlay even before any mini window opens.
    return HeroMode(
      enabled: false,
      child: Overlay.maybeOf(context) == null
          ? _WindowScopedOverlay(child: stage)
          : stage,
    );
  }
}

class _MultitaskStage extends StatelessWidget {
  const _MultitaskStage({required this.mgr, required this.hideWhenEmpty});

  final MultitaskWindowManager mgr;
  final bool hideWhenEmpty;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final mqSize = MediaQuery.sizeOf(context);
        final viewport = Size(
          constraints.hasBoundedWidth && constraints.maxWidth.isFinite
              ? constraints.maxWidth
              : mqSize.width,
          constraints.hasBoundedHeight && constraints.maxHeight.isFinite
              ? constraints.maxHeight
              : mqSize.height,
        );
        if (viewport.width <= 0 || viewport.height <= 0) {
          return const SizedBox.shrink();
        }
        mgr.updateViewportSize(viewport);
        return Obx(() {
          if (PlPlayerController.desktopPipActive) {
            return const SizedBox.shrink();
          }
          final docked = mgr.dockedTasks.toList();
          final windows = mgr.miniWindows.toList();
          final dockOpen = mgr.isDockExpanded.value;
          final sysMini = mgr.isSystemMiniActive.value;
          final bannerDismissed = mgr.isSystemMiniBannerDismissed.value;
          final compactSysBanner =
              viewport.height < 480 || viewport.width < 680;

          if (hideWhenEmpty &&
              docked.isEmpty &&
              windows.isEmpty &&
              !dockOpen &&
              !sysMini) {
            return const SizedBox.shrink();
          }

          return Stack(
            fit: StackFit.expand,
            clipBehavior: Clip.none,
            children: [
              // 1. 桌面系统级置顶小窗激活时的轻量悬浮控制条（小屏底角避让弹幕，支持一键隐藏）
              if (sysMini && !bannerDismissed)
                Positioned(
                  top: compactSysBanner
                      ? null
                      : MediaQuery.paddingOf(context).top + 6,
                  bottom: compactSysBanner
                      ? MediaQuery.paddingOf(context).bottom + 10
                      : null,
                  left: compactSysBanner ? null : 0,
                  right: compactSysBanner ? 12 : 0,
                  child: compactSysBanner
                      ? _SystemMiniBanner(mgr: mgr)
                      : Center(child: _SystemMiniBanner(mgr: mgr)),
                ),

              // 2. 点击空白处收起已展开的多任务停靠区
              if (dockOpen)
                Positioned.fill(
                  child: GestureDetector(
                    behavior: HitTestBehavior.translucent,
                    onTap: () => mgr.isDockExpanded.value = false,
                    child: ColoredBox(
                      color: Colors.black.withValues(alpha: 0.16),
                    ),
                  ),
                ),

              // 3. 自由悬浮小窗 & 应用内视频画中画实例（非最小化状态，按 Z 序叠加）
              for (int i = 0; i < windows.length; i++)
                if (!windows[i].isMinimized)
                  if (windows[i].isVideoPip)
                    _InAppVideoPipFrame(
                      key: ValueKey('pip_${windows[i].id}'),
                      win: windows[i],
                      isTopMost: i == windows.length - 1,
                      viewport: viewport,
                      mgr: mgr,
                    )
                  else
                    _FreeformMiniWindowFrame(
                      key: ValueKey(windows[i].id),
                      win: windows[i],
                      isTopMost: i == windows.length - 1,
                      viewport: viewport,
                      mgr: mgr,
                    ),

              // 4. 最小化贴边悬浮气泡（三星 One UI + 米窗挂起气泡）
              for (final w in windows)
                if (w.isMinimized)
                  _MinimizedBubble(
                    key: ValueKey('bubble_${w.id}'),
                    win: w,
                    viewport: viewport,
                    mgr: mgr,
                  ),

              // 5. crDroid / 米窗风格边缘可拖拽微光胶囊触发器
              if (!dockOpen && mgr.isDockTriggerEnabled.value)
                _EdgeDockTrigger(
                  mgr: mgr,
                  viewport: viewport,
                  badgeCount: docked.length + windows.length,
                ),

              // 6. 展开后的多任务暂存区与双模切换控制台
              if (dockOpen)
                _MultitaskDockPanel(
                  mgr: mgr,
                  viewport: viewport,
                  docked: docked,
                  windows: windows,
                ),
            ],
          );
        });
      },
    );
  }
}

class _SystemMiniBanner extends StatelessWidget {
  const _SystemMiniBanner({required this.mgr});
  final MultitaskWindowManager mgr;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Material(
      color: cs.inverseSurface.withValues(alpha: 0.92),
      elevation: 6,
      borderRadius: BorderRadius.circular(999),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.push_pin_rounded, size: 14, color: cs.onInverseSurface),
            const SizedBox(width: 6),
            Text(
              '系统置顶小窗中',
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: cs.onInverseSurface,
              ),
            ),
            const SizedBox(width: 8),
            InkWell(
              borderRadius: BorderRadius.circular(999),
              onTap: () => mgr.activateSystemMiniMode(landscapePreset: true),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                child: Text(
                  '宽屏',
                  style: TextStyle(fontSize: 11, color: cs.inversePrimary),
                ),
              ),
            ),
            InkWell(
              borderRadius: BorderRadius.circular(999),
              onTap: mgr.restoreSystemWindow,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                child: Text(
                  '还原窗口',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: cs.inversePrimary,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 2),
            InkWell(
              borderRadius: BorderRadius.circular(999),
              onTap: mgr.dismissSystemMiniBanner,
              child: Tooltip(
                message: '隐藏提示条',
                child: Padding(
                  padding: const EdgeInsets.all(2),
                  child: Icon(
                    Icons.close_rounded,
                    size: 13,
                    color: cs.onInverseSurface.withValues(alpha: 0.8),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 边缘侧滑停靠触发胶囊（支持垂直拖拽定位与左右甩动贴边吸附）
class _EdgeDockTrigger extends StatelessWidget {
  const _EdgeDockTrigger({
    required this.mgr,
    required this.viewport,
    required this.badgeCount,
  });

  final MultitaskWindowManager mgr;
  final Size viewport;
  final int badgeCount;

  @override
  Widget build(BuildContext context) => Obx(() {
    final cs = Theme.of(context).colorScheme;
    final onRight = mgr.dockTriggerOnRight.value;
    final double top = (viewport.height * mgr.dockTriggerYRatio.value)
        .clamp(76.0, max(76.0, viewport.height - 130.0))
        .toDouble();

    return Positioned(
      top: top,
      right: onRight ? 0 : null,
      left: onRight ? null : 0,
      child: GestureDetector(
        key: const Key('multitask_dock_trigger'),
        onPanUpdate: (d) {
          final nextY = ((top + d.delta.dy) / viewport.height).clamp(
            0.14,
            0.86,
          );
          final nextRight = d.globalPosition.dx >= viewport.width * 0.5;
          mgr.updateDockHandlePosition(
            yRatio: nextY,
            onRight: nextRight,
            persist: false,
          );
        },
        onPanEnd: (_) => mgr.updateDockHandlePosition(
          yRatio: mgr.dockTriggerYRatio.value,
          onRight: mgr.dockTriggerOnRight.value,
          persist: true,
        ),
        onTap: () => mgr.isDockExpanded.value = true,
        child: Semantics(
          label: '多任务停靠区与小窗 (点击展开 / 拖动调位)',
          button: true,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            width: badgeCount > 0 ? 28 : 22,
            height: 68,
            decoration: BoxDecoration(
              color: cs.surfaceContainerHigh.withValues(alpha: 0.90),
              borderRadius: onRight
                  ? const BorderRadius.horizontal(left: Radius.circular(14))
                  : const BorderRadius.horizontal(right: Radius.circular(14)),
              border: Border.all(
                color: cs.primary.withValues(alpha: 0.42),
                width: 1,
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.18),
                  blurRadius: 10,
                  offset: const Offset(0, 3),
                ),
              ],
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Container(
                  width: 3.5,
                  height: 22,
                  decoration: BoxDecoration(
                    color: cs.primary.withValues(alpha: 0.85),
                    borderRadius: BorderRadius.circular(99),
                  ),
                ),
                if (badgeCount > 0) ...[
                  const SizedBox(height: 5),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 4,
                      vertical: 1,
                    ),
                    decoration: BoxDecoration(
                      color: cs.primary,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      '$badgeCount',
                      style: TextStyle(
                        fontSize: 9.5,
                        fontWeight: FontWeight.w700,
                        color: cs.onPrimary,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  });
}

/// 最小化悬浮气泡（支持二维自由悬停、贴边磁吸、半隐藏 Peek 模式与精准关闭热区）
class _MinimizedBubble extends StatelessWidget {
  const _MinimizedBubble({
    super.key,
    required this.win,
    required this.viewport,
    required this.mgr,
  });

  final FloatingMiniWindow win;
  final Size viewport;
  final MultitaskWindowManager mgr;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final args = win.task.arguments;
    final cover = args is Map ? args['cover'] : null;
    final icon = Icon(win.task.icon, size: 22, color: win.task.accentColor);
    const double boxSize = 58.0;
    const double bubbleSize = 50.0;
    final double top = win.bubbleY
        .clamp(96.0, max(96.0, viewport.height - 96.0))
        .toDouble();
    final bool isPeek = win.bubblePeek && win.bubbleXRatio == null;
    final double? explicitLeft = win.bubbleXRatio != null
        ? (win.bubbleXRatio! * viewport.width - bubbleSize / 2)
              .clamp(6.0, max(6.0, viewport.width - boxSize - 6.0))
              .toDouble()
        : (isPeek
              ? (win.bubbleOnRight
                    ? max(0.0, viewport.width - 28.0)
                    : -26.0)
              : null);

    return Positioned(
      top: top,
      left: explicitLeft ?? (win.bubbleOnRight ? null : 10.0),
      right: explicitLeft != null ? null : (win.bubbleOnRight ? 10.0 : null),
      width: boxSize,
      height: boxSize,
      child: Opacity(
        opacity: isPeek ? 0.78 : 1.0,
        child: Stack(
          children: [
            Positioned(
              left: 2,
              bottom: 2,
              width: bubbleSize,
              height: bubbleSize,
              child: GestureDetector(
                key: Key('mini_win_bubble_${win.id}'),
                dragStartBehavior: DragStartBehavior.down,
                onPanUpdate: (d) =>
                    mgr.updateBubblePosition2D(win.id, d.delta, viewport),
                onPanEnd: (d) => mgr.settleBubblePosition(
                  win.id,
                  d.globalPosition,
                  viewport,
                  freePosition: true,
                ),
                onLongPress: () => mgr.toggleBubblePeek(win.id),
                onTap: () => mgr.restoreFromBubble(win.id),
                child: Material(
                  elevation: 8,
                  shape: const CircleBorder(),
                  color: cs.surfaceContainerHighest.withValues(alpha: 0.96),
                  child: Container(
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: win.task.accentColor.withValues(alpha: 0.85),
                        width: 2,
                      ),
                    ),
                    child: Tooltip(
                      message: isPeek
                          ? '半隐藏中 · 点击恢复「${win.task.title}」'
                          : '恢复「${win.task.title}」（长按贴边半隐藏）',
                      child: SizedBox.expand(
                        child: cover is String && cover.isNotEmpty
                            ? ClipOval(
                                child: Image.network(
                                  cover,
                                  fit: BoxFit.cover,
                                  cacheWidth: 100,
                                  errorBuilder: (_, _, _) => icon,
                                ),
                              )
                            : Center(child: icon),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            if (!isPeek)
              Positioned(
                top: 0,
                right: 0,
                child: Tooltip(
                  message: '关闭小窗',
                  child: Material(
                    color: cs.surface,
                    shape: const CircleBorder(),
                    elevation: 3,
                    child: InkWell(
                      customBorder: const CircleBorder(),
                      onTap: () => mgr.closeMiniWindow(win.id),
                      child: Container(
                        width: 20,
                        height: 20,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: cs.outlineVariant.withValues(alpha: 0.75),
                          ),
                        ),
                        child: Icon(
                          Icons.close_rounded,
                          size: 12,
                          color: cs.onSurface,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// 展开后的多任务暂存区与系统/应用内模式控制抽屉
class _MultitaskDockPanel extends StatelessWidget {
  const _MultitaskDockPanel({
    required this.mgr,
    required this.viewport,
    required this.docked,
    required this.windows,
  });

  final MultitaskWindowManager mgr;
  final Size viewport;
  final List<ParkedTaskEntry> docked;
  final List<FloatingMiniWindow> windows;

  static const _quickRoutes = <({String route, String label, IconData icon})>[
    (route: '/mall', label: '会员购', icon: Icons.shopping_bag_outlined),
    (route: '/aiAgent', label: 'AI 工作台', icon: Icons.auto_awesome_outlined),
    (route: '/workshop', label: '工坊', icon: Icons.palette_outlined),
    (route: '/fileManager', label: '文件', icon: Icons.folder_open_rounded),
    (route: '/hot', label: '热门', icon: Icons.local_fire_department_outlined),
    (route: '/setting', label: '设置', icon: Icons.settings_outlined),
  ];

  @override
  Widget build(BuildContext context) => Obx(() {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final onRight = mgr.dockTriggerOnRight.value;
    final panelWidth = min(364.0, viewport.width - 24.0);
    final panelMaxH = min(640.0, viewport.height - 88.0);
    final mode = mgr.windowMode.value;
    final currentDesc = MultitaskWindowManager.describeRoute(
      mgr.activeRoute.value,
      parameters: mgr.activeParameters,
      arguments: mgr.activeArguments,
    );

    return Positioned(
      top: max(38.0, (viewport.height - panelMaxH) * 0.42),
      right: onRight ? 12 : null,
      left: onRight ? null : 12,
      child: Material(
        key: const Key('multitask_dock_panel'),
        elevation: 14,
        borderRadius: BorderRadius.circular(22),
        color: cs.surfaceContainerLow.withValues(alpha: 0.97),
        clipBehavior: Clip.antiAlias,
        child: Container(
          width: panelWidth,
          constraints: BoxConstraints(maxHeight: panelMaxH),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(22),
            border: Border.all(
              color: cs.outlineVariant.withValues(alpha: 0.45),
            ),
          ),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                // 标题栏
                Row(
                  children: [
                    Icon(
                      Icons.auto_awesome_motion_rounded,
                      size: 19,
                      color: cs.primary,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '多任务空间与小窗',
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    if (windows.isNotEmpty)
                      TextButton(
                        style: TextButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          minimumSize: const Size(0, 28),
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        onPressed: mgr.closeAllMiniWindows,
                        child: const Text(
                          '清空小窗',
                          style: TextStyle(fontSize: 11.5),
                        ),
                      ),
                    Semantics(
                      label: '收起多任务栏',
                      button: true,
                      child: IconButton(
                        visualDensity: VisualDensity.compact,
                        onPressed: () => mgr.isDockExpanded.value = false,
                        icon: const Icon(Icons.close_rounded, size: 18),
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 8),

                // 双模切换 Segmented 控件（仅应用内 vs 系统模式）
                SizedBox(
                  width: double.infinity,
                  child: SegmentedButton<MultitaskWindowMode>(
                    showSelectedIcon: false,
                    segments: const [
                      ButtonSegment(
                        value: MultitaskWindowMode.inApp,
                        icon: Icon(
                          Icons.picture_in_picture_alt_rounded,
                          size: 15,
                        ),
                        label: Text('应用内小窗', style: TextStyle(fontSize: 12)),
                      ),
                      ButtonSegment(
                        value: MultitaskWindowMode.system,
                        icon: Icon(Icons.open_in_new_rounded, size: 15),
                        label: Text('系统模式', style: TextStyle(fontSize: 12)),
                      ),
                    ],
                    selected: {mode},
                    onSelectionChanged: (sel) => mgr.setWindowMode(sel.first),
                  ),
                ),

                const SizedBox(height: 8),

                // 当前页面快捷操作卡片
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: cs.surfaceContainerHighest.withValues(alpha: 0.45),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(
                            currentDesc.icon,
                            size: 16,
                            color: Color(currentDesc.color),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              '当前：${currentDesc.title}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.labelLarge?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(
                            child: FilledButton.tonalIcon(
                              key: const Key('multitask_park_current_btn'),
                              onPressed: () => mgr.parkCurrentPage(),
                              icon: const Icon(
                                Icons.bookmark_add_outlined,
                                size: 16,
                              ),
                              label: const Text(
                                '停靠暂存',
                                style: TextStyle(fontSize: 12),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: FilledButton.icon(
                              key: const Key('multitask_pop_current_btn'),
                              onPressed: () => mgr.popCurrentPageToMiniWindow(
                                viewportSize: viewport,
                              ),
                              icon: const Icon(
                                Icons.picture_in_picture_rounded,
                                size: 16,
                              ),
                              label: Text(
                                mode == MultitaskWindowMode.system
                                    ? '系统小窗'
                                    : '转自由小窗',
                                style: const TextStyle(fontSize: 12),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),

                // 系统模式快捷预设（Windows 置顶小窗 / 透明度 / 还原；Android Freeform / PiP）
                if (mode == MultitaskWindowMode.system) ...[
                  const SizedBox(height: 8),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: cs.primaryContainer.withValues(alpha: 0.35),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '系统窗口控制',
                          style: theme.textTheme.labelMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                            color: cs.onPrimaryContainer,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            ActionChip(
                              avatar: const Icon(
                                Icons.stay_current_portrait_rounded,
                                size: 14,
                              ),
                              label: const Text(
                                '竖屏小窗',
                                style: TextStyle(fontSize: 11.5),
                              ),
                              onPressed: () => mgr.activateSystemMiniMode(),
                            ),
                            ActionChip(
                              avatar: const Icon(
                                Icons.stay_current_landscape_rounded,
                                size: 14,
                              ),
                              label: const Text(
                                '横屏观影',
                                style: TextStyle(fontSize: 11.5),
                              ),
                              onPressed: () => mgr.activateSystemMiniMode(
                                landscapePreset: true,
                              ),
                            ),
                            ActionChip(
                              avatar: const Icon(
                                Icons.fullscreen_exit_rounded,
                                size: 14,
                              ),
                              label: const Text(
                                '还原大小',
                                style: TextStyle(fontSize: 11.5),
                              ),
                              onPressed: mgr.isSystemMiniActive.value
                                  ? mgr.restoreSystemWindow
                                  : null,
                            ),
                          ],
                        ),
                        Row(
                          children: [
                            const Text('窗口透明', style: TextStyle(fontSize: 11)),
                            Expanded(
                              child: Slider(
                                value: mgr.systemWindowOpacity.value,
                                min: 0.4,
                                max: 1.0,
                                onChanged: mgr.isSystemMiniActive.value
                                    ? mgr.setDesktopSystemOpacity
                                    : null,
                              ),
                            ),
                            Text(
                              '${(mgr.systemWindowOpacity.value * 100).round()}%',
                              style: const TextStyle(fontSize: 11),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],

                if (windows.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Text(
                        '打开中窗口 (${windows.length})',
                        style: theme.textTheme.labelMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const Spacer(),
                      TextButton.icon(
                        style: TextButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          minimumSize: const Size(0, 26),
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        onPressed: () {
                          mgr.arrangeMiniWindowsTile(viewport);
                          mgr.isDockExpanded.value = false;
                        },
                        icon: const Icon(Icons.grid_view_rounded, size: 13),
                        label: const Text('平铺', style: TextStyle(fontSize: 11)),
                      ),
                      TextButton.icon(
                        style: TextButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          minimumSize: const Size(0, 26),
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        onPressed: () {
                          mgr.arrangeMiniWindowsCascade(viewport);
                          mgr.isDockExpanded.value = false;
                        },
                        icon: const Icon(Icons.layers_outlined, size: 13),
                        label: const Text('级联', style: TextStyle(fontSize: 11)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Column(
                    children: windows
                        .map(
                          (w) => Padding(
                            padding: const EdgeInsets.only(bottom: 6),
                            child: _ActiveWindowCard(win: w, mgr: mgr),
                          ),
                        )
                        .toList(),
                  ),
                ],

                const SizedBox(height: 12),

                // 已暂存停靠页面列表
                Row(
                  children: [
                    Text(
                      '已暂存页面 (${docked.length})',
                      style: theme.textTheme.labelMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const Spacer(),
                    Text(
                      '点击快速切回或小窗呼出',
                      style: TextStyle(fontSize: 10.5, color: cs.outline),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                if (docked.isEmpty)
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                      vertical: 14,
                      horizontal: 12,
                    ),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: cs.outlineVariant.withValues(alpha: 0.4),
                      ),
                    ),
                    child: Text(
                      '尚未停靠页面，点击上方「停靠暂存」可随时存放当前页面以便单手秒切。',
                      style: TextStyle(
                        fontSize: 11.5,
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  )
                else
                  Column(
                    children: docked
                        .map(
                          (entry) => Padding(
                            padding: const EdgeInsets.only(bottom: 6),
                            child: _DockedTaskCard(
                              entry: entry,
                              mgr: mgr,
                              viewport: viewport,
                            ),
                          ),
                        )
                        .toList(),
                  ),

                const SizedBox(height: 10),
                Text(
                  '快捷副屏启动',
                  style: theme.textTheme.labelMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: _quickRoutes.map((q) {
                    return ActionChip(
                      visualDensity: VisualDensity.compact,
                      avatar: Icon(q.icon, size: 14),
                      label: Text(
                        q.label,
                        style: const TextStyle(fontSize: 11.5),
                      ),
                      onPressed: () {
                        final task = mgr.buildQuickRouteTask(q.route);
                        mgr.parkTask(task);
                        mgr.openTaskAsMiniWindow(task, viewportSize: viewport);
                      },
                    );
                  }).toList(),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  });
}

class _ActiveWindowCard extends StatelessWidget {
  const _ActiveWindowCard({required this.win, required this.mgr});

  final FloatingMiniWindow win;
  final MultitaskWindowManager mgr;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final plCtr = mgr.getAdoptedPlayer(win.id);
    final statusLabel = win.isMinimized
        ? '已挂起气泡'
        : (win.isVideoPip
              ? '应用内画中画'
              : '${win.bounds.width.round()}×${win.bounds.height.round()}');
    return Material(
      color: cs.surface,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () {
          if (win.isMinimized) {
            mgr.restoreFromBubble(win.id);
          } else {
            mgr.bringToFront(win.id);
          }
          mgr.isDockExpanded.value = false;
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          child: Row(
            children: [
              Container(
                width: 30,
                height: 30,
                decoration: BoxDecoration(
                  color: win.task.accentColor.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(
                  win.task.icon,
                  size: 16,
                  color: win.task.accentColor,
                ),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      win.task.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      statusLabel,
                      style: TextStyle(fontSize: 10.5, color: cs.outline),
                    ),
                  ],
                ),
              ),
              if (plCtr != null)
                Obx(() {
                  final muted = plCtr.volume.value <= 0;
                  return IconButton(
                    tooltip: muted ? '取消静音' : '静音窗口',
                    visualDensity: VisualDensity.compact,
                    onPressed: () => plCtr.setVolume(
                      muted ? 1.0 : 0.0,
                      showIndicator: false,
                    ),
                    icon: Icon(
                      muted
                          ? Icons.volume_off_rounded
                          : Icons.volume_up_rounded,
                      size: 16,
                    ),
                  );
                }),
              IconButton(
                tooltip: '收至暂存区',
                visualDensity: VisualDensity.compact,
                onPressed: () => mgr.parkMiniWindowToDock(win.id),
                icon: const Icon(Icons.bookmark_add_outlined, size: 16),
              ),
              IconButton(
                tooltip: '关闭小窗',
                visualDensity: VisualDensity.compact,
                onPressed: () => mgr.closeMiniWindow(win.id),
                icon: Icon(Icons.close_rounded, size: 16, color: cs.outline),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DockedTaskCard extends StatelessWidget {
  const _DockedTaskCard({
    required this.entry,
    required this.mgr,
    required this.viewport,
  });

  final ParkedTaskEntry entry;
  final MultitaskWindowManager mgr;
  final Size viewport;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Material(
      color: cs.surface,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => mgr.restoreParkedTask(entry),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          child: Row(
            children: [
              Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  color: entry.accentColor.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(9),
                ),
                child: Icon(entry.icon, size: 17, color: entry.accentColor),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      entry.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (entry.subtitle.isNotEmpty)
                      Text(
                        entry.subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 11, color: cs.outline),
                      ),
                  ],
                ),
              ),
              Semantics(
                label: '以小窗浮出',
                button: true,
                child: IconButton(
                  visualDensity: VisualDensity.compact,
                  onPressed: () =>
                      mgr.openTaskAsMiniWindow(entry, viewportSize: viewport),
                  icon: const Icon(
                    Icons.picture_in_picture_alt_rounded,
                    size: 17,
                  ),
                ),
              ),
              Semantics(
                label: '移除',
                button: true,
                child: IconButton(
                  visualDensity: VisualDensity.compact,
                  onPressed: () => mgr.removeParkedTask(entry.id),
                  icon: Icon(Icons.close_rounded, size: 16, color: cs.outline),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 三星 One UI + 米窗融合样式自由小窗窗口
class _FreeformMiniWindowFrame extends StatefulWidget {
  const _FreeformMiniWindowFrame({
    super.key,
    required this.win,
    required this.isTopMost,
    required this.viewport,
    required this.mgr,
  });

  final FloatingMiniWindow win;
  final bool isTopMost;
  final Size viewport;
  final MultitaskWindowManager mgr;

  @override
  State<_FreeformMiniWindowFrame> createState() =>
      _FreeformMiniWindowFrameState();
}

enum _ResizeEdge {
  topLeft,
  top,
  topRight,
  right,
  bottomRight,
  bottom,
  bottomLeft,
  left,
}

Rect _computeResizedRect(
  Rect start,
  Offset delta,
  _ResizeEdge edge,
  Size viewport, {
  double minW = 240.0,
  double minH = 220.0,
}) {
  final effMinW = min(minW, max(160.0, viewport.width - 24.0));
  final effMinH = min(minH, max(140.0, viewport.height - 40.0));
  double left = start.left;
  double top = start.top;
  double right = start.right;
  double bottom = start.bottom;

  switch (edge) {
    case _ResizeEdge.left:
    case _ResizeEdge.topLeft:
    case _ResizeEdge.bottomLeft:
      left = (start.left + delta.dx).clamp(8.0, right - effMinW);
    case _ResizeEdge.right:
    case _ResizeEdge.topRight:
    case _ResizeEdge.bottomRight:
      right = (start.right + delta.dx).clamp(
        left + effMinW,
        max(left + effMinW, viewport.width - 8.0),
      );
    case _ResizeEdge.top:
    case _ResizeEdge.bottom:
      break;
  }

  switch (edge) {
    case _ResizeEdge.top:
    case _ResizeEdge.topLeft:
    case _ResizeEdge.topRight:
      top = (start.top + delta.dy).clamp(24.0, bottom - effMinH);
    case _ResizeEdge.bottom:
    case _ResizeEdge.bottomLeft:
    case _ResizeEdge.bottomRight:
      bottom = (start.bottom + delta.dy).clamp(
        top + effMinH,
        max(top + effMinH, viewport.height - 12.0),
      );
    case _ResizeEdge.left:
    case _ResizeEdge.right:
      break;
  }

  return Rect.fromLTRB(left, top, right, bottom);
}

MouseCursor _cursorForEdge(_ResizeEdge edge) => switch (edge) {
  _ResizeEdge.left || _ResizeEdge.right => SystemMouseCursors.resizeLeftRight,
  _ResizeEdge.top || _ResizeEdge.bottom => SystemMouseCursors.resizeUpDown,
  _ResizeEdge.topLeft ||
  _ResizeEdge.bottomRight => SystemMouseCursors.resizeUpLeftDownRight,
  _ResizeEdge.topRight ||
  _ResizeEdge.bottomLeft => SystemMouseCursors.resizeUpRightDownLeft,
};

class _FreeformMiniWindowFrameState extends State<_FreeformMiniWindowFrame> {
  Rect? _dragBounds;
  Offset? _moveStartGlobal;
  Rect? _moveStartRect;
  Offset? _resizeStartGlobal;
  Rect? _resizeStartRect;
  _ResizeEdge? _resizeEdge;
  late Widget _cachedHost;

  @override
  void initState() {
    super.initState();
    _cachedHost = _buildHost();
  }

  @override
  void didUpdateWidget(covariant _FreeformMiniWindowFrame oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.win.task.id != widget.win.task.id ||
        oldWidget.win.task.route != widget.win.task.route ||
        oldWidget.win.task.customBuilder != widget.win.task.customBuilder) {
      _cachedHost = _buildHost();
    }
    // 窗口位置由外部恢复/吸附同步后，若非拖拽中则清除本地覆盖
    if (_moveStartGlobal == null &&
        _resizeStartGlobal == null &&
        _dragBounds != null &&
        oldWidget.win.bounds != widget.win.bounds) {
      _dragBounds = null;
    }
  }

  Widget _buildHost() {
    return RepaintBoundary(
      child: _MiniWindowPageHost(
        winId: widget.win.id,
        task: widget.win.task,
        mgr: widget.mgr,
        onExpandFull: () =>
            widget.mgr.expandMiniWindowToFullPage(widget.win.id),
      ),
    );
  }

  Rect get _effectiveBounds => _dragBounds ?? widget.win.bounds;

  void _finishMove() {
    final finalRect = _dragBounds;
    setState(() {
      _moveStartGlobal = null;
      _moveStartRect = null;
      _dragBounds = null;
    });
    if (finalRect != null) {
      widget.mgr
        ..updateWindowBounds(widget.win.id, finalRect, widget.viewport)
        ..snapWindowEdge(widget.win.id, widget.viewport);
    }
  }

  void _finishResize() {
    final finalRect = _dragBounds;
    setState(() {
      _resizeStartGlobal = null;
      _resizeStartRect = null;
      _resizeEdge = null;
      _dragBounds = null;
    });
    if (finalRect != null) {
      widget.mgr.updateWindowBounds(widget.win.id, finalRect, widget.viewport);
    }
  }

  Widget _buildResizeHandle(
    _ResizeEdge edge, {
    Key? key,
    double? left,
    double? top,
    double? right,
    double? bottom,
    double? width,
    double? height,
    Widget? child,
  }) {
    return Positioned(
      left: left,
      top: top,
      right: right,
      bottom: bottom,
      width: width,
      height: height,
      child: MouseRegion(
        cursor: _cursorForEdge(edge),
        child: GestureDetector(
          key: key,
          behavior: HitTestBehavior.opaque,
          dragStartBehavior: DragStartBehavior.down,
          onPanStart: (d) {
            if (!widget.isTopMost) {
              widget.mgr.bringToFront(widget.win.id);
            }
            final start = _effectiveBounds;
            setState(() {
              _resizeStartGlobal = d.globalPosition;
              _resizeStartRect = start;
              _resizeEdge = edge;
              _dragBounds = start;
            });
          },
          onPanUpdate: (d) {
            if (_resizeStartGlobal == null ||
                _resizeStartRect == null ||
                _resizeEdge == null) {
              return;
            }
            final next = _computeResizedRect(
              _resizeStartRect!,
              d.globalPosition - _resizeStartGlobal!,
              _resizeEdge!,
              widget.viewport,
            );
            setState(() => _dragBounds = next);
          },
          onPanEnd: (_) => _finishResize(),
          onPanCancel: _finishResize,
          child: child ?? const SizedBox.expand(),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final win = widget.win;
    final bounds = widget.mgr.clampBoundsToViewport(
      _effectiveBounds,
      widget.viewport,
    );
    const double headerHeight = 38;
    final bodySize = Size(
      bounds.width,
      max(120.0, bounds.height - headerHeight),
    );

    return Positioned.fromRect(
      rect: bounds,
      child: Opacity(
        opacity: win.opacity,
        child: Listener(
          onPointerDown: (_) {
            if (!widget.isTopMost) {
              widget.mgr.bringToFront(win.id);
            }
          },
          child: Material(
            key: Key('mini_win_frame_${win.id}'),
            elevation: widget.isTopMost ? 16 : 8,
            borderRadius: BorderRadius.circular(18),
            clipBehavior: Clip.antiAlias,
            color: cs.surface,
            child: _WindowScopedOverlay(
              child: Container(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(
                    color: _resizeStartGlobal != null
                        ? cs.primary
                        : (widget.isTopMost
                              ? cs.primary.withValues(alpha: 0.65)
                              : cs.outlineVariant.withValues(alpha: 0.55)),
                    width: _resizeStartGlobal != null || widget.isTopMost
                        ? 1.6
                        : 1.0,
                  ),
                ),
                child: Stack(
                  children: [
                    Column(
                      children: [
                        // 三星 One UI 顶部拖拽胶囊与窗口标题栏（1:1 跟手位移，zero slop 跳变；双击标题切换宽高预设）
                        GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          dragStartBehavior: DragStartBehavior.down,
                          onPanStart: (d) {
                            if (!widget.isTopMost) {
                              widget.mgr.bringToFront(win.id);
                            }
                            final start = _effectiveBounds;
                            setState(() {
                              _moveStartGlobal = d.globalPosition;
                              _moveStartRect = start;
                              _dragBounds = start;
                            });
                          },
                          onPanUpdate: (d) {
                            if (_moveStartGlobal == null ||
                                _moveStartRect == null) {
                              return;
                            }
                            final next = widget.mgr.clampBoundsToViewport(
                              _moveStartRect!.shift(
                                d.globalPosition - _moveStartGlobal!,
                              ),
                              widget.viewport,
                            );
                            setState(() => _dragBounds = next);
                          },
                          onPanEnd: (_) => _finishMove(),
                          onPanCancel: _finishMove,
                          child: Container(
                            height: headerHeight,
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                            decoration: BoxDecoration(
                              color: cs.surfaceContainerHighest.withValues(
                                alpha: 0.85,
                              ),
                              border: Border(
                                bottom: BorderSide(
                                  color: cs.outlineVariant.withValues(
                                    alpha: 0.3,
                                  ),
                                ),
                              ),
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  win.task.icon,
                                  size: 15,
                                  color: win.task.accentColor,
                                ),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: GestureDetector(
                                    behavior: HitTestBehavior.opaque,
                                    onDoubleTap: () {
                                      final isWide = bounds.width >= 560;
                                      widget.mgr.setWindowPresetSize(
                                        win.id,
                                        isWide
                                            ? const Size(380, 520)
                                            : const Size(660, 520),
                                        widget.viewport,
                                      );
                                    },
                                    child: Align(
                                      alignment: Alignment.centerLeft,
                                      child: Text(
                                        win.task.title,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                                // 三星 One UI 居中胶囊把手（点击呼出快捷浮窗菜单）
                                GestureDetector(
                                  key: Key('mini_win_handle_${win.id}'),
                                  behavior: HitTestBehavior.opaque,
                                  onTap: () =>
                                      widget.mgr.toggleHeaderMenu(win.id),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 6,
                                      vertical: 8,
                                    ),
                                    child: Container(
                                      width: 36,
                                      height: 5,
                                      decoration: BoxDecoration(
                                        color: win.showHeaderMenu
                                            ? cs.primary
                                            : cs.onSurfaceVariant.withValues(
                                                alpha: 0.5,
                                              ),
                                        borderRadius: BorderRadius.circular(99),
                                      ),
                                    ),
                                  ),
                                ),
                                if (bounds.width >= 320)
                                  Padding(
                                    padding: const EdgeInsets.only(right: 4),
                                    child: Text(
                                      '${bounds.width.round()}×${bounds.height.round()}',
                                      style: TextStyle(
                                        fontSize: 9.5,
                                        color: cs.outline,
                                        fontFeatures: const [
                                          FontFeature.tabularFigures(),
                                        ],
                                      ),
                                    ),
                                  ),
                                InkWell(
                                  borderRadius: BorderRadius.circular(999),
                                  onTap: () =>
                                      widget.mgr.togglePinWindow(win.id),
                                  child: Tooltip(
                                    message: win.isPinned
                                        ? '已固定（切换页面不隐藏）'
                                        : '固定悬浮（切换页面保留显示）',
                                    child: Padding(
                                      padding: const EdgeInsets.all(4),
                                      child: Icon(
                                        win.isPinned
                                            ? Icons.push_pin_rounded
                                            : Icons.push_pin_outlined,
                                        size: 14,
                                        color: win.isPinned
                                            ? cs.primary
                                            : cs.onSurfaceVariant,
                                      ),
                                    ),
                                  ),
                                ),
                                InkWell(
                                  borderRadius: BorderRadius.circular(999),
                                  onTap: () =>
                                      widget.mgr.minimizeToBubble(win.id),
                                  child: Padding(
                                    padding: const EdgeInsets.all(4),
                                    child: Icon(
                                      Icons.remove_rounded,
                                      size: 16,
                                      color: cs.onSurfaceVariant,
                                    ),
                                  ),
                                ),
                                InkWell(
                                  borderRadius: BorderRadius.circular(999),
                                  onTap: () =>
                                      widget.mgr.closeMiniWindow(win.id),
                                  child: Padding(
                                    padding: const EdgeInsets.all(5),
                                    child: Icon(
                                      Icons.close_rounded,
                                      size: 16,
                                      color: cs.onSurfaceVariant,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 2),
                              ],
                            ),
                          ),
                        ),

                        // 小窗实时交互正文内容区（原生尺寸裁剪，不用 FittedBox 破坏指针命中与原生渲染）
                        Expanded(
                          child: ClipRect(
                            child: MediaQuery(
                              data: MediaQuery.of(context).copyWith(
                                size: bodySize,
                                padding: EdgeInsets.zero,
                                viewPadding: EdgeInsets.zero,
                              ),
                              child: _cachedHost,
                            ),
                          ),
                        ),
                      ],
                    ),

                    if (win.showHeaderMenu)
                      Positioned.fill(
                        top: headerHeight,
                        child: GestureDetector(
                          behavior: HitTestBehavior.translucent,
                          onTap: () => widget.mgr.toggleHeaderMenu(win.id),
                        ),
                      ),

                    // 三星 One UI 点击胶囊弹出的快捷悬浮操控条（含尺寸预设 + 透明度调节 + 快速切换）
                    if (win.showHeaderMenu)
                      Positioned(
                        top: headerHeight + 6,
                        left: 10,
                        right: 10,
                        child: Center(
                          child: _OneUiQuickActionBar(
                            key: Key('mini_win_menu_${win.id}'),
                            win: win,
                            mgr: widget.mgr,
                            viewport: widget.viewport,
                          ),
                        ),
                      ),

                    // 拖拽调整窗口尺寸时的实时像素徽章
                    if (_resizeStartGlobal != null)
                      Positioned(
                        bottom: 10,
                        left: 0,
                        right: 0,
                        child: Center(
                          child: IgnorePointer(
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: cs.inverseSurface.withValues(alpha: 0.9),
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Text(
                                '${bounds.width.round()} × ${bounds.height.round()}',
                                style: TextStyle(
                                  color: cs.onInverseSurface,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),

                    // 8 方向自由拖拽改尺寸边界与四角热区（左右上下边 + 四角）
                    _buildResizeHandle(
                      _ResizeEdge.left,
                      left: 0,
                      top: 16,
                      bottom: 16,
                      width: 7,
                    ),
                    _buildResizeHandle(
                      _ResizeEdge.right,
                      right: 0,
                      top: 16,
                      bottom: 16,
                      width: 7,
                    ),
                    _buildResizeHandle(
                      _ResizeEdge.top,
                      top: 0,
                      left: 16,
                      right: 16,
                      height: 6,
                    ),
                    _buildResizeHandle(
                      _ResizeEdge.bottom,
                      bottom: 0,
                      left: 16,
                      right: 16,
                      height: 7,
                    ),
                    _buildResizeHandle(
                      _ResizeEdge.topLeft,
                      left: 0,
                      top: 0,
                      width: 10,
                      height: 10,
                    ),
                    _buildResizeHandle(
                      _ResizeEdge.topRight,
                      right: 0,
                      top: 0,
                      width: 6,
                      height: 6,
                    ),
                    _buildResizeHandle(
                      _ResizeEdge.bottomLeft,
                      left: 0,
                      bottom: 0,
                      width: 18,
                      height: 18,
                    ),
                    _buildResizeHandle(
                      _ResizeEdge.bottomRight,
                      key: Key('mini_win_resize_${win.id}'),
                      right: 0,
                      bottom: 0,
                      width: 24,
                      height: 24,
                      child: Align(
                        alignment: Alignment.bottomRight,
                        child: Padding(
                          padding: const EdgeInsets.all(4),
                          child: Icon(
                            Icons.drag_handle_rounded,
                            size: 13,
                            color: cs.outline.withValues(alpha: 0.75),
                          ),
                        ),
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
}

/// 为每个浮动小窗提供严格限定在窗体范围内部的 Overlay 上下文（供 Slider/Tooltip 等使用，不覆盖主屏幕）
class _WindowScopedOverlay extends StatefulWidget {
  const _WindowScopedOverlay({required this.child});

  final Widget child;

  @override
  State<_WindowScopedOverlay> createState() => _WindowScopedOverlayState();
}

class _WindowScopedOverlayState extends State<_WindowScopedOverlay> {
  final ValueNotifier<Widget?> _childNotifier = ValueNotifier<Widget?>(null);

  @override
  void initState() {
    super.initState();
    _childNotifier.value = widget.child;
  }

  @override
  void didUpdateWidget(covariant _WindowScopedOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    _childNotifier.value = widget.child;
  }

  @override
  void dispose() {
    _childNotifier.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return HeroMode(
      enabled: false,
      child: Overlay(
        initialEntries: [
          OverlayEntry(
            builder: (_) => ValueListenableBuilder<Widget?>(
              valueListenable: _childNotifier,
              builder: (_, child, _) => child ?? const SizedBox.shrink(),
            ),
          ),
        ],
      ),
    );
  }
}

class _OneUiQuickActionBar extends StatelessWidget {
  const _OneUiQuickActionBar({
    super.key,
    required this.win,
    required this.mgr,
    required this.viewport,
  });

  final FloatingMiniWindow win;
  final MultitaskWindowManager mgr;
  final Size viewport;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final sizePresets = <(String, Size)>[
      ('紧凑', const Size(320, 440)),
      ('标准', const Size(420, 580)),
      ('宽屏', const Size(640, 500)),
      (
        '大图',
        Size(min(840, viewport.width * 0.72), min(640, viewport.height * 0.8)),
      ),
    ];
    return Material(
      elevation: 10,
      color: cs.inverseSurface.withValues(alpha: 0.94),
      borderRadius: BorderRadius.circular(20),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Wrap(
              spacing: 4,
              children: [
                Semantics(
                  label: win.isPinned ? '取消固定' : '固定悬浮窗',
                  button: true,
                  child: IconButton(
                    iconSize: 18,
                    color: win.isPinned
                        ? cs.inversePrimary
                        : cs.onInverseSurface,
                    onPressed: () => mgr.togglePinWindow(win.id),
                    icon: Icon(
                      win.isPinned
                          ? Icons.push_pin_rounded
                          : Icons.push_pin_outlined,
                    ),
                  ),
                ),
                Semantics(
                  label: '收入悬浮气泡',
                  button: true,
                  child: IconButton(
                    iconSize: 18,
                    color: cs.onInverseSurface,
                    onPressed: () => mgr.minimizeToBubble(win.id),
                    icon: const Icon(Icons.bubble_chart_outlined),
                  ),
                ),
                Semantics(
                  label: '透明度调节',
                  button: true,
                  child: IconButton(
                    iconSize: 18,
                    color: win.showOpacityBar
                        ? cs.inversePrimary
                        : cs.onInverseSurface,
                    onPressed: () => mgr.toggleOpacityBar(win.id),
                    icon: const Icon(Icons.opacity_rounded),
                  ),
                ),
                Semantics(
                  label: '收至多任务区',
                  button: true,
                  child: IconButton(
                    iconSize: 18,
                    color: cs.onInverseSurface,
                    onPressed: () => mgr.parkMiniWindowToDock(win.id),
                    icon: const Icon(Icons.dock_rounded),
                  ),
                ),
                Semantics(
                  label: '全屏展开',
                  button: true,
                  child: IconButton(
                    iconSize: 18,
                    color: cs.onInverseSurface,
                    onPressed: () => mgr.expandMiniWindowToFullPage(win.id),
                    icon: const Icon(Icons.open_in_full_rounded),
                  ),
                ),
                Semantics(
                  label: '关闭小窗',
                  button: true,
                  child: IconButton(
                    iconSize: 18,
                    color: cs.errorContainer,
                    onPressed: () => mgr.closeMiniWindow(win.id),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Wrap(
              spacing: 6,
              runSpacing: 4,
              alignment: WrapAlignment.center,
              children: [
                for (final p in sizePresets)
                  InkWell(
                    borderRadius: BorderRadius.circular(999),
                    onTap: () =>
                        mgr.setWindowPresetSize(win.id, p.$2, viewport),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: cs.onInverseSurface.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        p.$1,
                        style: TextStyle(
                          fontSize: 10.5,
                          color: cs.onInverseSurface,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            if (win.showOpacityBar)
              SizedBox(
                width: 220,
                height: 28,
                child: Row(
                  children: [
                    Icon(
                      Icons.brightness_4_outlined,
                      size: 13,
                      color: cs.onInverseSurface,
                    ),
                    Expanded(
                      child: Slider(
                        value: win.opacity,
                        min: 0.35,
                        max: 1.0,
                        onChanged: (v) => mgr.setWindowOpacity(win.id, v),
                      ),
                    ),
                    Text(
                      '${(win.opacity * 100).round()}%',
                      style: TextStyle(
                        fontSize: 10.5,
                        color: cs.onInverseSurface,
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// 在小窗内安全承载目标页面内容（独立控制器作用域 + 嵌套路由栈 + 多实例视频托管）
class _MiniWindowPageHost extends StatefulWidget {
  const _MiniWindowPageHost({
    required this.winId,
    required this.task,
    required this.mgr,
    required this.onExpandFull,
  });

  final String winId;
  final ParkedTaskEntry task;
  final MultitaskWindowManager mgr;
  final VoidCallback onExpandFull;

  @override
  State<_MiniWindowPageHost> createState() => _MiniWindowPageHostState();
}

class _MiniWindowPageHostState extends State<_MiniWindowPageHost> {
  static const _quickNavOnlyRoutes = <String>{'/', '/home', '/mine', '/story'};

  int _routeSeq = 0;
  double? _adoptedLongPressStartY;

  void _finishAdoptedLongPress(PlPlayerController plCtr) {
    final startY = _adoptedLongPressStartY;
    _adoptedLongPressStartY = null;
    if (startY == null) return;
    if (plCtr.isSwipeUpReadyToLock.value) {
      plCtr.lockLongPressSpeed();
    } else {
      plCtr.setLongPressStatus(false);
      plCtr.resetSwipeUpHint();
    }
  }

  Widget? _buildRouteContent({
    required String rawRoute,
    required Object? arguments,
    required Map<String, String>? parameters,
    required String scopeTag,
  }) {
    final uri = Uri.tryParse(rawRoute);
    final clean = (uri != null && uri.path.isNotEmpty)
        ? uri.path
        : rawRoute.split('?').first;

    if (scopeTag.endsWith('_root') && widget.task.customBuilder != null) {
      return Builder(builder: widget.task.customBuilder!);
    }

    if (_quickNavOnlyRoutes.contains(clean)) {
      return _MiniQuickNavCard(
        task: widget.task,
        mgr: widget.mgr,
        winId: widget.winId,
        onExpandFull: widget.onExpandFull,
      );
    }

    final mergedParams = <String, String>{
      if (uri != null) ...uri.queryParameters,
      ...?parameters,
    };

    Widget buildTarget() {
      if (clean == '/workshop') {
        return WorkshopPage(
          controllerTag: 'mini_workshop_${widget.winId}_$scopeTag',
        );
      }
      if (clean == '/podcast') {
        return PodcastPage(
          controllerTag: 'mini_podcast_${widget.winId}_$scopeTag',
        );
      }
      if (clean == '/searchTrending') {
        return SearchTrendingPage(
          controllerTag: 'mini_trending_${widget.winId}_$scopeTag',
        );
      }
      final matched = Routes.getPages.firstWhereOrNull((p) => p.name == clean);
      if (matched == null) {
        return _MiniFallbackActionCard(
          task: widget.task,
          onExpandFull: widget.onExpandFull,
        );
      }
      return matched.page();
    }

    return MiniWindowRouteLifecycleHost(
      windowId: widget.winId,
      scopeTag: scopeTag,
      arguments: arguments,
      parameters: mergedParams.isEmpty ? null : mergedParams,
      isolatedPlayer: clean == '/videoV' || clean == '/liveRoom',
      builder: (_) => buildTarget(),
    );
  }

  Widget _wrapNestedNavigator() {
    return HeroControllerScope.none(
      child: Navigator(
        initialRoute: widget.task.route,
        onGenerateInitialRoutes: (_, initialRoute) {
          final scopeTag = 'mini_${widget.winId}_root';
          final child =
              _buildRouteContent(
                rawRoute: initialRoute,
                arguments: widget.task.arguments,
                parameters: widget.task.parameters,
                scopeTag: scopeTag,
              ) ??
              _MiniFallbackActionCard(
                task: widget.task,
                onExpandFull: widget.onExpandFull,
              );
          return [
            MaterialPageRoute<void>(
              settings: RouteSettings(
                name: initialRoute,
                arguments: widget.task.arguments,
              ),
              builder: (_) => PopScope(canPop: false, child: child),
            ),
          ];
        },
        onGenerateRoute: (settings) {
          final seq = ++_routeSeq;
          final scopeTag = 'mini_${widget.winId}_$seq';
          final pushArgs = settings.arguments;
          final Object? resolvedArgs = pushArgs is MiniWindowPushArgs
              ? pushArgs.arguments
              : pushArgs;
          final Map<String, String>? resolvedParams =
              pushArgs is MiniWindowPushArgs ? pushArgs.parameters : null;
          final rawRoute = settings.name ?? '/';
          return MaterialPageRoute<dynamic>(
            settings: settings,
            builder: (_) =>
                _buildRouteContent(
                  rawRoute: rawRoute,
                  arguments: resolvedArgs,
                  parameters: resolvedParams,
                  scopeTag: scopeTag,
                ) ??
                _MiniFallbackActionCard(
                  task: widget.task,
                  onExpandFull: widget.onExpandFull,
                ),
          );
        },
      ),
    );
  }

  Widget _buildAdoptedPlayerHost(
    BuildContext context,
    PlPlayerController plCtr,
  ) {
    final cs = Theme.of(context).colorScheme;
    final task = widget.task;
    return Container(
      color: Colors.black,
      child: Column(
        children: [
          Expanded(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onLongPressStart: (d) {
                if (plCtr.isLive || !plCtr.playerStatus.isPlaying) return;
                _adoptedLongPressStartY = d.globalPosition.dy;
                HapticFeedback.lightImpact();
                plCtr.setLongPressStatus(true);
              },
              onLongPressMoveUpdate: (d) {
                if (_adoptedLongPressStartY != null) {
                  plCtr.updateSwipeUpLockProgress(
                    d.globalPosition.dy - _adoptedLongPressStartY!,
                  );
                }
              },
              onLongPressEnd: (_) => _finishAdoptedLongPress(plCtr),
              onLongPressCancel: () => _finishAdoptedLongPress(plCtr),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Obx(() {
                    final vc = plCtr.rxVideoController.value;
                    if (vc == null) {
                      return const Center(
                        child: Icon(
                          Icons.play_circle_outline,
                          color: Colors.white54,
                          size: 42,
                        ),
                      );
                    }
                    return FittedBox(
                      fit: BoxFit.contain,
                      child: SimpleVideo(
                        key: ValueKey(vc),
                        controller: vc,
                        fill: Colors.black,
                      ),
                    );
                  }),
                  Positioned(
                    top: 8,
                    left: 8,
                    right: 8,
                    child: IgnorePointer(
                      child: Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.black54,
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              plCtr.isLive ? '直播实时流' : '小窗播放中',
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 10,
                              ),
                            ),
                          ),
                          if (task.subtitle.isNotEmpty) ...[
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                task.subtitle,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Colors.white70,
                                  fontSize: 10.5,
                                  shadows: [
                                    Shadow(blurRadius: 4, color: Colors.black),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                  Obx(() {
                    final holding = plCtr.longPressStatus.value;
                    final locked = plCtr.isSpeedLocked.value;
                    if (!holding && !locked) {
                      return const SizedBox.shrink();
                    }
                    final state = locked
                        ? SpeedLockHintState(
                            phase: SpeedLockPhase.locked,
                            speed: plCtr.playbackSpeed,
                            progress: 1.0,
                          )
                        : SpeedLockHintState(
                            phase: plCtr.isSwipeUpReadyToLock.value
                                ? SpeedLockPhase.readyToLock
                                : SpeedLockPhase.swipingUp,
                            speed: plCtr.playbackSpeed,
                            progress: plCtr.swipeUpLockProgress.value,
                          );
                    return Positioned(
                      top: 34,
                      left: 0,
                      right: 0,
                      child: Center(
                        child: SpeedLockOverlay(
                          state: state,
                          onUnlock: plCtr.unlockSpeed,
                        ),
                      ),
                    );
                  }),
                ],
              ),
            ),
          ),
          if (!plCtr.isLive)
            Obx(() {
              final dur = max(1, plCtr.duration.value);
              final pos = plCtr.position.value.clamp(0, dur);
              return Padding(
                padding: const EdgeInsets.fromLTRB(10, 4, 10, 0),
                child: Row(
                  children: [
                    Text(
                      DurationUtils.formatDuration(pos),
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 10,
                      ),
                    ),
                    Expanded(
                      child: SliderTheme(
                        data: SliderTheme.of(context).copyWith(
                          trackHeight: 2.5,
                          thumbShape: const RoundSliderThumbShape(
                            enabledThumbRadius: 5,
                          ),
                          overlayShape: const RoundSliderOverlayShape(
                            overlayRadius: 10,
                          ),
                        ),
                        child: Slider(
                          value: pos.toDouble(),
                          min: 0,
                          max: dur.toDouble(),
                          activeColor: cs.primary,
                          inactiveColor: Colors.white24,
                          onChanged: (v) =>
                              plCtr.seekTo(Duration(seconds: v.round())),
                        ),
                      ),
                    ),
                    Text(
                      DurationUtils.formatDuration(dur),
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 10,
                      ),
                    ),
                  ],
                ),
              );
            }),
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 2, 8, 6),
            child: Row(
              children: [
                _MiniVideoPlayPauseBtn(plCtr: plCtr),
                Obx(() {
                  final muted = plCtr.volume.value <= 0;
                  return IconButton(
                    visualDensity: VisualDensity.compact,
                    constraints: const BoxConstraints(
                      minWidth: 28,
                      minHeight: 28,
                    ),
                    padding: EdgeInsets.zero,
                    iconSize: 17,
                    color: Colors.white70,
                    tooltip: muted ? '取消静音' : '静音',
                    onPressed: () => plCtr.setVolume(
                      muted ? 1.0 : 0.0,
                      showIndicator: false,
                    ),
                    icon: Icon(
                      muted ? Icons.volume_off_rounded : Icons.volume_up_rounded,
                    ),
                  );
                }),
                if (!plCtr.isLive) ...[
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    constraints: const BoxConstraints(
                      minWidth: 28,
                      minHeight: 28,
                    ),
                    padding: EdgeInsets.zero,
                    iconSize: 18,
                    color: Colors.white70,
                    tooltip: '快退 10 秒',
                    onPressed: () => plCtr.seekTo(
                      Duration(seconds: max(0, plCtr.position.value - 10)),
                    ),
                    icon: const Icon(Icons.replay_10_rounded),
                  ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    constraints: const BoxConstraints(
                      minWidth: 28,
                      minHeight: 28,
                    ),
                    padding: EdgeInsets.zero,
                    iconSize: 18,
                    color: Colors.white70,
                    tooltip: '快进 10 秒',
                    onPressed: () {
                      final dur = plCtr.duration.value;
                      final next = plCtr.position.value + 10;
                      plCtr.seekTo(
                        Duration(seconds: dur > 0 ? min(dur, next) : next),
                      );
                    },
                    icon: const Icon(Icons.forward_10_rounded),
                  ),
                  Obx(() {
                    const speeds = [1.0, 1.25, 1.5, 2.0];
                    final cur = plCtr.playbackSpeed;
                    return TextButton(
                      style: TextButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                        minimumSize: const Size(0, 26),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      onPressed: () {
                        if (plCtr.isSpeedLocked.value) {
                          plCtr.unlockSpeed();
                          return;
                        }
                        final next = speeds.firstWhere(
                          (s) => s > cur + 0.05,
                          orElse: () => speeds.first,
                        );
                        plCtr.setPlaybackSpeed(next);
                      },
                      child: Text(
                        '${cur == cur.roundToDouble() ? cur.toStringAsFixed(0) : cur}x',
                        style: const TextStyle(
                          color: Colors.white70,
                          fontSize: 11,
                        ),
                      ),
                    );
                  }),
                ],
                Expanded(
                  child: Text(
                    task.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 11.5,
                    ),
                  ),
                ),
                TextButton(
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    minimumSize: const Size(0, 28),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  onPressed: widget.onExpandFull,
                  child: const Text('全屏观看', style: TextStyle(fontSize: 11.5)),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final adoptedPlCtr =
        widget.mgr.getAdoptedPlayer(widget.winId) ??
        (widget.mgr.adoptedVideoTaskId.value == widget.task.id &&
                widget.mgr.adoptedPlayers.isEmpty
            ? PlPlayerController.instance
            : null);
    if (adoptedPlCtr != null && widget.task.customBuilder == null) {
      return _buildAdoptedPlayerHost(context, adoptedPlCtr);
    }
    return _wrapNestedNavigator();
  }
}

class _MiniFallbackActionCard extends StatelessWidget {
  const _MiniFallbackActionCard({
    required this.task,
    required this.onExpandFull,
  });

  final ParkedTaskEntry task;
  final VoidCallback onExpandFull;

  List<(String, String)> _extractMetadata() {
    final out = <(String, String)>[];
    final clean = task.route.split('?').first;
    out.add(('路由', clean));
    final params = task.parameters ?? const <String, String>{};
    final args = task.arguments is Map ? task.arguments as Map : const {};
    void addIf(String label, dynamic val) {
      final s = val?.toString().trim() ?? '';
      if (s.isNotEmpty && s != 'null' && s != '0') {
        out.add((label, s));
      }
    }

    addIf('BVID', params['bvid'] ?? args['bvid']);
    addIf('CID', params['cid'] ?? args['cid']);
    addIf('UP MID', params['mid'] ?? args['mid']);
    addIf('关键词', params['keyword'] ?? args['keyword']);
    addIf('番剧/剧集', params['seasonId'] ?? args['seasonId']);
    addIf('链接', params['url'] ?? args['url']);
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final meta = _extractMetadata();
    final argsMap = task.arguments is Map ? task.arguments as Map : null;
    final urlHint =
        task.parameters?['url'] ?? argsMap?['url']?.toString() ?? task.route;

    return Material(
      color: cs.surface,
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: cs.surfaceContainerLow,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: cs.outlineVariant.withValues(alpha: 0.4),
                ),
              ),
              child: Row(
                children: [
                  CircleAvatar(
                    radius: 20,
                    backgroundColor: task.accentColor.withValues(alpha: 0.16),
                    child: Icon(task.icon, size: 20, color: task.accentColor),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          task.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        if (task.subtitle.isNotEmpty) ...[
                          const SizedBox(height: 2),
                          Text(
                            task.subtitle,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 11, color: cs.outline),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final entry in meta)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: cs.surfaceContainerHighest.withValues(alpha: 0.65),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      '${entry.$1}: ${entry.$2}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11,
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    onPressed: onExpandFull,
                    icon: const Icon(Icons.open_in_full_rounded, size: 16),
                    label: const Text('切换到全屏打开'),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton.filledTonal(
                  tooltip: '复制路径/链接',
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: urlHint));
                    SmartDialog.showToast('已复制页面路径/链接');
                  },
                  icon: const Icon(Icons.copy_rounded, size: 17),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _MiniQuickNavCard extends StatefulWidget {
  const _MiniQuickNavCard({
    required this.task,
    required this.mgr,
    required this.winId,
    required this.onExpandFull,
  });

  final ParkedTaskEntry task;
  final MultitaskWindowManager mgr;
  final String winId;
  final VoidCallback onExpandFull;

  @override
  State<_MiniQuickNavCard> createState() => _MiniQuickNavCardState();
}

class _MiniQuickNavCardState extends State<_MiniQuickNavCard> {
  final TextEditingController _searchCtr = TextEditingController();

  static const _shortcuts =
      <({String route, String label, String desc, IconData icon})>[
        (
          route: '/mall',
          label: '会员购小店',
          desc: '手办/购物车/订单',
          icon: Icons.shopping_bag_outlined,
        ),
        (
          route: '/workshop',
          label: '工坊集市',
          desc: '画师与约稿工坊',
          icon: Icons.palette_outlined,
        ),
        (
          route: '/podcast',
          label: '听视频 · 播客',
          desc: '精选音频与随心听',
          icon: Icons.podcasts_rounded,
        ),
        (
          route: '/aiAgent',
          label: 'AI 工作台',
          desc: '智能体与自主接管',
          icon: Icons.auto_awesome_outlined,
        ),
        (
          route: '/fileManager',
          label: '文件管家',
          desc: '下载与外部 WebDAV',
          icon: Icons.folder_open_rounded,
        ),
        (
          route: '/manuscripts',
          label: '稿件管理',
          desc: '投稿审核与编辑',
          icon: Icons.video_library_outlined,
        ),
        (
          route: '/search',
          label: '全站搜索',
          desc: '视频 / UP 主检索',
          icon: Icons.search_rounded,
        ),
        (
          route: '/setting',
          label: '应用设置',
          desc: '画中画 / CDN 测速',
          icon: Icons.settings_outlined,
        ),
      ];

  @override
  void dispose() {
    _searchCtr.dispose();
    super.dispose();
  }

  void _quickSearch() {
    final kw = _searchCtr.text.trim();
    if (kw.isEmpty) return;
    Get.toNamed(
      '/searchResult',
      parameters: {'keyword': kw, 'searchType': '0'},
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final plCtr = PlPlayerController.instance;
    final mq = MediaQuery.sizeOf(context);
    final twoCols = mq.width >= 360;

    return Material(
      color: cs.surface,
      child: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: cs.surfaceContainerLow,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: cs.outlineVariant.withValues(alpha: 0.4),
              ),
            ),
            child: Row(
              children: [
                CircleAvatar(
                  radius: 17,
                  backgroundColor: widget.task.accentColor.withValues(
                    alpha: 0.16,
                  ),
                  child: Icon(
                    widget.task.icon,
                    size: 17,
                    color: widget.task.accentColor,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        widget.task.title,
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        '当前小窗 ${mq.width.round()}×${mq.height.round()} · 暂存 ${widget.mgr.dockedTasks.length} 项',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 11, color: cs.outline),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          // 快捷全站搜索直达条
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _searchCtr,
                  style: const TextStyle(fontSize: 12.5),
                  textInputAction: TextInputAction.search,
                  onSubmitted: (_) => _quickSearch(),
                  decoration: InputDecoration(
                    hintText: '直接搜 B 站视频 / UP 主...',
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 8,
                    ),
                    prefixIcon: const Icon(Icons.search_rounded, size: 17),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              FilledButton.tonal(
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  minimumSize: const Size(0, 34),
                ),
                onPressed: _quickSearch,
                child: const Text('搜索', style: TextStyle(fontSize: 12)),
              ),
            ],
          ),
          if (plCtr != null) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: cs.primaryContainer.withValues(alpha: 0.4),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                children: [
                  Icon(Icons.play_circle_filled, size: 18, color: cs.primary),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '后台媒体播放中 · 快捷开关画中画',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: cs.onSurface,
                      ),
                    ),
                  ),
                  TextButton(
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      minimumSize: const Size(0, 26),
                    ),
                    onPressed: () =>
                        widget.mgr.enterInAppVideoPip(viewportSize: mq),
                    child: const Text('应用内画中画', style: TextStyle(fontSize: 11)),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 12),
          Text(
            '小窗快捷直达（支持多开独立交互）',
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: cs.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 8),
          GridView.count(
            crossAxisCount: twoCols ? 2 : 1,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 6,
            crossAxisSpacing: 6,
            childAspectRatio: twoCols ? 2.5 : 4.2,
            children: [
              for (final s in _shortcuts)
                InkWell(
                  borderRadius: BorderRadius.circular(10),
                  onTap: () {
                    final entry = widget.mgr.buildQuickRouteTask(s.route);
                    widget.mgr.openTaskAsMiniWindow(entry);
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: cs.surfaceContainerHighest.withValues(alpha: 0.45),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Row(
                      children: [
                        Icon(s.icon, size: 17, color: cs.primary),
                        const SizedBox(width: 7),
                        Expanded(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                s.label,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              Text(
                                s.desc,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 9.5,
                                  color: cs.outline,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: widget.onExpandFull,
              icon: const Icon(Icons.open_in_full_rounded, size: 16),
              label: const Text('切回主窗口全屏'),
            ),
          ),
        ],
      ),
    );
  }
}

/// 可嵌入各页面 AppBar 的快捷多任务操作菜单（点击即停靠暂存或转自由小窗）
class MultitaskAppBarAction extends StatelessWidget {
  const MultitaskAppBarAction({
    super.key,
    this.title,
    this.subtitle,
    this.icon,
    this.customBuilder,
    this.compact = true,
  });

  final String? title;
  final String? subtitle;
  final IconData? icon;
  final WidgetBuilder? customBuilder;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<String>(
      tooltip: '多任务停靠 / 小窗打开',
      icon: Icon(
        Icons.picture_in_picture_alt_rounded,
        size: compact ? 20 : 22,
      ),
      onSelected: (act) {
        final mgr = MultitaskWindowManager.to;
        final vp = MediaQuery.sizeOf(context);
        switch (act) {
          case 'park':
            mgr.parkCurrentPage(
              title: title,
              subtitle: subtitle,
              icon: icon,
              customBuilder: customBuilder,
            );
          case 'pop':
            mgr.popCurrentPageToMiniWindow(
              title: title,
              subtitle: subtitle,
              icon: icon,
              customBuilder: customBuilder,
              viewportSize: vp,
            );
          case 'dock':
            mgr.isDockExpanded.value = true;
          case 'system':
            mgr
              ..setWindowMode(MultitaskWindowMode.system)
              ..activateSystemMiniMode();
        }
      },
      itemBuilder: (_) => const [
        PopupMenuItem(
          value: 'park',
          child: ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.bookmark_add_outlined, size: 18),
            title: Text('停靠至多任务区'),
          ),
        ),
        PopupMenuItem(
          value: 'pop',
          child: ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.picture_in_picture_rounded, size: 18),
            title: Text('当前页转为自由小窗'),
          ),
        ),
        PopupMenuItem(
          value: 'system',
          child: ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.open_in_new_rounded, size: 18),
            title: Text('系统级置顶小窗'),
          ),
        ),
        PopupMenuItem(
          value: 'dock',
          child: ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.auto_awesome_motion_rounded, size: 18),
            title: Text('展开多任务面板'),
          ),
        ),
      ],
    );
  }
}

class _MiniVideoPlayPauseBtn extends StatefulWidget {
  const _MiniVideoPlayPauseBtn({required this.plCtr});

  final PlPlayerController plCtr;

  @override
  State<_MiniVideoPlayPauseBtn> createState() => _MiniVideoPlayPauseBtnState();
}

class _MiniVideoPlayPauseBtnState extends State<_MiniVideoPlayPauseBtn> {
  late bool _isPlaying = widget.plCtr.playerStatus.isPlaying;

  void _onStatus(PlayerStatus status) {
    if (!mounted) return;
    setState(() => _isPlaying = status.isPlaying);
  }

  @override
  void initState() {
    super.initState();
    widget.plCtr.addStatusLister(_onStatus);
  }

  @override
  void didUpdateWidget(covariant _MiniVideoPlayPauseBtn oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.plCtr != widget.plCtr) {
      oldWidget.plCtr.removeStatusLister(_onStatus);
      widget.plCtr.addStatusLister(_onStatus);
      _isPlaying = widget.plCtr.playerStatus.isPlaying;
    }
  }

  @override
  void dispose() {
    widget.plCtr.removeStatusLister(_onStatus);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return IconButton(
      iconSize: 20,
      color: Colors.white,
      onPressed: () {
        if (widget.plCtr.playerStatus.isPlaying) {
          widget.plCtr.pause();
        } else {
          widget.plCtr.play();
        }
      },
      icon: Icon(
        _isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
      ),
    );
  }
}

/// 独立无框应用内视频画中画浮窗：支持 4 角预设/拖动位置记忆、1:1 跟手拖拽、缩放与快捷控制 HUD
class _InAppVideoPipFrame extends StatefulWidget {
  const _InAppVideoPipFrame({
    super.key,
    required this.win,
    required this.isTopMost,
    required this.viewport,
    required this.mgr,
  });

  final FloatingMiniWindow win;
  final bool isTopMost;
  final Size viewport;
  final MultitaskWindowManager mgr;

  @override
  State<_InAppVideoPipFrame> createState() => _InAppVideoPipFrameState();
}

class _InAppVideoPipFrameState extends State<_InAppVideoPipFrame> {
  Rect? _dragBounds;
  Offset? _dragStartGlobal;
  Rect? _dragStartRect;
  Rect? _pinchStartRect;
  bool _isPinching = false;
  Offset? _resizeStartGlobal;
  Rect? _resizeStartRect;
  _ResizeEdge? _resizeEdge;
  double? _seekPreview;
  bool _showHud = false;
  bool _showPosPopover = false;
  bool _hovered = false;
  double _volumeBeforeMute = 1.0;
  DateTime? _lastTapAt;
  Offset? _lastTapLocalPos;
  double? _longPressStartY;
  String? _seekFeedback;
  Timer? _hudHideTimer;
  Timer? _seekFeedbackTimer;

  PlPlayerController? get _player {
    final adopted = widget.mgr.getAdoptedPlayer(widget.win.id);
    if (adopted != null) return adopted;
    final pipCount = widget.mgr.miniWindows.where((w) => w.isVideoPip).length;
    if (widget.mgr.adoptedVideoTaskId.value == widget.win.task.id ||
        (pipCount <= 1 && widget.mgr.adoptedPlayers.isEmpty)) {
      return PlPlayerController.instance;
    }
    return null;
  }

  @override
  void dispose() {
    _hudHideTimer?.cancel();
    _seekFeedbackTimer?.cancel();
    super.dispose();
  }

  void _armHudAutoHide(PlPlayerController? plCtr) {
    _hudHideTimer?.cancel();
    if (!_showHud ||
        _showPosPopover ||
        _hovered ||
        _seekPreview != null ||
        plCtr == null ||
        !plCtr.playerStatus.isPlaying) {
      return;
    }
    _hudHideTimer = Timer(const Duration(seconds: 4), () {
      if (!mounted || _hovered || _showPosPopover || _seekPreview != null) {
        return;
      }
      setState(() => _showHud = false);
    });
  }

  void _flashSeekFeedback(String label) {
    _seekFeedbackTimer?.cancel();
    setState(() => _seekFeedback = label);
    _seekFeedbackTimer = Timer(const Duration(milliseconds: 850), () {
      if (mounted) {
        setState(() => _seekFeedback = null);
      }
    });
  }

  void _finishLongPress(PlPlayerController? plCtr) {
    final startY = _longPressStartY;
    _longPressStartY = null;
    if (startY == null || plCtr == null) return;
    if (plCtr.isSwipeUpReadyToLock.value) {
      plCtr.lockLongPressSpeed();
    } else {
      plCtr.setLongPressStatus(false);
      plCtr.resetSwipeUpHint();
    }
  }

  @override
  void didUpdateWidget(covariant _InAppVideoPipFrame oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_dragStartGlobal == null &&
        _resizeStartGlobal == null &&
        !_isPinching &&
        _dragBounds != null &&
        oldWidget.win.bounds != widget.win.bounds) {
      _dragBounds = null;
    }
  }

  Rect get _effectiveBounds => _dragBounds ?? widget.win.bounds;

  double get _safeAspect {
    final a = widget.win.aspectRatio;
    return (a != null && a.isFinite && a > 0) ? a.clamp(0.45, 2.2) : (16 / 9);
  }

  void _finishDrag({Velocity? velocity}) {
    var finalRect = _dragBounds;
    if (finalRect != null && velocity != null) {
      final v = velocity.pixelsPerSecond;
      if (v.distance > 950) {
        final projected = finalRect.shift(v * 0.14);
        finalRect = widget.mgr.clampPipBoundsToViewport(
          projected,
          widget.viewport,
        );
      }
    }
    if (finalRect != null) {
      widget.mgr.updateInAppPipDraggedBounds(
        widget.win.id,
        finalRect,
        widget.viewport,
        commit: true,
      );
    }
    setState(() {
      _dragStartGlobal = null;
      _dragStartRect = null;
      _pinchStartRect = null;
      _isPinching = false;
      _dragBounds = null;
    });
  }

  void _finishResize() {
    final finalRect = _dragBounds;
    if (finalRect != null) {
      widget.mgr.updateInAppPipResizedBounds(
        widget.win.id,
        finalRect,
        widget.viewport,
        commit: true,
      );
    }
    setState(() {
      _resizeStartGlobal = null;
      _resizeStartRect = null;
      _resizeEdge = null;
      _dragStartGlobal = null;
      _dragStartRect = null;
      _pinchStartRect = null;
      _isPinching = false;
      _dragBounds = null;
    });
  }

  void _handleBodyTapUp(
    Offset localPos,
    Size boundsSize,
    PlPlayerController? plCtr,
  ) {
    final now = DateTime.now();
    if (_lastTapAt != null &&
        now.difference(_lastTapAt!) <= const Duration(milliseconds: 280) &&
        (_lastTapLocalPos == null ||
            (localPos - _lastTapLocalPos!).distance <= 36.0)) {
      _lastTapAt = null;
      _lastTapLocalPos = null;
      if (plCtr != null && !plCtr.isLive && boundsSize.width > 120) {
        if (localPos.dx < boundsSize.width * 0.28) {
          final target = max(0, plCtr.position.value - 10);
          plCtr.seekTo(Duration(seconds: target));
          _flashSeekFeedback('快退 10s');
          return;
        }
        if (localPos.dx > boundsSize.width * 0.72) {
          final dur = plCtr.duration.value;
          final next = plCtr.position.value + 10;
          plCtr.seekTo(Duration(seconds: dur > 0 ? min(dur, next) : next));
          _flashSeekFeedback('快进 10s');
          return;
        }
      }
      widget.mgr.expandMiniWindowToFullPage(widget.win.id);
      return;
    }
    _lastTapAt = now;
    _lastTapLocalPos = localPos;
    setState(() {
      _showHud = !_showHud;
      if (!_showHud) _showPosPopover = false;
    });
    _armHudAutoHide(plCtr);
  }

  int _previewPosition(int position) => _seekPreview?.round() ?? position;

  void _cycleScale() {
    const presets = [0.6, 0.85, 1.0, 1.35, 1.75, 2.1];
    final current = widget.mgr.inAppPipScale.value;
    final next = presets.firstWhere(
      (s) => s > current + 0.05,
      orElse: () => presets.first,
    );
    widget.mgr.setInAppPipScale(next, viewportSize: widget.viewport);
  }

  void _nudgeScale(double delta) {
    final next = (widget.mgr.inAppPipScale.value + delta).clamp(0.55, 2.2);
    widget.mgr.setInAppPipScale(next, viewportSize: widget.viewport);
  }

  Widget _compactAction(String label, IconData icon, VoidCallback action) {
    return IconButton(
      tooltip: label,
      icon: Icon(icon, color: Colors.white, size: 16),
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints.tightFor(width: 26, height: 26),
      style: IconButton.styleFrom(
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        minimumSize: Size.zero,
        padding: EdgeInsets.zero,
      ),
      onPressed: action,
    );
  }

  Widget _compactHeader() => FittedBox(
    fit: BoxFit.scaleDown,
    alignment: Alignment.center,
    child: Row(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        _compactAction(
          '返回原页面',
          Icons.open_in_full_rounded,
          () => widget.mgr.expandMiniWindowToFullPage(widget.win.id),
        ),
        _compactAction(
          '最小化气泡',
          Icons.remove_rounded,
          () => widget.mgr.minimizeToBubble(widget.win.id),
        ),
        _compactAction(
          '更多小窗操作',
          Icons.more_vert_rounded,
          () => setState(() => _showPosPopover = !_showPosPopover),
        ),
        _compactAction(
          '关闭画中画',
          Icons.close_rounded,
          () => widget.mgr.closeMiniWindow(widget.win.id),
        ),
      ],
    ),
  );

  Widget _compactActions() {
    final cs = Theme.of(context).colorScheme;
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
      padding: const EdgeInsets.all(6),
      decoration: BoxDecoration(
        color: Colors.black87,
        borderRadius: BorderRadius.circular(10),
      ),
      child: SingleChildScrollView(
        child: Wrap(
          spacing: 4,
          runSpacing: 4,
          alignment: WrapAlignment.center,
          children: [
            InkWell(
              borderRadius: BorderRadius.circular(6),
              onTap: _cycleScale,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                decoration: BoxDecoration(
                  color: Colors.white12,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Obx(
                  () => Text(
                    '缩放 ${(widget.mgr.inAppPipScale.value * 100).round()}%',
                    style: const TextStyle(color: Colors.white, fontSize: 10),
                  ),
                ),
              ),
            ),
            for (final pos in InAppPipPosition.values)
              InkWell(
                borderRadius: BorderRadius.circular(6),
                onTap: () {
                  setState(() => _showPosPopover = false);
                  widget.mgr.setInAppPipPositionPreset(
                    pos,
                    viewportSize: widget.viewport,
                  );
                },
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: widget.mgr.inAppPipPosition.value == pos
                        ? cs.primary
                        : Colors.white12,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    pos.desc.replaceAll('（默认）', ''),
                    style: const TextStyle(color: Colors.white, fontSize: 10),
                  ),
                ),
              ),
            InkWell(
              borderRadius: BorderRadius.circular(6),
              onTap: () => widget.mgr.closeMiniWindow(widget.win.id),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                decoration: BoxDecoration(
                  color: cs.error.withValues(alpha: 0.75),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: const Text(
                  '关闭画中画',
                  style: TextStyle(color: Colors.white, fontSize: 10),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Rect _computeAspectPipResizeRect(
    Rect start,
    Offset delta,
    _ResizeEdge edge,
  ) {
    final aspect = _safeAspect;
    const double minW = 148.0;
    const double minH = 104.0;
    final double effMinW = max(minW, minH * aspect);
    final double maxViewportW = max(
      effMinW,
      min(widget.viewport.width - 16.0, (widget.viewport.height - 36.0) * aspect),
    );

    final bool hasLeft =
        edge == _ResizeEdge.left ||
        edge == _ResizeEdge.topLeft ||
        edge == _ResizeEdge.bottomLeft;
    final bool hasRight =
        edge == _ResizeEdge.right ||
        edge == _ResizeEdge.topRight ||
        edge == _ResizeEdge.bottomRight;
    final bool hasTop =
        edge == _ResizeEdge.top ||
        edge == _ResizeEdge.topLeft ||
        edge == _ResizeEdge.topRight;
    final bool hasBottom =
        edge == _ResizeEdge.bottom ||
        edge == _ResizeEdge.bottomLeft ||
        edge == _ResizeEdge.bottomRight;

    double? candWFromX;
    if (hasLeft) candWFromX = start.width - delta.dx;
    if (hasRight) candWFromX = start.width + delta.dx;

    double? candWFromY;
    if (hasTop) candWFromY = (start.height - delta.dy) * aspect;
    if (hasBottom) candWFromY = (start.height + delta.dy) * aspect;

    double targetW;
    if (candWFromX != null && candWFromY != null) {
      targetW =
          (candWFromX - start.width).abs() >= (candWFromY - start.width).abs()
          ? candWFromX
          : candWFromY;
    } else {
      targetW = candWFromX ?? candWFromY ?? start.width;
    }
    targetW = targetW.clamp(effMinW, maxViewportW).toDouble();
    final double targetH = targetW / aspect;

    // 贴近视口边缘拉伸时允许对侧锚点顺滑内移，彻底消除右下角停靠无法放大的死角
    double newLeft;
    if (hasLeft && !hasRight) {
      newLeft = start.right - targetW;
      if (newLeft < 8.0) newLeft = 8.0;
    } else if (hasRight && !hasLeft) {
      newLeft = start.left;
      if (newLeft + targetW > widget.viewport.width - 8.0) {
        newLeft = max(8.0, widget.viewport.width - 8.0 - targetW);
      }
    } else {
      newLeft = start.center.dx - targetW / 2;
    }

    double newTop;
    if (hasTop && !hasBottom) {
      newTop = start.bottom - targetH;
      if (newTop < 24.0) newTop = 24.0;
    } else if (hasBottom && !hasTop) {
      newTop = start.top;
      if (newTop + targetH > widget.viewport.height - 12.0) {
        newTop = max(24.0, widget.viewport.height - 12.0 - targetH);
      }
    } else {
      newTop = start.center.dy - targetH / 2;
    }

    return widget.mgr.clampPipBoundsToViewport(
      Rect.fromLTWH(newLeft, newTop, targetW, targetH),
      widget.viewport,
    );
  }

  Widget _buildPipResizeHandle(
    _ResizeEdge edge, {
    double? left,
    double? top,
    double? right,
    double? bottom,
    double? width,
    double? height,
    Widget? child,
  }) {
    return Positioned(
      left: left,
      top: top,
      right: right,
      bottom: bottom,
      width: width,
      height: height,
      child: MouseRegion(
        cursor: _cursorForEdge(edge),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          dragStartBehavior: DragStartBehavior.down,
          onPanStart: (d) {
            if (!widget.isTopMost) {
              widget.mgr.bringToFront(widget.win.id);
            }
            final start = _effectiveBounds;
            setState(() {
              _resizeStartGlobal = d.globalPosition;
              _resizeStartRect = start;
              _resizeEdge = edge;
              _dragBounds = start;
            });
          },
          onPanUpdate: (d) {
            if (_resizeStartGlobal == null ||
                _resizeStartRect == null ||
                _resizeEdge == null) {
              return;
            }
            final delta = d.globalPosition - _resizeStartGlobal!;
            final next = _computeAspectPipResizeRect(
              _resizeStartRect!,
              delta,
              _resizeEdge!,
            );
            setState(() => _dragBounds = next);
          },
          onPanEnd: (_) => _finishResize(),
          onPanCancel: _finishResize,
          child: child ?? const SizedBox.expand(),
        ),
      ),
    );
  }

  Widget _cornerGripMarker(Alignment alignment, Color color) {
    return Align(
      alignment: alignment,
      child: Padding(
        padding: const EdgeInsets.all(4),
        child: Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(
            border: Border(
              top: (alignment == Alignment.topLeft ||
                      alignment == Alignment.topRight)
                  ? BorderSide(color: color, width: 2.2)
                  : BorderSide.none,
              bottom: (alignment == Alignment.bottomLeft ||
                      alignment == Alignment.bottomRight)
                  ? BorderSide(color: color, width: 2.2)
                  : BorderSide.none,
              left: (alignment == Alignment.topLeft ||
                      alignment == Alignment.bottomLeft)
                  ? BorderSide(color: color, width: 2.2)
                  : BorderSide.none,
              right: (alignment == Alignment.topRight ||
                      alignment == Alignment.bottomRight)
                  ? BorderSide(color: color, width: 2.2)
                  : BorderSide.none,
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final win = widget.win;
    final bounds = widget.mgr.clampPipBoundsToViewport(
      _effectiveBounds,
      widget.viewport,
    );
    final plCtr = _player;
    final isInteracting =
        _dragStartGlobal != null || _resizeStartGlobal != null || _isPinching;
    final hudVisible =
        _showHud || _showPosPopover || _hovered || isInteracting;
    final compact = bounds.width < 280 || bounds.height < 165;
    final gripColor = Colors.white.withValues(
      alpha: hudVisible ? 0.85 : 0.35,
    );

    return Positioned(
      left: bounds.left,
      top: bounds.top,
      width: bounds.width,
      height: bounds.height,
      child: Opacity(
        opacity: win.opacity,
        child: Listener(
          onPointerDown: (_) {
            if (!widget.isTopMost) {
              widget.mgr.bringToFront(win.id);
            }
          },
          onPointerSignal: (event) {
            if (event is PointerScrollEvent) {
              _nudgeScale(-event.scrollDelta.dy / 1600);
            }
          },
          child: MouseRegion(
            cursor: _dragStartGlobal != null
                ? SystemMouseCursors.grabbing
                : SystemMouseCursors.grab,
            onEnter: (_) => setState(() => _hovered = true),
            onExit: (_) => setState(() => _hovered = false),
            child: Material(
              key: Key('in_app_pip_${win.id}'),
              elevation: widget.isTopMost ? 16 : 10,
              borderRadius: BorderRadius.circular(14),
              clipBehavior: Clip.antiAlias,
              color: Colors.black,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: (_resizeStartGlobal != null || _isPinching)
                        ? cs.primary
                        : (_dragStartGlobal != null
                              ? cs.primary.withValues(alpha: 0.72)
                              : Colors.white.withValues(alpha: 0.24)),
                    width: isInteracting ? 1.8 : 1.0,
                  ),
                ),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    // 底层统一手势面：单指/鼠标 1:1 自由拖动、双指捏合缩放、长按倍速+上滑锁定、单击显隐 HUD、左右双击快进退/中间双击全屏
                    Positioned.fill(
                      child: RawGestureDetector(
                        behavior: HitTestBehavior.opaque,
                        gestures: <Type, GestureRecognizerFactory>{
                          TapGestureRecognizer:
                              GestureRecognizerFactoryWithHandlers<
                                TapGestureRecognizer
                              >(TapGestureRecognizer.new, (inst) {
                                inst.onTapUp = (d) => _handleBodyTapUp(
                                  d.localPosition,
                                  bounds.size,
                                  plCtr,
                                );
                              }),
                          LongPressGestureRecognizer:
                              GestureRecognizerFactoryWithHandlers<
                                LongPressGestureRecognizer
                              >(
                                () => LongPressGestureRecognizer(
                                  duration: const Duration(milliseconds: 300),
                                ),
                                (inst) {
                                  inst
                                    ..onLongPressStart = (d) {
                                      if (plCtr == null ||
                                          plCtr.isLive ||
                                          !plCtr.playerStatus.isPlaying) {
                                        return;
                                      }
                                      _longPressStartY = d.globalPosition.dy;
                                      HapticFeedback.lightImpact();
                                      plCtr.setLongPressStatus(true);
                                    }
                                    ..onLongPressMoveUpdate = (d) {
                                      if (_longPressStartY != null &&
                                          plCtr != null) {
                                        plCtr.updateSwipeUpLockProgress(
                                          d.globalPosition.dy -
                                              _longPressStartY!,
                                        );
                                      }
                                    }
                                    ..onLongPressEnd = (_) {
                                      _finishLongPress(plCtr);
                                    }
                                    ..onLongPressCancel = () {
                                      _finishLongPress(plCtr);
                                    };
                                },
                              ),
                          ScaleGestureRecognizer:
                              GestureRecognizerFactoryWithHandlers<
                                ScaleGestureRecognizer
                              >(
                                ScaleGestureRecognizer.new,
                                (inst) {
                                  inst
                                    ..onStart = (d) {
                                      if (!widget.isTopMost) {
                                        widget.mgr.bringToFront(widget.win.id);
                                      }
                                      final start = _effectiveBounds;
                                      setState(() {
                                        _dragStartGlobal = d.focalPoint;
                                        _dragStartRect = start;
                                        _pinchStartRect = start;
                                        _isPinching = d.pointerCount >= 2;
                                        _dragBounds = start;
                                      });
                                    }
                                    ..onUpdate = (d) {
                                      if (_dragStartGlobal == null ||
                                          _dragStartRect == null) {
                                        return;
                                      }
                                      if (d.pointerCount >= 2 ||
                                          (d.scale - 1.0).abs() > 0.03) {
                                        final base =
                                            _pinchStartRect ?? _dragStartRect!;
                                        final aspect = _safeAspect;
                                        const double effMinW = 148.0;
                                        final double maxViewportW = max(
                                          effMinW,
                                          min(
                                            widget.viewport.width - 16.0,
                                            (widget.viewport.height - 36.0) *
                                                aspect,
                                          ),
                                        );
                                        final targetW = (base.width * d.scale)
                                            .clamp(effMinW, maxViewportW)
                                            .toDouble();
                                        final targetH = targetW / aspect;
                                        final focalShift =
                                            d.focalPoint - _dragStartGlobal!;
                                        final center = base.center + focalShift;
                                        final next = widget.mgr
                                            .clampPipBoundsToViewport(
                                              Rect.fromCenter(
                                                center: center,
                                                width: targetW,
                                                height: targetH,
                                              ),
                                              widget.viewport,
                                            );
                                        setState(() {
                                          _isPinching = true;
                                          _dragBounds = next;
                                        });
                                      } else {
                                        final next = widget.mgr
                                            .clampPipBoundsToViewport(
                                              _dragStartRect!.shift(
                                                d.focalPoint -
                                                    _dragStartGlobal!,
                                              ),
                                              widget.viewport,
                                            );
                                        setState(() {
                                          _dragBounds = next;
                                        });
                                      }
                                    }
                                    ..onEnd = (d) {
                                      if (_isPinching) {
                                        _finishResize();
                                      } else {
                                        _finishDrag(velocity: d.velocity);
                                      }
                                    };
                                },
                              ),
                        },
                        child: plCtr != null
                            ? AbsorbPointer(
                                child: Obx(() {
                                  final vc = plCtr.rxVideoController.value;
                                  if (vc == null) {
                                    return const Center(
                                      child: Icon(
                                        Icons.play_circle_outline_rounded,
                                        color: Colors.white54,
                                        size: 36,
                                      ),
                                    );
                                  }
                                  return ColoredBox(
                                    color: Colors.black,
                                    child: FittedBox(
                                      fit: BoxFit.contain,
                                      child: SimpleVideo(
                                        key: ValueKey(vc),
                                        controller: vc,
                                        fill: Colors.black,
                                      ),
                                    ),
                                  );
                                }),
                              )
                            : Container(
                                color: cs.surfaceContainerHighest.withValues(
                                  alpha: 0.25,
                                ),
                                alignment: Alignment.center,
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const Icon(
                                      Icons.picture_in_picture_alt_rounded,
                                      color: Colors.white70,
                                      size: 28,
                                    ),
                                    const SizedBox(height: 6),
                                    Padding(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 10,
                                      ),
                                      child: Text(
                                        win.task.title,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 12,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(height: 8),
                                    Wrap(
                                      spacing: 8,
                                      runSpacing: 6,
                                      alignment: WrapAlignment.center,
                                      children: [
                                        if (win.task.route
                                                .split('?')
                                                .first ==
                                            '/videoV' ||
                                            win.task.route
                                                .split('?')
                                                .first ==
                                                '/liveRoom')
                                          InkWell(
                                            borderRadius: BorderRadius.circular(
                                              999,
                                            ),
                                            onTap: () {
                                              final task = win.task;
                                              widget.mgr.closeMiniWindow(win.id);
                                              widget.mgr.openTaskAsMiniWindow(
                                                task,
                                              );
                                            },
                                            child: Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                    horizontal: 10,
                                                    vertical: 4,
                                                  ),
                                              decoration: BoxDecoration(
                                                color: Colors.white.withValues(
                                                  alpha: 0.16,
                                                ),
                                                borderRadius:
                                                    BorderRadius.circular(999),
                                              ),
                                              child: const Text(
                                                '小窗内播放',
                                                style: TextStyle(
                                                  color: Colors.white,
                                                  fontSize: 11,
                                                  fontWeight: FontWeight.w600,
                                                ),
                                              ),
                                            ),
                                          ),
                                        InkWell(
                                          borderRadius: BorderRadius.circular(
                                            999,
                                          ),
                                          onTap: () => widget.mgr
                                              .expandMiniWindowToFullPage(
                                                win.id,
                                              ),
                                          child: Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 10,
                                              vertical: 4,
                                            ),
                                            decoration: BoxDecoration(
                                              color: cs.primary.withValues(
                                                alpha: 0.88,
                                              ),
                                              borderRadius:
                                                  BorderRadius.circular(999),
                                            ),
                                            child: Text(
                                              '返回原页面',
                                              style: TextStyle(
                                                color: cs.onPrimary,
                                                fontSize: 11,
                                                fontWeight: FontWeight.w600,
                                              ),
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                      ),
                    ),
                    if (plCtr != null)
                      Obx(() {
                        final holding = plCtr.longPressStatus.value;
                        final locked = plCtr.isSpeedLocked.value;
                        if (!holding && !locked) {
                          return const SizedBox.shrink();
                        }
                        final state = locked
                            ? SpeedLockHintState(
                                phase: SpeedLockPhase.locked,
                                speed: plCtr.playbackSpeed,
                                progress: 1.0,
                              )
                            : SpeedLockHintState(
                                phase: plCtr.isSwipeUpReadyToLock.value
                                    ? SpeedLockPhase.readyToLock
                                    : SpeedLockPhase.swipingUp,
                                speed: plCtr.playbackSpeed,
                                progress: plCtr.swipeUpLockProgress.value,
                              );
                        return Positioned(
                          top: 28,
                          left: 8,
                          right: 8,
                          child: Center(
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: SpeedLockOverlay(
                                state: state,
                                onUnlock: plCtr.unlockSpeed,
                              ),
                            ),
                          ),
                        );
                      }),
                    if (_seekFeedback != null)
                      Center(
                        child: IgnorePointer(
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.black87,
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              _seekFeedback!,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ),
                      ),
                    if (!hudVisible)
                      Positioned(
                        top: 8,
                        left: 16,
                        child: IgnorePointer(
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (plCtr?.isLive == true)
                                Container(
                                  margin: const EdgeInsets.only(right: 5),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: cs.error.withValues(alpha: 0.85),
                                    borderRadius: BorderRadius.circular(999),
                                  ),
                                  child: const Text(
                                    'LIVE',
                                    style: TextStyle(
                                      color: Colors.white,
                                      fontSize: 9.5,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              if (plCtr != null)
                                Obx(
                                  () => plCtr.playbackSpeed != 1.0
                                      ? Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 6,
                                            vertical: 2,
                                          ),
                                          decoration: BoxDecoration(
                                            color: Colors.black54,
                                            borderRadius: BorderRadius.circular(
                                              999,
                                            ),
                                          ),
                                          child: Text(
                                            '${plCtr.playbackSpeed}X',
                                            style: const TextStyle(
                                              color: Colors.white,
                                              fontSize: 9.5,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                        )
                                      : const SizedBox.shrink(),
                                ),
                            ],
                          ),
                        ),
                      ),
                    AnimatedOpacity(
                      opacity: hudVisible ? 1 : 0,
                      duration: const Duration(milliseconds: 140),
                      child: IgnorePointer(
                        ignoring: !hudVisible,
                        child: DecoratedBox(
                          decoration: const BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [
                                Color(0xA6000000),
                                Color(0x00000000),
                                Color(0xB8000000),
                              ],
                              stops: [0.0, 0.45, 1.0],
                            ),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 6,
                            ),
                            child: Column(
                              children: [
                                // 顶部拖拽把手与操作栏：在空余区域按住可直接拖移位置
                                GestureDetector(
                                  behavior: HitTestBehavior.translucent,
                                  dragStartBehavior: DragStartBehavior.down,
                                  onPanStart: (d) {
                                    if (!widget.isTopMost) {
                                      widget.mgr.bringToFront(widget.win.id);
                                    }
                                    final start = _effectiveBounds;
                                    setState(() {
                                      _dragStartGlobal = d.globalPosition;
                                      _dragStartRect = start;
                                      _dragBounds = start;
                                    });
                                  },
                                  onPanUpdate: (d) {
                                    if (_dragStartGlobal == null ||
                                        _dragStartRect == null) {
                                      return;
                                    }
                                    final next = widget.mgr
                                        .clampPipBoundsToViewport(
                                          _dragStartRect!.shift(
                                            d.globalPosition -
                                                _dragStartGlobal!,
                                          ),
                                          widget.viewport,
                                        );
                                    setState(() => _dragBounds = next);
                                  },
                                  onPanEnd: (d) =>
                                      _finishDrag(velocity: d.velocity),
                                  onPanCancel: () => _finishDrag(),
                                  child: compact
                                      ? _compactHeader()
                                      : Padding(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 4,
                                            vertical: 2,
                                          ),
                                          child: Row(
                                            children: [
                                              Flexible(
                                                child: InkWell(
                                                  borderRadius:
                                                      BorderRadius.circular(999),
                                                  onTap: () => setState(
                                                    () => _showPosPopover =
                                                        !_showPosPopover,
                                                  ),
                                                  child: Container(
                                                    padding:
                                                        const EdgeInsets.symmetric(
                                                          horizontal: 6,
                                                          vertical: 3,
                                                        ),
                                                    decoration: BoxDecoration(
                                                      color: _showPosPopover
                                                          ? cs.primary
                                                          : Colors.black54,
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                            999,
                                                          ),
                                                    ),
                                                    child: Row(
                                                      mainAxisSize:
                                                          MainAxisSize.min,
                                                      children: [
                                                        const Icon(
                                                          Icons
                                                              .my_location_rounded,
                                                          size: 12.5,
                                                          color: Colors.white,
                                                        ),
                                                        const SizedBox(
                                                          width: 4,
                                                        ),
                                                        Flexible(
                                                          child: Obx(
                                                            () => Text(
                                                              widget
                                                                  .mgr
                                                                  .inAppPipPosition
                                                                  .value
                                                                  .desc
                                                                  .replaceAll(
                                                                    '（默认）',
                                                                    '',
                                                                  ),
                                                              maxLines: 1,
                                                              overflow:
                                                                  TextOverflow
                                                                      .ellipsis,
                                                              style:
                                                                  const TextStyle(
                                                                    color: Colors
                                                                        .white,
                                                                    fontSize:
                                                                        10.5,
                                                                  ),
                                                            ),
                                                          ),
                                                        ),
                                                      ],
                                                    ),
                                                  ),
                                                ),
                                              ),
                                              const SizedBox(width: 4),
                                              InkWell(
                                                borderRadius:
                                                    BorderRadius.circular(999),
                                                onTap: _cycleScale,
                                                child: Container(
                                                  padding:
                                                      const EdgeInsets.symmetric(
                                                        horizontal: 6,
                                                        vertical: 3,
                                                      ),
                                                  decoration: BoxDecoration(
                                                    color: Colors.black54,
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                          999,
                                                        ),
                                                  ),
                                                  child: Obx(
                                                    () => Text(
                                                      '${(widget.mgr.inAppPipScale.value * 100).round()}%',
                                                      style: const TextStyle(
                                                        color: Colors.white,
                                                        fontSize: 10.5,
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                              ),
                                              IconButton(
                                                visualDensity:
                                                    VisualDensity.compact,
                                                constraints:
                                                    const BoxConstraints(
                                                      minWidth: 24,
                                                      minHeight: 24,
                                                    ),
                                                padding: EdgeInsets.zero,
                                                iconSize: 15,
                                                color: Colors.white,
                                                tooltip: '切至系统/桌面画中画',
                                                onPressed: () {
                                                  widget.mgr
                                                      .triggerPipWithAutoFallback(
                                                        mediaArguments:
                                                            win.task.arguments,
                                                        title: win.task.title,
                                                        subtitle:
                                                            win.task.subtitle,
                                                        viewportSize:
                                                            widget.viewport,
                                                      );
                                                },
                                                icon: const Icon(
                                                  Icons
                                                      .picture_in_picture_outlined,
                                                ),
                                              ),
                                              IconButton(
                                                visualDensity:
                                                    VisualDensity.compact,
                                                constraints:
                                                    const BoxConstraints(
                                                      minWidth: 24,
                                                      minHeight: 24,
                                                    ),
                                                padding: EdgeInsets.zero,
                                                iconSize: 16,
                                                color: Colors.white,
                                                tooltip: '最小化气泡',
                                                onPressed: () => widget.mgr
                                                    .minimizeToBubble(win.id),
                                                icon: const Icon(
                                                  Icons.remove_rounded,
                                                ),
                                              ),
                                              IconButton(
                                                visualDensity:
                                                    VisualDensity.compact,
                                                constraints:
                                                    const BoxConstraints(
                                                      minWidth: 24,
                                                      minHeight: 24,
                                                    ),
                                                padding: EdgeInsets.zero,
                                                iconSize: 16,
                                                color: Colors.white,
                                                tooltip: '返回原页面',
                                                onPressed: () => widget.mgr
                                                    .expandMiniWindowToFullPage(
                                                      win.id,
                                                    ),
                                                icon: const Icon(
                                                  Icons.open_in_full_rounded,
                                                ),
                                              ),
                                              IconButton(
                                                visualDensity:
                                                    VisualDensity.compact,
                                                constraints:
                                                    const BoxConstraints(
                                                      minWidth: 24,
                                                      minHeight: 24,
                                                    ),
                                                padding: EdgeInsets.zero,
                                                iconSize: 16,
                                                color: Colors.white,
                                                tooltip: '关闭画中画',
                                                onPressed: () => widget.mgr
                                                    .closeMiniWindow(win.id),
                                                icon: const Icon(
                                                  Icons.close_rounded,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                ),
                                if (_showPosPopover && !compact)
                                  Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 4,
                                    ),
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 6,
                                        vertical: 4,
                                      ),
                                      decoration: BoxDecoration(
                                        color: Colors.black87,
                                        borderRadius: BorderRadius.circular(10),
                                      ),
                                      child: Wrap(
                                        spacing: 4,
                                        runSpacing: 4,
                                        children: [
                                          for (final pos
                                              in InAppPipPosition.values)
                                            InkWell(
                                              borderRadius:
                                                  BorderRadius.circular(6),
                                              onTap: () {
                                                widget.mgr
                                                    .setInAppPipPositionPreset(
                                                      pos,
                                                      viewportSize:
                                                          widget.viewport,
                                                    );
                                                setState(
                                                  () => _showPosPopover = false,
                                                );
                                              },
                                              child: Container(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                      horizontal: 6,
                                                      vertical: 3,
                                                    ),
                                                decoration: BoxDecoration(
                                                  color:
                                                      widget
                                                              .mgr
                                                              .inAppPipPosition
                                                              .value ==
                                                          pos
                                                      ? cs.primary
                                                      : Colors.white12,
                                                  borderRadius:
                                                      BorderRadius.circular(6),
                                                ),
                                                child: Text(
                                                  pos.desc.replaceAll(
                                                    '（默认）',
                                                    '',
                                                  ),
                                                  style: const TextStyle(
                                                    color: Colors.white,
                                                    fontSize: 10,
                                                  ),
                                                ),
                                              ),
                                            ),
                                        ],
                                      ),
                                    ),
                                  ),
                                if (compact && _showPosPopover)
                                  Expanded(child: _compactActions())
                                else
                                  const Spacer(),
                                Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 4,
                                    vertical: 1,
                                  ),
                                  child: Row(
                                    children: [
                                      if (plCtr != null)
                                        _MiniVideoPlayPauseBtn(plCtr: plCtr),
                                      if (!compact &&
                                          plCtr != null &&
                                          !plCtr.isLive) ...[
                                        IconButton(
                                          visualDensity: VisualDensity.compact,
                                          constraints: const BoxConstraints(
                                            minWidth: 24,
                                            minHeight: 24,
                                          ),
                                          padding: EdgeInsets.zero,
                                          iconSize: 16,
                                          color: Colors.white,
                                          tooltip: '快退 10 秒',
                                          onPressed: () => plCtr.seekTo(
                                            Duration(
                                              seconds: max(
                                                0,
                                                plCtr.position.value - 10,
                                              ),
                                            ),
                                          ),
                                          icon: const Icon(
                                            Icons.replay_10_rounded,
                                          ),
                                        ),
                                        IconButton(
                                          visualDensity: VisualDensity.compact,
                                          constraints: const BoxConstraints(
                                            minWidth: 24,
                                            minHeight: 24,
                                          ),
                                          padding: EdgeInsets.zero,
                                          iconSize: 16,
                                          color: Colors.white,
                                          tooltip: '快进 10 秒',
                                          onPressed: () {
                                            final dur = plCtr.duration.value;
                                            final next =
                                                plCtr.position.value + 10;
                                            plCtr.seekTo(
                                              Duration(
                                                seconds: dur > 0
                                                    ? min(dur, next)
                                                    : next,
                                              ),
                                            );
                                          },
                                          icon: const Icon(
                                            Icons.forward_10_rounded,
                                          ),
                                        ),
                                      ],
                                      if (plCtr != null &&
                                          (!compact || bounds.width >= 200))
                                        Obx(() {
                                          final muted = plCtr.volume.value <= 0;
                                          return IconButton(
                                            visualDensity:
                                                VisualDensity.compact,
                                            constraints: const BoxConstraints(
                                              minWidth: 24,
                                              minHeight: 24,
                                            ),
                                            padding: EdgeInsets.zero,
                                            iconSize: 16,
                                            color: Colors.white,
                                            tooltip: muted ? '取消静音' : '静音',
                                            onPressed: () {
                                              if (muted) {
                                                plCtr.setVolume(
                                                  _volumeBeforeMute > 0
                                                      ? _volumeBeforeMute
                                                      : 1.0,
                                                  showIndicator: false,
                                                );
                                              } else {
                                                _volumeBeforeMute =
                                                    plCtr.volume.value > 0
                                                    ? plCtr.volume.value
                                                    : 1.0;
                                                plCtr.setVolume(
                                                  0,
                                                  showIndicator: false,
                                                );
                                              }
                                            },
                                            icon: Icon(
                                              muted
                                                  ? Icons.volume_off_rounded
                                                  : Icons.volume_up_rounded,
                                            ),
                                          );
                                        }),
                                      if (plCtr != null &&
                                          !plCtr.isLive &&
                                          (!compact || bounds.width >= 210))
                                        Obx(() {
                                          const speeds = [1.0, 1.25, 1.5, 2.0];
                                          final cur = plCtr.playbackSpeed;
                                          return InkWell(
                                            borderRadius:
                                                BorderRadius.circular(6),
                                            onTap: () {
                                              if (plCtr.isSpeedLocked.value) {
                                                plCtr.unlockSpeed();
                                              } else {
                                                final next = speeds.firstWhere(
                                                  (s) => s > cur + 0.05,
                                                  orElse: () => speeds.first,
                                                );
                                                plCtr.setPlaybackSpeed(next);
                                              }
                                              _armHudAutoHide(plCtr);
                                            },
                                            child: Padding(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                    horizontal: 4,
                                                    vertical: 2,
                                                  ),
                                              child: Text(
                                                '${cur == cur.roundToDouble() ? cur.toStringAsFixed(0) : cur}x',
                                                style: TextStyle(
                                                  color:
                                                      plCtr.isSpeedLocked.value
                                                      ? cs.primary
                                                      : Colors.white,
                                                  fontSize: 10.5,
                                                  fontWeight: FontWeight.w600,
                                                ),
                                              ),
                                            ),
                                          );
                                        }),
                                      Expanded(
                                        child: Text(
                                          win.task.title,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            color: Colors.white,
                                            fontSize: 10.5,
                                          ),
                                        ),
                                      ),
                                      if (plCtr != null && !plCtr.isLive)
                                        Obx(
                                          () => Padding(
                                            padding: const EdgeInsets.only(
                                              left: 4,
                                            ),
                                            child: Text(
                                              DurationUtils.formatDuration(
                                                _previewPosition(
                                                  plCtr.position.value,
                                                ),
                                              ),
                                              style: const TextStyle(
                                                color: Colors.white70,
                                                fontSize: 10,
                                              ),
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                                if (plCtr != null && !plCtr.isLive)
                                  Obx(() {
                                    final dur = max(1, plCtr.duration.value);
                                    final pos = plCtr.position.value.clamp(
                                      0,
                                      dur,
                                    );
                                    return SizedBox(
                                      height: 16,
                                      child: SliderTheme(
                                        data: SliderTheme.of(context).copyWith(
                                          trackHeight: 2.5,
                                          thumbShape:
                                              const RoundSliderThumbShape(
                                                enabledThumbRadius: 4,
                                              ),
                                          overlayShape:
                                              const RoundSliderOverlayShape(
                                                overlayRadius: 8,
                                              ),
                                        ),
                                        child: Slider(
                                          value:
                                              (_seekPreview ?? pos.toDouble())
                                                  .clamp(0.0, dur.toDouble()),
                                          min: 0,
                                          max: dur.toDouble(),
                                          activeColor: cs.primary,
                                          inactiveColor: Colors.white24,
                                          onChanged: (v) => setState(
                                            () => _seekPreview = v,
                                          ),
                                          onChangeEnd: (v) {
                                            setState(() => _seekPreview = null);
                                            plCtr.seekTo(
                                              Duration(seconds: v.round()),
                                            );
                                          },
                                        ),
                                      ),
                                    );
                                  }),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                    if (_resizeStartGlobal != null || _isPinching)
                      Center(
                        child: IgnorePointer(
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 9,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.black87,
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(
                                color: cs.primary.withValues(alpha: 0.7),
                              ),
                            ),
                            child: Text(
                              '${bounds.width.round()} × ${bounds.height.round()}',
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ),
                      ),
                    // 4 边 + 4 角完整 8 向调尺寸热区（贴边亦可顺滑放大，绝不与顶部按钮冲突）
                    _buildPipResizeHandle(
                      _ResizeEdge.left,
                      left: 0,
                      top: 22,
                      bottom: 22,
                      width: 10,
                    ),
                    _buildPipResizeHandle(
                      _ResizeEdge.right,
                      right: 0,
                      top: 22,
                      bottom: 22,
                      width: 10,
                    ),
                    _buildPipResizeHandle(
                      _ResizeEdge.top,
                      top: 0,
                      left: 22,
                      right: 22,
                      height: 8,
                    ),
                    _buildPipResizeHandle(
                      _ResizeEdge.bottom,
                      bottom: 0,
                      left: 22,
                      right: 22,
                      height: 10,
                    ),
                    _buildPipResizeHandle(
                      _ResizeEdge.topLeft,
                      left: 0,
                      top: 0,
                      width: 20,
                      height: 20,
                      child: hudVisible
                          ? _cornerGripMarker(Alignment.topLeft, gripColor)
                          : const SizedBox.expand(),
                    ),
                    _buildPipResizeHandle(
                      _ResizeEdge.topRight,
                      right: 0,
                      top: 0,
                      width: 10,
                      height: 10,
                      child: hudVisible
                          ? _cornerGripMarker(Alignment.topRight, gripColor)
                          : const SizedBox.expand(),
                    ),
                    _buildPipResizeHandle(
                      _ResizeEdge.bottomLeft,
                      left: 0,
                      bottom: 0,
                      width: 22,
                      height: 22,
                      child: hudVisible
                          ? _cornerGripMarker(Alignment.bottomLeft, gripColor)
                          : const SizedBox.expand(),
                    ),
                    _buildPipResizeHandle(
                      _ResizeEdge.bottomRight,
                      right: 0,
                      bottom: 0,
                      width: 24,
                      height: 24,
                      child: _cornerGripMarker(
                        Alignment.bottomRight,
                        gripColor,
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
}
