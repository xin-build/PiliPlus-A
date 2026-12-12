import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/http/reply.dart';
import 'package:PiliPlus/http/video.dart';
import 'package:PiliPlus/utils/app_theme_icons.dart';
import 'package:PiliPlus/utils/design_style.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

/// 通知页内置原位快捷回复底部弹出栏（无需跳出回复列表，对标 APK `IMDanmuReplyInputBar`）
class NotificationQuickReplySheet extends StatefulWidget {
  const NotificationQuickReplySheet({
    super.key,
    required this.oid,
    required this.replyType,
    required this.root,
    required this.parent,
    required this.targetUserName,
    this.previewText,
  });

  final int oid;
  final int replyType;
  final int root;
  final int parent;
  final String targetUserName;
  final String? previewText;

  static Future<bool?> show(
    BuildContext context, {
    required int oid,
    required int replyType,
    required int root,
    required int parent,
    required String targetUserName,
    String? previewText,
  }) {
    return showDesignBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => NotificationQuickReplySheet(
        oid: oid,
        replyType: replyType,
        root: root,
        parent: parent,
        targetUserName: targetUserName,
        previewText: previewText,
      ),
    );
  }

  @override
  State<NotificationQuickReplySheet> createState() =>
      _NotificationQuickReplySheetState();
}

class _NotificationQuickReplySheetState
    extends State<NotificationQuickReplySheet> {
  final TextEditingController _controller = TextEditingController();
  bool _sending = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final text = _controller.text.trim();
    if (text.isEmpty || _sending) return;
    setState(() => _sending = true);
    final res = await VideoHttp.replyAdd(
      type: widget.replyType,
      oid: widget.oid,
      root: widget.root > 0 ? widget.root : widget.parent,
      parent: widget.parent > 0 ? widget.parent : widget.root,
      message: text,
    );
    if (!mounted) return;
    setState(() => _sending = false);
    if (res is Success) {
      SmartDialog.showToast('回复发送成功');
      Get.back(result: true);
    } else {
      res.toast();
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final viewInsets = MediaQuery.viewInsetsOf(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 4, 16, 16 + viewInsets.bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '快捷回复 @${widget.targetUserName}',
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
          if (widget.previewText?.isNotEmpty == true) ...[
            const SizedBox(height: 6),
            Text(
              widget.previewText!,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.outline,
              ),
            ),
          ],
          const SizedBox(height: 12),
          TextField(
            controller: _controller,
            autofocus: true,
            minLines: 2,
            maxLines: 5,
            textInputAction: TextInputAction.send,
            onSubmitted: (_) => _send(),
            decoration: InputDecoration(
              hintText: '输入回复内容…',
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              const Spacer(),
              FilledButton.icon(
                onPressed: _sending ? null : _send,
                icon: _sending
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const DesignThemeIcon(role: AppIconRole.send, size: 18),
                label: const Text('发送回复'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// 通知页快捷点赞辅助函数
Future<void> quickLikeReplyFromNotice({
  required int oid,
  required int rpid,
  required int type,
}) async {
  if (oid <= 0 || rpid <= 0) {
    SmartDialog.showToast('缺少目标评论 ID，请点击卡片进入原页面操作');
    return;
  }
  final res = await ReplyHttp.likeReply(
    type: type,
    oid: oid,
    rpid: rpid,
    action: 1,
  );
  if (res.isSuccess) {
    SmartDialog.showToast('已点赞该评论');
  } else {
    res.toast();
  }
}
