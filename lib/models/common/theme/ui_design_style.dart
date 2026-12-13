import 'package:PiliPlus/models/common/enum_with_label.dart';
import 'package:PiliPlus/utils/app_theme_icons.dart';
import 'package:material_ui/material_ui.dart';

/// 应用界面设计规范体系
enum UiDesignStyle implements EnumWithLabel {
  material(
    'Material Design',
    '遵循 Material You 动态色阶、圆角容器与胶囊导航规范',
  ),
  miuix(
    '澎湃 Miuix',
    '采用 HyperOS 澎湃视觉、连续超椭圆卡片与胶囊开关规范',
  ),
  fluent(
    'WinUI Fluent',
    '采用 WinUI 3 Mica 分层质感、精细描边与侧边指示导航',
  );

  @override
  final String label;
  final String desc;

  const UiDesignStyle(this.label, this.desc);

  AppIconRole get iconRole => switch (this) {
    UiDesignStyle.material => AppIconRole.styleMaterial,
    UiDesignStyle.miuix => AppIconRole.styleMiuix,
    UiDesignStyle.fluent => AppIconRole.styleFluent,
  };

  IconData get icon => switch (this) {
    UiDesignStyle.material => Icons.layers_outlined,
    UiDesignStyle.miuix => Icons.rounded_corner_rounded,
    UiDesignStyle.fluent => Icons.desktop_windows_outlined,
  };
}
