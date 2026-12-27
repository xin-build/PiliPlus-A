import 'package:PiliPlus/common/widgets/multitask/multitask_overlay.dart';
import 'package:PiliPlus/http/api.dart';
import 'package:PiliPlus/http/constants.dart';
import 'package:PiliPlus/http/creator.dart';
import 'package:PiliPlus/http/init.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/http/search.dart';
import 'package:PiliPlus/http/video.dart';
import 'package:PiliPlus/models/common/rank_type.dart';
import 'package:PiliPlus/models/common/search/search_type.dart';
import 'package:PiliPlus/models/model_hot_video_item.dart';
import 'package:PiliPlus/models/search/result.dart';
import 'package:PiliPlus/models_new/creator/creator_models.dart';
import 'package:PiliPlus/pages/rank/view.dart';
import 'package:PiliPlus/router/app_page.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/duration_utils.dart';
import 'package:PiliPlus/utils/feed_back.dart';
import 'package:PiliPlus/utils/num_utils.dart';
import 'package:PiliPlus/utils/page_utils.dart';
import 'package:PiliPlus/utils/partition_catalog.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

export 'package:PiliPlus/utils/partition_catalog.dart';

/// Bilibili 视频投稿分区解析与路由跳转工具
abstract final class PartitionUtils {
  /// 常见 B 站二级/主分区 tid -> RankType 映射表（覆盖官方 APP 与 Web 常用分区）
  static final Map<int, RankType> _tidToRankType = {
    // 动画
    1: RankType.douga,
    24: RankType.douga,
    25: RankType.douga,
    27: RankType.douga,
    47: RankType.douga,
    86: RankType.douga,
    210: RankType.douga,
    253: RankType.douga,
    1005: RankType.douga,
    2007: RankType.douga,
    // 番剧 / 国创
    13: RankType.anime,
    32: RankType.anime,
    33: RankType.anime,
    51: RankType.anime,
    152: RankType.anime,
    2001: RankType.anime,
    167: RankType.guochuang,
    153: RankType.guochuang,
    168: RankType.guochuang,
    169: RankType.guochuang,
    170: RankType.guochuang,
    195: RankType.guochuang,
    2003: RankType.guochuang,
    // 音乐
    3: RankType.music,
    28: RankType.music,
    29: RankType.music,
    30: RankType.music,
    31: RankType.music,
    59: RankType.music,
    130: RankType.music,
    193: RankType.music,
    194: RankType.music,
    243: RankType.music,
    244: RankType.music,
    1003: RankType.music,
    2010: RankType.music,
    // 舞蹈
    129: RankType.dance,
    20: RankType.dance,
    154: RankType.dance,
    156: RankType.dance,
    198: RankType.dance,
    199: RankType.dance,
    200: RankType.dance,
    255: RankType.dance,
    1004: RankType.dance,
    2011: RankType.dance,
    // 游戏
    4: RankType.game,
    17: RankType.game,
    19: RankType.game,
    65: RankType.game,
    121: RankType.game,
    136: RankType.game,
    171: RankType.game,
    172: RankType.game,
    173: RankType.game,
    1008: RankType.game,
    2008: RankType.game,
    // 知识
    36: RankType.knowledge,
    122: RankType.knowledge,
    124: RankType.knowledge,
    201: RankType.knowledge,
    207: RankType.knowledge,
    208: RankType.knowledge,
    209: RankType.knowledge,
    228: RankType.knowledge,
    258: RankType.knowledge,
    1010: RankType.knowledge,
    2014: RankType.knowledge,
    // 科技
    188: RankType.tech,
    95: RankType.tech,
    230: RankType.tech,
    231: RankType.tech,
    232: RankType.tech,
    233: RankType.tech,
    1012: RankType.tech,
    2015: RankType.tech,
    2025: RankType.tech,
    // 运动
    234: RankType.sports,
    164: RankType.sports,
    235: RankType.sports,
    236: RankType.sports,
    237: RankType.sports,
    238: RankType.sports,
    239: RankType.sports,
    1018: RankType.sports,
    2021: RankType.sports,
    2028: RankType.sports,
    // 汽车
    223: RankType.car,
    227: RankType.car,
    240: RankType.car,
    245: RankType.car,
    246: RankType.car,
    247: RankType.car,
    248: RankType.car,
    2580: RankType.car,
    1013: RankType.car,
    2019: RankType.car,
    // 美食
    211: RankType.food,
    76: RankType.food,
    212: RankType.food,
    213: RankType.food,
    214: RankType.food,
    215: RankType.food,
    1020: RankType.food,
    2017: RankType.food,
    // 动物
    217: RankType.animal,
    218: RankType.animal,
    219: RankType.animal,
    220: RankType.animal,
    221: RankType.animal,
    222: RankType.animal,
    75: RankType.animal,
    1024: RankType.animal,
    2022: RankType.animal,
    // 鬼畜
    119: RankType.kichiku,
    22: RankType.kichiku,
    26: RankType.kichiku,
    126: RankType.kichiku,
    127: RankType.kichiku,
    216: RankType.kichiku,
    1007: RankType.kichiku,
    2009: RankType.kichiku,
    // 时尚
    155: RankType.fashion,
    157: RankType.fashion,
    158: RankType.fashion,
    159: RankType.fashion,
    252: RankType.fashion,
    1014: RankType.fashion,
    2020: RankType.fashion,
    // 娱乐
    5: RankType.ent,
    71: RankType.ent,
    241: RankType.ent,
    242: RankType.ent,
    137: RankType.ent,
    1002: RankType.ent,
    2013: RankType.ent,
    // 影视
    181: RankType.cinephile,
    85: RankType.cinephile,
    182: RankType.cinephile,
    183: RankType.cinephile,
    184: RankType.cinephile,
    256: RankType.cinephile,
    1001: RankType.cinephile,
    2012: RankType.cinephile,
    // 纪录片 / 电影 / 电视剧 / 综艺
    177: RankType.documentary,
    37: RankType.documentary,
    178: RankType.documentary,
    179: RankType.documentary,
    180: RankType.documentary,
    2006: RankType.documentary,
    23: RankType.movie,
    145: RankType.movie,
    146: RankType.movie,
    147: RankType.movie,
    2002: RankType.movie,
    11: RankType.tv,
    15: RankType.tv,
    34: RankType.tv,
    2004: RankType.tv,
    264: RankType.variety,
    2005: RankType.variety,
  };

  static String? resolveDisplayName({
    int? tid,
    int? tidV2,
    String? tname,
    String? tnameV2,
  }) =>
      PartitionCatalog.resolveDisplayName(
        tid: tid,
        tidV2: tidV2,
        tname: tname,
        tnameV2: tnameV2,
      );

  static Future<List<ArchivePartitionNode>> syncLivePartitions({
    bool force = false,
  }) async {
    final last = PartitionCatalog.lastSyncedAt;
    if (!force &&
        last != null &&
        PartitionCatalog.liveTree.isNotEmpty &&
        DateTime.now().difference(last).inMinutes < 30) {
      return PartitionCatalog.liveTree;
    }

    if (Accounts.main.isLogin) {
      final creatorRes = await CreatorHttp.prePublishV2();
      if (creatorRes case Success(:final response)
          when response.typeList.isNotEmpty) {
        PartitionCatalog.absorbTree(response.typeList);
        return PartitionCatalog.liveTree;
      }
    }

    try {
      final res = await Request().get(
        '${HttpString.appBaseUrl}${Api.webRegionList}',
        queryParameters: const {
          'build': 8090300,
          'mobi_app': 'android',
          'platform': 'android',
        },
      );
      if (res.data is Map && res.data['code'] == 0) {
        final data = res.data['data'];
        final rawList = data is Map
            ? (data['categories'] ?? data['list'] ?? data['region_list'])
            : data;
        if (rawList is List) {
          final parsed = <ArchivePartitionNode>[];
          for (final item in rawList) {
            if (item is! Map) continue;
            final node = ArchivePartitionNode.fromJson(
              item.cast<String, dynamic>(),
            );
            if (node.id > 0 && node.name.isNotEmpty) {
              parsed.add(node);
            }
          }
          if (parsed.isNotEmpty) {
            PartitionCatalog.absorbTree(parsed);
          }
        }
      }
    } catch (_) {}

    return PartitionCatalog.liveTree;
  }

  static RankType? resolveRankType({int? tid, String? tname}) {
    if (tid != null && _tidToRankType.containsKey(tid)) {
      return _tidToRankType[tid];
    }
    final entry = PartitionCatalog.lookup(tid);
    final candidateTid = entry?.parentTid ?? tid;
    if (candidateTid != null && _tidToRankType.containsKey(candidateTid)) {
      return _tidToRankType[candidateTid];
    }
    final clean = (tname?.trim().isNotEmpty == true ? tname!.trim() : entry?.name) ?? '';
    if (clean.isEmpty) return null;
    for (final rt in RankType.values) {
      if (rt.label == clean || clean.contains(rt.label)) {
        return rt;
      }
    }
    return null;
  }

  static Widget? buildPartitionFeedPage({
    int? tid,
    String? tname,
    Future<LoadingState<List<HotVideoItemModel>>> Function(
      int rid,
      int pn,
      int ps,
      String order,
    )?
    loader,
  }) {
    final effectiveName =
        PartitionCatalog.resolveDisplayName(tid: tid, tname: tname);
    final rankType = resolveRankType(tid: tid, tname: effectiveName);
    if ((tid != null && tid > 0) || rankType != null) {
      return _PartitionLiveFeedPage(
        tid: tid,
        tname: effectiveName ?? rankType?.label ?? '分区 #$tid',
        rankType: rankType,
        loader: loader,
      );
    }
    return null;
  }

  static void openPartition({int? tid, String? tname}) {
    feedBack();
    final effectiveName =
        PartitionCatalog.resolveDisplayName(tid: tid, tname: tname);
    final page = buildPartitionFeedPage(tid: tid, tname: effectiveName);
    if (page != null) {
      pushPage(() => page);
      return;
    }
    if (effectiveName != null && effectiveName.isNotEmpty) {
      Get.toNamed(
        '/searchResult',
        parameters: {
          'keyword': effectiveName,
          'searchType': SearchType.video.index.toString(),
        },
      );
      return;
    }
    SmartDialog.showToast('暂无该分区入口');
  }
}

/// 分区实时动态热门 + 官方排行榜聚合落地面
class _PartitionLiveFeedPage extends StatefulWidget {
  const _PartitionLiveFeedPage({
    required this.tid,
    required this.tname,
    this.rankType,
    this.loader,
  });

  final int? tid;
  final String tname;
  final RankType? rankType;
  final Future<LoadingState<List<HotVideoItemModel>>> Function(
    int rid,
    int pn,
    int ps,
    String order,
  )?
  loader;

  @override
  State<_PartitionLiveFeedPage> createState() => _PartitionLiveFeedPageState();
}

enum _PartitionFeedSource { region, search }

class _PartitionLiveFeedPageState extends State<_PartitionLiveFeedPage> {
  static const int _pageSize = 20;

  LoadingState<List<HotVideoItemModel>> _state = LoadingState.loading();
  bool _showRankTab = false;
  bool _usedSearchFallback = false;
  String _searchOrder = 'totalrank'; // totalrank / pubdate / click / dm
  int _page = 1;
  int _searchFallbackPage = 1;
  bool _hasMore = true;
  bool _isLoadingMore = false;
  String? _loadMoreError;
  _PartitionFeedSource _source = _PartitionFeedSource.region;
  final List<HotVideoItemModel> _items = [];
  final Set<int> _seenAids = <int>{};
  final ScrollController _scrollController = ScrollController();

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
    if (widget.tid == null || widget.tid! <= 0) {
      _showRankTab = widget.rankType != null;
    }
    _loadDynamic();
  }

  @override
  void dispose() {
    _scrollController
      ..removeListener(_onScroll)
      ..dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scrollController.hasClients || _showRankTab) return;
    final pos = _scrollController.position;
    if (pos.pixels >= pos.maxScrollExtent - 360) {
      _loadMore();
    }
  }

  List<HotVideoItemModel> _convertSearchResults(List<SearchVideoItemModel> list) {
    return list.map((item) {
      var cover = item.cover ?? '';
      if (cover.startsWith('//')) {
        cover = 'https:$cover';
      } else if (cover.startsWith('http://')) {
        cover = 'https://${cover.substring(7)}';
      }
      return HotVideoItemModel.fromJson(<String, dynamic>{
        'aid': item.aid ?? 0,
        'bvid': item.bvid ?? '',
        'title': item.title,
        'pic': cover,
        'desc': item.desc,
        'pubdate': item.pubdate ?? 0,
        'duration': item.duration,
        'tid': widget.tid ?? 0,
        'tname': widget.tname,
        'owner': <String, dynamic>{
          'mid': item.owner.mid ?? 0,
          'name': item.owner.name ?? 'UP',
          'face': item.owner is SearchOwner
              ? ((item.owner as SearchOwner).face ?? '')
              : '',
        },
        'stat': <String, dynamic>{
          'view': item.stat.view ?? 0,
          'danmaku': item.stat.danmu ?? 0,
          'like': item.stat.like ?? 0,
        },
      });
    }).toList();
  }

  int _appendUnique(List<HotVideoItemModel> incoming) {
    int added = 0;
    for (final item in incoming) {
      final aid = item.aid ?? 0;
      final key = aid != 0 ? aid : item.bvid.hashCode;
      if (_seenAids.add(key)) {
        _items.add(item);
        added++;
      }
    }
    return added;
  }

  String _cleanSearchKeyword() {
    final cleaned = widget.tname
        .replaceAll(RegExp(r'\s*\(#?\d+\)$'), '')
        .replaceFirst('#', '')
        .trim();
    return cleaned.isNotEmpty ? cleaned : widget.tname;
  }

  Future<({List<HotVideoItemModel> items, String? error, bool fromSearch})>
  _fetchPage({required int regionPage, required int searchPage}) async {
    final rid = widget.tid ?? 0;
    String? err;

    // 1. 优先尝试 App V2 多页子分区 / 官方 Tag 分页流（除按最新发布需走时间排序搜索外）
    if (_source == _PartitionFeedSource.region &&
        _searchOrder != 'pubdate' &&
        rid > 0) {
      final regionOrder = switch (_searchOrder) {
        'click' => 'click',
        'dm' => 'dm',
        _ => 'view',
      };
      final res = widget.loader != null
          ? await widget.loader!(rid, regionPage, _pageSize, regionOrder)
          : await VideoHttp.dynamicRegion(
              rid: rid,
              pn: regionPage,
              ps: _pageSize,
              order: regionOrder,
            );
      if (res case Success(:final response)) {
        if (response.isNotEmpty) {
          return (items: response, error: null, fromSearch: false);
        }
      } else if (res case Error(:final errMsg)) {
        if (errMsg != null &&
            errMsg.isNotEmpty &&
            errMsg.toUpperCase() != 'OK') {
          err = errMsg;
        }
      }
      // 若 classic/tag 分区接口无更多结果或首屏兜底，衔接关键词搜索分页保障持续下翻有下一页
      _source = _PartitionFeedSource.search;
    }

    // 2. 所属主榜兜底仅限第一页无结果时尝试一次（但仍保留 search 后续翻页能力）
    final cleanKeyword = _cleanSearchKeyword();
    if (cleanKeyword.isNotEmpty && widget.loader == null) {
      final searchRes = await SearchHttp.searchByType<SearchVideoData>(
        searchType: SearchType.video,
        keyword: cleanKeyword,
        page: searchPage,
        order: _searchOrder,
        onSuccess: (_) {},
      );
      if (searchRes case Success(:final response)) {
        final mapped = _convertSearchResults(response.list ?? const []);
        return (items: mapped, error: null, fromSearch: true);
      } else if (searchRes case Error(:final errMsg)) {
        err = errMsg ?? err;
      }
    }

    if (regionPage == 1 &&
        _searchOrder == 'totalrank' &&
        widget.rankType?.rid != null) {
      final rankRes = await VideoHttp.getRankVideoList(widget.rankType!.rid!);
      if (rankRes case Success(:final response)) {
        if (response.isNotEmpty) {
          return (items: response, error: null, fromSearch: false);
        }
      }
    }

    return (
      items: const <HotVideoItemModel>[],
      error: err,
      fromSearch: _source == _PartitionFeedSource.search,
    );
  }

  Future<void> _loadDynamic() async {
    setState(() {
      _state = LoadingState.loading();
      _usedSearchFallback = false;
      _page = 1;
      _searchFallbackPage = 1;
      _hasMore = true;
      _isLoadingMore = false;
      _loadMoreError = null;
      _source = _searchOrder == 'pubdate' || (widget.tid ?? 0) <= 0
          ? _PartitionFeedSource.search
          : _PartitionFeedSource.region;
      _items.clear();
      _seenAids.clear();
    });

    final batch = await _fetchPage(regionPage: 1, searchPage: 1);
    if (!mounted) return;

    if (batch.items.isNotEmpty) {
      _appendUnique(batch.items);
      if (batch.fromSearch) {
        _usedSearchFallback = true;
        _searchFallbackPage = 2;
      } else {
        _page = 2;
      }
      setState(() {
        _hasMore =
            batch.items.length >= 10 || _source == _PartitionFeedSource.region;
        _state = Success(List<HotVideoItemModel>.from(_items));
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_scrollController.hasClients) return;
        if (_scrollController.position.maxScrollExtent <= 40 && _hasMore) {
          _loadMore();
        }
      });
      return;
    }

    setState(() {
      _hasMore = false;
      _state = batch.error != null
          ? Error(batch.error)
          : const Success(<HotVideoItemModel>[]);
    });
  }

  Future<void> _loadMore() async {
    if (_isLoadingMore ||
        !_hasMore ||
        _state is! Success<List<HotVideoItemModel>>) {
      return;
    }
    setState(() {
      _isLoadingMore = true;
      _loadMoreError = null;
    });

    final batch = await _fetchPage(
      regionPage: _page,
      searchPage: _searchFallbackPage,
    );
    if (!mounted) return;

    if (batch.error != null && batch.items.isEmpty) {
      setState(() {
        _isLoadingMore = false;
        _loadMoreError = batch.error;
      });
      return;
    }

    var added = _appendUnique(batch.items);
    if (batch.fromSearch) {
      _usedSearchFallback = true;
      _searchFallbackPage++;
    } else {
      _page++;
      // 若子分区第 2 页与第 1 页完全重叠或仅榜单，自动切至搜索分页补齐后续页
      if (added == 0 && _hasMore) {
        _source = _PartitionFeedSource.search;
        final fallbackBatch = await _fetchPage(
          regionPage: _page,
          searchPage: _searchFallbackPage,
        );
        if (!mounted) return;
        if (fallbackBatch.items.isNotEmpty) {
          added += _appendUnique(fallbackBatch.items);
          _usedSearchFallback = true;
          _searchFallbackPage++;
        }
      }
    }

    setState(() {
      _isLoadingMore = false;
      _hasMore = added > 0 && batch.items.length >= 8;
      _state = Success(List<HotVideoItemModel>.from(_items));
    });
  }

  Widget _buildSortBar(ColorScheme cs) {
    const modes = <({String order, String label})>[
      (order: 'totalrank', label: '综合默认'),
      (order: 'pubdate', label: '最新发布'),
      (order: 'click', label: '最多播放'),
      (order: 'dm', label: '最多弹幕'),
    ];
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
      decoration: BoxDecoration(
        color: cs.surfaceContainerLowest,
        border: Border(
          bottom: BorderSide(color: cs.outlineVariant.withValues(alpha: 0.25)),
        ),
      ),
      child: Wrap(
        spacing: 8,
        runSpacing: 6,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          for (final m in modes)
            ChoiceChip(
              visualDensity: VisualDensity.compact,
              label: Text(m.label),
              selected: !_showRankTab && _searchOrder == m.order,
              onSelected: (_) {
                setState(() {
                  _showRankTab = false;
                  _searchOrder = m.order;
                });
                _loadDynamic();
              },
            ),
          if (_usedSearchFallback)
            Padding(
              padding: const EdgeInsets.only(left: 4),
              child: Text(
                '已聚合「${widget.tname}」相关实时稿件',
                style: TextStyle(fontSize: 11.5, color: cs.outline),
              ),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final hasDynamic = widget.tid != null && widget.tid! > 0;
    final hasRank = widget.rankType != null;

    return Scaffold(
      appBar: AppBar(
        title: Text('${widget.tname}${hasDynamic ? ' (#${widget.tid})' : ''}'),
        actions: [
          if (hasRank)
            Padding(
              padding: const EdgeInsets.only(right: 4),
              child: TextButton.icon(
                onPressed: () => setState(() => _showRankTab = !_showRankTab),
                icon: Icon(
                  _showRankTab ? Icons.dynamic_feed : Icons.leaderboard_outlined,
                  size: 18,
                ),
                label: Text(_showRankTab ? '分区动态' : '总榜排行'),
              ),
            ),
          IconButton(
            tooltip: '搜「${widget.tname}」相关视频',
            onPressed: () => Get.toNamed(
              '/searchResult',
              parameters: {
                'keyword': widget.tname,
                'searchType': SearchType.video.index.toString(),
              },
            ),
            icon: const Icon(Icons.search),
          ),
          MultitaskAppBarAction(
            title: '${widget.tname}${hasDynamic ? ' (#${widget.tid})' : ''}',
            subtitle: '分区实时流',
          ),
        ],
      ),
      body: Column(
        children: [
          if (!_showRankTab) _buildSortBar(cs),
          Expanded(
            child: _showRankTab && hasRank
                ? RankPage(initialType: widget.rankType)
                : switch (_state) {
                    Loading() => const Center(child: CircularProgressIndicator()),
                    Error(:final errMsg) => Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              errMsg == null || errMsg == 'OK'
                                  ? '该细分话题暂无更多直连动态，可点右上角全站搜索'
                                  : '加载分区流失败：$errMsg',
                            ),
                            const SizedBox(height: 10),
                            FilledButton.tonal(
                              onPressed: _loadDynamic,
                              child: const Text('重试'),
                            ),
                          ],
                        ),
                      ),
                    Success(:final response) => response.isEmpty
                        ? Center(
                            child: FilledButton.tonal(
                              onPressed: hasRank
                                  ? () => setState(() => _showRankTab = true)
                                  : _loadDynamic,
                              child: Text(hasRank ? '查看所属排行榜' : '重新加载'),
                            ),
                          )
                        : RefreshIndicator(
                            onRefresh: _loadDynamic,
                            child: ListView.separated(
                              controller: _scrollController,
                              physics: const AlwaysScrollableScrollPhysics(),
                              padding: const EdgeInsets.all(12),
                              itemCount: response.length + 1,
                              separatorBuilder: (_, _) =>
                                  const SizedBox(height: 8),
                              itemBuilder: (context, idx) {
                                if (idx >= response.length) {
                                  if (_isLoadingMore) {
                                    return const Padding(
                                      padding: EdgeInsets.symmetric(
                                        vertical: 14,
                                      ),
                                      child: Row(
                                        mainAxisAlignment:
                                            MainAxisAlignment.center,
                                        children: [
                                          SizedBox(
                                            width: 16,
                                            height: 16,
                                            child: CircularProgressIndicator(
                                              strokeWidth: 2,
                                            ),
                                          ),
                                          SizedBox(width: 8),
                                          Text('正在加载下一页...'),
                                        ],
                                      ),
                                    );
                                  }
                                  if (_loadMoreError != null) {
                                    return Center(
                                      child: TextButton.icon(
                                        onPressed: _loadMore,
                                        icon: const Icon(
                                          Icons.refresh_rounded,
                                          size: 16,
                                        ),
                                        label: const Text('下一页加载失败，点击重试'),
                                      ),
                                    );
                                  }
                                  if (!_hasMore) {
                                    return Padding(
                                      padding: const EdgeInsets.symmetric(
                                        vertical: 14,
                                      ),
                                      child: Center(
                                        child: Text(
                                          '已全部加载 · 共 ${response.length} 条',
                                          style: TextStyle(
                                            fontSize: 12,
                                            color: cs.outline,
                                          ),
                                        ),
                                      ),
                                    );
                                  }
                                  return Center(
                                    child: TextButton(
                                      onPressed: _loadMore,
                                      child: const Text('上滑自动加载 / 点击获取下一页'),
                                    ),
                                  );
                                }
                                final item = response[idx];
                                return ListTile(
                                  tileColor: cs.surfaceContainerLow,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  leading: item.cover != null &&
                                          item.cover!.isNotEmpty
                                      ? ClipRRect(
                                          borderRadius: BorderRadius.circular(8),
                                          child: Image.network(
                                            item.cover!,
                                            width: 96,
                                            height: 60,
                                            fit: BoxFit.cover,
                                            errorBuilder: (_, _, _) => Container(
                                              width: 96,
                                              height: 60,
                                              color: cs.surfaceContainerHighest,
                                              child: const Icon(
                                                Icons.play_circle_outline,
                                              ),
                                            ),
                                          ),
                                        )
                                      : null,
                                  title: Text(
                                    item.title,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  subtitle: Text(
                                    '${item.owner.name ?? 'UP'} · 播放 ${NumUtils.numFormat(item.stat.view)} · ${DurationUtils.formatDuration(item.duration)}',
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      color: cs.outline,
                                    ),
                                  ),
                                  onTap: () => PageUtils.toVideoPage(
                                    aid: item.aid,
                                    bvid: item.bvid,
                                    cid: item.cid ?? 0,
                                    cover: item.cover,
                                    title: item.title,
                                  ),
                                );
                              },
                            ),
                          ),
                  },
          ),
        ],
      ),
    );
  }
}

/// 视频投稿分区展示胶囊标签（支持点击跳转分区热门榜）
class VideoPartitionChip extends StatelessWidget {
  const VideoPartitionChip({
    super.key,
    required this.tname,
    this.tid,
    this.compact = false,
  });

  final String tname;
  final int? tid;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final chip = Material(
      color: cs.secondaryContainer.withValues(alpha: 0.65),
      borderRadius: BorderRadius.circular(compact ? 4 : 6),
      child: InkWell(
        borderRadius: BorderRadius.circular(compact ? 4 : 6),
        onTap: () => PartitionUtils.openPartition(tid: tid, tname: tname),
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: compact ? 5 : 8,
            vertical: compact ? 1.5 : 3,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.tag_rounded,
                size: compact ? 11 : 13,
                color: cs.onSecondaryContainer,
              ),
              SizedBox(width: compact ? 2 : 4),
              Flexible(
                child: Text(
                  tname,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  softWrap: false,
                  style: TextStyle(
                    fontSize: compact ? 10.5 : 12,
                    fontWeight: FontWeight.w500,
                    color: cs.onSecondaryContainer,
                  ),
                ),
              ),
              if (!compact && tid != null && tid! > 0) ...[
                const SizedBox(width: 4),
                Text(
                  '#$tid',
                  style: TextStyle(
                    fontSize: 10.5,
                    color: cs.onSecondaryContainer.withValues(alpha: 0.7),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
    if (compact) {
      return LayoutBuilder(
        builder: (context, constraints) {
          if (constraints.hasBoundedWidth && constraints.maxWidth < 36) {
            return const SizedBox.shrink();
          }
          return chip;
        },
      );
    }
    return chip;
  }
}
