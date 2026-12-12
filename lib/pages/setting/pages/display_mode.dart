import 'dart:async';
import 'dart:io' show Platform;

import 'package:PiliPlus/common/widgets/scaffold/simple_scaffold.dart';
import 'package:PiliPlus/pages/setting/widgets/setting_ui_kit.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:collection/collection.dart';
import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter_displaymode/flutter_displaymode.dart';
import 'package:hive_ce/hive.dart';
import 'package:material_ui/material_ui.dart';

class SetDisplayMode extends StatefulWidget {
  const SetDisplayMode({super.key});

  @override
  State<SetDisplayMode> createState() => _SetDisplayModeState();
}

class _SetDisplayModeState extends State<SetDisplayMode> {
  List<DisplayMode> modes = <DisplayMode>[];
  DisplayMode? active;
  DisplayMode? preferred;
  bool _loading = true;
  String? _unsupportedReason;

  Box setting = GStorage.setting;

  @override
  void initState() {
    super.initState();
    init();
  }

  Future<void> fetchAll() async {
    try {
      preferred = await FlutterDisplayMode.preferred;
      active = await FlutterDisplayMode.active;
      setting.put(SettingBoxKey.displayMode, preferred.toString());
    } catch (_) {}
    if (mounted) {
      setState(() => _loading = false);
    }
  }

  Future<void> init() async {
    if (!Platform.isAndroid) {
      if (mounted) {
        setState(() {
          _loading = false;
          _unsupportedReason = '当前系统由系统窗口管理器控制刷新率，无需手动切换';
        });
      }
      return;
    }
    try {
      modes = await FlutterDisplayMode.supported;
    } on PlatformException catch (e) {
      if (kDebugMode) debugPrint(e.toString());
      _unsupportedReason = e.message ?? '当前设备不支持高刷新率模式查询';
    } catch (_) {
      _unsupportedReason = '当前设备不支持高刷新率模式查询';
    }

    if (modes.isEmpty) {
      if (mounted) {
        setState(() {
          _loading = false;
          _unsupportedReason ??= '未检测到可切换的刷新率档位';
        });
      }
      return;
    }

    final value = setting.get(SettingBoxKey.displayMode);
    if (value != null) {
      preferred = modes.firstWhereOrNull((e) => e.toString() == value);
    }

    preferred ??= DisplayMode.auto;

    try {
      await FlutterDisplayMode.setPreferredMode(preferred!);
    } catch (_) {}
    Timer(const Duration(milliseconds: 100), fetchAll);
  }

  @override
  Widget build(BuildContext context) {
    return SimpleScaffold(
      appBar: AppBar(title: const Text('屏幕帧率设置')),
      body: RadioGroup(
        onChanged: (newMode) {
          FlutterDisplayMode.setPreferredMode(newMode!).whenComplete(
            () => Timer(const Duration(milliseconds: 100), fetchAll),
          );
        },
        groupValue: preferred,
        child: SettingResponsiveBody(
          children: [
            const SettingBannerCard(
              icon: Icons.display_settings_outlined,
              title: '屏幕刷新率与显示模式',
              subtitle: '选择设备支持的高刷新率以获得更跟手的滑动体验；若未生效，重启应用或检查系统省电策略。',
            ),
            SettingSectionHeader(
              title: '可用显示模式 (${modes.length})',
              icon: Icons.tune_rounded,
            ),
            if (modes.isEmpty)
              SettingGroupCard(
                children: [
                  ListTile(
                    leading: const SettingIconBadge(icon: Icons.info_outline),
                    title: Text(
                      _loading
                          ? '正在获取屏幕刷新率列表...'
                          : (_unsupportedReason ?? '当前平台不支持调节屏幕刷新率'),
                    ),
                  ),
                ],
              )
            else
              SettingGroupCard(
                children: [
                  for (final mode in modes)
                    RadioListTile<DisplayMode>(
                      value: mode,
                      title: mode == DisplayMode.auto
                          ? const Text('自动跟随系统')
                          : Text('$mode${mode == active ? '  [当前运行]' : ''}'),
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}
