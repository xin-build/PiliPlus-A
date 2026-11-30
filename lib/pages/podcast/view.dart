import 'package:PiliPlus/common/style.dart';
import 'package:PiliPlus/common/widgets/flutter/refresh_indicator.dart';
import 'package:PiliPlus/common/widgets/image/network_img_layer.dart';
import 'package:PiliPlus/common/widgets/loading_widget/http_error.dart';
import 'package:PiliPlus/grpc/audio.dart';
import 'package:PiliPlus/grpc/bilibili/app/listener/v1.pb.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/models/search/result.dart';
import 'package:PiliPlus/pages/audio/controller.dart';
import 'package:PiliPlus/pages/audio/view.dart';
import 'package:PiliPlus/pages/podcast/controller.dart';
import 'package:PiliPlus/utils/duration_utils.dart';
import 'package:PiliPlus/utils/grid.dart';
import 'package:PiliPlus/utils/num_utils.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

class PodcastPage extends StatefulWidget {
  const PodcastPage({super.key, this.controllerTag});

  final String? controllerTag;

  @override
  State<PodcastPage> createState() => _PodcastPageState();
}

class _PodcastPageState extends State<PodcastPage>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;
  final TextEditingController _searchCtr = TextEditingController();
  final RxString _filterQuery = ''.obs;
  bool _showSearchBar = false;
  bool _showOnlineSearch = false;
  late final PodcastSearchController _searchController = Get.put(
    PodcastSearchController(),
    tag: widget.controllerTag,
  );

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this);
  }

  @override
  void dispose() {
    _tabController.dispose();
    _searchCtr.dispose();
    final tag = widget.controllerTag;
    if (tag != null) {
      Get.delete<PodcastPickController>(tag: tag, force: true);
      Get.delete<PodcastRcmdController>(tag: tag, force: true);
      Get.delete<PodcastHistoryController>(tag: tag, force: true);
      Get.delete<PodcastFavController>(tag: tag, force: true);
      Get.delete<PodcastSearchController>(tag: tag, force: true);
    }
    super.dispose();
  }

  void _submitOnlineSearch() {
    final kw = _searchCtr.text.trim();
    if (kw.isEmpty) {
      setState(() => _showOnlineSearch = false);
      return;
    }
    setState(() => _showOnlineSearch = true);
    _searchController.search(kw);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('听视频 · 播客广场'),
        actions: [
          IconButton(
            tooltip: _showSearchBar ? '收起搜索' : '搜索听视频/播客',
            onPressed: () {
              setState(() {
                _showSearchBar = !_showSearchBar;
                if (!_showSearchBar) {
                  _searchCtr.clear();
                  _filterQuery.value = '';
                  _showOnlineSearch = false;
                }
              });
            },
            icon: Icon(
              _showSearchBar ? Icons.search_off_rounded : Icons.search_rounded,
            ),
          ),
        ],
        bottom: _showOnlineSearch
            ? null
            : TabBar(
                controller: _tabController,
                tabs: const [
                  Tab(text: '每日精选'),
                  Tab(text: '随心听'),
                  Tab(text: '历史与播单'),
                ],
              ),
      ),
      body: SafeArea(
        child: Column(
          children: [
            if (_showSearchBar)
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  Style.safeSpace,
                  8,
                  Style.safeSpace,
                  4,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _searchCtr,
                        autofocus: true,
                        textInputAction: TextInputAction.search,
                        decoration: InputDecoration(
                          hintText: '过滤当前列表或按回车全站搜视频来听...',
                          prefixIcon: const Icon(Icons.search_rounded, size: 18),
                          suffixIcon: _searchCtr.text.isNotEmpty
                              ? IconButton(
                                  onPressed: () {
                                    _searchCtr.clear();
                                    _filterQuery.value = '';
                                    setState(() => _showOnlineSearch = false);
                                  },
                                  icon: const Icon(
                                    Icons.clear_rounded,
                                    size: 16,
                                  ),
                                )
                              : null,
                          isDense: true,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        onChanged: (v) {
                          _filterQuery.value = v.trim();
                          setState(() {});
                        },
                        onSubmitted: (_) => _submitOnlineSearch(),
                      ),
                    ),
                    const SizedBox(width: 8),
                    FilledButton.tonal(
                      onPressed: _submitOnlineSearch,
                      child: Text(_showOnlineSearch ? '重搜' : '全站搜'),
                    ),
                    if (_showOnlineSearch) ...[
                      const SizedBox(width: 4),
                      TextButton(
                        onPressed: () =>
                            setState(() => _showOnlineSearch = false),
                        child: const Text('返回'),
                      ),
                    ],
                  ],
                ),
              ),
            Expanded(
              child: _showOnlineSearch
                  ? _OnlinePodcastSearchView(controller: _searchController)
                  : TabBarView(
                      controller: _tabController,
                      children: [
                        _PickFeedTab(
                          controllerTag: widget.controllerTag,
                          filterQuery: _filterQuery,
                        ),
                        _RcmdPlaylistTab(
                          controllerTag: widget.controllerTag,
                          filterQuery: _filterQuery,
                        ),
                        _LibraryTab(
                          controllerTag: widget.controllerTag,
                          filterQuery: _filterQuery,
                        ),
                      ],
                    ),
            ),
            Obx(() {
              final activeCtr = AudioController.activeInstance.value;
              if (activeCtr == null) return const SizedBox.shrink();
              final item = activeCtr.audioItem.value;
              final playing = activeCtr.isAudioPlaying.value;
              return Material(
                elevation: 6,
                color: cs.surfaceContainerHigh,
                child: InkWell(
                  onTap: AudioPage.toActiveAudioPage,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    child: Row(
                      children: [
                        if (item != null && item.arc.cover.isNotEmpty)
                          ClipRRect(
                            borderRadius: BorderRadius.circular(6),
                            child: NetworkImgLayer(
                              src: item.arc.cover,
                              width: 40,
                              height: 40,
                            ),
                          )
                        else
                          CircleAvatar(
                            radius: 20,
                            backgroundColor: cs.primaryContainer,
                            child: Icon(
                              Icons.headphones_rounded,
                              color: cs.primary,
                              size: 20,
                            ),
                          ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                item?.arc.title.isNotEmpty == true
                                    ? item!.arc.title
                                    : '正在后台收听...',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              if (item != null && item.owner.name.isNotEmpty)
                                Text(
                                  item.owner.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: cs.outline,
                                  ),
                                ),
                            ],
                          ),
                        ),
                        IconButton(
                          tooltip: playing ? '暂停' : '继续播放',
                          onPressed: activeCtr.playOrPause,
                          icon: Icon(
                            playing
                                ? Icons.pause_circle_filled_rounded
                                : Icons.play_circle_filled_rounded,
                            size: 28,
                            color: cs.primary,
                          ),
                        ),
                        IconButton(
                          tooltip: '下一首',
                          onPressed: () => activeCtr.playNext(nextPart: true),
                          icon: const Icon(Icons.skip_next_rounded),
                        ),
                        IconButton(
                          tooltip: '关闭后台播放',
                          onPressed: AudioController.stopAndCloseActive,
                          icon: Icon(
                            Icons.close_rounded,
                            size: 18,
                            color: cs.outline,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            }),
          ],
        ),
      ),
    );
  }
}

class _OnlinePodcastSearchView extends StatelessWidget {
  const _OnlinePodcastSearchView({required this.controller});

  final PodcastSearchController controller;

  @override
  Widget build(BuildContext context) {
    return refreshIndicator(
      onRefresh: controller.onRefresh,
      child: CustomScrollView(
        controller: controller.scrollController,
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.all(Style.safeSpace),
            sliver: Obx(() {
              return switch (controller.loadingState.value) {
                Loading() => const SliverFillRemaining(
                    child: Center(child: CircularProgressIndicator()),
                  ),
                Success(:final response) =>
                  response != null && response.isNotEmpty
                      ? SliverList.separated(
                          itemCount: response.length,
                          separatorBuilder: (_, _) => const SizedBox(height: 6),
                          itemBuilder: (context, index) {
                            if (index == response.length - 1) {
                              controller.onLoadMore();
                            }
                            final SearchVideoItemModel item = response[index];
                            return Card(
                              margin: EdgeInsets.zero,
                              child: _PodcastTrackTile(
                                cover: item.cover ?? '',
                                title: item.title,
                                author: item.owner.name ?? '',
                                duration: item.duration,
                                viewText: NumUtils.numFormat(item.stat.view),
                                onTap: () {
                                  if (item.aid != null && item.aid! > 0) {
                                    PodcastLauncher.playVideoAsAudio(
                                      aid: item.aid!,
                                      cid: item.cid,
                                    );
                                  }
                                },
                              ),
                            );
                          },
                        )
                      : HttpError(
                          errMsg: '输入关键词搜索全站视频来收听',
                          onReload: controller.onReload,
                        ),
                Error(:final errMsg) => HttpError(
                    errMsg: errMsg,
                    onReload: controller.onReload,
                  ),
              };
            }),
          ),
        ],
      ),
    );
  }
}

class _PickFeedTab extends StatefulWidget {
  const _PickFeedTab({this.controllerTag, required this.filterQuery});

  final String? controllerTag;
  final RxString filterQuery;

  @override
  State<_PickFeedTab> createState() => _PickFeedTabState();
}

class _PickFeedTabState extends State<_PickFeedTab>
    with AutomaticKeepAliveClientMixin, GridMixin {
  late final PodcastPickController _controller = Get.put(
    PodcastPickController(),
    tag: widget.controllerTag,
  );

  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return refreshIndicator(
      onRefresh: _controller.onRefresh,
      child: CustomScrollView(
        controller: _controller.scrollController,
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverPadding(
            padding: EdgeInsets.fromLTRB(
              Style.safeSpace,
              8,
              Style.safeSpace,
              MediaQuery.viewPaddingOf(context).bottom + 32,
            ),
            sliver: Obx(() {
              final q = widget.filterQuery.value.toLowerCase();
              return switch (_controller.loadingState.value) {
                Loading() => gridSkeleton,
                Success(:final response) => () {
                  final filtered = response == null || q.isEmpty
                      ? response
                      : response.where((card) {
                          if (card.cardName.toLowerCase().contains(q)) {
                            return true;
                          }
                          return card.modules.any(
                            (m) =>
                                (m.hasModuleArchive() &&
                                    (m.moduleArchive.arc.title
                                            .toLowerCase()
                                            .contains(q) ||
                                        m.moduleArchive.arc.owner.name
                                            .toLowerCase()
                                            .contains(q))) ||
                                (m.hasModuleHeader() &&
                                    m.moduleHeader.title
                                        .toLowerCase()
                                        .contains(q)),
                          );
                        }).toList();
                  if (filtered != null && filtered.isNotEmpty) {
                    return SliverList.separated(
                      itemCount: filtered.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 12),
                      itemBuilder: (context, index) {
                        if (q.isEmpty && index == filtered.length - 1) {
                          _controller.onLoadMore();
                        }
                        return _PickCardView(card: filtered[index]);
                      },
                    );
                  }
                  return HttpError(
                    errMsg: q.isNotEmpty ? '没有匹配「$q」的精选内容，按回车可全站搜' : '暂无播客精选内容',
                    onReload: _controller.onReload,
                  );
                }(),
                Error(:final errMsg) => HttpError(
                    errMsg: errMsg,
                    onReload: _controller.onReload,
                  ),
              };
            }),
          ),
        ],
      ),
    );
  }
}

class _PickCardView extends StatelessWidget {
  const _PickCardView({required this.card});

  final PickCard card;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final header = card.modules
        .where((m) => m.hasModuleHeader())
        .map((m) => m.moduleHeader)
        .firstOrNull;
    final archives = card.modules
        .where((m) => m.hasModuleArchive() && m.moduleArchive.arc.title.isNotEmpty)
        .map((m) => m.moduleArchive)
        .toList();
    if (archives.isEmpty) {
      return const SizedBox.shrink();
    }
    return Card(
      margin: EdgeInsets.zero,
      shape: const RoundedRectangleBorder(borderRadius: Style.mdRadius),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.graphic_eq_rounded,
                  size: 18,
                  color: theme.colorScheme.primary,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    header?.title.isNotEmpty == true
                        ? header!.title
                        : (card.cardName.isNotEmpty ? card.cardName : '精选播单'),
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                if (archives.isNotEmpty)
                  TextButton.icon(
                    onPressed: () =>
                        PodcastLauncher.playPickArchive(card, archives.first.arc),
                    icon: const Icon(Icons.play_arrow_rounded, size: 18),
                    label: const Text('连播'),
                  ),
              ],
            ),
            if (header != null && header.desc.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Text(
                  header.desc,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.outline,
                  ),
                ),
              ),
            ...archives.map((mod) {
              final arc = mod.arc;
              return _PodcastTrackTile(
                cover: arc.cover,
                title: arc.title,
                author: arc.owner.name,
                duration: arc.duration.toInt(),
                viewText: arc.statView > 0
                    ? NumUtils.numFormat(arc.statView)
                    : arc.statViewVtText,
                reason: mod.pickReason,
                onTap: () => PodcastLauncher.playPickArchive(card, arc),
              );
            }),
          ],
        ),
      ),
    );
  }
}

class _RcmdPlaylistTab extends StatefulWidget {
  const _RcmdPlaylistTab({this.controllerTag, required this.filterQuery});

  final String? controllerTag;
  final RxString filterQuery;

  @override
  State<_RcmdPlaylistTab> createState() => _RcmdPlaylistTabState();
}

class _RcmdPlaylistTabState extends State<_RcmdPlaylistTab>
    with AutomaticKeepAliveClientMixin, GridMixin {
  late final PodcastRcmdController _controller = Get.put(
    PodcastRcmdController(),
    tag: widget.controllerTag,
  );

  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return refreshIndicator(
      onRefresh: _controller.onRefresh,
      child: CustomScrollView(
        controller: _controller.scrollController,
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverPadding(
            padding: EdgeInsets.fromLTRB(
              Style.safeSpace,
              8,
              Style.safeSpace,
              MediaQuery.viewPaddingOf(context).bottom + 32,
            ),
            sliver: Obx(() {
              final q = widget.filterQuery.value.toLowerCase();
              return switch (_controller.loadingState.value) {
                Loading() => gridSkeleton,
                Success(:final response) => () {
                  final filtered = response == null || q.isEmpty
                      ? response
                      : response
                            .where(
                              (item) =>
                                  item.arc.title.toLowerCase().contains(q) ||
                                  item.owner.name.toLowerCase().contains(q),
                            )
                            .toList();
                  if (filtered != null && filtered.isNotEmpty) {
                    return SliverList.separated(
                      itemCount: filtered.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 6),
                      itemBuilder: (context, index) {
                        if (q.isEmpty && index == filtered.length - 1) {
                          _controller.onLoadMore();
                        }
                        final item = filtered[index];
                        return _DetailTrackCard(
                          item: item,
                          onTap: () => PodcastLauncher.playDetailItem(item),
                        );
                      },
                    );
                  }
                  return HttpError(
                    errMsg: q.isNotEmpty ? '没有匹配「$q」的随心听曲目' : '暂无随心听推荐',
                    onReload: _controller.onReload,
                  );
                }(),
                Error(:final errMsg) => HttpError(
                    errMsg: errMsg,
                    onReload: _controller.onReload,
                  ),
              };
            }),
          ),
        ],
      ),
    );
  }
}

class _LibraryTab extends StatefulWidget {
  const _LibraryTab({this.controllerTag, required this.filterQuery});

  final String? controllerTag;
  final RxString filterQuery;

  @override
  State<_LibraryTab> createState() => _LibraryTabState();
}

class _LibraryTabState extends State<_LibraryTab>
    with AutomaticKeepAliveClientMixin, GridMixin {
  late final PodcastHistoryController _historyCtr = Get.put(
    PodcastHistoryController(),
    tag: widget.controllerTag,
  );
  late final PodcastFavController _favCtr = Get.put(
    PodcastFavController(),
    tag: widget.controllerTag,
  );
  bool _showHistory = true;

  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: Style.safeSpace,
            vertical: 8,
          ),
          child: Row(
            children: [
              ChoiceChip(
                label: const Text('收听历史'),
                selected: _showHistory,
                onSelected: (_) => setState(() => _showHistory = true),
              ),
              const SizedBox(width: 8),
              ChoiceChip(
                label: const Text('我的播单与收藏夹'),
                selected: !_showHistory,
                onSelected: (_) => setState(() => _showHistory = false),
              ),
            ],
          ),
        ),
        Expanded(
          child: _showHistory ? _buildHistory() : _buildFavFolders(),
        ),
      ],
    );
  }

  Widget _buildHistory() {
    return refreshIndicator(
      onRefresh: _historyCtr.onRefresh,
      child: CustomScrollView(
        controller: _historyCtr.scrollController,
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: Style.safeSpace),
            sliver: Obx(() {
              final q = widget.filterQuery.value.toLowerCase();
              return switch (_historyCtr.loadingState.value) {
                Loading() => gridSkeleton,
                Success(:final response) => () {
                  final filtered = response == null || q.isEmpty
                      ? response
                      : response
                            .where(
                              (item) =>
                                  item.arc.title.toLowerCase().contains(q) ||
                                  item.owner.name.toLowerCase().contains(q),
                            )
                            .toList();
                  if (filtered != null && filtered.isNotEmpty) {
                    return SliverList.separated(
                      itemCount: filtered.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 6),
                      itemBuilder: (context, index) {
                        if (q.isEmpty && index == filtered.length - 1) {
                          _historyCtr.onLoadMore();
                        }
                        final item = filtered[index];
                        return _DetailTrackCard(
                          item: item,
                          subtitleExtra: item.historyTag,
                          onTap: () => PodcastLauncher.playDetailItem(item),
                          onDelete: () => _historyCtr.removeHistoryItem(item),
                        );
                      },
                    );
                  }
                  return HttpError(
                    errMsg: q.isNotEmpty ? '没有匹配「$q」的历史记录' : '暂无听视频历史记录',
                    onReload: _historyCtr.onReload,
                  );
                }(),
                Error(:final errMsg) => HttpError(
                    errMsg: errMsg,
                    onReload: _historyCtr.onReload,
                  ),
              };
            }),
          ),
        ],
      ),
    );
  }

  Widget _buildFavFolders() {
    return refreshIndicator(
      onRefresh: _favCtr.onRefresh,
      child: CustomScrollView(
        controller: _favCtr.scrollController,
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: Style.safeSpace),
            sliver: Obx(() {
              final q = widget.filterQuery.value.toLowerCase();
              return switch (_favCtr.loadingState.value) {
                Loading() => gridSkeleton,
                Success(:final response) => () {
                  final filtered = response == null || q.isEmpty
                      ? response
                      : response
                            .where(
                              (f) =>
                                  f.name.toLowerCase().contains(q) ||
                                  f.owner.name.toLowerCase().contains(q),
                            )
                            .toList();
                  if (filtered != null && filtered.isNotEmpty) {
                    return SliverList.separated(
                      itemCount: filtered.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 6),
                      itemBuilder: (context, index) {
                        final folder = filtered[index];
                        return Card(
                          margin: EdgeInsets.zero,
                          child: ListTile(
                            leading: NetworkImgLayer(
                              src: folder.cover,
                              width: 52,
                              height: 52,
                            ),
                            title: Text(
                              folder.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            subtitle: Text(
                              '${folder.count} 个音频 · ${folder.owner.name}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            trailing: const Icon(Icons.chevron_right),
                            onTap: () => _openFolderSheet(folder),
                          ),
                        );
                      },
                    );
                  }
                  return HttpError(
                    errMsg: q.isNotEmpty ? '没有匹配「$q」的播单收藏夹' : '暂无播单收藏夹',
                    onReload: _favCtr.onReload,
                  );
                }(),
                Error(:final errMsg) => HttpError(
                    errMsg: errMsg,
                    onReload: _favCtr.onReload,
                  ),
              };
            }),
          ),
        ],
      ),
    );
  }

  Future<void> _openFolderSheet(FavFolder folder) async {
    await showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (_) => _FavFolderSheet(folder: folder),
    );
  }
}

class _FavFolderSheet extends StatefulWidget {
  const _FavFolderSheet({required this.folder});

  final FavFolder folder;

  @override
  State<_FavFolderSheet> createState() => _FavFolderSheetState();
}

class _FavFolderSheetState extends State<_FavFolderSheet> {
  final List<FavItemDetail> _items = [];
  bool _loading = true;
  bool _loadingMore = false;
  bool _hasMore = true;
  int _total = 0;
  String? _error;

  @override
  void initState() {
    super.initState();
    _fetch(refresh: true);
  }

  Future<void> _fetch({bool refresh = false}) async {
    if (refresh) {
      setState(() {
        _loading = true;
        _error = null;
      });
    } else {
      if (_loadingMore || !_hasMore) return;
      setState(() => _loadingMore = true);
    }
    final last = refresh || _items.isEmpty ? null : _items.last.item;
    final res = await AudioGrpc.favFolderDetail(
      fid: widget.folder.fid,
      folderType: widget.folder.folderType,
      lastItem: last,
      needFolderInfo: refresh,
    );
    if (!mounted) return;
    setState(() {
      _loading = false;
      _loadingMore = false;
      if (res case Success(:final response)) {
        if (refresh) _items.clear();
        final existing = _items.map((e) => e.item.oid).toSet();
        final added = response.list
            .where((e) => existing.add(e.item.oid))
            .toList();
        _items.addAll(added);
        _total = response.total;
        _hasMore = !response.reachEnd && added.isNotEmpty;
      } else if (res case Error(:final errMsg)) {
        _error = errMsg ?? '加载播单失败';
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.7,
      builder: (context, scrollCtrl) => Column(
        children: [
          ListTile(
            title: Text(widget.folder.name),
            subtitle: Text('共 $_total 个条目 · 已加载 ${_items.length}'),
            trailing: _items.isNotEmpty
                ? FilledButton.tonalIcon(
                    onPressed: () {
                      Navigator.pop(context);
                      PodcastLauncher.playFavItem(widget.folder, _items.first);
                    },
                    icon: const Icon(Icons.play_arrow_rounded, size: 18),
                    label: const Text('全部连播'),
                  )
                : null,
          ),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _error != null && _items.isEmpty
                ? Center(
                    child: TextButton(
                      onPressed: () => _fetch(refresh: true),
                      child: Text('$_error · 点击重试'),
                    ),
                  )
                : ListView.builder(
                    controller: scrollCtrl,
                    itemCount: _items.length + (_hasMore ? 1 : 0),
                    itemBuilder: (context, idx) {
                      if (idx >= _items.length) {
                        if (!_loadingMore) {
                          _fetch(refresh: false);
                        }
                        return const Padding(
                          padding: EdgeInsets.symmetric(vertical: 14),
                          child: Center(
                            child: SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            ),
                          ),
                        );
                      }
                      final favItem = _items[idx];
                      return _PodcastTrackTile(
                        cover: favItem.cover,
                        title: favItem.name,
                        author: favItem.owner.name,
                        duration: favItem.duration.toInt(),
                        viewText: NumUtils.numFormat(favItem.stat.view),
                        onTap: () {
                          Navigator.pop(context);
                          PodcastLauncher.playFavItem(widget.folder, favItem);
                        },
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

class _DetailTrackCard extends StatelessWidget {
  const _DetailTrackCard({
    required this.item,
    required this.onTap,
    this.subtitleExtra,
    this.onDelete,
  });

  final DetailItem item;
  final VoidCallback onTap;
  final String? subtitleExtra;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: EdgeInsets.zero,
      child: _PodcastTrackTile(
        cover: item.arc.cover,
        title: item.arc.title,
        author: item.owner.name,
        duration: item.arc.duration.toInt(),
        viewText: NumUtils.numFormat(item.stat.view),
        reason: subtitleExtra,
        onTap: onTap,
        onAddNext: AudioController.activeInstance.value != null
            ? () => AudioController.activeInstance.value!.addNextTrack(item)
            : null,
        onDelete: onDelete,
      ),
    );
  }
}

class _PodcastTrackTile extends StatelessWidget {
  const _PodcastTrackTile({
    required this.cover,
    required this.title,
    required this.author,
    required this.duration,
    required this.viewText,
    required this.onTap,
    this.reason,
    this.onAddNext,
    this.onDelete,
  });

  final String cover;
  final String title;
  final String author;
  final int duration;
  final String viewText;
  final String? reason;
  final VoidCallback onTap;
  final VoidCallback? onAddNext;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final durStr = duration > 0 ? DurationUtils.formatDuration(duration) : '';
    final subParts = [
      if (author.isNotEmpty) author,
      if (durStr.isNotEmpty) durStr,
      if (viewText.isNotEmpty) '$viewText 播放',
    ];
    return InkWell(
      borderRadius: Style.mdRadius,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        child: Row(
          children: [
            NetworkImgLayer(src: cover, width: 64, height: 48),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title.isNotEmpty ? title : '未命名音频',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 14),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    subParts.join(' · '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, color: colorScheme.outline),
                  ),
                  if (reason != null && reason!.isNotEmpty)
                    Text(
                      reason!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11,
                        color: colorScheme.primary,
                      ),
                    ),
                ],
              ),
            ),
            if (onAddNext != null)
              IconButton(
                tooltip: '添加至下一首',
                visualDensity: VisualDensity.compact,
                onPressed: onAddNext,
                icon: Icon(
                  Icons.playlist_add_rounded,
                  color: colorScheme.onSurfaceVariant,
                  size: 20,
                ),
              ),
            if (onDelete != null)
              IconButton(
                tooltip: '删除记录',
                visualDensity: VisualDensity.compact,
                onPressed: onDelete,
                icon: Icon(
                  Icons.delete_outline_rounded,
                  color: colorScheme.outline,
                  size: 19,
                ),
              ),
            Icon(Icons.play_circle_outline, color: colorScheme.primary),
          ],
        ),
      ),
    );
  }
}
