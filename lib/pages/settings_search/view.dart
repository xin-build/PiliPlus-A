import 'package:PiliPlus/common/widgets/scaffold/simple_scaffold.dart';
import 'package:PiliPlus/common/widgets/view_insets_safe_area.dart';
import 'package:PiliPlus/common/widgets/view_sliver_safe_area.dart';
import 'package:PiliPlus/pages/search/controller.dart' show DebounceStreamState;
import 'package:PiliPlus/pages/setting/models/dm_settings.dart';
import 'package:PiliPlus/pages/setting/models/dyn_settings.dart';
import 'package:PiliPlus/pages/setting/models/experimental_settings.dart';
import 'package:PiliPlus/pages/setting/models/extra_settings.dart';
import 'package:PiliPlus/pages/setting/models/model.dart';
import 'package:PiliPlus/pages/setting/models/play_settings.dart';
import 'package:PiliPlus/pages/setting/models/privacy_settings.dart';
import 'package:PiliPlus/pages/setting/models/recommend_settings.dart';
import 'package:PiliPlus/pages/setting/models/reply_settings.dart';
import 'package:PiliPlus/pages/setting/models/style_settings.dart';
import 'package:PiliPlus/pages/setting/models/video_settings.dart';
import 'package:PiliPlus/pages/setting/pages/gpu_setting.dart';
import 'package:PiliPlus/pages/setting/pages/motion_setting.dart';
import 'package:PiliPlus/pages/setting/pages/playback_devices_page.dart';
import 'package:PiliPlus/pages/setting/widgets/setting_ui_kit.dart';
import 'package:PiliPlus/utils/grid.dart';
import 'package:PiliPlus/utils/waterfall.dart';
import 'package:flutter_staggered_grid_view/flutter_staggered_grid_view.dart';
import 'package:material_ui/material_ui.dart';

class _IndexedSettingItem {
  const _IndexedSettingItem(this.category, this.model);

  final String category;
  final SettingsModel model;
}

class SettingsSearchPage extends StatefulWidget {
  const SettingsSearchPage({super.key});

  @override
  State<SettingsSearchPage> createState() => _SettingsSearchPageState();
}

class _SettingsSearchPageState
    extends DebounceStreamState<SettingsSearchPage, String> {
  final _textEditingController = TextEditingController();
  String _query = '';
  List<_IndexedSettingItem> _results = const [];

  static const List<String> _hotKeywords = [
    '倍速',
    '画质',
    '弹幕',
    '小窗',
    '会员',
    '字幕',
    '代理',
    '睡眠',
    'AI',
    '动效',
    '筛选',
    '设计风格',
  ];

  late final List<_IndexedSettingItem> _allSettings = [
    for (final m in playSettings)
      if (m is! SectionModel) _IndexedSettingItem('播放器设置', m),
    for (final m in videoSettings)
      if (m is! SectionModel) _IndexedSettingItem('音视频设置', m),
    for (final m in dmSettings)
      if (m is! SectionModel) _IndexedSettingItem('弹幕设置', m),
    for (final m in gpuSettingSearchEntries)
      if (m is! SectionModel) _IndexedSettingItem('GPU 渲染设置', m),
    for (final m in motionSettingSearchEntries)
      if (m is! SectionModel) _IndexedSettingItem('动效与过渡设置', m),
    for (final m in playbackDevicesSearchEntries)
      if (m is! SectionModel) _IndexedSettingItem('自定义播放设备', m),
    for (final m in styleSettings)
      if (m is! SectionModel) _IndexedSettingItem('外观设置', m),
    for (final m in experimentalSettings)
      if (m is! SectionModel) _IndexedSettingItem('实验设置', m),
    for (final m in recommendSettings)
      if (m is! SectionModel) _IndexedSettingItem('推荐流设置', m),
    for (final m in replySettings)
      if (m is! SectionModel) _IndexedSettingItem('评论设置', m),
    for (final m in dynSettings)
      if (m is! SectionModel) _IndexedSettingItem('动态设置', m),
    for (final m in privacySettings)
      if (m is! SectionModel) _IndexedSettingItem('隐私设置', m),
    for (final m in extraSettings)
      if (m is! SectionModel) _IndexedSettingItem('其它设置', m),
  ];

  void _applyQuery(String raw) {
    final trimmed = raw.trim();
    if (!mounted) return;
    setState(() {
      _query = trimmed;
      if (trimmed.isEmpty) {
        _results = const [];
      } else {
        final lower = trimmed.toLowerCase();
        _results = _allSettings
            .where(
              (item) =>
                  item.model.effectiveTitle.toLowerCase().contains(lower) ||
                  (item.model.effectiveSubtitle?.toLowerCase().contains(lower) ==
                      true) ||
                  item.category.toLowerCase().contains(lower),
            )
            .toList();
      }
    });
  }

  @override
  void onValueChanged(String value) => _applyQuery(value);

  @override
  void dispose() {
    _textEditingController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return SimpleScaffold(
      appBar: AppBar(
        actions: [
          IconButton(
            tooltip: _textEditingController.text.isNotEmpty ? '清空' : '返回',
            onPressed: () {
              if (_textEditingController.text.isNotEmpty) {
                _textEditingController.clear();
                _applyQuery('');
              } else {
                Navigator.of(context).pop();
              }
            },
            icon: const Icon(Icons.clear),
          ),
          const SizedBox(width: 8),
        ],
        title: TextField(
          autofocus: true,
          controller: _textEditingController,
          textAlignVertical: TextAlignVertical.center,
          onChanged: ctr!.add,
          decoration: const InputDecoration(
            isDense: true,
            hintText: '搜索设置名称、说明或分类...',
            visualDensity: .standard,
            border: InputBorder.none,
          ),
        ),
      ),
      body: ViewInsetsSafeArea(
        child: CustomScrollView(
          slivers: [
            ViewSliverSafeArea(
              sliver: _query.isEmpty
                  ? SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(20, 28, 20, 24),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Icon(
                                  Icons.manage_search_rounded,
                                  color: cs.primary,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    '快速查找 ${_allSettings.length} 项设置',
                                    style: theme.textTheme.titleMedium?.copyWith(
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            Text(
                              '支持按标题、说明关键词或所属设置分组检索，点击下方高频标签快速直达：',
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: cs.outline,
                              ),
                            ),
                            const SizedBox(height: 16),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: _hotKeywords
                                  .map(
                                    (kw) => ActionChip(
                                      label: Text(kw),
                                      onPressed: () {
                                        _textEditingController.text = kw;
                                        _textEditingController.selection =
                                            TextSelection.collapsed(
                                              offset: kw.length,
                                            );
                                        _applyQuery(kw);
                                      },
                                    ),
                                  )
                                  .toList(),
                            ),
                          ],
                        ),
                      ),
                    )
                  : _results.isEmpty
                  ? SliverFillRemaining(
                      hasScrollBody: false,
                      child: Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.search_off_rounded,
                                size: 48,
                                color: cs.outline,
                              ),
                              const SizedBox(height: 12),
                              Text(
                                '未找到与“$_query”相关的设置项',
                                textAlign: TextAlign.center,
                                style: theme.textTheme.titleSmall,
                              ),
                              const SizedBox(height: 6),
                              Text(
                                '可尝试更短的关键词，例如“倍速”“画质”“分享”“小窗”',
                                textAlign: TextAlign.center,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: cs.outline,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    )
                  : SliverPadding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 6,
                      ),
                      sliver: SliverMasonryGrid(
                        gridDelegate: gridDelegate,
                        delegate: SliverChildBuilderDelegate(
                          (context, index) {
                            final item = _results[index];
                            return Card(
                              elevation: 0,
                              margin: const EdgeInsets.all(5),
                              color: cs.surfaceContainerLow,
                              shape: SettingUiStyle.cardShape(cs),
                              clipBehavior: Clip.antiAlias,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Padding(
                                    padding: const EdgeInsets.fromLTRB(
                                      14,
                                      10,
                                      14,
                                      0,
                                    ),
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 2,
                                      ),
                                      decoration: BoxDecoration(
                                        color: cs.primaryContainer.withValues(
                                          alpha: 0.7,
                                        ),
                                        borderRadius: BorderRadius.circular(6),
                                      ),
                                      child: Text(
                                        item.category,
                                        style: theme.textTheme.labelSmall
                                            ?.copyWith(
                                              color: cs.onPrimaryContainer,
                                              fontWeight: FontWeight.w600,
                                            ),
                                      ),
                                    ),
                                  ),
                                  item.model.widget,
                                ],
                              ),
                            );
                          },
                          childCount: _results.length,
                        ),
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }

  late final gridDelegate = SliverSimpleGridDelegateWithMaxCrossAxisExtent_(
    maxCrossAxisExtent: Grid.smallCardWidth * 2,
  );
}
