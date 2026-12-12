import 'package:PiliPlus/common/widgets/loading_widget/http_error.dart';
import 'package:PiliPlus/common/widgets/multitask/mini_window_route_scope.dart';
import 'package:PiliPlus/common/widgets/video_card/video_card_h.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/models/model_hot_video_item.dart';
import 'package:PiliPlus/pages/video/related/controller.dart';
import 'package:PiliPlus/utils/extension/get_ext.dart';
import 'package:PiliPlus/utils/grid.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

class RelatedVideoPanel extends StatefulWidget {
  const RelatedVideoPanel({super.key, required this.heroTag});
  final String heroTag;
  @override
  State<RelatedVideoPanel> createState() => _RelatedVideoPanelState();
}

class _RelatedVideoPanelState extends State<RelatedVideoPanel> with GridMixin {
  late final RelatedController _relatedController;

  @override
  void initState() {
    super.initState();
    _relatedController = RouteScope.runWithContext(
      context,
      () => Get.putOrFind(
        RelatedController.new,
        tag: widget.heroTag,
      ),
    );
    RouteScope.registerDisposer(context, () {
      if (Get.isRegistered<RelatedController>(tag: widget.heroTag)) {
        Get.delete<RelatedController>(tag: widget.heroTag, force: true);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return SliverPadding(
      padding: const EdgeInsets.only(top: 7, bottom: 100),
      sliver: SliverLayoutBuilder(
        builder: (context, constraints) => Obx(
          () => _buildBody(
            _relatedController.loadingState.value,
            constraints.crossAxisExtent,
          ),
        ),
      ),
    );
  }

  Widget _buildBody(
    LoadingState<List<HotVideoItemModel>?> loadingState,
    double crossAxisExtent,
  ) {
    final delegate = adaptiveGridDelegate(
      crossAxisExtent,
      minTileWidth: 360,
    );
    return switch (loadingState) {
      Loading() => adaptiveGridSkeleton(
        crossAxisExtent,
        minTileWidth: 360,
      ),
      Success(:final response) =>
        response != null && response.isNotEmpty
            ? SliverGrid.builder(
                gridDelegate: delegate,
                itemBuilder: (context, index) {
                  return VideoCardH(
                    videoItem: response[index],
                    onRemove: () => _relatedController.loadingState
                      ..value.data!.removeAt(index)
                      ..refresh(),
                  );
                },
                itemCount: response.length,
              )
            : const SliverToBoxAdapter(),
      Error(:final errMsg) => HttpError(
        errMsg: errMsg,
        onReload: _relatedController.onReload,
      ),
    };
  }
}
