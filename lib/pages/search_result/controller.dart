import 'package:PiliPlus/common/widgets/multitask/mini_window_route_scope.dart';
import 'package:PiliPlus/models/common/search/search_type.dart';
import 'package:get/get.dart';

class SearchResultController extends GetxController {
  String keyword = RouteScope.parametersOf()['keyword'] ?? '';

  final RxMap<SearchType, int> count = {
    for (final type in SearchType.values) type: -1,
  }.obs;

  RxInt toTopIndex = (-1).obs;

  @override
  void onClose() {
    toTopIndex.close();
    super.onClose();
  }
}
