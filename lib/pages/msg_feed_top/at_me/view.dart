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
import 'package:PiliPlus/models_new/msg/msg_at/item.dart';
import 'package:PiliPlus/pages/msg_feed_top/at_me/controller.dart';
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

class AtMePage extends StatefulWidget {
  const AtMePage({super.key, this.embedded = false});

  final bool embedded;

  @override
  State<AtMePage> createState() => _AtMePageState();
}

class _AtMePageState extends State<AtMePage> {
  late final AtMeController _atMeController;

  @override
  void initState() {
    super.initState();
    _atMeController = RouteScope.putScoped(context, AtMeController.new);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final tokens = AppDesign.of(context);
    final actions = <Widget>[
      DesignIconTile(
        tooltip: '刷新',
        onTap: _atMeController.onRefresh,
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
            imSettingType: IMSettingType.SETTING_TYPE_OLD_AT_ME,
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
      onRefresh: _atMeController.onRefresh,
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
                    tokens,
                    _atMeController.loadingState.value,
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
        final state = _atMeController.loadingState.value;
        final count = state is Success<List<MsgAtItem>?>
            ? (state.response?.length ?? 0)
            : null;
        final hint = PlatformUtils.isMobile ? '长按可删除' : '右键或长按可删除';
        return EmbeddedMsgPaneShell(
          title: const Text('@我的'),
          subtitle: count == null ? '加载提及记录中...' : '已加载 $count 条 · $hint',
          leadingIcon: const Icon(Icons.alternate_email_rounded),
          actions: actions,
          child: body,
        );
      });
    }
    return SimpleScaffold(
      appBar: AppBar(
        title: const Text('@我的'),
        actions: [...actions, const SizedBox(width: 8)],
      ),
      body: body,
    );
  }

  Widget _buildBody(
    ThemeData theme,
    ColorScheme cs,
    AppDesignTokens tokens,
    LoadingState<List<MsgAtItem>?> loadingState,
  ) {
    switch (loadingState) {
      case Loading():
        return SliverList.separated(
          itemCount: 8,
          itemBuilder: (_, _) => const MsgFeedCardSkeleton(lines: 2),
          separatorBuilder: (_, _) => const SizedBox(height: 10),
        );
      case Success(:final response):
        if (response != null && response.isNotEmpty) {
          return SliverList.separated(
            itemCount: response.length,
            itemBuilder: (context, int index) {
              if (index == response.length - 1) {
                _atMeController.onLoadMore();
              }
              final item = response[index];
              final hasImage = item.item?.image?.isNotEmpty == true;
              final hasContent = item.item?.sourceContent?.isNotEmpty == true;
              final canReply =
                  (item.item?.subjectId ?? 0) > 0 &&
                  (item.item?.sourceId ?? 0) > 0;
              final business = item.item?.business?.trim();
              void onLongPress() => showConfirmDialog(
                context: context,
                title: const Text('确定删除该通知?'),
                onConfirm: () => _atMeController.onRemove(item.id!, index),
              );
              return MsgFeedCard(
                onTap: () {
                  final nativeUri = item.item?.nativeUri;
                  if (nativeUri == null ||
                      nativeUri.isEmpty ||
                      nativeUri.startsWith('?')) {
                    return;
                  }
                  PiliScheme.routePushFromUrl(nativeUri);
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
                                child: Text(
                                  item.user?.nickname ?? '未知用户',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.titleSmall?.copyWith(
                                    color: cs.primary,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              MsgFeedTagPill(
                                highlighted: true,
                                label: business != null && business.isNotEmpty
                                    ? '在$business中@了我'
                                    : '@了我',
                              ),
                              const Spacer(),
                              const SizedBox(width: 8),
                              Text(
                                DateFormatUtils.dateFormat(item.atTime),
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: cs.onSurfaceVariant.withValues(
                                    alpha: 0.78,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          if (hasContent || hasImage) ...[
                            const SizedBox(height: 10),
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(
                                  child: hasContent
                                      ? Text.rich(
                                          buildAtHighlightedSpan(
                                            context,
                                            item.item!.sourceContent!,
                                            baseStyle: theme
                                                .textTheme
                                                .bodyMedium
                                                ?.copyWith(
                                                  color: cs.onSurface
                                                      .withValues(alpha: 0.9),
                                                  height: 1.48,
                                                ),
                                          ),
                                          maxLines: 4,
                                          overflow: TextOverflow.ellipsis,
                                        )
                                      : Text(
                                          '点击查看相关内容',
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                          style: theme.textTheme.bodyMedium
                                              ?.copyWith(
                                                color: cs.onSurfaceVariant,
                                                height: 1.4,
                                              ),
                                        ),
                                ),
                                if (hasImage) ...[
                                  const SizedBox(width: 12),
                                  Container(
                                    decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(
                                        tokens.controlRadius + 2,
                                      ),
                                      border: Border.all(
                                        color: tokens.isFluent
                                            ? tokens.hairlineColor
                                            : cs.outlineVariant.withValues(
                                                alpha: 0.25,
                                              ),
                                      ),
                                    ),
                                    clipBehavior: Clip.antiAlias,
                                    child: NetworkImgLayer(
                                      width: 64,
                                      height: 64,
                                      src: item.item?.image,
                                      borderRadius: BorderRadius.circular(
                                        tokens.controlRadius + 1,
                                      ),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ],
                          if (canReply) ...[
                            const SizedBox(height: 10),
                            Row(
                              children: [
                                Text(
                                  '点击卡片直达原位置',
                                  style: theme.textTheme.labelSmall?.copyWith(
                                    color: cs.outline.withValues(alpha: 0.78),
                                  ),
                                ),
                                const Spacer(),
                                MsgFeedActionButton(
                                  primary: true,
                                  label: '回复',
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
        return HttpError(onReload: _atMeController.onReload);
      case Error(:final errMsg):
        return HttpError(
          errMsg: errMsg,
          onReload: _atMeController.onReload,
        );
    }
  }
}
