import 'dart:convert';

import 'package:PiliPlus/build_config.dart';
import 'package:PiliPlus/common/constants.dart';
import 'package:PiliPlus/http/init.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/http/sponsor_block_api.dart';
import 'package:PiliPlus/models/common/sponsor_block/post_segment_model.dart';
import 'package:PiliPlus/models/common/sponsor_block/segment_type.dart';
import 'package:PiliPlus/models_new/sponsor_block/segment_item.dart';
import 'package:PiliPlus/models_new/sponsor_block/user_info.dart';
import 'package:PiliPlus/utils/accounts/account.dart' show NoAccount;
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show kDebugMode, visibleForTesting;

/// https://github.com/MUMU-DADA/bsb-mesh (BSB v1 compatible API)
abstract final class SponsorBlock {
  static String get blockServer => Pref.blockServer;
  static String? _lastHealthyServer;

  static void resetHealthyServer() {
    _lastHealthyServer = null;
  }

  static final options = Options(
    followRedirects: true,
    sendTimeout: const Duration(seconds: 3),
    receiveTimeout: const Duration(seconds: 3),
    extra: const {'account': NoAccount(), 'noRetry': true},
    // https://github.com/hanydd/BilibiliSponsorBlock/wiki/API#1-%E5%85%AC%E7%94%A8%E5%8F%82%E6%95%B0
    headers: kDebugMode
        ? null
        : {
            'origin': Constants.appName,
            'x-ext-version': BuildConfig.versionName,
          },
    validateStatus: (status) => true,
  );

  @visibleForTesting
  static List<String> candidateServers({
    String? primary,
    String? preferredHealthy,
  }) {
    final result = <String>[];
    void add(String? raw) {
      if (raw == null || raw.isEmpty) return;
      final normalized = SponsorBlockApi.normalizeServerUrl(raw);
      if (normalized.isEmpty ||
          SponsorBlockApi.deprecatedServers.contains(normalized) ||
          result.contains(normalized)) {
        return;
      }
      result.add(normalized);
    }

    add(preferredHealthy);
    add(primary ?? blockServer);
    for (final preset in SponsorBlockApi.presetServers) {
      add(preset.url);
    }
    return result;
  }

  static bool _shouldFailover(int? statusCode) =>
      statusCode == null ||
      statusCode == -1 ||
      statusCode == 408 ||
      statusCode >= 500;

  @visibleForTesting
  static List<String> parseDiscoveredMeshNodes(dynamic data) {
    if (data is! Map) return const [];
    final rawNodes = data['nodes'];
    if (rawNodes is! List) return const [];
    final urls = <String>[];
    for (final entry in rawNodes) {
      if (entry is! Map) continue;
      final sites = entry['sites'];
      if (sites is List && sites.isNotEmpty && !sites.contains('Bilibili')) {
        continue;
      }
      final rawUrl = entry['url'];
      if (rawUrl is! String || rawUrl.isEmpty) continue;
      final normalized = SponsorBlockApi.normalizeServerUrl(rawUrl);
      final uri = Uri.tryParse(normalized);
      if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) continue;
      if (SponsorBlockApi.deprecatedServers.contains(normalized) ||
          urls.contains(normalized)) {
        continue;
      }
      urls.add(normalized);
    }
    return urls;
  }

  static Future<List<String>> discoverMeshNodes({String? fromServer}) async {
    final seeds = candidateServers(
      primary: fromServer,
      preferredHealthy: _lastHealthyServer,
    );
    for (final base in seeds) {
      final res = await Request().get(
        '$base${SponsorBlockApi.meshNodesPath}',
        options: options,
      );
      if (res.statusCode == 200) {
        final nodes = parseDiscoveredMeshNodes(res.data);
        if (nodes.isNotEmpty) {
          return nodes;
        }
      }
    }
    return const [];
  }

  static Error getErrMsg(Response res) {
    String statusMessage = switch (res.statusCode) {
      200 => '意料之外的响应',
      400 => '参数错误',
      403 => '被自动审核机制拒绝',
      404 => '未找到数据',
      409 => '重复提交',
      429 => '提交太快（触发速率控制）',
      500 => '服务器无法获取信息',
      -1 => res.data['message'].toString(), // DioException
      _ => res.statusMessage ?? res.statusCode.toString(),
    };
    if (res.statusCode != null && res.statusCode != -1) {
      final data = res.data;
      if (res.statusCode == 200 ||
          (data is String && data.isNotEmpty && data.length < 200)) {
        statusMessage = '$statusMessage：$data';
      }
    }
    return Error(statusMessage, code: res.statusCode);
  }

  static String _api(String url, {String? server}) =>
      '${SponsorBlockApi.normalizeServerUrl(server ?? blockServer)}/api/$url';

  static Future<LoadingState<List<SegmentItemModel>>> getSkipSegments({
    required String bvid,
    required int cid,
  }) async {
    final candidates = candidateServers(preferredHealthy: _lastHealthyServer);
    Response? lastRes;
    for (final server in candidates) {
      final res = await Request().get(
        _api(SponsorBlockApi.skipSegments, server: server),
        queryParameters: {
          'videoID': bvid,
          'cid': cid,
        },
        options: options,
      );
      lastRes = res;
      if (res.statusCode == 200) {
        _lastHealthyServer = server;
        if (res.data case final List list) {
          return Success(list.map((i) => SegmentItemModel.fromJson(i)).toList());
        }
        return getErrMsg(res);
      }
      if (!_shouldFailover(res.statusCode)) {
        _lastHealthyServer = server;
        return getErrMsg(res);
      }
    }
    return getErrMsg(lastRes!);
  }

  static Future<LoadingState<void>> voteOnSponsorTime({
    required String uuid,
    int? type,
    SegmentType? category,
  }) async {
    assert((type == null) != (category == null));
    final res = await Request().post(
      _api(SponsorBlockApi.voteOnSponsorTime),
      queryParameters: {
        'UUID': uuid,
        'type': ?type,
        'category': ?category?.name,
        'userID': Pref.blockUserID,
      },
      options: options,
    );
    return res.statusCode == 200 ? const Success(null) : getErrMsg(res);
  }

  static Future<LoadingState<void>> viewedVideoSponsorTime(String uuid) async {
    final res = await Request().post(
      _api(SponsorBlockApi.viewedVideoSponsorTime),
      data: {'UUID': uuid},
      options: options,
    );
    return res.statusCode == 200 ? const Success(null) : getErrMsg(res);
  }

  static Future<LoadingState<void>> ready({String? server}) async {
    final res = await Request().get(
      _api(SponsorBlockApi.ready, server: server),
      options: options,
    );
    if (res.statusCode == 200) {
      return const Success(null);
    }
    return getErrMsg(res);
  }

  static Future<LoadingState<UserInfo>> userInfo(
    List<String> query, {
    String? userId,
  }) async {
    final res = await Request().get(
      _api(SponsorBlockApi.userInfo),
      queryParameters: {
        'userID': userId ?? Pref.blockUserID,
        'values': jsonEncode(query),
      },
      options: options,
    );
    if (res.statusCode == 200) {
      return Success(UserInfo.fromJson(res.data));
    }
    return getErrMsg(res);
  }

  static Future<LoadingState<List<SegmentItemModel>>> postSkipSegments({
    required String bvid,
    required int cid,
    required double videoDuration,
    required List<PostSegmentModel> segments,
  }) async {
    final res = await Request().post(
      _api(SponsorBlockApi.skipSegments),
      data: {
        'videoID': bvid,
        'cid': cid.toString(),
        'userID': Pref.blockUserID,
        'userAgent': kDebugMode
            ? Constants.userAgent
            : '${Constants.appName}/${BuildConfig.versionName}',
        'videoDuration': videoDuration,
        'segments': segments
            .map(
              (item) => {
                'segment': [item.segment.first, item.segment.second],
                'category': item.category.name,
                'actionType': item.actionType.name,
              },
            )
            .toList(),
      },
      options: options,
    );

    if (res.statusCode == 200) {
      if (res.data case final List list) {
        return Success(list.map((i) => SegmentItemModel.fromJson(i)).toList());
      }
    }
    return getErrMsg(res);
  }

  /// {
  ///   "bvID": string,     // B站视频BVID
  ///   "cid": string,      // 视频CID
  ///   "ytbID": string,    // YouTube视频ID
  ///   "UUID": string,     // 绑定记录的UUID（不是视频中片段的UUID，是绑定记录本身的UUID）
  ///   "votes": int,       // 绑定记录的投票数
  ///   "locked": int,      // 绑定记录是否锁定
  /// }
  /// TODO: show port video info dialog
  static Future<LoadingState<String>> getPortVideo({
    required String bvid,
    required int cid,
  }) async {
    final res = await Request().get(
      _api(SponsorBlockApi.portVideo),
      queryParameters: {
        'videoID': bvid,
        'cid': cid.toString(),
      },
      options: options,
    );

    if (res.statusCode == 200) {
      if (res.data case final Map<String, dynamic> data) {
        if (data['ytbID'] case String ytbId) {
          return Success(ytbId);
        }
      }
    }
    return getErrMsg(res);
  }

  static Future<LoadingState<String>> postPortVideo({
    required String bvid,
    required int cid,
    required String ytbId,
    required int videoDuration,
  }) async {
    final res = await Request().post(
      _api(SponsorBlockApi.portVideo),
      data: {
        'bvID': bvid,
        'cid': cid.toString(),
        'ytbID': ytbId,
        'userID': Pref.blockUserID,
        'biliDuration': videoDuration,
      },
      options: options,
    );

    if (res.statusCode == 200) {
      if (res.data case final Map<String, dynamic> data) {
        if (data['UUID'] case String uuid) {
          return Success(uuid);
        }
      }
    }
    return getErrMsg(res);
  }
}
