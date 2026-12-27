import 'package:PiliPlus/common/skeleton/whisper_item.dart';
import 'package:PiliPlus/common/sliver_single_child_delegate.dart';
import 'package:PiliPlus/common/widgets/flutter/refresh_indicator.dart';
import 'package:PiliPlus/common/widgets/loading_widget/http_error.dart';
import 'package:PiliPlus/common/widgets/multitask/mini_window_route_scope.dart';
import 'package:PiliPlus/common/widgets/scaffold/simple_scaffold.dart';
import 'package:PiliPlus/grpc/bilibili/app/im/v1.pb.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/pages/msg_feed_top/widgets/embedded_msg_pane_header.dart';
import 'package:PiliPlus/pages/whisper/widgets/item.dart';
import 'package:PiliPlus/pages/whisper_secondary/controller.dart';
import 'package:PiliPlus/utils/app_theme_icons.dart';
import 'package:PiliPlus/utils/extension/three_dot_ext.dart';
import 'package:PiliPlus/utils/design_style.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

class WhisperSecPage extends StatefulWidget {
  const WhisperSecPage({
    super.key,
    required this.name,
    required this.sessionPageType,
    this.embedded = false,
    this.onSelectSession,
  });

  final String name;
  final SessionPageType sessionPageType;
  final bool embedded;
  final ValueChanged<Session>? onSelectSession;

  @override
  State<WhisperSecPage> createState() => _WhisperSecPageState();
}

class _WhisperSecPageState extends State<WhisperSecPage> {
  late final WhisperSecController _controller;

  @override
  void initState() {
    super.initState();
    _controller = RouteScope.putScoped(
      context,
      () => WhisperSecController(sessionPageType: widget.sessionPageType),
      baseTag: widget.sessionPageType.name,
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final actions = <Widget>[
      DesignIconTile(
        tooltip: '刷新',
        onTap: _controller.onRefresh,
        icon: DesignThemeIcon(
          role: AppIconRole.refresh,
          size: 19,
          color: cs.onSurfaceVariant,
        ),
      ),
      Obx(() {
        final threeDotItems = _controller.threeDotItems.value;
        if (threeDotItems != null && threeDotItems.isNotEmpty) {
          return DesignPopupMenuButton(
            icon: const DesignThemeIcon(role: AppIconRole.more, size: 20),
            itemBuilder: (context) {
              return threeDotItems
                  .map(
                    (e) => PopupMenuItem(
                      onTap: () => e.type.action(
                        context: context,
                        controller: _controller,
                        item: e,
                      ),
                      child: Row(
                        children: [
                          e.type.icon,
                          Text('  ${e.title}'),
                        ],
                      ),
                    ),
                  )
                  .toList();
            },
          );
        }
        return const SizedBox.shrink();
      }),
    ];
    final body = refreshIndicator(
      onRefresh: _controller.onRefresh,
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverLayoutBuilder(
            builder: (context, constraints) {
              final pad = msgFeedHorizontalPadding(
                constraints.crossAxisExtent,
                minPadding: 8,
                top: 8,
                bottom: widget.embedded
                    ? 24
                    : MediaQuery.viewPaddingOf(context).bottom + 100,
              );
              return SliverPadding(
                padding: pad,
                sliver: Obx(() => _buildBody(_controller.loadingState.value)),
              );
            },
          ),
        ],
      ),
    );
    if (widget.embedded) {
      return EmbeddedMsgPaneShell(
        title: Text(widget.name),
        leadingIcon: const DesignThemeIcon(role: AppIconRole.folder),
        actions: actions,
        child: body,
      );
    }
    return SimpleScaffold(
      appBar: AppBar(
        title: Text(widget.name),
        actions: [...actions, const SizedBox(width: 6)],
      ),
      body: body,
    );
  }

  Widget _buildBody(LoadingState<List<Session>?> loadingState) {
    switch (loadingState) {
      case Loading():
        return const SliverPrototypeExtentList(
          prototypeItem: WhisperItemSkeleton(),
          delegate: SliverSingleChildDelegate(
            count: 12,
            child: WhisperItemSkeleton(),
          ),
        );
      case Success(:final response):
        if (response != null && response.isNotEmpty) {
          final divider = Divider(
            indent: 72,
            endIndent: 20,
            height: 0,
            color: Colors.grey.withValues(alpha: 0.1),
          );
          return SliverList.separated(
            itemCount: response.length,
            itemBuilder: (context, index) {
              if (index == response.length - 1) {
                _controller.onLoadMore();
              }
              final item = response[index];
              return WhisperSessionItem(
                item: item,
                onTapOverride: widget.onSelectSession == null
                    ? null
                    : () => widget.onSelectSession!(item),
                onSetTop: (isTop, talkerId) =>
                    _controller.onSetTop(item, index, isTop, talkerId),
                onSetMute: (isMuted, talkerUid) =>
                    _controller.onSetMute(item, isMuted, talkerUid),
                onRemove: (talkerId) => _controller.onRemove(index, talkerId),
              );
            },
            separatorBuilder: (context, index) => divider,
          );
        }
        return HttpError(onReload: _controller.onReload);
      case Error(:final errMsg):
        return HttpError(
          errMsg: errMsg,
          onReload: _controller.onReload,
        );
    }
  }
}
