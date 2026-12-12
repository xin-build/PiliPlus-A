import 'dart:async';

import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/http/msg.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

class NoticeSnapshot {
  final int reply;
  final int at;
  final int like;
  final int sysMsg;
  final int whisper;
  final DateTime timestamp;

  const NoticeSnapshot({
    this.reply = 0,
    this.at = 0,
    this.like = 0,
    this.sysMsg = 0,
    this.whisper = 0,
    required this.timestamp,
  });

  int get total => reply + at + like + sysMsg + whisper;
}

class NoticeDeltaEvent {
  final int replyDelta;
  final int atDelta;
  final int likeDelta;
  final int sysDelta;
  final int whisperDelta;
  final NoticeSnapshot snapshot;

  const NoticeDeltaEvent({
    this.replyDelta = 0,
    this.atDelta = 0,
    this.likeDelta = 0,
    this.sysDelta = 0,
    this.whisperDelta = 0,
    required this.snapshot,
  });

  bool get hasAny =>
      replyDelta > 0 ||
      atDelta > 0 ||
      likeDelta > 0 ||
      sysDelta > 0 ||
      whisperDelta > 0;

  String buildSummary() {
    final parts = <String>[];
    if (replyDelta > 0) parts.add('回复 +$replyDelta');
    if (atDelta > 0) parts.add('@我 +$atDelta');
    if (likeDelta > 0) parts.add('赞 +$likeDelta');
    if (sysDelta > 0) parts.add('系统通知 +$sysDelta');
    if (whisperDelta > 0) parts.add('私信 +$whisperDelta');
    return parts.join(' · ');
  }

  String primaryRoute() {
    if (whisperDelta > 0) return '/whisper';
    if (replyDelta > 0) return '/replyMe';
    if (atDelta > 0) return '/atMe';
    if (likeDelta > 0) return '/likeMe';
    return '/sysMsg';
  }
}

/// 主动消息通知轮询与实时增量播报服务（补充原版 APP 实时消息通知触达 + 驱动 Agent）
class MessageNoticeService extends GetxService {
  static MessageNoticeService get instance =>
      Get.isRegistered<MessageNoticeService>()
          ? Get.find<MessageNoticeService>()
          : Get.put(MessageNoticeService(), permanent: true);

  final Rx<NoticeSnapshot?> latestSnapshot = Rx<NoticeSnapshot?>(null);
  final RxBool pollingEnabled = true.obs;
  final RxInt pollIntervalSeconds = 60.obs;

  final StreamController<NoticeDeltaEvent> _deltaController =
      StreamController<NoticeDeltaEvent>.broadcast();
  Stream<NoticeDeltaEvent> get deltaStream => _deltaController.stream;

  Timer? _timer;
  bool _checking = false;

  @override
  void onInit() {
    super.onInit();
    pollingEnabled.value =
        (GStorage.setting.get(SettingBoxKey.enableNoticePolling) as bool?) ??
        true;
    pollIntervalSeconds.value =
        (GStorage.setting.get(SettingBoxKey.noticePollIntervalSec) as int?) ??
        60;
    restartTimer();
  }

  Future<void> updateConfig({bool? enabled, int? intervalSec}) async {
    if (enabled != null) {
      pollingEnabled.value = enabled;
      await GStorage.setting.put(SettingBoxKey.enableNoticePolling, enabled);
    }
    if (intervalSec != null) {
      final safe = intervalSec.clamp(20, 1800);
      pollIntervalSeconds.value = safe;
      await GStorage.setting.put(SettingBoxKey.noticePollIntervalSec, safe);
    }
    restartTimer();
  }

  void restartTimer() {
    _timer?.cancel();
    _timer = null;
    if (!pollingEnabled.value) return;
    _timer = Timer.periodic(
      Duration(seconds: pollIntervalSeconds.value.clamp(20, 1800)),
      (_) => checkOnce(showToastAlert: true),
    );
  }

  Future<NoticeDeltaEvent?> checkOnce({bool showToastAlert = false}) async {
    if (!Accounts.main.isLogin || _checking) return null;
    _checking = true;
    try {
      int reply = 0;
      int at = 0;
      int like = 0;
      int sys = 0;
      int whisper = 0;

      final feedRes = await MsgHttp.msgFeedUnread();
      if (feedRes case Success(:final response)) {
        reply = response.reply;
        at = response.at;
        like = response.like;
        sys = response.sysMsg;
      }
      final dmRes = await MsgHttp.msgUnread();
      if (dmRes case Success(:final response)) {
        whisper = response.followUnread +
            response.unfollowUnread +
            response.bizMsgFollowUnread +
            response.bizMsgUnfollowUnread +
            response.unfollowPushMsg +
            response.customUnread;
      }

      final curr = NoticeSnapshot(
        reply: reply,
        at: at,
        like: like,
        sysMsg: sys,
        whisper: whisper,
        timestamp: DateTime.now(),
      );
      final prev = latestSnapshot.value;
      latestSnapshot.value = curr;

      if (prev == null) return null;
      final event = NoticeDeltaEvent(
        replyDelta: curr.reply > prev.reply ? curr.reply - prev.reply : 0,
        atDelta: curr.at > prev.at ? curr.at - prev.at : 0,
        likeDelta: curr.like > prev.like ? curr.like - prev.like : 0,
        sysDelta: curr.sysMsg > prev.sysMsg ? curr.sysMsg - prev.sysMsg : 0,
        whisperDelta:
            curr.whisper > prev.whisper ? curr.whisper - prev.whisper : 0,
        snapshot: curr,
      );

      if (event.hasAny) {
        _deltaController.add(event);
        if (showToastAlert &&
            (GStorage.setting.get(SettingBoxKey.showNoticeAlertBanner)
                    as bool? ??
                true)) {
          _showInAppNoticeBanner(event);
        }
        return event;
      }
      return null;
    } catch (_) {
      return null;
    } finally {
      _checking = false;
    }
  }

  void _showInAppNoticeBanner(NoticeDeltaEvent event) {
    final summary = event.buildSummary();
    if (summary.isEmpty) return;
    final cs = Get.context != null
        ? Theme.of(Get.context!).colorScheme
        : const ColorScheme.dark();
    SmartDialog.showNotify(
      msg: '新消息通知：$summary',
      notifyType: NotifyType.alert,
      displayTime: const Duration(seconds: 4),
      builder: (msg) => GestureDetector(
        onTap: () {
          SmartDialog.dismiss();
          Get.toNamed(event.primaryRoute());
        },
        child: Material(
          color: Colors.transparent,
          child: Container(
            margin: const EdgeInsets.only(top: 12, left: 16, right: 16),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              color: cs.inverseSurface,
              borderRadius: BorderRadius.circular(14),
              boxShadow: const [
                BoxShadow(blurRadius: 12, color: Colors.black26),
              ],
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.notifications_active_rounded,
                  color: cs.inversePrimary,
                  size: 20,
                ),
                const SizedBox(width: 10),
                Flexible(
                  child: Text(
                    '$msg（点击查看）',
                    style: TextStyle(
                      color: cs.onInverseSurface,
                      fontSize: 13.5,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  void onClose() {
    _timer?.cancel();
    _deltaController.close();
    super.onClose();
  }
}
