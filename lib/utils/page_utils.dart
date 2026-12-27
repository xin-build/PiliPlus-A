import 'dart:math';

import 'package:PiliPlus/common/widgets/fractionally_sized_box.dart';
import 'package:PiliPlus/common/widgets/image_viewer/gallery_viewer.dart';
import 'package:PiliPlus/common/widgets/image_viewer/hero_dialog_route.dart';
import 'package:PiliPlus/grpc/im.dart';
import 'package:PiliPlus/http/dynamics.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/http/search.dart';
import 'package:PiliPlus/http/video.dart';
import 'package:PiliPlus/models/common/image_preview_type.dart';
import 'package:PiliPlus/models/common/video/video_type.dart';
import 'package:PiliPlus/models/dynamics/result.dart';
import 'package:PiliPlus/models/model_video.dart';
import 'package:PiliPlus/models_new/pgc/pgc_info_model/episode.dart';
import 'package:PiliPlus/models_new/video/video_detail/dimension.dart';
import 'package:PiliPlus/pages/article/view.dart';
import 'package:PiliPlus/pages/common/common_intro_controller.dart';
import 'package:PiliPlus/pages/common/publish/publish_route.dart';
import 'package:PiliPlus/pages/contact/view.dart';
import 'package:PiliPlus/pages/fav_panel/view.dart';
import 'package:PiliPlus/pages/share/view.dart';
import 'package:PiliPlus/router/app_page.dart';
import 'package:PiliPlus/services/multitask_window_manager.dart';
import 'package:PiliPlus/utils/desktop_video_launch.dart';
import 'package:PiliPlus/utils/android/android_helper.dart';
import 'package:PiliPlus/utils/app_scheme.dart';
import 'package:PiliPlus/utils/extension/get_ext.dart';
import 'package:PiliPlus/utils/extension/string_ext.dart';
import 'package:PiliPlus/utils/feed_back.dart';
import 'package:PiliPlus/utils/global_data.dart';
import 'package:PiliPlus/utils/id_utils.dart';
import 'package:PiliPlus/utils/motion_utils.dart';
import 'package:PiliPlus/utils/platform_utils.dart';
import 'package:PiliPlus/utils/reply_scheme_helper.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:PiliPlus/utils/url_utils.dart';
import 'package:PiliPlus/utils/utils.dart';
import 'package:PiliPlus/utils/video_utils.dart';
import 'package:collection/collection.dart';
import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

abstract final class PageUtils {
  static RelativeRect menuPosition(Offset offset) {
    return .fromLTRB(offset.dx, offset.dy, offset.dx, 0);
  }

  static Future<void> imageView({
    int initialPage = 0,
    required List<SourceModel> imgList,
    int? quality,
    ValueChanged<int>? onPageChanged,
    String tag = '',
  }) {
    return Get.key.currentState!.push<void>(
      HeroDialogRoute(
        pageBuilder: (context, animation, secondaryAnimation) => GalleryViewer(
          sources: imgList,
          initIndex: initialPage,
          quality: quality ?? GlobalData().imgQuality,
          onPageChanged: onPageChanged,
          tag: tag,
        ),
      ),
    );
  }

  static Future<void> pmShare(
    BuildContext context, {
    required Map content,
  }) async {
    // if (kDebugMode) debugPrint(content.toString());

    List<UserModel> userList = <UserModel>[];

    final res = await ImGrpc.shareList(size: 5);
    if (res case Success(:final response)) {
      if (response.sessionList.isNotEmpty) {
        userList.addAll(
          response.sessionList.map<UserModel>(
            (item) => UserModel(
              mid: item.talkerId.toInt(),
              name: item.talkerUname,
              avatar: item.talkerIcon,
            ),
          ),
        );
      }
    }

    if (userList.isEmpty && context.mounted) {
      final UserModel? userModel = await Navigator.of(context).push(
        AppGetPageRoute(page: () => const ContactPage()),
      );
      if (userModel != null) {
        userList.add(userModel);
      }
    }

    if (context.mounted) {
      showModalBottomSheet(
        context: context,
        builder: (context) => SharePanel(
          content: content,
          userList: userList,
        ),
        useSafeArea: true,
        enableDrag: false,
        isScrollControlled: true,
      );
    }
  }

  static Future<void> pushDynFromId({
    String? id,
    Object? rid,
    bool off = false,
    Object? type,
    int? rootRpId,
    int? secondRpId,
  }) async {
    assert(id != null || rid != null);
    SmartDialog.showLoading();
    final res = await DynamicsHttp.dynamicDetail(
      id: id,
      rid: rid,
      type: rid != null ? 2 : null,
    );
    SmartDialog.dismiss();
    if (res case Success(:final response)) {
      if (response.basic?.commentType == 12) {
        ArticlePage.toArticlePage(
          id: id!,
          type: .opus,
          rootRpId: rootRpId,
          secondRpId: secondRpId,
          off: off,
        );
      } else {
        toDupNamed(
          '/dynamicDetail',
          arguments: {
            'item': response,
            rootRpIdKey: ?rootRpId,
            secondRpIdKey: ?secondRpId,
          },
          off: off,
        );
      }
    } else {
      SmartDialog.showToast('${type != null ? 'type: $type ' : ''}$res');
    }
  }

  static void showFavBottomSheet({
    required BuildContext context,
    required FavMixin ctr,
  }) {
    showModalBottomSheet(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      constraints: BoxConstraints(
        maxWidth: min(640, MediaQuery.shortestSideOf(context)),
      ),
      builder: (BuildContext context) {
        final maxChildSize =
            PlatformUtils.isMobile && !MediaQuery.isPortraitOf(context)
            ? 1.0
            : 0.7;
        return DraggableScrollableSheet(
          minChildSize: 0,
          maxChildSize: 1,
          snap: true,
          expand: false,
          snapSizes: [maxChildSize],
          initialChildSize: maxChildSize,
          builder: (BuildContext context, ScrollController scrollController) {
            return FavPanel(
              ctr: ctr,
              scrollController: scrollController,
            );
          },
        );
      },
    );
  }

  static void reportVideo(int aid) {
    Get.toNamed(
      '/webview',
      parameters: {'url': 'https://www.bilibili.com/appeal/?avid=$aid'},
    );
  }

  static bool _fitsInAndroidRequirements(int width, int height) {
    if (width <= 0 || height <= 0) return false;
    final aspectRatio = width / height;
    const min = 1 / 2.39;
    const max = 2.39;
    return aspectRatio.isFinite && (min <= aspectRatio) && (aspectRatio <= max);
  }

  static void enterPip({
    int? width,
    int? height,
    bool autoEnter = false,
    required bool isLive,
    required bool isPlaying,
  }) {
    int safeW = (width != null && width > 0) ? width : 16;
    int safeH = (height != null && height > 0) ? height : 9;
    if (!_fitsInAndroidRequirements(safeW, safeH)) {
      if (safeH > safeW) {
        safeW = 9;
        safeH = 16;
      } else {
        safeW = 16;
        safeH = 9;
      }
    }
    PiliAndroidHelper.enterPip(
      safeW,
      safeH,
      autoEnter: autoEnter,
      isLive: isLive,
      isPlaying: isPlaying,
    );
  }

  static Future<void> pushDynDetail(
    DynamicItemModel item, {
    bool isPush = false,
    bool viewComment = false,
  }) async {
    feedBack();

    void push() {
      if (item.basic?.commentType == 12) {
        ArticlePage.toArticlePage(
          id: item.idStr,
          type: .opus,
          viewComment: viewComment,
        );
      } else {
        if (item.linkFolded) {
          pushDynFromId(id: item.idStr);
          return;
        }
        toDupNamed(
          '/dynamicDetail',
          arguments: {
            'item': item,
            if (viewComment) 'viewComment': true,
          },
        );
      }
    }

    /// 点击评论action 直接查看评论
    if (isPush) {
      push();
      return;
    }

    // if (kDebugMode) debugPrint('pushDynDetail: ${item.type}');

    switch (item.type) {
      case 'DYNAMIC_TYPE_AV':
        final archive = item.modules.moduleDynamic!.major!.archive!;
        // pgc
        if (archive.type == 2) {
          // jumpUrl
          if (archive.jumpUrl case final jumpUrl?) {
            if (viewPgcFromUri(jumpUrl)) {
              return;
            }
          }
          // redirectUrl from intro
          final res = await VideoHttp.videoIntro(bvid: archive.bvid!);
          if (res.dataOrNull?.redirectUrl case final redirectUrl?) {
            if (viewPgcFromUri(redirectUrl)) {
              return;
            }
          }
          // redirectUrl from jumpUrl
          if (await UrlUtils.parseRedirectUrl(archive.jumpUrl.http2https)
              case final redirectUrl?) {
            if (viewPgcFromUri(redirectUrl)) {
              return;
            }
          }
        }

        try {
          String bvid = archive.bvid!;
          String cover = archive.cover!;
          final res = await SearchHttp.ab2cWithDimension(bvid: bvid);
          final cid = res?.cid;
          if (cid != null) {
            toVideoPage(
              bvid: bvid,
              cid: cid,
              cover: cover,
              dimension: res!.dimension,
              title: archive.title,
            );
          }
        } catch (err) {
          SmartDialog.showToast(err.toString());
        }
        break;

      /// 专栏文章查看
      case 'DYNAMIC_TYPE_ARTICLE':
        ArticlePage.toArticlePage(
          id: item.idStr,
          type: .opus,
          viewComment: viewComment,
        );
        break;

      case 'DYNAMIC_TYPE_PGC':
        // if (kDebugMode) debugPrint('番剧');
        SmartDialog.showToast('暂未支持的类型，请联系开发者');
        break;

      case 'DYNAMIC_TYPE_LIVE':
        final liveRcmd = item.modules.moduleDynamic!.major!.live!;
        toLiveRoom(liveRcmd.id);
        break;

      case 'DYNAMIC_TYPE_LIVE_RCMD':
        final liveRcmd = item.modules.moduleDynamic!.major!.liveRcmd!;
        toLiveRoom(liveRcmd.roomId);
        break;

      case 'DYNAMIC_TYPE_SUBSCRIPTION_NEW':
        final live = item
            .modules
            .moduleDynamic!
            .major!
            .subscriptionNew!
            .liveRcmd!
            .content!
            .livePlayInfo!;
        toLiveRoom(live.roomId);
        break;

      /// 合集查看
      case 'DYNAMIC_TYPE_UGC_SEASON':
        final ugcSeason = item.modules.moduleDynamic!.major!.ugcSeason!;
        int aid = ugcSeason.aid!;
        String bvid = IdUtils.av2bv(aid);
        String cover = ugcSeason.cover!;
        final res = await SearchHttp.ab2cWithDimension(bvid: bvid);
        final cid = res?.cid;
        if (cid != null) {
          toVideoPage(
            aid: aid,
            bvid: bvid,
            cid: cid,
            cover: cover,
            dimension: res!.dimension,
            title: ugcSeason.title,
          );
        }
        break;

      /// 番剧查看
      case 'DYNAMIC_TYPE_PGC_UNION':
        // if (kDebugMode) debugPrint('DYNAMIC_TYPE_PGC_UNION 番剧');
        final pgc = item.modules.moduleDynamic!.major!.pgc!;
        if (pgc.epid != null) {
          viewPgc(epId: pgc.epid);
        }
        break;

      case 'DYNAMIC_TYPE_MEDIALIST':
        if (item.modules.moduleDynamic?.major?.medialist
            case final medialist?) {
          final String? url = medialist.jumpUrl;
          if (url != null) {
            if (url.contains('medialist/detail/ml')) {
              Get.toNamed(
                '/favDetail',
                parameters: {
                  'heroTag': '${medialist.cover}',
                  'mediaId': '${medialist.id}',
                },
              );
            } else {
              handleWebview(url.http2https);
            }
          }
        }
        break;

      case 'DYNAMIC_TYPE_COURSES_SEASON':
        PageUtils.viewPugv(
          seasonId: item.modules.moduleDynamic!.major!.courses!.id,
        );
        break;

      // 纯文字动态查看
      // case 'DYNAMIC_TYPE_WORD':
      // # 装扮/剧集点评/普通分享
      // case 'DYNAMIC_TYPE_COMMON_SQUARE':
      // 转发的动态
      // case 'DYNAMIC_TYPE_FORWARD':
      // 图文动态查看
      // case 'DYNAMIC_TYPE_DRAW':
      default:
        push();
        break;
    }
  }

  static void inAppWebview(
    String url, {
    bool off = false,
  }) {
    if (Pref.openInBrowser) {
      launchURL(url);
    } else {
      Get.offOrToNamed(
        '/webview',
        parameters: {'url': url},
        arguments: const {'inApp': true},
        off: off,
      );
    }
  }

  static Future<void> launchURL(
    String url, {
    LaunchMode mode = LaunchMode.externalApplication,
  }) async {
    try {
      final uri = Uri.parse(url);
      if (!await launchUrl(uri, mode: mode)) {
        SmartDialog.showToast('Could not launch $url');
      }
    } catch (e) {
      SmartDialog.showToast(e.toString());
    }
  }

  static Future<void> handleWebview(
    String url, {
    bool inApp = false,
    Map? parameters,
  }) async {
    if (!inApp && Pref.openInBrowser) {
      if (!await PiliScheme.routePushFromUrl(url, selfHandle: true)) {
        launchURL(url);
      }
    } else {
      PiliScheme.routePushFromUrl(url, parameters: parameters);
    }
  }

  static Future<void>? showVideoBottomSheet(
    BuildContext context, {
    required Widget child,
    ValueGetter<EdgeInsets>? padding,
    double maxWidth = 500,
  }) {
    if (!context.mounted) {
      return null;
    }
    return Get.key.currentState!.push(
      PublishRoute(
        pageBuilder: (context, animation, secondaryAnimation) {
          final isPortrait = MediaQuery.isPortraitOf(context);
          return SafeArea(
            child: CustomFractionallySizedBox(
              maxWidth: maxWidth,
              widthFactor: isPortrait ? 1.0 : 0.5,
              heightFactor: isPortrait ? 0.7 : 1.0,
              alignment: isPortrait ? .bottomCenter : .centerRight,
              child: Padding(
                padding: isPortrait ? padding?.call() ?? .zero : .zero,
                child: child,
              ),
            ),
          );
        },
        transitionDuration:
            AppMotion.sheetAnimStyle.duration ??
            const Duration(milliseconds: 210),
        transitionBuilder: (context, animation, secondaryAnimation, child) {
          if (!AppMotion.enabled || AppMotion.scale <= 0.01) {
            return child;
          }
          if (AppMotion.isReduced) {
            return FadeTransition(opacity: animation, child: child);
          }
          final begin = MediaQuery.isPortraitOf(context)
              ? const Offset(0.0, 0.22)
              : const Offset(0.18, 0.0);
          return SlideTransition(
            position:
                CurvedAnimation(
                  parent: animation,
                  curve: AppMotion.decelerateCurve,
                  reverseCurve: AppMotion.accelerateCurve,
                ).drive(
                  Tween<Offset>(
                    begin: begin,
                    end: Offset.zero,
                  ),
                ),
            child: FadeTransition(
              opacity: CurvedAnimation(
                parent: animation,
                curve: const Interval(0.0, 0.6, curve: Curves.easeOut),
              ),
              child: child,
            ),
          );
        },
        settings: RouteSettings(arguments: Get.arguments),
      ),
    );
  }

  static void toLiveRoom(
    int? roomId, {
    bool off = false,
  }) {
    if (roomId == null) {
      return;
    }
    MultitaskWindowManager.maybeInstance?.prepareForMediaNavigation();
    Get.offOrToNamed(
      '/liveRoom',
      arguments: roomId,
      off: off,
      preventDuplicates: off,
    );
  }

  static Future<void>? toVideoPage({
    VideoType videoType = VideoType.ugc,
    int? aid,
    String? bvid,
    required int cid,
    int? seasonId,
    int? epId,
    int? pgcType,
    String? cover,
    String? title,
    int? progress, // milliseconds
    Map? extraArguments,
    bool off = false,
    bool isVertical = false,
    Dimension? dimension,
    int? rootRpId,
    int? secondRpId,
  }) {
    MultitaskWindowManager.maybeInstance?.prepareForMediaNavigation();
    final arguments = {
      'aid': aid ?? IdUtils.bv2av(bvid!),
      'bvid': bvid ?? IdUtils.av2bv(aid!),
      'cid': cid,
      'seasonId': ?seasonId,
      'epId': ?epId,
      'pgcType': ?pgcType,
      'cover': ?cover,
      'title': ?title,
      'progress': ?progress,
      'videoType': videoType,
      'isVertical': dimension?.isVertical ?? isVertical,
      'heroTag': cid != 0
          ? Utils.makeHeroTag(cid)
          : Utils.makeHeroTag(bvid ?? aid ?? Utils.generateRandomString(8)),
      rootRpIdKey: ?rootRpId,
      secondRpIdKey: ?secondRpId,
      ...?extraArguments,
    };
    return PageUtils.toDupNamed('/videoV', arguments: arguments, off: off);
  }

  static final _pgcRegex = RegExp(r'(ep|ss)(\d+)');
  static bool viewPgcFromUri(
    String uri, {
    bool isPgc = true,
    int? progress, // milliseconds
    int? aid,
    bool off = false,
    bool viewLater = false,
  }) {
    RegExpMatch? match = _pgcRegex.firstMatch(uri);
    if (match != null) {
      bool isSeason = match.group(1) == 'ss';
      String id = match.group(2)!;
      if (isPgc) {
        viewPgc(
          seasonId: isSeason ? id : null,
          epId: isSeason ? null : .parse(id),
          progress: progress,
          off: off,
          viewLater: viewLater,
        );
      } else {
        viewPugv(
          seasonId: isSeason ? id : null,
          epId: isSeason ? null : .parse(id),
          aid: aid,
          progress: progress,
          off: off,
          viewLater: viewLater,
        );
      }
      return true;
    }
    return false;
  }

  static EpisodeItem findEpisode(
    List<EpisodeItem> episodes, {
    dynamic epId,
    bool isPgc = true,
  }) {
    // epId episode -> progress episode -> first episode
    EpisodeItem? episode;
    if (epId != null) {
      epId = epId.toString();
      episode = episodes.firstWhereOrNull(
        (item) => (isPgc ? item.epId : item.id).toString() == epId,
      );
    }
    return episode ?? episodes.first;
  }

  static Future<void> viewPgc({
    Object? seasonId,
    int? epId,
    int? progress, // milliseconds
    bool off = false,
    bool viewLater = false,
  }) async {
    try {
      SmartDialog.showLoading(msg: '资源获取中');
      final res = await SearchHttp.pgcInfo(seasonId: seasonId, epId: epId);
      SmartDialog.dismiss();
      if (res case Success(:final response)) {
        final (EpisodeItem? episode, int? sectionIndex) = response.findEpisode(
          epId,
        );

        if (episode != null) {
          toVideoPage(
            videoType: .pgc,
            bvid: episode.bvid!,
            cid: episode.cid!,
            seasonId: response.seasonId!,
            epId: episode.epId!,
            cover: episode.cover,
            title: episode.title,
            progress: progress,
            extraArguments: {
              'pgcItem': response,
              if (viewLater) 'viewLater': true,
              'sectionIndex': ?sectionIndex,
            },
            off: off,
          );
        } else {
          SmartDialog.showToast('剧集为空');
        }
      } else {
        res.toast();
      }
    } catch (e) {
      SmartDialog.dismiss();
      SmartDialog.showToast('$e');
      if (kDebugMode) debugPrint('$e');
    }
  }

  static Future<void> viewPugv({
    Object? seasonId,
    int? epId,
    int? aid,
    int? progress, // milliseconds
    bool off = false,
    bool viewLater = false,
  }) async {
    try {
      SmartDialog.showLoading(msg: '资源获取中');
      final res = await SearchHttp.pugvInfo(seasonId: seasonId, epId: epId);
      SmartDialog.dismiss();
      if (res case Success(:final response)) {
        final episodes = response.episodes;
        if (episodes != null && episodes.isNotEmpty) {
          EpisodeItem? episode;
          if (aid != null) {
            episode = episodes.firstWhereOrNull((e) => e.aid == aid);
          } else {
            epId ??= response.userStatus?.progress?.lastEpId;
            if (epId != null) {
              episode = episodes.firstWhereOrNull((e) => e.id == epId);
            }
          }
          episode ??= episodes.first;

          toVideoPage(
            videoType: .pugv,
            aid: episode.aid!,
            cid: episode.cid!,
            seasonId: response.seasonId!,
            epId: episode.id!,
            cover: episode.cover,
            progress: progress,
            extraArguments: {
              'pgcItem': response,
              if (viewLater) 'viewLater': true,
            },
            off: off,
          );
        } else {
          SmartDialog.showToast('资源加载失败');
        }
      } else {
        res.toast();
      }
    } catch (e) {
      SmartDialog.dismiss();
      SmartDialog.showToast(e.toString());
    }
  }

  /// Desktop context action used by video cards.  It resolves a cid before
  /// creating an isolated window, so the window owns its own route/player and
  /// does not steal the foreground page.
  static Future<void> openVideoInNewWindow(
    BuildContext context,
    BaseSimpleVideoItemModel item,
  ) => openBilibiliVideoInNewWindow(
    context,
    aid: item is BaseVideoItemModel ? item.aid : null,
    bvid: item.bvid,
    cid: item.cid,
    title: item.title,
    cover: item.cover,
    subtitle: item.owner.name == null ? '' : '@${item.owner.name}',
  );

  /// Bilibili-only isolated desktop player. It transfers resolved media URLs,
  /// not account/profile data; unsupported/failed streams fall back in-app.
  static Future<void> openBilibiliVideoInNewWindow(
    BuildContext context, {
    int? aid,
    required String? bvid,
    int? cid,
    String? title,
    String? cover,
    String subtitle = '',
  }) async {
    if (bvid == null || bvid.isEmpty) {
      SmartDialog.showToast('当前条目没有可播放的视频链接');
      return;
    }
    final resolvedAid = aid ?? IdUtils.bv2av(bvid);
    final resolvedCid =
        cid ?? await SearchHttp.ab2c(aid: resolvedAid, bvid: bvid);
    if (resolvedCid == null || resolvedCid <= 0) {
      SmartDialog.showToast('无法获取视频分P，暂时不能打开新窗口');
      return;
    }
    if (PlatformUtils.isDesktop) {
      try {
        final qn = Pref.defaultVideoQa;
        final result = await VideoHttp.videoUrl(
          avid: resolvedAid,
          bvid: bvid,
          cid: resolvedCid,
          qn: qn,
          tryLook: false,
          videoType: VideoType.ugc,
        );
        if (result case Success(:final response)) {
          final dash = response.dash;
          final videos = dash?.video
              ?.where((v) => v.playUrls.isNotEmpty)
              .toList();
          if (videos != null && videos.isNotEmpty) {
            videos.sort((a, b) => b.quality.code.compareTo(a.quality.code));
            final selected = videos.firstWhere(
              (v) => v.quality.code <= qn,
              orElse: () => videos.last,
            );
            final sound = selected.isMuxed
                ? null
                : dash?.audio?.firstWhereOrNull((a) => a.playUrls.isNotEmpty);
            final source = DesktopVideoSource(
              title ?? bvid,
              VideoUtils.getCdnUrl(selected.playUrls),
              sound == null
                  ? null
                  : VideoUtils.getCdnUrl(sound.playUrls, isAudio: true),
            );
            if (await DesktopVideoLaunch.open(source)) return;
          }
        }
      } on Exception {
        // Fall through to the in-app route on stream/launcher errors.
      }
    }
    if (!context.mounted) return;
    if (PlatformUtils.isDesktop) {
      SmartDialog.showToast('无法创建独立播放器窗口，已使用应用内小窗');
    }
    final task = MultitaskWindowManager.to.buildQuickRouteTask(
      '/videoV',
      title: title,
      subtitle: subtitle,
      arguments: {
        'aid': resolvedAid,
        'bvid': bvid,
        'cid': resolvedCid,
        'cover': ?cover,
        'title': ?title,
        'videoType': VideoType.ugc,
        'heroTag': 'desktop_window_${bvid}_$resolvedCid',
      },
    );
    await MultitaskWindowManager.to.openTaskAsMiniWindow(
      task,
      viewportSize: MediaQuery.sizeOf(context),
    );
  }

  static Future<void> showVideoContextMenu(
    BuildContext context,
    BaseSimpleVideoItemModel item, {
    VoidCallback? onSaveCover,
  }) async {
    final renderObject = context.findRenderObject();
    final box = renderObject is RenderBox ? renderObject : null;
    final origin = box?.localToGlobal(Offset.zero) ?? Offset.zero;
    final size = box?.size ?? const Size(1, 1);
    final selected = await showMenu<String>(
      context: context,
      position: PageUtils.menuPosition(
        origin + Offset(size.width * .5, size.height * .5),
      ),
      items: [
        const PopupMenuItem(
          value: 'new_window',
          child: ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.open_in_new_rounded, size: 18),
            title: Text('新窗口打开视频'),
          ),
        ),
        if (onSaveCover != null)
          const PopupMenuItem(
            value: 'cover',
            child: ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              leading: Icon(Icons.image_outlined, size: 18),
              title: Text('保存封面图'),
            ),
          ),
      ],
    );
    if (!context.mounted || selected == null) return;
    if (selected == 'new_window') {
      await openVideoInNewWindow(context, item);
    } else if (selected == 'cover') {
      onSaveCover?.call();
    }
  }

  @pragma('vm:prefer-inline')
  static Future<T?>? toDupNamed<T>(
    String page, {
    dynamic arguments,
    Map<String, String>? parameters,
    bool off = false,
  }) => Get.offOrToNamed(
    page,
    arguments: arguments,
    parameters: parameters,
    preventDuplicates: false,
    off: off,
  );
}
