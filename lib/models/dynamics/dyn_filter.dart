import 'package:PiliPlus/models/common/enum_with_label.dart';
import 'package:PiliPlus/models/dynamics/result.dart';

/// 动态媒体类型筛选
enum DynamicFilterMediaType implements EnumWithLabel {
  all('全部类型'),
  video('视频投稿'),
  opusOrArticle('图文 / 专栏'),
  textOnly('纯文字'),
  repostOnly('仅转发'),
  pgcOrLive('直播 / 番剧');

  @override
  final String label;

  const DynamicFilterMediaType(this.label);
}

/// 动态发布时间范围筛选
enum DynamicFilterTimeRange implements EnumWithLabel {
  all('不限时间', null),
  today('24小时内', 86400),
  threeDays('近3天', 3 * 86400),
  sevenDays('近7天', 7 * 86400),
  thirtyDays('近30天', 30 * 86400);

  @override
  final String label;
  final int? maxAgeSeconds;

  const DynamicFilterTimeRange(this.label, this.maxAgeSeconds);
}

/// 客户端多维度动态高级筛选条件（与服务端 Tab / UP 主选择协同工作）
class DynamicFilterCriteria {
  const DynamicFilterCriteria({
    this.mediaType = DynamicFilterMediaType.all,
    this.timeRange = DynamicFilterTimeRange.all,
    this.hideRepost = false,
    this.originalOnly = false,
    this.hideGoods = false,
    this.keyword = '',
    this.onlyUpMid,
    this.onlyUpName,
    this.excludedMids = const <int>{},
  });

  final DynamicFilterMediaType mediaType;
  final DynamicFilterTimeRange timeRange;
  final bool hideRepost;
  final bool originalOnly;
  final bool hideGoods;
  final String keyword;
  final int? onlyUpMid;
  final String? onlyUpName;
  final Set<int> excludedMids;

  bool get hasActiveFilters =>
      mediaType != DynamicFilterMediaType.all ||
      timeRange != DynamicFilterTimeRange.all ||
      hideRepost ||
      originalOnly ||
      hideGoods ||
      keyword.trim().isNotEmpty ||
      onlyUpMid != null ||
      excludedMids.isNotEmpty;

  int get activeCount {
    var count = 0;
    if (mediaType != DynamicFilterMediaType.all) count++;
    if (timeRange != DynamicFilterTimeRange.all) count++;
    if (hideRepost) count++;
    if (originalOnly) count++;
    if (hideGoods) count++;
    if (keyword.trim().isNotEmpty) count++;
    if (onlyUpMid != null) count++;
    if (excludedMids.isNotEmpty) count++;
    return count;
  }

  DynamicFilterCriteria copyWith({
    DynamicFilterMediaType? mediaType,
    DynamicFilterTimeRange? timeRange,
    bool? hideRepost,
    bool? originalOnly,
    bool? hideGoods,
    String? keyword,
    int? onlyUpMid,
    String? onlyUpName,
    bool clearOnlyUp = false,
    Set<int>? excludedMids,
  }) {
    return DynamicFilterCriteria(
      mediaType: mediaType ?? this.mediaType,
      timeRange: timeRange ?? this.timeRange,
      hideRepost: hideRepost ?? this.hideRepost,
      originalOnly: originalOnly ?? this.originalOnly,
      hideGoods: hideGoods ?? this.hideGoods,
      keyword: keyword ?? this.keyword,
      onlyUpMid: clearOnlyUp ? null : (onlyUpMid ?? this.onlyUpMid),
      onlyUpName: clearOnlyUp ? null : (onlyUpName ?? this.onlyUpName),
      excludedMids: excludedMids ?? this.excludedMids,
    );
  }

  DynamicFilterCriteria reset() => const DynamicFilterCriteria();

  static bool isRepostItem(DynamicItemModel item) {
    return item.type == 'DYNAMIC_TYPE_FORWARD' || item.orig != null;
  }

  static bool isGoodsItem(DynamicItemModel item) {
    final add = item.modules.moduleDynamic?.additional;
    if (add?.type == 'ADDITIONAL_TYPE_GOODS' || add?.goods != null) {
      return true;
    }
    final origAdd = item.orig?.modules.moduleDynamic?.additional;
    return origAdd?.type == 'ADDITIONAL_TYPE_GOODS' || origAdd?.goods != null;
  }

  static bool isVideoItem(DynamicItemModel item) {
    final type = item.type;
    final major = item.modules.moduleDynamic?.major;
    if (type == 'DYNAMIC_TYPE_AV' ||
        type == 'DYNAMIC_TYPE_UGC_SEASON' ||
        type == 'DYNAMIC_TYPE_MEDIALIST' ||
        major?.archive != null ||
        major?.ugcSeason != null) {
      return true;
    }
    if (item.orig != null) {
      return isVideoItem(item.orig!);
    }
    return false;
  }

  static bool isPgcOrLiveItem(DynamicItemModel item) {
    final type = item.type;
    final major = item.modules.moduleDynamic?.major;
    if (type == 'DYNAMIC_TYPE_PGC' ||
        type == 'DYNAMIC_TYPE_PGC_UNION' ||
        type == 'DYNAMIC_TYPE_LIVE' ||
        type == 'DYNAMIC_TYPE_LIVE_RCMD' ||
        major?.pgc != null ||
        major?.live != null ||
        major?.liveRcmd != null ||
        major?.subscriptionNew != null) {
      return true;
    }
    if (item.orig != null) {
      return isPgcOrLiveItem(item.orig!);
    }
    return false;
  }

  static bool isOpusOrArticleItem(DynamicItemModel item) {
    final type = item.type;
    final major = item.modules.moduleDynamic?.major;
    if (type == 'DYNAMIC_TYPE_DRAW' || type == 'DYNAMIC_TYPE_ARTICLE') {
      return true;
    }
    final opus = major?.opus;
    if (opus != null &&
        ((opus.pics?.isNotEmpty == true) ||
            (opus.title?.isNotEmpty == true))) {
      return true;
    }
    if (item.orig != null) {
      return isOpusOrArticleItem(item.orig!);
    }
    return false;
  }

  static bool isTextOnlyItem(DynamicItemModel item) {
    if (isRepostItem(item) || isVideoItem(item) || isPgcOrLiveItem(item)) {
      return false;
    }
    final type = item.type;
    if (type == 'DYNAMIC_TYPE_WORD') {
      return true;
    }
    final major = item.modules.moduleDynamic?.major;
    final opus = major?.opus;
    return opus != null &&
        (opus.pics == null || opus.pics!.isEmpty) &&
        (opus.title == null || opus.title!.isEmpty) &&
        (opus.summary?.text?.isNotEmpty == true);
  }

  static String collectSearchableText(DynamicItemModel item) {
    final buf = StringBuffer();
    void append(String? s) {
      if (s != null && s.isNotEmpty) {
        buf
          ..write(s.toLowerCase())
          ..write(' ');
      }
    }

    append(item.modules.moduleAuthor?.name);
    append(item.modules.moduleTag?.text);
    final dyn = item.modules.moduleDynamic;
    append(dyn?.desc?.text);
    append(dyn?.topic?.name);
    final major = dyn?.major;
    append(major?.archive?.title);
    append(major?.ugcSeason?.title);
    append(major?.pgc?.title);
    append(major?.opus?.title);
    append(major?.opus?.summary?.text);
    append(major?.live?.title);
    append(major?.liveRcmd?.title);
    append(major?.subscriptionNew?.liveRcmd?.content?.livePlayInfo?.title);
    append(major?.music?.title);
    append(major?.medialist?.title);
    append(dyn?.additional?.vote?.title);

    if (item.orig != null) {
      append(collectSearchableText(item.orig!));
    }
    return buf.toString();
  }

  bool matches(DynamicItemModel item, {int? nowSeconds}) {
    final mid = item.modules.moduleAuthor?.mid;
    if (mid != null && excludedMids.contains(mid)) {
      return false;
    }
    if (onlyUpMid != null && mid != onlyUpMid) {
      return false;
    }

    final isRepost = isRepostItem(item);
    if ((hideRepost || originalOnly) && isRepost) {
      return false;
    }
    if (hideGoods && isGoodsItem(item)) {
      return false;
    }

    final mediaOk = switch (mediaType) {
      DynamicFilterMediaType.all => true,
      DynamicFilterMediaType.video => isVideoItem(item),
      DynamicFilterMediaType.opusOrArticle => isOpusOrArticleItem(item),
      DynamicFilterMediaType.textOnly => isTextOnlyItem(item),
      DynamicFilterMediaType.repostOnly => isRepost,
      DynamicFilterMediaType.pgcOrLive => isPgcOrLiveItem(item),
    };
    if (!mediaOk) {
      return false;
    }

    final maxAge = timeRange.maxAgeSeconds;
    if (maxAge != null) {
      final pubTs = item.modules.moduleAuthor?.pubTs;
      if (pubTs != null && pubTs > 0) {
        final now = nowSeconds ?? DateTime.now().millisecondsSinceEpoch ~/ 1000;
        if (now - pubTs > maxAge) {
          return false;
        }
      } else {
        final pubText = item.modules.moduleAuthor?.pubTime ?? '';
        final looksRecent =
            pubText.contains('刚刚') ||
            pubText.contains('分钟') ||
            pubText.contains('小时') ||
            pubText.contains('今天');
        if (!looksRecent) {
          return false;
        }
      }
    }

    final kw = keyword.trim().toLowerCase();
    if (kw.isNotEmpty) {
      final tokens = kw.split(RegExp(r'\s+'));
      final haystack = collectSearchableText(item);
      for (final token in tokens) {
        if (token.isNotEmpty && !haystack.contains(token)) {
          return false;
        }
      }
    }

    return true;
  }

  List<DynamicItemModel> apply(
    Iterable<DynamicItemModel> items, {
    int? nowSeconds,
  }) {
    if (!hasActiveFilters) {
      return items is List<DynamicItemModel> ? items : items.toList();
    }
    final now = nowSeconds ?? DateTime.now().millisecondsSinceEpoch ~/ 1000;
    return items.where((item) => matches(item, nowSeconds: now)).toList();
  }
}
