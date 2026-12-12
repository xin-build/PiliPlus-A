import 'dart:convert' show jsonDecode;
import 'dart:math' as math;

class MallGoodsItem {
  final int itemsId;
  final String name;
  final String coverUrl;
  final String priceDesc;
  final double priceYuan;
  final String pricePrefix;
  final List<String> tags;
  final String shopName;
  final int shopId;
  final int wantCount;
  final bool isWished;
  final String jumpUrl;
  final String subType;
  final String brief;
  final int itemsType;
  final int saleType;

  const MallGoodsItem({
    required this.itemsId,
    required this.name,
    this.coverUrl = '',
    this.priceDesc = '',
    this.priceYuan = 0,
    this.pricePrefix = '¥',
    this.tags = const [],
    this.shopName = '',
    this.shopId = 0,
    this.wantCount = 0,
    this.isWished = false,
    this.jumpUrl = '',
    this.subType = '',
    this.brief = '',
    this.itemsType = 0,
    this.saleType = 0,
  });

  String get effectiveUrl {
    if (jumpUrl.isNotEmpty) {
      if (jumpUrl.startsWith('//')) return 'https:$jumpUrl';
      if (jumpUrl.startsWith('http')) return jumpUrl;
    }
    return 'https://mall.bilibili.com/neul-next/detailuniversal/detail.html?page=detailuniversal_detail&itemsId=$itemsId';
  }

  MallGoodsItem copyWith({
    bool? isWished,
    int? wantCount,
    String? shopName,
    int? shopId,
    String? priceDesc,
    double? priceYuan,
  }) => MallGoodsItem(
    itemsId: itemsId,
    name: name,
    coverUrl: coverUrl,
    priceDesc: priceDesc ?? this.priceDesc,
    priceYuan: priceYuan ?? this.priceYuan,
    pricePrefix: pricePrefix,
    tags: tags,
    shopName: shopName ?? this.shopName,
    shopId: shopId ?? this.shopId,
    wantCount: wantCount ?? this.wantCount,
    isWished: isWished ?? this.isWished,
    jumpUrl: jumpUrl,
    subType: subType,
    brief: brief,
    itemsType: itemsType,
    saleType: saleType,
  );

  static String _fixImg(dynamic raw) {
    final s = raw?.toString().trim() ?? '';
    if (s.isEmpty) return '';
    if (s.startsWith('//')) return 'https:$s';
    if (s.startsWith('http://')) return 'https://${s.substring(7)}';
    return s;
  }

  static int parseInt(dynamic v, [int fallback = 0]) => _asInt(v, fallback);

  static int _asInt(dynamic v, [int fallback = 0]) => switch (v) {
    final int i => i,
    final num n => n.toInt(),
    final String s => int.tryParse(s) ?? fallback,
    _ => fallback,
  };

  static double _asDouble(dynamic v, [double fallback = 0]) => switch (v) {
    final num n => n.toDouble(),
    final String s =>
      double.tryParse(s.replaceAll(RegExp(r'[¥￥,\s]'), '')) ?? fallback,
    _ => fallback,
  };

  static bool _isValidMoneyText(String text) {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return false;
    if (trimmed.endsWith(':') || trimmed.endsWith('：')) {
      return false;
    }
    final strippedCount = trimmed
        .replaceAll(RegExp(r'(?:共\s*)?\d+\s*件(?:商品|宝贝)?'), '')
        .trim();
    if (strippedCount.isEmpty) return false;
    return RegExp(r'\d').hasMatch(strippedCount);
  }

  static double _parseFlexibleMoneyYuan(
    Iterable<dynamic> candidates, {
    List<Map<String, dynamic>> rowItems = const [],
  }) {
    for (final raw in candidates) {
      if (raw == null) continue;
      final str = raw is String ? raw.trim() : null;
      if (str != null && str.isEmpty) continue;
      final val = _asDouble(raw, -1);
      if (val <= 0) continue;
      final isDecimal =
          raw is double || (str != null && str.contains('.'));
      return isDecimal ? val : val / 100.0;
    }
    if (rowItems.isNotEmpty) {
      double sumYuan = 0;
      for (final row in rowItems) {
        final count = _asInt(row['count'] ?? row['skuNum'] ?? row['num'], 1);
        final rawRowMoney =
            row['pay_money'] ??
            row['payMoney'] ??
            row['real_pay'] ??
            row['realPay'] ??
            row['show_money'] ??
            row['showMoney'] ??
            row['total_money'] ??
            row['totalMoney'] ??
            row['price'] ??
            row['sku_price'] ??
            row['skuPrice'];
        if (rawRowMoney == null) continue;
        final rowStr = rawRowMoney is String ? rawRowMoney.trim() : null;
        final rowVal = _asDouble(rawRowMoney, -1);
        if (rowVal <= 0) continue;
        final isDec =
            rawRowMoney is double || (rowStr != null && rowStr.contains('.'));
        final unitYuan = isDec ? rowVal : rowVal / 100.0;
        final isAlreadyTotal =
            row.containsKey('pay_money') ||
            row.containsKey('payMoney') ||
            row.containsKey('total_money') ||
            row.containsKey('totalMoney');
        sumYuan += isAlreadyTotal ? unitYuan : unitYuan * math.max(1, count);
      }
      if (sumYuan > 0) return sumYuan;
    }
    return 0;
  }

  static String _resolveOrderMoneyDesc({
    required Iterable<dynamic> textCandidates,
    required Iterable<dynamic> numericCandidates,
    List<Map<String, dynamic>> rowItems = const [],
  }) {
    final yuan = _parseFlexibleMoneyYuan(
      numericCandidates,
      rowItems: rowItems,
    );
    for (final raw in textCandidates) {
      final text = raw?.toString().trim() ?? '';
      if (_isValidMoneyText(text)) {
        // 若文本类似 "1件商品 合计: 58.00" 或 "58.00" 但缺少货币符号，保留原文并在纯数字时补 ¥
        if (RegExp(r'^\d+(\.\d+)?$').hasMatch(text)) {
          return '¥$text';
        }
        return text;
      }
    }
    if (yuan > 0) {
      return '¥${yuan.toStringAsFixed(2)}';
    }
    return '';
  }

  static String formatYuan(double v) {
    if (v <= 0) return '';
    if ((v - v.roundToDouble()).abs() < 0.005) {
      return v.round().toString();
    }
    return v.toStringAsFixed(2);
  }

  static dynamic _firstElement(dynamic raw) {
    if (raw is List && raw.isNotEmpty) return raw.first;
    return raw;
  }

  factory MallGoodsItem.fromJson(Map<String, dynamic> json) {
    final id = _asInt(json['itemsId'] ?? json['id'] ?? json['itemId']);
    final netPrice = (json['netPrice'] as Map?)?.cast<String, dynamic>();
    final priceInfo = (json['priceInfo'] as Map?)?.cast<String, dynamic>();

    // 图片：优先 home/index/v2 的 imageUrls，再兜底 itemsImg / img(List/String) / cover / pic
    final rawImages = json['imageUrls'] ?? json['img'];
    final firstImg = _firstElement(rawImages);
    final cover = _fixImg(
      firstImg ??
          json['itemsImg'] ??
          json['cover'] ??
          json['pic'] ??
          json['itemsThumbImg'] ??
          json['skuImg'],
    );

    // 价格解析：
    // 1) home/index/v2 & home/feed/list: `price: [6.08]`, `priceDesc: ["6.08"]` (已是元!)
    // 2) noah/search/category/v2 & sku/info: `price: "848"` / `amount: "898.00"` (已是元!)
    // 3) 收藏/旧接口: `price: 12900` (整数分且无 priceDesc/imageUrls 列表时按分转元)
    final rawPriceDesc = _firstElement(
      json['priceDesc'] ??
          json['showPrice'] ??
          json['amount'] ??
          netPrice?['netPrice'] ??
          priceInfo?['price'],
    );
    final rawPrice = json['price'];
    final isV2FeedListPrice = rawPrice is List || json['imageUrls'] is List;

    String priceStr = rawPriceDesc?.toString().trim() ?? '';
    double yuan = _asDouble(priceStr);

    if (yuan <= 0) {
      final pElem = _firstElement(rawPrice);
      if (pElem is double) {
        yuan = pElem;
      } else if (pElem is int) {
        yuan = (!isV2FeedListPrice && pElem >= 100 && json['amount'] == null)
            ? pElem / 100.0
            : pElem.toDouble();
      } else if (pElem is String) {
        yuan = _asDouble(pElem);
      }
      if (priceStr.isEmpty && yuan > 0) {
        priceStr = formatYuan(yuan);
      }
    } else if (priceStr.isEmpty) {
      priceStr = formatYuan(yuan);
    }

    // 标签聚合（tags / promoTags / tagName / feedTag.frontTag / feedTag.underTag）
    final tags = <String>[];
    void addTag(String? t) {
      final s = t?.trim() ?? '';
      if (s.isNotEmpty && s != '商品' && !tags.contains(s)) {
        tags.add(s);
      }
    }

    for (final key in ['tags', 'promoTags', 'itemTags']) {
      final raw = json[key];
      if (raw is List) {
        for (final e in raw) {
          if (e is String) {
            addTag(e);
          } else if (e is Map) {
            addTag((e['title'] ?? e['name'] ?? e['labelName'])?.toString());
          }
        }
      }
    }
    final feedTag = (json['feedTag'] as Map?)?.cast<String, dynamic>();
    for (final subKey in ['frontTag', 'underTag']) {
      final list = feedTag?[subKey];
      if (list is List) {
        for (final e in list) {
          if (e is Map) {
            addTag((e['title'] ?? e['name'])?.toString());
          }
        }
      }
    }
    if (json['bottomRightCornerDesc'] != null) {
      addTag(json['bottomRightCornerDesc']?.toString());
    }

    final shopVo =
        (json['shopVO'] as Map?)?.cast<String, dynamic>() ??
        (json['shopInfoVO'] as Map?)?.cast<String, dynamic>();
    final shopName =
        (shopVo?['name'] ??
                shopVo?['shopName'] ??
                json['shopName'] ??
                json['merchantName'] ??
                '')
            .toString()
            .trim();
    final shopId = _asInt(
      shopVo?['shopId'] ?? json['shopId'] ?? json['merchantId'],
    );

    final rawJump = _firstElement(json['jumpUrls']);
    final jump =
        (json['jumpUrl'] ??
                rawJump ??
                json['jumpUrlH5'] ??
                json['itemsUrl'] ??
                '')
            .toString()
            .trim();

    return MallGoodsItem(
      itemsId: id,
      name: (json['itemsName'] ?? json['name'] ?? json['title'] ?? '会员购商品')
          .toString()
          .trim(),
      coverUrl: cover,
      priceDesc: priceStr,
      priceYuan: yuan,
      pricePrefix: (json['priceSymbol'] ?? netPrice?['priceSymbol'] ?? '¥')
          .toString(),
      tags: tags,
      shopName: shopName,
      shopId: shopId,
      wantCount: _asInt(json['wantCount'] ?? json['likeNum'] ?? json['like']),
      isWished: _asInt(json['likeStatus'] ?? json['hasWished']) == 1 ||
          json['likeStatus'] == true,
      jumpUrl: jump,
      subType: (json['saleTypeDesc'] ??
              json['subTypeName'] ??
              json['pricePrefix'] ??
              json['tagName'] ??
              '')
          .toString()
          .trim(),
      brief: (json['brief'] ?? '').toString().trim(),
      itemsType: _asInt(json['itemsType']),
      saleType: _asInt(json['saleType']),
    );
  }
}

class MallCategorySubItem {
  final String id;
  final String name;
  final String iconUrl;

  const MallCategorySubItem({
    required this.id,
    required this.name,
    this.iconUrl = '',
  });
}

class MallCategoryItem {
  final int id;
  final String name;
  final String iconUrl;
  final String type;
  final String jumpUrl;
  final String categoryParam;
  final List<MallCategorySubItem> children;

  const MallCategoryItem({
    required this.id,
    required this.name,
    this.iconUrl = '',
    this.type = '',
    this.jumpUrl = '',
    this.categoryParam = '',
    this.children = const [],
  });

  static String _extractCategoryParam(String jumpUrl, String fallback) {
    if (jumpUrl.isNotEmpty) {
      final uri = Uri.tryParse(jumpUrl);
      final c = uri?.queryParameters['category'];
      if (c != null && c.isNotEmpty) return c;
    }
    return fallback;
  }

  factory MallCategoryItem.fromJson(Map<String, dynamic> json) {
    final jump = (json['jumpUrl'] ?? json['jumpUrlH5'] ?? '').toString().trim();
    final rawChildren = (json['categoryLogicVOList'] as List?) ?? const [];
    final subs = <MallCategorySubItem>[];
    for (final c in rawChildren) {
      if (c is Map) {
        final m = c.cast<String, dynamic>();
        final cid = (m['id'] ?? '').toString();
        final cname = (m['name'] ?? m['title'] ?? '').toString().trim();
        if (cname.isNotEmpty) {
          subs.add(
            MallCategorySubItem(
              id: cid,
              name: cname,
              iconUrl: MallGoodsItem._fixImg(m['img']),
            ),
          );
        }
      }
    }
    final rawId = json['id'] ?? json['categoryId'];
    final id = MallGoodsItem._asInt(rawId);
    final name = (json['name'] ??
            json['typeName'] ??
            json['categoryName'] ??
            json['title'] ??
            '分类')
        .toString()
        .trim();
    final rawCatParam = (json['categoryParam'] ??
            ((rawId != null && rawId.toString().contains('_'))
                ? rawId.toString()
                : null) ??
            (subs.isNotEmpty ? subs.first.id : ''))
        .toString();
    return MallCategoryItem(
      id: id,
      name: name.isEmpty ? '分类' : name,
      iconUrl: MallGoodsItem._fixImg(
        json['icon'] ?? json['img'] ?? json['imageUrl'],
      ),
      type: (json['type'] ?? json['tabId'] ?? '').toString(),
      jumpUrl: jump,
      categoryParam: _extractCategoryParam(jump, rawCatParam),
      children: subs,
    );
  }

  static const List<MallCategoryItem> defaults = [
    MallCategoryItem(id: 0, name: '全部精选'),
    MallCategoryItem(id: 1, name: '手办雕像', categoryParam: '1_107'),
    MallCategoryItem(id: 2, name: '潮玩盲盒'),
    MallCategoryItem(id: 3, name: '二次元周边'),
    MallCategoryItem(id: 4, name: '服饰鞋包'),
    MallCategoryItem(id: 5, name: '数码3C'),
    MallCategoryItem(id: 6, name: '漫展演出'),
  ];
}

class MallFileAttachment {
  final String name;
  final String url;
  final String sizeDesc;
  final String fileType;
  final String sourceLabel;

  const MallFileAttachment({
    required this.name,
    required this.url,
    this.sizeDesc = '',
    this.fileType = '',
    this.sourceLabel = '小店附件',
  });

  factory MallFileAttachment.fromJson(
    Map<String, dynamic> json, {
    String sourceLabel = '小店附件',
  }) {
    final rawUrl = (json['downLoadUrl'] ??
            json['downloadUrl'] ??
            json['fileUrl'] ??
            json['url'] ??
            '')
        .toString()
        .trim();
    final fixedUrl = rawUrl.startsWith('//') ? 'https:$rawUrl' : rawUrl;
    final rawName = (json['itemsTitle'] ??
            json['fileName'] ??
            json['name'] ??
            json['itemsName'] ??
            '数字资源附件')
        .toString()
        .trim();
    return MallFileAttachment(
      name: rawName.isEmpty ? '数字资源附件' : rawName,
      url: fixedUrl,
      sizeDesc: (json['fileSizeStr'] ?? json['sizeStr'] ?? '').toString(),
      fileType: (json['fileType'] ?? json['ext'] ?? '').toString(),
      sourceLabel: sourceLabel,
    );
  }
}

class MallSkuItem {
  final int skuId;
  final double priceYuan;
  final String priceDesc;
  final int stock;
  final int limitCount;
  final String stockStatus;
  final String imgUrl;
  final List<String> specValues;
  final String depositDesc;
  final bool canAddCart;
  final int saleType;
  final bool isAvailable;

  const MallSkuItem({
    required this.skuId,
    required this.priceYuan,
    required this.priceDesc,
    this.stock = 0,
    this.limitCount = 0,
    this.stockStatus = '',
    this.imgUrl = '',
    this.specValues = const [],
    this.depositDesc = '',
    this.canAddCart = true,
    this.saleType = 0,
    this.isAvailable = true,
  });

  String get specLabel =>
      specValues.isEmpty ? '默认规格' : specValues.join(' / ');

  factory MallSkuItem.fromJson(Map<String, dynamic> json) {
    final priceRaw = json['price'] ?? json['amount'] ?? 0;
    final yuan = MallGoodsItem._asDouble(priceRaw);
    final pDesc = (json['amount'] ?? json['price'] ?? '')
        .toString()
        .trim();
    final imgRaw = MallGoodsItem._firstElement(json['img']);
    final vals = (json['specValues'] as List? ?? const [])
        .map((e) => e.toString().trim())
        .where((e) => e.isNotEmpty)
        .toList();
    final stockStatus = (json['stockStatus'] ?? '').toString().trim();
    final hasExplicitStock = json['stock'] != null;
    final stock = MallGoodsItem._asInt(json['stock']);
    final canAddCart = MallGoodsItem._asInt(json['canAddCart'], 1) == 1;
    final soldOutByText =
        stockStatus.contains('售罄') ||
        stockStatus.contains('无货') ||
        stockStatus.contains('缺货');
    final isAvailable =
        !soldOutByText && (!hasExplicitStock || stock > 0);
    return MallSkuItem(
      skuId: MallGoodsItem._asInt(json['skuId'] ?? json['id']),
      priceYuan: yuan,
      priceDesc: pDesc.isEmpty ? MallGoodsItem.formatYuan(yuan) : pDesc,
      stock: stock,
      limitCount: MallGoodsItem._asInt(
        json['maxNum'] ?? json['limitNum'] ?? json['buyLimit'],
      ),
      stockStatus: stockStatus,
      imgUrl: MallGoodsItem._fixImg(imgRaw),
      specValues: vals,
      depositDesc: (json['deposit'] ?? json['frontAmount'] ?? '').toString(),
      canAddCart: canAddCart,
      saleType: MallGoodsItem._asInt(json['saleType']),
      isAvailable: isAvailable,
    );
  }
}

class MallSpecValueOption {
  final String name;
  final String imgUrl;
  const MallSpecValueOption({required this.name, this.imgUrl = ''});
}

class MallSpecGroup {
  final String specName;
  final List<MallSpecValueOption> values;
  const MallSpecGroup({required this.specName, required this.values});
}

class MallItemDetail {
  final int itemsId;
  final String name;
  final String brief;
  final String priceDesc;
  final String maxPriceDesc;
  final List<String> imgs;
  final int shopId;
  final String shopName;
  final String shopLogo;
  final int shopOwnerMid;
  final bool canAddCart;
  final int saleType;
  final int itemsType;
  final String deliveryDesc;
  final String mobileDescHtml;
  final List<String> specNames;
  final List<MallSpecGroup> specGroups;
  final List<MallSkuItem> skus;
  final List<MallFileAttachment> attachments;
  final String customerLink;

  const MallItemDetail({
    required this.itemsId,
    required this.name,
    this.brief = '',
    this.priceDesc = '',
    this.maxPriceDesc = '',
    this.imgs = const [],
    this.shopId = 0,
    this.shopName = '',
    this.shopLogo = '',
    this.shopOwnerMid = 0,
    this.canAddCart = true,
    this.saleType = 0,
    this.itemsType = 0,
    this.deliveryDesc = '',
    this.mobileDescHtml = '',
    this.specNames = const [],
    this.specGroups = const [],
    this.skus = const [],
    this.attachments = const [],
    this.customerLink = '',
  });

  factory MallItemDetail.fromJson(Map<String, dynamic> json) {
    final imgs = <String>[];
    final rawImgs = json['img'] ?? json['imageUrls'];
    if (rawImgs is List) {
      for (final x in rawImgs) {
        final fixed = MallGoodsItem._fixImg(x);
        if (fixed.isNotEmpty) imgs.add(fixed);
      }
    }
    final shopVo =
        (json['shopVO'] as Map?)?.cast<String, dynamic>() ??
        (json['shopInfoVO'] as Map?)?.cast<String, dynamic>() ??
        const <String, dynamic>{};

    final skuRoot =
        (json['itemsSkuListVO'] as Map?)?.cast<String, dynamic>() ??
        const <String, dynamic>{};
    final specNames = (skuRoot['specs'] as List? ?? const [])
        .map((e) => e.toString())
        .toList();

    final rawSkus =
        (skuRoot['itemsSkuList'] ?? skuRoot['cartItemsSkuVOS']) as List? ??
        const [];
    final skus = <MallSkuItem>[];
    for (final s in rawSkus) {
      if (s is Map) skus.add(MallSkuItem.fromJson(s.cast<String, dynamic>()));
    }

    final rawSpecInfo = (skuRoot['specInfoList'] as List? ?? const []);
    final specGroups = <MallSpecGroup>[];
    for (final g in rawSpecInfo) {
      if (g is! Map) continue;
      final gm = g.cast<String, dynamic>();
      final vals = <MallSpecValueOption>[];
      for (final v in (gm['specValueVOList'] as List? ?? const [])) {
        if (v is! Map) continue;
        final vm = v.cast<String, dynamic>();
        final vName = (vm['specValueName'] ?? vm['name'] ?? '').toString();
        if (vName.isNotEmpty) {
          vals.add(
            MallSpecValueOption(
              name: vName,
              imgUrl: MallGoodsItem._fixImg(vm['specValueImg']),
            ),
          );
        }
      }
      if (vals.isNotEmpty) {
        specGroups.add(
          MallSpecGroup(
            specName: (gm['specName'] ?? '规格').toString(),
            values: vals,
          ),
        );
      }
    }

    final attachments = <MallFileAttachment>[];
    for (final f in (json['fileInfoVOs'] as List? ?? const [])) {
      if (f is Map) {
        final att = MallFileAttachment.fromJson(
          f.cast<String, dynamic>(),
          sourceLabel: '商品详情附件',
        );
        if (att.url.isNotEmpty) attachments.add(att);
      }
    }

    return MallItemDetail(
      itemsId: MallGoodsItem._asInt(json['itemsId']),
      name: (json['name'] ?? json['itemsName'] ?? '').toString().trim(),
      brief: (json['brief'] ?? json['extBrief'] ?? '').toString().trim(),
      priceDesc: (json['price'] ?? json['amount'] ?? '').toString().trim(),
      maxPriceDesc: (json['maxPrice'] ?? json['maxAmount'] ?? '')
          .toString()
          .trim(),
      imgs: imgs,
      shopId: MallGoodsItem._asInt(
        shopVo['shopId'] ?? json['shopId'] ?? json['merchantId'],
      ),
      shopName: (shopVo['shopName'] ?? shopVo['name'] ?? '').toString().trim(),
      shopLogo: MallGoodsItem._fixImg(shopVo['logo']),
      shopOwnerMid: MallGoodsItem._asInt(shopVo['shopOwnerId']),
      canAddCart: MallGoodsItem._asInt(json['canAddCart'], 1) == 1,
      saleType: MallGoodsItem._asInt(json['saleType']),
      itemsType: MallGoodsItem._asInt(json['itemsType']),
      deliveryDesc: (json['presaleDeliveryTimeStr'] ??
              (json['deliveryInfoVO'] is Map
                  ? json['deliveryInfoVO']['deliveryDesc']
                  : null) ??
              '')
          .toString()
          .trim(),
      mobileDescHtml: (json['mobileDesc'] ?? json['pcDesc'] ?? '').toString(),
      specNames: specNames,
      specGroups: specGroups,
      skus: skus,
      attachments: attachments,
      customerLink: (json['h5CustomerLinks'] ?? json['customerLinks'] ?? '')
          .toString()
          .trim(),
    );
  }
}

class MallOrderDetailData {
  final int orderId;
  final String orderNo;
  final int status;
  final String statusDesc;
  final String totalMoneyDesc;
  final String shopName;
  final String expressName;
  final String expressNo;
  final String receiverName;
  final String receiverPhone;
  final String receiverAddress;
  final String payUrl;
  final List<MallOrderSkuRow> skus;
  final List<MallFileAttachment> attachments;
  final bool canPay;
  final bool canCancel;
  final bool canConfirm;
  final bool canDelete;
  final bool canDelay;
  final bool canRefund;
  final String afterSalesUrl;

  const MallOrderDetailData({
    required this.orderId,
    this.orderNo = '',
    this.status = 0,
    this.statusDesc = '',
    this.totalMoneyDesc = '',
    this.shopName = '',
    this.expressName = '',
    this.expressNo = '',
    this.receiverName = '',
    this.receiverPhone = '',
    this.receiverAddress = '',
    this.payUrl = '',
    this.skus = const [],
    this.attachments = const [],
    this.canPay = false,
    this.canCancel = false,
    this.canConfirm = false,
    this.canDelete = false,
    this.canDelay = false,
    this.canRefund = false,
    this.afterSalesUrl = '',
  });

  static Map<String, dynamic> _asDynamicMap(dynamic raw) {
    if (raw is Map) return raw.cast<String, dynamic>();
    if (raw is String && raw.trim().startsWith('{')) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map) return decoded.cast<String, dynamic>();
      } catch (_) {}
    }
    return const <String, dynamic>{};
  }

  factory MallOrderDetailData.fromJson(Map<String, dynamic> json) {
    final vo = (json['vo'] as Map?)?.cast<String, dynamic>() ?? json;
    final orderBasic = _asDynamicMap(
      vo['orderBasic'] ?? vo['orderInfo'] ?? vo['basicInfo'],
    );
    final orderExpress = _asDynamicMap(
      vo['orderExpress'] ??
          vo['express'] ??
          vo['expressInfo'] ??
          vo['orderDeliver'] ??
          vo['OrderDeliver'] ??
          json['orderExpress'],
    );
    final orderDeliver = _asDynamicMap(
      vo['OrderDeliver'] ??
          vo['orderDeliver'] ??
          vo['deliverAddress'] ??
          vo['address'] ??
          vo['receiver'],
    );
    final opJson = _asDynamicMap(
      vo['op_json'] ?? vo['opJson'] ?? json['op_json'] ?? orderBasic['op_json'],
    );
    final skuRows = <MallOrderSkuRow>[];
    final attachments = <MallFileAttachment>[];

    final resolvedOrderId = MallGoodsItem._asInt(
      vo['orderId'] ??
          vo['order_id'] ??
          vo['id'] ??
          orderBasic['orderId'] ??
          orderBasic['order_id'],
    );

    final orderPay = _asDynamicMap(
      vo['orderPay'] ??
          vo['orderPayment'] ??
          vo['payment'] ??
          orderBasic['orderPayment'] ??
          orderBasic['payment'] ??
          json['orderPay'],
    );
    final skuMaps = <Map<String, dynamic>>[];
    final rawSkus =
        (vo['skuList'] ??
                vo['items'] ??
                vo['detailList'] ??
                vo['subOrderList'] ??
                orderBasic['skuList'])
            as List? ??
        const [];
    for (final s in rawSkus) {
      if (s is! Map) continue;
      final sm = s.cast<String, dynamic>();
      skuMaps.add(sm);
      skuRows.add(
        MallOrderSkuRow(
          itemsId: MallGoodsItem._asInt(sm['itemsId'] ?? sm['itemId']),
          skuId: MallGoodsItem._asInt(sm['skuId']),
          title:
              (sm['itemsName'] ??
                      sm['itemName'] ??
                      sm['name'] ??
                      sm['skuName'] ??
                      '商品')
                  .toString(),
          skuSpec: (sm['skuSpec'] ?? sm['spec'] ?? '').toString(),
          coverUrl: MallGoodsItem._fixImg(
            sm['itemsThumbImg'] ?? sm['img'] ?? sm['cover'],
          ),
          count: MallGoodsItem._asInt(sm['skuNum'] ?? sm['count'], 1),
        ),
      );
      for (final vs in (sm['virtualSkuList'] as List? ??
          sm['fileInfoVOs'] as List? ??
          const [])) {
        if (vs is Map) {
          final att = MallFileAttachment.fromJson(
            vs.cast<String, dynamic>(),
            sourceLabel: '订单数字附件 #$resolvedOrderId',
          );
          if (att.url.isNotEmpty) attachments.add(att);
        }
      }
    }
    for (final f in (vo['fileInfoVOs'] as List? ?? const [])) {
      if (f is Map) {
        final att = MallFileAttachment.fromJson(
          f.cast<String, dynamic>(),
          sourceLabel: '订单数字附件 #$resolvedOrderId',
        );
        if (att.url.isNotEmpty) attachments.add(att);
      }
    }

    final resolvedTotalMoneyDesc = MallGoodsItem._resolveOrderMoneyDesc(
      textCandidates: [
        vo['showMoneyDesc'],
        vo['show_money_desc'],
        vo['totalMoneyDesc'],
        orderBasic['showMoneyDesc'],
        orderBasic['show_money_desc'],
        orderPay['showMoneyDesc'],
        json['showMoneyDesc'],
      ],
      numericCandidates: [
        vo['payMoney'],
        vo['pay_money'],
        vo['realPay'],
        vo['real_pay'],
        vo['actualMoney'],
        vo['actual_money'],
        vo['totalMoney'],
        vo['total_money'],
        vo['showMoney'],
        vo['show_money'],
        vo['totalPrice'],
        vo['total_price'],
        orderBasic['payMoney'],
        orderBasic['pay_money'],
        orderBasic['totalMoney'],
        orderBasic['total_money'],
        orderBasic['showMoney'],
        orderBasic['show_money'],
        orderPay['payMoney'],
        orderPay['pay_money'],
        orderPay['totalMoney'],
        orderPay['actualPay'],
        json['payMoney'],
        json['totalMoney'],
      ],
      rowItems: skuMaps,
    );
    final status = MallGoodsItem._asInt(
      vo['status'] ?? orderBasic['status'] ?? json['status'],
    );
    final rawStatusDesc = (vo['statusName'] ??
            vo['statusDesc'] ??
            vo['statusStr'] ??
            vo['status_name'] ??
            vo['status_desc'] ??
            orderBasic['statusName'] ??
            orderBasic['statusDesc'] ??
            orderBasic['statusStr'] ??
            json['statusName'] ??
            json['statusDesc'] ??
            '')
        .toString()
        .trim();
    final expressName =
        (vo['expressName'] ??
                orderExpress['expressName'] ??
                orderExpress['company'] ??
                orderExpress['expressCompany'] ??
                orderDeliver['expressName'] ??
                '')
            .toString()
            .trim();
    final expressNo =
        (vo['expressNo'] ??
                orderExpress['expressNo'] ??
                orderExpress['trackingNo'] ??
                orderExpress['mailNo'] ??
                orderDeliver['expressNo'] ??
                '')
            .toString()
            .trim();

    return MallOrderDetailData(
      orderId: resolvedOrderId,
      orderNo: (vo['orderNo'] ?? orderBasic['orderNo'] ?? '').toString().trim(),
      status: status,
      statusDesc: rawStatusDesc,
      totalMoneyDesc: resolvedTotalMoneyDesc,
      shopName:
          (vo['merchantName'] ??
                  vo['shopName'] ??
                  orderBasic['shopName'] ??
                  'Bilibili 会员购')
              .toString(),
      expressName: expressName,
      expressNo: expressNo,
      receiverName:
          (orderDeliver['name'] ??
                  orderDeliver['receiverName'] ??
                  vo['deliverName'] ??
                  '')
              .toString()
              .trim(),
      receiverPhone:
          (orderDeliver['phone'] ??
                  orderDeliver['tel'] ??
                  orderDeliver['mobile'] ??
                  vo['deliverPhone'] ??
                  '')
              .toString()
              .trim(),
      receiverAddress:
          (orderDeliver['addr'] ??
                  orderDeliver['address'] ??
                  orderDeliver['fullAddress'] ??
                  vo['deliverAddr'] ??
                  '')
              .toString()
              .trim(),
      payUrl: (vo['payUrl'] ?? vo['cashierUrl'] ?? '').toString().trim(),
      skus: skuRows,
      attachments: attachments,
      canPay:
          opJson['canPay'] == true ||
          vo['canPay'] == true ||
          status == 1,
      canCancel:
          opJson['canCancel'] == true ||
          vo['canCancel'] == true ||
          status == 1,
      canConfirm:
          opJson['canConfirm'] == true ||
          vo['canConfirm'] == true ||
          status == 3,
      canDelete:
          opJson['canDelete'] == true ||
          vo['canDelete'] == true ||
          status == 4 ||
          status == 5,
      canDelay: opJson['canDelay'] == true || vo['canDelay'] == true,
      canRefund:
          opJson['canRefund'] == true ||
          opJson['canAfterSale'] == true ||
          vo['canRefund'] == true ||
          status == 2 ||
          status == 3 ||
          status == 4,
      afterSalesUrl:
          (vo['afterSalesUrl'] ?? vo['refundUrl'] ?? '').toString().trim().isNotEmpty
          ? (vo['afterSalesUrl'] ?? vo['refundUrl']).toString().trim()
          : 'https://mall.bilibili.com/neul-next/index.html?page=mall-trade_refund&orderId=$resolvedOrderId',
    );
  }
}

class MallOrderSkuRow {
  final int itemsId;
  final int skuId;
  final String title;
  final String skuSpec;
  final String coverUrl;
  final int count;

  const MallOrderSkuRow({
    required this.itemsId,
    required this.skuId,
    required this.title,
    this.skuSpec = '',
    this.coverUrl = '',
    this.count = 1,
  });
}

class MallOrderItem {
  final int orderId;
  final String title;
  final String coverUrl;
  final String statusDesc;
  final int status;
  final String totalMoneyDesc;
  final String shopName;
  final int itemCount;
  final String detailUrl;
  final List<MallFileAttachment> attachments;

  const MallOrderItem({
    required this.orderId,
    required this.title,
    this.coverUrl = '',
    this.statusDesc = '',
    this.status = 0,
    this.totalMoneyDesc = '',
    this.shopName = '',
    this.itemCount = 1,
    this.detailUrl = '',
    this.attachments = const [],
  });

  factory MallOrderItem.fromJson(Map<String, dynamic> json) {
    final rows =
        (json['rows'] ??
                json['items'] ??
                json['detailList'] ??
                json['skuList'] ??
                json['sub_order_list'])
            as List?;
    final rowMaps = <Map<String, dynamic>>[
      for (final r in (rows ?? const []))
        if (r is Map) r.cast<String, dynamic>(),
    ];
    final first = rowMaps.isNotEmpty
        ? rowMaps.first
        : const <String, dynamic>{};
    final orderId = MallGoodsItem._asInt(
      json['order_id'] ?? json['orderId'] ?? json['id'],
    );
    final paymentMap = MallOrderDetailData._asDynamicMap(
      json['payment'] ?? json['orderPayment'] ?? json['orderBasic'],
    );
    final totalMoneyDesc = MallGoodsItem._resolveOrderMoneyDesc(
      textCandidates: [
        json['showMoneyDesc'],
        json['show_money_desc'],
        json['total_desc'],
        json['totalDesc'],
        json['pay_money_str'],
        json['total_money_str'],
        paymentMap['showMoneyDesc'],
      ],
      numericCandidates: [
        json['show_money'],
        json['showMoney'],
        json['pay_money'],
        json['payMoney'],
        json['real_pay'],
        json['realPay'],
        json['actual_money'],
        json['actualMoney'],
        json['total_money'],
        json['totalMoney'],
        json['total_price'],
        json['totalPrice'],
        json['pay_price'],
        json['payPrice'],
        json['order_money'],
        json['orderMoney'],
        paymentMap['pay_money'],
        paymentMap['payMoney'],
        paymentMap['total_money'],
        paymentMap['totalMoney'],
      ],
      rowItems: rowMaps,
    );
    final attachments = <MallFileAttachment>[];
    for (final r in rowMaps) {
      for (final vs in (r['virtualSkuList'] as List? ?? const [])) {
        if (vs is Map) {
          final att = MallFileAttachment.fromJson(
            vs.cast<String, dynamic>(),
            sourceLabel: '订单 #$orderId 数字附件',
          );
          if (att.url.isNotEmpty) attachments.add(att);
        }
      }
    }
    return MallOrderItem(
      orderId: orderId,
      title: (json['item_name_desc'] ??
              json['itemName'] ??
              first['sku_name'] ??
              first['item_name'] ??
              first['itemsName'] ??
              first['name'] ??
              first['skuName'] ??
              '会员购订单 #$orderId')
          .toString(),
      coverUrl: MallGoodsItem._fixImg(
        first['cover'] ??
            first['img'] ??
            first['itemsThumbImg'] ??
            first['pic'] ??
            json['orderImg'],
      ),
      statusDesc: (json['status_name'] ??
              json['statusName'] ??
              json['statusDesc'] ??
              '状态同步中')
          .toString(),
      status: MallGoodsItem._asInt(json['status']),
      totalMoneyDesc: totalMoneyDesc,
      shopName: (json['shop_name'] ??
              json['merchantName'] ??
              json['shopName'] ??
              'Bilibili 会员购')
          .toString(),
      itemCount: MallGoodsItem._asInt(
        json['count'],
        rows != null && rows.isNotEmpty ? rows.length : 1,
      ),
      detailUrl: (json['order_detail_url'] ?? '').toString().isNotEmpty
          ? json['order_detail_url'].toString()
          : 'https://mall.bilibili.com/neul-next/index.html?page=mall-trade_orderdetail&orderId=$orderId',
      attachments: attachments,
    );
  }
}

class MallCartLineItem {
  final int cartId;
  final int itemsId;
  final int skuId;
  final int shopId;
  final String shopName;
  final String title;
  final String skuSpec;
  final String coverUrl;
  final double priceYuan;
  final int count;
  final int saleType;
  final bool isChecked;
  final bool isPresale;
  final int cartOrderType;
  final int warehouseId;

  const MallCartLineItem({
    required this.cartId,
    required this.itemsId,
    required this.skuId,
    this.shopId = 0,
    this.shopName = '会员购',
    required this.title,
    this.skuSpec = '',
    this.coverUrl = '',
    this.priceYuan = 0,
    this.count = 1,
    this.saleType = 0,
    this.isChecked = true,
    this.isPresale = false,
    this.cartOrderType = 0,
    this.warehouseId = 0,
  });

  MallCartLineItem copyWith({
    int? count,
    bool? isChecked,
  }) => MallCartLineItem(
    cartId: cartId,
    itemsId: itemsId,
    skuId: skuId,
    shopId: shopId,
    shopName: shopName,
    title: title,
    skuSpec: skuSpec,
    coverUrl: coverUrl,
    priceYuan: priceYuan,
    count: count ?? this.count,
    saleType: saleType,
    isChecked: isChecked ?? this.isChecked,
    isPresale: isPresale,
    cartOrderType: cartOrderType,
    warehouseId: warehouseId,
  );

  MallGoodsItem toGoodsItem() => MallGoodsItem(
    itemsId: itemsId,
    name: skuSpec.isNotEmpty ? '$title ($skuSpec)' : title,
    coverUrl: coverUrl,
    priceYuan: priceYuan,
    priceDesc: MallGoodsItem.formatYuan(priceYuan),
    shopId: shopId,
    shopName: shopName,
    saleType: saleType,
  );
}

class MallCouponOffer {
  final String sourceId;
  final String sourceAuthorityId;
  final String title;
  final String desc;

  const MallCouponOffer({
    required this.sourceId,
    required this.sourceAuthorityId,
    this.title = '会员购优惠券',
    this.desc = '',
  });
}

class MallCartSummary {
  final int totalCount;
  final List<MallGoodsItem> items;
  final List<MallCartLineItem> cartLines;
  final MallCouponOffer? availableCoupon;
  final bool hasMore;

  const MallCartSummary({
    this.totalCount = 0,
    this.items = const [],
    this.cartLines = const [],
    this.availableCoupon,
    this.hasMore = false,
  });

  double get totalPriceYuan {
    if (cartLines.isNotEmpty) {
      return cartLines.fold(0.0, (a, b) => a + b.priceYuan * b.count);
    }
    return items.fold(0.0, (a, b) => a + b.priceYuan);
  }
}

class MallAddressItem {
  final int id;
  final String name;
  final String phone;
  final int provId;
  final String provName;
  final int cityId;
  final String cityName;
  final int areaId;
  final String areaName;
  final String addr;
  final bool isDefault;

  const MallAddressItem({
    required this.id,
    required this.name,
    required this.phone,
    this.provId = 0,
    this.provName = '',
    this.cityId = 0,
    this.cityName = '',
    this.areaId = 0,
    this.areaName = '',
    this.addr = '',
    this.isDefault = false,
  });

  String get fullAddress => '$provName$cityName$areaName$addr';

  factory MallAddressItem.fromJson(Map<String, dynamic> json) {
    return MallAddressItem(
      id: MallGoodsItem._asInt(json['id'] ?? json['addrId']),
      name: (json['name'] ?? json['consignee'] ?? '').toString(),
      phone: (json['phone'] ?? json['tel'] ?? '').toString(),
      provId: MallGoodsItem._asInt(json['provId'] ?? json['prov_id']),
      provName: (json['prov'] ?? json['provName'] ?? '').toString(),
      cityId: MallGoodsItem._asInt(json['cityId'] ?? json['city_id']),
      cityName: (json['city'] ?? json['cityName'] ?? '').toString(),
      areaId: MallGoodsItem._asInt(json['areaId'] ?? json['area_id']),
      areaName: (json['area'] ?? json['areaName'] ?? '').toString(),
      addr: (json['addr'] ?? json['detail'] ?? '').toString(),
      isDefault:
          json['def'] == 1 ||
          json['isDefault'] == true ||
          json['is_default'] == 1,
    );
  }
}

class MallDistrictNode {
  final int id;
  final String name;
  final List<MallDistrictNode> children;

  const MallDistrictNode({
    required this.id,
    required this.name,
    this.children = const [],
  });

  factory MallDistrictNode.fromJson(Map<String, dynamic> json) {
    final rawChildren =
        (json['children'] ??
                json['sub'] ??
                json['city'] ??
                json['area'] ??
                json['districts'])
            as List?;
    final out = <MallDistrictNode>[];
    if (rawChildren != null) {
      for (final c in rawChildren) {
        if (c is Map) {
          out.add(MallDistrictNode.fromJson(c.cast<String, dynamic>()));
        }
      }
    }
    return MallDistrictNode(
      id: MallGoodsItem._asInt(json['id'] ?? json['code'] ?? json['regionId']),
      name: (json['name'] ?? json['label'] ?? '').toString(),
      children: out,
    );
  }
}

class MallBuyerItem {
  final int id;
  final String name;
  final int idType;
  final String idName;
  final String idCard;
  final String tel;
  final bool isDefault;
  final int verifyStatus;

  const MallBuyerItem({
    required this.id,
    required this.name,
    this.idType = 0,
    this.idName = '身份证',
    this.idCard = '',
    this.tel = '',
    this.isDefault = false,
    this.verifyStatus = 0,
  });

  factory MallBuyerItem.fromJson(Map<String, dynamic> json) {
    return MallBuyerItem(
      id: MallGoodsItem._asInt(json['id'] ?? json['buyerId']),
      name: (json['name'] ?? '').toString(),
      idType: MallGoodsItem._asInt(json['idType']),
      idName: (json['idName'] ?? '身份证').toString(),
      idCard: (json['idCard'] ?? json['cardNo'] ?? '').toString(),
      tel: (json['tel'] ?? json['phone'] ?? '').toString(),
      isDefault: json['def'] == 1 || json['isDefault'] == true,
      verifyStatus: MallGoodsItem._asInt(json['verifyStatus']),
    );
  }
}

class MallExpressTrace {
  final String time;
  final String context;

  const MallExpressTrace({this.time = '', this.context = ''});
}

class MallExpressInfo {
  final String company;
  final String trackingNo;
  final String stateDesc;
  final String latestTime;
  final String latestContext;
  final List<MallExpressTrace> traces;

  const MallExpressInfo({
    this.company = '',
    this.trackingNo = '',
    this.stateDesc = '',
    this.latestTime = '',
    this.latestContext = '',
    this.traces = const [],
  });

  factory MallExpressInfo.fromJson(Map<String, dynamic> json) {
    final detailList = (json['detail'] as List?) ?? const [];
    final traces = <MallExpressTrace>[];
    for (final e in detailList) {
      if (e is Map) {
        traces.add(
          MallExpressTrace(
            time: (e['time'] ?? '').toString(),
            context: (e['context'] ?? '').toString(),
          ),
        );
      }
    }
    return MallExpressInfo(
      company: (json['com_v'] ?? json['com'] ?? json['expressName'] ?? '物流承运商')
          .toString(),
      trackingNo: (json['sno'] ?? json['expressNo'] ?? '').toString(),
      stateDesc:
          (json['state_v'] ?? json['status_v'] ?? json['title'] ?? '运输中')
              .toString(),
      latestTime: (json['latestTime'] ?? '').toString(),
      latestContext: (json['latestContext'] ?? '').toString(),
      traces: traces,
    );
  }
}

class TogetherWatchRoomInfo {
  final int roomId;
  final String title;
  final String ownerName;
  final String coverUrl;
  final int onlineCount;
  final int seasonId;
  final int episodeId;

  const TogetherWatchRoomInfo({
    required this.roomId,
    this.title = '',
    this.ownerName = '',
    this.coverUrl = '',
    this.onlineCount = 0,
    this.seasonId = 0,
    this.episodeId = 0,
  });

  factory TogetherWatchRoomInfo.fromJson(Map<String, dynamic> json) {
    final room = (json['room_info'] as Map?)?.cast<String, dynamic>() ?? json;
    final ep = (json['episode'] as Map?)?.cast<String, dynamic>() ?? const {};
    return TogetherWatchRoomInfo(
      roomId: MallGoodsItem._asInt(room['room_id'] ?? room['id']),
      title: (room['title'] ?? ep['long_title'] ?? ep['title'] ?? '一起看放映室')
          .toString(),
      ownerName: (room['owner_name'] ?? room['uname'] ?? '房主').toString(),
      coverUrl: MallGoodsItem._fixImg(room['cover'] ?? ep['cover']),
      onlineCount: MallGoodsItem._asInt(
        room['online_num'] ?? room['user_count'],
      ),
      seasonId: MallGoodsItem._asInt(room['season_id'] ?? ep['season_id']),
      episodeId: MallGoodsItem._asInt(room['episode_id'] ?? ep['episode_id']),
    );
  }
}

class FreyaTabItem {
  final int tabType;
  final String title;
  final List<FreyaTabItem> children;

  const FreyaTabItem({
    required this.tabType,
    required this.title,
    this.children = const [],
  });

  factory FreyaTabItem.fromJson(Map<String, dynamic> json) {
    final rawChildren = json['child'];
    final subs = <FreyaTabItem>[];
    if (rawChildren is List) {
      for (final e in rawChildren) {
        if (e is Map) {
          subs.add(FreyaTabItem.fromJson(e.cast<String, dynamic>()));
        }
      }
    }
    return FreyaTabItem(
      tabType: MallGoodsItem._asInt(json['tab_type']),
      title: (json['title'] ?? '全部').toString().trim(),
      children: subs,
    );
  }
}

class FreyaEpisodeItem {
  final int epId;
  final String indexTitle;
  final String longTitle;
  final String url;

  const FreyaEpisodeItem({
    required this.epId,
    this.indexTitle = '',
    this.longTitle = '',
    this.url = '',
  });

  String get displayLabel {
    if (indexTitle.isNotEmpty && longTitle.isNotEmpty) {
      return '第$indexTitle话 · $longTitle';
    }
    if (indexTitle.isNotEmpty) return '第$indexTitle话';
    if (longTitle.isNotEmpty) return longTitle;
    return 'EP $epId';
  }

  factory FreyaEpisodeItem.fromJson(Map<String, dynamic> json) {
    return FreyaEpisodeItem(
      epId: MallGoodsItem._asInt(json['ep_id'] ?? json['id']),
      indexTitle: (json['index_title'] ?? json['title'] ?? '').toString().trim(),
      longTitle: (json['long_title'] ?? '').toString().trim(),
      url: (json['url'] ?? '').toString().trim(),
    );
  }
}

class FreyaMovieItem {
  final int seasonId;
  final String title;
  final String coverUrl;
  final String badgeText;
  final String rating;
  final String styles;
  final String actors;
  final String url;
  final List<FreyaEpisodeItem> eps;

  const FreyaMovieItem({
    required this.seasonId,
    required this.title,
    this.coverUrl = '',
    this.badgeText = '',
    this.rating = '',
    this.styles = '',
    this.actors = '',
    this.url = '',
    this.eps = const [],
  });

  factory FreyaMovieItem.fromJson(Map<String, dynamic> json) {
    final badgeInfo = (json['badge_info'] as Map?)?.cast<String, dynamic>();
    final rawRating = json['rating'];
    String ratingStr = '';
    if (rawRating is Map) {
      ratingStr = (rawRating['score'] ?? rawRating['text'] ?? '').toString();
    } else if (rawRating != null) {
      ratingStr = rawRating.toString();
    }
    final rawStyles = json['styles'];
    final styleText = rawStyles is List
        ? rawStyles.map((e) => e.toString()).where((s) => s.isNotEmpty).join(' / ')
        : (rawStyles ?? '').toString().trim();
    final rawEps = json['eps'];
    final epList = <FreyaEpisodeItem>[];
    if (rawEps is List) {
      for (final e in rawEps) {
        if (e is Map) {
          final parsed = FreyaEpisodeItem.fromJson(e.cast<String, dynamic>());
          if (parsed.epId > 0) epList.add(parsed);
        }
      }
    }
    return FreyaMovieItem(
      seasonId: MallGoodsItem._asInt(json['season_id']),
      title: (json['title'] ?? '未命名片单').toString().trim(),
      coverUrl: MallGoodsItem._fixImg(json['cover']),
      badgeText: (badgeInfo?['text'] ?? json['badge'] ?? '').toString().trim(),
      rating: ratingStr.trim(),
      styles: styleText,
      actors: (json['actors'] ?? '').toString().trim(),
      url: (json['url'] ?? '').toString().trim(),
      eps: epList,
    );
  }
}
