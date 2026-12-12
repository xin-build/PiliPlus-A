import 'package:PiliPlus/ai_agent/proxy/agent_proxy_service.dart';
import 'package:PiliPlus/http/api.dart';
import 'package:PiliPlus/http/constants.dart';
import 'package:PiliPlus/http/init.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/http/mall.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/id_utils.dart';
import 'package:PiliPlus/utils/share_purifier.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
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
  static const String channelCopy = 'COPY';
  static const String channelGeneric = 'GENERIC';

  static const String _biliAndroidUa =
      'Mozilla/5.0 BiliDroid/8.43.0 (bbcallen@gmail.com) os/android model/Pixel 7 mobi_app/android build/8430300 channel/bili';

  static String _defaultShareIdForOrigin(String origin) => switch (origin) {
    'vinfo_player' => 'main.ugc-video-detail.0.0.pv',
    'new_ogv' || 'ogv' => 'main.pgc-detail.0.0.pv',
    'dynamic' => 'main.dynamic.0.0.pv',
    'live' => 'live.live-room-detail.0.0.pv',
    'article' => 'main.opus-detail.0.0.pv',
    'space' => 'main.space.0.0.pv',
    _ => 'main.ugc-video-detail.0.0.pv',
  };

  /// 解析 `b23.tv` / `bili2233.cn` 短链重定向并清洗追踪参数（对齐 APK `S9.y0`）。
  static Future<String> resolveShortUrl(String rawUrl) async {
    final trimmed = rawUrl.trim();
    if (trimmed.isEmpty) return trimmed;
    if (!SharePurifier.isShortBiliUrl(trimmed)) {
      return SharePurifier.stripTrackingParams(trimmed);
    }
    Dio? dio;
    try {
      dio = AgentProxyService.instance.createProxiedDio(
        BaseOptions(
          connectTimeout: const Duration(seconds: 4),
          receiveTimeout: const Duration(seconds: 4),
          followRedirects: false,
          validateStatus: (status) => status != null && status < 400,
        ),
      );
      final res = await dio.get<void>(
        trimmed,
        options: Options(headers: const {'User-Agent': _biliAndroidUa}),
      );
      final location = res.headers.value('location')?.trim();
      if (location != null && location.isNotEmpty) {
        return SharePurifier.stripTrackingParams(location);
      }
    } catch (_) {
    } finally {
      dio?.close(force: false);
    }
    return SharePurifier.stripTrackingParams(trimmed);
  }

  /// 上报官方分享完成事件（`/x/share/finish`）。
  static Future<void> reportShareFinish({
    required String oid,
    String shareChannel = channelQq,
    String shareOrigin = 'vinfo_player',
    String? shareId,
  }) async {
    if (!Accounts.main.isLogin || oid.trim().isEmpty) return;
    try {
      await Request().post(
        Api.shareFinish,
        data: {
          'oid': oid.trim(),
          'panel_type': '1',
          'share_channel': shareChannel,
          'share_origin': shareOrigin,
          'share_id': (shareId != null && shareId.isNotEmpty)
              ? shareId
              : _defaultShareIdForOrigin(shareOrigin),
          'success': 'true',
          if (Accounts.main.csrf.isNotEmpty) 'csrf': Accounts.main.csrf,
        },
        options: Options(
          contentType: Headers.formUrlEncodedContentType,
          sendTimeout: const Duration(seconds: 3),
          receiveTimeout: const Duration(seconds: 3),
        ),
      ).timeout(const Duration(seconds: 4));
    } catch (_) {}
  }

  static Future<LoadingState<BiliOfficialShareCard>> fetchOfficialShareCard({
    int? aid,
    String? bvid,
    String? oid,
    String? shareOrigin,
    String? shareId,
    String channel = channelQq,
    int? shareMode,
    bool? purify,
    String fallbackTitle = '',
    String fallbackLink = '',
    String fallbackPicture = '',
  }) async {
    String resolvedOid = oid?.trim() ?? '';
    if (resolvedOid.isEmpty && aid != null && aid > 0) {
      resolvedOid = aid.toString();
    }
    if (resolvedOid.isEmpty && bvid != null && bvid.isNotEmpty) {
      try {
        final av = IdUtils.bv2av(bvid);
        if (av > 0) resolvedOid = av.toString();
      } catch (_) {}
    }
    if (resolvedOid.isEmpty && fallbackLink.isNotEmpty) {
      final bvMatch = RegExp(r'BV[0-9A-Za-z]{10}').firstMatch(fallbackLink);
      if (bvMatch != null) {
        try {
          final av = IdUtils.bv2av(bvMatch.group(0)!);
          if (av > 0) resolvedOid = av.toString();
        } catch (_) {}
      }
    }

    final rawBuvid = Accounts.main.buvid;
    final buvid = rawBuvid.isNotEmpty
        ? rawBuvid
        : 'XY99998888777766665555444433332222';
    final effectiveOrigin = (shareOrigin != null && shareOrigin.isNotEmpty)
        ? shareOrigin
        : 'vinfo_player';
    final effectiveShareId = (shareId != null && shareId.isNotEmpty)
        ? shareId
        : _defaultShareIdForOrigin(effectiveOrigin);
    final effectiveShareMode =
        shareMode ?? (Pref.preferWebShareCard ? 3 : 7);
    final effectivePurify = purify ?? false;

    if (resolvedOid.isNotEmpty) {
      try {
        final res = await Request()
            .post(
              '${HttpString.apiBaseUrl}/x/share/click',
              data: {
                'build': '8430300',
                'buvid': buvid,
                'oid': resolvedOid,
                'platform': 'android',
                'mobi_app': 'android',
                'share_channel': channel,
                'share_id': effectiveShareId,
                'share_origin': effectiveOrigin,
                'share_mode': effectiveShareMode,
                'panel_type': 1,
                if (Accounts.main.csrf.isNotEmpty) 'csrf': Accounts.main.csrf,
              },
              options: Options(
                contentType: Headers.formUrlEncodedContentType,
                headers: const {'User-Agent': _biliAndroidUa},
                sendTimeout: const Duration(seconds: 4),
                receiveTimeout: const Duration(seconds: 4),
              ),
            )
            .timeout(const Duration(seconds: 5));
        if (res.data is Map && res.data['code'] == 0 && res.data['data'] is Map) {
          final data = (res.data['data'] as Map).cast<String, dynamic>();
          var card = BiliOfficialShareCard.fromJson(
            data,
            channel: channel,
            fallbackTitle: fallbackTitle,
            fallbackLink: fallbackLink,
            fallbackPicture: fallbackPicture,
          );
          if (effectivePurify) {
            final cleanLink = card.link.startsWith('http')
                ? await resolveShortUrl(card.link)
                : card.link;
            final cleanContent = SharePurifier.purifyText(
              card.content,
              resolvedUrl: cleanLink,
            );
            card = BiliOfficialShareCard(
              channel: card.channel,
              title: card.title,
              content: cleanContent,
              picture: card.picture,
              link: cleanLink,
              programId: effectiveShareMode == 3 ? '' : card.programId,
              programPath: effectiveShareMode == 3 ? '' : card.programPath,
              header: card.header,
              shareMode: effectiveShareMode == 3 ? 3 : card.shareMode,
            );
          } else if (effectiveShareMode == 3 && card.shareMode == 7) {
            card = BiliOfficialShareCard(
              channel: card.channel,
              title: card.title,
              content: card.content,
              picture: card.picture,
              link: card.link,
              programId: '',
              programPath: '',
              header: card.header,
              shareMode: 3,
            );
          }
          return Success(card);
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

    // 无可映射到 /x/share/click 的资源时，构造标准外链卡片
    final cleanBv = bvid ?? '';
    final normalizedLink = effectivePurify
        ? SharePurifier.stripTrackingParams(fallbackLink)
        : fallbackLink;
    return Success(
      BiliOfficialShareCard(
        channel: channel,
        title: fallbackTitle.isEmpty ? '哔哩哔哩分享' : fallbackTitle,
        content: '来自哔哩哔哩客户端',
        picture: fallbackPicture,
        link: normalizedLink,
        programId: effectiveShareMode == 3 ? '' : '1109937557',
        programPath: (effectiveShareMode != 3 && cleanBv.isNotEmpty)
            ? 'pages/video/video?bvid=$cleanBv&share_source=qq_ugc'
            : '',
        shareMode: effectiveShareMode,
      ),
    );
  }

  /// 生成官方短链（优先 `/x/share/click`，会员购 URL 回退 `/mall-c-search/short/link/get`）。
  static Future<String?> fetchShortLink({
    int? aid,
    String? bvid,
    String? oid,
    String? shareOrigin,
    String? shareId,
    required String rawUrl,
    bool isMall = false,
  }) async {
    final trimmed = rawUrl.trim();
    if (trimmed.isEmpty) return null;

    if (isMall ||
        trimmed.contains('show.bilibili.com') ||
        trimmed.contains('mall.bilibili.com')) {
      final mallShort = await MallHttp.getShortLink(trimmed);
      if (mallShort != null && mallShort.isNotEmpty) {
        return mallShort;
      }
    }

    final res = await fetchOfficialShareCard(
      aid: aid,
      bvid: bvid,
      oid: oid,
      shareOrigin: shareOrigin,
      shareId: shareId,
      channel: channelCopy,
      shareMode: 3,
      purify: false,
      fallbackLink: trimmed,
    );
    if (res case Success(:final response)) {
      final link = response.link.trim();
      if (link.startsWith('http') && link != trimmed) {
        return link;
      }
    }
    return null;
  }
}
