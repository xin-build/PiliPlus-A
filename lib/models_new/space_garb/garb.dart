class SpaceGarbImage {
  String? id;
  String? smallImage;
  String? largeImage;
  String? url;
  String? jumpUrl;
  String? tag;
  bool isOwn;
  bool isDressed;
  bool isCurrent;

  SpaceGarbImage({
    this.id,
    this.smallImage,
    this.largeImage,
    this.url,
    this.jumpUrl,
    this.tag,
    this.isOwn = false,
    this.isDressed = false,
    this.isCurrent = false,
  });

  String? get displayImage => largeImage ?? smallImage ?? url;

  factory SpaceGarbImage.fromJson(Map<String, dynamic> json) {
    return SpaceGarbImage(
      id: json['id']?.toString(),
      smallImage: json['small_image'] as String?,
      largeImage: json['large_image'] as String?,
      url: json['url'] as String?,
      jumpUrl: json['jump_url'] as String?,
      tag: json['tag'] as String?,
      isOwn: json['is_own'] as bool? ?? false,
      isDressed: json['is_dressed'] as bool? ?? false,
      isCurrent: json['is_current'] as bool? ?? false,
    );
  }
}

class SpaceGarbItem {
  String? garbId;
  String? garbTitle;
  String? fansNumber;
  String? titleBgImage;
  String? titleColor;
  bool isDressed;
  String? buttonTitle;
  String? buttonUri;
  List<SpaceGarbImage> images;

  SpaceGarbItem({
    this.garbId,
    this.garbTitle,
    this.fansNumber,
    this.titleBgImage,
    this.titleColor,
    this.isDressed = false,
    this.buttonTitle,
    this.buttonUri,
    this.images = const [],
  });

  SpaceGarbImage? get primaryImage {
    for (final img in images) {
      if (img.isDressed || img.isCurrent) return img;
    }
    return images.isNotEmpty ? images.first : null;
  }

  factory SpaceGarbItem.fromJson(Map<String, dynamic> json) {
    final btn = json['button'];
    return SpaceGarbItem(
      garbId: json['garb_id']?.toString(),
      garbTitle: json['garb_title'] as String?,
      fansNumber: json['fans_number']?.toString(),
      titleBgImage: json['title_bg_image'] as String?,
      titleColor: json['title_color'] as String?,
      isDressed: json['is_dressed'] as bool? ?? false,
      buttonTitle: btn is Map<String, dynamic> ? btn['title'] as String? : null,
      buttonUri: btn is Map<String, dynamic> ? btn['uri'] as String? : null,
      images: (json['images'] as List<dynamic>?)
              ?.whereType<Map<String, dynamic>>()
              .map(SpaceGarbImage.fromJson)
              .toList() ??
          const <SpaceGarbImage>[],
    );
  }
}

class SpaceGarbListData {
  int totalCount;
  List<SpaceGarbItem> list;

  SpaceGarbListData({
    this.totalCount = 0,
    this.list = const [],
  });

  factory SpaceGarbListData.fromJson(Map<String, dynamic> json) {
    return SpaceGarbListData(
      totalCount: (json['count'] as num?)?.toInt() ?? 0,
      list: (json['list'] as List<dynamic>?)
              ?.whereType<Map<String, dynamic>>()
              .map(SpaceGarbItem.fromJson)
              .toList() ??
          const <SpaceGarbItem>[],
    );
  }
}

class SpaceGarbDetail {
  String? mid;
  String? name;
  String? face;
  String? garbTitle;
  String? fansNumber;
  List<SpaceGarbImage> images;

  SpaceGarbDetail({
    this.mid,
    this.name,
    this.face,
    this.garbTitle,
    this.fansNumber,
    this.images = const [],
  });

  factory SpaceGarbDetail.fromJson(Map<String, dynamic> json) {
    return SpaceGarbDetail(
      mid: json['mid']?.toString(),
      name: json['name'] as String?,
      face: json['face'] as String?,
      garbTitle: json['garb_title'] as String?,
      fansNumber: json['fans_number']?.toString(),
      images: (json['images'] as List<dynamic>?)
              ?.whereType<Map<String, dynamic>>()
              .map(SpaceGarbImage.fromJson)
              .toList() ??
          const <SpaceGarbImage>[],
    );
  }
}
