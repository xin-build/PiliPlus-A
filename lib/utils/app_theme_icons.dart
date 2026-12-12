import 'dart:math' as math;

import 'package:PiliPlus/common/widgets/custom_icon.dart';
import 'package:PiliPlus/models/common/theme/ui_design_style.dart';
import 'package:PiliPlus/utils/design_style.dart';
import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoIcons;
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:material_design_icons_flutter/material_design_icons_flutter.dart';
import 'package:material_ui/material_ui.dart';

/// 语义化跨主题图标角色：
/// - Material：原生 Material Design 3 图标
/// - Miuix：HyperOS / SF 风格圆润线性与填充双态图标（CupertinoIcons + 连续超椭圆自定义矢量）
/// - Fluent：WinUI 3 / Segoe Fluent 精细等宽几何线性与镂空填充矢量图标
enum AppIconRole {
  home,
  dynamics,
  mine,
  search,
  settings,
  back,
  forward,
  chevronRight,
  chevronLeft,
  chevronUp,
  chevronDown,
  arrowUp,
  arrowDown,
  unfoldMore,
  close,
  check,
  checkCircle,
  add,
  minus,
  more,
  moreHoriz,
  refresh,
  sync,
  restore,
  filter,
  sort,
  notifications,
  notificationsOff,
  message,
  comment,
  forum,
  reply,
  send,
  menu,
  grid,
  themeLight,
  themeDark,
  themeSystem,
  styleMaterial,
  styleMiuix,
  styleFluent,
  palette,
  brush,
  motion,
  tune,
  brightness,
  incognito,
  incognitoOff,
  switchAccount,
  together,
  privacy,
  verified,
  login,
  logout,
  visibility,
  visibilityOff,
  cookie,
  password,
  recommend,
  hot,
  live,
  video,
  play,
  pause,
  stop,
  skipNext,
  skipPrev,
  repeat,
  danmaku,
  danmakuOff,
  subtitles,
  subtitleOff,
  hdQuality,
  experiment,
  extension,
  webdav,
  cloud,
  about,
  help,
  warning,
  error,
  systemUpdate,
  clean,
  lock,
  unlock,
  block,
  speed,
  speaker,
  speakerGroup,
  volumeLow,
  volumeOff,
  headphones,
  music,
  soundbar,
  cast,
  screen,
  expandFull,
  compress,
  fullscreenExit,
  rotateScreen,
  history,
  later,
  timer,
  sleep,
  favorite,
  heart,
  thumbUp,
  thumbDown,
  subscription,
  download,
  upload,
  share,
  openExternal,
  folder,
  archive,
  bookmark,
  pin,
  tag,
  aiAgent,
  sparkle,
  robot,
  workshop,
  mall,
  cart,
  gift,
  ticket,
  shipping,
  creator,
  publish,
  shortVideo,
  podcast,
  dressUp,
  analytics,
  trending,
  pip,
  multitask,
  dock,
  qrCode,
  qrScanner,
  link,
  keyboard,
  mouse,
  gesture,
  vibration,
  edit,
  delete,
  copy,
  network,
  wifiTethering,
  storage,
  memory,
  terminal,
  translate,
  fontScale,
  listToc,
  location,
  publicWeb,
  bolt,
  emoji,
  badge,
  wallet,
  coin,
  lightbulb,
  bug,
  hub,
  swap,
  dragHandle,
  checkboxChecked,
  checkboxUnchecked,
  radioChecked,
  zoomIn,
  doc,
  image,
  camera,
  vpn,
  power,
  attachFile,
}

/// 跨设计体系自适应图标组件：自动继承 [IconTheme] 尺寸与颜色，并随 [AppDesign] 实时切换各体系原生图标形态
class DesignThemeIcon extends StatelessWidget {
  const DesignThemeIcon({
    super.key,
    this.role,
    this.icon,
    this.selected = false,
    this.size,
    this.color,
    this.semanticLabel,
  });

  final AppIconRole? role;
  final IconData? icon;
  final bool selected;
  final double? size;
  final Color? color;
  final String? semanticLabel;

  /// 从可能被单层容器/旋转包装的图标组件中提取底层 [IconData]
  static IconData? extractIconData(Widget widget) {
    if (widget is DesignThemeIcon) return widget.icon;
    if (widget is Icon) return widget.icon;
    if (widget is Transform && widget.child != null) {
      return extractIconData(widget.child!);
    }
    if (widget is RotatedBox && widget.child != null) {
      return extractIconData(widget.child!);
    }
    if (widget is Padding && widget.child != null) {
      return extractIconData(widget.child!);
    }
    if (widget is Center && widget.child != null) {
      return extractIconData(widget.child!);
    }
    if (widget is SizedBox && widget.child != null) {
      return extractIconData(widget.child!);
    }
    if (widget is Badge && widget.child != null) {
      return extractIconData(widget.child!);
    }
    if (widget is Opacity && widget.child != null) {
      return extractIconData(widget.child!);
    }
    if (widget is Tooltip && widget.child != null) {
      return extractIconData(widget.child!);
    }
    return null;
  }

  /// 将现有树中的 [Icon]（含常见包装）无损转换为跨主题 [DesignThemeIcon]
  static Widget adapt(
    Widget widget, {
    bool? selected,
    double? size,
    Color? color,
  }) {
    if (widget is DesignThemeIcon) {
      if (selected == null && size == null && color == null) {
        return widget;
      }
      return DesignThemeIcon(
        role: widget.role,
        icon: widget.icon,
        selected: selected ?? widget.selected,
        size: size ?? widget.size,
        color: color ?? widget.color,
        semanticLabel: widget.semanticLabel,
      );
    }
    final bool effectiveSelected = selected ?? false;
    if (widget is Icon) {
      if (widget.icon == null) return widget;
      return DesignThemeIcon(
        icon: widget.icon,
        selected: effectiveSelected,
        size: size ?? widget.size,
        color: color ?? widget.color,
        semanticLabel: widget.semanticLabel,
      );
    }
    if (widget is Opacity && widget.child != null) {
      return Opacity(
        opacity: widget.opacity,
        alwaysIncludeSemantics: widget.alwaysIncludeSemantics,
        child: adapt(
          widget.child!,
          selected: selected,
          size: size,
          color: color,
        ),
      );
    }
    if (widget is Tooltip && widget.child != null) {
      return Tooltip(
        message: widget.message,
        richMessage: widget.richMessage,
        child: adapt(
          widget.child!,
          selected: selected,
          size: size,
          color: color,
        ),
      );
    }
    if (widget is Badge && widget.child != null) {
      return Badge(
        backgroundColor: widget.backgroundColor,
        textColor: widget.textColor,
        smallSize: widget.smallSize,
        largeSize: widget.largeSize,
        textStyle: widget.textStyle,
        padding: widget.padding,
        alignment: widget.alignment,
        offset: widget.offset,
        label: widget.label,
        isLabelVisible: widget.isLabelVisible,
        child: adapt(
          widget.child!,
          selected: selected,
          size: size,
          color: color,
        ),
      );
    }
    if (widget is Transform && widget.child != null) {
      return Transform(
        transform: widget.transform,
        origin: widget.origin,
        alignment: widget.alignment,
        transformHitTests: widget.transformHitTests,
        filterQuality: widget.filterQuality,
        child: adapt(
          widget.child!,
          selected: selected,
          size: size,
          color: color,
        ),
      );
    }
    if (widget is RotatedBox && widget.child != null) {
      return RotatedBox(
        quarterTurns: widget.quarterTurns,
        child: adapt(
          widget.child!,
          selected: selected,
          size: size,
          color: color,
        ),
      );
    }
    if (widget is Padding && widget.child != null) {
      return Padding(
        padding: widget.padding,
        child: adapt(
          widget.child!,
          selected: selected,
          size: size,
          color: color,
        ),
      );
    }
    if (widget is Center && widget.child != null) {
      return Center(
        widthFactor: widget.widthFactor,
        heightFactor: widget.heightFactor,
        child: adapt(
          widget.child!,
          selected: selected,
          size: size,
          color: color,
        ),
      );
    }
    if (widget is SizedBox && widget.child != null) {
      return SizedBox(
        width: widget.width,
        height: widget.height,
        child: adapt(
          widget.child!,
          selected: selected,
          size: size,
          color: color,
        ),
      );
    }
    return widget;
  }

  @override
  Widget build(BuildContext context) {
    final style = AppDesign.of(context).style;
    final inherited = IconTheme.of(context);
    final resolvedSize = size ?? inherited.size ?? 24.0;
    final resolvedColor =
        color ?? inherited.color ?? Theme.of(context).colorScheme.onSurface;
    final resolvedRole =
        role ?? (icon != null ? AppThemeIcons.roleForIconData(icon!) : null);

    switch (style) {
      case UiDesignStyle.material:
        if (resolvedRole == AppIconRole.coin &&
            icon != CustomIcons.identifier_circle) {
          return _VectorGlyphBox(
            size: resolvedSize,
            semanticLabel: semanticLabel,
            painter: _BiliCoinPainter(
              color: resolvedColor,
              selected: selected,
              style: UiDesignStyle.material,
            ),
          );
        }
        final IconData data;
        if (icon != null) {
          if (resolvedRole != null) {
            final target = AppThemeIcons.materialFor(
              resolvedRole,
              selected: selected,
            );
            final opposite = AppThemeIcons.materialFor(
              resolvedRole,
              selected: !selected,
            );
            data = (target != opposite && icon == opposite) ? target : icon!;
          } else {
            data = icon!;
          }
        } else {
          data =
              (resolvedRole != null
                  ? AppThemeIcons.materialFor(resolvedRole, selected: selected)
                  : null) ??
              Icons.circle_outlined;
        }
        return Icon(
          data,
          size: resolvedSize,
          color: resolvedColor,
          semanticLabel: semanticLabel,
        );

      case UiDesignStyle.miuix:
        if (resolvedRole != null) {
          return _VectorGlyphBox(
            size: resolvedSize,
            semanticLabel: semanticLabel,
            painter: _MiuixGlyphPainter(
              role: resolvedRole,
              color: resolvedColor,
              selected: selected,
            ),
          );
        }
        if (icon != null &&
            icon!.fontFamily != CupertinoIcons.iconFont &&
            icon!.fontPackage != CupertinoIcons.iconFontPackage) {
          return Icon(
            icon,
            size: resolvedSize,
            color: resolvedColor,
            semanticLabel: semanticLabel,
          );
        }
        return _VectorGlyphBox(
          size: resolvedSize,
          semanticLabel: semanticLabel,
          painter: _MiuixGlyphPainter(
            role: resolvedRole ?? AppIconRole.tune,
            color: resolvedColor,
            selected: selected,
          ),
        );

      case UiDesignStyle.fluent:
        if (resolvedRole == null && icon != null) {
          return Icon(
            icon,
            size: resolvedSize,
            color: resolvedColor,
            semanticLabel: semanticLabel,
          );
        }
        final effectiveRole = resolvedRole ?? AppIconRole.tune;
        return _VectorGlyphBox(
          size: resolvedSize,
          semanticLabel: semanticLabel,
          painter: _FluentGlyphPainter(
            role: effectiveRole,
            color: resolvedColor,
            selected: selected,
          ),
        );
    }
  }
}

class _VectorGlyphBox extends StatelessWidget {
  const _VectorGlyphBox({
    required this.size,
    required this.painter,
    this.semanticLabel,
  });

  final double size;
  final CustomPainter painter;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final child = SizedBox.square(
      dimension: size,
      child: RepaintBoundary(child: CustomPaint(painter: painter)),
    );
    if (semanticLabel != null && semanticLabel!.isNotEmpty) {
      return Semantics(label: semanticLabel, child: child);
    }
    return child;
  }
}

/// 跨主题图标映射注册与解析工具
abstract final class AppThemeIcons {
  static Map<String, AppIconRole>? _reverseMap;

  static String _keyFor(IconData data) =>
      '${data.fontFamily ?? ''}:${data.codePoint}';

  static Map<String, AppIconRole> _ensureReverseMap() {
    if (_reverseMap case final cached?) {
      return cached;
    }
    final map = <String, AppIconRole>{};
    void bind(List<IconData> candidates, AppIconRole role) {
      for (final d in candidates) {
        map.putIfAbsent(_keyFor(d), () => role);
      }
    }

    bind(
      [Icons.home_outlined, Icons.home, Icons.home_rounded, FontAwesomeIcons.house],
      AppIconRole.home,
    );
    bind(
      [
        CustomIcons.motion_photos_on_outlined,
        CustomIcons.motion_photos_on,
        Icons.motion_photos_on_outlined,
        Icons.dynamic_feed_outlined,
        Icons.dynamic_feed_rounded,
        Icons.dynamic_feed,
        Icons.motion_photos_auto_outlined,
      ],
      AppIconRole.dynamics,
    );
    bind(
      [
        Icons.person_outline,
        Icons.person_outline_rounded,
        Icons.person_outlined,
        Icons.person,
        Icons.person_rounded,
        Icons.account_circle_outlined,
        MdiIcons.accountCircleOutline,
        MdiIcons.accountOutline,
      ],
      AppIconRole.mine,
    );
    bind(
      [
        Icons.search_outlined,
        Icons.search,
        Icons.search_rounded,
        Icons.search_off_rounded,
        Icons.manage_search_outlined,
        Icons.manage_search_rounded,
        Icons.person_search_outlined,
      ],
      AppIconRole.search,
    );
    bind(
      [
        Icons.settings_outlined,
        Icons.settings,
        Icons.settings_rounded,
        Icons.perm_data_setting_outlined,
        Icons.settings_input_component_outlined,
      ],
      AppIconRole.settings,
    );
    bind(
      [
        Icons.arrow_back_outlined,
        Icons.arrow_back,
        Icons.arrow_back_rounded,
        Icons.arrow_back_ios_new_rounded,
        CustomIcons.player_dm_tip_back,
        FontAwesomeIcons.arrowLeft,
      ],
      AppIconRole.back,
    );
    bind(
      [
        Icons.arrow_forward_rounded,
        Icons.arrow_forward_ios,
        Icons.arrow_forward_ios_outlined,
        Icons.subdirectory_arrow_right_outlined,
        Icons.flight_land,
      ],
      AppIconRole.forward,
    );
    bind(
      [
        Icons.chevron_right_rounded,
        Icons.chevron_right,
        Icons.keyboard_arrow_right,
        Icons.keyboard_double_arrow_right_rounded,
        Icons.navigate_next_rounded,
        Icons.last_page,
      ],
      AppIconRole.chevronRight,
    );
    bind(
      [
        Icons.chevron_left_rounded,
        Icons.keyboard_arrow_left,
        Icons.first_page,
      ],
      AppIconRole.chevronLeft,
    );
    bind(
      [
        Icons.expand_less,
        Icons.expand_less_rounded,
        Icons.keyboard_arrow_up,
        Icons.keyboard_arrow_up_rounded,
      ],
      AppIconRole.chevronUp,
    );
    bind(
      [
        Icons.keyboard_arrow_down,
        Icons.keyboard_arrow_down_rounded,
        Icons.expand_more,
        Icons.expand_more_rounded,
        Icons.expand_circle_down_outlined,
      ],
      AppIconRole.chevronDown,
    );
    bind(
      [
        Icons.arrow_upward_rounded,
        Icons.vertical_align_top,
        Icons.vertical_align_top_outlined,
      ],
      AppIconRole.arrowUp,
    );
    bind(
      [
        Icons.arrow_downward_rounded,
        Icons.vertical_align_bottom,
        Icons.vertical_align_bottom_outlined,
      ],
      AppIconRole.arrowDown,
    );
    bind(
      [
        Icons.unfold_more_rounded,
        MdiIcons.unfoldMoreHorizontal,
        MdiIcons.arrowExpandVertical,
      ],
      AppIconRole.unfoldMore,
    );
    bind(
      [
        Icons.close,
        Icons.close_rounded,
        Icons.close_outlined,
        Icons.clear,
        Icons.clear_rounded,
        Icons.highlight_off_outlined,
        MdiIcons.cancel,
        CupertinoIcons.clear_thick_circled,
      ],
      AppIconRole.close,
    );
    bind(
      [Icons.check, Icons.check_rounded, Icons.done, Icons.done_rounded, Icons.done_all_outlined, Icons.done_all_rounded, MdiIcons.check],
      AppIconRole.check,
    );
    bind(
      [
        Icons.check_circle_outline_rounded,
        Icons.check_circle_rounded,
        Icons.check_circle,
        Icons.task_alt_rounded,
        Icons.select_all_rounded,
        Icons.playlist_add_check_rounded,
      ],
      AppIconRole.checkCircle,
    );
    bind(
      [
        Icons.add,
        Icons.add_rounded,
        Icons.add_circle_outline_rounded,
        Icons.add_circle_outline,
        Icons.add_box_outlined,
        Icons.post_add,
        Icons.note_add_outlined,
        MdiIcons.plus,
      ],
      AppIconRole.add,
    );
    bind(
      [
        Icons.remove,
        Icons.remove_rounded,
        Icons.remove_circle_outline,
        Icons.remove_circle_outline_outlined,
        Icons.horizontal_rule,
      ],
      AppIconRole.minus,
    );
    bind(
      [Icons.more_vert, Icons.more_vert_rounded, Icons.more_vert_outlined],
      AppIconRole.more,
    );
    bind(
      [
        Icons.more_horiz,
        Icons.more_horiz_rounded,
        MdiIcons.dotsHorizontalCircleOutline,
      ],
      AppIconRole.moreHoriz,
    );
    bind(
      [Icons.refresh, Icons.refresh_rounded, Icons.refresh_outlined],
      AppIconRole.refresh,
    );
    bind(
      [
        Icons.sync,
        Icons.sync_rounded,
        Icons.sync_alt_rounded,
        Icons.cached_rounded,
        Icons.cloud_sync_outlined,
        Icons.cloud_sync_rounded,
      ],
      AppIconRole.sync,
    );
    bind(
      [
        Icons.restore_rounded,
        Icons.undo_rounded,
        Icons.replay_rounded,
        Icons.replay,
        Icons.settings_backup_restore_outlined,
        CustomIcons.player_dm_tip_recall,
      ],
      AppIconRole.restore,
    );
    bind(
      [
        Icons.filter_alt_outlined,
        Icons.filter_alt_rounded,
        Icons.filter_alt,
        Icons.filter_list_rounded,
        Icons.filter_list_outlined,
        Icons.filter_alt_off_outlined,
        Icons.layers_clear_outlined,
      ],
      AppIconRole.filter,
    );
    bind(
      [
        Icons.sort,
        Icons.sort_rounded,
        Icons.swap_vert,
        Icons.swap_vert_rounded,
        MdiIcons.sort,
        MdiIcons.sortAscending,
        MdiIcons.sortDescending,
        MdiIcons.sortNumericAscending,
        MdiIcons.sortNumericDescending,
      ],
      AppIconRole.sort,
    );
    bind(
      [
        Icons.notifications_none,
        Icons.notifications_none_outlined,
        Icons.notifications_outlined,
        Icons.notifications_rounded,
        Icons.notifications_active_outlined,
        Icons.notifications_active_rounded,
        Icons.campaign_outlined,
        MdiIcons.bellBadgeOutline,
        MdiIcons.bellCogOutline,
      ],
      AppIconRole.notifications,
    );
    bind(
      [
        Icons.notifications_off,
        Icons.notifications_off_outlined,
      ],
      AppIconRole.notificationsOff,
    );
    bind(
      [
        Icons.message_outlined,
        Icons.mail_outline,
        Icons.mail_outline_rounded,
        Icons.forward_to_inbox,
        Icons.forward_to_inbox_rounded,
        Icons.mark_unread_chat_alt_outlined,
      ],
      AppIconRole.message,
    );
    bind(
      [
        Icons.comment,
        Icons.comment_outlined,
        Icons.mode_comment_outlined,
        Icons.chat_bubble_outline_rounded,
        Icons.chat_bubble_rounded,
        Icons.add_comment_outlined,
        Icons.sms_outlined,
        Icons.quickreply_outlined,
        MdiIcons.commentTextOutline,
        MdiIcons.commentOffOutline,
        FontAwesomeIcons.comment,
        FontAwesomeIcons.solidComment,
      ],
      AppIconRole.comment,
    );
    bind(
      [
        Icons.forum_outlined,
        MdiIcons.commentProcessingOutline,
        Icons.rate_review_outlined,
        Icons.feedback_outlined,
        Icons.wechat_rounded,
      ],
      AppIconRole.forum,
    );
    bind([Icons.reply, Icons.reply_rounded, CustomIcons.shield_reply], AppIconRole.reply);
    bind([Icons.send, Icons.send_rounded, Icons.schedule_send_outlined], AppIconRole.send);
    bind(
      [
        Icons.menu_rounded,
        Icons.menu,
        Icons.reorder_rounded,
        Icons.list,
        Icons.format_list_bulleted,
      ],
      AppIconRole.menu,
    );
    bind(
      [
        Icons.grid_view_rounded,
        Icons.widgets,
        Icons.widgets_outlined,
        Icons.widgets_rounded,
        Icons.category_outlined,
        Icons.auto_awesome_mosaic_outlined,
        Icons.view_comfortable_outlined,
      ],
      AppIconRole.grid,
    );
    bind([Icons.light_mode_outlined, MdiIcons.weatherSunny], AppIconRole.themeLight);
    bind([Icons.dark_mode_outlined, MdiIcons.weatherNight], AppIconRole.themeDark);
    bind(
      [
        Icons.brightness_auto_outlined,
        Icons.settings_brightness_outlined,
        MdiIcons.themeLightDark,
      ],
      AppIconRole.themeSystem,
    );
    bind([Icons.layers_outlined, Icons.layers], AppIconRole.styleMaterial);
    bind([Icons.rounded_corner_rounded, Icons.apple], AppIconRole.styleMiuix);
    bind([Icons.desktop_windows_outlined, Icons.tv_outlined], AppIconRole.styleFluent);
    bind(
      [
        Icons.palette_outlined,
        Icons.palette_rounded,
        Icons.style_outlined,
        Icons.color_lens_outlined,
        Icons.color_lens_rounded,
        Icons.invert_colors,
        Icons.opacity_outlined,
        Icons.opacity_rounded,
        Icons.format_color_fill_outlined,
        MdiIcons.gradientHorizontal,
      ],
      AppIconRole.palette,
    );
    bind(
      [Icons.brush_outlined, Icons.colorize_rounded, Icons.design_services_outlined],
      AppIconRole.brush,
    );
    bind(
      [
        Icons.auto_awesome_motion_outlined,
        Icons.auto_awesome_motion_rounded,
        Icons.animation,
        Icons.animation_rounded,
        MdiIcons.motionPlayOutline,
      ],
      AppIconRole.motion,
    );
    bind(
      [
        Icons.tune_rounded,
        Icons.tune,
        Icons.tune_outlined,
        Icons.display_settings_outlined,
        MdiIcons.tuneVerticalVariant,
      ],
      AppIconRole.tune,
    );
    bind(
      [
        Icons.brightness_6_outlined,
        Icons.brightness_4_outlined,
        Icons.brightness_high,
        Icons.brightness_low,
        Icons.brightness_medium,
        Icons.contrast_rounded,
      ],
      AppIconRole.brightness,
    );
    bind([MdiIcons.incognito, FontAwesomeIcons.ghost], AppIconRole.incognito);
    bind([MdiIcons.incognitoOff], AppIconRole.incognitoOff);
    bind([Icons.switch_account_outlined, Icons.account_box, Icons.account_box_outlined], AppIconRole.switchAccount);
    bind(
      [
        Icons.groups_outlined,
        Icons.groups_rounded,
        Icons.groups_2_outlined,
        Icons.group_outlined,
        Icons.people_outlined,
        Icons.people_alt_outlined,
        Icons.person_add_outlined,
        Icons.person_add_alt,
      ],
      AppIconRole.together,
    );
    bind(
      [
        Icons.privacy_tip_outlined,
        Icons.security_outlined,
        Icons.security,
        Icons.shield_outlined,
        Icons.health_and_safety_outlined,
        Icons.fingerprint_rounded,
        Icons.accessibility_new,
      ],
      AppIconRole.privacy,
    );
    bind(
      [
        Icons.vpn_lock_rounded,
        Icons.vpn_lock_outlined,
        Icons.vpn_lock,
      ],
      AppIconRole.vpn,
    );
    bind(
      [
        Icons.power_settings_new_rounded,
        Icons.power_settings_new,
      ],
      AppIconRole.power,
    );
    bind(
      [
        Icons.verified,
        Icons.verified_user_outlined,
        CustomIcons.shield_published,
      ],
      AppIconRole.verified,
    );
    bind([Icons.login, Icons.login_outlined, Icons.input_rounded], AppIconRole.login);
    bind([Icons.exit_to_app, Icons.exit_to_app_outlined, Icons.meeting_room_outlined], AppIconRole.logout);
    bind(
      [Icons.visibility, Icons.visibility_outlined, Icons.visibility_rounded, Icons.remove_red_eye_outlined],
      AppIconRole.visibility,
    );
    bind([Icons.visibility_off, Icons.visibility_off_outlined, Icons.hide_image_outlined], AppIconRole.visibilityOff);
    bind([Icons.cookie_outlined], AppIconRole.cookie);
    bind([Icons.password, Icons.vpn_key_outlined, Icons.key_outlined], AppIconRole.password);
    bind([Icons.explore_outlined, Icons.recommend_outlined], AppIconRole.recommend);
    bind(
      [
        Icons.local_fire_department_outlined,
        Icons.local_fire_department_rounded,
        Icons.whatshot_outlined,
      ],
      AppIconRole.hot,
    );
    bind(
      [
        Icons.live_tv,
        Icons.live_tv_outlined,
        Icons.live_tv_rounded,
        Icons.tv,
        Icons.tv_rounded,
        CustomIcons.live_reserve,
      ],
      AppIconRole.live,
    );
    bind(
      [
        Icons.video_settings_outlined,
        Icons.videocam_outlined,
        Icons.movie_outlined,
        Icons.movie_creation_outlined,
        Icons.movie_filter_outlined,
        Icons.movie_filter_rounded,
        Icons.ondemand_video_outlined,
        Icons.video_file_rounded,
        Icons.video_library_outlined,
        CustomIcons.shield_play_arrow,
      ],
      AppIconRole.video,
    );
    bind(
      [
        Icons.play_arrow_rounded,
        Icons.play_arrow_outlined,
        Icons.play_arrow,
        Icons.play_circle_outline,
        Icons.play_circle_outlined,
        Icons.play_circle_outline_rounded,
        Icons.play_circle_outline_outlined,
        Icons.play_circle_fill_rounded,
        Icons.play_circle_filled,
        Icons.play_circle_filled_rounded,
        Icons.play_circle,
        FontAwesomeIcons.circlePlay,
      ],
      AppIconRole.play,
    );
    bind(
      [
        Icons.pause,
        Icons.pause_rounded,
        Icons.pause_circle_outline,
        Icons.pause_circle_outline_rounded,
        Icons.pause_circle_filled_rounded,
      ],
      AppIconRole.pause,
    );
    bind([Icons.stop_rounded], AppIconRole.stop);
    bind(
      [Icons.skip_next, Icons.skip_next_rounded, Icons.fast_forward, Icons.fast_forward_rounded, Icons.forward_10_rounded],
      AppIconRole.skipNext,
    );
    bind(
      [Icons.skip_previous, Icons.skip_previous_rounded, Icons.fast_rewind, Icons.replay_10_rounded, CustomIcons.replay_rounded],
      AppIconRole.skipPrev,
    );
    bind(
      [
        Icons.repeat,
        Icons.repeat_rounded,
        Icons.repeat_one_rounded,
        Icons.autorenew_rounded,
        CustomIcons.repeat_rounded_rotate_90,
      ],
      AppIconRole.repeat,
    );
    bind(
      [
        CustomIcons.dm_settings,
        CustomIcons.dm_on,
        Icons.motion_photos_pause_outlined,
      ],
      AppIconRole.danmaku,
    );
    bind([CustomIcons.dm_off], AppIconRole.danmakuOff);
    bind(
      [Icons.subtitles_outlined, Icons.subtitles_rounded, Icons.closed_caption_outlined],
      AppIconRole.subtitles,
    );
    bind(
      [
        Icons.subtitles_off_outlined,
        Icons.closed_caption_off_outlined,
        Icons.closed_caption_off_rounded,
      ],
      AppIconRole.subtitleOff,
    );
    bind([Icons.hd_outlined, Icons.high_quality_outlined, Icons.autofps_select_outlined], AppIconRole.hdQuality);
    bind([Icons.science_outlined], AppIconRole.experiment);
    bind(
      [
        Icons.extension_outlined,
        Icons.build_circle_outlined,
        Icons.engineering_outlined,
      ],
      AppIconRole.extension,
    );
    bind(
      [
        MdiIcons.databaseCogOutline,
        MdiIcons.cloudPlusOutline,
        Icons.backup_outlined,
      ],
      AppIconRole.webdav,
    );
    bind([Icons.cloud_outlined, Icons.cloud], AppIconRole.cloud);
    bind(
      [Icons.info_outline, Icons.info_outline_rounded, Icons.info, Icons.commit_outlined, Icons.new_releases_outlined],
      AppIconRole.about,
    );
    bind([Icons.help_outline], AppIconRole.help);
    bind([Icons.warning_amber, Icons.warning_amber_rounded, Icons.warning_rounded], AppIconRole.warning);
    bind(
      [
        Icons.error_outline,
        Icons.error_outline_outlined,
        Icons.error_outline_rounded,
        Icons.error_rounded,
        Icons.error,
      ],
      AppIconRole.error,
    );
    bind(
      [
        Icons.system_update_alt,
        Icons.system_update_alt_rounded,
        Icons.system_update_rounded,
        Icons.update_rounded,
        Icons.update,
      ],
      AppIconRole.systemUpdate,
    );
    bind([Icons.cleaning_services_outlined, Icons.cleaning_services, Icons.delete_sweep_outlined, Icons.clear_all, Icons.clear_all_outlined, Icons.clear_all_rounded], AppIconRole.clean);
    bind([Icons.lock_outline, Icons.lock_outline_rounded, Icons.lock_rounded, Icons.lock, FontAwesomeIcons.lock], AppIconRole.lock);
    bind([Icons.lock_open_outlined, Icons.lock_open_rounded, FontAwesomeIcons.lockOpen], AppIconRole.unlock);
    bind(
      [
        Icons.block,
        Icons.block_outlined,
        Icons.do_not_disturb_on_outlined,
        Icons.sync_disabled_rounded,
        CustomIcons.shopping_bag_not_interested,
      ],
      AppIconRole.block,
    );
    bind([Icons.speed, Icons.speed_outlined, Icons.speed_rounded, Icons.speed_sharp, Icons.shutter_speed_outlined], AppIconRole.speed);
    bind(
      [
        Icons.speaker_outlined,
        Icons.volume_up,
        Icons.volume_up_outlined,
        Icons.volume_up_rounded,
        Icons.record_voice_over_outlined,
      ],
      AppIconRole.speaker,
    );
    bind([Icons.speaker_group_outlined], AppIconRole.speakerGroup);
    bind([Icons.volume_down], AppIconRole.volumeLow);
    bind([Icons.volume_off, Icons.volume_off_rounded, Icons.music_off_rounded], AppIconRole.volumeOff);
    bind([Icons.headphones, Icons.headphones_outlined, Icons.headphones_rounded, Icons.headset_outlined], AppIconRole.headphones);
    bind([Icons.audiotrack_outlined, Icons.music_note, Icons.music_note_rounded, Icons.music_video_outlined, Icons.queue_music_rounded, Icons.album_outlined, MdiIcons.musicCircleOutline, MdiIcons.musicCircle, MdiIcons.musicNotePlus], AppIconRole.music);
    bind([Icons.graphic_eq_rounded, Icons.equalizer_rounded, Icons.multitrack_audio, Icons.waves_outlined, Icons.waves_rounded, MdiIcons.soundbar], AppIconRole.soundbar);
    bind([Icons.cast_connected_outlined, Icons.cast_connected_rounded, Icons.cast_rounded, Icons.cast_outlined, Icons.cast], AppIconRole.cast);
    bind(
      [
        Icons.aspect_ratio_outlined,
        Icons.fit_screen_outlined,
        Icons.stay_current_landscape_outlined,
        Icons.stay_current_landscape_rounded,
        Icons.stay_current_portrait_rounded,
        Icons.phone,
        Icons.phone_android,
        Icons.smartphone_outlined,
        Icons.phonelink_outlined,
        Icons.devices,
        Icons.computer_outlined,
      ],
      AppIconRole.screen,
    );
    bind(
      [
        Icons.open_in_full,
        Icons.open_in_full_rounded,
        Icons.fullscreen,
        Icons.fullscreen_outlined,
        Icons.fullscreen_rounded,
        Icons.fit_screen_rounded,
        Icons.crop_free_rounded,
        Icons.expand_outlined,
        CustomIcons.open_in_full_rotate_45,
      ],
      AppIconRole.expandFull,
    );
    bind([Icons.compress, Icons.compress_rounded], AppIconRole.compress);
    bind([Icons.fullscreen_exit, Icons.fullscreen_exit_outlined, Icons.fullscreen_exit_rounded], AppIconRole.fullscreenExit);
    bind([Icons.screen_rotation_alt_outlined, Icons.flip, Icons.flip_rounded, Icons.rotate_left, Icons.rotate_right, CustomIcons.flip_rotate_90, MdiIcons.angleAcute], AppIconRole.rotateScreen);
    bind([CustomIcons.history, Icons.history_rounded, Icons.history], AppIconRole.history);
    bind([CustomIcons.watch_later_outlined, Icons.watch_later_outlined, Icons.watch_later_rounded, Icons.schedule, Icons.schedule_rounded, MdiIcons.clockTimeEightOutline, FontAwesomeIcons.clock, FontAwesomeIcons.solidClock], AppIconRole.later);
    bind([Icons.timer_outlined, Icons.timelapse_outlined, Icons.timelapse_rounded, Icons.av_timer, Icons.av_timer_outlined, Icons.more_time_outlined, Icons.hourglass_top_outlined, Icons.calendar_view_week_outlined, Icons.event_busy_outlined, Icons.upcoming_outlined], AppIconRole.timer);
    bind([Icons.bedtime_outlined, Icons.nightlight_outlined, Icons.nights_stay_outlined], AppIconRole.sleep);
    bind(
      [
        Icons.star,
        Icons.star_rounded,
        Icons.star_outline_rounded,
        Icons.star_border_rounded,
        CustomIcons.star_favorite_line,
        CustomIcons.star_favorite_solid,
        FontAwesomeIcons.star,
        FontAwesomeIcons.solidStar,
      ],
      AppIconRole.favorite,
    );
    bind([Icons.favorite, Icons.favorite_rounded, Icons.favorite_border, Icons.favorite_border_rounded, Icons.favorite_border_outlined, Icons.favorite_outline_rounded], AppIconRole.heart);
    bind([Icons.thumb_up_outlined, Icons.thumb_up_alt_outlined, Icons.thumb_up_off_alt, CustomIcons.player_dm_tip_like, CustomIcons.player_dm_tip_like_solid, FontAwesomeIcons.thumbsUp, FontAwesomeIcons.solidThumbsUp], AppIconRole.thumbUp);
    bind([Icons.thumb_down_off_alt_outlined, MdiIcons.thumbDownOutline, FontAwesomeIcons.thumbsDown, FontAwesomeIcons.solidThumbsDown], AppIconRole.thumbDown);
    bind([CustomIcons.subscriptions_outlined, Icons.subscriptions_outlined, Icons.collections_bookmark_outlined], AppIconRole.subscription);
    bind(
      [
        CustomIcons.download,
        CustomIcons.folderDownloadOutline,
        MdiIcons.folderDownloadOutline,
        Icons.download,
        Icons.download_rounded,
        Icons.download_outlined,
        Icons.download_for_offline_outlined,
        Icons.downloading_rounded,
        Icons.file_download_outlined,
        Icons.cloud_download_outlined,
        Icons.save_alt,
        FontAwesomeIcons.download,
        FontAwesomeIcons.circleDown,
      ],
      AppIconRole.download,
    );
    bind([Icons.upload_outlined, Icons.cloud_upload_outlined, Icons.cloud_upload_rounded, Icons.file_upload_outlined, Icons.upload_file_outlined, Icons.drive_folder_upload_outlined], AppIconRole.upload);
    bind(
      [
        CustomIcons.share_node,
        Icons.share,
        Icons.share_outlined,
        Icons.share_rounded,
        Icons.ios_share_rounded,
        MdiIcons.share,
        FontAwesomeIcons.shareFromSquare,
      ],
      AppIconRole.share,
    );
    bind([Icons.open_in_new, Icons.open_in_new_rounded, Icons.open_in_new_outlined, Icons.open_in_browser, Icons.open_in_browser_outlined, Icons.open_in_browser_rounded], AppIconRole.openExternal);
    bind(
      [
        Icons.folder,
        Icons.folder_rounded,
        Icons.folder_open_rounded,
        Icons.folder_outlined,
        Icons.folder_special_outlined,
        Icons.folder_copy_outlined,
        Icons.create_new_folder_outlined,
      ],
      AppIconRole.folder,
    );
    bind([Icons.archive_outlined, Icons.unarchive_outlined, Icons.folder_zip_outlined, Icons.folder_zip_rounded, Icons.inventory_2_outlined], AppIconRole.archive);
    bind([Icons.bookmark, Icons.bookmark_rounded, Icons.bookmark_outline_rounded, Icons.bookmark_border_rounded, Icons.bookmark_add_outlined], AppIconRole.bookmark);
    bind([Icons.push_pin, Icons.push_pin_outlined, Icons.push_pin_rounded, Icons.pin_outlined, Icons.anchor], AppIconRole.pin);
    bind([Icons.tag_rounded, Icons.label_off_outlined, Icons.alternate_email, Icons.alternate_email_rounded, Icons.alternate_email_outlined, CustomIcons.topic_tag, Icons.flag_outlined], AppIconRole.tag);
    bind([Icons.auto_awesome_outlined, Icons.auto_awesome, Icons.auto_awesome_rounded, CustomIcons.ai_circle], AppIconRole.aiAgent);
    bind([Icons.auto_fix_high, Icons.auto_fix_high_outlined, Icons.psychology_outlined, Icons.casino_outlined], AppIconRole.sparkle);
    bind([Icons.smart_toy_outlined, Icons.support_agent_outlined], AppIconRole.robot);
    bind([Icons.storefront_outlined, Icons.storefront_rounded, Icons.shop_outlined], AppIconRole.workshop);
    bind([Icons.shopping_bag_outlined, Icons.shopping_bag_rounded], AppIconRole.mall);
    bind([Icons.shopping_cart_outlined, Icons.add_shopping_cart_rounded], AppIconRole.cart);
    bind([Icons.card_giftcard, Icons.card_giftcard_outlined, Icons.redeem_outlined, Icons.redeem_rounded], AppIconRole.gift);
    bind([Icons.airplane_ticket_outlined, Icons.confirmation_number_outlined], AppIconRole.ticket);
    bind([Icons.local_shipping_outlined], AppIconRole.shipping);
    bind([Icons.video_call_outlined, Icons.playlist_play, Icons.playlist_play_rounded, Icons.playlist_add_rounded, Icons.add_to_queue_rounded], AppIconRole.publish);
    bind([Icons.smart_display_outlined, Icons.smart_display_rounded], AppIconRole.shortVideo);
    bind([Icons.podcasts_outlined, Icons.podcasts_rounded, Icons.mic_none_rounded], AppIconRole.podcast);
    bind([Icons.checkroom_outlined], AppIconRole.dressUp);
    bind([Icons.analytics_outlined, Icons.analytics_rounded, Icons.bar_chart_rounded, Icons.data_thresholding_outlined, Icons.leaderboard_outlined, Icons.query_stats, Icons.insights_outlined], AppIconRole.analytics);
    bind([Icons.trending_up, Icons.show_chart, Icons.monitor_heart_outlined, Icons.signal_cellular_alt, MdiIcons.chartTimelineVariantShimmer], AppIconRole.trending);
    bind([Icons.picture_in_picture_alt_rounded, Icons.picture_in_picture_alt_outlined, Icons.picture_in_picture_rounded, Icons.picture_in_picture_outlined], AppIconRole.pip);
    bind([Icons.view_quilt_outlined, Icons.window, Icons.window_outlined, Icons.window_rounded, Icons.web_asset, Icons.web_asset_outlined], AppIconRole.multitask);
    bind([Icons.dock_outlined, Icons.dock_rounded, Icons.view_array_outlined, Icons.view_carousel_outlined, Icons.view_timeline_outlined, Icons.view_agenda_outlined, Icons.tab, Icons.border_bottom_outlined, CustomIcons.splitscreen_rotate_90, CustomIcons.view_headline_rotate_90], AppIconRole.dock);
    bind([Icons.qr_code, Icons.qr_code_rounded, Icons.qr_code_2_rounded], AppIconRole.qrCode);
    bind([Icons.qr_code_scanner], AppIconRole.qrScanner);
    bind([MdiIcons.linkBoxOutline, Icons.link, Icons.link_rounded, Icons.add_link_rounded, Icons.link_off_rounded], AppIconRole.link);
    bind([Icons.attach_file_rounded, Icons.attach_file_outlined, Icons.attach_file], AppIconRole.attachFile);
    bind([Icons.keyboard, Icons.keyboard_outlined, Icons.keyboard_alt_outlined], AppIconRole.keyboard);
    bind([Icons.mouse_outlined], AppIconRole.mouse);
    bind([Icons.touch_app_outlined, Icons.swipe_rounded, Icons.swipe_left_outlined, Icons.swipe_vertical_outlined, Icons.pan_tool_alt_outlined, Icons.pinch, Icons.sports_esports_outlined, Icons.gamepad, MdiIcons.panVertical, CustomIcons.touch_app_rotate_270], AppIconRole.gesture);
    bind([Icons.vibration_outlined, Icons.sensors_rounded], AppIconRole.vibration);
    bind([Icons.edit, Icons.edit_outlined, Icons.edit_note, Icons.edit_note_rounded, Icons.note_alt_outlined, Icons.content_cut_rounded], AppIconRole.edit);
    bind([Icons.delete_outline, Icons.delete_outline_rounded, Icons.delete_outlined, Icons.delete_forever_outlined], AppIconRole.delete);
    bind([Icons.copy, Icons.copy_rounded, Icons.copy_outlined, Icons.copy_all_outlined, Icons.content_copy_outlined, Icons.content_copy_rounded, Icons.paste_rounded, CustomIcons.player_dm_tip_copy], AppIconRole.copy);
    bind(
      [
        Icons.network_check_outlined,
        Icons.network_check_rounded,
        Icons.settings_ethernet_rounded,
        Icons.settings_ethernet,
        Icons.dns_rounded,
        Icons.wifi,
        Icons.wifi_rounded,
      ],
      AppIconRole.network,
    );
    bind([Icons.wifi_tethering, Icons.wifi_tethering_rounded, Icons.wifi_tethering_off], AppIconRole.wifiTethering);
    bind(
      [
        Icons.storage,
        Icons.storage_outlined,
        Icons.sd_storage_outlined,
        Icons.sd_card_outlined,
        Icons.dns_outlined,
        Icons.save,
        Icons.save_outlined,
      ],
      AppIconRole.storage,
    );
    bind([Icons.memory, Icons.memory_outlined, Icons.memory_rounded, Icons.developer_board, Icons.developer_board_outlined, Icons.battery_3_bar], AppIconRole.memory);
    bind([Icons.terminal_rounded, Icons.code, Icons.code_rounded, Icons.functions, MdiIcons.debugStepOver], AppIconRole.terminal);
    bind([Icons.translate, Icons.enhance_photo_translate_outlined], AppIconRole.translate);
    bind([Icons.text_fields, Icons.text_format, MdiIcons.alphaFBox, Icons.format_quote_rounded, Icons.format_list_numbered_rtl_sharp], AppIconRole.fontScale);
    bind([Icons.toc_outlined, Icons.format_list_bulleted, Icons.view_list_rounded, Icons.checklist_rounded, Icons.summarize], AppIconRole.listToc);
    bind([Icons.location_on_outlined, Icons.my_location, Icons.gps_fixed_outlined], AppIconRole.location);
    bind([Icons.public_rounded, Icons.preview_outlined, Icons.beach_access_outlined, Icons.sailing_rounded, MdiIcons.web], AppIconRole.publicWeb);
    bind([Icons.bolt_rounded, Icons.flash_on_outlined, Icons.flashlight_on_outlined, Icons.offline_bolt, Icons.electric_bolt], AppIconRole.bolt);
    bind([Icons.emoji_emotions, Icons.emoji_emotions_outlined, MdiIcons.stickerCircleOutline], AppIconRole.emoji);
    bind([CustomIcons.identifier_circle, Icons.badge_outlined, MdiIcons.medalOutline, Icons.emoji_events_outlined], AppIconRole.badge);
    bind([Icons.account_balance_wallet_outlined, Icons.attach_money_rounded, Icons.monetization_on_outlined], AppIconRole.wallet);
    bind([FontAwesomeIcons.b, MdiIcons.circleMedium, Icons.donut_large_rounded, Icons.bubble_chart_outlined, Icons.toll_rounded, Icons.toll_outlined, Icons.paid_outlined, Icons.paid_rounded], AppIconRole.coin);
    bind([Icons.tips_and_updates_outlined], AppIconRole.lightbulb);
    bind([Icons.bug_report_outlined, MdiIcons.advertisements], AppIconRole.bug);
    bind([Icons.hub_outlined, Icons.alt_route, Icons.alt_route_rounded, Icons.call_split_rounded, Icons.merge, Icons.merge_type_rounded], AppIconRole.hub);
    bind([Icons.swap_horiz_outlined, Icons.swap_horiz_rounded, Icons.swap_horizontal_circle_outlined, Icons.import_export_outlined, Icons.open_with_outlined, Icons.open_with_rounded, Icons.height, Icons.local_parking], AppIconRole.swap);
    bind(
      [
        Icons.drag_indicator_rounded,
        Icons.drag_handle_rounded,
        Icons.reorder_rounded,
        MdiIcons.dragVariant,
      ],
      AppIconRole.dragHandle,
    );
    bind([Icons.check_box, Icons.check_box_outlined, Icons.indeterminate_check_box_outlined], AppIconRole.checkboxChecked);
    bind([Icons.check_box_outline_blank, Icons.check_box_outline_blank_outlined, Icons.radio_button_unchecked_rounded, Icons.radio_button_unchecked_outlined, Icons.radio_button_off], AppIconRole.checkboxUnchecked);
    bind([Icons.radio_button_checked], AppIconRole.radioChecked);
    bind([Icons.zoom_in_outlined], AppIconRole.zoomIn);
    bind(
      [
        Icons.description_outlined,
        Icons.article_outlined,
        Icons.chrome_reader_mode_outlined,
        Icons.insert_drive_file_outlined,
        Icons.file_open_outlined,
        Icons.picture_as_pdf_outlined,
        Icons.receipt_long_outlined,
        Icons.newspaper,
        Icons.auto_stories_outlined,
        Icons.token_outlined,
      ],
      AppIconRole.doc,
    );
    bind(
      [
        Icons.image,
        Icons.image_outlined,
        Icons.image_rounded,
        Icons.photo_outlined,
        Icons.photo_library_outlined,
        Icons.add_photo_alternate_outlined,
        Icons.image_not_supported,
        MdiIcons.image,
      ],
      AppIconRole.image,
    );
    bind([Icons.photo_camera, Icons.photo_camera_outlined], AppIconRole.camera);
    _reverseMap = map;
    return map;
  }

  static AppIconRole? roleForIconData(IconData data) {
    return _ensureReverseMap()[_keyFor(data)];
  }

  /// 所有 [AppIconRole] 均已在 Miuix 矢量绘图中实现，避免未打包 Cupertino 字体时在桌面/移动端出现方块缺字
  static bool hasCustomMiuixGlyph(AppIconRole role) => true;

  static IconData materialFor(AppIconRole role, {bool selected = false}) {
    return switch (role) {
      AppIconRole.home => selected ? Icons.home : Icons.home_outlined,
      AppIconRole.dynamics =>
        selected
            ? CustomIcons.motion_photos_on
            : CustomIcons.motion_photos_on_outlined,
      AppIconRole.mine => selected ? Icons.person : Icons.person_outline,
      AppIconRole.search =>
        selected ? Icons.manage_search_rounded : Icons.search_outlined,
      AppIconRole.settings =>
        selected ? Icons.settings : Icons.settings_outlined,
      AppIconRole.back => Icons.arrow_back_rounded,
      AppIconRole.forward => Icons.arrow_forward_rounded,
      AppIconRole.chevronRight => Icons.chevron_right_rounded,
      AppIconRole.chevronLeft => Icons.chevron_left_rounded,
      AppIconRole.chevronUp => Icons.expand_less_rounded,
      AppIconRole.chevronDown => Icons.keyboard_arrow_down_rounded,
      AppIconRole.arrowUp => Icons.arrow_upward_rounded,
      AppIconRole.arrowDown => Icons.arrow_downward_rounded,
      AppIconRole.unfoldMore => Icons.unfold_more_rounded,
      AppIconRole.close => Icons.close_rounded,
      AppIconRole.check => Icons.check_rounded,
      AppIconRole.checkCircle =>
        selected
            ? Icons.check_circle_rounded
            : Icons.check_circle_outline_rounded,
      AppIconRole.add =>
        selected ? Icons.add_circle_rounded : Icons.add_circle_outline_rounded,
      AppIconRole.minus =>
        selected ? Icons.remove_circle_rounded : Icons.remove_circle_outline,
      AppIconRole.more => Icons.more_vert_rounded,
      AppIconRole.moreHoriz => Icons.more_horiz_rounded,
      AppIconRole.refresh => Icons.refresh_rounded,
      AppIconRole.sync => Icons.sync_rounded,
      AppIconRole.restore => Icons.restore_rounded,
      AppIconRole.filter =>
        selected ? Icons.filter_alt : Icons.filter_alt_outlined,
      AppIconRole.sort => Icons.sort_rounded,
      AppIconRole.notifications =>
        selected ? Icons.notifications_rounded : Icons.notifications_none,
      AppIconRole.notificationsOff =>
        selected
            ? Icons.notifications_off_rounded
            : Icons.notifications_off_outlined,
      AppIconRole.message =>
        selected ? Icons.mail_rounded : Icons.mail_outline_rounded,
      AppIconRole.comment =>
        selected ? Icons.comment_rounded : Icons.comment_outlined,
      AppIconRole.forum => selected ? Icons.forum_rounded : Icons.forum_outlined,
      AppIconRole.reply => Icons.reply_rounded,
      AppIconRole.send => Icons.send_rounded,
      AppIconRole.menu => Icons.menu_rounded,
      AppIconRole.grid => Icons.grid_view_rounded,
      AppIconRole.themeLight =>
        selected ? Icons.light_mode_rounded : Icons.light_mode_outlined,
      AppIconRole.themeDark =>
        selected ? Icons.dark_mode_rounded : Icons.dark_mode_outlined,
      AppIconRole.themeSystem =>
        selected ? Icons.brightness_auto_rounded : Icons.brightness_auto_outlined,
      AppIconRole.styleMaterial =>
        selected ? Icons.layers : Icons.layers_outlined,
      AppIconRole.styleMiuix => Icons.rounded_corner_rounded,
      AppIconRole.styleFluent =>
        selected ? Icons.desktop_windows_rounded : Icons.desktop_windows_outlined,
      AppIconRole.palette =>
        selected ? Icons.palette_rounded : Icons.palette_outlined,
      AppIconRole.brush => selected ? Icons.brush_rounded : Icons.brush_outlined,
      AppIconRole.motion =>
        selected ? Icons.auto_awesome_motion_rounded : Icons.auto_awesome_motion_outlined,
      AppIconRole.tune => selected ? Icons.tune : Icons.tune_outlined,
      AppIconRole.brightness =>
        selected ? Icons.brightness_6_rounded : Icons.brightness_6_outlined,
      AppIconRole.incognito => MdiIcons.incognito,
      AppIconRole.incognitoOff => MdiIcons.incognitoOff,
      AppIconRole.switchAccount =>
        selected ? Icons.switch_account_rounded : Icons.switch_account_outlined,
      AppIconRole.together =>
        selected ? Icons.groups_rounded : Icons.groups_outlined,
      AppIconRole.privacy =>
        selected ? Icons.privacy_tip_rounded : Icons.privacy_tip_outlined,
      AppIconRole.verified =>
        selected ? Icons.verified_user_rounded : Icons.verified_user_outlined,
      AppIconRole.login => selected ? Icons.login_rounded : Icons.login_outlined,
      AppIconRole.logout =>
        selected ? Icons.exit_to_app_rounded : Icons.exit_to_app_outlined,
      AppIconRole.visibility =>
        selected ? Icons.visibility_rounded : Icons.visibility_outlined,
      AppIconRole.visibilityOff =>
        selected ? Icons.visibility_off_rounded : Icons.visibility_off_outlined,
      AppIconRole.cookie =>
        selected ? Icons.cookie_rounded : Icons.cookie_outlined,
      AppIconRole.password => Icons.password,
      AppIconRole.recommend =>
        selected ? Icons.explore_rounded : Icons.explore_outlined,
      AppIconRole.hot =>
        selected ? Icons.local_fire_department_rounded : Icons.local_fire_department_outlined,
      AppIconRole.live => selected ? Icons.live_tv : Icons.live_tv_outlined,
      AppIconRole.video =>
        selected ? Icons.video_settings_rounded : Icons.video_settings_outlined,
      AppIconRole.play =>
        selected ? Icons.play_circle_filled_rounded : Icons.play_circle_outline_rounded,
      AppIconRole.pause =>
        selected ? Icons.pause_circle_filled_rounded : Icons.pause_circle_outline,
      AppIconRole.stop => Icons.stop_rounded,
      AppIconRole.skipNext => Icons.skip_next_rounded,
      AppIconRole.skipPrev => Icons.skip_previous_rounded,
      AppIconRole.repeat =>
        selected ? Icons.repeat_one_rounded : Icons.repeat_rounded,
      AppIconRole.danmaku =>
        selected ? CustomIcons.dm_on : CustomIcons.dm_settings,
      AppIconRole.danmakuOff => CustomIcons.dm_off,
      AppIconRole.subtitles =>
        selected ? Icons.subtitles_rounded : Icons.subtitles_outlined,
      AppIconRole.subtitleOff =>
        selected ? Icons.subtitles_off_rounded : Icons.subtitles_off_outlined,
      AppIconRole.hdQuality =>
        selected ? Icons.hd_rounded : Icons.hd_outlined,
      AppIconRole.experiment =>
        selected ? Icons.science_rounded : Icons.science_outlined,
      AppIconRole.extension =>
        selected ? Icons.extension_rounded : Icons.extension_outlined,
      AppIconRole.webdav =>
        selected ? MdiIcons.databaseCog : MdiIcons.databaseCogOutline,
      AppIconRole.cloud => selected ? Icons.cloud : Icons.cloud_outlined,
      AppIconRole.about => selected ? Icons.info : Icons.info_outline,
      AppIconRole.help => selected ? Icons.help : Icons.help_outline,
      AppIconRole.warning =>
        selected ? Icons.warning_rounded : Icons.warning_amber_rounded,
      AppIconRole.error =>
        selected ? Icons.error_rounded : Icons.error_outline_rounded,
      AppIconRole.systemUpdate => Icons.system_update_rounded,
      AppIconRole.clean =>
        selected ? Icons.cleaning_services_rounded : Icons.cleaning_services_outlined,
      AppIconRole.lock => selected ? Icons.lock_rounded : Icons.lock_outline,
      AppIconRole.unlock =>
        selected ? Icons.lock_open_rounded : Icons.lock_open_outlined,
      AppIconRole.block => Icons.block_outlined,
      AppIconRole.speed => selected ? Icons.speed_rounded : Icons.speed_outlined,
      AppIconRole.speaker =>
        selected ? Icons.volume_up_rounded : Icons.volume_up_outlined,
      AppIconRole.speakerGroup =>
        selected ? Icons.speaker_group_rounded : Icons.speaker_group_outlined,
      AppIconRole.volumeLow => Icons.volume_down,
      AppIconRole.volumeOff => Icons.volume_off_rounded,
      AppIconRole.headphones =>
        selected ? Icons.headphones_rounded : Icons.headphones_outlined,
      AppIconRole.music =>
        selected ? Icons.audiotrack_rounded : Icons.audiotrack_outlined,
      AppIconRole.soundbar => Icons.graphic_eq_rounded,
      AppIconRole.cast =>
        selected ? Icons.cast_connected_rounded : Icons.cast_connected_outlined,
      AppIconRole.screen =>
        selected ? Icons.aspect_ratio_rounded : Icons.aspect_ratio_outlined,
      AppIconRole.expandFull => Icons.open_in_full_rounded,
      AppIconRole.compress => Icons.compress_rounded,
      AppIconRole.fullscreenExit => Icons.fullscreen_exit_rounded,
      AppIconRole.rotateScreen =>
        selected ? Icons.screen_rotation_alt_rounded : Icons.screen_rotation_alt_outlined,
      AppIconRole.history => CustomIcons.history,
      AppIconRole.later =>
        selected ? Icons.watch_later_rounded : CustomIcons.watch_later_outlined,
      AppIconRole.timer => selected ? Icons.timer_rounded : Icons.timer_outlined,
      AppIconRole.sleep =>
        selected ? Icons.bedtime_rounded : Icons.bedtime_outlined,
      AppIconRole.favorite =>
        selected
            ? CustomIcons.star_favorite_solid
            : CustomIcons.star_favorite_line,
      AppIconRole.heart =>
        selected ? Icons.favorite_rounded : Icons.favorite_border_rounded,
      AppIconRole.thumbUp =>
        selected ? Icons.thumb_up_rounded : Icons.thumb_up_outlined,
      AppIconRole.thumbDown =>
        selected ? Icons.thumb_down_rounded : Icons.thumb_down_off_alt_outlined,
      AppIconRole.subscription =>
        selected ? Icons.subscriptions_rounded : CustomIcons.subscriptions_outlined,
      AppIconRole.download =>
        selected ? Icons.download_rounded : CustomIcons.download,
      AppIconRole.upload =>
        selected ? Icons.upload_rounded : Icons.upload_outlined,
      AppIconRole.share => CustomIcons.share_node,
      AppIconRole.openExternal => Icons.open_in_new_rounded,
      AppIconRole.folder =>
        selected ? Icons.folder_rounded : Icons.folder_open_rounded,
      AppIconRole.archive =>
        selected ? Icons.archive_rounded : Icons.archive_outlined,
      AppIconRole.bookmark =>
        selected ? Icons.bookmark_rounded : Icons.bookmark_outline_rounded,
      AppIconRole.pin =>
        selected ? Icons.push_pin_rounded : Icons.push_pin_outlined,
      AppIconRole.tag => Icons.tag_rounded,
      AppIconRole.aiAgent =>
        selected ? Icons.auto_awesome_rounded : Icons.auto_awesome_outlined,
      AppIconRole.sparkle =>
        selected ? Icons.auto_fix_high_rounded : Icons.auto_fix_high_outlined,
      AppIconRole.robot =>
        selected ? Icons.smart_toy_rounded : Icons.smart_toy_outlined,
      AppIconRole.workshop =>
        selected ? Icons.storefront_rounded : Icons.storefront_outlined,
      AppIconRole.mall =>
        selected ? Icons.shopping_bag_rounded : Icons.shopping_bag_outlined,
      AppIconRole.cart =>
        selected ? Icons.shopping_cart_rounded : Icons.shopping_cart_outlined,
      AppIconRole.gift =>
        selected ? Icons.card_giftcard_rounded : Icons.card_giftcard_outlined,
      AppIconRole.ticket =>
        selected ? Icons.confirmation_number_rounded : Icons.confirmation_number_outlined,
      AppIconRole.shipping =>
        selected ? Icons.local_shipping_rounded : Icons.local_shipping_outlined,
      AppIconRole.creator =>
        selected ? Icons.video_call_rounded : Icons.video_call_outlined,
      AppIconRole.publish => Icons.add_to_queue_rounded,
      AppIconRole.shortVideo =>
        selected ? Icons.smart_display_rounded : Icons.smart_display_outlined,
      AppIconRole.podcast =>
        selected ? Icons.podcasts_rounded : Icons.podcasts_outlined,
      AppIconRole.dressUp =>
        selected ? Icons.checkroom_rounded : Icons.checkroom_outlined,
      AppIconRole.analytics =>
        selected ? Icons.analytics_rounded : Icons.analytics_outlined,
      AppIconRole.trending => Icons.trending_up,
      AppIconRole.pip => Icons.picture_in_picture_alt_rounded,
      AppIconRole.multitask =>
        selected ? Icons.view_quilt_rounded : Icons.view_quilt_outlined,
      AppIconRole.dock => selected ? Icons.dock_rounded : Icons.dock_outlined,
      AppIconRole.qrCode => Icons.qr_code_rounded,
      AppIconRole.qrScanner => Icons.qr_code_scanner,
      AppIconRole.link => Icons.link_rounded,
      AppIconRole.keyboard =>
        selected ? Icons.keyboard_rounded : Icons.keyboard_outlined,
      AppIconRole.mouse => selected ? Icons.mouse_rounded : Icons.mouse_outlined,
      AppIconRole.gesture =>
        selected ? Icons.touch_app_rounded : Icons.touch_app_outlined,
      AppIconRole.vibration =>
        selected ? Icons.vibration_rounded : Icons.vibration_outlined,
      AppIconRole.edit => selected ? Icons.edit_rounded : Icons.edit_outlined,
      AppIconRole.delete =>
        selected ? Icons.delete_rounded : Icons.delete_outline_rounded,
      AppIconRole.copy => Icons.copy_rounded,
      AppIconRole.network => Icons.wifi_rounded,
      AppIconRole.wifiTethering => Icons.wifi_tethering,
      AppIconRole.storage =>
        selected ? Icons.storage_rounded : Icons.storage_outlined,
      AppIconRole.memory =>
        selected ? Icons.memory_rounded : Icons.memory_outlined,
      AppIconRole.terminal => Icons.terminal_rounded,
      AppIconRole.translate => Icons.translate,
      AppIconRole.fontScale => Icons.text_fields,
      AppIconRole.listToc => Icons.toc_outlined,
      AppIconRole.location =>
        selected ? Icons.location_on_rounded : Icons.location_on_outlined,
      AppIconRole.publicWeb => Icons.public_rounded,
      AppIconRole.bolt => Icons.bolt_rounded,
      AppIconRole.emoji =>
        selected ? Icons.emoji_emotions : Icons.emoji_emotions_outlined,
      AppIconRole.badge => selected ? Icons.badge_rounded : Icons.badge_outlined,
      AppIconRole.wallet =>
        selected ? Icons.account_balance_wallet_rounded : Icons.account_balance_wallet_outlined,
      AppIconRole.coin =>
        selected ? Icons.toll_rounded : Icons.toll_outlined,
      AppIconRole.lightbulb =>
        selected ? Icons.tips_and_updates_rounded : Icons.tips_and_updates_outlined,
      AppIconRole.bug =>
        selected ? Icons.bug_report_rounded : Icons.bug_report_outlined,
      AppIconRole.hub => selected ? Icons.hub_rounded : Icons.hub_outlined,
      AppIconRole.swap => Icons.swap_horiz_rounded,
      AppIconRole.dragHandle => Icons.drag_indicator_rounded,
      AppIconRole.checkboxChecked =>
        selected ? Icons.check_box_rounded : Icons.check_box_outlined,
      AppIconRole.checkboxUnchecked => Icons.check_box_outline_blank,
      AppIconRole.radioChecked => Icons.radio_button_checked,
      AppIconRole.zoomIn => Icons.zoom_in_rounded,
      AppIconRole.doc =>
        selected ? Icons.description_rounded : Icons.description_outlined,
      AppIconRole.image => selected ? Icons.image_rounded : Icons.image_outlined,
      AppIconRole.camera =>
        selected ? Icons.photo_camera_rounded : Icons.photo_camera_outlined,
      AppIconRole.vpn => Icons.vpn_lock_rounded,
      AppIconRole.power => Icons.power_settings_new_rounded,
      AppIconRole.attachFile => Icons.attach_file_rounded,
    };
  }

  static IconData cupertinoFor(AppIconRole role, {bool selected = false}) {
    return switch (role) {
      AppIconRole.home =>
        selected ? CupertinoIcons.house_fill : CupertinoIcons.house,
      AppIconRole.dynamics => CupertinoIcons.asterisk_circle,
      AppIconRole.mine =>
        selected
            ? CupertinoIcons.person_crop_circle_fill
            : CupertinoIcons.person_crop_circle,
      AppIconRole.search => CupertinoIcons.search,
      AppIconRole.settings =>
        selected ? CupertinoIcons.gear_alt_fill : CupertinoIcons.gear_alt,
      AppIconRole.back => CupertinoIcons.chevron_back,
      AppIconRole.forward => CupertinoIcons.arrow_right,
      AppIconRole.chevronRight => CupertinoIcons.chevron_forward,
      AppIconRole.chevronLeft => CupertinoIcons.chevron_left,
      AppIconRole.chevronUp => CupertinoIcons.chevron_up,
      AppIconRole.chevronDown => CupertinoIcons.chevron_down,
      AppIconRole.arrowUp => CupertinoIcons.arrow_up,
      AppIconRole.arrowDown => CupertinoIcons.arrow_down,
      AppIconRole.unfoldMore => CupertinoIcons.chevron_up_chevron_down,
      AppIconRole.close => CupertinoIcons.xmark,
      AppIconRole.check => CupertinoIcons.checkmark,
      AppIconRole.checkCircle =>
        selected
            ? CupertinoIcons.checkmark_circle_fill
            : CupertinoIcons.checkmark_circle,
      AppIconRole.add =>
        selected ? CupertinoIcons.plus_circle_fill : CupertinoIcons.plus_circle,
      AppIconRole.minus =>
        selected
            ? CupertinoIcons.minus_circle_fill
            : CupertinoIcons.minus_circle,
      AppIconRole.more => CupertinoIcons.ellipsis_vertical,
      AppIconRole.moreHoriz => CupertinoIcons.ellipsis,
      AppIconRole.refresh => CupertinoIcons.arrow_clockwise,
      AppIconRole.sync => CupertinoIcons.arrow_2_circlepath,
      AppIconRole.restore => CupertinoIcons.arrow_counterclockwise,
      AppIconRole.filter => CupertinoIcons.line_horizontal_3_decrease,
      AppIconRole.sort => CupertinoIcons.arrow_up_arrow_down,
      AppIconRole.notifications =>
        selected ? CupertinoIcons.bell_fill : CupertinoIcons.bell,
      AppIconRole.notificationsOff =>
        selected ? CupertinoIcons.bell_slash_fill : CupertinoIcons.bell_slash,
      AppIconRole.message =>
        selected ? CupertinoIcons.envelope_fill : CupertinoIcons.envelope,
      AppIconRole.comment =>
        selected
            ? CupertinoIcons.bubble_left_bubble_right_fill
            : CupertinoIcons.bubble_left_bubble_right,
      AppIconRole.forum =>
        selected ? CupertinoIcons.bubble_left_fill : CupertinoIcons.bubble_left,
      AppIconRole.reply =>
        selected
            ? CupertinoIcons.arrowshape_turn_up_left_fill
            : CupertinoIcons.arrowshape_turn_up_left,
      AppIconRole.send =>
        selected ? CupertinoIcons.paperplane_fill : CupertinoIcons.paperplane,
      AppIconRole.menu => CupertinoIcons.line_horizontal_3,
      AppIconRole.grid =>
        selected
            ? CupertinoIcons.square_grid_2x2_fill
            : CupertinoIcons.square_grid_2x2,
      AppIconRole.themeLight =>
        selected ? CupertinoIcons.sun_max_fill : CupertinoIcons.sun_max,
      AppIconRole.themeDark =>
        selected ? CupertinoIcons.moon_stars_fill : CupertinoIcons.moon_stars,
      AppIconRole.themeSystem => CupertinoIcons.circle_lefthalf_fill,
      AppIconRole.styleMaterial =>
        selected ? CupertinoIcons.layers_fill : CupertinoIcons.layers,
      AppIconRole.styleMiuix => CupertinoIcons.app_badge,
      AppIconRole.styleFluent => CupertinoIcons.desktopcomputer,
      AppIconRole.palette =>
        selected
            ? CupertinoIcons.eyedropper_full
            : CupertinoIcons.eyedropper_halffull,
      AppIconRole.brush =>
        selected ? CupertinoIcons.paintbrush_fill : CupertinoIcons.paintbrush,
      AppIconRole.motion => CupertinoIcons.wand_stars,
      AppIconRole.tune => CupertinoIcons.slider_horizontal_3,
      AppIconRole.brightness =>
        selected ? CupertinoIcons.sun_min_fill : CupertinoIcons.sun_min,
      AppIconRole.incognito => CupertinoIcons.eyeglasses,
      AppIconRole.incognitoOff =>
        selected
            ? CupertinoIcons.shield_slash_fill
            : CupertinoIcons.shield_slash,
      AppIconRole.switchAccount =>
        selected
            ? CupertinoIcons.person_2_square_stack_fill
            : CupertinoIcons.person_2_square_stack,
      AppIconRole.together =>
        selected ? CupertinoIcons.person_2_fill : CupertinoIcons.person_2,
      AppIconRole.privacy =>
        selected ? CupertinoIcons.shield_fill : CupertinoIcons.shield,
      AppIconRole.verified =>
        selected
            ? CupertinoIcons.checkmark_shield_fill
            : CupertinoIcons.checkmark_shield,
      AppIconRole.login =>
        selected
            ? CupertinoIcons.arrow_right_square_fill
            : CupertinoIcons.arrow_right_square,
      AppIconRole.logout =>
        selected
            ? CupertinoIcons.arrow_left_square_fill
            : CupertinoIcons.arrow_left_square,
      AppIconRole.visibility =>
        selected ? CupertinoIcons.eye_fill : CupertinoIcons.eye,
      AppIconRole.visibilityOff =>
        selected ? CupertinoIcons.eye_slash_fill : CupertinoIcons.eye_slash,
      AppIconRole.cookie =>
        selected ? CupertinoIcons.staroflife_fill : CupertinoIcons.staroflife,
      AppIconRole.password => CupertinoIcons.lock_rotation,
      AppIconRole.recommend =>
        selected ? CupertinoIcons.compass_fill : CupertinoIcons.compass,
      AppIconRole.hot =>
        selected ? CupertinoIcons.flame_fill : CupertinoIcons.flame,
      AppIconRole.live => CupertinoIcons.antenna_radiowaves_left_right,
      AppIconRole.video => CupertinoIcons.film,
      AppIconRole.play =>
        selected ? CupertinoIcons.play_circle_fill : CupertinoIcons.play_circle,
      AppIconRole.pause =>
        selected
            ? CupertinoIcons.pause_circle_fill
            : CupertinoIcons.pause_circle,
      AppIconRole.stop =>
        selected ? CupertinoIcons.stop_circle_fill : CupertinoIcons.stop_circle,
      AppIconRole.skipNext =>
        selected ? CupertinoIcons.forward_end_fill : CupertinoIcons.forward_end,
      AppIconRole.skipPrev =>
        selected
            ? CupertinoIcons.backward_end_fill
            : CupertinoIcons.backward_end,
      AppIconRole.repeat => CupertinoIcons.arrow_2_squarepath,
      AppIconRole.danmaku => CupertinoIcons.captions_bubble,
      AppIconRole.danmakuOff => CupertinoIcons.text_bubble,
      AppIconRole.subtitles => CupertinoIcons.text_alignleft,
      AppIconRole.subtitleOff => CupertinoIcons.minus_rectangle,
      AppIconRole.hdQuality => CupertinoIcons.rectangle_badge_checkmark,
      AppIconRole.experiment =>
        selected ? CupertinoIcons.lab_flask_solid : CupertinoIcons.lab_flask,
      AppIconRole.extension => CupertinoIcons.cube_box,
      AppIconRole.webdav =>
        selected ? CupertinoIcons.tray_2_fill : CupertinoIcons.tray_2,
      AppIconRole.cloud =>
        selected ? CupertinoIcons.cloud_fill : CupertinoIcons.cloud,
      AppIconRole.about =>
        selected ? CupertinoIcons.info_circle_fill : CupertinoIcons.info_circle,
      AppIconRole.help =>
        selected
            ? CupertinoIcons.question_circle_fill
            : CupertinoIcons.question_circle,
      AppIconRole.warning =>
        selected
            ? CupertinoIcons.exclamationmark_triangle_fill
            : CupertinoIcons.exclamationmark_triangle,
      AppIconRole.error =>
        selected
            ? CupertinoIcons.exclamationmark_octagon_fill
            : CupertinoIcons.exclamationmark_octagon,
      AppIconRole.systemUpdate =>
        selected
            ? CupertinoIcons.arrow_down_doc_fill
            : CupertinoIcons.arrow_down_doc,
      AppIconRole.clean => CupertinoIcons.trash_slash,
      AppIconRole.lock =>
        selected ? CupertinoIcons.lock_fill : CupertinoIcons.lock,
      AppIconRole.unlock =>
        selected ? CupertinoIcons.lock_open_fill : CupertinoIcons.lock_open,
      AppIconRole.block => CupertinoIcons.hand_raised,
      AppIconRole.speed => CupertinoIcons.speedometer,
      AppIconRole.speaker =>
        selected ? CupertinoIcons.speaker_2_fill : CupertinoIcons.speaker_2,
      AppIconRole.speakerGroup =>
        selected ? CupertinoIcons.hifispeaker_fill : CupertinoIcons.hifispeaker,
      AppIconRole.volumeLow => CupertinoIcons.speaker_1,
      AppIconRole.volumeOff =>
        selected
            ? CupertinoIcons.speaker_slash_fill
            : CupertinoIcons.speaker_slash,
      AppIconRole.headphones => CupertinoIcons.headphones,
      AppIconRole.music => CupertinoIcons.music_note_2,
      AppIconRole.soundbar => CupertinoIcons.waveform,
      AppIconRole.cast => CupertinoIcons.tv,
      AppIconRole.screen => CupertinoIcons.rectangle_expand_vertical,
      AppIconRole.expandFull => CupertinoIcons.arrow_up_left_arrow_down_right,
      AppIconRole.compress => CupertinoIcons.arrow_down_right_arrow_up_left,
      AppIconRole.fullscreenExit => CupertinoIcons.arrow_down_right_square,
      AppIconRole.rotateScreen => CupertinoIcons.crop_rotate,
      AppIconRole.history => CupertinoIcons.arrow_counterclockwise_circle,
      AppIconRole.later =>
        selected ? CupertinoIcons.clock_fill : CupertinoIcons.clock,
      AppIconRole.timer =>
        selected ? CupertinoIcons.stopwatch_fill : CupertinoIcons.stopwatch,
      AppIconRole.sleep =>
        selected ? CupertinoIcons.moon_zzz_fill : CupertinoIcons.moon_zzz,
      AppIconRole.favorite =>
        selected ? CupertinoIcons.star_fill : CupertinoIcons.star,
      AppIconRole.heart =>
        selected ? CupertinoIcons.heart_fill : CupertinoIcons.heart,
      AppIconRole.thumbUp =>
        selected
            ? CupertinoIcons.hand_thumbsup_fill
            : CupertinoIcons.hand_thumbsup,
      AppIconRole.thumbDown =>
        selected
            ? CupertinoIcons.hand_thumbsdown_fill
            : CupertinoIcons.hand_thumbsdown,
      AppIconRole.subscription =>
        selected
            ? CupertinoIcons.rectangle_stack_fill
            : CupertinoIcons.rectangle_stack,
      AppIconRole.download =>
        selected
            ? CupertinoIcons.arrow_down_circle_fill
            : CupertinoIcons.arrow_down_circle,
      AppIconRole.upload =>
        selected
            ? CupertinoIcons.tray_arrow_up_fill
            : CupertinoIcons.tray_arrow_up,
      AppIconRole.share =>
        selected
            ? CupertinoIcons.square_arrow_up_fill
            : CupertinoIcons.square_arrow_up,
      AppIconRole.openExternal =>
        selected
            ? CupertinoIcons.arrow_up_right_square_fill
            : CupertinoIcons.arrow_up_right_square,
      AppIconRole.folder =>
        selected ? CupertinoIcons.folder_fill : CupertinoIcons.folder,
      AppIconRole.archive =>
        selected ? CupertinoIcons.archivebox_fill : CupertinoIcons.archivebox,
      AppIconRole.bookmark =>
        selected ? CupertinoIcons.bookmark_fill : CupertinoIcons.bookmark,
      AppIconRole.pin =>
        selected ? CupertinoIcons.pin_fill : CupertinoIcons.pin,
      AppIconRole.tag =>
        selected ? CupertinoIcons.tag_fill : CupertinoIcons.tag,
      AppIconRole.aiAgent => CupertinoIcons.sparkles,
      AppIconRole.sparkle => CupertinoIcons.wand_rays,
      AppIconRole.robot => CupertinoIcons.macwindow,
      AppIconRole.workshop =>
        selected ? CupertinoIcons.hammer_fill : CupertinoIcons.hammer,
      AppIconRole.mall =>
        selected ? CupertinoIcons.bag_fill : CupertinoIcons.bag,
      AppIconRole.cart =>
        selected ? CupertinoIcons.cart_fill : CupertinoIcons.cart,
      AppIconRole.gift =>
        selected ? CupertinoIcons.gift_fill : CupertinoIcons.gift,
      AppIconRole.ticket =>
        selected ? CupertinoIcons.ticket_fill : CupertinoIcons.ticket,
      AppIconRole.shipping =>
        selected ? CupertinoIcons.car_fill : CupertinoIcons.car,
      AppIconRole.creator =>
        selected
            ? CupertinoIcons.person_crop_rectangle_fill
            : CupertinoIcons.person_crop_rectangle,
      AppIconRole.publish =>
        selected ? CupertinoIcons.plus_app_fill : CupertinoIcons.plus_app,
      AppIconRole.shortVideo =>
        selected
            ? CupertinoIcons.play_rectangle_fill
            : CupertinoIcons.play_rectangle,
      AppIconRole.podcast => CupertinoIcons.tuningfork,
      AppIconRole.dressUp => CupertinoIcons.tag_circle,
      AppIconRole.analytics =>
        selected ? CupertinoIcons.chart_bar_fill : CupertinoIcons.chart_bar,
      AppIconRole.trending => CupertinoIcons.chart_bar_alt_fill,
      AppIconRole.pip => CupertinoIcons.rectangle_on_rectangle,
      AppIconRole.multitask => CupertinoIcons.rectangle_on_rectangle_angled,
      AppIconRole.dock => CupertinoIcons.uiwindow_split_2x1,
      AppIconRole.qrCode => CupertinoIcons.qrcode,
      AppIconRole.qrScanner => CupertinoIcons.qrcode_viewfinder,
      AppIconRole.link => CupertinoIcons.link,
      AppIconRole.keyboard => CupertinoIcons.keyboard,
      AppIconRole.mouse => CupertinoIcons.hand_draw,
      AppIconRole.gesture => CupertinoIcons.hand_draw_fill,
      AppIconRole.vibration => CupertinoIcons.waveform_path_ecg,
      AppIconRole.edit => CupertinoIcons.pencil,
      AppIconRole.delete =>
        selected ? CupertinoIcons.trash_fill : CupertinoIcons.trash,
      AppIconRole.copy =>
        selected
            ? CupertinoIcons.doc_on_clipboard_fill
            : CupertinoIcons.doc_on_clipboard,
      AppIconRole.network => CupertinoIcons.wifi,
      AppIconRole.wifiTethering => CupertinoIcons.personalhotspot,
      AppIconRole.storage =>
        selected ? CupertinoIcons.tray_full_fill : CupertinoIcons.tray_full,
      AppIconRole.memory => CupertinoIcons.memories,
      AppIconRole.terminal => CupertinoIcons.chevron_left_slash_chevron_right,
      AppIconRole.translate => CupertinoIcons.textformat_abc,
      AppIconRole.fontScale => CupertinoIcons.textformat_size,
      AppIconRole.listToc => CupertinoIcons.list_bullet,
      AppIconRole.location =>
        selected ? CupertinoIcons.location_fill : CupertinoIcons.location,
      AppIconRole.publicWeb => CupertinoIcons.globe,
      AppIconRole.bolt =>
        selected ? CupertinoIcons.bolt_fill : CupertinoIcons.bolt,
      AppIconRole.emoji =>
        selected ? CupertinoIcons.smiley_fill : CupertinoIcons.smiley,
      AppIconRole.badge => CupertinoIcons.rosette,
      AppIconRole.wallet => CupertinoIcons.creditcard,
      AppIconRole.coin => CupertinoIcons.circle,
      AppIconRole.lightbulb =>
        selected ? CupertinoIcons.lightbulb_fill : CupertinoIcons.lightbulb,
      AppIconRole.bug =>
        selected ? CupertinoIcons.ant_fill : CupertinoIcons.ant,
      AppIconRole.hub => CupertinoIcons.arrow_branch,
      AppIconRole.swap => CupertinoIcons.arrow_right_arrow_left,
      AppIconRole.dragHandle => CupertinoIcons.equal,
      AppIconRole.checkboxChecked => CupertinoIcons.checkmark_square_fill,
      AppIconRole.checkboxUnchecked => CupertinoIcons.checkmark_square,
      AppIconRole.radioChecked => CupertinoIcons.checkmark_alt_circle_fill,
      AppIconRole.zoomIn => CupertinoIcons.zoom_in,
      AppIconRole.doc =>
        selected ? CupertinoIcons.doc_text_fill : CupertinoIcons.doc_text,
      AppIconRole.image =>
        selected ? CupertinoIcons.photo_fill : CupertinoIcons.photo,
      AppIconRole.camera =>
        selected ? CupertinoIcons.camera_fill : CupertinoIcons.camera,
      AppIconRole.vpn => CupertinoIcons.lock_shield_fill,
      AppIconRole.power => CupertinoIcons.power,
      AppIconRole.attachFile => CupertinoIcons.paperclip,
    };
  }
}

void _drawRoundedBox(
  Canvas canvas,
  double x,
  double y,
  double w,
  double h,
  double r,
  Paint paint,
) {
  canvas.drawRRect(
    RRect.fromRectAndRadius(Rect.fromLTWH(x, y, w, h), Radius.circular(r)),
    paint,
  );
}

/// HyperOS 连续曲率超椭圆轮廓绘制（无死角圆角平滑过渡）
void _drawSquircleBox(
  Canvas canvas,
  double x,
  double y,
  double w,
  double h,
  double r,
  Paint paint,
) {
  final double cr = math.min(r, math.min(w, h) * 0.48);
  final double handle = cr * 0.42;
  final path = Path()
    ..moveTo(x + cr, y)
    ..lineTo(x + w - cr, y)
    ..cubicTo(x + w - handle, y, x + w, y + handle, x + w, y + cr)
    ..lineTo(x + w, y + h - cr)
    ..cubicTo(x + w, y + h - handle, x + w - handle, y + h, x + w - cr, y + h)
    ..lineTo(x + cr, y + h)
    ..cubicTo(x + handle, y + h, x, y + h - handle, x, y + h - cr)
    ..lineTo(x, y + cr)
    ..cubicTo(x, y + handle, x + handle, y, x + cr, y)
    ..close();
  canvas.drawPath(path, paint);
}

void _drawStar4(Canvas canvas, Offset c, double r, Paint paint) {
  final path = Path()
    ..moveTo(c.dx, c.dy - r)
    ..quadraticBezierTo(c.dx, c.dy, c.dx + r, c.dy)
    ..quadraticBezierTo(c.dx, c.dy, c.dx, c.dy + r)
    ..quadraticBezierTo(c.dx, c.dy, c.dx - r, c.dy)
    ..quadraticBezierTo(c.dx, c.dy, c.dx, c.dy - r)
    ..close();
  canvas.drawPath(path, paint);
}

void _drawPolyStar5(
  Canvas canvas,
  Offset c,
  double outer,
  double inner,
  Paint p,
) {
  final path = Path();
  for (int i = 0; i < 10; i++) {
    final rad = (-math.pi / 2) + i * (math.pi / 5);
    final radius = i.isEven ? outer : inner;
    final pt = Offset(
      c.dx + math.cos(rad) * radius,
      c.dy + math.sin(rad) * radius,
    );
    if (i == 0) {
      path.moveTo(pt.dx, pt.dy);
    } else {
      path.lineTo(pt.dx, pt.dy);
    }
  }
  path.close();
  canvas.drawPath(path, p);
}

/// HyperOS / Miuix 圆润超椭圆双态定制矢量绘制器
class _MiuixGlyphPainter extends CustomPainter {
  const _MiuixGlyphPainter({
    required this.role,
    required this.color,
    required this.selected,
  });

  final AppIconRole role;
  final Color color;
  final bool selected;

  @override
  void paint(Canvas canvas, Size size) {
    canvas
      ..save()
      ..scale(size.width / 24.0, size.height / 24.0);

    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.82
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final softFill = Paint()
      ..color = color.withValues(alpha: selected ? 0.24 : 0.11)
      ..style = PaintingStyle.fill;

    final activeTint = Paint()
      ..color = color.withValues(alpha: 0.24)
      ..style = PaintingStyle.fill;

    final solidFill = Paint()
      ..color = color
      ..style = PaintingStyle.fill;

    switch (role) {
      case AppIconRole.home:
        final house = Path()
          ..moveTo(4.0, 10.6)
          ..quadraticBezierTo(4.0, 9.6, 4.8, 8.9)
          ..lineTo(10.8, 4.3)
          ..quadraticBezierTo(12.0, 3.4, 13.2, 4.3)
          ..lineTo(19.2, 8.9)
          ..quadraticBezierTo(20.0, 9.6, 20.0, 10.6)
          ..lineTo(20.0, 17.8)
          ..quadraticBezierTo(20.0, 20.0, 17.8, 20.0)
          ..lineTo(6.2, 20.0)
          ..quadraticBezierTo(4.0, 20.0, 4.0, 17.8)
          ..close();
        if (selected) canvas.drawPath(house, activeTint);
        canvas.drawPath(house, stroke);
        _drawSquircleBox(
          canvas,
          9.4,
          13.2,
          5.2,
          6.8,
          2.4,
          selected ? solidFill : stroke,
        );

      case AppIconRole.dynamics:
        if (selected) _drawSquircleBox(canvas, 3.6, 3.6, 16.8, 16.8, 6.4, activeTint);
        _drawSquircleBox(canvas, 3.6, 3.6, 16.8, 16.8, 6.4, stroke);
        canvas
          ..drawCircle(const Offset(12, 12), 4.0, selected ? solidFill : stroke)
          ..drawCircle(const Offset(16.8, 7.2), 1.2, solidFill);

      case AppIconRole.mine:
        if (selected) {
          canvas.drawCircle(const Offset(12, 8.0), 3.7, activeTint);
        }
        canvas.drawCircle(const Offset(12, 8.0), 3.7, stroke);
        final body = Path()
          ..moveTo(5.2, 19.6)
          ..cubicTo(5.2, 14.5, 8.5, 13.8, 12.0, 13.8)
          ..cubicTo(15.5, 13.8, 18.8, 14.5, 18.8, 19.6);
        if (selected) {
          final closedBody = Path.from(body)..close();
          canvas.drawPath(closedBody, activeTint);
        }
        canvas.drawPath(body, stroke);

      case AppIconRole.search:
        if (selected) canvas.drawCircle(const Offset(10.8, 10.8), 6.4, activeTint);
        canvas
          ..drawCircle(const Offset(10.8, 10.8), 6.4, stroke)
          ..drawLine(const Offset(15.5, 15.5), const Offset(19.8, 19.8), stroke);

      case AppIconRole.settings:
        final gear = Path();
        for (int i = 0; i < 16; i++) {
          final rad = i * math.pi / 8;
          final r = i.isEven ? 8.6 : 7.0;
          final pt = Offset(12 + math.cos(rad) * r, 12 + math.sin(rad) * r);
          if (i == 0) {
            gear.moveTo(pt.dx, pt.dy);
          } else {
            gear.lineTo(pt.dx, pt.dy);
          }
        }
        gear.close();
        if (selected) canvas.drawPath(gear, activeTint);
        canvas
          ..drawPath(gear, stroke)
          ..drawCircle(const Offset(12, 12), 3.0, selected ? solidFill : stroke);

      case AppIconRole.notifications:
      case AppIconRole.notificationsOff:
        final bell = Path()
          ..moveTo(6.2, 16.0)
          ..lineTo(6.8, 10.4)
          ..arcToPoint(
            const Offset(17.2, 10.4),
            radius: const Radius.circular(5.2),
          )
          ..lineTo(17.8, 16.0)
          ..close();
        if (selected) canvas.drawPath(bell, activeTint);
        canvas
          ..drawPath(bell, stroke)
          ..drawLine(const Offset(4.8, 16.2), const Offset(19.2, 16.2), stroke)
          ..drawArc(
            const Rect.fromLTWH(10.0, 16.8, 4.0, 2.8),
            0,
            math.pi,
            false,
            stroke,
          );
        if (role == AppIconRole.notificationsOff) {
          canvas.drawLine(
            const Offset(4.6, 4.6),
            const Offset(19.4, 19.4),
            stroke,
          );
        }

      case AppIconRole.message:
        _drawSquircleBox(
          canvas,
          3.4,
          5.2,
          17.2,
          13.6,
          4.4,
          selected ? activeTint : stroke,
        );
        if (selected) _drawSquircleBox(canvas, 3.4, 5.2, 17.2, 13.6, 4.4, stroke);
        canvas.drawPath(
          Path()
            ..moveTo(5.6, 8.0)
            ..quadraticBezierTo(12.0, 13.6, 18.4, 8.0),
          stroke,
        );

      case AppIconRole.comment:
        final bubble = Path()
          ..moveTo(4.0, 9.2)
          ..quadraticBezierTo(4.0, 4.6, 9.0, 4.6)
          ..lineTo(15.0, 4.6)
          ..quadraticBezierTo(20.0, 4.6, 20.0, 9.2)
          ..lineTo(20.0, 12.6)
          ..quadraticBezierTo(20.0, 16.8, 15.2, 16.8)
          ..lineTo(10.2, 16.8)
          ..lineTo(6.8, 19.6)
          ..lineTo(7.4, 16.6)
          ..quadraticBezierTo(4.0, 16.0, 4.0, 12.6)
          ..close();
        if (selected) canvas.drawPath(bubble, activeTint);
        canvas
          ..drawPath(bubble, stroke)
          ..drawLine(const Offset(7.8, 9.4), const Offset(16.2, 9.4), stroke)
          ..drawLine(const Offset(7.8, 12.6), const Offset(13.6, 12.6), stroke);

      case AppIconRole.filter:
        final funnel = Path()
          ..moveTo(4.2, 6.2)
          ..quadraticBezierTo(4.2, 5.0, 5.4, 5.0)
          ..lineTo(18.6, 5.0)
          ..quadraticBezierTo(19.8, 5.0, 19.8, 6.2)
          ..lineTo(14.0, 12.8)
          ..lineTo(14.0, 18.2)
          ..quadraticBezierTo(14.0, 19.2, 13.0, 18.8)
          ..lineTo(10.5, 17.6)
          ..quadraticBezierTo(10.0, 17.4, 10.0, 16.5)
          ..lineTo(10.0, 12.8)
          ..close();
        if (selected) canvas.drawPath(funnel, activeTint);
        canvas.drawPath(funnel, stroke);

      case AppIconRole.sort:
        if (selected) _drawSquircleBox(canvas, 3.6, 3.6, 16.8, 16.8, 5.6, activeTint);
        canvas
          ..drawLine(const Offset(8.5, 5.5), const Offset(8.5, 18.2), stroke)
          ..drawPath(
            Path()
              ..moveTo(5.6, 8.4)
              ..lineTo(8.5, 5.2)
              ..lineTo(11.4, 8.4),
            stroke,
          )
          ..drawLine(const Offset(15.5, 5.8), const Offset(15.5, 18.5), stroke)
          ..drawPath(
            Path()
              ..moveTo(12.6, 15.6)
              ..lineTo(15.5, 18.8)
              ..lineTo(18.4, 15.6),
            stroke,
          );

      case AppIconRole.refresh:
        if (selected) canvas.drawCircle(const Offset(12, 12), 7.6, activeTint);
        canvas
          ..drawArc(
            const Rect.fromLTWH(4.6, 4.6, 14.8, 14.8),
            -math.pi * 0.35,
            math.pi * 1.65,
            false,
            stroke,
          )
          ..drawPath(
            Path()
              ..moveTo(15.2, 4.6)
              ..lineTo(18.8, 5.4)
              ..lineTo(18.0, 9.0),
            stroke,
          );

      case AppIconRole.checkCircle:
        canvas
          ..drawCircle(const Offset(12, 12), 8.2, softFill)
          ..drawCircle(const Offset(12, 12), 8.2, stroke)
          ..drawPath(
            Path()
              ..moveTo(8.2, 12.2)
              ..lineTo(11.0, 15.0)
              ..lineTo(16.0, 9.4),
            stroke,
          );

      case AppIconRole.themeLight:
        canvas
          ..drawCircle(const Offset(12, 12), 4.2, selected ? solidFill : softFill)
          ..drawCircle(const Offset(12, 12), 4.2, stroke);
        for (int i = 0; i < 8; i++) {
          final rad = i * math.pi / 4;
          canvas.drawLine(
            Offset(12 + math.cos(rad) * 6.8, 12 + math.sin(rad) * 6.8),
            Offset(12 + math.cos(rad) * 9.0, 12 + math.sin(rad) * 9.0),
            stroke,
          );
        }

      case AppIconRole.themeDark:
        final crescent = Path()
          ..moveTo(15.0, 4.4)
          ..arcToPoint(
            const Offset(19.6, 15.4),
            radius: const Radius.circular(7.0),
            clockwise: false,
          )
          ..arcToPoint(
            const Offset(15.0, 4.4),
            radius: const Radius.circular(8.2),
            largeArc: true,
          )
          ..close();
        if (selected) canvas.drawPath(crescent, activeTint);
        canvas.drawPath(crescent, stroke);
        _drawStar4(canvas, const Offset(17.6, 6.2), 2.0, solidFill);

      case AppIconRole.themeSystem:
        if (selected) canvas.drawCircle(const Offset(12, 12), 8.2, activeTint);
        canvas
          ..drawCircle(const Offset(12, 12), 8.0, stroke)
          ..drawArc(
            const Rect.fromLTWH(4.0, 4.0, 16.0, 16.0),
            -math.pi / 2,
            math.pi,
            true,
            solidFill,
          );
        if (selected) canvas.drawCircle(const Offset(12, 12), 2.4, softFill);

      case AppIconRole.styleMaterial:
        canvas
          ..drawPath(
            Path()
              ..moveTo(12, 4.2)
              ..lineTo(20, 8.8)
              ..lineTo(12, 13.4)
              ..lineTo(4, 8.8)
              ..close(),
            selected ? activeTint : stroke,
          )
          ..drawPath(
            Path()
              ..moveTo(12, 4.2)
              ..lineTo(20, 8.8)
              ..lineTo(12, 13.4)
              ..lineTo(4, 8.8)
              ..close(),
            stroke,
          )
          ..drawPath(
            Path()
              ..moveTo(4.2, 13.0)
              ..lineTo(12, 17.6)
              ..lineTo(19.8, 13.0),
            stroke,
          )
          ..drawPath(
            Path()
              ..moveTo(4.2, 16.8)
              ..lineTo(12, 20.6)
              ..lineTo(19.8, 16.8),
            stroke,
          );

      case AppIconRole.styleMiuix:
        _drawSquircleBox(canvas, 3.6, 3.6, 16.8, 16.8, 6.2, softFill);
        _drawSquircleBox(canvas, 3.6, 3.6, 16.8, 16.8, 6.2, stroke);
        canvas.drawCircle(
          const Offset(12, 12),
          3.4,
          selected ? solidFill : stroke,
        );

      case AppIconRole.styleFluent:
        for (final r in const [
          (4.2, 4.2, 6.8, 6.8),
          (13.0, 4.2, 6.8, 6.8),
          (4.2, 13.0, 6.8, 6.8),
          (13.0, 13.0, 6.8, 6.8),
        ]) {
          _drawRoundedBox(
            canvas,
            r.$1,
            r.$2,
            r.$3,
            r.$4,
            1.6,
            selected ? activeTint : stroke,
          );
          if (selected) _drawRoundedBox(canvas, r.$1, r.$2, r.$3, r.$4, 1.6, stroke);
        }

      case AppIconRole.palette:
        _drawSquircleBox(canvas, 4.0, 4.0, 7.2, 16.0, 3.0, softFill);
        _drawSquircleBox(canvas, 4.0, 4.0, 7.2, 16.0, 3.0, stroke);
        _drawSquircleBox(canvas, 13.0, 4.0, 7.0, 7.0, 2.8, stroke);
        _drawSquircleBox(canvas, 13.0, 13.0, 7.0, 7.0, 2.8, selected ? solidFill : stroke);

      case AppIconRole.motion:
        _drawStar4(canvas, const Offset(13.6, 9.4), 5.6, selected ? activeTint : stroke);
        if (selected) _drawStar4(canvas, const Offset(13.6, 9.4), 5.6, stroke);
        _drawStar4(canvas, const Offset(6.6, 16.8), 2.5, solidFill);
        canvas.drawLine(const Offset(4.4, 9.0), const Offset(8.2, 9.0), stroke);

      case AppIconRole.tune:
        if (selected) _drawSquircleBox(canvas, 3.6, 4.4, 16.8, 15.2, 4.8, activeTint);
        canvas
          ..drawLine(const Offset(4, 7.2), const Offset(20, 7.2), stroke)
          ..drawLine(const Offset(4, 12.0), const Offset(20, 12.0), stroke)
          ..drawLine(const Offset(4, 16.8), const Offset(20, 16.8), stroke)
          ..drawCircle(const Offset(9.0, 7.2), selected ? 2.4 : 2.0, solidFill)
          ..drawCircle(const Offset(15.5, 12.0), selected ? 2.4 : 2.0, solidFill)
          ..drawCircle(const Offset(10.5, 16.8), selected ? 2.4 : 2.0, solidFill);

      case AppIconRole.incognito:
      case AppIconRole.incognitoOff:
        _drawSquircleBox(
          canvas,
          7.2,
          4.5,
          9.6,
          6,
          2.6,
          selected ? activeTint : stroke,
        );
        if (selected) _drawSquircleBox(canvas, 7.2, 4.5, 9.6, 6, 2.6, stroke);
        canvas
          ..drawLine(const Offset(3.5, 10.5), const Offset(20.5, 10.5), stroke)
          ..drawCircle(const Offset(8.2, 15.8), 2.7, stroke)
          ..drawCircle(const Offset(15.8, 15.8), 2.7, stroke)
          ..drawLine(const Offset(10.9, 15.5), const Offset(13.1, 15.5), stroke);
        if (role == AppIconRole.incognitoOff) {
          canvas.drawLine(
            const Offset(4.5, 4.5),
            const Offset(19.5, 19.5),
            stroke,
          );
        }

      case AppIconRole.visibility:
      case AppIconRole.visibilityOff:
        final eye = Path()
          ..moveTo(3.4, 12.0)
          ..quadraticBezierTo(12.0, 5.2, 20.6, 12.0)
          ..quadraticBezierTo(12.0, 18.8, 3.4, 12.0)
          ..close();
        if (selected) canvas.drawPath(eye, activeTint);
        canvas
          ..drawPath(eye, stroke)
          ..drawCircle(const Offset(12, 12), 2.8, selected ? solidFill : stroke);
        if (role == AppIconRole.visibilityOff) {
          canvas.drawLine(
            const Offset(4.6, 4.6),
            const Offset(19.4, 19.4),
            stroke,
          );
        }

      case AppIconRole.play:
        canvas
          ..drawCircle(const Offset(12, 12), 8.2, softFill)
          ..drawCircle(const Offset(12, 12), 8.2, stroke)
          ..drawPath(
            Path()
              ..moveTo(10.2, 8.6)
              ..lineTo(16.0, 12.0)
              ..lineTo(10.2, 15.4)
              ..close(),
            solidFill,
          );

      case AppIconRole.pause:
        canvas
          ..drawCircle(const Offset(12, 12), 8.2, softFill)
          ..drawCircle(const Offset(12, 12), 8.2, stroke)
          ..drawLine(const Offset(9.8, 8.8), const Offset(9.8, 15.2), stroke)
          ..drawLine(const Offset(14.2, 8.8), const Offset(14.2, 15.2), stroke);

      case AppIconRole.stop:
        canvas
          ..drawCircle(const Offset(12, 12), 8.2, softFill)
          ..drawCircle(const Offset(12, 12), 8.2, stroke);
        _drawSquircleBox(canvas, 8.8, 8.8, 6.4, 6.4, 1.8, solidFill);

      case AppIconRole.danmaku:
      case AppIconRole.danmakuOff:
        _drawSquircleBox(canvas, 3.2, 4.6, 17.6, 14.0, 5.2, softFill);
        _drawSquircleBox(canvas, 3.2, 4.6, 17.6, 14.0, 5.2, stroke);
        canvas
          ..drawLine(const Offset(6.5, 9.2), const Offset(13.4, 9.2), stroke)
          ..drawLine(const Offset(15.6, 9.2), const Offset(17.5, 9.2), stroke)
          ..drawLine(const Offset(9.8, 13.8), const Offset(17.5, 13.8), stroke);
        if (role == AppIconRole.danmakuOff) {
          canvas.drawLine(
            const Offset(4.4, 4.4),
            const Offset(19.6, 19.6),
            stroke,
          );
        }

      case AppIconRole.subtitles:
      case AppIconRole.subtitleOff:
        _drawSquircleBox(canvas, 3.2, 5.0, 17.6, 13.8, 4.6, softFill);
        _drawSquircleBox(canvas, 3.2, 5.0, 17.6, 13.8, 4.6, stroke);
        canvas
          ..drawLine(const Offset(6.5, 11.4), const Offset(11.6, 11.4), stroke)
          ..drawLine(const Offset(13.8, 11.4), const Offset(17.4, 11.4), stroke)
          ..drawLine(const Offset(6.5, 14.8), const Offset(14.8, 14.8), stroke);
        if (role == AppIconRole.subtitleOff) {
          canvas.drawLine(
            const Offset(4.5, 4.5),
            const Offset(19.5, 19.5),
            stroke,
          );
        }

      case AppIconRole.about:
        canvas
          ..drawCircle(const Offset(12, 12), 8.2, softFill)
          ..drawCircle(const Offset(12, 12), 8.2, stroke)
          ..drawCircle(const Offset(12, 8.2), 1.15, solidFill)
          ..drawLine(const Offset(12, 11.2), const Offset(12, 16.4), stroke);

      case AppIconRole.help:
        canvas
          ..drawCircle(const Offset(12, 12), 8.2, softFill)
          ..drawCircle(const Offset(12, 12), 8.2, stroke)
          ..drawArc(
            const Rect.fromLTWH(9.2, 7.6, 5.6, 4.4),
            math.pi,
            math.pi * 1.25,
            false,
            stroke,
          )
          ..drawLine(const Offset(12, 12.5), const Offset(12, 13.8), stroke)
          ..drawCircle(const Offset(12, 16.5), 1.05, solidFill);

      case AppIconRole.warning:
        final tri = Path()
          ..moveTo(11.1, 4.8)
          ..quadraticBezierTo(12, 3.5, 12.9, 4.8)
          ..lineTo(19.8, 17.6)
          ..quadraticBezierTo(20.5, 19.0, 19.0, 19.0)
          ..lineTo(5.0, 19.0)
          ..quadraticBezierTo(3.5, 19.0, 4.2, 17.6)
          ..close();
        canvas
          ..drawPath(tri, softFill)
          ..drawPath(tri, stroke)
          ..drawLine(const Offset(12, 9.6), const Offset(12, 13.8), stroke)
          ..drawCircle(const Offset(12, 16.4), 1.05, solidFill);

      case AppIconRole.error:
        canvas
          ..drawCircle(const Offset(12, 12), 8.2, softFill)
          ..drawCircle(const Offset(12, 12), 8.2, stroke)
          ..drawLine(const Offset(12, 7.8), const Offset(12, 12.8), stroke)
          ..drawCircle(const Offset(12, 15.8), 1.05, solidFill);

      case AppIconRole.clean:
        canvas
          ..drawLine(const Offset(16.5, 4.2), const Offset(11.5, 11.2), stroke)
          ..drawPath(
            Path()
              ..moveTo(7.2, 11.2)
              ..lineTo(15.8, 11.2)
              ..lineTo(17.2, 19.0)
              ..quadraticBezierTo(12, 20.5, 5.8, 19.0)
              ..close(),
            selected ? activeTint : stroke,
          );
        if (selected) {
          canvas.drawPath(
            Path()
              ..moveTo(7.2, 11.2)
              ..lineTo(15.8, 11.2)
              ..lineTo(17.2, 19.0)
              ..quadraticBezierTo(12, 20.5, 5.8, 19.0)
              ..close(),
            stroke,
          );
        }

      case AppIconRole.lock:
      case AppIconRole.unlock:
        _drawSquircleBox(
          canvas,
          5.0,
          10.4,
          14.0,
          9.4,
          3.4,
          selected ? activeTint : softFill,
        );
        _drawSquircleBox(canvas, 5.0, 10.4, 14.0, 9.4, 3.4, stroke);
        canvas.drawCircle(const Offset(12, 15.0), 1.3, solidFill);
        if (role == AppIconRole.lock) {
          canvas.drawArc(
            const Rect.fromLTWH(8.0, 4.6, 8.0, 8.2),
            math.pi,
            math.pi,
            false,
            stroke,
          );
        } else {
          canvas.drawPath(
            Path()
              ..moveTo(8.2, 10.4)
              ..lineTo(8.2, 7.4)
              ..arcToPoint(
                const Offset(15.8, 7.4),
                radius: const Radius.circular(3.8),
              ),
            stroke,
          );
        }

      case AppIconRole.speed:
        if (selected) canvas.drawCircle(const Offset(12, 13.0), 7.4, activeTint);
        canvas
          ..drawArc(
            const Rect.fromLTWH(4.0, 5.2, 16.0, 15.0),
            math.pi * 0.85,
            math.pi * 1.3,
            false,
            stroke,
          )
          ..drawLine(const Offset(12, 14), const Offset(16.2, 9.8), stroke)
          ..drawCircle(const Offset(12, 14), 1.35, solidFill);

      case AppIconRole.cast:
        _drawSquircleBox(canvas, 3.5, 4.8, 17, 13.0, 4.2, softFill);
        _drawSquircleBox(canvas, 3.5, 4.8, 17, 13.0, 4.2, stroke);
        canvas
          ..drawArc(
            const Rect.fromLTWH(2.5, 13.5, 8.5, 8.5),
            -math.pi / 2,
            math.pi / 2,
            false,
            stroke,
          )
          ..drawCircle(const Offset(5.6, 17.6), 1.15, solidFill);

      case AppIconRole.history:
        if (selected) canvas.drawCircle(const Offset(12, 12), 7.8, activeTint);
        canvas
          ..drawArc(
            const Rect.fromLTWH(4.2, 4.2, 15.6, 15.6),
            math.pi * 0.2,
            math.pi * 1.62,
            false,
            stroke,
          )
          ..drawPath(
            Path()
              ..moveTo(4.0, 8.2)
              ..lineTo(4.5, 4.4)
              ..lineTo(8.2, 5.2),
            stroke,
          )
          ..drawPath(
            Path()
              ..moveTo(12, 8.0)
              ..lineTo(12, 12.2)
              ..lineTo(15.0, 14.0),
            stroke,
          );

      case AppIconRole.later:
        canvas
          ..drawCircle(const Offset(11.4, 12.4), 7.4, softFill)
          ..drawCircle(const Offset(11.4, 12.4), 7.4, stroke)
          ..drawPath(
            Path()
              ..moveTo(11.4, 8.6)
              ..lineTo(11.4, 12.4)
              ..lineTo(14.2, 13.6),
            stroke,
          )
          ..drawLine(const Offset(17.8, 4.8), const Offset(17.8, 9.2), stroke)
          ..drawLine(const Offset(15.6, 7.0), const Offset(20.0, 7.0), stroke);

      case AppIconRole.timer:
        if (selected) canvas.drawCircle(const Offset(12, 13.0), 7.2, activeTint);
        canvas
          ..drawLine(const Offset(9.5, 3.8), const Offset(14.5, 3.8), stroke)
          ..drawCircle(const Offset(12, 13.0), 7.2, stroke)
          ..drawLine(const Offset(12, 13.0), const Offset(15.2, 9.8), stroke);

      case AppIconRole.favorite:
        _drawPolyStar5(
          canvas,
          const Offset(12, 12),
          8.6,
          4.1,
          selected ? solidFill : softFill,
        );
        _drawPolyStar5(canvas, const Offset(12, 12), 8.6, 4.1, stroke);

      case AppIconRole.heart:
        final heart = Path()
          ..moveTo(12, 19.2)
          ..cubicTo(6.0, 15.2, 3.8, 11.4, 3.8, 8.4)
          ..arcToPoint(
            const Offset(12, 7.4),
            radius: const Radius.circular(4.3),
          )
          ..arcToPoint(
            const Offset(20.2, 8.4),
            radius: const Radius.circular(4.3),
          )
          ..cubicTo(20.2, 11.4, 18.0, 15.2, 12, 19.2)
          ..close();
        canvas
          ..drawPath(heart, selected ? solidFill : softFill)
          ..drawPath(heart, stroke);

      case AppIconRole.thumbUp:
        _drawSquircleBox(canvas, 4.0, 10.4, 3.6, 9.0, 1.4, stroke);
        final hand = Path()
          ..moveTo(8.5, 10.4)
          ..lineTo(11.6, 4.6)
          ..quadraticBezierTo(13.8, 4.6, 13.4, 9.2)
          ..lineTo(18.0, 9.2)
          ..quadraticBezierTo(19.8, 9.4, 19.4, 11.5)
          ..lineTo(18.4, 17.8)
          ..quadraticBezierTo(18.0, 19.4, 16.0, 19.4)
          ..lineTo(8.5, 19.4)
          ..close();
        canvas
          ..drawPath(hand, selected ? solidFill : softFill)
          ..drawPath(hand, stroke);

      case AppIconRole.thumbDown:
        _drawSquircleBox(canvas, 16.4, 4.6, 3.6, 9.0, 1.4, stroke);
        final hand = Path()
          ..moveTo(15.5, 13.6)
          ..lineTo(12.4, 19.4)
          ..quadraticBezierTo(10.2, 19.4, 10.6, 14.8)
          ..lineTo(6.0, 14.8)
          ..quadraticBezierTo(4.2, 14.6, 4.6, 12.5)
          ..lineTo(5.6, 6.2)
          ..quadraticBezierTo(6.0, 4.6, 8.0, 4.6)
          ..lineTo(15.5, 4.6)
          ..close();
        canvas
          ..drawPath(hand, selected ? solidFill : softFill)
          ..drawPath(hand, stroke);

      case AppIconRole.subscription:
        _drawSquircleBox(canvas, 4.0, 8.6, 16.0, 10.8, 3.8, softFill);
        _drawSquircleBox(canvas, 4.0, 8.6, 16.0, 10.8, 3.8, stroke);
        canvas
          ..drawLine(const Offset(6.5, 6.0), const Offset(17.5, 6.0), stroke)
          ..drawLine(const Offset(9.0, 3.8), const Offset(15.0, 3.8), stroke);

      case AppIconRole.download:
        if (selected) _drawSquircleBox(canvas, 4.2, 15.2, 15.6, 4.2, 1.6, activeTint);
        canvas
          ..drawLine(const Offset(12, 4.5), const Offset(12, 15.0), stroke)
          ..drawPath(
            Path()
              ..moveTo(8.2, 11.4)
              ..lineTo(12, 15.2)
              ..lineTo(15.8, 11.4),
            stroke,
          )
          ..drawPath(
            Path()
              ..moveTo(4.6, 15.8)
              ..lineTo(4.6, 18.8)
              ..quadraticBezierTo(4.6, 19.4, 5.4, 19.4)
              ..lineTo(18.6, 19.4)
              ..quadraticBezierTo(19.4, 19.4, 19.4, 18.8)
              ..lineTo(19.4, 15.8),
            stroke,
          );

      case AppIconRole.upload:
        if (selected) _drawSquircleBox(canvas, 4.2, 15.2, 15.6, 4.2, 1.6, activeTint);
        canvas
          ..drawLine(const Offset(12, 15.4), const Offset(12, 5.0), stroke)
          ..drawPath(
            Path()
              ..moveTo(8.2, 8.6)
              ..lineTo(12, 4.8)
              ..lineTo(15.8, 8.6),
            stroke,
          )
          ..drawPath(
            Path()
              ..moveTo(4.6, 15.8)
              ..lineTo(4.6, 18.8)
              ..quadraticBezierTo(4.6, 19.4, 5.4, 19.4)
              ..lineTo(18.6, 19.4)
              ..quadraticBezierTo(19.4, 19.4, 19.4, 18.8)
              ..lineTo(19.4, 15.8),
            stroke,
          );

      case AppIconRole.share:
        _drawSquircleBox(canvas, 4.5, 8.8, 15, 10.8, 3.8, softFill);
        _drawSquircleBox(canvas, 4.5, 8.8, 15, 10.8, 3.8, stroke);
        canvas
          ..drawLine(const Offset(12, 13.5), const Offset(12, 4.6), stroke)
          ..drawPath(
            Path()
              ..moveTo(8.8, 7.6)
              ..lineTo(12, 4.4)
              ..lineTo(15.2, 7.6),
            stroke,
          );

      case AppIconRole.folder:
        final folder = Path()
          ..moveTo(3.8, 7.2)
          ..quadraticBezierTo(3.8, 5.4, 5.6, 5.4)
          ..lineTo(9.8, 5.4)
          ..lineTo(11.6, 7.4)
          ..lineTo(18.4, 7.4)
          ..quadraticBezierTo(20.2, 7.4, 20.2, 9.2)
          ..lineTo(20.2, 17.2)
          ..quadraticBezierTo(20.2, 19.0, 18.4, 19.0)
          ..lineTo(5.6, 19.0)
          ..quadraticBezierTo(3.8, 19.0, 3.8, 17.2)
          ..close();
        canvas
          ..drawPath(folder, softFill)
          ..drawPath(folder, stroke);

      case AppIconRole.bookmark:
        final mark = Path()
          ..moveTo(6.6, 5.2)
          ..quadraticBezierTo(6.6, 4.2, 7.6, 4.2)
          ..lineTo(16.4, 4.2)
          ..quadraticBezierTo(17.4, 4.2, 17.4, 5.2)
          ..lineTo(17.4, 19.6)
          ..lineTo(12.0, 15.8)
          ..lineTo(6.6, 19.6)
          ..close();
        canvas
          ..drawPath(mark, selected ? solidFill : softFill)
          ..drawPath(mark, stroke);

      case AppIconRole.aiAgent:
        _drawStar4(canvas, const Offset(10.5, 11.5), 6.2, softFill);
        _drawStar4(canvas, const Offset(10.5, 11.5), 6.2, stroke);
        _drawStar4(canvas, const Offset(17.8, 6.2), 2.5, solidFill);
        _drawStar4(canvas, const Offset(17.4, 17.5), 2.0, solidFill);

      case AppIconRole.sparkle:
        canvas.drawLine(const Offset(5.2, 18.8), const Offset(15.2, 8.8), stroke);
        _drawStar4(canvas, const Offset(16.8, 6.8), 3.6, solidFill);
        _drawStar4(canvas, const Offset(7.5, 6.5), 1.8, solidFill);

      case AppIconRole.robot:
        _drawSquircleBox(canvas, 4.5, 7.2, 15, 11.8, 4.6, softFill);
        _drawSquircleBox(canvas, 4.5, 7.2, 15, 11.8, 4.6, stroke);
        canvas
          ..drawLine(const Offset(12, 4.2), const Offset(12, 7.2), stroke)
          ..drawCircle(const Offset(9.2, 12.5), 1.3, solidFill)
          ..drawCircle(const Offset(14.8, 12.5), 1.3, solidFill)
          ..drawLine(const Offset(9.5, 16.0), const Offset(14.5, 16.0), stroke);

      case AppIconRole.workshop:
        _drawSquircleBox(canvas, 4, 9.5, 16, 10.5, 4.2, stroke);
        _drawSquircleBox(canvas, 3.2, 4.5, 17.6, 5, 2.5, softFill);
        _drawSquircleBox(canvas, 3.2, 4.5, 17.6, 5, 2.5, stroke);

      case AppIconRole.mall:
        _drawSquircleBox(canvas, 4.8, 8.2, 14.4, 11.4, 4.0, softFill);
        _drawSquircleBox(canvas, 4.8, 8.2, 14.4, 11.4, 4.0, stroke);
        canvas.drawArc(
          const Rect.fromLTWH(8.6, 4.4, 6.8, 6.2),
          math.pi,
          math.pi,
          false,
          stroke,
        );

      case AppIconRole.cart:
        if (selected) _drawSquircleBox(canvas, 6.8, 8.2, 12.8, 6.6, 2.0, activeTint);
        canvas
          ..drawPath(
            Path()
              ..moveTo(3.6, 5.2)
              ..lineTo(6.2, 5.2)
              ..lineTo(8.4, 14.8)
              ..lineTo(18.0, 14.8)
              ..lineTo(19.8, 8.2)
              ..lineTo(7.0, 8.2),
            stroke,
          )
          ..drawCircle(const Offset(9.6, 18.2), 1.4, solidFill)
          ..drawCircle(const Offset(17.0, 18.2), 1.4, solidFill);

      case AppIconRole.creator:
        _drawSquircleBox(canvas, 4.0, 6.2, 16.0, 12.4, 4.0, softFill);
        _drawSquircleBox(canvas, 4.0, 6.2, 16.0, 12.4, 4.0, stroke);
        canvas
          ..drawLine(const Offset(4.2, 10.2), const Offset(19.8, 10.2), stroke)
          ..drawLine(const Offset(8.5, 6.2), const Offset(6.8, 10.2), stroke)
          ..drawLine(const Offset(14.5, 6.2), const Offset(12.8, 10.2), stroke);

      case AppIconRole.publish:
        _drawSquircleBox(canvas, 3.8, 6.2, 12.4, 11.6, 4.0, softFill);
        _drawSquircleBox(canvas, 3.8, 6.2, 12.4, 11.6, 4.0, stroke);
        canvas.drawPath(
          Path()
            ..moveTo(16.4, 9.8)
            ..lineTo(20.2, 7.2)
            ..lineTo(20.2, 16.8)
            ..lineTo(16.4, 14.2)
            ..close(),
          selected ? solidFill : stroke,
        );

      case AppIconRole.podcast:
        _drawSquircleBox(canvas, 9.2, 4.4, 5.6, 9.4, 2.8, softFill);
        _drawSquircleBox(canvas, 9.2, 4.4, 5.6, 9.4, 2.8, stroke);
        canvas
          ..drawArc(
            const Rect.fromLTWH(6.5, 6.8, 11.0, 9.4),
            0,
            math.pi,
            false,
            stroke,
          )
          ..drawLine(const Offset(12, 16.4), const Offset(12, 19.6), stroke)
          ..drawLine(const Offset(8.6, 19.6), const Offset(15.4, 19.6), stroke);

      case AppIconRole.dressUp:
        final path = Path()
          ..moveTo(8.5, 4.5)
          ..quadraticBezierTo(12, 7.5, 15.5, 4.5)
          ..lineTo(20, 7.5)
          ..lineTo(18.2, 11.2)
          ..lineTo(16.2, 10.4)
          ..lineTo(16.2, 19.2)
          ..lineTo(7.8, 19.2)
          ..lineTo(7.8, 10.4)
          ..lineTo(5.8, 11.2)
          ..lineTo(4, 7.5)
          ..close();
        if (selected) canvas.drawPath(path, activeTint);
        canvas.drawPath(path, stroke);

      case AppIconRole.analytics:
        _drawSquircleBox(canvas, 4.8, 13.0, 3.2, 6.5, 1.4, stroke);
        _drawSquircleBox(canvas, 10.4, 8.5, 3.2, 11.0, 1.4, stroke);
        _drawSquircleBox(canvas, 16.0, 4.8, 3.2, 14.7, 1.4, softFill);
        _drawSquircleBox(canvas, 16.0, 4.8, 3.2, 14.7, 1.4, stroke);

      case AppIconRole.pip:
        _drawSquircleBox(canvas, 3.6, 4.8, 16.8, 14.4, 4.2, softFill);
        _drawSquircleBox(canvas, 3.6, 4.8, 16.8, 14.4, 4.2, stroke);
        _drawSquircleBox(canvas, 11.2, 11.4, 7.0, 5.4, 2.0, solidFill);

      case AppIconRole.fullscreenExit:
        for (final p in const [
          [4.5, 9.2, 9.2, 9.2, 9.2, 4.5],
          [19.5, 9.2, 14.8, 9.2, 14.8, 4.5],
          [4.5, 14.8, 9.2, 14.8, 9.2, 19.5],
          [19.5, 14.8, 14.8, 14.8, 14.8, 19.5],
        ]) {
          canvas.drawPath(
            Path()
              ..moveTo(p[0], p[1])
              ..lineTo(p[2], p[3])
              ..lineTo(p[4], p[5]),
            stroke,
          );
        }

      case AppIconRole.edit:
        final pen = Path()
          ..moveTo(5.0, 19.0)
          ..lineTo(5.8, 14.8)
          ..lineTo(16.2, 4.5)
          ..lineTo(19.5, 7.8)
          ..lineTo(9.2, 18.2)
          ..close();
        if (selected) canvas.drawPath(pen, activeTint);
        canvas.drawPath(pen, stroke);

      case AppIconRole.delete:
        final bin = Path()
          ..moveTo(6.8, 7.0)
          ..lineTo(7.6, 18.2)
          ..quadraticBezierTo(7.8, 19.4, 9.2, 19.4)
          ..lineTo(14.8, 19.4)
          ..quadraticBezierTo(16.2, 19.4, 16.4, 18.2)
          ..lineTo(17.2, 7.0);
        if (selected) canvas.drawPath(bin, activeTint);
        canvas
          ..drawLine(const Offset(5.0, 7.0), const Offset(19.0, 7.0), stroke)
          ..drawLine(const Offset(9.5, 4.6), const Offset(14.5, 4.6), stroke)
          ..drawPath(bin, stroke);

      case AppIconRole.copy:
        _drawSquircleBox(canvas, 4.4, 7.6, 11.2, 12.2, 3.2, softFill);
        _drawSquircleBox(canvas, 4.4, 7.6, 11.2, 12.2, 3.2, stroke);
        canvas.drawPath(
          Path()
            ..moveTo(8.5, 7.4)
            ..lineTo(8.5, 5.2)
            ..quadraticBezierTo(8.5, 4.4, 9.5, 4.4)
            ..lineTo(18.2, 4.4)
            ..quadraticBezierTo(19.2, 4.4, 19.2, 5.4)
            ..lineTo(19.2, 15.8)
            ..quadraticBezierTo(19.2, 16.6, 18.2, 16.6)
            ..lineTo(15.8, 16.6),
          stroke,
        );

      case AppIconRole.wallet:
        _drawSquircleBox(canvas, 3.8, 5.8, 16.4, 12.4, 4.0, softFill);
        _drawSquircleBox(canvas, 3.8, 5.8, 16.4, 12.4, 4.0, stroke);
        _drawRoundedBox(canvas, 13.0, 10.2, 7.2, 3.8, 1.8, softFill);
        canvas.drawCircle(const Offset(15.2, 12.1), 1.15, solidFill);

      case AppIconRole.coin:
        _drawBiliCoinGlyph(
          canvas,
          color: color,
          selected: selected,
          style: UiDesignStyle.miuix,
        );

      case AppIconRole.dragHandle:
        for (final dx in const [9.0, 15.0]) {
          for (final dy in const [6.5, 12.0, 17.5]) {
            canvas.drawCircle(Offset(dx, dy), 1.35, solidFill);
          }
        }

      case AppIconRole.checkboxUnchecked:
        _drawSquircleBox(canvas, 4.5, 4.5, 15, 15, 4.4, stroke);

      case AppIconRole.zoomIn:
        if (selected) canvas.drawCircle(const Offset(10.6, 10.6), 6.2, activeTint);
        canvas
          ..drawCircle(const Offset(10.6, 10.6), 6.2, stroke)
          ..drawLine(const Offset(15.4, 15.4), const Offset(19.8, 19.8), stroke)
          ..drawLine(const Offset(10.6, 8.0), const Offset(10.6, 13.2), stroke)
          ..drawLine(const Offset(8.0, 10.6), const Offset(13.2, 10.6), stroke);

      case AppIconRole.vpn:
        final shield = Path()
          ..moveTo(12.0, 3.6)
          ..lineTo(19.0, 6.4)
          ..lineTo(19.0, 11.4)
          ..quadraticBezierTo(19.0, 16.8, 12.0, 20.4)
          ..quadraticBezierTo(5.0, 16.8, 5.0, 11.4)
          ..lineTo(5.0, 6.4)
          ..close();
        canvas
          ..drawPath(shield, selected ? activeTint : softFill)
          ..drawPath(shield, stroke)
          ..drawCircle(const Offset(12.0, 11.4), 2.8, stroke)
          ..drawLine(const Offset(9.2, 11.4), const Offset(14.8, 11.4), stroke);

      case AppIconRole.power:
        canvas
          ..drawArc(
            const Rect.fromLTWH(4.6, 5.0, 14.8, 14.8),
            -math.pi * 0.25,
            math.pi * 1.5,
            false,
            stroke,
          )
          ..drawLine(const Offset(12.0, 3.8), const Offset(12.0, 11.2), stroke);

      case AppIconRole.attachFile:
        canvas.drawPath(
          Path()
            ..moveTo(16.2, 8.2)
            ..lineTo(9.4, 15.0)
            ..arcToPoint(
              const Offset(12.2, 17.8),
              radius: const Radius.circular(2.0),
              clockwise: false,
            )
            ..lineTo(19.0, 11.0)
            ..arcToPoint(
              const Offset(13.4, 5.4),
              radius: const Radius.circular(4.0),
              clockwise: false,
            )
            ..lineTo(6.2, 12.6)
            ..arcToPoint(
              const Offset(11.6, 18.2),
              radius: const Radius.circular(5.2),
              clockwise: false,
            ),
          stroke,
        );

      case AppIconRole.back:
        canvas.drawPath(
          Path()
            ..moveTo(14.8, 5.8)
            ..lineTo(8.4, 12.0)
            ..lineTo(14.8, 18.2),
          stroke,
        );

      case AppIconRole.forward:
        canvas
          ..drawLine(const Offset(5.2, 12.0), const Offset(18.6, 12.0), stroke)
          ..drawPath(
            Path()
              ..moveTo(13.2, 6.4)
              ..lineTo(18.8, 12.0)
              ..lineTo(13.2, 17.6),
            stroke,
          );

      case AppIconRole.chevronRight:
        canvas.drawPath(
          Path()
            ..moveTo(9.4, 6.4)
            ..lineTo(15.2, 12.0)
            ..lineTo(9.4, 17.6),
          stroke,
        );

      case AppIconRole.chevronLeft:
        canvas.drawPath(
          Path()
            ..moveTo(14.6, 6.4)
            ..lineTo(8.8, 12.0)
            ..lineTo(14.6, 17.6),
          stroke,
        );

      case AppIconRole.chevronUp:
        canvas.drawPath(
          Path()
            ..moveTo(6.4, 14.6)
            ..lineTo(12.0, 8.8)
            ..lineTo(17.6, 14.6),
          stroke,
        );

      case AppIconRole.chevronDown:
        canvas.drawPath(
          Path()
            ..moveTo(6.4, 9.4)
            ..lineTo(12.0, 15.2)
            ..lineTo(17.6, 9.4),
          stroke,
        );

      case AppIconRole.arrowUp:
        canvas
          ..drawLine(const Offset(12.0, 18.8), const Offset(12.0, 5.4), stroke)
          ..drawPath(
            Path()
              ..moveTo(6.8, 10.6)
              ..lineTo(12.0, 5.2)
              ..lineTo(17.2, 10.6),
            stroke,
          );

      case AppIconRole.arrowDown:
        canvas
          ..drawLine(const Offset(12.0, 5.2), const Offset(12.0, 18.6), stroke)
          ..drawPath(
            Path()
              ..moveTo(6.8, 13.4)
              ..lineTo(12.0, 18.8)
              ..lineTo(17.2, 13.4),
            stroke,
          );

      case AppIconRole.unfoldMore:
        canvas
          ..drawPath(
            Path()
              ..moveTo(8.2, 9.0)
              ..lineTo(12.0, 5.4)
              ..lineTo(15.8, 9.0),
            stroke,
          )
          ..drawPath(
            Path()
              ..moveTo(8.2, 15.0)
              ..lineTo(12.0, 18.6)
              ..lineTo(15.8, 15.0),
            stroke,
          );

      case AppIconRole.close:
        canvas
          ..drawLine(const Offset(6.2, 6.2), const Offset(17.8, 17.8), stroke)
          ..drawLine(const Offset(17.8, 6.2), const Offset(6.2, 17.8), stroke);

      case AppIconRole.check:
        canvas.drawPath(
          Path()
            ..moveTo(5.6, 12.4)
            ..lineTo(10.2, 17.0)
            ..lineTo(18.6, 7.4),
          stroke,
        );

      case AppIconRole.add:
        _drawSquircleBox(canvas, 3.8, 3.8, 16.4, 16.4, 5.6, selected ? activeTint : softFill);
        _drawSquircleBox(canvas, 3.8, 3.8, 16.4, 16.4, 5.6, stroke);
        canvas
          ..drawLine(const Offset(12.0, 7.8), const Offset(12.0, 16.2), stroke)
          ..drawLine(const Offset(7.8, 12.0), const Offset(16.2, 12.0), stroke);

      case AppIconRole.minus:
        _drawSquircleBox(canvas, 3.8, 3.8, 16.4, 16.4, 5.6, selected ? activeTint : softFill);
        _drawSquircleBox(canvas, 3.8, 3.8, 16.4, 16.4, 5.6, stroke);
        canvas.drawLine(const Offset(7.8, 12.0), const Offset(16.2, 12.0), stroke);

      case AppIconRole.more:
        canvas
          ..drawCircle(const Offset(12.0, 6.2), 1.5, solidFill)
          ..drawCircle(const Offset(12.0, 12.0), 1.5, solidFill)
          ..drawCircle(const Offset(12.0, 17.8), 1.5, solidFill);

      case AppIconRole.moreHoriz:
        canvas
          ..drawCircle(const Offset(6.2, 12.0), 1.5, solidFill)
          ..drawCircle(const Offset(12.0, 12.0), 1.5, solidFill)
          ..drawCircle(const Offset(17.8, 12.0), 1.5, solidFill);

      case AppIconRole.sync:
        if (selected) canvas.drawCircle(const Offset(12, 12), 7.4, activeTint);
        canvas
          ..drawArc(const Rect.fromLTWH(4.6, 4.6, 14.8, 14.8), -math.pi * 0.85, math.pi * 0.72, false, stroke)
          ..drawArc(const Rect.fromLTWH(4.6, 4.6, 14.8, 14.8), math.pi * 0.15, math.pi * 0.72, false, stroke)
          ..drawPath(Path()..moveTo(15.8, 5.0)..lineTo(18.6, 7.5)..lineTo(15.0, 8.2), stroke)
          ..drawPath(Path()..moveTo(8.2, 19.0)..lineTo(5.4, 16.5)..lineTo(9.0, 15.8), stroke);

      case AppIconRole.restore:
        if (selected) canvas.drawCircle(const Offset(12, 12), 7.4, activeTint);
        canvas
          ..drawArc(const Rect.fromLTWH(4.6, 4.6, 14.8, 14.8), math.pi * 0.25, math.pi * 1.55, false, stroke)
          ..drawPath(Path()..moveTo(8.6, 4.8)..lineTo(4.8, 5.8)..lineTo(6.0, 9.4), stroke);

      case AppIconRole.forum:
        _drawSquircleBox(canvas, 3.6, 4.4, 12.0, 9.4, 3.6, selected ? activeTint : stroke);
        if (selected) _drawSquircleBox(canvas, 3.6, 4.4, 12.0, 9.4, 3.6, stroke);
        _drawSquircleBox(canvas, 8.4, 10.2, 12.0, 9.4, 3.6, softFill);
        _drawSquircleBox(canvas, 8.4, 10.2, 12.0, 9.4, 3.6, stroke);

      case AppIconRole.reply:
        canvas.drawPath(
          Path()
            ..moveTo(9.8, 7.0)
            ..lineTo(4.6, 11.2)
            ..lineTo(9.8, 15.4)
            ..moveTo(5.0, 11.2)
            ..lineTo(13.8, 11.2)
            ..quadraticBezierTo(19.2, 11.2, 19.2, 17.5),
          stroke,
        );

      case AppIconRole.send:
        final plane = Path()
          ..moveTo(4.2, 11.2)
          ..lineTo(19.4, 4.6)
          ..lineTo(13.2, 19.6)
          ..lineTo(10.6, 13.4)
          ..close();
        canvas
          ..drawPath(plane, selected ? solidFill : softFill)
          ..drawPath(plane, stroke);

      case AppIconRole.menu:
        for (final y in const [7.0, 12.0, 17.0]) {
          canvas.drawLine(Offset(4.8, y), Offset(19.2, y), stroke);
        }

      case AppIconRole.grid:
        for (final r in const [(4.2, 4.2), (13.0, 4.2), (4.2, 13.0), (13.0, 13.0)]) {
          _drawSquircleBox(canvas, r.$1, r.$2, 6.8, 6.8, 2.4, selected ? activeTint : softFill);
          _drawSquircleBox(canvas, r.$1, r.$2, 6.8, 6.8, 2.4, stroke);
        }

      case AppIconRole.brush:
        final tip = Path()
          ..moveTo(5.2, 18.8)
          ..quadraticBezierTo(4.4, 15.0, 7.6, 13.4)
          ..lineTo(10.6, 16.4)
          ..quadraticBezierTo(9.0, 19.6, 5.2, 18.8)
          ..close();
        canvas
          ..drawPath(tip, selected ? solidFill : softFill)
          ..drawPath(tip, stroke)
          ..drawLine(const Offset(9.2, 14.8), const Offset(18.2, 5.8), stroke)
          ..drawLine(const Offset(11.6, 15.8), const Offset(19.2, 8.2), stroke);

      case AppIconRole.brightness:
        canvas
          ..drawCircle(const Offset(12, 12), 7.8, softFill)
          ..drawCircle(const Offset(12, 12), 7.8, stroke)
          ..drawCircle(const Offset(12, 12), 3.6, selected ? solidFill : stroke);

      case AppIconRole.switchAccount:
        _drawSquircleBox(canvas, 4.2, 4.6, 12.4, 12.4, 4.0, softFill);
        _drawSquircleBox(canvas, 4.2, 4.6, 12.4, 12.4, 4.0, stroke);
        canvas
          ..drawCircle(const Offset(10.4, 9.2), 2.3, stroke)
          ..drawArc(const Rect.fromLTWH(6.8, 12.4, 7.2, 4.4), math.pi, math.pi, false, stroke)
          ..drawPath(
            Path()
              ..moveTo(18.6, 8.0)
              ..lineTo(18.6, 17.6)
              ..quadraticBezierTo(18.6, 19.6, 16.6, 19.6)
              ..lineTo(8.0, 19.6),
            stroke,
          );

      case AppIconRole.together:
        canvas
          ..drawCircle(const Offset(9.2, 8.6), 3.0, selected ? activeTint : stroke)
          ..drawCircle(const Offset(9.2, 8.6), 3.0, stroke)
          ..drawPath(Path()..moveTo(4.0, 19.2)..quadraticBezierTo(4.0, 14.0, 9.2, 14.0)..quadraticBezierTo(14.4, 14.0, 14.4, 19.2), stroke)
          ..drawCircle(const Offset(16.0, 9.4), 2.3, stroke)
          ..drawPath(Path()..moveTo(15.2, 14.4)..quadraticBezierTo(19.8, 14.6, 19.8, 19.2), stroke);

      case AppIconRole.privacy:
      case AppIconRole.verified:
        final shield = Path()
          ..moveTo(12.0, 3.8)
          ..lineTo(18.8, 6.4)
          ..lineTo(18.8, 11.4)
          ..quadraticBezierTo(18.8, 16.6, 12.0, 20.2)
          ..quadraticBezierTo(5.2, 16.6, 5.2, 11.4)
          ..lineTo(5.2, 6.4)
          ..close();
        canvas
          ..drawPath(shield, selected ? activeTint : softFill)
          ..drawPath(shield, stroke);
        if (role == AppIconRole.verified) {
          canvas.drawPath(Path()..moveTo(8.8, 12.2)..lineTo(11.2, 14.6)..lineTo(15.6, 9.6), stroke);
        } else {
          canvas
            ..drawCircle(const Offset(12.0, 9.6), 1.2, solidFill)
            ..drawLine(const Offset(12.0, 12.0), const Offset(12.0, 15.6), stroke);
        }

      case AppIconRole.login:
        _drawSquircleBox(canvas, 10.0, 4.4, 9.6, 15.2, 3.4, softFill);
        _drawSquircleBox(canvas, 10.0, 4.4, 9.6, 15.2, 3.4, stroke);
        canvas
          ..drawLine(const Offset(4.2, 12.0), const Offset(14.4, 12.0), stroke)
          ..drawPath(Path()..moveTo(11.0, 8.6)..lineTo(14.4, 12.0)..lineTo(11.0, 15.4), stroke);

      case AppIconRole.logout:
        _drawSquircleBox(canvas, 4.4, 4.4, 9.6, 15.2, 3.4, softFill);
        _drawSquircleBox(canvas, 4.4, 4.4, 9.6, 15.2, 3.4, stroke);
        canvas
          ..drawLine(const Offset(10.0, 12.0), const Offset(19.6, 12.0), stroke)
          ..drawPath(Path()..moveTo(16.2, 8.6)..lineTo(19.6, 12.0)..lineTo(16.2, 15.4), stroke);

      case AppIconRole.cookie:
        canvas
          ..drawCircle(const Offset(12, 12), 8.0, selected ? activeTint : softFill)
          ..drawCircle(const Offset(12, 12), 8.0, stroke)
          ..drawCircle(const Offset(9.2, 9.4), 1.2, solidFill)
          ..drawCircle(const Offset(14.4, 10.0), 1.2, solidFill)
          ..drawCircle(const Offset(10.6, 14.6), 1.3, solidFill);

      case AppIconRole.password:
        _drawSquircleBox(canvas, 3.6, 7.6, 16.8, 8.8, 3.8, selected ? activeTint : softFill);
        _drawSquircleBox(canvas, 3.6, 7.6, 16.8, 8.8, 3.8, stroke);
        for (final x in const [7.8, 12.0, 16.2]) {
          canvas.drawCircle(Offset(x, 12.0), 1.3, solidFill);
        }

      case AppIconRole.recommend:
        canvas
          ..drawCircle(const Offset(12, 12), 8.2, selected ? activeTint : softFill)
          ..drawCircle(const Offset(12, 12), 8.2, stroke);
        final needle = Path()
          ..moveTo(15.6, 8.4)
          ..lineTo(13.4, 13.4)
          ..lineTo(8.4, 15.6)
          ..lineTo(10.6, 10.6)
          ..close();
        canvas
          ..drawPath(needle, selected ? solidFill : softFill)
          ..drawPath(needle, stroke);

      case AppIconRole.hot:
        final flame = Path()
          ..moveTo(12.2, 3.8)
          ..quadraticBezierTo(18.6, 8.8, 18.0, 14.2)
          ..quadraticBezierTo(17.4, 19.6, 12.0, 19.8)
          ..quadraticBezierTo(6.6, 19.6, 6.0, 14.2)
          ..quadraticBezierTo(5.6, 10.4, 8.8, 8.2)
          ..quadraticBezierTo(9.0, 11.4, 11.4, 11.2)
          ..quadraticBezierTo(11.0, 7.6, 12.2, 3.8)
          ..close();
        canvas
          ..drawPath(flame, selected ? solidFill : softFill)
          ..drawPath(flame, stroke);

      case AppIconRole.live:
        _drawSquircleBox(canvas, 3.8, 6.0, 16.4, 12.2, 4.0, selected ? activeTint : softFill);
        _drawSquircleBox(canvas, 3.8, 6.0, 16.4, 12.2, 4.0, stroke);
        canvas
          ..drawCircle(const Offset(12, 12.1), 2.2, solidFill)
          ..drawArc(const Rect.fromLTWH(8.0, 8.4, 8.0, 7.4), -math.pi * 0.25, math.pi * 0.5, false, stroke)
          ..drawArc(const Rect.fromLTWH(8.0, 8.4, 8.0, 7.4), math.pi * 0.75, math.pi * 0.5, false, stroke);

      case AppIconRole.video:
        _drawSquircleBox(canvas, 3.6, 5.2, 16.8, 13.6, 4.4, selected ? activeTint : softFill);
        _drawSquircleBox(canvas, 3.6, 5.2, 16.8, 13.6, 4.4, stroke);
        final tri = Path()..moveTo(10.0, 9.0)..lineTo(15.6, 12.0)..lineTo(10.0, 15.0)..close();
        canvas.drawPath(tri, selected ? solidFill : stroke);

      case AppIconRole.skipNext:
        final tri = Path()..moveTo(6.2, 6.8)..lineTo(14.6, 12.0)..lineTo(6.2, 17.2)..close();
        canvas
          ..drawPath(tri, selected ? solidFill : softFill)
          ..drawPath(tri, stroke)
          ..drawLine(const Offset(17.4, 6.8), const Offset(17.4, 17.2), stroke);

      case AppIconRole.skipPrev:
        final tri = Path()..moveTo(17.8, 6.8)..lineTo(9.4, 12.0)..lineTo(17.8, 17.2)..close();
        canvas
          ..drawPath(tri, selected ? solidFill : softFill)
          ..drawPath(tri, stroke)
          ..drawLine(const Offset(6.6, 6.8), const Offset(6.6, 17.2), stroke);

      case AppIconRole.repeat:
        if (selected) _drawSquircleBox(canvas, 3.6, 5.4, 16.8, 13.2, 4.2, activeTint);
        canvas
          ..drawPath(Path()..moveTo(17.0, 5.4)..lineTo(19.6, 8.0)..lineTo(17.0, 10.6), stroke)
          ..drawPath(Path()..moveTo(5.0, 11.4)..lineTo(5.0, 9.4)..quadraticBezierTo(5.0, 8.0, 6.8, 8.0)..lineTo(19.2, 8.0), stroke)
          ..drawPath(Path()..moveTo(7.0, 13.4)..lineTo(4.4, 16.0)..lineTo(7.0, 18.6), stroke)
          ..drawPath(Path()..moveTo(19.0, 12.6)..lineTo(19.0, 14.6)..quadraticBezierTo(19.0, 16.0, 17.2, 16.0)..lineTo(4.8, 16.0), stroke);

      case AppIconRole.hdQuality:
        _drawSquircleBox(canvas, 3.6, 5.4, 16.8, 13.2, 4.0, selected ? activeTint : softFill);
        _drawSquircleBox(canvas, 3.6, 5.4, 16.8, 13.2, 4.0, stroke);
        canvas
          ..drawLine(const Offset(7.2, 9.2), const Offset(7.2, 14.8), stroke)
          ..drawLine(const Offset(10.6, 9.2), const Offset(10.6, 14.8), stroke)
          ..drawLine(const Offset(7.2, 12.0), const Offset(10.6, 12.0), stroke)
          ..drawPath(Path()..moveTo(13.6, 9.2)..lineTo(13.6, 14.8)..lineTo(15.6, 14.8)..arcToPoint(const Offset(15.6, 9.2), radius: const Radius.circular(2.8), clockwise: false)..close(), stroke);

      case AppIconRole.experiment:
        final flask = Path()
          ..moveTo(9.8, 4.4)
          ..lineTo(14.2, 4.4)
          ..moveTo(10.4, 4.6)
          ..lineTo(10.4, 9.4)
          ..lineTo(6.0, 17.6)
          ..quadraticBezierTo(5.4, 19.2, 7.2, 19.2)
          ..lineTo(16.8, 19.2)
          ..quadraticBezierTo(18.6, 19.2, 18.0, 17.6)
          ..lineTo(13.6, 9.4)
          ..lineTo(13.6, 4.6);
        canvas
          ..drawPath(flask, softFill)
          ..drawPath(flask, stroke)
          ..drawLine(const Offset(8.2, 14.8), const Offset(15.8, 14.8), stroke);

      case AppIconRole.extension:
        final cube = Path()
          ..moveTo(12.0, 4.2)
          ..lineTo(18.8, 8.0)
          ..lineTo(18.8, 15.8)
          ..lineTo(12.0, 19.6)
          ..lineTo(5.2, 15.8)
          ..lineTo(5.2, 8.0)
          ..close();
        canvas
          ..drawPath(cube, selected ? activeTint : softFill)
          ..drawPath(cube, stroke)
          ..drawLine(const Offset(5.4, 8.2), const Offset(12.0, 12.0), stroke)
          ..drawLine(const Offset(18.6, 8.2), const Offset(12.0, 12.0), stroke)
          ..drawLine(const Offset(12.0, 12.0), const Offset(12.0, 19.4), stroke);

      case AppIconRole.webdav:
      case AppIconRole.storage:
        _drawSquircleBox(canvas, 4.2, 4.6, 15.6, 6.2, 2.6, softFill);
        _drawSquircleBox(canvas, 4.2, 4.6, 15.6, 6.2, 2.6, stroke);
        _drawSquircleBox(canvas, 4.2, 13.2, 15.6, 6.2, 2.6, selected ? activeTint : softFill);
        _drawSquircleBox(canvas, 4.2, 13.2, 15.6, 6.2, 2.6, stroke);
        canvas
          ..drawCircle(const Offset(7.4, 7.7), 1.1, solidFill)
          ..drawCircle(const Offset(7.4, 16.3), 1.1, solidFill);

      case AppIconRole.cloud:
        final cld = Path()
          ..moveTo(7.4, 17.6)
          ..arcToPoint(const Offset(6.8, 10.6), radius: const Radius.circular(3.5))
          ..arcToPoint(const Offset(14.8, 8.8), radius: const Radius.circular(4.4))
          ..arcToPoint(const Offset(16.6, 17.6), radius: const Radius.circular(3.6))
          ..close();
        canvas
          ..drawPath(cld, selected ? activeTint : softFill)
          ..drawPath(cld, stroke);

      case AppIconRole.systemUpdate:
        _drawSquircleBox(canvas, 4.4, 4.0, 15.2, 16.0, 4.2, softFill);
        _drawSquircleBox(canvas, 4.4, 4.0, 15.2, 16.0, 4.2, stroke);
        canvas
          ..drawLine(const Offset(12, 8.0), const Offset(12, 15.4), stroke)
          ..drawPath(Path()..moveTo(9.0, 12.6)..lineTo(12, 15.6)..lineTo(15.0, 12.6), stroke);

      case AppIconRole.block:
        canvas
          ..drawCircle(const Offset(12, 12), 8.2, softFill)
          ..drawCircle(const Offset(12, 12), 8.2, stroke)
          ..drawLine(const Offset(6.4, 6.4), const Offset(17.6, 17.6), stroke);

      case AppIconRole.speaker:
      case AppIconRole.volumeLow:
      case AppIconRole.volumeOff:
        final spk = Path()
          ..moveTo(4.6, 9.6)
          ..lineTo(8.0, 9.6)
          ..lineTo(12.6, 5.8)
          ..lineTo(12.6, 18.2)
          ..lineTo(8.0, 14.4)
          ..lineTo(4.6, 14.4)
          ..close();
        canvas
          ..drawPath(spk, selected ? solidFill : softFill)
          ..drawPath(spk, stroke);
        if (role == AppIconRole.volumeOff) {
          canvas
            ..drawLine(const Offset(15.4, 9.4), const Offset(19.8, 14.6), stroke)
            ..drawLine(const Offset(19.8, 9.4), const Offset(15.4, 14.6), stroke);
        } else {
          canvas.drawArc(const Rect.fromLTWH(13.6, 9.0, 3.8, 6.0), -math.pi * 0.38, math.pi * 0.76, false, stroke);
          if (role == AppIconRole.speaker) {
            canvas.drawArc(const Rect.fromLTWH(14.8, 6.6, 5.4, 10.8), -math.pi * 0.38, math.pi * 0.76, false, stroke);
          }
        }

      case AppIconRole.speakerGroup:
        _drawSquircleBox(canvas, 5.8, 4.2, 12.4, 15.6, 3.8, softFill);
        _drawSquircleBox(canvas, 5.8, 4.2, 12.4, 15.6, 3.8, stroke);
        canvas
          ..drawCircle(const Offset(12, 8.4), 1.4, solidFill)
          ..drawCircle(const Offset(12, 14.4), 3.0, selected ? solidFill : stroke);

      case AppIconRole.headphones:
        canvas.drawArc(
          const Rect.fromLTWH(4.8, 4.6, 14.4, 14.0),
          math.pi,
          math.pi,
          false,
          stroke,
        );
        _drawSquircleBox(canvas, 4.4, 12.2, 3.6, 6.4, 1.8, selected ? solidFill : stroke);
        _drawSquircleBox(canvas, 16.0, 12.2, 3.6, 6.4, 1.8, selected ? solidFill : stroke);

      case AppIconRole.music:
        canvas
          ..drawPath(Path()..moveTo(9.4, 16.6)..lineTo(9.4, 6.6)..lineTo(17.8, 5.0)..lineTo(17.8, 15.0), stroke)
          ..drawCircle(const Offset(7.4, 17.0), 2.4, selected ? solidFill : stroke)
          ..drawCircle(const Offset(15.8, 15.4), 2.4, selected ? solidFill : stroke);

      case AppIconRole.soundbar:
        canvas
          ..drawLine(const Offset(5.4, 10.0), const Offset(5.4, 14.0), stroke)
          ..drawLine(const Offset(9.8, 6.2), const Offset(9.8, 17.8), stroke)
          ..drawLine(const Offset(14.2, 8.2), const Offset(14.2, 15.8), stroke)
          ..drawLine(const Offset(18.6, 5.2), const Offset(18.6, 18.8), stroke);

      case AppIconRole.screen:
        _drawSquircleBox(canvas, 3.6, 5.0, 16.8, 11.4, 3.6, softFill);
        _drawSquircleBox(canvas, 3.6, 5.0, 16.8, 11.4, 3.6, stroke);
        canvas.drawLine(const Offset(8.5, 19.2), const Offset(15.5, 19.2), stroke);

      case AppIconRole.expandFull:
        canvas
          ..drawPath(Path()..moveTo(14.4, 4.6)..lineTo(19.4, 4.6)..lineTo(19.4, 9.6), stroke)
          ..drawLine(const Offset(13.6, 10.4), const Offset(19.2, 4.8), stroke)
          ..drawPath(Path()..moveTo(9.6, 19.4)..lineTo(4.6, 19.4)..lineTo(4.6, 14.4), stroke)
          ..drawLine(const Offset(10.4, 13.6), const Offset(4.8, 19.2), stroke);

      case AppIconRole.compress:
        canvas
          ..drawPath(Path()..moveTo(14.0, 5.2)..lineTo(14.0, 10.0)..lineTo(18.8, 10.0), stroke)
          ..drawLine(const Offset(19.4, 4.6), const Offset(14.2, 9.8), stroke)
          ..drawPath(Path()..moveTo(10.0, 18.8)..lineTo(10.0, 14.0)..lineTo(5.2, 14.0), stroke)
          ..drawLine(const Offset(4.6, 19.4), const Offset(9.8, 14.2), stroke);

      case AppIconRole.rotateScreen:
        _drawSquircleBox(canvas, 6.2, 7.2, 11.6, 9.6, 2.8, softFill);
        _drawSquircleBox(canvas, 6.2, 7.2, 11.6, 9.6, 2.8, stroke);
        canvas
          ..drawArc(const Rect.fromLTWH(3.8, 3.8, 16.4, 16.4), -math.pi * 0.75, math.pi * 0.45, false, stroke)
          ..drawArc(const Rect.fromLTWH(3.8, 3.8, 16.4, 16.4), math.pi * 0.25, math.pi * 0.45, false, stroke);

      case AppIconRole.sleep:
        final crescent = Path()
          ..moveTo(14.4, 4.8)
          ..arcToPoint(const Offset(19.0, 15.6), radius: const Radius.circular(6.8), clockwise: false)
          ..arcToPoint(const Offset(14.4, 4.8), radius: const Radius.circular(8.0), largeArc: true)
          ..close();
        canvas
          ..drawPath(crescent, selected ? activeTint : softFill)
          ..drawPath(crescent, stroke);

      case AppIconRole.openExternal:
        _drawSquircleBox(canvas, 4.2, 6.8, 13.0, 13.0, 3.8, softFill);
        _drawSquircleBox(canvas, 4.2, 6.8, 13.0, 13.0, 3.8, stroke);
        canvas
          ..drawPath(Path()..moveTo(13.6, 4.6)..lineTo(19.4, 4.6)..lineTo(19.4, 10.4), stroke)
          ..drawLine(const Offset(11.6, 12.4), const Offset(19.2, 4.8), stroke);

      case AppIconRole.archive:
        _drawSquircleBox(canvas, 3.8, 4.8, 16.4, 4.6, 1.8, softFill);
        _drawSquircleBox(canvas, 3.8, 4.8, 16.4, 4.6, 1.8, stroke);
        _drawSquircleBox(canvas, 5.2, 9.4, 13.6, 10.0, 3.0, selected ? activeTint : stroke);
        if (selected) _drawSquircleBox(canvas, 5.2, 9.4, 13.6, 10.0, 3.0, stroke);
        canvas.drawLine(const Offset(9.6, 13.2), const Offset(14.4, 13.2), stroke);

      case AppIconRole.pin:
        final head = Path()
          ..moveTo(9.0, 4.6)
          ..lineTo(15.0, 4.6)
          ..lineTo(14.2, 10.8)
          ..lineTo(17.4, 14.0)
          ..lineTo(6.6, 14.0)
          ..lineTo(9.8, 10.8)
          ..close();
        canvas
          ..drawPath(head, selected ? solidFill : softFill)
          ..drawPath(head, stroke)
          ..drawLine(const Offset(12.0, 14.0), const Offset(12.0, 19.6), stroke);

      case AppIconRole.tag:
        canvas
          ..drawLine(const Offset(8.8, 4.6), const Offset(7.2, 19.4), stroke)
          ..drawLine(const Offset(15.8, 4.6), const Offset(14.2, 19.4), stroke)
          ..drawLine(const Offset(4.8, 9.4), const Offset(19.2, 9.4), stroke)
          ..drawLine(const Offset(4.4, 14.6), const Offset(18.8, 14.6), stroke);

      case AppIconRole.gift:
        _drawSquircleBox(canvas, 4.4, 8.4, 15.2, 11.2, 3.4, selected ? activeTint : softFill);
        _drawSquircleBox(canvas, 4.4, 8.4, 15.2, 11.2, 3.4, stroke);
        canvas
          ..drawLine(const Offset(12.0, 8.4), const Offset(12.0, 19.6), stroke)
          ..drawLine(const Offset(4.6, 12.2), const Offset(19.4, 12.2), stroke)
          ..drawArc(const Rect.fromLTWH(7.2, 4.4, 4.8, 4.0), 0, math.pi * 2, false, stroke)
          ..drawArc(const Rect.fromLTWH(12.0, 4.4, 4.8, 4.0), 0, math.pi * 2, false, stroke);

      case AppIconRole.ticket:
        _drawSquircleBox(canvas, 3.6, 6.2, 16.8, 11.6, 3.4, selected ? activeTint : softFill);
        _drawSquircleBox(canvas, 3.6, 6.2, 16.8, 11.6, 3.4, stroke);
        canvas
          ..drawLine(const Offset(14.2, 7.6), const Offset(14.2, 10.2), stroke)
          ..drawLine(const Offset(14.2, 13.8), const Offset(14.2, 16.4), stroke);

      case AppIconRole.shipping:
        _drawSquircleBox(canvas, 3.8, 6.2, 11.0, 9.8, 2.8, softFill);
        _drawSquircleBox(canvas, 3.8, 6.2, 11.0, 9.8, 2.8, stroke);
        canvas
          ..drawPath(Path()..moveTo(14.8, 8.8)..lineTo(18.4, 8.8)..lineTo(20.2, 11.8)..lineTo(20.2, 16.0)..lineTo(14.8, 16.0), stroke)
          ..drawCircle(const Offset(7.4, 17.6), 1.7, solidFill)
          ..drawCircle(const Offset(17.0, 17.6), 1.7, solidFill);

      case AppIconRole.shortVideo:
        _drawSquircleBox(canvas, 5.4, 3.8, 13.2, 16.4, 4.2, selected ? activeTint : softFill);
        _drawSquircleBox(canvas, 5.4, 3.8, 13.2, 16.4, 4.2, stroke);
        canvas.drawPath(Path()..moveTo(10.2, 9.2)..lineTo(15.0, 12.0)..lineTo(10.2, 14.8)..close(), solidFill);

      case AppIconRole.trending:
        canvas.drawPath(
          Path()
            ..moveTo(4.2, 16.4)
            ..lineTo(9.4, 11.2)
            ..lineTo(12.8, 14.2)
            ..lineTo(19.2, 7.6)
            ..moveTo(14.8, 7.4)
            ..lineTo(19.4, 7.4)
            ..lineTo(19.4, 12.0),
          stroke,
        );

      case AppIconRole.multitask:
        _drawSquircleBox(canvas, 3.8, 4.8, 16.4, 14.4, 4.0, softFill);
        _drawSquircleBox(canvas, 3.8, 4.8, 16.4, 14.4, 4.0, stroke);
        canvas
          ..drawLine(const Offset(10.6, 5.0), const Offset(10.6, 19.0), stroke)
          ..drawLine(const Offset(10.6, 11.6), const Offset(20.0, 11.6), stroke);

      case AppIconRole.dock:
        _drawSquircleBox(canvas, 3.8, 4.8, 16.4, 14.4, 4.0, softFill);
        _drawSquircleBox(canvas, 3.8, 4.8, 16.4, 14.4, 4.0, stroke);
        canvas.drawLine(const Offset(4.0, 14.4), const Offset(20.0, 14.4), stroke);

      case AppIconRole.qrCode:
        for (final p in const [(4.6, 4.6), (13.4, 4.6), (4.6, 13.4)]) {
          _drawSquircleBox(canvas, p.$1, p.$2, 6.0, 6.0, 1.8, stroke);
        }
        _drawSquircleBox(canvas, 13.8, 13.8, 5.4, 5.4, 1.6, solidFill);

      case AppIconRole.qrScanner:
        for (final p in const [
          [4.6, 8.4, 4.6, 4.6, 8.4, 4.6],
          [15.6, 4.6, 19.4, 4.6, 19.4, 8.4],
          [4.6, 15.6, 4.6, 19.4, 8.4, 19.4],
          [15.6, 19.4, 19.4, 19.4, 19.4, 15.6],
        ]) {
          canvas.drawPath(Path()..moveTo(p[0], p[1])..lineTo(p[2], p[3])..lineTo(p[4], p[5]), stroke);
        }
        canvas.drawLine(const Offset(6.2, 12.0), const Offset(17.8, 12.0), stroke);

      case AppIconRole.link:
        _drawSquircleBox(canvas, 4.0, 8.8, 9.2, 6.4, 3.2, stroke);
        _drawSquircleBox(canvas, 10.8, 8.8, 9.2, 6.4, 3.2, stroke);

      case AppIconRole.keyboard:
        _drawSquircleBox(canvas, 3.4, 6.4, 17.2, 11.2, 3.6, softFill);
        _drawSquircleBox(canvas, 3.4, 6.4, 17.2, 11.2, 3.6, stroke);
        for (final x in const [7.2, 10.4, 13.6, 16.8]) {
          canvas.drawCircle(Offset(x, 10.2), 0.9, solidFill);
        }
        canvas.drawLine(const Offset(7.6, 14.4), const Offset(16.4, 14.4), stroke);

      case AppIconRole.mouse:
        _drawSquircleBox(canvas, 7.0, 4.0, 10.0, 16.0, 5.0, softFill);
        _drawSquircleBox(canvas, 7.0, 4.0, 10.0, 16.0, 5.0, stroke);
        canvas.drawLine(const Offset(12.0, 7.2), const Offset(12.0, 10.6), stroke);

      case AppIconRole.gesture:
        canvas
          ..drawCircle(const Offset(12, 9.5), 4.6, selected ? activeTint : softFill)
          ..drawCircle(const Offset(12, 9.5), 2.4, solidFill)
          ..drawArc(const Rect.fromLTWH(5.8, 3.4, 12.4, 12.2), math.pi * 0.95, math.pi * 1.1, false, stroke)
          ..drawLine(const Offset(12.0, 12.0), const Offset(12.0, 19.2), stroke);

      case AppIconRole.vibration:
        _drawSquircleBox(canvas, 7.4, 4.4, 9.2, 15.2, 3.2, softFill);
        _drawSquircleBox(canvas, 7.4, 4.4, 9.2, 15.2, 3.2, stroke);
        canvas
          ..drawLine(const Offset(4.4, 8.0), const Offset(4.4, 16.0), stroke)
          ..drawLine(const Offset(19.6, 8.0), const Offset(19.6, 16.0), stroke);

      case AppIconRole.network:
        canvas
          ..drawArc(const Rect.fromLTWH(3.6, 5.4, 16.8, 16.8), -math.pi * 0.78, math.pi * 0.56, false, stroke)
          ..drawArc(const Rect.fromLTWH(6.8, 8.8, 10.4, 10.4), -math.pi * 0.78, math.pi * 0.56, false, stroke)
          ..drawCircle(const Offset(12.0, 17.4), 1.5, solidFill);

      case AppIconRole.wifiTethering:
        canvas
          ..drawCircle(const Offset(12, 12), 2.2, solidFill)
          ..drawArc(const Rect.fromLTWH(6.8, 6.8, 10.4, 10.4), math.pi * 0.72, math.pi * 0.56, false, stroke)
          ..drawArc(const Rect.fromLTWH(6.8, 6.8, 10.4, 10.4), -math.pi * 0.28, math.pi * 0.56, false, stroke)
          ..drawArc(const Rect.fromLTWH(4.0, 4.0, 16.0, 16.0), math.pi * 0.72, math.pi * 0.56, false, stroke)
          ..drawArc(const Rect.fromLTWH(4.0, 4.0, 16.0, 16.0), -math.pi * 0.28, math.pi * 0.56, false, stroke);

      case AppIconRole.memory:
        _drawSquircleBox(canvas, 6.4, 6.4, 11.2, 11.2, 3.0, selected ? activeTint : softFill);
        _drawSquircleBox(canvas, 6.4, 6.4, 11.2, 11.2, 3.0, stroke);
        _drawSquircleBox(canvas, 9.6, 9.6, 4.8, 4.8, 1.4, solidFill);
        for (final p in const [9.2, 14.8]) {
          canvas
            ..drawLine(Offset(p, 3.8), Offset(p, 6.4), stroke)
            ..drawLine(Offset(p, 17.6), Offset(p, 20.2), stroke)
            ..drawLine(Offset(3.8, p), Offset(6.4, p), stroke)
            ..drawLine(Offset(17.6, p), Offset(20.2, p), stroke);
        }

      case AppIconRole.terminal:
        _drawSquircleBox(canvas, 3.6, 4.8, 16.8, 14.4, 4.2, selected ? activeTint : softFill);
        _drawSquircleBox(canvas, 3.6, 4.8, 16.8, 14.4, 4.2, stroke);
        canvas
          ..drawPath(Path()..moveTo(7.4, 9.2)..lineTo(10.6, 12.0)..lineTo(7.4, 14.8), stroke)
          ..drawLine(const Offset(12.2, 14.8), const Offset(16.8, 14.8), stroke);

      case AppIconRole.translate:
        canvas
          ..drawLine(const Offset(4.8, 7.6), const Offset(12.4, 7.6), stroke)
          ..drawLine(const Offset(8.6, 5.2), const Offset(8.6, 7.6), stroke)
          ..drawPath(Path()..moveTo(10.8, 7.6)..quadraticBezierTo(9.4, 12.6, 5.4, 14.8)..moveTo(7.0, 10.4)..lineTo(11.6, 14.4), stroke)
          ..drawPath(Path()..moveTo(13.2, 18.8)..lineTo(16.2, 11.2)..lineTo(19.2, 18.8)..moveTo(14.2, 16.2)..lineTo(18.2, 16.2), stroke);

      case AppIconRole.fontScale:
        canvas
          ..drawLine(const Offset(4.6, 6.8), const Offset(14.4, 6.8), stroke)
          ..drawLine(const Offset(9.5, 6.8), const Offset(9.5, 18.0), stroke)
          ..drawLine(const Offset(14.0, 11.8), const Offset(19.6, 11.8), stroke)
          ..drawLine(const Offset(16.8, 11.8), const Offset(16.8, 18.0), stroke);

      case AppIconRole.listToc:
        for (final y in const [7.2, 12.0, 16.8]) {
          canvas
            ..drawCircle(Offset(5.8, y), 1.25, solidFill)
            ..drawLine(Offset(9.4, y), Offset(18.8, y), stroke);
        }

      case AppIconRole.location:
        final loc = Path()
          ..moveTo(12, 19.6)
          ..quadraticBezierTo(18.0, 14.0, 18.0, 9.6)
          ..arcToPoint(const Offset(6.0, 9.6), radius: const Radius.circular(6.0), clockwise: false)
          ..quadraticBezierTo(6.0, 14.0, 12, 19.6)
          ..close();
        canvas
          ..drawPath(loc, selected ? activeTint : softFill)
          ..drawPath(loc, stroke)
          ..drawCircle(const Offset(12, 9.6), 2.2, solidFill);

      case AppIconRole.publicWeb:
        canvas
          ..drawCircle(const Offset(12, 12), 8.2, softFill)
          ..drawCircle(const Offset(12, 12), 8.2, stroke)
          ..drawOval(const Rect.fromLTWH(8.6, 3.8, 6.8, 16.4), stroke)
          ..drawLine(const Offset(4.0, 12.0), const Offset(20.0, 12.0), stroke);

      case AppIconRole.bolt:
        final b = Path()
          ..moveTo(13.2, 4.0)
          ..lineTo(6.4, 13.0)
          ..lineTo(11.6, 13.0)
          ..lineTo(10.8, 20.0)
          ..lineTo(17.6, 11.0)
          ..lineTo(12.4, 11.0)
          ..close();
        canvas
          ..drawPath(b, selected ? solidFill : softFill)
          ..drawPath(b, stroke);

      case AppIconRole.emoji:
        canvas
          ..drawCircle(const Offset(12, 12), 8.2, selected ? activeTint : softFill)
          ..drawCircle(const Offset(12, 12), 8.2, stroke)
          ..drawCircle(const Offset(9.2, 10.0), 1.15, solidFill)
          ..drawCircle(const Offset(14.8, 10.0), 1.15, solidFill)
          ..drawArc(const Rect.fromLTWH(8.2, 11.2, 7.6, 5.0), 0.2, math.pi - 0.4, false, stroke);

      case AppIconRole.badge:
        canvas
          ..drawCircle(const Offset(12, 9.4), 5.2, selected ? activeTint : softFill)
          ..drawCircle(const Offset(12, 9.4), 5.2, stroke)
          ..drawPath(Path()..moveTo(9.2, 13.8)..lineTo(8.2, 19.8)..lineTo(12, 17.8)..lineTo(15.8, 19.8)..lineTo(14.8, 13.8), stroke);

      case AppIconRole.lightbulb:
        canvas
          ..drawArc(const Rect.fromLTWH(6.5, 4.2, 11.0, 11.0), math.pi * 0.72, math.pi * 1.56, false, stroke)
          ..drawLine(const Offset(9.2, 16.5), const Offset(14.8, 16.5), stroke)
          ..drawLine(const Offset(10.0, 19.2), const Offset(14.0, 19.2), stroke);

      case AppIconRole.bug:
        _drawSquircleBox(canvas, 7.4, 8.0, 9.2, 10.8, 4.5, selected ? activeTint : softFill);
        _drawSquircleBox(canvas, 7.4, 8.0, 9.2, 10.8, 4.5, stroke);
        canvas
          ..drawLine(const Offset(4.5, 11.0), const Offset(7.4, 11.5), stroke)
          ..drawLine(const Offset(16.6, 11.5), const Offset(19.5, 11.0), stroke)
          ..drawLine(const Offset(4.8, 15.2), const Offset(7.5, 15.0), stroke)
          ..drawLine(const Offset(16.5, 15.0), const Offset(19.2, 15.2), stroke);

      case AppIconRole.hub:
        canvas
          ..drawCircle(const Offset(12, 12), 2.5, solidFill)
          ..drawCircle(const Offset(5.5, 6.5), 1.9, stroke)
          ..drawCircle(const Offset(18.5, 6.5), 1.9, stroke)
          ..drawCircle(const Offset(12, 19.0), 1.9, stroke)
          ..drawLine(const Offset(10.2, 10.2), const Offset(6.8, 7.6), stroke)
          ..drawLine(const Offset(13.8, 10.2), const Offset(17.2, 7.6), stroke)
          ..drawLine(const Offset(12, 14.5), const Offset(12, 17.1), stroke);

      case AppIconRole.swap:
        canvas
          ..drawLine(const Offset(5.4, 8.8), const Offset(18.6, 8.8), stroke)
          ..drawPath(Path()..moveTo(15.2, 5.8)..lineTo(18.6, 8.8)..lineTo(15.2, 11.8), stroke)
          ..drawLine(const Offset(5.4, 15.2), const Offset(18.6, 15.2), stroke)
          ..drawPath(Path()..moveTo(8.8, 12.2)..lineTo(5.4, 15.2)..lineTo(8.8, 18.2), stroke);

      case AppIconRole.checkboxChecked:
        _drawSquircleBox(canvas, 4.4, 4.4, 15.2, 15.2, 4.6, activeTint);
        _drawSquircleBox(canvas, 4.4, 4.4, 15.2, 15.2, 4.6, stroke);
        canvas.drawPath(Path()..moveTo(8.0, 12.2)..lineTo(11.0, 15.0)..lineTo(16.0, 9.2), stroke);

      case AppIconRole.radioChecked:
        canvas
          ..drawCircle(const Offset(12, 12), 8.2, stroke)
          ..drawCircle(const Offset(12, 12), 4.2, solidFill);

      case AppIconRole.doc:
        final docPath = Path()
          ..moveTo(6.2, 4.2)
          ..lineTo(14.4, 4.2)
          ..lineTo(18.2, 8.0)
          ..lineTo(18.2, 19.8)
          ..lineTo(6.2, 19.8)
          ..close();
        canvas
          ..drawPath(docPath, selected ? activeTint : softFill)
          ..drawPath(docPath, stroke)
          ..drawLine(const Offset(9.0, 11.2), const Offset(15.4, 11.2), stroke)
          ..drawLine(const Offset(9.0, 14.8), const Offset(15.4, 14.8), stroke);

      case AppIconRole.image:
        _drawSquircleBox(canvas, 4.0, 5.0, 16.0, 14.0, 4.0, selected ? activeTint : softFill);
        _drawSquircleBox(canvas, 4.0, 5.0, 16.0, 14.0, 4.0, stroke);
        canvas
          ..drawCircle(const Offset(8.6, 9.4), 1.4, solidFill)
          ..drawPath(Path()..moveTo(5.2, 16.8)..lineTo(10.2, 12.2)..lineTo(13.5, 15.2)..lineTo(15.8, 13.0)..lineTo(19.0, 16.8), stroke);

      case AppIconRole.camera:
        _drawSquircleBox(canvas, 3.8, 7.2, 16.4, 11.6, 3.8, selected ? activeTint : softFill);
        _drawSquircleBox(canvas, 3.8, 7.2, 16.4, 11.6, 3.8, stroke);
        canvas
          ..drawPath(Path()..moveTo(8.5, 7.2)..lineTo(10.0, 4.8)..lineTo(14.0, 4.8)..lineTo(15.5, 7.2), stroke)
          ..drawCircle(const Offset(12, 13.0), 3.0, selected ? solidFill : stroke);
    }

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _MiuixGlyphPainter oldDelegate) =>
      oldDelegate.role != role ||
      oldDelegate.color != color ||
      oldDelegate.selected != selected;
}

/// WinUI 3 / Segoe Fluent 精确几何单线 + 选中实体描摹绘制器（24x24 标准视口，1.45px 等宽线条）
class _FluentGlyphPainter extends CustomPainter {
  const _FluentGlyphPainter({
    required this.role,
    required this.color,
    required this.selected,
  });

  final AppIconRole role;
  final Color color;
  final bool selected;

  @override
  void paint(Canvas canvas, Size size) {
    canvas
      ..save()
      ..scale(size.width / 24.0, size.height / 24.0);

    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.45
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final fill = Paint()
      ..color = color
      ..style = PaintingStyle.fill;

    final softFill = Paint()
      ..color = color.withValues(alpha: selected ? 0.24 : 0.11)
      ..style = PaintingStyle.fill;

    switch (role) {
      case AppIconRole.home:
        final house = Path()
          ..moveTo(3.5, 10.6)
          ..lineTo(11.3, 4.0)
          ..quadraticBezierTo(12.0, 3.4, 12.7, 4.0)
          ..lineTo(20.5, 10.6)
          ..lineTo(20.5, 19.2)
          ..quadraticBezierTo(20.5, 20.2, 19.5, 20.2)
          ..lineTo(14.5, 20.2)
          ..lineTo(14.5, 14.5)
          ..quadraticBezierTo(14.5, 13.6, 13.6, 13.6)
          ..lineTo(10.4, 13.6)
          ..quadraticBezierTo(9.5, 13.6, 9.5, 14.5)
          ..lineTo(9.5, 20.2)
          ..lineTo(4.5, 20.2)
          ..quadraticBezierTo(3.5, 20.2, 3.5, 19.2)
          ..close();
        canvas.drawPath(house, selected ? fill : stroke);

      case AppIconRole.dynamics:
        if (selected) canvas.drawCircle(const Offset(12, 12), 8.5, softFill);
        canvas
          ..drawCircle(const Offset(12, 12), 8.5, stroke)
          ..drawCircle(const Offset(12, 12), 4.0, selected ? fill : stroke);
        _drawStar4(canvas, const Offset(18.5, 5.5), 2.5, fill);

      case AppIconRole.mine:
        if (selected) {
          final shoulders = Path()
            ..moveTo(5.0, 19.5)
            ..quadraticBezierTo(5.0, 14.0, 9.5, 14.0)
            ..lineTo(14.5, 14.0)
            ..quadraticBezierTo(19.0, 14.0, 19.0, 19.5)
            ..close();
          canvas
            ..drawCircle(const Offset(12, 7.2), 3.6, fill)
            ..drawPath(shoulders, fill);
        } else {
          final shoulders = Path()
            ..moveTo(5.2, 19.5)
            ..quadraticBezierTo(5.2, 14.0, 9.5, 14.0)
            ..lineTo(14.5, 14.0)
            ..quadraticBezierTo(18.8, 14.0, 18.8, 19.5);
          canvas
            ..drawCircle(const Offset(12, 7.2), 3.6, stroke)
            ..drawPath(shoulders, stroke);
        }

      case AppIconRole.search:
        if (selected) canvas.drawCircle(const Offset(10.5, 10.5), 6.2, softFill);
        canvas
          ..drawCircle(const Offset(10.5, 10.5), 6.2, stroke)
          ..drawLine(const Offset(15.2, 15.2), const Offset(19.8, 19.8), stroke);

      case AppIconRole.settings:
        final gear = Path();
        for (int i = 0; i < 12; i++) {
          final rad = i * math.pi / 6;
          final r = i.isEven ? 8.6 : 6.7;
          final pt = Offset(12 + math.cos(rad) * r, 12 + math.sin(rad) * r);
          if (i == 0) {
            gear.moveTo(pt.dx, pt.dy);
          } else {
            gear.lineTo(pt.dx, pt.dy);
          }
        }
        gear.close();
        canvas.drawPath(gear, selected ? softFill : stroke);
        if (selected) canvas.drawPath(gear, stroke);
        canvas.drawCircle(const Offset(12, 12), 2.7, selected ? fill : stroke);

      case AppIconRole.back:
        canvas
          ..drawLine(const Offset(19, 12), const Offset(5.5, 12), stroke)
          ..drawPath(
            Path()
              ..moveTo(11.0, 6.5)
              ..lineTo(5.3, 12.0)
              ..lineTo(11.0, 17.5),
            stroke,
          );

      case AppIconRole.forward:
        canvas
          ..drawLine(const Offset(5, 12), const Offset(18.5, 12), stroke)
          ..drawPath(
            Path()
              ..moveTo(13.0, 6.5)
              ..lineTo(18.7, 12.0)
              ..lineTo(13.0, 17.5),
            stroke,
          );

      case AppIconRole.chevronRight:
        canvas.drawPath(
          Path()
            ..moveTo(9.0, 6.5)
            ..lineTo(15.0, 12.0)
            ..lineTo(9.0, 17.5),
          stroke,
        );

      case AppIconRole.chevronLeft:
        canvas.drawPath(
          Path()
            ..moveTo(15.0, 6.5)
            ..lineTo(9.0, 12.0)
            ..lineTo(15.0, 17.5),
          stroke,
        );

      case AppIconRole.chevronUp:
        canvas.drawPath(
          Path()
            ..moveTo(6.5, 14.8)
            ..lineTo(12.0, 9.2)
            ..lineTo(17.5, 14.8),
          stroke,
        );

      case AppIconRole.chevronDown:
        canvas.drawPath(
          Path()
            ..moveTo(6.5, 9.2)
            ..lineTo(12.0, 14.8)
            ..lineTo(17.5, 9.2),
          stroke,
        );

      case AppIconRole.arrowUp:
        canvas
          ..drawLine(const Offset(12, 19), const Offset(12, 5.5), stroke)
          ..drawPath(
            Path()
              ..moveTo(6.5, 10.8)
              ..lineTo(12, 5.2)
              ..lineTo(17.5, 10.8),
            stroke,
          );

      case AppIconRole.arrowDown:
        canvas
          ..drawLine(const Offset(12, 5), const Offset(12, 18.5), stroke)
          ..drawPath(
            Path()
              ..moveTo(6.5, 13.2)
              ..lineTo(12, 18.8)
              ..lineTo(17.5, 13.2),
            stroke,
          );

      case AppIconRole.unfoldMore:
        canvas
          ..drawPath(
            Path()
              ..moveTo(8.0, 9.0)
              ..lineTo(12.0, 5.2)
              ..lineTo(16.0, 9.0),
            stroke,
          )
          ..drawPath(
            Path()
              ..moveTo(8.0, 15.0)
              ..lineTo(12.0, 18.8)
              ..lineTo(16.0, 15.0),
            stroke,
          );

      case AppIconRole.close:
        canvas
          ..drawLine(const Offset(6.2, 6.2), const Offset(17.8, 17.8), stroke)
          ..drawLine(const Offset(17.8, 6.2), const Offset(6.2, 17.8), stroke);

      case AppIconRole.check:
        canvas.drawPath(
          Path()
            ..moveTo(5.5, 12.5)
            ..lineTo(10, 17)
            ..lineTo(18.5, 7.5),
          stroke,
        );

      case AppIconRole.checkCircle:
        canvas
          ..drawCircle(const Offset(12, 12), 8.2, selected ? softFill : stroke)
          ..drawCircle(const Offset(12, 12), 8.2, stroke)
          ..drawPath(
            Path()
              ..moveTo(8.2, 12.2)
              ..lineTo(11.0, 15.0)
              ..lineTo(16.0, 9.2),
            stroke,
          );

      case AppIconRole.add:
        if (selected) _drawRoundedBox(canvas, 4, 4, 16, 16, 3.0, softFill);
        _drawRoundedBox(canvas, 4, 4, 16, 16, 3.0, stroke);
        canvas
          ..drawLine(const Offset(12, 7.8), const Offset(12, 16.2), stroke)
          ..drawLine(const Offset(7.8, 12), const Offset(16.2, 12), stroke);

      case AppIconRole.minus:
        if (selected) _drawRoundedBox(canvas, 4, 4, 16, 16, 3.0, softFill);
        _drawRoundedBox(canvas, 4, 4, 16, 16, 3.0, stroke);
        canvas.drawLine(const Offset(7.8, 12), const Offset(16.2, 12), stroke);

      case AppIconRole.more:
        canvas
          ..drawCircle(const Offset(12, 6.2), 1.35, fill)
          ..drawCircle(const Offset(12, 12), 1.35, fill)
          ..drawCircle(const Offset(12, 17.8), 1.35, fill);

      case AppIconRole.moreHoriz:
        canvas
          ..drawCircle(const Offset(6.2, 12), 1.35, fill)
          ..drawCircle(const Offset(12, 12), 1.35, fill)
          ..drawCircle(const Offset(17.8, 12), 1.35, fill);

      case AppIconRole.menu:
        if (selected) {
          _drawRoundedBox(canvas, 3.5, 5.0, 17.0, 14.0, 2.2, softFill);
        }
        for (final y in const [7.0, 12.0, 17.0]) {
          canvas.drawLine(Offset(4.8, y), Offset(19.2, y), stroke);
        }

      case AppIconRole.grid:
        for (final r in const [
          (4.5, 4.5, 6.4, 6.4),
          (13.1, 4.5, 6.4, 6.4),
          (4.5, 13.1, 6.4, 6.4),
          (13.1, 13.1, 6.4, 6.4),
        ]) {
          if (selected) {
            _drawRoundedBox(canvas, r.$1, r.$2, r.$3, r.$4, 1.5, softFill);
          }
          _drawRoundedBox(canvas, r.$1, r.$2, r.$3, r.$4, 1.5, stroke);
        }

      case AppIconRole.refresh:
        canvas
          ..drawArc(
            const Rect.fromLTWH(4.8, 4.8, 14.4, 14.4),
            -math.pi * 0.35,
            math.pi * 1.65,
            false,
            stroke,
          )
          ..drawPath(
            Path()
              ..moveTo(15.2, 4.6)
              ..lineTo(18.6, 5.4)
              ..lineTo(17.8, 8.8),
            stroke,
          );

      case AppIconRole.sync:
        canvas
          ..drawArc(
            const Rect.fromLTWH(4.8, 4.8, 14.4, 14.4),
            -math.pi * 0.85,
            math.pi * 0.72,
            false,
            stroke,
          )
          ..drawArc(
            const Rect.fromLTWH(4.8, 4.8, 14.4, 14.4),
            math.pi * 0.15,
            math.pi * 0.72,
            false,
            stroke,
          )
          ..drawPath(
            Path()
              ..moveTo(16.0, 5.2)
              ..lineTo(18.5, 7.6)
              ..lineTo(15.2, 8.2),
            stroke,
          )
          ..drawPath(
            Path()
              ..moveTo(8.0, 18.8)
              ..lineTo(5.5, 16.4)
              ..lineTo(8.8, 15.8),
            stroke,
          );

      case AppIconRole.restore:
        canvas
          ..drawArc(
            const Rect.fromLTWH(4.8, 4.8, 14.4, 14.4),
            math.pi * 0.25,
            math.pi * 1.55,
            false,
            stroke,
          )
          ..drawPath(
            Path()
              ..moveTo(8.6, 4.8)
              ..lineTo(5.0, 5.8)
              ..lineTo(6.2, 9.2),
            stroke,
          );

      case AppIconRole.filter:
        final funnel = Path()
          ..moveTo(4.0, 5.5)
          ..lineTo(20.0, 5.5)
          ..lineTo(14.0, 12.5)
          ..lineTo(14.0, 18.8)
          ..lineTo(10.0, 16.8)
          ..lineTo(10.0, 12.5)
          ..close();
        canvas.drawPath(funnel, selected ? softFill : stroke);
        if (selected) canvas.drawPath(funnel, stroke);

      case AppIconRole.sort:
        if (selected) _drawRoundedBox(canvas, 3.6, 4.0, 16.8, 16.0, 2.2, softFill);
        canvas
          ..drawLine(const Offset(8.2, 5.2), const Offset(8.2, 18.5), stroke)
          ..drawPath(
            Path()
              ..moveTo(5.2, 8.2)
              ..lineTo(8.2, 5.0)
              ..lineTo(11.2, 8.2),
            stroke,
          )
          ..drawLine(const Offset(15.8, 5.5), const Offset(15.8, 18.8), stroke)
          ..drawPath(
            Path()
              ..moveTo(12.8, 15.8)
              ..lineTo(15.8, 19.0)
              ..lineTo(18.8, 15.8),
            stroke,
          );

      case AppIconRole.notifications:
        final bell = Path()
          ..moveTo(6.2, 16.0)
          ..lineTo(6.8, 10.5)
          ..arcToPoint(
            const Offset(17.2, 10.5),
            radius: const Radius.circular(5.2),
          )
          ..lineTo(17.8, 16.0)
          ..close();
        canvas
          ..drawPath(bell, selected ? fill : stroke)
          ..drawLine(const Offset(4.5, 16.2), const Offset(19.5, 16.2), stroke)
          ..drawArc(
            const Rect.fromLTWH(10.0, 16.8, 4.0, 3.0),
            0,
            math.pi,
            false,
            stroke,
          );

      case AppIconRole.notificationsOff:
        final bell = Path()
          ..moveTo(6.2, 16.0)
          ..lineTo(6.8, 10.5)
          ..arcToPoint(
            const Offset(17.2, 10.5),
            radius: const Radius.circular(5.2),
          )
          ..lineTo(17.8, 16.0)
          ..close();
        if (selected) canvas.drawPath(bell, softFill);
        canvas
          ..drawPath(bell, stroke)
          ..drawLine(const Offset(4.5, 16.2), const Offset(19.5, 16.2), stroke)
          ..drawArc(
            const Rect.fromLTWH(10.0, 16.8, 4.0, 3.0),
            0,
            math.pi,
            false,
            stroke,
          )
          ..drawLine(const Offset(4.5, 4.5), const Offset(19.5, 19.5), stroke);

      case AppIconRole.message:
        if (selected) _drawRoundedBox(canvas, 3.5, 5.5, 17, 13, 2, softFill);
        _drawRoundedBox(canvas, 3.5, 5.5, 17, 13, 2, stroke);
        canvas.drawPath(
          Path()
            ..moveTo(4.2, 6.5)
            ..lineTo(12, 13.0)
            ..lineTo(19.8, 6.5),
          stroke,
        );

      case AppIconRole.comment:
        if (selected) _drawRoundedBox(canvas, 3.8, 4.5, 16.4, 12.2, 2.4, softFill);
        _drawRoundedBox(canvas, 3.8, 4.5, 16.4, 12.2, 2.4, stroke);
        canvas
          ..drawLine(const Offset(7.2, 9.0), const Offset(16.8, 9.0), stroke)
          ..drawLine(const Offset(7.2, 12.6), const Offset(13.5, 12.6), stroke)
          ..drawLine(const Offset(8.5, 16.7), const Offset(7.0, 19.8), stroke);

      case AppIconRole.forum:
        _drawRoundedBox(canvas, 3.6, 4.4, 12.0, 9.4, 2.0, stroke);
        _drawRoundedBox(canvas, 8.6, 10.2, 11.8, 9.0, 2.0, softFill);
        _drawRoundedBox(canvas, 8.6, 10.2, 11.8, 9.0, 2.0, stroke);

      case AppIconRole.reply:
        canvas.drawPath(
          Path()
            ..moveTo(9.8, 7.0)
            ..lineTo(4.6, 11.2)
            ..lineTo(9.8, 15.4)
            ..moveTo(5.0, 11.2)
            ..lineTo(13.8, 11.2)
            ..quadraticBezierTo(19.2, 11.2, 19.2, 17.5),
          stroke,
        );

      case AppIconRole.send:
        final paper = Path()
          ..moveTo(4.0, 4.8)
          ..lineTo(20.2, 12.0)
          ..lineTo(4.0, 19.2)
          ..lineTo(7.2, 12.0)
          ..close();
        if (selected) canvas.drawPath(paper, softFill);
        canvas
          ..drawPath(paper, stroke)
          ..drawLine(const Offset(7.2, 12.0), const Offset(13.5, 12.0), stroke);

      case AppIconRole.themeLight:
        canvas.drawCircle(const Offset(12, 12), 4.0, selected ? fill : stroke);
        for (int i = 0; i < 8; i++) {
          final rad = i * math.pi / 4;
          canvas.drawLine(
            Offset(12 + math.cos(rad) * 6.4, 12 + math.sin(rad) * 6.4),
            Offset(12 + math.cos(rad) * 8.8, 12 + math.sin(rad) * 8.8),
            stroke,
          );
        }

      case AppIconRole.themeDark:
        final crescent = Path()
          ..moveTo(15.2, 4.5)
          ..arcToPoint(
            const Offset(19.5, 15.2),
            radius: const Radius.circular(7.2),
            clockwise: false,
          )
          ..arcToPoint(
            const Offset(15.2, 4.5),
            radius: const Radius.circular(8.2),
            largeArc: true,
          )
          ..close();
        canvas.drawPath(crescent, selected ? fill : stroke);
        _drawStar4(canvas, const Offset(17.8, 6.2), 1.8, fill);

      case AppIconRole.themeSystem:
        if (selected) canvas.drawCircle(const Offset(12, 12), 7.8, softFill);
        canvas
          ..drawCircle(const Offset(12, 12), 7.8, stroke)
          ..drawArc(
            const Rect.fromLTWH(4.2, 4.2, 15.6, 15.6),
            -math.pi / 2,
            math.pi,
            true,
            fill,
          );

      case AppIconRole.styleMaterial:
        final topDiamond = Path()
          ..moveTo(12, 4.2)
          ..lineTo(20, 8.8)
          ..lineTo(12, 13.4)
          ..lineTo(4, 8.8)
          ..close();
        if (selected) canvas.drawPath(topDiamond, softFill);
        canvas
          ..drawPath(topDiamond, stroke)
          ..drawPath(
            Path()
              ..moveTo(4.2, 13.0)
              ..lineTo(12, 17.6)
              ..lineTo(19.8, 13.0),
            stroke,
          )
          ..drawPath(
            Path()
              ..moveTo(4.2, 16.8)
              ..lineTo(12, 20.6)
              ..lineTo(19.8, 16.8),
            stroke,
          );

      case AppIconRole.styleMiuix:
        if (selected) _drawRoundedBox(canvas, 4, 4, 16, 16, 5.8, softFill);
        _drawRoundedBox(canvas, 4, 4, 16, 16, 5.8, stroke);
        canvas.drawCircle(
          const Offset(12, 12),
          3.4,
          selected ? fill : stroke,
        );

      case AppIconRole.styleFluent:
        for (final r in const [
          (4.2, 4.2, 6.8, 6.8),
          (13.0, 4.2, 6.8, 6.8),
          (4.2, 13.0, 6.8, 6.8),
          (13.0, 13.0, 6.8, 6.8),
        ]) {
          _drawRoundedBox(
            canvas,
            r.$1,
            r.$2,
            r.$3,
            r.$4,
            1.2,
            selected ? fill : stroke,
          );
        }

      case AppIconRole.palette:
        _drawRoundedBox(canvas, 4, 4, 7.2, 16, 1.8, selected ? fill : softFill);
        _drawRoundedBox(canvas, 4, 4, 7.2, 16, 1.8, stroke);
        if (selected) {
          _drawRoundedBox(canvas, 13, 4, 7, 7, 1.8, softFill);
          _drawRoundedBox(canvas, 13, 13, 7, 7, 1.8, softFill);
        }
        _drawRoundedBox(canvas, 13, 4, 7, 7, 1.8, stroke);
        _drawRoundedBox(canvas, 13, 13, 7, 7, 1.8, stroke);

      case AppIconRole.brush:
        canvas
          ..drawPath(
            Path()
              ..moveTo(18.5, 4.5)
              ..lineTo(19.8, 5.8)
              ..lineTo(11.5, 14.2)
              ..lineTo(9.8, 12.5)
              ..close(),
            stroke,
          )
          ..drawPath(
            Path()
              ..moveTo(9.8, 13.2)
              ..quadraticBezierTo(5.8, 13.4, 5.2, 18.8)
              ..quadraticBezierTo(10.4, 18.6, 11.0, 14.6),
            selected ? fill : stroke,
          );

      case AppIconRole.motion:
        if (selected) _drawStar4(canvas, const Offset(13.8, 9.2), 5.6, softFill);
        _drawStar4(canvas, const Offset(13.8, 9.2), 5.6, stroke);
        _drawStar4(canvas, const Offset(6.5, 16.8), 2.5, fill);
        canvas.drawLine(const Offset(4.5, 9.0), const Offset(8.5, 9.0), stroke);

      case AppIconRole.tune:
        if (selected) _drawRoundedBox(canvas, 3.4, 4.5, 17.2, 15.0, 2.2, softFill);
        canvas
          ..drawLine(const Offset(4, 7.5), const Offset(20, 7.5), stroke)
          ..drawLine(const Offset(4, 12.0), const Offset(20, 12.0), stroke)
          ..drawLine(const Offset(4, 16.5), const Offset(20, 16.5), stroke)
          ..drawCircle(const Offset(9.0, 7.5), 1.9, fill)
          ..drawCircle(const Offset(15.5, 12.0), 1.9, fill)
          ..drawCircle(const Offset(10.5, 16.5), 1.9, fill);

      case AppIconRole.brightness:
        if (selected) canvas.drawCircle(const Offset(12, 12), 6.2, softFill);
        canvas
          ..drawCircle(const Offset(12, 12), 6.2, stroke)
          ..drawArc(
            const Rect.fromLTWH(7.8, 7.8, 8.4, 8.4),
            math.pi / 2,
            math.pi,
            true,
            fill,
          )
          ..drawLine(const Offset(12, 3.0), const Offset(12, 4.6), stroke)
          ..drawLine(const Offset(12, 19.4), const Offset(12, 21.0), stroke)
          ..drawLine(const Offset(3.0, 12), const Offset(4.6, 12), stroke)
          ..drawLine(const Offset(19.4, 12), const Offset(21.0, 12), stroke);

      case AppIconRole.incognito:
        final hat = Path()
          ..moveTo(6.8, 10.5)
          ..lineTo(8.5, 4.8)
          ..lineTo(15.5, 4.8)
          ..lineTo(17.2, 10.5)
          ..close();
        if (selected) {
          canvas
            ..drawPath(hat, softFill)
            ..drawCircle(const Offset(8.2, 15.8), 2.6, softFill)
            ..drawCircle(const Offset(15.8, 15.8), 2.6, softFill);
        }
        canvas
          ..drawLine(const Offset(3.5, 10.5), const Offset(20.5, 10.5), stroke)
          ..drawPath(hat, stroke)
          ..drawCircle(const Offset(8.2, 15.8), 2.6, stroke)
          ..drawCircle(const Offset(15.8, 15.8), 2.6, stroke)
          ..drawLine(const Offset(10.8, 15.5), const Offset(13.2, 15.5), stroke);

      case AppIconRole.incognitoOff:
        final hat = Path()
          ..moveTo(6.8, 10.5)
          ..lineTo(8.5, 4.8)
          ..lineTo(15.5, 4.8)
          ..lineTo(17.2, 10.5)
          ..close();
        if (selected) canvas.drawPath(hat, softFill);
        canvas
          ..drawLine(const Offset(3.5, 10.5), const Offset(20.5, 10.5), stroke)
          ..drawPath(hat, stroke)
          ..drawCircle(const Offset(8.2, 15.8), 2.6, stroke)
          ..drawCircle(const Offset(15.8, 15.8), 2.6, stroke)
          ..drawLine(const Offset(10.8, 15.5), const Offset(13.2, 15.5), stroke)
          ..drawLine(const Offset(4.5, 4.5), const Offset(19.5, 19.5), stroke);

      case AppIconRole.switchAccount:
        _drawRoundedBox(canvas, 4, 5, 12, 11.5, 2, stroke);
        canvas
          ..drawCircle(const Offset(10, 9.2), 2.1, stroke)
          ..drawPath(
            Path()
              ..moveTo(17.8, 8.8)
              ..lineTo(20, 8.8)
              ..lineTo(20, 19)
              ..lineTo(8.5, 19)
              ..lineTo(8.5, 16.8),
            stroke,
          );

      case AppIconRole.together:
        canvas
          ..drawCircle(const Offset(9.2, 8.2), 2.8, stroke)
          ..drawCircle(const Offset(15.6, 9.2), 2.2, stroke)
          ..drawPath(
            Path()
              ..moveTo(4.2, 18.8)
              ..quadraticBezierTo(4.2, 14.0, 9.2, 14.0)
              ..quadraticBezierTo(14.2, 14.0, 14.2, 18.8),
            stroke,
          )
          ..drawPath(
            Path()
              ..moveTo(15.5, 14.5)
              ..quadraticBezierTo(19.5, 14.8, 19.5, 18.8),
            stroke,
          );

      case AppIconRole.privacy:
        final shield = Path()
          ..moveTo(12, 3.8)
          ..lineTo(19, 6.8)
          ..lineTo(19, 12.2)
          ..quadraticBezierTo(19, 17.5, 12, 20.5)
          ..quadraticBezierTo(5, 17.5, 5, 12.2)
          ..lineTo(5, 6.8)
          ..close();
        if (selected) canvas.drawPath(shield, softFill);
        canvas
          ..drawPath(shield, stroke)
          ..drawLine(const Offset(12, 8.8), const Offset(12, 13.0), stroke)
          ..drawCircle(const Offset(12, 15.6), 1.0, fill);

      case AppIconRole.verified:
        final shield = Path()
          ..moveTo(12, 3.8)
          ..lineTo(19, 6.8)
          ..lineTo(19, 12.2)
          ..quadraticBezierTo(19, 17.5, 12, 20.5)
          ..quadraticBezierTo(5, 17.5, 5, 12.2)
          ..lineTo(5, 6.8)
          ..close();
        if (selected) canvas.drawPath(shield, softFill);
        canvas
          ..drawPath(shield, stroke)
          ..drawPath(
            Path()
              ..moveTo(9.0, 12.2)
              ..lineTo(11.2, 14.4)
              ..lineTo(15.4, 9.8),
            stroke,
          );

      case AppIconRole.login:
        canvas
          ..drawPath(
            Path()
              ..moveTo(11, 4.5)
              ..lineTo(18.5, 4.5)
              ..lineTo(18.5, 19.5)
              ..lineTo(11, 19.5),
            stroke,
          )
          ..drawLine(const Offset(4.5, 12), const Offset(14.8, 12), stroke)
          ..drawPath(
            Path()
              ..moveTo(11.2, 8.5)
              ..lineTo(15.0, 12)
              ..lineTo(11.2, 15.5),
            stroke,
          );

      case AppIconRole.logout:
        canvas
          ..drawPath(
            Path()
              ..moveTo(13, 4.5)
              ..lineTo(5.5, 4.5)
              ..lineTo(5.5, 19.5)
              ..lineTo(13, 19.5),
            stroke,
          )
          ..drawLine(const Offset(9.5, 12), const Offset(19.5, 12), stroke)
          ..drawPath(
            Path()
              ..moveTo(16.0, 8.5)
              ..lineTo(19.6, 12)
              ..lineTo(16.0, 15.5),
            stroke,
          );

      case AppIconRole.visibility:
        final eye = Path()
          ..moveTo(3.2, 12.0)
          ..quadraticBezierTo(12.0, 5.2, 20.8, 12.0)
          ..quadraticBezierTo(12.0, 18.8, 3.2, 12.0)
          ..close();
        if (selected) canvas.drawPath(eye, softFill);
        canvas
          ..drawPath(eye, stroke)
          ..drawCircle(const Offset(12, 12), 2.8, selected ? fill : stroke);

      case AppIconRole.visibilityOff:
        final eye = Path()
          ..moveTo(3.2, 12.0)
          ..quadraticBezierTo(12.0, 5.2, 20.8, 12.0)
          ..quadraticBezierTo(12.0, 18.8, 3.2, 12.0)
          ..close();
        if (selected) canvas.drawPath(eye, softFill);
        canvas
          ..drawPath(eye, stroke)
          ..drawCircle(const Offset(12, 12), 2.8, stroke)
          ..drawLine(const Offset(4.5, 4.5), const Offset(19.5, 19.5), stroke);

      case AppIconRole.cookie:
        canvas
          ..drawArc(
            const Rect.fromLTWH(4.2, 4.2, 15.6, 15.6),
            0.35,
            math.pi * 1.55,
            false,
            stroke,
          )
          ..drawArc(
            const Rect.fromLTWH(13.2, 5.2, 6.0, 6.0),
            math.pi * 0.65,
            math.pi * 0.85,
            false,
            stroke,
          )
          ..drawCircle(const Offset(9.5, 9.2), 1.1, fill)
          ..drawCircle(const Offset(10.5, 14.8), 1.1, fill)
          ..drawCircle(const Offset(14.8, 13.8), 1.0, fill);

      case AppIconRole.password:
        _drawRoundedBox(canvas, 3.6, 7.2, 16.8, 9.6, 2.2, stroke);
        canvas
          ..drawCircle(const Offset(8.0, 12), 1.25, fill)
          ..drawCircle(const Offset(12.0, 12), 1.25, fill)
          ..drawCircle(const Offset(16.0, 12), 1.25, fill);

      case AppIconRole.recommend:
        final needle = Path()
          ..moveTo(15.4, 8.6)
          ..lineTo(13.3, 13.3)
          ..lineTo(8.6, 15.4)
          ..lineTo(10.7, 10.7)
          ..close();
        canvas
          ..drawCircle(const Offset(12, 12), 8.2, stroke)
          ..drawPath(needle, selected ? fill : stroke);

      case AppIconRole.hot:
        final flame = Path()
          ..moveTo(12.2, 3.8)
          ..quadraticBezierTo(18.5, 9.5, 17.5, 14.5)
          ..quadraticBezierTo(16.5, 19.5, 12.0, 19.8)
          ..quadraticBezierTo(7.2, 19.5, 6.5, 14.5)
          ..quadraticBezierTo(6.0, 11.0, 9.5, 7.8)
          ..quadraticBezierTo(9.8, 10.2, 11.4, 10.4)
          ..quadraticBezierTo(11.6, 7.0, 12.2, 3.8)
          ..close();
        canvas.drawPath(flame, selected ? fill : stroke);

      case AppIconRole.live:
        canvas
          ..drawCircle(const Offset(12, 12), 2.1, fill)
          ..drawArc(
            const Rect.fromLTWH(7.4, 7.4, 9.2, 9.2),
            math.pi * 0.72,
            math.pi * 0.56,
            false,
            stroke,
          )
          ..drawArc(
            const Rect.fromLTWH(7.4, 7.4, 9.2, 9.2),
            -math.pi * 0.28,
            math.pi * 0.56,
            false,
            stroke,
          )
          ..drawArc(
            const Rect.fromLTWH(4.2, 4.2, 15.6, 15.6),
            math.pi * 0.72,
            math.pi * 0.56,
            false,
            stroke,
          )
          ..drawArc(
            const Rect.fromLTWH(4.2, 4.2, 15.6, 15.6),
            -math.pi * 0.28,
            math.pi * 0.56,
            false,
            stroke,
          );

      case AppIconRole.video:
        if (selected) _drawRoundedBox(canvas, 3.5, 5.2, 17, 12.2, 2, softFill);
        _drawRoundedBox(canvas, 3.5, 5.2, 17, 12.2, 2, stroke);
        final tri = Path()
          ..moveTo(10.2, 8.8)
          ..lineTo(15.2, 11.3)
          ..lineTo(10.2, 13.8)
          ..close();
        canvas
          ..drawLine(const Offset(8.0, 20.0), const Offset(16.0, 20.0), stroke)
          ..drawPath(tri, selected ? fill : stroke);

      case AppIconRole.play:
        if (selected) canvas.drawCircle(const Offset(12, 12), 8.2, softFill);
        canvas
          ..drawCircle(const Offset(12, 12), 8.2, stroke)
          ..drawPath(
            Path()
              ..moveTo(10.2, 8.4)
              ..lineTo(16.0, 12.0)
              ..lineTo(10.2, 15.6)
              ..close(),
            fill,
          );

      case AppIconRole.pause:
        if (selected) canvas.drawCircle(const Offset(12, 12), 8.2, softFill);
        canvas
          ..drawCircle(const Offset(12, 12), 8.2, stroke)
          ..drawLine(const Offset(10.0, 8.6), const Offset(10.0, 15.4), stroke)
          ..drawLine(const Offset(14.0, 8.6), const Offset(14.0, 15.4), stroke);

      case AppIconRole.stop:
        if (selected) canvas.drawCircle(const Offset(12, 12), 8.2, softFill);
        canvas.drawCircle(const Offset(12, 12), 8.2, stroke);
        _drawRoundedBox(canvas, 8.8, 8.8, 6.4, 6.4, 1.4, fill);

      case AppIconRole.skipNext:
        canvas
          ..drawPath(
            Path()
              ..moveTo(6.2, 7.0)
              ..lineTo(14.0, 12.0)
              ..lineTo(6.2, 17.0)
              ..close(),
            fill,
          )
          ..drawLine(const Offset(17.2, 7.2), const Offset(17.2, 16.8), stroke);

      case AppIconRole.skipPrev:
        canvas
          ..drawLine(const Offset(6.8, 7.2), const Offset(6.8, 16.8), stroke)
          ..drawPath(
            Path()
              ..moveTo(17.8, 7.0)
              ..lineTo(10.0, 12.0)
              ..lineTo(17.8, 17.0)
              ..close(),
            fill,
          );

      case AppIconRole.repeat:
        if (selected) _drawRoundedBox(canvas, 3.6, 4.4, 16.8, 15.2, 2.4, softFill);
        canvas
          ..drawPath(
            Path()
              ..moveTo(5.2, 10.5)
              ..lineTo(5.2, 8.2)
              ..lineTo(18.5, 8.2),
            stroke,
          )
          ..drawPath(
            Path()
              ..moveTo(15.5, 5.5)
              ..lineTo(18.8, 8.2)
              ..lineTo(15.5, 10.9),
            stroke,
          )
          ..drawPath(
            Path()
              ..moveTo(18.8, 13.5)
              ..lineTo(18.8, 15.8)
              ..lineTo(5.5, 15.8),
            stroke,
          )
          ..drawPath(
            Path()
              ..moveTo(8.5, 13.1)
              ..lineTo(5.2, 15.8)
              ..lineTo(8.5, 18.5),
            stroke,
          );

      case AppIconRole.danmaku:
        if (selected) _drawRoundedBox(canvas, 3.6, 5.0, 16.8, 14.0, 2.4, softFill);
        _drawRoundedBox(canvas, 3.6, 5.0, 16.8, 14.0, 2.4, stroke);
        canvas
          ..drawLine(const Offset(6.4, 9.2), const Offset(13.0, 9.2), stroke)
          ..drawLine(const Offset(15.4, 9.2), const Offset(17.6, 9.2), stroke)
          ..drawLine(const Offset(6.4, 12.6), const Offset(9.2, 12.6), stroke)
          ..drawLine(const Offset(11.6, 12.6), const Offset(17.6, 12.6), stroke)
          ..drawLine(const Offset(8.2, 15.8), const Offset(15.0, 15.8), stroke);

      case AppIconRole.danmakuOff:
        if (selected) _drawRoundedBox(canvas, 3.6, 5.0, 16.8, 14.0, 2.4, softFill);
        _drawRoundedBox(canvas, 3.6, 5.0, 16.8, 14.0, 2.4, stroke);
        canvas
          ..drawLine(const Offset(6.4, 9.2), const Offset(13.0, 9.2), stroke)
          ..drawLine(const Offset(11.6, 12.6), const Offset(17.6, 12.6), stroke)
          ..drawLine(const Offset(4.5, 4.5), const Offset(19.5, 19.5), stroke);

      case AppIconRole.subtitles:
        if (selected) _drawRoundedBox(canvas, 3.5, 5.5, 17, 13, 2, softFill);
        _drawRoundedBox(canvas, 3.5, 5.5, 17, 13, 2, stroke);
        canvas
          ..drawLine(const Offset(6.5, 12.5), const Offset(11.8, 12.5), stroke)
          ..drawLine(const Offset(13.8, 12.5), const Offset(17.5, 12.5), stroke)
          ..drawLine(const Offset(6.5, 15.5), const Offset(15.2, 15.5), stroke);

      case AppIconRole.subtitleOff:
        if (selected) _drawRoundedBox(canvas, 3.5, 5.5, 17, 13, 2, softFill);
        _drawRoundedBox(canvas, 3.5, 5.5, 17, 13, 2, stroke);
        canvas
          ..drawLine(const Offset(6.5, 12.5), const Offset(11.8, 12.5), stroke)
          ..drawLine(const Offset(13.8, 12.5), const Offset(17.5, 12.5), stroke)
          ..drawLine(const Offset(4.5, 4.5), const Offset(19.5, 19.5), stroke);

      case AppIconRole.hdQuality:
        if (selected) _drawRoundedBox(canvas, 3.6, 5.8, 16.8, 12.4, 2.2, softFill);
        _drawRoundedBox(canvas, 3.6, 5.8, 16.8, 12.4, 2.2, stroke);
        canvas
          ..drawLine(const Offset(7.2, 9.0), const Offset(7.2, 15.0), stroke)
          ..drawLine(const Offset(10.8, 9.0), const Offset(10.8, 15.0), stroke)
          ..drawLine(const Offset(7.2, 12.0), const Offset(10.8, 12.0), stroke)
          ..drawPath(
            Path()
              ..moveTo(13.4, 9.0)
              ..lineTo(15.2, 9.0)
              ..quadraticBezierTo(17.5, 9.0, 17.5, 12.0)
              ..quadraticBezierTo(17.5, 15.0, 15.2, 15.0)
              ..lineTo(13.4, 15.0)
              ..close(),
            stroke,
          );

      case AppIconRole.experiment:
        canvas
          ..drawPath(
            Path()
              ..moveTo(9.5, 4.2)
              ..lineTo(14.5, 4.2)
              ..moveTo(10.2, 4.2)
              ..lineTo(10.2, 9.6)
              ..lineTo(5.2, 18.2)
              ..quadraticBezierTo(4.7, 19.5, 6.2, 19.5)
              ..lineTo(17.8, 19.5)
              ..quadraticBezierTo(19.3, 19.5, 18.8, 18.2)
              ..lineTo(13.8, 9.6)
              ..lineTo(13.8, 4.2),
            stroke,
          )
          ..drawLine(
            const Offset(7.2, 15.2),
            const Offset(16.8, 15.2),
            stroke,
          );

      case AppIconRole.extension:
        _drawRoundedBox(canvas, 4.2, 10.0, 7.2, 7.2, 1.4, stroke);
        _drawRoundedBox(canvas, 12.6, 10.0, 7.2, 7.2, 1.4, stroke);
        _drawRoundedBox(canvas, 8.4, 4.2, 7.2, 6.0, 1.4, softFill);
        _drawRoundedBox(canvas, 8.4, 4.2, 7.2, 6.0, 1.4, stroke);

      case AppIconRole.webdav:
        _drawRoundedBox(canvas, 5.0, 4.6, 14.0, 4.4, 1.4, stroke);
        _drawRoundedBox(canvas, 5.0, 10.0, 14.0, 4.4, 1.4, stroke);
        _drawRoundedBox(canvas, 5.0, 15.4, 14.0, 4.4, 1.4, stroke);
        canvas
          ..drawCircle(const Offset(8.0, 6.8), 0.9, fill)
          ..drawCircle(const Offset(8.0, 12.2), 0.9, fill)
          ..drawCircle(const Offset(8.0, 17.6), 0.9, fill);

      case AppIconRole.cloud:
        canvas.drawPath(
          Path()
            ..moveTo(7.5, 17.5)
            ..lineTo(17.0, 17.5)
            ..arcToPoint(
              const Offset(17.5, 10.6),
              radius: const Radius.circular(3.5),
              clockwise: false,
            )
            ..arcToPoint(
              const Offset(8.2, 9.8),
              radius: const Radius.circular(4.8),
              clockwise: false,
            )
            ..arcToPoint(
              const Offset(7.5, 17.5),
              radius: const Radius.circular(3.8),
              clockwise: false,
            )
            ..close(),
          stroke,
        );

      case AppIconRole.about:
        if (selected) canvas.drawCircle(const Offset(12, 12), 8.2, softFill);
        canvas
          ..drawCircle(const Offset(12, 12), 8.2, stroke)
          ..drawCircle(const Offset(12, 8.2), 1.1, fill)
          ..drawLine(const Offset(12, 11.2), const Offset(12, 16.5), stroke);

      case AppIconRole.help:
        if (selected) canvas.drawCircle(const Offset(12, 12), 8.2, softFill);
        canvas
          ..drawCircle(const Offset(12, 12), 8.2, stroke)
          ..drawArc(
            const Rect.fromLTWH(9.2, 7.6, 5.6, 4.6),
            math.pi,
            math.pi * 1.25,
            false,
            stroke,
          )
          ..drawLine(const Offset(12, 12.5), const Offset(12, 14.0), stroke)
          ..drawCircle(const Offset(12, 16.6), 1.0, fill);

      case AppIconRole.warning:
        final tri = Path()
          ..moveTo(12, 4.2)
          ..lineTo(20.2, 18.8)
          ..lineTo(3.8, 18.8)
          ..close();
        if (selected) canvas.drawPath(tri, softFill);
        canvas
          ..drawPath(tri, stroke)
          ..drawLine(const Offset(12, 9.6), const Offset(12, 14.0), stroke)
          ..drawCircle(const Offset(12, 16.5), 1.0, fill);

      case AppIconRole.error:
        if (selected) canvas.drawCircle(const Offset(12, 12), 8.2, softFill);
        canvas
          ..drawCircle(const Offset(12, 12), 8.2, stroke)
          ..drawLine(const Offset(12, 7.8), const Offset(12, 13.0), stroke)
          ..drawCircle(const Offset(12, 16.0), 1.0, fill);

      case AppIconRole.systemUpdate:
        _drawRoundedBox(canvas, 5.2, 3.8, 13.6, 16.4, 2.2, stroke);
        canvas
          ..drawLine(const Offset(12, 7.6), const Offset(12, 14.6), stroke)
          ..drawPath(
            Path()
              ..moveTo(9.0, 11.8)
              ..lineTo(12, 14.8)
              ..lineTo(15.0, 11.8),
            stroke,
          );

      case AppIconRole.clean:
        canvas
          ..drawLine(const Offset(16.2, 4.2), const Offset(12.2, 10.6), stroke)
          ..drawPath(
            Path()
              ..moveTo(7.4, 10.8)
              ..lineTo(16.2, 10.8)
              ..lineTo(17.6, 19.0)
              ..lineTo(5.8, 19.0)
              ..close(),
            stroke,
          )
          ..drawLine(const Offset(9.8, 15.0), const Offset(9.5, 18.8), stroke)
          ..drawLine(const Offset(13.6, 15.0), const Offset(14.0, 18.8), stroke);

      case AppIconRole.lock:
        if (selected) _drawRoundedBox(canvas, 5.2, 10.5, 13.6, 9.0, 2.0, softFill);
        _drawRoundedBox(canvas, 5.2, 10.5, 13.6, 9.0, 2.0, stroke);
        canvas
          ..drawCircle(const Offset(12, 15.0), 1.15, fill)
          ..drawArc(
            const Rect.fromLTWH(8.0, 4.8, 8.0, 8.0),
            math.pi,
            math.pi,
            false,
            stroke,
          );

      case AppIconRole.unlock:
        if (selected) _drawRoundedBox(canvas, 5.2, 10.5, 13.6, 9.0, 2.0, softFill);
        _drawRoundedBox(canvas, 5.2, 10.5, 13.6, 9.0, 2.0, stroke);
        canvas
          ..drawCircle(const Offset(12, 15.0), 1.15, fill)
          ..drawPath(
            Path()
              ..moveTo(8.2, 10.5)
              ..lineTo(8.2, 7.5)
              ..arcToPoint(
                const Offset(15.6, 7.2),
                radius: const Radius.circular(3.8),
              ),
            stroke,
          );

      case AppIconRole.block:
        canvas
          ..drawCircle(const Offset(12, 12), 8.2, stroke)
          ..drawLine(const Offset(6.5, 6.5), const Offset(17.5, 17.5), stroke);

      case AppIconRole.speed:
        canvas
          ..drawArc(
            const Rect.fromLTWH(4.0, 5.2, 16.0, 15.0),
            math.pi * 0.85,
            math.pi * 1.3,
            false,
            stroke,
          )
          ..drawLine(const Offset(12, 14), const Offset(16.2, 9.8), stroke)
          ..drawCircle(const Offset(12, 14), 1.3, fill);

      case AppIconRole.speaker:
        canvas
          ..drawPath(
            Path()
              ..moveTo(4.5, 9.5)
              ..lineTo(8.2, 9.5)
              ..lineTo(13.0, 5.5)
              ..lineTo(13.0, 18.5)
              ..lineTo(8.2, 14.5)
              ..lineTo(4.5, 14.5)
              ..close(),
            stroke,
          )
          ..drawArc(
            const Rect.fromLTWH(14.5, 8.5, 3.8, 7.0),
            -math.pi / 3,
            math.pi * 2 / 3,
            false,
            stroke,
          )
          ..drawArc(
            const Rect.fromLTWH(16.2, 6.2, 4.5, 11.6),
            -math.pi / 3,
            math.pi * 2 / 3,
            false,
            stroke,
          );

      case AppIconRole.speakerGroup:
        _drawRoundedBox(canvas, 6.4, 4.0, 11.2, 16.0, 2.0, stroke);
        canvas
          ..drawCircle(const Offset(12, 8.2), 1.4, stroke)
          ..drawCircle(const Offset(12, 14.5), 3.0, stroke);

      case AppIconRole.volumeLow:
        canvas
          ..drawPath(
            Path()
              ..moveTo(5.5, 9.5)
              ..lineTo(9.2, 9.5)
              ..lineTo(14.0, 5.5)
              ..lineTo(14.0, 18.5)
              ..lineTo(9.2, 14.5)
              ..lineTo(5.5, 14.5)
              ..close(),
            stroke,
          )
          ..drawArc(
            const Rect.fromLTWH(15.5, 8.8, 3.6, 6.4),
            -math.pi / 3,
            math.pi * 2 / 3,
            false,
            stroke,
          );

      case AppIconRole.volumeOff:
        canvas
          ..drawPath(
            Path()
              ..moveTo(4.5, 9.5)
              ..lineTo(8.2, 9.5)
              ..lineTo(13.0, 5.5)
              ..lineTo(13.0, 18.5)
              ..lineTo(8.2, 14.5)
              ..lineTo(4.5, 14.5)
              ..close(),
            stroke,
          )
          ..drawLine(const Offset(16.0, 9.5), const Offset(20.0, 14.5), stroke)
          ..drawLine(const Offset(20.0, 9.5), const Offset(16.0, 14.5), stroke);

      case AppIconRole.headphones:
        canvas
          ..drawArc(
            const Rect.fromLTWH(4.6, 4.8, 14.8, 14.4),
            math.pi,
            math.pi,
            false,
            stroke,
          )
          ..drawRRect(
            RRect.fromRectAndRadius(
              const Rect.fromLTWH(4.2, 12.2, 3.2, 6.2),
              const Radius.circular(1.4),
            ),
            stroke,
          )
          ..drawRRect(
            RRect.fromRectAndRadius(
              const Rect.fromLTWH(16.6, 12.2, 3.2, 6.2),
              const Radius.circular(1.4),
            ),
            stroke,
          );

      case AppIconRole.music:
        canvas
          ..drawPath(
            Path()
              ..moveTo(9.0, 16.0)
              ..lineTo(9.0, 6.2)
              ..lineTo(18.5, 4.8)
              ..lineTo(18.5, 14.2),
            stroke,
          )
          ..drawCircle(const Offset(6.8, 16.8), 2.3, stroke)
          ..drawCircle(const Offset(16.3, 15.0), 2.3, stroke);

      case AppIconRole.soundbar:
        canvas
          ..drawLine(const Offset(5.5, 9.5), const Offset(5.5, 14.5), stroke)
          ..drawLine(const Offset(9.8, 6.0), const Offset(9.8, 18.0), stroke)
          ..drawLine(const Offset(14.2, 4.8), const Offset(14.2, 19.2), stroke)
          ..drawLine(const Offset(18.5, 8.5), const Offset(18.5, 15.5), stroke);

      case AppIconRole.cast:
        canvas
          ..drawPath(
            Path()
              ..moveTo(4.0, 9.0)
              ..lineTo(4.0, 6.2)
              ..quadraticBezierTo(4.0, 5.0, 5.2, 5.0)
              ..lineTo(18.8, 5.0)
              ..quadraticBezierTo(20.0, 5.0, 20.0, 6.2)
              ..lineTo(20.0, 17.8)
              ..quadraticBezierTo(20.0, 19.0, 18.8, 19.0)
              ..lineTo(14.2, 19.0),
            stroke,
          )
          ..drawArc(
            const Rect.fromLTWH(-0.8, 11.2, 12.5, 12.5),
            -math.pi / 2,
            math.pi / 2,
            false,
            stroke,
          )
          ..drawArc(
            const Rect.fromLTWH(1.5, 13.8, 7.6, 7.6),
            -math.pi / 2,
            math.pi / 2,
            false,
            stroke,
          )
          ..drawCircle(const Offset(4.8, 17.8), 1.2, fill);

      case AppIconRole.screen:
        _drawRoundedBox(canvas, 3.6, 5.2, 16.8, 13.6, 2.0, stroke);
        canvas
          ..drawPath(
            Path()
              ..moveTo(6.8, 11.2)
              ..lineTo(6.8, 8.2)
              ..lineTo(9.8, 8.2),
            stroke,
          )
          ..drawPath(
            Path()
              ..moveTo(14.2, 15.8)
              ..lineTo(17.2, 15.8)
              ..lineTo(17.2, 12.8),
            stroke,
          );

      case AppIconRole.expandFull:
        canvas
          ..drawLine(const Offset(5.2, 5.2), const Offset(10.0, 10.0), stroke)
          ..drawPath(
            Path()
              ..moveTo(5.0, 9.5)
              ..lineTo(5.0, 5.0)
              ..lineTo(9.5, 5.0),
            stroke,
          )
          ..drawLine(const Offset(18.8, 18.8), const Offset(14.0, 14.0), stroke)
          ..drawPath(
            Path()
              ..moveTo(19.0, 14.5)
              ..lineTo(19.0, 19.0)
              ..lineTo(14.5, 19.0),
            stroke,
          );

      case AppIconRole.compress:
        canvas
          ..drawPath(
            Path()
              ..moveTo(4.8, 9.6)
              ..lineTo(9.6, 9.6)
              ..lineTo(9.6, 4.8)
              ..moveTo(4.8, 4.8)
              ..lineTo(9.4, 9.4),
            stroke,
          )
          ..drawPath(
            Path()
              ..moveTo(19.2, 14.4)
              ..lineTo(14.4, 14.4)
              ..lineTo(14.4, 19.2)
              ..moveTo(19.2, 19.2)
              ..lineTo(14.6, 14.6),
            stroke,
          );

      case AppIconRole.fullscreenExit:
        for (final p in const [
          [4.5, 9.2, 9.2, 9.2, 9.2, 4.5],
          [19.5, 9.2, 14.8, 9.2, 14.8, 4.5],
          [4.5, 14.8, 9.2, 14.8, 9.2, 19.5],
          [19.5, 14.8, 14.8, 14.8, 14.8, 19.5],
        ]) {
          canvas.drawPath(
            Path()
              ..moveTo(p[0], p[1])
              ..lineTo(p[2], p[3])
              ..lineTo(p[4], p[5]),
            stroke,
          );
        }

      case AppIconRole.rotateScreen:
        _drawRoundedBox(canvas, 7.0, 6.8, 10.0, 10.4, 1.8, stroke);
        canvas
          ..drawArc(
            const Rect.fromLTWH(3.6, 3.6, 16.8, 16.8),
            math.pi * 0.65,
            math.pi * 0.68,
            false,
            stroke,
          )
          ..drawArc(
            const Rect.fromLTWH(3.6, 3.6, 16.8, 16.8),
            -math.pi * 0.35,
            math.pi * 0.68,
            false,
            stroke,
          );

      case AppIconRole.history:
        canvas
          ..drawArc(
            const Rect.fromLTWH(4.2, 4.2, 15.6, 15.6),
            math.pi * 0.2,
            math.pi * 1.62,
            false,
            stroke,
          )
          ..drawPath(
            Path()
              ..moveTo(4.0, 8.2)
              ..lineTo(4.5, 4.4)
              ..lineTo(8.2, 5.2),
            stroke,
          )
          ..drawPath(
            Path()
              ..moveTo(12, 8.0)
              ..lineTo(12, 12.2)
              ..lineTo(15.0, 14.0),
            stroke,
          );

      case AppIconRole.later:
        if (selected) canvas.drawCircle(const Offset(12, 12), 8.2, softFill);
        canvas
          ..drawCircle(const Offset(12, 12), 8.2, stroke)
          ..drawPath(
            Path()
              ..moveTo(12, 7.6)
              ..lineTo(12, 12.2)
              ..lineTo(16.0, 12.2),
            stroke,
          );

      case AppIconRole.timer:
        if (selected) canvas.drawCircle(const Offset(12, 13.0), 7.2, softFill);
        canvas
          ..drawLine(const Offset(9.5, 3.8), const Offset(14.5, 3.8), stroke)
          ..drawCircle(const Offset(12, 13.0), 7.2, stroke)
          ..drawLine(const Offset(12, 13.0), const Offset(15.2, 9.8), stroke);

      case AppIconRole.sleep:
        final moon = Path()
          ..moveTo(14.8, 4.5)
          ..arcToPoint(
            const Offset(19.2, 15.4),
            radius: const Radius.circular(7.2),
            clockwise: false,
          )
          ..arcToPoint(
            const Offset(14.8, 4.5),
            radius: const Radius.circular(8.0),
            largeArc: true,
          )
          ..close();
        canvas
          ..drawPath(moon, selected ? fill : stroke)
          ..drawPath(
            Path()
              ..moveTo(14.5, 6.2)
              ..lineTo(18.5, 6.2)
              ..lineTo(14.5, 10.2)
              ..lineTo(18.5, 10.2),
            stroke,
          );

      case AppIconRole.favorite:
        _drawPolyStar5(
          canvas,
          const Offset(12, 12),
          8.5,
          3.9,
          selected ? fill : stroke,
        );

      case AppIconRole.heart:
        final heart = Path()
          ..moveTo(12, 19.2)
          ..cubicTo(6.2, 15.2, 4.0, 11.4, 4.0, 8.4)
          ..arcToPoint(
            const Offset(12, 7.4),
            radius: const Radius.circular(4.2),
          )
          ..arcToPoint(
            const Offset(20.0, 8.4),
            radius: const Radius.circular(4.2),
          )
          ..cubicTo(20.0, 11.4, 17.8, 15.2, 12, 19.2)
          ..close();
        canvas.drawPath(heart, selected ? fill : stroke);

      case AppIconRole.thumbUp:
        _drawRoundedBox(canvas, 4.0, 10.2, 3.5, 9.2, 1.0, stroke);
        canvas.drawPath(
          Path()
            ..moveTo(8.5, 10.4)
            ..lineTo(11.6, 4.6)
            ..quadraticBezierTo(13.8, 4.6, 13.4, 9.2)
            ..lineTo(18.0, 9.2)
            ..quadraticBezierTo(19.8, 9.4, 19.4, 11.5)
            ..lineTo(18.4, 17.8)
            ..quadraticBezierTo(18.0, 19.4, 16.0, 19.4)
            ..lineTo(8.5, 19.4)
            ..close(),
          selected ? fill : stroke,
        );

      case AppIconRole.thumbDown:
        _drawRoundedBox(canvas, 16.5, 4.6, 3.5, 9.2, 1.0, stroke);
        canvas.drawPath(
          Path()
            ..moveTo(15.5, 13.6)
            ..lineTo(12.4, 19.4)
            ..quadraticBezierTo(10.2, 19.4, 10.6, 14.8)
            ..lineTo(6.0, 14.8)
            ..quadraticBezierTo(4.2, 14.6, 4.6, 12.5)
            ..lineTo(5.6, 6.2)
            ..quadraticBezierTo(6.0, 4.6, 8.0, 4.6)
            ..lineTo(15.5, 4.6)
            ..close(),
          selected ? fill : stroke,
        );

      case AppIconRole.subscription:
        if (selected) _drawRoundedBox(canvas, 4, 8.5, 16, 11.0, 2.0, softFill);
        _drawRoundedBox(canvas, 4, 8.5, 16, 11.0, 2.0, stroke);
        canvas
          ..drawLine(const Offset(6.5, 6.0), const Offset(17.5, 6.0), stroke)
          ..drawLine(const Offset(9.0, 3.8), const Offset(15.0, 3.8), stroke);

      case AppIconRole.download:
        if (selected) _drawRoundedBox(canvas, 4.5, 15.8, 15.0, 3.4, 1.0, softFill);
        canvas
          ..drawLine(const Offset(12, 4.5), const Offset(12, 15.2), stroke)
          ..drawPath(
            Path()
              ..moveTo(8.2, 11.5)
              ..lineTo(12, 15.5)
              ..lineTo(15.8, 11.5),
            stroke,
          )
          ..drawPath(
            Path()
              ..moveTo(4.5, 15.8)
              ..lineTo(4.5, 19.2)
              ..lineTo(19.5, 19.2)
              ..lineTo(19.5, 15.8),
            stroke,
          );

      case AppIconRole.upload:
        if (selected) _drawRoundedBox(canvas, 4.5, 15.8, 15.0, 3.4, 1.0, softFill);
        canvas
          ..drawLine(const Offset(12, 15.5), const Offset(12, 5.2), stroke)
          ..drawPath(
            Path()
              ..moveTo(8.2, 8.8)
              ..lineTo(12, 4.8)
              ..lineTo(15.8, 8.8),
            stroke,
          )
          ..drawPath(
            Path()
              ..moveTo(4.5, 15.8)
              ..lineTo(4.5, 19.2)
              ..lineTo(19.5, 19.2)
              ..lineTo(19.5, 15.8),
            stroke,
          );

      case AppIconRole.share:
        if (selected) _drawRoundedBox(canvas, 4.5, 8.5, 15, 11.0, 2, softFill);
        _drawRoundedBox(canvas, 4.5, 8.5, 15, 11.0, 2, stroke);
        canvas
          ..drawLine(const Offset(12, 13.5), const Offset(12, 4.5), stroke)
          ..drawPath(
            Path()
              ..moveTo(8.8, 7.5)
              ..lineTo(12, 4.2)
              ..lineTo(15.2, 7.5),
            stroke,
          );

      case AppIconRole.openExternal:
        canvas
          ..drawPath(
            Path()
              ..moveTo(13.5, 4.5)
              ..lineTo(19.5, 4.5)
              ..lineTo(19.5, 10.5)
              ..moveTo(11.2, 12.8)
              ..lineTo(19.2, 4.8),
            stroke,
          )
          ..drawPath(
            Path()
              ..moveTo(11.0, 6.2)
              ..lineTo(6.2, 6.2)
              ..quadraticBezierTo(4.8, 6.2, 4.8, 7.6)
              ..lineTo(4.8, 17.8)
              ..quadraticBezierTo(4.8, 19.2, 6.2, 19.2)
              ..lineTo(16.4, 19.2)
              ..quadraticBezierTo(17.8, 19.2, 17.8, 17.8)
              ..lineTo(17.8, 13.0),
            stroke,
          );

      case AppIconRole.folder:
        final folder = Path()
          ..moveTo(3.8, 6.8)
          ..quadraticBezierTo(3.8, 5.5, 5.2, 5.5)
          ..lineTo(9.8, 5.5)
          ..lineTo(11.6, 7.5)
          ..lineTo(18.8, 7.5)
          ..quadraticBezierTo(20.2, 7.5, 20.2, 8.9)
          ..lineTo(20.2, 17.8)
          ..quadraticBezierTo(20.2, 19.0, 18.8, 19.0)
          ..lineTo(5.2, 19.0)
          ..quadraticBezierTo(3.8, 19.0, 3.8, 17.8)
          ..close();
        if (selected) canvas.drawPath(folder, softFill);
        canvas.drawPath(folder, stroke);

      case AppIconRole.archive:
        _drawRoundedBox(canvas, 3.8, 4.8, 16.4, 4.0, 1.2, stroke);
        _drawRoundedBox(canvas, 5.0, 8.8, 14.0, 10.4, 1.8, stroke);
        canvas.drawLine(const Offset(9.5, 12.6), const Offset(14.5, 12.6), stroke);

      case AppIconRole.bookmark:
        canvas.drawPath(
          Path()
            ..moveTo(6.5, 4.5)
            ..lineTo(17.5, 4.5)
            ..lineTo(17.5, 19.8)
            ..lineTo(12.0, 15.8)
            ..lineTo(6.5, 19.8)
            ..close(),
          selected ? fill : stroke,
        );

      case AppIconRole.pin:
        canvas
          ..drawPath(
            Path()
              ..moveTo(8.5, 4.6)
              ..lineTo(15.5, 4.6)
              ..lineTo(14.5, 11.2)
              ..lineTo(17.6, 13.8)
              ..lineTo(6.4, 13.8)
              ..lineTo(9.5, 11.2)
              ..close(),
            selected ? fill : stroke,
          )
          ..drawLine(const Offset(12, 13.8), const Offset(12, 19.8), stroke);

      case AppIconRole.tag:
        canvas
          ..drawLine(const Offset(9.5, 4.5), const Offset(7.5, 19.5), stroke)
          ..drawLine(const Offset(16.5, 4.5), const Offset(14.5, 19.5), stroke)
          ..drawLine(const Offset(4.5, 9.2), const Offset(19.5, 9.2), stroke)
          ..drawLine(const Offset(4.0, 14.8), const Offset(19.0, 14.8), stroke);

      case AppIconRole.aiAgent:
        if (selected) _drawStar4(canvas, const Offset(10.5, 11.5), 6.2, softFill);
        _drawStar4(canvas, const Offset(10.5, 11.5), 6.2, stroke);
        _drawStar4(canvas, const Offset(17.8, 6.2), 2.5, fill);
        _drawStar4(canvas, const Offset(17.5, 17.5), 2.0, fill);

      case AppIconRole.sparkle:
        if (selected) _drawStar4(canvas, const Offset(16.8, 6.8), 4.6, softFill);
        canvas.drawLine(const Offset(5.2, 18.8), const Offset(15.2, 8.8), stroke);
        _drawStar4(canvas, const Offset(16.8, 6.8), 3.6, fill);
        _drawStar4(canvas, const Offset(7.5, 6.5), 1.8, fill);

      case AppIconRole.robot:
        _drawRoundedBox(canvas, 4.5, 7.2, 15, 11.8, 2.4, selected ? softFill : stroke);
        _drawRoundedBox(canvas, 4.5, 7.2, 15, 11.8, 2.4, stroke);
        canvas
          ..drawLine(const Offset(12, 4.2), const Offset(12, 7.2), stroke)
          ..drawCircle(const Offset(9.2, 12.2), 1.25, fill)
          ..drawCircle(const Offset(14.8, 12.2), 1.25, fill)
          ..drawLine(const Offset(9.5, 15.8), const Offset(14.5, 15.8), stroke);

      case AppIconRole.workshop:
        if (selected) _drawRoundedBox(canvas, 4.5, 9.5, 15, 10.0, 1.8, softFill);
        _drawRoundedBox(canvas, 4.5, 9.5, 15, 10.0, 1.8, stroke);
        final roof = Path()
          ..moveTo(3.5, 9.5)
          ..lineTo(5.5, 4.8)
          ..lineTo(18.5, 4.8)
          ..lineTo(20.5, 9.5)
          ..close();
        if (selected) canvas.drawPath(roof, softFill);
        canvas.drawPath(roof, stroke);

      case AppIconRole.mall:
        if (selected) _drawRoundedBox(canvas, 5.2, 8.2, 13.6, 11.3, 1.8, softFill);
        _drawRoundedBox(canvas, 5.2, 8.2, 13.6, 11.3, 1.8, stroke);
        canvas.drawArc(
          const Rect.fromLTWH(8.8, 4.4, 6.4, 6.0),
          math.pi,
          math.pi,
          false,
          stroke,
        );

      case AppIconRole.cart:
        final basket = Path()
          ..moveTo(6.2, 8.2)
          ..lineTo(19.8, 8.2)
          ..lineTo(18.0, 14.8)
          ..lineTo(8.4, 14.8)
          ..close();
        if (selected) canvas.drawPath(basket, softFill);
        canvas
          ..drawPath(
            Path()
              ..moveTo(3.5, 5.2)
              ..lineTo(6.2, 5.2)
              ..lineTo(8.4, 14.8)
              ..lineTo(18.0, 14.8)
              ..lineTo(19.8, 8.2)
              ..lineTo(7.0, 8.2),
            stroke,
          )
          ..drawCircle(const Offset(9.5, 18.2), 1.4, fill)
          ..drawCircle(const Offset(17.0, 18.2), 1.4, fill);

      case AppIconRole.gift:
        _drawRoundedBox(canvas, 4.6, 9.0, 14.8, 10.4, 1.8, stroke);
        _drawRoundedBox(canvas, 3.8, 6.5, 16.4, 3.2, 1.0, softFill);
        _drawRoundedBox(canvas, 3.8, 6.5, 16.4, 3.2, 1.0, stroke);
        canvas.drawLine(const Offset(12, 6.5), const Offset(12, 19.4), stroke);

      case AppIconRole.ticket:
        _drawRoundedBox(canvas, 3.8, 6.8, 16.4, 10.4, 1.8, stroke);
        canvas
          ..drawLine(const Offset(9.5, 7.2), const Offset(9.5, 10.2), stroke)
          ..drawLine(const Offset(9.5, 13.8), const Offset(9.5, 16.8), stroke);

      case AppIconRole.shipping:
        _drawRoundedBox(canvas, 3.5, 6.5, 11.2, 9.5, 1.6, stroke);
        canvas
          ..drawPath(
            Path()
              ..moveTo(14.7, 9.2)
              ..lineTo(18.5, 9.2)
              ..lineTo(20.5, 12.2)
              ..lineTo(20.5, 16.0)
              ..lineTo(14.7, 16.0)
              ..close(),
            stroke,
          )
          ..drawCircle(const Offset(7.5, 17.5), 1.8, stroke)
          ..drawCircle(const Offset(17.2, 17.5), 1.8, stroke);

      case AppIconRole.creator:
        if (selected) _drawRoundedBox(canvas, 4.0, 6.2, 16.0, 12.4, 2.0, softFill);
        _drawRoundedBox(canvas, 4.0, 6.2, 16.0, 12.4, 2.0, stroke);
        canvas
          ..drawLine(const Offset(4.0, 10.0), const Offset(20.0, 10.0), stroke)
          ..drawLine(const Offset(8.5, 6.2), const Offset(6.8, 10.0), stroke)
          ..drawLine(const Offset(14.5, 6.2), const Offset(12.8, 10.0), stroke);

      case AppIconRole.publish:
        if (selected) _drawRoundedBox(canvas, 3.8, 6.2, 12.2, 11.6, 2.0, softFill);
        _drawRoundedBox(canvas, 3.8, 6.2, 12.2, 11.6, 2.0, stroke);
        canvas.drawPath(
          Path()
            ..moveTo(16.2, 9.8)
            ..lineTo(20.2, 7.2)
            ..lineTo(20.2, 16.8)
            ..lineTo(16.2, 14.2)
            ..close(),
          selected ? fill : stroke,
        );

      case AppIconRole.shortVideo:
        if (selected) _drawRoundedBox(canvas, 6.5, 3.8, 11.0, 16.4, 2.2, softFill);
        _drawRoundedBox(canvas, 6.5, 3.8, 11.0, 16.4, 2.2, stroke);
        canvas.drawPath(
          Path()
            ..moveTo(10.4, 9.5)
            ..lineTo(14.8, 12.0)
            ..lineTo(10.4, 14.5)
            ..close(),
          fill,
        );

      case AppIconRole.podcast:
        if (selected) _drawRoundedBox(canvas, 9.6, 5.0, 4.8, 8.8, 2.4, softFill);
        _drawRoundedBox(canvas, 9.6, 5.0, 4.8, 8.8, 2.4, stroke);
        canvas
          ..drawArc(
            const Rect.fromLTWH(6.8, 6.8, 10.4, 9.2),
            0,
            math.pi,
            false,
            stroke,
          )
          ..drawLine(const Offset(12, 16.0), const Offset(12, 19.5), stroke)
          ..drawLine(const Offset(9, 19.5), const Offset(15, 19.5), stroke);

      case AppIconRole.dressUp:
        final shirt = Path()
          ..moveTo(8.5, 4.5)
          ..lineTo(12, 7.2)
          ..lineTo(15.5, 4.5)
          ..lineTo(20, 7.5)
          ..lineTo(18.0, 11.2)
          ..lineTo(16.2, 10.4)
          ..lineTo(16.2, 19.4)
          ..lineTo(7.8, 19.4)
          ..lineTo(7.8, 10.4)
          ..lineTo(6.0, 11.2)
          ..lineTo(4.0, 7.5)
          ..close();
        if (selected) canvas.drawPath(shirt, softFill);
        canvas.drawPath(shirt, stroke);

      case AppIconRole.analytics:
        _drawRoundedBox(canvas, 4.8, 13.0, 3.2, 6.5, 0.8, selected ? softFill : stroke);
        if (selected) _drawRoundedBox(canvas, 4.8, 13.0, 3.2, 6.5, 0.8, stroke);
        _drawRoundedBox(canvas, 10.4, 8.5, 3.2, 11.0, 0.8, selected ? softFill : stroke);
        if (selected) _drawRoundedBox(canvas, 10.4, 8.5, 3.2, 11.0, 0.8, stroke);
        _drawRoundedBox(canvas, 16.0, 4.8, 3.2, 14.7, 0.8, selected ? fill : softFill);
        _drawRoundedBox(canvas, 16.0, 4.8, 3.2, 14.7, 0.8, stroke);

      case AppIconRole.trending:
        if (selected) {
          canvas.drawPath(
            Path()
              ..moveTo(4.2, 16.5)
              ..lineTo(9.8, 11.0)
              ..lineTo(13.5, 14.2)
              ..lineTo(19.5, 7.5)
              ..lineTo(19.5, 18.0)
              ..lineTo(4.2, 18.0)
              ..close(),
            softFill,
          );
        }
        canvas.drawPath(
          Path()
            ..moveTo(4.2, 16.5)
            ..lineTo(9.8, 11.0)
            ..lineTo(13.5, 14.2)
            ..lineTo(19.5, 7.5)
            ..moveTo(15.2, 7.5)
            ..lineTo(19.5, 7.5)
            ..lineTo(19.5, 11.8),
          stroke,
        );

      case AppIconRole.pip:
        if (selected) _drawRoundedBox(canvas, 3.8, 4.8, 16.4, 14.4, 2.0, softFill);
        _drawRoundedBox(canvas, 3.8, 4.8, 16.4, 14.4, 2.0, stroke);
        _drawRoundedBox(canvas, 11.4, 11.2, 6.8, 5.4, 1.2, fill);
        canvas.drawLine(const Offset(6.5, 8.2), const Offset(10.0, 11.2), stroke);

      case AppIconRole.multitask:
        _drawRoundedBox(canvas, 4.0, 4.4, 11.5, 10.0, 1.8, stroke);
        _drawRoundedBox(canvas, 8.5, 9.6, 11.5, 10.0, 1.8, softFill);
        _drawRoundedBox(canvas, 8.5, 9.6, 11.5, 10.0, 1.8, stroke);

      case AppIconRole.dock:
        _drawRoundedBox(canvas, 3.8, 5.0, 16.4, 14.0, 2.0, stroke);
        canvas
          ..drawLine(const Offset(9.5, 5.0), const Offset(9.5, 19.0), stroke)
          ..drawLine(const Offset(9.5, 13.5), const Offset(20.2, 13.5), stroke);

      case AppIconRole.qrCode:
        for (final r in const [
          (4.2, 4.2, 6.0, 6.0),
          (13.8, 4.2, 6.0, 6.0),
          (4.2, 13.8, 6.0, 6.0),
        ]) {
          _drawRoundedBox(canvas, r.$1, r.$2, r.$3, r.$4, 1.0, stroke);
        }
        canvas
          ..drawRect(const Rect.fromLTWH(14.5, 14.5, 2.2, 2.2), fill)
          ..drawRect(const Rect.fromLTWH(17.8, 17.8, 2.2, 2.2), fill);

      case AppIconRole.qrScanner:
        for (final corner in const [
          [4.5, 8.5, 4.5, 4.5, 8.5, 4.5],
          [15.5, 4.5, 19.5, 4.5, 19.5, 8.5],
          [4.5, 15.5, 4.5, 19.5, 8.5, 19.5],
          [15.5, 19.5, 19.5, 19.5, 19.5, 15.5],
        ]) {
          canvas.drawPath(
            Path()
              ..moveTo(corner[0], corner[1])
              ..lineTo(corner[2], corner[3])
              ..lineTo(corner[4], corner[5]),
            stroke,
          );
        }
        canvas.drawLine(const Offset(6.0, 12.0), const Offset(18.0, 12.0), stroke);

      case AppIconRole.link:
        _drawRoundedBox(canvas, 3.8, 8.8, 7.8, 6.4, 2.8, stroke);
        _drawRoundedBox(canvas, 12.4, 8.8, 7.8, 6.4, 2.8, stroke);
        canvas.drawLine(const Offset(9.2, 12.0), const Offset(14.8, 12.0), stroke);

      case AppIconRole.keyboard:
        _drawRoundedBox(canvas, 3.8, 6.2, 16.4, 11.6, 2.0, stroke);
        canvas
          ..drawLine(const Offset(7.0, 14.5), const Offset(17.0, 14.5), stroke)
          ..drawLine(const Offset(6.8, 10.2), const Offset(8.5, 10.2), stroke)
          ..drawLine(const Offset(11.1, 10.2), const Offset(12.9, 10.2), stroke)
          ..drawLine(const Offset(15.5, 10.2), const Offset(17.2, 10.2), stroke);

      case AppIconRole.mouse:
        if (selected) _drawRoundedBox(canvas, 7.2, 4.2, 9.6, 15.6, 4.8, softFill);
        _drawRoundedBox(canvas, 7.2, 4.2, 9.6, 15.6, 4.8, stroke);
        canvas
          ..drawLine(const Offset(7.2, 11.2), const Offset(16.8, 11.2), stroke)
          ..drawLine(const Offset(12, 6.6), const Offset(12, 11.2), stroke);

      case AppIconRole.gesture:
        canvas
          ..drawArc(
            const Rect.fromLTWH(7.2, 3.8, 7.6, 7.6),
            math.pi,
            math.pi,
            false,
            stroke,
          )
          ..drawPath(
            Path()
              ..moveTo(11.0, 7.2)
              ..lineTo(11.0, 18.8)
              ..moveTo(8.5, 13.5)
              ..lineTo(16.8, 13.5)
              ..quadraticBezierTo(18.5, 13.5, 18.5, 15.8)
              ..lineTo(18.0, 19.2),
            stroke,
          );

      case AppIconRole.vibration:
        _drawRoundedBox(canvas, 8.2, 5.2, 7.6, 13.6, 1.6, stroke);
        canvas
          ..drawLine(const Offset(5.2, 7.8), const Offset(5.2, 16.2), stroke)
          ..drawLine(const Offset(18.8, 7.8), const Offset(18.8, 16.2), stroke);

      case AppIconRole.edit:
        final pen = Path()
          ..moveTo(5.0, 19.0)
          ..lineTo(5.8, 14.8)
          ..lineTo(16.2, 4.5)
          ..lineTo(19.5, 7.8)
          ..lineTo(9.2, 18.2)
          ..close();
        if (selected) canvas.drawPath(pen, softFill);
        canvas.drawPath(pen, stroke);

      case AppIconRole.delete:
        final bin = Path()
          ..moveTo(6.8, 6.8)
          ..lineTo(7.6, 19.2)
          ..lineTo(16.4, 19.2)
          ..lineTo(17.2, 6.8);
        if (selected) canvas.drawPath(Path.from(bin)..close(), softFill);
        canvas
          ..drawLine(const Offset(5.2, 6.8), const Offset(18.8, 6.8), stroke)
          ..drawLine(const Offset(9.5, 4.5), const Offset(14.5, 4.5), stroke)
          ..drawPath(bin, stroke);

      case AppIconRole.copy:
        if (selected) _drawRoundedBox(canvas, 4.5, 7.5, 11.0, 12.5, 1.8, softFill);
        _drawRoundedBox(canvas, 4.5, 7.5, 11.0, 12.5, 1.8, stroke);
        canvas.drawPath(
          Path()
            ..moveTo(8.5, 7.2)
            ..lineTo(8.5, 4.5)
            ..lineTo(19.0, 4.5)
            ..lineTo(19.0, 16.5)
            ..lineTo(15.8, 16.5),
          stroke,
        );

      case AppIconRole.network:
        canvas
          ..drawArc(
            const Rect.fromLTWH(4.5, 6.5, 15.0, 15.0),
            -math.pi * 0.78,
            math.pi * 0.56,
            false,
            stroke,
          )
          ..drawArc(
            const Rect.fromLTWH(7.8, 10.0, 8.4, 8.4),
            -math.pi * 0.78,
            math.pi * 0.56,
            false,
            stroke,
          )
          ..drawCircle(const Offset(12, 17.5), 1.3, fill);

      case AppIconRole.wifiTethering:
        canvas
          ..drawCircle(const Offset(12, 13.5), 1.6, fill)
          ..drawArc(
            const Rect.fromLTWH(7.5, 9.0, 9.0, 9.0),
            math.pi * 0.85,
            math.pi * 1.3,
            false,
            stroke,
          )
          ..drawArc(
            const Rect.fromLTWH(4.2, 5.8, 15.6, 15.6),
            math.pi * 0.82,
            math.pi * 1.36,
            false,
            stroke,
          );

      case AppIconRole.storage:
        _drawRoundedBox(canvas, 4.2, 5.0, 15.6, 5.8, 1.6, stroke);
        _drawRoundedBox(canvas, 4.2, 13.2, 15.6, 5.8, 1.6, stroke);
        canvas
          ..drawCircle(const Offset(7.5, 7.9), 1.0, fill)
          ..drawCircle(const Offset(7.5, 16.1), 1.0, fill);

      case AppIconRole.memory:
        _drawRoundedBox(canvas, 6.2, 6.2, 11.6, 11.6, 1.8, stroke);
        _drawRoundedBox(canvas, 9.2, 9.2, 5.6, 5.6, 0.8, softFill);
        for (final pos in const [9.0, 15.0]) {
          canvas
            ..drawLine(Offset(pos, 3.8), Offset(pos, 6.2), stroke)
            ..drawLine(Offset(pos, 17.8), Offset(pos, 20.2), stroke)
            ..drawLine(Offset(3.8, pos), Offset(6.2, pos), stroke)
            ..drawLine(Offset(17.8, pos), Offset(20.2, pos), stroke);
        }

      case AppIconRole.terminal:
        if (selected) _drawRoundedBox(canvas, 3.8, 5.0, 16.4, 14.0, 2.0, softFill);
        _drawRoundedBox(canvas, 3.8, 5.0, 16.4, 14.0, 2.0, stroke);
        canvas
          ..drawPath(
            Path()
              ..moveTo(7.2, 9.0)
              ..lineTo(10.5, 12.0)
              ..lineTo(7.2, 15.0),
            stroke,
          )
          ..drawLine(const Offset(12.2, 15.0), const Offset(16.8, 15.0), stroke);

      case AppIconRole.translate:
        canvas
          ..drawLine(const Offset(4.8, 7.5), const Offset(12.5, 7.5), stroke)
          ..drawLine(const Offset(8.6, 5.2), const Offset(8.6, 7.5), stroke)
          ..drawPath(
            Path()
              ..moveTo(10.8, 7.5)
              ..quadraticBezierTo(9.5, 12.5, 5.4, 14.8)
              ..moveTo(7.0, 10.2)
              ..lineTo(11.6, 14.2),
            stroke,
          )
          ..drawPath(
            Path()
              ..moveTo(13.2, 18.8)
              ..lineTo(16.2, 11.2)
              ..lineTo(19.2, 18.8)
              ..moveTo(14.2, 16.2)
              ..lineTo(18.2, 16.2),
            stroke,
          );

      case AppIconRole.fontScale:
        canvas
          ..drawLine(const Offset(4.5, 6.5), const Offset(14.5, 6.5), stroke)
          ..drawLine(const Offset(9.5, 6.5), const Offset(9.5, 18.0), stroke)
          ..drawLine(const Offset(13.8, 11.5), const Offset(19.5, 11.5), stroke)
          ..drawLine(const Offset(16.6, 11.5), const Offset(16.6, 18.0), stroke);

      case AppIconRole.listToc:
        for (final y in const [7.2, 12.0, 16.8]) {
          canvas
            ..drawCircle(Offset(5.8, y), 1.1, fill)
            ..drawLine(Offset(9.4, y), Offset(18.8, y), stroke);
        }

      case AppIconRole.location:
        final pin = Path()
          ..moveTo(12, 19.6)
          ..quadraticBezierTo(18.0, 14.0, 18.0, 9.6)
          ..arcToPoint(
            const Offset(6.0, 9.6),
            radius: const Radius.circular(6.0),
            clockwise: false,
          )
          ..quadraticBezierTo(6.0, 14.0, 12, 19.6)
          ..close();
        canvas
          ..drawPath(pin, selected ? softFill : stroke)
          ..drawPath(pin, stroke)
          ..drawCircle(const Offset(12, 9.6), 2.1, fill);

      case AppIconRole.publicWeb:
        canvas
          ..drawCircle(const Offset(12, 12), 8.2, stroke)
          ..drawOval(const Rect.fromLTWH(8.5, 3.8, 7.0, 16.4), stroke)
          ..drawLine(const Offset(4.2, 12.0), const Offset(19.8, 12.0), stroke);

      case AppIconRole.bolt:
        canvas.drawPath(
          Path()
            ..moveTo(13.4, 4.0)
            ..lineTo(6.2, 13.0)
            ..lineTo(11.6, 13.0)
            ..lineTo(10.6, 20.0)
            ..lineTo(17.8, 11.0)
            ..lineTo(12.4, 11.0)
            ..close(),
          selected ? fill : stroke,
        );

      case AppIconRole.emoji:
        canvas
          ..drawCircle(const Offset(12, 12), 8.2, stroke)
          ..drawCircle(const Offset(9.2, 10.0), 1.0, fill)
          ..drawCircle(const Offset(14.8, 10.0), 1.0, fill)
          ..drawArc(
            const Rect.fromLTWH(8.2, 11.2, 7.6, 5.0),
            0.2,
            math.pi - 0.4,
            false,
            stroke,
          );

      case AppIconRole.badge:
        canvas
          ..drawCircle(const Offset(12, 9.5), 5.2, stroke)
          ..drawPath(
            Path()
              ..moveTo(9.2, 14.0)
              ..lineTo(8.2, 20.0)
              ..lineTo(12, 18.0)
              ..lineTo(15.8, 20.0)
              ..lineTo(14.8, 14.0),
            stroke,
          );

      case AppIconRole.wallet:
        _drawRoundedBox(canvas, 3.8, 6.0, 16.4, 12.0, 2.0, stroke);
        _drawRoundedBox(canvas, 13.2, 10.2, 7.0, 3.6, 1.0, softFill);
        canvas.drawCircle(const Offset(15.2, 12.0), 1.0, fill);

      case AppIconRole.coin:
        _drawBiliCoinGlyph(
          canvas,
          color: color,
          selected: selected,
          style: UiDesignStyle.fluent,
        );

      case AppIconRole.lightbulb:
        canvas
          ..drawArc(
            const Rect.fromLTWH(6.5, 4.2, 11.0, 11.0),
            math.pi * 0.72,
            math.pi * 1.56,
            false,
            stroke,
          )
          ..drawLine(const Offset(9.2, 16.5), const Offset(14.8, 16.5), stroke)
          ..drawLine(const Offset(10.0, 19.2), const Offset(14.0, 19.2), stroke);

      case AppIconRole.bug:
        _drawRoundedBox(canvas, 7.5, 8.2, 9.0, 10.5, 4.5, stroke);
        canvas
          ..drawLine(const Offset(4.5, 11.0), const Offset(7.5, 11.5), stroke)
          ..drawLine(const Offset(16.5, 11.5), const Offset(19.5, 11.0), stroke)
          ..drawLine(const Offset(4.8, 15.2), const Offset(7.6, 15.0), stroke)
          ..drawLine(const Offset(16.4, 15.0), const Offset(19.2, 15.2), stroke);

      case AppIconRole.hub:
        canvas
          ..drawCircle(const Offset(12, 12), 2.4, fill)
          ..drawCircle(const Offset(5.5, 6.5), 1.8, stroke)
          ..drawCircle(const Offset(18.5, 6.5), 1.8, stroke)
          ..drawCircle(const Offset(12, 19.0), 1.8, stroke)
          ..drawLine(const Offset(10.2, 10.2), const Offset(6.8, 7.6), stroke)
          ..drawLine(const Offset(13.8, 10.2), const Offset(17.2, 7.6), stroke)
          ..drawLine(const Offset(12, 14.4), const Offset(12, 17.2), stroke);

      case AppIconRole.swap:
        canvas
          ..drawLine(const Offset(5.5, 8.8), const Offset(18.5, 8.8), stroke)
          ..drawPath(
            Path()
              ..moveTo(15.2, 5.8)
              ..lineTo(18.6, 8.8)
              ..lineTo(15.2, 11.8),
            stroke,
          )
          ..drawLine(const Offset(5.5, 15.2), const Offset(18.5, 15.2), stroke)
          ..drawPath(
            Path()
              ..moveTo(8.8, 12.2)
              ..lineTo(5.4, 15.2)
              ..lineTo(8.8, 18.2),
            stroke,
          );

      case AppIconRole.dragHandle:
        for (final dx in const [9.0, 15.0]) {
          for (final dy in const [6.5, 12.0, 17.5]) {
            canvas.drawCircle(Offset(dx, dy), 1.25, fill);
          }
        }

      case AppIconRole.checkboxChecked:
        _drawRoundedBox(canvas, 4.5, 4.5, 15, 15, 2.5, softFill);
        _drawRoundedBox(canvas, 4.5, 4.5, 15, 15, 2.5, stroke);
        canvas.drawPath(
          Path()
            ..moveTo(8.0, 12.2)
            ..lineTo(11.0, 15.0)
            ..lineTo(16.0, 9.2),
          stroke,
        );

      case AppIconRole.checkboxUnchecked:
        _drawRoundedBox(canvas, 4.5, 4.5, 15, 15, 2.5, stroke);

      case AppIconRole.radioChecked:
        canvas
          ..drawCircle(const Offset(12, 12), 8.0, stroke)
          ..drawCircle(const Offset(12, 12), 4.0, fill);

      case AppIconRole.zoomIn:
        canvas
          ..drawCircle(const Offset(10.5, 10.5), 6.2, stroke)
          ..drawLine(const Offset(15.2, 15.2), const Offset(19.8, 19.8), stroke)
          ..drawLine(const Offset(10.5, 8.0), const Offset(10.5, 13.0), stroke)
          ..drawLine(const Offset(8.0, 10.5), const Offset(13.0, 10.5), stroke);

      case AppIconRole.doc:
        final docPath = Path()
          ..moveTo(6.2, 4.2)
          ..lineTo(14.5, 4.2)
          ..lineTo(18.2, 7.9)
          ..lineTo(18.2, 19.8)
          ..lineTo(6.2, 19.8)
          ..close();
        if (selected) canvas.drawPath(docPath, softFill);
        canvas
          ..drawPath(docPath, stroke)
          ..drawLine(const Offset(9.0, 11.2), const Offset(15.4, 11.2), stroke)
          ..drawLine(const Offset(9.0, 14.8), const Offset(15.4, 14.8), stroke);

      case AppIconRole.image:
        if (selected) _drawRoundedBox(canvas, 4.2, 5.2, 15.6, 13.6, 2.0, softFill);
        _drawRoundedBox(canvas, 4.2, 5.2, 15.6, 13.6, 2.0, stroke);
        canvas
          ..drawCircle(const Offset(8.6, 9.5), 1.4, fill)
          ..drawPath(
            Path()
              ..moveTo(5.2, 16.8)
              ..lineTo(10.2, 12.2)
              ..lineTo(13.5, 15.2)
              ..lineTo(15.8, 13.0)
              ..lineTo(19.0, 16.8),
            stroke,
          );

      case AppIconRole.camera:
        if (selected) _drawRoundedBox(canvas, 3.8, 7.2, 16.4, 11.6, 2.0, softFill);
        _drawRoundedBox(canvas, 3.8, 7.2, 16.4, 11.6, 2.0, stroke);
        canvas
          ..drawPath(
            Path()
              ..moveTo(8.5, 7.2)
              ..lineTo(10.0, 4.8)
              ..lineTo(14.0, 4.8)
              ..lineTo(15.5, 7.2),
            stroke,
          )
          ..drawCircle(const Offset(12, 13.0), 3.0, selected ? fill : stroke);

      case AppIconRole.vpn:
        final shield = Path()
          ..moveTo(12.0, 3.8)
          ..lineTo(18.8, 6.6)
          ..lineTo(18.8, 11.8)
          ..quadraticBezierTo(18.8, 16.8, 12.0, 20.2)
          ..quadraticBezierTo(5.2, 16.8, 5.2, 11.8)
          ..lineTo(5.2, 6.6)
          ..close();
        if (selected) canvas.drawPath(shield, softFill);
        canvas
          ..drawPath(shield, stroke)
          ..drawCircle(const Offset(12.0, 11.4), 2.5, selected ? fill : stroke)
          ..drawLine(const Offset(12.0, 8.4), const Offset(12.0, 14.4), stroke);

      case AppIconRole.power:
        canvas
          ..drawArc(
            const Rect.fromLTWH(4.8, 5.2, 14.4, 14.4),
            -math.pi * 0.22,
            math.pi * 1.44,
            false,
            stroke,
          )
          ..drawLine(const Offset(12.0, 4.0), const Offset(12.0, 11.0), stroke);

      case AppIconRole.attachFile:
        canvas.drawPath(
          Path()
            ..moveTo(15.8, 8.0)
            ..lineTo(9.2, 14.6)
            ..arcToPoint(
              const Offset(11.8, 17.2),
              radius: const Radius.circular(1.8),
              clockwise: false,
            )
            ..lineTo(18.4, 10.6)
            ..arcToPoint(
              const Offset(13.2, 5.4),
              radius: const Radius.circular(3.7),
              clockwise: false,
            )
            ..lineTo(6.4, 12.2)
            ..arcToPoint(
              const Offset(11.4, 17.6),
              radius: const Radius.circular(4.9),
              clockwise: false,
            ),
          stroke,
        );
    }

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _FluentGlyphPainter oldDelegate) =>
      oldDelegate.role != role ||
      oldDelegate.color != color ||
      oldDelegate.selected != selected;
}

void _drawBiliCoinGlyph(
  Canvas canvas, {
  required Color color,
  required bool selected,
  required UiDesignStyle style,
}) {
  final outerRadius = style == UiDesignStyle.fluent ? 8.5 : 8.8;
  final outerStroke = Paint()
    ..color = color
    ..style = PaintingStyle.stroke
    ..strokeWidth = style == UiDesignStyle.fluent
        ? 1.45
        : (style == UiDesignStyle.miuix ? 1.85 : 1.75)
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round;

  final innerColor = selected
      ? (color.computeLuminance() > 0.52 ? const Color(0xFF141414) : Colors.white)
      : color;
  final innerStroke = Paint()
    ..color = innerColor
    ..style = PaintingStyle.stroke
    ..strokeWidth = style == UiDesignStyle.fluent ? 1.35 : 1.55
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round;

  if (selected) {
    canvas.drawCircle(
      const Offset(12, 12),
      outerRadius,
      Paint()
        ..color = color
        ..style = PaintingStyle.fill,
    );
    if (style != UiDesignStyle.material) {
      canvas.drawCircle(
        const Offset(12, 12),
        outerRadius,
        outerStroke,
      );
    }
  } else {
    if (style == UiDesignStyle.miuix) {
      canvas.drawCircle(
        const Offset(12, 12),
        outerRadius,
        Paint()
          ..color = color.withValues(alpha: 0.12)
          ..style = PaintingStyle.fill,
      );
    }
    canvas.drawCircle(const Offset(12, 12), outerRadius, outerStroke);
  }

  // B站投币「币」字核心笔划：顶部短撇 + 横杠 + 竖中柱 + 下部巾字框
  final arch = Path()
    ..moveTo(9.0, 15.8)
    ..lineTo(9.0, 11.5)
    ..lineTo(15.0, 11.5)
    ..lineTo(15.0, 15.9)
    ..lineTo(13.9, 15.2);

  canvas
    ..drawLine(const Offset(14.3, 7.6), const Offset(9.2, 8.9), innerStroke)
    ..drawLine(const Offset(7.7, 11.5), const Offset(16.3, 11.5), innerStroke)
    ..drawPath(arch, innerStroke)
    ..drawLine(const Offset(12.0, 8.8), const Offset(12.0, 17.3), innerStroke);
}

class _BiliCoinPainter extends CustomPainter {
  const _BiliCoinPainter({
    required this.color,
    required this.selected,
    required this.style,
  });

  final Color color;
  final bool selected;
  final UiDesignStyle style;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 24.0, size.height / 24.0);
    _drawBiliCoinGlyph(
      canvas,
      color: color,
      selected: selected,
      style: style,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _BiliCoinPainter oldDelegate) =>
      oldDelegate.color != color ||
      oldDelegate.selected != selected ||
      oldDelegate.style != style;
}
