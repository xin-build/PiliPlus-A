import 'package:PiliPlus/pages/setting/widgets/setting_ui_kit.dart';
import 'package:PiliPlus/plugin/pl_player/controller.dart';
import 'package:PiliPlus/services/playback_device_manager.dart';
import 'package:PiliPlus/utils/app_theme_icons.dart';
import 'package:PiliPlus/utils/design_style.dart';
import 'package:flutter/services.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';

typedef CastUrlResolver = Future<({String? url, String? title})?> Function();

/// 在设置或播放器内弹窗创建/编辑自定义播放设备（音频输出配置或 DLNA 投屏设备）。
Future<CustomPlaybackDevice?> showCustomPlaybackDeviceEditor(
  BuildContext context, {
  CustomPlaybackDevice? initial,
  List<AudioDevice> detectedAudioDevices = const [],
}) {
  return showDesignDialog<CustomPlaybackDevice>(
    context: context,
    builder: (ctx) => _CustomPlaybackDeviceEditorDialog(
      initial: initial,
      detectedAudioDevices: detectedAudioDevices,
    ),
  );
}

class _CustomPlaybackDeviceEditorDialog extends StatefulWidget {
  const _CustomPlaybackDeviceEditorDialog({
    this.initial,
    this.detectedAudioDevices = const [],
  });

  final CustomPlaybackDevice? initial;
  final List<AudioDevice> detectedAudioDevices;

  @override
  State<_CustomPlaybackDeviceEditorDialog> createState() =>
      _CustomPlaybackDeviceEditorDialogState();
}

class _CustomPlaybackDeviceEditorDialogState
    extends State<_CustomPlaybackDeviceEditorDialog> {
  late CustomPlaybackDeviceKind _kind;
  late final TextEditingController _nameCtr;
  late final TextEditingController _audioNameCtr;
  late final TextEditingController _audioDescCtr;
  late final TextEditingController _dlnaUrlCtr;
  late final TextEditingController _noteCtr;
  String _preferredAo = 'auto';
  String _audioChannels = 'auto';
  bool _enablePresetVol = false;
  double _presetVol = 100.0;

  @override
  void initState() {
    super.initState();
    final init = widget.initial;
    _kind = init?.kind ?? CustomPlaybackDeviceKind.audioOutput;
    _nameCtr = TextEditingController(text: init?.name ?? '');
    _audioNameCtr = TextEditingController(text: init?.audioDeviceName ?? 'auto');
    _audioDescCtr = TextEditingController(text: init?.audioDeviceDesc ?? '');
    _dlnaUrlCtr = TextEditingController(text: init?.dlnaLocationUrl ?? '');
    _noteCtr = TextEditingController(text: init?.note ?? '');
    _preferredAo = (init?.preferredAo?.isNotEmpty == true)
        ? init!.preferredAo!
        : 'auto';
    _audioChannels = (init?.audioChannels?.isNotEmpty == true)
        ? init!.audioChannels!
        : 'auto';
    _enablePresetVol = init?.volumePercent != null;
    _presetVol = (init?.volumePercent ?? 100.0).clamp(0.0, 200.0);
  }

  @override
  void dispose() {
    _nameCtr.dispose();
    _audioNameCtr.dispose();
    _audioDescCtr.dispose();
    _dlnaUrlCtr.dispose();
    _noteCtr.dispose();
    super.dispose();
  }

  void _submit() {
    final name = _nameCtr.text.trim();
    if (name.isEmpty) {
      SmartDialog.showToast('请输入设备名称');
      return;
    }
    if (_kind == CustomPlaybackDeviceKind.dlnaRenderer) {
      final rawUrl = _dlnaUrlCtr.text.trim();
      final uri = Uri.tryParse(rawUrl);
      if (uri == null ||
          !uri.hasScheme ||
          (uri.scheme != 'http' && uri.scheme != 'https') ||
          uri.host.isEmpty) {
        SmartDialog.showToast('请输入有效的 http(s)://... 设备描述地址');
        return;
      }
      Navigator.of(context).pop(
        CustomPlaybackDevice(
          id: widget.initial?.id ?? PlaybackDeviceManager.newId(),
          name: name,
          kind: CustomPlaybackDeviceKind.dlnaRenderer,
          dlnaLocationUrl: rawUrl,
          note: _noteCtr.text.trim(),
        ),
      );
      return;
    }

    final audioName = _audioNameCtr.text.trim().isEmpty
        ? 'auto'
        : _audioNameCtr.text.trim();
    Navigator.of(context).pop(
      CustomPlaybackDevice(
        id: widget.initial?.id ?? PlaybackDeviceManager.newId(),
        name: name,
        kind: CustomPlaybackDeviceKind.audioOutput,
        audioDeviceName: audioName,
        audioDeviceDesc: _audioDescCtr.text.trim(),
        preferredAo: _preferredAo == 'auto' ? null : _preferredAo,
        audioChannels: _audioChannels == 'auto' ? null : _audioChannels,
        volumePercent: _enablePresetVol ? _presetVol.roundToDouble() : null,
        note: _noteCtr.text.trim(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = ColorScheme.of(context);
    final mq = MediaQuery.sizeOf(context);
    final maxW = (mq.width - 40).clamp(260.0, 480.0);
    final backends = PlaybackDeviceManager.recommendedAudioBackends();
    const channels = ['auto', 'stereo', '5.1', '7.1'];

    return DesignAlertDialog(
      titleIconRole: _kind == CustomPlaybackDeviceKind.dlnaRenderer
          ? AppIconRole.cast
          : AppIconRole.speaker,
      maxWidth: maxW,
      title: Text(widget.initial == null ? '添加自定义播放设备' : '编辑播放设备'),
      content: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: maxW,
          maxHeight: (mq.height * 0.68).clamp(220.0, 520.0),
        ),
        child: SizedBox(
          width: maxW,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (widget.initial == null) ...[
                  DesignSegmented<CustomPlaybackDeviceKind>(
                    value: _kind,
                    onChanged: (k) => setState(() => _kind = k),
                    options: const [
                      DesignSegmentedOption(
                        value: CustomPlaybackDeviceKind.audioOutput,
                        iconRole: AppIconRole.speaker,
                        label: '音频设备',
                      ),
                      DesignSegmentedOption(
                        value: CustomPlaybackDeviceKind.dlnaRenderer,
                        iconRole: AppIconRole.cast,
                        label: 'DLNA 投屏',
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                ],
                TextField(
                  controller: _nameCtr,
                  decoration: InputDecoration(
                    labelText: '设备名称',
                    hintText: _kind == CustomPlaybackDeviceKind.audioOutput
                        ? '例如：桌面音箱 / 蓝牙降噪耳机 / USB DAC'
                        : '例如：客厅电视 / 卧室投影仪',
                    border: const OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 12),
                if (_kind == CustomPlaybackDeviceKind.audioOutput) ...[
                  if (widget.detectedAudioDevices.isNotEmpty) ...[
                    Text(
                      '从当前检测到的硬件设备快速填入：',
                      style: TextStyle(
                        fontSize: 12,
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final dev in widget.detectedAudioDevices.take(8))
                          DesignActionChip(
                            label: Text(
                              dev.description.isNotEmpty
                                  ? dev.description
                                  : dev.name,
                              overflow: TextOverflow.ellipsis,
                            ),
                            onPressed: () {
                              setState(() {
                                _audioNameCtr.text = dev.name;
                                _audioDescCtr.text = dev.description;
                                if (_nameCtr.text.trim().isEmpty) {
                                  _nameCtr.text = dev.description.isNotEmpty
                                      ? dev.description
                                      : dev.name;
                                }
                              });
                            },
                          ),
                      ],
                    ),
                    const SizedBox(height: 10),
                  ],
                  TextField(
                    controller: _audioNameCtr,
                    decoration: const InputDecoration(
                      labelText: '音频设备标识 / 匹配关键字',
                      hintText: 'auto 或硬件设备 ID / 名称关键字',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _audioDescCtr,
                    decoration: const InputDecoration(
                      labelText: '设备说明 / 二次匹配词（可选）',
                      hintText: '例如：Realtek / Sony WH-1000XM5',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    '音频输出驱动（ao）',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: cs.primary,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final ao in backends)
                        DesignChoiceChip(
                          label: Text(ao == 'auto' ? '自动' : ao),
                          selected: _preferredAo == ao,
                          onSelected: (_) => setState(() => _preferredAo = ao),
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text(
                    '声道输出模式',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: cs.primary,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final ch in channels)
                        DesignChoiceChip(
                          label: Text(ch == 'auto' ? '自动' : ch),
                          selected: _audioChannels == ch,
                          onSelected: (_) =>
                              setState(() => _audioChannels = ch),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  DesignSwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    value: _enablePresetVol,
                    title: const Text('切换时自动应用预设音量'),
                    onChanged: (v) => setState(() => _enablePresetVol = v),
                  ),
                  if (_enablePresetVol) ...[
                    Row(
                      children: [
                        Expanded(
                          child: Slider(
                            value: _presetVol,
                            min: 0,
                            max: 150,
                            divisions: 30,
                            label: '${_presetVol.round()}%',
                            onChanged: (v) => setState(() => _presetVol = v),
                          ),
                        ),
                        SizedBox(
                          width: 48,
                          child: Text(
                            '${_presetVol.round()}%',
                            textAlign: TextAlign.end,
                            style: TextStyle(
                              fontWeight: FontWeight.w600,
                              color: cs.primary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ] else ...[
                  TextField(
                    controller: _dlnaUrlCtr,
                    keyboardType: TextInputType.url,
                    decoration: const InputDecoration(
                      labelText: 'DLNA 描述地址（LOCATION XML URL）',
                      hintText: 'http://192.168.1.88:49152/description.xml',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _noteCtr,
                    decoration: const InputDecoration(
                      labelText: '备注（可选）',
                      hintText: '例如：4K 客厅大屏 · 不支持局域网组播时直连',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                ],
                if (_kind == CustomPlaybackDeviceKind.audioOutput) ...[
                  const SizedBox(height: 10),
                  TextField(
                    controller: _noteCtr,
                    decoration: const InputDecoration(
                      labelText: '备注（可选）',
                      hintText: '例如：深夜静音 / 高音质监听',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text('取消', style: TextStyle(color: cs.outline)),
        ),
        FilledButton(
          onPressed: _submit,
          child: const Text('保存'),
        ),
      ],
    );
  }
}

/// 在视频或直播间内直接打开的「播放设备与投屏」快速切换面板。
Future<void> showPlaybackDeviceSheet(
  BuildContext context, {
  PlPlayerController? plPlayerController,
  String? mediaUrl,
  String? mediaTitle,
  CastUrlResolver? resolveCastUrl,
}) {
  final player = plPlayerController?.videoPlayerController;
  return showDesignBottomSheet<void>(
    context: context,
    useSafeArea: true,
    isScrollControlled: true,
    builder: (ctx) => _PlaybackDeviceSheetBody(
      plPlayerController: plPlayerController,
      player: player,
      mediaUrl: mediaUrl,
      mediaTitle: mediaTitle,
      resolveCastUrl: resolveCastUrl,
    ),
  );
}

class _PlaybackDeviceSheetBody extends StatefulWidget {
  const _PlaybackDeviceSheetBody({
    required this.plPlayerController,
    required this.player,
    this.mediaUrl,
    this.mediaTitle,
    this.resolveCastUrl,
  });

  final PlPlayerController? plPlayerController;
  final NativePlayer? player;
  final String? mediaUrl;
  final String? mediaTitle;
  final CastUrlResolver? resolveCastUrl;

  @override
  State<_PlaybackDeviceSheetBody> createState() =>
      _PlaybackDeviceSheetBodyState();
}

class _PlaybackDeviceSheetBodyState extends State<_PlaybackDeviceSheetBody> {
  final PlaybackDeviceManager _manager = PlaybackDeviceManager.instance;
  bool _isCasting = false;

  Future<void> _selectHardwareAudio(AudioDevice device) async {
    final player = widget.player;
    if (player == null) {
      SmartDialog.showToast('当前播放器尚未就绪');
      return;
    }
    try {
      await _manager.applyHardwareAudioDevice(player, device);
      final label = device.description.isNotEmpty
          ? device.description
          : (device.name == 'auto' ? '系统默认' : device.name);
      SmartDialog.showToast('已切换音频设备：$label');
      if (mounted) setState(() {});
    } catch (e) {
      SmartDialog.showToast('切换音频设备失败：$e');
    }
  }

  Future<void> _selectCustomAudio(CustomPlaybackDevice profile) async {
    final player = widget.player;
    if (player == null) {
      await _manager.setPreferredAudioDeviceId(profile.id);
      SmartDialog.showToast('已设为默认播放设备：${profile.name}');
      if (mounted) setState(() {});
      return;
    }
    try {
      await _manager.applyAudioProfile(
        profile,
        player: player,
        plPlayerController: widget.plPlayerController,
      );
      SmartDialog.showToast('已应用自定义设备：${profile.name}');
      if (mounted) setState(() {});
    } catch (e) {
      SmartDialog.showToast('应用设备配置失败：$e');
    }
  }

  Future<void> _castToCustomDlna(CustomPlaybackDevice renderer) async {
    if (_isCasting) return;
    setState(() => _isCasting = true);
    try {
      String? url = widget.mediaUrl;
      String? title = widget.mediaTitle;
      if (widget.resolveCastUrl case final resolver?) {
        final resolved = await resolver();
        if (resolved != null &&
            resolved.url != null &&
            resolved.url!.isNotEmpty) {
          url = resolved.url;
          title ??= resolved.title;
        }
      }
      if (url == null || url.trim().isEmpty) {
        SmartDialog.showToast('未获取到可投屏的播放地址');
        return;
      }
      await _manager.castToCustomDlna(
        renderer,
        url: url,
        title: title ?? '',
      );
      SmartDialog.showToast('已推送至 ${renderer.name}');
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      SmartDialog.showToast('投屏失败：$e');
    } finally {
      if (mounted) setState(() => _isCasting = false);
    }
  }

  Future<void> _openLanDlna() async {
    Navigator.of(context).pop();
    String? url = widget.mediaUrl;
    String? title = widget.mediaTitle;
    if (widget.resolveCastUrl case final resolver?) {
      try {
        final resolved = await resolver();
        if (resolved != null &&
            resolved.url != null &&
            resolved.url!.isNotEmpty) {
          url = resolved.url;
          title ??= resolved.title;
        }
      } catch (_) {}
    }
    if (url == null || url.trim().isEmpty) {
      SmartDialog.showToast('未获取到可投屏的播放地址');
      return;
    }
    Get.toNamed(
      '/dlna',
      parameters: {'url': url, 'title': ?title},
    );
  }

  Future<void> _saveHardwareAsCustom(AudioDevice device) async {
    final seed = CustomPlaybackDevice(
      id: PlaybackDeviceManager.newId(),
      name: device.description.isNotEmpty
          ? device.description
          : (device.name == 'auto' ? '默认输出' : device.name),
      kind: CustomPlaybackDeviceKind.audioOutput,
      audioDeviceName: device.name,
      audioDeviceDesc: device.description,
    );
    final edited = await showCustomPlaybackDeviceEditor(
      context,
      initial: seed,
      detectedAudioDevices:
          PlaybackDeviceManager.readHardwareAudioDevices(widget.player),
    );
    if (edited != null) {
      await _manager.addOrUpdate(edited);
      SmartDialog.showToast('已保存自定义设备「${edited.name}」');
    }
  }

  Future<void> _createDevice() async {
    final created = await showCustomPlaybackDeviceEditor(
      context,
      detectedAudioDevices:
          PlaybackDeviceManager.readHardwareAudioDevices(widget.player),
    );
    if (created != null) {
      await _manager.addOrUpdate(created);
      SmartDialog.showToast('已添加设备「${created.name}」');
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final maxH = MediaQuery.sizeOf(context).height * 0.78;
    final player = widget.player;

    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: maxH),
      child: ValueListenableBuilder<List<CustomPlaybackDevice>>(
        valueListenable: _manager.devices,
        builder: (context, allDevices, _) {
          final audioProfiles = allDevices
              .where((d) => d.isAudioOutput)
              .toList(growable: false);
          final dlnaRenderers = allDevices
              .where((d) => d.isDlnaRenderer)
              .toList(growable: false);

          return ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
            children: [
              Row(
                children: [
                  const SettingIconBadge(
                    icon: Icons.speaker_group_outlined,
                    size: 38,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '播放与输出设备',
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          player != null ? '支持在播放中实时切换音频设备或 DLNA 投屏' : '管理与预设默认播放设备',
                          style: TextStyle(
                            fontSize: 12,
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: '添加自定义设备',
                    onPressed: _createDevice,
                    icon: const DesignThemeIcon(role: AppIconRole.add),
                  ),
                  IconButton(
                    tooltip: '打开管理页',
                    onPressed: () {
                      Navigator.of(context).pop();
                      Get.toNamed('/playbackDevices');
                    },
                    icon: const DesignThemeIcon(role: AppIconRole.tune),
                  ),
                ],
              ),
              const SettingSectionHeader(
                title: '自定义音频输出配置',
                icon: Icons.headphones_outlined,
              ),
              if (audioProfiles.isEmpty)
                SettingGroupCard(
                  children: [
                    ListTile(
                      leading: const SettingIconBadge(icon: Icons.add),
                      title: const Text('暂无自定义音频配置'),
                      subtitle: const Text('点击创建或将下方硬件设备存为常用预设'),
                      onTap: _createDevice,
                    ),
                  ],
                )
              else
                ValueListenableBuilder<String?>(
                  valueListenable: _manager.preferredAudioDeviceId,
                  builder: (context, selectedId, _) {
                    return SettingGroupCard(
                      children: [
                        for (final prof in audioProfiles)
                          ListTile(
                            leading: SettingIconBadge(
                              icon: Icons.speaker_outlined,
                              color: selectedId == prof.id
                                  ? cs.primary
                                  : cs.secondary,
                            ),
                            title: Text(prof.name),
                            subtitle: Text(
                              prof.summary,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                            trailing: selectedId == prof.id
                                ? DesignThemeIcon(
                                    role: AppIconRole.check,
                                    color: cs.primary,
                                  )
                                : null,
                            onTap: () => _selectCustomAudio(prof),
                          ),
                      ],
                    );
                  },
                ),
              if (player != null) ...[
                SettingSectionHeader(
                  title: '当前播放器可用音频输出',
                  icon: Icons.settings_input_component_outlined,
                  trailing: IconButton(
                    tooltip: '刷新设备列表',
                    icon: const DesignThemeIcon(
                      role: AppIconRole.refresh,
                      size: 18,
                    ),
                    onPressed: () => setState(() {}),
                  ),
                ),
                Builder(
                  builder: (context) {
                    final hwDevices =
                        PlaybackDeviceManager.readHardwareAudioDevices(player);
                    final currentName =
                        PlaybackDeviceManager.readCurrentAudioDeviceName(
                          player,
                        );
                    if (hwDevices.isEmpty) {
                      return SettingGroupCard(
                        children: [
                          ListTile(
                            leading: const SettingIconBadge(
                              icon: Icons.audiotrack_outlined,
                            ),
                            title: const Text('跟随系统默认输出'),
                            subtitle: Text('当前：$currentName'),
                          ),
                        ],
                      );
                    }
                    return SettingGroupCard(
                      children: [
                        for (final dev in hwDevices)
                          ListTile(
                            leading: SettingIconBadge(
                              icon: dev.name == 'auto'
                                  ? Icons.auto_awesome_outlined
                                  : Icons.volume_up_outlined,
                              color: currentName == dev.name
                                  ? cs.primary
                                  : cs.outline,
                            ),
                            title: Text(
                              dev.description.isNotEmpty
                                  ? dev.description
                                  : (dev.name == 'auto'
                                        ? '跟随系统自动切换 (auto)'
                                        : dev.name),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                            subtitle: dev.description.isNotEmpty
                                ? Text(
                                    dev.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  )
                                : null,
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                IconButton(
                                  tooltip: '保存为自定义设备',
                                  icon: DesignThemeIcon.adapt(
                                    const Icon(
                                      Icons.bookmark_add_outlined,
                                      size: 20,
                                    ),
                                  ),
                                  onPressed: () => _saveHardwareAsCustom(dev),
                                ),
                                if (currentName == dev.name)
                                  DesignThemeIcon(
                                    role: AppIconRole.check,
                                    color: cs.primary,
                                  ),
                              ],
                            ),
                            onTap: () => _selectHardwareAudio(dev),
                          ),
                      ],
                    );
                  },
                ),
              ],
              const SettingSectionHeader(
                title: '自定义 DLNA 投屏设备',
                icon: Icons.cast_connected_rounded,
              ),
              SettingGroupCard(
                children: [
                  for (final renderer in dlnaRenderers)
                    ListTile(
                      leading: const SettingIconBadge(
                        icon: Icons.tv_outlined,
                      ),
                      title: Text(renderer.name),
                      subtitle: Text(
                        renderer.summary,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      trailing: _isCasting
                          ? const SizedBox.square(
                              dimension: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const DesignThemeIcon(role: AppIconRole.cast),
                      onTap: () => _castToCustomDlna(renderer),
                    ),
                  ListTile(
                    leading: SettingIconBadge(
                      icon: Icons.wifi_tethering_rounded,
                      color: cs.tertiary,
                    ),
                    title: const Text('搜索局域网 DLNA 设备'),
                    subtitle: Text(
                      (widget.mediaUrl != null || widget.resolveCastUrl != null)
                          ? '打开 DLNA 扫描页并推送当前播放内容'
                          : '扫描同一网络内的电视与盒子',
                    ),
                    trailing: const DesignThemeIcon(
                      role: AppIconRole.chevronRight,
                    ),
                    onTap: _openLanDlna,
                  ),
                ],
              ),
              if (widget.mediaUrl != null && widget.mediaUrl!.isNotEmpty) ...[
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  onPressed: () async {
                    await Clipboard.setData(
                      ClipboardData(text: widget.mediaUrl!),
                    );
                    SmartDialog.showToast('已复制当前流媒体地址');
                  },
                  icon: const DesignThemeIcon(
                    role: AppIconRole.link,
                    size: 18,
                  ),
                  label: const Text('复制当前播放流链接（外部播放器直连）'),
                ),
              ],
            ],
          );
        },
      ),
    );
  }
}
