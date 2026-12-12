import 'dart:convert' show jsonDecode;

import 'package:PiliPlus/models_new/video/video_detail/data.dart';
import 'package:PiliPlus/utils/num_utils.dart';
import 'package:PiliPlus/utils/partition_catalog.dart';

int _toInt(dynamic value, [int fallback = 0]) {
  return switch (value) {
    final int v => v,
    final num v => v.toInt(),
    final String s => int.tryParse(s) ?? fallback,
    _ => fallback,
  };
}

String _fixCoverUrl(String? raw) {
  if (raw == null || raw.isEmpty) return '';
  if (raw.startsWith('//')) return 'https:$raw';
  if (raw.startsWith('http://')) return 'https://${raw.substring(7)}';
  return raw;
}

/// 创作中心首页汇总统计单项（对应 APK `UpperMainDataCenterAndArchiveBean.Stat`）
class CreatorStatMetric {
  final int type;
  final String title;
  final int lastNum;
  final int thirtyNum;
  final String? url;

  const CreatorStatMetric({
    required this.type,
    required this.title,
    required this.lastNum,
    required this.thirtyNum,
    this.url,
  });

  factory CreatorStatMetric.fromJson(Map<String, dynamic> json) {
    return CreatorStatMetric(
      type: _toInt(json['type']),
      title: json['title']?.toString() ?? '',
      lastNum: _toInt(json['last_num']),
      thirtyNum: _toInt(json['thirty_num']),
      url: json['url']?.toString(),
    );
  }
}

/// 创作中心稿件单项核心统计
class CreatorArchiveStat {
  final int view;
  final int danmaku;
  final int reply;
  final int favorite;
  final int coin;
  final int share;
  final int like;
  final int vt;

  const CreatorArchiveStat({
    this.view = 0,
    this.danmaku = 0,
    this.reply = 0,
    this.favorite = 0,
    this.coin = 0,
    this.share = 0,
    this.like = 0,
    this.vt = 0,
  });

  factory CreatorArchiveStat.fromJson(Map<String, dynamic>? json) {
    if (json == null) return const CreatorArchiveStat();
    return CreatorArchiveStat(
      view: _toInt(json['view']),
      danmaku: _toInt(json['danmaku']),
      reply: _toInt(json['reply']),
      favorite: _toInt(json['favorite']),
      coin: _toInt(json['coin']),
      share: _toInt(json['share']),
      like: _toInt(json['like']),
      vt: _toInt(json['vt']),
    );
  }
}

/// 稿件管理条目（对应 APK `ArcAudit` + `VideoItem`）
class CreatorManuscriptItem {
  final int aid;
  final String bvid;
  final String title;
  final String cover;
  final String desc;
  final int tid;
  final int duration;
  final int publishTime;
  final int dTime;
  final int state;
  final int statePanel;
  final String stateDesc;
  final String rejectReason;
  final String? statsUrl;
  final bool showStats;
  final CreatorArchiveStat stat;
  final List<String> honorTexts;

  const CreatorManuscriptItem({
    required this.aid,
    required this.bvid,
    required this.title,
    required this.cover,
    required this.desc,
    required this.tid,
    required this.duration,
    required this.publishTime,
    required this.dTime,
    required this.state,
    required this.statePanel,
    required this.stateDesc,
    required this.rejectReason,
    this.statsUrl,
    this.showStats = true,
    this.stat = const CreatorArchiveStat(),
    this.honorTexts = const [],
  });

  bool get isApproved => state == 0 || statePanel == 0;
  bool get isRejected =>
      state == -2 || state == -4 || statePanel == 2 || statePanel == 3 || statePanel == 4;
  bool get isScheduled => state == -40;

  factory CreatorManuscriptItem.fromArcAudit(Map<String, dynamic> json) {
    final arc = (json['Archive'] as Map?)?.cast<String, dynamic>() ??
        (json['archive'] as Map?)?.cast<String, dynamic>() ??
        json;
    final statMap = (json['stat'] as Map?)?.cast<String, dynamic>();
    final rulesMap = (json['app_rules'] as Map?)?.cast<String, dynamic>();
    final honorsRaw = json['honors'] as List<dynamic>? ?? const [];
    final honorTexts = honorsRaw
        .whereType<Map>()
        .map((e) => e['text']?.toString() ?? '')
        .where((s) => s.isNotEmpty)
        .toList();

    return CreatorManuscriptItem(
      aid: _toInt(arc['aid']),
      bvid: arc['bvid']?.toString() ?? '',
      title: arc['title']?.toString() ?? '',
      cover: _fixCoverUrl(arc['cover']?.toString()),
      desc: arc['desc']?.toString() ?? '',
      tid: _toInt(arc['tid']),
      duration: _toInt(arc['duration']),
      publishTime: _toInt(arc['ptime']),
      dTime: _toInt(arc['dtime']),
      state: _toInt(arc['state']),
      statePanel: _toInt(arc['state_panel']),
      stateDesc: arc['state_descv2']?.toString() ??
          arc['state_desc']?.toString() ??
          '',
      rejectReason: arc['reject_reason']?.toString() ?? '',
      statsUrl: rulesMap?['stats_url']?.toString(),
      showStats: _toInt(rulesMap?['show_stats'], 1) != 0,
      stat: CreatorArchiveStat.fromJson(statMap),
      honorTexts: honorTexts,
    );
  }
}

/// 创作中心首页数据（对应 APK `UpperCenterIndexResV4`）
class CreatorIndexData {
  final int upType;
  final List<CreatorStatMetric> stats;
  final CreatorManuscriptItem? latestArchive;
  final String? dataCenterMoreUrl;
  final List<CreatorQuickModule> modules;

  const CreatorIndexData({
    this.upType = 0,
    this.stats = const [],
    this.latestArchive,
    this.dataCenterMoreUrl,
    this.modules = const [],
  });

  factory CreatorIndexData.fromJson(Map<String, dynamic> json) {
    final rawModules = json['modules'] as List<dynamic>? ?? const [];
    final stats = <CreatorStatMetric>[];
    CreatorManuscriptItem? latestArchive;
    String? dataCenterMoreUrl;
    final parsedModules = <CreatorQuickModule>[];

    for (final raw in rawModules.whereType<Map>()) {
      final card = raw.cast<String, dynamic>();
      final title = card['title']?.toString() ?? '';
      final url = card['url']?.toString();
      final type = _toInt(card['type']);
      final dataStr = card['data']?.toString();

      parsedModules.add(
        CreatorQuickModule(
          type: type,
          title: title,
          moreTitle: card['more_title']?.toString(),
          url: url,
        ),
      );

      if (dataStr != null && dataStr.startsWith('{')) {
        try {
          final decoded = jsonDecode(dataStr);
          if (decoded is Map<String, dynamic>) {
            final statObj = decoded['stat'];
            if (statObj is Map && statObj['data'] is List) {
              for (final s in (statObj['data'] as List).whereType<Map>()) {
                stats.add(
                  CreatorStatMetric.fromJson(s.cast<String, dynamic>()),
                );
              }
              dataCenterMoreUrl ??= url;
            }
            final archiveObj = decoded['archive'];
            if (archiveObj is Map && archiveObj['audits'] is List) {
              final audits = (archiveObj['audits'] as List).whereType<Map>();
              if (audits.isNotEmpty && latestArchive == null) {
                latestArchive = CreatorManuscriptItem.fromArcAudit(
                  audits.first.cast<String, dynamic>(),
                );
              }
            }
          }
        } catch (_) {}
      }
    }

    return CreatorIndexData(
      upType: _toInt(json['up_type']),
      stats: stats,
      latestArchive: latestArchive,
      dataCenterMoreUrl: dataCenterMoreUrl,
      modules: parsedModules,
    );
  }
}

class CreatorQuickModule {
  final int type;
  final String title;
  final String? moreTitle;
  final String? url;

  const CreatorQuickModule({
    required this.type,
    required this.title,
    this.moreTitle,
    this.url,
  });
}

class CreatorPartitionCount {
  final int tid;
  final String name;
  final int count;

  const CreatorPartitionCount({
    required this.tid,
    required this.name,
    required this.count,
  });

  factory CreatorPartitionCount.fromJson(Map<String, dynamic> json) {
    return CreatorPartitionCount(
      tid: _toInt(json['tid']),
      name: json['name']?.toString() ?? '',
      count: _toInt(json['count']),
    );
  }
}

class CreatorArchiveListData {
  final List<CreatorManuscriptItem> items;
  final List<CreatorPartitionCount> partitions;
  final int pn;
  final int ps;
  final int total;

  const CreatorArchiveListData({
    this.items = const [],
    this.partitions = const [],
    this.pn = 1,
    this.ps = 20,
    this.total = 0,
  });

  bool get hasMore => pn * ps < total;

  factory CreatorArchiveListData.fromJson(Map<String, dynamic> json) {
    final arcAudits = (json['arc_audits'] as List<dynamic>? ?? const [])
        .whereType<Map>()
        .map((e) => CreatorManuscriptItem.fromArcAudit(e.cast<String, dynamic>()))
        .toList();
    final archivesFallback = arcAudits.isEmpty
        ? (json['archives'] as List<dynamic>? ?? const [])
            .whereType<Map>()
            .map((e) => CreatorManuscriptItem.fromArcAudit(e.cast<String, dynamic>()))
            .toList()
        : arcAudits;
    final types = (json['type'] as List<dynamic>? ?? const [])
        .whereType<Map>()
        .map((e) => CreatorPartitionCount.fromJson(e.cast<String, dynamic>()))
        .toList();
    final pageMap = (json['page'] as Map?)?.cast<String, dynamic>() ?? const {};
    return CreatorArchiveListData(
      items: archivesFallback,
      partitions: types,
      pn: _toInt(pageMap['pn'], 1),
      ps: _toInt(pageMap['ps'], 20),
      total: _toInt(pageMap['count'], archivesFallback.length),
    );
  }
}

/// 投稿分区节点（对应 APK `/x/vupre/app/archive/pre/v2` `Type` & `TypeChild`）
class ArchivePartitionNode {
  final int id;
  final String name;
  final String desc;
  final int parent;
  final List<ArchivePartitionNode> children;

  const ArchivePartitionNode({
    required this.id,
    required this.name,
    this.desc = '',
    this.parent = 0,
    this.children = const [],
  });

  factory ArchivePartitionNode.fromJson(Map<String, dynamic> json) {
    final childrenRaw = json['children'] as List<dynamic>? ?? const [];
    return ArchivePartitionNode(
      id: _toInt(json['id'] ?? json['tid'] ?? json['rid']),
      name: json['name']?.toString() ?? '',
      desc: json['desc']?.toString() ?? '',
      parent: _toInt(json['parent'] ?? json['reid']),
      children: childrenRaw
          .whereType<Map>()
          .map((e) => ArchivePartitionNode.fromJson(e.cast<String, dynamic>()))
          .toList(),
    );
  }
}

class ArchivePreData {
  final List<ArchivePartitionNode> typeList;
  final String arcTip;
  final bool recreate;

  const ArchivePreData({
    this.typeList = const [],
    this.arcTip = '',
    this.recreate = false,
  });

  factory ArchivePreData.fromJson(Map<String, dynamic> json) {
    final rawTypes = json['typelist'] as List<dynamic>? ?? const [];
    return ArchivePreData(
      typeList: rawTypes
          .whereType<Map>()
          .map((e) => ArchivePartitionNode.fromJson(e.cast<String, dynamic>()))
          .toList(),
      arcTip: json['arctip']?.toString() ?? '',
      recreate: json['recreate'] == true,
    );
  }
}

/// 已投稿件的分 P 视频条目
class ArchiveVideoPart {
  final int cid;
  final String filename;
  String title;
  String desc;
  final int index;

  ArchiveVideoPart({
    this.cid = 0,
    required this.filename,
    required this.title,
    this.desc = '',
    this.index = 1,
  });

  factory ArchiveVideoPart.fromJson(Map<String, dynamic> json) {
    return ArchiveVideoPart(
      cid: _toInt(json['cid']),
      filename: json['filename']?.toString() ?? '',
      title: json['title']?.toString() ?? '',
      desc: json['desc']?.toString() ?? '',
      index: _toInt(json['index'], 1),
    );
  }

  Map<String, dynamic> toSubmitJson() => {
        if (cid > 0) 'cid': cid,
        'title': title,
        'filename': filename,
        'desc': desc,
      };
}

/// 稿件编辑详情（对应 APK `QueryArchiveResponse`）
class ArchiveViewDetail {
  final int aid;
  final String bvid;
  final int tid;
  final String title;
  final String cover;
  final String desc;
  final String dynamicText;
  final List<String> tags;
  final int copyright;
  final String source;
  final int noReprint;
  final int dTime;
  final bool upCloseDanmu;
  final bool upCloseReply;
  final bool upSelectionReply;
  final List<ArchiveVideoPart> videos;
  final List<ArchivePartitionNode> typeList;

  const ArchiveViewDetail({
    required this.aid,
    this.bvid = '',
    this.tid = 0,
    this.title = '',
    this.cover = '',
    this.desc = '',
    this.dynamicText = '',
    this.tags = const [],
    this.copyright = 1,
    this.source = '',
    this.noReprint = 0,
    this.dTime = 0,
    this.upCloseDanmu = false,
    this.upCloseReply = false,
    this.upSelectionReply = false,
    this.videos = const [],
    this.typeList = const [],
  });

  factory ArchiveViewDetail.fromJson(Map<String, dynamic> json) {
    final arc = (json['archive'] as Map?)?.cast<String, dynamic>() ?? const {};
    final reply = (json['reply'] as Map?)?.cast<String, dynamic>() ?? const {};
    final rawTag = arc['tag']?.toString() ?? '';
    final tags = rawTag
        .split(',')
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();
    final videosRaw = json['videos'] as List<dynamic>? ?? const [];
    final typeListRaw = json['typelist'] as List<dynamic>? ?? const [];

    return ArchiveViewDetail(
      aid: _toInt(arc['aid']),
      bvid: arc['bvid']?.toString() ?? '',
      tid: _toInt(arc['tid']),
      title: arc['title']?.toString() ?? '',
      cover: _fixCoverUrl(arc['cover']?.toString()),
      desc: arc['desc']?.toString() ?? '',
      dynamicText: arc['dynamic']?.toString() ?? '',
      tags: tags,
      copyright: _toInt(arc['copyright'], 1),
      source: arc['source']?.toString() ?? '',
      noReprint: _toInt(arc['no_reprint']),
      dTime: _toInt(arc['dtime']),
      upCloseDanmu: arc['up_close_danmu'] == true || _toInt(arc['up_close_danmu']) == 1,
      upCloseReply: arc['up_close_reply'] == true || _toInt(arc['up_close_reply']) == 1,
      upSelectionReply: reply['selection_reply'] == true || _toInt(arc['up_selection_reply']) == 1,
      videos: videosRaw
          .whereType<Map>()
          .map((e) => ArchiveVideoPart.fromJson(e.cast<String, dynamic>()))
          .toList(),
      typeList: typeListRaw
          .whereType<Map>()
          .map((e) => ArchivePartitionNode.fromJson(e.cast<String, dynamic>()))
          .toList(),
    );
  }
}

/// 视频详情页“详细数据”聚合分析模型（观众与 UP 主通用）
class VideoDetailedAnalytics {
  final int aid;
  final String bvid;
  final String title;
  final String coverUrl;
  final String authorName;
  final String authorAvatar;
  final int? tid;
  final String? tname;
  final int view;
  final int danmaku;
  final int reply;
  final int favorite;
  final int coin;
  final int share;
  final int like;
  final int nowRank;
  final int hisRank;
  final int durationSec;
  final int partCount;
  final int pubDate;
  final int copyright;

  const VideoDetailedAnalytics({
    required this.aid,
    required this.bvid,
    required this.title,
    this.coverUrl = '',
    this.authorName = '',
    this.authorAvatar = '',
    this.tid,
    this.tname,
    required this.view,
    required this.danmaku,
    required this.reply,
    required this.favorite,
    required this.coin,
    required this.share,
    required this.like,
    required this.nowRank,
    required this.hisRank,
    required this.durationSec,
    required this.partCount,
    required this.pubDate,
    required this.copyright,
  });

  factory VideoDetailedAnalytics.fromVideoDetail(VideoDetailData data) {
    final stat = data.stat;
    final tid = data.resolvedTid;
    final tname = PartitionCatalog.resolveDisplayName(
      tid: data.tid,
      tidV2: data.tidV2,
      tname: data.tname,
      tnameV2: data.tnameV2,
    );
    return VideoDetailedAnalytics(
      aid: data.aid ?? 0,
      bvid: data.bvid ?? '',
      title: data.title ?? '',
      coverUrl: _fixCoverUrl(data.pic),
      authorName: data.owner?.name ?? '',
      authorAvatar: _fixCoverUrl(data.owner?.face),
      tid: tid,
      tname: tname,
      view: stat?.view ?? 0,
      danmaku: stat?.danmaku ?? 0,
      reply: stat?.reply ?? 0,
      favorite: stat?.favorite ?? 0,
      coin: (stat?.coin ?? 0).toInt(),
      share: stat?.share ?? 0,
      like: stat?.like ?? 0,
      nowRank: stat?.nowRank ?? 0,
      hisRank: stat?.hisRank ?? 0,
      durationSec: data.duration ?? 0,
      partCount: data.pages?.length ?? 1,
      pubDate: data.pubdate ?? 0,
      copyright: data.copyright ?? 1,
    );
  }

  double get likeRate => view > 0 ? like / view * 100 : 0;
  double get coinRate => view > 0 ? coin / view * 100 : 0;
  double get favRate => view > 0 ? favorite / view * 100 : 0;
  double get shareRate => view > 0 ? share / view * 100 : 0;
  double get replyRate => view > 0 ? reply / view * 100 : 0;
  double get engagementRate =>
      view > 0 ? (like + coin + favorite + share + reply) / view * 100 : 0;
  double get danmakuPerMinute =>
      durationSec > 0 ? danmaku / (durationSec / 60.0) : 0;
  double get coinToLikeRatio => like > 0 ? coin / like * 100 : 0;

  String formattedCount(int count) => NumUtils.numFormat(count);
}
