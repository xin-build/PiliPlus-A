import 'dart:convert' show jsonEncode;
import 'dart:io' show File;

import 'package:PiliPlus/common/constants.dart';
import 'package:PiliPlus/http/constants.dart';
import 'package:PiliPlus/http/init.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/models_new/creator/creator_models.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/app_sign.dart';
import 'package:dio/dio.dart';

/// 创作中心 & 稿件投稿/编辑 API（基于 Bilibili Android v8.9.0 `UpperCenterApiService` & `ArchiveApiService`）
abstract final class CreatorHttp {
  static const String _base = HttpString.memberBaseUrl;
  static const int _appBuild = 8090300;

  static Options _memberOptions() => Options(
        headers: {
          'user-agent': Constants.userAgentApp,
          'referer': '$_base/',
        },
      );

  static Map<String, dynamic> _signedParams([Map<String, dynamic>? extra]) {
    final account = Accounts.main;
    final params = <String, dynamic>{
      if (account.isLogin && (account.accessKey?.isNotEmpty ?? false))
        'access_key': account.accessKey!,
      'build': _appBuild,
      'mobi_app': 'android',
      'platform': 'android',
      ...?extra,
    };
    AppSign.appSign(params);
    return params;
  }

  static Error _apiError(dynamic data, [String fallback = '请求失败']) {
    if (data is Map) {
      return Error(
        data['message']?.toString() ?? fallback,
        code: (data['code'] as num?)?.toInt(),
      );
    }
    return Error(data?.toString() ?? fallback);
  }

  /// 获取创作中心首页统计概览 (`/x/app/index/v4`)
  static Future<LoadingState<CreatorIndexData>> indexV4({int coop = 1}) async {
    try {
      final res = await Request().get(
        '$_base/x/app/index/v4',
        queryParameters: _signedParams({'coop': coop}),
        options: _memberOptions(),
      );
      if (res.data is Map && res.data['code'] == 0 && res.data['data'] is Map) {
        return Success(
          CreatorIndexData.fromJson(
            (res.data['data'] as Map).cast<String, dynamic>(),
          ),
        );
      }
      return _apiError(res.data);
    } catch (e) {
      return Error(e.toString());
    }
  }

  /// 稿件管理列表 (`/x/app/archives`)
  /// [status]: all / pubed / is_pubing / not_pubed
  static Future<LoadingState<CreatorArchiveListData>> manuscripts({
    int pn = 1,
    int ps = 20,
    String status = 'all',
    int? tid,
    String? order,
    String? keyword,
  }) async {
    try {
      final res = await Request().get(
        '$_base/x/app/archives',
        queryParameters: _signedParams({
          'pn': pn,
          'ps': ps,
          'class': status,
          'coop': 1,
          if (tid != null && tid > 0) 'tid': tid,
          if (order != null && order.isNotEmpty) 'order': order,
          if (keyword != null && keyword.isNotEmpty) 'keyword': keyword,
        }),
        options: _memberOptions(),
      );
      if (res.data is Map && res.data['code'] == 0 && res.data['data'] is Map) {
        return Success(
          CreatorArchiveListData.fromJson(
            (res.data['data'] as Map).cast<String, dynamic>(),
          ),
        );
      }
      return _apiError(res.data);
    } catch (e) {
      return Error(e.toString());
    }
  }

  /// 投稿前置配置与分区列表 (`/x/vupre/app/archive/pre/v2`)
  static Future<LoadingState<ArchivePreData>> prePublishV2() async {
    try {
      final res = await Request().get(
        '$_base/x/vupre/app/archive/pre/v2',
        queryParameters: _signedParams(),
        options: _memberOptions(),
      );
      if (res.data is Map && res.data['code'] == 0 && res.data['data'] is Map) {
        return Success(
          ArchivePreData.fromJson(
            (res.data['data'] as Map).cast<String, dynamic>(),
          ),
        );
      }
      return _apiError(res.data);
    } catch (e) {
      return Error(e.toString());
    }
  }

  /// 上传视频封面 (`/x/vu/app/cover/up`, Multipart 字段 `file`)
  static Future<LoadingState<String>> uploadCover(File imageFile) async {
    try {
      final formData = FormData.fromMap({
        'file': await MultipartFile.fromFile(
          imageFile.path,
          filename: imageFile.uri.pathSegments.last,
        ),
      });
      final res = await Request().post(
        '$_base/x/vu/app/cover/up',
        queryParameters: _signedParams(),
        data: formData,
        options: _memberOptions(),
      );
      if (res.data is Map && res.data['code'] == 0) {
        final url = res.data['data']?['url']?.toString();
        if (url != null && url.isNotEmpty) {
          return Success(url);
        }
      }
      return _apiError(res.data, '封面上传失败');
    } catch (e) {
      return Error(e.toString());
    }
  }

  /// 获取推荐标签 (`/x/vupre/app/archive/tags`)
  static Future<LoadingState<List<String>>> recommendTags({
    required int typeId,
    required String title,
    String filename = '',
    String desc = '',
    String cover = '',
  }) async {
    try {
      final res = await Request().get(
        '$_base/x/vupre/app/archive/tags',
        queryParameters: _signedParams({
          'typeid': typeId,
          'from': 0,
          'title': title,
          'filename': filename,
          'desc': desc,
          'cover': cover,
          'upload_id': '',
        }),
        options: _memberOptions(),
      );
      if (res.data is Map && res.data['code'] == 0) {
        final list = (res.data['data'] as List<dynamic>? ?? const [])
            .whereType<Map>()
            .map((e) => e['tag']?.toString() ?? e['name']?.toString() ?? '')
            .where((e) => e.isNotEmpty)
            .toList();
        return Success(list);
      }
      return _apiError(res.data);
    } catch (e) {
      return Error(e.toString());
    }
  }

  /// 提交新视频稿件 (`/x/vu/app/add`)
  static Future<LoadingState<int>> submitArchiveAdd({
    required String title,
    required int tid,
    required String tag,
    required String desc,
    required List<ArchiveVideoPart> videos,
    String cover = '',
    int copyright = 1,
    String source = '',
    int noReprint = 0,
    String dynamicText = '',
    int dTime = 0,
    bool upCloseDanmu = false,
    bool upCloseReply = false,
    bool upSelectionReply = false,
  }) async {
    try {
      final payload = <String, dynamic>{
        'copyright': copyright,
        if (copyright == 2 && source.isNotEmpty) 'source': source,
        'no_reprint': noReprint,
        'cover': cover,
        'title': title,
        'tid': tid,
        'tag': tag,
        'desc': desc,
        if (dynamicText.isNotEmpty) 'dynamic': dynamicText,
        if (dTime > 0) 'dtime': dTime,
        'up_close_danmu': upCloseDanmu,
        'up_close_reply': upCloseReply,
        'up_selection_reply': upSelectionReply,
        'videos': videos.map((v) => v.toSubmitJson()).toList(),
      };
      final res = await Request().post(
        '$_base/x/vu/app/add',
        queryParameters: _signedParams(),
        data: jsonEncode(payload),
        options: Options(
          contentType: Headers.jsonContentType,
          headers: {
            'user-agent': Constants.userAgentApp,
            'referer': '$_base/',
          },
        ),
      );
      if (res.data is Map && res.data['code'] == 0) {
        final aid = (res.data['data']?['aid'] as num?)?.toInt() ?? 0;
        return Success(aid);
      }
      return _apiError(res.data, '投稿失败');
    } catch (e) {
      return Error(e.toString());
    }
  }

  /// 查询稿件完整编辑详情 (`/x/vupre/app/archive/view`)
  static Future<LoadingState<ArchiveViewDetail>> archiveView(int aid) async {
    try {
      final res = await Request().get(
        '$_base/x/vupre/app/archive/view',
        queryParameters: _signedParams({'aid': aid}),
        options: _memberOptions(),
      );
      if (res.data is Map && res.data['code'] == 0 && res.data['data'] is Map) {
        return Success(
          ArchiveViewDetail.fromJson(
            (res.data['data'] as Map).cast<String, dynamic>(),
          ),
        );
      }
      return _apiError(res.data);
    } catch (e) {
      return Error(e.toString());
    }
  }

  /// 全量更新稿件信息 (`/x/vu/app/edit/full`)
  static Future<LoadingState<void>> submitArchiveEdit({
    required int aid,
    required String title,
    required int tid,
    required String tag,
    required String desc,
    required List<ArchiveVideoPart> videos,
    String cover = '',
    int copyright = 1,
    String source = '',
    int noReprint = 0,
    String dynamicText = '',
    int dTime = 0,
    bool upCloseDanmu = false,
    bool upCloseReply = false,
    bool upSelectionReply = false,
  }) async {
    try {
      final payload = <String, dynamic>{
        'aid': aid,
        'copyright': copyright,
        if (copyright == 2 && source.isNotEmpty) 'source': source,
        'no_reprint': noReprint,
        'cover': cover,
        'title': title,
        'tid': tid,
        'tag': tag,
        'desc': desc,
        'dynamic': dynamicText,
        if (dTime > 0) 'dtime': dTime,
        'up_close_danmu': upCloseDanmu,
        'up_close_reply': upCloseReply,
        'up_selection_reply': upSelectionReply,
        'videos': videos.map((v) => v.toSubmitJson()).toList(),
      };
      final res = await Request().post(
        '$_base/x/vu/app/edit/full',
        queryParameters: _signedParams(),
        data: jsonEncode(payload),
        options: Options(
          contentType: Headers.jsonContentType,
          headers: {
            'user-agent': Constants.userAgentApp,
            'referer': '$_base/',
          },
        ),
      );
      if (res.data is Map && res.data['code'] == 0) {
        return const Success(null);
      }
      return _apiError(res.data, '保存编辑失败');
    } catch (e) {
      return Error(e.toString());
    }
  }

  /// 删除稿件 (`/x/app/archive/delete`)
  static Future<LoadingState<void>> deleteArchive(
    int aid, {
    String smsCode = '',
  }) async {
    try {
      final res = await Request().post(
        '$_base/x/app/archive/delete',
        data: _signedParams({
          'aid': aid,
          if (smsCode.isNotEmpty) 'sms_code': smsCode,
        }),
        options: Options(
          contentType: Headers.formUrlEncodedContentType,
          headers: {
            'user-agent': Constants.userAgentApp,
            'referer': '$_base/',
          },
        ),
      );
      if (res.data is Map && res.data['code'] == 0) {
        return const Success(null);
      }
      return _apiError(res.data, '删除失败');
    } catch (e) {
      return Error(e.toString());
    }
  }

  /// 查询限流/锁定诊断原因 (`/x/vupre/app/limit/reasons`)
  static Future<LoadingState<List<String>>> limitReasons(int aid) async {
    try {
      final res = await Request().get(
        '$_base/x/vupre/app/limit/reasons',
        queryParameters: _signedParams({'aid': aid}),
        options: _memberOptions(),
      );
      if (res.data is Map && res.data['code'] == 0) {
        final data = res.data['data'];
        final reasons = <String>[];
        if (data is Map && data['reasons'] is List) {
          for (final item in (data['reasons'] as List).whereType<Map>()) {
            final msg = item['msg']?.toString() ??
                item['title']?.toString() ??
                item['reason']?.toString() ??
                '';
            if (msg.isNotEmpty) reasons.add(msg);
          }
        }
        return Success(reasons);
      }
      return _apiError(res.data);
    } catch (e) {
      return Error(e.toString());
    }
  }

  /// 查询稿件 AI 状态 (`/x/creative-tool/v1/bigplus/GetVideoAIStatus`)
  static Future<LoadingState<Map<String, dynamic>>> videoAiStatus(int aid) async {
    try {
      final res = await Request().get(
        '$_base/x/creative-tool/v1/bigplus/GetVideoAIStatus',
        queryParameters: _signedParams({
          'aid': aid.toString(),
          'mid': Accounts.main.mid,
        }),
        options: _memberOptions(),
      );
      if (res.data is Map && res.data['code'] == 0 && res.data['data'] is Map) {
        return Success((res.data['data'] as Map).cast<String, dynamic>());
      }
      return _apiError(res.data);
    } catch (e) {
      return Error(e.toString());
    }
  }
}
