import 'package:PiliPlus/grpc/audio.dart';
import 'package:PiliPlus/grpc/bilibili/app/listener/v1.pb.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/http/search.dart';
import 'package:PiliPlus/models/common/search/search_type.dart';
import 'package:PiliPlus/models/search/result.dart';
import 'package:PiliPlus/pages/audio/view.dart';
import 'package:PiliPlus/pages/common/common_list_controller.dart';
import 'package:fixnum/fixnum.dart' show Int64;
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';

class PodcastPickController
    extends CommonListController<PickFeedResp, PickCard> {
  Int64? _offset;
  String _rcmdNext = '';
  bool _useRcmdFallback = false;

  @override
  void onInit() {
    super.onInit();
    queryData();
  }

  @override
  List<PickCard>? getDataList(PickFeedResp response) {
    if (_useRcmdFallback) {
      if (_rcmdNext.isEmpty) {
        isEnd = true;
      }
      return response.cards;
    }
    final nextOffset = response.hasOffset() ? response.offset : null;
    if (nextOffset == null || nextOffset == _offset || response.cards.isEmpty) {
      isEnd = true;
    } else {
      _offset = nextOffset;
    }
    return response.cards;
  }

  @override
  Future<void> onRefresh() {
    _offset = null;
    _rcmdNext = '';
    _useRcmdFallback = false;
    return super.onRefresh();
  }

  @override
  Future<LoadingState<PickFeedResp>> customGetData() async {
    if (!_useRcmdFallback) {
      final res = await AudioGrpc.pickFeed(offset: _offset);
      if (res case Success(:final response) when response.cards.isNotEmpty) {
        return res;
      }
      if (page == 1 && _offset == null) {
        final zeroTry = await AudioGrpc.pickFeed(offset: Int64.ZERO);
        if (zeroTry case Success(:final response) when response.cards.isNotEmpty) {
          return zeroTry;
        }
      }
      // 部分账号/地区下 B 站每日精选 PickFeed 返回空列表时，自动用官方随心听顶卡详情 + 精选音频构建每日精选流
      _useRcmdFallback = true;
      if (page > 1) {
        isEnd = true;
        return Success(PickFeedResp());
      }
    }

    final rcmdRes = await AudioGrpc.rcmdPlaylist(
      from: RcmdPlaylistReq_RcmdFrom.INDEX_ENTRY,
      needTopCards: page == 1,
      next: _rcmdNext,
    );
    if (rcmdRes case Error(:final errMsg)) {
      return Error(errMsg);
    }
    final rcmd = (rcmdRes as Success<RcmdPlaylistResp>).response;
    _rcmdNext = rcmd.nextPage.next;

    final builtCards = <PickCard>[];

    // 1. 拉取顶部官方精选卡详情
    if (page == 1 && rcmd.topCards.isNotEmpty) {
      final detailFutures = <Future<PickCard?>>[];
      for (final tc in rcmd.topCards.take(4)) {
        if (tc.hasPickToday() &&
            tc.pickToday.pickCardId > Int64.ZERO &&
            tc.pickToday.pickId > Int64.ZERO) {
          detailFutures.add(() async {
            final dRes = await AudioGrpc.pickCardDetail(
              cardId: tc.pickToday.pickCardId,
              pickId: tc.pickToday.pickId,
            );
            if (dRes case Success(:final response)
                when response.modules.isNotEmpty) {
              return PickCard(
                pickId: response.pickId,
                cardId: response.cardId,
                cardName: tc.title.isNotEmpty ? tc.title : '今日精选播单',
                modules: response.modules,
              );
            }
            return null;
          }());
        }
      }
      final topPickCards = await Future.wait(detailFutures);
      for (final card in topPickCards) {
        if (card != null) {
          builtCards.add(card);
        }
      }
    }

    // 2. 将线上随心听精选音频按分组组装为精选卡片，保证图文封面/UP主/播放数完整展示
    if (rcmd.list.isNotEmpty) {
      const groupSize = 4;
      const titles = <String>['今日编辑精选', '热门深度播客', '人气有声专栏', '精选沉浸陪伴'];
      for (int i = 0; i < rcmd.list.length; i += groupSize) {
        final chunk = rcmd.list.skip(i).take(groupSize).toList();
        final groupIdx = (i ~/ groupSize) + (page - 1) * 5;
        final headerTitle =
            titles[groupIdx % titles.length] +
            (groupIdx >= titles.length ? ' #${groupIdx + 1}' : '');
        final firstCategory = chunk
            .map((e) => e.arc.rname)
            .where((r) => r.isNotEmpty)
            .firstOrNull;
        final modules = <CardModule>[
          CardModule(
            moduleHeader: PkcmHeader(
              title: headerTitle,
              desc: firstCategory != null && firstCategory.isNotEmpty
                  ? '$firstCategory · 在线精选实时同步'
                  : '在线精选音频 · 点击单曲或连播',
            ),
          ),
          for (final item in chunk)
            CardModule(
              moduleArchive: PkcmArchive(
                arc: PickArchive(
                  item: item.item,
                  title: item.arc.title,
                  owner: PickArchiveAuthor(
                    mid: item.owner.mid,
                    name: item.owner.name,
                  ),
                  cover: item.arc.cover,
                  duration: item.arc.duration,
                  parts: item.parts.length,
                  statView: item.stat.view,
                  statReply: item.stat.reply,
                  statViewVtText: item.stat.viewVtText,
                ),
                pickReason: item.arc.rname,
              ),
            ),
        ];
        builtCards.add(
          PickCard(
            pickId: Int64.ZERO,
            cardId: Int64.ZERO,
            cardName: headerTitle,
            modules: modules,
          ),
        );
      }
    }

    return Success(PickFeedResp(cards: builtCards));
  }
}

class PodcastRcmdController
    extends CommonListController<RcmdPlaylistResp, DetailItem> {
  String _next = '';
  final RxList<TopCard> topCards = <TopCard>[].obs;

  @override
  void onInit() {
    super.onInit();
    queryData();
  }

  @override
  List<DetailItem>? getDataList(RcmdPlaylistResp response) {
    if (page == 1 && response.topCards.isNotEmpty) {
      topCards.assignAll(response.topCards);
    }
    final nextCursor = response.nextPage.next;
    if (nextCursor.isEmpty) {
      isEnd = true;
    } else {
      _next = nextCursor;
    }
    return response.list;
  }

  @override
  Future<void> onRefresh() {
    _next = '';
    return super.onRefresh();
  }

  @override
  Future<LoadingState<RcmdPlaylistResp>> customGetData() =>
      AudioGrpc.rcmdPlaylist(next: _next);
}

class PodcastHistoryController
    extends CommonListController<PlayHistoryResp, DetailItem> {
  String _next = '';

  @override
  void onInit() {
    super.onInit();
    queryData();
  }

  @override
  List<DetailItem>? getDataList(PlayHistoryResp response) {
    isEnd = response.reachEnd || response.paginationReply.next.isEmpty;
    _next = response.paginationReply.next;
    return response.list;
  }

  @override
  Future<void> onRefresh() {
    _next = '';
    return super.onRefresh();
  }

  @override
  Future<LoadingState<PlayHistoryResp>> customGetData() =>
      AudioGrpc.playHistory(next: _next);

  Future<void> removeHistoryItem(DetailItem item) async {
    final res = await AudioGrpc.playHistoryDel(items: [item.item]);
    if (res.isSuccess) {
      if (loadingState.value case Success(:final response)) {
        if (response != null) {
          response.removeWhere((e) => e.item.oid == item.item.oid);
          loadingState.refresh();
        }
      }
      SmartDialog.showToast('已移除收听记录');
    } else {
      res.toast();
    }
  }
}

class PodcastSearchController
    extends CommonListController<SearchVideoData, SearchVideoItemModel> {
  String keyword = '';

  void search(String kw) {
    final trimmed = kw.trim();
    if (trimmed.isEmpty) return;
    keyword = trimmed;
    onReload();
  }

  @override
  List<SearchVideoItemModel>? getDataList(SearchVideoData response) {
    final list = response.list;
    if (list == null || list.isEmpty) {
      isEnd = true;
    }
    return list;
  }

  @override
  Future<LoadingState<SearchVideoData>> customGetData() {
    if (keyword.isEmpty) {
      return Future.value(Success(SearchVideoData(list: const [])));
    }
    return SearchHttp.searchByType<SearchVideoData>(
      searchType: SearchType.video,
      keyword: keyword,
      page: page,
      onSuccess: (_) {},
    );
  }
}

class PodcastFavController
    extends CommonListController<FavFolderListResp, FavFolder> {
  @override
  void onInit() {
    super.onInit();
    queryData();
  }

  @override
  List<FavFolder>? getDataList(FavFolderListResp response) {
    isEnd = true;
    return response.list;
  }

  @override
  Future<LoadingState<FavFolderListResp>> customGetData() =>
      AudioGrpc.favFolderList();
}

abstract final class PodcastLauncher {
  static void playPickArchive(PickCard card, PickArchive arc) {
    final item = arc.item;
    final hasPick = card.cardId > Int64.ZERO && card.pickId > Int64.ZERO;
    List<DetailItem>? syntheticPlaylist;
    if (!hasPick) {
      syntheticPlaylist = [
        for (final m in card.modules)
          if (m.hasModuleArchive())
            DetailItem(
              item: m.moduleArchive.arc.item,
              arc: BKArchive(
                title: m.moduleArchive.arc.title,
                cover: m.moduleArchive.arc.cover,
                duration: m.moduleArchive.arc.duration,
              ),
              owner: Author(
                mid: m.moduleArchive.arc.owner.mid,
                name: m.moduleArchive.arc.owner.name,
              ),
              stat: BKStat(
                view: m.moduleArchive.arc.statView.toInt(),
                reply: m.moduleArchive.arc.statReply.toInt(),
                viewVtText: m.moduleArchive.arc.statViewVtText,
              ),
            ),
      ];
    }
    AudioPage.toAudioPage(
      itemType: item.itemType == 0 ? 1 : item.itemType,
      id: hasPick ? card.cardId.toInt() : item.oid.toInt(),
      oid: item.oid.toInt(),
      subId: item.subId.map((e) => e.toInt()).toList(),
      from: hasPick ? PlaylistSource.PICK_CARD : PlaylistSource.UP_ARCHIVE,
      extraId: hasPick ? card.pickId.toInt() : null,
      initialPlaylist: syntheticPlaylist != null && syntheticPlaylist.length > 1
          ? syntheticPlaylist
          : null,
    );
  }

  static void playDetailItem(
    DetailItem detail, {
    PlaylistSource from = PlaylistSource.UP_ARCHIVE,
    int? id,
    int? extraId,
  }) {
    final item = detail.item;
    AudioPage.toAudioPage(
      itemType: item.itemType == 0 ? 1 : item.itemType,
      id: id ?? item.oid.toInt(),
      oid: item.oid.toInt(),
      subId: item.subId.map((e) => e.toInt()).toList(),
      from: from,
      extraId: extraId,
    );
  }

  static void playFavItem(FavFolder folder, FavItemDetail favItem) {
    final item = favItem.item;
    AudioPage.toAudioPage(
      itemType: item.itemType == 0 ? 1 : item.itemType,
      id: folder.fid.toInt(),
      oid: item.oid.toInt(),
      subId: null,
      from: PlaylistSource.USER_FAVOURITE,
      extraId: folder.folderType,
    );
  }

  static Future<void> playVideoAsAudio({
    required int aid,
    int? cid,
  }) async {
    int? resolvedCid = cid;
    if (resolvedCid == null || resolvedCid <= 0) {
      resolvedCid = await SearchHttp.ab2c(aid: aid);
    }
    AudioPage.toAudioPage(
      itemType: 1,
      id: aid,
      oid: aid,
      subId: resolvedCid != null && resolvedCid > 0 ? [resolvedCid] : null,
      from: PlaylistSource.UP_ARCHIVE,
    );
  }
}
