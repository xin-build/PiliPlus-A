import 'dart:async';
import 'dart:io' show Platform;

import 'package:PiliPlus/ai_agent/container/container_models.dart';
import 'package:PiliPlus/ai_agent/container/debian_container_service.dart';
import 'package:PiliPlus/ai_agent/models/agent_models.dart';
import 'package:PiliPlus/ai_agent/runtime/agent_runtime.dart';
import 'package:PiliPlus/pages/ai_agent/widgets/container_terminal.dart';
import 'package:PiliPlus/utils/app_theme_icons.dart';
import 'package:PiliPlus/utils/design_style.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

/// AI Agent 虚拟 Debian Linux 容器（Android PRoot / iOS 沙盒 / 桌面 WSL）与 AGY ACP 联动控制台
class AgentLinuxContainerTab extends StatefulWidget {
  const AgentLinuxContainerTab({
    super.key,
    required this.controller,
    required this.isDesktop,
  });

  final AiAgentController controller;
  final bool isDesktop;

  @override
  State<AgentLinuxContainerTab> createState() => _AgentLinuxContainerTabState();
}

class _AgentLinuxContainerTabState extends State<AgentLinuxContainerTab> {
  final DebianContainerService _svc = DebianContainerService.instance;

  bool _installingAgy = false;
  String? _acpProbeSummary;

  @override
  void initState() {
    super.initState();
    unawaited(_svc.probeHostCapabilities());
  }

  Future<void> _downloadRootfs() async {
    final res = await _svc.downloadAndInstallRootfs();
    SmartDialog.showToast(
      res.ok ? res.message : '镜像准备未完成，请查看卡片内状态提示或尝试切换镜像源',
    );
  }

  Future<void> _installAntigravity() async {
    if (_installingAgy) return;
    setState(() => _installingAgy = true);
    try {
      final res = await _svc.installAntigravityInContainer();
      if (mounted) {
        setState(() => _acpProbeSummary = res.message);
      }
      SmartDialog.showToast(res.message);
    } finally {
      if (mounted) setState(() => _installingAgy = false);
    }
  }

  Future<void> _probeAcp() async {
    final res = await _svc.probeAntigravityAcp();
    if (mounted) {
      setState(() {
        _acpProbeSummary = res.available
            ? 'ACP 探测可用: ${res.detail}'
            : 'ACP 暂未就绪: ${res.detail}';
      });
    }
    SmartDialog.showToast(
      res.available ? '容器内 AGY ACP 就绪' : 'ACP 未就绪: ${res.detail}',
    );
  }

  Future<void> _bindAcpChannelToAgent() async {
    if (!widget.controller.isSubsystemReady.value) {
      await widget.controller.ensureReady();
    }
    final probe = await _svc.probeAntigravityAcp();
    if (!mounted) return;
    if (!probe.available) {
      SmartDialog.showToast('无法连接容器内的 AGY：${probe.detail}');
      return;
    }
    const channelId = 'ch_debian_container_acp';
    const modelId = 'acp-default';
    final channel = AgentChannel(
      id: channelId,
      name: 'Debian 容器 AGY ACP',
      kind: AgentChannelKind.agyAcp,
      enabled: true,
      acpWorkingDir: 'container://${_svc.config.value.workingDir}',
      acpDangerouslySkipPermissions: false,
      timeoutSeconds: 180,
      models: const [
        AgentModelProfile(
          modelId: modelId,
          displayName: 'AGY ACP (Debian Container)',
          contextWindow: 200000,
          supportsTools: true,
          supportsVision: false,
          acpCommand: 'agy',
          acpArgs: [],
        ),
      ],
    );
    widget.controller.upsertChannel(channel);
    widget.controller.setPrimaryRoute(
      const AgentRouteTarget(channelId: channelId, modelId: modelId),
    );
    SmartDialog.showToast('已将「Debian 容器 AGY ACP」注册为对话主路由');
  }

  Future<void> _downloadRuri() async {
    final res = await _svc.ensureAndroidRuriBinary();
    SmartDialog.showToast(res.message);
  }

  Future<void> _showAdvancedUrlsDialog() async {
    final cfg = _svc.config.value;
    final rootfsCtr = TextEditingController(text: cfg.customRootfsUrl);
    final prootCtr = TextEditingController(text: cfg.customProotUrl);
    final ruriCtr = TextEditingController(text: cfg.customRuriUrl);
    final npmCtr = TextEditingController(text: cfg.npmRegistry);
    final wslCtr = TextEditingController(text: cfg.wslDistroName);
    final wslPathCtr = TextEditingController(text: cfg.wslInstallPath);

    try {
      await showDesignDialog<void>(
        context: context,
        builder: (ctx) => DesignAlertDialog(
          title: const Text('自定义镜像与容器参数'),
          content: SizedBox(
            width: 460,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: rootfsCtr,
                    decoration: const InputDecoration(
                      labelText: '自定义 Debian RootFS 下载地址 (留空自动镜像)',
                      hintText: 'https://.../rootfs.tar.xz',
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: prootCtr,
                    decoration: const InputDecoration(
                      labelText: 'Android 自定义 PRoot 静态二进制地址',
                      hintText: '留空使用内置 / Termux APT 池',
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: ruriCtr,
                    decoration: const InputDecoration(
                      labelText: 'Android 自定义 Ruri 下载地址 (Root)',
                      hintText: '留空从 RuriOSS/ruri Releases 自动匹配',
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: npmCtr,
                    decoration: const InputDecoration(
                      labelText: '可选 npm 镜像源 (扩展工具回退)',
                      hintText: 'https://registry.npmmirror.com',
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: wslCtr,
                    decoration: const InputDecoration(
                      labelText: 'Windows WSL 发行版名称',
                      hintText: 'PiliPlus-Debian',
                    ),
                  ),
                  if (Platform.isWindows) ...[
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: wslPathCtr,
                            decoration: const InputDecoration(
                              labelText: 'Windows WSL 安装目录 (留空使用默认目录)',
                              hintText: r'例如 D:\WSL\PiliPlus-Debian',
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        IconButton(
                          tooltip: '选择目录',
                          onPressed: () async {
                            final picked = await FilePicker.getDirectoryPath(
                              dialogTitle: '选择 WSL Debian 存储目录',
                            );
                            if (picked != null && picked.trim().isNotEmpty) {
                              wslPathCtr.text = picked.trim();
                            }
                          },
                          icon: const DesignThemeIcon(
                            role: AppIconRole.folder,
                            size: 18,
                          ),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () async {
                await _svc.updateConfig(
                  (c) => c.copyWith(
                    customRootfsUrl: rootfsCtr.text.trim(),
                    customProotUrl: prootCtr.text.trim(),
                    customRuriUrl: ruriCtr.text.trim(),
                    npmRegistry: npmCtr.text.trim().isEmpty
                        ? 'https://registry.npmmirror.com'
                        : npmCtr.text.trim(),
                    wslDistroName: wslCtr.text.trim().isEmpty
                        ? 'PiliPlus-Debian'
                        : wslCtr.text.trim(),
                    wslInstallPath: wslPathCtr.text.trim(),
                  ),
                );
                await _svc.probeHostCapabilities();
                if (ctx.mounted) Navigator.of(ctx).pop();
                SmartDialog.showToast('容器高级配置已保存');
              },
              child: const Text('保存'),
            ),
          ],
        ),
      );
    } finally {
      rootfsCtr.dispose();
      prootCtr.dispose();
      ruriCtr.dispose();
      npmCtr.dispose();
      wslCtr.dispose();
      wslPathCtr.dispose();
    }
  }

  Future<void> _pickWslInstallPath() async {
    final picked = await FilePicker.getDirectoryPath(
      dialogTitle: '选择新安装 WSL 的目标目录',
    );
    if (picked == null || picked.trim().isEmpty) return;
    await _svc.updateConfig((c) => c.copyWith(wslInstallPath: picked.trim()));
    await _svc.probeHostCapabilities();
    SmartDialog.showToast('已更新 WSL 安装目录: ${picked.trim()}');
  }

  Future<void> _moveWslDistroDialog() async {
    final picked = await FilePicker.getDirectoryPath(
      dialogTitle: '选择迁移 WSL 发行版的目标目录',
    );
    if (picked == null || picked.trim().isEmpty || !mounted) return;
    final confirmed = await showDesignDialog<bool>(
      context: context,
      builder: (ctx) => DesignAlertDialog(
        titleIconRole: AppIconRole.folder,
        title: const Text('迁移 WSL Debian 存储位置？'),
        content: Text(
          '将把当前 WSL 发行版无损迁移至：\n${picked.trim()}\n\n'
          '迁移期间会自动暂停容器终端会话，过程取决于镜像体积，请耐心等待。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('开始迁移'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    final res = await _svc.moveWslDistro(picked.trim());
    SmartDialog.showToast(res.message);
  }

  Future<void> _confirmDeleteRootfs() async {
    final confirmed = await showDesignDialog<bool>(
      context: context,
      builder: (ctx) => DesignAlertDialog(
        title: const Text('删除 Debian 容器文件？'),
        content: const Text(
          '将停止运行中的容器进程并删除本地解压的 Debian RootFS 与临时缓存，释放全部存储空间。此操作可随时重新下载恢复。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('确认清理'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await _svc.deleteContainerRootfs();
      SmartDialog.showToast('已清理 Debian 容器数据');
    }
  }

  String _formatBytes(int bytes) {
    if (bytes <= 0) return '0 MB';
    final mb = bytes / (1024 * 1024);
    if (mb >= 1024) return '${(mb / 1024).toStringAsFixed(2)} GB';
    return '${mb.toStringAsFixed(1)} MB';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final tokens = AppDesign.of(context);
    final hPad = widget.isDesktop ? 22.0 : 14.0;
    if (!_svc.supportsLocalRuntime) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: DesignSurfaceCard(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 52,
                    height: 52,
                    alignment: Alignment.center,
                    decoration: ShapeDecoration(
                      color: cs.primaryContainer.withValues(alpha: 0.7),
                      shape: tokens.cardShape(
                        radius: tokens.cardRadius,
                        borderColor: tokens.isFluent
                            ? cs.primary.withValues(alpha: 0.24)
                            : Colors.transparent,
                      ),
                    ),
                    child: DesignThemeIcon(
                      role: AppIconRole.terminal,
                      size: 26,
                      color: cs.primary,
                    ),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    '当前平台暂未集成 Debian 运行时',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '当前平台未集成 Debian 运行时。可继续使用文件工作区，或连接外部 Linux 环境。',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: cs.onSurfaceVariant,
                      height: 1.5,
                    ),
                    textAlign: TextAlign.center,
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return Obx(() {
      final cfg = _svc.config.value;
      final state = _svc.lifecycle.value;
      final cap = _svc.capabilities.value;
      final progress = _svc.downloadProgress.value;
      final statusMsg = _svc.statusMessage.value;
      final diskBytes = _svc.rootfsSizeBytes.value;

      final isBusy =
          state == ContainerLifecycleState.downloading ||
          state == ContainerLifecycleState.extracting;

      return ListView(
        padding: EdgeInsets.symmetric(horizontal: hPad, vertical: 16),
        children: [
          // 1. 总开关卡片（默认关闭）
          Card(
            elevation: 0,
            color: tokens.cardColor,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(tokens.cardRadius),
              side: BorderSide(
                color: cs.outlineVariant.withValues(alpha: 0.45),
              ),
            ),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      DesignThemeIcon.adapt(
                        Icon(
                          Icons.terminal_rounded,
                          color: cfg.enabled ? cs.primary : cs.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '虚拟 Debian Linux 容器',
                              style: theme.textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '按需下载 · Android 支持 PRoot、Chroot 和 Ruri，Windows 使用 WSL，Linux 使用 PRoot',
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: cs.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                      DesignSwitch(
                        value: cfg.enabled,
                        onChanged: (v) => unawaited(_svc.setEnabled(v)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Chip(
                        avatar: DesignThemeIcon.adapt(
                          Icon(
                            state == ContainerLifecycleState.running
                                ? Icons.play_circle_filled_rounded
                                : Icons.pause_circle_outline_rounded,
                            size: 16,
                          ),
                        ),
                        label: Text('状态：${state.label}'),
                      ),
                      Chip(
                        avatar: const DesignThemeIcon(
                          icon: Icons.memory_rounded,
                          size: 16,
                        ),
                        label: Text('架构：${cfg.effectiveArch.debArch}'),
                      ),
                      Chip(
                        avatar: const DesignThemeIcon(
                          icon: Icons.sd_storage_outlined,
                          size: 16,
                        ),
                        label: Text('占用：${_formatBytes(diskBytes)}'),
                      ),
                      if (cap != null)
                        Chip(
                          avatar: const DesignThemeIcon(
                            icon: Icons.layers_outlined,
                            size: 16,
                          ),
                          label: Text(
                            '${cap.platformName} · ${cap.backendKind}',
                          ),
                        ),
                      if (Platform.isAndroid && cap != null)
                        Chip(
                          avatar: DesignThemeIcon(
                            icon: cap.rootAvailable
                                ? Icons.verified_user_rounded
                                : Icons.shield_outlined,
                            size: 16,
                          ),
                          label: Text(
                            cap.rootAvailable
                                ? 'Root (su) 已授权'
                                : '无 Root（PRoot 模式）',
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 9,
                    ),
                    decoration: BoxDecoration(
                      color: state == ContainerLifecycleState.error
                          ? cs.errorContainer.withValues(alpha: 0.45)
                          : cs.surfaceContainerHighest.withValues(alpha: 0.55),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: state == ContainerLifecycleState.error
                            ? cs.error.withValues(alpha: 0.35)
                            : cs.outlineVariant.withValues(alpha: 0.3),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          statusMsg,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: state == ContainerLifecycleState.error
                                ? cs.onErrorContainer
                                : cs.primary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        if (cap != null && cap.note.isNotEmpty) ...[
                          const SizedBox(height: 3),
                          Text(
                            cap.note,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: cs.onSurfaceVariant,
                              fontSize: 11.5,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  if (isBusy) ...[
                    const SizedBox(height: 10),
                    LinearProgressIndicator(
                      value: progress > 0 ? progress : null,
                      borderRadius: BorderRadius.circular(6),
                    ),
                  ],
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      FilledButton.icon(
                        onPressed: isBusy ? null : _downloadRootfs,
                        icon: const DesignThemeIcon(
                          role: AppIconRole.download,
                          size: 18,
                        ),
                        label: Text(
                          cap?.backendKind == 'windows_wsl_unimported'
                              ? '下载并导入 WSL Debian'
                              : (state == ContainerLifecycleState.uninstalled
                                    ? '下载 Debian RootFS'
                                    : '重新下载/修复镜像'),
                        ),
                      ),
                      if (state != ContainerLifecycleState.running)
                        FilledButton.tonalIcon(
                          onPressed: (!cfg.enabled || isBusy)
                              ? null
                              : () async {
                                  final r = await _svc.startContainer();
                                  SmartDialog.showToast(r.message);
                                },
                          icon: const DesignThemeIcon(
                            role: AppIconRole.play,
                            size: 18,
                          ),
                          label: const Text('启动容器'),
                        )
                      else
                        FilledButton.tonalIcon(
                          onPressed: () async {
                            await _svc.stopContainer();
                            SmartDialog.showToast('容器已停止，后台零占用');
                          },
                          icon: const DesignThemeIcon(
                            role: AppIconRole.stop,
                            size: 18,
                          ),
                          label: const Text('停止容器'),
                        ),
                      OutlinedButton.icon(
                        onPressed: isBusy ? null : _confirmDeleteRootfs,
                        icon: const DesignThemeIcon(
                          role: AppIconRole.delete,
                          size: 18,
                        ),
                        label: const Text('清理镜像释放空间'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),

          // 2. 发行版与效率配置卡片
          Card(
            elevation: 0,
            color: tokens.cardColor,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(tokens.cardRadius),
              side: BorderSide(
                color: cs.outlineVariant.withValues(alpha: 0.45),
              ),
            ),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(
                        'Debian 发行版与低占用配置',
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const Spacer(),
                      TextButton.icon(
                        onPressed: _showAdvancedUrlsDialog,
                        icon: const DesignThemeIcon(
                          role: AppIconRole.settings,
                          size: 16,
                        ),
                        label: const Text('自定义 URL/WSL'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 12,
                    runSpacing: 10,
                    children: [
                      SizedBox(
                        width: widget.isDesktop ? 260 : double.infinity,
                        child: DropdownButtonFormField<DebianSuite>(
                          isExpanded: true,
                          initialValue: cfg.suite,
                          decoration: const InputDecoration(
                            labelText: 'Debian 版本',
                            isDense: true,
                            contentPadding: EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 12,
                            ),
                            border: OutlineInputBorder(),
                          ),
                          items: DebianSuite.values
                              .map(
                                (s) => DropdownMenuItem(
                                  value: s,
                                  child: Text(
                                    s.label,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              )
                              .toList(),
                          onChanged: (v) {
                            if (v != null) {
                              unawaited(
                                _svc.updateConfig((c) => c.copyWith(suite: v)),
                              );
                            }
                          },
                        ),
                      ),
                      SizedBox(
                        width: widget.isDesktop ? 260 : double.infinity,
                        child: DropdownButtonFormField<DebianMirror>(
                          isExpanded: true,
                          initialValue: cfg.mirror,
                          decoration: const InputDecoration(
                            labelText: '镜像源 (自动回退)',
                            isDense: true,
                            contentPadding: EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 12,
                            ),
                            border: OutlineInputBorder(),
                          ),
                          items: DebianMirror.values
                              .map(
                                (m) => DropdownMenuItem(
                                  value: m,
                                  child: Text(
                                    m.label,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              )
                              .toList(),
                          onChanged: (v) {
                            if (v != null) {
                              unawaited(
                                _svc.updateConfig((c) => c.copyWith(mirror: v)),
                              );
                            }
                          },
                        ),
                      ),
                      SizedBox(
                        width: widget.isDesktop ? 240 : double.infinity,
                        child: DropdownButtonFormField<ContainerArch>(
                          isExpanded: true,
                          initialValue: cfg.effectiveArch,
                          decoration: const InputDecoration(
                            labelText: 'CPU 架构',
                            isDense: true,
                            contentPadding: EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 12,
                            ),
                            border: OutlineInputBorder(),
                          ),
                          items: ContainerArch.values
                              .map(
                                (a) => DropdownMenuItem(
                                  value: a,
                                  child: Text(
                                    '${a.debArch} · ${a.gnuArch}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              )
                              .toList(),
                          onChanged: (v) {
                            if (v != null) {
                              unawaited(
                                _svc.updateConfig((c) => c.copyWith(arch: v)),
                              );
                            }
                          },
                        ),
                      ),
                      if (Platform.isAndroid)
                        SizedBox(
                          width: widget.isDesktop ? 260 : double.infinity,
                          child:
                              DropdownButtonFormField<ContainerAndroidBackend>(
                                isExpanded: true,
                                initialValue: cfg.androidBackend,
                                decoration: const InputDecoration(
                                  labelText: 'Android 容器方案',
                                  isDense: true,
                                  contentPadding: EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 12,
                                  ),
                                  border: OutlineInputBorder(),
                                ),
                                items: ContainerAndroidBackend.values
                                    .map(
                                      (b) => DropdownMenuItem(
                                        value: b,
                                        child: Text(
                                          b.label,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                    )
                                    .toList(),
                                onChanged: (v) {
                                  if (v != null) {
                                    unawaited(() async {
                                      await _svc.updateConfig(
                                        (c) => c.copyWith(androidBackend: v),
                                      );
                                      await _svc.probeHostCapabilities();
                                    }());
                                  }
                                },
                              ),
                        ),
                    ],
                  ),
                  if (Platform.isAndroid &&
                      cfg.androidBackend == ContainerAndroidBackend.ruri) ...[
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        OutlinedButton.icon(
                          onPressed: _downloadRuri,
                          icon: const DesignThemeIcon(
                            icon: Icons.cloud_download_outlined,
                            size: 16,
                          ),
                          label: Text(
                            cap?.ruriAvailable == true
                                ? 'Ruri 已就绪 (点击重新拉取)'
                                : '从 GitHub 部署 Ruri 二进制',
                          ),
                        ),
                        Text(
                          '来源: RuriOSS/ruri · ${cfg.androidBackend.desc}',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ],
                  if (Platform.isWindows) ...[
                    const SizedBox(height: 10),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: tokens.elevatedFillColor.withValues(alpha: 0.7),
                        borderRadius: BorderRadius.circular(
                          tokens.controlRadius,
                        ),
                        border: Border.all(color: tokens.hairlineColor),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              DesignThemeIcon(
                                role: AppIconRole.folder,
                                size: 15,
                                color: cs.primary,
                              ),
                              const SizedBox(width: 6),
                              Text(
                                'Windows WSL 安装与存储目录',
                                style: theme.textTheme.labelMedium?.copyWith(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          SelectableText(
                            cap?.rootfsPath.isNotEmpty == true
                                ? cap!.rootfsPath
                                : _svc.resolveWslDistroDirFor(
                                    cfg,
                                    cfg.wslDistroName,
                                  ),
                            style: theme.textTheme.bodySmall?.copyWith(
                              fontFamily: 'monospace',
                              fontSize: 11.5,
                              color: cs.onSurfaceVariant,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 8,
                            runSpacing: 6,
                            children: [
                              OutlinedButton.icon(
                                onPressed: isBusy ? null : _pickWslInstallPath,
                                icon: const DesignThemeIcon(
                                  role: AppIconRole.folder,
                                  size: 15,
                                ),
                                label: const Text('指定新安装目录'),
                              ),
                              if (cap?.rootfsInstalled == true)
                                FilledButton.tonalIcon(
                                  onPressed: isBusy
                                      ? null
                                      : _moveWslDistroDialog,
                                  icon: const DesignThemeIcon(
                                    role: AppIconRole.swap,
                                    size: 15,
                                  ),
                                  label: const Text('迁移 WSL 到其他位置'),
                                ),
                              if (cfg.wslInstallPath.isNotEmpty)
                                TextButton(
                                  onPressed: isBusy
                                      ? null
                                      : () async {
                                          await _svc.updateConfig(
                                            (c) =>
                                                c.copyWith(wslInstallPath: ''),
                                          );
                                          await _svc.probeHostCapabilities();
                                        },
                                  child: const Text('恢复默认路径'),
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: 8),
                  DesignSwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('自动向容器 Shell 注入内置代理环境变量'),
                    subtitle: const Text(
                      '开启代理后自动设置 HTTP_PROXY / HTTPS_PROXY / ALL_PROXY，加速 apt 与 npm',
                    ),
                    value: cfg.autoInjectProxy,
                    onChanged: (v) => unawaited(
                      _svc.updateConfig((c) => c.copyWith(autoInjectProxy: v)),
                    ),
                  ),
                  DesignSwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('解压时精简 /usr/share/doc 与 man 手册'),
                    subtitle: const Text('保持极致低磁盘占用（节省约 40% 空间）'),
                    value: cfg.stripDocsOnExtract,
                    onChanged: (v) => unawaited(
                      _svc.updateConfig(
                        (c) => c.copyWith(stripDocsOnExtract: v),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),

          // 3. Antigravity ACP 容器联动卡片
          Card(
            elevation: 0,
            color: tokens.cardColor,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(tokens.cardRadius),
              side: BorderSide(
                color: cs.outlineVariant.withValues(alpha: 0.45),
              ),
            ),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      DesignThemeIcon.adapt(
                        Icon(Icons.auto_awesome_rounded, color: cs.primary),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Antigravity CLI (`agy`) & ACP 联动配置',
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      Chip(
                        label: Text(
                          cfg.antigravityInstalled
                              ? 'AGY 已配置 (${cfg.antigravityVersion.isEmpty ? "ready" : cfg.antigravityVersion})'
                              : '未安装 AGY',
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '在 Debian 中安装 Antigravity CLI 并检查 ACP 支持。首次使用前，请在容器终端运行 agy 完成登录。',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: cs.onSurfaceVariant,
                    ),
                  ),
                  if (_acpProbeSummary != null) ...[
                    if (Platform.isWindows) ...[
                      const SizedBox(height: 10),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: tokens.elevatedFillColor.withValues(
                            alpha: 0.7,
                          ),
                          borderRadius: BorderRadius.circular(
                            tokens.controlRadius,
                          ),
                          border: Border.all(color: tokens.hairlineColor),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                DesignThemeIcon(
                                  role: AppIconRole.folder,
                                  size: 15,
                                  color: cs.primary,
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  'Windows WSL 安装与存储目录',
                                  style: theme.textTheme.labelMedium?.copyWith(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 4),
                            SelectableText(
                              cap?.rootfsPath.isNotEmpty == true
                                  ? cap!.rootfsPath
                                  : _svc.resolveWslDistroDirFor(
                                      cfg,
                                      cfg.wslDistroName,
                                    ),
                              style: theme.textTheme.bodySmall?.copyWith(
                                fontFamily: 'monospace',
                                fontSize: 11.5,
                                color: cs.onSurfaceVariant,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 8,
                              runSpacing: 6,
                              children: [
                                OutlinedButton.icon(
                                  onPressed: isBusy
                                      ? null
                                      : _pickWslInstallPath,
                                  icon: const DesignThemeIcon(
                                    role: AppIconRole.folder,
                                    size: 15,
                                  ),
                                  label: const Text('指定新安装目录'),
                                ),
                                if (cap?.rootfsInstalled == true)
                                  FilledButton.tonalIcon(
                                    onPressed: isBusy
                                        ? null
                                        : _moveWslDistroDialog,
                                    icon: const DesignThemeIcon(
                                      role: AppIconRole.swap,
                                      size: 15,
                                    ),
                                    label: const Text('迁移 WSL 到其他位置'),
                                  ),
                                if (cfg.wslInstallPath.isNotEmpty)
                                  TextButton(
                                    onPressed: isBusy
                                        ? null
                                        : () async {
                                            await _svc.updateConfig(
                                              (c) => c.copyWith(
                                                wslInstallPath: '',
                                              ),
                                            );
                                            await _svc.probeHostCapabilities();
                                          },
                                    child: const Text('恢复默认路径'),
                                  ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                    const SizedBox(height: 8),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: cs.surfaceContainerHigh,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        _acpProbeSummary!,
                        style: theme.textTheme.bodySmall,
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      FilledButton.icon(
                        onPressed: (!cfg.enabled || _installingAgy)
                            ? null
                            : _installAntigravity,
                        icon: _installingAgy
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const DesignThemeIcon(
                                role: AppIconRole.download,
                                icon: Icons.download_for_offline_outlined,
                                size: 18,
                              ),
                        label: Text(
                          _installingAgy ? '正在安装...' : '一键安装并配置 Antigravity',
                        ),
                      ),
                      FilledButton.tonalIcon(
                        onPressed: !cfg.enabled ? null : _probeAcp,
                        icon: const DesignThemeIcon(
                          role: AppIconRole.verified,
                          icon: Icons.health_and_safety_outlined,
                          size: 18,
                        ),
                        label: const Text('探测 AGY ACP'),
                      ),
                      OutlinedButton.icon(
                        onPressed: _bindAcpChannelToAgent,
                        icon: const DesignThemeIcon(
                          role: AppIconRole.vpn,
                          icon: Icons.hub_outlined,
                          size: 18,
                        ),
                        label: const Text('一键注册为 AI Agent 主渠道'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),

          // 4. 完整多会话交互终端控制台
          Card(
            elevation: 0,
            color: tokens.cardColor,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(tokens.cardRadius),
              side: BorderSide(
                color: cs.outlineVariant.withValues(alpha: 0.45),
              ),
            ),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: ContainerTerminalPanel(
                service: _svc,
                expandedHeight: widget.isDesktop ? 300 : 250,
              ),
            ),
          ),
        ],
      );
    });
  }
}
