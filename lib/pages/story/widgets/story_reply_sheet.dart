import 'package:PiliPlus/common/skeleton/video_reply.dart';
import 'package:PiliPlus/common/sliver_single_child_delegate.dart';
import 'package:PiliPlus/common/widgets/flutter/refresh_indicator.dart';
import 'package:PiliPlus/common/widgets/loading_widget/http_error.dart';
import 'package:PiliPlus/grpc/bilibili/main/community/reply/v1.pb.dart'
    show MainListReply, ReplyInfo;
import 'package:PiliPlus/grpc/reply.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/http/video.dart';
import 'package:PiliPlus/models/common/reply/reply_sort_type.dart';
import 'package:PiliPlus/pages/common/reply/fold/reply_fold_mixin.dart';
import 'package:PiliPlus/pages/common/reply/reply_controller.dart';
import 'package:PiliPlus/pages/common/reply/vote/reply_vote_item.dart';
import 'package:PiliPlus/pages/common/reply/vote/reply_vote_mixin.dart';
import 'package:PiliPlus/pages/video/reply/widgets/reply_item_grpc.dart';
import 'package:PiliPlus/pages/video/reply_reply/view.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/app_theme_icons.dart';
import 'package:PiliPlus/utils/feed_back.dart';
import 'package:PiliPlus/utils/design_style.dart';
import 'package:PiliPlus/utils/id_utils.dart';
import 'package:fixnum/fixnum.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

/// 短视频评论控制器（复用 PiliPlus 完整 gRPC 评论引擎：热评/最新切换、分页游标防重、楼中楼、赞踩、富文本发表）
class StoryReplyController extends ReplyController<MainListReply>
    with
        ReplyVoteMixin,
        GetSingleTickerProviderStateMixin,
        BaseReplyFoldMixin<MainListReply>,
        ReplyFoldMixin {
  StoryReplyController({
    required int aid,
    String bvid = '',
    int ownerMid = 0,
    this.onCountSynced,
    bool autoLoad = true,
  }) : _aid = aid,
       _bvid = bvid,
       _autoLoad = autoLoad {
    if (ownerMid > 0) {
      upMid = Int64(ownerMid);
    }
  }

  int _aid;
  String _bvid;
  final bool _autoLoad;
  final ValueChanged<int>? onCountSynced;

  final RxBool isSendingInline = false.obs;
  final Rxn<ReplyInfo> inlineReplyTarget = Rxn<ReplyInfo>();
  final Rxn<ReplyInfo> activeSubReplyRoot = Rxn<ReplyInfo>();
  final RxnInt activeSubReplyTargetId = RxnInt();

  @override
  int get oid => _aid;

  @override
  int get replyType => 1;

  @override
  dynamic get sourceId => _bvid.isNotEmpty ? _bvid : IdUtils.av2bv(_aid);

  @override
  void onInit() {
    super.onInit();
    if (_autoLoad && _aid > 0) {
      queryData();
    }
  }

  /// 桌面端右侧常驻评论抽屉跟随短视频流切换视频时平滑切换目标稿件
  Future<void> switchSubject({
    required int aid,
    String bvid = '',
    int ownerMid = 0,
  }) async {
    if (_aid == aid && loadingState.value is! Loading) return;
    _aid = aid;
    _bvid = bvid;
    upMid = ownerMid > 0 ? Int64(ownerMid) : null;
    nextOffset = null;
    subjectControl = null;
    foldCard = null;
    voteCard = null;
    inlineReplyTarget.value = null;
    activeSubReplyRoot.value = null;
    activeSubReplyTargetId.value = null;
    page = 1;
    isEnd = false;
    isLoading = false;
    count.value = -1;
    loadingState.value = LoadingState<List<ReplyInfo>?>.loading();
    if (aid > 0) {
      await refreshQueryData();
    }
  }

  @override
  bool customHandleResponse(bool isRefresh, Success<MainListReply> response) {
    final res = super.customHandleResponse(isRefresh, response);
    if (count.value >= 0) {
      onCountSynced?.call(count.value);
    }
    return res;
  }

  @override
  Future<LoadingState<MainListReply>> customGetData() {
    if (_aid <= 0) {
      return Future.value(const Error('暂无有效视频 AID'));
    }
    return ReplyGrpc.mainList(
      oid: oid,
      rpid: rootRpId,
      type: replyType,
      mode: mode,
      offset: nextOffset,
    );
  }

  /// 快捷行内发送评论/回复（PC 回车直发），无需打断观影
  Future<bool> quickSendReply(String rawText) async {
    if (!Accounts.main.isLogin) {
      SmartDialog.showToast('请先登录后再发表评论');
      return false;
    }
    final text = rawText.trim();
    if (text.isEmpty || isSendingInline.value) return false;
    final (bool inputDisable, _) = replyHint;
    if (inputDisable) return false;

    final target = inlineReplyTarget.value;
    isSendingInline.value = true;
    try {
      final res = await VideoHttp.replyAdd(
        type: 1,
        oid: _aid,
        message: text,
        root: target?.id.toInt(),
        parent: target?.id.toInt(),
      );
      if (isClosed) return false;
      if (res case Success(:final response)) {
        inlineReplyTarget.value = null;
        if (response != null) {
          if (loadingState.value case Success(response: final list?)) {
            if (target == null) {
              list.insert(hasUpTop && list.isNotEmpty ? 1 : 0, response);
            } else {
              target
                ..count += 1
                ..replies.add(response);
            }
            loadingState.refresh();
          } else {
            loadingState.value = Success([response]);
          }
          if (count.value >= 0) {
            count.value += 1;
            onCountSynced?.call(count.value);
          }
          if (enableCommAntifraud) {
            onCheckReply(response, isManual: false);
          }
        }
        SmartDialog.showToast('发送成功');
        return true;
      } else {
        res.toast();
        return false;
      }
    } finally {
      if (!isClosed) {
        isSendingInline.value = false;
      }
    }
  }

  void openRichComposer(ReplyInfo? replyItem) {
    if (Get.key.currentState == null) {
      inlineReplyTarget.value = replyItem;
      return;
    }
    onReply(
      replyItem,
      oid: replyItem == null ? _aid : null,
      replyType: 1,
    );
  }
}

/// 可同时嵌入「PC 右侧常驻抽屉」与「移动端半屏弹窗」的完整短视频评论组件
class StoryReplyPanel extends StatefulWidget {
  const StoryReplyPanel({
    super.key,
    required this.controller,
    required this.heroTag,
    this.isSidePanel = false,
    this.onClose,
  });

  final StoryReplyController controller;
  final String heroTag;
  final bool isSidePanel;
  final VoidCallback? onClose;

  @override
  State<StoryReplyPanel> createState() => _StoryReplyPanelState();
}

class _StoryReplyPanelState extends State<StoryReplyPanel> {
  final TextEditingController _inputCtr = TextEditingController();
  final FocusNode _inputFocus = FocusNode();

  StoryReplyController get _ctr => widget.controller;

  @override
  void initState() {
    super.initState();
    _ctr.didChangeDependencies(context);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _ctr.didChangeDependencies(context);
  }

  @override
  void dispose() {
    _inputCtr.dispose();
    _inputFocus.dispose();
    super.dispose();
  }

  Future<void> _submitInline() async {
    final text = _inputCtr.text.trim();
    if (text.isEmpty) return;
    final ok = await _ctr.quickSendReply(text);
    if (ok && mounted) {
      _inputCtr.clear();
    }
  }

  void _openSubReplies(ReplyInfo rootReply, int? secondId) {
    if (widget.isSidePanel) {
      _ctr.activeSubReplyRoot.value = rootReply;
      _ctr.activeSubReplyTargetId.value = secondId;
      return;
    }
    showDesignBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => FractionallySizedBox(
        heightFactor: 0.82,
        child: VideoReplyReplyPanel(
          id: secondId,
          oid: rootReply.oid.toInt(),
          rpid: rootReply.id.toInt(),
          firstFloor: rootReply.replyControl.isNote ? null : rootReply,
          replyType: 1,
          isVideoDetail: false,
          isNested: false,
          upMid: _ctr.upMid,
        ),
      ),
    );
  }

  bool _onScrollNotification(ScrollNotification notification) {
    if (notification.metrics.axis != Axis.vertical) return false;
    if (notification.metrics.extentAfter < 260 &&
        !_ctr.isLoading &&
        !_ctr.isEnd) {
      _ctr.onLoadMore();
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final tokens = AppDesign.of(context);

    return Obx(() {
      final subRoot = widget.isSidePanel ? _ctr.activeSubReplyRoot.value : null;
      if (subRoot != null) {
        return Column(
          children: [
            Container(
              height: 46,
              padding: const EdgeInsets.symmetric(horizontal: 8),
              decoration: BoxDecoration(
                color: tokens.cardColor,
                border: Border(
                  bottom: BorderSide(color: tokens.hairlineColor),
                ),
              ),
              child: Row(
                children: [
                  IconButton(
                    tooltip: '返回评论列表',
                    onPressed: () {
                      _ctr.activeSubReplyRoot.value = null;
                      _ctr.activeSubReplyTargetId.value = null;
                    },
                    icon: const DesignThemeIcon(
                      role: AppIconRole.back,
                      size: 20,
                    ),
                  ),
                  Text(
                    '回复详情 (${subRoot.count})',
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const Spacer(),
                  if (widget.onClose != null)
                    IconButton(
                      tooltip: '关闭面板',
                      onPressed: widget.onClose,
                      icon: const DesignThemeIcon(
                        role: AppIconRole.close,
                        size: 20,
                      ),
                    ),
                ],
              ),
            ),
            Expanded(
              child: VideoReplyReplyPanel(
                key: ValueKey('story_sub_${subRoot.id}'),
                enableSlide: false,
                id: _ctr.activeSubReplyTargetId.value,
                oid: subRoot.oid.toInt(),
                rpid: subRoot.id.toInt(),
                firstFloor: subRoot.replyControl.isNote ? null : subRoot,
                replyType: 1,
                isVideoDetail: false,
                isNested: false,
                upMid: _ctr.upMid,
              ),
            ),
          ],
        );
      }

      return Column(
        children: [
          _buildHeader(theme, cs, tokens),
          Divider(height: 1, color: tokens.hairlineColor),
          Expanded(
            child: NotificationListener<ScrollNotification>(
              onNotification: _onScrollNotification,
              child: refreshIndicator(
                onRefresh: _ctr.onRefresh,
                child: CustomScrollView(
                  controller: _ctr.scrollController,
                  physics: const AlwaysScrollableScrollPhysics(),
                  slivers: [
                    Obx(() => _buildReplySliver(cs)),
                  ],
                ),
              ),
            ),
          ),
          _buildComposer(theme, cs),
        ],
      );
    });
  }

  Widget _buildHeader(
    ThemeData theme,
    ColorScheme cs,
    AppDesignTokens tokens,
  ) {
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 8, 8, 8),
      color: widget.isSidePanel ? tokens.cardColor : Colors.transparent,
      child: Obx(() {
        final sort = _ctr.sortType.value;
        final totalCount = _ctr.count.value;
        return Row(
          children: [
            Text(
              totalCount >= 0 ? '评论 ($totalCount)' : '评论区',
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(width: 8),
            DesignActionChip(
              label: Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 5,
                children: [
                  DesignThemeIcon(
                    role: AppIconRole.sort,
                    icon: Icons.sort_rounded,
                    size: 15,
                    color: cs.primary,
                  ),
                  Text(
                    sort == ReplySortType.time ? '按最新' : '按热度',
                    style: const TextStyle(fontSize: 12),
                  ),
                ],
              ),
              onPressed: _ctr.queryBySort,
            ),
            const Spacer(),
            IconButton(
              tooltip: '使用表情包/图片完整发表',
              visualDensity: VisualDensity.compact,
              onPressed: () {
                feedBack();
                _ctr.openRichComposer(null);
              },
              icon: DesignThemeIcon.adapt(
                const Icon(Icons.add_comment_outlined, size: 19),
              ),
            ),
            IconButton(
              tooltip: '刷新评论',
              visualDensity: VisualDensity.compact,
              onPressed: _ctr.onRefresh,
              icon: const DesignThemeIcon(role: AppIconRole.refresh, size: 19),
            ),
            if (widget.onClose != null)
              IconButton(
                tooltip: '收起',
                visualDensity: VisualDensity.compact,
                onPressed: widget.onClose,
                icon: const DesignThemeIcon(role: AppIconRole.close, size: 20),
              ),
          ],
        );
      }),
    );
  }

  Widget _buildReplySliver(ColorScheme cs) {
    final loadingState = _ctr.loadingState.value;
    switch (loadingState) {
      case Loading():
        return const SliverPrototypeExtentList(
          prototypeItem: VideoReplySkeleton(),
          delegate: SliverSingleChildDelegate(
            count: 5,
            child: VideoReplySkeleton(),
          ),
        );
      case Success(:final response):
        if (response == null || response.isEmpty) {
          return SliverFillRemaining(
            hasScrollBody: false,
            child: HttpError(
              isSliver: false,
              errMsg: '还没有评论，快来抢沙发',
              onReload: _ctr.onReload,
            ),
          );
        }
        final voteCard = _ctr.voteCard;
        final hasVote = voteCard != null;
        final itemCount = response.length + 1 + (hasVote ? 1 : 0);
        return SliverList.builder(
          itemCount: itemCount,
          itemBuilder: (context, index) {
            var itemIndex = index;
            if (hasVote) {
              if (itemIndex == 0) {
                return buildVoteCard(context, cs, voteCard);
              }
              itemIndex--;
            }
            if (itemIndex == response.length) {
              return _buildSafeFooter(cs);
            }
            final item = response[itemIndex];
            return ReplyItemGrpc(
              replyItem: item,
              replyLevel: 1,
              replyReply: (root, id) => _openSubReplies(root, id),
              onReply: (replyItem) {
                _ctr.inlineReplyTarget.value = replyItem;
                _inputFocus.requestFocus();
              },
              onDelete: (deletedItem, subIndex) =>
                  _ctr.onRemove(itemIndex, deletedItem, subIndex),
              upMid: _ctr.upMid,
              getTag: () => widget.heroTag,
              onCheckReply: _ctr.onCheckReply,
              onToggleTop: (target) =>
                  _ctr.onToggleTop(target, itemIndex, _ctr.oid, 1),
            );
          },
        );
      case Error(:final errMsg):
        return SliverFillRemaining(
          hasScrollBody: false,
          child: HttpError(
            isSliver: false,
            errMsg: errMsg ?? '评论加载失败',
            onReload: _ctr.onReload,
          ),
        );
    }
  }

  Widget _buildSafeFooter(ColorScheme cs) {
    final fold = _ctr.foldCard;
    if (fold != null) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 14),
        child: Center(
          child: TextButton(
            onPressed: _ctr.loadFoldList,
            child: Text(
              fold.bottomText,
              style: TextStyle(fontSize: 12, color: cs.outline),
            ),
          ),
        ),
      );
    }
    if (_ctr.isEnd) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 18),
        child: Center(
          child: Text(
            '— 已加载全部评论 —',
            style: TextStyle(fontSize: 12, color: cs.outline),
          ),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 16),
      child: Center(
        child: TextButton.icon(
          onPressed: _ctr.onLoadMore,
          icon: const DesignThemeIcon(role: AppIconRole.chevronDown, size: 18),
          label: const Text('加载更多评论', style: TextStyle(fontSize: 12)),
        ),
      ),
    );
  }

  Widget _buildComposer(ThemeData theme, ColorScheme cs) {
    final tokens = AppDesign.of(context);
    final inputRadius = BorderRadius.circular(
      tokens.isFluent ? 6.0 : (tokens.isMiuix ? 14.0 : 20.0),
    );
    final viewInsets = MediaQuery.viewInsetsOf(context);
    return Container(
      padding: EdgeInsets.fromLTRB(
        12,
        8,
        12,
        (widget.isSidePanel ? 12 : 12 + viewInsets.bottom),
      ),
      decoration: BoxDecoration(
        color: tokens.cardColor,
        border: Border(
          top: BorderSide(color: tokens.hairlineColor),
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Obx(() {
            final target = _ctr.inlineReplyTarget.value;
            if (target == null) return const SizedBox.shrink();
            return Container(
              margin: const EdgeInsets.only(bottom: 6),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: cs.secondaryContainer.withValues(alpha: 0.55),
                borderRadius: BorderRadius.circular(tokens.controlRadius),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '回复 @${target.member.name}: ${target.content.message}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: cs.onSecondaryContainer,
                      ),
                    ),
                  ),
                  GestureDetector(
                    onTap: () => _ctr.inlineReplyTarget.value = null,
                    child: const DesignThemeIcon(
                      role: AppIconRole.close,
                      size: 16,
                    ),
                  ),
                ],
              ),
            );
          }),
          Row(
            children: [
              IconButton(
                tooltip: '打开表情与图片评论编辑器',
                visualDensity: VisualDensity.compact,
                onPressed: () =>
                    _ctr.openRichComposer(_ctr.inlineReplyTarget.value),
                icon: DesignThemeIcon(
                  role: AppIconRole.emoji,
                  color: cs.onSurfaceVariant,
                  size: 20,
                ),
              ),
              Expanded(
                child: TextField(
                  controller: _inputCtr,
                  focusNode: _inputFocus,
                  textInputAction: TextInputAction.send,
                  onSubmitted: (_) => _submitInline(),
                  decoration: InputDecoration(
                    hintText: _ctr.inlineReplyTarget.value == null
                        ? '发条友善的评论…'
                        : '输入回复内容…',
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 9,
                    ),
                    filled: true,
                    fillColor: tokens.elevatedFillColor,
                    border: OutlineInputBorder(
                      borderRadius: inputRadius,
                      borderSide: tokens.isMaterial
                          ? BorderSide.none
                          : BorderSide(color: tokens.hairlineColor),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: inputRadius,
                      borderSide: tokens.isMaterial
                          ? BorderSide.none
                          : BorderSide(color: tokens.hairlineColor),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: inputRadius,
                      borderSide: BorderSide(color: cs.primary, width: 1.2),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Obx(() {
                final sending = _ctr.isSendingInline.value;
                return IconButton.filled(
                  tooltip: '发送评论',
                  onPressed: sending ? null : _submitInline,
                  icon: sending
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const DesignThemeIcon(role: AppIconRole.send, size: 18),
                );
              }),
            ],
          ),
        ],
      ),
    );
  }
}

/// 移动端/窄屏半屏评论区弹窗
class StoryReplySheet {
  static Future<void> show(
    BuildContext context, {
    required int aid,
    required String title,
    String bvid = '',
    int ownerMid = 0,
    ValueChanged<int>? onCountSynced,
  }) async {
    final tag = 'story_reply_sheet_${aid}_${DateTime.now().microsecondsSinceEpoch}';
    final ctr = Get.put(
      StoryReplyController(
        aid: aid,
        bvid: bvid,
        ownerMid: ownerMid,
        onCountSynced: onCountSynced,
      ),
      tag: tag,
    );
    try {
      await showDesignBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        builder: (_) => FractionallySizedBox(
          heightFactor: 0.78,
          child: StoryReplyPanel(
            controller: ctr,
            heroTag: tag,
            isSidePanel: false,
          ),
        ),
      );
    } finally {
      if (Get.isRegistered<StoryReplyController>(tag: tag)) {
        Get.delete<StoryReplyController>(tag: tag);
      }
    }
  }
}
