import 'dart:async';
import 'dart:collection';

import 'package:PiliPlus/ai_agent/models/agent_models.dart';
import 'package:PiliPlus/ai_agent/runtime/agent_runtime.dart';
import 'package:PiliPlus/common/widgets/share/bili_share_sheet.dart';
import 'package:PiliPlus/common/widgets/multitask/mini_window_route_scope.dart';
import 'package:PiliPlus/http/constants.dart';
import 'package:PiliPlus/http/danmaku.dart';
import 'package:PiliPlus/http/fav.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/http/story.dart';
import 'package:PiliPlus/pages/dynamics/submission_feed.dart';
import 'package:PiliPlus/http/user.dart';
import 'package:PiliPlus/http/video.dart';
import 'package:PiliPlus/models/common/video/base_quality.dart';
import 'package:PiliPlus/models/common/video/video_type.dart';
import 'package:PiliPlus/models_new/fav/fav_folder/list.dart';
import 'package:PiliPlus/models_new/story/story_models.dart';
import 'package:PiliPlus/models/model_owner.dart';
import 'package:PiliPlus/models_new/video/video_detail/data.dart';
import 'package:PiliPlus/models_new/video/video_detail/page.dart';
import 'package:PiliPlus/models_new/video/video_detail/stat.dart';
import 'package:PiliPlus/pages/dynamics_repost/view.dart';
import 'package:PiliPlus/pages/story/widgets/story_reply_sheet.dart';
import 'package:PiliPlus/pages/video/pay_coins/view.dart';
import 'package:PiliPlus/pages/video/widgets/video_detailed_stats_sheet.dart';
import 'package:PiliPlus/plugin/pl_player/controller.dart';
import 'package:PiliPlus/plugin/pl_player/models/data_source.dart';
import 'package:PiliPlus/plugin/pl_player/models/data_status.dart';
import 'package:PiliPlus/plugin/pl_player/models/play_status.dart';
import 'package:PiliPlus/services/download/download_service.dart';
import 'package:PiliPlus/services/multitask_window_manager.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/feed_back.dart';
import 'package:PiliPlus/utils/global_data.dart';
import 'package:PiliPlus/utils/id_utils.dart';
import 'package:PiliPlus/utils/image_utils.dart';
import 'package:PiliPlus/utils/page_utils.dart';
import 'package:PiliPlus/utils/share_utils.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:PiliPlus/utils/video_utils.dart';
import 'package:dio/dio.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';
import 'package:synchronized/synchronized.dart';

class _ResolvedStoryMedia {
  const _ResolvedStoryMedia({
    required this.cid,
    required this.videoUrl,
    required this.audioUrl,
    required this.qualities,
    required this.qualityLabel,
    required this.duration,
    required this.width,
    required this.height,
  });

  final int cid;
  final String videoUrl;
  final String? audioUrl;
  final List<({int qn, String desc})> qualities;
  final String qualityLabel;
  final Duration duration;
  final int? width;
  final int? height;
}

/// 竖屏短视频沉浸刷流控制器（单共享播放器 + 邻近流预解析/首段预热 + 严格 Epoch 防串音 + 二级全功能复用）
class StoryController extends GetxController {
  StoryController({
    List<StoryItem>? initialItems,
    this.enablePlayer = true,
  }) : _initialItems = initialItems;

  final List<StoryItem>? _initialItems;
  final bool enablePlayer;

  SubmissionFeed? _submissions;
  final PageController pageController = PageController();

  final RxList<StoryItem> items = <StoryItem>[].obs;
  final RxInt currentIndex = 0.obs;
  final RxBool isLoading = true.obs;
  final RxnString errorMsg = RxnString();
  final RxnString playError = RxnString();
  final RxBool isPlaying = false.obs;
  final RxBool isBuffering = true.obs;
  final RxBool isPausedByUser = false.obs;
  final Rx<Duration> position = Duration.zero.obs;
  final Rx<Duration> duration = Duration.zero.obs;
  final RxDouble playbackSpeed = 1.0.obs;
  final RxBool isTempSpeedActive = false.obs;
  final RxBool isMuted = false.obs;
  final RxDouble volumeLevel = 1.0.obs;
  final RxBool showDanmaku = Pref.enableShowDanmaku.obs;
  final RxBool isCleanMode = false.obs;
  final RxBool onlyAudioMode = false.obs;
  final RxBool autoPlayNext = Pref.storyAutoPlayNext.obs;
  final RxBool isScrollingPage = false.obs;
  final RxInt videoOwnerIndex = (-1).obs;
  final RxInt videoOwnerCid = 0.obs;
  final RxBool isRightDrawerOpen = false.obs;
  final RxInt rightDrawerTab = 0.obs; // 0: 评论区, 1: 视频详情与连播队列
  final RxBool showShortcutsHelp = false.obs;
  bool useRightDrawerLayout = false;

  final RxInt activeAid = 0.obs;
  final RxInt activeCid = 0.obs;
  final RxInt selectedQn = Pref.defaultVideoQa.obs;
  final RxString activeQualityLabel = ''.obs;
  final RxList<({int qn, String desc})> availableQualities =
      <({int qn, String desc})>[].obs;
  final RxSet<int> watchLaterAids = <int>{}.obs;
  final RxSet<int> dislikedAids = <int>{}.obs;

  /// 双击比心 & 三连 & 投币动画信号（每次自增触发动效）
  final RxInt heartBurstTick = 0.obs;
  final Rxn<Offset> heartBurstOffset = Rxn<Offset>();
  final RxInt tripleBurstTick = 0.obs;
  final RxInt coinBurstTick = 0.obs;
  final RxInt lastCoinedMultiply = 1.obs;
  final RxnString edgeToast = RxnString();
  int? _targetPageDuringAnim;

  PlPlayerController? player;
  bool _listenersAttached = false;
  bool _ownsPlayerRef = false;
  double _userSelectedSpeed = 1.0;
  double _volumeBeforeMute = 1.0;

  late final PlayOwner _storyPlayOwner = (
    tag: 'story_${identityHashCode(this)}',
    type: StoryController,
  );

  int? _seedAid;
  int? _seedCid;
  String _seedBvid = '';
  int _initialSeekMs = 0;
  String _offset = '';
  bool _hasMore = true;
  bool _loadingMore = false;
  int _playEpoch = 0;
  int _activeSourceEpoch = -1;
  int _lastCompletedEpoch = -1;
  DateTime? _lastEofAt;
  int _rapidEofCount = 0;

  /// 确保底层 mpv open/setDataSource 始终串行不互抢；网络预解析完全并行不堵塞
  final Lock _playerSwapLock = Lock();

  /// 邻近条目播放流缓存（LRU 上限 16），实现 APK `PlayableCache` 同款秒切体验
  final LinkedHashMap<String, Future<_ResolvedStoryMedia?>> _mediaCache =
      LinkedHashMap();
  final Set<String> _warmedRangeUrls = <String>{};
  final CancelToken _prefetchCancel = CancelToken();
  late final Dio _prefetchDio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 6),
      receiveTimeout: const Duration(seconds: 6),
    ),
  );

  bool cameFromVideoDetail = false;

  StoryItem? get currentItem => items.isEmpty
      ? null
      : items[currentIndex.value.clamp(0, items.length - 1)];

  @override
  void onInit() {
    super.onInit();
    // Mini-window routes have their own navigator scope; using Get.arguments here
    // can accidentally reuse the foreground story item after a rotation.
    final args = RouteScope.argumentsOf();
    if (args is Map) {
      final rawAid = args['aid'];
      _seedAid = rawAid is int ? rawAid : int.tryParse('$rawAid');
      cameFromVideoDetail =
          args['cameFromVideoDetail'] == true ||
          (args['cameFromVideoDetail'] == null && (_seedAid ?? 0) > 0);
      final rawCid = args['cid'];
      _seedCid = rawCid is int ? rawCid : int.tryParse('$rawCid');
      _seedBvid = args['bvid']?.toString() ?? '';
      final rawProg = args['progress'];
      _initialSeekMs = rawProg is int
          ? rawProg
          : (int.tryParse('$rawProg') ?? 0);
    }
    if (enablePlayer) {
      _initPlayer();
    }
    if (args is SubmissionFeed) {
      _submissions = args;
      loadInitial();
      return;
    }
    if (_initialItems != null) {
      items.assignAll(_initialItems);
      _hasMore = false;
      isLoading.value = false;
      if (items.isNotEmpty) {
        final first = items.first;
        activeAid.value = first.aid;
        activeCid.value = first.cid;
        duration.value = Duration(
          seconds: first.duration > 0 ? first.duration : 0,
        );
        isBuffering.value = false;
      }
      return;
    }
    if (args case {'resumeStoryItem': final StoryItem item}) {
      items.assignAll([item]);
      isLoading.value = false;
      _schedulePlayAt(0, seekTo: Duration(milliseconds: _initialSeekMs));
      _initialSeekMs = 0;
      unawaited(_loadMoreIfNeeded(0));
      return;
    }
    loadInitial();
  }

  void _initPlayer() {
    if (!enablePlayer) return;
    if (!_ownsPlayerRef) {
      player = PlPlayerController.getInstance();
      _ownsPlayerRef = true;
    } else {
      player ??= PlPlayerController.instance;
    }
    if (player != null) {
      _registerStoryPlayCallback();
      if (!_listenersAttached) {
        player!
          ..addStatusLister(_onPlayerStatus)
          ..addPositionListener(_onPositionChanged);
        isMuted.value = player!.volume.value <= 0.001;
        volumeLevel.value = player!.volume.value;
        showDanmaku.value = player!.enableShowDanmaku.value;
        _listenersAttached = true;
      }
    }
  }

  void _registerStoryPlayCallback() {
    if (!enablePlayer || isClosed) return;
    PlPlayerController.setPlayCallBack(
      () {
        if (isClosed || isPausedByUser.value) return null;
        return player?.play(hideControls: false);
      },
      playOwner: _storyPlayOwner,
    );
  }

  void _onPlayerStatus(PlayerStatus status) {
    if (isClosed) return;
    // 在上一个视频正在切流卸载期（_activeSourceEpoch != _playEpoch），忽略旧视频的 paused 杂讯，防止把新视频状态卡死在暂停态
    if (status == PlayerStatus.paused && _activeSourceEpoch != _playEpoch) {
      return;
    }
    isPlaying.value = status.isPlaying;
    if (status.isPlaying) {
      isBuffering.value = false;
      playError.value = null;
    }
    if (status.isCompleted && _activeSourceEpoch == _playEpoch) {
      if (_lastCompletedEpoch == _playEpoch) return;
      _lastCompletedEpoch = _playEpoch;
      if (autoPlayNext.value && currentIndex.value + 1 < items.length) {
        Future<void>.microtask(() {
          if (!isClosed) nextPage();
        });
      } else {
        final now = DateTime.now();
        if (_lastEofAt != null &&
            now.difference(_lastEofAt!).inMilliseconds <= 1500) {
          _rapidEofCount++;
        } else {
          _rapidEofCount = 1;
        }
        _lastEofAt = now;
        // 防止 0 时长/异常短流重复触发 EOF 形成无限微任务与 NativePlayer.lock 风暴
        if (duration.value <= Duration.zero || _rapidEofCount >= 3) {
          isPlaying.value = false;
          isBuffering.value = false;
          playError.value = '视频流异常结束，已停止自动重播';
          return;
        }
        Future<void>.microtask(() async {
          if (isClosed || isPausedByUser.value) return;
          try {
            await player?.play(repeat: true, hideControls: false);
          } catch (_) {}
        });
      }
    }
  }

  void _onPositionChanged(Duration pos) {
    if (isClosed || _activeSourceEpoch != _playEpoch) return;
    position.value = pos;
    if (pos.inMilliseconds >= 500 && _lastCompletedEpoch == _playEpoch) {
      _lastCompletedEpoch = -1;
      _rapidEofCount = 0;
    }
    if (player != null &&
        player!.duration.value > 0 &&
        duration.value <= Duration.zero) {
      duration.value = Duration(seconds: player!.duration.value);
    }
  }

  Future<void> loadInitial() async {
    isLoading.value = true;
    errorMsg.value = null;
    playError.value = null;
    _offset = '';
    _hasMore = true;
    _mediaCache.clear();
    videoOwnerIndex.value = -1;
    videoOwnerCid.value = 0;
    items.clear();

    if (_submissions case final feed?) {
      items.assignAll(feed.items);
      currentIndex.value = 0;
      isLoading.value = false;
      if (items.isEmpty) {
        errorMsg.value = '暂无可播放的投稿';
      } else {
        _schedulePlayAt(0);
        unawaited(_loadMoreIfNeeded(0));
      }
      return;
    }
    final res = await StoryHttp.storyFeed(
      aid: _seedAid,
      cid: _seedCid,
      bvid: _seedBvid,
      pull: true,
      qn: selectedQn.value,
    );
    if (isClosed) return;

    switch (res) {
      case Success(:final response):
        items.assignAll(response.items);
        _hasMore = response.hasMore;
        _offset = response.offset;
        isLoading.value = false;
        if (items.isNotEmpty) {
          currentIndex.value = 0;
          final seek = _initialSeekMs > 1000
              ? Duration(milliseconds: _initialSeekMs)
              : Duration.zero;
          _initialSeekMs = 0;
          _schedulePlayAt(0, seekTo: seek);
        } else {
          errorMsg.value = '暂无可播放短视频内容';
        }
      case Error(:final errMsg):
        isLoading.value = false;
        errorMsg.value = errMsg;
      case Loading():
        break;
    }
  }

  Future<void> _loadMoreIfNeeded(int index) async {
    if (_loadingMore || !_hasMore || items.length - index > 4) return;
    _loadingMore = true;
    if (_submissions case final feed?) {
      try {
        final next = await feed.loadMore();
        if (isClosed) return;
        final seen = items.map((v) => v.aid).toSet();
        items.addAll(
          next.where((v) => !dislikedAids.contains(v.aid) && seen.add(v.aid)),
        );
        _hasMore = !feed.ended;
      } catch (_) {
        _hasMore = false;
      } finally {
        _loadingMore = false;
      }
      return;
    }
    final last = items.isNotEmpty ? items.last : null;
    final res = await StoryHttp.storyFeed(
      aid: last?.aid,
      cid: last?.cid,
      bvid: last?.bvid ?? '',
      trackId: last?.trackId ?? '',
      offset: _offset,
      pull: false,
      qn: selectedQn.value,
    );
    _loadingMore = false;
    if (isClosed) return;
    if (res case Success(:final response)) {
      _hasMore = response.hasMore;
      _offset = response.offset;
      final existingAids = items.map((e) => e.aid).toSet();
      final fresh = response.items
          .where(
            (e) =>
                !existingAids.contains(e.aid) && !dislikedAids.contains(e.aid),
          )
          .toList();
      if (fresh.isNotEmpty) {
        items.addAll(fresh);
        unawaited(_prefetchAround(currentIndex.value));
      }
    }
  }

  void onPageChanged(int index) {
    if (index < 0 || index >= items.length) return;
    _targetPageDuringAnim = null;
    heartBurstOffset.value = null;
    endTempSpeed();
    isPausedByUser.value = false;
    currentIndex.value = index;
    _schedulePlayAt(index);
    _loadMoreIfNeeded(index);
  }

  void setScrollingPage(bool scrolling) {
    if (isScrollingPage.value != scrolling) {
      isScrollingPage.value = scrolling;
    }
    if (scrolling) {
      endTempSpeed();
    }
  }

  bool get canGoPrevious => currentIndex.value > 0;
  bool get canGoNext => currentIndex.value + 1 < items.length;

  void nextPage() {
    isPausedByUser.value = false;
    final base = _targetPageDuringAnim ?? currentIndex.value;
    final nextIdx = base + 1;
    if (nextIdx < items.length && pageController.hasClients) {
      _targetPageDuringAnim = nextIdx;
      pageController.animateToPage(
        nextIdx,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
      );
    } else if (_hasMore && !_loadingMore) {
      _loadMoreIfNeeded(currentIndex.value);
    } else {
      edgeToast.value = '已是最后一条短视频';
    }
  }

  void previousPage() {
    isPausedByUser.value = false;
    final base = _targetPageDuringAnim ?? currentIndex.value;
    final prevIdx = base - 1;
    if (prevIdx >= 0 && pageController.hasClients) {
      _targetPageDuringAnim = prevIdx;
      pageController.animateToPage(
        prevIdx,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
      );
    } else {
      edgeToast.value = '已经是第一条了';
    }
  }

  void toggleOnlyAudio() {
    feedBack();
    final next = !onlyAudioMode.value;
    onlyAudioMode.value = next;
    player?.onlyPlayAudio.value = next;
    SmartDialog.showToast(next ? '已开启「听视频」纯净音频模式' : '已切回视频画面模式');
  }

  void retryCurrent() {
    if (currentIndex.value < 0 || currentIndex.value >= items.length) return;
    final item = items[currentIndex.value];
    _mediaCache.remove(_cacheKey(item.aid, selectedQn.value));
    _schedulePlayAt(currentIndex.value, seekTo: position.value);
  }

  String _cacheKey(int aid, int qn) => '$aid:$qn';

  void _putCache(String key, Future<_ResolvedStoryMedia?> fut) {
    _mediaCache.remove(key);
    _mediaCache[key] = fut;
    while (_mediaCache.length > 16) {
      _mediaCache.remove(_mediaCache.keys.first);
    }
  }

  Future<void> _prefetchAround(int index) async {
    if (!enablePlayer || isClosed) return;
    final qn = selectedQn.value;
    for (final offset in const [1, 2, -1]) {
      final target = index + offset;
      if (target < 0 || target >= items.length) continue;
      final item = items[target];
      final key = _cacheKey(item.aid, qn);
      final fut = _mediaCache.putIfAbsent(
        key,
        () => _resolveMediaForItem(item, target, qn),
      );
      if (offset == 1) {
        unawaited(
          fut
              .then((resolved) {
                if (resolved != null && !isClosed) {
                  _warmRangeStream(resolved.videoUrl);
                  if (resolved.audioUrl != null) {
                    _warmRangeStream(resolved.audioUrl!);
                  }
                }
              })
              .catchError((_) {}),
        );
      }
    }
  }

  Future<void> _warmRangeStream(String url) async {
    if (url.isEmpty || !_warmedRangeUrls.add(url) || isClosed) return;
    if (_warmedRangeUrls.length > 24) {
      _warmedRangeUrls.remove(_warmedRangeUrls.first);
    }
    try {
      final isAppStream =
          url.contains('platform=android') ||
          url.contains('mobi_app=android') ||
          url.contains('build=8090300');
      await _prefetchDio.get<List<int>>(
        url,
        cancelToken: _prefetchCancel,
        options: Options(
          responseType: ResponseType.bytes,
          receiveTimeout: const Duration(seconds: 4),
          extra: const {'suppressErrorToast': true},
          headers: <String, String>{
            'Range': 'bytes=0-196607',
            'User-Agent': isAppStream
                ? 'bili-universal/8090300 os/android model/22081212C mobi_app/android build/8090300 osVer/14'
                : 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36',
            if (!isAppStream) 'Referer': HttpString.baseUrl,
          },
          validateStatus: (s) => s != null && s < 400,
        ),
      );
    } catch (_) {}
  }

  void _schedulePlayAt(int index, {Duration seekTo = Duration.zero}) {
    if (index < 0 || index >= items.length) return;
    final item = items[index];
    final epoch = ++_playEpoch;
    _activeSourceEpoch = -1;
    _lastCompletedEpoch = -1;
    _lastEofAt = null;
    _rapidEofCount = 0;
    isPausedByUser.value = false;
    isPlaying.value = false;
    isBuffering.value = enablePlayer;
    playError.value = null;
    position.value = seekTo;
    duration.value = Duration(seconds: item.duration > 0 ? item.duration : 0);
    activeAid.value = item.aid;
    activeCid.value = item.cid;
    availableQualities.clear();

    if (!enablePlayer) {
      isBuffering.value = false;
      return;
    }

    // 关键根治：切条瞬间同步立即切断上一条视频的音频/播放态，绝不等待异步请求返回再停！
    try {
      player?.pause(notify: false);
    } catch (_) {}

    unawaited(_executePlay(index, epoch, seekTo: seekTo));
    unawaited(_prefetchAround(index));
  }

  Future<_ResolvedStoryMedia?> _resolveMediaForItem(
    StoryItem item,
    int index,
    int qn,
  ) async {
    final bvid = item.bvid.isNotEmpty ? item.bvid : IdUtils.av2bv(item.aid);
    var effectiveCid = item.cid;
    var vw = item.width > 0 ? item.width : null;
    var vh = item.height > 0 ? item.height : null;

    if (effectiveCid <= 0) {
      final intro = await VideoHttp.videoIntro(bvid: bvid);
      if (isClosed) return null;
      if (intro case Success(:final response)) {
        effectiveCid = response.pages?.firstOrNull?.cid ?? 0;
        vw ??= response.dimension?.width;
        vh ??= response.dimension?.height;
        if (index >= 0 &&
            index < items.length &&
            items[index].aid == item.aid) {
          final cur = items[index];
          items[index] = cur.copyWith(
            cid: effectiveCid > 0 ? effectiveCid : cur.cid,
            bvid: bvid,
            title: cur.title.isNotEmpty ? cur.title : (response.title ?? ''),
            desc: response.desc ?? cur.desc,
            duration: response.duration ?? cur.duration,
            pubdate: response.pubdate ?? cur.pubdate,
            tname: cur.tname ?? response.tname,
            tid: cur.tid ?? response.tid,
            copyright: response.copyright ?? cur.copyright,
            ownerMid: cur.ownerMid > 0
                ? cur.ownerMid
                : (response.owner?.mid ?? 0),
            like: response.stat?.like ?? cur.like,
            danmaku: response.stat?.danmaku ?? cur.danmaku,
            reply: response.stat?.reply ?? cur.reply,
            favorite: response.stat?.favorite ?? cur.favorite,
            coin: (response.stat?.coin ?? cur.coin).toInt(),
            share: response.stat?.share ?? cur.share,
            view: response.stat?.view ?? cur.view,
            width: vw ?? cur.width,
            height: vh ?? cur.height,
          );
        }
      }
    }

    if (effectiveCid <= 0) return null;

    final urlRes = await VideoHttp.videoUrl(
      avid: item.aid,
      bvid: bvid,
      cid: effectiveCid,
      qn: qn,
      tryLook: true,
      videoType: VideoType.ugc,
    );
    if (isClosed) return null;

    switch (urlRes) {
      case Success(:final response):
        final qList = <({int qn, String desc})>[];
        if (response.supportFormats != null) {
          for (final f in response.supportFormats!) {
            final q = f.quality;
            final desc = f.newDesc ?? f.displayDesc ?? '';
            if (q != null && desc.isNotEmpty) {
              qList.add((qn: q, desc: desc));
            }
          }
        }
        String? videoUrl;
        String? audioUrl;
        var label = '';

        final dash = response.dash;
        if (dash != null && dash.video?.isNotEmpty == true) {
          final (_, targetDesc, _, videoItem) = VideoUtils.findTargetVideo(
            dash.video!,
            qn,
            response.acceptQuality,
            response.supportFormats ?? const [],
            Pref.preferCodecs,
          );
          label = targetDesc.newDesc ?? targetDesc.displayDesc ?? '';
          videoUrl = VideoUtils.getCdnUrl(
            videoItem.playUrls,
            defaultCDNService: Pref.defaultCDNService,
          );
          vw ??= videoItem.width;
          vh ??= videoItem.height;
          if (!videoItem.isMuxed && dash.audio?.isNotEmpty == true) {
            final audioItem = VideoUtils.findTargetAudio(
              dash.audio!,
              Pref.defaultAudioQa,
            );
            audioUrl = VideoUtils.getCdnUrl(
              audioItem.playUrls,
              defaultCDNService: Pref.defaultCDNService,
              isAudio: true,
            );
          }
        } else if (response.durl?.isNotEmpty == true) {
          final d = response.durl!.first;
          final urls = <String>[
            if (d.url?.isNotEmpty == true) d.url!,
            ...?d.backupUrl,
          ];
          if (urls.isNotEmpty) {
            videoUrl = VideoUtils.getCdnUrl(
              urls,
              defaultCDNService: Pref.defaultCDNService,
            );
          }
          if (label.isEmpty && qList.isNotEmpty) {
            label = qList.first.desc;
          }
        }
        if (videoUrl == null || videoUrl.isEmpty) return null;

        final totalDur = item.duration > 0
            ? Duration(seconds: item.duration)
            : Duration(milliseconds: response.timeLength ?? 0);
        final resolvedCid = effectiveCid > 0
            ? effectiveCid
            : (response.lastPlayCid ?? 0);
        return _ResolvedStoryMedia(
          cid: resolvedCid,
          videoUrl: videoUrl,
          audioUrl: audioUrl,
          qualities: qList,
          qualityLabel: label,
          duration: totalDur,
          width: vw,
          height: vh,
        );
      case Error():
      case Loading():
        return null;
    }
  }

  Future<void> _executePlay(
    int index,
    int epoch, {
    Duration seekTo = Duration.zero,
  }) async {
    if (epoch != _playEpoch || isClosed || index < 0 || index >= items.length) {
      return;
    }
    final item = items[index];
    final qn = selectedQn.value;
    final key = _cacheKey(item.aid, qn);
    final fut = _mediaCache.putIfAbsent(
      key,
      () => _resolveMediaForItem(item, index, qn),
    );
    _putCache(key, fut);

    final resolved = await fut;
    if (epoch != _playEpoch || isClosed) return;

    if (resolved == null) {
      isBuffering.value = false;
      playError.value = '暂未获取到可用视频流，请点击重试';
      return;
    }

    availableQualities.assignAll(resolved.qualities);
    activeQualityLabel.value = resolved.qualityLabel;
    activeCid.value = resolved.cid;
    if (resolved.duration > Duration.zero) {
      duration.value = resolved.duration;
    }

    final bvid = item.bvid.isNotEmpty ? item.bvid : IdUtils.av2bv(item.aid);
    final vw = resolved.width;
    final vh = resolved.height;
    final isVertical = (vw != null && vh != null) ? vh > vw : true;

    await _playerSwapLock.synchronized(() async {
      if (epoch != _playEpoch || isClosed) return;
      _initPlayer();
      _registerStoryPlayCallback();
      if (epoch != _playEpoch || isClosed || player == null) return;

      _activeSourceEpoch = epoch;
      // Clear owner before replacing the native media source so the previous
      // video's frame/danmaku never leaks onto the incoming slide.
      videoOwnerIndex.value = -1;
      videoOwnerCid.value = 0;
      try {
        await player!
            .setDataSource(
              NetworkSource(
                videoSource: resolved.videoUrl,
                audioSource: resolved.audioUrl,
              ),
              autoplay: !isPausedByUser.value,
              seekTo: seekTo > Duration.zero ? seekTo : Duration.zero,
              speed: playbackSpeed.value,
              width: vw,
              height: vh,
              duration: resolved.duration > Duration.zero
                  ? resolved.duration
                  : null,
              isVertical: isVertical,
              aid: item.aid,
              bvid: bvid,
              cid: resolved.cid,
              keepPreviousFrame: false,
              pauseBeforeReplace: true,
            )
            .timeout(const Duration(seconds: 10));
      } on TimeoutException {
        if (epoch != _playEpoch || isClosed) return;
        videoOwnerIndex.value = -1;
        videoOwnerCid.value = 0;
        isPlaying.value = false;
        isBuffering.value = false;
        playError.value = '播放源切换超时，请点击重试';
        return;
      }
      if (epoch != _playEpoch || isClosed) return;

      if (player!.dataStatus.value == DataStatus.error) {
        videoOwnerIndex.value = -1;
        videoOwnerCid.value = 0;
        isPlaying.value = false;
        isBuffering.value = false;
        playError.value = '视频加载失败，请点击重试';
        return;
      }
      if (player!.rxVideoController.value != null &&
          (!isPausedByUser.value || position.value > Duration.zero)) {
        videoOwnerIndex.value = index;
        videoOwnerCid.value = resolved.cid;
      }
      player!.onlyPlayAudio.value = onlyAudioMode.value;
      player!.enableShowDanmaku.value = showDanmaku.value;
      if (!isPausedByUser.value) {
        try {
          await player!
              .play(hideControls: false)
              .timeout(const Duration(seconds: 6));
          if (epoch == _playEpoch && !isClosed) {
            isPlaying.value = true;
            isBuffering.value = false;
          }
        } on TimeoutException {
          if (epoch == _playEpoch && !isClosed) {
            isPlaying.value = false;
            isBuffering.value = false;
            playError.value = '播放启动超时，请点击重试';
          }
        }
      } else {
        isBuffering.value = false;
      }
    });
  }

  void togglePlayPause() {
    feedBack();
    if (player == null) {
      isPausedByUser.toggle();
      isPlaying.value = !isPausedByUser.value;
      return;
    }
    if (isPlaying.value) {
      isPausedByUser.value = true;
      player!.pause();
    } else {
      isPausedByUser.value = false;
      if (videoOwnerIndex.value < 0 &&
          player!.dataStatus.value == DataStatus.loaded &&
          player!.rxVideoController.value != null) {
        videoOwnerIndex.value = currentIndex.value;
        videoOwnerCid.value = activeCid.value;
      }
      _registerStoryPlayCallback();
      player!.play(hideControls: false);
    }
  }

  void setPermanentSpeed(double value) {
    _userSelectedSpeed = value;
    isTempSpeedActive.value = false;
    playbackSpeed.value = value;
    player?.setPlaybackSpeed(value);
  }

  void startTempSpeed([double value = 2.0]) {
    if (isTempSpeedActive.value) return;
    _userSelectedSpeed = playbackSpeed.value;
    isTempSpeedActive.value = true;
    playbackSpeed.value = value;
    player?.setPlaybackSpeed(value);
  }

  void endTempSpeed() {
    if (!isTempSpeedActive.value) return;
    isTempSpeedActive.value = false;
    playbackSpeed.value = _userSelectedSpeed;
    player?.setPlaybackSpeed(_userSelectedSpeed);
  }

  void setTempSpeed(double value) {
    if (value > 1.0 && !isTempSpeedActive.value) {
      startTempSpeed(value);
    } else if (value <= 1.0 && isTempSpeedActive.value) {
      endTempSpeed();
    } else {
      setPermanentSpeed(value);
    }
  }

  Future<void> toggleMute() async {
    feedBack();
    final nextMuted = !isMuted.value;
    isMuted.value = nextMuted;
    if (nextMuted) {
      final cur = player?.volume.value ?? volumeLevel.value;
      if (cur > 0.01) _volumeBeforeMute = cur;
      volumeLevel.value = 0.0;
      await player?.setVolume(0.0, showIndicator: false);
    } else {
      final restored = _volumeBeforeMute > 0.05 ? _volumeBeforeMute : 1.0;
      volumeLevel.value = restored;
      await player?.setVolume(restored, showIndicator: false);
    }
  }

  Future<void> setVolumeLevel(double vol) async {
    final clamped = vol.clamp(0.0, 1.0);
    volumeLevel.value = clamped;
    isMuted.value = clamped <= 0.001;
    if (clamped > 0.01) {
      _volumeBeforeMute = clamped;
    }
    await player?.setVolume(clamped, showIndicator: false);
  }

  void seekTo(Duration target) {
    final total = duration.value;
    final clampedMs = total > Duration.zero
        ? target.inMilliseconds.clamp(0, total.inMilliseconds)
        : target.inMilliseconds.clamp(0, 1 << 30);
    final next = Duration(milliseconds: clampedMs);
    position.value = next;
    player?.seekTo(next);
  }

  void seekBySeconds(int deltaSeconds) {
    final total = duration.value;
    if (total <= Duration.zero) return;
    final targetMs = (position.value.inMilliseconds + deltaSeconds * 1000)
        .clamp(0, total.inMilliseconds);
    final target = Duration(milliseconds: targetMs);
    position.value = target;
    player?.seekTo(target);
  }

  void seekToRatio(double ratio) {
    final total = duration.value;
    if (total <= Duration.zero) return;
    final target = Duration(
      milliseconds: (total.inMilliseconds * ratio.clamp(0.0, 1.0)).round(),
    );
    position.value = target;
    player?.seekTo(target);
  }

  void jumpToIndex(int index) {
    if (index < 0 || index >= items.length) return;
    if (index == currentIndex.value) return;
    isPausedByUser.value = false;
    if (pageController.hasClients) {
      pageController.animateToPage(
        index,
        duration: const Duration(milliseconds: 240),
        curve: Curves.easeOutCubic,
      );
    } else {
      onPageChanged(index);
    }
  }

  void toggleRightDrawer([int? tab]) {
    if (tab != null) {
      if (isRightDrawerOpen.value && rightDrawerTab.value == tab) {
        isRightDrawerOpen.value = false;
      } else {
        rightDrawerTab.value = tab;
        isRightDrawerOpen.value = true;
      }
      return;
    }
    isRightDrawerOpen.toggle();
  }

  void updateReplyCount(int aid, int newCount) {
    if (newCount < 0) return;
    final idx = items.indexWhere((e) => e.aid == aid);
    if (idx < 0) return;
    final cur = items[idx];
    if (cur.reply == newCount) return;
    items[idx] = cur.copyWith(reply: newCount);
  }

  Future<bool> sendInlineDanmaku(String rawText) async {
    if (!Accounts.main.isLogin) {
      SmartDialog.showToast('请先登录');
      return false;
    }
    final msg = rawText.trim();
    final item = currentItem;
    final cid = activeCid.value > 0 ? activeCid.value : (item?.cid ?? 0);
    if (msg.isEmpty || item == null || cid <= 0) return false;
    final bvid = item.bvid.isNotEmpty ? item.bvid : IdUtils.av2bv(item.aid);
    final res = await DanmakuHttp.shootDanmaku(
      oid: cid,
      msg: msg,
      bvid: bvid,
      progress: position.value.inMilliseconds,
    );
    if (res is Success) {
      SmartDialog.showToast('弹幕发送成功');
      return true;
    }
    res.toast();
    return false;
  }

  void openStatsSheet(BuildContext context, int index) {
    if (index < 0 || index >= items.length) return;
    final item = items[index];
    final bvid = item.bvid.isNotEmpty ? item.bvid : IdUtils.av2bv(item.aid);
    final detail = VideoDetailData(
      aid: item.aid,
      cid: activeCid.value > 0 ? activeCid.value : item.cid,
      bvid: bvid,
      tid: item.tid,
      tname: item.tname,
      title: item.title,
      desc: item.desc,
      pubdate: item.pubdate,
      duration: item.duration,
      owner: Owner(
        mid: item.ownerMid,
        name: item.ownerName,
        face: item.ownerFace,
      ),
      stat: VideoStat.fromJson({
        'view': item.view,
        'like': item.like,
        'coin': item.coin,
        'favorite': item.favorite,
        'share': item.share,
        'reply': item.reply,
        'danmaku': item.danmaku,
      }),
    );
    VideoDetailedStatsSheet.show(context, videoDetail: detail);
  }

  void toggleDanmaku() {
    feedBack();
    final next = !showDanmaku.value;
    showDanmaku.value = next;
    player?.enableShowDanmaku.value = next;
  }

  void toggleCleanMode() {
    feedBack();
    isCleanMode.toggle();
  }

  void toggleAutoPlayNext() {
    feedBack();
    final next = !autoPlayNext.value;
    autoPlayNext.value = next;
    GStorage.setting.put(SettingBoxKey.storyAutoPlayNext, next);
    SmartDialog.showToast(next ? '已切换：播完自动下一条' : '已切换：单条循环播放');
  }

  void switchQuality(int qn) {
    selectedQn.value = qn;
    _schedulePlayAt(currentIndex.value, seekTo: position.value);
  }

  void reloadAfterCdnChange() {
    if (currentIndex.value < 0 || currentIndex.value >= items.length) return;
    final item = items[currentIndex.value];
    _mediaCache.remove(_cacheKey(item.aid, selectedQn.value));
    _schedulePlayAt(currentIndex.value, seekTo: position.value);
  }

  void triggerDoubleTapLike(int index, Offset globalPosition) {
    heartBurstOffset.value = globalPosition;
    heartBurstTick.value++;
    if (index >= 0 && index < items.length && !items[index].isLiked) {
      toggleLike(index);
    }
  }

  Future<void> toggleLike(int index) async {
    if (!Accounts.main.isLogin) {
      SmartDialog.showToast('请先登录');
      return;
    }
    if (index < 0 || index >= items.length) return;
    feedBack();
    final item = items[index];
    final bvid = item.bvid.isNotEmpty ? item.bvid : IdUtils.av2bv(item.aid);
    final newVal = !item.isLiked;
    // VideoHttp.likeVideo 中 type=true 发送 like='0'(点赞), type=false 发送 like='1'(取消赞)
    final res = await VideoHttp.likeVideo(bvid: bvid, type: newVal);
    if (res case Success(:final response)) {
      item.isLiked = newVal;
      item.like = (item.like + (newVal ? 1 : -1)).clamp(0, 1 << 30);
      items.refresh();
      SmartDialog.showToast(
        newVal ? (response.isNotEmpty ? response : '点赞成功') : '已取消点赞',
      );
    } else if (res case Error(:final errMsg)) {
      final msg = errMsg ?? '';
      // 若服务端与本地点赞状态偏差（如提示“未点赞”或“已点赞”），自动校准本地状态并给出反馈
      if (msg.contains('未点赞')) {
        item.isLiked = false;
        items.refresh();
      } else if (msg.contains('已赞') || msg.contains('已点赞')) {
        item.isLiked = true;
        items.refresh();
      }
      res.toast();
    } else {
      res.toast();
    }
  }

  /// 官方 22/33娘 投币确认弹窗（支持选择 1 枚 / 2 枚及同时点赞）
  void openCoinDialog(BuildContext context, int index) {
    if (!Accounts.main.isLogin) {
      SmartDialog.showToast('账号未登录');
      return;
    }
    if (index < 0 || index >= items.length) return;
    feedBack();
    final item = items[index];
    final maxAllowed = item.hasCopyright ? 2 : 1;
    if (item.coinNum >= maxAllowed || (!item.hasCopyright && item.isCoined)) {
      SmartDialog.showToast('已达到当前视频投币上限 (~)');
      return;
    }
    if (GlobalData().coins != null && GlobalData().coins! < 1) {
      SmartDialog.showToast('硬币余额不足');
    }
    PayCoinsPage.toPayCoinsPage(
      hasCoin: item.coinNum == 1,
      hasCopyright: item.hasCopyright,
      onPayCoin: (coin, coinWithLike) =>
          giveCoin(index, multiply: coin, selectLike: coinWithLike),
    );
  }

  Future<void> giveCoin(
    int index, {
    int multiply = 1,
    bool selectLike = false,
  }) async {
    if (!Accounts.main.isLogin) {
      SmartDialog.showToast('请先登录');
      return;
    }
    if (index < 0 || index >= items.length) return;
    feedBack();
    final item = items[index];
    final maxAllowed = item.hasCopyright ? 2 : 1;
    if (item.coinNum >= maxAllowed || (!item.hasCopyright && item.isCoined)) {
      SmartDialog.showToast('已投过硬币');
      return;
    }
    final bvid = item.bvid.isNotEmpty ? item.bvid : IdUtils.av2bv(item.aid);
    final res = await VideoHttp.coinVideo(
      bvid: bvid,
      multiply: multiply,
      selectLike: selectLike ? 1 : 0,
    );
    if (res is Success) {
      item.isCoined = true;
      item.coinNum = (item.coinNum + multiply).clamp(0, maxAllowed);
      item.coin += multiply;
      if (selectLike && !item.isLiked) {
        item.isLiked = true;
        item.like += 1;
      }
      GlobalData().afterCoin(multiply);
      items.refresh();
      lastCoinedMultiply.value = multiply;
      coinBurstTick.value++;
      SmartDialog.showToast('投币成功 ($multiply枚)');
    } else {
      res.toast();
    }
  }

  Future<void> dislikeCurrent(int index) async {
    if (index < 0 || index >= items.length) return;
    feedBack();
    final item = items[index];
    dislikedAids.add(item.aid);
    if (Accounts.main.isLogin) {
      final bvid = item.bvid.isNotEmpty ? item.bvid : IdUtils.av2bv(item.aid);
      await VideoHttp.dislikeVideo(bvid: bvid, type: true);
    }
    SmartDialog.showToast('已减少此类内容推荐');
    if (canGoNext) {
      nextPage();
    } else {
      await _loadMoreIfNeeded(index);
      if (canGoNext) nextPage();
    }
  }

  Future<void> cacheCurrentVideo(int index) async {
    if (index < 0 || index >= items.length) return;
    final item = items[index];
    final cid = activeCid.value > 0 ? activeCid.value : item.cid;
    if (cid <= 0) {
      SmartDialog.showToast('视频分 P 信息尚未就绪');
      return;
    }
    if (!Get.isRegistered<DownloadService>()) {
      SmartDialog.showToast('下载服务未初始化');
      return;
    }
    try {
      final ds = Get.find<DownloadService>();
      await ds.waitForInitialization;
      final bvid = item.bvid.isNotEmpty ? item.bvid : IdUtils.av2bv(item.aid);
      final q = VideoQuality.fromCode(selectedQn.value);
      final aq = AudioQuality.fromCode(Pref.defaultAudioQa);
      final detail = VideoDetailData(
        aid: item.aid,
        cid: cid,
        bvid: bvid,
        title: item.title,
        pic: item.cover,
        duration: item.duration,
        owner: Owner(
          mid: item.ownerMid,
          name: item.ownerName,
          face: item.ownerFace,
        ),
      );
      final part = Part(
        cid: cid,
        page: 1,
        from: 'vupload',
        part: item.title,
        duration: item.duration,
      );
      ds.downloadVideo(
        page: part,
        videoDetail: detail,
        videoQuality: q,
        audioQuality: aq,
      );
      SmartDialog.showToast('已加入离线缓存队列');
    } catch (e) {
      SmartDialog.showToast('添加缓存失败: $e');
    }
  }

  void saveCurrentCover(int index) {
    if (index < 0 || index >= items.length) return;
    final url = items[index].cover.isNotEmpty
        ? items[index].cover
        : items[index].ffCover;
    if (url.isEmpty) {
      SmartDialog.showToast('当前视频暂无封面图');
      return;
    }
    ImageUtils.downloadImg([url]);
  }

  void enterStoryPip() {
    feedBack();
    if (player == null) {
      SmartDialog.showToast('当前播放器尚未就绪');
      return;
    }
    final item = currentItem;
    MultitaskWindowManager.to.triggerPipWithAutoFallback(
      playerController: player!,
      title: (item != null && item.title.isNotEmpty) ? item.title : '短视频剧院',
      subtitle: item?.ownerName,
      mediaArguments: item == null
          ? null
          : {
              'aid': item.aid,
              'cid': activeCid.value > 0 ? activeCid.value : item.cid,
              'bvid': item.bvid,
              'progress': position.value.inMilliseconds,
              'cover': item.displayCover,
              'resumeStoryItem': item.copyWith(
                cid: activeCid.value > 0 ? activeCid.value : item.cid,
              ),
              'cameFromVideoDetail': cameFromVideoDetail,
            },
    );
  }

  Future<void> enterStoryInAppPip([Size? viewportSize]) async {
    feedBack();
    if (player == null) {
      SmartDialog.showToast('当前播放器尚未就绪');
      return;
    }
    final item = currentItem;
    await MultitaskWindowManager.to.enterInAppVideoPip(
      title: (item != null && item.title.isNotEmpty) ? item.title : '短视频剧院',
      subtitle: item?.ownerName,
      mediaArguments: item == null
          ? null
          : {
              'aid': item.aid,
              'cid': activeCid.value > 0 ? activeCid.value : item.cid,
              'bvid': item.bvid,
              'progress': position.value.inMilliseconds,
              'cover': item.displayCover,
              'resumeStoryItem': item.copyWith(
                cid: activeCid.value > 0 ? activeCid.value : item.cid,
              ),
              'cameFromVideoDetail': cameFromVideoDetail,
            },
      viewportSize: viewportSize,
    );
  }

  bool isWatchLater(int aid) => watchLaterAids.contains(aid);

  Future<void> giveTriple(int index) async {
    if (!Accounts.main.isLogin) {
      SmartDialog.showToast('请先登录');
      return;
    }
    if (index < 0 || index >= items.length) return;
    feedBack();
    final item = items[index];
    final bvid = item.bvid.isNotEmpty ? item.bvid : IdUtils.av2bv(item.aid);
    final res = await VideoHttp.ugcTriple(bvid: bvid);
    if (res case Success(:final response)) {
      if (response.like == true && !item.isLiked) {
        item
          ..isLiked = true
          ..like += 1;
      }
      if (response.coin == true && !item.isCoined) {
        item
          ..isCoined = true
          ..coinNum = 2
          ..coin += 2;
        GlobalData().afterCoin(2);
      }
      if (response.fav == true && !item.isFav) {
        item
          ..isFav = true
          ..favorite += 1;
      }
      items.refresh();
      tripleBurstTick.value++;
      SmartDialog.showToast('一键三连成功');
    } else {
      res.toast();
    }
  }

  Future<void> addWatchLater(int index) async {
    if (!Accounts.main.isLogin) {
      SmartDialog.showToast('请先登录');
      return;
    }
    if (index < 0 || index >= items.length) return;
    feedBack();
    final item = items[index];
    final bvid = item.bvid.isNotEmpty ? item.bvid : IdUtils.av2bv(item.aid);
    final res = await UserHttp.toViewLater(bvid: bvid, aid: item.aid);
    if (res is Success) {
      watchLaterAids.add(item.aid);
    }
  }

  Future<void> openFavDialog(BuildContext context, int index) async {
    if (!Accounts.main.isLogin) {
      SmartDialog.showToast('请先登录');
      return;
    }
    if (index < 0 || index >= items.length) return;
    final item = items[index];
    final res = await FavHttp.allFavFolders(Accounts.main.mid);
    if (res case Success(:final response)) {
      final folders = response.list ?? const <FavFolderInfo>[];
      if (!context.mounted) return;
      if (folders.isEmpty) {
        SmartDialog.showToast('暂无可用收藏夹');
        return;
      }
      await showModalBottomSheet<void>(
        context: context,
        showDragHandle: true,
        builder: (ctx) => SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Padding(
                padding: EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Text(
                  '选择收藏夹',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                ),
              ),
              Flexible(
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: folders.length,
                  itemBuilder: (_, i) {
                    final f = folders[i];
                    final collected = f.favState == 1;
                    return ListTile(
                      leading: Icon(
                        collected
                            ? Icons.folder_rounded
                            : Icons.folder_outlined,
                      ),
                      title: Text(f.title),
                      subtitle: Text('${f.mediaCount} 个内容'),
                      trailing: collected
                          ? const Icon(Icons.check_circle_rounded, size: 18)
                          : null,
                      onTap: () async {
                        Navigator.of(ctx).pop();
                        final favRes = await FavHttp.favVideo(
                          resources: '${item.aid}:2',
                          addIds: collected ? '' : '${f.id}',
                          delIds: collected ? '${f.id}' : '',
                        );
                        if (favRes is Success) {
                          if (!collected && !item.isFav) {
                            item.isFav = true;
                            item.favorite += 1;
                            items.refresh();
                          }
                          SmartDialog.showToast(
                            collected ? '已从「${f.title}」移出' : '已收藏到「${f.title}」',
                          );
                        } else {
                          favRes.toast();
                        }
                      },
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      );
    } else {
      res.toast();
    }
  }

  Future<void> toggleFollow(int index) async {
    if (!Accounts.main.isLogin) {
      SmartDialog.showToast('请先登录');
      return;
    }
    if (index < 0 || index >= items.length) return;
    final item = items[index];
    if (item.ownerMid <= 0) return;
    feedBack();
    final nextAct = item.isFollowed ? 2 : 1;
    final res = await VideoHttp.relationMod(
      mid: item.ownerMid,
      act: nextAct,
      reSrc: 11,
    );
    if (res is Success) {
      item.isFollowed = !item.isFollowed;
      items.refresh();
      SmartDialog.showToast(
        item.isFollowed ? '已关注 ${item.ownerName}' : '已取消关注',
      );
    } else {
      res.toast();
    }
  }

  void openComments(
    BuildContext context,
    int index, {
    bool forceModal = false,
  }) {
    if (index < 0 || index >= items.length) return;
    if (!forceModal &&
        (useRightDrawerLayout || MediaQuery.sizeOf(context).width >= 900)) {
      toggleRightDrawer(0);
      return;
    }
    final item = items[index];
    final bvid = item.bvid.isNotEmpty ? item.bvid : IdUtils.av2bv(item.aid);
    StoryReplySheet.show(
      context,
      aid: item.aid,
      bvid: bvid,
      title: item.title,
      ownerMid: item.ownerMid,
      onCountSynced: (n) => updateReplyCount(item.aid, n),
    );
  }

  void shareCurrent(int index, [BuildContext? context]) {
    if (index < 0 || index >= items.length) return;
    final item = items[index];
    final bvid = item.bvid.isNotEmpty ? item.bvid : IdUtils.av2bv(item.aid);
    final url = 'https://www.bilibili.com/video/$bvid';
    if (context == null) {
      ShareUtils.shareText('${item.title}\n$url');
      return;
    }
    final sec = position.value.inSeconds;
    BiliShareSheet.show(
      context,
      payload: BiliSharePayload(
        type: BiliShareType.story,
        title: item.title,
        subtitle: item.ownerName.isNotEmpty ? '@${item.ownerName}' : '',
        coverUrl: item.cover,
        url: url,
        timestampSuffix: sec > 2 ? '?t=$sec' : null,
        badgeLabel: '短视频推荐',
        statsText:
            '播放 ${item.view} · 点赞 ${item.like} · 投币 ${item.coin} · 收藏 ${item.favorite}',
        aid: item.aid,
        bvid: bvid,
        shareOrigin: 'vinfo_player',
        onWatchLater: () => addWatchLater(index),
        onRepostDynamic: Accounts.main.isLogin
            ? () {
                showModalBottomSheet(
                  context: context,
                  isScrollControlled: true,
                  useSafeArea: true,
                  builder: (_) => RepostPanel(
                    rid: item.aid,
                    dynType: 8,
                    pic: item.cover,
                    title: item.title,
                    uname: item.ownerName,
                  ),
                );
              }
            : null,
        pmContent: Accounts.main.isLogin && item.aid > 0
            ? <String, dynamic>{
                'id': item.aid.toString(),
                'title': item.title,
                'headline': item.title,
                'source': 5,
                'thumb': item.cover,
                'author': item.ownerName,
                'author_id': item.ownerMid.toString(),
              }
            : null,
      ),
    );
  }

  void askAiToInspectCurrent(int index) {
    if (index < 0 || index >= items.length) return;
    final item = items[index];
    final bvid = item.bvid.isNotEmpty ? item.bvid : IdUtils.av2bv(item.aid);
    if (Get.isRegistered<AiAgentController>()) {
      final agentCtr = Get.find<AiAgentController>();
      player?.pause();
      isPausedByUser.value = true;
      Get.toNamed('/aiAgent');
      Future<void>.microtask(() {
        agentCtr.sendUserMessage(
          '请调用 bili_inspect_video 仔细观看 $bvid（「${item.title}」）并总结亮点与核心信息；如需看清字幕细节可调用 inspect_video_frames 提高采样率特写。',
          attachments: [
            AgentMessagePart.videoRef(bvid: bvid, caption: '短视频: $bvid'),
          ],
        );
      });
    } else {
      Get.toNamed('/aiAgent');
    }
  }

  /// 一键切回传统页面（若来自视频详情页则传回精确播放进度）
  void switchBackToTraditional() {
    feedBack();
    _playEpoch++;
    player?.pause();
    Get.back(result: position.value.inMilliseconds);
  }

  /// 将当前短视频平滑切入传统完整详情页（接续当前播放进度）
  void openCurrentInTraditionalDetail() {
    if (items.isEmpty) {
      switchBackToTraditional();
      return;
    }
    _playEpoch++;
    final item = items[currentIndex.value.clamp(0, items.length - 1)];
    final bvid = item.bvid.isNotEmpty ? item.bvid : IdUtils.av2bv(item.aid);
    final cid = activeCid.value > 0 ? activeCid.value : item.cid;
    player?.pause();
    PageUtils.toVideoPage(
      aid: item.aid,
      bvid: bvid,
      cid: cid,
      cover: item.cover,
      title: item.title,
      progress: position.value.inMilliseconds,
      off: true,
    );
  }

  @override
  void onClose() {
    _playEpoch++;
    _prefetchCancel.cancel('controller closed');
    _prefetchDio.close(force: true);
    if (_listenersAttached && player != null) {
      player!
        ..removeStatusLister(_onPlayerStatus)
        ..removePositionListener(_onPositionChanged);
      _listenersAttached = false;
    }
    if (PlPlayerController.playOwner == _storyPlayOwner) {
      PlPlayerController.setPlayCallBack(null);
    }
    if (MultitaskWindowManager.maybeInstance?.adoptedVideoTaskId.value ==
        null) {
      player?.pause();
    }
    if (_ownsPlayerRef) {
      player?.dispose();
      _ownsPlayerRef = false;
    }
    pageController.dispose();
    super.onClose();
  }
}
