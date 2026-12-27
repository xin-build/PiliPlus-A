import 'dart:async';
import 'dart:math' as math;

import 'package:PiliPlus/common/widgets/multitask/mini_window_route_scope.dart';
import 'package:PiliPlus/common/widgets/share/bili_share_sheet.dart';
import 'package:PiliPlus/http/constants.dart';
import 'package:PiliPlus/http/fav.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/http/mall.dart';
import 'package:PiliPlus/http/pgc.dart';
import 'package:PiliPlus/http/search.dart';
import 'package:PiliPlus/http/video.dart';
import 'package:PiliPlus/models/common/pgc_episode_type.dart';
import 'package:PiliPlus/models/common/video/source_type.dart';
import 'package:PiliPlus/models/common/video/video_type.dart';
import 'package:PiliPlus/models_new/pgc/pgc_info_model/episode.dart';
import 'package:PiliPlus/models_new/pgc/pgc_info_model/result.dart';
import 'package:PiliPlus/models_new/video/video_detail/episode.dart'
    hide EpisodeItem;
import 'package:PiliPlus/models_new/video/video_detail/stat_detail.dart';
import 'package:PiliPlus/pages/common/common_intro_controller.dart';
import 'package:PiliPlus/pages/dynamics_repost/view.dart';
import 'package:PiliPlus/pages/video/reply/controller.dart';
import 'package:PiliPlus/plugin/pl_player/models/play_repeat.dart';
import 'package:PiliPlus/services/service_locator.dart';
import 'package:PiliPlus/utils/app_theme_icons.dart';
import 'package:PiliPlus/utils/bili_utils.dart';
import 'package:PiliPlus/utils/design_style.dart';
import 'package:PiliPlus/utils/feed_back.dart';
import 'package:PiliPlus/utils/global_data.dart';
import 'package:PiliPlus/utils/id_utils.dart';
import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

typedef OnChangePgcEpisode = Function(
  BaseEpisodeItem episode, {
  PgcEpisodeType? episodeType,
});

class PgcIntroController extends CommonIntroController {
  late int seasonId;
  late int epId;

  late final String pgcType = pgcItem.type == 1 || pgcItem.type == 4
      ? '追番'
      : '追剧';

  late final bool isPgc;
  late PgcInfoModel pgcItem;
  late PgcEpisodeType episodeType;

  @override
  bool get hasEpisodes => episodes.length > 1;

  ScrollController? seasonController;

  @override
  (Object, int) get getFavRidType => (epId, 24);

  @override
  StatDetail? getStat() => pgcItem.stat;

  late final RxBool isFollowed = false.obs;
  late final RxInt followStatus = (-1).obs;
  late final RxBool isFav = (pgcItem.userStatus?.favored == 1).obs;

  late int seasonIndex = 0;
  late int episodeIndex = 0;
  late int sectionIndex = 0;
  late int pvIndex = 0;

  late final _replyCtr = Get.find<VideoReplyController>(tag: heroTag);

  @override
  void onInit() {
    final rawArgs = RouteScope.argumentsOf();
    final Map args = rawArgs is Map ? rawArgs : const {};
    seasonId = args['seasonId'];
    epId = args['epId'];
    isPgc = args['videoType'] == VideoType.pgc;
    pgcItem = args['pgcItem'];
    if (args['sectionIndex'] case final int value) {
      episodeType = .section;
      sectionIndex = value;
    } else {
      episodeType = .episode;
    }

    super.onInit();

    seasonIndex = pgcItem.seasons?.indexWhere((e) => e.seasonId == seasonId) ?? 0;
    _updateEpisodeIndex(cid.value);

    _onGetPgcInfo();
  }

  void _onGetPgcInfo() {
    if (isPgc) {
      if (isLogin) {
        queryIsFollowed();
        queryPgcLikeCoinFav();
      }
      queryVideoTags();
    }
  }

  // 获取点赞/投币/收藏状态
  Future<void> queryPgcLikeCoinFav() async {
    final result = await VideoHttp.pgcLikeCoinFav(epId: epId);
    if (result case Success(:final response)) {
      final hasLike = response.like == 1;
      final hasFav = response.favorite == 1;
      late final stat = pgcItem.stat;
      if (hasLike) {
        stat?.like = math.max(1, stat.like);
      }
      if (hasFav) {
        stat?.favorite = math.max(1, stat.favorite);
      }
      this.hasLike.value = hasLike;
      coinNum.value = response.coinNumber!;
      this.hasFav.value = hasFav;
    } else {
      result.toast();
    }
  }

  // （取消）点赞
  @override
  Future<void> actionLikeVideo() async {
    if (!isLogin) {
      SmartDialog.showToast('账号未登录');
      return;
    }
    final newVal = !hasLike.value;
    final result = await VideoHttp.likeVideo(bvid: bvid, type: newVal);
    if (result case Success(:final response)) {
      SmartDialog.showToast(newVal ? response : '取消赞');
      pgcItem.stat?.like += newVal ? 1 : -1;
      hasLike.value = newVal;
    } else {
      result.toast();
    }
  }

  @override
  int get copyright => 1;

  // 分享视频
  @override
  @override
  void actionShareVideo(BuildContext context) {
    final item = findEpisode(cid.value);
    final timeSuffix = videoDetailCtr.playedTimePos(false);
    final baseUrl = '${HttpString.baseUrl}/bangumi/play/ep$epId';
    final shareTitle =
        item.shareCopy ?? '${pgcItem.title} ${item.showTitle ?? item.longTitle ?? ''}';

    BiliShareSheet.show(
      context,
      payload: BiliSharePayload(
        type: BiliShareType.pgc,
        title: shareTitle.trim(),
        subtitle: BiliUtils.pgcType2Label(pgcItem.type) ?? '番剧影视',
        coverUrl: item.cover ?? pgcItem.cover ?? '',
        url: baseUrl,
        timestampSuffix: timeSuffix.isNotEmpty ? timeSuffix : null,
        badgeLabel: BiliUtils.pgcType2Label(pgcItem.type),
        oid: epId.toString(),
        shareOrigin: 'new_ogv',
        pmContent: isLogin
            ? <String, dynamic>{
                'id': epId.toString(),
                'title': shareTitle,
                'url': item.shareUrl ?? baseUrl,
                'headline': shareTitle,
                'source': 16,
                'thumb': item.cover ?? pgcItem.cover ?? '',
                'source_desc': BiliUtils.pgcType2Label(pgcItem.type),
              }
            : null,
        onRepostDynamic: isLogin
            ? () {
                showDesignBottomSheet(
                  context: context,
                  isScrollControlled: true,
                  useSafeArea: true,
                  wrapInDesignSheet: false,
                  builder: (_) => RepostPanel(
                    rid: epId,
                    dynType: switch (pgcItem.type) {
                      1 => 4097,
                      2 => 4098,
                      3 => 4101,
                      4 => 4100,
                      5 || 7 => 4099,
                      _ => -1,
                    },
                    pic: pgcItem.cover,
                    title: '${pgcItem.title}\n${item.showTitle}',
                    uname: '',
                    replyInfo: (
                      oid: videoDetailCtr.aid,
                      replyType: videoDetailCtr.videoType.replyType,
                    ),
                  ),
                );
              }
            : null,
        extraTile: ListTile(
          dense: true,
          contentPadding: const EdgeInsets.symmetric(horizontal: 6),
          leading: const DesignThemeIcon(
            role: AppIconRole.together,
            icon: Icons.groups_rounded,
          ),
          title: const Text('发起好友「一起看」放映室'),
          subtitle: const Text('创建同步观影房并分享房间链接'),
          trailing: const Icon(Icons.chevron_right_rounded),
          onTap: () async {
            Navigator.of(context).pop();
            final res = await MallHttp.createTogetherRoom(
              seasonId: seasonId,
              episodeId: epId,
            );
            if (res case Success(:final response)) {
              SmartDialog.showToast('已创建一起看房间 #$response');
              Get.toNamed('/mall?tab=4');
            } else {
              res.toast();
            }
          },
        ),
      ),
    );
  }

  void _updateEpisodeIndex(int cid) {
    final index = math.max(0, episodes.indexWhere((e) => e.cid == cid));
    if (episodeType == .episode) {
      episodeIndex = index;
      pvIndex = -1;
    } else {
      episodeIndex = -1;
      pvIndex = index;
    }
  }

  // 修改分P或番剧分集
  @override
  Future<bool> onChangeEpisode(
    BaseEpisodeItem episode, {
    PgcEpisodeType? episodeType,
  }) async {
    try {
      if (episodeType != null) {
        this.episodeType = episodeType;
      }
      final int epId = episode.epId ?? episode.id!;
      final String bvid = episode.bvid ?? this.bvid;
      final int aid = episode.aid ?? IdUtils.bv2av(bvid);
      final int? cid =
          episode.cid ?? await SearchHttp.ab2c(aid: aid, bvid: bvid);
      if (cid == null) {
        return false;
      }
      final String? cover = episode.cover;

      // 重新获取视频资源
      this.epId = epId;

      _updateEpisodeIndex(cid);

      videoDetailCtr
        ..plPlayerController.pause()
        ..makeHeartBeat()
        ..onReset(resetCover: bvid != videoDetailCtr.bvid)
        ..epId = epId
        ..bvid = bvid
        ..aid = aid
        ..cid.value = cid;
      if (cover != null && cover.isNotEmpty) {
        videoDetailCtr.setCoverForVideo(cover, bvid: bvid);
      } else if (pgcItem.cover != null && pgcItem.cover!.isNotEmpty) {
        videoDetailCtr.setCoverForVideo(pgcItem.cover, bvid: bvid);
      } else {
        videoDetailCtr.clearCoverForVideo(bvid);
      }
      videoDetailCtr.queryVideoUrl();

      // 重新请求评论
      if (videoDetailCtr.showReply) {
        try {
          if (_replyCtr.loadingState.value is! Loading) {
            _replyCtr.onReload();
          }
        } catch (_) {}
      }

      if (isPgc && isLogin) {
        queryPgcLikeCoinFav();
      }

      hasLater.value = videoDetailCtr.sourceType == SourceType.watchLater;
      queryOnlineTotal();
      queryVideoIntro(episode as EpisodeItem);
      return true;
    } catch (e) {
      if (kDebugMode) rethrow;
      return false;
    }
  }

  // 追番
  Future<void> pgcAdd() async {
    final result = await VideoHttp.pgcAdd(seasonId: pgcItem.seasonId);
    if (result case Success(:final response)) {
      isFollowed.value = true;
      followStatus.value = 2;
      SmartDialog.showToast(response);
    } else {
      result.toast();
    }
  }

  // 取消追番
  Future<void> pgcDel() async {
    final result = await VideoHttp.pgcDel(seasonId: pgcItem.seasonId);
    if (result case Success(:final response)) {
      isFollowed.value = false;
      SmartDialog.showToast(response);
    } else {
      result.toast();
    }
  }

  Future<void> pgcUpdate(int status) async {
    final result = await VideoHttp.pgcUpdate(
      seasonId: pgcItem.seasonId.toString(),
      status: status,
    );
    if (result case Success(:final response)) {
      followStatus.value = status;
      SmartDialog.showToast(response);
    } else {
      result.toast();
    }
  }

  @override
  bool prevPlay() {
    final episodes = this.episodes;
    int currentIndex = episodes.indexWhere(
      (e) => e.cid == videoDetailCtr.cid.value,
    );
    int prevIndex = currentIndex - 1;
    PlayRepeat playRepeat = videoDetailCtr.plPlayerController.playRepeat;
    if (prevIndex < 0) {
      if (playRepeat == PlayRepeat.listCycle) {
        prevIndex = episodes.length - 1;
      } else {
        return false;
      }
    }
    onChangeEpisode(episodes[prevIndex]);
    return true;
  }

  /// 列表循环或者顺序播放时，自动播放下一个；自动连播时，播放相关视频
  @override
  bool nextPlay() {
    try {
      final episodes = this.episodes;

      PlayRepeat playRepeat = videoDetailCtr.plPlayerController.playRepeat;

      int currentIndex = episodes.indexWhere(
        (e) => e.cid == videoDetailCtr.cid.value,
      );
      int nextIndex = currentIndex + 1;
      // 列表循环
      if (nextIndex >= episodes.length) {
        if (playRepeat == PlayRepeat.listCycle) {
          nextIndex = 0;
        } else {
          return false;
        }
      }
      onChangeEpisode(episodes[nextIndex]);
      return true;
    } catch (_) {
      return false;
    }
  }

  // 一键三连
  @override
  Future<void> actionTriple() async {
    feedBack();
    if (!isLogin) {
      SmartDialog.showToast('账号未登录');
      return;
    }
    if (hasLike.value && hasCoin && hasFav.value) {
      // 已点赞、投币、收藏
      SmartDialog.showToast('已三连');
      return;
    }
    final result = await VideoHttp.pgcTriple(epId: epId, seasonId: seasonId);
    if (result case Success(:final response)) {
      late final stat = pgcItem.stat;
      if (response.like == 1 && !hasLike.value) {
        stat?.like++;
        hasLike.value = true;
      }
      if (response.coin == 1 && !hasCoin) {
        stat?.coin += 2;
        coinNum.value = 2;
        GlobalData().afterCoin(2);
      }
      if (response.favorite == 1 && !hasFav.value) {
        stat?.favorite++;
        hasFav.value = true;
      }
      if (!hasCoin) {
        SmartDialog.showToast('投币失败');
      } else {
        SmartDialog.showToast('三连成功');
      }
    } else {
      result.toast();
    }
  }

  Future<void> queryIsFollowed() async {
    // try {
    //   final result = await Request().get(
    //     'https://www.bilibili.com/bangumi/play/ss$seasonId',
    //   );
    //   dom.Document document = html_parser.parse(result.data);
    //   dom.Element? scriptElement =
    //       document.querySelector('script#__NEXT_DATA__');
    //   if (scriptElement != null) {
    //     dynamic scriptContent = jsonDecode(scriptElement.text);
    //     isFollowed.value =
    //         scriptContent['props']['pageProps']['followState']['isFollowed'];
    //     followStatus.value =
    //         scriptContent['props']['pageProps']['followState']['followStatus'];
    //   }
    // } catch (_) {}

    // ViewGrpc.view(bvid: bvid).then((res) {
    //   if (res.isSuccess) {
    //     ViewPgcAny view = ViewPgcAny.fromBuffer(res.data.supplement.value);
    //     final userStatus = view.ogvData.userStatus;
    //     isFollowed.value = userStatus.follow == 1;
    //     followStatus.value = userStatus.followStatus;
    //   }
    // });

    final res = await PgcHttp.seasonStatus(seasonId);
    if (res case Success(:final response)) {
      isFollowed.value = response['follow'] == 1;
      followStatus.value = response['follow_status'];
    }
  }

  List<EpisodeItem> get episodes {
    if (episodeType == .section) {
      return pgcItem.sections![sectionIndex].episodes!;
    }
    return pgcItem.episodes!;
  }

  EpisodeItem findEpisode(int cid) {
    return episodes.firstWhere((e) => e.cid == cid);
  }

  @override
  void queryVideoIntro([EpisodeItem? episode]) {
    episode ??= findEpisode(cid.value);
    videoDetail
      ..value.title = episode.showTitle
      ..refresh();
    videoPlayerServiceHandler?.onVideoDetailChange(
      episode,
      cid.value,
      heroTag,
      artist: pgcItem.title,
    );
  }

  Future<void> onFavPugv(bool isFav) async {
    final res = isFav
        ? await FavHttp.delFavPugv(seasonId)
        : await FavHttp.addFavPugv(seasonId);
    if (res.isSuccess) {
      this.isFav.toggle();
      SmartDialog.showToast('${isFav ? '取消' : ''}收藏成功');
    } else {
      res.toast();
    }
  }

  bool _changingSeason = false;
  bool get changingSeason => _changingSeason;

  Future<bool> changeSeason(int seasonId, int seasonIndex) async {
    if (_changingSeason) return false;
    _changingSeason = true;
    SmartDialog.showLoading();
    try {
      final res = await SearchHttp.pgcInfo(seasonId: seasonId, epId: epId);
      if (res case Success(:final response)) {
        final (EpisodeItem? episode, int? sectionIndex) = response
            .findEpisode();
        if (episode != null) {
          pgcItem = response;
          this.seasonId = seasonId;
          this.seasonIndex = seasonIndex;
          this.sectionIndex = sectionIndex ?? 0;
          onChangeEpisode(
            episode,
            episodeType: sectionIndex != null ? .section : .episode,
          );
          _onGetPgcInfo();
          return true;
        } else {
          SmartDialog.showToast('剧集为空');
        }
      } else {
        res.toast();
      }
    } catch (_) {
    } finally {
      SmartDialog.dismiss();
      _changingSeason = false;
    }
    return false;
  }

  @override
  void onClose() {
    seasonController?.dispose();
    seasonController = null;
    super.onClose();
  }
}
