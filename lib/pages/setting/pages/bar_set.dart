import 'package:PiliPlus/common/widgets/multitask/mini_window_route_scope.dart';
import 'package:PiliPlus/common/widgets/pair.dart';
import 'package:PiliPlus/common/widgets/reorder_mixin.dart';
import 'package:PiliPlus/common/widgets/scaffold/simple_scaffold.dart';
import 'package:PiliPlus/models/common/enum_with_label.dart';
import 'package:PiliPlus/pages/setting/widgets/setting_ui_kit.dart';
import 'package:PiliPlus/utils/app_theme_icons.dart';
import 'package:PiliPlus/utils/design_style.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

class BarSetPage extends StatefulWidget {
  const BarSetPage({super.key});

  @override
  State<BarSetPage> createState() => _BarSetPageState();
}

class _BarSetPageState extends State<BarSetPage> with ReorderMixin {
  late final String key;
  late final String title;
  late final List<Pair<EnumWithLabel, bool>> list;
  bool _initialized = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_initialized) return;
    _initialized = true;
    final rawArgs = RouteScope.argumentsOf(context);
    final args = rawArgs is Map<String, dynamic>
        ? rawArgs
        : (rawArgs is Map ? rawArgs.cast<String, dynamic>() : const <String, dynamic>{});
    key = args['key']?.toString() ?? '';
    title = args['title']?.toString() ?? '导航栏';
    final bars = (args['defaultBars'] as List?)?.whereType<EnumWithLabel>().toList() ??
        const <EnumWithLabel>[];
    final stored = key.isNotEmpty ? GStorage.setting.get(key) : null;
    final savedIndices = stored is List ? stored.whereType<int>().toSet() : <int>{};
    final byIndex = {for (final bar in bars) bar.index: bar};
    final selected = [for (final index in savedIndices) ?byIndex[index]];
    list = [
      for (final bar in selected) Pair(first: bar, second: true),
      for (final bar in bars)
        if (!savedIndices.contains(bar.index))
          Pair(first: bar, second: selected.isEmpty),
    ];
  }

  Future<void> saveEdit() async {
    final checked =
        list.where((e) => e.second).map((e) => e.first.index).toList();
    if (checked.isEmpty) {
      SmartDialog.showToast('至少保留一项');
      return;
    }
    await GStorage.setting.put(key, checked);
    SmartDialog.showToast('保存成功，下次启动时生效');
  }

  void onReset() {
    Get.back();
    GStorage.setting.delete(key);
    SmartDialog.showToast('重置成功，下次启动时生效');
  }

  void onReorderItem(int oldIndex, int newIndex) {
    list.insert(newIndex, list.removeAt(oldIndex));
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final viewPad = MediaQuery.viewPaddingOf(context);
    return SimpleScaffold(
      appBar: AppBar(
        title: Text('$title编辑'),
        actions: [
          TextButton(onPressed: onReset, child: const Text('重置')),
          FilledButton.tonal(
            onPressed: saveEdit,
            style: FilledButton.styleFrom(visualDensity: VisualDensity.compact),
            child: const Text('保存'),
          ),
          const SizedBox(width: 12),
        ],
      ),
      body: LayoutBuilder(
        builder: (context, constraints) {
          final hPad = SettingUiStyle.responsiveHorizontalPadding(
            constraints.maxWidth,
            viewPadding: viewPad,
          );
          return Padding(
            padding: EdgeInsets.only(left: hPad.left, right: hPad.right),
            child: ReorderableListView(
              padding: EdgeInsets.only(top: 10, bottom: viewPad.bottom + 36),
              onReorderItem: onReorderItem,
              proxyDecorator: proxyDecorator,
              header: const Padding(
                padding: EdgeInsets.only(bottom: 12),
                child: SettingBannerCard(
                  icon: Icons.reorder_rounded,
                  title: '自定义导航显示与排列顺序',
                  subtitle: '勾选需要保留的标签，长按右侧手柄上下拖拽调整先后顺序；至少保留一项。',
                ),
              ),
              children: list
                  .map(
                    (e) => DesignSurfaceCard(
                      key: ValueKey(e.first),
                      margin: const EdgeInsets.only(bottom: 8),
                      child: CheckboxListTile(
                        value: e.second,
                        onChanged: (bool? value) {
                          e.second = value!;
                          setState(() {});
                        },
                        title: Text(e.first.label),
                        secondary: const DesignThemeIcon(
                          role: AppIconRole.dragHandle,
                        ),
                      ),
                    ),
                  )
                  .toList(),
            ),
          );
        },
      ),
    );
  }
}
