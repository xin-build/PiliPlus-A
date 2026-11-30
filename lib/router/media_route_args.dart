import 'package:PiliPlus/models/common/video/source_type.dart';
import 'package:PiliPlus/models/common/video/video_type.dart';
import 'package:PiliPlus/models_new/download/bili_download_entry_info.dart';
import 'package:PiliPlus/models_new/pgc/pgc_info_model/result.dart';
import 'package:PiliPlus/utils/reply_scheme_helper.dart';

bool validLiveRoomArguments(Object? args) => args is int && args > 0;

bool validVideoArguments(Object? args) {
  if (args is! Map ||
      args['videoType'] is! VideoType ||
      args['aid'] is! int ||
      args['cid'] is! int ||
      args['bvid'] is! String ||
      args['heroTag'] is! String) {
    return false;
  }
  if (args['sourceType'] == SourceType.file) {
    return args['entry'] is BiliDownloadEntryInfo;
  }
  return args['videoType'] == VideoType.ugc ||
      (args['pgcItem'] is PgcInfoModel &&
          args['seasonId'] is int &&
          args['epId'] is int);
}

// Persist ordinary online videos only. Playlist, download and season contexts
// need their original objects and remain available in the running session.
Map<String, dynamic>? parkedUgcPayload(Object? args) {
  if (args is! Map ||
      args['videoType'] != VideoType.ugc ||
      !validVideoArguments(args)) {
    return null;
  }
  final payload = <String, dynamic>{};
  for (final MapEntry(:key, :value) in args.entries) {
    switch (key) {
      case 'videoType' || 'heroTag':
        continue;
      case 'sourceType' when value == SourceType.normal:
        continue;
      case 'aid' ||
              'cid' ||
              'progress' ||
              'epId' ||
              'seasonId' ||
              'pgcType' ||
              rootRpIdKey ||
              secondRpIdKey
          when value is int:
      case 'bvid' || 'title' || 'cover' when value is String:
      case 'isVertical' || 'viewLater' when value is bool:
        payload[key as String] = value;
      default:
        return null;
    }
  }
  return payload;
}
