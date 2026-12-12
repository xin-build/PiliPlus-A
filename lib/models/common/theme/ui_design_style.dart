import 'package:PiliPlus/models/common/enum_with_label.dart';
import 'package:PiliPlus/utils/app_theme_icons.dart';
import 'package:material_ui/material_ui.dart';

/// 应用界面设计规范体系
enum UiDesignStyle implements EnumWithLabel {
  material(
    '原生 Material',
    'Material You · 色阶容器、胶囊底栏与柔焦圆角',
  ),
  miuix(
    '纯味 Miuix',
    '澎湃 HyperOS · 20px 超椭圆卡片、大留白标题与胶囊开关',
  ),
  fluent(
    '纯味 Fluent',
    'WinUI 3 · Mica 分层、1px 精细描边与左侧指示导航',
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
