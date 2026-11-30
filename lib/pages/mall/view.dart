import 'package:PiliPlus/common/widgets/badge.dart';
import 'package:PiliPlus/common/widgets/image/network_img_layer.dart';
import 'package:PiliPlus/common/widgets/loading_widget/http_error.dart';
import 'package:PiliPlus/common/widgets/multitask/multitask_overlay.dart';
import 'package:PiliPlus/common/widgets/share/bili_share_sheet.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/http/mall.dart';
import 'package:PiliPlus/models/common/badge_type.dart';
import 'package:PiliPlus/models/common/image_type.dart';
import 'package:PiliPlus/models_new/mall/mall_models.dart';
import 'package:PiliPlus/pages/mall/widgets/mall_detail_checkout_sheet.dart';
import 'package:PiliPlus/pages/mall/widgets/mall_native_dialogs.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/num_utils.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

/// Bilibili 会员购 · 商家小店 · 心愿单 · 购物车/订单 · 一起看放映厅
class MallPage extends StatefulWidget {
  const MallPage({
    super.key,
    this.initialTab = 0,
    this.initialKeyword,
    this.initialShopId,
    this.initialShopName,
    this.injectedFeed,
    this.injectedOrders,
    this.injectedCart,
    this.injectedFreyaMovies,
  });

  final int initialTab;
  final String? initialKeyword;
  final String? initialShopId;
  final String? initialShopName;
  final List<MallGoodsItem>? injectedFeed;
  final List<MallOrderItem>? injectedOrders;
  final MallCartSummary? injectedCart;
  final List<FreyaMovieItem>? injectedFreyaMovies;

  @override
  State<MallPage> createState() => _MallPageState();
}

class _MallPageState extends State<MallPage>
    with SingleTickerProviderStateMixin {
  late final TabController _tabCtr;
  final TextEditingController _searchTextCtr = TextEditingController();
  final TextEditingController _roomIdTextCtr = TextEditingController();
  final TextEditingController _seasonIdTextCtr = TextEditingController();
  final TextEditingController _epIdTextCtr = TextEditingController();

  // Tab 0: 精选发现
  List<MallCategoryItem> _categories = MallCategoryItem.defaults;
  int _selectedCatIndex = 0;
  LoadingState<List<MallGoodsItem>> _feedState = LoadingState.loading();
  int _feedPage = 1;
  bool _loadingMoreFeed = false;
  MallGoodsItem? _selectedDetailItem;

  // Tab 1: 搜索与 UP/品牌小店
  LoadingState<List<MallGoodsItem>> _searchState = const Success([]);
  String? _activeShopId;
  String? _activeShopName;
  String _searchSort = 'totalrank';
  int _searchPage = 1;
  bool _loadingMoreSearch = false;
  bool _searchHasMore = true;

  // Tab 2: 心愿单
  LoadingState<List<MallGoodsItem>> _favState = LoadingState.loading();
  int _favPage = 1;
  bool _loadingMoreFav = false;
  bool _favHasMore = true;

  // Tab 3: 购物车与订单
  LoadingState<MallCartSummary> _cartState = LoadingState.loading();
  LoadingState<List<MallOrderItem>> _ordersState = LoadingState.loading();
  final TextEditingController _orderSearchCtr = TextEditingController();
  int _orderStatusFilter = 0;
  int _cartPage = 0;
  bool _loadingMoreCart = false;
  int _orderPage = 0;
  bool _loadingMoreOrders = false;
  bool _orderHasMore = true;
  final Set<int> _selectedCartIds = {};
  bool _cartBusy = false;

  // Tab 4: 一起看放映厅
  final TextEditingController _freyaSearchTextCtr = TextEditingController();
  LoadingState<TogetherWatchRoomInfo?> _roomState = const Success(null);
  bool _creatingRoom = false;
  bool _createOpenRoom = true;
  List<FreyaTabItem> _freyaTabs = const [];
  int? _selectedFreyaTabType;
  LoadingState<List<FreyaMovieItem>> _freyaMoviesState = const Success([]);

  @override
  void initState() {
    super.initState();
    final args = Get.arguments is Map ? Get.arguments as Map : const {};
    final startTab = int.tryParse(Get.parameters['tab'] ?? '') ??
        (args['tab'] is int ? args['tab'] as int : widget.initialTab);
    final initKw =
        Get.parameters['keyword'] ?? args['keyword']?.toString() ?? widget.initialKeyword;
    _activeShopId =
        Get.parameters['shopId'] ?? args['shopId']?.toString() ?? widget.initialShopId;
    _activeShopName =
        Get.parameters['shopName'] ?? args['shopName']?.toString() ?? widget.initialShopName;

    final resolvedTab = (_activeShopId != null && _activeShopId!.isNotEmpty) ||
            (initKw != null && initKw.isNotEmpty)
        ? 1
        : startTab.clamp(0, 4);

    _tabCtr = TabController(length: 5, vsync: this, initialIndex: resolvedTab);
    _searchTextCtr.text = initKw ?? '手办';

    if (widget.injectedFeed != null) {
      _feedState = Success(widget.injectedFeed!);
      _searchState = Success(widget.injectedFeed!);
      _favState = Success(widget.injectedFeed!.take(3).toList());
    } else {
      _loadCategories();
      _loadFeed(refresh: true);
      _loadFreyaCatalog();
      if (_activeShopId != null || (initKw != null && initKw.isNotEmpty)) {
        _runSearchOrShop();
      }
      if (Accounts.main.isLogin) {
        _loadFav();
        _loadCartAndOrders();
      } else {
        _favState = const Error('登录后可查看心愿收藏清单');
        _cartState = const Error('登录后同步会员购购物车');
        _ordersState = const Error('登录后查看会员购订单与物流');
      }
    }

    if (widget.injectedCart != null) {
      _cartState = Success(widget.injectedCart!);
      _selectedCartIds
        ..clear()
        ..addAll(
          widget.injectedCart!.cartLines
              .where((l) => l.isChecked)
              .map((l) => l.cartId),
        );
    }
    if (widget.injectedOrders != null) {
      _ordersState = Success(widget.injectedOrders!);
    }
    if (widget.injectedFreyaMovies != null) {
      _freyaTabs = const [
        FreyaTabItem(tabType: 1, title: '全部精选'),
        FreyaTabItem(tabType: 2, title: '热播番剧'),
        FreyaTabItem(tabType: 3, title: '口碑电影'),
      ];
      _freyaMoviesState = Success(widget.injectedFreyaMovies!);
    }
    final initItemsId = int.tryParse(
      Get.parameters['itemsId'] ?? args['itemsId']?.toString() ?? '',
    );
    if (initItemsId != null && initItemsId > 0) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        MallItemDetailPanel.showSheet(
          context,
          item: MallGoodsItem(
            itemsId: initItemsId,
            name: '商品 #$initItemsId',
            shopId: int.tryParse(_activeShopId ?? '') ?? 0,
            shopName: _activeShopName ?? '',
          ),
          onOpenShop: (sid, sname) {
            setState(() {
              _activeShopId = '$sid';
              _activeShopName = sname;
            });
            _tabCtr.animateTo(1);
            _runSearchOrShop();
          },
          onCartChanged: _loadCartAndOrders,
        );
      });
    }
  }

  @override
  void dispose() {
    _tabCtr.dispose();
    _searchTextCtr.dispose();
    _orderSearchCtr.dispose();
    _freyaSearchTextCtr.dispose();
    _roomIdTextCtr.dispose();
    _seasonIdTextCtr.dispose();
    _epIdTextCtr.dispose();
    super.dispose();
  }

  Future<void> _loadFreyaCatalog() async {
    setState(() => _freyaMoviesState = LoadingState.loading());
    final tabsFuture = MallHttp.freyaPageTabs();
    final moviesFuture = MallHttp.freyaChooseMovies(
      tabType: _selectedFreyaTabType,
    );
    final tabsRes = await tabsFuture;
    final moviesRes = await moviesFuture;
    if (!mounted) return;
    setState(() {
      if (tabsRes case Success(:final response)) {
        _freyaTabs = response;
      }
      _freyaMoviesState = moviesRes;
    });
  }

  Future<void> _searchOrFilterFreya({int? tabType}) async {
    final kw = _freyaSearchTextCtr.text.trim();
    setState(() {
      if (tabType != null) {
        _selectedFreyaTabType = tabType == 0 ? null : tabType;
      }
      _freyaMoviesState = LoadingState.loading();
    });
    final res = kw.isNotEmpty
        ? await MallHttp.freyaSearchMovies(keyword: kw)
        : await MallHttp.freyaChooseMovies(tabType: _selectedFreyaTabType);
    if (!mounted) return;
    setState(() => _freyaMoviesState = res);
  }

  void _selectFreyaEpisode(FreyaMovieItem movie, FreyaEpisodeItem? ep) {
    _seasonIdTextCtr.text = '${movie.seasonId}';
    if (ep != null && ep.epId > 0) {
      _epIdTextCtr.text = '${ep.epId}';
      SmartDialog.showToast(
        '已填入「${movie.title}」${ep.displayLabel} (season ${movie.seasonId} / ep ${ep.epId})',
      );
    } else {
      SmartDialog.showToast('已填入 Season ID: ${movie.seasonId}，请再指定集数');
    }
  }

  Future<void> _loadCategories() async {
    final cats = await MallHttp.categories();
    if (mounted && cats.isNotEmpty) {
      setState(() => _categories = cats);
    }
  }

  Future<void> _loadFeed({bool refresh = false}) async {
    if (refresh) {
      _feedPage = 1;
      setState(() => _feedState = LoadingState.loading());
    }
    final cat = _categories[_selectedCatIndex.clamp(0, _categories.length - 1)];
    final LoadingState<List<MallGoodsItem>> res;
    if (_selectedCatIndex == 0) {
      res = await MallHttp.homeFeedList(pageNum: _feedPage, pageSize: 20);
    } else {
      res = await MallHttp.searchGoods(
        keyword: cat.name,
        category: cat.categoryParam.isNotEmpty ? cat.categoryParam : null,
        page: _feedPage,
        pageSize: 20,
      );
    }
    if (!mounted) return;
    setState(() {
      if (refresh || _feedState is! Success<List<MallGoodsItem>>) {
        _feedState = res;
      } else if (res case Success(:final response)) {
        final prev = (_feedState as Success<List<MallGoodsItem>>).response;
        _feedState = Success([...prev, ...response]);
      }
      _loadingMoreFeed = false;
    });
  }

  Future<void> _runSearchOrShop({bool refresh = true}) async {
    if (refresh) {
      _searchPage = 1;
      _searchHasMore = true;
      setState(() => _searchState = LoadingState.loading());
    } else {
      setState(() => _loadingMoreSearch = true);
    }
    final LoadingState<List<MallGoodsItem>> res;
    if (_activeShopId != null && _activeShopId!.isNotEmpty) {
      res = await MallHttp.shopGoods(
        shopId: _activeShopId!,
        page: _searchPage,
        sortType: _searchSort,
      );
    } else {
      res = await MallHttp.searchGoods(
        keyword: _searchTextCtr.text,
        page: _searchPage,
        sortType: _searchSort,
      );
    }
    if (!mounted) return;
    setState(() {
      _loadingMoreSearch = false;
      if (refresh || _searchState is! Success<List<MallGoodsItem>>) {
        _searchState = res;
        if (res case Success(:final response)) {
          _searchHasMore = response.length >= 20;
        }
      } else if (res case Success(:final response)) {
        final prev = (_searchState as Success<List<MallGoodsItem>>).response;
        final existingIds = prev.map((e) => e.itemsId).toSet();
        final nextItems = response
            .where((e) => e.itemsId == 0 || existingIds.add(e.itemsId))
            .toList();
        _searchState = Success([...prev, ...nextItems]);
        _searchHasMore = response.length >= 20;
      }
    });
  }

  Future<void> _loadFav({bool refresh = true}) async {
    if (refresh) {
      _favPage = 1;
      _favHasMore = true;
      setState(() => _favState = LoadingState.loading());
    } else {
      setState(() => _loadingMoreFav = true);
    }
    final res = await MallHttp.favGoods(page: _favPage);
    if (!mounted) return;
    setState(() {
      _loadingMoreFav = false;
      if (refresh || _favState is! Success<List<MallGoodsItem>>) {
        _favState = res;
        if (res case Success(:final response)) {
          _favHasMore = response.length >= 20;
        }
      } else if (res case Success(:final response)) {
        final prev = (_favState as Success<List<MallGoodsItem>>).response;
        final existingIds = prev.map((e) => e.itemsId).toSet();
        final nextItems = response
            .where((e) => e.itemsId == 0 || existingIds.add(e.itemsId))
            .toList();
        _favState = Success([...prev, ...nextItems]);
        _favHasMore = response.length >= 20;
      }
    });
  }

  Future<void> _loadCartAndOrders({bool loadMoreOrders = false}) async {
    if (loadMoreOrders) {
      setState(() => _loadingMoreOrders = true);
      final orderRes = await MallHttp.orderList(
        status: _orderStatusFilter,
        pageNum: _orderPage,
        keyword: _orderSearchCtr.text,
      );
      if (!mounted) return;
      setState(() {
        _loadingMoreOrders = false;
        if (orderRes case Success(:final response)) {
          final prev = _ordersState is Success<List<MallOrderItem>>
              ? (_ordersState as Success<List<MallOrderItem>>).response
              : const <MallOrderItem>[];
          final existing = prev.map((e) => e.orderId).toSet();
          final merged = [
            ...prev,
            ...response.where((e) => existing.add(e.orderId)),
          ];
          _ordersState = Success(merged);
          _orderHasMore = response.length >= 20;
        }
      });
      return;
    }

    _cartPage = 0;
    _orderPage = 0;
    _orderHasMore = true;
    setState(() {
      _cartState = LoadingState.loading();
      _ordersState = LoadingState.loading();
    });
    final cartRes = await MallHttp.cartList(pageIndex: _cartPage);
    final orderRes = await MallHttp.orderList(
      status: _orderStatusFilter,
      pageNum: _orderPage,
      keyword: _orderSearchCtr.text,
    );
    if (!mounted) return;
    setState(() {
      _cartState = cartRes;
      if (cartRes case Success(:final response)) {
        final existingValid = response.cartLines.map((e) => e.cartId).toSet();
        _selectedCartIds.removeWhere((id) => !existingValid.contains(id));
        if (_selectedCartIds.isEmpty) {
          _selectedCartIds.addAll(
            response.cartLines.where((l) => l.isChecked).map((l) => l.cartId),
          );
        }
      }
      _ordersState = orderRes;
      if (orderRes case Success(:final response)) {
        _orderHasMore = response.length >= 20;
      }
    });
  }

  Future<void> _loadMoreCartPage() async {
    if (_loadingMoreCart || _cartState is! Success<MallCartSummary>) return;
    final prev = (_cartState as Success<MallCartSummary>).response;
    setState(() => _loadingMoreCart = true);
    _cartPage += 1;
    final nextRes = await MallHttp.cartList(pageIndex: _cartPage);
    if (!mounted) return;
    setState(() {
      _loadingMoreCart = false;
      if (nextRes case Success(:final response)) {
        final existingCartIds = prev.cartLines.map((e) => e.cartId).toSet();
        final newLines = response.cartLines
            .where((l) => l.cartId == 0 || existingCartIds.add(l.cartId))
            .toList();
        final combinedLines = [...prev.cartLines, ...newLines];
        for (final l in newLines) {
          if (l.isChecked) _selectedCartIds.add(l.cartId);
        }
        _cartState = Success(
          MallCartSummary(
            totalCount: combinedLines.fold<int>(0, (s, l) => s + l.count),
            items: combinedLines.map((l) => l.toGoodsItem()).toList(),
            cartLines: combinedLines,
            availableCoupon: prev.availableCoupon ?? response.availableCoupon,
            hasMore: response.hasMore && newLines.isNotEmpty,
          ),
        );
      }
    });
  }

  Future<void> _updateCartLineQty(MallCartLineItem line, int nextQty) async {
    if (_cartBusy) return;
    setState(() => _cartBusy = true);
    final res = nextQty <= 0
        ? await MallHttp.cartDelete([line.cartId])
        : await MallHttp.cartUpdateCount(
            cartId: line.cartId,
            itemsId: line.itemsId,
            skuId: line.skuId,
            shopId: line.shopId,
            count: nextQty,
          );
    if (!mounted) return;
    setState(() => _cartBusy = false);
    if (res.isSuccess) {
      await _loadCartAndOrders();
    } else {
      res.toast();
    }
  }

  Future<void> _toggleWish(MallGoodsItem item) async {
    if (!Accounts.main.isLogin) {
      SmartDialog.showToast('请先登录哔哩哔哩账号');
      return;
    }
    final nextWish = !item.isWished;
    final res = await MallHttp.toggleWishGood(
      itemsId: item.itemsId,
      wish: nextWish,
    );
    if (!mounted) return;
    if (res.isSuccess) {
      SmartDialog.showToast(nextWish ? '已加入会员购心愿单' : '已移出心愿单');
      void updateInState(LoadingState<List<MallGoodsItem>> st,
          void Function(LoadingState<List<MallGoodsItem>>) assign) {
        if (st case Success(:final response)) {
          assign(
            Success(
              response
                  .map(
                    (g) => g.itemsId == item.itemsId
                        ? g.copyWith(
                            isWished: nextWish,
                            wantCount:
                                (g.wantCount + (nextWish ? 1 : -1)).clamp(0, 9999999),
                          )
                        : g,
                  )
                  .toList(),
            ),
          );
        }
      }

      setState(() {
        updateInState(_feedState, (s) => _feedState = s);
        updateInState(_searchState, (s) => _searchState = s);
        if (_favState case Success(:final response)) {
          _favState = Success(
            nextWish
                ? [
                    if (response.every((e) => e.itemsId != item.itemsId))
                      item.copyWith(isWished: true),
                    ...response,
                  ]
                : response.where((e) => e.itemsId != item.itemsId).toList(),
          );
        }
      });
    } else {
      res.toast();
    }
  }

  void _openGoodsDetail(MallGoodsItem item) {
    final width = MediaQuery.sizeOf(context).width;
    if (width >= 1040 && _tabCtr.index <= 2) {
      setState(() => _selectedDetailItem = item);
      return;
    }
    MallItemDetailPanel.showSheet(
      context,
      item: item,
      onOpenShop: (sid, sname) =>
          _openShop(item.copyWith(shopId: sid, shopName: sname)),
      onShare: _shareGoods,
      onCartChanged: _loadCartAndOrders,
    );
  }

  Future<void> _openOrderDetailSheet(MallOrderItem order) async {
    await showDialog<void>(
      context: context,
      builder: (ctx) => _MallOrderDetailDialog(
        order: order,
        onStatusUpdated: _loadCartAndOrders,
      ),
    );
  }

  void _openShop(MallGoodsItem item) {
    if (item.shopId <= 0) {
      Get.toNamed('/webview', parameters: {'url': item.effectiveUrl});
      return;
    }
    setState(() {
      _activeShopId = '${item.shopId}';
      _activeShopName = item.shopName.isNotEmpty ? item.shopName : '商家小店 #${item.shopId}';
    });
    _tabCtr.animateTo(1);
    _runSearchOrShop();
  }

  void _shareGoods(MallGoodsItem item) {
    BiliShareSheet.show(
      context,
      payload: BiliSharePayload(
        type: BiliShareType.mall,
        title: item.name,
        subtitle: item.shopName.isNotEmpty ? item.shopName : 'Bilibili 会员购 / 小店',
        coverUrl: item.coverUrl,
        url: item.effectiveUrl,
        badgeLabel: item.subType.isNotEmpty ? item.subType : '会员购好物',
        statsText:
            '${item.pricePrefix}${item.priceDesc} · ${NumUtils.numFormat(item.wantCount)}人想要',
      ),
    );
  }

  Future<void> _lookupTogetherRoom() async {
    final id = int.tryParse(_roomIdTextCtr.text.trim()) ?? 0;
    if (id <= 0) {
      SmartDialog.showToast('请输入有效的一起看房间号');
      return;
    }
    setState(() => _roomState = LoadingState.loading());
    final res = await MallHttp.getTogetherRoomInfo(id);
    if (!mounted) return;
    setState(() => _roomState = res);
  }

  Future<void> _createTogetherRoom() async {
    if (!Accounts.main.isLogin) {
      SmartDialog.showToast('登录后可发起一起看放映室');
      return;
    }
    final sid = int.tryParse(_seasonIdTextCtr.text.trim()) ?? 0;
    final epid = int.tryParse(_epIdTextCtr.text.trim()) ?? 0;
    if (sid <= 0 || epid <= 0) {
      SmartDialog.showToast('请填写有效的番剧 Season ID 和 Episode ID');
      return;
    }
    setState(() => _creatingRoom = true);
    final res = await MallHttp.createTogetherRoom(
      seasonId: sid,
      episodeId: epid,
      isOpen: _createOpenRoom,
    );
    if (!mounted) return;
    setState(() => _creatingRoom = false);
    switch (res) {
      case Success(:final response):
        _roomIdTextCtr.text = '$response';
        SmartDialog.showToast('放映室已创建: $response');
        _lookupTogetherRoom();
      case Error(:final errMsg):
        SmartDialog.showToast(errMsg ?? '创建放映室失败');
      case Loading():
        break;
    }
  }

  int _calcColumns(double width) {
    if (width >= 1200) return 5;
    if (width >= 900) return 4;
    if (width >= 600) return 3;
    return 2;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return Scaffold(
      appBar: AppBar(
        titleSpacing: ModalRoute.of(context)?.impliesAppBarDismissal == true
            ? 0
            : 16,
        title: const Text('会员购 · 小店与一起看'),
        actions: [
          IconButton(
            tooltip: '收货地址管理',
            onPressed: () {
              if (!Accounts.main.isLogin) {
                SmartDialog.showToast('请先登录账号管理收货地址');
                return;
              }
              showMallAddressManagerDialog(context);
            },
            icon: const Icon(Icons.location_on_outlined),
          ),
          IconButton(
            tooltip: '常用购买人信息',
            onPressed: () {
              if (!Accounts.main.isLogin) {
                SmartDialog.showToast('请先登录账号管理购买人');
                return;
              }
              showMallBuyerManagerDialog(context);
            },
            icon: const Icon(Icons.badge_outlined),
          ),
          IconButton(
            tooltip: '工坊集市',
            onPressed: () => Get.toNamed('/workshop'),
            icon: const Icon(Icons.brush_outlined),
          ),
          const MultitaskAppBarAction(
            title: '会员购 · 小店',
            subtitle: '多任务与小窗购物',
          ),
          IconButton(
            tooltip: '打开网页版会员购',
            onPressed: () => Get.toNamed(
              '/webview',
              parameters: {'url': 'https://mall.bilibili.com', 'uaType': 'biliApp'},
            ),
            icon: const Icon(Icons.open_in_browser_outlined),
          ),
          const SizedBox(width: 4),
        ],
        bottom: TabBar(
          controller: _tabCtr,
          isScrollable: true,
          tabAlignment: TabAlignment.start,
          tabs: const [
            Tab(text: '精选发现'),
            Tab(text: '搜商品 · 小店'),
            Tab(text: '心愿单'),
            Tab(text: '购物与订单'),
            Tab(text: '一起看放映厅'),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tabCtr,
        children: [
          _buildFeedTab(theme, cs),
          _buildSearchAndShopTab(theme, cs),
          _buildFavTab(theme, cs),
          _buildCartOrdersTab(theme, cs),
          _buildTogetherWatchTab(theme, cs),
        ],
      ),
    );
  }

  Widget _buildFeedTab(ThemeData theme, ColorScheme cs) {
    return Column(
      children: [
        SizedBox(
          height: 48,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            itemCount: _categories.length,
            separatorBuilder: (_, _) => const SizedBox(width: 8),
            itemBuilder: (_, idx) {
              final cat = _categories[idx];
              final selected = _selectedCatIndex == idx;
              return ChoiceChip(
                label: Text(cat.name),
                selected: selected,
                visualDensity: VisualDensity.compact,
                onSelected: (_) {
                  setState(() => _selectedCatIndex = idx);
                  _loadFeed(refresh: true);
                },
              );
            },
          ),
        ),
        Expanded(
          child: _buildGoodsGridView(
            state: _feedState,
            onRefresh: () => _loadFeed(refresh: true),
            footer: _feedState is Success<List<MallGoodsItem>> &&
                    (_feedState as Success<List<MallGoodsItem>>).response.isNotEmpty
                ? Padding(
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    child: Center(
                      child: OutlinedButton.icon(
                        onPressed: _loadingMoreFeed
                            ? null
                            : () {
                                setState(() => _loadingMoreFeed = true);
                                _feedPage += 1;
                                _loadFeed();
                              },
                        icon: _loadingMoreFeed
                            ? const SizedBox(
                                width: 14,
                                height: 14,
                                child: CircularProgressIndicator(strokeWidth: 2),
                              )
                            : const Icon(Icons.expand_more_rounded),
                        label: Text(_loadingMoreFeed ? '加载中...' : '加载更多好物'),
                      ),
                    ),
                  )
                : null,
          ),
        ),
      ],
    );
  }

  Widget _buildSearchAndShopTab(ThemeData theme, ColorScheme cs) {
    const hotKws = ['手办', '景品', '盲盒', '徽章', '立牌', 'UP主同款', '毛绒公仔'];
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _searchTextCtr,
                  textInputAction: TextInputAction.search,
                  decoration: InputDecoration(
                    hintText: '搜索 B 站会员购好物 / UP 主小店商品...',
                    prefixIcon: const Icon(Icons.search_rounded),
                    isDense: true,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  onSubmitted: (_) {
                    _activeShopId = null;
                    _activeShopName = null;
                    _runSearchOrShop();
                  },
                ),
              ),
              const SizedBox(width: 8),
              FilledButton(
                onPressed: () {
                  _activeShopId = null;
                  _activeShopName = null;
                  _runSearchOrShop();
                },
                child: const Text('搜索'),
              ),
            ],
          ),
        ),
        if (_activeShopId != null && _activeShopId!.isNotEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: cs.primaryContainer.withValues(alpha: 0.45),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                children: [
                  Icon(Icons.storefront_rounded, size: 18, color: cs.primary),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '当前正在逛小店: ${_activeShopName ?? '#$_activeShopId'}',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: () {
                      setState(() {
                        _activeShopId = null;
                        _activeShopName = null;
                      });
                      _runSearchOrShop();
                    },
                    child: const Text('切回全站搜索'),
                  ),
                ],
              ),
            ),
          )
        else
          SizedBox(
            height: 40,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              children: [
                for (final kw in hotKws)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ActionChip(
                      label: Text(kw),
                      visualDensity: VisualDensity.compact,
                      onPressed: () {
                        _searchTextCtr.text = kw;
                        _runSearchOrShop();
                      },
                    ),
                  ),
              ],
            ),
          ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          child: Row(
            children: [
              Text(
                '排序:',
                style: theme.textTheme.labelMedium?.copyWith(color: cs.outline),
              ),
              const SizedBox(width: 8),
              for (final entry in const [
                ('totalrank', '综合'),
                ('sale', '销量'),
                ('price', '价格'),
              ])
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: ChoiceChip(
                    label: Text(entry.$2),
                    selected: _searchSort == entry.$1,
                    visualDensity: VisualDensity.compact,
                    onSelected: (_) {
                      setState(() => _searchSort = entry.$1);
                      _runSearchOrShop();
                    },
                  ),
                ),
            ],
          ),
        ),
        Expanded(
          child: _buildGoodsGridView(
            state: _searchState,
            onRefresh: () => _runSearchOrShop(refresh: true),
            emptyMessage: '输入关键词或点击任意商品上的店铺标签进入 UP/品牌小店',
            footer: _searchState is Success<List<MallGoodsItem>> &&
                    (_searchState as Success<List<MallGoodsItem>>)
                        .response
                        .isNotEmpty &&
                    _searchHasMore
                ? Padding(
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    child: Center(
                      child: OutlinedButton.icon(
                        onPressed: _loadingMoreSearch
                            ? null
                            : () {
                                _searchPage += 1;
                                _runSearchOrShop(refresh: false);
                              },
                        icon: _loadingMoreSearch
                            ? const SizedBox(
                                width: 14,
                                height: 14,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(Icons.expand_more_rounded),
                        label: Text(
                          _loadingMoreSearch ? '加载中...' : '加载更多商品',
                        ),
                      ),
                    ),
                  )
                : null,
          ),
        ),
      ],
    );
  }

  Widget _buildFavTab(ThemeData theme, ColorScheme cs) {
    return _buildGoodsGridView(
      state: _favState,
      onRefresh: () => _loadFav(refresh: true),
      emptyMessage: '心愿单空空如也，去精选发现点亮红心收藏吧',
      footer: _favState is Success<List<MallGoodsItem>> &&
              (_favState as Success<List<MallGoodsItem>>).response.isNotEmpty &&
              _favHasMore
          ? Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: Center(
                child: OutlinedButton.icon(
                  onPressed: _loadingMoreFav
                      ? null
                      : () {
                          _favPage += 1;
                          _loadFav(refresh: false);
                        },
                  icon: _loadingMoreFav
                      ? const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.expand_more_rounded),
                  label: Text(_loadingMoreFav ? '加载中...' : '加载更多心愿'),
                ),
              ),
            )
          : null,
    );
  }

  Widget _buildCartOrdersTab(ThemeData theme, ColorScheme cs) {
    return RefreshIndicator(
      onRefresh: _loadCartAndOrders,
      child: ListView(
        padding: const EdgeInsets.all(14),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(Icons.shopping_cart_outlined, color: cs.primary),
                      const SizedBox(width: 8),
                      Text(
                        '会员购购物车',
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const Spacer(),
                      TextButton.icon(
                        onPressed: () {
                          if (!Accounts.main.isLogin) {
                            SmartDialog.showToast('请先登录账号');
                            return;
                          }
                          showMallAddressManagerDialog(context);
                        },
                        icon: const Icon(Icons.location_on_outlined, size: 17),
                        label: const Text('收货地址'),
                      ),
                      TextButton.icon(
                        onPressed: () => Get.toNamed(
                          '/webview',
                          parameters: {
                            'url': 'https://mall.bilibili.com/neul-next/index.html?page=mall-trade_cart',
                            'uaType': 'biliApp',
                          },
                        ),
                        icon: const Icon(Icons.open_in_new_rounded, size: 16),
                        label: const Text('H5 购物车'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  switch (_cartState) {
                    Loading() => const LinearProgressIndicator(),
                    Error(:final errMsg) => Text(
                        errMsg ?? '未能同步购物车',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                    Success(:final response) => () {
                        if (response.cartLines.isEmpty && response.items.isEmpty) {
                          return Text(
                            '购物车当前暂无商品（共 ${response.totalCount} 件）',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: cs.onSurfaceVariant,
                            ),
                          );
                        }
                        if (response.cartLines.isEmpty) {
                          return SizedBox(
                            height: 112,
                            child: ListView.separated(
                              scrollDirection: Axis.horizontal,
                              itemCount: response.items.length,
                              separatorBuilder: (_, _) => const SizedBox(width: 10),
                              itemBuilder: (_, i) {
                                final g = response.items[i];
                                return SizedBox(
                                  width: 230,
                                  child: InkWell(
                                    borderRadius: BorderRadius.circular(10),
                                    onTap: () => _openGoodsDetail(g),
                                    child: Container(
                                      padding: const EdgeInsets.all(8),
                                      decoration: BoxDecoration(
                                        color: cs.surfaceContainerHighest
                                            .withValues(alpha: 0.45),
                                        borderRadius: BorderRadius.circular(10),
                                      ),
                                      child: Row(
                                        children: [
                                          ClipRRect(
                                            borderRadius: BorderRadius.circular(8),
                                            child: NetworkImgLayer(
                                              src: g.coverUrl,
                                              width: 72,
                                              height: 72,
                                              type: ImageType.emote,
                                            ),
                                          ),
                                          const SizedBox(width: 8),
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              mainAxisAlignment:
                                                  MainAxisAlignment.center,
                                              children: [
                                                Text(
                                                  g.name,
                                                  maxLines: 2,
                                                  overflow: TextOverflow.ellipsis,
                                                  style: theme.textTheme.bodySmall
                                                      ?.copyWith(
                                                    fontWeight: FontWeight.w600,
                                                  ),
                                                ),
                                                const SizedBox(height: 6),
                                                Text(
                                                  '${g.pricePrefix}${g.priceDesc}',
                                                  style: theme.textTheme.labelLarge
                                                      ?.copyWith(
                                                    color: cs.primary,
                                                    fontWeight: FontWeight.w700,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                );
                              },
                            ),
                          );
                        }

                        final selectedLines = response.cartLines
                            .where((l) => _selectedCartIds.contains(l.cartId))
                            .toList();
                        final allChecked = selectedLines.length ==
                            response.cartLines.length;
                        final selectedYuan = selectedLines.fold<double>(
                          0,
                          (sum, l) => sum + l.priceYuan * l.count,
                        );
                        final coupon = response.availableCoupon;

                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (coupon != null)
                              Container(
                                margin: const EdgeInsets.only(bottom: 10),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 6,
                                ),
                                decoration: BoxDecoration(
                                  color: cs.tertiaryContainer.withValues(alpha: 0.45),
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Row(
                                  children: [
                                    Icon(
                                      Icons.confirmation_number_outlined,
                                      size: 16,
                                      color: cs.tertiary,
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        '${coupon.title}${coupon.desc.isNotEmpty ? ' · ${coupon.desc}' : ''}',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(fontSize: 12),
                                      ),
                                    ),
                                    TextButton(
                                      onPressed: () async {
                                        final cRes = await MallHttp.receiveCoupon(
                                          sourceId: coupon.sourceId,
                                          sourceAuthorityId: coupon.sourceAuthorityId,
                                        );
                                        if (cRes.isSuccess) {
                                          SmartDialog.showToast('优惠券已领取');
                                          _loadCartAndOrders();
                                        } else {
                                          cRes.toast();
                                        }
                                      },
                                      child: const Text('一键领券'),
                                    ),
                                  ],
                                ),
                              ),
                            for (final line in response.cartLines)
                              Container(
                                margin: const EdgeInsets.only(bottom: 8),
                                padding: const EdgeInsets.all(8),
                                decoration: BoxDecoration(
                                  color: cs.surfaceContainerHighest.withValues(
                                    alpha: 0.4,
                                  ),
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Row(
                                  children: [
                                    Checkbox(
                                      value: _selectedCartIds.contains(line.cartId),
                                      onChanged: (v) {
                                        setState(() {
                                          if (v == true) {
                                            _selectedCartIds.add(line.cartId);
                                          } else {
                                            _selectedCartIds.remove(line.cartId);
                                          }
                                        });
                                      },
                                    ),
                                    InkWell(
                                      onTap: () => _openGoodsDetail(line.toGoodsItem()),
                                      child: ClipRRect(
                                        borderRadius: BorderRadius.circular(8),
                                        child: NetworkImgLayer(
                                          src: line.coverUrl,
                                          width: 60,
                                          height: 60,
                                          type: ImageType.emote,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: InkWell(
                                        onTap: () => _openGoodsDetail(line.toGoodsItem()),
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              line.title,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: theme.textTheme.bodyMedium
                                                  ?.copyWith(
                                                fontWeight: FontWeight.w600,
                                              ),
                                            ),
                                            const SizedBox(height: 2),
                                            Text(
                                              '${line.shopName}${line.skuSpec.isNotEmpty ? ' · ${line.skuSpec}' : ''}${line.isPresale ? ' · 预售' : ''}',
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                fontSize: 11.5,
                                                color: cs.outline,
                                              ),
                                            ),
                                            const SizedBox(height: 4),
                                            Text(
                                              '¥${line.priceYuan.toStringAsFixed(2)}',
                                              style: theme.textTheme.labelLarge
                                                  ?.copyWith(
                                                color: const Color(0xFFFF6699),
                                                fontWeight: FontWeight.w700,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                    IconButton(
                                      visualDensity: VisualDensity.compact,
                                      iconSize: 18,
                                      onPressed: _cartBusy
                                          ? null
                                          : () => _updateCartLineQty(
                                                line,
                                                line.count - 1,
                                              ),
                                      icon: const Icon(Icons.remove_circle_outline),
                                    ),
                                    Text(
                                      '${line.count}',
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    IconButton(
                                      visualDensity: VisualDensity.compact,
                                      iconSize: 18,
                                      onPressed: _cartBusy
                                          ? null
                                          : () => _updateCartLineQty(
                                                line,
                                                line.count + 1,
                                              ),
                                      icon: const Icon(Icons.add_circle_outline),
                                    ),
                                    IconButton(
                                      tooltip: '移出购物车',
                                      visualDensity: VisualDensity.compact,
                                      iconSize: 18,
                                      color: cs.error,
                                      onPressed: _cartBusy
                                          ? null
                                          : () => _updateCartLineQty(line, 0),
                                      icon: const Icon(Icons.delete_outline_rounded),
                                    ),
                                  ],
                                ),
                              ),
                            const Divider(height: 16),
                            Row(
                              children: [
                                Checkbox(
                                  value: allChecked,
                                  onChanged: (v) {
                                    setState(() {
                                      _selectedCartIds.clear();
                                      if (v == true) {
                                        _selectedCartIds.addAll(
                                          response.cartLines.map((e) => e.cartId),
                                        );
                                      }
                                    });
                                  },
                                ),
                                const Text('全选'),
                                const Spacer(),
                                Text(
                                  '已选 ${selectedLines.length} 款 · ¥${selectedYuan.toStringAsFixed(2)}',
                                  style: theme.textTheme.titleSmall?.copyWith(
                                    color: const Color(0xFFFF6699),
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                const SizedBox(width: 10),
                                FilledButton.icon(
                                  onPressed: selectedLines.isEmpty
                                      ? null
                                      : () => showNativeCartCheckoutDialog(
                                            context,
                                            items: selectedLines,
                                            onCompleted: _loadCartAndOrders,
                                          ),
                                  icon: const Icon(
                                    Icons.shopping_bag_rounded,
                                    size: 17,
                                  ),
                                  label: Text('去结算 (${selectedLines.length})'),
                                ),
                              ],
                            ),
                            if (response.hasMore)
                              Padding(
                                padding: const EdgeInsets.only(top: 10),
                                child: Center(
                                  child: OutlinedButton.icon(
                                    onPressed: _loadingMoreCart
                                        ? null
                                        : _loadMoreCartPage,
                                    icon: _loadingMoreCart
                                        ? const SizedBox(
                                            width: 14,
                                            height: 14,
                                            child: CircularProgressIndicator(
                                              strokeWidth: 2,
                                            ),
                                          )
                                        : const Icon(Icons.expand_more_rounded),
                                    label: Text(
                                      _loadingMoreCart ? '加载中...' : '加载更多购物车',
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        );
                      }(),
                  },
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _orderSearchCtr,
                  textInputAction: TextInputAction.search,
                  decoration: InputDecoration(
                    hintText: '搜索订单号 / 商品名称 / 店铺名',
                    prefixIcon: const Icon(Icons.search_rounded, size: 18),
                    suffixIcon: _orderSearchCtr.text.isNotEmpty
                        ? IconButton(
                            onPressed: () {
                              _orderSearchCtr.clear();
                              _loadCartAndOrders();
                            },
                            icon: const Icon(Icons.clear_rounded, size: 16),
                          )
                        : null,
                    isDense: true,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  onChanged: (_) => setState(() {}),
                  onSubmitted: (_) => _loadCartAndOrders(),
                ),
              ),
              const SizedBox(width: 8),
              FilledButton.tonal(
                onPressed: _loadCartAndOrders,
                child: const Text('查订单'),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              for (final st in const [
                (0, '全部订单'),
                (1, '待付款'),
                (3, '待收货'),
                (4, '已完成/售后'),
              ])
                ChoiceChip(
                  label: Text(st.$2),
                  selected: _orderStatusFilter == st.$1,
                  visualDensity: VisualDensity.compact,
                  onSelected: (_) {
                    setState(() => _orderStatusFilter = st.$1);
                    _loadCartAndOrders();
                  },
                ),
            ],
          ),
          const SizedBox(height: 10),
          switch (_ordersState) {
            Loading() => const Center(
                child: Padding(
                  padding: EdgeInsets.all(24),
                  child: CircularProgressIndicator(),
                ),
              ),
            Error(:final errMsg) => Card(
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Text(
                    errMsg ?? '暂无法获取订单列表',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: cs.onSurfaceVariant,
                    ),
                  ),
                ),
              ),
            Success(:final response) => response.isEmpty
                ? Card(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Center(
                        child: Text(
                          '当前筛选条件下暂无会员购订单',
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ),
                  )
                : Column(
                    children: [
                      for (final o in response)
                        Card(
                          margin: const EdgeInsets.only(bottom: 10),
                          child: ListTile(
                            leading: o.coverUrl.isNotEmpty
                                ? ClipRRect(
                                    borderRadius: BorderRadius.circular(8),
                                    child: NetworkImgLayer(
                                      src: o.coverUrl,
                                      width: 52,
                                      height: 52,
                                      type: ImageType.emote,
                                    ),
                                  )
                                : const CircleAvatar(
                                    child: Icon(Icons.receipt_long_outlined),
                                  ),
                            title: Text(
                              o.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            subtitle: Text(
                              '${o.shopName} · ${o.statusDesc} · 共${o.itemCount}件',
                            ),
                            trailing: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                if (o.totalMoneyDesc.isNotEmpty)
                                  Text(
                                    o.totalMoneyDesc,
                                    style: theme.textTheme.titleSmall?.copyWith(
                                      color: cs.primary,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                const Text(
                                  '查看详情 ›',
                                  style: TextStyle(fontSize: 11),
                                ),
                              ],
                            ),
                            onTap: () => _openOrderDetailSheet(o),
                          ),
                        ),
                      if (_orderHasMore)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 10),
                          child: OutlinedButton.icon(
                            onPressed: _loadingMoreOrders
                                ? null
                                : () {
                                    _orderPage += 1;
                                    _loadCartAndOrders(loadMoreOrders: true);
                                  },
                            icon: _loadingMoreOrders
                                ? const SizedBox(
                                    width: 14,
                                    height: 14,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                : const Icon(Icons.expand_more_rounded),
                            label: Text(
                              _loadingMoreOrders ? '加载中...' : '加载更多订单',
                            ),
                          ),
                        ),
                    ],
                  ),
          },
        ],
      ),
    );
  }

  Widget _buildTogetherWatchTab(ThemeData theme, ColorScheme cs) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(Icons.groups_rounded, color: cs.primary),
                          const SizedBox(width: 8),
                          Text(
                            '加入好友的「一起看」放映室',
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        '基于官方 /pgc/freya/room/info 实时同步房主信息、在线人数与追番剧集状态。',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _roomIdTextCtr,
                              keyboardType: TextInputType.number,
                              decoration: InputDecoration(
                                labelText: '输入放映室 Room ID',
                                hintText: '例如 123456',
                                isDense: true,
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(10),
                                ),
                              ),
                              onSubmitted: (_) => _lookupTogetherRoom(),
                            ),
                          ),
                          const SizedBox(width: 10),
                          FilledButton.icon(
                            onPressed: _lookupTogetherRoom,
                            icon: const Icon(Icons.meeting_room_outlined, size: 18),
                            label: const Text('查询房间'),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      switch (_roomState) {
                        Loading() => const LinearProgressIndicator(),
                        Error(:final errMsg) => Text(
                            errMsg ?? '获取房间失败',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: cs.error,
                            ),
                          ),
                        Success(:final response) => response == null
                            ? const SizedBox.shrink()
                            : Container(
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                  color: cs.surfaceContainerHighest
                                      .withValues(alpha: 0.45),
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(
                                    color: cs.primary.withValues(alpha: 0.35),
                                  ),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        if (response.coverUrl.isNotEmpty)
                                          ClipRRect(
                                            borderRadius: BorderRadius.circular(8),
                                            child: NetworkImgLayer(
                                              src: response.coverUrl,
                                              width: 84,
                                              height: 54,
                                              type: ImageType.emote,
                                            ),
                                          ),
                                        const SizedBox(width: 10),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                response.title,
                                                maxLines: 2,
                                                overflow: TextOverflow.ellipsis,
                                                style: theme.textTheme.titleSmall
                                                    ?.copyWith(
                                                  fontWeight: FontWeight.w700,
                                                ),
                                              ),
                                              const SizedBox(height: 4),
                                              Text(
                                                '房主: ${response.ownerName} · 房间 #${response.roomId} · ${response.onlineCount}人正在观看',
                                                style: theme.textTheme.bodySmall
                                                    ?.copyWith(
                                                  color: cs.onSurfaceVariant,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 10),
                                    Wrap(
                                      spacing: 8,
                                      children: [
                                        FilledButton.tonalIcon(
                                          onPressed: () {
                                            final roomUrl =
                                                'https://www.bilibili.com/bangumi/play/ep${response.episodeId}?freya_room_id=${response.roomId}';
                                            Get.toNamed(
                                              '/webview',
                                              parameters: {'url': roomUrl},
                                            );
                                          },
                                          icon: const Icon(
                                            Icons.play_arrow_rounded,
                                            size: 18,
                                          ),
                                          label: const Text('进入放映室同步观看'),
                                        ),
                                        OutlinedButton.icon(
                                          onPressed: () {
                                            BiliShareSheet.show(
                                              context,
                                              payload: BiliSharePayload(
                                                type: BiliShareType.togetherRoom,
                                                title: '一起看: ${response.title}',
                                                subtitle:
                                                    '房主 ${response.ownerName} · 房间号 ${response.roomId}',
                                                coverUrl: response.coverUrl,
                                                url:
                                                    'https://www.bilibili.com/bangumi/play/ep${response.episodeId}?freya_room_id=${response.roomId}',
                                                badgeLabel: '一起看邀请',
                                                statsText:
                                                    '当前 ${response.onlineCount} 人在线',
                                              ),
                                            );
                                          },
                                          icon: const Icon(
                                            Icons.qr_code_2_rounded,
                                            size: 18,
                                          ),
                                          label: const Text('邀请好友海报'),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                      },
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(Icons.add_to_queue_rounded, color: cs.primary),
                          const SizedBox(width: 8),
                          Text(
                            '发起新的一起看房间',
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _seasonIdTextCtr,
                              keyboardType: TextInputType.number,
                              decoration: InputDecoration(
                                labelText: '番剧 Season ID',
                                hintText: '如 43164',
                                isDense: true,
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(10),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: TextField(
                              controller: _epIdTextCtr,
                              keyboardType: TextInputType.number,
                              decoration: InputDecoration(
                                labelText: '分集 Episode ID',
                                hintText: '如 742100',
                                isDense: true,
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(10),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      SwitchListTile.adaptive(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('允许通过邀请链接公开加入'),
                        value: _createOpenRoom,
                        onChanged: (v) => setState(() => _createOpenRoom = v),
                      ),
                      const SizedBox(height: 6),
                      FilledButton.icon(
                        onPressed: _creatingRoom ? null : _createTogetherRoom,
                        icon: _creatingRoom
                            ? const SizedBox(
                                width: 14,
                                height: 14,
                                child: CircularProgressIndicator(strokeWidth: 2),
                              )
                            : const Icon(Icons.live_tv_rounded, size: 18),
                        label: const Text('创建放映室并同步'),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 14),
              _buildFreyaCatalogCard(theme, cs),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildFreyaCatalogCard(ThemeData theme, ColorScheme cs) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.movie_filter_rounded, color: cs.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '实时在线放映厅片单与搜索 (Freya)',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  tooltip: '刷新片单',
                  onPressed: _loadFreyaCatalog,
                  icon: const Icon(Icons.refresh_rounded, size: 18),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _freyaSearchTextCtr,
                    textInputAction: TextInputAction.search,
                    decoration: InputDecoration(
                      hintText: '搜索一起看片源（电影 / 番剧 / 纪录片…）',
                      prefixIcon: const Icon(Icons.search_rounded, size: 18),
                      suffixIcon: _freyaSearchTextCtr.text.isNotEmpty
                          ? IconButton(
                              onPressed: () {
                                _freyaSearchTextCtr.clear();
                                _searchOrFilterFreya();
                              },
                              icon: const Icon(Icons.clear_rounded, size: 16),
                            )
                          : null,
                      isDense: true,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    onChanged: (_) => setState(() {}),
                    onSubmitted: (_) => _searchOrFilterFreya(),
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  onPressed: () => _searchOrFilterFreya(),
                  child: const Text('搜片源'),
                ),
              ],
            ),
            if (_freyaTabs.isNotEmpty) ...[
              const SizedBox(height: 10),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: FilterChip(
                        label: const Text('精选推荐'),
                        selected: _selectedFreyaTabType == null,
                        onSelected: (_) {
                          _freyaSearchTextCtr.clear();
                          _searchOrFilterFreya(tabType: 0);
                        },
                      ),
                    ),
                    for (final t in _freyaTabs)
                      Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: FilterChip(
                          label: Text(t.title),
                          selected: _selectedFreyaTabType == t.tabType,
                          onSelected: (_) {
                            _freyaSearchTextCtr.clear();
                            _searchOrFilterFreya(tabType: t.tabType);
                          },
                        ),
                      ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 12),
            switch (_freyaMoviesState) {
              Loading() => const Padding(
                  padding: EdgeInsets.symmetric(vertical: 20),
                  child: Center(child: CircularProgressIndicator()),
                ),
              Error(:final errMsg) => Row(
                  children: [
                    Expanded(
                      child: Text(
                        errMsg ?? '加载在线片单失败',
                        style: TextStyle(color: cs.error, fontSize: 12.5),
                      ),
                    ),
                    TextButton(
                      onPressed: () => _searchOrFilterFreya(),
                      child: const Text('重试'),
                    ),
                  ],
                ),
              Success(:final response) => response.isEmpty
                  ? Padding(
                      padding: const EdgeInsets.symmetric(vertical: 18),
                      child: Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              '点击下方刷新获取实时一起看片单或输入关键词搜索',
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: cs.onSurfaceVariant,
                              ),
                            ),
                            const SizedBox(height: 8),
                            OutlinedButton.icon(
                              onPressed: _loadFreyaCatalog,
                              icon: const Icon(Icons.explore_outlined, size: 16),
                              label: const Text('拉取实时放映厅片单'),
                            ),
                          ],
                        ),
                      ),
                    )
                  : Column(
                      children: [
                        for (final m in response)
                          Container(
                            margin: const EdgeInsets.only(bottom: 10),
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: cs.surfaceContainerLow,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: cs.outlineVariant.withValues(alpha: 0.4),
                              ),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    if (m.coverUrl.isNotEmpty)
                                      ClipRRect(
                                        borderRadius: BorderRadius.circular(8),
                                        child: NetworkImgLayer(
                                          src: m.coverUrl,
                                          width: 66,
                                          height: 88,
                                          type: ImageType.emote,
                                        ),
                                      ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Row(
                                            children: [
                                              Expanded(
                                                child: Text(
                                                  m.title,
                                                  maxLines: 1,
                                                  overflow: TextOverflow.ellipsis,
                                                  style: theme
                                                      .textTheme
                                                      .titleSmall
                                                      ?.copyWith(
                                                        fontWeight:
                                                            FontWeight.w700,
                                                      ),
                                                ),
                                              ),
                                              if (m.rating.isNotEmpty)
                                                Text(
                                                  '${m.rating}分',
                                                  style: TextStyle(
                                                    color: cs.primary,
                                                    fontWeight: FontWeight.w700,
                                                    fontSize: 12,
                                                  ),
                                                ),
                                            ],
                                          ),
                                          if (m.badgeText.isNotEmpty ||
                                              m.styles.isNotEmpty) ...[
                                            const SizedBox(height: 3),
                                            Text(
                                              [
                                                if (m.badgeText.isNotEmpty)
                                                  m.badgeText,
                                                if (m.styles.isNotEmpty)
                                                  m.styles,
                                              ].join(' · '),
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: theme.textTheme.bodySmall
                                                  ?.copyWith(
                                                    color: cs.onSurfaceVariant,
                                                  ),
                                            ),
                                          ],
                                          if (m.actors.isNotEmpty) ...[
                                            const SizedBox(height: 3),
                                            Text(
                                              m.actors,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: theme.textTheme.bodySmall
                                                  ?.copyWith(
                                                    fontSize: 11,
                                                    color: cs.outline,
                                                  ),
                                            ),
                                          ],
                                          const SizedBox(height: 6),
                                          Wrap(
                                            spacing: 6,
                                            runSpacing: 6,
                                            children: [
                                              ActionChip(
                                                avatar: Icon(
                                                  Icons.input_rounded,
                                                  size: 14,
                                                  color: cs.primary,
                                                ),
                                                label: Text(
                                                  m.eps.isNotEmpty
                                                      ? '一键填入选集 (EP ${m.eps.first.epId})'
                                                      : '填入 Season ${m.seasonId}',
                                                  style: const TextStyle(
                                                    fontSize: 11.5,
                                                  ),
                                                ),
                                                visualDensity:
                                                    VisualDensity.compact,
                                                onPressed: () =>
                                                    _selectFreyaEpisode(
                                                  m,
                                                  m.eps.isNotEmpty
                                                      ? m.eps.first
                                                      : null,
                                                ),
                                              ),
                                              for (final ep in m.eps.take(4))
                                                ChoiceChip(
                                                  label: Text(
                                                    ep.indexTitle.isNotEmpty
                                                        ? ep.indexTitle
                                                        : 'EP ${ep.epId}',
                                                    style: const TextStyle(
                                                      fontSize: 11,
                                                    ),
                                                  ),
                                                  selected:
                                                      _epIdTextCtr.text ==
                                                          '${ep.epId}' &&
                                                      _seasonIdTextCtr.text ==
                                                          '${m.seasonId}',
                                                  visualDensity:
                                                      VisualDensity.compact,
                                                  onSelected: (_) =>
                                                      _selectFreyaEpisode(
                                                    m,
                                                    ep,
                                                  ),
                                                ),
                                            ],
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
            },
          ],
        ),
      ),
    );
  }

  Widget _buildGoodsGridView({
    required LoadingState<List<MallGoodsItem>> state,
    required Future<void> Function() onRefresh,
    String emptyMessage = '暂无会员购商品',
    Widget? footer,
  }) {
    switch (state) {
      case Loading():
        return const Center(child: CircularProgressIndicator());
      case Error(:final errMsg):
        return CustomScrollView(
          slivers: [
            HttpError(
              errMsg: errMsg,
              onReload: onRefresh,
            ),
          ],
        );
      case Success(:final response):
        if (response.isEmpty) {
          return Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.storefront_outlined,
                  size: 46,
                  color: Theme.of(context).colorScheme.outline,
                ),
                const SizedBox(height: 10),
                Text(
                  emptyMessage,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                ),
              ],
            ),
          );
        }
        return LayoutBuilder(
          builder: (context, constraints) {
            final showSplitPane =
                constraints.maxWidth >= 1040 && _selectedDetailItem != null;
            final gridWidth = showSplitPane
                ? constraints.maxWidth - 432
                : constraints.maxWidth;
            final cols = _calcColumns(gridWidth);
            final grid = RefreshIndicator(
              onRefresh: onRefresh,
              child: CustomScrollView(
                slivers: [
                  SliverPadding(
                    padding: const EdgeInsets.all(12),
                    sliver: SliverGrid(
                      delegate: SliverChildBuilderDelegate(
                        (ctx, index) => _MallGoodsCard(
                          item: response[index],
                          onTap: () => _openGoodsDetail(response[index]),
                          onTapShop: () => _openShop(response[index]),
                          onToggleWish: () => _toggleWish(response[index]),
                          onShare: () => _shareGoods(response[index]),
                        ),
                        childCount: response.length,
                      ),
                      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: cols,
                        mainAxisSpacing: 10,
                        crossAxisSpacing: 10,
                        childAspectRatio: 0.66,
                      ),
                    ),
                  ),
                  if (footer != null) SliverToBoxAdapter(child: footer),
                ],
              ),
            );
            if (!showSplitPane) return grid;
            return Row(
              children: [
                Expanded(child: grid),
                const VerticalDivider(width: 1),
                SizedBox(
                  width: 432,
                  child: MallItemDetailPanel(
                    key: ValueKey('split_${_selectedDetailItem!.itemsId}'),
                    previewItem: _selectedDetailItem!,
                    isEmbeddedPane: true,
                    onOpenShop: (sid, sname) {
                      setState(() => _selectedDetailItem = null);
                      _openShop(
                        _selectedDetailItem!.copyWith(
                          shopId: sid,
                          shopName: sname,
                        ),
                      );
                    },
                    onShare: _shareGoods,
                    onCartChanged: _loadCartAndOrders,
                    onClosePane: () => setState(() => _selectedDetailItem = null),
                  ),
                ),
              ],
            );
          },
        );
    }
  }
}

class _MallGoodsCard extends StatelessWidget {
  const _MallGoodsCard({
    required this.item,
    required this.onTap,
    required this.onTapShop,
    required this.onToggleWish,
    required this.onShare,
  });

  final MallGoodsItem item;
  final VoidCallback onTap;
  final VoidCallback onTapShop;
  final VoidCallback onToggleWish;
  final VoidCallback onShare;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return Card(
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: InkWell(
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: LayoutBuilder(
                builder: (context, box) => Stack(
                  fit: StackFit.expand,
                  children: [
                    if (item.coverUrl.isNotEmpty)
                      NetworkImgLayer(
                        src: item.coverUrl,
                        width: box.maxWidth,
                        height: box.maxHeight,
                        type: ImageType.emote,
                      )
                    else
                      ColoredBox(
                        color: cs.surfaceContainerHighest,
                        child: Icon(
                          Icons.shopping_bag_outlined,
                          size: 38,
                          color: cs.outline,
                        ),
                      ),
                    if (item.subType.isNotEmpty)
                      Positioned(
                        left: 6,
                        top: 6,
                        child: PBadge(
                          text: item.subType,
                          type: PBadgeType.shop,
                          size: PBadgeSize.small,
                          isStack: false,
                          fontSize: 10,
                        ),
                      ),
                    Positioned(
                      right: 6,
                      top: 6,
                      child: Material(
                        color: Colors.black.withValues(alpha: 0.48),
                        shape: const CircleBorder(),
                        child: InkWell(
                          customBorder: const CircleBorder(),
                          onTap: onToggleWish,
                          child: Padding(
                            padding: const EdgeInsets.all(6),
                            child: Icon(
                              item.isWished
                                  ? Icons.favorite_rounded
                                  : Icons.favorite_border_rounded,
                              size: 16,
                              color: item.isWished
                                  ? const Color(0xFFFF6699)
                                  : Colors.white,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(9, 8, 9, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                      height: 1.24,
                      fontSize: 13,
                    ),
                  ),
                  if (item.tags.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      item.tags.take(2).join(' · '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: cs.primary,
                      ),
                    ),
                  ],
                  const SizedBox(height: 5),
                  Row(
                    children: [
                      Text(
                        item.priceDesc.isNotEmpty
                            ? '${item.pricePrefix}${item.priceDesc}'
                            : '点击查看价格',
                        style: theme.textTheme.titleSmall?.copyWith(
                          color: const Color(0xFFFF6699),
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const Spacer(),
                      InkWell(
                        borderRadius: BorderRadius.circular(8),
                        onTap: onShare,
                        child: Padding(
                          padding: const EdgeInsets.all(4),
                          child: Icon(
                            Icons.share_outlined,
                            size: 16,
                            color: cs.outline,
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (item.shopName.isNotEmpty) ...[
                    const SizedBox(height: 3),
                    InkWell(
                      onTap: onTapShop,
                      child: Row(
                        children: [
                          Icon(
                            Icons.storefront_outlined,
                            size: 12,
                            color: cs.outline,
                          ),
                          const SizedBox(width: 4),
                          Expanded(
                            child: Text(
                              item.shopName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: cs.outline,
                                decoration: TextDecoration.underline,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MallOrderDetailDialog extends StatefulWidget {
  const _MallOrderDetailDialog({
    required this.order,
    required this.onStatusUpdated,
  });

  final MallOrderItem order;
  final VoidCallback onStatusUpdated;

  @override
  State<_MallOrderDetailDialog> createState() => _MallOrderDetailDialogState();
}

class _MallOrderDetailDialogState extends State<_MallOrderDetailDialog> {
  LoadingState<MallOrderDetailData> _state = LoadingState.loading();
  String? _downloadingUrl;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _state = LoadingState.loading());
    final res = await MallHttp.getOrderDetail(widget.order.orderId);
    if (!mounted) return;
    setState(() => _state = res);
  }

  Future<void> _download(MallFileAttachment att) async {
    setState(() => _downloadingUrl = att.url);
    final res = await MallHttp.downloadAttachment(att);
    if (!mounted) return;
    setState(() => _downloadingUrl = null);
    if (res case Success(:final response)) {
      SmartDialog.showToast('已下载附件到文件管家: $response');
    } else if (res case Error(:final errMsg)) {
      SmartDialog.showToast(errMsg ?? '下载失败');
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final detail = _state is Success<MallOrderDetailData>
        ? (_state as Success<MallOrderDetailData>).response
        : null;
    final attachments = [
      ...widget.order.attachments,
      ...?detail?.attachments,
    ];
    final seenUrls = <String>{};
    final uniqueAtts = attachments.where((a) => seenUrls.add(a.url)).toList();

    return AlertDialog(
      title: Text('订单详情 #${widget.order.orderId}'),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Chip(
                    label: Text(detail?.statusDesc ?? widget.order.statusDesc),
                    visualDensity: VisualDensity.compact,
                  ),
                  const Spacer(),
                  Text(
                    detail?.totalMoneyDesc.isNotEmpty == true
                        ? detail!.totalMoneyDesc
                        : widget.order.totalMoneyDesc,
                    style: theme.textTheme.titleMedium?.copyWith(
                      color: const Color(0xFFFF6699),
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                detail?.shopName ?? widget.order.shopName,
                style: theme.textTheme.labelLarge,
              ),
              if ((detail?.orderNo ?? '').isNotEmpty) ...[
                const SizedBox(height: 4),
                SelectableText(
                  '订单编号: ${detail!.orderNo}',
                  style: theme.textTheme.bodySmall,
                ),
              ],
              if ((detail?.receiverAddress ?? '').isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(
                  '收货: ${detail!.receiverName} ${detail.receiverPhone} · ${detail.receiverAddress}',
                  style: theme.textTheme.bodySmall,
                ),
              ],
              if ((detail?.expressNo ?? '').isNotEmpty) ...[
                const SizedBox(height: 4),
                SelectableText(
                  '物流: ${detail!.expressName} ${detail.expressNo}',
                  style: theme.textTheme.bodySmall,
                ),
              ],
              const Divider(height: 18),
              if (_state is Loading)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 12),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                      SizedBox(width: 8),
                      Text('正在从服务端同步订单商品与虚拟附件...'),
                    ],
                  ),
                )
              else if (detail != null && detail.skus.isNotEmpty) ...[
                for (final row in detail.skus)
                  ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: row.coverUrl.isNotEmpty
                        ? ClipRRect(
                            borderRadius: BorderRadius.circular(6),
                            child: NetworkImgLayer(
                              src: row.coverUrl,
                              width: 44,
                              height: 44,
                              type: ImageType.emote,
                            ),
                          )
                        : const Icon(Icons.inventory_2_outlined),
                    title: Text(row.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                    subtitle: Text('${row.skuSpec} × ${row.count}'),
                  ),
              ] else
                Text(widget.order.title, style: theme.textTheme.bodyMedium),
              if (uniqueAtts.isNotEmpty) ...[
                const Divider(height: 18),
                Row(
                  children: [
                    Icon(Icons.download_for_offline_outlined, size: 18, color: cs.primary),
                    const SizedBox(width: 6),
                    Text(
                      '数字附件 / 虚拟资源 (${uniqueAtts.length})',
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                for (final att in uniqueAtts)
                  Card.outlined(
                    margin: const EdgeInsets.only(bottom: 6),
                    child: ListTile(
                      dense: true,
                      title: Text(att.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                      subtitle: Text(att.url, maxLines: 1, overflow: TextOverflow.ellipsis),
                      trailing: _downloadingUrl == att.url
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : FilledButton.tonalIcon(
                              onPressed: () => _download(att),
                              icon: const Icon(Icons.download_rounded, size: 16),
                              label: const Text('下载'),
                            ),
                    ),
                  ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        if ((detail?.expressNo ?? '').isNotEmpty || widget.order.status >= 3)
          TextButton.icon(
            onPressed: () => showMallExpressDialog(context, widget.order.orderId),
            icon: const Icon(Icons.local_shipping_outlined, size: 17),
            label: const Text('查看物流'),
          ),
        if (detail?.canCancel == true || widget.order.status == 1)
          TextButton(
            onPressed: () async {
              final res = await MallHttp.cancelOrder(widget.order.orderId);
              if (res is Success) {
                SmartDialog.showToast('订单已取消');
                widget.onStatusUpdated();
                if (context.mounted) Navigator.of(context).pop();
              } else if (res case Error(:final errMsg)) {
                SmartDialog.showToast(errMsg ?? '取消订单失败');
              }
            },
            child: Text('取消订单', style: TextStyle(color: cs.error)),
          ),
        if (detail?.canConfirm == true || detail?.canDelay == true) ...[
          if (detail?.canDelay == true || detail?.canConfirm == true)
            TextButton(
              onPressed: () async {
                final res = await MallHttp.delayOrderReceipt(widget.order.orderId);
                if (res is Success) {
                  SmartDialog.showToast('已延长收货时间');
                } else if (res case Error(:final errMsg)) {
                  SmartDialog.showToast(errMsg ?? '延长收货失败');
                }
              },
              child: const Text('延长收货'),
            ),
          if (detail?.canConfirm == true)
            TextButton(
              onPressed: () async {
                final res = await MallHttp.confirmOrderReceipt(widget.order.orderId);
                if (res is Success) {
                  SmartDialog.showToast('已确认收货');
                  widget.onStatusUpdated();
                  if (context.mounted) Navigator.of(context).pop();
                } else if (res case Error(:final errMsg)) {
                  SmartDialog.showToast(errMsg ?? '操作失败');
                }
              },
              child: const Text('确认收货'),
            ),
        ],
        if (detail?.canDelete == true ||
            widget.order.status == 4 ||
            widget.order.status == 5)
          TextButton(
            onPressed: () async {
              final res = await MallHttp.deleteOrder(widget.order.orderId);
              if (res is Success) {
                SmartDialog.showToast('已删除订单');
                widget.onStatusUpdated();
                if (context.mounted) Navigator.of(context).pop();
              } else if (res case Error(:final errMsg)) {
                SmartDialog.showToast(errMsg ?? '删除订单失败');
              }
            },
            child: Text('删除订单', style: TextStyle(color: cs.error)),
          ),
        if (detail?.canPay == true)
          FilledButton.tonal(
            onPressed: () async {
              String url = detail?.payUrl ?? '';
              if (url.isEmpty) {
                final pRes = await MallHttp.getOrderPayInfo(widget.order.orderId);
                url = pRes is Success<String>
                    ? pRes.response
                    : widget.order.detailUrl;
              }
              if (context.mounted) Navigator.of(context).pop();
              Get.toNamed(
                '/webview',
                parameters: {'url': url, 'uaType': 'biliApp'},
              );
            },
            child: const Text('继续支付'),
          ),
        TextButton(
          onPressed: () {
            Navigator.of(context).pop();
            Get.toNamed(
              '/webview',
              parameters: {'url': widget.order.detailUrl, 'uaType': 'biliApp'},
            );
          },
          child: const Text('网页详情'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('关闭'),
        ),
      ],
    );
  }
}
