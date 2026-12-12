import 'package:PiliPlus/http/dynamics.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/http/msg.dart';
import 'package:PiliPlus/models/common/dynamic/dynamics_type.dart';
import 'package:PiliPlus/models/dynamics/dyn_filter.dart';
import 'package:PiliPlus/models/dynamics/result.dart';
import 'package:PiliPlus/pages/common/common_controller.dart';
import 'package:PiliPlus/pages/common/common_list_controller.dart';
import 'package:PiliPlus/pages/dynamics/controller.dart';
import 'package:PiliPlus/pages/main/controller.dart';
import 'package:PiliPlus/services/account_service.dart';
import 'package:PiliPlus/utils/extension/scroll_controller_ext.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';

class DynamicsTabController
    extends CommonListController<DynamicsDataModel, DynamicItemModel>
    with AccountMixin, RefreshImplMixin {
  DynamicsTabController({required this.dynamicsType});
  final DynamicsTabType dynamicsType;

  String? offset;

  late final mainController = Get.find<MainController>();
  final dynamicsController = Get.find<DynamicsController>();

  Worker? _filterWorker;
  int _autoFilterCompensations = 0;

  @override
  void onInit() {
    super.onInit();
    _filterWorker = ever<DynamicFilterCriteria>(
      dynamicsController.filterCriteria,
      (_) {
        _autoFilterCompensations = 0;
        _maybeCompensateFilter();
      },
    );
    queryData();
  }

  @override
  Future<void> queryData([bool isRefresh = true]) async {
    await super.queryData(isRefresh);
    _maybeCompensateFilter();
  }

  void _maybeCompensateFilter() {
    final criteria = dynamicsController.filterCriteria.value;
    if (!criteria.hasActiveFilters || isEnd || isLoading) {
      return;
    }
    if (_autoFilterCompensations >= 3) {
      return;
    }
    final raw = loadingState.value.dataOrNull;
    if (raw == null || raw.isEmpty) {
      return;
    }
    final visible = criteria.apply(raw);
    if (visible.length < 3) {
      _autoFilterCompensations++;
      onLoadMore();
    }
  }

  @override
  Future<void> onRefresh() {
    if (dynamicsType == .all) {
      mainController.setDynCount();
    }
    offset = null;
    _autoFilterCompensations = 0;
    return super.onRefresh();
  }

  @override
  List<DynamicItemModel>? getDataList(DynamicsDataModel response) {
    offset = response.offset;
    return response.items;
  }

  @override
  Future<LoadingState<DynamicsDataModel>> customGetData() =>
      DynamicsHttp.followDynamic(
        offset: offset,
        type: dynamicsType,
        hostMid: dynamicsController.hostMid,
        tempBannedList: dynamicsController.tempBannedList,
      );

  Future<void> onRemove(
    int index,
    dynamic dynamicId, {
    DynamicItemModel? item,
  }) async {
    final res = await MsgHttp.removeDynamic(dynIdStr: dynamicId);
    if (res.isSuccess) {
      final list = loadingState.value.data;
      if (list != null) {
        final targetIdx = item != null ? list.indexOf(item) : index;
        if (targetIdx >= 0 && targetIdx < list.length) {
          list.removeAt(targetIdx);
        } else {
          list.removeWhere((e) => e.idStr == dynamicId.toString());
        }
        loadingState.refresh();
      }
      SmartDialog.showToast('删除成功');
    } else {
      res.toast();
    }
  }

  @override
  Future<void> onReload() {
    scrollController.jumpToTop();
    _autoFilterCompensations = 0;
    return super.onReload();
  }

  void onBlock(int index, {DynamicItemModel? item}) {
    if (dynamicsType != .up) {
      final list = loadingState.value.data;
      if (list != null) {
        final targetIdx = item != null ? list.indexOf(item) : index;
        if (targetIdx >= 0 && targetIdx < list.length) {
          list.removeAt(targetIdx);
          loadingState.refresh();
        }
      }
    }
  }

  void onUnfold(DynamicItemModel item, int index) {
    try {
      final list = loadingState.value.data!;
      final rawIndex = list.indexOf(item);
      final base = rawIndex != -1 ? rawIndex : index;
      final ids = item.modules.moduleFold!.ids!;
      final flag = base + ids.length + 1;
      for (int i = base + 1; i < flag && i < list.length; i++) {
        list[i].visible = true;
      }
      item.modules.moduleFold = null;
      loadingState.refresh();
    } catch (_) {}
  }

  @override
  void onClose() {
    _filterWorker?.dispose();
    super.onClose();
  }

  @override
  void onChangeAccount(bool isLogin) => onReload();
}
