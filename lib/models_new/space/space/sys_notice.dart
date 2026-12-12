import 'package:PiliPlus/utils/color_utils.dart';
import 'package:flutter/material.dart';

/// B站个人空间系统警示公告（含 Web 端 AI 智能体账号强制标识）
///
/// 典型 `/x/space/wbi/acc/info` 返回结构:
/// ```json
/// {
///   "id": 78,
///   "content": "此账号疑为AI账号，请注意甄别内容真实性",
///   "url": "",
///   "notice_type": 1,
///   "icon": "https://i0.hdslb.com/bfs/space/7a89f7ed04b98458b23863846bd2539a90ff1153.png",
///   "text_color": "#FFB112",
///   "bg_color": "#FFF3DB"
/// }
/// ```
class SpaceSysNotice {
  const SpaceSysNotice({
    this.id,
    this.content,
    this.url,
    this.noticeType,
    this.icon,
    this.textColor,
    this.bgColor,
  });

  final int? id;
  final String? content;
  final String? url;
  final int? noticeType;
  final String? icon;
  final String? textColor;
  final String? bgColor;

  bool get isValid => content != null && content!.trim().isNotEmpty;

  /// 是否为 B 站官方 AI 智能体账号标识公告（如 `id == 78` 或内容提示"疑为AI账号"）
  bool get isAiAccountNotice {
    if (!isValid) return false;
    if (id == 78) return true;
    final upper = content!.toUpperCase();
    return upper.contains('AI账号') ||
        upper.contains('AI智能体') ||
        (upper.contains('AI') &&
            (content!.contains('账号') || content!.contains('内容真实性')));
  }

  Color? resolveTextColor() {
    if (textColor == null || textColor!.isEmpty) return null;
    try {
      return ColourUtils.parseColor(textColor!);
    } catch (_) {
      return null;
    }
  }

  Color? resolveBgColor() {
    if (bgColor == null || bgColor!.isEmpty) return null;
    try {
      return ColourUtils.parseColor(bgColor!);
    } catch (_) {
      return null;
    }
  }

  factory SpaceSysNotice.fromJson(Map<String, dynamic> json) {
    return SpaceSysNotice(
      id: (json['id'] as num?)?.toInt(),
      content: json['content']?.toString(),
      url: json['url']?.toString(),
      noticeType: (json['notice_type'] as num?)?.toInt(),
      icon: json['icon']?.toString(),
      textColor: json['text_color']?.toString(),
      bgColor: json['bg_color']?.toString(),
    );
  }

  static SpaceSysNotice? fromDynamicJson(dynamic raw) {
    if (raw is! Map) return null;
    final map = Map<String, dynamic>.from(raw);
    final parsed = SpaceSysNotice.fromJson(map);
    return parsed.isValid ? parsed : null;
  }

  Map<String, dynamic> toJson() => {
    if (id != null) 'id': id,
    if (content != null) 'content': content,
    if (url != null) 'url': url,
    if (noticeType != null) 'notice_type': noticeType,
    if (icon != null) 'icon': icon,
    if (textColor != null) 'text_color': textColor,
    if (bgColor != null) 'bg_color': bgColor,
  };
}
