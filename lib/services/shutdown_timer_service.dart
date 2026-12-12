// 定时关闭服务

import 'dart:async' show Timer;

import 'package:PiliPlus/models/common/enum_with_label.dart';
import 'package:PiliPlus/pages/video/introduction/ugc/widgets/menu_row.dart';
import 'package:PiliPlus/plugin/pl_player/controller.dart';
import 'package:PiliPlus/utils/app_theme_icons.dart';
import 'package:PiliPlus/utils/design_style.dart';
import 'package:PiliPlus/utils/device_utils.dart';
import 'package:PiliPlus/utils/duration_utils.dart';
import 'package:PiliPlus/utils/page_utils.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:PiliPlus/utils/theme_utils.dart';
import 'package:collection/collection.dart';
import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoPicker;
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get_rx/src/rx_types/rx_types.dart';
import 'package:get/get_state_manager/src/rx_flutter/rx_obx_widget.dart';
import 'package:material_ui/material_ui.dart';

const _kSqueeze = 1.25;
const _kItemExtent = 38.0;

enum _ShutdownType with EnumWithLabel {
  pause('暂停视频'),
  exit('退出APP'),
  ;

  @override
  final String label;
  const _ShutdownType(this.label);
}

final shutdownTimerService = ShutdownTimerService._internal();

class ShutdownTimerService {
  ShutdownTimerService._internal();

  VoidCallback? onPause;
  ValueGetter<bool>? isPlaying;

  DateTime? _deadline;
  DateTime? get deadline => _deadline;
  Timer? _shutdownTimer;
  bool get isActive => _shutdownTimer?.isActive ?? false;
  int _durationInMinutes = 0;
  _ShutdownType _shutdownType = .pause;

  bool _isWaiting = false;
  bool get isWaiting => _isWaiting;
  bool _waitUntilCompleted = false;
  String? _lastRemindedWindowKey;

  /// 将一天中的分钟数格式化为 `HH:mm`。
  static String formatMinutesOfDay(int minutes) {
    final normalized = minutes.clamp(0, 1439);
    final h = (normalized ~/ 60).toString().padLeft(2, '0');
    final m = (normalized % 60).toString().padLeft(2, '0');
    return '$h:$m';
  }

  /// 判断指定时刻 [now] 是否处于 `[startMinutes, endMinutes)` 睡眠提醒时段内。
  /// 支持跨午夜时段（如 `23:00` 到次日 `07:00`）。
  static bool isInSleepWindow(
    DateTime now, {
    required int startMinutes,
    required int endMinutes,
  }) {
    final current = now.hour * 60 + now.minute;
    if (startMinutes == endMinutes) {
      return true;
    }
    if (startMinutes < endMinutes) {
      return current >= startMinutes && current < endMinutes;
    }
    return current >= startMinutes || current < endMinutes;
  }

  static String _sleepWindowKey(
    DateTime now, {
    required int startMinutes,
    required int endMinutes,
  }) {
    final current = now.hour * 60 + now.minute;
    final anchorDate = (startMinutes > endMinutes && current < endMinutes)
        ? DateTime(now.year, now.month, now.day).subtract(
            const Duration(days: 1),
          )
        : DateTime(now.year, now.month, now.day);
    return '${anchorDate.year}-${anchorDate.month}-${anchorDate.day}_$startMinutes-$endMinutes';
  }

  static bool _readBoolPref(bool Function() getter) {
    try {
      return getter();
    } catch (_) {
      return false;
    }
  }

  static int _readIntPref(int Function() getter, int fallback) {
    try {
      return getter();
    } catch (_) {
      return fallback;
    }
  }

  /// 重置当前睡眠提醒去重记录（修改时段或切换开关后调用）。
  void resetSleepReminderSession() {
    _lastRemindedWindowKey = null;
  }

  /// 检查当前是否处于已开启的睡眠提醒时段，每个时段仅提醒一次。
  bool checkSleepReminder({
    DateTime? now,
    bool? enabled,
    int? startMinutes,
    int? endMinutes,
    VoidCallback? onRemind,
  }) {
    final isEnabled = enabled ?? _readBoolPref(() => Pref.enableSleepReminder);
    if (!isEnabled) return false;
    final start =
        startMinutes ?? _readIntPref(() => Pref.sleepReminderStart, 23 * 60);
    final end = endMinutes ?? _readIntPref(() => Pref.sleepReminderEnd, 7 * 60);
    final time = now ?? DateTime.now();
    if (!isInSleepWindow(time, startMinutes: start, endMinutes: end)) {
      return false;
    }
    final key = _sleepWindowKey(time, startMinutes: start, endMinutes: end);
    if (_lastRemindedWindowKey == key) {
      return false;
    }
    _lastRemindedWindowKey = key;
    if (onRemind != null) {
      onRemind();
    } else {
      SmartDialog.showToast(
        '已进入睡眠提醒时段（${formatMinutesOfDay(start)} - ${formatMinutesOfDay(end)}），注意休息',
      );
    }
    return true;
  }

  void _stopTimer() {
    if (_shutdownTimer != null) {
      _deadline = null;
      _shutdownTimer!.cancel();
      _shutdownTimer = null;
    }
  }

  void reset([int durationInMinutes = 0]) {
    _stopTimer();
    _isWaiting = false;
    _durationInMinutes = durationInMinutes;
  }

  void _startShutdownTimer(int durationInMinutes) {
    reset(durationInMinutes);
    if (durationInMinutes == 0) {
      SmartDialog.showToast('取消定时关闭');
      return;
    }
    SmartDialog.showToast('设置 ${_format(durationInMinutes)} 后定时关闭');
    _deadline = DateTime.now().add(Duration(minutes: durationInMinutes));
    _shutdownTimer = Timer(
      Duration(minutes: durationInMinutes),
      _handleShutdown,
    );
  }

  void _handleShutdown() {
    switch (_shutdownType) {
      case .pause:
        late final player = PlPlayerController.instance;
        final isPlaying =
            this.isPlaying?.call() ?? player?.playerStatus.isPlaying ?? false;
        if (isPlaying) {
          if (_waitUntilCompleted) {
            _isWaiting = true;
          } else {
            _durationInMinutes = 0;
            (onPause ?? player?.pause)?.call();
            SmartDialog.showToast('定时时间已到，已暂停');
          }
        }
      case .exit:
        if (_waitUntilCompleted) {
          final isPlaying =
              this.isPlaying?.call() ??
              PlPlayerController.instance?.playerStatus.isPlaying ??
              false;
          if (isPlaying) {
            _isWaiting = true;
            return;
          }
        }
        _syncProgressAndExit();
    }
  }

  void handleWaiting() {
    switch (_shutdownType) {
      case .pause:
        _isWaiting = false;
        _durationInMinutes = 0;
        SmartDialog.showToast('定时时间已到，已暂停');
      case .exit:
        _syncProgressAndExit();
    }
  }

  void _syncProgressAndExit() {
    if (PlPlayerController.instance case final player?) {
      final res = player.makeHeartBeat(
        player.position.value,
        type: .completed,
        isManual: true,
      );
      if (res != null) {
        res.whenComplete(DeviceUtils.exitApp);
        return;
      }
    }
    DeviceUtils.exitApp();
  }

  static (int hour, int minute) _parseMinutes(int minutes) =>
      (minutes ~/ 60, minutes % 60);

  static String _format(int minutes) {
    if (minutes == 60) return '60分钟';
    final (int hour, int minute) = _parseMinutes(minutes);
    if (hour > 0 && minute > 0) {
      return '$hour小时$minute分钟';
    } else if (hour > 0) {
      return '$hour小时';
    } else {
      return '$minute分钟';
    }
  }

  Widget _pickerBuider(
    int count, {
    required ValueChanged<int> onSelectedItemChanged,
    required FixedExtentScrollController scrollController,
  }) {
    return CupertinoPicker(
      // looping: true,
      squeeze: _kSqueeze,
      itemExtent: _kItemExtent,
      scrollController: scrollController,
      onSelectedItemChanged: onSelectedItemChanged,
      children: List.generate(
        count,
        (index) => Center(
          child: Text(
            index.toString().padLeft(2, '0'),
            style: const TextStyle(fontSize: 20, letterSpacing: .4),
          ),
        ),
      ),
    );
  }

  void _showTimePickerDialog(
    BuildContext context,
    VoidCallback onCountdown,
    StateSetter setState,
  ) {
    final values = _parseMinutes(_durationInMinutes);
    var hour = values.$1;
    var minute = values.$2;

    final hourController = FixedExtentScrollController(initialItem: hour);
    final minuteController = FixedExtentScrollController(initialItem: minute);

    showDesignDialog(
      context: context,
      builder: (context) => DesignAlertDialog(
        titleIconRole: AppIconRole.timer,
        title: const Text('自定义定时关闭'),
        maxWidth: 340,
        contentPadding: const .fromLTRB(20, 6, 20, 10),
        content: SizedBox(
          height: 200,
          child: Row(
            children: [
              Expanded(
                child: _pickerBuider(
                  25,
                  scrollController: hourController,
                  onSelectedItemChanged: (value) => hour = value,
                ),
              ),
              const Text('时'),
              const SizedBox(width: 10),
              Expanded(
                child: _pickerBuider(
                  60,
                  scrollController: minuteController,
                  onSelectedItemChanged: (value) => minute = value,
                ),
              ),
              const Text('分'),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(
              '取消',
              style: TextStyle(color: ColorScheme.of(context).outline),
            ),
          ),
          FilledButton.tonal(
            onPressed: () {
              Navigator.pop(context);
              _startShutdownTimer(hour * 60 + minute);
              onCountdown();
              setState(() {});
            },
            child: const Text('确认'),
          ),
        ],
      ),
    ).whenComplete(() {
      hourController.dispose();
      minuteController.dispose();
    });
  }

  void showScheduleExitDialog(
    BuildContext context, {
    required bool isFullScreen,
    bool isLive = false,
  }) {
    const Set<int> scheduleTimeMinutes = {0, 15, 30, 45, 60};
    const TextStyle titleStyle = TextStyle(fontSize: 14);
    if (isLive) {
      _waitUntilCompleted = false;
    }

    final child = ShutdownPanel(
      builder: (context, countdown, onCountdown, setState) {
        final theme = Theme.of(context);
        return Padding(
          padding: const .all(12),
          child: Material(
            clipBehavior: .hardEdge,
            color: theme.colorScheme.surface,
            borderRadius: const .all(.circular(12)),
            child: ListView(
              padding: const .symmetric(vertical: 14),
              children: [
                Stack(
                  alignment: .center,
                  clipBehavior: .none,
                  children: [
                    const Text('定时关闭', style: titleStyle),
                    Positioned(top: 0, bottom: 0, right: 16, child: countdown),
                  ],
                ),
                const SizedBox(height: 10),
                ...{...scheduleTimeMinutes, _durationInMinutes}
                    .sorted(Comparable.compare)
                    .map(
                      (minutes) => ListTile(
                        dense: true,
                        onTap: () {
                          Navigator.pop(context);
                          _startShutdownTimer(minutes);
                        },
                        title: Text(
                          switch (minutes) {
                            0 => '禁用',
                            _ => _format(minutes),
                          },
                          style: titleStyle,
                        ),
                        trailing: _durationInMinutes == minutes
                            ? Icon(
                                size: 20,
                                Icons.done,
                                color: theme.colorScheme.primary,
                              )
                            : null,
                      ),
                    ),
                ListTile(
                  dense: true,
                  onTap: () =>
                      _showTimePickerDialog(context, onCountdown, setState),
                  title: const Text('自定义', style: titleStyle),
                ),
                if (!isLive) ...[
                  Builder(
                    builder: (context) {
                      void onChanged([_]) {
                        _waitUntilCompleted = !_waitUntilCompleted;
                        (context as Element).markNeedsBuild();
                      }

                      return ListTile(
                        dense: true,
                        onTap: onChanged,
                        title: const Text('额外等待视频播放完毕', style: titleStyle),
                        trailing: Transform.scale(
                          alignment: .centerRight,
                          scale: 0.8,
                          child: Switch(
                            value: _waitUntilCompleted,
                            onChanged: onChanged,
                          ),
                        ),
                      );
                    },
                  ),
                ],
                const SizedBox(height: 5),
                if (_readBoolPref(() => Pref.enableSleepReminder))
                  Padding(
                    padding: const .fromLTRB(18, 2, 18, 6),
                    child: Text(
                      '睡眠提醒时段: ${formatMinutesOfDay(_readIntPref(() => Pref.sleepReminderStart, 23 * 60))} - ${formatMinutesOfDay(_readIntPref(() => Pref.sleepReminderEnd, 7 * 60))}',
                      style: TextStyle(
                        fontSize: 12,
                        color: theme.colorScheme.outline,
                      ),
                    ),
                  ),
                Padding(
                  padding: const .only(left: 18),
                  child: Builder(
                    builder: (context) {
                      return Row(
                        spacing: 12,
                        children: [
                          const Text('倒计时结束:', style: titleStyle),
                          ..._ShutdownType.values.map(
                            (e) => ActionRowLineItem(
                              onTap: () {
                                _shutdownType = e;
                                (context as Element).markNeedsBuild();
                              },
                              text: ' ${e.label} ',
                              selectStatus: _shutdownType == e,
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );

    PageUtils.showVideoBottomSheet(
      context,
      maxWidth: 512,
      child: isLive ? Theme(data: ThemeUtils.darkTheme, child: child) : child,
    );
  }
}

typedef ShutdownStatefulWidgetBuilder = Widget Function(
  BuildContext context,
  Widget countdown,
  VoidCallback onCountdown,
  StateSetter setState,
);

class ShutdownPanel extends StatefulWidget {
  const ShutdownPanel({
    super.key,
    required this.builder,
    this.buildCountdownText = _kBuildCountdownText,
  });

  final ShutdownStatefulWidgetBuilder builder;
  final Widget Function(String? text) buildCountdownText;

  static Widget _kBuildCountdownText(String? text) {
    if (text == null) {
      return const SizedBox.shrink();
    }
    return Text(text);
  }

  @override
  State<ShutdownPanel> createState() => _ShutdownPanelState();
}

class _ShutdownPanelState extends State<ShutdownPanel> with ShutdownMixin {
  @override
  Widget build(BuildContext context) {
    final countdown = Obx(() => widget.buildCountdownText(countdownText.value));
    return widget.builder(context, countdown, _startTimer, setState);
  }
}

mixin ShutdownMixin<T extends StatefulWidget> on State<T> {
  Timer? _countdownTimer;
  final RxnString countdownText = RxnString(null);

  @override
  void initState() {
    super.initState();
    _startTimer();
  }

  void _updateCountdownTextEnd([String? value]) {
    _stopTimer();
    countdownText.value = value;
  }

  bool _updateCountdownText([_]) {
    if (shutdownTimerService.isWaiting) {
      _updateCountdownTextEnd('当前播放结束后关闭');
      return false;
    }
    final deadline = shutdownTimerService.deadline;
    if (deadline == null) {
      _updateCountdownTextEnd();
      return false;
    }
    final remaining = deadline.difference(DateTime.now());
    if (remaining <= .zero) {
      _updateCountdownTextEnd();
      return false;
    }
    countdownText.value = DurationUtils.formatDuration(remaining.inSeconds);
    return true;
  }

  void _startTimer() {
    _stopTimer();
    if (_updateCountdownText()) {
      _countdownTimer = .periodic(
        const Duration(seconds: 1),
        _updateCountdownText,
      );
    }
  }

  void _stopTimer() {
    if (_countdownTimer != null) {
      _countdownTimer!.cancel();
      _countdownTimer = null;
    }
  }

  @override
  void dispose() {
    _stopTimer();
    super.dispose();
  }
}
