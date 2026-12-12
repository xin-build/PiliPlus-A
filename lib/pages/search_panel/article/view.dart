import 'package:PiliPlus/common/widgets/sliver/sliver_floating_header.dart';
import 'package:PiliPlus/models/common/search/article_search_type.dart';
import 'package:PiliPlus/models/search/result.dart';
import 'package:PiliPlus/pages/search_panel/article/controller.dart';
import 'package:PiliPlus/pages/search_panel/article/widgets/item.dart';
import 'package:PiliPlus/pages/search_panel/view.dart';
import 'package:PiliPlus/utils/app_theme_icons.dart';
import 'package:PiliPlus/utils/design_style.dart';
import 'package:PiliPlus/utils/grid.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

class SearchArticlePanel extends CommonSearchPanel {
  const SearchArticlePanel({
    super.key,
    required super.keyword,
    required super.tag,
    required super.searchType,
  });

  @override
  State<SearchArticlePanel> createState() => _SearchArticlePanelState();
}

class _SearchArticlePanelState
    extends
        CommonSearchPanelState<
          SearchArticlePanel,
          SearchArticleData,
          SearchArticleItemModel
        >
    with GridMixin {
  @override
  late final SearchArticleController controller;

  @override
  void initState() {
    super.initState();
    controller = Get.put(
      SearchArticleController(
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
                () => DesignChoiceStrip<ArticleOrderType>(
                  showTrack: false,
                  padding: EdgeInsets.zero,
                  value: controller.articleOrderType.value,
                  options: ArticleOrderType.values
                      .map(
                        (e) => DesignSegmentedOption<ArticleOrderType>(
                          value: e,
                          label: e.label,
                        ),
                      )
                      .toList(),
                  onChanged: (e) {
                    controller.articleOrderType.value = e;
                    controller.order = e.order;
                    controller.onSortSearch(getBack: false);
                  },
                ),
              ),
            ),
            const SizedBox(width: 8),
            Obx(
              () {
                final active =
                    controller.articleZoneType!.value != ArticleZoneType.all;
                return DesignChoiceChip(
                  selected: active,
                  iconRole: AppIconRole.filter,
                  label: Text(
                    active ? controller.articleZoneType!.value.label : '筛选',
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

  @override
  Widget buildList(List<SearchArticleItemModel> list) {
    return SliverGrid.builder(
      gridDelegate: gridDelegate,
      itemBuilder: (context, index) {
        if (index == list.length - 1) {
          controller.onLoadMore();
        }
        return SearchArticleItem(item: list[index]);
      },
      itemCount: list.length,
    );
  }

  @override
  Widget get buildLoading => gridSkeleton;
}
