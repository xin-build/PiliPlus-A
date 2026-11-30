import 'dart:convert' show jsonEncode;

import 'package:PiliPlus/http/api.dart';
import 'package:PiliPlus/http/init.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/http/mall.dart';
import 'package:PiliPlus/models_new/mall/mall_models.dart';
import 'package:PiliPlus/models_new/workshop/workshop_good.dart';
import 'package:PiliPlus/models_new/workshop/workshop_square.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/app_sign.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:dio/dio.dart';

abstract final class WorkshopHttp {
  static const int _mallBuild = 8430300;
  static const int _appVersionCode = 8090300;

  static String safeBuvid() {
    try {
      return Pref.buvid;
    } catch (_) {
      return 'XY00000000000000000000000000000000000';
    }
  }

  static Map<String, dynamic> buildMallQueryParams([
    Map<String, dynamic>? extra,
  ]) {
    final account = Accounts.main;
    final accessKey = account.isLogin ? account.accessKey : null;
    final params = <String, dynamic>{
      if (accessKey != null && accessKey.isNotEmpty) 'access_key': accessKey,
      'actionKey': 'appkey',
      'brand': 'google',
      'build': _mallBuild,
      'buvid': safeBuvid(),
      'mVersion': '1',
      'mallVersion': _mallBuild,
      'mobi_app': 'android',
      'platform': 'android',
      'tribeVersion': _mallBuild,
      if (extra != null) ...extra,
    };
    params
      ..remove('sign')
      ..remove('ts');
    AppSign.appSign(params);
    return params;
  }

  static Map<String, dynamic> buildTab3Payload({
    Map<String, dynamic>? extra,
  }) {
    final account = Accounts.main;
    final mid = account.isLogin ? account.mid : null;
    return <String, dynamic>{
      'ctime': DateTime.now().millisecondsSinceEpoch,
      'deviceInfo': <String, dynamic>{
        'FROMSPMID': '',
        'SPMID': 'mall.electronic.0.0',
        'PLATFORM': 3,
        'OS': 'android',
        'NETWORK': 'wifi',
        'version_code': _appVersionCode,
        if (mid != null && mid > 0) 'MID': mid.toString(),
      },
      ...?extra,
    };
  }

  static int resolveSourceInt(String rawSource) {
    final trimmed = rawSource.trim();
    return int.tryParse(trimmed) ??
        WorkshopTabItem.sourceIntFromUrl(trimmed) ??
        903;
  }

  static Future<LoadingState<WorkshopGoodsData>> favWorkshopGoods({
    required int page,
    int pageSize = 10,
    String network = 'wifi',
  }) async {
    try {
      final res = await Request().post(
        Api.workshopFavList,
        queryParameters: buildMallQueryParams(),
        data: jsonEncode(<String, dynamic>{
          'pageNum': page,
          'pageSize': pageSize,
          'network': network,
        }),
        options: Options(contentType: Headers.jsonContentType),
      );
      if (res.data is Map && res.data['code'] == 0) {
        final data = res.data['data'];
        if (data is Map<String, dynamic>) {
          return Success(WorkshopGoodsData.fromJson(data));
        }
        return Success(WorkshopGoodsData());
      }
      return Error(
        res.data is Map ? res.data['message']?.toString() : res.data.toString(),
      );
    } catch (e) {
      return Error(e.toString());
    }
  }

  static int? parseItemsId(String? rawUrl) {
    if (rawUrl == null || rawUrl.isEmpty) return null;
    final uri = Uri.tryParse(rawUrl);
    if (uri != null) {
      final direct = int.tryParse(uri.queryParameters['itemsId'] ?? '');
      if (direct != null && direct > 0) return direct;
      final itemId = int.tryParse(uri.queryParameters['itemId'] ?? '');
      if (itemId != null && itemId > 0) return itemId;
      final nested = uri.queryParameters['url'];
      if (nested != null && nested.isNotEmpty) {
        final inner = parseItemsId(nested);
        if (inner != null && inner > 0) return inner;
      }
    }
    final reg = RegExp(r'itemsId=(\d+)').firstMatch(rawUrl);
    final parsed = reg != null ? int.tryParse(reg.group(1)!) : null;
    return parsed != null && parsed > 0 ? parsed : null;
  }

  static int? parseShopId(String? rawUrl) {
    if (rawUrl == null || rawUrl.isEmpty) return null;
    final uri = Uri.tryParse(rawUrl);
    if (uri != null) {
      final direct = int.tryParse(uri.queryParameters['shopId'] ?? '');
      if (direct != null && direct > 0) return direct;
      final nested = uri.queryParameters['url'];
      if (nested != null && nested.isNotEmpty) {
        final inner = parseShopId(nested);
        if (inner != null && inner > 0) return inner;
      }
    }
    final reg = RegExp(r'shopId=(\d+)').firstMatch(rawUrl);
    final parsed = reg != null ? int.tryParse(reg.group(1)!) : null;
    return parsed != null && parsed > 0 ? parsed : null;
  }

  static Future<LoadingState<void>> addWorkshopFav({
    required int itemsId,
    String favType = '1',
  }) => setWorkshopFav(itemsId: itemsId, fav: true, favType: favType);

  static Future<LoadingState<void>> cancelWorkshopFav({
    required int itemsId,
    String favType = '2',
  }) => setWorkshopFav(itemsId: itemsId, fav: false, favType: favType);

  static Future<LoadingState<void>> setWorkshopFav({
    required int itemsId,
    required bool fav,
    String? favType,
  }) async {
    try {
      final resolvedFavType = favType ?? (fav ? '1' : '2');
      final res = await Request().post(
        Api.workshopFavSet,
        queryParameters: buildMallQueryParams(),
        data: jsonEncode(<String, dynamic>{
          'favType': resolvedFavType,
          'itemsId': itemsId,
        }),
        options: Options(contentType: Headers.jsonContentType),
      );
      if (res.data is Map && res.data['code'] == 0) {
        return const Success(null);
      }
      return Error(
        res.data is Map ? res.data['message']?.toString() : res.data.toString(),
      );
    } catch (e) {
      return Error(e.toString());
    }
  }

  /// 在线搜索工坊 / 会员购商品（复用签名后的官方全站搜索接口）
  static Future<LoadingState<List<MallGoodsItem>>> searchWorkshopGoods({
    required String keyword,
    int page = 1,
    int pageSize = 20,
    String sortType = 'totalrank',
  }) => MallHttp.searchGoods(
    keyword: keyword,
    page: page,
    pageSize: pageSize,
    sortType: sortType,
  );

  static Future<LoadingState<WorkshopTabListData>> selectTabs({
    String? selectedSource,
  }) async {
    try {
      final selectedInt = selectedSource != null
          ? resolveSourceInt(selectedSource)
          : null;
      final res = await Request().post(
        Api.workshopSelectTab,
        queryParameters: buildMallQueryParams(),
        data: jsonEncode(
          buildTab3Payload(
            extra: selectedInt == null
                ? null
                : <String, dynamic>{'selectedSource': selectedInt},
          ),
        ),
        options: Options(contentType: Headers.jsonContentType),
      );
      if (res.data is Map && res.data['code'] == 0) {
        final data = res.data['data'];
        if (data is Map<String, dynamic>) {
          return Success(WorkshopTabListData.fromJson(data));
        }
        return Success(
          WorkshopTabListData(navigateTabs: WorkshopTabItem.defaults),
        );
      }
      return Error(
        res.data is Map ? res.data['message']?.toString() : res.data.toString(),
      );
    } catch (e) {
      return Error(e.toString());
    }
  }

  static Future<LoadingState<WorkshopSquarePageData>> squareFeeds({
    required String source,
    String? subSource,
    required int brush,
    bool isRefresh = true,
  }) async {
    try {
      final sourceInt = resolveSourceInt(source);
      final subSourceInt = subSource == null || subSource.trim().isEmpty
          ? null
          : int.tryParse(subSource.trim());
      final res = await Request().post(
        Api.workshopHomeIndex,
        queryParameters: buildMallQueryParams(),
        data: jsonEncode(
          buildTab3Payload(
            extra: <String, dynamic>{
              'refresh': isRefresh ? 2 : 1,
              'brush': brush.clamp(1, 1000),
              'source': sourceInt,
              if (subSourceInt != null) 'subSource': subSourceInt,
            },
          ),
        ),
        options: Options(contentType: Headers.jsonContentType),
      );
      if (res.data is Map && res.data['code'] == 0) {
        final data = res.data['data'];
        if (data is Map<String, dynamic>) {
          return Success(WorkshopSquarePageData.fromJson(data));
        }
        return Success(WorkshopSquarePageData());
      }
      return Error(
        res.data is Map ? res.data['message']?.toString() : res.data.toString(),
      );
    } catch (e) {
      return Error(e.toString());
    }
  }
}
