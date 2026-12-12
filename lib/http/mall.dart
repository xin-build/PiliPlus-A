import 'dart:io';

import 'package:PiliPlus/http/constants.dart';
import 'package:PiliPlus/http/init.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/http/workshop.dart';
import 'package:PiliPlus/models_new/mall/mall_models.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/path_utils.dart';
import 'package:dio/dio.dart';
import 'package:path/path.dart' as p;

/// 会员购 · 小店 · 购物车 · 下单结算 · 订单数字附件与一起看官方 API（对齐 APK `com.mall.*`）
abstract final class MallHttp {
  static String _mallUrl(String subPath) => '${HttpString.mallBaseUrl}$subPath';

  static String get _mallUa =>
      'Mozilla/5.0 BiliDroid/8.43.0 (bbcallen@gmail.com) os/android model/Pixel 7 mobi_app/android build/8430300 channel/bili innerVer/8430310 osVer/14 network/2 mallVersion/8430300 mNative/1 Buvid/${WorkshopHttp.safeBuvid()}';

  static String _newTraceIdEnd() {
    final nowUs = DateTime.now().microsecondsSinceEpoch;
    return '${nowUs.toRadixString(16).padLeft(16, '0')}:1';
  }

  static final String _mallClientSessionId =
      'pili_mall_${DateTime.now().millisecondsSinceEpoch.toRadixString(16)}';

  static Map<String, String> _mallHeaders() {
    final buvid = WorkshopHttp.safeBuvid();
    return {
      'User-Agent': _mallUa,
      'Referer': 'https://mall.bilibili.com/',
      'Origin': 'https://mall.bilibili.com',
      'local_buvid': buvid,
      'deviceFingerprint': buvid,
      'x-mall-client-session-id': _mallClientSessionId,
      'TraceID_END': _newTraceIdEnd(),
    };
  }

  /// 对齐 APK `com/mall/data/common/k.java`：先合并完整 queryParameters 再计算 AppSign 签名
  static Map<String, dynamic> _signedMallQuery([
    Map<String, dynamic> extra = const {},
  ]) => WorkshopHttp.buildMallQueryParams(extra);

  static final List<MallCategoryItem> _cachedHomeTabs = [];

  static Map<String, dynamic> _asMap(dynamic v) =>
      v is Map ? v.cast<String, dynamic>() : const <String, dynamic>{};

  static bool _isMallSuccess(dynamic root) {
    if (root is! Map) return false;
    final code = root['code'];
    final ok = root['success'];
    final codeType = _asMap(root['data'])['codeType'];
    return ok == true ||
        code == 0 ||
        code == '0' ||
        codeType == 1 ||
        codeType == '1';
  }

  static List<MallGoodsItem> _extractGoodsList(dynamic root) {
    final out = <MallGoodsItem>[];
    if (root is! Map) return out;
    final data = root['data'];
    dynamic rawList;
    if (data is List) {
      rawList = data;
    } else if (data is Map) {
      final vo = data['vo'];
      final feeds = (vo is Map ? vo['feeds'] : null) ?? data['feeds'];
      rawList = data['list'] ??
          data['items'] ??
          data['result'] ??
          data['itemsList'] ??
          (feeds is Map ? feeds['list'] : null) ??
          (vo is Map
              ? (vo['list'] ??
                    vo['product'] ??
                    vo['itemsList'] ??
                    vo['items'] ??
                    vo['feedList'])
              : null);
    }
    if (rawList is List) {
      for (final e in rawList) {
        if (e is Map) {
          final m = e.cast<String, dynamic>();
          final item = MallGoodsItem.fromJson(m);
          if (item.itemsId > 0 || item.name.isNotEmpty) {
            out.add(item);
          }
        }
      }
    }
    return out;
  }

  static List<MallCategoryItem> _extractTabsFromVo(dynamic root) {
    final out = <MallCategoryItem>[];
    if (root is! Map) return out;
    final data = _asMap(root['data']);
    final vo = _asMap(data['vo']);
    final rawTabs = vo['tabs'] ?? vo['categoryTabs'] ?? data['tabs'];
    if (rawTabs is List) {
      for (int i = 0; i < rawTabs.length; i++) {
        final raw = rawTabs[i];
        if (raw is Map) {
          final m = raw.cast<String, dynamic>();
          final item = MallCategoryItem.fromJson({'id': i + 1, ...m});
          if (item.name.isNotEmpty && item.name != '分类') {
            out.add(item);
          }
        }
      }
    }
    return out;
  }

  /// 会员购精选首页推荐（GET `/mall-c-search/home/index/v2` + GET `/mall-c-search/home/feed/list`）
  static Future<LoadingState<List<MallGoodsItem>>> homeFeedList({
    int pageNum = 1,
    int pageSize = 20,
    String? feedType,
  }) async {
    try {
      final useHomeV2 =
          pageNum == 1 && (feedType == null || feedType.isEmpty || feedType == '0');
      final subPath = useHomeV2
          ? '/mall-c-search/home/index/v2'
          : '/mall-c-search/home/feed/list';
      final params = _signedMallQuery({
        'pageNum': pageNum,
        'pageSize': pageSize,
        'network': 'wifi',
        'mVersion': '1',
        'mallVersion': '8430300',
        if (!useHomeV2)
          'feedType': (feedType != null && feedType.isNotEmpty) ? feedType : '0',
      });
      final res = await Request().get(
        _mallUrl(subPath),
        queryParameters: params,
        options: Options(headers: _mallHeaders()),
      );
      if (useHomeV2) {
        final homeTabs = _extractTabsFromVo(res.data);
        if (homeTabs.isNotEmpty) {
          _cachedHomeTabs
            ..clear()
            ..addAll(homeTabs);
        }
      }
      final items = _extractGoodsList(res.data);
      if (items.isNotEmpty) {
        return Success(items);
      }
      if (_isMallSuccess(res.data)) {
        return const Success(<MallGoodsItem>[]);
      }
      if (pageNum == 1) {
        return await searchGoods(
          keyword: '手办',
          page: pageNum,
          pageSize: pageSize,
        );
      }
      return Error(
        res.data is Map
            ? (res.data['message']?.toString() ?? '获取会员购列表失败')
            : '获取会员购列表失败',
      );
    } catch (e) {
      if (pageNum == 1) {
        return await searchGoods(
          keyword: '手办',
          page: pageNum,
          pageSize: pageSize,
        );
      }
      return Error(e.toString());
    }
  }

  /// 分类导航（合并 `/mall-c-search/home/category/listV2` 的 `typeName` 与 `home/index/v2` 的 `vo.tabs`）
  static Future<List<MallCategoryItem>> categories({int shopId = 0}) async {
    final result = <MallCategoryItem>[MallCategoryItem.defaults.first];
    final seenNames = <String>{'全部精选'};

    void appendAll(Iterable<MallCategoryItem> items) {
      for (final c in items) {
        if (c.name.isEmpty || c.name == '分类') continue;
        if (seenNames.add(c.name)) {
          result.add(c);
        }
      }
    }

    try {
      final res = await Request().get(
        _mallUrl('/mall-c-search/home/category/listV2'),
        queryParameters: _signedMallQuery({
          if (shopId > 0) 'shopId': shopId,
        }),
        options: Options(headers: _mallHeaders()),
      );
      final raw = res.data is Map
          ? (res.data['data']?['vo'] ?? res.data['data'])
          : null;
      if (raw is List) {
        for (int i = 0; i < raw.length; i++) {
          final e = raw[i];
          if (e is Map) {
            final item = MallCategoryItem.fromJson({
              'id': i + 1,
              ...e.cast<String, dynamic>(),
            });
            appendAll([item]);
          }
        }
      }
    } catch (_) {}

    if (result.length <= 1 && _cachedHomeTabs.isNotEmpty) {
      appendAll(_cachedHomeTabs);
    }

    if (result.length <= 1) {
      try {
        final v2 = await Request().get(
          _mallUrl('/mall-c-search/home/index/v2'),
          queryParameters: _signedMallQuery({
            'pageNum': 1,
            'pageSize': 4,
            'network': 'wifi',
            'mVersion': '1',
            'mallVersion': '8430300',
          }),
          options: Options(headers: _mallHeaders()),
        );
        final tabs = _extractTabsFromVo(v2.data);
        if (tabs.isNotEmpty) {
          _cachedHomeTabs
            ..clear()
            ..addAll(tabs);
          appendAll(tabs);
        }
      } catch (_) {}
    }

    return result.length > 1 ? result : MallCategoryItem.defaults;
  }

  /// 全站商品搜索与分类筛选（主通道 POST `/mall/noah/search/category/v2` + 商家直达 `shopGoods`）
  static Future<LoadingState<List<MallGoodsItem>>> searchGoods({
    String keyword = '',
    int page = 1,
    int pageSize = 20,
    String sortType = 'totalrank',
    String sortOrder = 'desc',
    String? shopId,
    String? category,
  }) async {
    if (shopId != null && shopId.isNotEmpty) {
      return shopGoods(
        shopId: shopId,
        page: page,
        pageSize: pageSize,
        sortType: sortType,
        sortOrder: sortOrder,
      );
    }

    try {
      final effectiveKeyword = keyword.trim().isNotEmpty
          ? keyword.trim()
          : ((category != null && category.isNotEmpty && !category.contains('_'))
                ? category
                : '手办');
      final noahPayload = <String, dynamic>{
        'keyword': effectiveKeyword,
        'pageIndex': page,
        'pageSize': pageSize,
        'platform': 'h5',
        if (sortType.isNotEmpty) 'sortType': sortType,
        if (sortOrder.isNotEmpty) 'sortOrder': sortOrder,
        if (category != null && category.isNotEmpty && category.contains('_'))
          'category': category,
      };
      final noahRes = await Request().post(
        _mallUrl('/mall/noah/search/category/v2'),
        queryParameters: _signedMallQuery(),
        data: noahPayload,
        options: Options(
          contentType: Headers.jsonContentType,
          headers: _mallHeaders(),
        ),
      );
      final noahItems = _extractGoodsList(noahRes.data);
      if (noahItems.isNotEmpty || _isMallSuccess(noahRes.data)) {
        return Success(noahItems);
      }

      // 兜底 APK `/mall-c-search/search/shop`（仅当响应为合法 JSON 时解析，防止 HTML 404 污染错误提示）
      try {
        final res = await Request().get(
          _mallUrl('/mall-c-search/search/shop'),
          queryParameters: _signedMallQuery({
            'keyword': effectiveKeyword,
            'pageIndex': page,
            'pageSize': pageSize,
            'sortType': sortType,
            'sortOrder': sortOrder,
            'filters': '',
            'priceFlow': -1,
            'priceCeil': -1,
            'state': '',
            'hightLight': 'false',
            'shopId': '',
            if (category != null && category.isNotEmpty) 'category': category,
          }),
          options: Options(
            headers: _mallHeaders(),
            validateStatus: (_) => true,
          ),
        );
        if (res.data is Map) {
          final items = _extractGoodsList(res.data);
          if (items.isNotEmpty || _isMallSuccess(res.data)) {
            return Success(items);
          }
          final msg = res.data['message']?.toString();
          if (msg != null && msg.isNotEmpty) {
            return Error(msg);
          }
        }
      } catch (_) {}

      final noahMsg = noahRes.data is Map
          ? noahRes.data['message']?.toString()
          : null;
      return Error(
        noahMsg != null && noahMsg.isNotEmpty ? noahMsg : '搜索商品暂不可用，请更换关键词重试',
      );
    } catch (e) {
      return Error(e.toString());
    }
  }

  /// 商家小店首页商品（GET `/mall-c-search/api/merchants/shop/category` 解析 `vo.product`）
  static Future<LoadingState<List<MallGoodsItem>>> shopGoods({
    required String shopId,
    int page = 1,
    int pageSize = 20,
    String sortType = 'totalrank',
    String sortOrder = 'desc',
  }) async {
    try {
      final res = await Request().get(
        _mallUrl('/mall-c-search/api/merchants/shop/category'),
        queryParameters: _signedMallQuery({
          'shopId': shopId,
          'sortType': sortType,
          'sortOrder': sortOrder,
          'filters': '',
          'priceFlow': -1,
          'priceCeil': -1,
          'page': page,
          'pagesize': pageSize,
          'mid': Accounts.main.mid,
        }),
        options: Options(headers: _mallHeaders()),
      );
      final vo = _asMap(_asMap(res.data)['data'])['vo'];
      String resolvedShopName = '';
      if (vo is Map) {
        final shopMeta = _asMap(_asMap(vo['titleObj'])['shop']);
        resolvedShopName = (shopMeta['name'] ?? '').toString().trim();
      }
      final items = _extractGoodsList(res.data)
          .map(
            (g) => (g.shopName.isEmpty && resolvedShopName.isNotEmpty)
                ? g.copyWith(
                    shopName: resolvedShopName,
                    shopId: int.tryParse(shopId) ?? g.shopId,
                  )
                : g,
          )
          .toList();
      if (items.isNotEmpty || _isMallSuccess(res.data)) {
        return Success(items);
      }
      return Error(
        res.data is Map
            ? (res.data['message']?.toString() ?? '获取商家店铺商品失败')
            : '获取商家店铺商品失败',
      );
    } catch (e) {
      return Error(e.toString());
    }
  }

  /// 读取商品完整详情（SKU 规格矩阵、库存、商家信息与商品详情附件 `fileInfoVOs`）
  static Future<LoadingState<MallItemDetail>> getItemDetail(
    int itemsId, {
    int shopId = 0,
  }) async {
    try {
      final res = await Request().get(
        _mallUrl('/mall-c-search/items/info'),
        queryParameters: _signedMallQuery({'itemsId': itemsId}),
        options: Options(headers: _mallHeaders()),
      );
      if (res.data is Map && res.data['data'] is Map) {
        final detail = MallItemDetail.fromJson(
          (res.data['data'] as Map).cast<String, dynamic>(),
        );
        if (detail.skus.isNotEmpty) {
          return Success(detail);
        }
        // 补充拉取 `/mall-c/cart/sku/info`
        final skuRes = await Request().get(
          _mallUrl('/mall-c/cart/sku/info'),
          queryParameters: _signedMallQuery({
            'itemsId': itemsId,
            'shopId': detail.shopId > 0 ? detail.shopId : shopId,
          }),
          options: Options(headers: _mallHeaders()),
        );
        if (skuRes.data is Map && skuRes.data['data'] is Map) {
          final skuDetail = MallItemDetail.fromJson(
            (skuRes.data['data'] as Map).cast<String, dynamic>(),
          );
          return Success(
            MallItemDetail(
              itemsId: detail.itemsId,
              name: detail.name.isNotEmpty ? detail.name : skuDetail.name,
              brief: detail.brief,
              priceDesc: detail.priceDesc.isNotEmpty
                  ? detail.priceDesc
                  : skuDetail.priceDesc,
              maxPriceDesc: detail.maxPriceDesc.isNotEmpty
                  ? detail.maxPriceDesc
                  : skuDetail.maxPriceDesc,
              imgs: detail.imgs.isNotEmpty ? detail.imgs : skuDetail.imgs,
              shopId: detail.shopId > 0 ? detail.shopId : skuDetail.shopId,
              shopName: detail.shopName,
              shopLogo: detail.shopLogo,
              shopOwnerMid: detail.shopOwnerMid,
              canAddCart: detail.canAddCart && skuDetail.canAddCart,
              saleType: detail.saleType,
              itemsType: detail.itemsType,
              deliveryDesc: detail.deliveryDesc,
              mobileDescHtml: detail.mobileDescHtml,
              specNames: skuDetail.specNames.isNotEmpty
                  ? skuDetail.specNames
                  : detail.specNames,
              specGroups: skuDetail.specGroups.isNotEmpty
                  ? skuDetail.specGroups
                  : detail.specGroups,
              skus: skuDetail.skus,
              attachments: detail.attachments,
              customerLink: detail.customerLink,
            ),
          );
        }
        return Success(detail);
      }
      return Error(
        res.data is Map
            ? (res.data['message']?.toString() ?? '获取商品详情失败')
            : '获取商品详情失败',
      );
    } catch (e) {
      return Error(e.toString());
    }
  }

  /// 心愿/商品收藏列表与增删
  static Future<LoadingState<List<MallGoodsItem>>> favGoods({
    int page = 1,
    int pageSize = 20,
  }) async {
    try {
      final res = await Request().post(
        _mallUrl('/mall-c-search/fav/items'),
        queryParameters: _signedMallQuery(),
        data: {
          'pageNum': page,
          'pageSize': pageSize,
          'mid': Accounts.main.mid,
        },
        options: Options(
          contentType: Headers.jsonContentType,
          headers: _mallHeaders(),
        ),
      );
      if (res.data is Map &&
          (res.data['code'] == 0 || res.data['success'] == true)) {
        return Success(_extractGoodsList(res.data));
      }
      return Error(
        res.data is Map
            ? (res.data['message']?.toString() ?? '获取心愿单失败（请先登录）')
            : '获取心愿单失败',
      );
    } catch (e) {
      return Error(e.toString());
    }
  }

  static Future<LoadingState<void>> toggleWishGood({
    required int itemsId,
    required bool wish,
  }) async {
    try {
      final res = await Request().post(
        _mallUrl('/mall-c/items/wish/set/na'),
        queryParameters: _signedMallQuery(),
        data: {
          'itemsId': itemsId,
          'actionType': wish ? 1 : 0,
        },
        options: Options(
          contentType: Headers.jsonContentType,
          headers: _mallHeaders(),
        ),
      );
      if (res.data is Map &&
          (res.data['code'] == 0 || res.data['success'] == true)) {
        return const Success(null);
      }
      return Error(
        res.data is Map
            ? (res.data['message']?.toString() ?? '操作失败')
            : '操作失败',
      );
    } catch (e) {
      return Error(e.toString());
    }
  }

  /// 会员购购物车列表（对齐 APK `MallCartViewModel.loadCartCurd(0)`：支持分页，`pageIndex=0` 起）
  static Future<LoadingState<MallCartSummary>> cartList({
    int pageIndex = 0,
    int pageSize = 20,
  }) async {
    Future<dynamic> fetchOp(int opType, {int onlySku = 0}) async {
      final res = await Request().post(
        _mallUrl('/mall-c/cart/page/list'),
        queryParameters: _signedMallQuery({'operationType': opType}),
        data: {
          'operationType': opType,
          'onlySku': onlySku,
          'shopId': 0,
          'pageIndex': pageIndex,
          'pageSize': pageSize,
        },
        options: Options(
          contentType: Headers.jsonContentType,
          headers: _mallHeaders(),
        ),
      );
      return res.data;
    }

    try {
      var data = await fetchOp(0, onlySku: 0);
      if (!(data is Map && _isMallSuccess(data))) {
        final fallback = await fetchOp(2, onlySku: 1);
        if (fallback is Map && _isMallSuccess(fallback)) {
          data = fallback;
        }
      }
      if (data is Map && _isMallSuccess(data)) {
        final items = _extractGoodsList(data);
        final cartLines = _extractCartLines(data);
        final flatFromLines = cartLines.map((e) => e.toGoodsItem()).toList();
        final combinedItems = cartLines.isNotEmpty ? flatFromLines : items;
        final totalCnt = cartLines.isNotEmpty
            ? cartLines.fold<int>(0, (sum, l) => sum + l.count)
            : combinedItems.length;
        final dataMap = _asMap(data['data']);
        final cartInfoMap = _asMap(dataMap['cartInfo']);
        final expenseDetail = _asMap(cartInfoMap['expenseDetail']);
        final couponMap = _asMap(expenseDetail['couponInfo']);
        final hasMore =
            cartLines.length >= pageSize ||
            dataMap['hasMore'] == true ||
            dataMap['has_more'] == true ||
            cartInfoMap['hasMore'] == true;
        MallCouponOffer? offer;
        final srcId = couponMap['sourceId']?.toString() ?? '';
        final srcAuth = couponMap['sourceAuthorityId']?.toString() ?? '';
        if (srcId.isNotEmpty && srcAuth.isNotEmpty) {
          offer = MallCouponOffer(
            sourceId: srcId,
            sourceAuthorityId: srcAuth,
            title: (couponMap['couponName'] ?? couponMap['title'] ?? '购物车优惠券')
                .toString(),
            desc: (couponMap['couponDesc'] ?? '').toString(),
          );
        }
        return Success(
          MallCartSummary(
            totalCount: totalCnt,
            items: combinedItems,
            cartLines: cartLines,
            availableCoupon: offer,
            hasMore: hasMore,
          ),
        );
      }
      return Error(
        data is Map
            ? (data['message']?.toString() ?? '获取购物车失败（请先登录）')
            : '获取购物车失败',
      );
    } catch (e) {
      return Error(e.toString());
    }
  }

  static List<MallCartLineItem> _extractCartLines(dynamic root) {
    final out = <MallCartLineItem>[];
    if (root is! Map) return out;
    final data = _asMap(root['data']);
    final cartInfo = _asMap(data['cartInfo']);
    final shopInfo = _asMap(cartInfo['shopInfo']);
    final warehouses = (shopInfo['warehouseList'] as List?) ??
        (data['warehouseList'] as List?) ??
        const [];

    void addSkuMap(
      Map<String, dynamic> m, {
      required int defaultShopId,
      required String defaultShopName,
      required int warehouseId,
    }) {
      final itemsId = MallGoodsItem.parseInt(m['itemsId']);
      if (itemsId <= 0) return;
      final parsedGoods = MallGoodsItem.fromJson({
        ...m,
        if (m['realAmount'] != null && m['price'] == null)
          'price': m['realAmount'],
        if (m['amount'] != null && m['price'] == null) 'price': m['amount'],
        if (m['onHandPrice'] != null && m['price'] == null)
          'price': m['onHandPrice'],
      });
      final checkVal = m['cartIsCheck'] ?? m['choice'];
      out.add(
        MallCartLineItem(
          cartId: MallGoodsItem.parseInt(m['cartId']),
          itemsId: itemsId,
          skuId: MallGoodsItem.parseInt(m['skuId']),
          shopId: MallGoodsItem.parseInt(m['shopId'], defaultShopId),
          shopName: (m['shopName'] ?? defaultShopName).toString(),
          title: (m['itemsName'] ?? m['title'] ?? m['name'] ?? '会员购商品')
              .toString(),
          skuSpec: (m['skuSpec'] ?? m['spec'] ?? '').toString(),
          coverUrl: parsedGoods.coverUrl,
          priceYuan: parsedGoods.priceYuan,
          count: MallGoodsItem.parseInt(m['skuNum'] ?? m['count'], 1),
          saleType: MallGoodsItem.parseInt(m['saleType']),
          isChecked: checkVal == null || checkVal == 1 || checkVal == true,
          isPresale: m['itemsIsPresale'] == 1 || m['cartOrderType'] == 2,
          cartOrderType: MallGoodsItem.parseInt(m['cartOrderType']),
          warehouseId: MallGoodsItem.parseInt(m['warehouseId'], warehouseId),
        ),
      );
    }

    for (final wh in warehouses) {
      if (wh is! Map) continue;
      final shopName = (wh['warehouseName'] ?? shopInfo['shopName'] ?? '会员购')
          .toString();
      final shopId = MallGoodsItem.parseInt(wh['shopId'] ?? shopInfo['shopId']);
      final whId = MallGoodsItem.parseInt(wh['warehouseId']);
      for (final grp in (wh['groupList'] as List? ?? const [])) {
        if (grp is! Map) continue;
        // 对齐 APK GroupListBeanV2.java：核心数组名为 skuList，兼容 itemList
        final rows = (grp['skuList'] as List?) ??
            (grp['itemList'] as List?) ??
            const [];
        for (final it in rows) {
          if (it is Map) {
            addSkuMap(
              it.cast<String, dynamic>(),
              defaultShopId: shopId,
              defaultShopName: shopName,
              warehouseId: whId,
            );
          }
        }
      }
    }
    return out;
  }

  /// 购物车勾选前校验（APK `POST /mall-c/cart/na/check`）
  static Future<LoadingState<void>> cartCheck(
    List<MallCartLineItem> items,
  ) async {
    try {
      final res = await Request().post(
        _mallUrl('/mall-c/cart/na/check'),
        queryParameters: _signedMallQuery(),
        data: {
          'cartSelectedInfos': [
            for (final it in items)
              {
                'cartId': it.cartId,
                'skuId': it.skuId,
                'itemsId': it.itemsId,
                'shopId': it.shopId,
              },
          ],
          'onlySku': 1,
        },
        options: Options(
          contentType: Headers.jsonContentType,
          headers: _mallHeaders(),
        ),
      );
      if (_isMallSuccess(res.data)) {
        return const Success<void>(null);
      }
      return Error(res.data?['message']?.toString() ?? '购物车校验未通过');
    } catch (e) {
      return Error(e.toString());
    }
  }

  /// 加入购物车（APK `/mall-c/cart/page/list?operationType=1` + 兜底 `/mall-c/cart/na/sku/new`）
  static Future<LoadingState<void>> cartAddSku({
    required int itemsId,
    required int skuId,
    int shopId = 0,
    int count = 1,
    int saleType = 0,
  }) async {
    try {
      final res = await Request().post(
        _mallUrl('/mall-c/cart/page/list'),
        queryParameters: _signedMallQuery({'operationType': 1}),
        data: {
          'operationType': 1,
          'shopId': shopId,
          'cartInsertQueries': [
            {
              'itemsId': itemsId,
              'skuId': skuId,
              'shopId': shopId,
              'skuNum': count,
              'saleType': saleType,
              'insertTime': DateTime.now().millisecondsSinceEpoch,
            },
          ],
        },
        options: Options(
          contentType: Headers.jsonContentType,
          headers: _mallHeaders(),
        ),
      );
      if (_isMallSuccess(res.data)) {
        return const Success(null);
      }
      final fallback = await Request().post(
        _mallUrl('/mall-c/cart/na/sku/new'),
        queryParameters: _signedMallQuery(),
        data: {
          'itemsId': itemsId,
          'skuId': skuId,
          'shopId': shopId,
          'skuNum': count,
        },
        options: Options(
          contentType: Headers.jsonContentType,
          headers: _mallHeaders(),
        ),
      );
      if (_isMallSuccess(fallback.data)) {
        return const Success(null);
      }
      return Error(
        (res.data is Map ? res.data['message']?.toString() : null) ??
            '加入购物车失败（请先登录）',
      );
    } catch (e) {
      return Error(e.toString());
    }
  }

  static Future<LoadingState<void>> cartUpdateCount({
    required int cartId,
    required int itemsId,
    required int skuId,
    required int shopId,
    required int count,
  }) async {
    if (cartId <= 0 && (itemsId <= 0 || skuId <= 0)) {
      return const Error('缺少购物车商品标识');
    }
    try {
      final res = await Request().post(
        _mallUrl('/mall-c/cart/page/list'),
        queryParameters: _signedMallQuery({'operationType': 3}),
        data: {
          'operationType': 3,
          'shopId': shopId,
          'cartUpdateQuery': {
            'cartId': cartId,
            'itemsId': itemsId,
            'shopId': shopId,
            'skuId': skuId,
            'skuNum': count,
          },
        },
        options: Options(
          contentType: Headers.jsonContentType,
          headers: _mallHeaders(),
        ),
      );
      if (_isMallSuccess(res.data)) {
        return const Success<void>(null);
      }
      return Error(res.data?['message']?.toString() ?? '更新数量失败');
    } catch (e) {
      return Error(e.toString());
    }
  }

  static Future<LoadingState<void>> cartDelete(List<int> cartIds) async {
    try {
      final res = await Request().post(
        _mallUrl('/mall-c/cart/page/list'),
        queryParameters: _signedMallQuery({'operationType': 5}),
        data: {
          'operationType': 5,
          'deleteCartIds': cartIds,
        },
        options: Options(
          contentType: Headers.jsonContentType,
          headers: _mallHeaders(),
        ),
      );
      if (_isMallSuccess(res.data)) {
        return const Success<void>(null);
      }
      return Error(res.data?['message']?.toString() ?? '删除失败');
    } catch (e) {
      return Error(e.toString());
    }
  }

  /// 应用内多商品下单确认预览（常规 `/mall-c/cart/na/orderinfo` + 预售定金 `/mall-c/cart/na/presale`）
  static Future<LoadingState<Map<String, dynamic>>> getMultiOrderPreview({
    required List<MallCartLineItem> items,
    int addressId = 0,
    int buyerId = 0,
    int couponId = 0,
    String remark = '',
    bool isPresale = false,
    String source = 'cart',
  }) async {
    final firstShopId = items.isNotEmpty ? items.first.shopId : 0;
    final trimmedRemark = remark.trim();
    final reqBody = <String, dynamic>{
      'from': source,
      'source': source,
      'msource': source,
      'sourceType': source == 'detail' ? 1 : 2,
      'secKill': 0,
      'subStatus': 0,
      'orderId': 0,
      'shopId': firstShopId,
      'buyerId': buyerId,
      'distId': addressId,
      if (addressId > 0) 'addressId': addressId,
      if (couponId > 0) ...{
        'couponId': couponId,
        'couponUserId': couponId,
      },
      if (trimmedRemark.isNotEmpty) ...{
        'remark': trimmedRemark,
        'userRemark': trimmedRemark,
      },
      'invoiceId': 0,
      'cartOrderType': isPresale ? 2 : 0,
      'items': [
        for (final it in items)
          {
            'itemsId': it.itemsId,
            'skuId': it.skuId,
            'skuNum': it.count,
            'itemNum': it.count,
            'shopId': it.shopId,
            'cartId': it.cartId,
            'resourceId': 0,
            'resourceType': 0,
          },
      ],
    };

    Future<LoadingState<Map<String, dynamic>>> fetchEndpoint(
      String path, {
      required bool presaleFlag,
    }) async {
      final res = await Request().post(
        _mallUrl(path),
        queryParameters: _signedMallQuery(),
        data: reqBody,
        options: Options(
          contentType: Headers.jsonContentType,
          headers: _mallHeaders(),
        ),
      );
      if (res.data is Map && _isMallSuccess(res.data)) {
        final data = Map<String, dynamic>.from(_asMap(res.data['data']));
        data['_presaleMode'] = presaleFlag;
        return Success(data);
      }
      return Error(
        res.data is Map
            ? (res.data['message']?.toString() ?? '拉取订单结算预览失败')
            : '拉取订单结算预览失败',
      );
    }

    try {
      if (isPresale) {
        final preRes = await fetchEndpoint(
          '/mall-c/cart/na/presale',
          presaleFlag: true,
        );
        if (preRes is Success<Map<String, dynamic>>) {
          return preRes;
        }
      }
      final normalRes = await fetchEndpoint(
        '/mall-c/cart/na/orderinfo',
        presaleFlag: false,
      );
      if (normalRes is Success<Map<String, dynamic>>) {
        return normalRes;
      }
      if (!isPresale) {
        final fallbackPre = await fetchEndpoint(
          '/mall-c/cart/na/presale',
          presaleFlag: true,
        );
        if (fallbackPre is Success<Map<String, dynamic>>) {
          return fallbackPre;
        }
      }
      return normalRes;
    } catch (e) {
      return Error(e.toString());
    }
  }

  /// 单品下单确认预览（向后兼容调用）
  static Future<LoadingState<Map<String, dynamic>>> getOrderPreview({
    required int itemsId,
    required int skuId,
    required int count,
    int shopId = 0,
    int cartId = 0,
    int addressId = 0,
    int buyerId = 0,
    int couponId = 0,
    String remark = '',
    bool isPresale = false,
  }) => getMultiOrderPreview(
    items: [
      MallCartLineItem(
        cartId: cartId,
        itemsId: itemsId,
        skuId: skuId,
        shopId: shopId,
        title: '',
        count: count,
      ),
    ],
    addressId: addressId,
    buyerId: buyerId,
    couponId: couponId,
    remark: remark,
    isPresale: isPresale,
    source: 'detail',
  );

  /// 应用内直接提交订单（常规 `/mall-c/cart/na/ordercreate`，预售 `/mall-c/cart/na/precreate`）
  static Future<LoadingState<({int orderId, String payUrl})>> createOrder({
    required Map<String, dynamic> payload,
    bool? isPresale,
  }) async {
    final presaleMode =
        isPresale ?? (payload['_presaleMode'] == true);
    final body = Map<String, dynamic>.from(payload)..remove('_presaleMode');
    body['msource'] ??= body['source'] ?? 'mall';
    if (body['distId'] == null && body['addressId'] != null) {
      body['distId'] = body['addressId'];
    }

    Future<LoadingState<({int orderId, String payUrl})>> postCreate(
      String path,
    ) async {
      final res = await Request().post(
        _mallUrl(path),
        queryParameters: _signedMallQuery(),
        data: body,
        options: Options(
          contentType: Headers.jsonContentType,
          headers: _mallHeaders(),
        ),
      );
      if (res.data is Map && _isMallSuccess(res.data)) {
        final data = _asMap(res.data['data']);
        final orderId = MallGoodsItem.parseInt(
          data['orderId'] ?? data['order_id'],
        );
        var payUrl = (data['payUrl'] ?? data['cashierUrl'] ?? '').toString();
        if (orderId > 0 && payUrl.isEmpty) {
          final pRes = await getOrderPayInfo(orderId);
          if (pRes case Success(:final response)) {
            payUrl = response;
          }
        }
        return Success((orderId: orderId, payUrl: payUrl));
      }
      return Error(
        res.data is Map
            ? (res.data['message']?.toString() ?? '下单失败，可尝试网页收银台下单')
            : '下单失败，可尝试网页收银台下单',
      );
    }

    try {
      final primaryPath =
          presaleMode ? '/mall-c/cart/na/precreate' : '/mall-c/cart/na/ordercreate';
      final primary = await postCreate(primaryPath);
      if (primary is Success) return primary;
      if (!presaleMode) {
        final pre = await postCreate('/mall-c/cart/na/precreate');
        if (pre is Success) return pre;
      }
      return primary;
    } catch (e) {
      return Error(e.toString());
    }
  }

  /// 读取订单支付收银台链接（`/mall-c/order/payinfo`）
  static Future<LoadingState<String>> getOrderPayInfo(int orderId) async {
    try {
      final res = await Request().get(
        _mallUrl('/mall-c/order/payinfo'),
        queryParameters: _signedMallQuery({
          'orderId': orderId,
          'orderType': 0,
          'msource': 'mall',
          'deviceType': 2,
        }),
        options: Options(headers: _mallHeaders()),
      );
      if (res.data is Map && _isMallSuccess(res.data)) {
        final data = _asMap(res.data['data']);
        final payParam = _asMap(data['payParam']);
        final url = (data['payUrl'] ??
                data['cashierUrl'] ??
                data['url'] ??
                data['jumpUrl'] ??
                payParam['url'] ??
                'https://mall.bilibili.com/neul-next/index.html?page=mall-trade_orderdetail&orderId=$orderId')
            .toString();
        return Success(url);
      }
      return Error(res.data?['message']?.toString() ?? '获取支付信息失败');
    } catch (e) {
      return Error(e.toString());
    }
  }

  /// 会员购订单列表（对齐 APK `rm2/a.java`：0-indexed `pageNum`，支持关键词检索与 `/mall-c/orderlist/get` 兜底）
  static Future<LoadingState<List<MallOrderItem>>> orderList({
    int status = 0,
    int pageNum = 0,
    int pageSize = 20,
    String keyword = '',
  }) async {
    List<MallOrderItem> parseOrders(dynamic data) {
      final dataMap = _asMap(data);
      final voMap = _asMap(dataMap['vo']);
      final rawList = data is List
          ? data
          : (dataMap['list'] ??
                dataMap['orders'] ??
                voMap['list'] ??
                voMap['orders'] ??
                const []);
      final out = <MallOrderItem>[];
      if (rawList is List) {
        for (final e in rawList) {
          if (e is Map) {
            out.add(MallOrderItem.fromJson(e.cast<String, dynamic>()));
          }
        }
      }
      return out;
    }

    try {
      if (!Accounts.main.isLogin) {
        return const Error('请先登录账号查看会员购订单');
      }
      final kw = keyword.trim();
      final res = await Request().get(
        '${HttpString.showBaseUrl}/api/ticket/ordercenter/list',
        queryParameters: _signedMallQuery({
          'status': status,
          'pageNum': pageNum,
          'pageSize': pageSize,
          'customer': 0,
          'order_type': 0,
          'keyword': kw,
          'evaluate': 0,
        }),
        options: Options(headers: _mallHeaders()),
      );
      if (res.data is Map && _isMallSuccess(res.data)) {
        return Success(parseOrders(res.data['data']));
      }

      final fallback = await Request().get(
        _mallUrl('/mall-c/orderlist/get'),
        queryParameters: _signedMallQuery({
          'status': status,
          'pageNum': pageNum,
          'pageSize': pageSize,
          if (kw.isNotEmpty) 'keyword': kw,
        }),
        options: Options(headers: _mallHeaders()),
      );
      if (fallback.data is Map && _isMallSuccess(fallback.data)) {
        return Success(parseOrders(fallback.data['data']));
      }

      final primaryCode = res.data is Map ? res.data['code'] : null;
      final fallbackCode = fallback.data is Map ? fallback.data['code'] : null;
      if (primaryCode == 80150300 ||
          primaryCode == -101 ||
          fallbackCode == 80150300 ||
          fallbackCode == -101) {
        return const Error('登录状态失效，请重新登录查看订单');
      }
      final fallbackMsg = fallback.data is Map
          ? fallback.data['message']?.toString()
          : null;
      final primaryMsg = res.data is Map
          ? res.data['message']?.toString()
          : null;
      return Error(
        (fallbackMsg != null && fallbackMsg.isNotEmpty)
            ? fallbackMsg
            : (primaryMsg != null && primaryMsg.isNotEmpty)
            ? primaryMsg
            : '获取订单失败',
      );
    } catch (e) {
      return Error(e.toString());
    }
  }

  /// 读取单个订单详情与数字附件列表（`skuList[].virtualSkuList[].downLoadUrl`）
  static Future<LoadingState<MallOrderDetailData>> getOrderDetail(
    int orderId,
  ) async {
    try {
      final res = await Request().get(
        _mallUrl('/mall-c/order/detail'),
        queryParameters: _signedMallQuery({
          'orderId': orderId,
          'msource': 'mall',
        }),
        options: Options(headers: _mallHeaders()),
      );
      if (res.data is Map && _isMallSuccess(res.data)) {
        final data = _asMap(res.data['data']);
        return Success(MallOrderDetailData.fromJson(data));
      }
      return Error(res.data?['message']?.toString() ?? '获取订单详情失败');
    } catch (e) {
      return Error(e.toString());
    }
  }

  /// 确认收货（对齐 APK `OrderApiService.java` -> `@GET /mall-c/order/confirm`）
  static Future<LoadingState<void>> confirmOrderReceipt(int orderId) async {
    try {
      final res = await Request().get(
        _mallUrl('/mall-c/order/confirm'),
        queryParameters: _signedMallQuery({'orderId': orderId}),
        options: Options(headers: _mallHeaders()),
      );
      if (_isMallSuccess(res.data)) {
        return const Success<void>(null);
      }
      return Error(res.data?['message']?.toString() ?? '确认收货失败');
    } catch (e) {
      return Error(e.toString());
    }
  }

  /// 取消未支付订单（APK `@GET /mall-c/order/detail/cancel`）
  static Future<LoadingState<void>> cancelOrder(int orderId) async {
    try {
      final res = await Request().get(
        _mallUrl('/mall-c/order/detail/cancel'),
        queryParameters: _signedMallQuery({'orderId': orderId}),
        options: Options(headers: _mallHeaders()),
      );
      if (_isMallSuccess(res.data)) {
        return const Success<void>(null);
      }
      return Error(res.data?['message']?.toString() ?? '取消订单失败');
    } catch (e) {
      return Error(e.toString());
    }
  }

  /// 删除历史订单（APK `@GET /mall-c/order/delete`）
  static Future<LoadingState<void>> deleteOrder(int orderId) async {
    try {
      final res = await Request().get(
        _mallUrl('/mall-c/order/delete'),
        queryParameters: _signedMallQuery({'orderId': orderId}),
        options: Options(headers: _mallHeaders()),
      );
      if (_isMallSuccess(res.data)) {
        return const Success<void>(null);
      }
      return Error(res.data?['message']?.toString() ?? '删除订单失败');
    } catch (e) {
      return Error(e.toString());
    }
  }

  /// 延长收货（APK `@GET /mall-c/order/delay`）
  static Future<LoadingState<void>> delayOrderReceipt(int orderId) async {
    try {
      final res = await Request().get(
        _mallUrl('/mall-c/order/delay'),
        queryParameters: _signedMallQuery({'orderId': orderId}),
        options: Options(headers: _mallHeaders()),
      );
      if (_isMallSuccess(res.data)) {
        return const Success<void>(null);
      }
      return Error(res.data?['message']?.toString() ?? '延长收货失败');
    } catch (e) {
      return Error(e.toString());
    }
  }

  /// 查询订单实时物流轨迹（`@GET /mall-c/order/express/detail` + 兜底 `/mall-dayu/mall-trade/order/express/infoByOrder`）
  static Future<LoadingState<List<MallExpressInfo>>> getOrderExpress(
    int orderId,
  ) async {
    try {
      final res = await Request().get(
        _mallUrl('/mall-c/order/express/detail'),
        queryParameters: _signedMallQuery({'orderId': orderId}),
        options: Options(headers: _mallHeaders()),
      );
      if (res.data is Map && _isMallSuccess(res.data)) {
        final data = res.data['data'];
        if (data is List) {
          return Success([
            for (final e in data.whereType<Map>())
              MallExpressInfo.fromJson(e.cast<String, dynamic>()),
          ]);
        }
        if (data is Map) {
          return Success([
            MallExpressInfo.fromJson(data.cast<String, dynamic>()),
          ]);
        }
      }
      final dayu = await Request().post(
        _mallUrl('/mall-dayu/mall-trade/order/express/infoByOrder'),
        queryParameters: _signedMallQuery(),
        data: {'orderId': orderId},
        options: Options(
          contentType: Headers.jsonContentType,
          headers: _mallHeaders(),
        ),
      );
      if (dayu.data is Map && _isMallSuccess(dayu.data)) {
        final d = dayu.data['data'];
        if (d is Map && d['expressList'] is List) {
          return Success([
            for (final e in (d['expressList'] as List).whereType<Map>())
              MallExpressInfo.fromJson(e.cast<String, dynamic>()),
          ]);
        }
        if (d is Map) {
          return Success([
            MallExpressInfo.fromJson(d.cast<String, dynamic>()),
          ]);
        }
      }
      return Error(res.data?['message']?.toString() ?? '暂无物流轨迹信息');
    } catch (e) {
      return Error(e.toString());
    }
  }

  /// 异步下单结果轮询（APK `@GET /mall-gateway/async/order/result/query`）
  static Future<LoadingState<Map<String, dynamic>>> pollOrderResult(
    int orderId,
  ) async {
    try {
      final res = await Request().get(
        _mallUrl('/mall-gateway/async/order/result/query'),
        queryParameters: _signedMallQuery({'orderId': orderId}),
        options: Options(headers: _mallHeaders()),
      );
      if (res.data is Map && _isMallSuccess(res.data)) {
        return Success(Map<String, dynamic>.from(_asMap(res.data['data'])));
      }
      return Error(res.data?['message']?.toString() ?? '查询订单状态失败');
    } catch (e) {
      return Error(e.toString());
    }
  }

  /// 最多轮询 3 次直到异步建单进入确定状态，避免单次瞬时态未落库
  static Future<LoadingState<Map<String, dynamic>>> pollOrderResultUntilReady(
    int orderId, {
    int maxAttempts = 3,
    Duration interval = const Duration(milliseconds: 450),
  }) async {
    LoadingState<Map<String, dynamic>> last = const Error('查询订单状态失败');
    for (int i = 0; i < maxAttempts; i++) {
      last = await pollOrderResult(orderId);
      if (last case Success(:final response)) {
        final status = response['status'] ?? response['orderStatus'];
        final payUrl = response['payUrl']?.toString() ?? '';
        if (payUrl.isNotEmpty ||
            (status != null && status.toString() != '0')) {
          return last;
        }
      }
      if (i + 1 < maxAttempts) {
        await Future<void>.delayed(interval);
      }
    }
    return last;
  }

  /// 领取优惠券（APK `@POST /mall-marketing-c/coupon/receivecoupon`）
  static Future<LoadingState<void>> receiveCoupon({
    required String sourceId,
    required String sourceAuthorityId,
  }) async {
    try {
      final res = await Request().post(
        _mallUrl('/mall-marketing-c/coupon/receivecoupon'),
        queryParameters: _signedMallQuery(),
        data: {
          'sourceId': sourceId,
          'sourceAuthorityId': sourceAuthorityId,
        },
        options: Options(
          contentType: Headers.jsonContentType,
          headers: _mallHeaders(),
        ),
      );
      if (_isMallSuccess(res.data)) {
        return const Success<void>(null);
      }
      return Error(res.data?['message']?.toString() ?? '领取优惠券失败');
    } catch (e) {
      return Error(e.toString());
    }
  }

  /// 收货地址列表（APK `AddressApiService`: `GET https://show.bilibili.com/api/ticket/addrinfo/list`）
  static Future<LoadingState<List<MallAddressItem>>> addressList() async {
    try {
      final res = await Request().get(
        '${HttpString.showBaseUrl}/api/ticket/addrinfo/list',
        queryParameters: _signedMallQuery(),
        options: Options(headers: _mallHeaders()),
      );
      if (res.data is Map && _isMallSuccess(res.data)) {
        final data = res.data['data'];
        final rawList = data is List
            ? data
            : (_asMap(data)['list'] ?? _asMap(data)['addrs'] ?? const []);
        return Success([
          if (rawList is List)
            for (final e in rawList.whereType<Map>())
              MallAddressItem.fromJson(e.cast<String, dynamic>()),
        ]);
      }
      return Error(res.data?['message']?.toString() ?? '获取收货地址失败');
    } catch (e) {
      return Error(e.toString());
    }
  }

  /// 全国省市区编码树（APK `@GET https://show.bilibili.com/api/ticket/district/dl`）
  static Future<LoadingState<List<MallDistrictNode>>> districtList() async {
    try {
      final res = await Request().get(
        '${HttpString.showBaseUrl}/api/ticket/district/dl',
        queryParameters: _signedMallQuery(),
        options: Options(headers: _mallHeaders()),
      );
      if (res.data is Map && _isMallSuccess(res.data)) {
        final data = res.data['data'];
        final rawList = data is List
            ? data
            : (_asMap(data)['list'] ?? _asMap(data)['districts'] ?? const []);
        return Success([
          if (rawList is List)
            for (final e in rawList.whereType<Map>())
              MallDistrictNode.fromJson(e.cast<String, dynamic>()),
        ]);
      }
      return Error(res.data?['message']?.toString() ?? '获取省市区数据失败');
    } catch (e) {
      return Error(e.toString());
    }
  }

  /// 新建或修改收货地址（`/api/ticket/addrinfo/create` | `/api/ticket/addrinfo/update`）
  static Future<LoadingState<int>> saveAddress({
    int? id,
    required String name,
    required String phone,
    required int provId,
    required int cityId,
    required int areaId,
    required String addr,
    bool isDefault = false,
  }) async {
    try {
      final isUpdate = id != null && id > 0;
      final res = await Request().post(
        '${HttpString.showBaseUrl}${isUpdate ? '/api/ticket/addrinfo/update' : '/api/ticket/addrinfo/create'}',
        queryParameters: _signedMallQuery(),
        data: {
          if (isUpdate) 'id': id,
          'name': name.trim(),
          'phone': phone.trim(),
          'prov_id': provId,
          'city_id': cityId,
          'area_id': areaId,
          'provId': provId,
          'cityId': cityId,
          'areaId': areaId,
          'addr': addr.trim(),
          'def': isDefault ? 1 : 0,
        },
        options: Options(
          contentType: Headers.jsonContentType,
          headers: _mallHeaders(),
        ),
      );
      if (_isMallSuccess(res.data)) {
        final createId = MallGoodsItem.parseInt(
          _asMap(res.data['data'])['createId'] ?? _asMap(res.data['data'])['id'],
          id ?? 0,
        );
        return Success(createId);
      }
      return Error(res.data?['message']?.toString() ?? '保存收货地址失败');
    } catch (e) {
      return Error(e.toString());
    }
  }

  /// 删除收货地址（`/api/ticket/addrinfo/delete`）
  static Future<LoadingState<void>> deleteAddress(int id) async {
    try {
      final res = await Request().post(
        '${HttpString.showBaseUrl}/api/ticket/addrinfo/delete',
        queryParameters: _signedMallQuery(),
        data: {'id': id},
        options: Options(
          contentType: Headers.jsonContentType,
          headers: _mallHeaders(),
        ),
      );
      if (_isMallSuccess(res.data)) {
        return const Success<void>(null);
      }
      return Error(res.data?['message']?.toString() ?? '删除收货地址失败');
    } catch (e) {
      return Error(e.toString());
    }
  }

  /// 实名购买人列表（APK `BuyerApiService`: `GET https://show.bilibili.com/api/ticket/buyerinfo/list`）
  static Future<LoadingState<List<MallBuyerItem>>> buyerList({
    String src = 'mall',
  }) async {
    try {
      final res = await Request().get(
        '${HttpString.showBaseUrl}/api/ticket/buyerinfo/list',
        queryParameters: _signedMallQuery({'src': src}),
        options: Options(headers: _mallHeaders()),
      );
      if (res.data is Map && _isMallSuccess(res.data)) {
        final data = res.data['data'];
        final rawList = data is List
            ? data
            : (_asMap(data)['list'] ?? const []);
        return Success([
          if (rawList is List)
            for (final e in rawList.whereType<Map>())
              MallBuyerItem.fromJson(e.cast<String, dynamic>()),
        ]);
      }
      return Error(res.data?['message']?.toString() ?? '获取购买人信息失败');
    } catch (e) {
      return Error(e.toString());
    }
  }

  /// 新增或修改购买人（`/api/ticket/buyerinfo/add` | `/api/ticket/buyerinfo/update`）
  static Future<LoadingState<void>> saveBuyer({
    int? id,
    required String name,
    int idType = 0,
    required String idCard,
    required String tel,
    bool isDefault = false,
  }) async {
    try {
      final isUpdate = id != null && id > 0;
      final res = await Request().post(
        '${HttpString.showBaseUrl}${isUpdate ? '/api/ticket/buyerinfo/update' : '/api/ticket/buyerinfo/add'}',
        queryParameters: _signedMallQuery(),
        data: {
          if (isUpdate) 'id': id,
          'name': name.trim(),
          'idType': idType,
          'idCard': idCard.trim(),
          'tel': tel.trim(),
          'def': isDefault ? 1 : 0,
          'src': 'mall',
        },
        options: Options(
          contentType: Headers.jsonContentType,
          headers: _mallHeaders(),
        ),
      );
      if (_isMallSuccess(res.data)) {
        return const Success<void>(null);
      }
      return Error(res.data?['message']?.toString() ?? '保存购买人失败');
    } catch (e) {
      return Error(e.toString());
    }
  }

  /// 删除购买人（`/api/ticket/buyerinfo/delete?id=`）
  static Future<LoadingState<void>> deleteBuyer(int id) async {
    try {
      final res = await Request().post(
        '${HttpString.showBaseUrl}/api/ticket/buyerinfo/delete',
        queryParameters: _signedMallQuery({'id': id}),
        options: Options(headers: _mallHeaders()),
      );
      if (_isMallSuccess(res.data)) {
        return const Success<void>(null);
      }
      return Error(res.data?['message']?.toString() ?? '删除购买人失败');
    } catch (e) {
      return Error(e.toString());
    }
  }

  /// 下载小店/工坊提供的数据与数字资源附件至本地应用目录（并自动对接文件管家）
  static Future<LoadingState<String>> downloadAttachment(
    MallFileAttachment attachment, {
    void Function(int received, int total)? onProgress,
  }) async {
    final url = attachment.url.trim();
    if (url.isEmpty) {
      return const Error('该附件暂未提供可下载链接');
    }
    try {
      final dir = Directory(p.join(appSupportDirPath, 'mall_attachments'));
      if (!dir.existsSync()) {
        dir.createSync(recursive: true);
      }
      final uri = Uri.tryParse(url);
      final uriName = uri != null && uri.pathSegments.isNotEmpty
          ? uri.pathSegments.last
          : '';
      final ext = p.extension(uriName).isNotEmpty
          ? p.extension(uriName)
          : (attachment.fileType.isNotEmpty ? '.${attachment.fileType}' : '');
      final safeBase = attachment.name
          .replaceAll(RegExp(r'[\\/:*?"<>|]+'), '_')
          .trim();
      final finalName = safeBase.endsWith(ext) || ext.isEmpty
          ? (safeBase.isEmpty
                ? 'attachment_${DateTime.now().millisecondsSinceEpoch}$ext'
                : safeBase)
          : '$safeBase$ext';
      final savePath = p.join(dir.path, finalName);
      final res = await Request.dio.download(
        url,
        savePath,
        onReceiveProgress: onProgress,
        options: Options(headers: _mallHeaders()),
      );
      final code = res.statusCode ?? 0;
      if (code >= 200 && code < 400 && File(savePath).existsSync()) {
        return Success(savePath);
      }
      return Error('下载返回状态码 $code');
    } catch (e) {
      return Error('下载附件失败: $e');
    }
  }

  /// 生成官方商城短链（`/mall-c-search/short/link/get`）
  static Future<String?> getShortLink(String originUrl) async {
    try {
      final res = await Request().get(
        _mallUrl('/mall-c-search/short/link/get'),
        queryParameters: _signedMallQuery({'originUrl': originUrl}),
        options: Options(headers: _mallHeaders()),
      );
      if (res.data is Map && res.data['code'] == 0) {
        return res.data['data']?['shortUrl']?.toString();
      }
    } catch (_) {}
    return null;
  }

  /// 一起看片单分类标签（`/pgc/freya/page/tab?type=1`）
  static Future<LoadingState<List<FreyaTabItem>>> freyaPageTabs({
    int type = 1,
  }) async {
    try {
      final res = await Request().get(
        '${HttpString.apiBaseUrl}/pgc/freya/page/tab',
        queryParameters: {'type': type},
      );
      if (res.data is Map && res.data['code'] == 0) {
        final raw = res.data['data'];
        final out = <FreyaTabItem>[];
        if (raw is List) {
          for (final e in raw) {
            if (e is Map) {
              out.add(FreyaTabItem.fromJson(e.cast<String, dynamic>()));
            }
          }
        }
        return Success(out);
      }
      return Error(
        res.data is Map
            ? (res.data['message']?.toString() ?? '获取放映厅分类失败')
            : '获取放映厅分类失败',
      );
    } catch (e) {
      return Error(e.toString());
    }
  }

  /// 一起看片单选片推荐（`/pgc/freya/page/choose`）
  static Future<LoadingState<List<FreyaMovieItem>>> freyaChooseMovies({
    int? tabType,
    int pageNo = 1,
    int pageSize = 12,
  }) async {
    try {
      final res = await Request().get(
        '${HttpString.apiBaseUrl}/pgc/freya/page/choose',
        queryParameters: {
          if (tabType != null && tabType > 0) 'tab_type': tabType,
          'page_no': pageNo,
          'page_size': pageSize,
        },
      );
      if (res.data is Map && res.data['code'] == 0) {
        final items = res.data['data']?['items'];
        final out = <FreyaMovieItem>[];
        if (items is List) {
          for (final e in items) {
            if (e is Map) {
              out.add(FreyaMovieItem.fromJson(e.cast<String, dynamic>()));
            }
          }
        }
        return Success(out);
      }
      return Error(
        res.data is Map
            ? (res.data['message']?.toString() ?? '获取放映厅片单失败')
            : '获取放映厅片单失败',
      );
    } catch (e) {
      return Error(e.toString());
    }
  }

  /// 一起看片源搜索（`/pgc/season/freya/search`）
  static Future<LoadingState<List<FreyaMovieItem>>> freyaSearchMovies({
    required String keyword,
    int pageNo = 1,
    int pageSize = 12,
  }) async {
    try {
      final res = await Request().get(
        '${HttpString.apiBaseUrl}/pgc/season/freya/search',
        queryParameters: {
          'keyword': keyword.trim(),
          'page_no': pageNo,
          'page_size': pageSize,
        },
      );
      if (res.data is Map && res.data['code'] == 0) {
        final items = res.data['data']?['items'];
        final out = <FreyaMovieItem>[];
        if (items is List) {
          for (final e in items) {
            if (e is Map) {
              out.add(FreyaMovieItem.fromJson(e.cast<String, dynamic>()));
            }
          }
        }
        return Success(out);
      }
      return Error(
        res.data is Map
            ? (res.data['message']?.toString() ?? '搜索放映厅片源失败')
            : '搜索放映厅片源失败',
      );
    } catch (e) {
      return Error(e.toString());
    }
  }

  /// 一起看房间状态（`/pgc/freya/room/info`）
  static Future<LoadingState<TogetherWatchRoomInfo>> getTogetherRoomInfo(
    int roomId,
  ) async {
    try {
      final res = await Request().get(
        '${HttpString.apiBaseUrl}/pgc/freya/room/info',
        queryParameters: {'room_id': roomId},
      );
      if (res.data is Map && res.data['code'] == 0 && res.data['data'] is Map) {
        return Success(
          TogetherWatchRoomInfo.fromJson(
            (res.data['data'] as Map).cast<String, dynamic>(),
          ),
        );
      }
      return Error(
        res.data is Map
            ? (res.data['message']?.toString() ?? '获取放映室信息失败')
            : '获取放映室信息失败',
      );
    } catch (e) {
      return Error(e.toString());
    }
  }

  /// 创建一起看放映厅房间（`/pgc/freya/room/create`）
  static Future<LoadingState<int>> createTogetherRoom({
    required int seasonId,
    required int episodeId,
    bool isOpen = false,
  }) async {
    try {
      final res = await Request().post(
        '${HttpString.apiBaseUrl}/pgc/freya/room/create',
        data: {
          'season_id': seasonId,
          'episode_id': episodeId,
          'room_type': isOpen ? 1 : 0,
        },
        options: Options(contentType: Headers.formUrlEncodedContentType),
      );
      if (res.data is Map && res.data['code'] == 0 && res.data['data'] is Map) {
        final roomId = MallGoodsItem.parseInt(res.data['data']['room_id']);
        if (roomId > 0) return Success(roomId);
      }
      return Error(
        res.data is Map
            ? (res.data['message']?.toString() ?? '创建放映室失败（请确认已登录且有大会员权限）')
            : '创建放映室失败',
      );
    } catch (e) {
      return Error(e.toString());
    }
  }

  /// 上报官方分享计数（`/x/web-interface/share/add`）
  static Future<void> reportShareStat({int? aid, String? bvid}) async {
    if ((aid == null || aid <= 0) && (bvid == null || bvid.isEmpty)) return;
    try {
      await Request().post(
        '${HttpString.apiBaseUrl}/x/web-interface/share/add',
        data: {
          if (aid != null && aid > 0) 'aid': aid,
          if (bvid != null && bvid.isNotEmpty) 'bvid': bvid,
          if (Accounts.main.csrf.isNotEmpty) 'csrf': Accounts.main.csrf,
        },
        options: Options(contentType: Headers.formUrlEncodedContentType),
      );
    } catch (_) {}
  }
}
