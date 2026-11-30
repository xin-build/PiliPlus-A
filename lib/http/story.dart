import 'package:PiliPlus/common/constants.dart';
import 'package:PiliPlus/http/constants.dart';
import 'package:PiliPlus/http/init.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/http/video.dart';
import 'package:PiliPlus/models_new/story/story_models.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:dio/dio.dart';

/// 短视频竖屏 Story 流 API（对应 APK `StoryBiliAppService`）
abstract final class StoryHttp {
  static int _displayId = 1;

  static Future<LoadingState<StoryFeedData>> storyFeed({
    int? aid,
    int? cid,
    String bvid = '',
    String trackId = '',
    String offset = '',
    bool pull = true,
    int qn = 80,
  }) async {
    try {
      final params = <String, dynamic>{
        'fnver': 0,
        'fnval': 4048,
        'fourk': Pref.enableHDR ? 1 : 0,
        'force_host': 0,
        'qn': qn,
        'voice_balance': 1,
        'display_id': _displayId++,
        'pull': pull ? 1 : 0,
        'request_from': aid != null ? 1 : 0,
        'contain': aid != null,
        'aid': aid?.toString() ?? '',
        'cid': cid?.toString() ?? '',
        'bvid': bvid,
        'trackid': trackId,
        'story_param': offset,
        'from': aid != null ? '7' : '1',
        'from_spmid': 'tm.recommend.0.0',
        'spmid': 'united.player-video-detail.story.0',
        'goto': 'av',
        'mobi_app': 'android',
        'platform': 'android',
        'build': 8090300,
      };
      // AccountManager 自动为 HttpString.appBaseUrl 附带 access_key 与 AppSign
      final res = await Request().get(
        '${HttpString.appBaseUrl}/x/v2/feed/index/story',
        queryParameters: params,
        options: Options(headers: {'user-agent': Constants.userAgentApp}),
      );
      if (res.data is Map && res.data['code'] == 0 && res.data['data'] is Map) {
        final data = StoryFeedData.fromJson(
          (res.data['data'] as Map).cast<String, dynamic>(),
        );
        if (data.items.isNotEmpty) {
          return Success(data);
        }
      }
      // 优雅降级：若未登录或 Story 接口临时空列表，自动回退传统推荐流切片
      return await _fallbackFromRcmd();
    } catch (_) {
      return _fallbackFromRcmd();
    }
  }

  static Future<LoadingState<StoryFeedData>> _fallbackFromRcmd() async {
    final fallbackRes = await VideoHttp.rcmdVideoListApp(freshIdx: _displayId);
    if (fallbackRes case Success(:final response)) {
      final mapped = response
          .map(StoryItem.fromRecVideo)
          .where((e) => e.aid > 0)
          .toList();
      if (mapped.isNotEmpty) {
        return Success(StoryFeedData(items: mapped, hasMore: true));
      }
    }
    return fallbackRes is Error
        ? Error(fallbackRes.errMsg)
        : const Error('暂无可播放短视频推荐');
  }
}
