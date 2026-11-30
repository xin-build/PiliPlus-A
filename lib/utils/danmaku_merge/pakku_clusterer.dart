import 'dart:collection';
import 'dart:isolate';
import 'dart:math' show max, min;

import 'package:PiliPlus/utils/danmaku_merge/danmaku_normalizer.dart';
import 'package:PiliPlus/utils/danmaku_merge/pinyin_table.dart';

/// Pakku 风格弹幕合并参数
class DanmakuMergeConfig {
  final bool smartMerge;
  final int windowMs;
  final int sensitivity; // 0=严格, 1=均衡, 2=强力
  final bool enablePinyin;
  final bool keepModeSeparate;

  const DanmakuMergeConfig({
    this.smartMerge = true,
    this.windowMs = 20000,
    this.sensitivity = 1,
    this.enablePinyin = true,
    this.keepModeSeparate = true,
  });
}

/// 隔离区安全传输的轻量弹幕输入项
class DanmakuMergeInput {
  final int id;
  final int progressMs;
  final int mode;
  final String content;
  final bool isSelf;

  const DanmakuMergeInput({
    required this.id,
    required this.progressMs,
    required this.mode,
    required this.content,
    this.isSelf = false,
  });
}

/// 合并簇输出结果
class DanmakuMergeClusterOutput {
  final int representativeId;
  final int count;
  final String representativeContent;

  const DanmakuMergeClusterOutput({
    required this.representativeId,
    required this.count,
    required this.representativeContent,
  });
}

class _ActiveCluster {
  _ActiveCluster({
    required this.representativeId,
    required this.anchorProgressMs,
    required this.modeBucket,
    required this.rawContent,
    required this.normKey,
    required this.pinyinKey,
    required this.normLen,
  });

  final int representativeId;
  final int anchorProgressMs;
  final int modeBucket;
  final String rawContent;
  final String normKey;
  final String pinyinKey;
  final int normLen;
  int count = 1;
}

/// Pakku 风格弹幕聚类引擎：时间滑动窗口 + 归一哈希 + 编辑距离 + 拼音近音匹配 + 大批量 Isolate 卸载
abstract final class PakkuDanmakuMerger {
  static int _modeBucket(int mode) => switch (mode) {
    4 => 4, // 底部
    5 => 5, // 顶部
    _ => 1, // 滚动及其他
  };

  /// 计算两段短字符串的 Levenshtein 编辑距离（早退裁剪避免 O(N^2) 长串退化）
  static int editDistance(String a, String b, {int? maxAllowed}) {
    final ra = a.runes.toList(growable: false);
    final rb = b.runes.toList(growable: false);
    final m = ra.length;
    final n = rb.length;
    if (m == 0) return n;
    if (n == 0) return m;
    if (maxAllowed != null && (m - n).abs() > maxAllowed) {
      return maxAllowed + 1;
    }

    var prev = List<int>.generate(n + 1, (j) => j);
    var curr = List<int>.filled(n + 1, 0);
    for (int i = 1; i <= m; i++) {
      curr[0] = i;
      int rowMin = curr[0];
      final ca = ra[i - 1];
      for (int j = 1; j <= n; j++) {
        final cost = ca == rb[j - 1] ? 0 : 1;
        final del = prev[j] + 1;
        final ins = curr[j - 1] + 1;
        final sub = prev[j - 1] + cost;
        final v = min(del, min(ins, sub));
        curr[j] = v;
        if (v < rowMin) rowMin = v;
      }
      if (maxAllowed != null && rowMin > maxAllowed) {
        return maxAllowed + 1;
      }
      final tmp = prev;
      prev = curr;
      curr = tmp;
    }
    return prev[n];
  }

  static double _normalizedSimilarity(String a, String b, {required int sensitivity}) {
    final lenA = a.runes.length;
    final lenB = b.runes.length;
    final maxLen = max(lenA, lenB);
    if (maxLen == 0) return 1.0;
    final threshold = sensitivity >= 2 ? 0.68 : 0.78;
    final maxAllowedDist = ((1.0 - threshold) * maxLen).floor();
    if (maxAllowedDist <= 0 || (lenA - lenB).abs() > maxAllowedDist) {
      return 0.0;
    }
    final dist = editDistance(a, b, maxAllowed: maxAllowedDist);
    return 1.0 - dist / maxLen;
  }

  static bool _shouldMergeCluster(
    _ActiveCluster cluster, {
    required String rawContent,
    required String normKey,
    required String pinyinKey,
    required int normLen,
    required DanmakuMergeConfig config,
  }) {
    if (cluster.rawContent == rawContent) return true;
    if (!config.smartMerge) return false;
    if (normKey.isNotEmpty && cluster.normKey == normKey) return true;
    if (config.sensitivity <= 0) return false;

    if (config.enablePinyin &&
        pinyinKey.isNotEmpty &&
        cluster.pinyinKey.isNotEmpty &&
        min(normLen, cluster.normLen) >= 2 &&
        (normLen - cluster.normLen).abs() <= 1) {
      if (cluster.pinyinKey == pinyinKey) return true;
      if (config.sensitivity >= 2 &&
          min(pinyinKey.length, cluster.pinyinKey.length) >= 4) {
        final pyDist = editDistance(pinyinKey, cluster.pinyinKey, maxAllowed: 1);
        if (pyDist <= 1) return true;
      }
    }

    if (min(normLen, cluster.normLen) >= 3) {
      final sim = _normalizedSimilarity(
        cluster.normKey,
        normKey,
        sensitivity: config.sensitivity,
      );
      final threshold = config.sensitivity >= 2 ? 0.68 : 0.78;
      if (sim >= threshold) return true;
    }
    return false;
  }

  /// 同步执行时间滑动窗口聚类（单批小数量直出或 Isolate 内调用）
  static List<DanmakuMergeClusterOutput> mergeBatchSync(
    List<DanmakuMergeInput> items,
    DanmakuMergeConfig config, {
    Map<int, String>? pinyinDict,
  }) {
    if (items.isEmpty) return const [];

    // 按进度升序排列以保障滑动时间窗口顺序一致
    final sorted = items.toList()
      ..sort((a, b) => a.progressMs.compareTo(b.progressMs));

    final output = <DanmakuMergeClusterOutput>[];
    final windowByBucket = <int, Queue<_ActiveCluster>>{};
    final exactNormIndex = <int, Map<String, _ActiveCluster>>{};
    final rawExactIndex = <int, Map<String, _ActiveCluster>>{};
    final fuzzyThresholdDistWindow = config.windowMs.clamp(1000, 120000);

    for (final item in sorted) {
      if (item.isSelf || item.mode == 7 || item.content.trim().isEmpty) {
        output.add(
          DanmakuMergeClusterOutput(
            representativeId: item.id,
            count: 1,
            representativeContent: item.content,
          ),
        );
        continue;
      }

      final bucket = config.keepModeSeparate ? _modeBucket(item.mode) : 1;
      final queue = windowByBucket.putIfAbsent(bucket, Queue<_ActiveCluster>.new);
      final exactMap = exactNormIndex.putIfAbsent(bucket, HashMap.new);
      final rawMap = rawExactIndex.putIfAbsent(bucket, HashMap.new);

      // 驱逐滑出时间窗口的旧簇并结算输出
      while (queue.isNotEmpty &&
          item.progressMs - queue.first.anchorProgressMs >
              fuzzyThresholdDistWindow) {
        final expired = queue.removeFirst();
        if (identical(rawMap[expired.rawContent], expired)) {
          rawMap.remove(expired.rawContent);
        }
        if (expired.normKey.isNotEmpty &&
            identical(exactMap[expired.normKey], expired)) {
          exactMap.remove(expired.normKey);
        }
        output.add(
          DanmakuMergeClusterOutput(
            representativeId: expired.representativeId,
            count: expired.count,
            representativeContent: expired.rawContent,
          ),
        );
      }

      final rawHit = rawMap[item.content];
      if (rawHit != null) {
        rawHit.count++;
        continue;
      }

      final normKey = config.smartMerge
          ? DanmakuNormalizer.normalize(
              item.content,
              sensitivity: config.sensitivity,
            )
          : item.content;
      if (config.smartMerge && normKey.isNotEmpty) {
        final normHit = exactMap[normKey];
        if (normHit != null) {
          normHit.count++;
          continue;
        }
      }

      final normLen = normKey.runes.length;
      final pinyinKey =
          (config.smartMerge &&
              config.enablePinyin &&
              config.sensitivity >= 1 &&
              normLen <= 16 &&
              DanmakuNormalizer.containsCjk(normKey))
          ? PinyinTable.toPhoneticKey(normKey, pinyinDict)
          : '';

      _ActiveCluster? matched;
      if (config.smartMerge && config.sensitivity >= 1) {
        // 仅回溯最近 48 条活跃簇，确保极端高密度弹幕依旧 O(1) 平滑
        int checked = 0;
        for (final cand in queue) {
          if (++checked > 48) break;
          if (_shouldMergeCluster(
            cand,
            rawContent: item.content,
            normKey: normKey,
            pinyinKey: pinyinKey,
            normLen: normLen,
            config: config,
          )) {
            matched = cand;
            break;
          }
        }
      }

      if (matched != null) {
        matched.count++;
        continue;
      }

      final created = _ActiveCluster(
        representativeId: item.id,
        anchorProgressMs: item.progressMs,
        modeBucket: bucket,
        rawContent: item.content,
        normKey: normKey,
        pinyinKey: pinyinKey,
        normLen: normLen,
      );
      queue.addLast(created);
      rawMap[item.content] = created;
      if (normKey.isNotEmpty) {
        exactMap[normKey] = created;
      }
    }

    for (final queue in windowByBucket.values) {
      for (final rem in queue) {
        output.add(
          DanmakuMergeClusterOutput(
            representativeId: rem.representativeId,
            count: rem.count,
            representativeContent: rem.rawContent,
          ),
        );
      }
    }
    return output;
  }

  /// 智能选择同步直出（<160条）或后台 Worker Isolate（>=160条）执行聚类
  static Future<List<DanmakuMergeClusterOutput>> mergeBatch(
    List<DanmakuMergeInput> items,
    DanmakuMergeConfig config, {
    Map<int, String>? pinyinDict,
  }) {
    if (items.length < 160) {
      return Future.value(
        mergeBatchSync(items, config, pinyinDict: pinyinDict),
      );
    }
    final dict = pinyinDict;
    return Isolate.run(
      () => mergeBatchSync(items, config, pinyinDict: dict),
    );
  }
}

/// 直播间实时流轻量滑动去重计数器（抑制数秒内刷屏同义弹幕）
class LiveDanmakuWindowTracker {
  final Duration window;
  final Map<String, DateTime> _seenAt = {};

  LiveDanmakuWindowTracker({this.window = const Duration(seconds: 5)});

  /// 返回 `true` 表示短时间内已出现过相同/相似弹幕（可跳过重复上屏）
  bool shouldMergeIncoming(String content, {int sensitivity = 1}) {
    final now = DateTime.now();
    if (_seenAt.length > 256) {
      _seenAt.removeWhere((_, ts) => now.difference(ts) > window);
    }
    final key = DanmakuNormalizer.normalize(content, sensitivity: sensitivity);
    if (key.isEmpty) return false;
    final prev = _seenAt[key];
    if (prev != null && now.difference(prev) <= window) {
      return true;
    }
    _seenAt[key] = now;
    return false;
  }
}
