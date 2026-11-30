import 'package:PiliPlus/plugin/pl_player/models/speed_lock_hint.dart';
import 'package:material_ui/material_ui.dart';

/// 长按倍速上滑锁定指引箭头与状态锁定胶囊
class SpeedLockOverlay extends StatefulWidget {
  const SpeedLockOverlay({
    super.key,
    required this.state,
    this.onUnlock,
  });

  final SpeedLockHintState state;
  final VoidCallback? onUnlock;

  @override
  State<SpeedLockOverlay> createState() => _SpeedLockOverlayState();
}

class _SpeedLockOverlayState extends State<SpeedLockOverlay>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulseCtrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  )..repeat();

  @override
  void dispose() {
    _pulseCtrl.dispose();
    super.dispose();
  }

  String _formatSpeed(double speed) {
    final s = speed.toStringAsFixed(2);
    return s.endsWith('0')
        ? (s.endsWith('.00') ? '${speed.toInt()}.0' : s.substring(0, s.length - 1))
        : s;
  }

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    if (state.phase == SpeedLockPhase.inactive) {
      return const SizedBox.shrink();
    }
    final cs = Theme.of(context).colorScheme;
    final speedLabel = _formatSpeed(state.speed);

    if (state.isLocked) {
      return Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: widget.onUnlock,
          borderRadius: BorderRadius.circular(999),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              color: cs.primary.withValues(alpha: 0.9),
              borderRadius: BorderRadius.circular(999),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.25),
                  blurRadius: 8,
                  offset: const Offset(0, 2),
                ),
              ],
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.lock_rounded, size: 14, color: cs.onPrimary),
                const SizedBox(width: 5),
                Text(
                  '${speedLabel}X 已锁定 · 点击恢复',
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

    final ready = state.isReadyToLock;
    final progress = state.progress.clamp(0.0, 1.0);

    return IgnorePointer(
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 140),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: ready
              ? cs.primary.withValues(alpha: 0.9)
              : const Color(0x96000000),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: ready
                ? cs.onPrimary.withValues(alpha: 0.45)
                : Colors.white24,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            AnimatedBuilder(
              animation: _pulseCtrl,
              builder: (context, _) {
                return Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (int i = 0; i < 3; i++)
                      Padding(
                        padding: const EdgeInsets.only(right: 1),
                        child: Opacity(
                          opacity: ready
                              ? 1.0
                              : (0.35 +
                                    0.65 *
                                        (((_pulseCtrl.value + i * 0.25) % 1.0)
                                            .clamp(0.0, 1.0))),
                          child: Icon(
                            Icons.keyboard_arrow_up_rounded,
                            size: 16,
                            color: ready ? cs.onPrimary : Colors.white,
                          ),
                        ),
                      ),
                  ],
                );
              },
            ),
            const SizedBox(width: 4),
            Text(
              ready ? '松手锁定 ${speedLabel}X 倍速' : '上滑锁定 ${speedLabel}X',
              style: TextStyle(
                color: ready ? cs.onPrimary : Colors.white,
                fontSize: 12.5,
                fontWeight: ready ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
            if (!ready && progress > 0.05) ...[
              const SizedBox(width: 6),
              SizedBox(
                width: 12,
                height: 12,
                child: CircularProgressIndicator(
                  value: progress,
                  strokeWidth: 2,
                  color: cs.primary,
                  backgroundColor: Colors.white24,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
