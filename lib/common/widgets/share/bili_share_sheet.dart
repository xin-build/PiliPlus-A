import 'dart:io' show Platform;
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:PiliPlus/common/widgets/image/network_img_layer.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/http/mall.dart';
import 'package:PiliPlus/http/share.dart';
import 'package:PiliPlus/models/common/image_type.dart';
import 'package:PiliPlus/services/share_card_service.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/android/android_helper.dart';
import 'package:PiliPlus/utils/app_theme_icons.dart';
import 'package:PiliPlus/utils/design_style.dart';
import 'package:PiliPlus/utils/image_utils.dart';
import 'package:PiliPlus/utils/motion_utils.dart';
import 'package:PiliPlus/utils/page_utils.dart';
import 'package:PiliPlus/utils/platform_utils.dart';
import 'package:PiliPlus/utils/share_utils.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:PiliPlus/utils/utils.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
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
  music,
  fav,
  topic,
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
    this.oid,
    this.shareOrigin,
    this.shareId,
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
  final String? oid;
  final String? shareOrigin;
  final String? shareId;
  final Map<String, dynamic>? pmContent;
  final VoidCallback? onRepostDynamic;
  final VoidCallback? onWatchLater;
  final Widget? extraTile;
}

class BiliShareSheet extends StatefulWidget {
  const BiliShareSheet({
    super.key,
    required this.payload,
    this.callerContext,
  });

  final BiliSharePayload payload;
  final BuildContext? callerContext;

  static Future<void> show(
    BuildContext context, {
    required BiliSharePayload payload,
  }) {
    final isDesktop =
        PlatformUtils.isDesktop || MediaQuery.sizeOf(context).width >= 760;
    if (isDesktop) {
      final tokens = AppDesign.of(context);
      return AppMotion.showAnimatedDialog<void>(
        context: context,
        builder: (ctx) => Dialog(
          backgroundColor: tokens.isMaterial ? null : tokens.cardColor,
          surfaceTintColor: Colors.transparent,
          shape: tokens.cardShape(
            radius: tokens.isMaterial ? 24.0 : tokens.cardRadius,
          ),
          clipBehavior: Clip.antiAlias,
          insetPadding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520, maxHeight: 760),
            child: BiliShareSheet(payload: payload, callerContext: context),
          ),
        ),
      );
    }
    return showDesignBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      wrapInDesignSheet: false,
      builder: (_) => BiliShareSheet(payload: payload, callerContext: context),
    );
  }

  @override
  State<BiliShareSheet> createState() => _BiliShareSheetState();
}

class _BiliShareSheetState extends State<BiliShareSheet> {
  final GlobalKey _posterKey = GlobalKey();
  bool _includeTimestamp = false;
  bool _preferWebCard = Pref.preferWebShareCard;
  bool _generatingShortLink = false;
  bool _savingPoster = false;
  bool _reportedShareStat = false;
  String? _shortUrl;

  BiliSharePayload get _p => widget.payload;

  bool get _hasTimestamp =>
      _p.timestampSuffix != null && _p.timestampSuffix!.trim().isNotEmpty;

  String get _defaultShareOrigin {
    if (_p.shareOrigin != null && _p.shareOrigin!.isNotEmpty) {
      return _p.shareOrigin!;
    }
    return switch (_p.type) {
      BiliShareType.pgc => 'new_ogv',
      BiliShareType.story => 'story',
      BiliShareType.dynamicPost => 'dynamic',
      BiliShareType.live => 'live',
      BiliShareType.article => 'article',
      BiliShareType.member => 'space',
      BiliShareType.mall => 'mall',
      BiliShareType.workshop => 'workshop',
      BiliShareType.togetherRoom => 'together',
      BiliShareType.music => 'music',
      BiliShareType.fav => 'fav',
      BiliShareType.topic => 'topic',
      _ => 'vinfo_player',
    };
  }

  String? get _effectiveOid {
    if (_p.oid != null && _p.oid!.trim().isNotEmpty) {
      return _p.oid!.trim();
    }
    if (_p.aid != null && _p.aid! > 0) {
      return _p.aid.toString();
    }
    return null;
  }

  String get _rawTargetWithTimestamp {
    if (!_includeTimestamp || !_hasTimestamp) return _p.url;
    final suffix = _p.timestampSuffix!.trim();
    if (_p.url.contains('?') && suffix.startsWith('?')) {
      return '${_p.url}&${suffix.substring(1)}';
    }
    if (!_p.url.contains('?') && suffix.startsWith('&')) {
      return '${_p.url}?${suffix.substring(1)}';
    }
    return '${_p.url}$suffix';
  }

  String get _effectiveUrl {
    final base = (_shortUrl != null && _shortUrl!.isNotEmpty)
        ? _shortUrl!
        : _rawTargetWithTimestamp;
    return base;
  }

  void _reportShareStatOnce([String channel = ShareHttp.channelCopy]) {
    if (_reportedShareStat || !Accounts.main.isLogin) return;
    _reportedShareStat = true;
    if (_p.aid != null || (_p.bvid != null && _p.bvid!.isNotEmpty)) {
      MallHttp.reportShareStat(aid: _p.aid, bvid: _p.bvid);
    }
    final oid = _effectiveOid;
    if (oid != null && oid.isNotEmpty) {
      ShareHttp.reportShareFinish(
        oid: oid,
        shareChannel: channel,
        shareOrigin: _defaultShareOrigin,
        shareId: _p.shareId,
      );
    }
  }

  Future<void> _generateShortLink() async {
    if (_generatingShortLink) return;
    setState(() => _generatingShortLink = true);
    try {
      final rawTarget = _rawTargetWithTimestamp;
      final short = await ShareHttp.fetchShortLink(
        aid: _p.aid,
        bvid: _p.bvid,
        oid: _effectiveOid,
        shareOrigin: _defaultShareOrigin,
        shareId: _p.shareId,
        rawUrl: rawTarget,
        isMall: _p.type == BiliShareType.mall,
      );
      if (!mounted) return;
      if (short != null && short.isNotEmpty) {
        if (!mounted) return;
        setState(() {
          _shortUrl = short;
        });
        _reportShareStatOnce(ShareHttp.channelCopy);
        await Clipboard.setData(ClipboardData(text: short));
        SmartDialog.showToast('已生成官方短链并复制: $short');
      } else {
        await Clipboard.setData(ClipboardData(text: _effectiveUrl));
        SmartDialog.showToast('当前内容暂不支持短链，已复制标准化链接');
      }
    } catch (_) {
      if (mounted) {
        await Clipboard.setData(ClipboardData(text: _effectiveUrl));
        SmartDialog.showToast('短链请求失败，已复制当前链接');
      }
    } finally {
      if (mounted) {
        setState(() => _generatingShortLink = false);
      }
    }
  }

  Future<Uint8List?> _capturePosterBytes() async {
    final ctx = _posterKey.currentContext;
    final boundary = ctx?.findRenderObject() as RenderRepaintBoundary?;
    if (boundary == null) {
      SmartDialog.showToast('海报卡片尚未渲染完成');
      return null;
    }
    if (boundary.debugNeedsPaint) {
      await WidgetsBinding.instance.endOfFrame;
    }
    final image = await boundary.toImage(pixelRatio: 2.5);
    final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
    if (byteData == null) {
      SmartDialog.showToast('生成海报失败');
      return null;
    }
    return byteData.buffer.asUint8List();
  }

  Future<void> _savePoster() async {
    if (_savingPoster) return;
    setState(() => _savingPoster = true);
    try {
      final bytes = await _capturePosterBytes();
      if (bytes == null) return;
      _reportShareStatOnce();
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

  Future<void> _sharePosterImage() async {
    if (_savingPoster) return;
    setState(() => _savingPoster = true);
    try {
      final bytes = await _capturePosterBytes();
      if (bytes == null) return;
      _reportShareStatOnce(ShareHttp.channelGeneric);
      final ts = DateTime.now().millisecondsSinceEpoch;
      await ShareUtils.shareImageBytes(
        bytes,
        fileName: 'piliplus_share_$ts.png',
        text: '${_p.title}\n$_effectiveUrl',
      );
    } catch (e) {
      SmartDialog.showToast('分享海报失败: $e');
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

    final tokens = AppDesign.of(context);

    return Material(
      color: tokens.isMaterial ? cs.surface : tokens.cardColor,
      shape: tokens.cardShape(radius: tokens.isFluent ? 8 : (tokens.isMiuix ? 24 : 20)),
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
                DesignThemeIcon(
                  role: AppIconRole.share,
                  size: 19,
                  color: cs.primary,
                ),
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
                  icon: const DesignThemeIcon(role: AppIconRole.close),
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
                            child: DesignThemeIcon.adapt(
                              Icon(
                                Icons.tv_rounded,
                                color: cs.primary,
                                size: 32,
                              ),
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
                            child: InkWell(
                              borderRadius: BorderRadius.circular(8),
                              onTap: () {
                                _reportShareStatOnce(ShareHttp.channelCopy);
                                Utils.copyText(url);
                              },
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 2,
                                  vertical: 2,
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Flexible(
                                          child: Text(
                                            _shortUrl != null
                                                ? '官方短链已就绪 · 点击复制'
                                                : '扫码或轻触复制直达链接',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: theme.textTheme.labelSmall
                                                ?.copyWith(
                                                  color: cs.primary,
                                                  fontWeight: FontWeight.w700,
                                                ),
                                          ),
                                        ),
                                        const SizedBox(width: 4),
                                        DesignThemeIcon(
                                          role: AppIconRole.copy,
                                          size: 12,
                                          color: cs.primary,
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 3),
                                    Text(
                                      url,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: theme.textTheme.bodySmall
                                          ?.copyWith(
                                            color: cs.onSurfaceVariant,
                                            fontSize: 11.5,
                                          ),
                                    ),
                                  ],
                                ),
                              ),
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
              DesignSwitchListTile(
                dense: true,
                contentPadding: const EdgeInsets.symmetric(horizontal: 6),
                secondary: DesignThemeIcon(
                  role: AppIconRole.history,
                  color: cs.primary,
                ),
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

            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                DesignChoiceChip(
                  label: Row(
                    mainAxisSize: MainAxisSize.min,
                    spacing: 6,
                    children: [
                      DesignThemeIcon.adapt(
                        const Icon(Icons.public_rounded, size: 15),
                      ),
                      const Text('网页卡片分享'),
                    ],
                  ),
                  selected: _preferWebCard,
                  onSelected: (v) async {
                    setState(() => _preferWebCard = v);
                    await GStorage.setting.put(
                      SettingBoxKey.preferWebShareCard,
                      v,
                    );
                  },
                ),
              ],
            ),

            const SizedBox(height: 12),
            Text(
              '快捷分享通道',
              style: theme.textTheme.labelMedium?.copyWith(
                color: cs.outline,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 10),
            LayoutBuilder(
              builder: (context, constraints) {
                final columns = constraints.maxWidth >= 420 ? 5 : 4;
                final tileWidth =
                    ((constraints.maxWidth - (columns - 1) * 8) / columns)
                        .clamp(64.0, 96.0);
                final tiles = <Widget>[
                  if (isLoggedIn && _p.pmContent != null)
                    _ShareActionTile(
                      width: tileWidth,
                      icon: Icons.forward_to_inbox_rounded,
                      label: '私信好友',
                      emphasized: true,
                      onTap: () {
                        _reportShareStatOnce(ShareHttp.channelCopy);
                        final hostCtx = (widget.callerContext?.mounted ?? false)
                            ? widget.callerContext!
                            : context;
                        Navigator.of(context).pop();
                        PageUtils.pmShare(hostCtx, content: _p.pmContent!);
                      },
                    ),
                  if (isLoggedIn && _p.onRepostDynamic != null)
                    _ShareActionTile(
                      width: tileWidth,
                      icon: Icons.repeat_rounded,
                      label: '转发动态',
                      emphasized: true,
                      onTap: () {
                        _reportShareStatOnce(ShareHttp.channelCopy);
                        Navigator.of(context).pop();
                        _p.onRepostDynamic!();
                      },
                    ),
                  _OfficialShareCardTile(
                    width: tileWidth,
                    channel: ShareHttp.channelQq,
                    icon: Icons.chat_bubble_outline_rounded,
                    label: 'QQ 卡片',
                    payload: _p,
                    effectiveUrl: url,
                    shareOrigin: _defaultShareOrigin,
                    oid: _effectiveOid,
                    preferWebCard: _preferWebCard,
                    onBeforeShare: () =>
                        _reportShareStatOnce(ShareHttp.channelQq),
                  ),
                  _OfficialShareCardTile(
                    width: tileWidth,
                    channel: ShareHttp.channelQzone,
                    icon: Icons.auto_awesome_outlined,
                    label: 'QQ 空间',
                    payload: _p,
                    effectiveUrl: url,
                    shareOrigin: _defaultShareOrigin,
                    oid: _effectiveOid,
                    preferWebCard: _preferWebCard,
                    onBeforeShare: () =>
                        _reportShareStatOnce(ShareHttp.channelQzone),
                  ),
                  _OfficialShareCardTile(
                    width: tileWidth,
                    channel: ShareHttp.channelWeixin,
                    icon: Icons.wechat_rounded,
                    label: '微信分享',
                    payload: _p,
                    effectiveUrl: url,
                    shareOrigin: _defaultShareOrigin,
                    oid: _effectiveOid,
                    preferWebCard: _preferWebCard,
                    onBeforeShare: () =>
                        _reportShareStatOnce(ShareHttp.channelWeixin),
                  ),
                  _OfficialShareCardTile(
                    width: tileWidth,
                    channel: ShareHttp.channelWeixinMoment,
                    icon: Icons.camera_outlined,
                    label: '朋友圈',
                    payload: _p,
                    effectiveUrl: url,
                    shareOrigin: _defaultShareOrigin,
                    oid: _effectiveOid,
                    preferWebCard: _preferWebCard,
                    onBeforeShare: () =>
                        _reportShareStatOnce(ShareHttp.channelWeixinMoment),
                  ),
                  _OfficialCardPreviewButton(
                    width: tileWidth,
                    payload: _p,
                    effectiveUrl: url,
                    shareOrigin: _defaultShareOrigin,
                    oid: _effectiveOid,
                    preferWebCard: _preferWebCard,
                  ),
                  _ShareActionTile(
                    width: tileWidth,
                    icon: Icons.image_outlined,
                    label: _savingPoster ? '生成中...' : '保存海报',
                    onTap: _savePoster,
                  ),
                  if (!PlatformUtils.isDesktop)
                    _ShareActionTile(
                      width: tileWidth,
                      icon: Icons.photo_library_outlined,
                      label: '分享海报',
                      onTap: _sharePosterImage,
                    ),
                  _ShareActionTile(
                    width: tileWidth,
                    icon: Icons.link_rounded,
                    label: _generatingShortLink ? '生成中...' : '官方短链',
                    onTap: _generateShortLink,
                  ),
                  _ShareActionTile(
                    width: tileWidth,
                    icon: Icons.copy_rounded,
                    label: '复制链接',
                    emphasized: true,
                    onTap: () {
                      _reportShareStatOnce(ShareHttp.channelCopy);
                      Utils.copyText(url);
                    },
                  ),
                  _ShareActionTile(
                    width: tileWidth,
                    icon: Icons.article_outlined,
                    label: '复制文案',
                    onTap: () {
                      _reportShareStatOnce(ShareHttp.channelCopy);
                      final sub = _p.subtitle.isNotEmpty
                          ? ' (${_p.subtitle})'
                          : '';
                      Utils.copyText('${_p.title}$sub\n$url');
                    },
                  ),
                  if (_p.onWatchLater != null)
                    _ShareActionTile(
                      width: tileWidth,
                      icon: Icons.watch_later_outlined,
                      label: '稍后再看',
                      onTap: () {
                        Navigator.of(context).pop();
                        _p.onWatchLater!();
                      },
                    ),
                  _ShareActionTile(
                    width: tileWidth,
                    icon: Icons.ios_share_rounded,
                    label: PlatformUtils.isDesktop ? '复制分享' : '系统分享',
                    onTap: () {
                      _reportShareStatOnce(ShareHttp.channelGeneric);
                      Navigator.of(context).pop();
                      ShareUtils.shareText('${_p.title} - $url');
                    },
                  ),
                  _ShareActionTile(
                    width: tileWidth,
                    icon: Icons.open_in_new_rounded,
                    label: '外部打开',
                    onTap: () {
                      Navigator.of(context).pop();
                      if (Platform.isAndroid) {
                        PiliAndroidHelper.openUrl(url);
                      } else {
                        PageUtils.launchURL(url);
                      }
                    },
                  ),
                ];
                return Wrap(
                  spacing: 8,
                  runSpacing: 10,
                  children: tiles,
                );
              },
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
    required this.onTap,
    this.width = 74,
    this.emphasized = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final double width;
  final bool emphasized;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final bg = emphasized
        ? cs.primaryContainer.withValues(alpha: 0.72)
        : cs.surfaceContainerHighest.withValues(alpha: 0.6);
    final fg = emphasized ? cs.onPrimaryContainer : cs.onSurfaceVariant;
    final tokens = AppDesign.of(context);
    final radius = tokens.isFluent ? 6.0 : (tokens.isMiuix ? 16.0 : 14.0);
    return DesignInteractive(
      borderRadius: BorderRadius.circular(radius),
      onTap: onTap,
      child: SizedBox(
        width: width,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 2),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  color: bg,
                  borderRadius: BorderRadius.circular(radius),
                ),
                child: DesignThemeIcon.adapt(
                  Icon(icon, color: fg, size: 22),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: cs.onSurface,
                  fontWeight: emphasized ? FontWeight.w600 : FontWeight.w500,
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
    required this.payload,
    required this.effectiveUrl,
    required this.shareOrigin,
    required this.oid,
    required this.preferWebCard,
    required this.onBeforeShare,
    this.width = 74,
  });

  final String channel;
  final IconData icon;
  final String label;
  final BiliSharePayload payload;
  final String effectiveUrl;
  final String shareOrigin;
  final String? oid;
  final bool preferWebCard;
  final VoidCallback onBeforeShare;
  final double width;

  @override
  State<_OfficialShareCardTile> createState() => _OfficialShareCardTileState();
}

class _OfficialShareCardTileState extends State<_OfficialShareCardTile> {
  bool _sending = false;

  Future<void> _trigger() async {
    if (_sending) return;
    setState(() => _sending = true);
    try {
      widget.onBeforeShare();
      final res = await ShareCardService.shareToOfficialChannel(
        channel: widget.channel,
        aid: widget.payload.aid,
        bvid: widget.payload.bvid,
        oid: widget.oid,
        shareOrigin: widget.shareOrigin,
        shareId: widget.payload.shareId,
        title: widget.payload.title,
        fallbackUrl: widget.effectiveUrl,
        coverUrl: widget.payload.coverUrl,
        preferWebCard: widget.preferWebCard,
      );
      if (!mounted) return;
      SmartDialog.showToast(res.message);
    } catch (e) {
      if (mounted) SmartDialog.showToast('构造分享卡片失败: $e');
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return _ShareActionTile(
      width: widget.width,
      icon: widget.icon,
      label: _sending ? '生成中...' : widget.label,
      onTap: _trigger,
    );
  }
}

class _OfficialCardPreviewButton extends StatelessWidget {
  const _OfficialCardPreviewButton({
    required this.payload,
    required this.effectiveUrl,
    required this.shareOrigin,
    required this.oid,
    required this.preferWebCard,
    this.width = 74,
  });

  final BiliSharePayload payload;
  final String effectiveUrl;
  final String shareOrigin;
  final String? oid;
  final bool preferWebCard;
  final double width;

  Future<void> _openPreview(BuildContext context) async {
    SmartDialog.showLoading(
      msg: preferWebCard ? '正在拉取官方网页分享卡片...' : '正在向 B 站官方通道拉取小程序卡片...',
    );
    late final LoadingState<BiliOfficialShareCard> res;
    try {
      res = await ShareHttp.fetchOfficialShareCard(
        aid: payload.aid,
        bvid: payload.bvid,
        oid: oid,
        shareOrigin: shareOrigin,
        shareId: payload.shareId,
        channel: ShareHttp.channelQq,
        shareMode: preferWebCard ? 3 : 7,
        fallbackTitle: payload.title,
        fallbackLink: effectiveUrl,
        fallbackPicture: payload.coverUrl,
      );
    } catch (_) {
      res = Error('拉取官方分享卡片失败');
    } finally {
      await SmartDialog.dismiss(status: SmartStatus.loading);
    }
    if (!context.mounted) return;

    final card = res is Success<BiliOfficialShareCard>
        ? res.response
        : BiliOfficialShareCard(
            channel: ShareHttp.channelQq,
            title: payload.title,
            content: payload.subtitle,
            picture: payload.coverUrl,
            link: effectiveUrl,
            programId: preferWebCard ? '' : '1109937557',
            shareMode: preferWebCard ? 3 : 7,
          );
    final arkJson = ShareCardService.buildQqArkPayloadJson(card);

    await showDesignDialog<void>(
      context: context,
      builder: (ctx) {
        final theme = Theme.of(ctx);
        final cs = theme.colorScheme;
        final maxDialogWidth = math.min(
          420.0,
          math.max(240.0, MediaQuery.sizeOf(ctx).width - 64),
        );
        return DesignAlertDialog(
          titleIconRole: AppIconRole.share,
          title: Text(preferWebCard ? '官方网页卡片预览' : '官方 QQ / 微信卡片预览'),
          content: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: maxDialogWidth),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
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
                            DesignThemeIcon.adapt(
                              const Icon(
                                Icons.tv_rounded,
                                size: 16,
                                color: Color(0xFFFB7299),
                              ),
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                card.header,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.labelMedium?.copyWith(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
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
                                preferWebCard || card.programId.isEmpty
                                    ? '网页卡片 (mode=${card.shareMode})'
                                    : '小程序 ${card.programId}',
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
            TextButton(
              onPressed: () {
                final webUrl = ShareCardService.buildDesktopQqConnectUrl(card);
                Navigator.of(ctx).pop();
                PageUtils.launchURL(webUrl);
              },
              child: const Text('QQ 网页卡片'),
            ),
            FilledButton(
              onPressed: () async {
                Navigator.of(ctx).pop();
                final r = await ShareCardService.shareToOfficialChannel(
                  channel: ShareHttp.channelQq,
                  aid: payload.aid,
                  bvid: payload.bvid,
                  oid: oid,
                  shareOrigin: shareOrigin,
                  shareId: payload.shareId,
                  title: payload.title,
                  fallbackUrl: effectiveUrl,
                  coverUrl: payload.coverUrl,
                  preferWebCard: preferWebCard,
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
      width: width,
      icon: Icons.widgets_outlined,
      label: '卡片预览',
      onTap: () => _openPreview(context),
    );
  }
}
