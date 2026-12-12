import 'package:PiliPlus/common/skeleton/msg_feed_top.dart';
import 'package:PiliPlus/common/sliver_single_child_delegate.dart';
import 'package:PiliPlus/common/widgets/sliver/sliver_floating_header.dart';
import 'package:PiliPlus/models/common/search/user_search_type.dart';
import 'package:PiliPlus/models/search/result.dart';
import 'package:PiliPlus/pages/search_panel/user/controller.dart';
import 'package:PiliPlus/pages/search_panel/user/widgets/item.dart';
import 'package:PiliPlus/pages/search_panel/view.dart';
import 'package:PiliPlus/utils/app_theme_icons.dart';
import 'package:PiliPlus/utils/design_style.dart';
import 'package:PiliPlus/utils/grid.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart'
    hide SliverGridDelegateWithMaxCrossAxisExtent;

class SearchUserPanel extends CommonSearchPanel {
  const SearchUserPanel({
    super.key,
    required super.keyword,
    required super.tag,
    required super.searchType,
  });

  @override
  State<SearchUserPanel> createState() => _SearchUserPanelState();
}

class _SearchUserPanelState
    extends
        CommonSearchPanelState<
          SearchUserPanel,
          SearchUserData,
          SearchUserItemModel
        > {
  @override
  late final SearchUserController controller;

  @override
  void initState() {
    super.initState();
    controller = Get.put(
      SearchUserController(
        keyword: widget.keyword,
        searchType: widget.searchType,
        tag: widget.tag,
      ),
      tag: widget.searchType.name + widget.tag,
    );
  }

  @override
  Widget buildHeader() {
    final tokens = AppDesign.of(context);
    return SliverFloatingHeaderWidget(
      backgroundColor: tokens.canvasColor,
      child: Padding(
        padding: const .fromLTRB(12, 4, 12, 6),
        child: Row(
          children: [
            Expanded(
              child: Obx(
                () => DesignChoiceStrip<UserOrderType>(
                  showTrack: false,
                  padding: EdgeInsets.zero,
                  value: controller.userOrderType!.value,
                  options: UserOrderType.values
                      .map(
                        (e) => DesignSegmentedOption<UserOrderType>(
                          value: e,
                          label: e.label,
                        ),
                      )
                      .toList(),
                  onChanged: (e) {
                    controller.userOrderType!.value = e;
                    controller.order = e.order;
                    controller.onSortSearch(getBack: false);
                  },
                ),
              ),
            ),
            const SizedBox(width: 8),
            Obx(
              () {
                final active = controller.userType!.value != UserType.all;
                return DesignChoiceChip(
                  selected: active,
                  iconRole: AppIconRole.filter,
                  label: Text(
                    active ? controller.userType!.value.label : '筛选',
                  ),
                  onSelected: (_) => controller.onShowFilterDialog(context),
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  late final gridDelegate = SliverGridDelegateWithMaxCrossAxisExtent(
    maxCrossAxisExtent: Grid.smallCardWidth * 2,
    mainAxisExtent: 66,
  );

  @override
  Widget buildList(List<SearchUserItemModel> list) {
    return SliverGrid.builder(
      gridDelegate: gridDelegate,
      itemBuilder: (BuildContext context, int index) {
        if (index == list.length - 1) {
          controller.onLoadMore();
        }
        return SearchUserItem(
          item: list[index],
        );
      },
      itemCount: list.length,
    );
  }

  @override
  Widget get buildLoading => SliverGrid(
    gridDelegate: gridDelegate,
    delegate: const SliverSingleChildDelegate(
      count: 10,
      child: MsgFeedTopSkeleton(),
    ),
  );
}
