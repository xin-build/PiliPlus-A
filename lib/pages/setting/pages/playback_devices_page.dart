import 'package:PiliPlus/common/widgets/playback_device_sheet.dart';
import 'package:PiliPlus/common/widgets/scaffold/simple_scaffold.dart';
import 'package:PiliPlus/pages/setting/models/model.dart';
import 'package:PiliPlus/pages/setting/widgets/setting_ui_kit.dart';
import 'package:PiliPlus/plugin/pl_player/controller.dart';
import 'package:PiliPlus/services/playback_device_manager.dart';
import 'package:PiliPlus/utils/app_theme_icons.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';

List<SettingsModel> get playbackDevicesSearchEntries => [
  NormalModel(
    title: '自定义播放设备管理',
    subtitle: '配置自定义音频输出设备、预设音量/声道与 DLNA 投屏设备，支持在视频/直播内直接切换',
    leading: const Icon(Icons.speaker_group_outlined),
    onTap: (context, setState) => Get.toNamed('/playbackDevices'),
  ),
];

/// 自定义播放设备设置与管理页面
class PlaybackDevicesPage extends StatefulWidget {
  const PlaybackDevicesPage({super.key});

  @override
  State<PlaybackDevicesPage> createState() => _PlaybackDevicesPageState();
}

class _PlaybackDevicesPageState extends State<PlaybackDevicesPage> {
  final PlaybackDeviceManager _manager = PlaybackDeviceManager.instance;

  List<AudioDevice> get _activeAudioDevices =>
      PlaybackDeviceManager.readHardwareAudioDevices(
        PlPlayerController.instance?.videoPlayerController,
      );

  Future<void> _addDevice() async {
    final created = await showCustomPlaybackDeviceEditor(
      context,
      detectedAudioDevices: _activeAudioDevices,
    );
    if (created != null) {
      await _manager.addOrUpdate(created);
      SmartDialog.showToast('已添加「${created.name}」');
    }
  }

  Future<void> _editDevice(CustomPlaybackDevice device) async {
    final updated = await showCustomPlaybackDeviceEditor(
      context,
      initial: device,
      detectedAudioDevices: _activeAudioDevices,
    );
    if (updated != null) {
      await _manager.addOrUpdate(updated);
      SmartDialog.showToast('已更新「${updated.name}」');
    }
  }

  Future<void> _activateAudioProfile(CustomPlaybackDevice profile) async {
    final plCtr = PlPlayerController.instance;
    final player = plCtr?.videoPlayerController;
    if (player != null) {
      try {
        await _manager.applyAudioProfile(
          profile,
          player: player,
          plPlayerController: plCtr,
        );
        SmartDialog.showToast('已设为默认并应用至当前播放器：${profile.name}');
        return;
      } catch (e) {
        SmartDialog.showToast('应用失败，已保存为默认偏好：$e');
      }
    }
    await _manager.setPreferredAudioDeviceId(profile.id);
    SmartDialog.showToast('已将「${profile.name}」设为默认播放设备');
  }

  @override
  Widget build(BuildContext context) {
    final cs = ColorScheme.of(context);
    return SimpleScaffold(
      appBar: AppBar(
        title: const Text('自定义播放设备'),
        actions: [
          FilledButton.tonalIcon(
            onPressed: _addDevice,
            icon: const DesignThemeIcon(role: AppIconRole.add, size: 18),
            label: const Text('新增'),
            style: FilledButton.styleFrom(
              visualDensity: VisualDensity.compact,
            ),
          ),
          const SizedBox(width: 12),
        ],
      ),
      body: ValueListenableBuilder<List<CustomPlaybackDevice>>(
        valueListenable: _manager.devices,
        builder: (context, devices, _) {
          final audioProfiles = devices
              .where((d) => d.isAudioOutput)
              .toList(growable: false);
          final dlnaRenderers = devices
              .where((d) => d.isDlnaRenderer)
              .toList(growable: false);
          final activePl = PlPlayerController.instance;
          final activePlayer = activePl?.videoPlayerController;

          return SettingResponsiveBody(
            children: [
              SettingBannerCard(
                icon: Icons.speaker_group_outlined,
                title: '跨页面播放与投屏设备中心',
                subtitle: '支持预先绑定常用的耳机/音箱/DAC 输出及手动添加 DLNA 设备，视频与直播播放器菜单内可直接切换使用。',
                trailing: IconButton(
                  tooltip: '打开添加窗口',
                  onPressed: _addDevice,
                  icon: const DesignThemeIcon(role: AppIconRole.add),
                ),
              ),
              if (activePlayer != null) ...[
                SettingSectionHeader(
                  title: '正在播放中的硬件音频设备',
                  icon: Icons.graphic_eq_rounded,
                  trailing: IconButton(
                    tooltip: '刷新设备',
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
                        PlaybackDeviceManager.readHardwareAudioDevices(
                          activePlayer,
                        );
                    final currentName =
                        PlaybackDeviceManager.readCurrentAudioDeviceName(
                          activePlayer,
                        );
                    if (hwDevices.isEmpty) {
                      return SettingGroupCard(
                        children: [
                          ListTile(
                            leading: const SettingIconBadge(
                              icon: Icons.audiotrack_outlined,
                            ),
                            title: const Text('当前未检测到独立硬件设备列表'),
                            subtitle: Text('当前设备：$currentName'),
                          ),
                        ],
                      );
                    }
                    return SettingGroupCard(
                      children: [
                        for (final dev in hwDevices)
                          ListTile(
                            leading: SettingIconBadge(
                              icon: Icons.speaker_outlined,
                              color: currentName == dev.name
                                  ? cs.primary
                                  : cs.outline,
                            ),
                            title: Text(
                              dev.description.isNotEmpty
                                  ? dev.description
                                  : (dev.name == 'auto' ? '系统默认 (auto)' : dev.name),
                            ),
                            subtitle: Text(dev.name),
                            trailing: TextButton.icon(
                              onPressed: () async {
                                final created =
                                    await showCustomPlaybackDeviceEditor(
                                      context,
                                      initial: CustomPlaybackDevice(
                                        id: PlaybackDeviceManager.newId(),
                                        name: dev.description.isNotEmpty
                                            ? dev.description
                                            : dev.name,
                                        kind:
                                            CustomPlaybackDeviceKind.audioOutput,
                                        audioDeviceName: dev.name,
                                        audioDeviceDesc: dev.description,
                                      ),
                                      detectedAudioDevices: hwDevices,
                                    );
                                if (created != null) {
                                  await _manager.addOrUpdate(created);
                                }
                              },
                              icon: const DesignThemeIcon(
                                role: AppIconRole.bookmark,
                                size: 17,
                              ),
                              label: const Text('存为预设'),
                            ),
                            onTap: () async {
                              await _manager.applyHardwareAudioDevice(
                                activePlayer,
                                dev,
                              );
                              if (mounted) setState(() {});
                            },
                          ),
                      ],
                    );
                  },
                ),
              ],
              SettingSectionHeader(
                title: '自定义音频输出设备 (${audioProfiles.length})',
                icon: Icons.headphones_outlined,
                trailing: ValueListenableBuilder<String?>(
                  valueListenable: _manager.preferredAudioDeviceId,
                  builder: (context, selectedId, _) {
                    if (selectedId == null) return const SizedBox.shrink();
                    return TextButton(
                      onPressed: () {
                        _manager.setPreferredAudioDeviceId(null);
                        SmartDialog.showToast('已恢复跟随系统默认输出');
                      },
                      child: const Text('恢复默认'),
                    );
                  },
                ),
              ),
              if (audioProfiles.isEmpty)
                SettingGroupCard(
                  children: [
                    ListTile(
                      leading: const SettingIconBadge(
                        icon: Icons.add_box_outlined,
                      ),
                      title: const Text('添加自定义音频设备'),
                      subtitle: const Text('指定外接声卡、蓝牙耳机或系统输出驱动，开机/播放自动切换'),
                      onTap: _addDevice,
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
                            title: Row(
                              children: [
                                Flexible(
                                  child: Text(
                                    prof.name,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                if (selectedId == prof.id) ...[
                                  const SizedBox(width: 8),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 2,
                                    ),
                                    decoration: BoxDecoration(
                                      color: cs.primaryContainer,
                                      borderRadius: const BorderRadius.all(
                                        Radius.circular(999),
                                      ),
                                    ),
                                    child: Text(
                                      '默认',
                                      style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w600,
                                        color: cs.onPrimaryContainer,
                                      ),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                            subtitle: Text(
                              prof.summary,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                IconButton(
                                  tooltip: '编辑',
                                  icon: const DesignThemeIcon(
                                    role: AppIconRole.edit,
                                    size: 19,
                                  ),
                                  onPressed: () => _editDevice(prof),
                                ),
                                IconButton(
                                  tooltip: '删除',
                                  icon: DesignThemeIcon(
                                    role: AppIconRole.delete,
                                    size: 19,
                                    color: cs.error,
                                  ),
                                  onPressed: () => _manager.remove(prof.id),
                                ),
                              ],
                            ),
                            onTap: () => _activateAudioProfile(prof),
                          ),
                      ],
                    );
                  },
                ),
              SettingSectionHeader(
                title: '自定义 DLNA 投屏设备 (${dlnaRenderers.length})',
                icon: Icons.cast_connected_rounded,
              ),
              if (dlnaRenderers.isEmpty)
                SettingGroupCard(
                  children: [
                    ListTile(
                      leading: SettingIconBadge(
                        icon: Icons.cast_outlined,
                        color: cs.tertiary,
                      ),
                      title: const Text('添加自定义 DLNA 投屏设备'),
                      subtitle: const Text(
                        '手动输入智能电视 / 投屏接收端的 http://IP:端口/description.xml 地址',
                      ),
                      onTap: _addDevice,
                    ),
                  ],
                )
              else
                SettingGroupCard(
                  children: [
                    for (final renderer in dlnaRenderers)
                      ListTile(
                        leading: SettingIconBadge(
                          icon: Icons.tv_outlined,
                          color: cs.tertiary,
                        ),
                        title: Text(renderer.name),
                        subtitle: Text(
                          renderer.summary,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              tooltip: '编辑',
                              icon: const Icon(Icons.edit_outlined, size: 19),
                              onPressed: () => _editDevice(renderer),
                            ),
                            IconButton(
                              tooltip: '删除',
                              icon: Icon(
                                Icons.delete_outline,
                                size: 19,
                                color: cs.error,
                              ),
                              onPressed: () => _manager.remove(renderer.id),
                            ),
                          ],
                        ),
                        onTap: () => _editDevice(renderer),
                      ),
                  ],
                ),
            ],
          );
        },
      ),
    );
  }
}
