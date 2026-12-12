import 'dart:math';

import 'package:PiliPlus/common/assets.dart';
import 'package:PiliPlus/common/widgets/ai_account_badge.dart';
import 'package:PiliPlus/common/widgets/custom_icon.dart';
import 'package:PiliPlus/common/widgets/dialog/report.dart';
import 'package:PiliPlus/common/widgets/pendant_avatar.dart';
import 'package:PiliPlus/common/widgets/share/bili_share_sheet.dart';
import 'package:PiliPlus/common/widgets/translucent_row.dart';
import 'package:PiliPlus/http/constants.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/http/reply.dart';
import 'package:PiliPlus/http/user.dart';
import 'package:PiliPlus/http/video.dart';
import 'package:PiliPlus/models/dynamics/result.dart';
import 'package:PiliPlus/pages/dynamics/controller.dart';
import 'package:PiliPlus/pages/dynamics_repost/view.dart';
import 'package:PiliPlus/pages/save_panel/view.dart';
import 'package:PiliPlus/services/ai_account_flag_service.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/app_theme_icons.dart';
import 'package:PiliPlus/utils/bili_utils.dart';
import 'package:PiliPlus/utils/color_utils.dart';
import 'package:PiliPlus/utils/date_utils.dart';
import 'package:PiliPlus/utils/design_style.dart';
import 'package:PiliPlus/utils/extension/num_ext.dart';
import 'package:PiliPlus/utils/extension/theme_ext.dart';
import 'package:PiliPlus/utils/feed_back.dart';
import 'package:PiliPlus/utils/image_utils.dart';
import 'package:PiliPlus/utils/page_utils.dart';
import 'package:PiliPlus/utils/request_utils.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:cached_network_image_ce/cached_network_image.dart';
import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

class AuthorPanel extends StatelessWidget {
  final DynamicItemModel item;
  final bool isSave;
  final bool isDetail;
  final ValueChanged<Object>? onRemove;
  final void Function(bool isTop, Object dynId)? onSetTop;
  final VoidCallback? onBlock;
  final Future<LoadingState> Function(bool isPrivate, Object dynId)?
  onSetPubSetting;
  final VoidCallback? onEdit;
  final ValueChanged<int>? onSetReplySubject;

  const AuthorPanel({
    super.key,
    required this.item,
    this.isDetail = false,
    this.onRemove,
    this.isSave = false,
    this.onSetTop,
    this.onBlock,
    this.onSetPubSetting,
    this.onEdit,
    this.onSetReplySubject,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final moduleAuthor = item.modules.moduleAuthor!;
    final pubTime = moduleAuthor.pubTs != null
        ? isSave
              ? DateFormatUtils.format(
                  moduleAuthor.pubTs,
                  format: DateFormatUtils.longFormatDs,
                )
              : DateFormatUtils.dateFormat(moduleAuthor.pubTs)
        : moduleAuthor.pubTime;
    Widget? pubTs;
    if (pubTime != null) {
      pubTs = Text(
        '$pubTime${moduleAuthor.pubAction != null ? ' ${moduleAuthor.pubAction}' : ''}',
        style: TextStyle(
          color: theme.colorScheme.outline,
          fontSize: theme.textTheme.labelSmall!.fontSize,
        ),
      );
      if (moduleAuthor.badgeText case final badgeText?) {
        pubTs = Row(
          mainAxisSize: .min,
          spacing: 5,
          children: [
            pubTs,
            Text(
              badgeText,
              style: TextStyle(
                color: theme.colorScheme.secondary,
                fontSize: theme.textTheme.labelSmall!.fontSize,
              ),
            ),
          ],
        );
      }
    }
    final children = [
      PendantAvatar(
        size: 40,
        moduleAuthor.face,
        pendantImage: moduleAuthor.pendant?.image,
      ),
      Flexible(
        child: Column(
          crossAxisAlignment: .start,
          children: [
            Row(
              mainAxisSize: .min,
              spacing: 6,
              children: [
                Flexible(
                  child: Text(
                    moduleAuthor.name!,
                    maxLines: 1,
                    overflow: .ellipsis,
                    style: TextStyle(
                      color:
                          moduleAuthor.vip != null &&
                              moduleAuthor.vip!.status > 0 &&
                              moduleAuthor.vip!.type == 2
                          ? theme.colorScheme.vipColor
                          : theme.colorScheme.onSurface,
                      fontSize: theme.textTheme.titleSmall!.fontSize,
                    ),
                  ),
                ),
                if (AiAccountFlagService.instance.isEnabled &&
                    moduleAuthor.mid != null &&
                    moduleAuthor.mid! > 0) ...[
                  Builder(
                    builder: (_) {
                      final flagSvc = AiAccountFlagService.instance;
                      final authorMid = moduleAuthor.mid!;
                      flagSvc.recordProfileSnippet(
                        mid: authorMid,
                        name: moduleAuthor.name,
                      );
                      return ValueListenableBuilder<AiAccountFlagInfo?>(
                        valueListenable: flagSvc.listenableFor(authorMid),
                        builder: (_, info, _) {
                          if (info == null || !info.isAnyAiFlag) {
                            return const SizedBox.shrink();
                          }
                          return AiAccountBadge(compact: true, flag: info);
                        },
                      );
                    },
                  ),
                ],
              ],
            ),
            ?pubTs,
          ],
        ),
      ),
    ];
    Widget header;
    if (moduleAuthor.type == 'AUTHOR_TYPE_NORMAL') {
      header = GestureDetector(
        onTap: () => {
          feedBack(),
          Get.toNamed('/member?mid=${moduleAuthor.mid}'),
        },
        child: TranslucentRow(
          spacing: 10,
          extraWidth: 50,
          children: children,
        ),
      );
    } else {
      header = Row(spacing: 10, children: children);
    }
    Widget? moreBtn = isSave
        ? null
        : SizedBox(
            width: 32,
            height: 32,
            child: IconButton(
              tooltip: '更多',
              style: const ButtonStyle(
                padding: WidgetStatePropertyAll(EdgeInsets.zero),
              ),
              onPressed: () => morePanel(context),
              icon: DesignThemeIcon.adapt(
                const Icon(Icons.more_vert_outlined, size: 18),
              ),
            ),
          );
    final moduleTagText = !isDetail ? item.modules.moduleTag?.text : null;
    if (moduleTagText != null) {
      header = Row(
        children: [
          Expanded(child: header),
          Container(
            padding: const .symmetric(horizontal: 4, vertical: 2),
            decoration: BoxDecoration(
              borderRadius: const .all(.circular(4)),
              border: .all(width: 1.25, color: theme.colorScheme.primary),
            ),
            child: Text(
              moduleTagText,
              style: TextStyle(
                height: 1,
                fontSize: 12,
                color: theme.colorScheme.primary,
              ),
              strutStyle: const StrutStyle(height: 1, leading: 0, fontSize: 12),
            ),
          ),
          ?moreBtn,
        ],
      );
    } else if (moduleAuthor.decorate != null) {
      const height = 32.0;
      header = Stack(
        clipBehavior: .none,
        children: [
          Positioned(
            top: 0,
            right: 0,
            bottom: 0,
            child: Center(
              child: CachedNetworkImage(
                height: height,
                memCacheHeight: height.cacheSize(context),
                imageUrl: ImageUtils.safeThumbnailUrl(
                  moduleAuthor.decorate!.cardUrl,
                ),
                placeholder: (_, _) => const SizedBox.shrink(),
              ),
            ),
          ),
          if (moduleAuthor.decorate!.fan?.numStr?.isNotEmpty == true)
            Positioned(
              top: 0,
              bottom: 0,
              right: height,
              child: Center(
                child: Text(
                  moduleAuthor.decorate!.fan!.numStr!.toString(),
                  style: TextStyle(
                    height: 1,
                    fontSize: 11,
                    fontFamily: Assets.digitalNum,
                    color: ColourUtils.parseColor(
                      moduleAuthor.decorate!.fan!.color!,
                    ),
                  ),
                ),
              ),
            ),
          Padding(
            padding: const .only(right: 80),
            child: header,
          ),
        ],
      );
      if (moreBtn != null) {
        header = Row(
          children: [
            Expanded(child: header),
            moreBtn,
          ],
        );
      }
    } else if (moreBtn != null) {
      header = Row(
        children: [
          Expanded(child: header),
          moreBtn,
        ],
      );
    }
    return header;
  }

  void morePanel(BuildContext context) {
    String? bvid;
    try {
      String? getBvid(String? type, DynamicMajorModel? major) => switch (type) {
        'DYNAMIC_TYPE_AV' => major?.archive?.bvid,
        'DYNAMIC_TYPE_UGC_SEASON' => major?.ugcSeason?.bvid,
        _ => null,
      };
      bvid = getBvid(item.type, item.modules.moduleDynamic?.major);
      if (bvid == null && item.orig != null) {
        bvid = getBvid(
          item.orig!.type,
          item.orig!.modules.moduleDynamic?.major,
        );
      }
    } catch (_) {}
    final commentType = item.basic!.commentType;

    showDesignBottomSheet(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (context1) {
        final theme = Theme.of(context);
        final moduleAuthor = item.modules.moduleAuthor!;
        return ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: min(640, MediaQuery.shortestSideOf(context)),
          ),
          child: Padding(
            padding: EdgeInsets.only(
              bottom: MediaQuery.viewPaddingOf(context1).bottom,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (bvid != null)
                  ListTile(
                    onTap: () {
                      Get.back();
                      UserHttp.toViewLater(bvid: bvid);
                    },
                    minLeadingWidth: 0,
                    leading: DesignThemeIcon.adapt(
                      const Icon(Icons.watch_later_outlined, size: 19),
                    ),
                    title: Text(
                      '稍后再看',
                      style: theme.textTheme.titleSmall,
                    ),
                  ),
                ListTile(
                  onTap: () {
                    Get.back();
                    SavePanel.toSavePanel(item: item);
                  },
                  minLeadingWidth: 0,
                  leading: DesignThemeIcon.adapt(
                    const Icon(Icons.save_alt, size: 19),
                  ),
                  title: Text('保存动态', style: theme.textTheme.titleSmall!),
                ),
                ListTile(
                  title: Text(
                    '分享动态',
                    style: theme.textTheme.titleSmall,
                  ),
                  leading: DesignThemeIcon.adapt(
                    const Icon(Icons.share_outlined, size: 19),
                  ),
                onTap: () {
                  final hostContext = Get.context ?? context;
                  Get.back();
                  final dynModule = item.modules.moduleDynamic;
                  final dynTitle = dynModule?.desc?.text ??
                      dynModule?.major?.opus?.title ??
                      dynModule?.major?.opus?.summary?.text ??
                      '${moduleAuthor.name} 的动态';
                  final dynCover =
                      dynModule?.major?.opus?.pics?.firstOrNull?.url ??
                          moduleAuthor.face ??
                          '';
                  Map<String, dynamic>? pm;
                  if (BiliUtils.isDynOrArticle(commentType) &&
                      dynModule?.major?.blocked == null) {
                    final isDyn = commentType == 17;
                    pm = <String, dynamic>{
                      'id': isDyn ? item.idStr : (item.basic?.ridStr ?? item.idStr),
                      'title': dynTitle,
                      'headline': '',
                      'source': switch (commentType) {
                        11 => 2,
                        12 => 6,
                        _ => 11,
                      },
                      if (dynCover.isNotEmpty) 'thumb': dynCover,
                      'author': moduleAuthor.name ?? '',
                      'author_id': moduleAuthor.mid.toString(),
                    };
                  }
                  final replyOid = item.basic?.commentIdStr != null
                      ? int.tryParse(item.basic!.commentIdStr!)
                      : null;
                  final replyType = item.basic?.commentType;
                  final replyInfo = (replyOid != null && replyType != null)
                      ? (oid: replyOid, replyType: replyType)
                      : null;
                  BiliShareSheet.show(
                    hostContext,
                    payload: BiliSharePayload(
                      type: BiliShareType.dynamicPost,
                      title: dynTitle,
                      subtitle: '@${moduleAuthor.name ?? 'UP主'}',
                      coverUrl: dynCover,
                      url: '${HttpString.opusBaseUrl}/${item.idStr}',
                      badgeLabel: 'Bilibili 动态',
                      oid: item.idStr,
                      shareOrigin: 'dynamic',
                      pmContent: pm,
                      onRepostDynamic: Accounts.main.isLogin
                          ? () {
                              showDesignBottomSheet(
                                context: hostContext,
                                isScrollControlled: true,
                                useSafeArea: true,
                                wrapInDesignSheet: false,
                                builder: (_) => RepostPanel(
                                  item: item,
                                  replyInfo: replyInfo,
                                  mentionItem: moduleAuthor.mentionItem,
                                ),
                              );
                            }
                          : null,
                    ),
                  );
                },
                minLeadingWidth: 0,
              ),
              if (BiliUtils.isDynOrArticle(commentType) &&
                  item.modules.moduleDynamic?.major?.blocked == null)
                ListTile(
                  title: Text('分享至消息', style: theme.textTheme.titleSmall),
                  leading: DesignThemeIcon.adapt(
                    const Icon(Icons.forward_to_inbox, size: 19),
                  ),
                  onTap: () {
                    final hostContext = Get.context ?? context;
                    Get.back();
                    try {
                      final isDyn = commentType == 17;
                      final id = isDyn
                          ? item.idStr
                          : (item.basic?.ridStr ?? item.idStr);
                      final source = switch (commentType) {
                        11 => 2,
                        12 => 6,
                        17 => 11,
                        _ => throw UnsupportedError(commentType.toString()),
                      };
                      final moduleDynamic = item.modules.moduleDynamic;
                      final title =
                          moduleDynamic?.desc?.text ??
                          moduleDynamic?.major?.opus?.summary?.text ??
                          moduleDynamic?.major?.opus?.title ??
                          '${moduleAuthor.name ?? ''} 的动态';
                      final thumb = isDyn
                          ? moduleAuthor.face
                          : (moduleDynamic?.major?.opus?.pics?.firstOrNull?.url ??
                                moduleAuthor.face);
                      PageUtils.pmShare(
                        hostContext,
                        content: {
                          "id": id,
                          "title": title,
                          "headline": "",
                          "source": source,
                          if (thumb?.isNotEmpty == true) "thumb": thumb,
                          "author": moduleAuthor.name,
                          "author_id": moduleAuthor.mid.toString(),
                        },
                      );
                    } catch (e) {
                      SmartDialog.showToast(e.toString());
                    }
                  },
                  minLeadingWidth: 0,
                ),
              if (moduleAuthor.mid != null &&
                  Get.isRegistered<DynamicsController>())
                ListTile(
                  title: Text(
                    '仅在动态流看：${moduleAuthor.name ?? '该 UP'}',
                    style: theme.textTheme.titleSmall,
                  ),
                  leading: DesignThemeIcon.adapt(
                    const Icon(Icons.filter_alt_outlined, size: 19),
                  ),
                  onTap: () {
                    Get.back();
                    Get.find<DynamicsController>().filterOnlyUpInFeed(
                      moduleAuthor.mid!,
                      moduleAuthor.name,
                    );
                  },
                  minLeadingWidth: 0,
                ),
              ListTile(
                title: Text(
                  '临时屏蔽：${moduleAuthor.name}',
                  style: theme.textTheme.titleSmall,
                ),
                leading: DesignThemeIcon.adapt(
                  const Icon(Icons.visibility_off_outlined, size: 19),
                ),
                onTap: () {
                  Get.back();
                  onBlock?.call();
                  try {
                    Get.find<DynamicsController>().tempBannedList.add(
                      moduleAuthor.mid!,
                    );
                    SmartDialog.showToast(
                      '已临时屏蔽${moduleAuthor.name}(${moduleAuthor.mid!})，重启恢复',
                    );
                  } catch (_) {}
                },
                minLeadingWidth: 0,
              ),
              if (kDebugMode || moduleAuthor.mid == Accounts.main.mid) ...[
                ListTile(
                  onTap: () {
                    Get.back();
                    RequestUtils.checkCreatedDyn(
                      id: item.idStr,
                      isManual: true,
                    );
                  },
                  minLeadingWidth: 0,
                  leading: DesignThemeIcon.adapt(
                    const Icon(CustomIcons.shield_published, size: 19),
                  ),
                  title: Text('检查动态', style: theme.textTheme.titleSmall!),
                ),
                if (onSetTop != null)
                  ListTile(
                    onTap: () {
                      Get.back();
                      onSetTop!(moduleAuthor.isTop ?? false, item.idStr);
                    },
                    minLeadingWidth: 0,
                    leading: DesignThemeIcon.adapt(
                      const Icon(Icons.vertical_align_top, size: 19),
                    ),
                    title: Text(
                      '${moduleAuthor.isTop == true ? '取消' : ''}置顶',
                      style: theme.textTheme.titleSmall!,
                    ),
                  ),
                if (onSetReplySubject != null)
                  ListTile(
                    onTap: () async {
                      Get.back();
                      final res = await ReplyHttp.replyInteraction(
                        oid: item.basic!.commentIdStr!,
                        type: commentType!,
                      );
                      if (res case Success(:final response)) {
                        if (context.mounted) {
                          showDesignDialog(
                            context: context,
                            builder: (context) {
                              final selection = response.upReplySelection;
                              final enableSelection = selection.status == 1;

                              final reply = response.upReply;
                              final enableReply = reply.status == 1;

                              return DesignAlertDialog(
                                titleIconRole: AppIconRole.tune,
                                title: const Text('互动设置'),
                                contentPadding: const .symmetric(vertical: 12),
                                content: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    ListTile(
                                      dense: true,
                                      enabled: selection.canModify,
                                      title: Text(
                                        '${enableSelection ? '停止' : '开启'}评论精选',
                                        style: const TextStyle(fontSize: 14),
                                      ),
                                      onTap: () {
                                        Get.back();
                                        onSetReplySubject!(
                                          enableSelection ? 2 : 1,
                                        );
                                      },
                                    ),
                                    ListTile(
                                      dense: true,
                                      enabled: reply.canModify,
                                      title: Text(
                                        '${enableReply ? '关闭' : '恢复'}评论',
                                        style: const TextStyle(fontSize: 14),
                                      ),
                                      onTap: () {
                                        Get.back();
                                        onSetReplySubject!(enableReply ? 3 : 4);
                                      },
                                    ),
                                  ],
                                ),
                              );
                            },
                          );
                        }
                      } else {
                        res.toast();
                      }
                    },
                    minLeadingWidth: 0,
                    leading: DesignThemeIcon.adapt(
                      const Icon(
                        Icons.mark_unread_chat_alt_outlined,
                        size: 19,
                      ),
                    ),
                    title: Text(
                      '互动设置',
                      style: theme.textTheme.titleSmall!,
                    ),
                  ),
                if (onSetPubSetting != null)
                  ListTile(
                    onTap: () {
                      Get.back();

                      final isPrivate = moduleAuthor.badgeText != null;
                      Future<void> onTap() async {
                        Get.back();
                        if ((await onSetPubSetting!(
                          isPrivate,
                          item.idStr,
                        )).isSuccess) {
                          if (context.mounted) {
                            (context as Element).markNeedsBuild();
                          }
                        }
                      }

                      showDesignDialog(
                        context: context,
                        builder: (context) => DesignAlertDialog(
                          title: const Text('可见范围'),
                          contentPadding: const .symmetric(vertical: 12),
                          content: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              ListTile(
                                dense: true,
                                enabled: isPrivate,
                                title: const Text(
                                  '所有用户可见',
                                  style: TextStyle(fontSize: 14),
                                ),
                                onTap: onTap,
                              ),
                              ListTile(
                                dense: true,
                                enabled: !isPrivate,
                                title: const Text(
                                  '仅自己可见',
                                  style: TextStyle(fontSize: 14),
                                ),
                                onTap: onTap,
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                    minLeadingWidth: 0,
                    leading: DesignThemeIcon.adapt(
                      const Icon(Icons.visibility, size: 19),
                    ),
                    title: Text('可见范围', style: theme.textTheme.titleSmall!),
                  ),
                if (onEdit != null)
                  ListTile(
                    onTap: () {
                      Get.back();
                      onEdit!();
                    },
                    minLeadingWidth: 0,
                    leading: DesignThemeIcon.adapt(
                      const Icon(Icons.edit_note, size: 19),
                    ),
                    title: Text('编辑动态', style: theme.textTheme.titleSmall!),
                  ),
                if (onRemove != null)
                  ListTile(
                    onTap: () {
                      Get.back();
                      showDesignDialog(
                        context: context,
                        builder: (context) => DesignAlertDialog(
                          titleIconRole: AppIconRole.delete,
                          title: const Text('确定删除该动态?'),
                          actions: [
                            TextButton(
                              onPressed: Get.back,
                              child: Text(
                                '取消',
                                style: TextStyle(
                                  color: theme.colorScheme.outline,
                                ),
                              ),
                            ),
                            TextButton(
                              onPressed: () {
                                Get.back();
                                onRemove!(item.idStr);
                              },
                              child: const Text('确定'),
                            ),
                          ],
                        ),
                      );
                    },
                    minLeadingWidth: 0,
                    leading: DesignThemeIcon(
                      role: AppIconRole.delete,
                      color: theme.colorScheme.error,
                      size: 19,
                    ),
                    title: Text(
                      '删除',
                      style: theme.textTheme.titleSmall!.copyWith(
                        color: theme.colorScheme.error,
                      ),
                    ),
                  ),
              ],
              if (!Accounts.main.isLogin)
                ListTile(
                  title: Text(
                    '屏蔽',
                    style: TextStyle(
                      fontSize: 14,
                      color: theme.colorScheme.error,
                    ),
                  ),
                  leading: DesignThemeIcon.adapt(
                    Icon(
                      Icons.error_outline_outlined,
                      size: 19,
                      color: theme.colorScheme.error,
                    ),
                  ),
                  onTap: () {
                    Get.back();
                    Pref.setBlackMid(moduleAuthor.mid!);
                    SmartDialog.showToast('屏蔽成功');
                  },
                  minLeadingWidth: 0,
                )
              else
                ListTile(
                  title: Text(
                    '举报',
                    style: theme.textTheme.titleSmall!.copyWith(
                      color: theme.colorScheme.error,
                    ),
                  ),
                  leading: DesignThemeIcon.adapt(
                    Icon(
                      Icons.error_outline_outlined,
                      size: 19,
                      color: theme.colorScheme.error,
                    ),
                  ),
                  onTap: () {
                    Get.back();
                    autoWrapReportDialog(
                      context,
                      mid: () => moduleAuthor.mid!,
                      ReportOptions.dynamicReport,
                      (reasonType, reasonDesc, banUid) {
                        if (banUid) {
                          VideoHttp.relationMod(
                            mid: moduleAuthor.mid!,
                            act: 5,
                            reSrc: 11,
                          );
                        }
                        return UserHttp.dynamicReport(
                          mid: moduleAuthor.mid!,
                          dynId: item.idStr,
                          reasonType: reasonType,
                          reasonDesc: reasonType == 0 ? reasonDesc : null,
                        );
                      },
                    );
                  },
                  minLeadingWidth: 0,
                ),
              const Divider(thickness: 0.1, height: 1),
              ListTile(
                onTap: Get.back,
                minLeadingWidth: 0,
                dense: true,
                title: Text(
                  '取消',
                  style: TextStyle(color: theme.colorScheme.outline),
                  textAlign: TextAlign.center,
                ),
              ),
            ],
            ),
          ),
        );
      },
    );
  }
}
