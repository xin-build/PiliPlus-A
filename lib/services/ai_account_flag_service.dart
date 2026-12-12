import 'dart:async';
import 'dart:collection';
import 'dart:convert';

import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/http/member.dart';
import 'package:PiliPlus/models/member/info.dart';
import 'package:PiliPlus/models_new/space/space/data.dart';
import 'package:PiliPlus/models_new/space/space/sys_notice.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:flutter/foundation.dart';

/// 账号 AI 身份识别信息（区分 B 站官方 Web `sys_notice` / `prInfo` 强制标识 与 签名自述标识）
class AiAccountFlagInfo {
  const AiAccountFlagInfo({
    required this.mid,
    this.isOfficialAiFlag = false,
    this.officialNotice,
    this.isSelfDeclaredAi = false,
    this.selfDeclaredReason,
    required this.updatedAtMs,
    this.checkedOfficialAtMs = 0,
  });

  final int mid;
  final bool isOfficialAiFlag;
  final SpaceSysNotice? officialNotice;
  final bool isSelfDeclaredAi;
  final String? selfDeclaredReason;
  final int updatedAtMs;
  final int checkedOfficialAtMs;

  bool get isAnyAiFlag => isOfficialAiFlag || isSelfDeclaredAi;

  String get displayLabel => isOfficialAiFlag ? 'AI账号' : '自述AI';

  String get displayTitle => isOfficialAiFlag
      ? (officialNotice?.content ?? '此账号疑为AI账号，请注意甄别内容真实性')
      : (selfDeclaredReason ?? '该账号在个人资料中主动声明为 AI / 智能体账号');

  Map<String, dynamic> toCacheJson() => {
    'mid': mid,
    'o': isOfficialAiFlag,
    if (officialNotice?.content != null) 'n': officialNotice!.content,
    's': isSelfDeclaredAi,
    if (selfDeclaredReason != null) 'r': selfDeclaredReason,
    'u': updatedAtMs,
    'c': checkedOfficialAtMs,
  };

  factory AiAccountFlagInfo.fromCacheJson(Map<dynamic, dynamic> json) {
    final mid = (json['mid'] as num?)?.toInt() ?? 0;
    final official = json['o'] == true;
    final noticeText = json['n']?.toString();
    return AiAccountFlagInfo(
      mid: mid,
      isOfficialAiFlag: official,
      officialNotice: official && noticeText != null && noticeText.isNotEmpty
          ? SpaceSysNotice(id: 78, content: noticeText)
          : null,
      isSelfDeclaredAi: json['s'] == true,
      selfDeclaredReason: json['r']?.toString(),
      updatedAtMs: (json['u'] as num?)?.toInt() ?? 0,
      checkedOfficialAtMs: (json['c'] as num?)?.toInt() ?? 0,
    );
  }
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

  static const Duration _positiveTtl = Duration(hours: 12);
  static const Duration _negativeTtl = Duration(minutes: 20);
  static const Duration _errorBackoffTtl = Duration(minutes: 2);
  static const int _maxCacheEntries = 600;
  static const int _maxDiskCacheEntries = 300;
  static const int _maxConcurrentProbes = 2;
  static const String _diskCacheKey = 'ai_account_flag_cache_v1';

  final Map<int, AiAccountFlagInfo> _cache = <int, AiAccountFlagInfo>{};
  final Map<int, ValueNotifier<AiAccountFlagInfo?>> _notifiers =
      <int, ValueNotifier<AiAccountFlagInfo?>>{};
  final Map<int, Future<AiAccountFlagInfo?>> _inflight =
      <int, Future<AiAccountFlagInfo?>>{};
  final Queue<int> _probeQueue = Queue<int>();
  final Map<int, Completer<AiAccountFlagInfo?>> _queuedCompleters =
      <int, Completer<AiAccountFlagInfo?>>{};
  int _activeProbes = 0;
  bool _diskLoaded = false;
  Timer? _persistTimer;

  @visibleForTesting
  void resetForTest() {
    _persistTimer?.cancel();
    _cache.clear();
    for (final n in _notifiers.values) {
      n.value = null;
    }
    _inflight.clear();
    _probeQueue.clear();
    for (final c in _queuedCompleters.values) {
      if (!c.isCompleted) c.complete(null);
    }
    _queuedCompleters.clear();
    _activeProbes = 0;
    _diskLoaded = true;
  }

  void _ensureDiskLoaded() {
    if (_diskLoaded) return;
    _diskLoaded = true;
    try {
      final raw = GStorage.setting.get(_diskCacheKey)?.toString();
      if (raw == null || raw.isEmpty) return;
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        for (final item in decoded) {
          if (item is Map) {
            final info = AiAccountFlagInfo.fromCacheJson(item);
            if (info.mid > 0) {
              _cache[info.mid] = info;
              _notifiers[info.mid]?.value = info;
            }
          }
        }
      }
    } catch (_) {}
  }

  void _schedulePersist() {
    if (testFetcherOverride != null) return;
    _persistTimer?.cancel();
    _persistTimer = Timer(const Duration(milliseconds: 600), () {
      try {
        final entries = _cache.values
            .where((e) => e.checkedOfficialAtMs > 0 || e.isAnyAiFlag)
            .toList();
        final start = entries.length > _maxDiskCacheEntries
            ? entries.length - _maxDiskCacheEntries
            : 0;
        final serialized = jsonEncode(
          entries.sublist(start).map((e) => e.toCacheJson()).toList(),
        );
        unawaited(GStorage.setting.put(_diskCacheKey, serialized));
      } catch (_) {}
    });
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
      return true;
    }
  }

  ValueListenable<AiAccountFlagInfo?> listenableFor(int mid) {
    _ensureDiskLoaded();
    return _notifiers.putIfAbsent(
      mid,
      () => ValueNotifier<AiAccountFlagInfo?>(_cache[mid]),
    );
  }

  AiAccountFlagInfo? getCached(int mid) {
    _ensureDiskLoaded();
    return _cache[mid];
  }

  void _store(AiAccountFlagInfo info, {bool persist = true}) {
    _cache.remove(info.mid);
    _cache[info.mid] = info;
    while (_cache.length > _maxCacheEntries) {
      _cache.remove(_cache.keys.first);
    }
    final notifier = _notifiers[info.mid];
    if (notifier != null) {
      notifier.value = info;
    }
    if (persist) {
      _schedulePersist();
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
    _ensureDiskLoaded();
    final mid = info.mid;
    if (mid == null || mid <= 0) return null;
    final notice = info.sysNotice;
    final isOfficial = notice?.isAiAccountNotice == true;
    final selfHint = matchSelfDeclaredHint(name: info.name, sign: info.sign);
    final now = DateTime.now().millisecondsSinceEpoch;
    final existing = _cache[mid];
    // 若 App 端已确认过官方 AI（例如 Web 风控无 sysNotice 时保留已有官方结果）
    final keepPrevOfficial = !isOfficial &&
        existing != null &&
        existing.isOfficialAiFlag &&
        (now - existing.updatedAtMs) < _positiveTtl.inMilliseconds;
    final result = AiAccountFlagInfo(
      mid: mid,
      isOfficialAiFlag: isOfficial || keepPrevOfficial,
      officialNotice: isOfficial
          ? notice
          : (keepPrevOfficial ? existing.officialNotice : null),
      isSelfDeclaredAi: !(isOfficial || keepPrevOfficial) && selfHint != null,
      selfDeclaredReason: selfHint ?? existing?.selfDeclaredReason,
      updatedAtMs: now,
      checkedOfficialAtMs: now,
    );
    _store(result);
    return result;
  }

  /// 从 App `/x/v2/space` 响应记录公告、`card.prInfo`、`space_tag` 或签名线索
  AiAccountFlagInfo? recordSpaceData(SpaceData data) {
    _ensureDiskLoaded();
    final card = data.card;
    final mid = int.tryParse(card?.mid ?? '');
    if (mid == null || mid <= 0) return null;
    final notice = data.sysNotice ?? card?.sysNotice;
    final prContent = card?.prInfo?.content?.trim() ?? '';
    final isPrAiNotice = prContent.isNotEmpty &&
        (prContent.contains('疑为AI') ||
            prContent.contains('AI账号') ||
            prContent.contains('AI 账号'));
    final isOfficialNotice = notice?.isAiAccountNotice == true;
    final isOfficialTag = card?.hasAiSpaceTag == true;
    final existing = _cache[mid];
    final isOfficial = isOfficialNotice || isOfficialTag || isPrAiNotice;
    if (existing != null && existing.isOfficialAiFlag && !isOfficial) {
      return existing;
    }
    final selfHint = matchSelfDeclaredHint(name: card?.name, sign: card?.sign);
    final now = DateTime.now().millisecondsSinceEpoch;
    final resolvedNotice = isOfficialNotice
        ? notice
        : (isPrAiNotice
              ? SpaceSysNotice(id: 78, content: prContent)
              : (isOfficialTag
                    ? const SpaceSysNotice(
                        id: 78,
                        content: '此账号疑为AI账号，请注意甄别内容真实性',
                      )
                    : null));
    final result = AiAccountFlagInfo(
      mid: mid,
      isOfficialAiFlag: isOfficial,
      officialNotice: resolvedNotice,
      isSelfDeclaredAi: !isOfficial && selfHint != null,
      selfDeclaredReason: selfHint,
      updatedAtMs: now,
      checkedOfficialAtMs: now,
    );
    _store(result);
    return result;
  }

  /// 被动检查签名或昵称片段（零网络请求，保留 official 检查时间戳以便后续仍能核验官方标志）
  AiAccountFlagInfo? recordProfileSnippet({
    required int mid,
    String? name,
    String? sign,
  }) {
    _ensureDiskLoaded();
    if (mid <= 0) return null;
    final existing = _cache[mid];
    if (existing != null && existing.isOfficialAiFlag) {
      return existing;
    }
    final hint = matchSelfDeclaredHint(name: name, sign: sign);
    if (hint == null) return existing;
    if (existing != null && existing.isSelfDeclaredAi) {
      return existing;
    }
    final result = AiAccountFlagInfo(
      mid: mid,
      isSelfDeclaredAi: true,
      selfDeclaredReason: hint,
      updatedAtMs: DateTime.now().millisecondsSinceEpoch,
      checkedOfficialAtMs: existing?.checkedOfficialAtMs ?? 0,
    );
    _store(result, persist: false);
    return result;
  }

  bool _isOfficialFresh(AiAccountFlagInfo info) {
    if (info.checkedOfficialAtMs <= 0) return false;
    final ageMs = DateTime.now().millisecondsSinceEpoch - info.checkedOfficialAtMs;
    final ttl = info.isOfficialAiFlag
        ? _positiveTtl
        : (info.selfDeclaredReason == '__error_backoff__'
              ? _errorBackoffTtl
              : _negativeTtl);
    return ageMs < ttl.inMilliseconds;
  }

  /// 将评论区/列表可见的用户加入并发排队队列（不丢弃并发 #3+ 的用户！）
  void scheduleProbe(int mid) {
    if (!isEnabled || !isAutoProbeEnabled || mid <= 0) return;
    _ensureDiskLoaded();
    final existing = _cache[mid];
    if (existing != null && _isOfficialFresh(existing)) return;
    if (_inflight.containsKey(mid) || _queuedCompleters.containsKey(mid)) {
      return;
    }
    unawaited(ensureChecked(mid));
  }

  void scheduleBatch(Iterable<int> mids) {
    if (!isEnabled || !isAutoProbeEnabled) return;
    for (final mid in mids) {
      scheduleProbe(mid);
    }
  }

  /// 探测指定 `mid` 的官方 AI 标记（带排队机制、并发限流、App Space 兜底与本地缓存）
  Future<AiAccountFlagInfo?> ensureChecked(
    int mid, {
    bool force = false,
  }) {
    if (!isEnabled || mid <= 0) return Future.value(null);
    _ensureDiskLoaded();
    final existing = _cache[mid];
    if (!force && existing != null && _isOfficialFresh(existing)) {
      return Future.value(existing);
    }
    final pending = _inflight[mid];
    if (pending != null) return pending;
    final queued = _queuedCompleters[mid];
    if (queued != null) return queued.future;

    if (!force && _activeProbes >= _maxConcurrentProbes) {
      final completer = Completer<AiAccountFlagInfo?>();
      _queuedCompleters[mid] = completer;
      _probeQueue.addLast(mid);
      return completer.future;
    }

    final fut = _launchProbe(mid, existing);
    _inflight[mid] = fut;
    return fut;
  }

  Future<AiAccountFlagInfo?> _launchProbe(
    int mid,
    AiAccountFlagInfo? existing,
  ) async {
    try {
      return await _runProbe(mid, existing);
    } finally {
      _inflight.remove(mid);
      _pumpQueue();
    }
  }

  void _pumpQueue() {
    while (_activeProbes < _maxConcurrentProbes && _probeQueue.isNotEmpty) {
      final nextMid = _probeQueue.removeFirst();
      final completer = _queuedCompleters.remove(nextMid);
      if (completer == null || completer.isCompleted) continue;
      final existing = _cache[nextMid];
      if (existing != null && _isOfficialFresh(existing)) {
        completer.complete(existing);
        continue;
      }
      final fut = _launchProbe(nextMid, existing);
      _inflight[nextMid] = fut;
      fut.then(
        (val) {
          if (!completer.isCompleted) completer.complete(val);
        },
        onError: (_) {
          if (!completer.isCompleted) completer.complete(existing);
        },
      );
    }
  }

  Future<AiAccountFlagInfo?> _runProbe(
    int mid,
    AiAccountFlagInfo? existing,
  ) async {
    _activeProbes += 1;
    try {
      if (testFetcherOverride != null) {
        final info = await testFetcherOverride!(mid);
        if (info != null) {
          return recordMemberInfo(info);
        }
      } else {
        // 并发请求之间轻量节流，避免一次展开大量评论触发 WBI -352 风控
        final res = await MemberHttp.memberInfo(mid: mid);
        if (res case Success(:final response)) {
          final recorded = recordMemberInfo(response);
          if (recorded != null && recorded.isOfficialAiFlag) {
            return recorded;
          }
          // 若 Web `/acc/info` 无 sys_notice，仅返回一般信息时已标记 checkedOfficialAtMs
          if (recorded != null) return recorded;
        }
        // Web 接口被风控(-352)或网络抖动时，回退 App `/x/v2/space` 检测 `prInfo`/`spaceTag`/`sysNotice`
        final spaceRes = await MemberHttp.space(mid: mid);
        if (spaceRes case Success(:final response)) {
          final spaceRecorded = recordSpaceData(response);
          if (spaceRecorded != null) return spaceRecorded;
        }
        await Future<void>.delayed(const Duration(milliseconds: 35));
      }

      final now = DateTime.now().millisecondsSinceEpoch;
      final fallback = AiAccountFlagInfo(
        mid: mid,
        isOfficialAiFlag: existing?.isOfficialAiFlag ?? false,
        officialNotice: existing?.officialNotice,
        isSelfDeclaredAi: existing?.isSelfDeclaredAi ?? false,
        selfDeclaredReason: existing?.selfDeclaredReason ?? '__error_backoff__',
        updatedAtMs: existing?.updatedAtMs ?? now,
        checkedOfficialAtMs: now,
      );
      _store(fallback, persist: false);
      return fallback;
    } catch (_) {
      return existing;
    } finally {
      _activeProbes -= 1;
    }
  }
}
