import 'dart:async';
import 'dart:io' show File;

import 'package:PiliPlus/common/assets.dart';
import 'package:PiliPlus/common/widgets/dialog/report.dart';
import 'package:PiliPlus/common/widgets/flutter/chat_list_view.dart';
import 'package:PiliPlus/common/widgets/flutter/text_field/text_field.dart';
import 'package:PiliPlus/common/widgets/image/network_img_layer.dart';
import 'package:PiliPlus/common/widgets/loading_widget/loading_widget.dart';
import 'package:PiliPlus/common/widgets/multitask/mini_window_route_scope.dart';
import 'package:PiliPlus/common/widgets/scaffold/simple_scaffold.dart';
import 'package:PiliPlus/common/widgets/scroll_physics.dart'
    show platformAlwaysClampingPhysics;
import 'package:PiliPlus/grpc/bilibili/im/type.pb.dart' show Msg;
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/http/msg.dart';
import 'package:PiliPlus/models/common/image_type.dart';
import 'package:PiliPlus/common/widgets/ai_account_badge.dart';
import 'package:PiliPlus/pages/common/publish/common_rich_text_pub_page.dart';
import 'package:PiliPlus/pages/emote/view.dart';
import 'package:PiliPlus/pages/msg_feed_top/widgets/embedded_msg_pane_header.dart';
import 'package:PiliPlus/pages/whisper_detail/controller.dart';
import 'package:PiliPlus/pages/whisper_detail/widget/chat_item.dart';
import 'package:PiliPlus/pages/whisper_link_setting/view.dart';
import 'package:PiliPlus/router/app_page.dart';
import 'package:PiliPlus/services/ai_account_flag_service.dart';
import 'package:PiliPlus/utils/app_theme_icons.dart';
import 'package:PiliPlus/utils/design_style.dart';
import 'package:PiliPlus/utils/extension/file_ext.dart';
import 'package:PiliPlus/utils/extension/num_ext.dart';
import 'package:PiliPlus/utils/feed_back.dart';
import 'package:PiliPlus/utils/page_utils.dart';
import 'package:PiliPlus/utils/platform_utils.dart';
import 'package:PiliPlus/utils/utils.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart' hide TextField;
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:image_picker/image_picker.dart';
import 'package:mime/mime.dart';

const _kMaxExtent = 625.0;
const _kConstraints = BoxConstraints(maxWidth: _kMaxExtent);

class WhisperDetailPage extends CommonRichTextPubPage {
  const WhisperDetailPage({
    super.key,
    super.autofocus = false,
    this.embedded = false,
  });

  final bool embedded;

  @override
  State<WhisperDetailPage> createState() => _WhisperDetailPageState();
}

class _WhisperDetailPageState
    extends CommonRichTextPubPageState<WhisperDetailPage> {
  late final WhisperDetailController _whisperDetailController;

  @override
  void initState() {
    super.initState();
    final talkerId = RouteScope.parametersOf(context)['talkerId'];
    _whisperDetailController = RouteScope.putScoped(
      context,
      WhisperDetailController.new,
      baseTag: Utils.makeHeroTag(talkerId),
    );
  }

  @override
  Widget build(BuildContext context) {
    final padding = MediaQuery.viewPaddingOf(context);
    final tokens = AppDesign.of(context);
    final cs = theme.colorScheme;
    final Color containerColor = tokens.isMaterial
        ? ElevationOverlay.colorWithOverlay(cs.surface, theme.hoverColor, 1)
        : tokens.cardColor;

    final peerMid = _whisperDetailController.mid ?? _whisperDetailController.talkerId;
    if (peerMid > 0) {
      final flagSvc = AiAccountFlagService.instance;
      flagSvc.recordProfileSnippet(mid: peerMid, name: _whisperDetailController.name);
      if (flagSvc.isAutoProbeEnabled) {
        Future.microtask(() => flagSvc.scheduleProbe(peerMid));
      }
    }

    final titleWidget = DesignInteractive(
      borderRadius: BorderRadius.circular(tokens.controlRadius),
      onTap: () {
        if (_whisperDetailController.mid != null) {
          feedBack();
          Get.toNamed('/member?mid=${_whisperDetailController.mid}');
        }
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            NetworkImgLayer(
              width: 34,
              height: 34,
              type: ImageType.avatar,
              src: _whisperDetailController.face,
            ),
            const SizedBox(width: 8),
            Flexible(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(
                        child: Text(
                          _whisperDetailController.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            height: 1.1,
                            fontSize: 15.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      if (peerMid > 0 && AiAccountFlagService.instance.isEnabled)
                        ValueListenableBuilder<AiAccountFlagInfo?>(
                          valueListenable:
                              AiAccountFlagService.instance.listenableFor(peerMid),
                          builder: (_, info, _) {
                            if (info == null || !info.isAnyAiFlag) {
                              return const SizedBox.shrink();
                            }
                            return Padding(
                              padding: const EdgeInsets.only(left: 6),
                              child: AiAccountBadge(compact: true, flag: info),
                            );
                          },
                        ),
                    ],
                  ),
                  if (_whisperDetailController.mid != null)
                    Text(
                      'UID ${_whisperDetailController.mid} · 点击查看主页',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11,
                        color: cs.onSurfaceVariant.withValues(alpha: 0.78),
                      ),
                    ),
                ],
              ),
            ),
            if (_whisperDetailController.isLive) ...[
              const SizedBox(width: 10),
              Image.asset(
                Assets.livingRect,
                height: 16,
                cacheHeight: 16.cacheSize(context),
                filterQuality: FilterQuality.low,
              ),
            ],
          ],
        ),
      ),
    );
    final actionWidgets = <Widget>[
      DesignIconTile(
        tooltip: '消息设置',
        onTap: () => pushPage(
          WhisperLinkSettingPage(
            talkerUid: _whisperDetailController.talkerId,
          ),
        ),
        icon: DesignThemeIcon(
          role: AppIconRole.settings,
          size: 19,
          color: cs.onSurfaceVariant.withValues(alpha: 0.85),
        ),
      ),
    ];
    final chatBody = Padding(
      padding: widget.embedded
          ? EdgeInsets.zero
          : EdgeInsets.only(left: padding.left, right: padding.right),
      child: Column(
        children: [
          Expanded(
            child: Listener(
              onPointerDown: hidePanel,
              behavior: .opaque,
              child: Obx(
                () => _buildBody(_whisperDetailController.loadingState.value),
              ),
            ),
          ),
          if (_whisperDetailController.mid != null) ...[
            ConstrainedBox(
              constraints: _kConstraints,
              child: _buildInputView(containerColor),
            ),
            ConstrainedBox(
              constraints: _kConstraints,
              child: buildPanelContainer(containerColor),
            ),
          ] else
            SizedBox(height: widget.embedded ? 8 : padding.bottom),
        ],
      ),
    );
    if (widget.embedded) {
      return EmbeddedMsgPaneShell(
        title: titleWidget,
        actions: actionWidgets,
        child: chatBody,
      );
    }
    return SimpleScaffold(
      appBar: AppBar(
        title: titleWidget,
        actions: [...actionWidgets, const SizedBox(width: 5)],
      ),
      body: chatBody,
    );
  }

  Widget _buildBody(LoadingState<List<Msg>?> loadingState) {
    return switch (loadingState) {
      Loading() => m3eLoading,
      Success(:final response) =>
        response != null && response.isNotEmpty
            ? ChatListView.separated(
                maxExtent: _kMaxExtent,
                itemCount: response.length,
                padding: const .all(kChatListPadding),
                physics: platformAlwaysClampingPhysics,
                controller: _whisperDetailController.scrollController,
                itemBuilder: (context, int index) {
                  if (index == response.length - 1) {
                    _whisperDetailController.onLoadMore();
                  }
                  final item = response[index];
                  final isOwner =
                      item.senderUid.toInt() ==
                      _whisperDetailController.account.mid;
                  final showTime = index == response.length - 1 ||
                      (item.timestamp.toInt() -
                                  response[index + 1].timestamp.toInt())
                              .abs() >=
                          300;
                  return ChatItem(
                    item: item,
                    eInfos: _whisperDetailController.eInfos,
                    showTimeHeader: showTime,
                    onLongPress: () => onLongPress(index, item, isOwner),
                    onSecondaryTapUp: PlatformUtils.isDesktop
                        ? (e) =>
                              _showMenu(e.globalPosition, index, item, isOwner)
                        : null,
                    isOwner: isOwner,
                  );
                },
                separatorBuilder: (context, index) =>
                    const SizedBox(height: 6),
              )
            : scrollErrorWidget(onReload: _whisperDetailController.onReload),
      Error(:final errMsg) => scrollErrorWidget(
        errMsg: errMsg,
        onReload: _whisperDetailController.onReload,
      ),
    };
  }

  void _showMenu(Offset offset, int index, Msg item, bool isOwner) {
    showMenu(
      context: context,
      position: PageUtils.menuPosition(offset),
      items: [
        if (isOwner)
          PopupMenuItem(
            height: 42,
            onTap: () => _whisperDetailController.sendMsg(
              message: '${item.msgKey}',
              onClearText: editController.clear,
              msgType: .EN_MSG_TYPE_DRAW_BACK,
              index: index,
            ),
            child: const Text('撤回', style: TextStyle(fontSize: 14)),
          )
        else
          PopupMenuItem(
            height: 42,
            onTap: () => onReport(item),
            child: const Text('举报', style: TextStyle(fontSize: 14)),
          ),
      ],
    );
  }

  void onReport(Msg item) {
    autoWrapReportDialog(
      context,
      ReportOptions.imMsgReport,
      (reasonType, reasonDesc, banUid) => _whisperDetailController.onReport(
        item,
        reasonType,
        reasonDesc ?? ReportOptions.imMsgReport['']![reasonType]!,
      ),
    );
  }

  void onLongPress(int index, Msg item, bool isOwner) {
    Feedback.forLongPress(context);
    showDesignDialog(
      context: context,
      builder: (context) => DesignAlertDialog(
        titleIconRole: AppIconRole.message,
        contentPadding: const EdgeInsets.symmetric(vertical: 12),
        content: isOwner
            ? ListTile(
                onTap: () {
                  Get.back();
                  _whisperDetailController.sendMsg(
                    message: '${item.msgKey}',
                    onClearText: editController.clear,
                    msgType: .EN_MSG_TYPE_DRAW_BACK,
                    index: index,
                  );
                },
                dense: true,
                title: const Text('撤回', style: TextStyle(fontSize: 14)),
              )
            : ListTile(
                onTap: () {
                  Get.back();
                  onReport(item);
                },
                dense: true,
                title: const Text('举报', style: TextStyle(fontSize: 14)),
              ),
      ),
    );
  }

  Future<void> _pickAndSendImage() async {
    try {
      final pickedFile = await imagePicker.pickImage(
        source: ImageSource.gallery,
        imageQuality: 100,
        requestFullMetadata: false,
      );
      if (pickedFile != null) {
        final path = pickedFile.path;
        SmartDialog.showLoading(msg: '正在上传图片');
        final result = await MsgHttp.uploadBfs(
          path: path,
          biz: 'im',
        );
        if (result case Success(:final response)) {
          final mimeType =
              lookupMimeType(path)?.split('/').elementAtOrNull(1) ?? 'jpg';
          final picMsg = {
            'url': response.imageUrl,
            'height': response.imageHeight,
            'width': response.imageWidth,
            'imageType': mimeType,
            'original': 1,
            'size': response.imgSize,
          };
          SmartDialog.showLoading(msg: '正在发送');
          await _whisperDetailController
              .sendMsg(
                picMsg: picMsg,
                onClearText: editController.clear,
              )
              .whenComplete(() {
                if (PlatformUtils.isMobile) {
                  File(path).tryDel();
                }
              });
        } else {
          SmartDialog.dismiss();
          result.toast();
          return;
        }
      }
    } catch (e) {
      SmartDialog.showToast(e.toString());
    }
  }

  void _sendCurrentText() {
    if (!enablePublish.value) return;
    _whisperDetailController.sendMsg(
      message: editController.rawText,
      onClearText: () {
        editController.clear();
        enablePublish.value = false;
      },
    );
  }

  Widget _buildInputView(Color containerColor) {
    final tokens = AppDesign.of(context);
    final cs = theme.colorScheme;
    final radius = tokens.isFluent ? 6.0 : (tokens.isMiuix ? 16.0 : 20.0);
    return Container(
      margin: EdgeInsets.fromLTRB(8, 2, 8, PlatformUtils.isDesktop ? 8 : 4),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
      decoration: ShapeDecoration(
        color: containerColor,
        shape: tokens.useSquircle
            ? RoundedSuperellipseBorder(
                borderRadius: BorderRadius.all(Radius.circular(radius)),
                side: BorderSide(color: tokens.hairlineColor),
              )
            : RoundedRectangleBorder(
                borderRadius: BorderRadius.all(Radius.circular(radius)),
                side: BorderSide(color: tokens.hairlineColor),
              ),
        shadows: (tokens.isFluent || tokens.isMiuix)
            ? null
            : [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.06),
                  blurRadius: 10,
                  offset: const Offset(0, 2),
                ),
              ],
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Obx(() {
            final emojiOpen = panelType.value == .emoji;
            return DesignIconTile(
              tooltip: '表情',
              filled: emojiOpen,
              onTap: () => updatePanelType(emojiOpen ? .keyboard : .emoji),
              icon: DesignThemeIcon(
                role: AppIconRole.emoji,
                selected: emojiOpen,
                size: 20,
                color: emojiOpen ? cs.primary : cs.onSurfaceVariant,
              ),
            );
          }),
          DesignIconTile(
            tooltip: '发送图片',
            onTap: _pickAndSendImage,
            icon: DesignThemeIcon(
              role: AppIconRole.image,
              size: 20,
              color: cs.onSurfaceVariant,
            ),
          ),
          const SizedBox(width: 4),
          Expanded(
            child: Focus(
              onKeyEvent: PlatformUtils.isDesktop
                  ? (_, event) {
                      if (event is KeyDownEvent &&
                          (event.logicalKey == LogicalKeyboardKey.enter ||
                              event.logicalKey == LogicalKeyboardKey.numpadEnter)) {
                        final shift = HardwareKeyboard.instance.isShiftPressed;
                        final ctrl = HardwareKeyboard.instance.isControlPressed;
                        if (!shift && !ctrl) {
                          _sendCurrentText();
                          return KeyEventResult.handled;
                        }
                      }
                      return KeyEventResult.ignored;
                    }
                  : null,
              child: RichTextField(
                key: key,
                focusNode: focusNode,
                controller: editController,
                minLines: 1,
                maxLines: 5,
                onChanged: onChanged,
                onSubmitted: onSubmitted,
                textInputAction: PlatformUtils.isDesktop
                    ? TextInputAction.send
                    : TextInputAction.newline,
                decoration: InputDecoration(
                  isDense: true,
                  filled: true,
                  hintText: PlatformUtils.isDesktop
                      ? '发个消息聊聊呗 (Enter 发送 · Shift+Enter 换行)...'
                      : '发个消息聊聊呗~',
                  fillColor: tokens.elevatedFillColor.withValues(alpha: 0.65),
                  border: OutlineInputBorder(
                    borderSide: BorderSide.none,
                    borderRadius: BorderRadius.all(
                      Radius.circular(tokens.controlRadius),
                    ),
                    gapPadding: 0,
                  ),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 9,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 6),
          Obx(() {
            final ready = enablePublish.value;
            return FilledButton.tonalIcon(
              style: FilledButton.styleFrom(
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                backgroundColor: ready ? cs.primary : null,
                foregroundColor: ready ? cs.onPrimary : cs.outline,
              ),
              onPressed: ready ? _sendCurrentText : null,
              icon: DesignThemeIcon(
                role: AppIconRole.send,
                selected: ready,
                size: 16,
                color: ready ? cs.onPrimary : cs.outline,
              ),
              label: const Text('发送', style: TextStyle(fontSize: 13)),
            );
          }),
        ],
      ),
    );
  }

  @override
  Widget? get customPanel => EmotePanel(onChoose: onChooseEmote);

  @override
  Future<void> onCustomPublish({List? pictures}) {
    throw UnimplementedError();
  }

  @override
  Future<void>? onMention([bool fromClick = false]) => null;

  @override
  void onSave() {}
}
