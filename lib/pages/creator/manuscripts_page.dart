import 'package:PiliPlus/common/widgets/image/network_img_layer.dart';
import 'package:PiliPlus/common/widgets/loading_widget/http_error.dart';
import 'package:PiliPlus/common/widgets/multitask/mini_window_route_scope.dart';
import 'package:PiliPlus/http/creator.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/models_new/creator/creator_models.dart';
import 'package:PiliPlus/utils/app_theme_icons.dart';
import 'package:PiliPlus/utils/date_utils.dart';
import 'package:PiliPlus/utils/design_style.dart';
import 'package:PiliPlus/utils/duration_utils.dart';
import 'package:PiliPlus/utils/motion_utils.dart';
import 'package:PiliPlus/utils/num_utils.dart';
import 'package:PiliPlus/utils/page_utils.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

/// 创作者稿件管理页 (`/manuscripts`)
class ManuscriptsPage extends StatefulWidget {
  const ManuscriptsPage({super.key});

  @override
  State<ManuscriptsPage> createState() => _ManuscriptsPageState();
}

class _ManuscriptsPageState extends State<ManuscriptsPage>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;
  final TextEditingController _searchController = TextEditingController();

  static const _statusTabs = [
    ('全部', 'all'),
    ('已通过', 'pubed'),
    ('进行中', 'is_pubing'),
    ('未通过', 'not_pubed'),
  ];

  int _selectedTid = 0;
  int _pn = 1;
  int _loadEpoch = 0;
  bool _loading = true;
  bool _hasMore = true;
  String? _errorMsg;
  final List<CreatorManuscriptItem> _items = [];
  List<CreatorPartitionCount> _partitions = [];

  @override
  void initState() {
    super.initState();
    _tabController = TabController(
      length: _statusTabs.length,
      vsync: this,
      animationDuration: AppMotion.tabDuration,
    );
    _tabController.addListener(() {
      if (!_tabController.indexIsChanging) {
        _reload();
      }
    });
    _reload();
  }

  @override
  void dispose() {
    _tabController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _reload() async {
    _loadEpoch++;
    _pn = 1;
    _hasMore = true;
    _items.clear();
    await _loadPage(reset: true);
  }

  Future<void> _loadPage({bool reset = false}) async {
    final epoch = _loadEpoch;
    setState(() {
      if (reset) _loading = true;
      _errorMsg = null;
    });
    final status = _statusTabs[_tabController.index].$2;
    final res = await CreatorHttp.manuscripts(
      pn: _pn,
      ps: 20,
      status: status,
      tid: _selectedTid > 0 ? _selectedTid : null,
      keyword: _searchController.text.trim(),
    );
    if (!mounted || epoch != _loadEpoch) return;
    switch (res) {
      case Success(:final response):
        setState(() {
          _loading = false;
          _items.addAll(response.items);
          if (response.partitions.isNotEmpty) {
            _partitions = response.partitions;
          }
          _hasMore = response.hasMore && response.items.isNotEmpty;
          _pn++;
        });
      case Error(:final errMsg):
        setState(() {
          _loading = false;
          _errorMsg = errMsg;
        });
      case Loading():
        break;
    }
  }

  Future<void> _deleteItem(CreatorManuscriptItem item, int index) async {
    String smsCode = '';
    final confirmed = await showDesignDialog<bool>(
      context: context,
      builder: (ctx) => DesignAlertDialog(
        title: const Text('删除稿件'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('确定永久删除《${item.title}》(av${item.aid})？此操作不可撤回。'),
              const SizedBox(height: 12),
              TextField(
                decoration: const InputDecoration(
                  labelText: '短信验证码 (如账户风控要求时填写，可留空尝试)',
                  border: OutlineInputBorder(),
                ),
                onChanged: (v) => smsCode = v.trim(),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('确认删除'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    final res = await CreatorHttp.deleteArchive(item.aid, smsCode: smsCode);
    if (res.isSuccess) {
      SmartDialog.showToast('已删除稿件');
      setState(() => _items.removeAt(index));
    } else {
      res.toast();
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('稿件管理'),
        actions: [
          IconButton(
            tooltip: '发布新视频',
            onPressed: () async {
              final res = await RouteScope.pushNamed(context, '/publishVideo');
              if (res == true) _reload();
            },
            icon: DesignThemeIcon.adapt(const Icon(Icons.add_circle_outline)),
          ),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(44),
          child: Align(
            alignment: Alignment.centerLeft,
            child: DesignTabBar(
              controller: _tabController,
              labels: [for (final (label, _) in _statusTabs) label],
            ),
          ),
        ),
      ),
      body: SafeArea(
        top: false,
        child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
            child: TextField(
              controller: _searchController,
              textInputAction: TextInputAction.search,
              onSubmitted: (_) => _reload(),
              decoration: InputDecoration(
                hintText: '搜索自己发布的稿件标题或关键词',
                prefixIcon: const DesignThemeIcon(
                  role: AppIconRole.search,
                  icon: Icons.search,
                ),
                suffixIcon: IconButton(
                  onPressed: () {
                    _searchController.clear();
                    _reload();
                  },
                  icon: const DesignThemeIcon(
                    role: AppIconRole.close,
                    icon: Icons.clear,
                  ),
                ),
                isDense: true,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
          ),
          if (_partitions.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4, bottom: 2),
              child: Align(
                alignment: Alignment.centerLeft,
                child: DesignChoiceStrip<int>(
                  value: _selectedTid,
                  onChanged: (tid) {
                    setState(() => _selectedTid = tid);
                    _reload();
                  },
                  options: [
                    const DesignSegmentedOption<int>(value: 0, label: '全部分区'),
                    for (final p in _partitions)
                      DesignSegmentedOption<int>(
                        value: p.tid,
                        label: p.count > 0 ? '${p.name} (${p.count})' : p.name,
                      ),
                  ],
                ),
              ),
            ),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : (_errorMsg != null && _items.isEmpty)
                    ? CustomScrollView(
                        slivers: [
                          HttpError(errMsg: _errorMsg, onReload: _reload),
                        ],
                      )
                    : _items.isEmpty
                        ? const Center(child: Text('暂无符合条件的稿件'))
                        : RefreshIndicator(
                            onRefresh: _reload,
                            child: ListView.separated(
                              padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
                              itemCount: _items.length + (_hasMore ? 1 : 0),
                              separatorBuilder: (_, _) =>
                                  const Divider(height: 12),
                              itemBuilder: (context, idx) {
                                if (idx >= _items.length) {
                                  if (!_loading) _loadPage();
                                  return const Padding(
                                    padding: EdgeInsets.all(16),
                                    child: Center(
                                      child: CircularProgressIndicator(),
                                    ),
                                  );
                                }
                                return _buildItemCard(
                                  theme,
                                  cs,
                                  _items[idx],
                                  idx,
                                );
                              },
                            ),
                          ),
          ),
        ],
        ),
      ),
    );
  }

  Widget _buildItemCard(
    ThemeData theme,
    ColorScheme cs,
    CreatorManuscriptItem item,
    int index,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: () {
            if (item.bvid.isNotEmpty) {
              PageUtils.toVideoPage(
                aid: item.aid,
                bvid: item.bvid,
                cid: 0,
                cover: item.cover,
                title: item.title,
              );
            }
          },
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Stack(
                children: [
                  NetworkImgLayer(width: 132, height: 82, src: item.cover),
                  if (item.duration > 0)
                    Positioned(
                      right: 4,
                      bottom: 4,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 5,
                          vertical: 1.5,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.black54,
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(
                          DurationUtils.formatDuration(item.duration),
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 10.5,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '播放 ${NumUtils.numFormat(item.stat.view)} · 赞 ${NumUtils.numFormat(item.stat.like)} · 币 ${NumUtils.numFormat(item.stat.coin)} · 藏 ${NumUtils.numFormat(item.stat.favorite)}',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: cs.outline,
                      ),
                    ),
                    if (item.publishTime > 0)
                      Text(
                        '发布时间：${DateFormatUtils.dateFormat(item.publishTime)}',
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: cs.outline,
                        ),
                      ),
                    if (item.stateDesc.isNotEmpty || item.rejectReason.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 3),
                        child: Text(
                          item.rejectReason.isNotEmpty
                              ? '${item.stateDesc}：${item.rejectReason}'
                              : item.stateDesc,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: item.isRejected ? cs.error : cs.primary,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          children: [
            DesignActionChip(
              label: const Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 5,
                children: [
                  DesignThemeIcon(
                    role: AppIconRole.edit,
                    icon: Icons.edit_outlined,
                    size: 15,
                  ),
                  Text('编辑信息'),
                ],
              ),
              onPressed: () async {
                final updated = await Get.toNamed(
                  '/editVideo',
                  arguments: {'aid': item.aid},
                );
                if (updated == true) _reload();
              },
            ),
            DesignActionChip(
              label: const Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 5,
                children: [
                  DesignThemeIcon(
                    role: AppIconRole.analytics,
                    icon: Icons.bar_chart_rounded,
                    size: 15,
                  ),
                  Text('详细数据'),
                ],
              ),
              onPressed: () => PageUtils.handleWebview(
                item.statsUrl ??
                    'https://member.bilibili.com/studio/gabriel/data-center/detail?aid=${item.aid}',
                inApp: true,
              ),
            ),
            DesignActionChip(
              label: Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 5,
                children: [
                  DesignThemeIcon(
                    role: AppIconRole.delete,
                    icon: Icons.delete_outline,
                    size: 15,
                    color: cs.error,
                  ),
                  Text('删除', style: TextStyle(color: cs.error)),
                ],
              ),
              onPressed: () => _deleteItem(item, index),
            ),
          ],
        ),
      ],
    );
  }
}
