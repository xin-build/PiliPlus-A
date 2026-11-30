class WorkshopGoodsData {
  bool hasNextPage;
  int total;
  WorkshopSquareBanner? shopSquare;
  List<WorkshopGoodItem>? list;

  WorkshopGoodsData({
    this.hasNextPage = false,
    this.total = 0,
    this.shopSquare,
    this.list,
  });

  factory WorkshopGoodsData.fromJson(Map<String, dynamic> json) {
    return WorkshopGoodsData(
      hasNextPage: json['hasNextPage'] as bool? ?? false,
      total: (json['total'] as num?)?.toInt() ?? 0,
      shopSquare: json['shopSquare'] is Map<String, dynamic>
          ? WorkshopSquareBanner.fromJson(
              json['shopSquare'] as Map<String, dynamic>,
            )
          : null,
      list: (json['list'] as List<dynamic>?)
          ?.whereType<Map<String, dynamic>>()
          .map(WorkshopGoodItem.fromJson)
          .toList(),
    );
  }
}

class WorkshopSquareBanner {
  bool isShow;
  String? jumpUrl;

  WorkshopSquareBanner({
    this.isShow = false,
    this.jumpUrl,
  });

  factory WorkshopSquareBanner.fromJson(Map<String, dynamic> json) {
    return WorkshopSquareBanner(
      isShow: json['isShow'] as bool? ?? false,
      jumpUrl: json['jumpUrl'] as String?,
    );
  }
}

class WorkshopShopInfo {
  String? shopId;
  int? shopMode;
  String? shopUserFace;
  int? shopUserLevel;
  String? shopUserNickName;

  WorkshopShopInfo({
    this.shopId,
    this.shopMode,
    this.shopUserFace,
    this.shopUserLevel,
    this.shopUserNickName,
  });

  factory WorkshopShopInfo.fromJson(Map<String, dynamic> json) {
    return WorkshopShopInfo(
      shopId: json['shopId']?.toString(),
      shopMode: (json['shopMode'] as num?)?.toInt(),
      shopUserFace: json['shopUserFace'] as String?,
      shopUserLevel: (json['shopUserLevel'] as num?)?.toInt(),
      shopUserNickName: json['shopUserNickName'] as String?,
    );
  }
}

class WorkshopGoodItem {
  int? itemsId;
  String? name;
  List<String> imgList;
  String? price;
  String? priceStr;
  String? priceSymbol;
  int? status;
  int? subStatus;
  bool isShow;
  String? itemsDetailJumpUrl;
  String? shareJumpUrl;
  String? shareSubTitle;
  String? shopHomePageJumpUrl;
  List<String> cateTagList;
  WorkshopShopInfo? shopInfo;

  WorkshopGoodItem({
    this.itemsId,
    this.name,
    this.imgList = const [],
    this.price,
    this.priceStr,
    this.priceSymbol,
    this.status,
    this.subStatus,
    this.isShow = true,
    this.itemsDetailJumpUrl,
    this.shareJumpUrl,
    this.shareSubTitle,
    this.shopHomePageJumpUrl,
    this.cateTagList = const [],
    this.shopInfo,
  });

  String? get primaryCover => imgList.isNotEmpty ? imgList.first : null;

  String get displayPrice {
    final symbol = priceSymbol ?? '¥';
    final value = priceStr ?? price;
    if (value == null || value.isEmpty) return '';
    return value.startsWith(symbol) ? value : '$symbol$value';
  }

  factory WorkshopGoodItem.fromJson(Map<String, dynamic> json) {
    final itemsTag = json['itemsTag'];
    final tags = itemsTag is Map<String, dynamic>
        ? (itemsTag['cateTagList'] as List<dynamic>?)
                  ?.map((e) => e.toString())
                  .where((e) => e.isNotEmpty)
                  .toList() ??
              const <String>[]
        : const <String>[];
    return WorkshopGoodItem(
      itemsId: (json['itemsId'] as num?)?.toInt(),
      name: json['name'] as String?,
      imgList: (json['imgList'] as List<dynamic>?)
              ?.map((e) => e.toString())
              .where((e) => e.isNotEmpty)
              .toList() ??
          const <String>[],
      price: json['price']?.toString(),
      priceStr: json['priceStr']?.toString(),
      priceSymbol: json['priceSymbol'] as String?,
      status: (json['status'] as num?)?.toInt(),
      subStatus: (json['subStatus'] as num?)?.toInt(),
      isShow: json['isShow'] as bool? ?? true,
      itemsDetailJumpUrl: json['itemsDetailJumpUrl'] as String?,
      shareJumpUrl: json['shareJumpUrl'] as String?,
      shareSubTitle: json['shareSubTitle'] as String?,
      shopHomePageJumpUrl: json['shopHomePageJumpUrl'] as String?,
      cateTagList: tags,
      shopInfo: json['shopInfo'] is Map<String, dynamic>
          ? WorkshopShopInfo.fromJson(json['shopInfo'] as Map<String, dynamic>)
          : null,
    );
  }
}
