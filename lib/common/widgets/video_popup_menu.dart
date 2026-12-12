import 'package:PiliPlus/common/widgets/custom_icon.dart';
import 'package:PiliPlus/common/widgets/share/bili_share_sheet.dart';
import 'package:PiliPlus/grpc/bilibili/app/listener/v1.pbenum.dart'
    show PlaylistSource;
import 'package:PiliPlus/http/constants.dart';
import 'package:PiliPlus/http/search.dart';
import 'package:PiliPlus/http/user.dart';
import 'package:PiliPlus/http/video.dart';
import 'package:PiliPlus/models/home/rcmd/result.dart';
import 'package:PiliPlus/models/model_video.dart';
import 'package:PiliPlus/models_new/space/space_archive/item.dart';
import 'package:PiliPlus/pages/audio/view.dart';
import 'package:PiliPlus/pages/dynamics_repost/view.dart';
import 'package:PiliPlus/pages/mine/controller.dart';
import 'package:PiliPlus/pages/search/widgets/search_text.dart';
import 'package:PiliPlus/pages/video/ai_conclusion/view.dart';
import 'package:PiliPlus/pages/video/introduction/ugc/controller.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/app_theme_icons.dart';
import 'package:PiliPlus/utils/design_style.dart';
import 'package:PiliPlus/utils/id_utils.dart';
import 'package:PiliPlus/utils/image_utils.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:PiliPlus/utils/utils.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:material_design_icons_flutter/material_design_icons_flutter.dart';
import 'package:material_ui/material_ui.dart';

class _VideoCustomAction {
  final String title;
  final Widget icon;
  final VoidCallback onTap;
  const _VideoCustomAction(this.title, this.icon, this.onTap);
}

class VideoPopupMenu extends StatelessWidget {
  final double? iconSize;
  final double menuItemHeight;
  final BaseSimpleVideoItemModel videoItem;
  final VoidCallback? onRemove;

  const VideoPopupMenu({
    super.key,
    required this.iconSize,
    required this.videoItem,
    this.onRemove,
    this.menuItemHeight = 45,
  });

  @override
  Widget build(BuildContext context) {
    return DesignPopupMenuButton(
      padding: EdgeInsets.zero,
      icon: DesignThemeIcon(
        role: AppIconRole.more,
        icon: Icons.more_vert_outlined,
        color: Theme.of(context).colorScheme.outline,
        size: iconSize,
      ),
      position: PopupMenuPosition.under,
      itemBuilder: (context) =>
          [
                if (videoItem.bvid?.isNotEmpty == true) ...[
                  _VideoCustomAction(
                    videoItem.bvid!,
                    const Icon(CustomIcons.identifier_circle, size: 16),
                    () => Utils.copyText(videoItem.bvid!),
                  ),
                  _VideoCustomAction(
                    '复制链接',
                    const Icon(Icons.link_rounded, size: 16),
                    () => Utils.copyText(
                      '${HttpString.baseUrl}/video/${videoItem.bvid}',
                    ),
                  ),
                  if (videoItem.cover?.isNotEmpty == true)
                    _VideoCustomAction(
                      '保存封面图',
                      const Icon(MdiIcons.image, size: 16),
                      () => ImageUtils.downloadImg([videoItem.cover!]),
                    ),
                  if (Accounts.main.isLogin)
                    _VideoCustomAction(
                      '稍后再看',
                      const Icon(MdiIcons.clockTimeEightOutline, size: 16),
                      () => UserHttp.toViewLater(bvid: videoItem.bvid),
                    ),
                  _VideoCustomAction(
                    '听音频',
                    const Icon(Icons.headphones_rounded, size: 16),
                    () async {
                      final item = videoItem;
                      final resolvedAid = item is BaseVideoItemModel
                          ? (item.aid ?? IdUtils.bv2av(item.bvid!))
                          : IdUtils.bv2av(item.bvid!);
                      final cid =
                          videoItem.cid ??
                          await SearchHttp.ab2c(
                            aid: resolvedAid,
                            bvid: videoItem.bvid,
                          );
                      AudioPage.toAudioPage(
                        itemType: 1,
                        id: resolvedAid,
                        oid: resolvedAid,
                        subId: cid != null && cid > 0 ? [cid] : null,
                        from: PlaylistSource.UP_ARCHIVE,
                      );
                    },
                  ),
                  _VideoCustomAction(
                    '分享海报 / 好友',
                    const Icon(Icons.share_outlined, size: 16),
                    () {
                      final hostContext = Get.context ?? context;
                      final videoUrl =
                          '${HttpString.baseUrl}/video/${videoItem.bvid}';
                      final item = videoItem;
                      final resolvedAid = item is BaseVideoItemModel
                          ? (item.aid ?? IdUtils.bv2av(item.bvid!))
                          : IdUtils.bv2av(item.bvid!);
                      BiliShareSheet.show(
                        hostContext,
                        payload: BiliSharePayload(
                          type: BiliShareType.video,
                          title: videoItem.title,
                          subtitle: videoItem.owner.name != null
                              ? '@${videoItem.owner.name!}'
                              : '',
                          coverUrl: videoItem.cover ?? '',
                          url: videoUrl,
                          badgeLabel: 'Bilibili 视频',
                          aid: resolvedAid,
                          bvid: videoItem.bvid,
                          onWatchLater: Accounts.main.isLogin
                              ? () => UserHttp.toViewLater(bvid: videoItem.bvid)
                              : null,
                          onRepostDynamic: Accounts.main.isLogin
                              ? () {
                                  showDesignBottomSheet(
                                    context: hostContext,
                                    isScrollControlled: true,
                                    useSafeArea: true,
                                    builder: (_) => RepostPanel(
                                      rid: resolvedAid,
                                      dynType: 8,
                                      pic: videoItem.cover,
                                      title: videoItem.title,
                                      uname: videoItem.owner.name,
                                    ),
                                  );
                                }
                              : null,
                        ),
                      );
                    },
                  ),
                  if (videoItem.cid != null && Pref.enableAi)
                    _VideoCustomAction(
                      'AI总结',
                      const Icon(CustomIcons.ai_circle, size: 16),
                      () async {
                        final res = await UgcIntroController.getAiConclusion(
                          videoItem.bvid!,
                          videoItem.cid!,
                          videoItem.owner.mid,
                        );
                        if (res != null && context.mounted) {
                          showDesignDialog(
                            context: context,
                            builder: (context) {
                              final tokens = AppDesign.of(context);
                              return Dialog(
                                backgroundColor: tokens.isMaterial
                                    ? null
                                    : tokens.cardColor,
                                surfaceTintColor: Colors.transparent,
                                shape: tokens.cardShape(
                                  radius: tokens.isMaterial
                                      ? 24.0
                                      : tokens.cardRadius,
                                ),
                                child: Padding(
                                  padding: const .symmetric(vertical: 14),
                                  child: AiConclusionPanel.buildContent(
                                    context,
                                    Theme.of(context),
                                    res,
                                    tap: false,
                                  ),
                                ),
                              );
                            },
                          );
                        }
                      },
                    ),
                ],
                if (videoItem is! SpaceArchiveItem) ...[
                  _VideoCustomAction(
                    '访问：${videoItem.owner.name}',
                    const Icon(MdiIcons.accountCircleOutline, size: 16),
                    () => Get.toNamed('/member?mid=${videoItem.owner.mid}'),
                  ),
                  _VideoCustomAction(
                    '不感兴趣',
                    const Icon(MdiIcons.thumbDownOutline, size: 16),
                    () {
                      final rcmd = Accounts.get(.recommend);
                      if (rcmd.accessKey == null || rcmd.accessKey == "") {
                        SmartDialog.showToast(
                          rcmd.isLogin ? '请退出账号后重新登录' : '账号未登录',
                        );
                        return;
                      }
                      if (videoItem case final RcmdVideoItemAppModel item) {
                        ThreePoint? tp = item.threePoint;
                        if (tp == null) {
                          SmartDialog.showToast("未能获取threePoint");
                          return;
                        }
                        if (tp.dislikeReasons == null && tp.feedbacks == null) {
                          SmartDialog.showToast(
                            "未能获取dislikeReasons或feedbacks",
                          );
                          return;
                        }
                        Widget actionButton(Reason? r, Reason? f) {
                          return SearchText(
                            text: r?.name ?? f?.name ?? '未知',
                            onTap: (_) async {
                              Get.back();
                              SmartDialog.showLoading(msg: '正在提交');
                              final res = await VideoHttp.feedDislike(
                                reasonId: r?.id,
                                feedbackId: f?.id,
                                id: item.param!,
                                goto: item.goto!,
                              );
                              SmartDialog.dismiss();
                              if (res.isSuccess) {
                                SmartDialog.showToast(
                                  r?.toast ?? f!.toast!,
                                );
                                onRemove?.call();
                              } else {
                                res.toast();
                              }
                            },
                          );
                        }

                        showDesignDialog(
                          context: context,
                          builder: (context) {
                            return DesignAlertDialog(
                              title: const Text('减少相关推荐'),
                              contentPadding: const .fromLTRB(20, 12, 20, 16),
                              content: SingleChildScrollView(
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    if (tp.dislikeReasons != null) ...[
                                      const Text('我不想看'),
                                      const SizedBox(height: 5),
                                      Wrap(
                                        spacing: 8.0,
                                        runSpacing: 8.0,
                                        children: tp.dislikeReasons!
                                            .map((item) => actionButton(item, null))
                                            .toList(),
                                      ),
                                    ],
                                    if (tp.feedbacks != null) ...[
                                      const SizedBox(height: 5),
                                      const Text('反馈'),
                                      const SizedBox(height: 5),
                                      Wrap(
                                        spacing: 8.0,
                                        runSpacing: 8.0,
                                        children: tp.feedbacks!
                                            .map((item) => actionButton(null, item))
                                            .toList(),
                                      ),
                                    ],
                                    const Divider(),
                                    Center(
                                      child: FilledButton.tonal(
                                        onPressed: () async {
                                          SmartDialog.showLoading(
                                            msg: '正在提交',
                                          );
                                          final res =
                                              await VideoHttp.feedDislikeCancel(
                                                id: item.param!,
                                                goto: item.goto!,
                                              );
                                          SmartDialog.dismiss();
                                          SmartDialog.showToast(
                                            res.isSuccess ? "成功" : res.toString(),
                                          );
                                          Get.back();
                                        },
                                        style: FilledButton.styleFrom(
                                          visualDensity: VisualDensity.compact,
                                        ),
                                        child: const Text("撤销"),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            );
                          },
                        );
                      } else {
                        showDesignDialog(
                          context: context,
                          builder: (context) => DesignAlertDialog(
                            contentPadding: const .all(20),
                            content: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Center(child: Text("web端暂不支持精细选择")),
                                const SizedBox(height: 8),
                                Wrap(
                                  spacing: 6.0,
                                  runSpacing: 4.0,
                                  alignment: .center,
                                  children: [
                                    FilledButton.tonal(
                                      onPressed: () async {
                                        Get.back();
                                        SmartDialog.showLoading(msg: '正在提交');
                                        final res = await VideoHttp.dislikeVideo(
                                          bvid: videoItem.bvid!,
                                          type: true,
                                        );
                                        SmartDialog.dismiss();
                                        if (res.isSuccess) {
                                          SmartDialog.showToast('点踩成功');
                                          onRemove?.call();
                                        } else {
                                          res.toast();
                                        }
                                      },
                                      style: FilledButton.styleFrom(
                                        visualDensity: .compact,
                                      ),
                                      child: const Text("点踩"),
                                    ),
                                    FilledButton.tonal(
                                      onPressed: () async {
                                        Get.back();
                                        SmartDialog.showLoading(msg: '正在提交');
                                        final res = await VideoHttp.dislikeVideo(
                                          bvid: videoItem.bvid!,
                                          type: false,
                                        );
                                        SmartDialog.dismiss();
                                        SmartDialog.showToast(
                                          res.isSuccess ? '取消踩' : res.toString(),
                                        );
                                      },
                                      style: FilledButton.styleFrom(
                                        visualDensity: .compact,
                                      ),
                                      child: const Text("撤销"),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        );
                      }
                    },
                  ),
                  _VideoCustomAction(
                    '拉黑：${videoItem.owner.name}',
                    const Icon(MdiIcons.cancel, size: 16),
                    () => showDesignDialog(
                      context: context,
                      builder: (context) {
                        return DesignAlertDialog(
                          titleIconRole: AppIconRole.block,
                          title: const Text('提示'),
                          content: Text(
                            '确定拉黑:${videoItem.owner.name}(${videoItem.owner.mid})?'
                            '\n\n注：被拉黑的Up可以在隐私设置-黑名单管理中解除',
                          ),
                          actions: [
                            TextButton(
                              onPressed: () {
                                Get.back();
                                Pref.setBlackMid(videoItem.owner.mid!);
                                onRemove?.call();
                              },
                              child: const Text('本地屏蔽'),
                            ),
                            TextButton(
                              onPressed: Get.back,
                              child: Text(
                                '取消',
                                style: TextStyle(
                                  color: ColorScheme.of(context).outline,
                                ),
                              ),
                            ),
                            TextButton(
                              onPressed: () async {
                                Get.back();
                                final res = await VideoHttp.relationMod(
                                  mid: videoItem.owner.mid!,
                                  act: 5,
                                  reSrc: 11,
                                );
                                if (res.isSuccess) {
                                  onRemove?.call();
                                } else {
                                  res.toast();
                                }
                              },
                              child: const Text('确认'),
                            ),
                          ],
                        );
                      },
                    ),
                  ),
                ],
                _VideoCustomAction(
                  "${MineController.anonymity.value ? '退出' : '进入'}无痕模式",
                  MineController.anonymity.value
                      ? const Icon(MdiIcons.incognitoOff, size: 16)
                      : const Icon(MdiIcons.incognito, size: 16),
                  MineController.onChangeAnonymity,
                ),
              ]
              .map(
                (e) => PopupMenuItem(
                  height: menuItemHeight,
                  onTap: e.onTap,
                  child: Row(
                    children: [
                      DesignThemeIcon.adapt(e.icon, size: 17),
                      const SizedBox(width: 8),
                      Text(e.title, style: const TextStyle(fontSize: 13)),
                    ],
                  ),
                ),
              )
              .toList(),
    );
  }
}
