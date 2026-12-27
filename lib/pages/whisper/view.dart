import 'package:PiliPlus/common/skeleton/whisper_item.dart';
import 'package:PiliPlus/common/sliver_single_child_delegate.dart';
import 'package:PiliPlus/common/widgets/flutter/refresh_indicator.dart';
import 'package:PiliPlus/common/widgets/loading_widget/http_error.dart';
import 'package:PiliPlus/common/widgets/multitask/mini_window_route_scope.dart';
import 'package:PiliPlus/common/widgets/scaffold/simple_scaffold.dart';
import 'package:PiliPlus/grpc/bilibili/app/im/v1.pb.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/pages/msg_feed_top/at_me/view.dart';
import 'package:PiliPlus/pages/msg_feed_top/like_me/view.dart';
import 'package:PiliPlus/pages/msg_feed_top/reply_me/view.dart';
import 'package:PiliPlus/pages/msg_feed_top/sys_msg/view.dart';
import 'package:PiliPlus/pages/whisper/controller.dart';
import 'package:PiliPlus/pages/whisper/widgets/item.dart';
import 'package:PiliPlus/pages/whisper_detail/view.dart';
import 'package:PiliPlus/pages/whisper_secondary/view.dart';
import 'package:PiliPlus/services/msg_notice_service.dart';
import 'package:PiliPlus/utils/app_theme_icons.dart';
import 'package:PiliPlus/utils/design_style.dart';
import 'package:PiliPlus/utils/extension/theme_ext.dart';
import 'package:PiliPlus/utils/extension/three_dot_ext.dart';
import 'package:PiliPlus/utils/motion_utils.dart';
import 'package:PiliPlus/utils/theme_utils.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

enum _PcMsgPaneKind { overview, chat, replyMe, atMe, likeMe, sysMsg, folder }

class WhisperPage extends StatefulWidget {
  const WhisperPage({super.key});

  @override
  State<WhisperPage> createState() => _WhisperPageState();
}

class _WhisperPageState extends State<WhisperPage> {
  late final WhisperController _controller;
  final TextEditingController _searchCtr = TextEditingController();

  _PcMsgPaneKind _paneKind = _PcMsgPaneKind.overview;
  String _searchQuery = '';
  bool _onlyUnread = false;

  int? _selectedTalkerId;
  String _selectedName = '';
  String _selectedFace = '';
  int? _selectedMid;
  bool _selectedIsLive = false;
  SessionPageType? _selectedFolderType;
  String _selectedFolderTitle = '';

  @override
  void initState() {
    super.initState();
    _controller = RouteScope.putScoped(context, WhisperController.new);
  }

  @override
  void dispose() {
    _searchCtr.dispose();
    super.dispose();
  }

  bool _isSessionSelected(Session item) {
    if (_paneKind == _PcMsgPaneKind.chat && item.id.privateId.hasTalkerUid()) {
      return item.id.privateId.talkerUid.toInt() == _selectedTalkerId;
    }
    if (_paneKind == _PcMsgPaneKind.sysMsg && item.id.hasSystemId()) {
      return item.id.systemId.type == SessionType.SESSION_TYPE_SYSTEM;
    }
    if (_paneKind == _PcMsgPaneKind.folder && item.id.foldId.hasType()) {
      return _mapFoldType(item.id.foldId.type) == _selectedFolderType;
    }
    return false;
  }

  SessionPageType? _mapFoldType(SessionType type) => switch (type) {
    .SESSION_TYPE_UNKNOWN => .SESSION_PAGE_TYPE_UNKNOWN,
    .SESSION_TYPE_GROUP => .SESSION_PAGE_TYPE_GROUP,
    .SESSION_TYPE_GROUP_FOLD => .SESSION_PAGE_TYPE_GROUP,
    .SESSION_TYPE_UNFOLLOWED => .SESSION_PAGE_TYPE_UNFOLLOWED,
    .SESSION_TYPE_STRANGER => .SESSION_PAGE_TYPE_STRANGER,
    .SESSION_TYPE_DUSTBIN => .SESSION_PAGE_TYPE_DUSTBIN,
    .SESSION_TYPE_CUSTOMER_FOLD => .SESSION_PAGE_TYPE_CUSTOMER,
    .SESSION_TYPE_AI_FOLD => .SESSION_PAGE_TYPE_AI,
    .SESSION_TYPE_CUSTOMER_ACCOUNT => .SESSION_PAGE_TYPE_CUSTOMER,
    _ => null,
  };

  void _openFeedCategoryInPane(int index) {
    final item = _controller.msgFeedTopItems[index];
    if (!item.enabled) {
      SmartDialog.showToast('已禁用');
      return;
    }
    _controller.unreadCounts[index] = 0;
    setState(() {
      _selectedTalkerId = null;
      _selectedFolderType = null;
      _paneKind = switch (item.route) {
        '/replyMe' => _PcMsgPaneKind.replyMe,
        '/atMe' => _PcMsgPaneKind.atMe,
        '/likeMe' => _PcMsgPaneKind.likeMe,
        '/sysMsg' => _PcMsgPaneKind.sysMsg,
        _ => _PcMsgPaneKind.overview,
      };
    });
  }

  void _openSessionInPane(Session item) {
    if (item.id.privateId.hasTalkerUid()) {
      setState(() {
        _paneKind = _PcMsgPaneKind.chat;
        _selectedTalkerId = item.id.privateId.talkerUid.toInt();
        _selectedName = item.sessionInfo.sessionName;
        _selectedFace = WhisperSessionItem.resolveAvatarUrl(item);
        _selectedMid = item.sessionInfo.avatar.hasMid()
            ? item.sessionInfo.avatar.mid.toInt()
            : null;
        _selectedIsLive = item.sessionInfo.isLive;
      });
      return;
    }
    if (item.id.foldId.hasType()) {
      final pageType = _mapFoldType(item.id.foldId.type);
      if (pageType != null) {
        setState(() {
          _paneKind = _PcMsgPaneKind.folder;
          _selectedFolderType = pageType;
          _selectedFolderTitle = item.sessionInfo.sessionName;
          _selectedTalkerId = null;
        });
      } else {
        SmartDialog.showToast(item.id.foldId.type.name);
      }
      return;
    }
    if (item.id.hasSystemId()) {
      if (item.id.systemId.type == SessionType.SESSION_TYPE_SYSTEM) {
        setState(() {
          _paneKind = _PcMsgPaneKind.sysMsg;
          _selectedTalkerId = null;
        });
      } else {
        SmartDialog.showToast(item.id.systemId.type.name);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final padding = MediaQuery.viewPaddingOf(context);
    return SimpleScaffold(
      appBar: AppBar(
        title: const Text('消息'),
        actions: [
          DesignIconTile(
            tooltip: '新增粉丝',
            onTap: () => Get.toNamed(
              '/webview',
              parameters: {
                'url':
                    'https://www.bilibili.com/h5/follow/newFans?navhide=1&${ThemeUtils.themeUrl(theme.isDark)}',
              },
            ),
            icon: DesignThemeIcon(
              icon: Icons.account_circle_outlined,
              size: 20,
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          Obx(() {
            final outsideItem = _controller.outsideItem.value;
            if (outsideItem != null && outsideItem.isNotEmpty) {
              return Row(
                mainAxisSize: .min,
                children: outsideItem.map((e) {
                  return DesignIconTile(
                    tooltip: e.hasTitle() ? e.title : null,
                    onTap: () => e.type.action(
                      context: context,
                      controller: _controller,
                      item: e,
                    ),
                    icon: DesignThemeIcon.adapt(e.type.icon),
                  );
                }).toList(),
              );
            }
            return const SizedBox.shrink();
          }),
          Obx(() {
            final threeDotItems = _controller.threeDotItems.value;
            if (threeDotItems != null && threeDotItems.isNotEmpty) {
              return DesignPopupMenuButton(
                icon: DesignThemeIcon(
                  role: AppIconRole.more,
                  size: 20,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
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
                              DesignThemeIcon.adapt(e.type.icon),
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
          Obx(() {
            final enabled = MessageNoticeService.instance.pollingEnabled.value;
            return DesignIconTile(
              tooltip: '主动消息提醒设置',
              filled: enabled,
              onTap: () => _showNoticePollingDialog(context),
              icon: DesignThemeIcon(
                role: enabled
                    ? AppIconRole.notifications
                    : AppIconRole.notificationsOff,
                selected: enabled,
                size: 20,
                color: enabled
                    ? theme.colorScheme.primary
                    : theme.colorScheme.onSurfaceVariant,
              ),
            );
          }),
          const SizedBox(width: 8),
        ],
      ),
      body: LayoutBuilder(
        builder: (context, constraints) {
          if (constraints.maxWidth >= 800) {
            return _buildDesktopSplitLayout(
              context,
              theme,
              constraints.maxWidth,
            );
          }
          return refreshIndicator(
            onRefresh: _controller.onRefresh,
            child: CustomScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              slivers: [
                _buildTopItems(theme, padding),
                SliverPadding(
                  padding: EdgeInsets.only(bottom: padding.bottom + 100),
                  sliver: Obx(
                    () => _buildBody(
                      _controller.loadingState.value,
                      isDesktopSplit: false,
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildDesktopSplitLayout(
    BuildContext context,
    ThemeData theme,
    double totalWidth,
  ) {
    final tokens = AppDesign.of(context);
    final cs = theme.colorScheme;
    final masterWidth = totalWidth >= 1200 ? 372.0 : 326.0;

    return Row(
      children: [
        Container(
          width: masterWidth,
          decoration: BoxDecoration(
            color: tokens.sidebarColor,
            border: Border(
              right: BorderSide(
                color: tokens.isMaterial
                    ? cs.outlineVariant.withValues(alpha: 0.25)
                    : tokens.hairlineColor,
              ),
            ),
          ),
          child: Column(
            children: [
              _buildDesktopCategoryGrid(theme, tokens),
              _buildDesktopFilterBar(theme, tokens),
              Expanded(
                child: refreshIndicator(
                  onRefresh: _controller.onRefresh,
                  child: CustomScrollView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    slivers: [
                      SliverPadding(
                        padding: const EdgeInsets.only(bottom: 24),
                        sliver: Obx(
                          () => _buildBody(
                            _controller.loadingState.value,
                            isDesktopSplit: true,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
        Expanded(child: _buildDesktopRightPane(context, theme, tokens)),
      ],
    );
  }

  Widget _buildDesktopCategoryGrid(ThemeData theme, AppDesignTokens tokens) {
    final cs = theme.colorScheme;
    final routeToKind = {
      '/replyMe': _PcMsgPaneKind.replyMe,
      '/atMe': _PcMsgPaneKind.atMe,
      '/likeMe': _PcMsgPaneKind.likeMe,
      '/sysMsg': _PcMsgPaneKind.sysMsg,
    };
    final dur = AppMotion.mediumDuration;
    final curve = AppMotion.popCurve;

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
      child: DecoratedBox(
        decoration: ShapeDecoration(
          color: tokens.isFluent
              ? tokens.cardColor
              : tokens.elevatedFillColor.withValues(alpha: 0.72),
          shape: tokens.cardShape(
            radius: tokens.controlRadius + 2,
            borderColor: tokens.isFluent
                ? tokens.hairlineColor
                : Colors.transparent,
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.all(4),
          child: Row(
            children: List.generate(_controller.msgFeedTopItems.length, (
              index,
            ) {
              final item = _controller.msgFeedTopItems[index];
              final targetKind = routeToKind[item.route];
              final selected = targetKind != null && _paneKind == targetKind;
              return Expanded(
                child: Padding(
                  padding: EdgeInsets.only(left: index == 0 ? 0 : 4),
                  child: Obx(() {
                    final count = _controller.unreadCounts[index];
                    final activeBg = tokens.isFluent
                        ? tokens.elevatedFillColor
                        : cs.primaryContainer.withValues(
                            alpha: tokens.isMiuix ? 0.65 : 0.75,
                          );
                    return DesignInteractive(
                      onTap: () => _openFeedCategoryInPane(index),
                      borderRadius: BorderRadius.circular(tokens.controlRadius),
                      shape: tokens.cardShape(
                        radius: tokens.controlRadius,
                        borderColor: Colors.transparent,
                      ),
                      child: AnimatedContainer(
                        duration: dur,
                        curve: curve,
                        decoration: ShapeDecoration(
                          color: selected ? activeBg : Colors.transparent,
                          shape: tokens.cardShape(
                            radius: tokens.controlRadius,
                            borderColor: selected
                                ? cs.primary.withValues(
                                    alpha: tokens.isFluent ? 0.42 : 0.28,
                                  )
                                : Colors.transparent,
                            borderWidth: selected ? 1.0 : 0.0,
                          ),
                        ),
                        padding: const EdgeInsets.fromLTRB(4, 9, 4, 6),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Badge(
                              isLabelVisible: count > 0,
                              label: Text(count > 99 ? '99+' : '$count'),
                              child: AnimatedScale(
                                duration: dur,
                                curve: curve,
                                scale: selected ? 1.1 : 1.0,
                                child: DesignThemeIcon(
                                  icon: item.icon,
                                  selected: selected,
                                  size: 18,
                                  color: selected
                                      ? cs.primary
                                      : cs.onSurfaceVariant,
                                ),
                              ),
                            ),
                            const SizedBox(height: 4),
                            AnimatedDefaultTextStyle(
                              duration: dur,
                              curve: curve,
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: selected
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                                color: selected
                                    ? (tokens.isFluent
                                          ? cs.primary
                                          : cs.onPrimaryContainer)
                                    : cs.onSurfaceVariant,
                              ),
                              child: Text(
                                item.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            const SizedBox(height: 3),
                            AnimatedContainer(
                              duration: dur,
                              curve: curve,
                              width: selected ? 18 : 0,
                              height: 2.5,
                              decoration: BoxDecoration(
                                color: selected
                                    ? cs.primary
                                    : cs.primary.withValues(alpha: 0),
                                borderRadius: const BorderRadius.all(
                                  Radius.circular(2),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  }),
                ),
              );
            }),
          ),
        ),
      ),
    );
  }

  Widget _buildDesktopFilterBar(ThemeData theme, AppDesignTokens tokens) {
    final cs = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 2, 12, 8),
      child: Row(
        children: [
          Expanded(
            child: DesignSearchBox(
              height: 36,
              controller: _searchCtr,
              hintText: '筛选私信或摘要...',
              onChanged: (v) => setState(() => _searchQuery = v.trim()),
              onClear: () {
                _searchCtr.clear();
                setState(() => _searchQuery = '');
              },
            ),
          ),
          const SizedBox(width: 8),
          DesignActionChip(
            compact: true,
            selected: _onlyUnread,
            avatar: DesignThemeIcon.adapt(
              Icon(
                _onlyUnread
                    ? Icons.mark_chat_unread_rounded
                    : Icons.chat_bubble_outline_rounded,
                size: 14,
                color: _onlyUnread ? cs.primary : cs.onSurfaceVariant,
              ),
              selected: _onlyUnread,
            ),
            label: Text(_onlyUnread ? '未读' : '全部'),
            onPressed: () => setState(() => _onlyUnread = !_onlyUnread),
          ),
        ],
      ),
    );
  }

  Widget _buildDesktopRightPane(
    BuildContext context,
    ThemeData theme,
    AppDesignTokens tokens,
  ) {
    final cs = theme.colorScheme;
    Widget paneContent;
    String paneKey;
    switch (_paneKind) {
      case _PcMsgPaneKind.chat:
        final tid = _selectedTalkerId;
        if (tid == null) {
          paneKey = 'overview';
          paneContent = _buildPcOverviewCard(theme, cs, tokens);
          break;
        }
        paneKey = 'chat_$tid';
        paneContent = MiniWindowRouteLifecycleHost(
          key: ValueKey('pc_msg_chat_$tid'),
          windowId: 'pc_msg_chat_$tid',
          scopeTag: 'pc_msg_chat_$tid',
          arguments: {
            'talkerId': tid,
            'name': _selectedName,
            'face': _selectedFace,
            if (_selectedMid != null) 'mid': _selectedMid,
            'isLive': _selectedIsLive,
          },
          builder: (_) => const WhisperDetailPage(embedded: true),
        );
      case _PcMsgPaneKind.replyMe:
        paneKey = 'reply_me';
        paneContent = MiniWindowRouteLifecycleHost(
          key: const ValueKey('pc_msg_reply_me'),
          windowId: 'pc_msg_reply_me',
          scopeTag: 'pc_msg_reply_me',
          builder: (_) => const ReplyMePage(embedded: true),
        );
      case _PcMsgPaneKind.atMe:
        paneKey = 'at_me';
        paneContent = MiniWindowRouteLifecycleHost(
          key: const ValueKey('pc_msg_at_me'),
          windowId: 'pc_msg_at_me',
          scopeTag: 'pc_msg_at_me',
          builder: (_) => const AtMePage(embedded: true),
        );
      case _PcMsgPaneKind.likeMe:
        paneKey = 'like_me';
        paneContent = MiniWindowRouteLifecycleHost(
          key: const ValueKey('pc_msg_like_me'),
          windowId: 'pc_msg_like_me',
          scopeTag: 'pc_msg_like_me',
          builder: (_) => const LikeMePage(embedded: true),
        );
      case _PcMsgPaneKind.sysMsg:
        paneKey = 'sys_msg';
        paneContent = MiniWindowRouteLifecycleHost(
          key: const ValueKey('pc_msg_sys_msg'),
          windowId: 'pc_msg_sys_msg',
          scopeTag: 'pc_msg_sys_msg',
          builder: (_) => const SysMsgPage(embedded: true),
        );
      case _PcMsgPaneKind.folder:
        final ft = _selectedFolderType;
        if (ft == null) {
          paneKey = 'overview';
          paneContent = _buildPcOverviewCard(theme, cs, tokens);
          break;
        }
        paneKey = 'folder_${ft.name}';
        paneContent = MiniWindowRouteLifecycleHost(
          key: ValueKey('pc_msg_folder_${ft.name}'),
          windowId: 'pc_msg_folder_${ft.name}',
          scopeTag: 'pc_msg_folder_${ft.name}',
          builder: (_) => WhisperSecPage(
            name: _selectedFolderTitle,
            sessionPageType: ft,
            embedded: true,
            onSelectSession: _openSessionInPane,
          ),
        );
      case _PcMsgPaneKind.overview:
        paneKey = 'overview';
        paneContent = _buildPcOverviewCard(theme, cs, tokens);
    }
    return DesignSplitContentSwitcher(
      childKey: ValueKey(paneKey),
      child: paneContent,
    );
  }

  Widget _buildPcOverviewCard(
    ThemeData theme,
    ColorScheme cs,
    AppDesignTokens tokens,
  ) {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: DesignSurfaceCard(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 56,
                height: 56,
                decoration: ShapeDecoration(
                  color: cs.primaryContainer.withValues(alpha: 0.7),
                  shape: tokens.cardShape(
                    radius: tokens.cardRadius,
                    borderColor: Colors.transparent,
                  ),
                ),
                child: DesignThemeIcon.adapt(
                  Icon(
                    Icons.forum_outlined,
                    size: 28,
                    color: cs.primary,
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Text(
                'PC 消息工作台',
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                '在左侧选择通知分类或任意私信会话，右侧实时展开详情与快捷回复',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: cs.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                alignment: WrapAlignment.center,
                children: List.generate(_controller.msgFeedTopItems.length, (
                  i,
                ) {
                  final item = _controller.msgFeedTopItems[i];
                  return Obx(() {
                    final count = _controller.unreadCounts[i];
                    return DesignActionChip(
                      selected: count > 0,
                      avatar: DesignThemeIcon.adapt(
                        Icon(
                          item.icon,
                          size: 15,
                          color: count > 0 ? cs.primary : cs.onSurfaceVariant,
                        ),
                        selected: count > 0,
                      ),
                      label: Text(
                        count > 0
                            ? '${item.name} (${count > 99 ? '99+' : count})'
                            : item.name,
                      ),
                      onPressed: () => _openFeedCategoryInPane(i),
                    );
                  });
                }),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildBody(
    LoadingState<List<Session>?> loadingState, {
    required bool isDesktopSplit,
  }) {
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
          final filtered = isDesktopSplit
              ? response.where((item) {
                  if (_onlyUnread &&
                      (!item.hasUnread() ||
                          item.unread.style == .UNREAD_STYLE_NONE)) {
                    return false;
                  }
                  if (_searchQuery.isNotEmpty) {
                    final q = _searchQuery.toLowerCase();
                    final nameHit = item.sessionInfo.sessionName
                        .toLowerCase()
                        .contains(q);
                    final msgHit = item.msgSummary.rawMsg
                        .toLowerCase()
                        .contains(q);
                    return nameHit || msgHit;
                  }
                  return true;
                }).toList()
              : response;
          if (filtered.isEmpty) {
            return const SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.symmetric(vertical: 48, horizontal: 16),
                child: Center(child: Text('没有匹配的会话')),
              ),
            );
          }
          final divider = Divider(
            indent: isDesktopSplit ? 64 : 72,
            endIndent: 16,
            height: 0,
            color: Colors.grey.withValues(alpha: 0.1),
          );
          return SliverList.separated(
            itemCount: filtered.length,
            itemBuilder: (context, index) {
              if (!isDesktopSplit && index == response.length - 1) {
                _controller.onLoadMore();
              } else if (isDesktopSplit &&
                  filtered.isNotEmpty &&
                  index == filtered.length - 1 &&
                  _searchQuery.isEmpty &&
                  !_onlyUnread) {
                _controller.onLoadMore();
              }
              final item = filtered[index];
              final origIndex = isDesktopSplit ? response.indexOf(item) : index;
              return WhisperSessionItem(
                item: item,
                selected: isDesktopSplit && _isSessionSelected(item),
                onTapOverride: isDesktopSplit
                    ? () => _openSessionInPane(item)
                    : null,
                onSetTop: (isTop, id) =>
                    _controller.onSetTop(item, origIndex, isTop, id),
                onSetMute: (isMuted, talkerUid) =>
                    _controller.onSetMute(item, isMuted, talkerUid),
                onRemove: (talkerId) {
                  _controller.onRemove(origIndex, talkerId);
                  if (isDesktopSplit && _selectedTalkerId == talkerId) {
                    setState(() {
                      _paneKind = _PcMsgPaneKind.overview;
                      _selectedTalkerId = null;
                    });
                  }
                },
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

  Widget _buildTopItems(ThemeData theme, EdgeInsets padding) {
    return SliverPadding(
      padding: EdgeInsets.only(left: padding.left, right: padding.right),
      sliver: SliverToBoxAdapter(
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: List.generate(_controller.msgFeedTopItems.length, (index) {
            final item = _controller.msgFeedTopItems[index];
            return GestureDetector(
              behavior: HitTestBehavior.opaque,
              child: Padding(
                padding: const EdgeInsets.all(10),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.center,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Obx(
                      () {
                        final count = _controller.unreadCounts[index];
                        return Badge(
                          isLabelVisible: count > 0,
                          label: Text(" $count "),
                          alignment: Alignment.topRight,
                          child: Container(
                            width: 44,
                            height: 44,
                            decoration: BoxDecoration(
                              shape: .circle,
                              color: theme.colorScheme.onInverseSurface,
                            ),
                            child: DesignThemeIcon(
                              icon: item.icon,
                              size: 20,
                              color: theme.colorScheme.primary,
                            ),
                          ),
                        );
                      },
                    ),
                    const SizedBox(height: 6),
                    Text(
                      item.name,
                      style: const TextStyle(fontSize: 13),
                    ),
                  ],
                ),
              ),
              onTap: () {
                if (!item.enabled) {
                  SmartDialog.showToast('已禁用');
                  return;
                }
                _controller.unreadCounts[index] = 0;
                Get.toNamed(item.route);
              },
            );
          }),
        ),
      ),
    );
  }

  Future<void> _showNoticePollingDialog(BuildContext context) async {
    final service = MessageNoticeService.instance;
    var enabled = service.pollingEnabled.value;
    var interval = service.pollIntervalSeconds.value;
    await showDesignDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => DesignAlertDialog(
          titleIconRole: AppIconRole.notifications,
          title: const Text('实时消息通知与轮询'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DesignSwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('启用后台未读消息提醒'),
                subtitle: const Text('新回复/@/私信/赞到达时顶部弹窗提醒'),
                value: enabled,
                onChanged: (v) => setModalState(() => enabled = v),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  const Text('轮询间隔：'),
                  const Spacer(),
                  DropdownButton<int>(
                    value: interval,
                    items: const [
                      DropdownMenuItem(value: 20, child: Text('20 秒')),
                      DropdownMenuItem(value: 45, child: Text('45 秒')),
                      DropdownMenuItem(value: 60, child: Text('1 分钟')),
                      DropdownMenuItem(value: 180, child: Text('3 分钟')),
                      DropdownMenuItem(value: 300, child: Text('5 分钟')),
                    ],
                    onChanged: (v) {
                      if (v != null) setModalState(() => interval = v);
                    },
                  ),
                ],
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () {
                Navigator.pop(ctx);
                service.checkOnce(showToastAlert: true);
              },
              child: const Text('立即检测'),
            ),
            FilledButton(
              onPressed: () {
                service.updateConfig(enabled: enabled, intervalSec: interval);
                Navigator.pop(ctx);
                SmartDialog.showToast('通知设置已保存');
              },
              child: const Text('保存'),
            ),
          ],
        ),
      ),
    );
  }
}
