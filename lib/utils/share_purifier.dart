/// 分享链接净化与短链清洗工具（对齐参考 APK `purify_share` 规则）。
abstract final class SharePurifier {
  /// 常见追踪参数集合（对齐 B 站客户端与三方分享埋点字段）。
  static const Set<String> trackingQueryKeys = {
    'spm_id_from',
    'share_medium',
    'share_source',
    'share_session_id',
    'share_from',
    'share_tag',
    'share_plat',
    'share_times',
    'share_mode',
    'bbid',
    'ts',
    'vd_source',
    'buvid',
    'from_spmid',
    'spmid',
    'msource',
    'refer_from',
    'mid',
    'up_id',
    'unique_k',
    'is_story_h5',
    'plat_id',
    'seid',
    'launch_id',
    'csource',
    'visit_id',
    'from',
    '-Arouter',
    'source',
    'trackid',
    'utm_source',
    'utm_medium',
    'utm_campaign',
    'utm_term',
    'utm_content',
  };

  static final RegExp _urlRegExp = RegExp(
    r'https?://[^\s\u3000<>"{}|\\^`\[\]]+',
    caseSensitive: false,
  );

  static bool isShortBiliHost(String host) {
    final lower = host.toLowerCase();
    return lower == 'b23.tv' ||
        lower.endsWith('.b23.tv') ||
        lower == 'bili2233.cn' ||
        lower.endsWith('.bili2233.cn');
  }

  static bool isShortBiliUrl(String rawUrl) {
    final uri = Uri.tryParse(rawUrl.trim());
    return uri != null && uri.hasAuthority && isShortBiliHost(uri.host);
  }

  /// 移除链接中的追踪参数并保留有效业务参数（分P、进度、评论定位、活动/商品ID等）。
  static String stripTrackingParams(String rawUrl) {
    final trimmed = rawUrl.trim();
    if (trimmed.isEmpty) return trimmed;
    final uri = Uri.tryParse(trimmed);
    if (uri == null || !uri.hasScheme) return trimmed;

    final cleanedQuery = <String, List<String>>{};
    uri.queryParametersAll.forEach((key, values) {
      if (trackingQueryKeys.contains(key)) return;
      final nonEmpty = values.where((v) => v.isNotEmpty).toList();
      if (nonEmpty.isEmpty) return;
      if (key == 'p' && nonEmpty.length == 1 && nonEmpty.first == '1') {
        return;
      }
      cleanedQuery[key] = nonEmpty;
    });

    final fragment = uri.fragment.startsWith('reply') ? uri.fragment : '';
    final normalized = Uri(
      scheme: uri.scheme,
      userInfo: uri.userInfo.isEmpty ? null : uri.userInfo,
      host: uri.host,
      port: uri.hasPort ? uri.port : null,
      path: uri.path,
      queryParameters: cleanedQuery.isEmpty ? null : cleanedQuery,
      fragment: fragment.isEmpty ? null : fragment,
    );

    var result = normalized.toString();
    if (result.endsWith('?')) {
      result = result.substring(0, result.length - 1);
    }
    return result;
  }

  /// 提取文本中的第一个 HTTP(S) 链接。
  static String? extractFirstUrl(String text) {
    final match = _urlRegExp.firstMatch(text);
    return match?.group(0);
  }

  /// 将文本内的链接替换为已净化的链接（可选提供已解析短链后的目标 URL）。
  static String purifyText(String text, {String? resolvedUrl}) {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return trimmed;
    var replacedFirst = false;
    return trimmed.replaceAllMapped(_urlRegExp, (match) {
      final raw = match.group(0)!;
      if (!replacedFirst && resolvedUrl != null && resolvedUrl.trim().isNotEmpty) {
        replacedFirst = true;
        return stripTrackingParams(resolvedUrl);
      }
      return stripTrackingParams(raw);
    });
  }
}
