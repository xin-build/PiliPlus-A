import 'dart:io';

import 'package:PiliPlus/common/widgets/gesture/horizontal_drag_gesture_recognizer.dart'
    show deviceTouchSlop;
import 'package:PiliPlus/common/widgets/pair.dart';
import 'package:PiliPlus/http/sponsor_block_api.dart';
import 'package:PiliPlus/models/common/bar_hide_type.dart';
import 'package:PiliPlus/models/common/dynamic/dynamic_badge_mode.dart';
import 'package:PiliPlus/models/common/dynamic/dynamics_type.dart';
import 'package:PiliPlus/models/common/dynamic/up_panel_position.dart';
import 'package:PiliPlus/models/common/follow_order_type.dart';
import 'package:PiliPlus/models/common/member/tab_type.dart';
import 'package:PiliPlus/models/common/mine_tab_type.dart';
import 'package:PiliPlus/models/common/msg/msg_unread_type.dart';
import 'package:PiliPlus/models/common/nav_bar_config.dart';
import 'package:PiliPlus/models/common/rcmd_source.dart';
import 'package:PiliPlus/models/common/reply/reply_sort_type.dart';
import 'package:PiliPlus/models/common/sponsor_block/segment_type.dart';
import 'package:PiliPlus/models/common/sponsor_block/skip_type.dart';
import 'package:PiliPlus/models/common/super_chat_type.dart';
import 'package:PiliPlus/models/common/super_resolution_type.dart';
import 'package:PiliPlus/models/common/theme/theme_type.dart';
import 'package:PiliPlus/models/common/theme/ui_design_style.dart';
import 'package:PiliPlus/models/common/video/base_quality.dart';
import 'package:PiliPlus/models/common/video/cdn_type.dart';
import 'package:PiliPlus/models/common/video/in_app_pip_position.dart';
import 'package:PiliPlus/models/common/video/subtitle_pref_type.dart';
import 'package:PiliPlus/models/common/video/video_decode_type.dart';
import 'package:PiliPlus/models/user/danmaku_rule.dart';
import 'package:PiliPlus/models/user/info.dart';
import 'package:PiliPlus/pages/setting/pages/fullscreen_sc.dart'
    show kFullScreenSCWidth;
import 'package:PiliPlus/plugin/pl_player/models/audio_output_type.dart';
import 'package:PiliPlus/plugin/pl_player/models/bottom_progress_behavior.dart';
import 'package:PiliPlus/plugin/pl_player/models/fullscreen_mode.dart';
import 'package:PiliPlus/plugin/pl_player/models/hwdec_type.dart';
import 'package:PiliPlus/plugin/pl_player/models/play_repeat.dart';
import 'package:PiliPlus/utils/device_utils.dart';
import 'package:PiliPlus/utils/global_data.dart';
import 'package:PiliPlus/utils/login_utils.dart';
import 'package:PiliPlus/utils/platform_utils.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/utils.dart';
import 'package:crypto/crypto.dart';
import 'package:flex_seed_scheme/flex_seed_scheme.dart' show FlexSchemeVariant;
import 'package:flutter/foundation.dart';
import 'package:get/get.dart';
import 'package:hive_ce/hive.dart';
import 'package:material_ui/material_ui.dart';

T _enumAt<T>(List<T> values, dynamic raw, T fallback) {
  final index = switch (raw) {
    final num n => n.toInt(),
    final String s => int.tryParse(s),
    _ => null,
  };
  if (index == null || index < 0 || index >= values.length) return fallback;
  return values[index];
}

double _asDouble(dynamic raw, double fallback) {
  final value = switch (raw) {
    final num n => n.toDouble(),
    final String s => double.tryParse(s),
    _ => null,
  };
  if (value == null || !value.isFinite) return fallback;
  return value;
}

int _asInt(dynamic raw, int fallback) {
  return switch (raw) {
    final num n => n.toInt(),
    final String s => int.tryParse(s) ?? fallback,
    _ => fallback,
  };
}

bool _asBool(dynamic raw, bool fallback) {
  return switch (raw) {
    final bool value => value,
    final num n => n != 0,
    'true' || '1' => true,
    'false' || '0' => false,
    _ => fallback,
  };
}

List<double>? _asDoubleList(dynamic raw, {int? exactLength}) {
  if (raw is! List || raw.isEmpty) return null;
  if (exactLength != null && raw.length != exactLength) return null;
  final out = <double>[];
  for (final item in raw) {
    final value = switch (item) {
      final num n => n.toDouble(),
      final String s => double.tryParse(s),
      _ => null,
    };
    if (value == null || !value.isFinite) return null;
    out.add(value);
  }
  return out;
}

abstract final class Pref {
  static final Box _setting = GStorage.setting;
  static final Box _video = GStorage.video;
  static final Box _localCache = GStorage.localCache;

  static UserInfoData? get userInfoCache =>
      GStorage.userInfo.get('userInfoCache');

  static List<double> get dynamicDetailRatio =>
      _asDoubleList(
        _setting.get(
          SettingBoxKey.dynamicDetailRatio,
          defaultValue: const [60.0, 40.0],
        ),
        exactLength: 2,
      ) ??
      const [60.0, 40.0];

  static Set<int> get blackMids =>
      _localCache.get(LocalCacheKey.blackMids, defaultValue: <int>{});

  static set blackMids(Set<int> blackMidsSet) =>
      _localCache.put(LocalCacheKey.blackMids, blackMidsSet);

  static RuleFilter get danmakuFilterRule => _localCache.get(
    LocalCacheKey.danmakuFilterRules,
    defaultValue: RuleFilter.empty(),
  );

  static void setBlackMid(int mid) => _localCache.put(
    LocalCacheKey.blackMids,
    GlobalData().blackMids..add(mid),
  );

  static void removeBlackMid(int mid) => _localCache.put(
    LocalCacheKey.blackMids,
    GlobalData().blackMids..remove(mid),
  );

  static MemberTabType get memberTab => _enumAt(
    MemberTabType.values,
    _setting.get(SettingBoxKey.memberTab, defaultValue: 0),
    MemberTabType.values.first,
  );

  static int get _themeTypeInt => _asInt(
    _setting.get(
      SettingBoxKey.themeMode,
      defaultValue: ThemeType.system.index,
    ),
    ThemeType.system.index,
  );

  static ThemeType get themeType =>
      _enumAt(ThemeType.values, _themeTypeInt, ThemeType.system);

  static ThemeMode get themeMode => switch (_themeTypeInt) {
    0 => ThemeMode.light,
    1 => ThemeMode.dark,
    _ => ThemeMode.system,
  };

  static List<double> get springDescription =>
      _asDoubleList(
        _setting.get(SettingBoxKey.springDescription),
        exactLength: 3,
      ) ??
      // mass, stiffness, damping (duration: 0.3, bounce: 0.0)
      const [1.0, 438.64908449286037, 41.88790204786391];
  //   [0.5, 100.0, 2.2 * math.sqrt(50)], // [mass, stiffness, damping]

  static List<double> get speedList =>
      _asDoubleList(
        _video.get(
          VideoBoxKey.speedsList,
          defaultValue: const [0.5, 0.75, 1.0, 1.25, 1.5, 1.75, 2.0, 3.0],
        ),
      ) ??
      const [0.5, 0.75, 1.0, 1.25, 1.5, 1.75, 2.0, 3.0];

  static List<Pair<SegmentType, SkipType>> get blockSettings {
    final list = _setting.get(SettingBoxKey.blockSettings) as List?;
    if (list == null || list.length > SegmentType.values.length) {
      return SegmentType.values
          .map((i) => Pair(first: i, second: SkipType.skipOnce))
          .toList();
    }
    return SegmentType.values
        .map(
          (item) => Pair<SegmentType, SkipType>(
            first: item,
            second: item.index < list.length
                ? _enumAt(
                    SkipType.values,
                    list[item.index],
                    SkipType.skipOnce,
                  )
                : SkipType.skipOnce,
          ),
        )
        .toList();
  }

  static List<Color> get blockColor {
    final list = _setting.get(SettingBoxKey.blockColor) as List?;
    if (list == null || list.length != SegmentType.values.length) {
      return SegmentType.values.map((i) => i.color).toList();
    }
    return SegmentType.values.map(
      (item) {
        final raw = list[item.index];
        final e = raw is String ? raw : '';
        final color = e.isNotEmpty ? int.tryParse('FF$e', radix: 16) : null;
        return color != null ? Color(color) : item.color;
      },
    ).toList();
  }

  static bool get feedBackEnable =>
      _setting.get(SettingBoxKey.feedBackEnable, defaultValue: false);

  static int get picQuality => _asInt(
    _setting.get(SettingBoxKey.defaultPicQa, defaultValue: 10),
    10,
  );

  static DynamicBadgeMode get dynamicBadgeType => _enumAt(
    DynamicBadgeMode.values,
    _setting.get(
      SettingBoxKey.dynamicBadgeMode,
      defaultValue: DynamicBadgeMode.number.index,
    ),
    DynamicBadgeMode.number,
  );

  static DynamicBadgeMode get msgBadgeMode => _enumAt(
    DynamicBadgeMode.values,
    _setting.get(
      SettingBoxKey.msgBadgeMode,
      defaultValue: DynamicBadgeMode.number.index,
    ),
    DynamicBadgeMode.number,
  );

  static Set<MsgUnReadType> get msgUnReadTypeV2 {
    final raw = _setting.get(SettingBoxKey.msgUnReadTypeV2);
    if (raw is! List || raw.isEmpty) return MsgUnReadType.values.toSet();
    final values = MsgUnReadType.values;
    final result = <MsgUnReadType>{};
    for (final index in raw) {
      final i = switch (index) {
        final num n => n.toInt(),
        final String s => int.tryParse(s),
        _ => null,
      };
      if (i != null && i >= 0 && i < values.length) result.add(values[i]);
    }
    return result.isEmpty ? values.toSet() : result;
  }

  static NavigationBarType get defaultHomePage => _enumAt(
    NavigationBarType.values,
    defaultHomePageIndex,
    NavigationBarType.home,
  );

  static int get defaultHomePageIndex => _asInt(
    _setting.get(
      SettingBoxKey.defaultHomePage,
      defaultValue: NavigationBarType.home.index,
    ),
    NavigationBarType.home.index,
  );

  static int get previewQ => _asInt(
    _setting.get(SettingBoxKey.previewQuality, defaultValue: 100),
    100,
  );

  static double get smallCardWidth => _asDouble(
    _setting.get(SettingBoxKey.smallCardWidth, defaultValue: 240.0),
    240.0,
  );

  static double get recommendCardWidth => _asDouble(
    _setting.get(SettingBoxKey.recommendCardWidth, defaultValue: 240.0),
    240.0,
  );

  static UpPanelPosition get upPanelPosition => _enumAt(
    UpPanelPosition.values,
    _setting.get(
      SettingBoxKey.upPanelPosition,
      defaultValue: UpPanelPosition.leftFixed.index,
    ),
    UpPanelPosition.leftFixed,
  );

  static FullScreenMode get fullScreenMode {
    final raw = _setting.get(SettingBoxKey.fullScreenMode);
    if (raw == null) {
      final FullScreenMode mode = horizontalScreen && DeviceUtils.isTablet
          ? .none
          : .auto;
      _setting.put(SettingBoxKey.fullScreenMode, mode.index);
      return mode;
    }
    return _enumAt(FullScreenMode.values, raw, .auto);
  }

  static BtmProgressBehavior get btmProgressBehavior => _enumAt(
    BtmProgressBehavior.values,
    _setting.get(
      SettingBoxKey.btmProgressBehavior,
      defaultValue: BtmProgressBehavior.alwaysShow.index,
    ),
    BtmProgressBehavior.alwaysShow,
  );

  static SubtitlePrefType get subtitlePreferenceV2 => _enumAt(
    SubtitlePrefType.values,
    _setting.get(
      SettingBoxKey.subtitlePreferenceV2,
      defaultValue: SubtitlePrefType.off.index,
    ),
    SubtitlePrefType.off,
  );

  static bool get useRelativeSlide =>
      _setting.get(SettingBoxKey.useRelativeSlide, defaultValue: false);

  static int get sliderDuration => _asInt(
    _setting.get(SettingBoxKey.sliderDuration, defaultValue: 90),
    90,
  );

  static int get defaultVideoQa => _asInt(
    _setting.get(
      SettingBoxKey.defaultVideoQa,
      defaultValue: VideoQuality.super8k.code,
    ),
    VideoQuality.super8k.code,
  );

  static int get defaultVideoQaCellular => _asInt(
    _setting.get(
      SettingBoxKey.defaultVideoQaCellular,
      defaultValue: VideoQuality.high1080.code,
    ),
    VideoQuality.high1080.code,
  );

  static int get defaultAudioQa => _asInt(
    _setting.get(
      SettingBoxKey.defaultAudioQa,
      defaultValue: AudioQuality.hiRes.code,
    ),
    AudioQuality.hiRes.code,
  );

  static int get defaultAudioQaCellular => _asInt(
    _setting.get(
      SettingBoxKey.defaultAudioQaCellular,
      defaultValue: AudioQuality.k192.code,
    ),
    AudioQuality.k192.code,
  );

  static List<VideoDecodeFormatType> _decodeCodecList(dynamic codecs) {
    if (codecs is! List) return const <VideoDecodeFormatType>[];
    final result = <VideoDecodeFormatType>[];
    for (final item in codecs) {
      if (item is! String) continue;
      final match = VideoDecodeFormatType.values
          .where((e) => e.name == item)
          .firstOrNull;
      if (match != null && !result.contains(match)) result.add(match);
    }
    return result;
  }

  static List<VideoDecodeFormatType> get preferCodecs {
    final codecs = _decodeCodecList(_setting.get(SettingBoxKey.preferCodecs));
    if (codecs.isEmpty) return const <VideoDecodeFormatType>[.AVC, .AV1];
    return codecs;
  }

  static List<VideoDecodeFormatType> get preferCodecsCellular {
    final codecs = _decodeCodecList(
      _setting.get(SettingBoxKey.preferCodecsCellular),
    );
    if (codecs.isEmpty) return preferCodecs;
    return codecs;
  }

  static String get hardwareDecoding => _setting.get(
    SettingBoxKey.hardwareDecoding,
    defaultValue: HwDecType.kHwdec,
  );

  static String get videoSync =>
      _setting.get(SettingBoxKey.videoSync, defaultValue: 'audio');

  static String get autosync {
    final def = PlatformUtils.isDesktop ? '0' : '30';
    final raw = _setting.get(SettingBoxKey.autosync);
    if (raw == null) return def;
    final s = raw.toString().trim();
    return int.tryParse(s) != null ? s : def;
  }

  static CDNService get defaultCDNService {
    if (_setting.get(SettingBoxKey.CDNService) case final String cdnName) {
      return CDNService.values.where((e) => e.name == cdnName).firstOrNull ??
          CDNService.backupUrl;
    }
    return CDNService.backupUrl;
  }

  static String get banWordForRecommend =>
      _setting.get(SettingBoxKey.banWordForRecommend, defaultValue: '');

  static String get banWordForReply =>
      _setting.get(SettingBoxKey.banWordForReply, defaultValue: '');

  static String get banWordForZone =>
      _setting.get(SettingBoxKey.banWordForZone, defaultValue: '');

  static bool get appRcmd =>
      _setting.get(SettingBoxKey.appRcmd, defaultValue: true);

  /// 首页推荐来源。新键优先，旧版本只存了 [appRcmd] 布尔值，按原语义映射。
  static RcmdSource get rcmdSource {
    final index = _asInt(
      _setting.get(SettingBoxKey.rcmdSource, defaultValue: -1),
      -1,
    );
    if (index >= 0 && index < RcmdSource.values.length) {
      return RcmdSource.values[index];
    }
    return appRcmd ? RcmdSource.app : RcmdSource.web;
  }

  static String get systemProxyHost =>
      _setting.get(SettingBoxKey.systemProxyHost, defaultValue: '');

  static String get systemProxyPort =>
      _setting.get(SettingBoxKey.systemProxyPort, defaultValue: '');

  static DynamicsTabType get defaultDynamicType => _enumAt(
    DynamicsTabType.values,
    defaultDynamicTypeIndex,
    DynamicsTabType.all,
  );

  static int get defaultDynamicTypeIndex => _asInt(
    _setting.get(
      SettingBoxKey.defaultDynamicType,
      defaultValue: DynamicsTabType.all.index,
    ),
    DynamicsTabType.all.index,
  );

  static bool get showDynInteraction =>
      _setting.get(SettingBoxKey.showDynInteraction, defaultValue: true);

  static double get blockLimit => _asDouble(
    _setting.get(SettingBoxKey.blockLimit, defaultValue: 0.0),
    0.0,
  );

  static double get refreshDisplacement => _asDouble(
    _setting.get(
      SettingBoxKey.refreshDisplacement,
      defaultValue: PlatformUtils.isMobile ? 20.0 : 40.0,
    ),
    PlatformUtils.isMobile ? 20.0 : 40.0,
  );

  static String get blockUserID {
    String? blockUserID = _setting.get(SettingBoxKey.blockUserID);
    if (blockUserID == null || blockUserID.isEmpty) {
      blockUserID = Digest(
        List.generate(16, (_) => Utils.random.nextInt(256)),
      ).toString();
      _setting.put(SettingBoxKey.blockUserID, blockUserID);
    }
    return blockUserID;
  }

  static bool get blockToast =>
      _setting.get(SettingBoxKey.blockToast, defaultValue: true);

  static String get blockServer {
    final saved = _setting.get(SettingBoxKey.blockServer) as String?;
    if (saved == null || saved.isEmpty) {
      return SponsorBlockApi.server;
    }
    final normalized = SponsorBlockApi.normalizeServerUrl(saved);
    if (normalized.isEmpty ||
        SponsorBlockApi.deprecatedServers.contains(normalized)) {
      return SponsorBlockApi.server;
    }
    return normalized;
  }

  static bool get blockTrack =>
      _setting.get(SettingBoxKey.blockTrack, defaultValue: !kDebugMode);

  static bool get checkDynamic =>
      _setting.get(SettingBoxKey.checkDynamic, defaultValue: true);

  static int get dynamicPeriod => _asInt(
    _setting.get(SettingBoxKey.dynamicPeriod, defaultValue: 5),
    5,
  ).clamp(1, 1440);

  static FlexSchemeVariant get schemeVariant => _enumAt(
    FlexSchemeVariant.values,
    _setting.get(
      SettingBoxKey.schemeVariant,
      defaultValue: FlexSchemeVariant.material3Legacy.index,
    ),
    FlexSchemeVariant.material3Legacy,
  );

  static double get danmakuFontScaleFS => _setting.get(
    SettingBoxKey.danmakuFontScaleFS,
    defaultValue: PlatformUtils.isMobile ? 1.2 : 1.7,
  );

  static bool get danmakuMassiveMode =>
      _setting.get(SettingBoxKey.danmakuMassiveMode, defaultValue: false);

  static bool get danmakuFixedV =>
      _setting.get(SettingBoxKey.danmakuFixedV, defaultValue: false);

  static bool get danmakuStatic2Scroll =>
      _setting.get(SettingBoxKey.danmakuStatic2Scroll, defaultValue: false);

  static double get subtitleFontScale =>
      _setting.get(SettingBoxKey.subtitleFontScale, defaultValue: 1.0);

  static double get subtitleFontScaleFS =>
      _setting.get(SettingBoxKey.subtitleFontScaleFS, defaultValue: 1.5);

  static bool get showViewPoints =>
      _setting.get(SettingBoxKey.showViewPoints, defaultValue: true);

  static bool get showRelatedVideo =>
      _setting.get(SettingBoxKey.showRelatedVideo, defaultValue: true);

  static bool get showVideoReply =>
      _setting.get(SettingBoxKey.showVideoReply, defaultValue: true);

  static bool get showBangumiReply =>
      _setting.get(SettingBoxKey.showBangumiReply, defaultValue: true);

  static bool get alwaysExpandIntroPanel =>
      _setting.get(SettingBoxKey.alwaysExpandIntroPanel, defaultValue: false);

  static bool get expandIntroPanelH =>
      _setting.get(SettingBoxKey.expandIntroPanelH, defaultValue: false);

  static bool get horizontalSeasonPanel => _setting.get(
    SettingBoxKey.horizontalSeasonPanel,
    defaultValue: horizontalScreen,
  );

  static bool get horizontalMemberPage => _setting.get(
    SettingBoxKey.horizontalMemberPage,
    defaultValue: horizontalScreen,
  );

  static int? get replyLengthLimit {
    final length = _asInt(
      _setting.get(SettingBoxKey.replyLengthLimit, defaultValue: 6),
      6,
    );
    if (length <= 0) {
      return null;
    }
    return length;
  }

  static int get defaultPicQa =>
      _setting.get(SettingBoxKey.defaultPicQa, defaultValue: 10);

  static double get danmakuLineHeight => _asDouble(
    _setting.get(SettingBoxKey.danmakuLineHeight, defaultValue: 1.6),
    1.6,
  ).clamp(1.0, 5.0);

  static bool get showArgueMsg =>
      _setting.get(SettingBoxKey.showArgueMsg, defaultValue: true);

  static bool get reverseFromFirst =>
      _setting.get(SettingBoxKey.reverseFromFirst, defaultValue: true);

  static int get subtitlePaddingH =>
      _setting.get(SettingBoxKey.subtitlePaddingH, defaultValue: 24);

  static int get subtitlePaddingB =>
      _setting.get(SettingBoxKey.subtitlePaddingB, defaultValue: 24);

  static double get subtitleBgOpacity =>
      _setting.get(SettingBoxKey.subtitleBgOpacity, defaultValue: 0.67);

  static double get subtitleStrokeWidth =>
      _setting.get(SettingBoxKey.subtitleStrokeWidth, defaultValue: 2.0);

  static int get subtitleFontWeight =>
      _setting.get(SettingBoxKey.subtitleFontWeight, defaultValue: 5);

  static bool get badCertificateCallback =>
      _setting.get(SettingBoxKey.badCertificateCallback, defaultValue: false);

  static bool get continuePlayingPart =>
      _setting.get(SettingBoxKey.continuePlayingPart, defaultValue: true);

  static bool get cdnSpeedTest =>
      _setting.get(SettingBoxKey.cdnSpeedTest, defaultValue: true);

  static bool get cdnSpeedTestSerial =>
      _setting.get(SettingBoxKey.cdnSpeedTestSerial, defaultValue: true);

  static bool get autoUpdate =>
      _setting.get(SettingBoxKey.autoUpdate, defaultValue: true);

  static bool get horizontalPreview =>
      _setting.get(SettingBoxKey.horizontalPreview, defaultValue: false);

  static bool get openInBrowser =>
      _setting.get(SettingBoxKey.openInBrowser, defaultValue: false);

  static bool get savedRcmdTip =>
      _setting.get(SettingBoxKey.savedRcmdTip, defaultValue: true);

  static bool get showVipDanmaku =>
      _setting.get(SettingBoxKey.showVipDanmaku, defaultValue: true);

  static bool get mergeDanmaku =>
      _setting.get(SettingBoxKey.mergeDanmaku, defaultValue: false);

  static bool get showHotRcmd =>
      _setting.get(SettingBoxKey.showHotRcmd, defaultValue: false);

  static String get audioNormalization =>
      _setting.get(SettingBoxKey.audioNormalization, defaultValue: '0');

  static String get fallbackNormalization =>
      _setting.get(SettingBoxKey.fallbackNormalization, defaultValue: '0');

  static SuperResolutionType get superResolutionType {
    final raw = _setting.get(SettingBoxKey.superResolutionType);
    if (raw == null) return SuperResolutionType.disable;
    return SuperResolutionType.values.elementAtOrNull(_asInt(raw, -1)) ??
        SuperResolutionType.disable;
  }

  static bool get trialVipQuality =>
      _setting.get(SettingBoxKey.trialVipQuality, defaultValue: true);

  static bool get preInitPlayer =>
      _setting.get(SettingBoxKey.preInitPlayer, defaultValue: false);

  static bool get mainTabBarView =>
      _setting.get(SettingBoxKey.mainTabBarView, defaultValue: false);

  static bool get searchSuggestion =>
      _setting.get(SettingBoxKey.searchSuggestion, defaultValue: true);

  static bool get showDecorate =>
      _setting.get(SettingBoxKey.showDecorate, defaultValue: true);

  static bool get showMedal =>
      _setting.get(SettingBoxKey.showMedal, defaultValue: true);

  static bool get enableLivePhoto =>
      _setting.get(SettingBoxKey.enableLivePhoto, defaultValue: true);

  static bool get showSeekPreview =>
      _setting.get(SettingBoxKey.showSeekPreview, defaultValue: true);

  static bool get showDmChart =>
      _setting.get(SettingBoxKey.showDmChart, defaultValue: false);

  static bool get enableCommAntifraud =>
      _setting.get(SettingBoxKey.enableCommAntifraud, defaultValue: false);

  static bool get biliSendCommAntifraud =>
      Platform.isAndroid &&
      _setting.get(SettingBoxKey.biliSendCommAntifraud, defaultValue: false);

  static bool get enableCreateDynAntifraud =>
      _setting.get(SettingBoxKey.enableCreateDynAntifraud, defaultValue: false);

  static bool get coinWithLike =>
      _setting.get(SettingBoxKey.coinWithLike, defaultValue: false);

  static bool get isPureBlackTheme =>
      _setting.get(SettingBoxKey.isPureBlackTheme, defaultValue: false);

  static bool get antiGoodsDyn =>
      _setting.get(SettingBoxKey.antiGoodsDyn, defaultValue: false);

  static bool get antiGoodsReply =>
      _setting.get(SettingBoxKey.antiGoodsReply, defaultValue: false);

  static bool get expandDynLivePanel =>
      _setting.get(SettingBoxKey.expandDynLivePanel, defaultValue: false);

  static bool get slideDismissReplyPage => _setting.get(
    SettingBoxKey.slideDismissReplyPage,
    defaultValue: Platform.isIOS,
  );

  static bool get showFSActionItem =>
      _setting.get(SettingBoxKey.showFSActionItem, defaultValue: true);

  static bool get enableShrinkVideoSize =>
      _setting.get(SettingBoxKey.enableShrinkVideoSize, defaultValue: true);

  static bool get showDynActionBar =>
      _setting.get(SettingBoxKey.showDynActionBar, defaultValue: true);

  static bool get darkVideoPage =>
      _setting.get(SettingBoxKey.darkVideoPage, defaultValue: false);

  static bool get enableSlideVolumeBrightness => _setting.get(
    SettingBoxKey.enableSlideVolumeBrightness,
    defaultValue: true,
  );

  static bool get enableScrollVolume =>
      _setting.get(SettingBoxKey.enableScrollVolume, defaultValue: true);

  static bool get enableSlideFS =>
      _setting.get(SettingBoxKey.enableSlideFS, defaultValue: true);

  static int get retryCount => _asInt(
    _setting.get(SettingBoxKey.retryCount, defaultValue: 2),
    2,
  );

  static int get retryDelay => _asInt(
    _setting.get(SettingBoxKey.retryDelay, defaultValue: 500),
    500,
  );

  static int get liveQuality => _asInt(
    _setting.get(
      SettingBoxKey.liveQuality,
      defaultValue: LiveQuality.origin.code,
    ),
    LiveQuality.origin.code,
  );

  static int get liveQualityCellular => _asInt(
    _setting.get(
      SettingBoxKey.liveQualityCellular,
      defaultValue: LiveQuality.superHD.code,
    ),
    LiveQuality.superHD.code,
  );

  static FontWeight get appFontWeight {
    // TODO: remove next 2 version
    const appFontWeightV1 = 'appFontWeight';
    final rawV1 = _setting.get(appFontWeightV1);
    if (rawV1 != null) {
      _setting.delete(appFontWeightV1);
      final valV1 = _asInt(rawV1, -1);
      if (valV1 == -1) {
        return .normal;
      }
      _setting.put(SettingBoxKey.appFontWeightV2, valV1);
      return .values.elementAtOrNull(valV1) ?? .normal;
    }

    final raw = _setting.get(SettingBoxKey.appFontWeightV2);
    if (raw == null) return .normal;
    return .values.elementAtOrNull(_asInt(raw, FontWeight.normal.index)) ??
        .normal;
  }

  static bool get enableDragSubtitle =>
      _setting.get(SettingBoxKey.enableDragSubtitle, defaultValue: false);

  static int get fastForBackwardDuration => _asInt(
    _setting.get(SettingBoxKey.fastForBackwardDuration, defaultValue: 10),
    10,
  ).clamp(1, 600);

  static bool get recordSearchHistory =>
      _setting.get(SettingBoxKey.recordSearchHistory, defaultValue: true);

  static String get webdavUri =>
      _setting.get(SettingBoxKey.webdavUri, defaultValue: '');

  static String get webdavUsername =>
      _setting.get(SettingBoxKey.webdavUsername, defaultValue: '');

  static String get webdavPassword =>
      _setting.get(SettingBoxKey.webdavPassword, defaultValue: '');

  static String get webdavDirectory =>
      _setting.get(SettingBoxKey.webdavDirectory, defaultValue: '/');

  static bool get showPgcTimeline =>
      _setting.get(SettingBoxKey.showPgcTimeline, defaultValue: true);

  static num get maxCacheSize {
    final raw = _setting.get(SettingBoxKey.maxCacheSize);
    if (raw is num && raw > 0) return raw;
    return 1 << 30;
  }

  static bool get optTabletNav =>
      _setting.get(SettingBoxKey.optTabletNav, defaultValue: true);

  static bool get horizontalScreen {
    final raw = _setting.get(SettingBoxKey.horizontalScreen);
    if (raw == null) {
      final isTablet = DeviceUtils.isTablet;
      _setting.put(SettingBoxKey.horizontalScreen, isTablet);
      return isTablet;
    }
    return _asBool(raw, DeviceUtils.isTablet);
  }

  static String get banWordForDyn =>
      _setting.get(SettingBoxKey.banWordForDyn, defaultValue: '');

  static bool get enableLog =>
      _setting.get(SettingBoxKey.enableLog, defaultValue: true);

  static bool get disableAudioCDN =>
      _setting.get(SettingBoxKey.disableAudioCDN, defaultValue: false);

  static int get minDurationForRcmd =>
      _setting.get(SettingBoxKey.minDurationForRcmd, defaultValue: 0);

  static int get minPlayForRcmd =>
      _setting.get(SettingBoxKey.minPlayForRcmd, defaultValue: 0);

  static int get minLikeRatioForRecommend =>
      _setting.get(SettingBoxKey.minLikeRatioForRecommend, defaultValue: 0);

  static bool get exemptFilterForFollowed =>
      _setting.get(SettingBoxKey.exemptFilterForFollowed, defaultValue: true);

  static bool get applyFilterToRelatedVideos => _setting.get(
    SettingBoxKey.applyFilterToRelatedVideos,
    defaultValue: true,
  );

  static bool get enableBackgroundPlay =>
      _setting.get(SettingBoxKey.enableBackgroundPlay, defaultValue: true);

  static bool get disableLikeMsg =>
      _setting.get(SettingBoxKey.disableLikeMsg, defaultValue: false);

  static bool get enableWordRe =>
      _setting.get(SettingBoxKey.enableWordRe, defaultValue: false);

  static bool get autoExitFullscreen =>
      _setting.get(SettingBoxKey.enableAutoExit, defaultValue: true);

  static bool get autoPlayEnable =>
      _setting.get(SettingBoxKey.autoPlayEnable, defaultValue: false);

  static bool get pipNoDanmaku =>
      _setting.get(SettingBoxKey.pipNoDanmaku, defaultValue: false);

  static bool get enableVerticalExpand =>
      _setting.get(SettingBoxKey.enableVerticalExpand, defaultValue: false);

  static double get defaultTextScale => _asDouble(
    _setting.get(SettingBoxKey.defaultTextScale, defaultValue: 1.0),
    1.0,
  );

  static double get uiScale => _asDouble(
    _setting.get(SettingBoxKey.uiScale, defaultValue: 1.0),
    1.0,
  ).clamp(0.5, 2.0);

  static bool get dynamicsWaterfallFlow => _setting.get(
    SettingBoxKey.dynamicsWaterfallFlow,
    defaultValue: horizontalScreen,
  );

  static bool get hideTopBar => _setting.get(
    SettingBoxKey.hideTopBar,
    defaultValue: PlatformUtils.isMobile,
  );

  static bool get hideBottomBar => _setting.get(
    SettingBoxKey.hideBottomBar,
    defaultValue: PlatformUtils.isMobile,
  );

  static BarHideType get barHideType => _enumAt(
    BarHideType.values,
    _setting.get(
      SettingBoxKey.barHideType,
      defaultValue: BarHideType.sync.index,
    ),
    BarHideType.sync,
  );

  static bool get enableSearchWord =>
      _setting.get(SettingBoxKey.enableSearchWord, defaultValue: false);

  static bool get useSideBar => _setting.get(
    SettingBoxKey.useSideBar,
    defaultValue: PlatformUtils.isDesktop,
  );

  static bool get hideSideBarLabel =>
      _setting.get(SettingBoxKey.hideSideBarLabel, defaultValue: false);

  static bool get dynamicsShowAllFollowedUp => _setting.get(
    SettingBoxKey.dynamicsShowAllFollowedUp,
    defaultValue: false,
  );

  static bool get enableShowDanmaku =>
      _setting.get(SettingBoxKey.enableShowDanmaku, defaultValue: true);

  static bool get enableShowLiveDanmaku =>
      _setting.get(SettingBoxKey.enableShowLiveDanmaku, defaultValue: true);

  static bool get enableQuickFav =>
      _setting.get(SettingBoxKey.enableQuickFav, defaultValue: false);

  static bool get p1080 =>
      _setting.get(SettingBoxKey.p1080, defaultValue: true);

  static int get customColor => _asInt(
    _setting.get(SettingBoxKey.customColor, defaultValue: 0),
    0,
  );

  static bool get dynamicColor =>
      !Platform.isIOS &&
      _asBool(_setting.get(SettingBoxKey.dynamicColor, defaultValue: true), true);

  static bool get enableSystemProxy =>
      _setting.get(SettingBoxKey.enableSystemProxy, defaultValue: false);

  static bool get enableHttp2 =>
      _setting.get(SettingBoxKey.enableHttp2, defaultValue: false);

  static ReplySortType get replySortType => _enumAt(
    ReplySortType.values,
    _setting.get(
      SettingBoxKey.replySortType,
      defaultValue: ReplySortType.hot.index,
    ),
    ReplySortType.hot,
  );

  static ReplySortType get reply2SortType => _enumAt(
    ReplySortType.values,
    _setting.get(
      SettingBoxKey.reply2SortType,
      defaultValue: ReplySortType.time.index,
    ),
    ReplySortType.time,
  );

  static DynamicBadgeMode get dynamicBadgeMode => _enumAt(
    DynamicBadgeMode.values,
    _setting.get(
      SettingBoxKey.dynamicBadgeMode,
      defaultValue: DynamicBadgeMode.number.index,
    ),
    DynamicBadgeMode.number,
  );

  static bool get enableMYBar =>
      _setting.get(SettingBoxKey.enableMYBar, defaultValue: true);

  static Transition get pageTransition => _enumAt(
    Transition.values,
    _setting.get(
      SettingBoxKey.pageTransition,
      defaultValue: Transition.native.index,
    ),
    Transition.native,
  );

  static bool get enableQuickDouble =>
      _setting.get(SettingBoxKey.enableQuickDouble, defaultValue: true);

  static bool get fullScreenGestureReverse =>
      _setting.get(SettingBoxKey.fullScreenGestureReverse, defaultValue: false);

  static bool get autoPiP =>
      _setting.get(SettingBoxKey.autoPiP, defaultValue: false);

  static bool get enableSponsorBlock =>
      _setting.get(SettingBoxKey.enableSponsorBlock, defaultValue: false);

  static bool get enableHA =>
      _setting.get(SettingBoxKey.enableHA, defaultValue: true);

  static Set<int> get danmakuBlockType => Set<int>.from(
    _setting.get(SettingBoxKey.danmakuBlockType, defaultValue: const <int>{}),
  );

  static int get danmakuWeight =>
      _setting.get(SettingBoxKey.danmakuWeight, defaultValue: 0);

  static double get danmakuShowArea =>
      _setting.get(SettingBoxKey.danmakuShowArea, defaultValue: 0.5);

  static double get danmakuOpacity =>
      _setting.get(SettingBoxKey.danmakuOpacity, defaultValue: 1.0);

  static double get danmakuFontScale => _setting.get(
    SettingBoxKey.danmakuFontScale,
    defaultValue: PlatformUtils.isMobile ? 1.0 : 1.4,
  );

  static double get danmakuDuration =>
      _setting.get(SettingBoxKey.danmakuDuration, defaultValue: 7.0);

  static double get danmakuStaticDuration =>
      _setting.get(SettingBoxKey.danmakuStaticDuration, defaultValue: 4.0);

  static double get danmakuStrokeWidth => _setting.get(
    SettingBoxKey.danmakuStrokeWidth,
    defaultValue: PlatformUtils.isMobile ? 1.5 : 2.5,
  );

  static int get danmakuFontWeight => _setting.get(
    SettingBoxKey.danmakuFontWeight,
    defaultValue: PlatformUtils.isMobile ? 5 : 6,
  );

  static bool get enableLongShowControl =>
      _setting.get(SettingBoxKey.enableLongShowControl, defaultValue: false);

  static double get bufferSize {
    final defaultBuf = PlatformUtils.isMobile ? 128.0 : 256.0;
    final val = _asDouble(_setting.get(SettingBoxKey.bufferSize), defaultBuf);
    return (val <= 0 ? defaultBuf : val).clamp(32.0, 2048.0);
  }

  static double get bufferSec {
    final val = _asDouble(_setting.get(SettingBoxKey.bufferSec), 120.0);
    return (val <= 0 ? 120.0 : val).clamp(8.0, 300.0);
  }

  /// 直播流前向缓冲区大小（MB），0 表示跟随 [bufferSize] 的两倍
  static double get liveBufferSize {
    final val = _asDouble(
      _setting.get(SettingBoxKey.liveBufferSize, defaultValue: 0.0),
      0.0,
    );
    if (val <= 0) return 0.0;
    return val.clamp(0.0, 2048.0);
  }

  /// 直播流缓冲时长上限（s），0 表示不限制
  static double get liveBufferSec {
    final val = _asDouble(
      _setting.get(SettingBoxKey.liveBufferSec, defaultValue: 0.0),
      0.0,
    );
    if (val <= 0) return 0.0;
    return val.clamp(0.0, 300.0);
  }

  static Map<String, String> initBuffer([double playbackSpeed = 1.0]) {
    final bufSec = Pref.bufferSec.clamp(8.0, 300.0);
    final maxBytes = (Pref.bufferSize.clamp(32.0, 2048.0) * 0x100000).toInt();
    // A long readahead makes mpv pause until that window is filled, which
    // shows up as stutter after seek and during speed changes.
    final readahead = bufSec.clamp(8.0, playbackSpeed > 1.05 ? 40.0 : 20.0);
    return {
      'cache': 'yes',
      'cache-secs': bufSec.toStringAsFixed(3),
      'demuxer-readahead-secs': readahead.toStringAsFixed(3),
      'demuxer-hysteresis-secs': '0',
      'demuxer-donate-buffer': 'no',
      'cache-pause': 'yes',
      'cache-pause-initial': 'no',
      'cache-pause-wait': '0.4',
      'demuxer-max-bytes': maxBytes.toString(),
      'demuxer-max-back-bytes': '${32 * 0x100000}',
    };
  }

  static Map<String, String> initLiveBuffer([
    int Function(int rawBytes)? resolveMaxBytes,
  ]) {
    final liveBufMb = liveBufferSize;
    final effectiveSizeMb = liveBufMb > 0
        ? liveBufMb
        : (bufferSize * 2).clamp(32.0, 2048.0);
    final rawMaxBytes = (effectiveSizeMb * 0x100000).toInt();
    final maxBytes =
        resolveMaxBytes != null ? resolveMaxBytes(rawMaxBytes) : rawMaxBytes;
    final buffer = {
      'cache': 'yes',
      'demuxer-max-bytes': maxBytes.toString(),
      'demuxer-max-back-bytes': '0',
    };
    final sec = Pref.liveBufferSec;
    if (sec > 0) {
      buffer['cache-secs'] = sec.toStringAsFixed(3);
      buffer['demuxer-hysteresis-secs'] = (sec / 1.5).toStringAsFixed(3);
    }
    return buffer;
  }

  static String get audioOutput => _setting.get(
    SettingBoxKey.audioOutput,
    defaultValue: AudioOutput.defaultValue,
  );

  static bool get enableAi =>
      _setting.get(SettingBoxKey.enableAi, defaultValue: false);

  static bool get enableAiTranslate =>
      _setting.get(SettingBoxKey.enableAiTranslate, defaultValue: true);

  static List<int>? get playerBottomBarSort =>
      _setting.get(SettingBoxKey.playerBottomBarSort);

  static bool get enableOnlineTotal =>
      _setting.get(SettingBoxKey.enableOnlineTotal, defaultValue: false);

  static bool get autoEnterFullScreen =>
      _setting.get(SettingBoxKey.enableAutoEnter, defaultValue: false);

  static bool get enableAutoLongPressSpeed =>
      _setting.get(SettingBoxKey.enableAutoLongPressSpeed, defaultValue: false);

  static double get playSpeedDefault => _asDouble(
    _video.get(VideoBoxKey.playSpeedDefault, defaultValue: 1.0),
    1.0,
  );

  static double get longPressSpeedDefault => _asDouble(
    _video.get(VideoBoxKey.longPressSpeedDefault, defaultValue: 3.0),
    3.0,
  );

  static bool get defaultShowComment =>
      _setting.get(SettingBoxKey.defaultShowComment, defaultValue: false);

  static bool get enableTrending =>
      _setting.get(SettingBoxKey.enableHotKey, defaultValue: true);

  static bool get enableSearchRcmd =>
      _setting.get(SettingBoxKey.enableSearchRcmd, defaultValue: true);

  static bool get enableSaveLastData =>
      _setting.get(SettingBoxKey.enableSaveLastData, defaultValue: true);

  static double get defaultToastOp => _asDouble(
    _setting.get(SettingBoxKey.defaultToastOp, defaultValue: 1.0),
    1.0,
  );

  static PlayRepeat get playRepeat => _enumAt(
    PlayRepeat.values,
    _video.get(VideoBoxKey.playRepeat, defaultValue: PlayRepeat.pause.index),
    PlayRepeat.pause,
  );

  static int get cacheVideoFit =>
      _video.get(VideoBoxKey.cacheVideoFit, defaultValue: 1);

  static bool get continuePlayInBackground =>
      _setting.get(SettingBoxKey.continuePlayInBackground, defaultValue: false);

  static bool get directExitOnBack =>
      _setting.get(SettingBoxKey.directExitOnBack, defaultValue: false);

  static bool get historyPause =>
      _localCache.get(LocalCacheKey.historyPause, defaultValue: false);

  static int? get quickFavId => _setting.get(SettingBoxKey.quickFavId);

  static bool get tempPlayerConf =>
      _setting.get(SettingBoxKey.tempPlayerConf, defaultValue: false);

  static Color? get reduceLuxColor {
    final raw = _setting.get(SettingBoxKey.reduceLuxColor);
    if (raw == null) return null;
    final color = _asInt(raw, 0xFFFFFFFF);
    if (color != 0xFFFFFFFF) return Color(color);
    return null;
  }

  static bool get showFsScreenshotBtn =>
      _setting.get(SettingBoxKey.showFsScreenshotBtn, defaultValue: true);

  static bool get showFsLockBtn =>
      _setting.get(SettingBoxKey.showFsLockBtn, defaultValue: true);

  static bool get silentDownImg =>
      _setting.get(SettingBoxKey.silentDownImg, defaultValue: false);

  static String get buvid {
    String? value = _setting.get(SettingBoxKey.buvid);
    if (value != null) return value;

    value = _localCache.get(SettingBoxKey.buvid);
    if (value != null) {
      _setting.put(SettingBoxKey.buvid, value);
      _localCache.delete(SettingBoxKey.buvid);
    } else {
      value = LoginUtils.generateBuvid();
      GStorage.setting.put(SettingBoxKey.buvid, value);
    }

    return value;
  }

  static bool get showMemberShop =>
      _setting.get(SettingBoxKey.showMemberShop, defaultValue: false);

  static SuperChatType get superChatType => _enumAt(
    SuperChatType.values,
    _setting.get(
      SettingBoxKey.superChatType,
      defaultValue: SuperChatType.valid.index,
    ),
    SuperChatType.valid,
  );

  static double get fullScreenSCWidth => _asDouble(
    _setting.get(
      SettingBoxKey.fullScreenSCWidth,
      defaultValue: kFullScreenSCWidth,
    ),
    kFullScreenSCWidth,
  );

  static bool get enableFullScreenSC =>
      _setting.get(SettingBoxKey.enableFullScreenSC, defaultValue: true);

  static double get fullScreenSCOpacity => _asDouble(
    _setting.get(SettingBoxKey.fullScreenSCOpacity, defaultValue: 1.0),
    1.0,
  );

  static double get fullScreenSCScale => _asDouble(
    _setting.get(SettingBoxKey.fullScreenSCScale, defaultValue: 1.0),
    1.0,
  );

  static bool get minimizeOnExit =>
      _setting.get(SettingBoxKey.minimizeOnExit, defaultValue: true);

  static Size get windowSize {
    final List<double>? size = _asDoubleList(
      _setting.get(SettingBoxKey.windowSize),
      exactLength: 2,
    );
    return size == null || size[0] <= 0 || size[1] <= 0
        ? const Size(1180.0, 720.0)
        : Size(size[0], size[1]);
  }

  static List<double>? get windowPosition => _asDoubleList(
    _setting.get(SettingBoxKey.windowPosition),
    exactLength: 2,
  );

  static bool get isWindowMaximized =>
      _setting.get(SettingBoxKey.isWindowMaximized, defaultValue: false);

  static bool get keyboardControl =>
      _setting.get(SettingBoxKey.keyboardControl, defaultValue: true);

  static bool get pauseOnMinimize =>
      _setting.get(SettingBoxKey.pauseOnMinimize, defaultValue: false);

  static bool get showWindowTitleBar =>
      _setting.get(SettingBoxKey.showWindowTitleBar, defaultValue: true);

  static double get desktopVolume => _asDouble(
    _setting.get(SettingBoxKey.desktopVolume, defaultValue: 1.0),
    1.0,
  );

  static SkipType get pgcSkipType => _enumAt(
    SkipType.values,
    _setting.get(SettingBoxKey.pgcSkipType) ?? SkipType.skipOnce.index,
    SkipType.skipOnce,
  );

  static PlayRepeat get audioPlayMode => _enumAt(
    PlayRepeat.values,
    _setting.get(SettingBoxKey.audioPlayMode) ?? PlayRepeat.listOrder.index,
    PlayRepeat.listOrder,
  );

  static bool get enablePlayAll =>
      _setting.get(SettingBoxKey.enablePlayAll, defaultValue: true);

  static bool get enableTapDm =>
      _setting.get(SettingBoxKey.enableTapDm, defaultValue: true);

  static bool get enableTwoFingerDoubleTapDm => _setting.get(
    SettingBoxKey.enableTwoFingerDoubleTapDm,
    defaultValue: true,
  );

  static bool get showTrayIcon =>
      _setting.get(SettingBoxKey.showTrayIcon, defaultValue: true);

  static bool get setSystemBrightness =>
      _setting.get(SettingBoxKey.setSystemBrightness, defaultValue: false);

  static String? get downloadPath => _setting.get(SettingBoxKey.downloadPath);

  static String? get imageSavePath => _setting.get(SettingBoxKey.imageSavePath);

  static String? get liveCdnUrl => _setting.get(SettingBoxKey.liveCdnUrl);

  static bool get showBatteryLevel => _setting.get(
    SettingBoxKey.showBatteryLevel,
    defaultValue: PlatformUtils.isMobile,
  );

  static FollowOrderType get followOrderType => _enumAt(
    FollowOrderType.values,
    _setting.get(
      SettingBoxKey.followOrderType,
      defaultValue: FollowOrderType.def.index,
    ),
    FollowOrderType.def,
  );

  static bool get enableImgMenu =>
      _setting.get(SettingBoxKey.enableImgMenu, defaultValue: false);

  static bool get showDynDispute =>
      _setting.get(SettingBoxKey.showDynDispute, defaultValue: false);

  static double get touchSlopH {
    final val = _asDouble(
      _setting.get(
        SettingBoxKey.touchSlopH,
        defaultValue: deviceTouchSlop + 6.0,
      ),
      deviceTouchSlop + 6.0,
    );
    return val > 0 ? val : deviceTouchSlop + 6.0;
  }

  static bool get saveReply =>
      _setting.get(SettingBoxKey.saveReply, defaultValue: true);

  static bool get floatingNavBar =>
      _setting.get(SettingBoxKey.floatingNavBar, defaultValue: false);

  static bool get removeSafeArea =>
      _setting.get(SettingBoxKey.removeSafeArea, defaultValue: false);

  static int get angleDegrees => _asInt(
    _setting.get(SettingBoxKey.angleDegrees, defaultValue: 30),
    30,
  ).clamp(1, 90);

  static double get playerVolume => // mobile
      _asDouble(
        _setting.get(SettingBoxKey.playerVolume, defaultValue: 100.0),
        100.0,
      );

  static double get maxVolume => // desktop
      _asDouble(_setting.get(SettingBoxKey.maxVolume, defaultValue: 2.0), 2.0);

  static List? get liveStream => _setting.get(SettingBoxKey.liveStream);

  static bool get enableDocProvider =>
      _setting.get(SettingBoxKey.enableDocProvider, defaultValue: false);

  static bool get enableEmoteTooltip =>
      _setting.get(SettingBoxKey.enableEmoteTooltip, defaultValue: false);

  static String get videoOutput =>
      _setting.get(SettingBoxKey.videoOutput, defaultValue: '');

  static bool get enableHDR => _asBool(
    _setting.get(SettingBoxKey.enableHDR, defaultValue: true),
    true,
  );

  static bool get enableLandscapeAutoFullscreen =>
      _setting.get(SettingBoxKey.enableLandscapeAutoFullscreen, defaultValue: false);

  static String get apiHKUrl =>
      _setting.get(SettingBoxKey.apiHKUrl, defaultValue: '');

  static int get forwardFastDuration => _asInt(
    _setting.get(SettingBoxKey.forwardFastDuration) ??
        _setting.get(SettingBoxKey.fastForBackwardDuration),
    10,
  ).clamp(1, 600);

  static int get backwardFastDuration => _asInt(
    _setting.get(SettingBoxKey.backwardFastDuration) ??
        _setting.get(SettingBoxKey.fastForBackwardDuration),
    10,
  ).clamp(1, 600);

  static String get renderGpuMode =>
      _setting.get(SettingBoxKey.renderGpuMode, defaultValue: 'auto');

  static String get renderGpuName =>
      _setting.get(SettingBoxKey.renderGpuName, defaultValue: '');

  static bool get d3d11FlipModel => _asBool(
    _setting.get(SettingBoxKey.d3d11FlipModel, defaultValue: true),
    true,
  );

  static bool get adaptiveGpuVram => _asBool(
    _setting.get(SettingBoxKey.adaptiveGpuVram, defaultValue: true),
    true,
  );

  static Set<MineTabType> get mineTabs {
    final raw = _setting.get(SettingBoxKey.mineTabs);
    if (raw is! List) return MineTabType.kDefault;
    return {
      for (final index in raw)
        if (index is int && index >= 0 && index < MineTabType.values.length)
          MineTabType.values[index],
    };
  }

  static bool get blockAtOnlyReply =>
      _setting.get(SettingBoxKey.blockAtOnlyReply, defaultValue: false);

  static int? get blockReplyAtCount =>
      _setting.get(SettingBoxKey.blockReplyAtCount);

  static bool get filterIntro =>
      _setting.get(SettingBoxKey.filterIntro, defaultValue: false);

  static int get foldDepth => _asInt(
    _setting.get(SettingBoxKey.foldDepth, defaultValue: 0),
    0,
  ).clamp(0, 18);

  static bool get showRefreshFAB =>
      _setting.get(SettingBoxKey.showRefreshFAB, defaultValue: true);

  static bool get cachePlayInfo =>
      _setting.get(SettingBoxKey.cachePlayInfo, defaultValue: true);

  static bool get autoWearMedal =>
      _setting.get(SettingBoxKey.autoWearMedal, defaultValue: false);

  static bool get pgcTimelineNightMode =>
      _asBool(_setting.get(SettingBoxKey.pgcTimelineNightMode), false);

  static bool get exactNumberFormat =>
      _asBool(_setting.get(SettingBoxKey.exactNumberFormat), false);

  static bool get autoLikeVideo =>
      _asBool(_setting.get(SettingBoxKey.autoLikeVideo), false);

  static bool get filterDynBlocked =>
      _asBool(_setting.get(SettingBoxKey.filterDynBlocked), false);

  static bool get filterDynReservation =>
      _asBool(_setting.get(SettingBoxKey.filterDynReservation), false);

  static bool get liveDoubleTapPause =>
      _asBool(_setting.get(SettingBoxKey.liveDoubleTapPause), false);

  static bool get autoConvertSubtitleT2S =>
      _asBool(_setting.get(SettingBoxKey.autoConvertSubtitleT2S), false);

  static bool get enableSleepReminder =>
      _asBool(_setting.get(SettingBoxKey.enableSleepReminder), false);

  static int get sleepReminderStart => _asInt(
    _setting.get(SettingBoxKey.sleepReminderStart),
    23 * 60,
  ).clamp(0, 1439);

  static int get sleepReminderEnd => _asInt(
    _setting.get(SettingBoxKey.sleepReminderEnd),
    7 * 60,
  ).clamp(0, 1439);

  static bool get enableNoticePolling =>
      _asBool(_setting.get(SettingBoxKey.enableNoticePolling), true);

  static int get noticePollIntervalSec => _asInt(
    _setting.get(SettingBoxKey.noticePollIntervalSec),
    60,
  ).clamp(20, 1800);

  static bool get showNoticeAlertBanner =>
      _asBool(_setting.get(SettingBoxKey.showNoticeAlertBanner), true);

  static bool get showCardPartitionBadge =>
      _asBool(_setting.get(SettingBoxKey.showCardPartitionBadge), true);

  static bool get storyAutoPlayNext =>
      _asBool(_setting.get(SettingBoxKey.storyAutoPlayNext), false);

  static bool get enableAiAgentAutonomous =>
      _asBool(_setting.get(SettingBoxKey.enableAiAgentAutonomous), false);

  static int get aiAgentHeartbeatMinutes => _asInt(
    _setting.get(SettingBoxKey.aiAgentHeartbeatMinutes),
    5,
  ).clamp(1, 1440);

  static InAppPipPosition get inAppPipPosition => _enumAt(
    InAppPipPosition.values,
    _setting.get(SettingBoxKey.inAppPipPosition),
    InAppPipPosition.bottomRight,
  );

  static double get inAppPipCustomXRatio => _asDouble(
    _setting.get(SettingBoxKey.inAppPipCustomXRatio),
    0.92,
  ).clamp(0.0, 1.0);

  static double get inAppPipCustomYRatio => _asDouble(
    _setting.get(SettingBoxKey.inAppPipCustomYRatio),
    0.88,
  ).clamp(0.0, 1.0);

  static double get inAppPipScale => _asDouble(
    _setting.get(SettingBoxKey.inAppPipScale),
    1.0,
  ).clamp(0.55, 2.2);

  static bool get enableMultitaskDock =>
      _asBool(_setting.get(SettingBoxKey.enableMultitaskDock), true);

  static bool get autoFallbackPip =>
      _asBool(_setting.get(SettingBoxKey.autoFallbackPip), true);

  static bool get enableSwipeUpSpeedLock =>
      _asBool(_setting.get(SettingBoxKey.enableSwipeUpSpeedLock), true);

  static bool get danmakuMergeSmart =>
      _asBool(_setting.get(SettingBoxKey.danmakuMergeSmart), true);

  static int get danmakuMergeWindowSec => _asInt(
    _setting.get(SettingBoxKey.danmakuMergeWindowSec),
    20,
  ).clamp(5, 120);

  static int get danmakuMergeSensitivity => _asInt(
    _setting.get(SettingBoxKey.danmakuMergeSensitivity),
    1,
  ).clamp(0, 2);

  static bool get danmakuMergeEnablePinyin =>
      _asBool(_setting.get(SettingBoxKey.danmakuMergeEnablePinyin), true);

  static bool get preferWebShareCard =>
      _asBool(_setting.get(SettingBoxKey.preferWebShareCard), false);

  static bool get autoClaimVipBenefits =>
      _asBool(_setting.get(SettingBoxKey.autoClaimVipBenefits), false);

  static String get vipBenefitLastClaimDay =>
      _setting.get(SettingBoxKey.vipBenefitLastClaimDay)?.toString() ?? '';

  static bool get disableLiveRoomSwipe =>
      _asBool(_setting.get(SettingBoxKey.disableLiveRoomSwipe), false);

  static bool get motionEnabled =>
      _asBool(_setting.get(SettingBoxKey.motionEnabled), true);

  static int get motionPreset =>
      _asInt(_setting.get(SettingBoxKey.motionPreset), 0).clamp(0, 4);

  static double get motionScale =>
      _asDouble(_setting.get(SettingBoxKey.motionScale), 0.85).clamp(0.0, 2.0);

  static int get pageTransitionDurationMs => _asInt(
    _setting.get(SettingBoxKey.pageTransitionDurationMs),
    220,
  ).clamp(80, 600);

  static int get motionRouteStyle =>
      _asInt(_setting.get(SettingBoxKey.motionRouteStyle), 0).clamp(0, 2);

  static bool get motionHeroEnabled =>
      _asBool(_setting.get(SettingBoxKey.motionHeroEnabled), true);

  static bool get motionNavTabTransition =>
      _asBool(_setting.get(SettingBoxKey.motionNavTabTransition), true);

  static bool get motionListAnimation =>
      _asBool(_setting.get(SettingBoxKey.motionListAnimation), true);

  static int get motionListStyle =>
      _asInt(_setting.get(SettingBoxKey.motionListStyle), 0).clamp(0, 3);

  static bool get motionMicroInteraction =>
      _asBool(_setting.get(SettingBoxKey.motionMicroInteraction), true);

  static int get motionDialogStyle =>
      _asInt(_setting.get(SettingBoxKey.motionDialogStyle), 0).clamp(0, 3);

  static int get motionImageFadeMs =>
      _asInt(_setting.get(SettingBoxKey.motionImageFadeMs), 100).clamp(0, 400);

  static bool get motionPredictiveBack =>
      _asBool(_setting.get(SettingBoxKey.motionPredictiveBack), true);

  static bool get motionEdgeSwipeBack =>
      _asBool(_setting.get(SettingBoxKey.motionEdgeSwipeBack), true);

  static bool get dynCompactMode =>
      _asBool(_setting.get(SettingBoxKey.dynCompactMode), false);

  static bool get dynHideRepost =>
      _asBool(_setting.get(SettingBoxKey.dynHideRepost), false);

  static bool get dynShowFilterBar =>
      _asBool(_setting.get(SettingBoxKey.dynShowFilterBar), false);

  static String? get customPlaybackDevices =>
      _setting.get(SettingBoxKey.customPlaybackDevices)?.toString();

  static String? get selectedPlaybackDeviceId =>
      _setting.get(SettingBoxKey.selectedPlaybackDeviceId)?.toString();

  static UiDesignStyle get uiDesignStyle {
    try {
      final idx = _asInt(
        _setting.get(
          SettingBoxKey.uiDesignStyle,
          defaultValue: UiDesignStyle.material.index,
        ),
        UiDesignStyle.material.index,
      );
      return UiDesignStyle.values[idx.clamp(0, UiDesignStyle.values.length - 1)];
    } catch (_) {
      return UiDesignStyle.material;
    }
  }

  static bool get linuxContainerEnabled =>
      _asBool(_setting.get(SettingBoxKey.linuxContainerEnabled), false);

  static String? get linuxContainerConfigRaw =>
      _setting.get(SettingBoxKey.linuxContainerConfig)?.toString();

  static bool get agentProxyEnabled =>
      _asBool(_setting.get(SettingBoxKey.agentProxyEnabled), false);

  static String? get agentProxyConfigRaw =>
      _setting.get(SettingBoxKey.agentProxyConfig)?.toString();

  static bool get enableAiAccountBadge =>
      _asBool(_setting.get(SettingBoxKey.enableAiAccountBadge), true);

  static bool get autoProbeReplyAiAccount =>
      _asBool(_setting.get(SettingBoxKey.autoProbeReplyAiAccount), true);
}
