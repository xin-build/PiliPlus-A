import 'package:PiliPlus/http/api.dart';
import 'package:PiliPlus/http/init.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/models_new/space_garb/garb.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/app_sign.dart';
import 'package:dio/dio.dart';

abstract final class GarbHttp {
  static Map<String, dynamic> _signedParams(Map<String, dynamic> raw) {
    final account = Accounts.main;
    final accessKey = account.isLogin ? account.accessKey : null;
    final params = <String, dynamic>{
      if (accessKey != null && accessKey.isNotEmpty) 'access_key': accessKey,
      ...raw,
    };
    AppSign.appSign(params);
    return params;
  }

  static Future<LoadingState<SpaceGarbListData>> spaceGarbList({
    required int mid,
    int page = 1,
    int pageSize = 20,
  }) async {
    final res = await Request().get(
      Api.spaceGarbList,
      queryParameters: _signedParams(<String, dynamic>{
        'vmid': mid.toString(),
        'ps': pageSize,
        'pn': page,
      }),
    );
    if (res.data is Map && res.data['code'] == 0) {
      final data = res.data['data'];
      if (data is Map<String, dynamic>) {
        return Success(SpaceGarbListData.fromJson(data));
      }
      return Success(SpaceGarbListData());
    }
    return Error(
      res.data is Map ? res.data['message']?.toString() : res.data.toString(),
    );
  }

  static Future<LoadingState<SpaceGarbDetail>> spaceGarbDetail({
    required int mid,
    required String garbId,
    required String imageId,
  }) async {
    final res = await Request().get(
      Api.spaceGarbDetail,
      queryParameters: _signedParams(<String, dynamic>{
        'vmid': mid.toString(),
        'garb_id': garbId,
        'image_id': imageId,
      }),
    );
    if (res.data is Map && res.data['code'] == 0) {
      final data = res.data['data'];
      if (data is Map<String, dynamic>) {
        return Success(SpaceGarbDetail.fromJson(data));
      }
      return const Error('装扮详情为空');
    }
    return Error(
      res.data is Map ? res.data['message']?.toString() : res.data.toString(),
    );
  }

  static Future<LoadingState<void>> dressSpaceGarb({
    required String garbId,
    required String imageId,
  }) async {
    final params = _signedParams(<String, dynamic>{
      'garb_id': garbId,
      'image_id': imageId,
    });
    final res = await Request().post(
      Api.spaceGarbDress,
      data: params,
      options: Options(contentType: Headers.formUrlEncodedContentType),
    );
    if (res.data is Map && res.data['code'] == 0) {
      return const Success(null);
    }
    return Error(
      res.data is Map ? res.data['message']?.toString() : res.data.toString(),
    );
  }

  static Future<LoadingState<void>> takeOffSpaceGarb() async {
    final params = _signedParams(<String, dynamic>{});
    final res = await Request().post(
      Api.spaceGarbTakeOff,
      data: params,
      options: Options(contentType: Headers.formUrlEncodedContentType),
    );
    if (res.data is Map && res.data['code'] == 0) {
      return const Success(null);
    }
    return Error(
      res.data is Map ? res.data['message']?.toString() : res.data.toString(),
    );
  }
}
