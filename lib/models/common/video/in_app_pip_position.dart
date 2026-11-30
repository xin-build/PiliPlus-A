/// 应用内画中画悬浮窗的停靠位置与记忆模式
enum InAppPipPosition {
  bottomRight('右下角（默认）'),
  topRight('右上角'),
  bottomLeft('左下角'),
  topLeft('左上角'),
  rememberLast('记住上次拖动位置'),
  ;

  final String desc;
  const InAppPipPosition(this.desc);

  bool get isTop => this == topLeft || this == topRight;
  bool get isLeft => this == topLeft || this == bottomLeft;
}
