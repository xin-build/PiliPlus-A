import 'package:PiliPlus/common/style.dart';
import 'package:PiliPlus/common/widgets/badge.dart';
import 'package:PiliPlus/common/widgets/dialog/dialog.dart';
import 'package:PiliPlus/common/widgets/flutter/refresh_indicator.dart';
import 'package:PiliPlus/common/widgets/image/network_img_layer.dart';
import 'package:PiliPlus/common/widgets/loading_widget/http_error.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/models/common/badge_type.dart';
import 'package:PiliPlus/models/common/image_preview_type.dart';
import 'package:PiliPlus/models_new/space_garb/garb.dart';
import 'package:PiliPlus/pages/space_garb/controller.dart';
import 'package:PiliPlus/pages/workshop/controller.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/grid.dart';
import 'package:PiliPlus/utils/page_utils.dart';
import 'package:PiliPlus/utils/utils.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

class SpaceGarbPage extends StatefulWidget {
  const SpaceGarbPage({super.key, this.controller});

  final SpaceGarbController? controller;

  @override
  State<SpaceGarbPage> createState() => _SpaceGarbPageState();
}

class _SpaceGarbPageState extends State<SpaceGarbPage> with GridMixin {
  late final int _mid;
  late final String _tag;
  late final SpaceGarbController _controller;

  @override
  void initState() {
    super.initState();
    _mid = widget.controller?.mid ??
        int.tryParse(Get.parameters['mid'] ?? '') ??
        (Accounts.main.isLogin ? Accounts.main.mid : 0);
    _tag = Utils.makeHeroTag(_mid);
    _controller = Get.put(
      widget.controller ?? SpaceGarbController(mid: _mid),
      tag: _tag,
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Obx(() {
          final count = _controller.totalCount.value;
          return Text(count > 0 ? '空间装扮 ($count)' : '空间装扮');
        }),
        actions: [
          if (_controller.isOwner)
            TextButton.icon(
              onPressed: () => showConfirmDialog(
                context: context,
                title: const Text('确定卸下当前空间装扮并恢复默认头图？'),
                onConfirm: _controller.onTakeOff,
              ),
              icon: const Icon(Icons.layers_clear_outlined, size: 18),
              label: const Text('卸下装扮'),
            ),
          const SizedBox(width: 6),
        ],
      ),
      body: SafeArea(
        child: refreshIndicator(
          onRefresh: _controller.onRefresh,
          child: CustomScrollView(
            controller: _controller.scrollController,
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              SliverPadding(
                padding: EdgeInsets.fromLTRB(
                  Style.safeSpace,
                  8,
                  Style.safeSpace,
                  MediaQuery.viewPaddingOf(context).bottom + 32,
                ),
                sliver: Obx(
                  () => _buildBody(theme, _controller.loadingState.value),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildBody(
    ThemeData theme,
    LoadingState<List<SpaceGarbItem>?> loadingState,
  ) {
    return switch (loadingState) {
      Loading() => gridSkeleton,
      Success(:final response) =>
        response != null && response.isNotEmpty
            ? SliverList.separated(
                itemCount: response.length,
                separatorBuilder: (_, _) => const SizedBox(height: 12),
                itemBuilder: (context, index) {
                  if (index == response.length - 1) {
                    _controller.onLoadMore();
                  }
                  return _SpaceGarbSuitCard(
                    item: response[index],
                    isOwner: _controller.isOwner,
                    onDress: _controller.onDress,
                  );
                },
              )
            : HttpError(
                errMsg: _mid == 0 ? '请先登录查看空间装扮（或点击左上角切换登录后下拉刷新）' : '暂无空间装扮收藏',
                btnText: _mid == 0 ? '前往登录' : null,
                onReload: _mid == 0
                    ? () => Get.toNamed('/loginPage')
                    : _controller.onReload,
              ),
      Error(:final errMsg) => HttpError(
          errMsg: _mid == 0
              ? '请先登录查看空间装扮（或切换账号后下拉刷新）'
              : errMsg,
          btnText: _mid == 0 ? '前往登录' : null,
          onReload: _mid == 0
              ? () => Get.toNamed('/loginPage')
              : _controller.onReload,
        ),
    };
  }
}

class _SpaceGarbSuitCard extends StatelessWidget {
  const _SpaceGarbSuitCard({
    required this.item,
    required this.isOwner,
    required this.onDress,
  });

  final SpaceGarbItem item;
  final bool isOwner;
  final Future<void> Function(SpaceGarbItem item, SpaceGarbImage image) onDress;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final previewImages = item.images;
    return Card(
      margin: EdgeInsets.zero,
      shape: const RoundedRectangleBorder(borderRadius: Style.mdRadius),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              item.garbTitle ?? '未命名装扮',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.titleSmall?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          if (item.isDressed) ...[
                            const SizedBox(width: 8),
                            const PBadge(
                              text: '穿戴中',
                              isStack: false,
                              size: PBadgeSize.small,
                            ),
                          ],
                        ],
                      ),
                      if (item.fansNumber != null &&
                          item.fansNumber!.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          '编号 ${item.fansNumber}',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colorScheme.primary,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                if (item.buttonUri != null && item.buttonUri!.isNotEmpty)
                  TextButton(
                    onPressed: () =>
                        WorkshopController.openWorkshopUrl(item.buttonUri),
                    child: Text(item.buttonTitle ?? '详情'),
                  ),
              ],
            ),
            if (previewImages.isNotEmpty) ...[
              const SizedBox(height: 10),
              Builder(
                builder: (context) {
                  final screenW = MediaQuery.sizeOf(context).width;
                  final thumbW = screenW < 360 ? 156.0 : 186.0;
                  final thumbH = screenW < 360 ? 104.0 : 124.0;
                  return SizedBox(
                    height: thumbH,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: previewImages.length,
                      separatorBuilder: (_, _) => const SizedBox(width: 10),
                      itemBuilder: (context, idx) {
                        final img = previewImages[idx];
                        final allUrls = previewImages
                            .map((e) => e.displayImage)
                            .whereType<String>()
                            .map((u) => SourceModel(url: u))
                            .toList();
                        return SizedBox(
                          width: thumbW,
                          child: Stack(
                            children: [
                              InkWell(
                                borderRadius: Style.mdRadius,
                                onTap: allUrls.isEmpty
                                    ? null
                                    : () => PageUtils.imageView(
                                          initialPage: idx.clamp(
                                            0,
                                            allUrls.length - 1,
                                          ),
                                          imgList: allUrls,
                                        ),
                                child: NetworkImgLayer(
                                  src: img.smallImage ?? img.displayImage,
                                  width: thumbW,
                                  height: thumbH,
                                  borderRadius: Style.mdRadius,
                                ),
                              ),
                              if (img.tag != null && img.tag!.isNotEmpty)
                                PBadge(
                                  text: img.tag,
                                  top: 6,
                                  left: 6,
                                  size: PBadgeSize.small,
                                ),
                              if (isOwner && img.id != null)
                                Positioned(
                                  right: 6,
                                  bottom: 6,
                                  child: FilledButton.tonal(
                                    onPressed: img.isDressed
                                        ? null
                                        : () => onDress(item, img),
                                    style: FilledButton.styleFrom(
                                      visualDensity: VisualDensity.compact,
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 10,
                                        vertical: 4,
                                      ),
                                      minimumSize: const Size(52, 34),
                                    ),
                                    child: Text(
                                      img.isDressed ? '已使用' : '穿戴',
                                      style: const TextStyle(fontSize: 12),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        );
                      },
                    ),
                  );
                },
              ),
            ],
          ],
        ),
      ),
    );
  }
}
