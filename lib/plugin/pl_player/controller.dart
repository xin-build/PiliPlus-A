import 'dart:async' show StreamSubscription, Timer, unawaited;
import 'dart:convert' show ascii, utf8;
import 'dart:io' show Platform;
import 'dart:math' show max, min;
import 'dart:ui' as ui;

import 'package:PiliPlus/common/assets.dart';
import 'package:PiliPlus/common/widgets/multitask/mini_window_route_scope.dart';
import 'package:PiliPlus/http/browser_ua.dart';
import 'package:PiliPlus/http/constants.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/http/video.dart';
import 'package:PiliPlus/models/common/account_type.dart';
import 'package:PiliPlus/models/common/audio_normalization.dart';
import 'package:PiliPlus/models/common/super_resolution_type.dart';
import 'package:PiliPlus/models/common/video/video_type.dart';
import 'package:PiliPlus/models/user/danmaku_rule.dart';
import 'package:PiliPlus/models/video/play/url.dart';
import 'package:PiliPlus/models_new/video/video_shot/data.dart';
import 'package:PiliPlus/pages/danmaku/danmaku_model.dart';
import 'package:PiliPlus/pages/sponsor_block/block_mixin.dart';
import 'package:PiliPlus/plugin/pl_player/models/data_source.dart';
import 'package:PiliPlus/plugin/pl_player/models/data_status.dart';
import 'package:PiliPlus/plugin/pl_player/models/double_tap_type.dart';
import 'package:PiliPlus/plugin/pl_player/models/duration.dart';
import 'package:PiliPlus/plugin/pl_player/models/fullscreen_mode.dart';
import 'package:PiliPlus/plugin/pl_player/models/heart_beat_type.dart';
import 'package:PiliPlus/plugin/pl_player/models/play_repeat.dart';
import 'package:PiliPlus/plugin/pl_player/models/play_status.dart';
import 'package:PiliPlus/plugin/pl_player/models/speed_lock_hint.dart';
import 'package:PiliPlus/plugin/pl_player/models/video_fit_type.dart';
import 'package:PiliPlus/plugin/pl_player/utils/danmaku_options.dart';
import 'package:PiliPlus/plugin/pl_player/utils/fullscreen.dart';
import 'package:PiliPlus/services/gpu/gpu_device_manager.dart';
import 'package:PiliPlus/services/multitask_window_manager.dart';
import 'package:PiliPlus/services/playback_device_manager.dart';
import 'package:PiliPlus/services/service_locator.dart';
import 'package:PiliPlus/services/shutdown_timer_service.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/android/android_helper.dart';
import 'package:PiliPlus/utils/android/bindings.g.dart';
import 'package:PiliPlus/utils/asset_utils.dart';
import 'package:PiliPlus/utils/desktop/window_controller.dart';
import 'package:PiliPlus/utils/device_utils.dart';
import 'package:PiliPlus/utils/duration_utils.dart';
import 'package:PiliPlus/utils/extension/box_ext.dart';
import 'package:PiliPlus/utils/extension/native_geometry_ext.dart';
import 'package:PiliPlus/utils/extension/num_ext.dart';
import 'package:PiliPlus/utils/feed_back.dart';
import 'package:PiliPlus/utils/image_utils.dart';
import 'package:PiliPlus/utils/ios/pip_helper.dart';
import 'package:PiliPlus/utils/page_utils.dart';
import 'package:PiliPlus/utils/path_utils.dart';
import 'package:PiliPlus/utils/platform_utils.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:PiliPlus/utils/utils.dart';
import 'package:archive/archive.dart' show getCrc32;
import 'package:canvas_danmaku/canvas_danmaku.dart';
import 'package:easy_debounce/easy_throttle.dart';
import 'package:flutter/foundation.dart' show kDebugMode, visibleForTesting;
import 'package:flutter/services.dart'
    show DeviceOrientation, HapticFeedback, KeyDownEvent;
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:flutter_volume_controller/flutter_volume_controller.dart';
import 'package:get/get.dart';
import 'package:hive_ce/hive.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:native_device_orientation/native_device_orientation.dart';
import 'package:nativeapi/nativeapi.dart' as nativeapi show Size, Rectangle;
import 'package:path/path.dart' as path;
import 'package:screen_brightness_platform_interface/screen_brightness_platform_interface.dart';
import 'package:wakelock_plus/wakelock_plus.dart';
import 'package:window_manager/window_manager.dart';

typedef PlayCallback = Future<void>? Function();
typedef PlayOwner = ({String tag, Type? type});

class PlPlayerController with BlockConfigMixin, AudioNormalizationMixin {
  Player? _videoPlayerController;
  final Rxn<VideoController> rxVideoController = Rxn<VideoController>();

  static PlPlayerController? _instance;
  static final Rx<PlayOwner?> rxPlayOwner = Rx<PlayOwner?>(null);

  PlayerStatus playerStatus = .paused;

  final Rx<DataStatus> dataStatus = Rx(.none);

  Duration? seekToPos;
  bool hasToasted = false;
  final RxBool isSeeking = false.obs;

  final RxInt position = RxInt(0);
  final RxInt seekPosition = RxInt(0);
  int get progress =>
      isSeeking.value && hoverDx == null ? seekPosition.value : position.value;

  int get positionInMilliseconds =>
      videoPlayerController?.state.position.inMilliseconds ?? 0;

  final RxInt buffered = RxInt(0);

  final RxInt duration = RxInt(0);

  int durationInMilliseconds = 0;

  void updateDuration(Duration value) {
    duration.value = value.inSeconds;
    durationInMilliseconds = value.inMilliseconds;
  }

  int _playerCount = 0;
  bool isWindowInstance;

  late double lastPlaybackSpeed;
  final RxDouble _playbackSpeed = Pref.playSpeedDefault.obs;
  late final RxDouble _longPressSpeed = Pref.longPressSpeedDefault.obs;

  final RxDouble volume = RxDouble(
    PlatformUtils.isDesktop ? Pref.desktopVolume : 1.0,
  );
  final setSystemBrightness = Pref.setSystemBrightness;

  final RxDouble brightness = (-1.0).obs;

  final RxBool showControls = false.obs;

  final RxBool showBrightnessStatus = false.obs;

  final RxBool longPressStatus = false.obs;

  final RxBool isSpeedLocked = false.obs;

  final RxDouble swipeUpLockProgress = 0.0.obs;

  final RxBool isSwipeUpReadyToLock = false.obs;

  late final bool enableSwipeUpSpeedLock = Pref.enableSwipeUpSpeedLock;

  SpeedLockHintState get speedLockHintState {
    if (isSpeedLocked.value) {
      return SpeedLockHintState(
        phase: SpeedLockPhase.locked,
        speed: playbackSpeed,
        progress: 1.0,
      );
    }
    if (longPressStatus.value && enableSwipeUpSpeedLock) {
      if (isSwipeUpReadyToLock.value) {
        return SpeedLockHintState(
          phase: SpeedLockPhase.readyToLock,
          speed: playbackSpeed,
          progress: 1.0,
        );
      }
      return SpeedLockHintState(
        phase: SpeedLockPhase.swipingUp,
        speed: playbackSpeed,
        progress: swipeUpLockProgress.value,
      );
    }
    return SpeedLockHintState.inactiveState;
  }

  final RxBool controlsLock = false.obs;

  final RxBool isFullScreen = false.obs;
  bool isLive = false;

  bool _isVertical = false;

  final Rx<VideoFitType> videoFit = Rx(.contain);

  late final RxBool continuePlayInBackground =
      Pref.continuePlayInBackground.obs;

  bool _autoPlay = false;

  // 记录历史记录
  int? _aid;
  String? _bvid;
  int? cid;
  int? _epid;
  int? _seasonId;
  int? _pgcType;
  VideoType _videoType = VideoType.ugc;
  int _heartDuration = 0;
  int? width;
  int? height;

  late final tryLook = !Accounts.get(AccountType.video).isLogin && Pref.p1080;

  late DataSource dataSource;
  bool _hasDataSource = false;

  Timer? _timer;

  Box setting = GStorage.setting;

  // final Durations durations;

  int? get aid => _aid;
  String? get bvidOrNull => _bvid;
  int? get epId => _epid;
  int? get seasonId => _seasonId;
  int? get pgcType => _pgcType;
  VideoType get videoType => _videoType;
  int get activeRefCount => _playerCount;

  String get bvid => _bvid!;

  /// 视频播放速度
  double get playbackSpeed => _playbackSpeed.value;

  // 长按倍速
  double get longPressSpeed => _longPressSpeed.value;

  /// [videoPlayerController] instance of Player
  Player? get videoPlayerController => _videoPlayerController;

  /// [videoController] instance of Player
  VideoController? get videoController => rxVideoController.value;

  bool isMuted = false;

  /// 听视频
  late final RxBool onlyPlayAudio = false.obs;

  /// 镜像与旋转
  late final RxBool flipX = false.obs;

  late final RxBool flipY = false.obs;

  late final RxInt videoRotation = 0.obs;

  final RxBool isBuffering = true.obs;

  /// 全屏方向
  // ignore: unnecessary_getters_setters
  bool get isVertical => _isVertical;

  set isVertical(bool value) {
    _isVertical = value;
  }

  /// 弹幕开关
  late final RxBool enableShowDanmaku = Pref.enableShowDanmaku.obs;
  late final RxBool enableShowLiveDanmaku = Pref.enableShowLiveDanmaku.obs;
  RxBool get enableShowDanmakuAdaptive =>
      isLive ? enableShowLiveDanmaku : enableShowDanmaku;

  late final bool autoPiP = Pref.autoPiP;
  bool get isPipMode =>
      (Platform.isAndroid && AndroidHelper.isPipMode) ||
      (Platform.isIOS && IOSPipHelper.isActive) ||
      (PlatformUtils.isDesktop && isDesktopPip);
  static final _desktopPip = false.obs;
  static bool get desktopPipActive => _desktopPip.value;
  bool get isDesktopPip => desktopPipActive;
  bool _wasPinnedBeforePip = false;
  nativeapi.Size? _minimumSizeBeforePip;
  bool _wasMaximizedBeforePip = false;
  nativeapi.Rectangle? _lastWindowBounds;
  static nativeapi.Rectangle? _lastPipBounds;

  nativeapi.Rectangle _adjustPipBounds(
    nativeapi.Rectangle lastRect,
    nativeapi.Size size,
    double aspectRatio,
    nativeapi.Size minimumSize,
  ) {
    final safeRatio = aspectRatio.isFinite && aspectRatio > 0
        ? aspectRatio.clamp(0.4, 2.5)
        : 16 / 9;
    final lastSize = lastRect.size;
    final lastOrientation = lastSize.orientation;
    final orientation = size.orientation;
    final maxH = _lastWindowBounds?.size.height ?? 900.0;

    double targetW;
    double targetH;
    if (lastOrientation != orientation) {
      switch (orientation) {
        case .portrait:
          if (lastSize.width > size.height) {
            targetH = min(lastSize.width, maxH);
            targetW = targetH * safeRatio;
          } else {
            targetH = size.height;
            targetW = size.width;
          }
        case .landscape:
          if (lastSize.height > size.width) {
            targetW = lastSize.height;
            targetH = targetW / safeRatio;
          } else {
            targetH = size.height;
            targetW = size.width;
          }
      }
    } else {
      targetW = max(lastSize.width, minimumSize.width);
      targetH = targetW / safeRatio;
    }

    if (targetW < minimumSize.width) {
      targetW = minimumSize.width;
      targetH = targetW / safeRatio;
    }
    if (targetH < minimumSize.height) {
      targetH = minimumSize.height;
      targetW = targetH * safeRatio;
    }

    return _lastPipBounds = nativeapi.Rectangle(
      x: lastRect.x,
      y: lastRect.y,
      width: targetW,
      height: targetH,
    );
  }

  bool updatePipBounds(Window window) {
    if (isDesktopPip) {
      _lastPipBounds = window.bounds;
      return true;
    }
    return false;
  }

  late final showWindowTitleBar = Pref.showWindowTitleBar;
  late final RxBool isAlwaysOnTop = false.obs;
  void setAlwaysOnTop(bool value, {Window? window}) {
    window ??= WindowController.instance.window;
    if (window == null) return;

    isAlwaysOnTop.value = value;
    window.isAlwaysOnTop = value;
  }

  void exitDesktopPip() {
    final window = WindowController.instance.window;
    if (!isDesktopPip || window == null) return;

    _desktopPip.value = false;
    if (showWindowTitleBar) window.titleBarStyle = .normal;
    window.aspectRatio = 0;
    window.minimumSize = _minimumSizeBeforePip ?? DeviceUtils.desktopMinSize;
    if (_wasMaximizedBeforePip) {
      _wasMaximizedBeforePip = false;
      if (_lastWindowBounds != null) {
        window.bounds = _lastWindowBounds!;
      }
      window.maximize();
    } else if (_lastWindowBounds != null) {
      window.bounds = _lastWindowBounds!;
    }
    setAlwaysOnTop(_wasPinnedBeforePip, window: window);
  }

  Future<void> enterDesktopPip() async {
    final window = WindowController.instance.window;
    if (window == null || isDesktopPip) return;

    if (isFullScreen.value) {
      await triggerFullScreen(status: false);
      if (_isDisposed) return;
    }

    _wasPinnedBeforePip = window.isAlwaysOnTop;
    _minimumSizeBeforePip = window.minimumSize;
    _wasMaximizedBeforePip = window.isMaximized;
    if (_wasMaximizedBeforePip) {
      window.unmaximize();
    }

    _desktopPip.value = true;
    _lastWindowBounds = window.bounds;

    if (showWindowTitleBar) window.titleBarStyle = .hidden;

    const shortSide = 300.0;
    const minShortSide = 180.0;
    final nativeapi.Size size;
    final nativeapi.Size minimumSize;
    final state = videoPlayerController?.state;
    int width = state?.width ?? 0;
    int height = state?.height ?? 0;
    if (width <= 0)
      width = (this.width != null && this.width! > 0) ? this.width! : 16;
    if (height <= 0)
      height = (this.height != null && this.height! > 0) ? this.height! : 9;
    final aspectRatio = (width / height).clamp(0.4, 2.5);
    if (height > width) {
      size = nativeapi.Size(width: shortSide, height: shortSide / aspectRatio);
      minimumSize = nativeapi.Size(
        width: minShortSide,
        height: minShortSide / aspectRatio,
      );
    } else {
      size = nativeapi.Size(width: shortSide * aspectRatio, height: shortSide);
      minimumSize = nativeapi.Size(
        width: minShortSide * aspectRatio,
        height: minShortSide,
      );
    }

    window.minimumSize = minimumSize;
    setAlwaysOnTop(true, window: window);
    if (_lastPipBounds != null) {
      window.bounds = _adjustPipBounds(
        _lastPipBounds!,
        size,
        aspectRatio,
        minimumSize,
      );
    } else {
      window.contentSize = size;
    }
    window.aspectRatio = aspectRatio;
  }

  void toggleDesktopPip() {
    if (isDesktopPip) {
      exitDesktopPip();
    } else {
      enterDesktopPip();
    }
  }

  late bool _isAutoEnterPip = false;
  bool get isAutoEnterPip => _isAutoEnterPip;

  static bool get _isCurrVideoPage {
    final routing = Get.routing;
    if (routing.route is! GetPageRoute) {
      return false;
    }
    return _isVideoPage(routing.current);
  }

  static bool _isVideoPage(String routeName) {
    return routeName == '/videoV' || routeName == '/liveRoom';
  }

  void enterPip({bool autoEnter = false}) {
    if (videoPlayerController case NativePlayer(:final state)) {
      if (Platform.isIOS) {
        if (videoController?.id.value case final textureId?) {
          IOSPipHelper.enter(
            textureId,
            width: state.width == 0 ? width : state.width,
            height: state.height == 0 ? height : state.height,
            autoEnter: autoEnter,
            state: _iosPipState(state),
          );
        }
        return;
      }
      PageUtils.enterPip(
        autoEnter: autoEnter,
        width: state.width == 0 ? width : state.width,
        height: state.height == 0 ? height : state.height,
        isLive: isLive,
        isPlaying: playerStatus.isPlaying,
      );
    }
  }

  void _disableAutoEnterPip() {
    if (_isAutoEnterPip) {
      if (Platform.isIOS) {
        IOSPipHelper.disableAutoEnter();
      } else {
        PiliAndroidHelper.disableAutoEnterPip();
      }
    }
  }

  Map<String, Object> _iosPipState(PlayerState state, [Duration? position]) {
    return {
      'isPlaying': playerStatus.isPlaying,
      'isBuffering': isBuffering.value,
      'isLive': isLive,
      'position': (position ?? state.position).inMilliseconds,
      'duration': durationInMilliseconds,
      'speed': state.rate,
    };
  }

  void _updateIOSPip([Duration? position]) {
    if (Platform.isIOS && IOSPipHelper.needsUpdate) {
      if (_videoPlayerController case final player?) {
        IOSPipHelper.update(_iosPipState(player.state, position));
      }
    }
  }

  // 弹幕相关配置
  late final enableTapDm = Pref.enableTapDm;
  late final enableTwoFingerDoubleTapDm =
      PlatformUtils.isMobile && Pref.enableTwoFingerDoubleTapDm;
  late RuleFilter filters = Pref.danmakuFilterRule;
  // 关联弹幕控制器
  DanmakuController<DanmakuExtra>? danmakuController;
  bool showDanmaku = true;
  Set<int> dmState = <int>{};
  late final mergeDanmaku = Pref.mergeDanmaku;
  late final String midHash = getCrc32(
    ascii.encode(Accounts.main.mid.toString()),
    0,
  ).toRadixString(16);
  late final RxDouble danmakuOpacity = Pref.danmakuOpacity.obs;

  late List<double> speedList = Pref.speedList;
  late bool enableAutoLongPressSpeed = Pref.enableAutoLongPressSpeed;
  late final showControlDuration = Pref.enableLongShowControl
      ? const Duration(seconds: 30)
      : const Duration(seconds: 3);
  // 字幕
  late double subtitleFontScale = Pref.subtitleFontScale;
  late double subtitleFontScaleFS = Pref.subtitleFontScaleFS;
  late int subtitlePaddingH = Pref.subtitlePaddingH;
  int? tmpSubtitlePaddingB;
  late int subtitlePaddingB = Pref.subtitlePaddingB;
  late double subtitleBgOpacity = Pref.subtitleBgOpacity;
  final bool showVipDanmaku = Pref.showVipDanmaku; // loop unswitching
  late double subtitleStrokeWidth = Pref.subtitleStrokeWidth;
  late int subtitleFontWeight = Pref.subtitleFontWeight;

  // settings
  late final showFSActionItem = Pref.showFSActionItem;
  late final enableShrinkVideoSize = Pref.enableShrinkVideoSize;
  late final darkVideoPage = Pref.darkVideoPage;
  late final enableSlideVolumeBrightness = Pref.enableSlideVolumeBrightness;
  late final enableSlideFS = Pref.enableSlideFS;
  late final enableScrollVolume = Pref.enableScrollVolume;
  late final enableDragSubtitle = Pref.enableDragSubtitle;
  late final forwardInSeconds = Pref.forwardFastDuration;
  late final backwardInSeconds = Pref.backwardFastDuration;
  late final forwardDuration = Duration(
    seconds: forwardInSeconds,
  );
  late final backwardDuration = Duration(
    seconds: backwardInSeconds,
  );
  Duration get fastForBackwardDuration => forwardDuration;

  late final horizontalSeasonPanel = Pref.horizontalSeasonPanel;
  late final preInitPlayer = Pref.preInitPlayer;
  late final showRelatedVideo = Pref.showRelatedVideo;
  late final showVideoReply = Pref.showVideoReply;
  late final showBangumiReply = Pref.showBangumiReply;
  late final reverseFromFirst = Pref.reverseFromFirst;
  late final horizontalPreview = Pref.horizontalPreview;
  late final showDmChart = Pref.showDmChart;
  late final showViewPoints = Pref.showViewPoints;
  late final showFsScreenshotBtn = Pref.showFsScreenshotBtn;
  late final showFsLockBtn = Pref.showFsLockBtn;
  late final keyboardControl = Pref.keyboardControl;
  late final uiScale = Pref.uiScale;

  late final bool autoEnterFullScreen = Pref.autoEnterFullScreen;
  late final bool autoExitFullscreen = Pref.autoExitFullscreen;
  late final bool autoPlayEnable = Pref.autoPlayEnable;
  late final bool enableVerticalExpand = Pref.enableVerticalExpand;
  late final bool enableLandscapeAutoFullscreen =
      Pref.enableLandscapeAutoFullscreen;
  late final bool pipNoDanmaku = Pref.pipNoDanmaku;

  late final bool tempPlayerConf = Pref.tempPlayerConf;

  late int? cacheVideoQa = PlatformUtils.isMobile || Platform.isLinux
      ? null
      : Pref.defaultVideoQa;
  late int cacheAudioQa = Pref.defaultAudioQa;
  bool enableHeart = true;
  late final bool enableHDR = Platform.isAndroid && Pref.enableHDR;

  bool? _canHDR;
  String? get hwdec => enableHDR && _canHDR == true
      ? 'mediacodec,auto'
      : (Pref.enableHA ? Pref.hardwareDecoding : null);
  String get vo =>
      enableHDR && _canHDR == true ? 'mediacodec_embed,gpu' : Pref.videoOutput;

  late final progressType = Pref.btmProgressBehavior;
  late final enableQuickDouble = Pref.enableQuickDouble;
  late final liveDoubleTapPause = Pref.liveDoubleTapPause;
  late final fullScreenGestureReverse = Pref.fullScreenGestureReverse;

  late final isRelative = Pref.useRelativeSlide;
  late final offset = isRelative
      ? Pref.sliderDuration / 100
      : Pref.sliderDuration * 1000;

  num get sliderScale => isRelative ? durationInMilliseconds * offset : offset;

  // 播放顺序相关
  late PlayRepeat playRepeat = Pref.playRepeat;

  TextStyle get subTitleStyle => TextStyle(
    height: 1.5,
    fontSize:
        16 * (isFullScreen.value ? subtitleFontScaleFS : subtitleFontScale),
    letterSpacing: 0.1,
    wordSpacing: 0.1,
    color: Colors.white,
    fontWeight: FontWeight.values[subtitleFontWeight],
    backgroundColor: subtitleBgOpacity == 0
        ? null
        : Colors.black.withValues(alpha: subtitleBgOpacity),
  );

  late final Rx<SubtitleViewConfiguration> subtitleConfig = getSubConfig.obs;

  SubtitleViewConfiguration get getSubConfig {
    final subTitleStyle = this.subTitleStyle;
    return SubtitleViewConfiguration(
      style: subTitleStyle,
      strokeStyle: subtitleBgOpacity == 0
          ? subTitleStyle.copyWith(
              color: null,
              background: null,
              backgroundColor: null,
              foreground: Paint()
                ..color = Colors.black
                ..style = PaintingStyle.stroke
                ..strokeWidth = subtitleStrokeWidth,
            )
          : null,
      padding: EdgeInsets.only(
        left: subtitlePaddingH.toDouble(),
        right: subtitlePaddingH.toDouble(),
        bottom: subtitlePaddingB.toDouble(),
      ),
      textScaleFactor: 1,
    );
  }

  void updateSubtitleStyle() {
    subtitleConfig.value = getSubConfig;
  }

  void onUpdatePadding(EdgeInsets padding) {
    tmpSubtitlePaddingB = null;
    subtitlePaddingB = padding.bottom.round().clamp(0, 200);
    updateSubtitleStyle();
    putSubtitleSettings();
  }

  static PlPlayerController? get instance => _instance;

  static bool instanceExists() {
    return _instance != null;
  }

  static void setPlayCallBack(
    PlayCallback? playCallBack, {
    PlayOwner? playOwner,
  }) {
    _playCallBack = playCallBack;
    _playOwner = playOwner;
    rxPlayOwner.value = playOwner;
  }

  static PlayOwner? _playOwner;
  static PlayOwner? get playOwner => _playOwner;
  static PlayCallback? _playCallBack;

  static Future<void>? playIfExists() {
    return _playCallBack?.call();
  }

  // try to get PlayerStatus
  static PlayerStatus? getPlayerStatusIfExists() {
    return _instance?.playerStatus;
  }

  static Future<void>? pauseIfExists({
    bool notify = true,
    bool isInterrupt = false,
  }) {
    if (_instance?.playerStatus.isPlaying ?? false) {
      return _instance?.pause(notify: notify, isInterrupt: isInterrupt);
    }
    return null;
  }

  static Future<void>? seekToIfExists(Duration position) {
    return _instance?.seekTo(position);
  }

  static double? getVolumeIfExists() {
    return _instance?.volume.value;
  }

  static Future<void>? setVolumeIfExists(
    double volumeNew, {
    bool showIndicator = true,
  }) {
    return _instance?.setVolume(volumeNew, showIndicator: showIndicator);
  }

  Box video = GStorage.video;

  bool visible = true;

  DeviceOrientation? _orientation;
  bool _initialOrientationHandled = false;
  late final checkIsAutoRotate = Platform.isAndroid && mode != .gravity;
  StreamSubscription<OrientationParams>? _orientationListener;

  void _stopOrientationListener() {
    _orientationListener?.cancel();
    _orientationListener = null;
  }

  void _onOrientationChanged(OrientationParams param) {
    _orientation = param.orientation;
    if (mode == .none) return;
    if (Platform.isIOS && !visible) return;
    if (controlsLock.value) return;
    final orientation = param.orientation;
    if (!_initialOrientationHandled) {
      _initialOrientationHandled = true;
      if (horizontalScreen &&
          enableLandscapeAutoFullscreen &&
          (orientation == .landscapeLeft || orientation == .landscapeRight)) {
        return;
      }
    }
    final isFullScreen = this.isFullScreen.value;
    if (checkIsAutoRotate &&
        param.isAutoRotate != true &&
        (!isFullScreen ||
            _isVertical ||
            orientation == .portraitUp ||
            orientation == .portraitDown)) {
      return;
    }
    switch (orientation) {
      case .portraitUp:
        if (!_isVertical &&
            isFullScreen &&
            (!horizontalScreen || enableLandscapeAutoFullscreen)) {
          if (!isManualFS) {
            triggerFullScreen(status: false, orientation: orientation);
          }
        } else {
          portraitUpMode();
        }
      case .portraitDown:
        if (!horizontalScreen) return;
        portraitDownMode();
      case .landscapeLeft:
        if ((!horizontalScreen || enableLandscapeAutoFullscreen) &&
            !isFullScreen) {
          triggerFullScreen(orientation: orientation, isManualFS: false);
        } else {
          landscapeLeftMode();
        }
      case .landscapeRight:
        if ((!horizontalScreen || enableLandscapeAutoFullscreen) &&
            !isFullScreen) {
          triggerFullScreen(orientation: orientation, isManualFS: false);
        } else {
          landscapeRightMode();
        }
    }
  }

  // 添加一个私有构造函数
  PlPlayerController._({this.isWindowInstance = false}) {
    lastPlaybackSpeed = _playbackSpeed.value;
    _speedCoordinator = PlaybackSpeedCoordinator(
      initialSpeed: _playbackSpeed.value,
    );
    if (PlatformUtils.isMobile && !DeviceUtils.isChromeOS) {
      _orientationListener = NativeDeviceOrientationPlatform.instance
          .onOrientationChanged(
            checkIsAutoRotate: checkIsAutoRotate,
            angleDegrees: Platform.isAndroid ? Pref.angleDegrees : null,
          )
          .listen(_onOrientationChanged);
    }

    if (!Accounts.heartbeat.isLogin || Pref.historyPause) {
      enableHeart = false;
    }

    if (!isWindowInstance) {
      if (Platform.isAndroid && autoPiP) {
        if (DeviceUtils.sdkInt < 31) {
          final func = Runnable.implement($Runnable(run: _onUserLeaveHint));
          AndroidHelper$ToDart.onUserLeaveHint = func;
          func.release();
        } else {
          _isAutoEnterPip = true;
        }
      } else if (Platform.isIOS && autoPiP && IOSPipHelper.isAvailable) {
        _isAutoEnterPip = true;
      }
    }
  }

  void _onUserLeaveHint() {
    if (!playerStatus.isPlaying || !_isCurrVideoPage) return;
    final manager = MultitaskWindowManager.maybeInstance;
    if (manager != null) {
      // System PiP requests are asynchronous. Verify the native callback and
      // create the in-app video window when Android rejects the transition.
      unawaited(
        manager.triggerPipWithAutoFallback(playerController: this),
      );
    } else {
      enterPip();
    }
  }

  // 获取实例 传参
  static PlPlayerController getInstance({bool isLive = false}) {
    // 如果实例尚未创建，则创建一个新实例
    return (_instance ??= PlPlayerController._())
      ..isLive = isLive
      .._playerCount += 1;
  }

  /// Creates an isolated controller dedicated to an embedded floating window
  /// without contending with the foreground singleton [_instance].
  static PlPlayerController createWindowInstance({bool isLive = false}) {
    return PlPlayerController._(isWindowInstance: true)
      ..isLive = isLive
      .._playerCount = 1;
  }

  /// Picks an isolated window instance when mounted inside a floating mini-window,
  /// otherwise reuses/creates the foreground singleton.
  static PlPlayerController getOrCreateForScope({bool isLive = false}) {
    if (RouteScope.isIsolatedPlayer()) {
      return createWindowInstance(isLive: isLive);
    }
    return getInstance(isLive: isLive);
  }

  bool _processing = false;
  bool get processing => _processing;

  // offline
  bool get isFileSource => _hasDataSource && dataSource is FileSource;

  // 初始化资源
  Future<void> setDataSource(
    DataSource dataSource, {
    bool isLive = false,
    bool autoplay = true,
    // 初始化播放位置
    Duration? seekTo,
    // 初始化播放速度
    double speed = 1.0,
    int? width,
    int? height,
    Duration? duration,
    // 方向
    bool? isVertical,
    // 记录历史记录
    int? aid,
    String? bvid,
    int? cid,
    int? epid,
    int? seasonId,
    int? pgcType,
    VideoType? videoType,
    VoidCallback? onInit,
    Volume? volume,
    bool autoFullScreenFlag = false,
    bool? canHDR,
    int? rotate,
    bool keepPreviousFrame = true,
    bool pauseBeforeReplace = false,
  }) async {
    try {
      _processing = true;
      final isSameMedia =
          (cid != null &&
              cid == this.cid &&
              _aid == aid &&
              isLive == this.isLive) ||
          (isLive && this.isLive && bvid != null && bvid == _bvid);
      if (!isSameMedia) {
        flipX.value = false;
        flipY.value = false;
        videoRotation.value = (rotate ?? 0) % 360;
      } else if (rotate != null) {
        videoRotation.value = rotate % 360;
      }
      this.isLive = isLive;
      _videoType = videoType ?? VideoType.ugc;
      this.width = width;
      this.height = height;
      this.dataSource = dataSource;
      _hasDataSource = true;
      _autoPlay = autoplay;
      // 初始化数据加载状态
      dataStatus.value = DataStatus.loading;
      // 初始化全屏方向
      _isVertical = isVertical ?? false;
      _aid = aid;
      _bvid = bvid;
      this.cid = cid;
      _epid = epid;
      _seasonId = seasonId;
      _pgcType = pgcType;
      _canHDR = canHDR;
      if (!tempPlayerConf) {
        superResolutionType.value = isAnim
            ? Pref.superResolutionType
            : (Pref.superResolutionType == SuperResolutionType.cas
                  ? SuperResolutionType.cas
                  : SuperResolutionType.disable);
      }

      if (showSeekPreview) {
        _clearPreview();
      }
      cancelLongPressTimer();
      if (longPressStatus.value) {
        await setLongPressStatus(false);
      }
      final existingPlayer = _videoPlayerController;
      final canReplaceSeamlessly =
          !pauseBeforeReplace &&
          !_needReinitPlayer &&
          existingPlayer != null &&
          existingPlayer.current.isNotEmpty;
      if (!canReplaceSeamlessly &&
          existingPlayer != null &&
          existingPlayer.state.playing) {
        await pause(notify: false);
      }

      if (_playerCount == 0) {
        return;
      }
      // 配置Player 音轨、字幕等等 (画面旋转统一由 Widget RotatedBox 跨端无损渲染，避免硬件解码丢帧或宽高失配)
      await _createVideoController(
        dataSource,
        seekTo,
        volume,
        null,
        keepPreviousFrame: isSameMedia ? keepPreviousFrame : false,
      );

      if (_playerCount == 0) {
        _removeListeners();
        _lastShaderPlayer = null;
        _lastAppliedShaderType = null;
        _videoPlayerController?.dispose();
        _videoPlayerController = null;
        rxVideoController.value = null;
        return;
      }

      updateDuration(duration ?? _videoPlayerController!.state.duration);
      position.value = buffered.value = seekTo?.inSeconds ?? 0;

      dataStatus.value = .loaded;

      if (autoFullScreenFlag && autoEnterFullScreen) {
        triggerFullScreen(status: true);
      }

      await _initializePlayer();
      onInit?.call();
    } catch (err, stackTrace) {
      dataStatus.value = DataStatus.error;
      if (kDebugMode) {
        debugPrint(stackTrace.toString());
        debugPrint('plPlayer err:  $err');
      }
    } finally {
      _processing = false;
    }
  }

  String? shadersDirPath;
  Future<String> get copyShadersToExternalDirectory async {
    if (shadersDirPath != null) {
      return shadersDirPath!;
    }

    return shadersDirPath = await AssetUtils.getOrCopy(
      'assets/shaders',
      Assets.mpvAnime4KShaders
          .followedBy(Assets.mpvAnime4KShadersLite)
          .followedBy(Assets.mpvCasShader),
      path.join(appSupportDirPath, 'anime_shaders'),
    );
  }

  bool get isAnim => _pgcType == 1 || _pgcType == 4;
  late final Rx<SuperResolutionType> superResolutionType =
      (isAnim || Pref.superResolutionType == SuperResolutionType.cas
              ? Pref.superResolutionType
              : SuperResolutionType.disable)
          .obs;
  NativePlayer? _lastShaderPlayer;
  SuperResolutionType? _lastAppliedShaderType;

  Future<void> setShader([SuperResolutionType? type, NativePlayer? pp]) async {
    if (type == null) {
      type = superResolutionType.value;
    } else {
      superResolutionType.value = type;
      if (!tempPlayerConf &&
          (isAnim ||
              type == SuperResolutionType.cas ||
              type == SuperResolutionType.disable)) {
        setting.put(SettingBoxKey.superResolutionType, type.index);
      }
    }
    final targetPlayer = pp ?? _videoPlayerController;
    if (targetPlayer == null) return;
    if (identical(_lastShaderPlayer, targetPlayer) &&
        _lastAppliedShaderType == type) {
      return;
    }
    switch (type) {
      case SuperResolutionType.disable:
        await targetPlayer.command(const [
          'change-list',
          'glsl-shaders',
          'clr',
          '',
        ]);
      case SuperResolutionType.efficiency:
        await targetPlayer.command([
          'change-list',
          'glsl-shaders',
          'set',
          PathUtils.buildShadersAbsolutePath(
            await copyShadersToExternalDirectory,
            Assets.mpvAnime4KShadersLite,
          ),
        ]);
      case SuperResolutionType.quality:
        await targetPlayer.command([
          'change-list',
          'glsl-shaders',
          'set',
          PathUtils.buildShadersAbsolutePath(
            await copyShadersToExternalDirectory,
            Assets.mpvAnime4KShaders,
          ),
        ]);
      case SuperResolutionType.cas:
        await targetPlayer.command([
          'change-list',
          'glsl-shaders',
          'set',
          PathUtils.buildShadersAbsolutePath(
            await copyShadersToExternalDirectory,
            Assets.mpvCasShader,
          ),
        ]);
    }
    _lastShaderPlayer = targetPlayer;
    _lastAppliedShaderType = type;
  }

  bool _needReinitPlayer = false;
  bool get needReinitPlayer => _needReinitPlayer;
  String? _initGpuAdapter;
  bool? _initD3d11Flip;

  Future<void> applyGpuSettings() async {
    await GpuDeviceManager.instance.probeAdapters();
    final player = _videoPlayerController;
    if (player == null) return;
    if (_playerCount == 0) {
      _removeListeners();
      _lastShaderPlayer = null;
      _lastAppliedShaderType = null;
      _videoPlayerController = null;
      rxVideoController.value = null;
      await player.dispose();
      return;
    }
    try {
      final adapter = GpuDeviceManager.instance.getEffectiveGpuAdapter();
      final flip = Pref.d3d11FlipModel;
      final backendChanged =
          (Platform.isWindows &&
              (adapter != _initGpuAdapter || flip != _initD3d11Flip)) ||
          (Platform.isLinux && adapter != _initGpuAdapter);
      if (backendChanged) {
        // Defer GPU adapter / flip model rebinding to next playback instead of
        // mutating d3d11-adapter/d3d11-flip on a live ANGLE surface.
        _needReinitPlayer = true;
      }
      if (PlatformUtils.isDesktop) {
        player.setProperty(
          'demuxer-max-bytes',
          (isLive
                  ? _resolvedLiveDemuxerMaxBytes(liveBuffer)
                  : _resolvedDemuxerMaxBytes())
              .toString(),
        );
      }
    } catch (_) {}
  }

  Future<Player> _initPlayer() async {
    assert(_videoPlayerController == null);
    if (PlatformUtils.isDesktop) {
      await GpuDeviceManager.instance.probeAdapters();
    }
    final effectiveGpu = GpuDeviceManager.instance.getEffectiveGpuAdapter();
    final d3d11Flip = Pref.d3d11FlipModel;
    _initGpuAdapter = effectiveGpu;
    _initD3d11Flip = d3d11Flip;
    final lavcThreads = Platform.numberOfProcessors
        .clamp(2, PlatformUtils.isMobile ? 4 : 8)
        .toString();
    final opt = {
      'video-sync': Pref.videoSync,
      if (Platform.isAndroid) 'ao': Pref.audioOutput,
      'audio-pitch-correction': 'yes',
      'demuxer-donate-buffer': 'no',
      'demuxer-hysteresis-secs': '0',
      'cache-pause-initial': 'no',
      'cache-pause-wait': '0.4',
      'framedrop': 'vo',
      'hr-seek-framedrop': 'yes',
      'mc': '0.5',
      'vd-lavc-threads': lavcThreads,
      'target-colorspace-hint':
          (Platform.isAndroid && enableHDR && _canHDR == true) ? 'yes' : 'no',
      if (PlatformUtils.isDesktop) ...{
        'scale': 'bilinear',
        'cscale': 'bilinear',
        'dscale': 'bilinear',
        'correct-downscaling': 'no',
        'linear-downscaling': 'no',
        'sigmoid-upscaling': 'no',
        'hdr-compute-peak': 'no',
        'allow-delayed-peak-detect': 'yes',
        'demuxer-max-bytes': _resolvedDemuxerMaxBytes().toString(),
        'demuxer-max-back-bytes': '33554432',
      },
      if (Platform.isWindows) ...{
        if (effectiveGpu != null && effectiveGpu.isNotEmpty) ...{
          'd3d11-adapter': effectiveGpu,
          'vulkan-device': effectiveGpu,
        },
        'd3d11-flip': d3d11Flip ? 'yes' : 'no',
        'd3d11-exclusive-fs': 'no',
      },
      if (Platform.isLinux) ...{
        if (effectiveGpu != null && effectiveGpu.isNotEmpty)
          'vulkan-device': effectiveGpu,
      },
    };
    final autosync = Pref.autosync;
    if (autosync != '0') {
      opt['autosync'] = autosync;
    }

    final player = await Player.create(
      configuration: PlayerConfiguration(
        logLevel: kDebugMode ? .warn : .error,
        options: opt,
      ),
    );

    // >100% 的音量走 af 增益+限幅，避免直接放大 mpv volume 导致削波
    await setVolumeCapped(
      player,
      PlatformUtils.isMobile ? Pref.playerVolume / 100 : volume.value,
    );

    assert(rxVideoController.value == null);

    rxVideoController.value = await VideoController.create(
      player,
      configuration: VideoControllerConfiguration(
        enableHardwareAcceleration: hwdec != null,
        androidAttachSurfaceAfterVideoParameters: true,
        vo: vo.isEmpty ? null : vo,
        hwdec: hwdec,
      ),
    );

    if (Platform.isAndroid) {
      // Avoid sizing the surface using mpv's idle window between media loads.
      player.setProperty('force-window', 'no');
    }

    player.setMediaHeader(userAgent: BrowserUa.pc, referer: HttpString.baseUrl);

    _startListeners(player);

    unawaited(
      PlaybackDeviceManager.instance.applyPreferredOnInit(
        player,
        plPlayerController: this,
      ),
    );

    return player;
  }

  Map<String, String> get buffer => Pref.initBuffer(_playbackSpeed.value);

  int _resolvedDemuxerMaxBytes() =>
      GpuDeviceManager.instance.resolveDemuxerMaxBytes(
        (Pref.bufferSize.clamp(32.0, 2048.0) * 0x100000).toInt(),
      );

  int _resolvedLiveDemuxerMaxBytes(Map<String, String> liveBuf) {
    final parsed = int.tryParse(liveBuf['demuxer-max-bytes'] ?? '');
    final userBytes = parsed ?? _resolvedDemuxerMaxBytes();
    return GpuDeviceManager.instance.resolveDemuxerMaxBytes(userBytes);
  }

  Map<String, String> get liveBuffer => Pref.initLiveBuffer();

  // 配置播放器
  Future<void> _createVideoController(
    DataSource dataSource,
    Duration? seekTo,
    Volume? volume,
    int? rotate, {
    bool keepPreviousFrame = true,
  }) async {
    isBuffering.value = false;
    _heartDuration = 0;
    danmakuController?.clear();

    var player = _videoPlayerController;

    if (_needReinitPlayer && player != null) {
      _needReinitPlayer = false;
      _removeListeners();
      _lastShaderPlayer = null;
      _lastAppliedShaderType = null;
      _videoPlayerController = null;
      rxVideoController.value = null;
      await player.dispose();
      player = null;
    }

    if (player == null) {
      player = await _initPlayer();
      if (_playerCount == 0) {
        _removeListeners();
        _lastShaderPlayer = null;
        _lastAppliedShaderType = null;
        player.dispose();
        player = null;
        rxVideoController.value = null;
        return;
      }
      _videoPlayerController = player;
    }

    try {
      player.setProperty(
        'target-colorspace-hint',
        (Platform.isAndroid && enableHDR && _canHDR == true) ? 'yes' : 'no',
      );
    } catch (_) {}

    await setShader(null, player);

    final liveBuf = isLive ? liveBuffer : const <String, String>{};
    final Map<String, String> extras = {
      if (dataSource is FileSource)
        'cache': 'no'
      else if (isLive) ...{
        ...liveBuf,
        if (PlatformUtils.isDesktop)
          'demuxer-max-bytes': _resolvedLiveDemuxerMaxBytes(liveBuf).toString(),
      } else ...{
        ...buffer,
        if (PlatformUtils.isDesktop)
          'demuxer-max-bytes': _resolvedDemuxerMaxBytes().toString(),
      },
      'video-rotate': ?rotate?.toString(),
    };

    clearNormAf(player);
    String video = dataSource.videoSource;
    if (dataSource.audioSource case final audio? when (audio.isNotEmpty)) {
      if (onlyPlayAudio.value) {
        video = audio;
      } else {
        // dely_open need provide length
        video =
            ('edl://'
            '!no_chapters;'
            // '!delay_open,media_type=video;'
            '%${utf8.encode(video).length}%$video;'
            '!new_stream;!no_chapters;'
            // '!delay_open,media_type=audio;'
            '%${utf8.encode(audio).length}%$audio');
      }
    }
    audioFilterExtras(volume, map: extras);

    final isAppStream =
        dataSource.videoSource.contains('platform=android') ||
        dataSource.videoSource.contains('mobi_app=android') ||
        dataSource.videoSource.contains('build=8090300') ||
        (dataSource.audioSource?.contains('platform=android') ?? false) ||
        (dataSource.audioSource?.contains('mobi_app=android') ?? false) ||
        (dataSource.audioSource?.contains('build=8090300') ?? false);

    if (isAppStream) {
      player.setMediaHeader(
        userAgent: 'bili-universal/8090300 os/android model/22081212C mobi_app/android build/8090300 osVer/14',
        referer: '',
      );
    } else {
      player.setMediaHeader(
        userAgent: BrowserUa.pc,
        referer: HttpString.baseUrl,
      );
    }

    assert(!isLive || seekTo == null);
    await player.open(
      Media(
        video,
        start: seekTo,
        extras: extras.isEmpty ? null : extras,
      ),
      play: false,
      keepPreviousFrame: keepPreviousFrame && player.current.isNotEmpty,
    );
  }

  Future<void>? refreshPlayer() {
    if (dataSource is FileSource) {
      return null;
    }
    if (_videoPlayerController case final ctr? when (ctr.current.isNotEmpty)) {
      var media = ctr.current.last;
      if (!isLive) media = media.copyWith(start: ctr.state.position);
      return ctr.open(
        media,
        play: true,
        keepPreviousFrame: true,
      );
    }
    return null;
  }

  // 开始播放
  Future<void> _initializePlayer() async {
    if (_instance == null) return;
    // 设置倍速
    if (_videoPlayerController != null) {
      final speed = isLive ? 1.0 : playbackSpeed;
      if (_videoPlayerController!.state.rate != speed) {
        await setPlaybackSpeed(speed);
      }
    }
    _initVideoFit();

    // 自动播放
    if (_autoPlay) {
      playIfExists();
    }
  }

  List<StreamSubscription>? _subscriptions;
  final Set<ValueChanged<Duration>> _positionListeners = {};
  final Set<ValueChanged<PlayerStatus>> _statusListeners = {};

  Timer? _wakeLockTimer;

  void _startWakeLockTimer() {
    _wakeLockTimer?.cancel();
    _wakeLockTimer = Timer(
      const Duration(milliseconds: 500),
      _stopWakeLock,
    );
  }

  void _stopWakeLockTimer() {
    _wakeLockTimer?.cancel();
    _wakeLockTimer = null;
  }

  void _setWakeLock(bool enable) {
    WakelockPlus.toggle(enable: enable).catchError((_) {});
  }

  void _stopWakeLock() {
    _setWakeLock(false);
    _updatePlaybackState(debugLabel: 'onVideoPaused');
  }

  void _updatePlaybackState({Duration? position, String? debugLabel}) {
    videoPlayerServiceHandler?.onUpdateState(
      playerStatus,
      isBuffering.value,
      isLive,
      position:
          position ?? _videoPlayerController?.state.position ?? Duration.zero,
      speed: playbackSpeed,
      debugLabel: debugLabel,
    );
    _updateIOSPip(position);
  }

  /// 播放事件监听
  void _startListeners(NativePlayer player) {
    assert(_subscriptions == null);
    final stream = player.stream;
    _subscriptions = [
      /// playing
      stream.playing.listen((bool playing) {
        if (playing) {
          playerStatus = .playing;
          _stopWakeLockTimer();
          _updatePlaybackState();
          _setWakeLock(true);
          shutdownTimerService.checkSleepReminder();

          if (_isAutoEnterPip) {
            if (_isCurrVideoPage) {
              enterPip(autoEnter: true);
            } else {
              _disableAutoEnterPip();
            }
          }
        } else {
          playerStatus = .paused;
          _startWakeLockTimer();
          _disableAutoEnterPip();
          _updateIOSPip();
        }

        for (final element in _statusListeners) {
          element(playing ? .playing : .paused);
        }

        final seconds = videoPlayerController!.state.position.inSeconds;
        if (seconds != 0) {
          makeHeartBeat(seconds, type: .status);
        }
      }),

      ///completed
      stream.completed.listen((bool completed) {
        if (completed) {
          playerStatus = .completed;
          _startWakeLockTimer();

          for (final element in _statusListeners) {
            element(.completed);
          }

          makeHeartBeat(-1, type: .completed);
        }
      }),

      /// position
      stream.position.listen((Duration position) {
        final posInSeconds = position.inSeconds;

        if (posInSeconds != this.position.value) {
          if (posInSeconds == 0 && playerStatus.isPlaying) {
            _updatePlaybackState(position: position);
          }

          this.position.value = posInSeconds;

          makeHeartBeat(posInSeconds);
        }

        for (final element in _positionListeners) {
          element(position);
        }
      }),
      stream.duration.listen((Duration duration) {
        updateDuration(duration);
        _updateIOSPip();
      }),
      stream.buffer.listen((Duration buffer) {
        buffered.value = buffer.inSeconds;
      }),
      stream.buffering.listen((bool buffering) {
        isBuffering.value = buffering;
        if (!playerStatus.isCompleted) {
          _stopWakeLockTimer();
          _updatePlaybackState();
        }
      }),
      if (kDebugMode)
        stream.log.listen(((PlayerLog log) {
          if (log.level == 'error' || log.level == 'fatal') {
            Utils.reportError(
              '${log.level}: ${log.prefix}: ${log.text}\n${player.state.playlist}',
              null,
            );
          } else {
            debugPrint(log.toString());
          }
        })),
      stream.error.listen((String event) {
        if (dataSource is FileSource &&
            event.startsWith("Failed to open file")) {
          return;
        }
        if (isLive) {
          if (event.startsWith('tcp: ffurl_read returned ') ||
              event.startsWith("Failed to open https://") ||
              event.startsWith("Can not open external file https://")) {
            Timer(const Duration(milliseconds: 3000), refreshPlayer);
          }
          return;
        }
        if (event.startsWith("Failed to open https://") ||
            event.startsWith("Can not open external file https://") ||
            //tcp: ffurl_read returned 0xdfb9b0bb
            //tcp: ffurl_read returned 0xffffff99
            event.startsWith('tcp: ffurl_read returned ')) {
          EasyThrottle.throttle(
            'controllerStream.error.listen',
            const Duration(milliseconds: 10000),
            () {
              Timer(const Duration(milliseconds: 3000), () {
                // if (kDebugMode) {
                //   debugPrint("isBuffering.value: ${isBuffering.value}");
                // }
                // if (kDebugMode) {
                //   debugPrint("_buffered.value: ${_buffered.value}");
                // }
                if (isBuffering.value && buffered.value == 0) {
                  SmartDialog.showToast(
                    '视频链接打开失败，重试中',
                    displayTime: const Duration(milliseconds: 500),
                  );
                  refreshPlayer();
                }
              });
            },
          );
        } else if (event.startsWith('Could not open codec')) {
          SmartDialog.showToast('无法加载解码器, $event，可能会切换至软解');
        } else if (!onlyPlayAudio.value) {
          if (event.startsWith("error running") ||
              event.startsWith("Failed to open .") ||
              event.startsWith("Cannot open") ||
              event.startsWith("Can not open")) {
            return;
          }
          if (!kDebugMode) {
            Utils.reportError('$event\n${player.state.playlist}');
          }
          // SmartDialog.showToast('视频加载错误, $event');
        }
      }),
    ];
  }

  /// 移除事件监听
  void _removeListeners() {
    _subscriptions?.forEach((e) => e.cancel());
    _subscriptions?.clear();
    _subscriptions = null;
  }

  /// 跳转至指定位置
  Future<void> seekTo(Duration position) async {
    if (_playerCount == 0) return;

    _heartDuration = position.inSeconds;

    danmakuController?.clear();
    try {
      await _videoPlayerController?.seek(position);
      _updateIOSPip(position);
    } catch (e) {
      if (kDebugMode) debugPrint('seek failed: $e');
    }
  }

  late final PlaybackSpeedCoordinator _speedCoordinator;

  @visibleForTesting
  PlaybackSpeedCoordinator get speedCoordinator => _speedCoordinator;

  void toggleDanmaku() {
    final newVal = !enableShowDanmakuAdaptive.value;
    enableShowDanmakuAdaptive.value = newVal;
    if (!tempPlayerConf) {
      setting.put(
        isLive
            ? SettingBoxKey.enableShowLiveDanmaku
            : SettingBoxKey.enableShowDanmaku,
        newVal,
      );
    }
  }

  /// 设置倍速
  Future<void> setPlaybackSpeed(double speed) async {
    if (!longPressStatus.value) {
      lastPlaybackSpeed = speed;
      isSpeedLocked.value = false;
    }
    if (!isLive) {
      _playbackSpeed.value = speed;
    }
    await _speedCoordinator.enqueue(speed, _applyNativePlaybackSpeed);
  }

  Future<void> _applyNativePlaybackSpeed(
    double targetSpeed,
    bool Function() isLatest,
  ) async {
    final player = _videoPlayerController;
    if (player != null && isLatest()) {
      if (targetSpeed != player.state.rate) {
        await player.setRate(targetSpeed);
      }
    }
    if (!isLatest()) return;
    _updatePlaybackState();
    if (danmakuController != null) {
      try {
        danmakuController?.updateOption(
          danmakuController!.option.copyWith(
            duration: DanmakuOptions.danmakuDuration / targetSpeed,
            staticDuration: DanmakuOptions.danmakuStaticDuration / targetSpeed,
          ),
        );
      } catch (_) {}
    }
  }

  /// 播放视频
  Future<void> play({bool repeat = false, bool hideControls = true}) async {
    if (_playerCount == 0) return;
    // 播放时自动隐藏控制条
    if (hideControls) controls = false;
    // repeat为true，将从头播放
    if (repeat) {
      await seekTo(Duration.zero);
    }

    await _videoPlayerController?.play();

    audioSessionHandler?.setActive(true);

    playerStatus = .playing;
  }

  /// 暂停播放
  Future<void> pause({bool notify = true, bool isInterrupt = false}) async {
    if (longPressStatus.value) {
      await setLongPressStatus(false);
    }
    await _videoPlayerController?.pause();
    playerStatus = .paused;

    // 主动暂停时让出音频焦点
    if (!isInterrupt) {
      audioSessionHandler?.setActive(false);
    }
  }

  bool tripling = false;

  /// 隐藏控制条
  void hideTaskControls() {
    _timer?.cancel();
    _timer = Timer(showControlDuration, () {
      if (!isSeeking.value && !tripling && hoverDx == null) {
        controls = false;
      }
      _timer = null;
    });
  }

  void onSeekStart(int seekFrom) {
    seekPosition.value = seekFrom;
    isSeeking.value = true;
    _timer?.cancel();
  }

  void onSeekEnd() {
    hidePreviewIfNeeded();
    hasToasted = false;
    isSeeking.value = false;
    hideTaskControls();
  }

  final RxBool volumeIndicator = false.obs;
  Timer? volumeTimer;
  bool volumeInterceptEventStream = false;

  final double maxVolume = PlatformUtils.isDesktop ? Pref.maxVolume : 1.0;
  Future<void> setVolume(double volume, {bool showIndicator = true}) async {
    if (this.volume.value != volume) {
      this.volume.value = volume;
      try {
        if (PlatformUtils.isDesktop) {
          await setVolumeCapped(_videoPlayerController, volume);
        } else {
          FlutterVolumeController.updateShowSystemUI(false);
          await FlutterVolumeController.setVolume(volume);
        }
      } catch (err) {
        if (kDebugMode) debugPrint(err.toString());
      }
    }
    if (showIndicator) {
      volumeIndicator.value = true;
    }
    volumeInterceptEventStream = true;
    volumeTimer?.cancel();
    volumeTimer = Timer(const Duration(milliseconds: 200), () {
      volumeIndicator.value = false;
      volumeInterceptEventStream = false;
      if (PlatformUtils.isDesktop) {
        setting.put(SettingBoxKey.desktopVolume, volume.toPrecision(3));
      }
    });
  }

  /// Toggle Change the videofit accordingly
  void toggleVideoFit(VideoFitType value) {
    _prefFit = videoFit.value = value;
    video.put(VideoBoxKey.cacheVideoFit, value.index);
  }

  /// 读取fit
  var _prefFit = VideoFitType.values[Pref.cacheVideoFit];
  void _initVideoFit() {
    if (_prefFit == .fill && _isVertical) {
      videoFit.value = .contain;
    } else {
      videoFit.value = _prefFit;
    }
  }

  /// 设置后台播放
  void setBackgroundPlay(bool val) {
    videoPlayerServiceHandler?.enableBackgroundPlay = val;
    if (!tempPlayerConf) {
      setting.put(SettingBoxKey.enableBackgroundPlay, val);
    }
  }

  set controls(bool visible) {
    showControls.value = visible;
    _timer?.cancel();
    if (visible) {
      hideTaskControls();
    }
  }

  Timer? longPressTimer;
  void cancelLongPressTimer() {
    longPressTimer?.cancel();
    longPressTimer = null;
  }

  static const double kSwipeUpLockThreshold = 52.0;

  void updateSwipeUpLockProgress(double dyDeltaFromStart) {
    if (!enableSwipeUpSpeedLock || !longPressStatus.value || isLive) return;
    final upward = (-dyDeltaFromStart).clamp(0.0, kSwipeUpLockThreshold * 1.5);
    swipeUpLockProgress.value = (upward / kSwipeUpLockThreshold).clamp(
      0.0,
      1.0,
    );
    final bool nextReady;
    if (isSwipeUpReadyToLock.value) {
      // 滞回防抖：进入就绪态后需下滑回退超过 18px 才取消
      nextReady = upward >= 34.0;
    } else {
      nextReady = upward >= kSwipeUpLockThreshold;
      if (nextReady) {
        HapticFeedback.selectionClick();
      }
    }
    if (isSwipeUpReadyToLock.value != nextReady) {
      isSwipeUpReadyToLock.value = nextReady;
    }
  }

  void resetSwipeUpHint() {
    swipeUpLockProgress.value = 0.0;
    isSwipeUpReadyToLock.value = false;
  }

  Future<void> lockLongPressSpeed() async {
    if (isLive || !longPressStatus.value) return;
    final lockedSpeed = _playbackSpeed.value;
    longPressStatus.value = false;
    isSpeedLocked.value = true;
    resetSwipeUpHint();
    _speedCoordinator.lockCurrentSpeed(lockedSpeed);
    HapticFeedback.mediumImpact();
  }

  Future<void> unlockSpeed() async {
    if (!isSpeedLocked.value) return;
    final restoreSpeed = lastPlaybackSpeed > 0 ? lastPlaybackSpeed : 1.0;
    isSpeedLocked.value = false;
    resetSwipeUpHint();
    await setPlaybackSpeed(restoreSpeed);
  }

  /// 设置长按倍速状态 live模式下禁用
  Future<void> setLongPressStatus(bool val) async {
    if (isLive) {
      return;
    }
    if (val && controlsLock.value) {
      return;
    }
    if (longPressStatus.value == val) {
      return;
    }
    if (val) {
      if (playerStatus.isPlaying) {
        final wasLocked = isSpeedLocked.value;
        final baseSpeed = wasLocked ? lastPlaybackSpeed : playbackSpeed;
        final targetSpeed = enableAutoLongPressSpeed
            ? baseSpeed * 2
            : longPressSpeed;
        if (!wasLocked) {
          lastPlaybackSpeed = baseSpeed;
        }
        isSpeedLocked.value = false;
        longPressStatus.value = true;
        _playbackSpeed.value = targetSpeed;
        HapticFeedback.lightImpact();
        await _speedCoordinator.enterLongPress(
          targetSpeed,
          _applyNativePlaybackSpeed,
          baseSpeed: baseSpeed,
        );
      }
    } else {
      final restoreSpeed = lastPlaybackSpeed;
      resetSwipeUpHint();
      longPressStatus.value = false;
      _playbackSpeed.value = restoreSpeed;
      await _speedCoordinator.exitLongPress(
        _applyNativePlaybackSpeed,
        restoreSpeed: restoreSpeed,
      );
    }
  }

  bool get isCompleted =>
      videoPlayerController!.state.completed ||
      durationInMilliseconds - positionInMilliseconds <= 50;

  // 双击播放、暂停
  Future<void> onDoubleTapCenter() async {
    if (!isLive && isCompleted) {
      await videoPlayerController!.seek(Duration.zero);
      await videoPlayerController!.play();
    } else if (videoPlayerController!.state.playing) {
      await pause();
    } else {
      await play(hideControls: false);
    }
  }

  final RxBool mountSeekBackwardButton = false.obs;
  final RxBool mountSeekForwardButton = false.obs;

  void onDoubleTapSeekBackward() {
    mountSeekBackwardButton.value = true;
  }

  void onDoubleTapSeekForward() {
    mountSeekForwardButton.value = true;
  }

  void onForward(Duration duration) {
    onForwardBackward(videoPlayerController!.state.position + duration);
  }

  void onBackward(Duration duration) {
    onForwardBackward(videoPlayerController!.state.position - duration);
  }

  void multiBackwardStart([_]) {
    isSeeking.value = true;
    seekPosition.value = max(0, seekPosition.value - backwardInSeconds);
  }

  void multiBackwardEnd() {
    if (isSeeking.value) {
      isSeeking.value = false;
      onForwardBackward(Duration(seconds: seekPosition.value));
    } else {
      onBackward(backwardDuration);
    }
  }

  void onForwardBackward(Duration duration) {
    seekTo(
      duration.clamp(Duration.zero, videoPlayerController!.state.duration),
    ).whenComplete(play);
  }

  void doubleTapFuc(DoubleTapType type) {
    if (!enableQuickDouble) {
      onDoubleTapCenter();
      return;
    }
    switch (type) {
      case DoubleTapType.left:
        // 双击左边区域 👈
        onDoubleTapSeekBackward();
        break;
      case DoubleTapType.center:
        onDoubleTapCenter();
        break;
      case DoubleTapType.right:
        // 双击右边区域 👈
        onDoubleTapSeekForward();
        break;
    }
  }

  /// 关闭控制栏
  void onLockControl(bool val) {
    feedBack();
    if (val && longPressStatus.value) {
      unawaited(setLongPressStatus(false));
    }
    controlsLock.value = val;
    if (!val && showControls.value) {
      showControls.refresh();
    }
    controls = !val;
  }

  void _setFullScreen(bool val) {
    isFullScreen.value = val;
    updateSubtitleStyle();
  }

  double screenRatio = 0.0;
  bool isManualFS = true;
  late final FullScreenMode mode = Pref.fullScreenMode;
  late final horizontalScreen = Pref.horizontalScreen;
  late final removeSafeArea = Pref.removeSafeArea;

  Future<void>? changeOrientation({
    required bool isVertical,
    DeviceOrientation? orientation,
  }) {
    if (orientation == null && (mode == .none || mode == .gravity)) {
      return null;
    }
    if (orientation == null &&
        (mode == .vertical ||
            (mode == .auto && isVertical) ||
            (mode == .ratio && (isVertical || screenRatio < kScreenRatio)))) {
      return portraitUpMode();
    } else {
      // https://github.com/flutter/flutter/issues/73651
      // https://github.com/flutter/flutter/issues/183708
      if (Platform.isAndroid) {
        if ((orientation ?? _orientation) == .landscapeRight) {
          return landscapeRightMode();
        } else {
          return landscapeLeftMode();
        }
      } else {
        if ((orientation ?? _orientation) == .landscapeLeft) {
          return landscapeLeftMode();
        } else {
          return landscapeRightMode();
        }
      }
    }
  }

  // 全屏
  bool _fsProcessing = false;
  Future<void> triggerFullScreen({
    bool status = true,
    bool inAppFullScreen = false,
    DeviceOrientation? orientation,
    bool isManualFS = true,
  }) async {
    if (isDesktopPip) return;
    if (isFullScreen.value == status) return;

    if (_fsProcessing) return;
    _fsProcessing = true;
    this.isManualFS = isManualFS;
    try {
      if (status) {
        if (PlatformUtils.isMobile) {
          hideSystemBar();
          await changeOrientation(
            isVertical: isVertical,
            orientation: orientation,
          );
        } else {
          enterDesktopFullScreen(inAppFullScreen: inAppFullScreen);
        }
      } else {
        if (PlatformUtils.isMobile) {
          if (!removeSafeArea) {
            showSystemBar();
          }
          if (orientation == null && mode == .none) {
            return;
          }
          if (orientation == null && mode == .gravity && !horizontalScreen) {
            await fullMode();
            return;
          }
          await resetScreenRotation();
        } else {
          exitDesktopFullScreen();
        }
      }
    } finally {
      _setFullScreen(status);
      _fsProcessing = false;
    }
  }

  void addPositionListener(ValueChanged<Duration> listener) {
    if (_playerCount == 0) return;
    _positionListeners.add(listener);
  }

  void removePositionListener(ValueChanged<Duration> listener) =>
      _positionListeners.remove(listener);

  void addStatusLister(ValueChanged<PlayerStatus> listener) {
    if (_playerCount == 0) return;
    _statusListeners.add(listener);
  }

  void removeStatusLister(ValueChanged<PlayerStatus> listener) =>
      _statusListeners.remove(listener);

  // 记录播放记录
  Future<void>? makeHeartBeat(
    int progress, {
    HeartBeatType type = .playing,
    bool isManual = false,
    dynamic aid,
    dynamic bvid,
    dynamic cid,
    dynamic epid,
    dynamic seasonId,
    dynamic pgcType,
    VideoType? videoType,
  }) {
    if (isLive ||
        !enableHeart ||
        progress == 0 ||
        (playerStatus.isPaused && !isManual)) {
      return null;
    }

    Future<void> send() {
      return VideoHttp.heartBeat(
        aid: aid ?? _aid,
        bvid: bvid ?? _bvid,
        cid: cid ?? this.cid,
        progress: progress,
        epid: epid ?? _epid,
        seasonId: seasonId ?? _seasonId,
        subType: pgcType ?? _pgcType,
        videoType: videoType ?? _videoType,
      );
    }

    switch (type) {
      case .playing:
        if (progress - _heartDuration >= 5) {
          _heartDuration = progress;
          return send();
        }
      case .status:
        if (progress - _heartDuration >= 2) {
          _heartDuration = progress;
          return send();
        }
      case .completed:
        if (playerStatus.isCompleted &&
            (durationInMilliseconds - positionInMilliseconds) <= 1000) {
          progress = -1;
        }
        return send();
    }
    return null;
  }

  void setPlayRepeat(PlayRepeat type) {
    playRepeat = type;
    if (!tempPlayerConf) video.put(VideoBoxKey.playRepeat, type.index);
  }

  void putSubtitleSettings() {
    setting.putAllNE({
      SettingBoxKey.subtitleFontScale: subtitleFontScale,
      SettingBoxKey.subtitleFontScaleFS: subtitleFontScaleFS,
      SettingBoxKey.subtitlePaddingH: subtitlePaddingH,
      SettingBoxKey.subtitlePaddingB: subtitlePaddingB,
      SettingBoxKey.subtitleBgOpacity: subtitleBgOpacity,
      SettingBoxKey.subtitleStrokeWidth: subtitleStrokeWidth,
      SettingBoxKey.subtitleFontWeight: subtitleFontWeight,
    });
  }

  bool _isDisposed = false;
  bool _isCloseAll = false;
  bool get isCloseAll => _isCloseAll;

  Future<void>? resetScreenRotation() {
    if (horizontalScreen) {
      return fullMode();
    } else {
      return portraitUpMode();
    }
  }

  void onCloseAll() {
    _isCloseAll = true;
    if (PlatformUtils.isDesktop) exitDesktopFullScreen();
    dispose();
    Get.until((route) => route.isFirst);
  }

  void dispose() {
    // 每次减1，最后销毁
    flipX.value = false;
    flipY.value = false;
    videoRotation.value = 0;
    resetScreenRotation();
    cancelLongPressTimer();
    if (!_isCloseAll && _playerCount > 1) {
      _playerCount -= 1;
      _heartDuration = 0;
      return;
    }

    _playerCount = 0;
    _isDisposed = true;
    final ownsForeground = !isWindowInstance || identical(_instance, this);
    if (ownsForeground) {
      if (removeSafeArea) {
        showSystemBar();
      }
      setPlayCallBack(null);
      if (Platform.isAndroid) {
        AndroidHelper$ToDart.onUserLeaveHint = null;
      } else if (Platform.isIOS) {
        IOSPipHelper.dispose();
      }
    }
    danmakuController = null;
    if (ownsForeground) {
      _stopOrientationListener();
      _disableAutoEnterPip();
    }
    dmState.clear();
    _clearPreview();
    if (ownsForeground) {
      PaintingBinding.instance.imageCache.clearLiveImages();
    }
    _timer?.cancel();
    if (ownsForeground && PlatformUtils.isDesktop) {
      if (isDesktopPip) {
        exitDesktopPip();
      }
      if (isAlwaysOnTop.value) {
        WindowController.instance.window?.isAlwaysOnTop = false;
      }
    }

    _removeListeners();
    _lastShaderPlayer = null;
    _lastAppliedShaderType = null;
    _positionListeners.clear();
    _statusListeners.clear();
    _stopWakeLockTimer();
    _setWakeLock(false);
    if (kDebugMode) {
      debugPrint('dispose player (window=$isWindowInstance)');
    }
    final playerToDispose = _videoPlayerController;
    _videoPlayerController = null;
    rxVideoController.value = null;
    if (identical(_instance, this)) {
      _instance = null;
      videoPlayerServiceHandler?.clear();
    }
    playerToDispose?.dispose();
  }

  static void updatePlayCount() {
    if (_instance?._playerCount == 1) {
      _instance?.dispose();
    } else {
      _instance?._playerCount -= 1;
    }
  }

  /// Retains the active singleton player for an adopted multitask mini-window
  /// so popping [VideoDetailPageV] does not dispose the backing controller.
  static bool retainForMiniWindow() {
    final inst = _instance;
    if (inst == null) return false;
    inst._playerCount += 1;
    return true;
  }

  /// Retains and detaches the active foreground singleton player for a floating
  /// window/PiP so the user can simultaneously open another video in fullscreen
  /// or another mini-window without interrupting this playback.
  static PlPlayerController? retainAndDetachForWindow() {
    final inst = _instance;
    if (inst == null || inst._isDisposed) return null;
    inst._playerCount += 1;
    inst.isWindowInstance = true;
    _instance = null;
    return inst;
  }

  /// Re-attaches an adopted floating window player back as the foreground
  /// singleton right before expanding to full screen.
  static void reattachSingleton(PlPlayerController controller) {
    if (controller._isDisposed) return;
    final prev = _instance;
    if (prev != null && !identical(prev, controller) && !prev._isDisposed) {
      // 释放被顶替的前台旧实例，防止双音频重叠泄漏
      prev.isWindowInstance = true;
      prev._playerCount = 1;
      prev.dispose();
    }
    controller.isWindowInstance = false;
    controller._playerCount += 1;
    _instance = controller;
  }

  /// Releases a mini-window's reference (handles both singleton & detached window players).
  static void releaseFromMiniWindow([PlPlayerController? detached]) {
    if (detached != null) {
      if (!detached._isDisposed && detached._playerCount > 0) {
        detached.dispose();
      }
      return;
    }
    final inst = _instance;
    if (inst == null || inst._playerCount <= 0) return;
    updatePlayCount();
  }

  void setContinuePlayInBackground() {
    continuePlayInBackground.toggle();
    if (!tempPlayerConf) {
      setting.put(
        SettingBoxKey.continuePlayInBackground,
        continuePlayInBackground.value,
      );
    }
  }

  late final Map<String, ui.Image?> previewCache = {};
  LoadingState<VideoShotData>? videoShot;
  double? hoverDx;
  late final RxBool showPreview = false.obs;
  late final showSeekPreview = Pref.showSeekPreview;
  late final previewIndex = RxnInt();

  void updatePreviewIndex(int seconds) {
    if (videoShot == null) {
      videoShot = LoadingState.loading();
      getVideoShot();
      return;
    }
    if (videoShot case Success(:final response)) {
      showPreview.value = true;
      final index = max(
        0,
        (response.index.where((item) => item <= seconds).length - 2),
      );
      if (previewIndex.value != index) {
        previewIndex.value = index;
      } else if (hoverDx != null) {
        previewIndex.refresh();
      }
    }
  }

  void hidePreviewIfNeeded() {
    if (showSeekPreview) {
      hidePreview();
    }
  }

  void hidePreview() {
    hoverDx = null;
    showPreview.value = false;
  }

  void _clearPreview() {
    hidePreview();
    previewIndex.value = null;
    videoShot = null;
    for (final i in previewCache.values) {
      i?.dispose();
    }
    previewCache.clear();
  }

  Future<void> getVideoShot() async {
    videoShot = await VideoHttp.videoshot(bvid: bvid, cid: cid!);
  }

  int _screenshotState = 0;
  Future<void> takeScreenshot() async {
    if (_screenshotState > 0) return;
    _screenshotState = 1;
    SmartDialog.showToast('截图中');
    final image = await videoPlayerController?.screenshot();
    if (image != null) {
      SmartDialog.showToast('点击弹窗或按 Enter 保存截图');
      await showDialog(
        context: Get.context!,
        requestFocus: true,
        builder: (context) {
          Future<void> save() async {
            if (_screenshotState > 1) return;
            _screenshotState = 2;
            final bytes = await image.toByteData(format: .png);
            if (bytes != null) {
              final time = DurationUtils.formatDuration(
                positionInMilliseconds / 1000,
              ).replaceAll(':', '-');
              ImageUtils.saveByteImg(
                bytes: bytes.buffer.asUint8List(),
                fileName: 'screenshot_${cid}_$time',
              );
            } else {
              SmartDialog.showToast('保存失败');
            }
            Get.back();
          }

          return Focus(
            autofocus: true,
            onKeyEvent: (node, event) {
              if (event is KeyDownEvent) {
                final key = event.logicalKey;
                if (key == .keyS || key == .enter || key == .numpadEnter) {
                  save();
                  return .handled;
                }
              }
              return .ignored;
            },
            child: GestureDetector(
              onTap: save,
              child: Align(
                alignment: Alignment.centerRight,
                child: Padding(
                  padding: const EdgeInsets.only(right: 12),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: min(MediaQuery.widthOf(context) / 3, 350),
                    ),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        border: Border.all(
                          width: 5,
                          color: ColorScheme.of(context).surface,
                        ),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(5),
                        child: RawImage(image: image),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      );
      image.dispose();
    } else {
      SmartDialog.showToast('截图失败');
    }
    _screenshotState = 0;
  }

  void onPopInvokedWithResult(bool didPop, Object? result) {
    if (didPop) {
      if (playerStatus.isPlaying) {
        pause();
      }

      setPlayCallBack(null);

      if (Platform.isAndroid && _playerCount <= 1) {
        _disableAutoEnterPip();
        if (!setSystemBrightness) {
          ScreenBrightnessPlatform.instance.resetApplicationScreenBrightness();
        }
      }

      return;
    }

    if (controlsLock.value) {
      onLockControl(false);
      return;
    }
    if (isDesktopPip) {
      exitDesktopPip();
      return;
    }
    if (isFullScreen.value) {
      triggerFullScreen(status: false);
      return;
    }
    Get.back();
  }
}

/// Serializes playback rate updates and coalesces superseded transitions
/// (such as rapid long-press speedup press/release) so the native player
/// always settles on the latest requested speed in strict order.
class PlaybackSpeedCoordinator {
  PlaybackSpeedCoordinator({double initialSpeed = 1.0})
    : _targetSpeed = initialSpeed,
      _lastRegularSpeed = initialSpeed;

  int _token = 0;
  Future<void> _queue = Future<void>.value();
  double _targetSpeed;
  double _lastRegularSpeed;
  bool _longPressActive = false;

  double get targetSpeed => _targetSpeed;
  double get lastRegularSpeed => _lastRegularSpeed;
  bool get isLongPressActive => _longPressActive;

  Future<void> enqueue(
    double speed,
    Future<void> Function(double targetSpeed, bool Function() isLatest) apply,
  ) {
    final token = ++_token;
    _targetSpeed = speed;
    if (!_longPressActive) {
      _lastRegularSpeed = speed;
    }
    final next = _queue.catchError((_) {}).then((_) async {
      if (token != _token) return;
      await apply(speed, () => token == _token);
    });
    _queue = next;
    return next;
  }

  Future<void> enterLongPress(
    double speedupTarget,
    Future<void> Function(double targetSpeed, bool Function() isLatest) apply, {
    double? baseSpeed,
  }) {
    if (_longPressActive) return _queue;
    _lastRegularSpeed = baseSpeed ?? _targetSpeed;
    _longPressActive = true;
    return enqueue(speedupTarget, apply);
  }

  Future<void> exitLongPress(
    Future<void> Function(double targetSpeed, bool Function() isLatest) apply, {
    double? restoreSpeed,
  }) {
    if (!_longPressActive) {
      if (restoreSpeed != null && _targetSpeed != restoreSpeed) {
        return enqueue(restoreSpeed, apply);
      }
      return _queue;
    }
    final restore = restoreSpeed ?? _lastRegularSpeed;
    _longPressActive = false;
    return enqueue(restore, apply);
  }

  /// 上滑锁定倍速后释放长按态，保持当前倍率
  void lockCurrentSpeed(double speed) {
    _longPressActive = false;
    _targetSpeed = speed;
  }
}
