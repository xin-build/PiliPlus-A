import 'package:PiliPlus/utils/design_style.dart';
import 'package:material_ui/material_ui.dart';

/// PC 消息右侧分栏通用顶栏与内容宽屏收敛包装
class EmbeddedMsgPaneShell extends StatelessWidget {
  const EmbeddedMsgPaneShell({
    super.key,
    required this.title,
    this.leading,
    this.actions = const [],
    required this.child,
    this.maxBodyWidth,
  });

  final Widget title;
  final Widget? leading;
  final List<Widget> actions;
  final Widget child;
  final double? maxBodyWidth;

  @override
  Widget build(BuildContext context) {
    final tokens = AppDesign.of(context);
    final cs = Theme.of(context).colorScheme;
    final body = maxBodyWidth != null
        ? Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: maxBodyWidth!),
              child: child,
            ),
          )
        : child;
    return DecoratedBox(
      decoration: BoxDecoration(color: tokens.canvasColor),
      child: Column(
        children: [
          Container(
            height: 54,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            decoration: BoxDecoration(
              color: tokens.cardColor.withValues(alpha: 0.72),
              border: Border(
                bottom: BorderSide(
                  color: tokens.isMaterial
                      ? cs.outlineVariant.withValues(alpha: 0.25)
                      : tokens.hairlineColor,
                ),
              ),
            ),
            child: Row(
              children: [
                if (leading != null) ...[
                  leading!,
                  const SizedBox(width: 6),
                ],
                Expanded(
                  child: DefaultTextStyle.merge(
                    style: TextStyle(
                      fontSize: 15.5,
                      fontWeight: FontWeight.w600,
                      color: cs.onSurface,
                    ),
                    child: title,
                  ),
                ),
                ...actions,
              ],
            ),
          ),
          Expanded(child: body),
        ],
      ),
    );
  }
}

/// 在宽屏独立页面中收敛超宽列表内容，避免极端拉伸
Widget constrainWideMsgBody(BuildContext context, Widget child, {double maxWidth = 880}) {
  final width = MediaQuery.widthOf(context);
  if (width < maxWidth + 64) return child;
  return Center(
    child: ConstrainedBox(
      constraints: BoxConstraints(maxWidth: maxWidth),
      child: child,
    ),
  );
}
