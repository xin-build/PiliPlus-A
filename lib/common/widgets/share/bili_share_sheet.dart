import 'dart:ui' as ui;

import 'package:PiliPlus/common/widgets/image/network_img_layer.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/http/mall.dart';
import 'package:PiliPlus/http/share.dart';
import 'package:PiliPlus/models/common/image_type.dart';
import 'package:PiliPlus/services/share_card_service.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/android/android_helper.dart';
import 'package:PiliPlus/utils/image_utils.dart';
import 'package:PiliPlus/utils/page_utils.dart';
import 'package:PiliPlus/utils/platform_utils.dart';
import 'package:PiliPlus/utils/share_utils.dart';
import 'package:PiliPlus/utils/utils.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pretty_qr_code/pretty_qr_code.dart';

enum BiliShareType {
  video,
  pgc,
  story,
  live,
  dynamicPost,
  article,
  member,
  mall,
  workshop,
  togetherRoom,
}

/// 统一分享载体（对标官方 APK 分享卡片 + 二维码海报 + 官方短链 + 时间节点 + 好友私信 + 动态转发）
class BiliSharePayload {
  const BiliSharePayload({
    required this.type,
    required this.title,
    required this.url,
    this.subtitle = '',
    this.coverUrl = '',
    this.timestampSuffix,
    this.timestampLabel,
    this.statsText,
    this.badgeLabel,
    this.aid,
    this.bvid,
    this.pmContent,
    this.onRepostDynamic,
    this.onWatchLater,
    this.extraTile,
  });

  final BiliShareType type;
  final String title;
  final String subtitle;
  final String coverUrl;
  final String url;
  final String? timestampSuffix;
  final String? timestampLabel;
  final String? statsText;
  final String? badgeLabel;
  final int? aid;
  final String? bvid;
  final Map<String, dynamic>? pmContent;
  final VoidCallback? onRepostDynamic;
  final VoidCallback? onWatchLater;
  final Widget? extraTile;
}

class BiliShareSheet extends StatefulWidget {
  const BiliShareSheet({
    super.key,
    required this.payload,
  });

  final BiliSharePayload payload;

  static Future<void> show(
    BuildContext context, {
    required BiliSharePayload payload,
  }) {
    final isDesktop =
        PlatformUtils.isDesktop || MediaQuery.sizeOf(context).width >= 760;
    if (isDesktop) {
      return showDialog<void>(
        context: context,
        builder: (ctx) => Dialog(
          clipBehavior: Clip.antiAlias,
          insetPadding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520, maxHeight: 760),
            child: BiliShareSheet(payload: payload),
          ),
        ),
      );
    }
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (_) => BiliShareSheet(payload: payload),
    );
  }

  @override
  State<BiliShareSheet> createState() => _BiliShareSheetState();
}

class _BiliShareSheetState extends State<BiliShareSheet> {
  final GlobalKey _posterKey = GlobalKey();
  bool _includeTimestamp = false;
  bool _generatingShortLink = false;
  bool _savingPoster = false;
  bool _reportedShareStat = false;
  String? _shortUrl;

  BiliSharePayload get _p => widget.payload;

  bool get _hasTimestamp =>
      _p.timestampSuffix != null && _p.timestampSuffix!.trim().isNotEmpty;

  String get _effectiveUrl {
    if (_shortUrl != null && _shortUrl!.isNotEmpty) {
      return _shortUrl!;
    }
    if (_includeTimestamp && _hasTimestamp) {
      return '${_p.url}${_p.timestampSuffix}';
    }
    return _p.url;
  }

  void _reportShareStatOnce() {
    if (_reportedShareStat || !Accounts.main.isLogin) return;
    if (_p.aid == null && (_p.bvid == null || _p.bvid!.isEmpty)) return;
    _reportedShareStat = true;
    MallHttp.reportShareStat(aid: _p.aid, bvid: _p.bvid);
  }

  Future<void> _generateShortLink() async {
    if (_generatingShortLink) return;
    setState(() => _generatingShortLink = true);
    final rawTarget =
        _includeTimestamp && _hasTimestamp ? '${_p.url}${_p.timestampSuffix}' : _p.url;
    final short = await MallHttp.getShortLink(rawTarget);
    if (!mounted) return;
    setState(() {
      _generatingShortLink = false;
      if (short != null && short.isNotEmpty) {
        _shortUrl = short;
      }
    });
    if (short != null && short.isNotEmpty) {
      _reportShareStatOnce();
      await Clipboard.setData(ClipboardData(text: short));
      SmartDialog.showToast('已生成官方短链并复制: $short');
    } else {
      SmartDialog.showToast('短链接口暂不可用，已使用标准分享链接');
    }
  }

  Future<void> _savePoster() async {
    if (_savingPoster) return;
    setState(() => _savingPoster = true);
    try {
      final ctx = _posterKey.currentContext;
      final boundary =
          ctx?.findRenderObject() as RenderRepaintBoundary?;
      if (boundary == null) {
        SmartDialog.showToast('海报卡片尚未渲染完成');
        return;
      }
      final image = await boundary.toImage(pixelRatio: 2.5);
      final byteData =
          await image.toByteData(format: ui.ImageByteFormat.png);
      if (byteData == null) {
        SmartDialog.showToast('生成海报失败');
        return;
      }
      _reportShareStatOnce();
      final bytes = byteData.buffer.asUint8List();
      final ts = DateTime.now().millisecondsSinceEpoch;
      await ImageUtils.saveByteImg(
        bytes: bytes,
        fileName: 'piliplus_share_$ts',
        ext: 'png',
      );
    } catch (e) {
      SmartDialog.showToast('保存海报失败: $e');
    } finally {
      if (mounted) setState(() => _savingPoster = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final url = _effectiveUrl;
    final isLoggedIn = Accounts.main.isLogin;

    return Material(
      color: cs.surface,
      borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
      clipBehavior: Clip.antiAlias,
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          16,
          12,
          16,
          MediaQuery.viewPaddingOf(context).bottom + 16,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 36,
                height: 4,
                margin: const EdgeInsets.only(bottom: 10),
                decoration: BoxDecoration(
                  color: cs.outlineVariant,
                  borderRadius: BorderRadius.circular(99),
                ),
              ),
            ),
            Row(
              children: [
                Icon(Icons.share_rounded, size: 19, color: cs.primary),
                const SizedBox(width: 8),
                Text(
                  '分享给好友 · 海报卡片',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const Spacer(),
                IconButton(
                  tooltip: '关闭',
                  visualDensity: VisualDensity.compact,
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close_rounded),
                ),
              ],
            ),
            const SizedBox(height: 8),

            // 可截图分享海报卡（含封面、标题、UP、实时扫码二维码）
            RepaintBoundary(
              key: _posterKey,
              child: Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      cs.primaryContainer.withValues(alpha: 0.42),
                      cs.surfaceContainerHighest.withValues(alpha: 0.92),
                    ],
                  ),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: cs.primary.withValues(alpha: 0.25),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (_p.coverUrl.isNotEmpty)
                          ClipRRect(
                            borderRadius: BorderRadius.circular(10),
                            child: NetworkImgLayer(
                              src: _p.coverUrl,
                              width: 110,
                              height: 70,
                              type: _p.type == BiliShareType.member
                                  ? ImageType.avatar
                                  : ImageType.emote,
                            ),
                          )
                        else
                          Container(
                            width: 70,
                            height: 70,
                            decoration: BoxDecoration(
                              color: cs.primary.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Icon(
                              Icons.tv_rounded,
                              color: cs.primary,
                              size: 32,
                            ),
                          ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (_p.badgeLabel != null &&
                                  _p.badgeLabel!.isNotEmpty)
                                Container(
                                  margin: const EdgeInsets.only(bottom: 4),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 7,
                                    vertical: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: cs.primary,
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Text(
                                    _p.badgeLabel!,
                                    style: TextStyle(
                                      color: cs.onPrimary,
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              Text(
                                _p.title,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.titleSmall?.copyWith(
                                  fontWeight: FontWeight.w700,
                                  height: 1.25,
                                ),
                              ),
                              if (_p.subtitle.isNotEmpty) ...[
                                const SizedBox(height: 4),
                                Text(
                                  _p.subtitle,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: cs.onSurfaceVariant,
                                  ),
                                ),
                              ],
                              if (_p.statsText != null &&
                                  _p.statsText!.isNotEmpty) ...[
                                const SizedBox(height: 3),
                                Text(
                                  _p.statsText!,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.labelSmall?.copyWith(
                                    color: cs.primary,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: cs.surface.withValues(alpha: 0.78),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  _shortUrl != null
                                      ? '官方短链已就绪'
                                      : '扫码或复制链接直达',
                                  style: theme.textTheme.labelSmall?.copyWith(
                                    color: cs.primary,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                const SizedBox(height: 3),
                                SelectableText(
                                  url,
                                  maxLines: 2,
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: cs.onSurfaceVariant,
                                    fontSize: 11.5,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 10),
                          Container(
                            width: 96,
                            height: 96,
                            padding: const EdgeInsets.all(6),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: Colors.black.withValues(alpha: 0.08),
                              ),
                            ),
                            child: PrettyQrView.data(
                              data: url,
                              decoration: const PrettyQrDecoration(
                                shape: PrettyQrSquaresSymbol(
                                  color: Colors.black87,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),

            if (_hasTimestamp) ...[
              const SizedBox(height: 8),
              SwitchListTile.adaptive(
                dense: true,
                contentPadding: const EdgeInsets.symmetric(horizontal: 6),
                secondary: Icon(Icons.timer_outlined, color: cs.primary),
                title: Text(
                  _p.timestampLabel ?? '精确空降至当前播放进度',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                subtitle: Text(
                  '附加时间锚点 (${_p.timestampSuffix})',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: cs.onSurfaceVariant,
                  ),
                ),
                value: _includeTimestamp,
                onChanged: (v) {
                  setState(() {
                    _includeTimestamp = v;
                    _shortUrl = null;
                  });
                },
              ),
            ],

            if (_p.extraTile != null) ...[
              const SizedBox(height: 6),
              _p.extraTile!,
            ],

            const SizedBox(height: 12),
            Text(
              '快捷分享通道',
              style: theme.textTheme.labelMedium?.copyWith(
                color: cs.outline,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                if (isLoggedIn && _p.pmContent != null)
                  _ShareActionTile(
                    icon: Icons.forward_to_inbox_rounded,
                    label: '私信好友',
                    color: const Color(0xFFFB7299),
                    onTap: () {
                      _reportShareStatOnce();
                      Navigator.of(context).pop();
                      PageUtils.pmShare(context, content: _p.pmContent!);
                    },
                  ),
                if (isLoggedIn && _p.onRepostDynamic != null)
                  _ShareActionTile(
                    icon: Icons.repeat_rounded,
                    label: '转发动态',
                    color: const Color(0xFF00AEEC),
                    onTap: () {
                      _reportShareStatOnce();
                      Navigator.of(context).pop();
                      _p.onRepostDynamic!();
                    },
                  ),
                _OfficialShareCardTile(
                  channel: ShareHttp.channelQq,
                  icon: Icons.chat_bubble_outline_rounded,
                  label: 'QQ 卡片',
                  color: const Color(0xFF12B7F5),
                  payload: _p,
                  effectiveUrl: url,
                  onBeforeShare: _reportShareStatOnce,
                ),
                _OfficialShareCardTile(
                  channel: ShareHttp.channelQzone,
                  icon: Icons.auto_awesome_outlined,
                  label: 'QQ 空间',
                  color: const Color(0xFFFFB74D),
                  payload: _p,
                  effectiveUrl: url,
                  onBeforeShare: _reportShareStatOnce,
                ),
                _OfficialShareCardTile(
                  channel: ShareHttp.channelWeixin,
                  icon: Icons.wechat_rounded,
                  label: '微信卡片',
                  color: const Color(0xFF07C160),
                  payload: _p,
                  effectiveUrl: url,
                  onBeforeShare: _reportShareStatOnce,
                ),
                _OfficialCardPreviewButton(
                  payload: _p,
                  effectiveUrl: url,
                ),
                _ShareActionTile(
                  icon: Icons.image_outlined,
                  label: _savingPoster ? '生成中...' : '保存海报',
                  color: const Color(0xFF7E57C2),
                  onTap: _savePoster,
                ),
                _ShareActionTile(
                  icon: Icons.link_rounded,
                  label: _generatingShortLink ? '生成中...' : '官方短链',
                  color: const Color(0xFF26A69A),
                  onTap: _generateShortLink,
                ),
                _ShareActionTile(
                  icon: Icons.copy_rounded,
                  label: '复制链接',
                  color: cs.primary,
                  onTap: () {
                    _reportShareStatOnce();
                    Utils.copyText(url);
                  },
                ),
                _ShareActionTile(
                  icon: Icons.article_outlined,
                  label: '复制文案',
                  color: const Color(0xFF5C6BC0),
                  onTap: () {
                    _reportShareStatOnce();
                    final sub = _p.subtitle.isNotEmpty
                        ? ' (${_p.subtitle})'
                        : '';
                    Utils.copyText('${_p.title}$sub\n$url');
                  },
                ),
                if (_p.onWatchLater != null)
                  _ShareActionTile(
                    icon: Icons.watch_later_outlined,
                    label: '稍后再看',
                    color: const Color(0xFFFFB74D),
                    onTap: () {
                      Navigator.of(context).pop();
                      _p.onWatchLater!();
                    },
                  ),
                _ShareActionTile(
                  icon: Icons.ios_share_rounded,
                  label: '系统分享',
                  color: const Color(0xFF42A5F5),
                  onTap: () {
                    _reportShareStatOnce();
                    Get.back();
                    ShareUtils.shareText('${_p.title} - $url');
                  },
                ),
                _ShareActionTile(
                  icon: Icons.open_in_new_rounded,
                  label: '外部打开',
                  color: const Color(0xFF78909C),
                  onTap: () {
                    Navigator.of(context).pop();
                    PiliAndroidHelper.openUrl(url);
                  },
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _ShareActionTile extends StatelessWidget {
  const _ShareActionTile({
    required this.icon,
    required this.label,
    required this.color,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      child: SizedBox(
        width: 72,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: color.withValues(alpha: 0.28)),
                ),
                child: Icon(icon, color: color, size: 22),
              ),
              const SizedBox(height: 6),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelSmall?.copyWith(
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _OfficialShareCardTile extends StatefulWidget {
  const _OfficialShareCardTile({
    required this.channel,
    required this.icon,
    required this.label,
    required this.color,
    required this.payload,
    required this.effectiveUrl,
    required this.onBeforeShare,
  });

  final String channel;
  final IconData icon;
  final String label;
  final Color color;
  final BiliSharePayload payload;
  final String effectiveUrl;
  final VoidCallback onBeforeShare;

  @override
  State<_OfficialShareCardTile> createState() => _OfficialShareCardTileState();
}

class _OfficialShareCardTileState extends State<_OfficialShareCardTile> {
  bool _sending = false;

  Future<void> _trigger() async {
    if (_sending) return;
    setState(() => _sending = true);
    widget.onBeforeShare();
    final res = await ShareCardService.shareToOfficialChannel(
      channel: widget.channel,
      aid: widget.payload.aid,
      bvid: widget.payload.bvid,
      title: widget.payload.title,
      fallbackUrl: widget.effectiveUrl,
      coverUrl: widget.payload.coverUrl,
    );
    if (!mounted) return;
    setState(() => _sending = false);
    SmartDialog.showToast(res.message);
  }

  @override
  Widget build(BuildContext context) {
    return _ShareActionTile(
      icon: widget.icon,
      label: _sending ? '生成中...' : widget.label,
      color: widget.color,
      onTap: _trigger,
    );
  }
}

class _OfficialCardPreviewButton extends StatelessWidget {
  const _OfficialCardPreviewButton({
    required this.payload,
    required this.effectiveUrl,
  });

  final BiliSharePayload payload;
  final String effectiveUrl;

  Future<void> _openPreview(BuildContext context) async {
    SmartDialog.showLoading(msg: '正在向 B 站官方通道拉取小程序卡片...');
    final res = await ShareHttp.fetchOfficialShareCard(
      aid: payload.aid,
      bvid: payload.bvid,
      channel: ShareHttp.channelQq,
      shareMode: 7,
      fallbackTitle: payload.title,
      fallbackLink: effectiveUrl,
      fallbackPicture: payload.coverUrl,
    );
    SmartDialog.dismiss();
    if (!context.mounted) return;

    final card = res is Success<BiliOfficialShareCard>
        ? res.response
        : BiliOfficialShareCard(
            channel: ShareHttp.channelQq,
            title: payload.title,
            content: payload.subtitle,
            picture: payload.coverUrl,
            link: effectiveUrl,
          );
    final arkJson = ShareCardService.buildQqArkPayloadJson(card);

    await showDialog<void>(
      context: context,
      builder: (ctx) {
        final theme = Theme.of(ctx);
        final cs = theme.colorScheme;
        return AlertDialog(
          title: const Text('官方 QQ / 微信卡片预览'),
          content: SizedBox(
            width: 440,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // 模拟 QQ 小程序富卡片样式
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: cs.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: cs.outlineVariant),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Icon(
                              Icons.tv_rounded,
                              size: 16,
                              color: Color(0xFFFB7299),
                            ),
                            const SizedBox(width: 6),
                            Text(
                              card.header,
                              style: theme.textTheme.labelMedium?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const Spacer(),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: cs.primaryContainer,
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                '小程序 ${card.programId}',
                                style: theme.textTheme.labelSmall?.copyWith(
                                  fontSize: 10,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text(
                          card.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        if (card.content.isNotEmpty) ...[
                          const SizedBox(height: 4),
                          Text(
                            card.content,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: cs.onSurfaceVariant,
                            ),
                          ),
                        ],
                        if (card.picture.isNotEmpty) ...[
                          const SizedBox(height: 8),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(10),
                            child: AspectRatio(
                              aspectRatio: 16 / 9,
                              child: NetworkImgLayer(
                                src: card.picture,
                                width: 380,
                                height: 214,
                              ),
                            ),
                          ),
                        ],
                        const SizedBox(height: 8),
                        Text(
                          '直达链接: ${card.link}',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: cs.primary,
                          ),
                        ),
                        if (card.programPath.isNotEmpty) ...[
                          const SizedBox(height: 2),
                          Text(
                            '页面路径: ${card.programPath}',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: cs.outline,
                              fontFamily: 'monospace',
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () {
                Utils.copyText(arkJson);
              },
              child: const Text('复制 QQ Ark JSON'),
            ),
            TextButton(
              onPressed: () {
                Utils.copyText(ShareCardService.buildMiniProgramCardText(card));
              },
              child: const Text('复制卡片文案'),
            ),
            FilledButton(
              onPressed: () async {
                Navigator.of(ctx).pop();
                final r = await ShareCardService.shareToOfficialChannel(
                  channel: ShareHttp.channelQq,
                  aid: payload.aid,
                  bvid: payload.bvid,
                  title: payload.title,
                  fallbackUrl: effectiveUrl,
                  coverUrl: payload.coverUrl,
                );
                SmartDialog.showToast(r.message);
              },
              child: const Text('立即发往 QQ'),
            ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return _ShareActionTile(
      icon: Icons.widgets_outlined,
      label: '卡片预览',
      color: const Color(0xFF00AEEC),
      onTap: () => _openPreview(context),
    );
  }
}
