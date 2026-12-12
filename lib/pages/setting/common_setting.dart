import 'package:PiliPlus/common/widgets/motion_widgets.dart';
import 'package:PiliPlus/common/widgets/scaffold/simple_scaffold.dart';
import 'package:PiliPlus/models/common/setting_type.dart';
import 'package:PiliPlus/pages/setting/models/model.dart';
import 'package:PiliPlus/utils/app_theme_icons.dart';
import 'package:PiliPlus/utils/design_style.dart';
import 'package:PiliPlus/utils/motion_utils.dart';
import 'package:material_ui/material_ui.dart';

class _SettingGroup {
  const _SettingGroup({
    this.section,
    required this.items,
  });

  final SectionModel? section;
  final List<SettingsModel> items;
}

class CommonSetting extends StatefulWidget {
  const CommonSetting({
    super.key,
    required this.settingType,
    this.showAppBar = true,
  });

  final bool showAppBar;
  final SettingType settingType;

  @override
  State<CommonSetting> createState() => _CommonSettingState();
}

class _CommonSettingState extends State<CommonSetting> {
  late EdgeInsets padding;
  late List<SettingsModel> settings;
  final TextEditingController _filterController = TextEditingController();
  String _filterQuery = '';

  void _initSetting() {
    settings = widget.settingType.settings;
  }

  @override
  void initState() {
    super.initState();
    _initSetting();
  }

  @override
  void didUpdateWidget(CommonSetting oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.settingType != oldWidget.settingType) {
      _initSetting();
      if (_filterQuery.isNotEmpty) {
        _filterController.clear();
        _filterQuery = '';
      }
    }
  }

  @override
  void dispose() {
    _filterController.dispose();
    super.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    padding = MediaQuery.viewPaddingOf(context);
  }

  List<_SettingGroup> _buildGroups() {
    final lower = _filterQuery.trim().toLowerCase();
    final groups = <_SettingGroup>[];
    SectionModel? currentSection;
    var currentItems = <SettingsModel>[];

    void flushGroup() {
      if (currentItems.isNotEmpty) {
        groups.add(_SettingGroup(section: currentSection, items: currentItems));
        currentItems = <SettingsModel>[];
      }
    }

    for (final item in settings) {
      if (item is SectionModel) {
        flushGroup();
        currentSection = item;
        continue;
      }
      if (lower.isNotEmpty) {
        final haystack =
            '${item.effectiveTitle} ${item.effectiveSubtitle ?? ''} ${currentSection?.title ?? ''}'
                .toLowerCase();
        final tokens = lower.split(RegExp(r'\s+'));
        var matched = true;
        for (final token in tokens) {
          if (token.isNotEmpty && !haystack.contains(token)) {
            matched = false;
            break;
          }
        }
        if (!matched) {
          continue;
        }
      }
      currentItems.add(item);
    }
    flushGroup();
    return groups;
  }

  int get _totalOptionCount => settings.where((e) => e is! SectionModel).length;

  @override
  Widget build(BuildContext context) {
    final showAppBar = widget.showAppBar;
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final groups = _buildGroups();

    return SimpleScaffold(
      appBar: showAppBar ? AppBar(title: Text(widget.settingType.title)) : null,
      body: LayoutBuilder(
        builder: (context, constraints) {
          final isWide = constraints.maxWidth >= 820;
          final horizontalPad = isWide
              ? (constraints.maxWidth - 780) / 2
              : (showAppBar ? padding.left + 12.0 : 12.0);
          final rightPad = isWide
              ? (constraints.maxWidth - 780) / 2
              : (showAppBar ? padding.right + 12.0 : 12.0);

          return ListView(
            key: ValueKey(widget.settingType),
            padding: EdgeInsets.only(
              left: horizontalPad,
              right: rightPad,
              top: showAppBar ? 8 : 16,
              bottom: padding.bottom + 100,
            ),
            children: [
              _buildHeaderCard(theme, cs, showAppBar: showAppBar),
              const SizedBox(height: 12),
              if (groups.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 48),
                  child: Column(
                    children: [
                      DesignThemeIcon(
                        role: AppIconRole.search,
                        size: 40,
                        color: cs.outline,
                      ),
                      const SizedBox(height: 8),
                      Text(
                        '当前分类下未找到匹配 “$_filterQuery” 的设置',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: cs.outline,
                        ),
                      ),
                    ],
                  ),
                )
              else
                for (int gIdx = 0; gIdx < groups.length; gIdx++) ...[
                  _buildGroupCard(theme, cs, groups[gIdx]),
                  const SizedBox(height: 12),
                ],
            ],
          );
        },
      ),
    );
  }

  Widget _buildHeaderCard(
    ThemeData theme,
    ColorScheme cs, {
    required bool showAppBar,
  }) {
    final total = _totalOptionCount;
    final tokens = AppDesign.of(context);
    if (showAppBar && total < 6) {
      return const SizedBox.shrink();
    }
    final Widget? filterField = total >= 6
        ? (!tokens.isMaterial
              ? DesignSearchBox(
                  controller: _filterController,
                  hintText: '筛选本页设置项...',
                  iconRole: AppIconRole.filter,
                  onChanged: (value) => setState(() => _filterQuery = value),
                  onClear: () {
                    _filterController.clear();
                    setState(() => _filterQuery = '');
                  },
                )
              : TextField(
                  controller: _filterController,
                  onChanged: (value) => setState(() => _filterQuery = value),
                  decoration: InputDecoration(
                    hintText: '筛选本页设置项...',
                    prefixIcon: const DesignThemeIcon(
                      role: AppIconRole.filter,
                      size: 18,
                    ),
                    suffixIcon: MotionSwitcher(
                      duration: AppMotion.shortDuration,
                      child: _filterQuery.isNotEmpty
                          ? IconButton(
                              key: const ValueKey('clear'),
                              tooltip: '清空',
                              icon: const DesignThemeIcon(
                                role: AppIconRole.close,
                                size: 18,
                              ),
                              onPressed: () {
                                _filterController.clear();
                                setState(() => _filterQuery = '');
                              },
                            )
                          : const SizedBox.shrink(key: ValueKey('empty')),
                    ),
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(vertical: 9),
                    filled: true,
                    fillColor: cs.surfaceContainerHighest.withValues(alpha: 0.45),
                    enabledBorder: const OutlineInputBorder(
                      borderRadius: BorderRadius.all(Radius.circular(12)),
                      borderSide: BorderSide.none,
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: const BorderRadius.all(Radius.circular(12)),
                      borderSide: BorderSide(
                        color: cs.primary.withValues(alpha: 0.45),
                        width: 1,
                      ),
                    ),
                  ),
                ))
        : null;

    // Miuix / Fluent 右侧遵循对应桌面/澎湃大标题排版，直接落在画布之上而非被框进 Card 内
    if (!tokens.isMaterial) {
      return Padding(
        padding: EdgeInsets.fromLTRB(4, showAppBar ? 2 : 6, 4, 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (!showAppBar)
              Padding(
                padding: EdgeInsets.only(bottom: filterField != null ? 12 : 4),
                child: Text(
                  widget.settingType.title,
                  style: theme.textTheme.headlineSmall?.copyWith(
                    fontSize: tokens.isMiuix ? 25 : 23,
                    fontWeight: FontWeight.w700,
                    color: cs.onSurface,
                  ),
                ),
              ),
            ?filterField,
          ],
        ),
      );
    }

    return Card(
      elevation: 0,
      margin: EdgeInsets.zero,
      color: tokens.cardColor,
      shape: tokens.cardShape(),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          14,
          showAppBar ? 8 : 12,
          14,
          total >= 6 ? 10 : 12,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (!showAppBar)
              Padding(
                padding: EdgeInsets.only(bottom: total >= 6 ? 8 : 0),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        widget.settingType.title,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ?filterField,
          ],
        ),
      ),
    );
  }

  Widget _buildGroupCard(
    ThemeData theme,
    ColorScheme cs,
    _SettingGroup group,
  ) {
    final section = group.section;
    final items = group.items;
    final tokens = AppDesign.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (section != null) ...[
          Padding(
            padding: EdgeInsets.fromLTRB(
              tokens.isMiuix ? 12 : 6,
              tokens.isMiuix ? 6 : 2,
              6,
              8,
            ),
            child: Row(
              children: [
                if (section.leading != null && !tokens.isMiuix) ...[
                  IconTheme(
                    data: IconThemeData(
                      size: 16,
                      color: tokens.isFluent ? cs.onSurfaceVariant : cs.primary,
                    ),
                    child: DesignThemeIcon.adapt(section.leading!),
                  ),
                  const SizedBox(width: 8),
                ],
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        section.title,
                        style:
                            section.titleStyle ??
                            (tokens.isMiuix
                                ? theme.textTheme.labelMedium?.copyWith(
                                    color: cs.onSurfaceVariant,
                                    fontWeight: FontWeight.w600,
                                  )
                                : tokens.isFluent
                                ? theme.textTheme.titleSmall?.copyWith(
                                    color: cs.onSurface,
                                    fontWeight: FontWeight.w600,
                                  )
                                : theme.textTheme.labelLarge?.copyWith(
                                    color: cs.primary,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: 0.2,
                                  )),
                      ),
                      if (section.subtitle != null &&
                          section.subtitle!.isNotEmpty)
                        Text(
                          section.subtitle!,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: cs.outline,
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
        if (tokens.isFluent)
          Column(
            children: [
              for (int i = 0; i < items.length; i++) ...[
                DecoratedBox(
                  decoration: ShapeDecoration(
                    color: tokens.cardColor,
                    shape: tokens.cardShape(radius: tokens.controlRadius),
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.all(
                      Radius.circular(tokens.controlRadius),
                    ),
                    child: items[i].widget,
                  ),
                ),
                if (i != items.length - 1) const SizedBox(height: 3),
              ],
            ],
          )
        else
          Card(
            elevation: 0,
            margin: EdgeInsets.zero,
            color: tokens.cardColor,
            shape: tokens.cardShape(),
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                for (int i = 0; i < items.length; i++) ...[
                  items[i].widget,
                  if (i != items.length - 1)
                    Divider(
                      height: 1,
                      indent: tokens.isMiuix ? 56 : 52,
                      endIndent: tokens.isMiuix ? 18 : 16,
                      color: tokens.isMiuix
                          ? tokens.hairlineColor.withValues(alpha: 0.72)
                          : cs.outlineVariant.withValues(alpha: 0.22),
                    ),
                ],
              ],
            ),
          ),
      ],
    );
  }
}
