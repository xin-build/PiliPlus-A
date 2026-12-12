import 'dart:math' show min;

import 'package:PiliPlus/common/assets.dart';
import 'package:PiliPlus/common/widgets/button/icon_button.dart';
import 'package:PiliPlus/common/widgets/flutter/refresh_indicator.dart';
import 'package:PiliPlus/common/widgets/gesture/tap_gesture_recognizer.dart';
import 'package:PiliPlus/common/widgets/image/network_img_layer.dart';
import 'package:PiliPlus/common/widgets/image_viewer/hero.dart';
import 'package:PiliPlus/common/widgets/multitask/mini_window_route_scope.dart';
import 'package:PiliPlus/common/widgets/multitask/multitask_overlay.dart';
import 'package:PiliPlus/common/widgets/progress_bar/audio_video_progress_bar.dart';
import 'package:PiliPlus/common/widgets/progress_bar/segment_progress_bar.dart';
import 'package:PiliPlus/common/widgets/scaffold/simple_scaffold.dart';
import 'package:PiliPlus/common/widgets/scroll_physics.dart'
    show platformClampingPhysics;
import 'package:PiliPlus/common/widgets/selection_text.dart';
import 'package:PiliPlus/grpc/bilibili/app/listener/v1.pb.dart';
import 'package:PiliPlus/models/common/image_preview_type.dart';
import 'package:PiliPlus/models/common/image_type.dart';
import 'package:PiliPlus/pages/audio/controller.dart';
import 'package:PiliPlus/pages/audio/volume_button.dart';
import 'package:PiliPlus/pages/setting/models/play_settings.dart'
    show showPlayerVolumeDialog;
import 'package:PiliPlus/pages/video/introduction/ugc/widgets/action_item.dart';
import 'package:PiliPlus/pages/video/widgets/header_control.dart'
    show HeaderControlState;
import 'package:PiliPlus/plugin/pl_player/models/play_repeat.dart';
import 'package:PiliPlus/services/shutdown_timer_service.dart';
import 'package:PiliPlus/utils/app_theme_icons.dart';
import 'package:PiliPlus/utils/date_utils.dart';
import 'package:PiliPlus/utils/design_style.dart';
import 'package:PiliPlus/utils/duration_utils.dart';
import 'package:PiliPlus/utils/extension/num_ext.dart';
import 'package:PiliPlus/utils/extension/string_ext.dart';
import 'package:PiliPlus/utils/extension/theme_ext.dart';
import 'package:PiliPlus/utils/num_utils.dart';
import 'package:PiliPlus/utils/page_utils.dart';
import 'package:PiliPlus/utils/platform_utils.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/utils.dart';
import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:get/get.dart';
import 'package:material_design_icons_flutter/material_design_icons_flutter.dart';
import 'package:material_ui/material_ui.dart' hide DraggableScrollableSheet;

class AudioPage extends StatefulWidget {
  const AudioPage({super.key});

  @override
  State<AudioPage> createState() => _AudioPageState();

  static void toActiveAudioPage() => Get.toNamed(
    '/audio',
    arguments: const {'reuseActive': true},
  );

  static void toAudioPage({
    int? id,
    required int oid,
    List<int>? subId,
    required int itemType,
    required PlaylistSource from,
    String? heroTag,
    Duration? start,
    String? audioUrl,
    int? extraId,
    List<DetailItem>? initialPlaylist,
  }) => Get.toNamed(
    '/audio',
    arguments: {
      'id': ?id,
      'oid': oid,
      'subId': ?subId,
      'from': from,
      'itemType': itemType,
      'heroTag': ?heroTag,
      'start': ?start,
      'audioUrl': ?audioUrl,
      'extraId': ?extraId,
      'initialPlaylist': ?initialPlaylist,
    },
  );
}

extension _ListOrderExt on ListOrder {
  String get title => const ['无序', '正序', '倒序', '随机'][value];
}

class _AudioPageState extends State<AudioPage> {
  late final AudioController _controller;

  @override
  void initState() {
    super.initState();
    final args = RouteScope.argumentsOf(context) as Map? ?? const {};
    _controller = AudioController.obtainForRoute(
      args: args,
      scoped: RouteScope.isInMiniWindow(context),
      context: context,
    );
  }
  late bool isPortrait;
  late ColorScheme colorScheme;
  late EdgeInsets padding;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _controller.didChangeDependencies(context);
    colorScheme = ColorScheme.of(context);
    isPortrait = MediaQuery.isPortraitOf(context);
    padding = MediaQuery.viewPaddingOf(context);
  }

  @override
  Widget build(BuildContext context) {
    return SimpleScaffold(
      appBar: AppBar(
        actions: [
          if (_controller.isUgc && _controller.enableSponsorBlock)
            Obx(() {
              if (_controller.segmentProgressList.isNotEmpty) {
                return IconButton(
                  tooltip: '片段信息',
                  onPressed: _controller.showSBDetail,
                  icon: DesignThemeIcon.adapt(
                    const Icon(MdiIcons.advertisements, size: 22),
                  ),
                );
              }
              return const SizedBox.shrink();
            }),
          Builder(
            builder: (context) {
              return DesignPopupMenuButton<ListOrder>(
                tooltip: '排序',
                icon: const DesignThemeIcon(role: AppIconRole.sort, size: 22),
                initialValue: _controller.order,
                onSelected: (value) {
                  _controller.onChangeOrder(value);
                  (context as Element).markNeedsBuild();
                },
                itemBuilder: (context) => ListOrder.values
                    .map((e) => PopupMenuItem(value: e, child: Text(e.title)))
                    .toList(),
              );
            },
          ),
          IconButton(
            tooltip: '播客广场',
            onPressed: () => Get.toNamed('/podcast'),
            icon: DesignThemeIcon.adapt(
              const Icon(Icons.podcasts_outlined, size: 22),
            ),
          ),
          IconButton(
            tooltip: '定时关闭',
            onPressed: () => shutdownTimerService
              ..onPause ??= _controller.onPause
              ..isPlaying ??= _controller.isPlaying
              ..showScheduleExitDialog(
                context,
                isFullScreen: false,
              ),
            icon: DesignThemeIcon.adapt(const Icon(Icons.schedule, size: 22)),
          ),
          const MultitaskAppBarAction(
            title: '音频播放器',
            subtitle: '后台播客 · 倍速定时',
            icon: Icons.music_note_rounded,
          ),
          IconButton(
            tooltip: '更多',
            onPressed: _showMore,
            icon: DesignThemeIcon.adapt(const Icon(Icons.more_vert, size: 22)),
          ),
          const SizedBox(width: 5),
        ],
      ),
      body: Padding(
        padding: EdgeInsets.only(
          left: 20 + padding.left,
          right: 20 + padding.right,
          bottom: 30 + padding.bottom,
        ),
        child: isPortrait
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: _buildInfo(colorScheme, isPortrait)),
                  const SizedBox(height: 25),
                  _buildProgressBar(colorScheme),
                  _buildDuration(colorScheme),
                  _buildControls(),
                ],
              )
            : Row(
                spacing: 12,
                children: [
                  Expanded(
                    child: _buildInfo(colorScheme, isPortrait),
                  ),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Obx(() {
                          final audioItem = _controller.audioItem.value;
                          if (audioItem != null) {
                            return _buildActions(audioItem);
                          }
                          return const SizedBox.shrink();
                        }),
                        const SizedBox(height: 25),
                        _buildProgressBar(colorScheme),
                        _buildDuration(colorScheme),
                        _buildControls(),
                      ],
                    ),
                  ),
                ],
              ),
      ),
    );
  }

  void _showPlaylist() {
    if (_controller.playlist case final playlist?) {
      final initialScrollOffset = 45.0 * (_controller.index ?? 0);
      final scrollController = ScrollController(
        initialScrollOffset: initialScrollOffset,
      );
      final filterCtr = TextEditingController();
      var filterKw = '';
      showDesignBottomSheet(
        context: context,
        useSafeArea: true,
        isScrollControlled: true,
        builder: (context) {
          final colorScheme = ColorScheme.of(context);
          return StatefulBuilder(
            builder: (context, setSheetState) {
              Widget buildScrollBody() => Obx(() {
                _controller.playlistVersion.value;
                final currIdx = _controller.index ?? -1;
                final kw = filterKw.trim().toLowerCase();
                final entries = <int>[];
                for (int i = 0; i < playlist.length; i++) {
                  final item = playlist[i];
                  if (kw.isEmpty ||
                      item.arc.title.toLowerCase().contains(kw) ||
                      item.owner.name.toLowerCase().contains(kw)) {
                    entries.add(i);
                  }
                }
                return CustomScrollView(
                  controller: scrollController,
                  physics: _controller.reachStart
                      ? null
                      : const AlwaysScrollableScrollPhysics(),
                  slivers: [
                    SliverPadding(
                      padding: EdgeInsets.only(
                        bottom: MediaQuery.paddingOf(context).bottom + 100,
                      ),
                      sliver: SliverList.builder(
                        itemCount:
                            entries.length + (_controller.reachEnd ? 0 : 1),
                        itemBuilder: (_, rowIdx) {
                          if (rowIdx >= entries.length) {
                            return Padding(
                              padding: const EdgeInsets.symmetric(vertical: 10),
                              child: Center(
                                child: TextButton.icon(
                                  onPressed: () =>
                                      _controller.loadNext(context),
                                  icon: DesignThemeIcon.adapt(
                                    const Icon(
                                      Icons.expand_more_rounded,
                                      size: 18,
                                    ),
                                  ),
                                  label: const Text('加载更多播放队列'),
                                ),
                              ),
                            );
                          }
                          final origIdx = entries[rowIdx];
                          if (origIdx == playlist.length - 1 &&
                              !_controller.reachEnd) {
                            _controller.loadNext(context);
                          }
                          final isCurr = origIdx == currIdx;
                          final item = playlist[origIdx];
                          if (item.parts.length > 1 && kw.isEmpty) {
                            final subId = _controller.subId.firstOrNull;
                            return ExpansionTile(
                              dense: true,
                              minTileHeight: 45,
                              initiallyExpanded: isCurr,
                              collapsedIconColor: isCurr
                                  ? colorScheme.primary
                                  : null,
                              iconColor: isCurr
                                  ? null
                                  : colorScheme.onSurfaceVariant,
                              title: Text(
                                item.arc.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: isCurr
                                    ? TextStyle(
                                        fontSize: 14,
                                        color: colorScheme.primary,
                                        fontWeight: FontWeight.bold,
                                      )
                                    : const TextStyle(fontSize: 14),
                              ),
                              trailing: isCurr
                                  ? null
                                  : iconButton(
                                      icon: const DesignThemeIcon(
                                        role: AppIconRole.close,
                                      ),
                                      onPressed: () {
                                        _controller.removePlaylistItem(origIdx);
                                      },
                                      iconColor: colorScheme.outline,
                                      size: 28,
                                      iconSize: 18,
                                    ),
                              children: item.parts.map((e) {
                                final isSubCurr = e.subId == subId;
                                return ListTile(
                                  dense: true,
                                  minTileHeight: 45,
                                  contentPadding:
                                      const EdgeInsetsDirectional.only(
                                        start: 56.0,
                                        end: 24.0,
                                      ),
                                  onTap: () {
                                    Get.back();
                                    if (!isSubCurr) {
                                      _controller.playIndex(
                                        origIdx,
                                        subId: [e.subId],
                                      );
                                    }
                                  },
                                  title: Text.rich(
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: isSubCurr
                                        ? TextStyle(
                                            fontSize: 14,
                                            color: colorScheme.primary,
                                            fontWeight: FontWeight.bold,
                                          )
                                        : TextStyle(
                                            fontSize: 14,
                                            color: colorScheme.onSurfaceVariant,
                                          ),
                                    TextSpan(
                                      children: [
                                        if (isSubCurr) ...[
                                          WidgetSpan(
                                            alignment: .bottom,
                                            child: Image.asset(
                                              Assets.livingChart,
                                              width: 16,
                                              height: 16,
                                              cacheWidth: 16.cacheSize(
                                                context,
                                              ),
                                              color: colorScheme.primary,
                                            ),
                                          ),
                                          const TextSpan(text: '  '),
                                        ],
                                        TextSpan(text: e.title),
                                      ],
                                    ),
                                  ),
                                );
                              }).toList(),
                            );
                          }
                          return ListTile(
                            dense: true,
                            minTileHeight: 45,
                            onTap: () {
                              Get.back();
                              if (!isCurr) {
                                _controller.playIndex(origIdx);
                              }
                            },
                            title: Text.rich(
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: isCurr
                                  ? TextStyle(
                                      fontSize: 14,
                                      color: colorScheme.primary,
                                      fontWeight: FontWeight.bold,
                                    )
                                  : const TextStyle(fontSize: 14),
                              TextSpan(
                                children: [
                                  if (isCurr) ...[
                                    WidgetSpan(
                                      alignment: .bottom,
                                      child: Image.asset(
                                        Assets.livingChart,
                                        width: 16,
                                        height: 16,
                                        cacheWidth: 16.cacheSize(
                                          context,
                                        ),
                                        color: colorScheme.primary,
                                      ),
                                    ),
                                    const TextSpan(text: '  '),
                                  ],
                                  TextSpan(
                                    text: item.arc.title,
                                  ),
                                ],
                              ),
                            ),
                            subtitle: item.owner.name.isNotEmpty
                                ? Text(
                                    item.owner.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      color: colorScheme.outline,
                                    ),
                                  )
                                : null,
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (kw.isEmpty && origIdx > 0)
                                  iconButton(
                                    icon: DesignThemeIcon.adapt(
                                      const Icon(Icons.arrow_upward_rounded),
                                    ),
                                    onPressed: () {
                                      _controller.reorderPlaylistItem(
                                        origIdx,
                                        origIdx - 1,
                                      );
                                    },
                                    iconColor: colorScheme.outline,
                                    size: 26,
                                    iconSize: 16,
                                  ),
                                if (!isCurr)
                                  iconButton(
                                    icon: const DesignThemeIcon(
                                      role: AppIconRole.close,
                                    ),
                                    onPressed: () {
                                      _controller.removePlaylistItem(origIdx);
                                    },
                                    iconColor: colorScheme.outline,
                                    size: 28,
                                    iconSize: 18,
                                  ),
                              ],
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                );
              });

              Widget child = buildScrollBody();
              if (!_controller.reachStart) {
                child = refreshIndicator(
                  onRefresh: () => _controller.loadPrev(context),
                  isClampingScrollPhysics: true,
                  child: child,
                );
              }
              return FractionallySizedBox(
                heightFactor:
                    PlatformUtils.isMobile && !MediaQuery.isPortraitOf(context)
                    ? 1.0
                    : 0.72,
                alignment: Alignment.bottomCenter,
                child: Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                      child: TextField(
                        controller: filterCtr,
                        decoration: InputDecoration(
                          hintText: '在播放队列中搜索标题 / UP主 (${playlist.length})',
                          prefixIcon: const DesignThemeIcon(
                            role: AppIconRole.search,
                            size: 18,
                          ),
                          suffixIcon: filterKw.isNotEmpty
                              ? IconButton(
                                  onPressed: () {
                                    filterCtr.clear();
                                    setSheetState(() => filterKw = '');
                                  },
                                  icon: const DesignThemeIcon(
                                    role: AppIconRole.close,
                                    size: 16,
                                  ),
                                )
                              : null,
                          isDense: true,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                        onChanged: (v) => setSheetState(() => filterKw = v),
                      ),
                    ),
                    Expanded(
                      child: Material(
                        type: .transparency,
                        child: child,
                      ),
                    ),
                    Divider(
                      height: 1,
                      color: colorScheme.outline.withValues(alpha: 0.1),
                    ),
                    Padding(
                      padding: EdgeInsets.only(
                        bottom: MediaQuery.viewPaddingOf(context).bottom,
                      ),
                      child: InkWell(
                        onTap: Get.back,
                        child: SizedBox(
                          height: 45,
                          child: Center(
                            child: Text(
                              '关闭',
                              style: TextStyle(color: colorScheme.outline),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              );
            },
          );
        },
      ).whenComplete(() {
        scrollController.dispose();
        filterCtr.dispose();
      });
    }
  }

  void _showPlaySettings() {
    showDesignBottomSheet(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (context) {
        return ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: min(640, MediaQuery.shortestSideOf(context)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: EdgeInsets.only(
                  top: 8,
                  left: 20,
                  right: 20,
                  bottom: MediaQuery.viewPaddingOf(context).bottom + 20,
                ),
                child: Column(
                spacing: 12,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Builder(
                    builder: (context) => Column(
                      spacing: 12,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('播放倍速(${_controller.speed})'),
                        Slider(
                          padding: EdgeInsets.zero,
                          min: 0.5,
                          max: 2.0,
                          divisions: 15,
                          value: _controller.speed,
                          onChanged: (value) {
                            _controller.speed = value.toPrecision(1);
                            (context as Element).markNeedsBuild();
                          },
                          onChangeEnd: (_) =>
                              _controller.setSpeed(_controller.speed),
                        ),
                      ],
                    ),
                  ),
                  const Text('播放模式'),
                  Wrap(
                    spacing: 16,
                    runSpacing: 12,
                    alignment: WrapAlignment.spaceAround,
                    children: PlayRepeat.values
                        .map(
                          (e) => _playModeWidget(
                            colorScheme: colorScheme,
                            playMode: e,
                          ),
                        )
                        .toList(),
                  ),
                ],
              ),
            ),
          ],
          ),
        );
      },
    );
  }

  Widget _playModeWidget({
    required ColorScheme colorScheme,
    required PlayRepeat playMode,
  }) {
    final isCurr = playMode == _controller.playMode.value;
    final color = isCurr ? colorScheme.primary : colorScheme.outline;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        Get.back();
        if (!isCurr) {
          _controller.playMode.value = playMode;
          GStorage.setting.put(SettingBoxKey.audioPlayMode, playMode.index);
        }
      },
      child: Column(
        spacing: 6,
        children: [
          DecoratedBox(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: isCurr
                  ? colorScheme.primary.withValues(alpha: 0.15)
                  : colorScheme.onInverseSurface.withValues(alpha: 0.8),
            ),
            child: SizedBox(
              width: 40,
              height: 40,
              child: DesignThemeIcon(
                size: 26,
                icon: playMode.icon,
                selected: isCurr,
                color: color,
              ),
            ),
          ),
          Text(
            playMode.label,
            style: TextStyle(fontSize: 13, color: color),
          ),
        ],
      ),
    );
  }

  void _showMore() {
    showDesignBottomSheet(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (context) {
        return ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: min(640, MediaQuery.shortestSideOf(context)),
          ),
          child: Padding(
            padding: EdgeInsets.only(
              bottom: MediaQuery.viewPaddingOf(context).bottom + 20,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ListTile(
                  dense: true,
                  leading: DesignThemeIcon.adapt(
                    const Icon(Icons.warning_amber_rounded, size: 20),
                  ),
                  title: const Text('举报', style: TextStyle(fontSize: 14)),
                  onTap: () {
                    Get.back();
                    PageUtils.reportVideo(_controller.oid.toInt());
                  },
                ),
                if (_controller.player case final player?) ...[
                  ListTile(
                    dense: true,
                    leading: const DesignThemeIcon(
                      role: AppIconRole.about,
                      size: 20,
                    ),
                    title: const Text('播放信息', style: TextStyle(fontSize: 14)),
                    onTap: () {
                      Get.back();
                      HeaderControlState.showPlayerInfo(context, player: player);
                    },
                  ),
                  if (PlatformUtils.isMobile)
                    ListTile(
                      dense: true,
                      leading: DesignThemeIcon.adapt(
                        const Icon(Icons.volume_up, size: 20),
                      ),
                    title: Text(
                      '播放器音量: ${player.getProperty('volume').subLength(3)}%',
                      style: const TextStyle(fontSize: 14),
                    ),
                    onTap: () {
                      Get.back();
                      showPlayerVolumeDialog(
                        context,
                        () {},
                        onChanged: (v) =>
                            _controller.setVolumeCapped(player, v / 100),
                      );
                    },
                  ),
              ],
            ],
          ),
          ),
        );
      },
    );
  }

  Widget _buildActions(DetailItem audioItem) {
    return SizedBox(
      height: 48,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Obx(
            () => ActionItem(
              animation: _controller.tripleAnimation,
              icon: const Icon(FontAwesomeIcons.thumbsUp),
              selectIcon: const Icon(FontAwesomeIcons.solidThumbsUp),
              selectStatus: _controller.hasLike.value,
              semanticsLabel: '点赞',
              text: NumUtils.numFormat(audioItem.stat.like),
              onStartTriple: _controller.onStartTriple,
              onCancelTriple: _controller.onCancelTriple,
            ),
          ),
          Obx(
            () => ActionItem(
              animation: _controller.tripleAnimation,
              icon: const Icon(FontAwesomeIcons.b),
              selectIcon: const Icon(FontAwesomeIcons.b),
              onTap: _controller.actionCoinVideo,
              selectStatus: _controller.hasCoin,
              semanticsLabel: '投币',
              text: NumUtils.numFormat(
                audioItem.stat.coin,
              ),
            ),
          ),
          Obx(
            () => ActionItem(
              animation: _controller.tripleAnimation,
              icon: const Icon(FontAwesomeIcons.star),
              selectIcon: const Icon(FontAwesomeIcons.solidStar),
              onTap: () => _controller.showFavBottomSheet(context),
              onLongPress: () => _controller.showFavBottomSheet(
                context,
                isLongPress: true,
              ),
              selectStatus: _controller.hasFav.value,
              semanticsLabel: '收藏',
              text: NumUtils.numFormat(
                audioItem.stat.favourite,
              ),
            ),
          ),
          ActionItem(
            icon: const Icon(FontAwesomeIcons.comment),
            onTap: _controller.showReply,
            semanticsLabel: '评论',
            text: NumUtils.numFormat(
              audioItem.stat.reply,
            ),
          ),
          ActionItem(
            icon: const Icon(FontAwesomeIcons.shareFromSquare),
            onTap: () => _controller.actionShareVideo(context),
            selectStatus: false,
            semanticsLabel: '分享',
            text: NumUtils.numFormat(
              audioItem.stat.share,
            ),
          ),
          if (audioItem.associatedItem.hasOid() &&
              audioItem.associatedItem.subId.isNotEmpty)
            ActionItem(
              icon: const Icon(FontAwesomeIcons.circlePlay),
              onTap: () {
                _controller.onPause();
                PageUtils.toVideoPage(
                  cid: audioItem.associatedItem.subId.first.toInt(),
                  aid: audioItem.associatedItem.oid.toInt(),
                );
              },
              selectStatus: false,
              semanticsLabel: '看MV',
              text: '看MV',
            ),
        ],
      ),
    );
  }

  void _onDragStart(ThumbDragDetails details) {
    _controller
      ..position.value = details.seconds
      ..isDragging = true;
  }

  void _onDragUpdate(ThumbDragDetails details) {
    _controller.position.value = details.seconds;
  }

  void _onSeek(int milliseconds) {
    _controller
      ..isDragging = false
      ..onSeek(Duration(milliseconds: milliseconds));
  }

  Widget _buildProgressBar(ColorScheme colorScheme) {
    final primary = colorScheme.primary;
    final thumbGlowColor = primary.withAlpha(80);
    final baseBarColor = colorScheme.isDark
        ? const Color(0x33FFFFFF)
        : const Color(0x33999999);
    Widget child = Obx(
      () => ProgressBar(
        progress: _controller.position.value,
        total: _controller.duration.value,
        baseBarColor: baseBarColor,
        progressBarColor: primary,
        bufferedBarColor: Colors.transparent,
        thumbColor: primary,
        thumbGlowColor: thumbGlowColor,
        thumbGlowRadius: 0,
        thumbRadius: 6,
        onDragStart: _onDragStart,
        onDragUpdate: _onDragUpdate,
        onSeek: _onSeek,
      ),
    );
    if (_controller.isUgc && _controller.enableSponsorBlock) {
      child = Stack(
        children: [
          child,
          Positioned(
            left: 0,
            right: 0,
            bottom: 3.5,
            child: Obx(
              () {
                if (_controller.segmentProgressList.isNotEmpty) {
                  return SegmentProgressBar(
                    height: 5,
                    segments: _controller.segmentProgressList,
                  );
                }
                return const SizedBox.shrink();
              },
            ),
          ),
        ],
      );
    }
    if (kDebugMode || PlatformUtils.isDesktop) {
      child = Row(
        spacing: 10,
        children: [
          Expanded(child: child),
          VolumeButton(controller: _controller),
        ],
      );
    }
    return child;
  }

  Widget _buildDuration(ColorScheme colorScheme) {
    return SizedBox(
      height: 30,
      child: DefaultTextStyle(
        style: TextStyle(fontSize: 13, color: colorScheme.outline),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Obx(() {
              final position = _controller.position.value;
              if (_controller.player != null) {
                return Text(
                  DurationUtils.formatDuration(position),
                );
              }
              return const SizedBox.shrink();
            }),
            Obx(() {
              final duration = _controller.duration.value;
              if (_controller.player != null) {
                return Text(
                  DurationUtils.formatDuration(duration),
                );
              }
              return const SizedBox.shrink();
            }),
          ],
        ),
      ),
    );
  }

  Widget _buildControls() {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
      children: [
        Obx(
          () => IconButton(
            onPressed: _showPlaySettings,
            icon: DesignThemeIcon.adapt(
              Icon(
                size: 26,
                _controller.playMode.value.icon,
              ),
            ),
          ),
        ),
        IconButton(
          onPressed: _controller.playPrev,
          icon: DesignThemeIcon.adapt(
            const Icon(
              size: 40,
              Icons.skip_previous_rounded,
            ),
          ),
        ),
        IconButton(
          onPressed: _controller.playOrPause,
          icon: AnimatedIcon(
            size: 40,
            icon: AnimatedIcons.play_pause,
            progress: _controller.animController,
          ),
        ),
        IconButton(
          onPressed: _controller.playNext,
          icon: DesignThemeIcon.adapt(
            const Icon(
              size: 40,
              Icons.skip_next_rounded,
            ),
          ),
        ),
        IconButton(
          onPressed: _showPlaylist,
          icon: DesignThemeIcon.adapt(
            const Icon(
              size: 26,
              Icons.menu_rounded,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildInfo(ColorScheme colorScheme, bool isPortrait) {
    return Obx(() {
      final audioItem = _controller.audioItem.value;
      if (audioItem != null) {
        final cover = audioItem.arc.cover.http2https;
        return Column(
          children: [
            Expanded(
              child: Center(
                child: ListView(
                  padding: .zero,
                  shrinkWrap: true,
                  physics: platformClampingPhysics,
                  key: const PageStorageKey(_AudioPageState),
                  children: [
                    Center(
                      child: GestureDetector(
                        onTap: () => PageUtils.imageView(
                          imgList: [SourceModel(url: cover)],
                        ),
                        child: fromHero(
                          tag: cover,
                          child: NetworkImgLayer(
                            src: cover,
                            width: 170,
                            height: 170,
                            cacheWidth: false,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    SelectionText(
                      audioItem.arc.title,
                      style: const TextStyle(height: 1.7, fontSize: 16),
                    ),
                    const SizedBox(height: 12),
                    if (audioItem.owner.hasName()) ...[
                      GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () {
                          _controller.onPause();
                          Get.toNamed('/member?mid=${audioItem.owner.mid}');
                        },
                        child: Row(
                          spacing: 6,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (audioItem.owner.hasAvatar())
                              NetworkImgLayer(
                                src: audioItem.owner.avatar,
                                width: 22,
                                height: 22,
                                type: ImageType.avatar,
                              ),
                            Text(
                              audioItem.owner.name,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 10),
                    ],
                    Row(
                      children: [
                        DesignThemeIcon(
                          role: AppIconRole.headphones,
                          size: 14,
                          color: colorScheme.outline,
                        ),
                        Text.rich(
                          TextSpan(
                            children: [
                              TextSpan(
                                text:
                                    ' ${NumUtils.numFormat(audioItem.stat.view)}   '
                                    '${DateFormatUtils.dateFormat(audioItem.arc.publish.toInt(), long: DateFormatUtils.longFormatD)}   ',
                              ),
                              TextSpan(
                                text: audioItem.arc.displayedOid,
                                style: TextStyle(color: colorScheme.secondary),
                                recognizer: NoDeadlineTapGestureRecognizer()
                                  ..onTap = () => Utils.copyText(
                                    audioItem.arc.displayedOid,
                                  ),
                              ),
                            ],
                          ),
                          style: TextStyle(
                            fontSize: 13,
                            color: colorScheme.outline,
                          ),
                        ),
                      ],
                    ),
                    if (audioItem.arc.hasDesc()) ...[
                      const SizedBox(height: 10),
                      SelectionText(audioItem.arc.desc),
                    ],
                  ],
                ),
              ),
            ),
            if (isPortrait) ...[
              const SizedBox(height: 10),
              _buildActions(audioItem),
            ],
          ],
        );
      }
      if (_controller.isLoading.value) {
        return const Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            spacing: 12,
            children: [
              CircularProgressIndicator(),
              Text('正在加载音频信息与播放地址...'),
            ],
          ),
        );
      }
      if (_controller.loadError.value case final errMsg?) {
        return Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              spacing: 12,
              children: [
                DesignThemeIcon.adapt(
                  Icon(
                    Icons.music_off_rounded,
                    size: 40,
                    color: colorScheme.outline,
                  ),
                ),
                Text(
                  errMsg,
                  textAlign: TextAlign.center,
                  style: TextStyle(color: colorScheme.onSurfaceVariant),
                ),
                FilledButton.tonalIcon(
                  onPressed: _controller.retryLoad,
                  icon: const DesignThemeIcon(
                    role: AppIconRole.refresh,
                    size: 18,
                  ),
                  label: const Text('重新加载'),
                ),
              ],
            ),
          ),
        );
      }
      return const Center(child: Text('暂无音频信息'));
    });
  }
}

extension _PlayReatExt on PlayRepeat {
  IconData get icon => switch (this) {
    PlayRepeat.pause => Icons.pause_rounded,
    PlayRepeat.listOrder => Icons.keyboard_double_arrow_right_rounded,
    PlayRepeat.singleCycle => Icons.play_circle_outline_rounded,
    PlayRepeat.listCycle => Icons.sync_rounded,
    PlayRepeat.autoPlayRelated => Icons.playlist_play_rounded,
  };
}
