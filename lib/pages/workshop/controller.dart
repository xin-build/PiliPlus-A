import 'package:PiliPlus/common/widgets/multitask/mini_window_route_scope.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/http/workshop.dart';
import 'package:PiliPlus/models_new/mall/mall_models.dart';
import 'package:PiliPlus/models_new/workshop/workshop_square.dart';
import 'package:PiliPlus/pages/common/common_list_controller.dart';
import 'package:PiliPlus/pages/mall/widgets/mall_detail_checkout_sheet.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/app_scheme.dart';
import 'package:collection/collection.dart';
import 'package:flutter/foundation.dart' show protected;
import 'package:flutter/material.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';

class WorkshopController
    extends CommonListController<WorkshopSquarePageData, WorkshopFeedCard> {
  WorkshopController({this.initialSource}) {
    _applyInitialSource(initialSource);
  }

  final String? initialSource;

  final RxList<WorkshopTabItem> tabs = WorkshopTabItem.defaults.obs;
  final RxInt selectedTabIndex = 0.obs;
  final RxList<WorkshopTabItem> subNavigates = <WorkshopTabItem>[].obs;
  final RxList<WorkshopOperationItem> operations = <WorkshopOperationItem>[].obs;
  final RxString selectedSubSource = ''.obs;

  final TextEditingController searchTextController = TextEditingController();
  final RxString searchQuery = ''.obs;
  final RxString searchSort = 'totalrank'.obs;
  final Rx<LoadingState<List<MallGoodsItem>>> searchResultsState =
      Rx<LoadingState<List<MallGoodsItem>>>(const Success<List<MallGoodsItem>>([]));
  final RxBool loadingMoreSearch = false.obs;
  final RxBool searchHasMore = false.obs;
  int _searchPage = 1;

  final RxSet<int> favItemsIds = <int>{}.obs;
  final RxSet<int> favBusyIds = <int>{}.obs;

  bool get isSearchMode => searchQuery.value.trim().isNotEmpty;

  WorkshopTabItem get currentTab =>
      tabs[selectedTabIndex.value.clamp(0, tabs.length - 1)];

  String get currentSource =>
      tabs.isNotEmpty ? currentTab.effectiveSource : '903';

  int get currentSourceInt =>
      tabs.isNotEmpty ? (currentTab.parsedSourceInt ?? 903) : 903;

  @override
  void onInit() {
    super.onInit();
    _applyInitialSource(initialSource);
    _loadTabsAndFeed();
    _syncFavItems();
  }

  @override
  void onClose() {
    searchTextController.dispose();
    super.onClose();
  }

  Future<void> _syncFavItems() async {
    if (!Accounts.main.isLogin) return;
    final res = await WorkshopHttp.favWorkshopGoods(page: 1, pageSize: 50);
    if (res case Success(:final response)) {
      final ids = (response.list ?? const [])
          .map((e) => e.itemsId)
          .whereType<int>()
          .toSet();
      if (ids.isNotEmpty) {
        favItemsIds.addAll(ids);
      }
    }
  }

  Future<void> applySearch(String raw, {String? sortType}) async {
    final kw = raw.trim();
    if (sortType != null && sortType.isNotEmpty) {
      searchSort.value = sortType;
    }
    searchQuery.value = kw;
    if (kw.isEmpty) {
      searchResultsState.value = const Success<List<MallGoodsItem>>([]);
      searchHasMore.value = false;
      return;
    }
    _searchPage = 1;
    searchHasMore.value = true;
    searchResultsState.value = LoadingState.loading();
    final res = await searchWorkshopGoods(
      keyword: kw,
      page: _searchPage,
      sortType: searchSort.value,
    );
    if (searchQuery.value != kw) return;
    searchResultsState.value = res;
    if (res case Success(:final response)) {
      searchHasMore.value = response.length >= 20;
    } else {
      searchHasMore.value = false;
    }
  }

  Future<void> loadMoreSearch() async {
    final kw = searchQuery.value.trim();
    if (kw.isEmpty || loadingMoreSearch.value || !searchHasMore.value) return;
    final current = searchResultsState.value;
    if (current is! Success<List<MallGoodsItem>>) return;
    loadingMoreSearch.value = true;
    _searchPage++;
    final res = await searchWorkshopGoods(
      keyword: kw,
      page: _searchPage,
      sortType: searchSort.value,
    );
    loadingMoreSearch.value = false;
    if (searchQuery.value != kw) return;
    if (res case Success(:final response)) {
      final seen = current.response.map((e) => e.itemsId).toSet();
      final dedup = response
          .where((e) => e.itemsId == 0 || seen.add(e.itemsId))
          .toList();
      searchResultsState.value = Success([...current.response, ...dedup]);
      searchHasMore.value = response.length >= 20;
    } else {
      _searchPage--;
      searchHasMore.value = false;
    }
  }

  void clearSearch() {
    searchTextController.clear();
    searchQuery.value = '';
    searchResultsState.value = const Success<List<MallGoodsItem>>([]);
    searchHasMore.value = false;
  }

  @protected
  Future<LoadingState<List<MallGoodsItem>>> searchWorkshopGoods({
    required String keyword,
    int page = 1,
    String sortType = 'totalrank',
  }) => WorkshopHttp.searchWorkshopGoods(
    keyword: keyword,
    page: page,
    sortType: sortType,
  );

  List<WorkshopFeedCard> filterLocalCards(List<WorkshopFeedCard> cards) {
    final q = searchQuery.value.trim().toLowerCase();
    if (q.isEmpty) return cards;
    return cards.where((c) {
      final hay = [
        c.title,
        c.userInfo?.uname,
        c.gfUpInfoVO?.text,
        c.salesDesc,
        ...c.belowLabels.map((e) => e.title),
        ...c.topLeftLabels.map((e) => e.title),
      ].whereType<String>().join(' ').toLowerCase();
      return hay.contains(q);
    }).toList();
  }

  static int? resolveItemsId(WorkshopFeedCard card) {
    final fromUrl = WorkshopHttp.parseItemsId(card.cardUrl);
    if (fromUrl != null && fromUrl > 0) return fromUrl;
    final fromContent = int.tryParse(card.contentId ?? '');
    if (fromContent != null &&
        fromContent > 0 &&
        (card.cardUrl?.contains('items') == true ||
            card.contentType == 'items' ||
            card.contentSubType == 'items')) {
      return fromContent;
    }
    return null;
  }

  Future<void> toggleItemsFav(int itemsId) async {
    if (itemsId <= 0 || favBusyIds.contains(itemsId)) return;
    if (!Accounts.main.isLogin) {
      SmartDialog.showToast('请先登录账号');
      return;
    }
    final nextFav = !favItemsIds.contains(itemsId);
    favBusyIds.add(itemsId);
    if (nextFav) {
      favItemsIds.add(itemsId);
    } else {
      favItemsIds.remove(itemsId);
    }
    final res = await setWorkshopFav(itemsId: itemsId, fav: nextFav);
    favBusyIds.remove(itemsId);
    if (res.isSuccess) {
      SmartDialog.showToast(nextFav ? '已加入工坊收藏' : '已取消工坊收藏');
    } else {
      if (nextFav) {
        favItemsIds.remove(itemsId);
      } else {
        favItemsIds.add(itemsId);
      }
      res.toast();
    }
  }

  @protected
  Future<LoadingState<void>> setWorkshopFav({
    required int itemsId,
    required bool fav,
  }) => WorkshopHttp.setWorkshopFav(itemsId: itemsId, fav: fav);

  static MallGoodsItem toMallGoodsItem(
    WorkshopFeedCard card, {
    required int itemsId,
  }) {
    final price = double.tryParse(card.netPrice?.netPrice ?? '') ?? 0.0;
    return MallGoodsItem(
      itemsId: itemsId,
      name: card.title?.trim().isNotEmpty == true
          ? card.title!.trim()
          : '工坊商品 #$itemsId',
      coverUrl: card.cover?.url ?? '',
      priceYuan: price,
      priceDesc: card.netPrice?.netPrice ?? '',
      pricePrefix: card.netPrice?.priceSymbol ?? '¥',
      shopId: WorkshopHttp.parseShopId(card.cardUrl) ?? 0,
      shopName: card.userInfo?.uname ?? '',
      jumpUrl: card.cardUrl ?? '',
      tags: card.belowLabels
          .map((e) => e.title ?? '')
          .where((e) => e.isNotEmpty)
          .toList(),
    );
  }

  void _applyInitialSource(String? src) {
    if (src == null || src.isEmpty) return;
    final clean = src.split('?').first;
    final targetInt = WorkshopTabItem.sourceIntFromUrl(clean);
    final idx = tabs.indexWhere(
      (t) =>
          (targetInt != null && t.parsedSourceInt == targetInt) ||
          t.effectiveSource.startsWith(clean) ||
          t.url?.startsWith(clean) == true,
    );
    if (idx != -1) {
      selectedTabIndex.value = idx;
    }
  }

  @protected
  Future<LoadingState<WorkshopTabListData>> fetchSelectTabs() =>
      WorkshopHttp.selectTabs(selectedSource: initialSource);

  Future<void> _loadTabsAndFeed() async {
    final res = await fetchSelectTabs();
    if (res case Success(:final response)) {
      if (response.navigateTabs.isNotEmpty) {
        // 合并服务端下发 Tab 与官方默认 Tab（避免匿名或地区策略仅返回单一 901 时丢失绘画工房/数码装机入口）
        final merged = <WorkshopTabItem>[];
        final seenSources = <int?>{};
        for (final t in WorkshopTabItem.defaults) {
          final serverMatch = response.navigateTabs.firstWhereOrNull(
            (s) =>
                s.parsedSourceInt != null &&
                s.parsedSourceInt == t.parsedSourceInt,
          );
          final chosen = serverMatch ?? t;
          merged.add(chosen);
          seenSources.add(chosen.parsedSourceInt);
        }
        for (final extra in response.navigateTabs) {
          if (!seenSources.contains(extra.parsedSourceInt)) {
            merged.add(extra);
            seenSources.add(extra.parsedSourceInt);
          }
        }
        tabs.assignAll(merged);
        if (initialSource != null && initialSource!.isNotEmpty) {
          _applyInitialSource(initialSource);
        }
      }
    }
    await queryData(true);
  }

  void onSelectTab(int index) {
    if (index < 0 || index >= tabs.length) return;
    if (selectedTabIndex.value == index && selectedSubSource.value.isEmpty) {
      return;
    }
    selectedTabIndex.value = index;
    selectedSubSource.value = '';
    subNavigates.clear();
    operations.clear();
    onReload();
  }

  void onSelectSubNavigate(String? subSource) {
    final next = subSource ?? '';
    if (selectedSubSource.value == next) return;
    selectedSubSource.value = next;
    onReload();
  }

  @override
  List<WorkshopFeedCard>? getDataList(WorkshopSquarePageData response) {
    if (page == 1) {
      if (response.navigates.isNotEmpty) {
        subNavigates.assignAll(response.navigates);
      }
      operations.assignAll(response.operations);
    }
    final existing = loadingState.value.dataOrNull;
    final repeatedOnly = page > 1 &&
        existing != null &&
        existing.isNotEmpty &&
        response.cards.isNotEmpty &&
        response.cards.every(
          (c) =>
              c.cardUrl != null &&
              existing.any((e) => e.cardUrl == c.cardUrl),
        );
    isEnd = response.cards.isEmpty || repeatedOnly;
    return repeatedOnly ? const <WorkshopFeedCard>[] : response.cards;
  }

  @override
  Future<LoadingState<WorkshopSquarePageData>> customGetData() =>
      WorkshopHttp.squareFeeds(
        source: currentSource,
        subSource: selectedSubSource.value.isEmpty
            ? null
            : selectedSubSource.value,
        brush: page,
        isRefresh: page == 1,
      );

  static Future<void> openShop(
    int shopId, {
    String shopName = '',
    BuildContext? context,
  }) async {
    final params = {
      'shopId': '$shopId',
      if (shopName.isNotEmpty) 'shopName': shopName,
    };
    if (context != null && MiniWindowRouteScope.maybeOf(context) != null) {
      await RouteScope.pushNamed(context, '/mall', parameters: params);
    } else {
      await Get.toNamed('/mall', parameters: params);
    }
  }

  static Future<void> openMemberSpace(
    int mid, {
    BuildContext? context,
  }) async {
    final route = '/member?mid=$mid';
    if (context != null && MiniWindowRouteScope.maybeOf(context) != null) {
      await RouteScope.pushNamed(context, route, parameters: {'mid': '$mid'});
    } else {
      await Get.toNamed(route);
    }
  }

  static Future<void> openWorkshopUrl(
    String? rawUrl, {
    WorkshopFeedCard? card,
    BuildContext? context,
  }) async {
    final normalized = normalizeWorkshopUrl(rawUrl);
    if (normalized == null || normalized.isEmpty) {
      SmartDialog.showToast('暂无详情链接');
      return;
    }
    final resolvedCtx = context ?? Get.context;
    final itemsId =
        WorkshopHttp.parseItemsId(normalized) ??
        (card != null ? resolveItemsId(card) : null);
    if (itemsId != null && itemsId > 0 && resolvedCtx != null) {
      final preview = card != null
          ? toMallGoodsItem(card, itemsId: itemsId)
          : MallGoodsItem(
              itemsId: itemsId,
              name: '工坊商品 #$itemsId',
              shopId: WorkshopHttp.parseShopId(normalized) ?? 0,
              jumpUrl: normalized,
            );
      await MallItemDetailPanel.showSheet(
        resolvedCtx,
        item: preview,
        onOpenShop: (sid, sname) =>
            openShop(sid, shopName: sname, context: resolvedCtx),
      );
      return;
    }
    final shopId = WorkshopHttp.parseShopId(normalized);
    if (shopId != null && shopId > 0) {
      await openShop(shopId, shopName: card?.userInfo?.uname ?? '', context: resolvedCtx);
      return;
    }
    final uri = Uri.tryParse(normalized);
    if (uri != null) {
      await PiliScheme.routePush(uri);
      return;
    }
    if (resolvedCtx != null && MiniWindowRouteScope.maybeOf(resolvedCtx) != null) {
      await RouteScope.pushNamed(
        resolvedCtx,
        '/webview',
        parameters: {'url': normalized},
      );
      return;
    }
    await Get.toNamed('/webview', parameters: {'url': normalized});
  }
}
