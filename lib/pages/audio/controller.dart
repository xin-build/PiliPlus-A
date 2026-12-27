import 'dart:async';
import 'dart:io' show Platform;

import 'package:PiliPlus/common/constants.dart';
import 'package:PiliPlus/common/widgets/dialog/simple_dialog_option.dart';
import 'package:PiliPlus/common/widgets/multitask/mini_window_route_scope.dart';
import 'package:PiliPlus/common/widgets/share/bili_share_sheet.dart';
import 'package:PiliPlus/grpc/audio.dart';
import 'package:PiliPlus/grpc/bilibili/app/listener/v1.pb.dart'
    show
        DetailItem,
        PlayURLResp,
        PlaylistSource,
        PlayInfo,
        ThumbUpReq_ThumbType,
        ListOrder,
        DashItem,
        ResponseUrl;
import 'package:PiliPlus/http/browser_ua.dart';
import 'package:PiliPlus/http/constants.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/models/common/audio_normalization.dart';
import 'package:PiliPlus/models/video/play/url.dart' as http_model show Volume;
import 'package:PiliPlus/pages/common/common_intro_controller.dart'
    show FavMixin;
import 'package:PiliPlus/pages/dynamics_repost/view.dart';
import 'package:PiliPlus/pages/main_reply/view.dart';
import 'package:PiliPlus/pages/sponsor_block/block_mixin.dart';
import 'package:PiliPlus/pages/video/controller.dart';
import 'package:PiliPlus/pages/video/introduction/ugc/widgets/triple_mixin.dart';
import 'package:PiliPlus/plugin/pl_player/controller.dart';
import 'package:PiliPlus/plugin/pl_player/models/play_repeat.dart';
import 'package:PiliPlus/plugin/pl_player/models/play_status.dart';
import 'package:PiliPlus/services/service_locator.dart';
import 'package:PiliPlus/services/shutdown_timer_service.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/android/android_helper.dart';
import 'package:PiliPlus/utils/connectivity_utils.dart';
import 'package:PiliPlus/utils/design_style.dart';
import 'package:PiliPlus/utils/extension/iterable_ext.dart';
import 'package:PiliPlus/utils/extension/num_ext.dart';
import 'package:PiliPlus/utils/global_data.dart';
import 'package:PiliPlus/utils/id_utils.dart';
import 'package:PiliPlus/utils/page_utils.dart';
import 'package:PiliPlus/utils/platform_utils.dart';
import 'package:PiliPlus/utils/share_utils.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:PiliPlus/utils/utils.dart';
import 'package:PiliPlus/utils/video_utils.dart';
import 'package:fixnum/fixnum.dart' show Int64;
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';

class AudioController extends GetxController
    with
        GetTickerProviderStateMixin,
        TripleMixin,
        FavMixin,
        BlockConfigMixin,
        BlockMixin,
        AudioNormalizationMixin {
  static const String activeTag = 'podcast_active_audio';
  static final Rxn<AudioController> activeInstance = Rxn<AudioController>();

  static AudioController obtainForRoute({
    required Map args,
    bool scoped = false,
    BuildContext? context,
  }) {
    if (scoped && context != null) {
      return RouteScope.putScoped(
        context,
        () => AudioController(isScoped: true).._pendingArgs = args,
        baseTag: Utils.generateRandomString(8),
      );
    }
    if (args['reuseActive'] == true &&
        activeInstance.value != null &&
        Get.isRegistered<AudioController>(tag: activeTag)) {
      return Get.find<AudioController>(tag: activeTag);
    }
    if (Get.isRegistered<AudioController>(tag: activeTag)) {
      Get.delete<AudioController>(tag: activeTag, force: true);
    }
    return Get.put<AudioController>(
      AudioController().._pendingArgs = args,
      tag: activeTag,
      permanent: true,
    );
  }

  AudioController({this.isScoped = false});

  final bool isScoped;
  List<DetailItem>? _initialPlaylist;

  static Future<void> stopAndCloseActive() async {
    activeInstance.value = null;
    if (Get.isRegistered<AudioController>(tag: activeTag)) {
      Get.delete<AudioController>(tag: activeTag, force: true);
    }
  }

  Map? _pendingArgs;

  late Int64 id;
  late Int64 oid;
  List<Int64> subId = const [];
  int itemType = 1;
  Int64? extraId;
  late final PlaylistSource from;
  @override
  bool get isUgc => itemType == 1;

  final audioItem = Rxn<DetailItem>();
  final RxInt playlistVersion = 0.obs;
  final RxBool isAudioPlaying = false.obs;
  final RxBool isLoading = true.obs;
  final RxnString loadError = RxnString();

  bool _hasInit = false;
  bool _isLoadingPrev = false;
  bool _isLoadingNext = false;
  int _trackSwitchSeq = 0;
  @override
  Player? player;
  int cacheAudioQa = Pref.defaultAudioQa;

  late bool isDragging = false;
  final RxInt position = RxInt(0);
  final RxInt duration = RxInt(0);

  late final AnimationController animController;

  List<StreamSubscription>? _subscriptions;

  int? index;
  List<DetailItem>? playlist;

  late double speed = 1.0;

  void setSpeed(double value) {
    if (player case final player?) {
      speed = value;
      player.setRate(value);
      _updatePlaybackState();
    }
  }

  late final Rx<PlayRepeat> playMode = Pref.audioPlayMode.obs;

  @override
  late final isLogin = Accounts.main.isLogin;

  Duration? _start;
  VideoDetailController? _videoDetailController;

  String? _prev;
  String? _next;
  bool get reachStart => _prev == null;
  bool get reachEnd => _next == null || _next!.isEmpty;

  ListOrder order = ListOrder.ORDER_NORMAL;

  double? _lastVolume;
  late final RxDouble desktopVolume = RxDouble(Pref.desktopVolume);

  Timer? _statusTimer;

  void _startStatusTimer() {
    _statusTimer?.cancel();
    _statusTimer = Timer(
      const Duration(milliseconds: 500),
      _updatePlaybackState,
    );
  }

  void _stopStatusTimer() {
    _statusTimer?.cancel();
    _statusTimer = null;
  }

  void toggleVolume() {
    if (_lastVolume == null) {
      _lastVolume = desktopVolume.value;
      setVolume(0, clearLastVolme: false);
    } else {
      setVolume(_lastVolume!);
    }
  }

  void setVolume(double volume, {bool clearLastVolme = true}) {
    if (clearLastVolme) {
      _lastVolume = null;
    }
    desktopVolume.value = volume;
    setVolumeCapped(player, volume);
  }

  void syncVolume([_]) {
    final volume = desktopVolume.value;
    PlPlayerController.instance
      ?..volume.value = volume
      ..setVolumeCapped(player, volume);
    GStorage.setting.put(SettingBoxKey.desktopVolume, volume.toPrecision(3));
  }

  bool get _ownsGlobalHandlers => !isScoped || identical(activeInstance.value, this);

  @override
  void onInit() {
    super.onInit();
    final args = _pendingArgs ?? (RouteScope.argumentsOf() as Map? ?? const {});
    if (!isScoped || activeInstance.value == null) {
      activeInstance.value = this;
    }
    oid = Int64(args['oid']);
    final id = args['id'];
    this.id = id != null ? Int64(id) : oid;
    subId = (args['subId'] as List<int>?)?.map(Int64.new).toList() ?? [oid];
    itemType = args['itemType'];
    from = args['from'];
    _start = args['start'];
    if (args['initialPlaylist'] case List<DetailItem> initList
        when initList.isNotEmpty) {
      _initialPlaylist = List<DetailItem>.from(initList);
      playlist = List<DetailItem>.from(initList);
      final idx = playlist!.indexWhere((e) => e.item.oid == oid);
      index = idx != -1 ? idx : 0;
      _updateCurrItem(playlist![index!]);
      playlistVersion.value++;
    }
    final int? extraId = args['extraId'];
    if (extraId != null) {
      this.extraId = Int64(extraId);
    }
    if (args['heroTag'] case String heroTag) {
      try {
        _videoDetailController = Get.find<VideoDetailController>(tag: heroTag);
      } catch (_) {}
    }

    _queryPlayList(isInit: true);

    final String? audioUrl = args['audioUrl'];
    final hasAudioUrl = audioUrl != null;
    if (hasAudioUrl) {
      _querySponsorBlock();
      _onOpenMedia(
        audioUrl,
        ua: BrowserUa.pc,
        referer: HttpString.baseUrl,
        volume: _videoDetailController?.volume,
      );
    }
    ConnectivityUtils.isWiFi.then((isWiFi) {
      if (isClosed) return;
      cacheAudioQa = isWiFi ? Pref.defaultAudioQa : Pref.defaultAudioQaCellular;
      if (!hasAudioUrl) {
        _queryPlayUrl();
      }
    });
    if (_ownsGlobalHandlers) {
      videoPlayerServiceHandler
        ?..onPlay = onPlay
        ..onPause = onPause
        ..onSeek = onSeek
        ..onSkipToNext = playNext
        ..onSkipToPrevious = playPrev
        ..isPlaying = (() => player?.state.playing ?? false)
        ..hasEpisodes = (() => playlist != null && playlist!.length > 1);
    }

    animController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 200),
    );

    if (_ownsGlobalHandlers && shutdownTimerService.isActive) {
      shutdownTimerService
        ..onPause = onPause
        ..isPlaying = isPlaying;
    }
  }

  bool isPlaying() {
    return player?.state.playing ?? false;
  }

  Future<void>? onPlay() async {
    if (player == null) return;
    await player?.play();
    await audioSessionHandler?.setActive(true);
  }

  Future<void>? onPause() async {
    if (player == null) return;
    await player?.pause();
    await audioSessionHandler?.setActive(false);
  }

  Future<void>? playOrPause() {
    if (player == null) return null;
    if (player!.state.playing) {
      return onPause();
    } else {
      return onPlay();
    }
  }

  Future<void>? onSeek(Duration duration) {
    _updatePlaybackState(position: duration);
    return player?.seek(duration);
  }

  void _updateCurrItem(DetailItem item) {
    audioItem.value = item;
    hasLike.value = item.stat.hasLike_7;
    coinNum.value = item.stat.hasCoin_8 ? 2 : 0;
    hasFav.value = item.stat.hasFav;
    if (_ownsGlobalHandlers) {
      videoPlayerServiceHandler?.onVideoDetailChange(
        item,
        (subId.firstOrNull ?? oid).toInt(),
        hashCode.toString(),
      );
    }
    if (isLogin) {
      unawaited(
        AudioGrpc.playHistoryAdd(
          item: item.item,
          duration: item.arc.duration,
        ),
      );
    }
  }

  Future<void> _queryPlayList({
    bool isInit = false,
    bool isLoadPrev = false,
    bool isLoadNext = false,
  }) async {
    if (isLoadPrev) {
      if (_isLoadingPrev || _prev == null || _prev!.isEmpty) return;
      _isLoadingPrev = true;
    } else if (isLoadNext) {
      if (_isLoadingNext || _next == null || _next!.isEmpty) return;
      _isLoadingNext = true;
    }
    try {
      final res = await AudioGrpc.audioPlayList(
        id: id,
        oid: isInit ? oid : null,
        subId: isInit ? subId : null,
        itemType: isInit ? itemType : null,
        from: isInit ? from : null,
        next: isLoadPrev
            ? _prev
            : isLoadNext
            ? _next
            : null,
        extraId: extraId,
        order: order,
      );
      if (res case Success(:final response)) {
        if (isInit) {
          final paginationReply = response.paginationReply;
          _prev =
              response.reachStart || paginationReply.prev.isEmpty
                  ? null
                  : paginationReply.prev;
          _next =
              response.reachEnd || paginationReply.next.isEmpty
                  ? null
                  : paginationReply.next;
          final serverList = response.list.toList();
          if (serverList.isNotEmpty) {
            playlist = serverList;
            final idx = playlist!.indexWhere((e) => e.item.oid == oid);
            index = idx != -1 ? idx : 0;
            _updateCurrItem(playlist![index!]);
            if (playlist!.length > 1) {
              _updatePlaybackState();
            }
            playlistVersion.value++;
          } else if (_initialPlaylist != null && _initialPlaylist!.isNotEmpty) {
            playlist = List<DetailItem>.from(_initialPlaylist!);
            final idx = playlist!.indexWhere((e) => e.item.oid == oid);
            index = idx != -1 ? idx : 0;
            _updateCurrItem(playlist![index!]);
            if (playlist!.length > 1) {
              _updatePlaybackState();
            }
            playlistVersion.value++;
          } else {
            playlist = const [];
            playlistVersion.value++;
          }
        } else if (isLoadPrev) {
          _prev =
              response.reachStart || response.paginationReply.prev.isEmpty
                  ? null
                  : response.paginationReply.prev;
          if (response.list.isNotEmpty) {
            playlist ??= <DetailItem>[];
            final prevLen = playlist!.length;
            final existing = playlist!.map((e) => e.item.oid).toSet();
            final added = response.list
                .where((e) => existing.add(e.item.oid))
                .toList();
            if (added.isNotEmpty) {
              if (index != null) {
                index = index! + added.length;
              }
              playlist!.insertAll(0, added);
              if (prevLen <= 1 && playlist!.length > 1) {
                _updatePlaybackState();
              }
            }
            playlistVersion.value++;
          }
        } else if (isLoadNext) {
          _next =
              response.reachEnd || response.paginationReply.next.isEmpty
                  ? null
                  : response.paginationReply.next;
          if (response.list.isNotEmpty) {
            playlist ??= <DetailItem>[];
            final prevLen = playlist!.length;
            final existing = playlist!.map((e) => e.item.oid).toSet();
            final added = response.list
                .where((e) => existing.add(e.item.oid))
                .toList();
            if (added.isNotEmpty) {
              playlist!.addAll(added);
              if (prevLen <= 1 && playlist!.length > 1) {
                _updatePlaybackState();
              }
            }
            playlistVersion.value++;
          }
        }
      } else {
        res.toast();
      }
    } finally {
      if (isLoadPrev) _isLoadingPrev = false;
      if (isLoadNext) _isLoadingNext = false;
    }
  }

  Future<void> retryLoad() async {
    loadError.value = null;
    isLoading.value = true;
    if (playlist == null || playlist!.isEmpty) {
      await _queryPlayList(isInit: true);
    }
    await _queryPlayUrl();
  }

  @pragma('vm:notify-debugger-on-exception')
  void _querySponsorBlock({
    Int64? targetOid,
    List<Int64>? targetSubId,
    int? targetItemType,
  }) {
    final effectiveOid = targetOid ?? oid;
    final effectiveSub = targetSubId ?? subId;
    final effectiveType = targetItemType ?? itemType;
    if (effectiveType == 1 && enableSponsorBlock && effectiveSub.isNotEmpty) {
      try {
        final bvid = IdUtils.av2bv(effectiveOid.toInt());
        final cid = effectiveSub.first.toInt();
        querySponsorBlock(bvid: bvid, cid: cid);
      } catch (_) {}
    }
  }

  Future<bool> _queryPlayUrl({
    Int64? targetOid,
    List<Int64>? targetSubId,
    int? targetItemType,
  }) async {
    final effectiveOid = targetOid ?? oid;
    final effectiveSub = targetSubId ?? subId;
    final effectiveType = targetItemType ?? itemType;
    if (audioItem.value == null) {
      isLoading.value = true;
      loadError.value = null;
    }
    _querySponsorBlock(
      targetOid: effectiveOid,
      targetSubId: effectiveSub,
      targetItemType: effectiveType,
    );
    final res = await AudioGrpc.audioPlayUrl(
      itemType: effectiveType,
      oid: effectiveOid,
      subId: effectiveSub,
    );
    if (isClosed) return false;
    if (res case Success(:final response)) {
      isLoading.value = false;
      loadError.value = null;
      _onPlay(response);
      return true;
    } else {
      isLoading.value = false;
      if (audioItem.value == null && res is Error) {
        loadError.value = res.errMsg ?? '加载音频播放地址失败';
      }
      res.toast();
      return false;
    }
  }

  void _onPlay(PlayURLResp data) {
    final PlayInfo? playInfo = data.playerInfo.values.firstOrNull;
    if (playInfo != null) {
      http_model.Volume? volume;
      if (playInfo.hasVolume()) {
        final volumeInfo = playInfo.volume;
        volume = http_model.Volume(
          measuredI: volumeInfo.measuredI,
          measuredLra: volumeInfo.measuredLra,
          measuredTp: volumeInfo.measuredTp,
          measuredThreshold: volumeInfo.measuredThreshold,
          targetOffset: volumeInfo.targetOffset,
          targetI: volumeInfo.targetI,
          targetTp: volumeInfo.targetTp,
        );
      }
      if (playInfo.hasPlayDash()) {
        final playDash = playInfo.playDash;
        final audios = playDash.audio;
        if (audios.isEmpty) {
          return;
        }
        position.value = 0;
        final audio = audios.findTargetMedia((e) => e.id, cacheAudioQa);
        _onOpenMedia(VideoUtils.getCdnUrl(audio.playUrls), volume: volume);
      } else if (playInfo.hasPlayUrl()) {
        final playUrl = playInfo.playUrl;
        final durls = playUrl.durl;
        if (durls.isEmpty) {
          return;
        }
        final durl = durls.first;
        position.value = 0;
        _onOpenMedia(VideoUtils.getCdnUrl(durl.playUrls), volume: volume);
      }
    }
  }

  Future<void> _onOpenMedia(
    String url, {
    String ua = Constants.userAgentApp,
    String? referer,
    http_model.Volume? volume,
  }) async {
    await _initPlayerIfNeeded();
    if (player == null) return;
    isLoading.value = false;
    loadError.value = null;
    player!.setMediaHeader(
      userAgent: ua,
      // mpv cannot clear referer option
      headers: {'Referer': ?referer},
    );
    await player!.open(
      Media(url, start: _start, extras: audioFilterExtras(volume)),
      play: false,
    );
    if (speed != 1.0) {
      await player!.setRate(speed);
    }
    await onPlay();
    _start = null;
  }

  PlayerStatus _playerStatus = .paused;
  void _updatePlaybackState({Duration? position, String? debugLabel}) {
    if (!_ownsGlobalHandlers || player == null) return;
    videoPlayerServiceHandler?.onUpdateState(
      _playerStatus,
      false,
      false,
      position: position ?? player!.state.position,
      speed: speed,
      debugLabel: debugLabel,
    );
  }

  Future<void> _initPlayerIfNeeded() async {
    if (_hasInit) return;
    _hasInit = true;
    assert(player == null, _subscriptions = null);
    player = await Player.create(
      configuration: PlayerConfiguration(
        options: {
          if (Platform.isAndroid) 'ao': Pref.audioOutput,
          'audio-stream-silence': 'yes',
          'audio-wait-open': '0.2',
          'gapless-audio': 'yes',
          ...Pref.initBuffer(),
        },
      ),
    );
    if (isClosed) {
      player!.dispose();
      player = null;
      return;
    }
    // >100% 的音量走 af 增益+限幅，避免直接放大 mpv volume 导致削波
    await setVolumeCapped(
      player,
      PlatformUtils.isDesktop ? desktopVolume.value : Pref.playerVolume / 100,
    );
    final stream = player!.stream;
    _subscriptions = [
      stream.position.listen((position) {
        if (isDragging) return;
        final seconds = position.inSeconds;
        if (seconds != this.position.value) {
          if (seconds == 0 && _playerStatus.isPlaying) {
            _updatePlaybackState(position: position);
          }
          this.position.value = seconds;
          _videoDetailController?.playedTime = position;
        }
      }),
      stream.duration.listen((duration) {
        this.duration.value = duration.inSeconds;
      }),
      stream.playing.listen((playing) {
        isAudioPlaying.value = playing;
        if (playing) {
          animController.forward();
          _playerStatus = .playing;
          _stopStatusTimer();
          _updatePlaybackState();
        } else {
          animController.reverse();
          _playerStatus = .paused;
          _startStatusTimer();
        }
      }),
      stream.buffering.listen((bool buffering) {
        if (!_playerStatus.isCompleted) {
          _stopStatusTimer();
          _updatePlaybackState();
        }
      }),
      stream.completed.listen((completed) {
        _videoDetailController?.playedTime = player!.state.duration;
        if (completed) {
          _playerStatus = .completed;
          _startStatusTimer();
          if (shutdownTimerService.isWaiting) {
            shutdownTimerService.handleWaiting();
          } else {
            switch (playMode.value) {
              case PlayRepeat.pause:
                break;
              case PlayRepeat.listOrder:
                playNext(nextPart: true);
                break;
              case PlayRepeat.singleCycle:
                onPlay();
                break;
              case PlayRepeat.listCycle:
                playNext(nextPart: true).then((advanced) {
                  if (!advanced) {
                    if (index != null && index != 0 && playlist != null) {
                      playIndex(0);
                    } else {
                      onPlay();
                    }
                  }
                });
                break;
              case PlayRepeat.autoPlayRelated:
                playNext(nextPart: true);
                break;
            }
          }
        }
      }),
    ];
  }

  @override
  Future<void> actionLikeVideo() async {
    if (!isLogin) {
      SmartDialog.showToast('账号未登录');
      return;
    }
    final newVal = !hasLike.value;
    final res = await AudioGrpc.audioThumbUp(
      oid: oid,
      subId: subId,
      itemType: itemType,
      type: newVal
          ? ThumbUpReq_ThumbType.LIKE
          : ThumbUpReq_ThumbType.CANCEL_LIKE,
    );
    if (res case Success(:final response)) {
      hasLike.value = newVal;
      try {
        audioItem.value!.stat
          ..hasLike_7 = newVal
          ..like += newVal ? 1 : -1;
        audioItem.refresh();
      } catch (_) {}
      SmartDialog.showToast(response.message);
    } else {
      res.toast();
    }
  }

  @override
  Future<void> actionTriple() async {
    if (!isLogin) {
      SmartDialog.showToast('账号未登录');
      return;
    }
    final res = await AudioGrpc.audioTripleLike(
      oid: oid,
      subId: subId,
      itemType: itemType,
    );
    if (res case Success(:final response)) {
      hasLike.value = true;
      if (response.coinOk && !hasCoin) {
        coinNum.value = 2;
        GlobalData().afterCoin(2);
        try {
          audioItem.value!.stat
            ..hasCoin_8 = true
            ..coin += 2;
          audioItem.refresh();
        } catch (_) {}
      }
      hasFav.value = true;
      if (!hasCoin) {
        SmartDialog.showToast('投币失败');
      } else {
        SmartDialog.showToast('三连成功');
      }
    } else {
      res.toast();
    }
  }

  @override
  int get copyright => audioItem.value?.arc.copyright ?? 1;

  @override
  Future<void> onPayCoin(int coin, bool coinWithLike) async {
    final res = await AudioGrpc.audioCoinAdd(
      oid: oid,
      subId: subId,
      itemType: itemType,
      num: coin,
      thumbUp: coinWithLike,
    );
    if (res.isSuccess) {
      final updateLike = !hasLike.value && coinWithLike;
      if (updateLike) {
        hasLike.value = true;
      }
      coinNum.value += coin;
      try {
        final stat = audioItem.value!.stat
          ..hasCoin_8 = true
          ..coin += coin;
        if (updateLike) {
          stat
            ..hasLike_7 = true
            ..like += 1;
        }
        audioItem.refresh();
      } catch (_) {}
      GlobalData().afterCoin(coin);
    } else {
      res.toast();
    }
  }

  @override
  void showFavBottomSheet(BuildContext context, {bool isLongPress = false}) {
    if (!isLogin) {
      SmartDialog.showToast('账号未登录');
      return;
    }
    if (enableQuickFav) {
      if (!isLongPress) {
        actionFavVideo(isQuick: true);
      } else {
        PageUtils.showFavBottomSheet(context: context, ctr: this);
      }
    } else if (!isLongPress) {
      PageUtils.showFavBottomSheet(context: context, ctr: this);
    }
  }

  void showReply() {
    MainReplyPage.toMainReplyPage(
      oid: oid.toInt(),
      replyType: isUgc ? 1 : 14,
    );
  }

  void actionShareVideo(BuildContext context) {
    final audioUrl = isUgc
        ? '${HttpString.baseUrl}/video/${IdUtils.av2bv(oid.toInt())}'
        : '${HttpString.baseUrl}/audio/au$oid';
    showDialog(
      context: context,
      builder: (_) => SimpleDialog(
        clipBehavior: Clip.hardEdge,
        contentPadding: const EdgeInsets.symmetric(vertical: 12),
        children: [
          DialogOption(
            child: const Text('复制链接', style: TextStyle(fontSize: 14)),
            onPressed: () {
              Get.back();
              Utils.copyText(audioUrl);
            },
          ),
          DialogOption(
            child: const Text('其它app打开', style: TextStyle(fontSize: 14)),
            onPressed: () {
              Get.back();
              PiliAndroidHelper.openUrl(audioUrl);
            },
          ),
          DialogOption(
            child: const Text('分享面板与好友', style: TextStyle(fontSize: 14)),
              onPressed: () {
                final hostContext = Get.context ?? context;
                Get.back();
                if (audioItem.value case DetailItem(
                  :final arc,
                  :final owner,
                )) {
                  BiliShareSheet.show(
                    hostContext,
                    payload: BiliSharePayload(
                      type: BiliShareType.music,
                      title: arc.title,
                      subtitle: 'UP主: ${owner.name}',
                      coverUrl: arc.cover,
                      url: audioUrl,
                      badgeLabel: 'Bilibili 听视频',
                      aid: isUgc ? oid.toInt() : null,
                      bvid: isUgc ? IdUtils.av2bv(oid.toInt()) : null,
                      oid: oid.toString(),
                      shareOrigin: isUgc ? 'vinfo_player' : 'audio',
                      onRepostDynamic: isLogin
                          ? () {
                              showDesignBottomSheet(
                                context: hostContext,
                                isScrollControlled: true,
                                useSafeArea: true,
                                wrapInDesignSheet: false,
                                builder: (_) => RepostPanel(
                                  rid: oid.toInt(),
                                  dynType: isUgc ? 8 : 256,
                                  pic: arc.cover,
                                  title: arc.title,
                                  uname: owner.name,
                                ),
                              );
                            }
                          : null,
                    ),
                  );
                } else {
                  ShareUtils.shareText(audioUrl);
                }
              },
            ),
          if (isLogin)
            DialogOption(
              child: const Text('分享至动态', style: TextStyle(fontSize: 14)),
              onPressed: () {
                Get.back();
                if (audioItem.value case DetailItem(
                  :final arc,
                  :final owner,
                )) {
                  showDesignBottomSheet(
                    context: context,
                    isScrollControlled: true,
                    useSafeArea: true,
                    wrapInDesignSheet: false,
                    builder: (context) => RepostPanel(
                      rid: oid.toInt(),
                      dynType: isUgc ? 8 : 256,
                      pic: arc.cover,
                      title: arc.title,
                      uname: owner.name,
                    ),
                  );
                }
              },
            ),
          if (isUgc && isLogin)
            DialogOption(
              child: const Text('分享至消息', style: TextStyle(fontSize: 14)),
              onPressed: () {
                Get.back();
                if (audioItem.value case DetailItem(
                  :final arc,
                  :final owner,
                )) {
                  try {
                    PageUtils.pmShare(
                      context,
                      content: {
                        "id": oid.toString(),
                        "title": arc.title,
                        "headline": arc.title,
                        "source": 5,
                        "thumb": arc.cover,
                        "author": owner.name,
                        "author_id": owner.mid.toString(),
                      },
                    );
                  } catch (e) {
                    SmartDialog.showToast(e.toString());
                  }
                }
              },
            ),
        ],
      ),
    );
  }

  bool playPrev() {
    if (index != null && playlist != null && player != null) {
      final prev = index! - 1;
      if (prev >= 0) {
        playIndex(prev);
        return true;
      }
    }
    return false;
  }

  Future<bool> playNext({bool nextPart = false}) async {
    if (nextPart) {
      if (audioItem.value case DetailItem(:final parts)) {
        if (parts.length > 1) {
          final currentSubId = this.subId.firstOrNull;
          final nextIndex = parts.indexWhere((e) => e.subId == currentSubId) + 1;
          if (nextIndex != 0 && nextIndex < parts.length) {
            final nextPartItem = parts[nextIndex];
            final seq = ++_trackSwitchSeq;
            final res = await _queryPlayUrl(
              targetOid: nextPartItem.oid,
              targetSubId: [nextPartItem.subId],
            );
            if (!res || seq != _trackSwitchSeq || isClosed) {
              return false;
            }
            oid = nextPartItem.oid;
            this.subId = [nextPartItem.subId];
            _videoDetailController = null;
            if (audioItem.value case final cur?) {
              _updateCurrItem(cur);
            }
            _updatePlaybackState(position: Duration.zero);
            return true;
          }
        }
      }
    }
    if (playlist != null) {
      final curIdx = index ?? -1;
      final next = curIdx + 1;
      if (next >= 0 && next < playlist!.length) {
        if (next >= playlist!.length - 1 && !reachEnd) {
          unawaited(_queryPlayList(isLoadNext: true));
        }
        playIndex(next);
        return true;
      }
      if (!reachEnd) {
        await _queryPlayList(isLoadNext: true);
        if (next < playlist!.length) {
          playIndex(next);
          return true;
        }
      }
      if (playMode.value == PlayRepeat.autoPlayRelated) {
        final rcmdRes = await AudioGrpc.rcmdPlaylist(
          id: oid,
          needHistory: false,
          needTopCards: false,
        );
        if (rcmdRes case Success(:final response) when response.list.isNotEmpty) {
          final existing = playlist!.map((e) => e.item.oid).toSet();
          final added = response.list
              .where((e) => existing.add(e.item.oid))
              .toList();
          if (added.isNotEmpty) {
            playlist!.addAll(added);
            playlistVersion.value++;
            unawaited(
              AudioGrpc.playlistAdd(
                items: added.map((e) => e.item).toList(),
                tail: true,
              ),
            );
            playIndex(playlist!.length - added.length);
            return true;
          }
        }
      }
    }
    return false;
  }

  void playIndex(int index, {List<Int64>? subId}) {
    if (playlist == null || index < 0 || index >= playlist!.length) return;
    if (index == this.index && subId == null) return;
    final targetItem = playlist![index];
    final item = targetItem.item;
    final nextOid = item.oid;
    final nextSubId =
        subId ??
        (item.subId.isNotEmpty
            ? item.subId
            : (targetItem.parts.isNotEmpty
                  ? [targetItem.parts.first.subId]
                  : [item.oid]));
    final nextType = item.itemType;
    final seq = ++_trackSwitchSeq;
    _queryPlayUrl(
      targetOid: nextOid,
      targetSubId: nextSubId,
      targetItemType: nextType,
    ).then((res) {
      if (!res || seq != _trackSwitchSeq || isClosed) return;
      this.index = index;
      oid = nextOid;
      this.subId = nextSubId;
      itemType = nextType;
      playlistVersion.value++;
      _videoDetailController = null;
      _updateCurrItem(targetItem);
    });
  }

  Future<void> removePlaylistItem(int idx) async {
    final list = playlist;
    if (list == null || idx < 0 || idx >= list.length || idx == index) return;
    final prevLen = list.length;
    final removed = list.removeAt(idx);
    if (index != null && idx < index!) {
      index = index! - 1;
    }
    if (prevLen > 1 && list.length <= 1) {
      _updatePlaybackState();
    }
    playlistVersion.value++;
    await AudioGrpc.playlistDel(items: [removed.item]);
  }

  void reorderPlaylistItem(int oldIdx, int newIdx) {
    final list = playlist;
    if (list == null ||
        oldIdx < 0 ||
        oldIdx >= list.length ||
        newIdx < 0 ||
        newIdx >= list.length ||
        oldIdx == newIdx) {
      return;
    }
    final currentItem =
        index != null && index! >= 0 && index! < list.length
            ? list[index!]
            : null;
    final moved = list.removeAt(oldIdx);
    list.insert(newIdx, moved);
    if (currentItem != null) {
      index = list.indexOf(currentItem);
    }
    playlistVersion.value++;
    unawaited(
      AudioGrpc.playlistAdd(
        items: [moved.item],
        after: newIdx > 0 ? list[newIdx - 1].item : null,
        head: newIdx == 0,
      ),
    );
  }

  Future<void> addNextTrack(DetailItem item) async {
    final list = playlist ??= <DetailItem>[];
    if (list.any((e) => e.item.oid == item.item.oid)) {
      SmartDialog.showToast('已在当前播放队列中');
      return;
    }
    final prevLen = list.length;
    final insertPos = (index ?? -1) + 1;
    final boundedPos = insertPos.clamp(0, list.length);
    list.insert(boundedPos, item);
    if (prevLen <= 1 && list.length > 1) {
      _updatePlaybackState();
    }
    playlistVersion.value++;
    await AudioGrpc.playlistAdd(
      items: [item.item],
      after: boundedPos > 0 ? list[boundedPos - 1].item : null,
      head: boundedPos == 0,
    );
    SmartDialog.showToast('已添加至下一首播放');
  }

  @override
  (Object, int) get getFavRidType => (oid, isUgc ? 2 : 12);

  @override
  void updateFavCount(int count) {
    try {
      audioItem.value!.stat
        ..hasFav = count > 0
        ..favourite += count;
      audioItem.refresh();
    } catch (_) {}
  }

  Future<void> loadPrev(BuildContext context) async {
    if (_prev == null) return;
    final length = playlist!.length;
    await _queryPlayList(isLoadPrev: true);
    if (length != playlist!.length && context.mounted) {
      (context as Element).markNeedsBuild();
    }
  }

  Future<void> loadNext(BuildContext context) async {
    if (_next == null) return;
    final length = playlist!.length;
    await _queryPlayList(isLoadNext: true);
    if (length != playlist!.length && context.mounted) {
      (context as Element).markNeedsBuild();
    }
  }

  void onChangeOrder(ListOrder value) {
    if (order != value) {
      order = value;
      _queryPlayList(isInit: true);
    }
  }

  @override
  BlockConfigMixin get blockConfig => this;

  @override
  int get currPosInMilliseconds => player?.state.position.inMilliseconds ?? 0;

  @override
  int? get timeLength => player?.state.duration.inMilliseconds ?? 0;

  @override
  Future<void>? seekTo(Duration duration) => onSeek(duration);

  @override
  bool get autoPlay => true;

  @override
  bool get preInitPlayer => true;

  @override
  void onClose() {
    final ownsHandlers = _ownsGlobalHandlers;
    if (identical(activeInstance.value, this)) {
      activeInstance.value = null;
    }
    _stopStatusTimer();
    if (ownsHandlers) {
      shutdownTimerService
        ..onPause = null
        ..isPlaying = null
        ..reset();
      videoPlayerServiceHandler
        ?..onPlay = null
        ..onPause = null
        ..onSeek = null
        ..onSkipToNext = null
        ..onSkipToPrevious = null
        ..isPlaying = null
        ..hasEpisodes = null
        ..onVideoDetailDispose(hashCode.toString())
        ..clearIfNeeded();
    }
    _subscriptions?.forEach((e) => e.cancel());
    _subscriptions?.clear();
    _subscriptions = null;
    player?.dispose();
    player = null;
    animController.dispose();
    super.onClose();
  }
}

extension on DashItem {
  Iterable<String> get playUrls sync* {
    yield baseUrl;
    yield* backupUrl;
  }
}

extension on ResponseUrl {
  Iterable<String> get playUrls sync* {
    yield url;
    yield* backupUrl;
  }
}
