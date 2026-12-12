import 'dart:math';

import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/models/common/search/video_search_type.dart';
import 'package:PiliPlus/models/search/result.dart';
import 'package:PiliPlus/pages/search_panel/controller.dart';
import 'package:PiliPlus/utils/app_scheme.dart';
import 'package:PiliPlus/utils/app_theme_icons.dart';
import 'package:PiliPlus/utils/date_utils.dart';
import 'package:PiliPlus/utils/design_style.dart';
import 'package:PiliPlus/utils/id_utils.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

mixin SearchVideoMixin on SearchVideoController {
  late bool _hasJump2Video = false;

  @override
  void onInit() {
    super.onInit();
    _jump2Video();
  }

  @override
  bool customHandleResponse(bool isRefresh, Success<SearchVideoData> response) {
    if (isRefresh && !_hasJump2Video) {
      _hasJump2Video = true;
      _onPushDetail(response.response.list);
    }
    return super.customHandleResponse(isRefresh, response);
  }

  void _onPushDetail(List<SearchVideoItemModel>? resultList) {
    try {
      final aid = int.tryParse(keyword);
      if (aid != null && resultList?.firstOrNull?.aid == aid) {
        PiliScheme.videoPush(aid, null, showDialog: false);
      }
    } catch (_) {}
  }

  void _jump2Video() {
    if (IdUtils.avRegexExact.hasMatch(keyword)) {
      _hasJump2Video = true;
      PiliScheme.videoPush(
        int.parse(keyword.substring(2)),
        null,
        showDialog: false,
      );
    } else if (IdUtils.bvRegexExact.hasMatch(keyword)) {
      _hasJump2Video = true;
      PiliScheme.videoPush(null, keyword, showDialog: false);
    }
  }
}

class SearchVideoController
    extends SearchPanelController<SearchVideoData, SearchVideoItemModel> {
  SearchVideoController({
    required super.keyword,
    required super.searchType,
    required super.tag,
  });

  @override
  void onInit() {
    super.onInit();
    videoDurationType = .all;
    videoZoneType = .all;
    DateTime now = DateTime.now();
    pubBeginDate = DateTime(now.year, now.month, 1, 0, 0, 0);
    pubEndDate = DateTime(now.year, now.month, now.day, 23, 59, 59);
  }

  @override
  List<SearchVideoItemModel>? getDataList(SearchVideoData response) {
    return response.list;
  }

  final Rx<ArchiveFilterType> selectedType = ArchiveFilterType.totalrank.obs;
  final RxInt activeFilterCount = 0.obs;
  VideoPubTimeType? pubTimeType = VideoPubTimeType.all;
  late DateTime pubBeginDate;
  late DateTime pubEndDate;
  bool customPubBeginDate = false;
  bool customPubEndDate = false;

  void _syncActiveFilterCount() {
    int count = 0;
    if (pubTimeType != VideoPubTimeType.all) count++;
    if (videoDurationType != VideoDurationType.all) count++;
    if (videoZoneType != VideoZoneType.all) count++;
    activeFilterCount.value = count;
  }

  void resetFilters({bool refresh = true}) {
    final now = DateTime.now();
    pubTimeType = VideoPubTimeType.all;
    videoDurationType = VideoDurationType.all;
    videoZoneType = VideoZoneType.all;
    customPubBeginDate = false;
    customPubEndDate = false;
    pubBeginDate = DateTime(now.year, now.month, 1, 0, 0, 0);
    pubEndDate = DateTime(now.year, now.month, now.day, 23, 59, 59);
    pubBegin = null;
    pubEnd = null;
    _syncActiveFilterCount();
    if (refresh) {
      onSortSearch(getBack: false, label: '已重置筛选');
    }
  }

  void onShowFilterDialog(BuildContext context) {
    showDesignBottomSheet(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      title: const Text('搜索筛选'),
      constraints: BoxConstraints(
        maxWidth: min(640, MediaQuery.shortestSideOf(context)),
      ),
      builder: (sheetCtx) => StatefulBuilder(
        builder: (context, setState) {
          final theme = Theme.of(context);
          final cs = theme.colorScheme;
          final tokens = AppDesign.of(context);
          Widget dateWidget([bool isFirst = true]) {
            final enable =
                pubTimeType == null &&
                (isFirst ? customPubBeginDate : customPubEndDate);
            return DesignInteractive(
              backgroundColor: enable
                  ? cs.primary.withValues(alpha: 0.14)
                  : (tokens.isFluent
                        ? tokens.sidebarColor
                        : tokens.elevatedFillColor),
              shape: tokens.cardShape(
                radius: tokens.controlRadius,
                borderColor: enable
                    ? cs.primary.withValues(alpha: 0.45)
                    : (tokens.isFluent ? tokens.hairlineColor : null),
              ),
              onTap: () {
                showDatePicker(
                  context: context,
                  initialDate: isFirst ? pubBeginDate : pubEndDate,
                  firstDate: isFirst ? DateTime(2009, 6, 26) : pubBeginDate,
                  lastDate: isFirst ? pubEndDate : DateTime.now(),
                ).then((selectedDate) {
                  if (selectedDate != null) {
                    if (isFirst) {
                      customPubBeginDate = true;
                      pubBeginDate = selectedDate;
                    } else {
                      customPubEndDate = true;
                      pubEndDate = selectedDate;
                    }
                    pubTimeType = null;
                    SmartDialog.dismiss();
                    pubBegin =
                        DateTime(
                          pubBeginDate.year,
                          pubBeginDate.month,
                          pubBeginDate.day,
                          0,
                          0,
                          0,
                        ).millisecondsSinceEpoch ~/
                        1000;
                    pubEnd =
                        DateTime(
                          pubEndDate.year,
                          pubEndDate.month,
                          pubEndDate.day,
                          23,
                          59,
                          59,
                        ).millisecondsSinceEpoch ~/
                        1000;
                    _syncActiveFilterCount();
                    setState(() {});
                    onSortSearch(getBack: false);
                  }
                });
              },
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 8,
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    DesignThemeIcon(
                      icon: enable
                          ? Icons.date_range_rounded
                          : Icons.calendar_today_outlined,
                      size: 15,
                      selected: enable,
                      color: enable ? cs.primary : cs.onSurfaceVariant,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      DateFormatUtils.longFormat.format(
                        isFirst ? pubBeginDate : pubEndDate,
                      ),
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: enable ? .w600 : .w500,
                        color: enable ? cs.primary : cs.onSurface,
                      ),
                    ),
                  ],
                ),
              ),
            );
          }

          return SingleChildScrollView(
            padding: EdgeInsets.only(
              top: 12,
              left: 16,
              right: 16,
              bottom: 32 + MediaQuery.viewPaddingOf(context).bottom,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Text(
                      '发布时间',
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: .w700,
                      ),
                    ),
                    const Spacer(),
                    TextButton(
                      onPressed: () {
                        resetFilters(refresh: true);
                        setState(() {});
                      },
                      child: const Text('重置筛选'),
                    ),
                    FilledButton(
                      onPressed: () => Navigator.of(sheetCtx).maybePop(),
                      child: const Text('完成'),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: VideoPubTimeType.values.map(
                    (e) {
                      final isCurr = e == pubTimeType;
                      return DesignChoiceChip(
                        selected: isCurr,
                        label: Text(e.label),
                        onSelected: (_) {
                          pubTimeType = e;
                          customPubBeginDate = false;
                          customPubEndDate = false;
                          final now = DateTime.now();
                          if (e == VideoPubTimeType.all) {
                            pubBegin = null;
                            pubEnd = null;
                            pubBeginDate = DateTime(now.year, now.month, 1);
                            pubEndDate = DateTime(
                              now.year,
                              now.month,
                              now.day,
                              23,
                              59,
                              59,
                            );
                          } else {
                            final start = DateTime(
                              now.year,
                              now.month,
                              now.day -
                                  (e == VideoPubTimeType.day
                                      ? 0
                                      : e == VideoPubTimeType.week
                                      ? 6
                                      : 179),
                              0,
                              0,
                              0,
                            );
                            final end = DateTime(
                              now.year,
                              now.month,
                              now.day,
                              23,
                              59,
                              59,
                            );
                            pubBeginDate = start;
                            pubEndDate = end;
                            pubBegin = start.millisecondsSinceEpoch ~/ 1000;
                            pubEnd = end.millisecondsSinceEpoch ~/ 1000;
                          }
                          _syncActiveFilterCount();
                          setState(() {});
                          onSortSearch(getBack: false, label: e.label);
                        },
                      );
                    },
                  ).toList(),
                ),
                const SizedBox(height: 10),
                Row(
                  spacing: 8,
                  children: [
                    Expanded(child: dateWidget()),
                    Text(
                      '至',
                      style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant),
                    ),
                    Expanded(child: dateWidget(false)),
                  ],
                ),
                const SizedBox(height: 20),
                Text(
                  '内容时长',
                  style: theme.textTheme.titleSmall?.copyWith(fontWeight: .w700),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: VideoDurationType.values.map(
                    (e) {
                      final isCurr = e == videoDurationType;
                      return DesignChoiceChip(
                        selected: isCurr,
                        label: Text(e.label),
                        onSelected: (_) {
                          videoDurationType = e;
                          _syncActiveFilterCount();
                          setState(() {});
                          onSortSearch(getBack: false, label: e.label);
                        },
                      );
                    },
                  ).toList(),
                ),
                const SizedBox(height: 20),
                Text(
                  '内容分区',
                  style: theme.textTheme.titleSmall?.copyWith(fontWeight: .w700),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: VideoZoneType.values.map(
                    (e) {
                      final isCurr = e == videoZoneType;
                      return DesignChoiceChip(
                        selected: isCurr,
                        label: Text(e.label),
                        onSelected: (_) {
                          videoZoneType = e;
                          _syncActiveFilterCount();
                          setState(() {});
                          onSortSearch(getBack: false, label: e.label);
                        },
                      );
                    },
                  ).toList(),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
