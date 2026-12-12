import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/http/share.dart';
import 'package:PiliPlus/utils/platform_utils.dart';
import 'package:PiliPlus/utils/share_purifier.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:PiliPlus/utils/utils.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

/// 第三方应用（QQ / QQ空间 / 微信）官方小程序卡片 & 富媒体分享分发服务
abstract final class ShareCardService {
  static const MethodChannel _channel = MethodChannel(
    'com.example.piliplus/share_card',
  );

  /// 哔哩哔哩官方 QQ OpenID（来自 APK SharePlatformConfig）
  static const String officialQqAppId = '100951776';

  static String buildDesktopQqConnectUrl(BiliOfficialShareCard card) {
    if (card.channel == ShareHttp.channelQzone) {
      return Uri.https(
        'sns.qzone.qq.com',
        '/cgi-bin/qzshare/cgi_qzshare_onekey',
        {
          'url': card.link,
          'title': card.title,
          'summary': card.content.isNotEmpty ? card.content : '来自哔哩哔哩',
          if (card.picture.isNotEmpty) 'pics': card.picture,
          'site': card.header.isNotEmpty ? card.header : '哔哩哔哩',
        },
      ).toString();
    }
    return Uri.https('connect.qq.com', '/widget/shareqq/index.html', {
      'url': card.link,
      'title': card.title,
      'summary': card.content.isNotEmpty ? card.content : '来自哔哩哔哩',
      if (card.picture.isNotEmpty) 'pics': card.picture,
      'site': card.header.isNotEmpty ? card.header : '哔哩哔哩',
    }).toString();
  }

  static String buildMiniProgramCardText(BiliOfficialShareCard card) {
    final buf = StringBuffer()
      ..writeln('【${card.header}】${card.title}');
    if (card.content.isNotEmpty) {
      buf.writeln(card.content);
    }
    buf.writeln('🔗 官方直达: ${card.link}');
    if (card.hasMiniProgram) {
      buf.writeln('🧩 QQ/微信小程序: ${card.programId} -> ${card.programPath}');
    }
    return buf.toString().trim();
  }

  static String buildQqArkPayloadJson(BiliOfficialShareCard card) {
    return jsonEncode({
      'app': 'com.tencent.miniapp_01',
      'view': 'view_8C8E89B49BE609866298ADDFF2DBABA4',
      'ver': '1.0.0.19',
      'desc': '哔哩哔哩',
      'prompt': '[QQ小程序]${card.title}',
      'meta': {
        'detail_1': {
          'appid': card.programId,
          'appType': 1,
          'title': card.header,
          'desc': card.title,
          'preview': card.picture,
          'url': card.link,
          'qqdocurl': card.link,
          'scene': 1036,
          'host': {'uin': 0, 'nick': '哔哩哔哩'},
          if (card.programPath.isNotEmpty) 'path': card.programPath,
        },
      },
    });
  }

  static Future<({bool ok, String message, BiliOfficialShareCard? card})>
  shareToOfficialChannel({
    required String channel,
    int? aid,
    String? bvid,
    String? oid,
    String? shareOrigin,
    required String title,
    required String fallbackUrl,
    String coverUrl = '',
    String? shareId,
    bool? preferWebCard,
    bool? purify,
  }) async {
    final effectivePreferWeb = preferWebCard ?? Pref.preferWebShareCard;
    final effectivePurify = purify ?? false;
    final effectiveShareMode = effectivePreferWeb ? 3 : 7;

    final res = await ShareHttp.fetchOfficialShareCard(
      aid: aid,
      bvid: bvid,
      oid: oid,
      shareOrigin: shareOrigin,
      shareId: shareId,
      channel: channel,
      shareMode: effectiveShareMode,
      purify: effectivePurify,
      fallbackTitle: title,
      fallbackLink: fallbackUrl,
      fallbackPicture: coverUrl,
    );

    final fallbackCleaned = effectivePurify
        ? SharePurifier.stripTrackingParams(fallbackUrl)
        : fallbackUrl;

    final card = switch (res) {
      Success(:final response) => response,
      Error() => BiliOfficialShareCard(
        channel: channel,
        title: title,
        content: '来自哔哩哔哩',
        picture: coverUrl,
        link: fallbackCleaned,
        programId: effectivePreferWeb ? '' : '1109937557',
        shareMode: effectiveShareMode,
      ),
      Loading() => null,
    };
    if (card == null) {
      return (ok: false, message: '构造分享卡片失败', card: null);
    }

    final effectiveOid = oid ?? aid?.toString();
    if (effectiveOid != null && effectiveOid.isNotEmpty) {
      unawaited(
        ShareHttp.reportShareFinish(
          oid: effectiveOid,
          shareChannel: channel,
          shareOrigin: shareOrigin ?? 'vinfo_player',
          shareId: shareId,
        ),
      );
    }

    if (Platform.isAndroid) {
      try {
        final raw = await _channel
            .invokeMapMethod<String, dynamic>(
              'shareOfficialCard',
              {
                'channel': channel,
                'title': card.title,
                'summary': card.content.isNotEmpty ? card.content : '来自哔哩哔哩',
                'targetUrl': card.link,
                'imageUrl': card.picture,
                'miniProgramAppId': effectivePreferWeb ? '' : card.programId,
                'miniProgramPath': effectivePreferWeb ? '' : card.programPath,
                'preferWebCard': effectivePreferWeb,
                'appName': card.header.isNotEmpty ? card.header : '哔哩哔哩',
                'qqAppId': officialQqAppId,
              },
            )
            .timeout(const Duration(seconds: 8));
        final launched = raw?['launched'] == true;
        final mode = raw?['mode']?.toString() ?? '';
        final detail = raw?['detail']?.toString() ?? '';
        if (launched) {
          return (
            ok: true,
            message: detail.isNotEmpty ? detail : '已拉起分享 ($mode)',
            card: card,
          );
        }
        return (
          ok: false,
          message: detail.isNotEmpty ? detail : '未检测到目标客户端，已复制分享卡片内容',
          card: card,
        );
      } catch (_) {
        // Channel unavailable or timed out: copy & fallback
      }
    }

    // Windows / macOS / Linux：复制官方短链卡片，QQ / QQ空间 渠道额外拉起官方分享页
    try {
      await Utils.copyText(buildMiniProgramCardText(card), needToast: false);
    } catch (_) {}
    if (PlatformUtils.isDesktop &&
        (channel == ShareHttp.channelQq || channel == ShareHttp.channelQzone)) {
      final webShare = Uri.parse(buildDesktopQqConnectUrl(card));
      try {
        await launchUrl(webShare, mode: LaunchMode.externalApplication);
      } catch (_) {}
      return (
        ok: true,
        message: channel == ShareHttp.channelQzone
            ? '已拉起 QQ 空间分享页并复制分享信息'
            : '已拉起 QQ 分享网页卡片并复制卡片信息',
        card: card,
      );
    }
    final label = switch (channel) {
      ShareHttp.channelWeixin => '微信',
      ShareHttp.channelWeixinMoment => '朋友圈',
      ShareHttp.channelQzone => 'QQ空间',
      _ => 'QQ',
    };
    return (
      ok: true,
      message: effectivePreferWeb
          ? '已复制官方$label网页分享链接与文案'
          : '已复制官方$label分享卡片（含短链与小程序路径）',
      card: card,
    );
  }
}
