import 'package:PiliPlus/http/constants.dart';
import 'package:PiliPlus/http/init.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/id_utils.dart';
import 'package:dio/dio.dart';

/// 官方 `/x/share/click` 返回的小程序 / 富媒体分享卡片结构（对应 Bilibili APK `com.bilibili.lib.sharewrapper`）
class BiliOfficialShareCard {
  final String channel;
  final String title;
  final String content;
  final String picture;
  final String link;
  final String programId;
  final String programPath;
  final String header;
  final int shareMode;

  const BiliOfficialShareCard({
    required this.channel,
    required this.title,
    required this.content,
    required this.picture,
    required this.link,
    this.programId = '1109937557',
    this.programPath = '',
    this.header = '哔哩哔哩',
    this.shareMode = 7,
  });

  bool get hasMiniProgram =>
      programId.isNotEmpty && programPath.isNotEmpty;

  factory BiliOfficialShareCard.fromJson(
    Map<String, dynamic> json, {
    required String channel,
    String fallbackTitle = '',
    String fallbackLink = '',
    String fallbackPicture = '',
  }) {
    String fixImg(dynamic raw) {
      final s = raw?.toString().trim() ?? '';
      if (s.startsWith('//')) return 'https:$s';
      return s;
    }

    final rawLink = (json['link'] ?? fallbackLink).toString().trim();
    final rawTitle = (json['title'] ?? fallbackTitle).toString().trim();
    final rawPic = fixImg(json['picture']);
    return BiliOfficialShareCard(
      channel: channel,
      title: rawTitle.isEmpty ? '哔哩哔哩' : rawTitle,
      content: (json['content'] ?? '').toString().trim(),
      picture: rawPic.isNotEmpty ? rawPic : fixImg(fallbackPicture),
      link: rawLink,
      programId: (json['program_id'] ?? '1109937557').toString().trim(),
      programPath: (json['program_path'] ?? '').toString().trim(),
      header: (json['header'] ?? '哔哩哔哩').toString().trim(),
      shareMode: (json['share_mode'] as num?)?.toInt() ?? 7,
    );
  }
}

/// Bilibili 官方分享通道 API（对应 APK `POST https://api.bilibili.com/x/share/click`）
abstract final class ShareHttp {
  /// 官方分享渠道常量
  static const String channelQq = 'QQ';
  static const String channelQzone = 'QZONE';
  static const String channelWeixin = 'WEIXIN';
  static const String channelWeixinMoment = 'WEIXIN_MONMENT';

  static Future<LoadingState<BiliOfficialShareCard>> fetchOfficialShareCard({
    int? aid,
    String? bvid,
    String? shareId,
    String channel = channelQq,
    int shareMode = 7,
    String fallbackTitle = '',
    String fallbackLink = '',
    String fallbackPicture = '',
  }) async {
    int? resolvedOid = aid;
    if ((resolvedOid == null || resolvedOid <= 0) &&
        bvid != null &&
        bvid.isNotEmpty) {
      try {
        resolvedOid = IdUtils.bv2av(bvid);
      } catch (_) {}
    }
    if ((resolvedOid == null || resolvedOid <= 0) && fallbackLink.isNotEmpty) {
      final bvMatch = RegExp(r'BV[0-9A-Za-z]{10}').firstMatch(fallbackLink);
      if (bvMatch != null) {
        try {
          resolvedOid = IdUtils.bv2av(bvMatch.group(0)!);
        } catch (_) {}
      }
    }

    final rawBuvid = Accounts.main.buvid;
    final buvid = rawBuvid.isNotEmpty
        ? rawBuvid
        : 'XY99998888777766665555444433332222';
    final effectiveShareId = (shareId != null && shareId.isNotEmpty)
        ? shareId
        : 'main.ugc-video-detail.0.0.pv';

    if (resolvedOid != null && resolvedOid > 0) {
      try {
        final res = await Request().post(
          '${HttpString.apiBaseUrl}/x/share/click',
          data: {
            'build': '8430300',
            'buvid': buvid,
            'oid': resolvedOid,
            'platform': 'android',
            'mobi_app': 'android',
            'share_channel': channel,
            'share_id': effectiveShareId,
            'share_mode': shareMode,
            if (Accounts.main.csrf.isNotEmpty) 'csrf': Accounts.main.csrf,
          },
          options: Options(
            contentType: Headers.formUrlEncodedContentType,
            headers: const {
              'User-Agent':
                  'Mozilla/5.0 BiliDroid/8.43.0 (bbcallen@gmail.com) os/android model/Pixel 7 mobi_app/android build/8430300 channel/bili',
            },
          ),
        );
        if (res.data is Map && res.data['code'] == 0 && res.data['data'] is Map) {
          final data = (res.data['data'] as Map).cast<String, dynamic>();
          return Success(
            BiliOfficialShareCard.fromJson(
              data,
              channel: channel,
              fallbackTitle: fallbackTitle,
              fallbackLink: fallbackLink,
              fallbackPicture: fallbackPicture,
            ),
          );
        }
        return Error(
          res.data is Map
              ? (res.data['message']?.toString() ?? '获取官方分享卡片失败')
              : '获取官方分享卡片失败',
        );
      } catch (e) {
        return Error('请求 /x/share/click 失败: $e');
      }
    }

    // 非 UGC 视频资源（如会员购/直播）降级构造标准外链卡片并附带 B站官方小程序参数
    final cleanBv = bvid ?? '';
    return Success(
      BiliOfficialShareCard(
        channel: channel,
        title: fallbackTitle.isEmpty ? '哔哩哔哩分享' : fallbackTitle,
        content: '来自哔哩哔哩客户端',
        picture: fallbackPicture,
        link: fallbackLink,
        programId: '1109937557',
        programPath: cleanBv.isNotEmpty
            ? 'pages/video/video?bvid=$cleanBv&share_source=qq_ugc'
            : '',
      ),
    );
  }
}
