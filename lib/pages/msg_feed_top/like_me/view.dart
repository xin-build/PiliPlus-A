import 'package:PiliPlus/common/widgets/dialog/dialog.dart';
import 'package:PiliPlus/common/widgets/dialog/simple_dialog_option.dart';
import 'package:PiliPlus/common/widgets/flutter/refresh_indicator.dart';
import 'package:PiliPlus/common/widgets/image/network_img_layer.dart';
import 'package:PiliPlus/common/widgets/loading_widget/http_error.dart';
import 'package:PiliPlus/common/widgets/multitask/mini_window_route_scope.dart';
import 'package:PiliPlus/common/widgets/pair.dart';
import 'package:PiliPlus/common/widgets/scaffold/simple_scaffold.dart';
import 'package:PiliPlus/grpc/bilibili/app/im/v1.pbenum.dart'
    show IMSettingType;
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/models/common/image_type.dart';
import 'package:PiliPlus/models_new/msg/msg_like/item.dart';
import 'package:PiliPlus/pages/msg_feed_top/like_me/controller.dart';
import 'package:PiliPlus/pages/msg_feed_top/widgets/embedded_msg_pane_header.dart';
import 'package:PiliPlus/pages/whisper_settings/view.dart';
import 'package:PiliPlus/router/app_page.dart';
import 'package:PiliPlus/utils/app_scheme.dart';
import 'package:PiliPlus/utils/app_theme_icons.dart';
import 'package:PiliPlus/utils/date_utils.dart';
import 'package:PiliPlus/utils/design_style.dart';
import 'package:PiliPlus/utils/platform_utils.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

class LikeMePage extends StatefulWidget {
  const LikeMePage({super.key, this.embedded = false});

  final bool embedded;

  @override
  State<LikeMePage> createState() => _LikeMePageState();
}

class _LikeMePageState extends State<LikeMePage> {
  late final LikeMeController _likeMeController;

  @override
  void initState() {
    super.initState();
    _likeMeController = RouteScope.putScoped(context, LikeMeController.new);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final tokens = AppDesign.of(context);
    final actions = <Widget>[
      DesignIconTile(
        tooltip: '刷新',
        onTap: _likeMeController.onRefresh,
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
            imSettingType: IMSettingType.SETTING_TYPE_OLD_RECEIVE_LIKE,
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
      onRefresh: _likeMeController.onRefresh,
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
                    _likeMeController.loadingState.value,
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
        final state = _likeMeController.loadingState.value;
        int? totalCount;
        if (state case Success(:final response)) {
          totalCount = response.first.length + response.second.length;
        }
        final hint = PlatformUtils.isMobile ? '长按可管理提醒' : '右键或长按可管理提醒';
        return EmbeddedMsgPaneShell(
          title: const Text('收到的赞'),
          subtitle: totalCount == null
              ? '加载获赞记录中...'
              : '已加载 $totalCount 组 · $hint',
          leadingIcon: const DesignThemeIcon(role: AppIconRole.heart),
          actions: actions,
          child: body,
        );
      });
    }
    return SimpleScaffold(
      appBar: AppBar(
        title: const Text('收到的赞'),
        actions: [...actions, const SizedBox(width: 8)],
      ),
      body: body,
    );
  }

  Widget _buildBody(
    ThemeData theme,
    ColorScheme cs,
    AppDesignTokens tokens,
    LoadingState loadingState,
  ) {
    switch (loadingState) {
      case Loading():
        return SliverList.separated(
          itemCount: 8,
          itemBuilder: (_, _) => const MsgFeedCardSkeleton(lines: 2),
          separatorBuilder: (_, _) => const SizedBox(height: 10),
        );
      case Success(:final response):
        return Builder(
          builder: (context) {
            final Pair<List<MsgLikeItem>, List<MsgLikeItem>> pair = response;
            final latest = pair.first;
            final total = pair.second;
            if (latest.isNotEmpty || total.isNotEmpty) {
              return SliverMainAxisGroup(
                slivers: [
                  if (latest.isNotEmpty) ...[
                    _buildHeader(theme, cs, '最新', latest.length),
                    SliverList.separated(
                      itemCount: latest.length,
                      itemBuilder: (context, index) {
                        if (total.isEmpty && index == latest.length - 1) {
                          _likeMeController.onLoadMore();
                        }
                        return _buildItem(theme, cs, tokens, latest[index], (
                          id,
                        ) {
                          _likeMeController.onRemove(id, index, true);
                        });
                      },
                      separatorBuilder: (_, _) => const SizedBox(height: 10),
                    ),
                  ],
                  if (latest.isNotEmpty && total.isNotEmpty)
                    const SliverToBoxAdapter(child: SizedBox(height: 18)),
                  if (total.isNotEmpty) ...[
                    _buildHeader(theme, cs, '累计', total.length),
                    SliverList.separated(
                      itemCount: total.length,
                      itemBuilder: (context, index) {
                        if (index == total.length - 1) {
                          _likeMeController.onLoadMore();
                        }
                        return _buildItem(theme, cs, tokens, total[index], (
                          id,
                        ) {
                          _likeMeController.onRemove(id, index, false);
                        });
                      },
                      separatorBuilder: (_, _) => const SizedBox(height: 10),
                    ),
                  ],
                ],
              );
            }
            return HttpError(onReload: _likeMeController.onReload);
          },
        );
      case Error(:final errMsg):
        return HttpError(
          errMsg: errMsg,
          onReload: _likeMeController.onReload,
        );
    }
  }

  Widget _buildHeader(
    ThemeData theme,
    ColorScheme cs,
    String title,
    int count,
  ) {
    return SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.only(bottom: 10, left: 2),
        child: Row(
          children: [
            Container(
              width: 3.5,
              height: 14,
              decoration: BoxDecoration(
                color: cs.primary,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(width: 8),
            Text(
              title,
              style: theme.textTheme.labelLarge?.copyWith(
                color: cs.onSurface,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(width: 8),
            MsgFeedTagPill(label: '$count'),
          ],
        ),
      ),
    );
  }

  Widget _buildItem(
    ThemeData theme,
    ColorScheme cs,
    AppDesignTokens tokens,
    MsgLikeItem item,
    ValueChanged<int?> onRemove,
  ) {
    final users = item.users ?? const [];
    if (users.isEmpty) {
      return const SizedBox.shrink();
    }
    final firstUser = users.first;
    final counts = item.counts ?? users.length;
    final hasImage = item.item?.image?.isNotEmpty == true;
    final hasTitle = item.item?.title?.isNotEmpty == true;
    final business = item.item?.business?.trim() ?? '内容';
    Widget avatar;
    if (users.length == 1) {
      avatar = GestureDetector(
        onTap: () => Get.toNamed('/member?mid=${firstUser.mid}'),
        child: NetworkImgLayer(
          width: 44,
          height: 44,
          type: ImageType.avatar,
          src: firstUser.avatar,
        ),
      );
    } else {
      avatar = SizedBox(
        width: 44,
        height: 44,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            for (var j = 0; j < users.length && j < 4; j++)
              Positioned(
                left: 14.0 * (j % 2),
                top: 14.0 * (j ~/ 2),
                child: NetworkImgLayer(
                  width: 30,
                  height: 30,
                  type: ImageType.avatar,
                  src: users[j].avatar,
                ),
              ),
          ],
        ),
      );
    }
    void onLongPress() => showDesignDialog(
      context: context,
      builder: (context) {
        final isNotice = item.noticeState == 0;
        return DesignAlertDialog(
          contentPadding: const EdgeInsets.symmetric(vertical: 12),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DialogOption(
                onPressed: () {
                  Get.back();
                  showConfirmDialog(
                    context: context,
                    title: const Text('删除'),
                    content: const Text('该条通知删除后，当有新点赞时会重新出现在列表，是否继续？'),
                    onConfirm: () => onRemove(item.id),
                  );
                },
                child: const Text('删除', style: TextStyle(fontSize: 14)),
              ),
              DialogOption(
                onPressed: () {
                  Get.back();
                  if (isNotice) {
                    showConfirmDialog(
                      context: context,
                      title: const Text('不再通知'),
                      content: const Text('这条内容的点赞将不再通知，但仍可在列表内查看，是否继续？'),
                      onConfirm: () =>
                          _likeMeController.onSetNotice(item, isNotice),
                    );
                  } else {
                    _likeMeController.onSetNotice(item, isNotice);
                  }
                },
                child: Text(
                  isNotice ? '不再通知' : '接收通知',
                  style: const TextStyle(fontSize: 14),
                ),
              ),
            ],
          ),
        );
      },
    );
    return MsgFeedCard(
      onTap: () {
        final nativeUri = item.item?.nativeUri;
        final isInvalid =
            nativeUri == null || nativeUri.isEmpty || nativeUri.startsWith('?');
        if (counts > 1) {
          Get.toNamed(
            'msgLikeDetail',
            arguments: {
              'id': item.id!.toString(),
              if (!isInvalid) 'uri': nativeUri,
              'counts': counts,
            },
          );
          return;
        }
        if (isInvalid) return;
        PiliScheme.routePushFromUrl(nativeUri);
      },
      onLongPress: onLongPress,
      onSecondaryTap: PlatformUtils.isMobile ? null : onLongPress,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          avatar,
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
                              text: firstUser.nickname,
                              style: theme.textTheme.titleSmall?.copyWith(
                                color: cs.primary,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            if (counts > 1)
                              TextSpan(
                                text: ' 等$counts人',
                                style: theme.textTheme.bodySmall?.copyWith(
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
                      label: '赞了我的$business',
                    ),
                    if (item.noticeState == 1) ...[
                      const SizedBox(width: 6),
                      DesignThemeIcon(
                        role: AppIconRole.notificationsOff,
                        size: 14,
                        color: cs.outline,
                      ),
                    ],
                    const Spacer(),
                    const SizedBox(width: 8),
                    Text(
                      DateFormatUtils.dateFormat(item.likeTime),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: cs.onSurfaceVariant.withValues(alpha: 0.78),
                      ),
                    ),
                  ],
                ),
                if (hasTitle || hasImage) ...[
                  const SizedBox(height: 10),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: hasTitle
                            ? MsgFeedQuoteBox(lines: [item.item!.title!])
                            : Text(
                                counts > 1 ? '点击查看全部点赞用户' : '点击查看原内容',
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: cs.onSurfaceVariant,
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
                                  : cs.outlineVariant.withValues(alpha: 0.25),
                            ),
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: NetworkImgLayer(
                            width: 64,
                            height: 64,
                            src: item.item!.image,
                            borderRadius: BorderRadius.circular(
                              tokens.controlRadius + 1,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ],
                if (counts > 1) ...[
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      const Spacer(),
                      Text(
                        '查看点赞列表',
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: cs.primary,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      const SizedBox(width: 2),
                      DesignThemeIcon(
                        role: AppIconRole.chevronRight,
                        size: 14,
                        color: cs.primary,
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
  }
}
