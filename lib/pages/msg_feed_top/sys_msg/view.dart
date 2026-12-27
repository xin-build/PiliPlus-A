import 'package:PiliPlus/common/widgets/dialog/dialog.dart';
import 'package:PiliPlus/common/widgets/flutter/refresh_indicator.dart';
import 'package:PiliPlus/common/widgets/gesture/tap_gesture_recognizer.dart';
import 'package:PiliPlus/common/widgets/loading_widget/http_error.dart';
import 'package:PiliPlus/common/widgets/multitask/mini_window_route_scope.dart';
import 'package:PiliPlus/common/widgets/scaffold/simple_scaffold.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/models_new/msg/msg_sys/data.dart';
import 'package:PiliPlus/pages/msg_feed_top/sys_msg/controller.dart';
import 'package:PiliPlus/pages/msg_feed_top/widgets/embedded_msg_pane_header.dart';
import 'package:PiliPlus/utils/app_scheme.dart';
import 'package:PiliPlus/utils/app_theme_icons.dart';
import 'package:PiliPlus/utils/design_style.dart';
import 'package:PiliPlus/utils/id_utils.dart';
import 'package:PiliPlus/utils/page_utils.dart';
import 'package:PiliPlus/utils/platform_utils.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

class SysMsgPage extends StatefulWidget {
  const SysMsgPage({super.key, this.embedded = false});

  final bool embedded;

  @override
  State<SysMsgPage> createState() => _SysMsgPageState();
}

class _SysMsgPageState extends State<SysMsgPage> {
  late final SysMsgController _sysMsgController;

  @override
  void initState() {
    super.initState();
    _sysMsgController = RouteScope.putScoped(context, SysMsgController.new);
  }

  static final RegExp _urlRegExp = RegExp(
    r'#\{([^}]*)\}\{([^}]*)\}|https?:\/\/[^\s/\$.?#].[^\s]*|www\.[^\s/\$.?#].[^\s]*|【(.*?)】|（(\d+)）',
  );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final tokens = AppDesign.of(context);
    final actions = <Widget>[
      DesignIconTile(
        tooltip: '刷新',
        onTap: _sysMsgController.onRefresh,
        icon: DesignThemeIcon(
          role: AppIconRole.refresh,
          size: 19,
          color: cs.onSurfaceVariant,
        ),
      ),
    ];
    final body = refreshIndicator(
      onRefresh: _sysMsgController.onRefresh,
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
                    _sysMsgController.loadingState.value,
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
        final state = _sysMsgController.loadingState.value;
        final count = state is Success<List<MsgSysItem>?>
            ? (state.response?.length ?? 0)
            : null;
        final hint = PlatformUtils.isMobile ? '长按可删除' : '右键或长按可删除';
        return EmbeddedMsgPaneShell(
          title: const Text('系统通知'),
          subtitle: count == null ? '加载系统通知中...' : '已加载 $count 条 · $hint',
          leadingIcon: const DesignThemeIcon(role: AppIconRole.notifications),
          actions: actions,
          child: body,
        );
      });
    }
    return SimpleScaffold(
      appBar: AppBar(
        title: const Text('系统通知'),
        actions: [...actions, const SizedBox(width: 8)],
      ),
      body: body,
    );
  }

  Widget _buildBody(
    ThemeData theme,
    ColorScheme cs,
    AppDesignTokens tokens,
    LoadingState<List<MsgSysItem>?> loadingState,
  ) {
    switch (loadingState) {
      case Loading():
        return SliverList.separated(
          itemCount: 8,
          itemBuilder: (_, _) =>
              const MsgFeedCardSkeleton(showAvatar: false, lines: 3),
          separatorBuilder: (_, _) => const SizedBox(height: 10),
        );
      case Success(:final response):
        if (response != null && response.isNotEmpty) {
          return SliverList.separated(
            itemCount: response.length,
            itemBuilder: (context, int index) {
              if (index == response.length - 1) {
                _sysMsgController.onLoadMore();
              }
              final item = response[index];
              void onLongPress() => showConfirmDialog(
                context: context,
                title: const Text('确定删除该通知?'),
                onConfirm: () => _sysMsgController.onRemove(item.id, index),
              );
              return MsgFeedCard(
                onLongPress: onLongPress,
                onSecondaryTap: PlatformUtils.isMobile ? null : onLongPress,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 38,
                      height: 38,
                      alignment: Alignment.center,
                      decoration: ShapeDecoration(
                        color: cs.primaryContainer.withValues(
                          alpha: tokens.isFluent ? 0.55 : 0.72,
                        ),
                        shape: tokens.cardShape(
                          radius: tokens.controlRadius,
                          borderColor: tokens.isFluent
                              ? cs.primary.withValues(alpha: 0.22)
                              : Colors.transparent,
                        ),
                      ),
                      child: DesignThemeIcon(
                        role: AppIconRole.notifications,
                        size: 18,
                        color: cs.primary,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                child: Text(
                                  item.title ?? '系统通知',
                                  style: theme.textTheme.titleSmall?.copyWith(
                                    fontSize: 14.5,
                                    fontWeight: FontWeight.w600,
                                    color: cs.onSurface,
                                  ),
                                ),
                              ),
                              if (item.timeAt?.isNotEmpty == true) ...[
                                const SizedBox(width: 12),
                                Text(
                                  item.timeAt!,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: cs.onSurfaceVariant.withValues(
                                      alpha: 0.78,
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                          const SizedBox(height: 8),
                          Text.rich(
                            _buildContent(theme, item.content ?? ''),
                            style: TextStyle(
                              fontSize: 13.5,
                              height: 1.56,
                              color: cs.onSurface.withValues(alpha: 0.86),
                            ),
                          ),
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
        return HttpError(onReload: _sysMsgController.onReload);
      case Error(:final errMsg):
        return HttpError(
          errMsg: errMsg,
          onReload: _sysMsgController.onReload,
        );
    }
  }

  InlineSpan _buildContent(ThemeData theme, String content) {
    final List<InlineSpan> spanChildren = <InlineSpan>[];
    final linkStyle = TextStyle(
      color: theme.colorScheme.primary,
      fontWeight: FontWeight.w500,
    );
    content.splitMapJoin(
      _urlRegExp,
      onMatch: (Match match) {
        final matchStr = match[0]!;
        if (matchStr.startsWith('#')) {
          try {
            final url = match[2]!.replaceAll('"', '');
            spanChildren.add(
              TextSpan(
                text: match[1],
                style: linkStyle,
                recognizer: NoDeadlineTapGestureRecognizer()
                  ..onTap = () {
                    try {
                      PiliScheme.routePushFromUrl(url);
                    } catch (err) {
                      SmartDialog.showToast(err.toString());
                    }
                  },
              ),
            );
          } catch (e) {
            spanChildren.add(TextSpan(text: matchStr));
          }
        } else if (matchStr.startsWith('【')) {
          try {
            final isBV = match[3]!.startsWith('BV');
            final int validAv;
            final String validBv;
            if (isBV) {
              validBv = match[3]!;
              validAv = IdUtils.bv2av(validBv);
            } else {
              validAv = int.parse(match[3]!);
              validBv = IdUtils.av2bv(validAv);
            }
            spanChildren
              ..add(const TextSpan(text: '【'))
              ..add(
                TextSpan(
                  text: match[3],
                  style: linkStyle,
                  recognizer: NoDeadlineTapGestureRecognizer()
                    ..onTap = () {
                      PiliScheme.videoPush(validAv, validBv);
                    },
                ),
              )
              ..add(const TextSpan(text: '】'));
          } catch (e) {
            spanChildren.add(TextSpan(text: matchStr));
          }
        } else if (matchStr.startsWith('（')) {
          try {
            final dynId = match[4]!;
            spanChildren
              ..add(const TextSpan(text: '（'))
              ..add(
                TextSpan(
                  text: '查看动态',
                  style: linkStyle,
                  recognizer: NoDeadlineTapGestureRecognizer()
                    ..onTap = () {
                      PageUtils.pushDynFromId(id: dynId).catchError(
                        (err) => SmartDialog.showToast(err.toString()),
                      );
                    },
                ),
              )
              ..add(const TextSpan(text: '）'));
          } catch (e) {
            spanChildren.add(TextSpan(text: matchStr));
          }
        } else {
          spanChildren.add(
            TextSpan(
              text: '\u{1F517}网页链接',
              style: linkStyle,
              recognizer: NoDeadlineTapGestureRecognizer()
                ..onTap = () {
                  PiliScheme.routePushFromUrl(matchStr);
                },
            ),
          );
        }
        return '';
      },
      onNonMatch: (String nonMatchStr) {
        spanChildren.add(
          TextSpan(text: nonMatchStr),
        );
        return '';
      },
    );
    return TextSpan(children: spanChildren);
  }
}
