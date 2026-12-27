import 'package:PiliPlus/common/widgets/dialog/dialog.dart';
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
import 'package:PiliPlus/router/app_page.dart';
import 'package:PiliPlus/utils/app_scheme.dart';
import 'package:PiliPlus/utils/app_theme_icons.dart';
import 'package:PiliPlus/utils/date_utils.dart';
import 'package:PiliPlus/utils/design_style.dart';
import 'package:PiliPlus/utils/platform_utils.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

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
    final cs = theme.colorScheme;
    final actions = <Widget>[
      DesignIconTile(
        tooltip: '刷新',
        onTap: _replyMeController.onRefresh,
        icon: DesignThemeIcon(
          role: AppIconRole.refresh,
          size: 19,
          color: cs.onSurfaceVariant,
        ),
      ),
      DesignIconTile(
        tooltip: '消息设置',
        onTap: () => pushPage(
          const WhisperSettingsPage(
            imSettingType: IMSettingType.SETTING_TYPE_OLD_REPLY_ME,
          ),
        ),
        icon: DesignThemeIcon(
          role: AppIconRole.settings,
          size: 19,
          color: cs.onSurfaceVariant,
        ),
      ),
    ];
    final body = refreshIndicator(
      onRefresh: _replyMeController.onRefresh,
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverLayoutBuilder(
            builder: (context, constraints) {
              final pad = msgFeedHorizontalPadding(
                constraints.crossAxisExtent,
                top: 14,
                bottom: widget.embedded
                    ? 28
                    : MediaQuery.viewPaddingOf(context).bottom + 100,
              );
              return SliverPadding(
                padding: pad,
                sliver: Obx(
                  () => _buildBody(
                    theme,
                    cs,
                    _replyMeController.loadingState.value,
                  ),
                ),
              );
            },
          ),
        ],
      ),
    );
    if (widget.embedded) {
      return Obx(() {
        final state = _replyMeController.loadingState.value;
        final count = state is Success<List<MsgReplyItem>?>
            ? (state.response?.length ?? 0)
            : null;
        final hint = PlatformUtils.isMobile ? '长按可删除' : '右键或长按可删除';
        return EmbeddedMsgPaneShell(
          title: const Text('回复我的'),
          subtitle: count == null ? '加载回复记录中...' : '已加载 $count 条 · $hint',
          leadingIcon: const DesignThemeIcon(role: AppIconRole.reply),
          actions: actions,
          child: body,
        );
      });
    }
    return SimpleScaffold(
      appBar: AppBar(
        title: const Text('回复我的'),
        actions: [...actions, const SizedBox(width: 8)],
      ),
      body: body,
    );
  }

  Widget _buildBody(
    ThemeData theme,
    ColorScheme cs,
    LoadingState<List<MsgReplyItem>?> loadingState,
  ) {
    switch (loadingState) {
      case Loading():
        return SliverList.separated(
          itemCount: 8,
          itemBuilder: (_, _) => const MsgFeedCardSkeleton(lines: 3),
          separatorBuilder: (_, _) => const SizedBox(height: 10),
        );
      case Success(:final response):
        if (response != null && response.isNotEmpty) {
          return SliverList.separated(
            itemCount: response.length,
            itemBuilder: (context, int index) {
              if (index == response.length - 1) {
                _replyMeController.onLoadMore();
              }

              final item = response[index];
              final canAct =
                  (item.item?.subjectId ?? 0) > 0 &&
                  (item.item?.sourceId ?? 0) > 0;
              final business = item.item?.business?.trim() ?? '内容';
              final counts = item.counts ?? 1;
              final quoteLines = <String>[
                if (item.item?.targetReplyContent?.isNotEmpty == true)
                  item.item!.targetReplyContent!,
                if (item.item?.rootReplyContent?.isNotEmpty == true &&
                    item.item?.rootReplyContent !=
                        item.item?.targetReplyContent)
                  item.item!.rootReplyContent!,
              ];

              void onLongPress() => showConfirmDialog(
                context: context,
                title: const Text('确定删除该通知?'),
                onConfirm: () => _replyMeController.onRemove(item.id, index),
              );

              return MsgFeedCard(
                onTap: () {
                  final nativeUri = item.item?.nativeUri;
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
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    GestureDetector(
                      onTap: () => Get.toNamed('/member?mid=${item.user?.mid}'),
                      child: NetworkImgLayer(
                        width: 42,
                        height: 42,
                        type: ImageType.avatar,
                        src: item.user?.avatar,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.center,
                            children: [
                              Flexible(
                                child: Text.rich(
                                  TextSpan(
                                    children: [
                                      TextSpan(
                                        text: item.user?.nickname ?? '未知用户',
                                        style: theme.textTheme.titleSmall
                                            ?.copyWith(
                                              color: cs.primary,
                                              fontWeight: FontWeight.w600,
                                            ),
                                      ),
                                      if (item.isMulti == 1)
                                        TextSpan(
                                          text: ' 等人',
                                          style: theme.textTheme.bodySmall
                                              ?.copyWith(
                                                color: cs.onSurfaceVariant,
                                              ),
                                        ),
                                    ],
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              const SizedBox(width: 8),
                              MsgFeedTagPill(
                                highlighted: counts > 1,
                                label: counts > 1
                                    ? '回复了$business · $counts条'
                                    : '回复了$business',
                              ),
                              const Spacer(),
                              const SizedBox(width: 8),
                              Text(
                                DateFormatUtils.dateFormat(item.replyTime),
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: cs.onSurfaceVariant.withValues(
                                    alpha: 0.78,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          if (item.item?.sourceContent?.isNotEmpty == true) ...[
                            const SizedBox(height: 10),
                            Text(
                              item.item!.sourceContent!,
                              style: theme.textTheme.bodyMedium?.copyWith(
                                color: cs.onSurface.withValues(alpha: 0.92),
                                height: 1.48,
                              ),
                            ),
                          ],
                          if (quoteLines.isNotEmpty) ...[
                            const SizedBox(height: 8),
                            MsgFeedQuoteBox(lines: quoteLines, accent: true),
                          ],
                          if (canAct) ...[
                            const SizedBox(height: 10),
                            Row(
                              children: [
                                Text(
                                  '点击卡片定位评论上下文',
                                  style: theme.textTheme.labelSmall?.copyWith(
                                    color: cs.outline.withValues(alpha: 0.78),
                                  ),
                                ),
                                const Spacer(),
                                MsgFeedActionButton(
                                  label: '赞',
                                  iconRole: AppIconRole.thumbUp,
                                  onTap: () => quickLikeReplyFromNotice(
                                    oid: item.item!.subjectId!,
                                    rpid: item.item!.sourceId!,
                                    type: item.item!.businessId ?? 1,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                MsgFeedActionButton(
                                  primary: true,
                                  label: '快捷回复',
                                  iconRole: AppIconRole.reply,
                                  onTap: () => NotificationQuickReplySheet.show(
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
                                ),
                              ],
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              );
            },
            separatorBuilder: (context, index) => const SizedBox(height: 10),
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
