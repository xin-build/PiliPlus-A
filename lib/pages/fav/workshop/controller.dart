import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/http/workshop.dart';
import 'package:PiliPlus/models_new/workshop/workshop_good.dart';
import 'package:PiliPlus/pages/common/common_list_controller.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';

class FavWorkshopController
    extends CommonListController<WorkshopGoodsData, WorkshopGoodItem> {
  final Rxn<WorkshopSquareBanner> shopSquare = Rxn<WorkshopSquareBanner>();
  final RxInt totalCount = 0.obs;

  @override
  void onInit() {
    super.onInit();
    queryData();
  }

  @override
  List<WorkshopGoodItem>? getDataList(WorkshopGoodsData response) {
    isEnd = !response.hasNextPage;
    totalCount.value = response.total;
    if (response.shopSquare != null) {
      shopSquare.value = response.shopSquare;
    }
    return response.list;
  }

  @override
  Future<LoadingState<WorkshopGoodsData>> customGetData() =>
      WorkshopHttp.favWorkshopGoods(page: page);

  Future<void> onRemove(int index, int itemsId) async {
    final res = await WorkshopHttp.cancelWorkshopFav(itemsId: itemsId);
    if (res.isSuccess) {
      final list = loadingState.value.dataOrNull;
      if (list != null && index >= 0 && index < list.length) {
        list.removeAt(index);
        if (totalCount.value > 0) {
          totalCount.value--;
        }
        loadingState.refresh();
      }
      SmartDialog.showToast('已取消收藏');
    } else {
      res.toast();
    }
  }
}
