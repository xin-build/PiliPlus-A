import 'dart:io';

import 'package:PiliPlus/common/widgets/scaffold/simple_scaffold.dart';
import 'package:PiliPlus/pages/setting/models/model.dart';
import 'package:PiliPlus/plugin/pl_player/controller.dart';
import 'package:PiliPlus/services/gpu/gpu_device_manager.dart';
import 'package:PiliPlus/utils/platform_utils.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

List<SettingsModel> get gpuSettingSearchEntries => [
  if (PlatformUtils.isDesktop) ...[
    NormalModel(
      title: 'GPU 渲染调度策略',
      subtitle: '自动调度 / 独显高性能 / 核显节能 / 手动指定渲染显卡 (renderGpuMode)',
      leading: const Icon(Icons.tune),
      onTap: (context, setState) => Get.toNamed('/gpuSetting'),
    ),
    if (Platform.isWindows) ...[
      NormalModel(
        title: 'Direct3D 11 Flip 翻转呈现模型',
        subtitle: '利用 DXGI 翻转交换链递交画面，降低窗口化和双显卡切换微掉帧 (d3d11FlipModel)',
        leading: const Icon(Icons.speed),
        onTap: (context, setState) => Get.toNamed('/gpuSetting'),
      ),
      NormalModel(
        title: '显存预算自适应 (Adaptive VRAM)',
        subtitle: '核显、虚拟显卡或显存低于 2GB 时限制前向缓存 (adaptiveGpuVram)',
        leading: const Icon(Icons.memory),
        onTap: (context, setState) => Get.toNamed('/gpuSetting'),
      ),
    ],
  ],
];

class GpuSettingPage extends StatefulWidget {
  const GpuSettingPage({super.key});

  @override
  State<GpuSettingPage> createState() => _GpuSettingPageState();
}

class _GpuSettingPageState extends State<GpuSettingPage> {
  final GpuDeviceManager _manager = GpuDeviceManager.instance;
  bool _isLoading = false;
  late String _currentMode;
  late String _selectedGpuName;
  late bool _d3d11FlipModel;
  late bool _adaptiveGpuVram;

  @override
  void initState() {
    super.initState();
    _currentMode = Pref.renderGpuMode;
    _selectedGpuName = Pref.renderGpuName;
    _d3d11FlipModel = Pref.d3d11FlipModel;
    _adaptiveGpuVram = Pref.adaptiveGpuVram;
    _isLoading = _manager.adapters.isEmpty;
    _loadGpus(force: false, updateLoading: false);
  }

  Future<void> _loadGpus({
    bool force = false,
    bool updateLoading = true,
  }) async {
    if (updateLoading && mounted) {
      setState(() => _isLoading = true);
    }
    await _manager.probeAdapters(force: force);
    if (mounted) {
      setState(() => _isLoading = false);
    }
  }

  Future<void> _changeMode(String mode) async {
    String selectedName = _selectedGpuName;
    if (mode == 'custom' && selectedName.isEmpty) {
      selectedName = _manager.getPreferredAdapter()?.name ?? '';
      if (selectedName.isNotEmpty) {
        await GStorage.setting.put(SettingBoxKey.renderGpuName, selectedName);
      }
    }
    setState(() {
      _currentMode = mode;
      _selectedGpuName = selectedName;
    });
    await GStorage.setting.put(SettingBoxKey.renderGpuMode, mode);
    await _manager.syncOsGpuPreference();
    await PlPlayerController.instance?.applyGpuSettings();
    SmartDialog.showToast('已切换渲染策略，下次播放时生效');
  }

  Future<void> _selectGpu(GpuAdapterInfo adapter) async {
    setState(() {
      _currentMode = 'custom';
      _selectedGpuName = adapter.name;
    });
    await GStorage.setting.put(SettingBoxKey.renderGpuMode, 'custom');
    await GStorage.setting.put(SettingBoxKey.renderGpuName, adapter.name);
    await _manager.syncOsGpuPreference();
    await PlPlayerController.instance?.applyGpuSettings();
    SmartDialog.showToast('已指定渲染显卡：${adapter.name}，下次播放时生效');
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDesktop = PlatformUtils.isDesktop;
    final isWindows = Platform.isWindows;

    return SimpleScaffold(
      backgroundColor: colorScheme.surface,
      appBar: AppBar(
        title: const Text('渲染 GPU 与硬件性能配置'),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: '重新探测与硬件校验',
            onPressed: () => _loadGpus(force: true),
          ),
        ],
      ),
      body: _isLoading && _manager.adapters.isEmpty
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              children: [
                if (!isDesktop) ...[
                  _buildMobilePlatformCard(theme, colorScheme),
                  const SizedBox(height: 16),
                ] else ...[
                  _buildModeSelector(theme, colorScheme),
                  const SizedBox(height: 16),
                  _buildGpuList(theme, colorScheme),
                  const SizedBox(height: 16),
                  _buildVerificationCard(theme, colorScheme),
                  const SizedBox(height: 16),
                  if (isWindows) ...[
                    _buildPerformanceOptimizationCard(theme, colorScheme),
                    const SizedBox(height: 16),
                  ],
                ],
              ],
            ),
    );
  }

  Widget _buildMobilePlatformCard(ThemeData theme, ColorScheme colorScheme) {
    return Card(
      elevation: 0,
      color: colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: colorScheme.outlineVariant.withValues(alpha: 0.4),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.phone_android, color: colorScheme.primary),
                const SizedBox(width: 8),
                Text(
                  '移动端统一硬件调度已启用',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              '当前运行在 ${Platform.operatingSystem} 平台。移动端由芯片底层的硬件图形子系统 (Vulkan / OpenGL ES / Metal) 配合 MediaCodec / VideoToolbox 自动完成零拷贝硬件解码与画面呈现，已全局处于最佳低功耗与高性能状态，无需手动指定物理显卡。',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: colorScheme.onSurfaceVariant,
                height: 1.5,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildModeSelector(ThemeData theme, ColorScheme colorScheme) {
    final modes = [
      {'key': 'auto', 'label': '自动调度', 'desc': '由操作系统与显卡驱动策略调度'},
      {
        'key': 'high_performance',
        'label': '独显高性能',
        'desc': '优先使用独立显卡 (NVIDIA/AMD dGPU)',
      },
      {
        'key': 'power_saving',
        'label': '核显节能',
        'desc': '优先使用集成显卡 (延长续航/低发热)',
      },
      {'key': 'custom', 'label': '手动指定', 'desc': '锁定指定显卡'},
    ];

    return Card(
      elevation: 0,
      color: colorScheme.surfaceContainerHighest.withValues(alpha: 0.3),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: colorScheme.outlineVariant.withValues(alpha: 0.5),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.tune, color: colorScheme.primary),
                const SizedBox(width: 8),
                Text(
                  'GPU 渲染调度策略',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: modes.map((m) {
                final isSelected = _currentMode == m['key'];
                return ChoiceChip(
                  label: Text(m['label']!),
                  selected: isSelected,
                  onSelected: (selected) {
                    if (selected) _changeMode(m['key']!);
                  },
                );
              }).toList(),
            ),
            const SizedBox(height: 10),
            Text(
              _getModeDescription(_currentMode),
              style: theme.textTheme.bodySmall?.copyWith(
                color: colorScheme.outline,
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _getModeDescription(String mode) {
    switch (mode) {
      case 'auto':
        return '自动模式：不锁定显卡，由操作系统和驱动选择设备。';
      case 'high_performance':
        return '高性能模式：优先独立显卡。切换后从下次播放开始生效。';
      case 'power_saving':
        return '省电模式：优先集成核显。切换后从下次播放开始生效。';
      case 'custom':
        return '手动指定：点击下方显卡卡片锁定该设备，从下次播放开始生效。';
      default:
        return '';
    }
  }

  Widget _buildGpuList(ThemeData theme, ColorScheme colorScheme) {
    final adapters = _manager.adapters;
    final activeAdapterName = _currentMode == 'auto'
        ? null
        : _manager.getActiveAdapterInfo()?.name;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              '已探测到的 GPU 适配器 (${adapters.length})',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
            if (_currentMode == 'auto' ||
                (activeAdapterName != null && activeAdapterName.isNotEmpty))
              Flexible(
                child: Text(
                  _currentMode == 'auto'
                      ? '未锁定显卡'
                      : '下次播放: $activeAdapterName',
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: colorScheme.primary,
                    fontWeight: FontWeight.w600,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
          ],
        ),
        const SizedBox(height: 8),
        if (adapters.isEmpty)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                '暂未探测到物理显卡，请点击右上角刷新重试。',
                style: TextStyle(color: colorScheme.outline),
              ),
            ),
          )
        else
          ...adapters.map((adapter) {
            final isCurrentTarget =
                (_currentMode == 'custom' &&
                    _selectedGpuName.toLowerCase() ==
                        adapter.name.toLowerCase()) ||
                (_currentMode != 'custom' && activeAdapterName == adapter.name);

            return Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: InkWell(
                onTap: () => _selectGpu(adapter),
                borderRadius: BorderRadius.circular(16),
                child: Card(
                  elevation: isCurrentTarget ? 2 : 0,
                  color: isCurrentTarget
                      ? colorScheme.primaryContainer.withValues(alpha: 0.25)
                      : colorScheme.surfaceContainerHighest.withValues(
                          alpha: 0.3,
                        ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                    side: BorderSide(
                      color: isCurrentTarget
                          ? colorScheme.primary
                          : colorScheme.outlineVariant.withValues(alpha: 0.4),
                      width: isCurrentTarget ? 2 : 1,
                    ),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            _buildVendorIcon(adapter.vendor, colorScheme),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                adapter.name,
                                style: theme.textTheme.titleMedium?.copyWith(
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                            _buildTypeBadge(adapter, colorScheme),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                '显存: ${adapter.vramFormatted}'
                                '${adapter.computeUnits != null ? ' · 算力单元: ${adapter.computeUnits} CU' : ''}',
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  color: colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ),
                            if (adapter.driverVersion.isNotEmpty)
                              Text(
                                '驱动: ${adapter.driverVersion}',
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: colorScheme.outline,
                                ),
                              ),
                          ],
                        ),
                        if (adapter.pnpDeviceId.isNotEmpty) ...[
                          const SizedBox(height: 4),
                          Text(
                            '硬件 ID: ${adapter.pnpDeviceId}',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: colorScheme.outline,
                              fontSize: 11,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                        const SizedBox(height: 6),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            if (isCurrentTarget)
                              Row(
                                children: [
                                  Icon(
                                    Icons.check_circle,
                                    size: 16,
                                    color: colorScheme.primary,
                                  ),
                                  const SizedBox(width: 4),
                                  Text(
                                    '当前选定目标设备',
                                    style: TextStyle(
                                      color: colorScheme.primary,
                                      fontWeight: FontWeight.bold,
                                      fontSize: 12,
                                    ),
                                  ),
                                ],
                              )
                            else
                              Text(
                                '点击切换为此显卡渲染',
                                style: TextStyle(
                                  color: colorScheme.outline,
                                  fontSize: 12,
                                ),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          }),
      ],
    );
  }

  Widget _buildVendorIcon(GpuVendor vendor, ColorScheme colorScheme) {
    IconData icon;
    Color color;
    switch (vendor) {
      case GpuVendor.nvidia:
        icon = Icons.speed;
        color = const Color(0xFF76B900); // NVIDIA Green
      case GpuVendor.intel:
        icon = Icons.memory;
        color = const Color(0xFF0071C5); // Intel Blue
      case GpuVendor.amd:
        icon = Icons.developer_board;
        color = const Color(0xFFED1C24); // AMD Red
      case GpuVendor.apple:
        icon = Icons.apple;
        color = Colors.grey;
      case GpuVendor.qualcomm:
      case GpuVendor.other:
        icon = Icons.memory;
        color = colorScheme.primary;
    }
    return Icon(icon, color: color, size: 22);
  }

  Widget _buildTypeBadge(GpuAdapterInfo adapter, ColorScheme colorScheme) {
    Color bg;
    Color fg;
    if (adapter.isDedicated) {
      bg = Colors.orange.withValues(alpha: 0.15);
      fg = Colors.deepOrange;
    } else if (adapter.isIntegrated) {
      bg = Colors.blue.withValues(alpha: 0.15);
      fg = Colors.blue;
    } else {
      bg = Colors.grey.withValues(alpha: 0.15);
      fg = Colors.grey;
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        adapter.typeTag,
        style: TextStyle(color: fg, fontSize: 11, fontWeight: FontWeight.bold),
      ),
    );
  }

  Widget _buildVerificationCard(ThemeData theme, ColorScheme colorScheme) {
    final verification = _manager.verifyWithHardware();

    return Card(
      elevation: 0,
      color: verification.verified
          ? Colors.green.withValues(alpha: 0.08)
          : Colors.amber.withValues(alpha: 0.08),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: verification.verified
              ? Colors.green.withValues(alpha: 0.4)
              : Colors.amber.withValues(alpha: 0.4),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  verification.verified ? Icons.verified : Icons.warning_amber,
                  color: verification.verified ? Colors.green : Colors.amber,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '本机实际硬件对比校验结果',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                      color: verification.verified
                          ? (theme.brightness == Brightness.dark
                                ? Colors.green.shade300
                                : Colors.green.shade800)
                          : (theme.brightness == Brightness.dark
                                ? Colors.amber.shade200
                                : Colors.amber.shade900),
                    ),
                  ),
                ),
                TextButton.icon(
                  onPressed: () => _loadGpus(force: true),
                  icon: const Icon(Icons.sync, size: 16),
                  label: const Text('重新比对'),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              verification.statusText,
              style: theme.textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              '校验基准：Windows Kernel PnP 设备树 + DXGI/Direct3D 11 + OpenCL 64-bit 显存探测',
              style: theme.textTheme.bodySmall?.copyWith(
                color: colorScheme.outline,
                fontSize: 11,
              ),
            ),
            if (verification.details.isNotEmpty) ...[
              const Divider(height: 16),
              ...verification.details.map(
                (d) => Padding(
                  padding: const EdgeInsets.only(bottom: 2),
                  child: Text(
                    d,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                      fontSize: 12,
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildPerformanceOptimizationCard(
    ThemeData theme,
    ColorScheme colorScheme,
  ) {
    return Card(
      elevation: 0,
      color: colorScheme.surfaceContainerHighest.withValues(alpha: 0.3),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: colorScheme.outlineVariant.withValues(alpha: 0.5),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.speed, color: colorScheme.primary),
                const SizedBox(width: 8),
                Text(
                  'PC 深度渲染与性能调优',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            SwitchListTile.adaptive(
              contentPadding: EdgeInsets.zero,
              title: const Text('Direct3D 11 Flip 翻转呈现模型'),
              subtitle: const Text(
                '利用 DXGI 翻转交换链递交画面，降低窗口化和双显卡切换时的微掉帧（推荐开启）。修改后从下次播放开始生效。',
                style: TextStyle(fontSize: 12),
              ),
              value: _d3d11FlipModel,
              onChanged: (val) async {
                setState(() => _d3d11FlipModel = val);
                await GStorage.setting.put(SettingBoxKey.d3d11FlipModel, val);
                await PlPlayerController.instance?.applyGpuSettings();
                SmartDialog.showToast(
                  val ? '已开启 Flip 呈现，下次播放时生效' : '已关闭 Flip 呈现，下次播放时生效',
                );
              },
            ),
            const Divider(height: 16),
            SwitchListTile.adaptive(
              contentPadding: EdgeInsets.zero,
              title: const Text('显存预算自适应 (Adaptive VRAM)'),
              subtitle: const Text(
                '仅在核显、虚拟显卡或显存低于 2GB 时限制前向缓存，避免挤占共享内存。独立显卡保持你设置的缓冲大小。下次播放时生效。',
                style: TextStyle(fontSize: 12),
              ),
              value: _adaptiveGpuVram,
              onChanged: (val) async {
                setState(() => _adaptiveGpuVram = val);
                await GStorage.setting.put(SettingBoxKey.adaptiveGpuVram, val);
                await PlPlayerController.instance?.applyGpuSettings();
                SmartDialog.showToast(
                  val
                      ? '已开启显存预算自适应，下次播放时生效'
                      : '已关闭显存预算自适应，下次播放时生效',
                );
              },
            ),
            const Divider(height: 16),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.auto_awesome, size: 16, color: colorScheme.primary),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    '同卡零拷贝硬解协同：当选择特定 GPU 时，MPV D3D11VA 解码器与渲染器自动强制绑定到同一物理设备，彻底消除跨 PCIe 总线内存搬运延迟。',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colorScheme.primary,
                      fontSize: 11,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
