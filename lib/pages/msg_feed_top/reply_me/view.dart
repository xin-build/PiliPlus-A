import 'package:PiliPlus/common/skeleton/msg_feed_top.dart';
import 'package:PiliPlus/common/sliver_single_child_delegate.dart';
import 'package:PiliPlus/common/widgets/dialog/dialog.dart';
import 'package:PiliPlus/common/widgets/flutter/list_tile.dart';
import 'package:PiliPlus/common/widgets/flutter/refresh_indicator.dart';
import 'package:PiliPlus/common/widgets/image/network_img_layer.dart';
import 'package:PiliPlus/common/widgets/loading_widget/http_error.dart';
import 'package:PiliPlus/common/widgets/multitask/mini_window_route_scope.dart';
import 'package:PiliPlus/common/widgets/scaffold/simple_scaffold.dart';
import 'package:PiliPlus/grpc/bilibili/app/im/v1.pbenum.dart'
    show IMSettingType;
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/models/common/image_type.dart';
import 'package:PiliPlus/models_new/msg/msg_reply/item.dart';
import 'package:PiliPlus/pages/msg_feed_top/reply_me/controller.dart';
import 'package:PiliPlus/pages/msg_feed_top/widgets/embedded_msg_pane_header.dart';
import 'package:PiliPlus/pages/msg_feed_top/widgets/quick_reply_sheet.dart';
import 'package:PiliPlus/pages/whisper_settings/view.dart';
import 'package:PiliPlus/utils/app_scheme.dart';
import 'package:PiliPlus/utils/app_theme_icons.dart';
import 'package:PiliPlus/utils/date_utils.dart';
import 'package:PiliPlus/utils/platform_utils.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart' hide ListTile;

class ReplyMePage extends StatefulWidget {
  const ReplyMePage({super.key, this.embedded = false});

  final bool embedded;

  @override
  State<ReplyMePage> createState() => _ReplyMePageState();
}

class _ReplyMePageState extends State<ReplyMePage> {
  late final ReplyMeController _replyMeController;

  @override
  void initState() {
    super.initState();
    _replyMeController = RouteScope.putScoped(context, ReplyMeController.new);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final actions = <Widget>[
      IconButton(
        tooltip: '消息设置',
        onPressed: () => Get.to(
          const WhisperSettingsPage(
            imSettingType: IMSettingType.SETTING_TYPE_OLD_REPLY_ME,
          ),
        ),
        icon: DesignThemeIcon(
          role: AppIconRole.settings,
          size: 20,
          color: theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.8),
        ),
      ),
    ];
    final body = refreshIndicator(
      onRefresh: _replyMeController.onRefresh,
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverPadding(
            padding: EdgeInsets.only(
              bottom: widget.embedded
                  ? 24
                  : MediaQuery.viewPaddingOf(context).bottom + 100,
            ),
            sliver: Obx(
              () => _buildBody(theme, _replyMeController.loadingState.value),
            ),
          ),
        ],
      ),
    );
    if (widget.embedded) {
      return EmbeddedMsgPaneShell(
        title: const Text('回复我的'),
        actions: actions,
        maxBodyWidth: 880,
        child: body,
      );
    }
    return SimpleScaffold(
      appBar: AppBar(
        title: const Text('回复我的'),
        actions: [...actions, const SizedBox(width: 10)],
      ),
      body: constrainWideMsgBody(context, body),
    );
  }

  Widget _buildBody(
    ThemeData theme,
    LoadingState<List<MsgReplyItem>?> loadingState,
  ) {
    switch (loadingState) {
      case Loading():
        return const SliverPrototypeExtentList(
          prototypeItem: MsgFeedTopSkeleton(),
          delegate: SliverSingleChildDelegate(
            count: 12,
            child: MsgFeedTopSkeleton(),
          ),
        );
      case Success(:final response):
        if (response != null && response.isNotEmpty) {
          final divider = Divider(
            indent: 72,
            endIndent: 20,
            height: 6,
            color: Colors.grey.withValues(alpha: 0.1),
          );
          return SliverList.separated(
            itemCount: response.length,
            itemBuilder: (context, int index) {
              if (index == response.length - 1) {
                _replyMeController.onLoadMore();
              }

              MsgReplyItem item = response[index];

              void onLongPress() => showConfirmDialog(
                context: context,
                title: const Text('确定删除该通知?'),
                onConfirm: () => _replyMeController.onRemove(item.id, index),
              );

              return ListTile(
                safeArea: true,
                onTap: () {
                  String? nativeUri = item.item?.nativeUri;
                  if (nativeUri == null ||
                      nativeUri.isEmpty ||
                      nativeUri.startsWith('?')) {
                    return;
                  }
                  PiliScheme.routePushFromUrl(
                    nativeUri,
                    businessId: item.item?.businessId,
                    oid: item.item?.subjectId,
                  );
                },
                onLongPress: onLongPress,
                onSecondaryTap: PlatformUtils.isMobile ? null : onLongPress,
                leading: GestureDetector(
                  onTap: () => Get.toNamed('/member?mid=${item.user?.mid}'),
                  child: NetworkImgLayer(
                    width: 45,
                    height: 45,
                    type: ImageType.avatar,
                    src: item.user?.avatar,
                  ),
                ),
                title: Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: "${item.user?.nickname}",
                        style: theme.textTheme.titleSmall!.copyWith(
                          color: theme.colorScheme.primary,
                        ),
                      ),
                      if (item.isMulti == 1)
                        TextSpan(
                          text: " 等人",
                          style: theme.textTheme.titleSmall!.copyWith(
                            fontSize: 12,
                          ),
                        ),
                      TextSpan(
                        text: " 对我的${item.item?.business}发布了${item.counts}条评论",
                        style: theme.textTheme.titleSmall!.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                subtitle: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const SizedBox(height: 4),
                    Text(
                      item.item?.sourceContent ?? "",
                      style: theme.textTheme.bodyMedium,
                    ),
                    const SizedBox(height: 4),
                    if (item.item?.targetReplyContent != null &&
                        item.item?.targetReplyContent != "")
                      Text(
                        "| ${item.item?.targetReplyContent}",
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelMedium!.copyWith(
                          color: theme.colorScheme.outline,
                          height: 1.5,
                        ),
                      ),
                    if (item.item?.rootReplyContent != null &&
                        item.item?.rootReplyContent != "")
                      Text(
                        " | ${item.item?.rootReplyContent}",
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelMedium!.copyWith(
                          color: theme.colorScheme.outline,
                          height: 1.5,
                        ),
                      ),
                    Row(
                      children: [
                        Text(
                          DateFormatUtils.dateFormat(item.replyTime),
                          style: theme.textTheme.bodyMedium!.copyWith(
                            fontSize: 13,
                            color: theme.colorScheme.outline,
                          ),
                        ),
                        const Spacer(),
                        if ((item.item?.subjectId ?? 0) > 0 &&
                            (item.item?.sourceId ?? 0) > 0) ...[
                          TextButton.icon(
                            style: TextButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                              padding: const EdgeInsets.symmetric(horizontal: 8),
                            ),
                            onPressed: () => quickLikeReplyFromNotice(
                              oid: item.item!.subjectId!,
                              rpid: item.item!.sourceId!,
                              type: item.item!.businessId ?? 1,
                            ),
                            icon: const Icon(Icons.thumb_up_outlined, size: 15),
                            label: const Text('赞', style: TextStyle(fontSize: 12)),
                          ),
                          TextButton.icon(
                            style: TextButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                              padding: const EdgeInsets.symmetric(horizontal: 8),
                            ),
                            onPressed: () => NotificationQuickReplySheet.show(
                              context,
                              oid: item.item!.subjectId!,
                              replyType: item.item!.businessId ?? 1,
                              root: (item.item!.rootId ?? 0) > 0
                                  ? item.item!.rootId!
                                  : item.item!.sourceId!,
                              parent: item.item!.sourceId!,
                              targetUserName: item.user?.nickname ?? '',
                              previewText: item.item?.sourceContent,
                            ),
                            icon: const Icon(Icons.reply_rounded, size: 15),
                            label: const Text('快捷回复', style: TextStyle(fontSize: 12)),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              );
            },
            separatorBuilder: (context, index) => divider,
          );
        }
        return HttpError(onReload: _replyMeController.onReload);
      case Error(:final errMsg):
        return HttpError(
          errMsg: errMsg,
          onReload: _replyMeController.onReload,
        );
    }
  }
}
