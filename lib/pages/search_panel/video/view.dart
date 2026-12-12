import 'package:PiliPlus/common/widgets/sliver/sliver_floating_header.dart';
import 'package:PiliPlus/common/widgets/video_card/video_card_h.dart';
import 'package:PiliPlus/models/common/search/video_search_type.dart';
import 'package:PiliPlus/models/search/result.dart';
import 'package:PiliPlus/pages/search_panel/video/controller.dart';
import 'package:PiliPlus/pages/search_panel/view.dart';
import 'package:PiliPlus/utils/app_theme_icons.dart';
import 'package:PiliPlus/utils/design_style.dart';
import 'package:PiliPlus/utils/grid.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

class SearchVideoPanel extends CommonSearchPanel {
  const SearchVideoPanel({
    super.key,
    required super.keyword,
    required super.tag,
    required super.searchType,
  });

  @override
  State<SearchVideoPanel> createState() => _SearchVideoPanelState();
}

class _SearchVideoPanelState
    extends
        CommonSearchPanelState<
          SearchVideoPanel,
          SearchVideoData,
          SearchVideoItemModel
        >
    with GridMixin, SearchVideoPanelMixin<SearchVideoPanel> {
  @override
  late final SearchVideoController controller;

  @override
  void initState() {
    super.initState();
    controller = Get.put(
      SearchVideoController(
        keyword: widget.keyword,
        searchType: widget.searchType,
        tag: widget.tag,
      ),
      tag: widget.searchType.name + widget.tag,
    );
  }
}

mixin SearchVideoPanelMixin<S extends SearchVideoPanel>
    on
        CommonSearchPanelState<S, SearchVideoData, SearchVideoItemModel>,
        GridMixin {
  @override
  SearchVideoController get controller;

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
                () => DesignChoiceStrip<ArchiveFilterType>(
                  showTrack: false,
                  padding: EdgeInsets.zero,
                  value: controller.selectedType.value,
                  options: ArchiveFilterType.values
                      .map(
                        (e) => DesignSegmentedOption<ArchiveFilterType>(
                          value: e,
                          label: e.desc,
                        ),
                      )
                      .toList(),
                  onChanged: (e) {
                    controller
                      ..order = e == .totalrank ? '' : e.name
                      ..selectedType.value = e
                      ..onSortSearch(getBack: false);
                  },
                ),
              ),
            ),
            const SizedBox(width: 8),
            Obx(
              () {
                final activeCount = controller.activeFilterCount.value;
                final highlighted = activeCount > 0;
                return DesignInteractive(
                  backgroundColor: highlighted
                      ? colorScheme.primary.withValues(alpha: 0.14)
                      : (tokens.isFluent
                            ? tokens.sidebarColor
                            : tokens.elevatedFillColor),
                  shape: tokens.cardShape(
                    radius: tokens.controlRadius,
                    borderColor: highlighted
                        ? colorScheme.primary.withValues(alpha: 0.35)
                        : (tokens.isFluent ? tokens.hairlineColor : null),
                  ),
                  onTap: () => controller.onShowFilterDialog(context),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        DesignThemeIcon(
                          role: AppIconRole.filter,
                          size: 16,
                          selected: highlighted,
                          color: highlighted
                              ? colorScheme.primary
                              : colorScheme.onSurfaceVariant,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          highlighted ? '筛选 $activeCount' : '筛选',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: highlighted ? .w600 : .w500,
                            color: highlighted
                                ? colorScheme.primary
                                : colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget buildList(List<SearchVideoItemModel> list) {
    return SliverGrid.builder(
      gridDelegate: gridDelegate,
      itemBuilder: (context, index) {
        if (index == list.length - 1) {
          controller.onLoadMore();
        }
        return VideoCardH(
          videoItem: list[index],
          onRemove: () => controller.loadingState
            ..value.data!.removeAt(index)
            ..refresh(),
        );
      },
      itemCount: list.length,
    );
  }

  @override
  Widget get buildLoading => gridSkeleton;
}
