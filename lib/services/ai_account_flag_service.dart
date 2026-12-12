import 'dart:async';

import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/http/member.dart';
import 'package:PiliPlus/models/member/info.dart';
import 'package:PiliPlus/models_new/space/space/data.dart';
import 'package:PiliPlus/models_new/space/space/sys_notice.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:flutter/foundation.dart';

/// 账号 AI 身份识别信息（区分 B 站官方 Web `sys_notice` 强制标识 与 签名自述标识）
class AiAccountFlagInfo {
  const AiAccountFlagInfo({
    required this.mid,
    this.isOfficialAiFlag = false,
    this.officialNotice,
    this.isSelfDeclaredAi = false,
    this.selfDeclaredReason,
    required this.updatedAtMs,
  });

  final int mid;
  final bool isOfficialAiFlag;
  final SpaceSysNotice? officialNotice;
  final bool isSelfDeclaredAi;
  final String? selfDeclaredReason;
  final int updatedAtMs;

  bool get isAnyAiFlag => isOfficialAiFlag || isSelfDeclaredAi;

  String get displayLabel => isOfficialAiFlag ? 'AI账号' : '自述AI';

  String get displayTitle => isOfficialAiFlag
      ? (officialNotice?.content ?? '此账号疑为AI账号，请注意甄别内容真实性')
      : (selfDeclaredReason ?? '该账号在个人资料中主动声明为 AI / 智能体账号');
}

/// 全局 B 站 AI 智能体账号标识缓存与按需探测服务
///
/// 适配 B 站 2026 年 12 月上线的 Web `/x/space/wbi/acc/info` `sys_notice` (`id: 78`)
/// 以及个人资料/签名倡议，实现主页、视频详情 UP 名片、动态与评论区的统一识别与展示。
class AiAccountFlagService {
  AiAccountFlagService._();

  static final AiAccountFlagService instance = AiAccountFlagService._();

  @visibleForTesting
  static Future<MemberInfoModel?> Function(int mid)? testFetcherOverride;

  static const Duration _positiveTtl = Duration(minutes: 30);
  static const Duration _negativeTtl = Duration(minutes: 10);
  static const int _maxCacheEntries = 600;
  static const int _maxConcurrentProbes = 2;

  final Map<int, AiAccountFlagInfo> _cache = <int, AiAccountFlagInfo>{};
  final Map<int, ValueNotifier<AiAccountFlagInfo?>> _notifiers =
      <int, ValueNotifier<AiAccountFlagInfo?>>{};
  final Map<int, Future<AiAccountFlagInfo?>> _inflight =
      <int, Future<AiAccountFlagInfo?>>{};
  int _activeProbes = 0;

  @visibleForTesting
  void resetForTest() {
    _cache.clear();
    for (final n in _notifiers.values) {
      n.value = null;
    }
    _inflight.clear();
    _activeProbes = 0;
  }

  bool get isEnabled {
    try {
      return Pref.enableAiAccountBadge;
    } catch (_) {
      return true;
    }
  }

  bool get isAutoProbeEnabled {
    try {
      return Pref.autoProbeReplyAiAccount;
    } catch (_) {
      return false;
    }
  }

  ValueListenable<AiAccountFlagInfo?> listenableFor(int mid) {
    return _notifiers.putIfAbsent(
      mid,
      () => ValueNotifier<AiAccountFlagInfo?>(_cache[mid]),
    );
  }

  AiAccountFlagInfo? getCached(int mid) => _cache[mid];

  void _store(AiAccountFlagInfo info) {
    _cache.remove(info.mid);
    _cache[info.mid] = info;
    while (_cache.length > _maxCacheEntries) {
      _cache.remove(_cache.keys.first);
    }
    final notifier = _notifiers[info.mid];
    if (notifier != null) {
      notifier.value = info;
    }
  }

  static final RegExp _selfDeclaredRegex = RegExp(
    r'(?:此|该|本)账?号[为是]\s*AI|AI\s*大肥鱼|大肥鱼版|AI\s*智能体[账帐]?号|并非真人|不是真人|由\s*AI\s*(?:驱动|运营|自动)',
    caseSensitive: false,
  );

  /// 仅记录明确符合 B 站官方倡议的 AI 自述信号（不会误伤普通讨论 AI 的科技 UP 主）
  static String? matchSelfDeclaredHint({String? name, String? sign}) {
    final s = sign?.trim() ?? '';
    final n = name?.trim() ?? '';
    if (s.isNotEmpty) {
      final m = _selfDeclaredRegex.firstMatch(s);
      if (m != null) {
        return '签名自述 AI 身份：${s.split('\n').first.trim()}';
      }
    }
    if (n.contains('大肥鱼版') || n.contains('大肥鱼版本')) {
      return '昵称标注为 AI 大肥鱼智能体账号';
    }
    return null;
  }

  /// 从 Web `/x/space/wbi/acc/info` 返回记录官方 `sys_notice` 标识
  AiAccountFlagInfo? recordMemberInfo(MemberInfoModel info) {
    final mid = info.mid;
    if (mid == null || mid <= 0) return null;
    final notice = info.sysNotice;
    final isOfficial = notice?.isAiAccountNotice == true;
    final selfHint = matchSelfDeclaredHint(name: info.name, sign: info.sign);
    final result = AiAccountFlagInfo(
      mid: mid,
      isOfficialAiFlag: isOfficial,
      officialNotice: isOfficial ? notice : null,
      isSelfDeclaredAi: !isOfficial && selfHint != null,
      selfDeclaredReason: selfHint,
      updatedAtMs: DateTime.now().millisecondsSinceEpoch,
    );
    _store(result);
    return result;
  }

  /// 从 App `/x/v2/space` 响应记录公告或 `space_tag` / 签名线索
  AiAccountFlagInfo? recordSpaceData(SpaceData data) {
    final card = data.card;
    final mid = int.tryParse(card?.mid ?? '');
    if (mid == null || mid <= 0) return null;
    final notice = data.sysNotice ?? card?.sysNotice;
    final isOfficialNotice = notice?.isAiAccountNotice == true;
    final isOfficialTag = card?.hasAiSpaceTag == true;
    final existing = _cache[mid];
    if (existing != null && existing.isOfficialAiFlag && !isOfficialNotice) {
      // 不覆盖已从 Web `/acc/info` 确认过的官方 `sys_notice`
      return existing;
    }
    final isOfficial = isOfficialNotice || isOfficialTag;
    final selfHint = matchSelfDeclaredHint(name: card?.name, sign: card?.sign);
    final result = AiAccountFlagInfo(
      mid: mid,
      isOfficialAiFlag: isOfficial,
      officialNotice: isOfficialNotice
          ? notice
          : (isOfficialTag
                ? const SpaceSysNotice(
                    id: 78,
                    content: '此账号疑为AI账号，请注意甄别内容真实性',
                  )
                : null),
      isSelfDeclaredAi: !isOfficial && selfHint != null,
      selfDeclaredReason: selfHint,
      updatedAtMs: DateTime.now().millisecondsSinceEpoch,
    );
    _store(result);
    return result;
  }

  /// 被动检查签名或昵称片段（零网络请求）
  AiAccountFlagInfo? recordProfileSnippet({
    required int mid,
    String? name,
    String? sign,
  }) {
    if (mid <= 0) return null;
    final existing = _cache[mid];
    if (existing != null && existing.isAnyAiFlag) {
      return existing;
    }
    final hint = matchSelfDeclaredHint(name: name, sign: sign);
    if (hint == null) return existing;
    final result = AiAccountFlagInfo(
      mid: mid,
      isSelfDeclaredAi: true,
      selfDeclaredReason: hint,
      updatedAtMs: existing?.updatedAtMs ?? 0,
    );
    _store(result);
    return result;
  }

  bool _isFresh(AiAccountFlagInfo info) {
    if (info.updatedAtMs <= 0) return false;
    final ageMs = DateTime.now().millisecondsSinceEpoch - info.updatedAtMs;
    final ttl = info.isOfficialAiFlag ? _positiveTtl : _negativeTtl;
    return ageMs < ttl.inMilliseconds;
  }

  /// 探测指定 `mid` 的 Web `sys_notice` 官方 AI 标记（带并发控制、缓存与防风控降级）
  Future<AiAccountFlagInfo?> ensureChecked(
    int mid, {
    bool force = false,
  }) async {
    if (!isEnabled || mid <= 0) return null;
    final existing = _cache[mid];
    if (!force && existing != null && _isFresh(existing)) {
      return existing;
    }
    final pending = _inflight[mid];
    if (pending != null) return pending;

    if (!force && _activeProbes >= _maxConcurrentProbes) {
      return existing;
    }

    final fut = _runProbe(mid, existing);
    _inflight[mid] = fut;
    try {
      return await fut;
    } finally {
      _inflight.remove(mid);
    }
  }

  Future<AiAccountFlagInfo?> _runProbe(
    int mid,
    AiAccountFlagInfo? existing,
  ) async {
    _activeProbes += 1;
    try {
      MemberInfoModel? info;
      if (testFetcherOverride != null) {
        info = await testFetcherOverride!(mid);
      } else {
        final res = await MemberHttp.memberInfo(mid: mid);
        if (res case Success(:final response)) {
          info = response;
        }
      }
      if (info != null) {
        return recordMemberInfo(info);
      }
      // 请求失败（如未登录 -352 风控），保留现有自述状态并用短负缓存退避避免连续重试
      final fallback = AiAccountFlagInfo(
        mid: mid,
        isOfficialAiFlag: existing?.isOfficialAiFlag ?? false,
        officialNotice: existing?.officialNotice,
        isSelfDeclaredAi: existing?.isSelfDeclaredAi ?? false,
        selfDeclaredReason: existing?.selfDeclaredReason,
        updatedAtMs: DateTime.now().millisecondsSinceEpoch,
      );
      _store(fallback);
      return fallback;
    } catch (_) {
      return existing;
    } finally {
      _activeProbes -= 1;
    }
  }
}
