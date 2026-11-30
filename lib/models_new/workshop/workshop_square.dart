import 'package:PiliPlus/models_new/space/space_shop/below_label.dart';
import 'package:PiliPlus/models_new/space/space_shop/net_price.dart';

String? normalizeWorkshopUrl(String? raw) {
  if (raw == null || raw.isEmpty) return null;
  if (raw.startsWith('//')) return 'https:$raw';
  return raw;
}

class WorkshopTabItem {
  final String? tabId;
  final String? title;
  final String? url;
  final String? source;
  final String? subSource;

  const WorkshopTabItem({
    this.tabId,
    this.title,
    this.url,
    this.source,
    this.subSource,
  });

  /// Official tab mapping backed by live `/community-hub/tab3_home/index`
  /// integer `source` codes (`903`=draw/workshop, `902`=diy, `901`=hyg, `900`=recommend).
  static const List<WorkshopTabItem> defaults = [
    WorkshopTabItem(
      tabId: 'draw',
      title: '绘画工房',
      url: 'bilibili://mall/tab3/draw',
      source: '903',
    ),
    WorkshopTabItem(
      tabId: 'diy',
      title: '数码装机',
      url: 'bilibili://mall/tab3/diy',
      source: '902',
    ),
    WorkshopTabItem(
      tabId: 'hyg',
      title: '会员购',
      url: 'bilibili://mall/tab3/hyg',
      source: '901',
    ),
    WorkshopTabItem(
      tabId: 'recommend',
      title: '逛一逛',
      url: 'bilibili://mall/tab3/recommend',
      source: '900',
    ),
  ];

  String get effectiveSource => source ?? url ?? '903';

  int? get parsedSourceInt {
    final s = source?.trim();
    if (s != null) {
      final parsed = int.tryParse(s);
      if (parsed != null) return parsed;
    }
    return sourceIntFromUrl(url ?? source);
  }

  int? get parsedSubSourceInt {
    final s = subSource?.trim();
    return s == null || s.isEmpty ? null : int.tryParse(s);
  }

  static int? sourceIntFromUrl(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    if (raw.contains('/tab3/draw') || raw == 'draw') return 903;
    if (raw.contains('/tab3/diy') || raw == 'diy') return 902;
    if (raw.contains('/tab3/hyg') || raw == 'hyg') return 901;
    if (raw.contains('/tab3/recommend') || raw == 'recommend') return 900;
    return int.tryParse(raw);
  }

  factory WorkshopTabItem.fromJson(Map<String, dynamic> json) {
    return WorkshopTabItem(
      tabId: (json['tabId'] ?? json['tabKey'])?.toString(),
      title: json['title']?.toString(),
      url: json['url']?.toString(),
      source: json['source']?.toString(),
      subSource: json['subSource']?.toString(),
    );
  }
}

class WorkshopTabListData {
  int selectedIndex;
  String? requestId;
  List<WorkshopTabItem> navigateTabs;

  WorkshopTabListData({
    this.selectedIndex = 0,
    this.requestId,
    this.navigateTabs = const [],
  });

  factory WorkshopTabListData.fromJson(Map<String, dynamic> json) {
    final tabs = (json['navigateTabs'] as List<dynamic>?)
            ?.whereType<Map<String, dynamic>>()
            .map(WorkshopTabItem.fromJson)
            .where((t) => (t.title ?? '').isNotEmpty && (t.source ?? t.url) != null)
            .toList() ??
        const <WorkshopTabItem>[];
    return WorkshopTabListData(
      selectedIndex: (json['selectedIndex'] as num?)?.toInt() ?? 0,
      requestId: json['requestId']?.toString(),
      navigateTabs: tabs,
    );
  }
}

class WorkshopFeedCover {
  String? url;
  double? width;
  double? height;

  WorkshopFeedCover({this.url, this.width, this.height});

  double get aspectRatio {
    final w = width;
    final h = height;
    if (w != null && h != null && w > 0 && h > 0) {
      return (w / h).clamp(0.55, 1.8);
    }
    return 1.0;
  }

  factory WorkshopFeedCover.fromJson(Map<String, dynamic> json) {
    return WorkshopFeedCover(
      url: normalizeWorkshopUrl((json['url'] ?? json['styleUrl'])?.toString()),
      width: (json['width'] as num?)?.toDouble(),
      height: (json['height'] as num?)?.toDouble(),
    );
  }
}

class WorkshopFeedUserInfo {
  String? mid;
  String? uname;
  String? avatar;
  String? spaceUrl;
  bool followed;

  WorkshopFeedUserInfo({
    this.mid,
    this.uname,
    this.avatar,
    this.spaceUrl,
    this.followed = false,
  });

  int? get parsedMid => mid == null ? null : int.tryParse(mid!);

  factory WorkshopFeedUserInfo.fromJson(Map<String, dynamic> json) {
    return WorkshopFeedUserInfo(
      mid: json['mid']?.toString(),
      uname: json['uname']?.toString(),
      avatar: normalizeWorkshopUrl(json['avatar']?.toString()),
      spaceUrl: normalizeWorkshopUrl(json['spaceUrl']?.toString()),
      followed: json['followed'] as bool? ?? false,
    );
  }
}

class WorkshopPaintingUpInfo {
  String? icon;
  String? statusImg;
  String? text;
  String? url;

  WorkshopPaintingUpInfo({this.icon, this.statusImg, this.text, this.url});

  factory WorkshopPaintingUpInfo.fromJson(Map<String, dynamic> json) {
    return WorkshopPaintingUpInfo(
      icon: normalizeWorkshopUrl(json['icon']?.toString()),
      statusImg: normalizeWorkshopUrl(json['statusImg']?.toString()),
      text: json['text']?.toString(),
      url: normalizeWorkshopUrl(json['url']?.toString()),
    );
  }
}

class WorkshopDemandDetailInfo {
  final String? icon;
  final String? text;

  const WorkshopDemandDetailInfo({this.icon, this.text});

  factory WorkshopDemandDetailInfo.fromJson(Map<String, dynamic> json) {
    return WorkshopDemandDetailInfo(
      icon: normalizeWorkshopUrl(json['icon']?.toString()),
      text: json['text']?.toString(),
    );
  }
}

class WorkshopDemandItem {
  final int? projectId;
  final int? mid;
  final String? nick;
  final String? suffix;
  final String? face;
  final String? applyCountText;
  final String? jumpUrl;
  final List<WorkshopDemandDetailInfo> detailInfos;

  const WorkshopDemandItem({
    this.projectId,
    this.mid,
    this.nick,
    this.suffix,
    this.face,
    this.applyCountText,
    this.jumpUrl,
    this.detailInfos = const [],
  });

  factory WorkshopDemandItem.fromJson(Map<String, dynamic> json) {
    return WorkshopDemandItem(
      projectId: (json['projectId'] as num?)?.toInt(),
      mid: (json['mid'] as num?)?.toInt(),
      nick: json['nick']?.toString(),
      suffix: json['suffix']?.toString(),
      face: normalizeWorkshopUrl(json['face']?.toString()),
      applyCountText: json['applyCountText']?.toString(),
      jumpUrl: normalizeWorkshopUrl(json['jumpUrl']?.toString()),
      detailInfos: (json['demandDetailInfos'] as List<dynamic>?)
              ?.whereType<Map<String, dynamic>>()
              .map(WorkshopDemandDetailInfo.fromJson)
              .where((e) => (e.text ?? '').isNotEmpty)
              .toList() ??
          const <WorkshopDemandDetailInfo>[],
    );
  }
}

class WorkshopOperationItem {
  final String? operationId;
  final int? source;
  final int? subSource;
  final int? cardType;
  final String? title;
  final String? linkUrl;
  final String? img;
  final String? rankImg;
  final String? titleImg;
  final List<String> danmus;
  final List<WorkshopDemandItem> demandInfos;

  const WorkshopOperationItem({
    this.operationId,
    this.source,
    this.subSource,
    this.cardType,
    this.title,
    this.linkUrl,
    this.img,
    this.rankImg,
    this.titleImg,
    this.danmus = const [],
    this.demandInfos = const [],
  });

  String get displayTitle {
    if (title != null && title!.isNotEmpty) return title!;
    return switch (subSource) {
      90302 => '每周画廊热门榜单',
      90303 => 'B站绘画约稿集市',
      90208 => '装机需求广场',
      90202 => '数码问答社区',
      _ => '工坊精选入口',
    };
  }

  String get displaySubtitle {
    if (danmus.isNotEmpty) return danmus.join(' · ');
    return switch (subSource) {
      90302 => '查看画师人气榜单与热门画作',
      90303 => '逛画师橱窗、头像/立绘/周边定制接单',
      90208 => '发起或响应定制装机需求',
      _ => '点击直达官方工坊专题页',
    };
  }

  String? get displayImage => img ?? rankImg ?? titleImg;

  bool get hasRenderableContent =>
      (linkUrl?.isNotEmpty ?? false) ||
      (displayImage?.isNotEmpty ?? false) ||
      demandInfos.isNotEmpty ||
      (title?.isNotEmpty ?? false);

  factory WorkshopOperationItem.fromJson(Map<String, dynamic> json) {
    final rawDanmus = (json['danmus'] as List<dynamic>?)
            ?.whereType<Map<String, dynamic>>()
            .map((e) => e['text']?.toString() ?? '')
            .where((t) => t.isNotEmpty)
            .toList() ??
        const <String>[];
    final rawDemands = (json['demandInfos'] as List<dynamic>?)
            ?.whereType<Map<String, dynamic>>()
            .map(WorkshopDemandItem.fromJson)
            .toList() ??
        const <WorkshopDemandItem>[];
    return WorkshopOperationItem(
      operationId: json['operationId']?.toString(),
      source: (json['source'] as num?)?.toInt(),
      subSource: (json['subSource'] as num?)?.toInt(),
      cardType: (json['cardType'] as num?)?.toInt(),
      title: json['title']?.toString(),
      linkUrl: normalizeWorkshopUrl(json['linkUrl']?.toString()),
      img: normalizeWorkshopUrl(json['img']?.toString()),
      rankImg: normalizeWorkshopUrl(json['rankImg']?.toString()),
      titleImg: normalizeWorkshopUrl(json['titleImg']?.toString()),
      danmus: rawDanmus,
      demandInfos: rawDemands,
    );
  }
}

class WorkshopFeedCard {
  int? cardType;
  String? title;
  WorkshopFeedCover? cover;
  String? cardUrl;
  String? contentId;
  String? contentType;
  String? contentSubType;
  NetPrice? netPrice;
  List<BelowLabel> belowLabels;
  List<BelowLabel> topLeftLabels;
  WorkshopPaintingUpInfo? gfUpInfoVO;
  WorkshopFeedUserInfo? userInfo;
  String? publishTimeDesc;
  String? salesDesc;
  String? upmid;

  WorkshopFeedCard({
    this.cardType,
    this.title,
    this.cover,
    this.cardUrl,
    this.contentId,
    this.contentType,
    this.contentSubType,
    this.netPrice,
    this.belowLabels = const [],
    this.topLeftLabels = const [],
    this.gfUpInfoVO,
    this.userInfo,
    this.publishTimeDesc,
    this.salesDesc,
    this.upmid,
  });

  int? get resolvedMid =>
      userInfo?.parsedMid ?? (upmid == null ? null : int.tryParse(upmid!));

  factory WorkshopFeedCard.fromJson(Map<String, dynamic> json) {
    List<BelowLabel> parseLabels(dynamic raw) =>
        (raw as List<dynamic>?)
            ?.whereType<Map<String, dynamic>>()
            .map(BelowLabel.fromJson)
            .where((e) => (e.title ?? '').isNotEmpty)
            .toList() ??
        const <BelowLabel>[];

    return WorkshopFeedCard(
      cardType: (json['cardType'] as num?)?.toInt(),
      title: json['title']?.toString(),
      cover: json['cover'] is Map<String, dynamic>
          ? WorkshopFeedCover.fromJson(json['cover'] as Map<String, dynamic>)
          : null,
      cardUrl: normalizeWorkshopUrl(json['cardUrl']?.toString()),
      contentId: json['contentId']?.toString(),
      contentType: json['contentType']?.toString(),
      contentSubType: json['contentSubType']?.toString(),
      netPrice: json['netPrice'] is Map<String, dynamic>
          ? NetPrice.fromJson(json['netPrice'] as Map<String, dynamic>)
          : null,
      belowLabels: parseLabels(json['belowLabels']),
      topLeftLabels: parseLabels(json['topLeftLabels']),
      gfUpInfoVO: json['gfUpInfoVO'] is Map<String, dynamic>
          ? WorkshopPaintingUpInfo.fromJson(
              json['gfUpInfoVO'] as Map<String, dynamic>,
            )
          : null,
      userInfo: json['userInfo'] is Map<String, dynamic>
          ? WorkshopFeedUserInfo.fromJson(
              json['userInfo'] as Map<String, dynamic>,
            )
          : null,
      publishTimeDesc: json['publishTimeDesc']?.toString(),
      salesDesc: json['salesDesc']?.toString(),
      upmid: json['upmid']?.toString(),
    );
  }
}

class WorkshopSquarePageData {
  List<WorkshopTabItem> navigates;
  List<WorkshopOperationItem> operations;
  List<WorkshopFeedCard> cards;
  String? requestId;

  WorkshopSquarePageData({
    this.navigates = const [],
    this.operations = const [],
    this.cards = const [],
    this.requestId,
  });

  factory WorkshopSquarePageData.fromJson(Map<String, dynamic> json) {
    return WorkshopSquarePageData(
      navigates: (json['navigates'] as List<dynamic>?)
              ?.whereType<Map<String, dynamic>>()
              .map(WorkshopTabItem.fromJson)
              .where((e) => (e.title ?? '').isNotEmpty)
              .toList() ??
          const <WorkshopTabItem>[],
      operations: (json['operations'] as List<dynamic>?)
              ?.whereType<Map<String, dynamic>>()
              .map(WorkshopOperationItem.fromJson)
              .where((e) => e.hasRenderableContent)
              .toList() ??
          const <WorkshopOperationItem>[],
      cards: (json['cards'] as List<dynamic>?)
              ?.whereType<Map<String, dynamic>>()
              .map(WorkshopFeedCard.fromJson)
              .where((e) => (e.title ?? '').isNotEmpty || e.cover?.url != null)
              .toList() ??
          const <WorkshopFeedCard>[],
      requestId: json['requestId']?.toString(),
    );
  }
}
