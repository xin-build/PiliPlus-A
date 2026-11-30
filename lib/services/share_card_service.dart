import 'dart:convert';
import 'dart:io';

import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/http/share.dart';
import 'package:PiliPlus/utils/platform_utils.dart';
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
    required String title,
    required String fallbackUrl,
    String coverUrl = '',
    String? shareId,
  }) async {
    final res = await ShareHttp.fetchOfficialShareCard(
      aid: aid,
      bvid: bvid,
      shareId: shareId,
      channel: channel,
      shareMode: 7,
      fallbackTitle: title,
      fallbackLink: fallbackUrl,
      fallbackPicture: coverUrl,
    );

    final card = switch (res) {
      Success(:final response) => response,
      Error() => BiliOfficialShareCard(
        channel: channel,
        title: title,
        content: '来自哔哩哔哩',
        picture: coverUrl,
        link: fallbackUrl,
      ),
      Loading() => null,
    };
    if (card == null) {
      return (ok: false, message: '构造分享卡片失败', card: null);
    }

    if (Platform.isAndroid) {
      try {
        final raw = await _channel.invokeMapMethod<String, dynamic>(
          'shareOfficialCard',
          {
            'channel': channel,
            'title': card.title,
            'summary': card.content.isNotEmpty ? card.content : '来自哔哩哔哩',
            'targetUrl': card.link,
            'imageUrl': card.picture,
            'miniProgramAppId': card.programId,
            'miniProgramPath': card.programPath,
            'appName': card.header.isNotEmpty ? card.header : '哔哩哔哩',
            'qqAppId': officialQqAppId,
          },
        );
        final launched = raw?['launched'] == true;
        final mode = raw?['mode']?.toString() ?? '';
        final detail = raw?['detail']?.toString() ?? '';
        if (launched) {
          return (
            ok: true,
            message: detail.isNotEmpty ? detail : '已拉起官方分享卡片 ($mode)',
            card: card,
          );
        }
        return (
          ok: false,
          message: detail.isNotEmpty ? detail : '未检测到目标客户端，已复制分享卡片链接',
          card: card,
        );
      } catch (_) {
        // Channel unavailable (e.g. unit test / older embedding): copy & fallback
      }
    }

    // Windows / macOS / Linux：复制官方短链卡片，QQ 渠道额外拉起 QQ 互联官方卡片分享页
    Utils.copyText(buildMiniProgramCardText(card));
    if (PlatformUtils.isDesktop &&
        (channel == ShareHttp.channelQq || channel == ShareHttp.channelQzone)) {
      final webShare = Uri.parse(buildDesktopQqConnectUrl(card));
      try {
        await launchUrl(webShare, mode: LaunchMode.externalApplication);
      } catch (_) {}
      return (
        ok: true,
        message: '已拉起 QQ 分享网页卡片并复制官方小程序信息',
        card: card,
      );
    }
    return (
      ok: true,
      message: '已复制官方${channel == ShareHttp.channelWeixin ? '微信' : 'QQ'}分享卡片（含短链与小程序路径）',
      card: card,
    );
  }
}
