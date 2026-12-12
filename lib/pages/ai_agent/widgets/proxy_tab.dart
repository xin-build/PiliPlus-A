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
/// 对标 FlClash / NekoBox：默认关闭、默认零预置内核、完全内置环境隔离运行（绝不冲突本机现有代理），
/// 支持 CPU 架构选择、GitHub Release 镜像更新、完整协议订阅解析、多策略组、Fake-IP/DoH DNS、
/// Sniffer 嗅探、GeoData/Rule-Providers、规则优先级排序与 Clash REST 实时连接控制。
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
  final ScrollController _scrollCtr = ScrollController();

  final GlobalKey _secIsolation = GlobalKey();
  final GlobalKey _secCores = GlobalKey();
  final GlobalKey _secNodes = GlobalKey();
  final GlobalKey _secRules = GlobalKey();
  final GlobalKey _secDns = GlobalKey();
  final GlobalKey _secLive = GlobalKey();

  bool _testingLatencies = false;
  bool _refreshingSubs = false;
  bool _refreshingLive = false;
  ProxyCoreKind? _checkingCore;

  @override
  void dispose() {
    _whitelistKwCtr.dispose();
    _bypassDomainCtr.dispose();
    _scrollCtr.dispose();
    super.dispose();
  }

  void _jumpTo(GlobalKey key) {
    final ctx = key.currentContext;
    if (ctx != null) {
      Scrollable.ensureVisible(
        ctx,
        duration: const Duration(milliseconds: 280),
        curve: Curves.easeOutCubic,
      );
    }
  }

  String _conciseToast(String raw) {
    final firstLine = raw.split('\n').first.trim();
    if (firstLine.length <= 92) return firstLine;
    return '${firstLine.substring(0, 89)}...';
  }

  String _formatBytes(int bytes) {
    if (bytes <= 0) return '0 B';
    if (bytes >= 1024 * 1024 * 1024) {
      return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
    }
    if (bytes >= 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    return '${(bytes / 1024).toStringAsFixed(0)} KB';
  }

  Future<void> _showImportSubscriptionDialog() async {
    final nameCtr = TextEditingController(text: '主力节点订阅');
    final rawCtr = TextEditingController();

    await showDesignDialog<void>(
      context: context,
      builder: (ctx) => DesignAlertDialog(
        titleIconRole: AppIconRole.download,
        title: const Text('导入订阅 / 节点链接 / Clash YAML'),
        maxWidth: 480,
        content: Column(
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
                labelText: '订阅 URL / Base64 / URI / Clash YAML (block/flow)',
                hintText:
                    '支持 https://... 订阅链接，或直接粘贴 vless:// / vmess:// / hysteria2:// / ss:// / trojan:// / tuic:// 或 Clash YAML',
                border: OutlineInputBorder(),
              ),
            ),
          ],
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
            icon: const DesignThemeIcon(
              role: AppIconRole.checkCircle,
              icon: Icons.playlist_add_check_rounded,
              size: 18,
            ),
            label: const Text('解析导入'),
          ),
        ],
      ),
    );
  }

  Future<void> _showPortsDialog() async {
    final cfg = _svc.config.value;
    final mixedCtr = TextEditingController(text: '${cfg.mixedPort}');
    final socksCtr = TextEditingController(text: '${cfg.socksPort}');
    final ctrlCtr = TextEditingController(text: '${cfg.controllerPort}');
    final dnsCtr = TextEditingController(text: '${cfg.dns.listenPort}');
    final secretCtr = TextEditingController(text: cfg.advanced.controllerSecret);

    await showDesignDialog<void>(
      context: context,
      builder: (ctx) => DesignAlertDialog(
        titleIconRole: AppIconRole.network,
        title: const Text('内置隔离端口与控制器配置'),
        maxWidth: 420,
        content: SingleChildScrollView(
          child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '默认使用 27890 / 27891 / 29090 / 21053 高端口，避免与本机 FlClash/Clash (7890/9090) 冲突；开启自动避让后若遇占用会自动分配空闲回环端口。',
                  style: Theme.of(ctx).textTheme.bodySmall,
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: mixedCtr,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Mixed (HTTP+SOCKS5) 端口',
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: socksCtr,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: '独立 SOCKS5 端口',
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: ctrlCtr,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'External Controller API 端口',
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: dnsCtr,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: '内置 DNS 监听端口',
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: secretCtr,
                  decoration: const InputDecoration(
                    labelText: 'External Controller 密钥 Secret（可选）',
                    isDense: true,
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
              final m = int.tryParse(mixedCtr.text.trim()) ?? 27890;
              final s = int.tryParse(socksCtr.text.trim()) ?? 27891;
              final cPort = int.tryParse(ctrlCtr.text.trim()) ?? 29090;
              final dPort = int.tryParse(dnsCtr.text.trim()) ?? 21053;
              await _svc.updateConfig(
                (cur) => cur.copyWith(
                  mixedPort: m.clamp(1024, 65530),
                  socksPort: s.clamp(1024, 65530),
                  controllerPort: cPort.clamp(1024, 65530),
                  dns: cur.dns.copyWith(listenPort: dPort.clamp(1024, 65530)),
                  advanced: cur.advanced.copyWith(
                    controllerSecret: secretCtr.text.trim(),
                  ),
                ),
              );
              if (ctx.mounted) Navigator.of(ctx).pop();
              SmartDialog.showToast('端口配置已保存');
            },
            child: const Text('保存'),
          ),
        ],
      ),
    );
  }

  Future<void> _showAddRuleDialog() async {
    var selectedType = ProxyRuleType.domainSuffix;
    var selectedTarget = ProxyRuleTarget.proxy;
    var noResolve = false;
    final patternCtr = TextEditingController();
    final commentCtr = TextEditingController();

    await showDesignDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => DesignAlertDialog(
          titleIconRole: AppIconRole.tune,
          title: const Text('新增分流规则'),
          maxWidth: 440,
          content: SingleChildScrollView(
            child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  DropdownButtonFormField<ProxyRuleType>(
                    initialValue: selectedType,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: '规则类型',
                      isDense: true,
                      border: OutlineInputBorder(),
                    ),
                    items: ProxyRuleType.values
                        .map(
                          (t) => DropdownMenuItem(
                            value: t,
                            child: Text('${t.clashToken} · ${t.label}'),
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
                      labelText: '匹配内容 (域名 / CIDR / GEOSITE / 端口 / 进程名)',
                      hintText: '如 claude.ai / geolocation-!cn / CN / 192.168.0.0/16',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<ProxyRuleTarget>(
                    initialValue: selectedTarget,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: '出站策略',
                      isDense: true,
                      border: OutlineInputBorder(),
                    ),
                    items: ProxyRuleTarget.values
                        .map(
                          (t) => DropdownMenuItem(
                            value: t,
                            child: Text(t.label),
                          ),
                        )
                        .toList(),
                    onChanged: (v) {
                      if (v != null) setLocal(() => selectedTarget = v);
                    },
                  ),
                  if (selectedType.supportsNoResolve) ...[
                    const SizedBox(height: 6),
                    DesignSwitchListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: const Text('no-resolve（跳过 DNS 解析）'),
                      value: noResolve,
                      onChanged: (v) => setLocal(() => noResolve = v),
                    ),
                  ],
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
                    noResolve: noResolve,
                    comment: commentCtr.text.trim(),
                  ),
                );
                if (ctx.mounted) Navigator.of(ctx).pop();
                SmartDialog.showToast('分流规则已添加至顶部优先级');
              },
              child: const Text('添加'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showDnsAdvancedDialog() async {
    final dns = _svc.config.value.dns;
    final adv = _svc.config.value.advanced;
    final bootstrapCtr = TextEditingController(
      text: dns.defaultNameserver.join('\n'),
    );
    final nameserverCtr = TextEditingController(
      text: dns.nameserver.join('\n'),
    );
    final proxyDnsCtr = TextEditingController(
      text: dns.proxyServerNameserver.join('\n'),
    );
    final fallbackCtr = TextEditingController(text: dns.fallback.join('\n'));
    final fakeIpRangeCtr = TextEditingController(text: dns.fakeIpRange);
    final fakeIpFilterCtr = TextEditingController(
      text: dns.fakeIpFilter.join('\n'),
    );
    final policyCtr = TextEditingController(
      text: dns.nameserverPolicy.entries
          .map((e) => '${e.key}=${e.value}')
          .join('\n'),
    );
    final testUrlCtr = TextEditingController(text: adv.latencyTestUrl);

    List<String> splitLines(String s) => s
        .split(RegExp(r'[\r\n,]+'))
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();

    await showDesignDialog<void>(
      context: context,
      builder: (ctx) => DesignAlertDialog(
        titleIconRole: AppIconRole.network,
        title: const Text('DNS / DoH / Fake-IP 高级编辑'),
        maxWidth: 540,
        content: SizedBox(
          height: 460,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  controller: fakeIpRangeCtr,
                  decoration: const InputDecoration(
                    labelText: 'Fake-IP 网段 (fake-ip-range)',
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: bootstrapCtr,
                  maxLines: 2,
                  decoration: const InputDecoration(
                    labelText: 'Default Nameserver (DoH 引导 DNS)',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: nameserverCtr,
                  maxLines: 3,
                  decoration: const InputDecoration(
                    labelText: 'Nameserver (主 DNS / 国内 DoH，每行一个)',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: proxyDnsCtr,
                  maxLines: 2,
                  decoration: const InputDecoration(
                    labelText: 'Proxy-Server Nameserver (节点域名专用 DNS)',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: fallbackCtr,
                  maxLines: 3,
                  decoration: const InputDecoration(
                    labelText: 'Fallback Nameserver (海外防污染 DoH，每行一个)',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: policyCtr,
                  maxLines: 3,
                  decoration: const InputDecoration(
                    labelText: 'Nameserver-Policy (格式: geosite:cn=https://...)',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: fakeIpFilterCtr,
                  maxLines: 3,
                  decoration: const InputDecoration(
                    labelText: 'Fake-IP 跳过列表 (fake-ip-filter)',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: testUrlCtr,
                  decoration: const InputDecoration(
                    labelText: 'URL-Test 测速探针地址',
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                ),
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
              final nextPolicy = <String, String>{};
              for (final line in policyCtr.text.split(RegExp(r'[\r\n]+'))) {
                final idx = line.indexOf('=');
                if (idx > 0) {
                  final k = line.substring(0, idx).trim();
                  final v = line.substring(idx + 1).trim();
                  if (k.isNotEmpty && v.isNotEmpty) nextPolicy[k] = v;
                }
              }
              await _svc.updateConfig(
                (c) => c.copyWith(
                  dns: c.dns.copyWith(
                    fakeIpRange: fakeIpRangeCtr.text.trim().isEmpty
                        ? '198.18.0.1/16'
                        : fakeIpRangeCtr.text.trim(),
                    defaultNameserver: splitLines(bootstrapCtr.text),
                    nameserver: splitLines(nameserverCtr.text),
                    proxyServerNameserver: splitLines(proxyDnsCtr.text),
                    fallback: splitLines(fallbackCtr.text),
                    fakeIpFilter: splitLines(fakeIpFilterCtr.text),
                    nameserverPolicy: nextPolicy,
                  ),
                  advanced: c.advanced.copyWith(
                    latencyTestUrl: testUrlCtr.text.trim().isEmpty
                        ? 'https://www.gstatic.com/generate_204'
                        : testUrlCtr.text.trim(),
                  ),
                ),
              );
              if (ctx.mounted) Navigator.of(ctx).pop();
              SmartDialog.showToast('DNS 与测速参数已更新');
            },
            child: const Text('保存应用'),
          ),
        ],
      ),
    );
  }

  Future<void> _showConfigOverrideDialog() async {
    final overrideCtr = TextEditingController(
      text: _svc.config.value.advanced.configOverrideText,
    );
    await showDesignDialog<void>(
      context: context,
      builder: (ctx) => DesignAlertDialog(
        titleIconRole: AppIconRole.edit,
        title: const Text('自定义 YAML/JSON 配置覆写片段'),
        maxWidth: 560,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              '追加到生成配置末尾的高级自定义段（如 extra hosts / experimental / script）：',
            ),
            const SizedBox(height: 10),
            TextField(
              controller: overrideCtr,
              maxLines: 10,
              style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
              decoration: const InputDecoration(
                hintText: 'hosts:\n  my.internal: 10.0.0.5',
                border: OutlineInputBorder(),
              ),
            ),
          ],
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
                  advanced: c.advanced.copyWith(
                    configOverrideText: overrideCtr.text,
                  ),
                ),
              );
              if (ctx.mounted) Navigator.of(ctx).pop();
              SmartDialog.showToast('配置覆写已保存');
            },
            child: const Text('保存覆写'),
          ),
        ],
      ),
    );
  }

  Future<void> _showGeneratedConfigPreview() async {
    final content = _svc.generateCoreConfigContent();
    await showDesignDialog<void>(
      context: context,
      builder: (ctx) => DesignAlertDialog(
        titleIconRole: AppIconRole.terminal,
        title: Text('实时生成的内核配置 (${_svc.config.value.activeCore.label})'),
        maxWidth: 620,
        content: SizedBox(
          height: 440,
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
              SmartDialog.showToast('已复制完整配置文件');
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

  Widget _buildCard(
    BuildContext context, {
    Key? key,
    required Widget child,
  }) {
    return DesignSurfaceCard(
      key: key,
      padding: const EdgeInsets.all(16),
      child: child,
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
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
      final effMixed = _svc.effectiveMixedPort;
      final effCtrl = _svc.effectiveControllerPort;
      final conns = _svc.liveConnections;
      final logs = _svc.runtimeLogs;

      return ListView(
        controller: _scrollCtr,
        padding: EdgeInsets.symmetric(horizontal: hPad, vertical: 16),
        children: [
          // 1. 代理总控 & 内置环境零冲突状态台
          _buildCard(
            context,
            key: _secIsolation,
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
                            '默认关闭 · 完全内置环境隔离运行，自动避让冲突端口，不接管本机原有 FlClash/Clash 代理',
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
                const SizedBox(height: 10),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    DesignActionChip(
                      label: const Text('隔离与端口'),
                      onPressed: () => _jumpTo(_secIsolation),
                    ),
                    DesignActionChip(
                      label: const Text('架构与内核'),
                      onPressed: () => _jumpTo(_secCores),
                    ),
                    DesignActionChip(
                      label: const Text('节点与订阅'),
                      onPressed: () => _jumpTo(_secNodes),
                    ),
                    DesignActionChip(
                      label: const Text('规则与路由'),
                      onPressed: () => _jumpTo(_secRules),
                    ),
                    DesignActionChip(
                      label: const Text('DNS与高级'),
                      onPressed: () => _jumpTo(_secDns),
                    ),
                    DesignActionChip(
                      label: const Text('连接与日志'),
                      onPressed: () => _jumpTo(_secLive),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    Chip(
                      avatar: DesignThemeIcon.adapt(
                        Icon(
                          running
                              ? Icons.check_circle_rounded
                              : Icons.power_settings_new_rounded,
                          size: 16,
                          color: running ? Colors.green : cs.onSurfaceVariant,
                        ),
                      ),
                      label: Text(
                        running ? '运行中 :$effMixed (API:$effCtrl)' : '未启动 :${cfg.mixedPort}',
                      ),
                    ),
                    Chip(
                      label: Text(
                        '${cfg.activeCore.label} · ${cfg.effectiveArchToken}',
                      ),
                    ),
                    Chip(
                      label: Text(
                        cfg.effectiveIsolationMode ==
                                ProxyIsolationMode.builtinIsolated
                            ? '内置环境隔离'
                            : '独立 TUN 模式',
                      ),
                    ),
                    Chip(
                      label: Text(
                        '节点 ${selectableNodes.length}/${cfg.nodes.length}',
                      ),
                    ),
                    if (_svc.liveMemoryBytes.value > 0)
                      Chip(
                        label: Text(
                          '内存 ${_formatBytes(_svc.liveMemoryBytes.value)}',
                        ),
                      ),
                    if (activeNode != null)
                      Chip(label: Text('当前：${activeNode.name}')),
                  ],
                ),
                const SizedBox(height: 8),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: (statusMsg.contains('失败') || statusMsg.contains('不兼容'))
                        ? cs.errorContainer.withValues(alpha: 0.45)
                        : cs.surfaceContainerHighest.withValues(alpha: 0.5),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    statusMsg,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: (statusMsg.contains('失败') || statusMsg.contains('不兼容'))
                          ? cs.onErrorContainer
                          : cs.primary,
                      fontWeight: FontWeight.w600,
                    ),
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
                                SmartDialog.showToast(_conciseToast(r.message));
                              },
                        icon: const DesignThemeIcon(
                          role: AppIconRole.play,
                          size: 18,
                        ),
                        label: const Text('启动内置代理'),
                      )
                    else
                      FilledButton.tonalIcon(
                        onPressed: () async {
                          await _svc.stopProxy();
                          SmartDialog.showToast('代理已停止');
                        },
                        icon: const DesignThemeIcon(
                          role: AppIconRole.stop,
                          size: 18,
                        ),
                        label: const Text('停止内置代理'),
                      ),
                    OutlinedButton.icon(
                      onPressed: _showImportSubscriptionDialog,
                      icon: const DesignThemeIcon(
                        role: AppIconRole.publish,
                        size: 18,
                      ),
                      label: const Text('导入订阅 / 节点'),
                    ),
                    OutlinedButton.icon(
                      onPressed: _showPortsDialog,
                      icon: const DesignThemeIcon(
                        role: AppIconRole.network,
                        icon: Icons.settings_ethernet_rounded,
                        size: 18,
                      ),
                      label: const Text('端口与密钥'),
                    ),
                    OutlinedButton.icon(
                      onPressed: _showGeneratedConfigPreview,
                      icon: const DesignThemeIcon(
                        role: AppIconRole.terminal,
                        size: 18,
                      ),
                      label: const Text('预览完整配置'),
                    ),
                    OutlinedButton.icon(
                      onPressed: _showConfigOverrideDialog,
                      icon: const DesignThemeIcon(
                        role: AppIconRole.edit,
                        size: 18,
                      ),
                      label: const Text('配置覆写'),
                    ),
                  ],
                ),
                const Divider(height: 22),
                Wrap(
                  spacing: 12,
                  runSpacing: 10,
                  children: [
                    SizedBox(
                      width: widget.isDesktop ? 280 : double.infinity,
                      child: DropdownButtonFormField<ProxyIsolationMode>(
                        isExpanded: true,
                        initialValue: cfg.effectiveIsolationMode,
                        decoration: const InputDecoration(
                          labelText: '运行隔离模式',
                          isDense: true,
                          contentPadding: EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 12,
                          ),
                          border: OutlineInputBorder(),
                        ),
                        items: ProxyIsolationMode.values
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
                          if (v != null) unawaited(_svc.setIsolationMode(v));
                        },
                      ),
                    ),
                    SizedBox(
                      width: widget.isDesktop ? 240 : double.infinity,
                      child: DropdownButtonFormField<ProxyRoutingMode>(
                        isExpanded: true,
                        initialValue: cfg.routingMode,
                        decoration: const InputDecoration(
                          labelText: '分流模式',
                          isDense: true,
                          contentPadding: EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 12,
                          ),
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
                  ],
                ),
                const SizedBox(height: 8),
                DesignSwitchListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: const Text('自动检测并避让本机冲突端口 + 屏蔽宿主机代理回环'),
                  subtitle: const Text(
                    '默认高端口 27890/29090；启动前检测端口占用，且清除内核子进程继承的 HTTP_PROXY，绝不与本机 FlClash 冲突',
                  ),
                  value: cfg.advanced.autoAvoidPortConflict,
                  onChanged: (v) => unawaited(
                    _svc.updateConfig(
                      (c) => c.copyWith(
                        advanced: c.advanced.copyWith(
                          autoAvoidPortConflict: v,
                        ),
                      ),
                    ),
                  ),
                ),
                DesignSwitchListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: const Text('AI Agent 大模型与 AGY ACP 自动走内置隔离代理'),
                  subtitle: const Text(
                    '仅接管 OpenAI / Anthropic / Gemini / AGY ACP 通道请求',
                  ),
                  value: cfg.applyToAiAgent,
                  onChanged: (v) => unawaited(
                    _svc.updateConfig((c) => c.copyWith(applyToAiAgent: v)),
                  ),
                ),
                DesignSwitchListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: const Text('MCP 工具与虚拟 Debian 容器自动共享内置代理'),
                  subtitle: const Text(
                    '容器内 curl / apt / npm 与远程 MCP 服务器统一通过内置隔离端口出站',
                  ),
                  value: cfg.applyToLinuxContainer && cfg.applyToMcp,
                  onChanged: (v) => unawaited(
                    _svc.updateConfig(
                      (c) => c.copyWith(
                        applyToLinuxContainer: v,
                        applyToMcp: v,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),

          // 2. 架构选择、GitHub 镜像与五大多开源内核下载管理
          _buildCard(
            context,
            key: _secCores,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'CPU 架构选择 · GitHub 加速 · 开源内核下载与更新',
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
                      width: widget.isDesktop ? 260 : double.infinity,
                      child: DropdownButtonFormField<ProxyTargetArch>(
                        isExpanded: true,
                        initialValue: cfg.targetArch,
                        decoration: const InputDecoration(
                          labelText: '目标 CPU 架构',
                          isDense: true,
                          contentPadding: EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 12,
                          ),
                          border: OutlineInputBorder(),
                        ),
                        items: ProxyTargetArch.values
                            .map(
                              (a) => DropdownMenuItem(
                                value: a,
                                child: Text(
                                  a == ProxyTargetArch.auto
                                      ? '${a.label} (${ProxyTargetArch.detectHostArchToken()})'
                                      : a.label,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            )
                            .toList(),
                        onChanged: (v) {
                          if (v != null) unawaited(_svc.setTargetArch(v));
                        },
                      ),
                    ),
                    SizedBox(
                      width: widget.isDesktop ? 260 : double.infinity,
                      child: DropdownButtonFormField<GithubMirror>(
                        isExpanded: true,
                        initialValue: cfg.githubMirror,
                        decoration: const InputDecoration(
                          labelText: 'GitHub Release 镜像',
                          isDense: true,
                          contentPadding: EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 12,
                          ),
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
                    if (cfg.githubMirror == GithubMirror.custom)
                      SizedBox(
                        width: widget.isDesktop ? 320 : double.infinity,
                        child: TextFormField(
                          initialValue: cfg.customGithubMirrorPrefix,
                          decoration: const InputDecoration(
                            labelText: '自定义 GitHub 反代前缀',
                            hintText: '如 https://mirror.ghproxy.com/',
                            isDense: true,
                            contentPadding: EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 12,
                            ),
                            border: OutlineInputBorder(),
                          ),
                          onChanged: (v) => unawaited(
                            _svc.updateConfig(
                              (c) => c.copyWith(
                                customGithubMirrorPrefix: v.trim(),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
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
                      final binaryError =
                          rec != null ? _svc.hostBinaryErrorFor(core) : null;
                      return Container(
                        margin: const EdgeInsets.only(bottom: 10),
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: isSelected
                              ? cs.primaryContainer.withValues(alpha: 0.35)
                              : cs.surfaceContainerHigh,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: binaryError != null
                                ? cs.error.withValues(alpha: 0.6)
                                : (isSelected
                                      ? cs.primary.withValues(alpha: 0.55)
                                      : cs.outlineVariant.withValues(alpha: 0.3)),
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    '${core.label}  (${core.effectiveDownloadRepo})',
                                    style: theme.textTheme.bodyMedium?.copyWith(
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                                if (binaryError != null)
                                  Chip(
                                    backgroundColor: cs.errorContainer.withValues(
                                      alpha: 0.7,
                                    ),
                                    label: Text(
                                      '非本机格式 · 需重下',
                                      style: TextStyle(
                                        color: cs.onErrorContainer,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  )
                                else if (rec != null)
                                  Chip(
                                    label: Text(
                                      hasUpdate
                                          ? '${rec.version} -> ${release.tagName}'
                                          : '已装 ${rec.version}${rec.arch.isNotEmpty ? ' · ${rec.arch}' : ''}',
                                    ),
                                  )
                                else
                                  const Chip(label: Text('未下载')),
                              ],
                            ),
                            const SizedBox(height: 4),
                            Text(
                              binaryError ?? core.desc,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: binaryError != null
                                    ? cs.error
                                    : cs.onSurfaceVariant,
                              ),
                            ),
                            if (release != null) ...[
                              const SizedBox(height: 4),
                              Text(
                                '匹配资产：${release.assetName} (${release.tagName})',
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: cs.primary,
                                  fontSize: 11.5,
                                ),
                              ),
                            ],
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
                                            final r = await _svc.checkCoreUpdate(
                                              core,
                                            );
                                            if (r.info != null) {
                                              SmartDialog.showToast(
                                                '${core.label} 最新版: ${r.info!.tagName} (${r.info!.assetName})',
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
                                      : const DesignThemeIcon(
                                          role: AppIconRole.systemUpdate,
                                          icon: Icons.update_rounded,
                                          size: 16,
                                        ),
                                  label: const Text('检测更新'),
                                ),
                                FilledButton.icon(
                                  onPressed: downloading
                                      ? null
                                      : () async {
                                          final r = await _svc.downloadCore(core);
                                          SmartDialog.showToast(
                                            _conciseToast(r.message),
                                          );
                                        },
                                  icon: const DesignThemeIcon(
                                    role: AppIconRole.download,
                                    size: 16,
                                  ),
                                  label: Text(
                                    binaryError != null
                                        ? '修复重下内核'
                                        : (rec == null ? '从 GitHub 下载' : '更新内核'),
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
          const SizedBox(height: 14),

          // 3. 订阅管理、策略组与「节点白名单」筛选
          _buildCard(
            context,
            key: _secNodes,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '订阅、策略组与「节点白名单」筛选',
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    if (cfg.subscriptions.isNotEmpty)
                      TextButton.icon(
                        onPressed: _refreshingSubs
                            ? null
                            : () async {
                                setState(() => _refreshingSubs = true);
                                try {
                                  final r = await _svc.refreshAllSubscriptions();
                                  SmartDialog.showToast(
                                    '已更新 ${r.updatedSubs} 个订阅，共 ${r.totalNodes} 个节点',
                                  );
                                } finally {
                                  if (mounted) {
                                    setState(() => _refreshingSubs = false);
                                  }
                                }
                              },
                        icon: const DesignThemeIcon(role: AppIconRole.sync, size: 16),
                        label: const Text('全部更新'),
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
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const DesignThemeIcon(role: AppIconRole.speed, size: 16),
                      label: const Text('全节点测速'),
                    ),
                  ],
                ),
                if (cfg.subscriptions.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  for (final sub in cfg.subscriptions)
                    Container(
                      margin: const EdgeInsets.only(bottom: 8),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: cs.surfaceContainerHigh,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '${sub.name} (${sub.nodeCount} 节点)',
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                if (sub.totalBytes > 0)
                                  Text(
                                    '已用 ${_formatBytes(sub.uploadBytes + sub.downloadBytes)} / ${_formatBytes(sub.totalBytes)}',
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      color: cs.onSurfaceVariant,
                                      fontSize: 11,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          IconButton(
                            tooltip: '更新此订阅',
                            onPressed: () async {
                              final r = await _svc.refreshSubscription(sub.id);
                              SmartDialog.showToast(r.message);
                            },
                            icon: const DesignThemeIcon(
                              role: AppIconRole.refresh,
                              size: 18,
                            ),
                          ),
                          IconButton(
                            tooltip: '删除订阅',
                            onPressed: () =>
                                unawaited(_svc.deleteSubscription(sub.id)),
                            icon: const DesignThemeIcon(
                              role: AppIconRole.delete,
                              size: 18,
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    const Text('策略组：', style: TextStyle(fontSize: 12)),
                    for (final g in const ['PROXY', 'AUTO', 'FALLBACK'])
                      ChoiceChip(
                        label: Text(g),
                        selected: cfg.activeGroupName == g,
                        onSelected: (sel) {
                          if (!sel) return;
                          unawaited(
                            _svc.updateConfig(
                              (c) => c.copyWith(activeGroupName: g),
                            ),
                          );
                        },
                      ),
                  ],
                ),
                DesignSwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('仅启用「节点白名单」中的节点'),
                  subtitle: const Text(
                    '开启后只有手动加星标或命中下方关键词的节点才会进入代理池与导出配置',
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
                                  nodeWhitelistKeywords: c.nodeWhitelistKeywords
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
                        DesignThemeIcon(role: AppIconRole.about, size: 18),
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
                        '${n.protocol.label} · ${n.server}:${n.port}'
                        '${n.params['network'] != null ? ' · ${n.params['network']}' : ''}',
                      ),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (n.latencyMs != null)
                            Padding(
                              padding: const EdgeInsets.only(right: 6),
                              child: Text(
                                n.latencyMs! > 0 ? '${n.latencyMs}ms' : '超时',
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
                            onPressed: () =>
                                unawaited(_svc.toggleNodeWhitelist(n.id)),
                            icon: DesignThemeIcon(
                              role: AppIconRole.favorite,
                              selected: n.whitelisted,
                              color: n.whitelisted
                                  ? Colors.amber
                                  : cs.onSurfaceVariant,
                              size: 20,
                            ),
                          ),
                          IconButton(
                            tooltip: '测试延迟',
                            onPressed: () => unawaited(_svc.testNodeLatency(n.id)),
                            icon: const DesignThemeIcon(
                              role: AppIconRole.network,
                              size: 18,
                            ),
                          ),
                          IconButton(
                            tooltip: '删除节点',
                            onPressed: () => unawaited(_svc.deleteNode(n.id)),
                            icon: const DesignThemeIcon(
                              role: AppIconRole.delete,
                              size: 18,
                            ),
                          ),
                        ],
                      ),
                      onTap: () => unawaited(_svc.selectNode(n.id)),
                    ),
              ],
            ),
          ),
          const SizedBox(height: 14),

          // 4. 分流规则、预设包、Rule-Providers 与直连绕过
          _buildCard(
            context,
            key: _secRules,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '分流规则 · 规则集 (Rule-Providers) · 直连绕过',
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    FilledButton.tonalIcon(
                      onPressed: _showAddRuleDialog,
                      icon: const DesignThemeIcon(role: AppIconRole.add, size: 18),
                      label: const Text('新增规则'),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    DesignActionChip(
                      label: const Text('+ AI & GitHub 规则包'),
                      onPressed: () => unawaited(_svc.applyRulePreset('ai_pack')),
                    ),
                    DesignActionChip(
                      label: const Text('+ 大陆 GeoSite/GeoIP 直连'),
                      onPressed: () =>
                          unawaited(_svc.applyRulePreset('cn_geo_direct')),
                    ),
                    DesignActionChip(
                      label: const Text('+ 广告追踪拦截'),
                      onPressed: () =>
                          unawaited(_svc.applyRulePreset('ads_block')),
                    ),
                    DesignActionChip(
                      label: const Text('恢复默认规则'),
                      onPressed: () => unawaited(_svc.applyRulePreset('reset')),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                for (int i = 0; i < cfg.rules.length; i++)
                  Builder(
                    builder: (_) {
                      final rule = cfg.rules[i];
                      return ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        leading: DesignSwitch(
                          compact: true,
                          value: rule.enabled,
                          onChanged: (v) => unawaited(
                            _svc.addOrToggleRule(rule.copyWith(enabled: v)),
                          ),
                        ),
                        title: Text(
                          rule.toClashRuleLine(),
                          style: const TextStyle(
                            fontFamily: 'monospace',
                            fontSize: 12.5,
                          ),
                        ),
                        subtitle: rule.comment.isNotEmpty
                            ? Text(rule.comment)
                            : null,
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              tooltip: '上移优先级',
                              onPressed: i == 0
                                  ? null
                                  : () => unawaited(_svc.moveRule(rule.id, -1)),
                              icon: const DesignThemeIcon(
                                role: AppIconRole.arrowUp,
                                size: 16,
                              ),
                            ),
                            IconButton(
                              tooltip: '下移优先级',
                              onPressed: i == cfg.rules.length - 1
                                  ? null
                                  : () => unawaited(_svc.moveRule(rule.id, 1)),
                              icon: const DesignThemeIcon(
                                role: AppIconRole.arrowDown,
                                size: 16,
                              ),
                            ),
                            IconButton(
                              tooltip: '删除规则',
                              onPressed: () =>
                                  unawaited(_svc.removeRule(rule.id)),
                              icon: const DesignThemeIcon(
                                role: AppIconRole.close,
                                size: 17,
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                if (cfg.ruleProviders.isNotEmpty) ...[
                  const Divider(height: 18),
                  Text(
                    '远程规则集 (Rule-Providers)',
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  for (final rp in cfg.ruleProviders)
                    DesignSwitchListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: Text('${rp.name} (${rp.behavior} · ${rp.format})'),
                      subtitle: Text(
                        rp.url,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      value: rp.enabled,
                      onChanged: (v) => unawaited(
                        _svc.addOrToggleRuleProvider(rp.copyWith(enabled: v)),
                      ),
                    ),
                ],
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
          const SizedBox(height: 14),

          // 5. DNS (Fake-IP / DoH / Policy)、Sniffer 与内核高级调优
          _buildCard(
            context,
            key: _secDns,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'DNS (Fake-IP / DoH / 分流) 与内核高级参数',
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    FilledButton.tonalIcon(
                      onPressed: _showDnsAdvancedDialog,
                      icon: const DesignThemeIcon(
                        role: AppIconRole.network,
                        icon: Icons.dns_rounded,
                        size: 17,
                      ),
                      label: const Text('编辑 DoH 与策略'),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 12,
                  runSpacing: 10,
                  children: [
                    SizedBox(
                      width: widget.isDesktop ? 280 : double.infinity,
                      child: DropdownButtonFormField<ProxyDnsEnhancedMode>(
                        isExpanded: true,
                        initialValue: cfg.dns.enhancedMode,
                        decoration: const InputDecoration(
                          labelText: 'DNS 增强模式',
                          isDense: true,
                          contentPadding: EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 12,
                          ),
                          border: OutlineInputBorder(),
                        ),
                        items: ProxyDnsEnhancedMode.values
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
                                (c) => c.copyWith(
                                  dns: c.dns.copyWith(enhancedMode: v),
                                ),
                              ),
                            );
                          }
                        },
                      ),
                    ),
                    SizedBox(
                      width: widget.isDesktop ? 220 : double.infinity,
                      child: DropdownButtonFormField<String>(
                        isExpanded: true,
                        initialValue: cfg.advanced.findProcessMode,
                        decoration: const InputDecoration(
                          labelText: '进程匹配模式',
                          isDense: true,
                          contentPadding: EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 12,
                          ),
                          border: OutlineInputBorder(),
                        ),
                        items: const [
                          DropdownMenuItem(value: 'strict', child: Text('strict (精准)')),
                          DropdownMenuItem(value: 'always', child: Text('always (始终)')),
                          DropdownMenuItem(value: 'off', child: Text('off (关闭节省性能)')),
                        ],
                        onChanged: (v) {
                          if (v != null) {
                            unawaited(
                              _svc.updateConfig(
                                (c) => c.copyWith(
                                  advanced: c.advanced.copyWith(
                                    findProcessMode: v,
                                  ),
                                ),
                              ),
                            );
                          }
                        },
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                DesignSwitchListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: const Text('启用内核 DNS 解析引擎 (DoH + Fake-IP + Respect-Rules)'),
                  subtitle: Text(
                    '监听 :${cfg.dns.listenPort} · Fake-IP: ${cfg.dns.fakeIpRange} · 国内 ${cfg.dns.nameserver.length} / 海外 Fallback ${cfg.dns.fallback.length}',
                  ),
                  value: cfg.dns.enable,
                  onChanged: (v) => unawaited(
                    _svc.updateConfig(
                      (c) => c.copyWith(dns: c.dns.copyWith(enable: v)),
                    ),
                  ),
                ),
                DesignSwitchListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: const Text('DNS 优先使用 HTTP/3 (DoH3 · 默认关闭防 UDP 限速超时)'),
                  subtitle: const Text('若运营商阻断或限速 QUIC 443 端口建议关闭，改用稳定 TLS DoH'),
                  value: cfg.dns.preferH3,
                  onChanged: (v) => unawaited(
                    _svc.updateConfig(
                      (c) => c.copyWith(dns: c.dns.copyWith(preferH3: v)),
                    ),
                  ),
                ),
                DesignSwitchListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: const Text('流量域名嗅探 (Sniffer HTTP / TLS / QUIC)'),
                  subtitle: const Text('避免仅带 IP 请求绕过域名分流或 Fake-IP 反解失败'),
                  value: cfg.advanced.snifferEnabled,
                  onChanged: (v) => unawaited(
                    _svc.updateConfig(
                      (c) => c.copyWith(
                        advanced: c.advanced.copyWith(snifferEnabled: v),
                      ),
                    ),
                  ),
                ),
                DesignSwitchListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Unified-Delay + TCP 并发 + GeoData 自动更新'),
                  subtitle: const Text('自动拉取 MetaCubeX GeoIP / GeoSite / MMDB 并消除 RTT 抖动'),
                  value: cfg.advanced.unifiedDelay && cfg.advanced.tcpConcurrent,
                  onChanged: (v) => unawaited(
                    _svc.updateConfig(
                      (c) => c.copyWith(
                        advanced: c.advanced.copyWith(
                          unifiedDelay: v,
                          tcpConcurrent: v,
                          geoDataMode: v,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),

          // 6. 实时连接监控、Fake-IP 缓存刷新与内核日志
          _buildCard(
            context,
            key: _secLive,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '实时连接 (${conns.length}) 与内核运行日志',
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    if (running) ...[
                      TextButton.icon(
                        onPressed: _refreshingLive
                            ? null
                            : () async {
                                setState(() => _refreshingLive = true);
                                try {
                                  await _svc.fetchControllerOverview();
                                } finally {
                                  if (mounted) {
                                    setState(() => _refreshingLive = false);
                                  }
                                }
                              },
                        icon: const DesignThemeIcon(
                          role: AppIconRole.refresh,
                          size: 16,
                        ),
                        label: const Text('刷新连接'),
                      ),
                      TextButton.icon(
                        onPressed: () async {
                          final ok = await _svc.flushFakeIpCache();
                          SmartDialog.showToast(
                            ok ? 'Fake-IP 缓存已刷新' : '当前内核不支持或未开启 Fake-IP API',
                          );
                        },
                        icon: const DesignThemeIcon(
                          role: AppIconRole.clean,
                          size: 16,
                        ),
                        label: const Text('清 DNS 缓存'),
                      ),
                      if (conns.isNotEmpty)
                        TextButton(
                          onPressed: () =>
                              unawaited(_svc.closeAllControllerConnections()),
                          child: const Text('全部断开'),
                        ),
                    ],
                  ],
                ),
                if (conns.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  for (final conn in conns.take(12))
                    ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        conn.host,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      subtitle: Text(
                        '${conn.network.toUpperCase()} · ${conn.rule} -> ${conn.chains.reversed.join(" -> ")}',
                      ),
                      trailing: IconButton(
                        tooltip: '断开连接',
                        onPressed: () =>
                            unawaited(_svc.closeControllerConnection(conn.id)),
                        icon: const DesignThemeIcon(
                          role: AppIconRole.close,
                          size: 16,
                        ),
                      ),
                    ),
                ],
                const SizedBox(height: 8),
                Container(
                  height: 180,
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: const Color(0xFF101318),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: cs.outlineVariant.withValues(alpha: 0.3),
                    ),
                  ),
                  child: logs.isEmpty
                      ? const Center(
                          child: Text(
                            '尚无内核运行日志 · 启动内置代理后实时显示',
                            style: TextStyle(
                              color: Color(0xFF9AA4B2),
                              fontSize: 12,
                            ),
                          ),
                        )
                      : ListView.builder(
                          itemCount: logs.length,
                          itemBuilder: (_, i) => Text(
                            logs[i],
                            style: const TextStyle(
                              fontFamily: 'monospace',
                              fontSize: 11.5,
                              color: Color(0xFFE5E7EB),
                            ),
                          ),
                        ),
                ),
              ],
            ),
          ),
        ],
      );
    });
  }
}
