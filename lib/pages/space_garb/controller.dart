import 'package:PiliPlus/http/garb.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/models_new/space_garb/garb.dart';
import 'package:PiliPlus/pages/common/common_list_controller.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';

class SpaceGarbController
    extends CommonListController<SpaceGarbListData, SpaceGarbItem> {
  SpaceGarbController({required this.mid});

  final int mid;
  final RxInt totalCount = 0.obs;
  final RxBool operating = false.obs;

  bool get isOwner => Accounts.main.isLogin && Accounts.main.mid == mid;

  @override
  void onInit() {
    super.onInit();
    if (mid > 0) {
      queryData();
    } else {
      isEnd = true;
      loadingState.value = Success(const []);
    }
  }

  @override
  List<SpaceGarbItem>? getDataList(SpaceGarbListData response) {
    totalCount.value = response.totalCount;
    if (response.list.isEmpty) {
      isEnd = true;
    } else if (totalCount.value > 0 &&
        (loadingState.value.dataOrNull?.length ?? 0) + response.list.length >=
            totalCount.value) {
      isEnd = true;
    }
    return response.list;
  }

  @override
  Future<LoadingState<SpaceGarbListData>> customGetData() =>
      GarbHttp.spaceGarbList(mid: mid, page: page);

  Future<void> onDress(SpaceGarbItem item, SpaceGarbImage image) async {
    if (!isOwner || operating.value) return;
    final garbId = item.garbId;
    final imageId = image.id;
    if (garbId == null || imageId == null) return;
    operating.value = true;
    try {
      final res = await GarbHttp.dressSpaceGarb(
        garbId: garbId,
        imageId: imageId,
      );
      if (res.isSuccess) {
        SmartDialog.showToast('已更换空间装扮');
        await onRefresh();
      } else {
        res.toast();
      }
    } finally {
      operating.value = false;
    }
  }

  Future<void> onTakeOff() async {
    if (!isOwner || operating.value) return;
    operating.value = true;
    try {
      final res = await GarbHttp.takeOffSpaceGarb();
      if (res.isSuccess) {
        SmartDialog.showToast('已恢复默认空间头图');
        await onRefresh();
      } else {
        res.toast();
      }
    } finally {
      operating.value = false;
    }
  }
}
