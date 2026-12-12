import 'dart:io' show Directory, File, Platform;

import 'package:PiliPlus/common/widgets/custom_icon.dart';
import 'package:PiliPlus/common/widgets/dialog/simple_dialog_option.dart';
import 'package:PiliPlus/common/widgets/flutter/refresh_indicator.dart'
    show RefreshIndicator, displacement, refreshDragExtent;
import 'package:PiliPlus/common/widgets/gesture/horizontal_drag_gesture_recognizer.dart'
    show deviceTouchSlop, touchSlopH;
import 'package:PiliPlus/common/widgets/image_grid/image_grid_view.dart'
    show ImageGridView, ImageModel;
import 'package:PiliPlus/http/fav.dart';
import 'package:PiliPlus/http/hk_api.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/http/user.dart';
import 'package:PiliPlus/models/common/sponsor_block/skip_type.dart';
import 'package:PiliPlus/pages/common/slide/common_slide_page.dart';
import 'package:PiliPlus/pages/home/controller.dart';
import 'package:PiliPlus/pages/pgc/controller.dart';
import 'package:PiliPlus/pages/setting/models/model.dart';
import 'package:PiliPlus/pages/setting/widgets/select_dialog.dart';
import 'package:PiliPlus/pages/setting/widgets/slider_dialog.dart';
import 'package:PiliPlus/services/download/download_service.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/android/bindings.g.dart';
import 'package:PiliPlus/utils/app_theme_icons.dart';
import 'package:PiliPlus/utils/design_style.dart';
import 'package:PiliPlus/utils/desktop/window_controller.dart';
import 'package:PiliPlus/utils/extension/num_ext.dart';
import 'package:PiliPlus/utils/feed_back.dart';
import 'package:PiliPlus/utils/filtering_text.dart';
import 'package:PiliPlus/utils/image_utils.dart';
import 'package:PiliPlus/utils/path_utils.dart';
import 'package:PiliPlus/utils/platform_utils.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:PiliPlus/utils/update.dart';
import 'package:PiliPlus/utils/utils.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show kDebugMode, PlatformDispatcher;
import 'package:flutter/services.dart' show FilteringTextInputFormatter;
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:material_design_icons_flutter/material_design_icons_flutter.dart';
import 'package:material_ui/material_ui.dart' hide RefreshIndicator;
import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';

List<SettingsModel> get extraSettings => [
  const SectionModel(
    title: '存储、下载与窗口行为',
    leading: Icon(Icons.storage_outlined),
  ),
  if (PlatformUtils.isDesktop) ...[
    SwitchModel(
      title: '退出时最小化',
      leading: const Icon(Icons.exit_to_app),
      setKey: SettingBoxKey.minimizeOnExit,
      defaultVal: true,
      onChanged: (value) => WindowController.instance.minimizeOnExit = value,
    ),
    NormalModel(
      title: '缓存路径',
      getSubtitle: () => downloadPath,
      leading: const Icon(Icons.storage),
      onTap: _showDownPathDialog,
    ),
  ] else if (Platform.isAndroid) ...[
    NormalModel(
      title: '缓存路径',
      getSubtitle: () =>
          '$downloadPath（${_androidVideoCacheCodename(downloadPath)}）',
      leading: const Icon(Icons.storage),
      onTap: _showAndroidDownPathDialog,
    ),
    SwitchModel(
      title: '允许三方APP访问私有存储',
      subtitle: '允许三方APP（例如MT管理器）通过访问外部存储的方式访问私有存储下的文件',
      leading: const Icon(Icons.storage),
      setKey: SettingBoxKey.enableDocProvider,
      defaultVal: Pref.enableDocProvider,
      onChanged: _onDocProviderChanged,
    ),
  ],
  NormalModel(
    title: '最大缓存大小',
    getSubtitle: () => '当前最大缓存大小: 「${Pref.maxCacheSize.formatSize}」',
    leading: const Icon(Icons.delete_outlined),
    onTap: _showCacheDialog,
  ),
  const SwitchModel(
    title: '使用外部浏览器打开链接',
    leading: Icon(Icons.open_in_browser),
    setKey: SettingBoxKey.openInBrowser,
    defaultVal: false,
  ),
  const SectionModel(
    title: '交互习惯、图片与反馈',
    leading: Icon(Icons.touch_app_outlined),
  ),
  const SwitchModel(
    title: '卡片显示投稿分区标签',
    subtitle: '在视频推荐/热门卡片上显示投稿分区并支持点击跳转',
    leading: Icon(Icons.tag_rounded),
    setKey: SettingBoxKey.showCardPartitionBadge,
    defaultVal: true,
  ),
  const SwitchModel(
    title: '短视频播完自动下滑下一条',
    subtitle: '关闭则单条循环播放，开启则在播完时自动切换下一条',
    leading: Icon(Icons.swipe_vertical_outlined),
    setKey: SettingBoxKey.storyAutoPlayNext,
    defaultVal: false,
  ),
  NormalModel(
    title: '横向滑动阈值',
    getSubtitle: () => '当前:「${Pref.touchSlopH}」，系统默认值: $deviceTouchSlop',
    onTap: _showTouchSlopDialog,
    leading: const Icon(Icons.pan_tool_alt_outlined),
  ),
  NormalModel(
    title: '刷新指示器高度',
    leading: const Icon(Icons.height),
    getSubtitle: () =>
        '当前指示器高度: ${Pref.refreshDisplacement}, 刷新滑动距离: $refreshDragExtent',
    onTap: _showRefreshDialog,
  ),
  SwitchModel(
    title: '侧滑关闭二级页面',
    leading: const Icon(CustomIcons.touch_app_rotate_270),
    setKey: SettingBoxKey.slideDismissReplyPage,
    defaultVal: Platform.isIOS,
    onChanged: (value) => CommonSlideMixin.slideDismissReplyPage = value,
  ),
  SwitchModel(
    setKey: SettingBoxKey.feedBackEnable,
    onChanged: (value) {
      enableFeedback = value;
      feedBack();
    },
    leading: const Icon(Icons.vibration_outlined),
    title: '震动反馈',
    subtitle: '请确定手机设置中已开启震动反馈',
  ),
  SwitchModel(
    title: '预览 Live Photo',
    subtitle: '开启则以视频形式预览 Live Photo，否则预览静态图片',
    leading: const Icon(Icons.image_outlined),
    setKey: SettingBoxKey.enableLivePhoto,
    defaultVal: true,
    onChanged: (value) => ImageModel.enableLivePhoto = value,
  ),
  SwitchModel(
    title: '静默下载图片',
    subtitle: '不显示下载 Loading 弹窗',
    leading: const Icon(Icons.download_for_offline_outlined),
    setKey: SettingBoxKey.silentDownImg,
    defaultVal: false,
    onChanged: (value) => ImageUtils.silentDownImg = value,
  ),
  SwitchModel(
    title: '长按/右键显示图片菜单',
    leading: const Icon(Icons.menu),
    setKey: SettingBoxKey.enableImgMenu,
    defaultVal: false,
    onChanged: (value) => ImageGridView.enableImgMenu = value,
  ),
  const SectionModel(
    title: '功能增强、番剧与通知',
    leading: Icon(Icons.extension_outlined),
  ),
  SplitModel(
    normalModel: const NormalModel.split(
      title: '空降助手',
      subtitle: '点击配置',
      leading: Icon(CustomIcons.shield_play_arrow),
    ),
    switchModel: SwitchModel.split(
      defaultVal: false,
      setKey: SettingBoxKey.enableSponsorBlock,
      onTap: (context) => Get.toNamed('/sponsorBlock'),
    ),
  ),
  PopupModel<SkipType>(
    title: '番剧片头/片尾跳过类型',
    leading: const Icon(MdiIcons.debugStepOver),
    value: () => Pref.pgcSkipType,
    items: SkipType.values,
    onSelected: (value, setState) => GStorage.setting
        .put(SettingBoxKey.pgcSkipType, value.index)
        .whenComplete(setState),
  ),
  const SwitchModel(
    title: '展示追番时间表',
    leading: Icon(MdiIcons.chartTimelineVariantShimmer),
    setKey: SettingBoxKey.showPgcTimeline,
    defaultVal: true,
    needReboot: true,
  ),
  SwitchModel(
    title: '追番时间表修仙模式',
    subtitle: '开启后深夜 00:00-06:00 的动画将在前一天深夜档展示',
    leading: const Icon(Icons.nights_stay_outlined),
    setKey: SettingBoxKey.pgcTimelineNightMode,
    defaultVal: false,
    onChanged: (_) => PgcController.refreshTimelineIfRegistered(),
  ),
  const SwitchModel(
    title: '启用后台消息通知提醒',
    subtitle: '定时检查回复/@/赞/私信未读增量并弹窗提醒',
    leading: Icon(Icons.notifications_active_outlined),
    setKey: SettingBoxKey.enableNoticePolling,
    defaultVal: true,
  ),
  const SwitchModel(
    title: '消息页禁用"收到的赞"功能',
    subtitle: '禁止打开入口，降低网络社交依赖',
    leading: Icon(Icons.beach_access_outlined),
    setKey: SettingBoxKey.disableLikeMsg,
    defaultVal: false,
  ),
  const SplitModel(
    normalModel: NormalModel.split(
      title: '快速收藏',
      subtitle: '点击右侧开关启用；点击此处设置默认收藏夹（长按收藏按钮仍可选文件夹）',
      leading: Icon(Icons.bookmark_add_outlined),
    ),
    switchModel: SwitchModel.split(
      defaultVal: false,
      setKey: SettingBoxKey.enableQuickFav,
      onTap: _showFavDialog,
    ),
  ),
  const SectionModel(
    title: '分享增强与会员权益',
    leading: Icon(Icons.share_outlined),
  ),
  const SwitchModel(
    title: '使用网页卡片分享',
    subtitle: '分享到 QQ 或微信时优先使用普通网页卡片链接，替代官方小程序卡片',
    leading: Icon(Icons.public_rounded),
    setKey: SettingBoxKey.preferWebShareCard,
    defaultVal: false,
  ),
  const SwitchModel(
    title: '每日自动领取大会员福利',
    subtitle: '已登录大会员每天首次启动时自动检查并领取每月卡券与每日经验',
    leading: Icon(Icons.card_giftcard_outlined),
    setKey: SettingBoxKey.autoClaimVipBenefits,
    defaultVal: false,
  ),
  NormalModel(
    title: '立即领取大会员卡券与经验',
    subtitle: '一键领取当前账号待领取的大会员月度B币券/权益券与每日经验',
    leading: const Icon(Icons.redeem_outlined),
    onTap: (_, _) async {
      SmartDialog.showLoading(msg: '正在查询并领取会员权益...');
      final res = await UserHttp.claimVipBenefits();
      SmartDialog.dismiss();
      switch (res) {
        case Success(:final response):
          SmartDialog.showToast(response);
        case Error(:final errMsg):
          SmartDialog.showToast(errMsg ?? '领取失败');
        case Loading():
          break;
      }
    },
  ),
  const SectionModel(
    title: '搜索与热门推荐',
    leading: Icon(Icons.search_outlined),
  ),
  const SwitchModel(
    title: '显示热门推荐',
    subtitle: '热门页面显示每周必看等推荐内容入口',
    leading: Icon(Icons.local_fire_department_outlined),
    setKey: SettingBoxKey.showHotRcmd,
    defaultVal: false,
    needReboot: true,
  ),
  const SwitchModel(
    title: '搜索建议',
    leading: Icon(Icons.search),
    setKey: SettingBoxKey.searchSuggestion,
    defaultVal: true,
  ),
  const SwitchModel(
    title: '记录搜索历史',
    leading: Icon(Icons.history),
    setKey: SettingBoxKey.recordSearchHistory,
    defaultVal: true,
  ),
  const SwitchModel(
    title: '大家都在搜',
    subtitle: '是否展示「大家都在搜」',
    leading: Icon(Icons.data_thresholding_outlined),
    setKey: SettingBoxKey.enableHotKey,
    defaultVal: true,
  ),
  const SwitchModel(
    title: '搜索发现',
    subtitle: '是否展示「搜索发现」',
    leading: Icon(Icons.search_outlined),
    setKey: SettingBoxKey.enableSearchRcmd,
    defaultVal: true,
  ),
  SwitchModel(
    title: '搜索默认词',
    subtitle: '是否展示搜索框默认词',
    leading: const Icon(Icons.whatshot_outlined),
    setKey: SettingBoxKey.enableSearchWord,
    defaultVal: false,
    onChanged: (val) {
      try {
        final controller = Get.find<HomeController>()..enableSearchWord = val;
        if (val) {
          controller.querySearchDefault();
        } else {
          controller.defaultSearch.value = '';
        }
      } catch (_) {}
    },
  ),
  const SectionModel(
    title: '网络传输、安全与代理',
    leading: Icon(Icons.hub_outlined),
  ),
  const SwitchModel(
    title: '启用HTTP/2',
    leading: Icon(Icons.swap_horizontal_circle_outlined),
    setKey: SettingBoxKey.enableHttp2,
    defaultVal: false,
    needReboot: true,
  ),
  const SwitchModel(
    title: '禁用 SSL 证书验证',
    subtitle: '谨慎开启，禁用容易受到中间人攻击',
    leading: Icon(Icons.security),
    needReboot: true,
    setKey: SettingBoxKey.badCertificateCallback,
  ),
  const NormalModel(
    title: '连接重试次数',
    subtitle: '为0时禁用',
    leading: Icon(Icons.repeat),
    onTap: _showReplyCountDialog,
  ),
  const NormalModel(
    title: '连接重试间隔',
    subtitle: '实际间隔 = 间隔 * 第x次重试',
    leading: Icon(Icons.more_time_outlined),
    onTap: _showReplyDelayDialog,
  ),
  const SplitModel(
    normalModel: NormalModel.split(
      title: '设置代理',
      subtitle: '设置代理 host:port',
      leading: Icon(Icons.airplane_ticket_outlined),
    ),
    switchModel: SwitchModel.split(
      defaultVal: false,
      setKey: SettingBoxKey.enableSystemProxy,
      onTap: _showProxyDialog,
    ),
  ),
  NormalModel(
    title: '设置港澳台代理',
    leading: const Icon(Icons.sailing_rounded),
    getSubtitle: () {
      final url = Pref.apiHKUrl;
      return '当前港澳台代理配置: 「${url == '' ? '不代理' : Pref.apiHKUrl}」';
    },
    onTap: _showHkProxyDialog,
  ),
  const SectionModel(
    title: 'B 站 Web 端 AI 账号识别适配',
    leading: Icon(Icons.smart_toy_outlined),
  ),
  SwitchModel(
    title: '显示 B 站 AI 智能体账号标识',
    subtitle: '适配官方个人空间 sys_notice 警示横幅，并在 UP 名片、评论与动态展示 [AI账号] 标记',
    leading: const Icon(Icons.warning_amber_rounded),
    setKey: SettingBoxKey.enableAiAccountBadge,
    defaultVal: true,
  ),
  SwitchModel(
    title: '评论区主动探测官方 AI 标识（实验中）',
    subtitle: '关闭时仅显示主页已探测缓存与签名自述；开启后将轻量拉取 Web 接口标记评论区 AI 账号',
    leading: const Icon(Icons.radar_rounded),
    setKey: SettingBoxKey.autoProbeReplyAiAccount,
    defaultVal: false,
  ),
  const SectionModel(
    title: '应用更新',
    leading: Icon(Icons.system_update_alt),
  ),
  SwitchModel(
    title: '启动时自动检查更新',
    subtitle: '每次启动时后台检测是否有新版本发布',
    leading: const Icon(Icons.autorenew_rounded),
    setKey: SettingBoxKey.autoUpdate,
    defaultVal: true,
    onChanged: (val) {
      if (val) {
        Update.checkUpdate(false);
      }
    },
  ),
  NormalModel(
    title: '立即检查更新',
    subtitle: '从 GitHub Release 获取最新版本与更新日志',
    leading: const Icon(Icons.system_update_alt),
    onTap: (_, _) => Update.checkUpdate(false),
  ),
];

void _showDownPathDialog(BuildContext context, VoidCallback setState) {
  showDesignDialog(
    context: context,
    builder: (context) => DesignAlertDialog(
      titleIconRole: AppIconRole.folder,
      title: const Text('缓存路径'),
      contentPadding: const EdgeInsets.symmetric(vertical: 8),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          DialogOption(
            onPressed: () {
              Get.back();
              PathUtils.openDir(downloadPath);
            },
            child: const Text('打开'),
          ),
          DialogOption(
            onPressed: () {
              Get.back();
              Utils.copyText(downloadPath);
            },
            child: const Text('复制', style: TextStyle(fontSize: 14)),
          ),
          DialogOption(
            onPressed: () async {
              Get.back();
              final defPath = defDownloadPath;
              if (downloadPath == defPath) return;
              await _applyDownloadPath(
                defPath,
                setState: setState,
                persist: false,
              );
            },
            child: const Text('重置', style: TextStyle(fontSize: 14)),
          ),
          DialogOption(
            onPressed: () async {
              Get.back();
              final path = await FilePicker.getDirectoryPath(
                initialDirectory: Directory(downloadPath).existsSync()
                    ? downloadPath
                    : null,
              );
              if (path == null || path == downloadPath) return;
              await _applyDownloadPath(
                path,
                setState: setState,
                persist: true,
              );
            },
            child: const Text('设置新路径', style: TextStyle(fontSize: 14)),
          ),
        ],
      ),
    ),
  );
}

Future<void> _showAndroidDownPathDialog(
  BuildContext context,
  VoidCallback setState,
) async {
  SmartDialog.showLoading();
  final values = await _getAndroidVideoCachePathOptions();
  SmartDialog.dismiss();
  if (!context.mounted) return;

  final selected = await showDesignDialog<String>(
    context: context,
    builder: (context) => SelectDialog<String>(
      value: downloadPath,
      values: values,
      title: '选择缓存路径存储位置',
      subtitleBuilder: (_, index, _) => _VideoCachePathSubtitle(
        dirPath: values[index].$1,
      ),
    ),
  );
  if (selected == null || selected == downloadPath) return;
  await _applyDownloadPath(selected, setState: setState, persist: true);
}

class _VideoCachePathSubtitle extends StatefulWidget {
  final String dirPath;

  const _VideoCachePathSubtitle({required this.dirPath});

  @override
  State<_VideoCachePathSubtitle> createState() =>
      _VideoCachePathSubtitleState();
}

class _VideoCachePathSubtitleState extends State<_VideoCachePathSubtitle> {
  late final Future<int> _futureCount = _countVideoCacheEntries(widget.dirPath);

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<int>(
      future: _futureCount,
      builder: (context, snapshot) {
        final countText = snapshot.connectionState == ConnectionState.done
            ? '视频数量：${snapshot.data ?? 0}'
            : '视频数量：计算中...';
        return Text(
          '${widget.dirPath}\n$countText',
          style: const TextStyle(fontSize: 12),
        );
      },
    );
  }
}

Future<int> _countVideoCacheEntries(String downloadDirPath) async {
  try {
    final root = Directory(downloadDirPath);
    if (!root.existsSync()) return 0;

    var count = 0;
    await for (final pageDir in root.list(followLinks: false)) {
      if (pageDir is! Directory) continue;
      await for (final entryDir in pageDir.list(followLinks: false)) {
        if (entryDir is! Directory) continue;
        final entryFile = File(
          path.join(entryDir.path, biliDownloadEntryFileName),
        );
        if (entryFile.existsSync()) {
          count++;
        }
      }
    }
    return count;
  } catch (_) {
    return 0;
  }
}

Future<String> _getAndroidDefaultVideoCachePath() async {
  final externalStorageDirPath = (await getExternalStorageDirectory())?.path;
  return externalStorageDirPath != null
      ? path.join(externalStorageDirPath, PathUtils.downloadDir)
      : defDownloadPath;
}

Future<List<(String, String)>> _getAndroidVideoCachePathOptions() async {
  final results = <(String, String)>[];
  final seen = <String>{};

  void add(String downloadDir, String label) {
    if (seen.add(downloadDir)) {
      results.add((downloadDir, label));
    }
  }

  final defaultPath = await _getAndroidDefaultVideoCachePath();
  add(defaultPath, await _androidStorageLabel(defaultPath, isDefault: true));

  final dirs = await getExternalStorageDirectories();
  if (dirs != null && dirs.isNotEmpty) {
    for (final dir in dirs) {
      final downloadDir = path.join(dir.path, PathUtils.downloadDir);
      add(downloadDir, await _androidStorageLabel(downloadDir));
    }
  } else {
    final dir = await getExternalStorageDirectory();
    if (dir != null) {
      final downloadDir = path.join(dir.path, PathUtils.downloadDir);
      add(downloadDir, await _androidStorageLabel(downloadDir));
    }
  }
  return results;
}

Future<String> _androidStorageLabel(
  String downloadDirPath, {
  bool isDefault = false,
}) async {
  if (!downloadDirPath.startsWith('/storage/')) {
    return isDefault ? '应用内部（默认位置）' : '应用内部';
  }

  final isPrimary =
      downloadDirPath.contains('/storage/emulated/0/') ||
      downloadDirPath.contains('/storage/self/primary/');
  if (isPrimary) {
    return isDefault ? '内部存储（默认位置）' : '内部存储';
  }

  final uuidMatch = RegExp(
    r'/storage/([0-9A-Fa-f]{4}-[0-9A-Fa-f]{4})/',
  ).firstMatch(downloadDirPath);
  final uuid = uuidMatch?.group(1);
  if (uuid != null && uuid.isNotEmpty) {
    return isDefault ? '外部存储（默认位置，$uuid）' : '外部存储（$uuid）';
  }
  return isDefault ? '外部存储（默认位置）' : '外部存储';
}

String _androidVideoCacheCodename(String downloadDirPath) {
  if (!downloadDirPath.startsWith('/storage/')) {
    return '应用内部';
  }
  final isPrimary =
      downloadDirPath.contains('/storage/emulated/0/') ||
      downloadDirPath.contains('/storage/self/primary/');
  return isPrimary ? '内部存储' : '外部存储';
}

Future<void> _applyDownloadPath(
  String newPath, {
  required VoidCallback setState,
  required bool persist,
}) async {
  try {
    final dir = Directory(newPath);
    if (!dir.existsSync()) {
      await dir.create(recursive: true);
    }

    downloadPath = dir.path;
    setState();
    Get.find<DownloadService>().initDownloadList();

    if (persist) {
      await GStorage.setting.put(SettingBoxKey.downloadPath, downloadPath);
    } else {
      await GStorage.setting.delete(SettingBoxKey.downloadPath);
    }
  } catch (e) {
    if (kDebugMode) debugPrint('download path error: $e');
    SmartDialog.showToast('设置失败：$e');
  }
}

void _showTouchSlopDialog(BuildContext context, VoidCallback setState) {
  String initialValue = Pref.touchSlopH.toString();
  showDesignDialog(
    context: context,
    builder: (dialogCtx) => DesignAlertDialog(
      titleIconRole: AppIconRole.gesture,
      title: const Text('横向滑动阈值'),
      content: SingleChildScrollView(
        child: TextFormField(
          autofocus: true,
          initialValue: initialValue,
          keyboardType: const .numberWithOptions(decimal: true),
          onChanged: (value) => initialValue = value,
          inputFormatters: FilteringText.decimal,
        ),
      ),
      actions: [
        TextButton(
          onPressed: Navigator.of(dialogCtx).pop,
          child: Text(
            '取消',
            style: TextStyle(color: ColorScheme.of(dialogCtx).outline),
          ),
        ),
        TextButton(
          onPressed: () async {
            final val = double.tryParse(initialValue.trim());
            if (val == null || !val.isFinite || val <= 0) {
              SmartDialog.showToast('请输入大于0的数字');
              return;
            }
            Navigator.of(dialogCtx).pop();
            touchSlopH = val;
            await GStorage.setting.put(SettingBoxKey.touchSlopH, val);
            setState();
          },
          child: const Text('确定'),
        ),
      ],
    ),
  );
}

Future<void> _showRefreshDialog(
  BuildContext context,
  VoidCallback setState,
) async {
  final res = await showDesignDialog<double>(
    context: context,
    builder: (context) => SliderDialog(
      title: const Text('刷新指示器高度'),
      min: 10.0,
      max: 100.0,
      divisions: 9,
      value: Pref.refreshDisplacement,
    ),
  );
  if (res != null) {
    displacement = res;
    await GStorage.setting.put(SettingBoxKey.refreshDisplacement, res);
    if (WidgetsBinding.instance.rootElement case final context?) {
      context.visitChildElements(_visitor);
    }
    setState();
  }
}

void _visitor(Element context) {
  if (!context.mounted) return;
  if (context.widget is RefreshIndicator) {
    context.markNeedsBuild();
  } else {
    context.visitChildren(_visitor);
  }
}

Future<void> _showFavDialog(BuildContext context) async {
  if (!Accounts.main.isLogin) {
    SmartDialog.showToast('请先登录');
    return;
  }
  final res = await FavHttp.allFavFolders(Accounts.main.mid);
  if (res case Success(:final response)) {
    final list = response.list;
    if (list == null || list.isEmpty) {
      SmartDialog.showToast('暂无收藏夹');
      return;
    }
    final quickFavId = Pref.quickFavId;
    if (!context.mounted) return;
    showDesignDialog(
      context: context,
      builder: (dialogCtx) => DesignAlertDialog(
        titleIconRole: AppIconRole.bookmark,
        title: const Text('选择默认收藏夹'),
        contentPadding: const EdgeInsets.only(top: 5, bottom: 18),
        content: SingleChildScrollView(
          child: RadioGroup(
            onChanged: (value) {
              Navigator.of(dialogCtx).pop();
              GStorage.setting.put(SettingBoxKey.quickFavId, value);
              SmartDialog.showToast('设置成功');
            },
              groupValue: quickFavId,
              child: Column(
                children: list
                    .map(
                      (item) => RadioListTile(
                        toggleable: true,
                        dense: true,
                        title: Text(item.title),
                        value: item.id,
                      ),
                    )
                    .toList(),
              ),
            ),
          ),
        ),
      );
  } else {
    res.toast();
  }
}

Future<void> _showReplyCountDialog(
  BuildContext context,
  VoidCallback setState,
) async {
  final res = await showDesignDialog<double>(
    context: context,
    builder: (context) => SliderDialog(
      title: const Text('连接重试次数'),
      min: 0,
      max: 8,
      divisions: 8,
      precise: 0,
      value: Pref.retryCount.toDouble(),
    ),
  );
  if (res != null) {
    await GStorage.setting.put(SettingBoxKey.retryCount, res.toInt());
    setState();
    SmartDialog.showToast('重启生效');
  }
}

Future<void> _showReplyDelayDialog(
  BuildContext context,
  VoidCallback setState,
) async {
  final res = await showDesignDialog<double>(
    context: context,
    builder: (context) => SliderDialog(
      title: const Text('连接重试间隔'),
      min: 0,
      max: 1000,
      divisions: 10,
      precise: 0,
      value: Pref.retryDelay.toDouble(),
      suffix: 'ms',
    ),
  );
  if (res != null) {
    await GStorage.setting.put(SettingBoxKey.retryDelay, res.toInt());
    setState();
    SmartDialog.showToast('重启生效');
  }
}

void _showProxyDialog(BuildContext context) {
  String systemProxyHost = Pref.systemProxyHost;
  String systemProxyPort = Pref.systemProxyPort;

  showDesignDialog(
    context: context,
    builder: (context) => DesignAlertDialog(
      titleIconRole: AppIconRole.hub,
      title: const Text('设置代理'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(height: 6),
          TextFormField(
            initialValue: systemProxyHost,
            decoration: const InputDecoration(
              isDense: true,
              labelText: '请输入Host，使用 . 分割',
              border: OutlineInputBorder(
                borderRadius: BorderRadius.all(Radius.circular(6)),
              ),
            ),
            onChanged: (e) => systemProxyHost = e,
          ),
          const SizedBox(height: 10),
          TextFormField(
            initialValue: systemProxyPort,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(
              isDense: true,
              labelText: '请输入Port',
              border: OutlineInputBorder(borderRadius: .all(.circular(6))),
            ),
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            onChanged: (e) => systemProxyPort = e,
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: Get.back,
          child: Text(
            '取消',
            style: TextStyle(color: ColorScheme.of(context).outline),
          ),
        ),
        TextButton(
          onPressed: () {
            final host = systemProxyHost.trim();
            final port = systemProxyPort.trim();
            if (port.isNotEmpty) {
              final p = int.tryParse(port);
              if (p == null || p < 1 || p > 65535) {
                SmartDialog.showToast('请输入合法端口号 (1~65535)');
                return;
              }
            }
            Get.back();
            GStorage.setting.put(SettingBoxKey.systemProxyHost, host);
            GStorage.setting.put(SettingBoxKey.systemProxyPort, port);
          },
          child: const Text('确认'),
        ),
      ],
    ),
  );
}

void _showCacheDialog(BuildContext context, VoidCallback setState) {
  String valueStr = '';
  showDesignDialog(
    context: context,
    builder: (context) => DesignAlertDialog(
      titleIconRole: AppIconRole.storage,
      title: const Text('最大缓存大小'),
      content: TextField(
        maxLength: 6,
        autofocus: true,
        onChanged: (value) => valueStr = value,
        keyboardType: TextInputType.number,
        inputFormatters: FilteringText.decimal,
        decoration: const InputDecoration(suffixText: 'MB'),
      ),
      actions: [
        TextButton(
          onPressed: Get.back,
          child: Text(
            '取消',
            style: TextStyle(color: ColorScheme.of(context).outline),
          ),
        ),
        TextButton(
          onPressed: () async {
            final val = num.tryParse(valueStr.trim());
            if (val == null || !val.isFinite || val < 1) {
              SmartDialog.showToast('请输入大于等于 1 的数字');
              return;
            }
            Get.back();
            await GStorage.setting.put(
              SettingBoxKey.maxCacheSize,
              val * 1024 * 1024,
            );
            setState();
          },
          child: const Text('确定'),
        ),
      ],
    ),
  );
}

void _onDocProviderChanged(bool value) {
  final engineId = PlatformDispatcher.instance.engineId;
  if (engineId != null) {
    AndroidHelper.updateDocProvider(engineId, value);
  }
}

String? _normalizeHkProxyUrl(String value) {
  final trimmed = value.trim();
  if (trimmed.isEmpty) {
    return '';
  }
  final uri = Uri.tryParse(trimmed);
  if (uri == null ||
      !uri.hasScheme ||
      (uri.scheme != 'http' && uri.scheme != 'https') ||
      uri.host.isEmpty) {
    return null;
  }
  if ((uri.path.isNotEmpty && uri.path != '/') ||
      uri.hasQuery ||
      uri.hasFragment) {
    return null;
  }
  return '${uri.scheme}://${uri.authority}';
}

void _showHkProxyDialog(BuildContext context, VoidCallback setState) {
  final textController = TextEditingController(text: Pref.apiHKUrl);
  String? checkText;
  bool? isAvailable;
  bool isChecking = false;
  showDesignDialog(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, dialogSetState) => DesignAlertDialog(
        titleIconRole: AppIconRole.publicWeb,
        title: const Text('港澳台代理链接'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: 12,
          children: [
            TextField(
              controller: textController,
              autofocus: true,
              keyboardType: TextInputType.url,
              decoration: const InputDecoration(
                hintText: '留空清除，或输入根地址如:https://app.bilibili.com',
              ),
            ),
            if (checkText != null)
              Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  checkText!,
                  style: TextStyle(
                    color: isAvailable == null
                        ? Theme.of(context).colorScheme.outline
                        : isAvailable!
                        ? Theme.of(context).colorScheme.primary
                        : Theme.of(context).colorScheme.error,
                    fontSize: 13,
                  ),
                ),
              ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: Get.back,
            child: Text(
              '取消',
              style: TextStyle(
                color: Theme.of(context).colorScheme.outline,
              ),
            ),
          ),
          TextButton(
            onPressed: isChecking
                ? null
                : () async {
                    final normalized = _normalizeHkProxyUrl(
                      textController.text,
                    );
                    if (normalized == null) {
                      dialogSetState(() {
                        isAvailable = false;
                        checkText = '链接格式错误';
                      });
                      return;
                    }
                    if (normalized.isEmpty) {
                      dialogSetState(() {
                        isAvailable = null;
                        checkText = '未填写代理地址';
                      });
                      return;
                    }

                    dialogSetState(() {
                      isChecking = true;
                      isAvailable = null;
                      checkText = '检查中...';
                    });

                    final result = await HkApi.check(normalized);
                    if (!context.mounted) return;
                    dialogSetState(() {
                      isChecking = false;
                      isAvailable = result.available;
                      checkText = result.available
                          ? '可用，${result.latencyMs} ms'
                          : '不可用${result.latencyMs != null ? '，${result.latencyMs} ms' : ''}：${result.message}';
                    });
                  },
            child: Text(isChecking ? '检查中...' : '检查'),
          ),
          TextButton(
            onPressed: () async {
              final normalized = _normalizeHkProxyUrl(
                textController.text,
              );
              if (normalized == null) {
                SmartDialog.showToast('代理链接格式错误');
                return;
              }
              Get.back();
              await GStorage.setting.put(
                SettingBoxKey.apiHKUrl,
                normalized,
              );
              setState();
            },
            child: const Text('确定'),
          ),
        ],
      ),
    ),
  ).whenComplete(textController.dispose);
}

