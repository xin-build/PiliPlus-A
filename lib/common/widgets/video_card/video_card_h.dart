import 'package:PiliPlus/common/style.dart';
import 'package:PiliPlus/common/widgets/badge.dart';
import 'package:PiliPlus/common/widgets/image/image_save.dart';
import 'package:PiliPlus/common/widgets/image/network_img_layer.dart';
import 'package:PiliPlus/common/widgets/progress_bar/video_progress_indicator.dart';
import 'package:PiliPlus/common/widgets/stat/stat.dart';
import 'package:PiliPlus/common/widgets/video_popup_menu.dart';
import 'package:PiliPlus/http/search.dart';
import 'package:PiliPlus/models/horizontal_video_model.dart';
import 'package:PiliPlus/models_new/video/video_detail/dimension.dart';
import 'package:PiliPlus/utils/date_utils.dart';
import 'package:PiliPlus/utils/design_style.dart';
import 'package:PiliPlus/utils/duration_utils.dart';
import 'package:PiliPlus/utils/page_utils.dart';
import 'package:PiliPlus/utils/partition_utils.dart';
import 'package:PiliPlus/utils/platform_utils.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:material_ui/material_ui.dart';

// 视频卡片 - 水平布局
class VideoCardH extends StatelessWidget {
  const VideoCardH({
    super.key,
    required this.videoItem,
    this.onTap,
    this.onViewLater,
    this.onRemove,
  });
  final HorizontalVideoModel videoItem;
  final VoidCallback? onTap;
  final ValueChanged<int>? onViewLater;
  final VoidCallback? onRemove;

  void onLongPress() => imageSaveDialog(
    bvid: videoItem.bvid,
    title: videoItem.title,
    cover: videoItem.cover,
  );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = AppDesign.of(context);
    final Widget card = LayoutBuilder(
      builder: (context, cardConstraints) {
        final availW = cardConstraints.maxWidth.isFinite
            ? cardConstraints.maxWidth
            : 400.0;
        final isCompactTile = availW < 330.0;
        final EdgeInsets innerPad = tokens.isMaterial
            ? EdgeInsets.symmetric(
                horizontal: isCompactTile ? 8.0 : Style.safeSpace,
                vertical: 5,
              )
            : EdgeInsets.all(isCompactTile ? 6.0 : 8.0);
        final double outerMarginH = tokens.isMaterial
            ? 0.0
            : (isCompactTile ? 8.0 : Style.safeSpace);
        final double gap = isCompactTile ? 8.0 : 10.0;

        Widget buildThumb() => LayoutBuilder(
          builder: (context, boxConstraints) {
            final double maxWidth = boxConstraints.maxWidth;
            final double maxHeight = boxConstraints.maxHeight;

            final progress = videoItem.progress;

            return Stack(
              clipBehavior: .none,
              children: [
                NetworkImgLayer(
                  key: ValueKey('vch_${videoItem.bvid}_${videoItem.cover}'),
                  src: videoItem.cover,
                  width: maxWidth,
                  height: maxHeight,
                  borderRadius: tokens.isMaterial
                      ? Style.mdRadius
                      : BorderRadius.all(
                          Radius.circular(tokens.isFluent ? 4.0 : 12.0),
                        ),
                ),
                if (videoItem.badge case final badge?)
                  PBadge(
                    text: badge,
                    top: 6.0,
                    right: 6.0,
                    type: switch (badge) {
                      '充电专属' => .error,
                      _ => .primary,
                    },
                  ),
                if (progress != null && progress != 0) ...[
                  PBadge(
                    text: progress == -1
                        ? '已看完'
                        : '${DurationUtils.formatDuration(progress)}/${DurationUtils.formatDuration(videoItem.duration)}',
                    right: 6,
                    bottom: 8,
                    type: .gray,
                  ),
                  Positioned(
                    left: 0,
                    bottom: 0,
                    right: 0,
                    child: VideoProgressIndicator(
                      color: theme.colorScheme.primary,
                      backgroundColor: theme.colorScheme.secondaryContainer,
                      progress: progress == -1
                          ? 1
                          : progress / videoItem.duration,
                    ),
                  ),
                ] else if (videoItem.duration > 0)
                  PBadge(
                    text: DurationUtils.formatDuration(videoItem.duration),
                    right: 6.0,
                    bottom: 6.0,
                    type: .gray,
                  ),
              ],
            );
          },
        );

        // 当容器极窄时，限制封面最大宽度比例（<= 42%），确保标题与元数据区拥有可读空间
        final Widget thumbSlot = isCompactTile
            ? SizedBox(
                width:
                    (availW - outerMarginH * 2 - innerPad.horizontal - gap)
                        .clamp(120.0, 400.0) *
                    0.41,
                child: AspectRatio(
                  aspectRatio: Style.aspectRatio,
                  child: buildThumb(),
                ),
              )
            : AspectRatio(
                aspectRatio: Style.aspectRatio,
                child: buildThumb(),
              );

        final inner = Stack(
          clipBehavior: .none,
          children: [
            DesignInteractive(
              borderRadius: tokens.isMaterial
                  ? null
                  : BorderRadius.all(
                      Radius.circular(tokens.isFluent ? 8.0 : 18.0),
                    ),
              onLongPress: onLongPress,
              onSecondaryTap: PlatformUtils.isMobile
                  ? null
                  : () => PageUtils.showVideoContextMenu(
                      context,
                      videoItem,
                      onSaveCover: onLongPress,
                    ),
              onTap: onTap ?? () => pushVideoH(videoItem),
              child: Padding(
                padding: innerPad,
                child: Row(
                  crossAxisAlignment: .start,
                  children: [
                    thumbSlot,
                    SizedBox(width: gap),
                    content(theme, compact: isCompactTile),
                  ],
                ),
              ),
            ),
            Positioned(
              bottom: 0,
              right: isCompactTile ? 6 : 12,
              width: 29,
              height: 29,
              child: VideoPopupMenu(
                iconSize: 17,
                videoItem: videoItem,
                onRemove: onRemove,
              ),
            ),
          ],
        );

        if (tokens.isMaterial) {
          return Material(type: .transparency, child: inner);
        }
        return Padding(
          padding: EdgeInsets.symmetric(
            horizontal: outerMarginH,
            vertical: 4,
          ),
          child: Card(
            elevation: 0,
            margin: EdgeInsets.zero,
            color: tokens.cardColor,
            shape: tokens.cardShape(radius: tokens.isFluent ? 8.0 : 18.0),
            clipBehavior: Clip.antiAlias,
            child: inner,
          ),
        );
      },
    );
    return card;
  }

  Widget content(ThemeData theme, {bool compact = false}) {
    String pubdate = DateFormatUtils.dateFormat(videoItem.pubdate!);
    if (pubdate != '') pubdate += compact ? ' ' : '  ';
    return Expanded(
      child: Column(
        crossAxisAlignment: .start,
        children: [
          if (videoItem.titleList?.isNotEmpty == true)
            Expanded(
              child: Text.rich(
                overflow: .ellipsis,
                maxLines: 2,
                TextSpan(
                  children: videoItem.titleList!
                      .map(
                        (e) => TextSpan(
                          text: e.text,
                          style: TextStyle(
                            fontSize: compact
                                ? 13
                                : theme.textTheme.bodyMedium!.fontSize,
                            height: compact ? 1.32 : 1.42,
                            letterSpacing: compact ? 0.1 : 0.3,
                            color: e.isEm
                                ? theme.colorScheme.primary
                                : theme.colorScheme.onSurface,
                          ),
                        ),
                      )
                      .toList(),
                ),
              ),
            )
          else
            Expanded(
              child: Text(
                videoItem.title,
                textAlign: .start,
                style: TextStyle(
                  fontSize: compact ? 13 : theme.textTheme.bodyMedium!.fontSize,
                  height: compact ? 1.32 : 1.42,
                  letterSpacing: compact ? 0.1 : 0.3,
                ),
                maxLines: 2,
                overflow: .ellipsis,
              ),
            ),
          Text(
            "$pubdate${videoItem.owner.name}",
            maxLines: 1,
            style: TextStyle(
              fontSize: compact ? 11.5 : 12,
              height: 1,
              color: theme.colorScheme.outline,
              overflow: .ellipsis,
            ),
          ),
          if (videoItem.isLive != true) ...[
            const SizedBox(height: 3),
            Row(
              children: [
                StatWidget(
                  type: .play,
                  value: videoItem.stat.view,
                ),
                SizedBox(width: compact ? 6 : 8),
                StatWidget(
                  type: .danmaku,
                  value: videoItem.stat.danmu,
                ),
                if (!compact &&
                    Pref.showCardPartitionBadge &&
                    (videoItem.resolvedTname?.isNotEmpty ?? false)) ...[
                  const SizedBox(width: 6),
                  Flexible(
                    child: VideoPartitionChip(
                      tname: videoItem.resolvedTname!,
                      tid: videoItem.resolvedTid,
                      compact: true,
                    ),
                  ),
                ],
                SizedBox(width: compact ? 20 : 24),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

Future<void> pushVideoH(HorizontalVideoModel videoItem) async {
  if (videoItem.isPugv ?? false) {
    PageUtils.viewPugv(seasonId: videoItem.seasonId);
    return;
  }

  if (videoItem.isLive ?? false) {
    if (videoItem.roomId case final roomId?) {
      PageUtils.toLiveRoom(roomId);
    }
    return;
  }

  if (videoItem.redirectUrl?.isNotEmpty == true &&
      PageUtils.viewPgcFromUri(videoItem.redirectUrl!)) {
    return;
  }

  int? cid = videoItem.cid;
  Dimension? dimension = videoItem.dimension;
  if (cid == null) {
    if (await SearchHttp.ab2cWithDimension(
          aid: videoItem.aid,
          bvid: videoItem.bvid,
        )
        case final res?) {
      cid = res.cid;
      dimension = res.dimension;
    }
  }
  if (cid != null) {
    PageUtils.toVideoPage(
      bvid: videoItem.bvid,
      cid: cid,
      cover: videoItem.cover,
      title: videoItem.title,
      dimension: dimension,
    );
  }
}
