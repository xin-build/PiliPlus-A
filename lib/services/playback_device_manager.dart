import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:PiliPlus/plugin/pl_player/controller.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:collection/collection.dart';
import 'package:dlna_dart/dlna.dart';
import 'package:dlna_dart/xmlParser.dart';
import 'package:flutter/foundation.dart';
import 'package:media_kit/media_kit.dart';

/// 自定义播放设备类型
enum CustomPlaybackDeviceKind {
  audioOutput('音频输出设备', '绑定本机音频设备、输出后端、声道与预设音量'),
  dlnaRenderer('DLNA 投屏设备', '保存网络播放器 / 电视投屏描述地址以便一键投屏');

  const CustomPlaybackDeviceKind(this.label, this.desc);

  final String label;
  final String desc;
}

/// 用户自定义的播放 / 投屏设备配置
@immutable
class CustomPlaybackDevice {
  const CustomPlaybackDevice({
    required this.id,
    required this.name,
    required this.kind,
    this.audioDeviceName = 'auto',
    this.audioDeviceDesc = '',
    this.preferredAo,
    this.audioChannels,
    this.volumePercent,
    this.dlnaLocationUrl = '',
    this.note = '',
  });

  final String id;
  final String name;
  final CustomPlaybackDeviceKind kind;
  final String audioDeviceName;
  final String audioDeviceDesc;
  final String? preferredAo;
  final String? audioChannels;
  final double? volumePercent;
  final String dlnaLocationUrl;
  final String note;

  bool get isAudioOutput => kind == CustomPlaybackDeviceKind.audioOutput;
  bool get isDlnaRenderer => kind == CustomPlaybackDeviceKind.dlnaRenderer;

  String get summary {
    if (isDlnaRenderer) {
      final uri = Uri.tryParse(dlnaLocationUrl);
      final host = uri?.host.isNotEmpty == true ? uri!.host : dlnaLocationUrl;
      return note.isNotEmpty ? '$host · $note' : host;
    }
    final parts = <String>[
      audioDeviceDesc.isNotEmpty
          ? audioDeviceDesc
          : (audioDeviceName == 'auto' ? '跟随系统默认设备' : audioDeviceName),
      if (preferredAo != null &&
          preferredAo!.isNotEmpty &&
          preferredAo != 'auto')
        preferredAo!,
      if (audioChannels != null &&
          audioChannels!.isNotEmpty &&
          audioChannels != 'auto')
        audioChannels!,
      if (volumePercent != null) '音量 ${volumePercent!.toStringAsFixed(0)}%',
      if (note.isNotEmpty) note,
    ];
    return parts.join(' · ');
  }

  CustomPlaybackDevice copyWith({
    String? id,
    String? name,
    CustomPlaybackDeviceKind? kind,
    String? audioDeviceName,
    String? audioDeviceDesc,
    String? preferredAo,
    bool clearPreferredAo = false,
    String? audioChannels,
    bool clearAudioChannels = false,
    double? volumePercent,
    bool clearVolumePercent = false,
    String? dlnaLocationUrl,
    String? note,
  }) {
    return CustomPlaybackDevice(
      id: id ?? this.id,
      name: name ?? this.name,
      kind: kind ?? this.kind,
      audioDeviceName: audioDeviceName ?? this.audioDeviceName,
      audioDeviceDesc: audioDeviceDesc ?? this.audioDeviceDesc,
      preferredAo: clearPreferredAo ? null : (preferredAo ?? this.preferredAo),
      audioChannels: clearAudioChannels
          ? null
          : (audioChannels ?? this.audioChannels),
      volumePercent: clearVolumePercent
          ? null
          : (volumePercent ?? this.volumePercent),
      dlnaLocationUrl: dlnaLocationUrl ?? this.dlnaLocationUrl,
      note: note ?? this.note,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'name': name,
    'kind': kind.name,
    'audioDeviceName': audioDeviceName,
    'audioDeviceDesc': audioDeviceDesc,
    if (preferredAo != null && preferredAo!.isNotEmpty)
      'preferredAo': preferredAo,
    if (audioChannels != null && audioChannels!.isNotEmpty)
      'audioChannels': audioChannels,
    if (volumePercent != null) 'volumePercent': volumePercent,
    if (dlnaLocationUrl.isNotEmpty) 'dlnaLocationUrl': dlnaLocationUrl,
    if (note.isNotEmpty) 'note': note,
  };

  static CustomPlaybackDevice? fromJson(dynamic raw) {
    if (raw is! Map) return null;
    final map = raw.cast<String, dynamic>();
    final id = (map['id']?.toString() ?? '').trim();
    final name = (map['name']?.toString() ?? '').trim();
    if (id.isEmpty || name.isEmpty) return null;
    final kindName = map['kind']?.toString() ?? '';
    final kind = CustomPlaybackDeviceKind.values.firstWhere(
      (k) => k.name == kindName,
      orElse: () => CustomPlaybackDeviceKind.audioOutput,
    );
    final rawVol = map['volumePercent'];
    final vol = rawVol is num ? rawVol.toDouble().clamp(0.0, 200.0) : null;
    return CustomPlaybackDevice(
      id: id,
      name: name,
      kind: kind,
      audioDeviceName:
          (map['audioDeviceName']?.toString() ?? 'auto').trim().isEmpty
          ? 'auto'
          : map['audioDeviceName'].toString().trim(),
      audioDeviceDesc: (map['audioDeviceDesc']?.toString() ?? '').trim(),
      preferredAo: (map['preferredAo']?.toString() ?? '').trim(),
      audioChannels: (map['audioChannels']?.toString() ?? '').trim(),
      volumePercent: vol,
      dlnaLocationUrl: (map['dlnaLocationUrl']?.toString() ?? '').trim(),
      note: (map['note']?.toString() ?? '').trim(),
    );
  }
}

/// 统一管理自定义音频输出设备配置与自定义 DLNA 投屏设备，支持设置页及视频/直播播放器内即时切换。
class PlaybackDeviceManager {
  PlaybackDeviceManager._() {
    reload();
  }

  static final PlaybackDeviceManager instance = PlaybackDeviceManager._();

  final ValueNotifier<List<CustomPlaybackDevice>> devices =
      ValueNotifier<List<CustomPlaybackDevice>>(const []);

  final ValueNotifier<String?> preferredAudioDeviceId = ValueNotifier<String?>(
    null,
  );

  static String newId() =>
      'pdev_${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}';

  List<CustomPlaybackDevice> get audioProfiles =>
      devices.value.where((d) => d.isAudioOutput).toList(growable: false);

  List<CustomPlaybackDevice> get dlnaRenderers =>
      devices.value.where((d) => d.isDlnaRenderer).toList(growable: false);

  CustomPlaybackDevice? get preferredAudioProfile {
    final id = preferredAudioDeviceId.value;
    if (id == null || id.isEmpty) return null;
    return audioProfiles.firstWhereOrNull((d) => d.id == id);
  }

  void reload() {
    try {
      final raw = GStorage.setting.get(SettingBoxKey.customPlaybackDevices);
      final loaded = <CustomPlaybackDevice>[];
      if (raw is String && raw.trim().isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is List) {
          for (final item in decoded) {
            final parsed = CustomPlaybackDevice.fromJson(item);
            if (parsed != null) loaded.add(parsed);
          }
        }
      } else if (raw is List) {
        for (final item in raw) {
          final parsed = CustomPlaybackDevice.fromJson(item);
          if (parsed != null) loaded.add(parsed);
        }
      }
      devices.value = List<CustomPlaybackDevice>.unmodifiable(loaded);

      final selectedId =
          GStorage.setting
              .get(SettingBoxKey.selectedPlaybackDeviceId)
              ?.toString()
              .trim();
      preferredAudioDeviceId.value =
          (selectedId != null && loaded.any((d) => d.id == selectedId))
          ? selectedId
          : null;
    } catch (_) {
      devices.value = const [];
      preferredAudioDeviceId.value = null;
    }
  }

  Future<void> _persist() async {
    final encoded = jsonEncode(
      devices.value.map((d) => d.toJson()).toList(growable: false),
    );
    await GStorage.setting.put(SettingBoxKey.customPlaybackDevices, encoded);
  }

  Future<void> addOrUpdate(CustomPlaybackDevice device) async {
    final next = List<CustomPlaybackDevice>.from(devices.value);
    final idx = next.indexWhere((d) => d.id == device.id);
    if (idx >= 0) {
      next[idx] = device;
    } else {
      next.add(device);
    }
    devices.value = List<CustomPlaybackDevice>.unmodifiable(next);
    await _persist();
  }

  Future<void> remove(String id) async {
    final next = devices.value.where((d) => d.id != id).toList(growable: false);
    devices.value = List<CustomPlaybackDevice>.unmodifiable(next);
    if (preferredAudioDeviceId.value == id) {
      await setPreferredAudioDeviceId(null);
    }
    await _persist();
  }

  Future<void> setPreferredAudioDeviceId(String? id) async {
    final clean = (id == null || id.trim().isEmpty) ? null : id.trim();
    preferredAudioDeviceId.value = clean;
    if (clean == null) {
      await GStorage.setting.delete(SettingBoxKey.selectedPlaybackDeviceId);
    } else {
      await GStorage.setting.put(SettingBoxKey.selectedPlaybackDeviceId, clean);
    }
  }

  /// 从局域网扫描结果收藏为自定义 DLNA 设备（按 URL 去重）。
  Future<CustomPlaybackDevice> saveDiscoveredDlna({
    required String name,
    required String locationUrl,
    String note = '',
  }) async {
    final cleanUrl = locationUrl.trim();
    final existing = devices.value.firstWhereOrNull(
      (d) => d.isDlnaRenderer && d.dlnaLocationUrl == cleanUrl,
    );
    final device = CustomPlaybackDevice(
      id: existing?.id ?? newId(),
      name: name.trim().isEmpty ? cleanUrl : name.trim(),
      kind: CustomPlaybackDeviceKind.dlnaRenderer,
      dlnaLocationUrl: cleanUrl,
      note: note.trim(),
    );
    await addOrUpdate(device);
    return device;
  }

  /// 按名称或关键字匹配当前播放器枚举到的硬件 [AudioDevice]。
  static AudioDevice resolveHardwareAudioDevice(
    CustomPlaybackDevice profile,
    List<AudioDevice> available,
  ) {
    final targetName = profile.audioDeviceName.trim();
    final targetDesc = profile.audioDeviceDesc.trim().toLowerCase();
    final alias = profile.name.trim().toLowerCase();

    if (targetName.isNotEmpty && targetName != 'auto') {
      for (final d in available) {
        if (d.name == targetName) return d;
      }
      final lowerName = targetName.toLowerCase();
      for (final d in available) {
        if (d.name.toLowerCase().contains(lowerName) ||
            d.description.toLowerCase().contains(lowerName)) {
          return d;
        }
      }
    }

    if (targetDesc.isNotEmpty) {
      for (final d in available) {
        if (d.description.toLowerCase().contains(targetDesc) ||
            d.name.toLowerCase().contains(targetDesc)) {
          return d;
        }
      }
    }

    if (alias.isNotEmpty) {
      for (final d in available) {
        if (d.description.toLowerCase().contains(alias) ||
            d.name.toLowerCase().contains(alias)) {
          return d;
        }
      }
    }

    if (targetName.isNotEmpty) {
      return AudioDevice(targetName, profile.audioDeviceDesc);
    }
    return AudioDevice.auto();
  }

  /// 从活跃 [NativePlayer] 读取可用音频输出设备列表。
  static List<AudioDevice> readHardwareAudioDevices(NativePlayer? player) {
    if (player == null) return const [];
    try {
      return player.getAudioDevices();
    } catch (_) {
      return const [];
    }
  }

  /// 读取当前活跃音频输出设备标识（如 `auto` 或具体设备 ID）。
  static String readCurrentAudioDeviceName(NativePlayer? player) {
    if (player == null) return 'auto';
    try {
      final raw = player.getProperty('audio-device').trim();
      return raw.isEmpty ? 'auto' : raw;
    } catch (_) {
      return 'auto';
    }
  }

  /// 将自定义音频配置应用到活跃的 [NativePlayer]，并在 [setAsPreferred] 为真时持久化为默认配置。
  Future<AudioDevice> applyAudioProfile(
    CustomPlaybackDevice profile, {
    required NativePlayer player,
    PlPlayerController? plPlayerController,
    bool setAsPreferred = true,
  }) async {
    if (profile.preferredAo case final ao?
        when ao.isNotEmpty && ao != 'auto') {
      try {
        player.setProperty('ao', ao);
      } catch (_) {}
    }

    final resolved = resolveHardwareAudioDevice(
      profile,
      readHardwareAudioDevices(player),
    );
    await player.setAudioDevice(resolved);

    if (profile.audioChannels case final ch? when ch.isNotEmpty) {
      try {
        player.setProperty('audio-channels', ch);
      } catch (_) {}
    }

    if (profile.volumePercent case final vol?) {
      if (plPlayerController != null) {
        await plPlayerController.setVolumeCapped(player, vol / 100);
      } else {
        await player.setVolume(vol.clamp(0.0, 100.0));
      }
    }

    if (setAsPreferred) {
      await setPreferredAudioDeviceId(profile.id);
    }
    return resolved;
  }

  /// 直接切换至播放器检测到的原生硬件 [AudioDevice]。
  Future<void> applyHardwareAudioDevice(
    NativePlayer player,
    AudioDevice device,
  ) async {
    await player.setAudioDevice(device);
    await setPreferredAudioDeviceId(null);
  }

  /// 在初始化播放器后静默应用已保存的默认自定义音频设备。
  Future<void> applyPreferredOnInit(
    NativePlayer player, {
    PlPlayerController? plPlayerController,
  }) async {
    final profile = preferredAudioProfile;
    if (profile == null) return;
    try {
      await applyAudioProfile(
        profile,
        player: player,
        plPlayerController: plPlayerController,
        setAsPreferred: false,
      );
    } catch (_) {}
  }

  /// 标准化老旧路由器/投屏盒子仅返回单数 `<AVTransport>` 或空 `URLBase` 的 XML。
  static DeviceInfo normalizeDlnaDeviceInfo(DeviceInfo raw, Uri locationUri) {
    final fallbackBase =
        '${locationUri.scheme}://${locationUri.host}${locationUri.hasPort ? ':${locationUri.port}' : ''}';
    final urlBase = raw.URLBase.trim().isNotEmpty ? raw.URLBase : fallbackBase;
    final services = raw.serviceList.map((entry) {
      if (entry is Map) {
        final mapped = Map<dynamic, dynamic>.from(entry);
        final id = mapped['serviceId']?.toString() ?? '';
        final st = mapped['serviceType']?.toString() ?? '';
        final control = mapped['controlURL']?.toString() ?? '';
        if (control.isEmpty && (id.contains('AVTransport') || st.contains('AVTransport'))) {
          mapped['controlURL'] = '/upnp/control/AVTransport1';
        }
        return mapped;
      }
      return entry;
    }).toList();
    return DeviceInfo(
      urlBase,
      raw.deviceType,
      raw.friendlyName,
      services,
    );
  }

  /// 解析并推送播放链接至自定义 DLNA 投屏设备。
  Future<void> castToCustomDlna(
    CustomPlaybackDevice device, {
    required String url,
    String title = '',
    @visibleForTesting Future<String> Function(Uri uri)? xmlFetcher,
  }) async {
    final rawLocation = device.dlnaLocationUrl.trim();
    final uri = Uri.tryParse(rawLocation);
    if (uri == null ||
        !uri.hasScheme ||
        (uri.scheme != 'http' && uri.scheme != 'https') ||
        uri.host.isEmpty) {
      throw ArgumentError('无效的 DLNA 设备描述地址：$rawLocation');
    }
    final xml = xmlFetcher != null
        ? await xmlFetcher(uri)
        : await DLNAHttp.get(uri);
    final info = normalizeDlnaDeviceInfo(
      DeviceInfoParser(xml).parse(uri),
      uri,
    );
    final dlnaDevice = DLNADevice(info);
    await dlnaDevice.setUrl(url, title: title);
    await dlnaDevice.play();
  }

  /// 返回当前平台推荐的音频输出后端候选列表。
  static List<String> recommendedAudioBackends() {
    if (Platform.isAndroid) {
      return const ['auto', 'audiotrack', 'aaudio', 'opensles'];
    }
    if (Platform.isWindows) {
      return const ['auto', 'wasapi', 'winmm', 'sdl'];
    }
    if (Platform.isMacOS || Platform.isIOS) {
      return const ['auto', 'coreaudio', 'audiounit', 'avfoundation'];
    }
    return const ['auto', 'pulse', 'pipewire', 'alsa'];
  }
}
