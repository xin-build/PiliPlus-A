import 'dart:async';

import 'package:PiliPlus/http/dynamics.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/models/common/dynamic/dynamics_type.dart';
import 'package:PiliPlus/models/common/dynamic/up_panel_position.dart';
import 'package:PiliPlus/models/dynamics/dyn_filter.dart';
import 'package:PiliPlus/models/dynamics/up.dart';
import 'package:PiliPlus/pages/common/common_data_controller.dart';
import 'package:PiliPlus/pages/dynamics_tab/controller.dart';
import 'package:PiliPlus/services/account_service.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/extension/scroll_controller_ext.dart';
import 'package:PiliPlus/utils/extension/string_ext.dart';
import 'package:PiliPlus/utils/global_data.dart';
import 'package:PiliPlus/utils/motion_utils.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:easy_debounce/easy_throttle.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart' show TabController;

class DynamicsController
    extends CommonDataController<FollowUpModel, FollowUpModel>
    with GetSingleTickerProviderStateMixin, AccountMixin {
  late final TabController tabController;

  final Set<int> tempBannedList = <int>{};

  String? _offset;
  late int _page = 1;
  late bool _isEnd = false;
  bool _followingsFallback = false;

  final RxBool isLoadingMoreUp = false.obs;
  final RxBool hasMoreFollowUp = true.obs;
  final RxString upLoadError = ''.obs;
  final RxBool allFollowingsLoaded = false.obs;
  final Set<int> _seenUpMids = <int>{};

  final Rx<DynamicFilterCriteria> filterCriteria = DynamicFilterCriteria(
    hideRepost: Pref.dynHideRepost,
  ).obs;
  final RxBool showFilterBar = Pref.dynShowFilterBar.obs;
  final RxBool compactMode = Pref.dynCompactMode.obs;
  final RxBool waterfallFlow = GlobalData().dynamicsWaterfallFlow.obs;
  final RxInt selectedUpMid = (-1).obs;
  final RxString selectedUpName = ''.obs;

  bool get showAllUp => Pref.dynamicsShowAllFollowedUp || _followingsFallback;
  bool get isFollowingsFallbackActive => _followingsFallback;

  late int hostMid = -1, currentMid = -1;
  late bool showLiveUp = Pref.expandDynLivePanel;

  UpPanelPosition get upPanelPosition => Pref.upPanelPosition;

  @visibleForTesting
  Future<LoadingState<FollowUpModel>> Function(
    bool useFollowings,
    int page,
    String? offset,
  )?
  debugFetchUpOverride;

  @override
  final AccountService accountService = Get.find<AccountService>();

  DynamicsTabController? get controller {
    try {
      return Get.find<DynamicsTabController>(
        tag: DynamicsTabType.values[tabController.index].name,
      );
    } catch (_) {
      return null;
    }
  }

  @override
  void onInit() {
    super.onInit();
    tabController = TabController(
      vsync: this,
      length: DynamicsTabType.values.length,
      initialIndex: Pref.defaultDynamicTypeIndex,
      animationDuration: AppMotion.tabDuration,
    );
    queryData();
  }

  void _jumpToTab(int mid) {
    final target = mid == -1 ? 0 : 4;
    if (tabController.index == target) return;
    tabController.animateTo(
      target,
      duration: AppMotion.tabDuration,
      curve: AppMotion.decelerateCurve,
    );
  }

  void onSelectUp(int mid, {String? name}) {
    if (mid == -1) {
      selectedUpMid.value = -1;
      selectedUpName.value = '';
    } else {
      selectedUpMid.value = mid;
      if (name != null && name.isNotEmpty) {
        selectedUpName.value = name;
      } else {
        final existing = loadingState.value.dataOrNull?.upList
            ?.where((e) => e.mid == mid)
            .firstOrNull;
        if (existing?.uname != null && existing!.uname!.isNotEmpty) {
          selectedUpName.value = existing.uname!;
        }
      }
    }

    if (currentMid == mid) {
      _jumpToTab(mid);
      if (mid == -1) {
        singleRefresh();
      }
      controller?.onReload();
      return;
    }

    if (mid != -1) {
      hostMid = mid;
      try {
        Get.find<DynamicsTabController>(
          tag: DynamicsTabType.up.name,
        ).onReload();
      } catch (_) {}
    }

    currentMid = mid;
    _jumpToTab(mid);
  }

  void updateFilter(DynamicFilterCriteria next) {
    filterCriteria.value = next;
  }

  void resetFilters({bool clearSelectedUp = false}) {
    filterCriteria.value = filterCriteria.value.reset();
    GStorage.setting.put(SettingBoxKey.dynHideRepost, false);
    if (clearSelectedUp && currentMid != -1) {
      onSelectUp(-1);
    }
  }

  void toggleFilterBar() {
    final next = !showFilterBar.value;
    showFilterBar.value = next;
    GStorage.setting.put(SettingBoxKey.dynShowFilterBar, next);
  }

  void toggleCompactMode() {
    final next = !compactMode.value;
    compactMode.value = next;
    GStorage.setting.put(SettingBoxKey.dynCompactMode, next);
  }

  void toggleHideRepost() {
    final next = !filterCriteria.value.hideRepost;
    filterCriteria.value = filterCriteria.value.copyWith(hideRepost: next);
    GStorage.setting.put(SettingBoxKey.dynHideRepost, next);
  }

  void toggleWaterfallFlow() {
    final next = !GlobalData().dynamicsWaterfallFlow;
    GlobalData().dynamicsWaterfallFlow = next;
    waterfallFlow.value = next;
    GStorage.setting.put(SettingBoxKey.dynamicsWaterfallFlow, next);
  }

  void filterOnlyUpInFeed(int mid, String? name) {
    if (filterCriteria.value.onlyUpMid == mid) {
      filterCriteria.value = filterCriteria.value.copyWith(clearOnlyUp: true);
    } else {
      filterCriteria.value = filterCriteria.value.copyWith(
        onlyUpMid: mid,
        onlyUpName: name,
      );
    }
  }

  Future<void> singleRefresh() {
    _page = 1;
    _offset = null;
    _isEnd = false;
    _followingsFallback = false;
    _seenUpMids.clear();
    upLoadError.value = '';
    allFollowingsLoaded.value = false;
    hasMoreFollowUp.value = true;
    return super.onRefresh();
  }

  @override
  Future<void> onRefresh() {
    final controller = this.controller;
    if (controller != null) {
      singleRefresh();
      return controller.onRefresh();
    }
    return singleRefresh();
  }

  @override
  Future<void> showRefresh() {
    final controller = this.controller;
    if (controller != null) {
      singleRefresh();
      return controller.showRefresh();
    }
    return singleRefresh();
  }

  @override
  void animateToTop() {
    controller?.animateToTop();
    scrollController.animToTop();
  }

  @override
  void toTopOrRefresh() {
    final ctr = controller;
    if (ctr?.scrollController.hasClients == true) {
      if (ctr!.scrollController.position.pixels == 0) {
        if (scrollController.hasClients &&
            scrollController.position.pixels != 0) {
          scrollController.animToTop();
        }
        EasyThrottle.throttle(
          'topOrRefresh',
          const Duration(milliseconds: 500),
          showRefresh,
        );
      } else {
        animateToTop();
      }
    } else {
      super.toTopOrRefresh();
    }
  }

  @override
  void onClose() {
    tabController.dispose();
    super.onClose();
  }

  @override
  void onChangeAccount(bool isLogin) => onReload();

  @override
  Future<LoadingState<FollowUpModel>> customGetData() {
    if (debugFetchUpOverride case final hook?) {
      if (_offset == null) {
        return hook(false, _page, null);
      }
      return hook(showAllUp, _page, _offset);
    }
    if (_offset == null) {
      return DynamicsHttp.followUp();
    }
    if (showAllUp) {
      return DynamicsHttp.followings(
        vmid: Accounts.main.mid,
        pn: _page,
        orderType: 'attention',
        ps: 50,
      );
    } else {
      return DynamicsHttp.dynUpList(_offset);
    }
  }

  Future<void> ensureLoadMoreUp({bool forceAllFollowings = false}) async {
    if (forceAllFollowings && !_followingsFallback) {
      if (_isEnd || _offset == null || !showAllUp) {
        _followingsFallback = true;
        _isEnd = false;
        allFollowingsLoaded.value = false;
        hasMoreFollowUp.value = true;
      }
    }
    await queryData(false);
  }

  @override
  Future<void> queryData([bool isRefresh = true]) async {
    if (isRefresh) {
      _page = 1;
      _offset = null;
      _isEnd = false;
      _followingsFallback = false;
      _seenUpMids.clear();
      upLoadError.value = '';
      allFollowingsLoaded.value = false;
      hasMoreFollowUp.value = true;
      return super.queryData(true);
    }

    if (_isEnd || isLoading || isLoadingMoreUp.value) {
      return;
    }
    if (showAllUp && Accounts.main.mid == 0 && debugFetchUpOverride == null) {
      _isEnd = true;
      allFollowingsLoaded.value = true;
      hasMoreFollowUp.value = false;
      return;
    }

    isLoading = true;
    isLoadingMoreUp.value = true;
    upLoadError.value = '';

    try {
      var emptyOverlapPages = 0;
      while (emptyOverlapPages < 3 && !_isEnd) {
        final LoadingState<FollowUpModel> response = await customGetData();
        if (response is Success<FollowUpModel>) {
          final added = _handleLoadMoreSuccess(response.response);
          if (added > 0) {
            break;
          }
          // When dynUpList just ended and seamlessly switched to followings,
          // fetch the first followings page immediately instead of stalling UI.
          if (_followingsFallback || !_isEnd) {
            emptyOverlapPages++;
            continue;
          }
          break;
        } else {
          upLoadError.value = response is Error
              ? (response.errMsg ?? '加载失败')
              : '加载失败';
          break;
        }
      }
    } finally {
      isLoading = false;
      isLoadingMoreUp.value = false;
    }
  }

  int _handleLoadMoreSuccess(FollowUpModel res) {
    final usingFollowings = showAllUp;
    final rawList = res.upList ?? const <UpItem>[];

    if (usingFollowings) {
      _page++;
      final newItems = <UpItem>[];
      for (final item in rawList) {
        if (_seenUpMids.add(item.mid)) {
          newItems.add(item);
        }
      }
      if (newItems.isNotEmpty) {
        loadingState
          ..value.dataOrNull?.addAllUpList(newItems)
          ..refresh();
      }
      final reachedTotal =
          res.total != null && (_page - 1) * 50 >= res.total!;
      if (rawList.isEmpty || rawList.length < 50 || reachedTotal) {
        _isEnd = true;
        allFollowingsLoaded.value = true;
        hasMoreFollowUp.value = false;
      }
      return newItems.length;
    }

    // dynUpList pagination: when dynamic uplist ends or stops yielding items,
    // seamlessly fall back to /x/relation/followings so all followed UPs expand.
    _offset = res.offset;
    final newItems = <UpItem>[];
    for (final item in rawList) {
      if (_seenUpMids.add(item.mid)) {
        newItems.add(item);
      }
    }
    if (newItems.isNotEmpty) {
      loadingState
        ..value.dataOrNull?.addAllUpList(newItems)
        ..refresh();
    }

    if (res.hasMore != true || _offset.isNullOrEmpty) {
      if (Accounts.main.mid != 0 || debugFetchUpOverride != null) {
        _followingsFallback = true;
        _offset ??= '';
        _isEnd = false;
        hasMoreFollowUp.value = true;
      } else {
        _isEnd = true;
        allFollowingsLoaded.value = true;
        hasMoreFollowUp.value = false;
      }
    }
    return newItems.length;
  }

  @override
  bool customHandleResponse(bool isRefresh, Success<FollowUpModel> response) {
    final res = response.response;
    if (isRefresh) {
      _seenUpMids.clear();
      if (res.upList case final list?) {
        for (final item in list) {
          _seenUpMids.add(item.mid);
        }
      }
      final canFetchFollowings =
          Accounts.main.mid != 0 || debugFetchUpOverride != null;
      if (Pref.dynamicsShowAllFollowedUp) {
        _offset = '';
        hasMoreFollowUp.value = canFetchFollowings;
      } else {
        _offset = res.offset;
        if ((res.hasMore != true || _offset.isNullOrEmpty) &&
            canFetchFollowings) {
          _followingsFallback = true;
          _offset ??= '';
          hasMoreFollowUp.value = true;
        } else {
          hasMoreFollowUp.value =
              (res.hasMore == true && !_offset.isNullOrEmpty) ||
              canFetchFollowings;
        }
      }
      _isEnd = false;
      loadingState.value = response;
      return true;
    }

    _handleLoadMoreSuccess(res);
    return true;
  }
}
