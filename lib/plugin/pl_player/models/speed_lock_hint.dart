/// 长按上滑锁定倍速时的状态模型
enum SpeedLockPhase {
  /// 未处于长按倍速或上滑手势中
  inactive,

  /// 长按加速中，手指上滑接近锁定阈值
  swipingUp,

  /// 已越过上滑阈值，松手即可锁定当前倍速
  readyToLock,

  /// 已锁定倍速，松手后持续保持当前加速状态
  locked,
}

class SpeedLockHintState {
  final SpeedLockPhase phase;
  final double speed;
  final double progress;

  const SpeedLockHintState({
    required this.phase,
    required this.speed,
    this.progress = 0.0,
  });

  static const SpeedLockHintState inactiveState = SpeedLockHintState(
    phase: SpeedLockPhase.inactive,
    speed: 1.0,
    progress: 0.0,
  );

  bool get isLocked => phase == SpeedLockPhase.locked;
  bool get isReadyToLock => phase == SpeedLockPhase.readyToLock;
  bool get isActiveHint => phase != SpeedLockPhase.inactive;
}
