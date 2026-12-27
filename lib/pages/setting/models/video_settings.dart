import 'dart:io' show Platform;

import 'package:PiliPlus/models/common/video/base_quality.dart';
import 'package:PiliPlus/models/common/video/cdn_type.dart';
import 'package:PiliPlus/models/common/video/video_decode_type.dart';
import 'package:PiliPlus/pages/setting/models/model.dart';
import 'package:PiliPlus/pages/setting/widgets/ordered_multi_select_dialog.dart';
import 'package:PiliPlus/pages/setting/widgets/select_dialog.dart';
import 'package:PiliPlus/plugin/pl_player/models/audio_output_type.dart';
import 'package:PiliPlus/plugin/pl_player/models/hwdec_type.dart';
import 'package:PiliPlus/plugin/pl_player/models/video_output.dart';
import 'package:PiliPlus/services/gpu/gpu_acceleration_manager.dart';
import 'package:PiliPlus/services/playback_device_manager.dart';
import 'package:PiliPlus/utils/app_theme_icons.dart';
import 'package:PiliPlus/utils/design_style.dart';
import 'package:PiliPlus/utils/filtering_text.dart';
import 'package:PiliPlus/utils/platform_utils.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:PiliPlus/utils/video_utils.dart';
import 'package:flutter/services.dart' show FilteringTextInputFormatter;
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:material_design_icons_flutter/material_design_icons_flutter.dart';
import 'package:material_ui/material_ui.dart';

List<SettingsModel> get videoSettings => [
  const SectionModel(
    title: '画质、音质与大会员试看',
    leading: Icon(Icons.high_quality_outlined),
  ),
  const SwitchModel(
    title: '免登录1080P',
    subtitle: '免登录查看1080P视频',
    leading: Icon(Icons.hd_outlined),
    setKey: SettingBoxKey.p1080,
    defaultVal: true,
  ),
  const SwitchModel(
    title: '解锁试看画质',
    subtitle: '非大会员账号通过试看机制体验高规格画质（需登录账号）',
    leading: Icon(Icons.auto_awesome_outlined),
    setKey: SettingBoxKey.trialVipQuality,
    defaultVal: true,
  ),
  NormalModel(
    title: '默认画质',
    leading: const Icon(Icons.video_settings_outlined),
    getSubtitle: () =>
        '当前画质：${VideoQuality.fromCode(Pref.defaultVideoQa).desc}',
    onTap: _showVideoQaDialog,
  ),
  NormalModel(
    title: '蜂窝网络画质',
    leading: const Icon(Icons.video_settings_outlined),
    getSubtitle: () =>
        '当前画质：${VideoQuality.fromCode(Pref.defaultVideoQaCellular).desc}',
    onTap: _showVideoCellularQaDialog,
  ),
  NormalModel(
    title: '默认音质',
    leading: const Icon(Icons.music_video_outlined),
    getSubtitle: () =>
        '当前音质：${AudioQuality.fromCode(Pref.defaultAudioQa).desc}',
    onTap: _showAudioQaDialog,
  ),
  NormalModel(
    title: '蜂窝网络音质',
    leading: const Icon(Icons.music_video_outlined),
    getSubtitle: () =>
        '当前音质：${AudioQuality.fromCode(Pref.defaultAudioQaCellular).desc}',
    onTap: _showAudioCellularQaDialog,
  ),
  NormalModel(
    title: '直播默认画质',
    leading: const Icon(Icons.video_settings_outlined),
    getSubtitle: () => '当前画质：${LiveQuality.fromCode(Pref.liveQuality).desc}',
    onTap: _showLiveQaDialog,
  ),
  NormalModel(
    title: '蜂窝网络直播默认画质',
    leading: const Icon(Icons.video_settings_outlined),
    getSubtitle: () =>
        '当前画质：${LiveQuality.fromCode(Pref.liveQualityCellular).desc}',
    onTap: _showLiveCellularQaDialog,
  ),
  const SectionModel(
    title: '网络线路与 CDN 测速',
    leading: Icon(Icons.speed),
  ),
  NormalModel(
    title: 'B站定向流量支持',
    subtitle: '若套餐含B站定向流量，则会自动使用。可查阅运营商的流量记录确认。',
    leading: const Icon(Icons.perm_data_setting_outlined),
    getTrailing: (theme) => Chip(
      label: const Text('自动识别'),
      visualDensity: VisualDensity.compact,
      side: BorderSide(color: theme.colorScheme.outlineVariant),
    ),
    onTap: (_, _) => SmartDialog.showToast('免流流量由运营商线路与 B 站 CDN 自动识别'),
  ),
  NormalModel(
    title: 'CDN 设置',
    leading: const Icon(MdiIcons.cloudPlusOutline),
    getSubtitle: () =>
        '当前使用：${VideoUtils.cdnService.desc}，部分 CDN 可能失效，如无法播放请尝试切换',
    onTap: _showCDNDialog,
  ),
  NormalModel(
    title: '直播 CDN 设置',
    leading: const Icon(MdiIcons.cloudPlusOutline),
    getSubtitle: () => '当前使用：${Pref.liveCdnUrl ?? "默认"}',
    onTap: _showLiveCDNDialog,
  ),
  const SwitchModel(
    title: 'CDN 测速',
    leading: Icon(Icons.speed),
    subtitle: '打开 CDN 设置弹窗时自动测速并推荐最快节点',
    setKey: SettingBoxKey.cdnSpeedTest,
    defaultVal: true,
  ),
  const SwitchModel(
    title: 'CDN 串行测速',
    leading: Icon(Icons.format_list_numbered_rounded),
    subtitle: '逐个节点独立测速，低带宽下结果更严谨；关闭后 4 路并发测速',
    setKey: SettingBoxKey.cdnSpeedTestSerial,
    defaultVal: true,
  ),
  SwitchModel(
    title: '音频不跟随 CDN 设置',
    subtitle: '直接采用备用 URL，可解决部分视频无声',
    leading: const Icon(MdiIcons.musicNotePlus),
    setKey: SettingBoxKey.disableAudioCDN,
    defaultVal: false,
    onChanged: (value) => VideoUtils.disableAudioCDN = value,
  ),
  const SectionModel(
    title: '解码、缓冲与渲染性能',
    leading: Icon(Icons.memory_outlined),
  ),
  const SwitchModel(
    title: '开启硬解',
    subtitle: '以较低功耗播放视频，若异常卡死请关闭',
    leading: Icon(Icons.flash_on_outlined),
    setKey: SettingBoxKey.enableHA,
    defaultVal: true,
  ),
  NormalModel(
    title: '首选解码格式',
    leading: const Icon(Icons.movie_creation_outlined),
    getSubtitle: () =>
        '首选解码格式：${(Pref.preferCodecs.map((i) => i.name).join(","))}，请根据设备支持情况与需求调整',
    onTap: _showCodecsDialog,
  ),
  NormalModel(
    title: '蜂窝网络首选解码格式',
    leading: const Icon(Icons.movie_creation_outlined),
    getSubtitle: () =>
        '首选解码格式：${(Pref.preferCodecsCellular.map((i) => i.name).join(","))}，请根据设备支持情况与需求调整',
    onTap: _showCellularCodecsDialog,
  ),
  if (Platform.isAndroid)
    NormalModel(
      title: '音频输出设备',
      leading: const Icon(Icons.speaker_outlined),
      getSubtitle: () => '当前：${Pref.audioOutput}',
      onTap: _showAudioOutputDialog,
    ),
  NormalModel(
    title: '自定义播放设备',
    leading: const Icon(Icons.speaker_group_outlined),
    getSubtitle: () {
      final manager = PlaybackDeviceManager.instance;
      final preferred = manager.preferredAudioProfile;
      final count = manager.devices.value.length;
      if (preferred != null) {
        return '默认：${preferred.name}（共 $count 个已配置设备，视频/直播内可直接切换）';
      }
      return count > 0
          ? '已配置 $count 个自定义设备，支持在视频与直播播放器内直接切换与投屏'
          : '预设自定义音频输出与 DLNA 投屏设备，支持视频/直播内直接切换';
    },
    onTap: (context, setState) async {
      await Get.toNamed('/playbackDevices');
      setState();
    },
  ),
  NormalModel(
    title: '缓冲大小',
    leading: const Icon(Icons.storage_outlined),
    getSubtitle: () =>
        '当前：${Pref.bufferSize}MB。前向缓存默认移动端 128MB、桌面端 256MB。核显或显存低于 2GB 时可能会再限制这个值。',
    onTap: _showBufferSizeDialog,
  ),
  NormalModel(
    title: '缓冲时长',
    leading: const Icon(Icons.av_timer),
    getSubtitle: () =>
        '当前：${Pref.bufferSec}s。缓存时长默认 120 秒。实际预读约 8–20 秒，倍速时最高约 40 秒，避免拖动和变速卡顿。',
    onTap: _showBufferSecDialog,
  ),
  NormalModel(
    title: '直播缓冲大小',
    leading: const Icon(Icons.storage_outlined),
    getSubtitle: () =>
        '当前：${Pref.liveBufferSize > 0 ? '${Pref.liveBufferSize}MB' : '跟随缓冲大小（${(Pref.bufferSize * 2).clamp(32.0, 2048.0).toStringAsFixed(0)}MB）'}。仅对直播流生效，为0时使用缓冲大小的2倍（此选项即mpv的--demuxer-max-bytes）',
    onTap: _showLiveBufferSizeDialog,
  ),
  NormalModel(
    title: '直播缓冲时长',
    leading: const Icon(Icons.av_timer),
    getSubtitle: () =>
        '当前：${Pref.liveBufferSec > 0 ? '${Pref.liveBufferSec}s' : '不限制'}。仅对直播流生效，大于0时可限制直播缓冲时长以降低延迟（此选项即mpv的--cache-secs）',
    onTap: _showLiveBufferSecDialog,
  ),
  NormalModel(
    title: '自动同步',
    leading: const Icon(Icons.sync_rounded),
    getSubtitle: () => '当前：${Pref.autosync}（此项即mpv的--autosync）',
    onTap: _showAutoSyncDialog,
  ),
  NormalModel(
    title: '视频同步',
    leading: const Icon(Icons.view_timeline_outlined),
    getSubtitle: () => '当前：${Pref.videoSync}（此项即mpv的--video-sync）',
    onTap: _showVideoSyncDialog,
  ),
  NormalModel(
    title: '硬解模式',
    leading: const Icon(Icons.memory_outlined),
    getSubtitle: () => '当前：${Pref.hardwareDecoding}（此项即mpv的--hwdec）',
    onTap: _showHwDecDialog,
  ),
  NormalModel(
    title: '视频输出',
    leading: const Icon(Icons.video_settings_outlined),
    getSubtitle: () =>
        '当前：${Pref.videoOutput.isEmpty ? '默认' : Pref.videoOutput}（此项即mpv的--vo）',
    onTap: _showVideoOutputDialog,
  ),
  if (PlatformUtils.isDesktop)
    NormalModel(
      title: '渲染 GPU 与硬件性能配置',
      leading: const Icon(Icons.developer_board_outlined),
      getSubtitle: () => GpuAccelerationManager.gpuSettingSubtitle,
      onTap: (context, setState) async {
        await Get.toNamed('/gpuSetting');
        setState();
      },
    ),
];

Future<void> _showCDNDialog(BuildContext context, VoidCallback setState) async {
  final res = await showDesignDialog<CDNService>(
    context: context,
    builder: (context) => const CdnSelectDialog(),
  );
  if (res != null) {
    VideoUtils.cdnService = res;
    await GStorage.setting.put(SettingBoxKey.CDNService, res.name);
    setState();
  }
}

Future<void> _showLiveCDNDialog(
  BuildContext context,
  VoidCallback setState,
) async {
  String host = Pref.liveCdnUrl ?? '';
  String? res = await showDesignDialog<String>(
    context: context,
    builder: (context) => DesignAlertDialog(
      titleIconRole: AppIconRole.cloud,
      title: const Text('输入CDN host'),
      content: TextFormField(
        initialValue: host,
        autofocus: true,
        onChanged: (value) => host = value,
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
          onPressed: () => Get.back(result: host),
          child: const Text('确定'),
        ),
      ],
    ),
  );
  if (res != null) {
    res = res.trim();
    if (res.isEmpty) {
      res = null;
      await GStorage.setting.delete(SettingBoxKey.liveCdnUrl);
    } else {
      if (!res.startsWith('http://') && !res.startsWith('https://')) {
        res = 'https://$res';
      }
      await GStorage.setting.put(SettingBoxKey.liveCdnUrl, res);
    }
    VideoUtils.liveCdnUrl = res;
    setState();
  }
}

Future<void> _showVideoQaDialog(
  BuildContext context,
  VoidCallback setState,
) async {
  final res = await showDesignDialog<int>(
    context: context,
    builder: (context) => SelectDialog<int>(
      title: '默认画质',
      value: Pref.defaultVideoQa,
      values: VideoQuality.values.map((e) => (e.code, e.desc)).toList(),
    ),
  );
  if (res != null) {
    await GStorage.setting.put(SettingBoxKey.defaultVideoQa, res);
    setState();
  }
}

Future<void> _showVideoCellularQaDialog(
  BuildContext context,
  VoidCallback setState,
) async {
  final res = await showDesignDialog<int>(
    context: context,
    builder: (context) => SelectDialog<int>(
      title: '蜂窝网络画质',
      value: Pref.defaultVideoQaCellular,
      values: VideoQuality.values.map((e) => (e.code, e.desc)).toList(),
    ),
  );
  if (res != null) {
    await GStorage.setting.put(
      SettingBoxKey.defaultVideoQaCellular,
      res,
    );
    setState();
  }
}

Future<void> _showAudioQaDialog(
  BuildContext context,
  VoidCallback setState,
) async {
  final res = await showDesignDialog<int>(
    context: context,
    builder: (context) => SelectDialog<int>(
      title: '默认音质',
      value: Pref.defaultAudioQa,
      values: AudioQuality.values.map((e) => (e.code, e.desc)).toList(),
    ),
  );
  if (res != null) {
    await GStorage.setting.put(SettingBoxKey.defaultAudioQa, res);
    setState();
  }
}

Future<void> _showAudioCellularQaDialog(
  BuildContext context,
  VoidCallback setState,
) async {
  final res = await showDesignDialog<int>(
    context: context,
    builder: (context) => SelectDialog<int>(
      title: '蜂窝网络音质',
      value: Pref.defaultAudioQaCellular,
      values: AudioQuality.values.map((e) => (e.code, e.desc)).toList(),
    ),
  );
  if (res != null) {
    await GStorage.setting.put(
      SettingBoxKey.defaultAudioQaCellular,
      res,
    );
    setState();
  }
}

Future<void> _showLiveQaDialog(
  BuildContext context,
  VoidCallback setState,
) async {
  final res = await showDesignDialog<int>(
    context: context,
    builder: (context) => SelectDialog<int>(
      title: '直播默认画质',
      value: Pref.liveQuality,
      values: LiveQuality.values.map((e) => (e.code, e.desc)).toList(),
    ),
  );
  if (res != null) {
    await GStorage.setting.put(SettingBoxKey.liveQuality, res);
    setState();
  }
}

Future<void> _showLiveCellularQaDialog(
  BuildContext context,
  VoidCallback setState,
) async {
  final res = await showDesignDialog<int>(
    context: context,
    builder: (context) => SelectDialog<int>(
      title: '蜂窝网络直播默认画质',
      value: Pref.liveQualityCellular,
      values: LiveQuality.values.map((e) => (e.code, e.desc)).toList(),
    ),
  );
  if (res != null) {
    await GStorage.setting.put(SettingBoxKey.liveQualityCellular, res);
    setState();
  }
}

Future<void> _showCodecsDialog(
  BuildContext context,
  VoidCallback setState,
) async {
  final res = await showDesignDialog<List<VideoDecodeFormatType>>(
    context: context,
    builder: (context) => OrderedMultiSelectDialog<VideoDecodeFormatType>(
      title: const Text('首选解码格式'),
      initValues: Pref.preferCodecs,
      values: {for (final e in VideoDecodeFormatType.values) e: e.name},
    ),
  );
  if (res != null && res.isNotEmpty) {
    await GStorage.setting.put(
      SettingBoxKey.preferCodecs,
      res.map((i) => i.name).toList(),
    );
    setState();
  }
}

Future<void> _showCellularCodecsDialog(
  BuildContext context,
  VoidCallback setState,
) async {
  final res = await showDesignDialog<List<VideoDecodeFormatType>>(
    context: context,
    builder: (context) => OrderedMultiSelectDialog<VideoDecodeFormatType>(
      title: const Text('蜂窝网络首选解码格式'),
      initValues: Pref.preferCodecsCellular,
      values: {for (final e in VideoDecodeFormatType.values) e: e.name},
    ),
  );
  if (res != null && res.isNotEmpty) {
    await GStorage.setting.put(
      SettingBoxKey.preferCodecsCellular,
      res.map((i) => i.name).toList(),
    );
    setState();
  }
}

Future<void> _showAudioOutputDialog(
  BuildContext context,
  VoidCallback setState,
) async {
  final values = {for (final e in AudioOutput.values) e.name: e.label};
  final res = await showDesignDialog<List<String>>(
    context: context,
    builder: (context) => OrderedMultiSelectDialog<String>(
      title: const Text('音频输出设备'),
      initValues: Pref.audioOutput.split(',').where(values.containsKey),
      values: values,
    ),
  );
  if (res != null && res.isNotEmpty) {
    await GStorage.setting.put(
      SettingBoxKey.audioOutput,
      res.join(','),
    );
    setState();
  }
}

Future<void> _showVideoSyncDialog(
  BuildContext context,
  VoidCallback setState,
) async {
  final res = await showDesignDialog<String>(
    context: context,
    builder: (context) => SelectDialog<String>(
      title: '视频同步',
      value: Pref.videoSync,
      values: const [
        'audio',
        'display-resample',
        'display-resample-vdrop',
        'display-resample-desync',
        'display-tempo',
        'display-vdrop',
        'display-adrop',
        'display-desync',
        'desync',
      ].map((e) => (e, e)).toList(),
    ),
  );
  if (res != null) {
    await GStorage.setting.put(SettingBoxKey.videoSync, res);
    setState();
  }
}

@visibleForTesting
List<HwDecType> supportedHwDecTypesForPlatform({
  bool? isAndroid,
  bool? isIOS,
  bool? isWindows,
  bool? isLinux,
  bool? isMacOS,
}) {
  final and = isAndroid ?? Platform.isAndroid;
  final ios = isIOS ?? Platform.isIOS;
  final win = isWindows ?? Platform.isWindows;
  final lin = isLinux ?? Platform.isLinux;
  final mac = isMacOS ?? Platform.isMacOS;

  return HwDecType.values.where((e) {
    return switch (e) {
      HwDecType.no ||
      HwDecType.auto ||
      HwDecType.autoSafe ||
      HwDecType.autoCopy ||
      HwDecType.vulkan ||
      HwDecType.vulkanCopy => true,
      HwDecType.d3d12va ||
      HwDecType.d3d12vaCopy ||
      HwDecType.d3d11va ||
      HwDecType.d3d11vaCopy ||
      HwDecType.dxva2 ||
      HwDecType.dxva2Copy => win,
      HwDecType.videotoolbox || HwDecType.videotoolboxCopy => ios || mac,
      HwDecType.vaapi ||
      HwDecType.vaapiCopy ||
      HwDecType.drm ||
      HwDecType.drmCopy ||
      HwDecType.vdpau ||
      HwDecType.vdpauCopy => lin,
      HwDecType.nvdec ||
      HwDecType.nvdecCopy ||
      HwDecType.cuda ||
      HwDecType.cudaCopy ||
      HwDecType.amf ||
      HwDecType.amfCopy ||
      HwDecType.qsv ||
      HwDecType.qsvCopy => win || lin,
      HwDecType.mediacodec || HwDecType.mediacodecCopy => and,
      HwDecType.rkmpp => and || lin,
      HwDecType.crystalhd => win || lin || mac,
    };
  }).toList();
}

@visibleForTesting
List<VoType> supportedVoTypesForPlatform({
  bool? isAndroid,
  bool? isIOS,
  bool? isWindows,
  bool? isLinux,
  bool? isMacOS,
}) {
  final and = isAndroid ?? Platform.isAndroid;
  final ios = isIOS ?? Platform.isIOS;
  final win = isWindows ?? Platform.isWindows;
  final lin = isLinux ?? Platform.isLinux;
  final mac = isMacOS ?? Platform.isMacOS;

  return VoType.values.where((e) {
    return switch (e) {
      VoType.gpu || VoType.gpuNext => true,
      VoType.sdl => win || lin || mac,
      VoType.direct3d => win,
      VoType.xv ||
      VoType.x11 ||
      VoType.vdpau ||
      VoType.dmabufWayland ||
      VoType.vaapi ||
      VoType.drm ||
      VoType.wlshm => lin,
      VoType.mediacodecEmbed => and && !ios,
    };
  }).toList();
}

Future<void> _showHwDecDialog(
  BuildContext context,
  VoidCallback setState,
) async {
  final values = {
    for (final e in supportedHwDecTypesForPlatform())
      e.hwdec: '${e.hwdec}\n${e.desc}',
  };
  final res = await showDesignDialog<List<String>>(
    context: context,
    builder: (context) => OrderedMultiSelectDialog<String>(
      title: const Text('硬解模式'),
      initValues: Pref.hardwareDecoding.split(',').where(values.containsKey),
      values: values,
    ),
  );
  if (res != null && res.isNotEmpty) {
    await GStorage.setting.put(
      SettingBoxKey.hardwareDecoding,
      res.join(','),
    );
    setState();
  }
}

Future<void> _showVideoOutputDialog(
  BuildContext context,
  VoidCallback setState,
) async {
  final values = {
    for (final e in supportedVoTypesForPlatform()) e.vo: '${e.vo}\n${e.desc}',
  };
  final res = await showDesignDialog<List<String>>(
    context: context,
    builder: (context) => OrderedMultiSelectDialog<String>(
      title: const Text('视频输出'),
      initValues: Pref.videoOutput.isEmpty
          ? const []
          : Pref.videoOutput.split(',').where(values.containsKey),
      values: values,
    ),
  );
  if (res != null) {
    await GStorage.setting.put(
      SettingBoxKey.videoOutput,
      res.join(','),
    );
    setState();
  }
}

void _showAutoSyncDialog(BuildContext context, VoidCallback setState) {
  String autosync = Pref.autosync.toString();
  showDesignDialog(
    context: context,
    builder: (context) => DesignAlertDialog(
      titleIconRole: AppIconRole.sync,
      title: const Text('自动同步'),
      content: TextFormField(
        autofocus: true,
        initialValue: autosync,
        keyboardType: TextInputType.number,
        onChanged: (value) => autosync = value,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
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
            final parsed = int.tryParse(autosync.trim());
            if (parsed == null || parsed < 0) {
              SmartDialog.showToast('请输入非负整数');
              return;
            }
            Get.back();
            await GStorage.setting.put(
              SettingBoxKey.autosync,
              parsed.toString(),
            );
            setState();
          },
          child: const Text('确定'),
        ),
      ],
    ),
  );
}

void _showDecimalDialog(
  BuildContext context,
  VoidCallback setState, {
  required String key,
  required double defVal,
  required String title,
  required String? suffix,
  required double min,
  required double max,
}) {
  String value = (GStorage.setting.get(key) ?? defVal).toString();
  showDesignDialog(
    context: context,
    builder: (context) => DesignAlertDialog(
      titleIconRole: AppIconRole.tune,
      title: Text(title),
      content: TextFormField(
        autofocus: true,
        initialValue: value,
        keyboardType: const .numberWithOptions(decimal: true),
        onChanged: (val) => value = val,
        inputFormatters: FilteringText.decimal,
        decoration: InputDecoration(
          suffixText: suffix,
          helperText: '有效范围：$min ~ $max${suffix ?? ''}',
        ),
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
            final val = double.tryParse(value.trim());
            if (val == null || !val.isFinite) {
              SmartDialog.showToast('请输入有效数字');
              return;
            }
            if (val < min || val > max) {
              SmartDialog.showToast('请输入 $min ~ $max 之间的数值');
              return;
            }
            Get.back();
            await GStorage.setting.put(key, val);
            setState();
          },
          child: const Text('确定'),
        ),
      ],
    ),
  );
}

void _showBufferSizeDialog(BuildContext context, VoidCallback setState) =>
    _showDecimalDialog(
      context,
      setState,
      key: SettingBoxKey.bufferSize,
      defVal: Pref.bufferSize,
      title: '缓冲大小',
      suffix: 'MB',
      min: 32.0,
      max: 2048.0,
    );

void _showBufferSecDialog(BuildContext context, VoidCallback setState) =>
    _showDecimalDialog(
      context,
      setState,
      key: SettingBoxKey.bufferSec,
      defVal: Pref.bufferSec,
      title: '缓冲时长',
      suffix: 's',
      min: 8.0,
      max: 300.0,
    );

void _showLiveBufferSizeDialog(BuildContext context, VoidCallback setState) =>
    _showDecimalDialog(
      context,
      setState,
      key: SettingBoxKey.liveBufferSize,
      defVal: Pref.liveBufferSize,
      title: '直播缓冲大小',
      suffix: 'MB',
      min: 0.0,
      max: 2048.0,
    );

void _showLiveBufferSecDialog(BuildContext context, VoidCallback setState) =>
    _showDecimalDialog(
      context,
      setState,
      key: SettingBoxKey.liveBufferSec,
      defVal: Pref.liveBufferSec,
      title: '直播缓冲时长',
      suffix: 's',
      min: 0.0,
      max: 300.0,
    );
