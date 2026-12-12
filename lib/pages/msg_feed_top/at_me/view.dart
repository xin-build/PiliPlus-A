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
import 'package:PiliPlus/models_new/msg/msg_at/item.dart';
import 'package:PiliPlus/pages/msg_feed_top/at_me/controller.dart';
import 'package:PiliPlus/pages/msg_feed_top/widgets/embedded_msg_pane_header.dart';
import 'package:PiliPlus/pages/msg_feed_top/widgets/quick_reply_sheet.dart';
import 'package:PiliPlus/pages/whisper_settings/view.dart';
import 'package:PiliPlus/utils/app_scheme.dart';
import 'package:PiliPlus/utils/date_utils.dart';
import 'package:PiliPlus/utils/platform_utils.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart' hide ListTile;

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
    final actions = <Widget>[
      IconButton(
        tooltip: '消息设置',
        onPressed: () => Get.to(
          const WhisperSettingsPage(
            imSettingType: IMSettingType.SETTING_TYPE_OLD_AT_ME,
          ),
        ),
        icon: Icon(
          size: 20,
          Icons.settings_outlined,
          color: theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.8),
        ),
      ),
    ];
    final body = refreshIndicator(
      onRefresh: _atMeController.onRefresh,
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
              () => _buildBody(theme, _atMeController.loadingState.value),
            ),
          ),
        ],
      ),
    );
    if (widget.embedded) {
      return EmbeddedMsgPaneShell(
        title: const Text('@我的'),
        actions: actions,
        maxBodyWidth: 880,
        child: body,
      );
    }
    return SimpleScaffold(
      appBar: AppBar(
        title: const Text('@我的'),
        actions: [...actions, const SizedBox(width: 10)],
      ),
      body: constrainWideMsgBody(context, body),
    );
  }

  Widget _buildBody(
    ThemeData theme,
    LoadingState<List<MsgAtItem>?> loadingState,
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
                _atMeController.onLoadMore();
              }
              final item = response[index];
              void onLongPress() => showConfirmDialog(
                context: context,
                title: const Text('确定删除该通知?'),
                onConfirm: () => _atMeController.onRemove(item.id!, index),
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
                  PiliScheme.routePushFromUrl(nativeUri);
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
                      TextSpan(
                        text: " 在${item.item?.business}中@了我",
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
                    if (item.item?.sourceContent?.isNotEmpty == true) ...[
                      const SizedBox(height: 4),
                      Text(
                        item.item!.sourceContent!,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyMedium!.copyWith(
                          color: theme.colorScheme.outline,
                        ),
                      ),
                    ],
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        Text(
                          DateFormatUtils.dateFormat(item.atTime),
                          style: theme.textTheme.bodyMedium!.copyWith(
                            fontSize: 13,
                            color: theme.colorScheme.outline,
                          ),
                        ),
                        const Spacer(),
                        if ((item.item?.subjectId ?? 0) > 0 &&
                            (item.item?.sourceId ?? 0) > 0)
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
                            label: const Text('回复', style: TextStyle(fontSize: 12)),
                          ),
                      ],
                    ),
                  ],
                ),
                trailing: item.item?.image?.isNotEmpty == true
                    ? NetworkImgLayer(
                        width: 45,
                        height: 45,
                        src: item.item?.image,
                        borderRadius: const BorderRadius.all(
                          Radius.circular(8),
                        ),
                      )
                    : null,
              );
            },
            separatorBuilder: (context, index) => divider,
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
