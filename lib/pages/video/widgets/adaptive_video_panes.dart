import 'dart:ui' show DisplayFeature, DisplayFeatureState, DisplayFeatureType;

import 'package:PiliPlus/utils/app_theme_icons.dart';
import 'package:PiliPlus/utils/design_style.dart';
import 'package:material_ui/material_ui.dart';

/// Geometry is in logical window coordinates, not physical device pixels.
class VideoPaneLayout {
  const VideoPaneLayout(this.player, this.details, this.axis, this.separated);
  final Rect player;
  final Rect details;
  final Axis axis;
  final bool separated;

  static VideoPaneLayout? resolve(
    Size size,
    EdgeInsets insets,
    List<DisplayFeature> features, {
    double fraction = .72,
    bool stacked = false,
  }) {
    final safe = insets.deflateRect(Offset.zero & size);
    if (!safe.isFinite || safe.isEmpty) return null;
    for (final feature in features) {
      final hinge = feature.bounds;
      if (feature.type != DisplayFeatureType.hinge &&
          !(feature.type == DisplayFeatureType.fold &&
              feature.state == DisplayFeatureState.postureHalfOpened)) {
        continue;
      }
      if (!hinge.isFinite) continue;
      if (hinge.height >= safe.height &&
          hinge.left - safe.left >= 220 &&
          safe.right - hinge.right >= 280) {
        return VideoPaneLayout(
          Rect.fromLTRB(safe.left, safe.top, hinge.left, safe.bottom),
          Rect.fromLTRB(hinge.right, safe.top, safe.right, safe.bottom),
          Axis.horizontal,
          true,
        );
      }
      if (hinge.width >= safe.width &&
          hinge.top - safe.top >= 140 &&
          safe.bottom - hinge.bottom >= 200) {
        return VideoPaneLayout(
          Rect.fromLTRB(safe.left, safe.top, safe.right, hinge.top),
          Rect.fromLTRB(safe.left, hinge.bottom, safe.right, safe.bottom),
          Axis.vertical,
          true,
        );
      }
    }
    if (safe.width < 600 || safe.height < 500) return null;
    final split = fraction.isFinite ? fraction : .72;
    if (stacked) {
      final y =
          safe.top + (safe.height * split).clamp(170.0, safe.height - 230.0);
      return VideoPaneLayout(
        Rect.fromLTRB(safe.left, safe.top, safe.right, y - 6),
        Rect.fromLTRB(safe.left, y + 6, safe.right, safe.bottom),
        Axis.vertical,
        false,
      );
    }
    final x = safe.left + (safe.width * split).clamp(246.0, safe.width - 306.0);
    return VideoPaneLayout(
      Rect.fromLTRB(safe.left, safe.top, x - 6, safe.bottom),
      Rect.fromLTRB(x + 6, safe.top, safe.right, safe.bottom),
      Axis.horizontal,
      false,
    );
  }
}

/// The player and details keep their slots when the fold posture changes.
class AdaptiveVideoPanes extends StatefulWidget {
  const AdaptiveVideoPanes({
    super.key,
    required this.player,
    required this.details,
    required this.insets,
    required this.fullscreen,
  });
  final Widget Function(Size) player;
  final Widget Function(Size) details;
  final EdgeInsets insets;
  final bool fullscreen;
  @override
  State<AdaptiveVideoPanes> createState() => _AdaptiveVideoPanesState();
}

class _AdaptiveVideoPanesState extends State<AdaptiveVideoPanes> {
  double fraction = .72;
  bool stacked = false;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final size = constraints.hasBoundedWidth && constraints.hasBoundedHeight
          ? constraints.biggest
          : MediaQuery.sizeOf(context);
      final layout = VideoPaneLayout.resolve(
        size,
        widget.insets,
        MediaQuery.displayFeaturesOf(context),
        fraction: fraction,
        stacked: stacked,
      );
      if (layout == null) {
        // An inherited size can update before the enclosing route switches modes.
        return Column(
          children: [
            Expanded(child: widget.player(Size(size.width, size.height / 2))),
            if (!widget.fullscreen)
              Expanded(
                child: widget.details(Size(size.width, size.height / 2)),
              ),
          ],
        );
      }
      final horizontal = layout.axis == Axis.horizontal;
      final player = widget.fullscreen && !layout.separated
          ? Offset.zero & size
          : layout.player;
      final details = layout.details;
      final safe = widget.insets.deflateRect(Offset.zero & size);
      void drag(DragUpdateDetails event) {
        final box = context.findRenderObject();
        if (box is! RenderBox || !box.hasSize) return;
        final offset = box.globalToLocal(event.globalPosition);
        final next = horizontal
            ? (offset.dx - safe.left) / safe.width
            : (offset.dy - safe.top) / safe.height;
        setState(() => fraction = next.clamp(.2, .8));
      }

      final tokens = AppDesign.of(context);
      final cs = Theme.of(context).colorScheme;
      final splitPillSize = 28.0;
      final splitPillLeft = horizontal
          ? ((player.right + details.left) / 2 - splitPillSize / 2).clamp(
              4.0,
              (size.width - splitPillSize - 4).clamp(4.0, size.width),
            )
          : (size.width - splitPillSize - 12).clamp(4.0, size.width);
      final splitPillTop = horizontal
          ? (details.top + 10).clamp(
              4.0,
              (size.height - splitPillSize - 4).clamp(4.0, size.height),
            )
          : ((player.bottom + details.top) / 2 - splitPillSize / 2).clamp(
              4.0,
              (size.height - splitPillSize - 4).clamp(4.0, size.height),
            );

      return Material(
        color: tokens.canvasColor,
        child: Stack(
          children: [
            Positioned.fromRect(
              rect: player,
              child: ClipRect(child: widget.player(player.size)),
            ),
            Positioned.fromRect(
              rect: details,
              child: Offstage(
                offstage: widget.fullscreen,
                child: TickerMode(
                  enabled: !widget.fullscreen,
                  child: widget.details(details.size),
                ),
              ),
            ),
            if (!widget.fullscreen && !layout.separated)
              Positioned.fromRect(
                rect: horizontal
                    ? Rect.fromLTRB(
                        player.right,
                        player.top,
                        details.left,
                        player.bottom,
                      )
                    : Rect.fromLTRB(
                        player.left,
                        player.bottom,
                        player.right,
                        details.top,
                      ),
                child: MouseRegion(
                  cursor: horizontal
                      ? SystemMouseCursors.resizeColumn
                      : SystemMouseCursors.resizeRow,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onHorizontalDragUpdate: horizontal ? drag : null,
                    onVerticalDragUpdate: horizontal ? null : drag,
                    onDoubleTap: () => setState(() => fraction = .5),
                    child: Center(
                      child: Container(
                        width: horizontal ? 4 : 52,
                        height: horizontal ? 52 : 4,
                        decoration: BoxDecoration(
                          color: tokens.isFluent
                              ? tokens.hairlineColor.withValues(alpha: 0.9)
                              : cs.outlineVariant.withValues(alpha: 0.72),
                          borderRadius: BorderRadius.circular(4),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            if (!widget.fullscreen && !layout.separated)
              Positioned(
                left: splitPillLeft,
                top: splitPillTop,
                width: splitPillSize,
                height: splitPillSize,
                child: Material(
                  color: tokens.cardColor.withValues(alpha: 0.92),
                  elevation: tokens.isFluent ? 1 : 2,
                  shadowColor: Colors.black26,
                  shape: tokens.cardShape(
                    radius: tokens.controlRadius,
                    borderColor: tokens.isFluent
                        ? tokens.hairlineColor
                        : cs.outlineVariant.withValues(alpha: 0.4),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: PopupMenuButton<double>(
                    tooltip: '调整分屏布局',
                    padding: EdgeInsets.zero,
                    iconSize: 16,
                    icon: DesignThemeIcon.adapt(
                      Icon(
                        horizontal
                            ? Icons.vertical_split_rounded
                            : Icons.horizontal_split_rounded,
                        size: 16,
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                    onSelected: (value) => setState(() {
                      stacked = value == 0;
                      fraction = stacked ? .43 : value;
                    }),
                    itemBuilder: (_) => const [
                      PopupMenuItem(
                        value: .75,
                        child: Text('视频优先 · 3:1'),
                      ),
                      PopupMenuItem(value: .5, child: Text('左右等宽')),
                      PopupMenuItem(
                        value: .25,
                        child: Text('详情优先 · 1:3'),
                      ),
                      PopupMenuItem(value: 0, child: Text('上下布局')),
                    ],
                  ),
                ),
              ),
          ],
        ),
      );
    },
  );
}
