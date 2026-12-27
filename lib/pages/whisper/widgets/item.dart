import 'dart:convert';

import 'package:PiliPlus/common/assets.dart';
import 'package:PiliPlus/common/widgets/badge.dart';
import 'package:PiliPlus/common/widgets/dialog/dialog.dart';
import 'package:PiliPlus/common/widgets/dialog/simple_dialog_option.dart';
import 'package:PiliPlus/common/widgets/flutter/list_tile.dart';
import 'package:PiliPlus/common/widgets/pendant_avatar.dart';
import 'package:PiliPlus/grpc/bilibili/app/im/v1.pb.dart'
    show Session, SessionId, SessionPageType;
import 'package:PiliPlus/grpc/im.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/http/msg.dart';
import 'package:PiliPlus/pages/whisper_secondary/view.dart';
import 'package:PiliPlus/router/app_page.dart';
import 'package:PiliPlus/utils/app_theme_icons.dart';
import 'package:PiliPlus/utils/date_utils.dart';
import 'package:PiliPlus/utils/design_style.dart';
import 'package:PiliPlus/utils/extension/num_ext.dart';
import 'package:PiliPlus/utils/extension/theme_ext.dart';
import 'package:PiliPlus/utils/motion_utils.dart';
import 'package:PiliPlus/utils/page_utils.dart';
import 'package:PiliPlus/utils/platform_utils.dart';
import 'package:fixnum/fixnum.dart';
import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart' hide ListTile;

class WhisperSessionItem extends StatelessWidget {
  const WhisperSessionItem({
    super.key,
    required this.item,
    required this.onSetTop,
    required this.onSetMute,
    required this.onRemove,
    this.selected = false,
    this.onTapOverride,
  });

  final Session item;
  final Function(bool isTop, SessionId id) onSetTop;
  final Function(bool isMuted, Int64 talkerUid) onSetMute;
  final ValueChanged<int> onRemove;
  final bool selected;
  final VoidCallback? onTapOverride;

  static String resolveAvatarUrl(Session item) {
    if (!item.sessionInfo.avatar.hasFallbackLayers() ||
        item.sessionInfo.avatar.fallbackLayers.layers.isEmpty) {
      return '';
    }
    final resource =
        item.sessionInfo.avatar.fallbackLayers.layers.first.resource;
    if (resource.hasResImage()) {
      return resource.resImage.imageSrc.remote.url;
    }
    if (resource.hasResAnimation()) {
      return resource.resAnimation.webpSrc.remote.url;
    }
    if (resource.hasResNativeDraw()) {
      return resource.resNativeDraw.drawSrc.remote.url;
    }
    return '';
  }

  Future<void> _updateAck(BuildContext context) async {
    final talkerUid = item.id.privateId.talkerUid;
    final res = await ImGrpc.sessionDetail(talkerId: talkerUid, sessionType: 1);
    if (res case Success(:final response)) {
      final res = await MsgHttp.ackSessionMsg(
        talkerId: talkerUid.toInt(),
        ackSeqno: response.ackSeqno.toInt(),
      );
      if (res.isSuccess) {
        SmartDialog.showToast('已标为已读');
        item.clearUnread();
        if (context.mounted) {
          (context as Element).markNeedsBuild();
        }
      } else {
        res.toast();
      }
    } else {
      res.toast();
    }
  }

  @override
  Widget build(BuildContext context) {
    final avatar = resolveAvatarUrl(item);
    Map? vipInfo = item.sessionInfo.hasVipInfo()
        ? jsonDecode(item.sessionInfo.vipInfo)
        : null;

    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final tokens = AppDesign.of(context);
    final dur = AppMotion.mediumDuration;
    final curve = AppMotion.popCurve;
    final Color rowBg = selected
        ? (tokens.isFluent
              ? tokens.elevatedFillColor
              : cs.primaryContainer.withValues(
                  alpha: tokens.isMiuix ? 0.52 : 0.45,
                ))
        : (item.isPinned
              ? tokens.elevatedFillColor.withValues(
                  alpha: theme.isDark ? 0.42 : 0.65,
                )
              : Colors.transparent);
    final Color rowBorder = selected && !tokens.isMaterial
        ? cs.primary.withValues(alpha: tokens.isFluent ? 0.34 : 0.24)
        : Colors.transparent;
    final rowShape = tokens.cardShape(
      radius: tokens.navRadius,
      borderColor: rowBorder,
      borderWidth: selected && !tokens.isMaterial ? 1.0 : 0.0,
    );

    return Padding(
      padding: EdgeInsets.symmetric(
        horizontal: tokens.isMaterial ? 6 : 8,
        vertical: 2,
      ),
      child: Stack(
        children: [
          AnimatedContainer(
            duration: dur,
            curve: curve,
            decoration: ShapeDecoration(
              color: rowBg,
              shape: rowShape,
            ),
            clipBehavior: Clip.antiAlias,
            child: Theme(
              data: tokens.isMaterial
                  ? theme
                  : theme.copyWith(
                      splashFactory: NoSplash.splashFactory,
                      splashColor: Colors.transparent,
                      highlightColor: Colors.transparent,
                    ),
              child: ListTile(
                safeArea: true,
                shape: rowShape,
                tileColor: Colors.transparent,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 2,
                ),
                hoverColor: tokens.isFluent
                    ? cs.onSurface.withValues(alpha: 0.045)
                    : (tokens.isMiuix
                          ? cs.onSurface.withValues(alpha: 0.03)
                          : null),
                onLongPress: () => showDesignDialog(
                  context: context,
                  builder: (_) => DesignAlertDialog(
                    contentPadding: const .symmetric(vertical: 12),
                    content: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        DialogOption(
                          onPressed: () {
                            Get.back();
                            onSetTop(item.isPinned, item.id);
                          },
                          child: Text(item.isPinned ? '移除置顶' : '置顶'),
                        ),
                        if (item.id.privateId.hasTalkerUid()) ...[
                          if (kDebugMode || item.hasUnread())
                            DialogOption(
                              onPressed: () {
                                Get.back();
                                _updateAck(context);
                              },
                              child: const Text('标为已读'),
                            ),
                          DialogOption(
                            onPressed: () {
                              Get.back();
                              onSetMute(
                                item.isMuted,
                                item.id.privateId.talkerUid,
                              );
                            },
                            child: Text('${item.isMuted ? '关闭' : '开启'}免打扰'),
                          ),
                          DialogOption(
                            onPressed: () {
                              Get.back();
                              showConfirmDialog(
                                context: context,
                                title: const Text('确定删除该对话？'),
                                onConfirm: () => onRemove(
                                  item.id.privateId.talkerUid.toInt(),
                                ),
                              );
                            },
                            child: const Text('删除'),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                onSecondaryTapUp: PlatformUtils.isDesktop
                    ? (details) => showMenu(
                        context: context,
                        position: PageUtils.menuPosition(
                          details.globalPosition,
                        ),
                        items: <PopupMenuEntry<Never>>[
                          PopupMenuItem(
                            height: 42,
                            onTap: () => onSetTop(item.isPinned, item.id),
                            child: Text(item.isPinned ? '移除置顶' : '置顶'),
                          ),
                          if (item.id.privateId.hasTalkerUid()) ...[
                            if (kDebugMode || item.hasUnread())
                              PopupMenuItem(
                                height: 42,
                                onTap: () => _updateAck(context),
                                child: const Text('标为已读'),
                              ),
                            // if (kDebugMode)
                            //   PopupMenuItem(
                            //     height: 42,
                            //     onTap: () {
                            //       item.unread = Unread(
                            //         style: .UNREAD_STYLE_NUMBER,
                            //         number: .ONE,
                            //       );
                            //       (context as Element).markNeedsBuild();
                            //     },
                            //     child: const Text('标为未读'),
                            //   ),
                            PopupMenuItem(
                              height: 42,
                              onTap: () => onSetMute(
                                item.isMuted,
                                item.id.privateId.talkerUid,
                              ),
                              child: Text('${item.isMuted ? '关闭' : '开启'}免打扰'),
                            ),
                            const PopupMenuDivider(height: 10),
                            PopupMenuItem(
                              height: 42,
                              onTap: () => showConfirmDialog(
                                context: context,
                                title: const Text('确定删除该对话？'),
                                onConfirm: () => onRemove(
                                  item.id.privateId.talkerUid.toInt(),
                                ),
                              ),
                              child: Text(
                                '删除',
                                style: TextStyle(
                                  color: theme.colorScheme.error,
                                ),
                              ),
                            ),
                          ],
                        ],
                      )
                    : null,
                onTap: () {
                  if (item.hasUnread()) {
                    item.clearUnread();
                    if (context.mounted) {
                      (context as Element).markNeedsBuild();
                    }
                  }
                  if (onTapOverride != null) {
                    onTapOverride!();
                    return;
                  }
                  if (item.id.privateId.hasTalkerUid()) {
                    Get.toNamed(
                      '/whisperDetail',
                      arguments: {
                        'talkerId': item.id.privateId.talkerUid.toInt(),
                        'name': item.sessionInfo.sessionName,
                        'face': avatar,
                        if (item.sessionInfo.avatar.hasMid())
                          'mid': item.sessionInfo.avatar.mid.toInt(),
                        'isLive': item.sessionInfo.isLive,
                      },
                    );
                    return;
                  }

                  if (item.id.foldId.hasType()) {
                    SessionPageType? sessionPageType = switch (item
                        .id
                        .foldId
                        .type) {
                      .SESSION_TYPE_UNKNOWN => .SESSION_PAGE_TYPE_UNKNOWN,
                      .SESSION_TYPE_GROUP => .SESSION_PAGE_TYPE_GROUP,
                      .SESSION_TYPE_GROUP_FOLD => .SESSION_PAGE_TYPE_GROUP,
                      .SESSION_TYPE_UNFOLLOWED => .SESSION_PAGE_TYPE_UNFOLLOWED,
                      .SESSION_TYPE_STRANGER => .SESSION_PAGE_TYPE_STRANGER,
                      .SESSION_TYPE_DUSTBIN => .SESSION_PAGE_TYPE_DUSTBIN,
                      .SESSION_TYPE_CUSTOMER_FOLD =>
                        .SESSION_PAGE_TYPE_CUSTOMER,
                      .SESSION_TYPE_AI_FOLD => .SESSION_PAGE_TYPE_AI,
                      .SESSION_TYPE_CUSTOMER_ACCOUNT =>
                        .SESSION_PAGE_TYPE_CUSTOMER,
                      _ => null,
                    };
                    if (sessionPageType != null) {
                      pushPage(
                        WhisperSecPage(
                          name: item.sessionInfo.sessionName,
                          sessionPageType: sessionPageType,
                        ),
                      );
                    } else {
                      SmartDialog.showToast(item.id.foldId.type.name);
                    }
                    return;
                  }

                  if (item.id.hasSystemId()) {
                    switch (item.id.systemId.type) {
                      case .SESSION_TYPE_SYSTEM:
                        Get.toNamed('/sysMsg');
                      case .SESSION_TYPE_AI_FOLD:
                      case .SESSION_TYPE_CUSTOMER_ACCOUNT:
                      case .SESSION_TYPE_CUSTOMER_FOLD:
                      case .SESSION_TYPE_DUSTBIN:
                      case .SESSION_TYPE_GROUP:
                      case .SESSION_TYPE_GROUP_FOLD:
                      case .SESSION_TYPE_PRIVATE:
                      case .SESSION_TYPE_STRANGER:
                      case .SESSION_TYPE_UNFOLLOWED:
                      case .SESSION_TYPE_UNKNOWN:
                        SmartDialog.showToast(item.id.systemId.type.name);
                    }
                  }
                },
                leading: Builder(
                  builder: (context) {
                    final pendant = item
                        .sessionInfo
                        .avatar
                        .fallbackLayers
                        .layers
                        .elementAtOrNull(1)
                        ?.resource;
                    final official = item
                        .sessionInfo
                        .avatar
                        .fallbackLayers
                        .layers
                        .lastOrNull
                        ?.resource
                        .resImage
                        .imageSrc;

                    return GestureDetector(
                      onTap: item.sessionInfo.avatar.hasMid()
                          ? () => Get.toNamed(
                              '/member?mid=${item.sessionInfo.avatar.mid}',
                            )
                          : null,
                      child: PendantAvatar(
                        avatar,
                        size: 42,
                        badgeSize: 14,
                        pendantImage:
                            pendant?.resImage.imageSrc.remote.hasUrl() == true
                            ? pendant!.resImage.imageSrc.remote.url
                            : pendant?.resAnimation.webpSrc.remote.url,
                        vipStatus: vipInfo?['status'],
                        officialType: official?.hasLocalValue() == true
                            ? switch (official!.localValue) {
                                3 => 0,
                                4 => 1,
                                _ => null,
                              }
                            : null,
                      ),
                    );
                  },
                ),
                title: Row(
                  spacing: 5,
                  children: [
                    Expanded(
                      child: Row(
                        spacing: 5,
                        children: [
                          Flexible(
                            child: AnimatedDefaultTextStyle(
                              duration: dur,
                              curve: curve,
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: selected
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                                color:
                                    vipInfo?['status'] != null &&
                                        vipInfo!['status'] > 0 &&
                                        vipInfo['type'] == 2
                                    ? theme.colorScheme.vipColor
                                    : (selected ? cs.onSurface : cs.onSurface),
                              ),
                              child: Text(
                                item.sessionInfo.sessionName,
                                maxLines: 1,
                                overflow: .ellipsis,
                              ),
                            ),
                          ),
                          if (item.sessionInfo.userLabel.style.borderedLabel
                              .hasText())
                            PBadge(
                              isStack: false,
                              type: .line_secondary,
                              size: .small,
                              fontSize: 10,
                              isBold: false,
                              text: item
                                  .sessionInfo
                                  .userLabel
                                  .style
                                  .borderedLabel
                                  .text,
                            ),
                          if (item.sessionInfo.isLive)
                            Image.asset(
                              Assets.livingRect,
                              height: 15,
                              cacheHeight: 15.cacheSize(context),
                              filterQuality: .low,
                            ),
                        ],
                      ),
                    ),
                    if (item.hasTimestamp())
                      Text(
                        DateFormatUtils.dateFormat(
                          (item.timestamp ~/ 1000000).toInt(),
                        ),
                        style: TextStyle(
                          fontSize: 12,
                          color: theme.colorScheme.outline,
                        ),
                      ),
                  ],
                ),
                subtitle: Row(
                  children: [
                    Expanded(
                      child: Text(
                        item.msgSummary.rawMsg,
                        maxLines: 1,
                        overflow: .ellipsis,
                        style: theme.textTheme.labelMedium!.copyWith(
                          color: theme.colorScheme.outline,
                        ),
                      ),
                    ),
                    if (item.isMuted)
                      DesignThemeIcon(
                        role: AppIconRole.notificationsOff,
                        size: 15,
                        color: theme.colorScheme.outline,
                      )
                    else if (item.hasUnread() &&
                        item.unread.style != .UNREAD_STYLE_NONE)
                      Badge(
                        label: item.unread.style == .UNREAD_STYLE_NUMBER
                            ? Text(item.unread.number.toString())
                            : null,
                      ),
                  ],
                ),
              ),
            ),
          ),
          Positioned(
            left: 2,
            top: 0,
            bottom: 0,
            child: Center(
              child: AnimatedOpacity(
                duration: dur,
                curve: curve,
                opacity: selected ? 1.0 : 0.0,
                child: AnimatedContainer(
                  duration: dur,
                  curve: curve,
                  width: selected ? (tokens.isFluent ? 3.2 : 3.5) : 0,
                  height: selected ? 22 : 6,
                  decoration: BoxDecoration(
                    color: cs.primary,
                    borderRadius: const BorderRadius.all(Radius.circular(3)),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
