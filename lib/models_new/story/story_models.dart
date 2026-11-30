import 'package:PiliPlus/models/home/rcmd/result.dart';
import 'package:PiliPlus/utils/partition_catalog.dart';

int _asInt(dynamic v, [int fallback = 0]) {
  return switch (v) {
    final int i => i,
    final num n => n.toInt(),
    final String s => int.tryParse(s) ?? fallback,
    _ => fallback,
  };
}

String _fixImg(String? raw) {
  if (raw == null || raw.isEmpty) return '';
  if (raw.startsWith('//')) return 'https:$raw';
  if (raw.startsWith('http://')) return 'https://${raw.substring(7)}';
  return raw;
}

/// 竖屏短视频模式单条数据（对应 APK `com.bilibili.video.story.StoryDetail`）
class StoryItem {
  final int aid;
  final int cid;
  final String bvid;
  final String title;
  final String desc;
  final String cover;
  final String ffCover;
  final int duration;
  final int pubdate;
  final String gotoType;
  final String trackId;
  final String uri;
  final String shortLink;
  final String? tname;
  final int? tid;
  final String? rcmdReason;
  final int copyright;

  // Owner
  final int ownerMid;
  final String ownerName;
  final String ownerFace;
  bool isFollowed;

  // Stat & ReqUser
  int like;
  final int danmaku;
  final int reply;
  int favorite;
  int coin;
  final int share;
  final int view;
  bool isLiked;
  bool isCoined;
  int coinNum;
  bool isFav;

  // Dimension
  final int width;
  final int height;

  StoryItem({
    required this.aid,
    required this.cid,
    required this.bvid,
    required this.title,
    this.desc = '',
    this.cover = '',
    this.ffCover = '',
    this.duration = 0,
    this.pubdate = 0,
    this.gotoType = 'av',
    this.trackId = '',
    this.uri = '',
    this.shortLink = '',
    this.tname,
    this.tid,
    this.rcmdReason,
    this.copyright = 1,
    required this.ownerMid,
    required this.ownerName,
    this.ownerFace = '',
    this.isFollowed = false,
    this.like = 0,
    this.danmaku = 0,
    this.reply = 0,
    this.favorite = 0,
    this.coin = 0,
    this.share = 0,
    this.view = 0,
    this.isLiked = false,
    this.isCoined = false,
    this.coinNum = 0,
    this.isFav = false,
    this.width = 0,
    this.height = 0,
  });

  String get displayCover => ffCover.isNotEmpty ? ffCover : cover;

  bool get hasCopyright => copyright != 2;

  bool get isPlayableVideo =>
      aid > 0 &&
      (gotoType == 'av' ||
          gotoType == 'vertical_av' ||
          gotoType.isEmpty ||
          bvid.isNotEmpty);

  StoryItem copyWith({
    int? cid,
    String? bvid,
    String? title,
    String? desc,
    String? cover,
    String? ffCover,
    int? duration,
    int? pubdate,
    String? tname,
    int? tid,
    int? copyright,
    int? ownerMid,
    String? ownerName,
    String? ownerFace,
    bool? isFollowed,
    int? like,
    int? danmaku,
    int? reply,
    int? favorite,
    int? coin,
    int? share,
    int? view,
    bool? isLiked,
    bool? isCoined,
    int? coinNum,
    bool? isFav,
    int? width,
    int? height,
  }) => StoryItem(
    aid: aid,
    cid: cid ?? this.cid,
    bvid: bvid ?? this.bvid,
    title: title ?? this.title,
    desc: desc ?? this.desc,
    cover: cover ?? this.cover,
    ffCover: ffCover ?? this.ffCover,
    duration: duration ?? this.duration,
    pubdate: pubdate ?? this.pubdate,
    gotoType: gotoType,
    trackId: trackId,
    uri: uri,
    shortLink: shortLink,
    tname: tname ?? this.tname,
    tid: tid ?? this.tid,
    rcmdReason: rcmdReason,
    copyright: copyright ?? this.copyright,
    ownerMid: ownerMid ?? this.ownerMid,
    ownerName: ownerName ?? this.ownerName,
    ownerFace: ownerFace ?? this.ownerFace,
    isFollowed: isFollowed ?? this.isFollowed,
    like: like ?? this.like,
    danmaku: danmaku ?? this.danmaku,
    reply: reply ?? this.reply,
    favorite: favorite ?? this.favorite,
    coin: coin ?? this.coin,
    share: share ?? this.share,
    view: view ?? this.view,
    isLiked: isLiked ?? this.isLiked,
    isCoined: isCoined ?? this.isCoined,
    coinNum: coinNum ?? this.coinNum,
    isFav: isFav ?? this.isFav,
    width: width ?? this.width,
    height: height ?? this.height,
  );

  factory StoryItem.fromJson(Map<String, dynamic> json) {
    final playerArgs =
        (json['player_args'] as Map?)?.cast<String, dynamic>() ?? const {};
    final owner = (json['owner'] as Map?)?.cast<String, dynamic>() ?? const {};
    final relation =
        (owner['relation'] as Map?)?.cast<String, dynamic>() ?? const {};
    final stat = (json['stat'] as Map?)?.cast<String, dynamic>() ?? const {};
    final reqUser =
        (json['req_user'] as Map?)?.cast<String, dynamic>() ?? const {};
    final dimension =
        (json['dimension'] as Map?)?.cast<String, dynamic>() ?? const {};

    final aid =
        _asInt(playerArgs['aid'], _asInt(json['param'], _asInt(stat['aid'])));
    final cid = _asInt(playerArgs['cid']);
    final tid = json['tid'] != null
        ? _asInt(json['tid'])
        : (playerArgs['rid'] != null ? _asInt(playerArgs['rid']) : null);
    final tidV2 = json['tid_v2'] != null ? _asInt(json['tid_v2']) : null;
    final rawTname =
        json['tname']?.toString() ?? playerArgs['tname']?.toString();
    final tnameV2 = json['tname_v2']?.toString();
    final resolvedTname = PartitionCatalog.resolveDisplayName(
          tid: tid,
          tidV2: tidV2,
          tname: rawTname,
          tnameV2: tnameV2,
        ) ??
        rawTname;

    final reqCoinCount = reqUser['coin'] is bool
        ? ((reqUser['coin'] as bool) ? 1 : 0)
        : _asInt(reqUser['coin']);

    return StoryItem(
      aid: aid,
      cid: cid,
      bvid: json['bvid']?.toString() ?? '',
      title: json['title']?.toString() ?? '',
      desc: json['desc']?.toString() ?? '',
      cover: _fixImg(json['cover']?.toString() ?? json['ff_cover']?.toString()),
      ffCover: _fixImg(json['ff_cover']?.toString()),
      duration: _asInt(json['duration'], _asInt(playerArgs['duration'])),
      pubdate: _asInt(json['pubdate']),
      gotoType: json['goto']?.toString() ?? 'av',
      trackId: json['track_id']?.toString() ?? '',
      uri: json['uri']?.toString() ?? '',
      shortLink: json['short_link']?.toString() ?? '',
      tname: resolvedTname,
      tid: tid ?? tidV2,
      rcmdReason: json['rcmd_reason']?.toString(),
      copyright: _asInt(json['copyright'], 1),
      ownerMid: _asInt(owner['mid']),
      ownerName: owner['name']?.toString() ?? 'UP主',
      ownerFace: _fixImg(owner['face']?.toString()),
      isFollowed:
          relation['is_follow'] == true || _asInt(owner['attention']) == 1,
      like: _asInt(stat['like']),
      danmaku: _asInt(stat['danmaku']),
      reply: _asInt(stat['reply']),
      favorite: _asInt(stat['favorite']),
      coin: _asInt(stat['coin']),
      share: _asInt(stat['share']),
      view: _asInt(stat['view']),
      isLiked: reqUser['like'] == true || _asInt(reqUser['like']) == 1,
      isCoined: reqCoinCount > 0,
      coinNum: reqCoinCount,
      isFav: reqUser['favorite'] == true || _asInt(reqUser['favorite']) == 1,
      width: _asInt(dimension['width']),
      height: _asInt(dimension['height']),
    );
  }

  /// 回退适配器：当官方 Story 接口无更多数据时，平滑使用传统推荐视频流构造 Story 卡片
  factory StoryItem.fromRecVideo(dynamic item) {
    if (item is RcmdVideoItemAppModel) {
      return StoryItem(
        aid: item.aid ?? 0,
        cid: item.cid ?? 0,
        bvid: item.bvid ?? '',
        title: item.title,
        cover: _fixImg(item.cover),
        duration: item.duration,
        pubdate: item.pubdate ?? 0,
        gotoType: item.goto ?? 'av',
        uri: item.uri ?? '',
        tname: item.tname,
        tid: item.tid,
        rcmdReason: item.rcmdReason,
        ownerMid: item.owner.mid ?? 0,
        ownerName: item.owner.name ?? 'UP主',
        isFollowed: item.isFollowed,
        danmaku: item.stat.danmu ?? 0,
        like: item.stat.like ?? 0,
        view: item.stat.view ?? 0,
      );
    }
    return StoryItem(
      aid: item.aid ?? 0,
      cid: item.cid ?? 0,
      bvid: item.bvid ?? '',
      title: item.title ?? '',
      cover: _fixImg(item.cover),
      duration: item.duration ?? 0,
      pubdate: item.pubdate ?? 0,
      tname: item.tname,
      tid: item.tid,
      ownerMid: item.owner?.mid ?? 0,
      ownerName: item.owner?.name ?? 'UP主',
      ownerFace: _fixImg(item.owner?.face),
      danmaku: item.stat?.danmu ?? 0,
      like: item.stat?.like ?? 0,
      view: item.stat?.view ?? 0,
    );
  }
}

class StoryFeedData {
  final List<StoryItem> items;
  final bool hasMore;
  final String offset;

  const StoryFeedData({
    this.items = const [],
    this.hasMore = true,
    this.offset = '',
  });

  factory StoryFeedData.fromJson(Map<String, dynamic> json) {
    final itemsRaw = json['items'] as List<dynamic>? ?? const [];
    final items = itemsRaw
        .whereType<Map>()
        .map((e) => StoryItem.fromJson(e.cast<String, dynamic>()))
        .where((e) => e.isPlayableVideo)
        .toList();
    final page = (json['page'] as Map?)?.cast<String, dynamic>() ?? const {};
    return StoryFeedData(
      items: items,
      hasMore: page['has_more'] as bool? ?? items.isNotEmpty,
      offset: page['offset']?.toString() ?? '',
    );
  }
}
