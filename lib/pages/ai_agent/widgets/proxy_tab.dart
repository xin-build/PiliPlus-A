import 'dart:async';

import 'package:PiliPlus/ai_agent/proxy/agent_proxy_service.dart';
import 'package:PiliPlus/ai_agent/proxy/proxy_models.dart';
import 'package:PiliPlus/ai_agent/runtime/agent_runtime.dart';
import 'package:PiliPlus/utils/app_theme_icons.dart';
import 'package:PiliPlus/utils/design_style.dart';
import 'package:flutter/services.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

/// AI Agent 内置开源代理中枢（Mihomo / FlClash / sing-box / NekoBox / Xray）
///
/// 默认关闭且不内置任何预下载内核；支持 GitHub 按需下载/更新检测、订阅导入、
/// 规则分流、透明代理（TUN）、节点白名单筛选与容器环境变量联动。
class AgentProxyTab extends StatefulWidget {
  const AgentProxyTab({
    super.key,
    required this.controller,
    required this.isDesktop,
  });

  final AiAgentController controller;
  final bool isDesktop;

  @override
  State<AgentProxyTab> createState() => _AgentProxyTabState();
}

class _AgentProxyTabState extends State<AgentProxyTab> {
  final AgentProxyService _svc = AgentProxyService.instance;
  final TextEditingController _whitelistKwCtr = TextEditingController();
  final TextEditingController _bypassDomainCtr = TextEditingController();

  bool _testingLatencies = false;
  ProxyCoreKind? _checkingCore;

  @override
  void dispose() {
    _whitelistKwCtr.dispose();
    _bypassDomainCtr.dispose();
    super.dispose();
  }

  Future<void> _showImportSubscriptionDialog() async {
    final nameCtr = TextEditingController(text: '主力节点订阅');
    final rawCtr = TextEditingController();

    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('导入代理订阅 / 节点链接 / Clash YAML'),
        content: SizedBox(
          width: 480,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: nameCtr,
                decoration: const InputDecoration(
                  labelText: '订阅名称',
                  isDense: true,
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: rawCtr,
                maxLines: 6,
                decoration: const InputDecoration(
                  labelText: '订阅 URL / Base64 / 节点 URI / Clash YAML',
                  hintText:
                      '支持 https://... 订阅链接，或直接粘贴 vless:// / vmess:// / hysteria2:// / ss:// / trojan:// / tuic:// 或 Clash proxies:',
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('取消'),
          ),
          FilledButton.icon(
            onPressed: () async {
              final res = await _svc.importSubscription(
                name: nameCtr.text.trim(),
                urlOrContent: rawCtr.text.trim(),
              );
              if (ctx.mounted) Navigator.of(ctx).pop();
              SmartDialog.showToast(res.message);
            },
            icon: const Icon(Icons.playlist_add_check_rounded, size: 18),
            label: const Text('解析导入'),
          ),
        ],
      ),
    );
  }

  Future<void> _showAddRuleDialog() async {
    var selectedType = ProxyRuleType.domainSuffix;
    var selectedTarget = ProxyRuleTarget.proxy;
    final patternCtr = TextEditingController();
    final commentCtr = TextEditingController();

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: const Text('新增代理分流规则'),
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<ProxyRuleType>(
                  initialValue: selectedType,
                  decoration: const InputDecoration(
                    labelText: '匹配类型',
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                  items: ProxyRuleType.values
                      .map(
                        (t) => DropdownMenuItem(
                          value: t,
                          child: Text('${t.label} (${t.clashToken})'),
                        ),
                      )
                      .toList(),
                  onChanged: (v) {
                    if (v != null) setLocal(() => selectedType = v);
                  },
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: patternCtr,
                  decoration: const InputDecoration(
                    labelText: '域名 / IP-CIDR / 进程名',
                    hintText: '如 claude.ai / 192.168.0.0/16 / agy',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<ProxyRuleTarget>(
                  initialValue: selectedTarget,
                  decoration: const InputDecoration(
                    labelText: '出站策略',
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                  items: ProxyRuleTarget.values
                      .map(
                        (t) => DropdownMenuItem(
                          value: t,
                          child: Text('${t.label} (${t.clashToken})'),
                        ),
                      )
                      .toList(),
                  onChanged: (v) {
                    if (v != null) setLocal(() => selectedTarget = v);
                  },
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: commentCtr,
                  decoration: const InputDecoration(
                    labelText: '备注（可选）',
                    border: OutlineInputBorder(),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () async {
                final pat = patternCtr.text.trim();
                if (pat.isEmpty) {
                  SmartDialog.showToast('请输入匹配规则');
                  return;
                }
                await _svc.addOrToggleRule(
                  ProxyRule(
                    id: 'rule_${DateTime.now().microsecondsSinceEpoch}',
                    type: selectedType,
                    pattern: pat,
                    target: selectedTarget,
                    comment: commentCtr.text.trim(),
                  ),
                );
                if (ctx.mounted) Navigator.of(ctx).pop();
                SmartDialog.showToast('分流规则已添加');
              },
              child: const Text('添加'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showGeneratedConfigPreview() async {
    final content = _svc.generateCoreConfigContent();
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('当前内核实时生成配置 (${_svc.config.value.activeCore.label})'),
        content: SizedBox(
          width: 600,
          height: 420,
          child: SingleChildScrollView(
            child: SelectableText(
              content,
              style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: content));
              SmartDialog.showToast('已复制配置文件内容');
            },
            child: const Text('复制配置'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('关闭'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final tokens = AppDesign.of(context);
    final hPad = widget.isDesktop ? 22.0 : 14.0;

    return Obx(() {
      final cfg = _svc.config.value;
      final running = _svc.isRunning.value;
      final downloading = _svc.isDownloading.value;
      final dlProgress = _svc.downloadProgress.value;
      final statusMsg = _svc.statusMessage.value;
      final releases = _svc.latestReleases;
      final selectableNodes = cfg.effectiveSelectableNodes;
      final activeNode = cfg.activeNode;

      return ListView(
        padding: EdgeInsets.symmetric(horizontal: hPad, vertical: 16),
        children: [
          // 1. 代理总控开关（默认关闭）
          Card(
            elevation: 0,
            color: tokens.cardColor,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(tokens.cardRadius),
              side: BorderSide(color: cs.outlineVariant.withValues(alpha: 0.45)),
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
                          Icons.vpn_lock_rounded,
                          color: running
                              ? Colors.green
                              : (cfg.enabled ? cs.primary : cs.onSurfaceVariant),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'AI Agent 内置代理（多开源内核驱动）',
                              style: theme.textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '默认关闭 · 不内置预下载任何内核，支持按需从 GitHub 获取 Mihomo / FlClash / sing-box / NekoBox / Xray',
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: cs.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Switch.adaptive(
                        value: cfg.enabled,
                        onChanged: (v) => unawaited(_svc.setEnabled(v)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      Chip(
                        avatar: Icon(
                          running
                              ? Icons.check_circle_rounded
                              : Icons.power_settings_new_rounded,
                          size: 16,
                          color: running ? Colors.green : cs.onSurfaceVariant,
                        ),
                        label: Text(running ? '运行中 :${cfg.mixedPort}' : '未启动'),
                      ),
                      Chip(
                        label: Text('活跃内核：${cfg.activeCore.label}'),
                      ),
                      Chip(
                        label: Text(
                          '节点池：${selectableNodes.length}/${cfg.nodes.length}',
                        ),
                      ),
                      if (activeNode != null)
                        Chip(
                          label: Text('当前节点：${activeNode.name}'),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    statusMsg,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: cs.primary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (downloading) ...[
                    const SizedBox(height: 8),
                    LinearProgressIndicator(
                      value: dlProgress > 0 ? dlProgress : null,
                      borderRadius: BorderRadius.circular(6),
                    ),
                  ],
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      if (!running)
                        FilledButton.icon(
                          onPressed: !cfg.enabled
                              ? null
                              : () async {
                                  final r = await _svc.startProxy();
                                  SmartDialog.showToast(r.message);
                                },
                          icon: const Icon(Icons.play_arrow_rounded, size: 18),
                          label: const Text('启动内置代理'),
                        )
                      else
                        FilledButton.tonalIcon(
                          onPressed: () async {
                            await _svc.stopProxy();
                            SmartDialog.showToast('代理已停止');
                          },
                          icon: const Icon(Icons.stop_rounded, size: 18),
                          label: const Text('停止内置代理'),
                        ),
                      OutlinedButton.icon(
                        onPressed: _showImportSubscriptionDialog,
                        icon: const Icon(Icons.playlist_add_rounded, size: 18),
                        label: const Text('导入订阅 / 节点'),
                      ),
                      OutlinedButton.icon(
                        onPressed: _showGeneratedConfigPreview,
                        icon: const Icon(Icons.code_rounded, size: 18),
                        label: const Text('预览内核配置'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),

          // 2. 路由模式、透明代理与 GitHub 镜像加速
          Card(
            elevation: 0,
            color: tokens.cardColor,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(tokens.cardRadius),
              side: BorderSide(color: cs.outlineVariant.withValues(alpha: 0.45)),
            ),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '分流模式 · 透明代理 (TUN) · GitHub 镜像加速',
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 12,
                    runSpacing: 10,
                    children: [
                      SizedBox(
                        width: widget.isDesktop ? 270 : double.infinity,
                        child: DropdownButtonFormField<ProxyRoutingMode>(
                          isExpanded: true,
                          initialValue: cfg.routingMode,
                          decoration: const InputDecoration(
                            labelText: '分流策略',
                            isDense: true,
                            border: OutlineInputBorder(),
                          ),
                          items: ProxyRoutingMode.values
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
                                _svc.updateConfig(
                                  (c) => c.copyWith(routingMode: v),
                                ),
                              );
                            }
                          },
                        ),
                      ),
                      SizedBox(
                        width: widget.isDesktop ? 270 : double.infinity,
                        child: DropdownButtonFormField<GithubMirror>(
                          isExpanded: true,
                          initialValue: cfg.githubMirror,
                          decoration: const InputDecoration(
                            labelText: 'GitHub Release 下载镜像 (大陆推荐)',
                            isDense: true,
                            border: OutlineInputBorder(),
                          ),
                          items: GithubMirror.values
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
                                _svc.updateConfig(
                                  (c) => c.copyWith(githubMirror: v),
                                ),
                              );
                            }
                          },
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('透明代理 / 系统级 TUN'),
                    subtitle: const Text(
                      'Android 将申请系统 VpnService 隧道（自动放行本应用防回环）；iOS 写入 NetworkExtension 配置；桌面生成 tun 入站',
                    ),
                    value: cfg.transparentProxy,
                    onChanged: (v) => unawaited(
                      _svc.updateConfig(
                        (c) => c.copyWith(transparentProxy: v),
                      ),
                    ),
                  ),
                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('AI Agent HTTP / SDK 请求自动走内置代理'),
                    subtitle: const Text(
                      '开启代理运行时自动接管 OpenAI / Anthropic / Gemini API 通道请求',
                    ),
                    value: cfg.applyToAiAgent,
                    onChanged: (v) => unawaited(
                      _svc.updateConfig((c) => c.copyWith(applyToAiAgent: v)),
                    ),
                  ),
                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('自动共享给虚拟 Debian Linux 容器'),
                    subtitle: const Text(
                      '容器内的 curl / apt / npm / agy acp 自动继承代理端口与 NO_PROXY',
                    ),
                    value: cfg.applyToLinuxContainer,
                    onChanged: (v) => unawaited(
                      _svc.updateConfig(
                        (c) => c.copyWith(applyToLinuxContainer: v),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),

          // 3. 多开源内核下载与更新检测卡片
          Card(
            elevation: 0,
            color: tokens.cardColor,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(tokens.cardRadius),
              side: BorderSide(color: cs.outlineVariant.withValues(alpha: 0.45)),
            ),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '开源内核库与 GitHub 更新检测（点击切换或从 GitHub 下载）',
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 10),
                  for (final core in ProxyCoreKind.values) ...[
                    Builder(
                      builder: (_) {
                        final rec = cfg.installedCores[core.name];
                        final release = releases[core];
                        final isSelected = cfg.activeCore == core;
                        final checking = _checkingCore == core;
                        final hasUpdate =
                            release != null &&
                            rec != null &&
                            release.tagName.isNotEmpty &&
                            rec.version != release.tagName;
                        return Container(
                          margin: const EdgeInsets.only(bottom: 10),
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: isSelected
                                ? cs.primaryContainer.withValues(alpha: 0.35)
                                : cs.surfaceContainerHigh,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: isSelected
                                  ? cs.primary.withValues(alpha: 0.55)
                                  : cs.outlineVariant.withValues(alpha: 0.3),
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      '${core.label}  (${core.githubRepo})',
                                      style: theme.textTheme.bodyMedium?.copyWith(
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                  if (rec != null)
                                    Chip(
                                      label: Text(
                                        hasUpdate
                                            ? '${rec.version} -> ${release.tagName}'
                                            : '已装 ${rec.version}',
                                      ),
                                    )
                                  else
                                    const Chip(label: Text('未下载')),
                                ],
                              ),
                              const SizedBox(height: 4),
                              Text(
                                core.desc,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: cs.onSurfaceVariant,
                                ),
                              ),
                              const SizedBox(height: 8),
                              Wrap(
                                spacing: 8,
                                runSpacing: 6,
                                children: [
                                  if (!isSelected)
                                    OutlinedButton(
                                      onPressed: () =>
                                          unawaited(_svc.switchCore(core)),
                                      child: const Text('切换此内核'),
                                    )
                                  else
                                    const FilledButton.tonal(
                                      onPressed: null,
                                      child: Text('当前已选中'),
                                    ),
                                  OutlinedButton.icon(
                                    onPressed: checking
                                        ? null
                                        : () async {
                                            setState(() => _checkingCore = core);
                                            try {
                                              final r = await _svc
                                                  .checkCoreUpdate(core);
                                              if (r.info != null) {
                                                SmartDialog.showToast(
                                                  '${core.label} 最新版: ${r.info!.tagName}',
                                                );
                                              } else {
                                                SmartDialog.showToast(
                                                  '检测失败: ${r.error}',
                                                );
                                              }
                                            } finally {
                                              if (mounted) {
                                                setState(
                                                  () => _checkingCore = null,
                                                );
                                              }
                                            }
                                          },
                                    icon: checking
                                        ? const SizedBox(
                                            width: 14,
                                            height: 14,
                                            child: CircularProgressIndicator(
                                              strokeWidth: 2,
                                            ),
                                          )
                                        : const Icon(Icons.update_rounded,
                                            size: 16),
                                    label: const Text('检测更新'),
                                  ),
                                  FilledButton.icon(
                                    onPressed: downloading
                                        ? null
                                        : () async {
                                            final r = await _svc.downloadCore(
                                              core,
                                            );
                                            SmartDialog.showToast(r.message);
                                          },
                                    icon: const Icon(Icons.download_rounded,
                                        size: 16),
                                    label: Text(
                                      rec == null ? '从 GitHub 下载' : '更新内核',
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),

          // 4. 节点列表 & 节点白名单筛选卡片
          Card(
            elevation: 0,
            color: tokens.cardColor,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(tokens.cardRadius),
              side: BorderSide(color: cs.outlineVariant.withValues(alpha: 0.45)),
            ),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          '节点列表与「节点白名单」筛选',
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      TextButton.icon(
                        onPressed: cfg.nodes.isEmpty || _testingLatencies
                            ? null
                            : () async {
                                setState(() => _testingLatencies = true);
                                try {
                                  await _svc.testAllLatencies();
                                } finally {
                                  if (mounted) {
                                    setState(() => _testingLatencies = false);
                                  }
                                }
                              },
                        icon: _testingLatencies
                            ? const SizedBox(
                                width: 14,
                                height: 14,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(Icons.speed_rounded, size: 16),
                        label: const Text('全节点测速'),
                      ),
                    ],
                  ),
                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('仅启用「节点白名单」中的节点'),
                    subtitle: const Text(
                      '开启后只有手动加星标或命中下方关键词的节点才会出现在代理池与生成配置中',
                    ),
                    value: cfg.onlyWhitelistedNodes,
                    onChanged: (v) => unawaited(
                      _svc.updateConfig(
                        (c) => c.copyWith(onlyWhitelistedNodes: v),
                      ),
                    ),
                  ),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _whitelistKwCtr,
                          decoration: const InputDecoration(
                            isDense: true,
                            border: OutlineInputBorder(),
                            labelText: '添加白名单关键词 (如 香港 / Japan / IEPL)',
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      FilledButton.tonal(
                        onPressed: () async {
                          final kw = _whitelistKwCtr.text.trim();
                          if (kw.isEmpty) return;
                          _whitelistKwCtr.clear();
                          final next = [...cfg.nodeWhitelistKeywords];
                          if (!next.contains(kw)) next.add(kw);
                          await _svc.updateConfig(
                            (c) => c.copyWith(nodeWhitelistKeywords: next),
                          );
                        },
                        child: const Text('添加关键词'),
                      ),
                    ],
                  ),
                  if (cfg.nodeWhitelistKeywords.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: cfg.nodeWhitelistKeywords
                          .map(
                            (kw) => InputChip(
                              label: Text(kw),
                              onDeleted: () => unawaited(
                                _svc.updateConfig(
                                  (c) => c.copyWith(
                                    nodeWhitelistKeywords: c
                                        .nodeWhitelistKeywords
                                        .where((e) => e != kw)
                                        .toList(),
                                  ),
                                ),
                              ),
                            ),
                          )
                          .toList(),
                    ),
                  ],
                  const SizedBox(height: 10),
                  if (cfg.nodes.isEmpty)
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: cs.surfaceContainerHigh,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Row(
                        children: [
                          Icon(Icons.info_outline_rounded, size: 18),
                          SizedBox(width: 8),
                          Expanded(
                            child: Text('暂无节点 · 点击上方「导入订阅 / 节点」添加代理配置'),
                          ),
                        ],
                      ),
                    )
                  else
                    for (final n in selectableNodes)
                      ListTile(
                        dense: true,
                        selected: activeNode?.id == n.id,
                        leading: RadioGroup<String>(
                          groupValue: activeNode?.id,
                          onChanged: (v) {
                            if (v != null) unawaited(_svc.selectNode(v));
                          },
                          child: Radio<String>(value: n.id),
                        ),
                        title: Text(
                          n.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: Text(
                          '${n.protocol.label} · ${n.server}:${n.port}',
                        ),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (n.latencyMs != null)
                              Padding(
                                padding: const EdgeInsets.only(right: 6),
                                child: Text(
                                  n.latencyMs! > 0
                                      ? '${n.latencyMs}ms'
                                      : '超时',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: n.latencyMs! > 0
                                        ? Colors.green
                                        : cs.error,
                                  ),
                                ),
                              ),
                            IconButton(
                              tooltip: n.whitelisted ? '移出节点白名单' : '加入节点白名单',
                              onPressed: () => unawaited(
                                _svc.toggleNodeWhitelist(n.id),
                              ),
                              icon: Icon(
                                n.whitelisted
                                    ? Icons.star_rounded
                                    : Icons.star_border_rounded,
                                color: n.whitelisted
                                    ? Colors.amber
                                    : cs.onSurfaceVariant,
                                size: 20,
                              ),
                            ),
                            IconButton(
                              tooltip: '测试延迟',
                              onPressed: () =>
                                  unawaited(_svc.testNodeLatency(n.id)),
                              icon: const Icon(Icons.network_check_rounded,
                                  size: 18),
                            ),
                            IconButton(
                              tooltip: '删除节点',
                              onPressed: () =>
                                  unawaited(_svc.deleteNode(n.id)),
                              icon: const Icon(Icons.delete_outline_rounded,
                                  size: 18),
                            ),
                          ],
                        ),
                        onTap: () => unawaited(_svc.selectNode(n.id)),
                      ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),

          // 5. 分流规则与直连域名白名单卡片
          Card(
            elevation: 0,
            color: tokens.cardColor,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(tokens.cardRadius),
              side: BorderSide(color: cs.outlineVariant.withValues(alpha: 0.45)),
            ),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          '分流规则与大陆/B站直连绕过列表',
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      FilledButton.tonalIcon(
                        onPressed: _showAddRuleDialog,
                        icon: const Icon(Icons.add_rounded, size: 18),
                        label: const Text('新增规则'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  for (final rule in cfg.rules)
                    SwitchListTile.adaptive(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        '${rule.type.clashToken}, ${rule.pattern} -> ${rule.target.clashToken}',
                      ),
                      subtitle: rule.comment.isNotEmpty
                          ? Text(rule.comment)
                          : null,
                      value: rule.enabled,
                      onChanged: (v) => unawaited(
                        _svc.addOrToggleRule(rule.copyWith(enabled: v)),
                      ),
                      secondary: IconButton(
                        tooltip: '删除规则',
                        onPressed: () => unawaited(_svc.removeRule(rule.id)),
                        icon: const Icon(Icons.close_rounded, size: 18),
                      ),
                    ),
                  const Divider(height: 20),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _bypassDomainCtr,
                          decoration: const InputDecoration(
                            isDense: true,
                            border: OutlineInputBorder(),
                            labelText: '添加直连绕过域名或 CIDR (如 *.internal.corp)',
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      FilledButton.tonal(
                        onPressed: () async {
                          final d = _bypassDomainCtr.text.trim();
                          if (d.isEmpty) return;
                          _bypassDomainCtr.clear();
                          await _svc.addBypassDomain(d);
                        },
                        child: const Text('添加直连'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: cfg.bypassDomains
                        .map(
                          (d) => InputChip(
                            label: Text(d),
                            onDeleted: () =>
                                unawaited(_svc.removeBypassDomain(d)),
                          ),
                        )
                        .toList(),
                  ),
                ],
              ),
            ),
          ),
        ],
      );
    });
  }
}
