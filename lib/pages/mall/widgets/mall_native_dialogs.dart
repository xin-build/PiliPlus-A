import 'dart:math' as math;

import 'package:PiliPlus/common/widgets/image/network_img_layer.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/http/mall.dart';
import 'package:PiliPlus/models/common/image_type.dart';
import 'package:PiliPlus/models_new/mall/mall_models.dart';
import 'package:PiliPlus/utils/app_theme_icons.dart';
import 'package:PiliPlus/utils/design_style.dart';
import 'package:PiliPlus/utils/utils.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

/// 会员购原生收货地址簿管理与选择弹窗（对齐 `/api/ticket/addrinfo/*` + `/api/ticket/district/dl`）
Future<MallAddressItem?> showMallAddressManagerDialog(
  BuildContext context, {
  bool selectMode = false,
}) {
  return showDesignDialog<MallAddressItem?>(
    context: context,
    builder: (ctx) => _MallAddressManagerDialog(selectMode: selectMode),
  );
}

class _MallAddressManagerDialog extends StatefulWidget {
  const _MallAddressManagerDialog({required this.selectMode});

  final bool selectMode;

  @override
  State<_MallAddressManagerDialog> createState() =>
      _MallAddressManagerDialogState();
}

class _MallAddressManagerDialogState extends State<_MallAddressManagerDialog> {
  LoadingState<List<MallAddressItem>> _state = LoadingState.loading();
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _state = LoadingState.loading());
    final res = await MallHttp.addressList();
    if (!mounted) return;
    setState(() => _state = res);
  }

  Future<void> _openEditor([MallAddressItem? existing]) async {
    final saved = await showDesignDialog<bool>(
      context: context,
      builder: (ctx) => _MallAddressEditDialog(existing: existing),
    );
    if (saved == true && mounted) {
      await _load();
    }
  }

  Future<void> _delete(MallAddressItem item) async {
    setState(() => _busy = true);
    final res = await MallHttp.deleteAddress(item.id);
    if (!mounted) return;
    setState(() => _busy = false);
    if (res.isSuccess) {
      SmartDialog.showToast('已删除收货地址');
      await _load();
    } else {
      res.toast();
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return DesignAlertDialog(
      maxWidth: 520,
      title: Row(
        children: [
          DesignThemeIcon.adapt(
            Icon(Icons.location_on_outlined, color: cs.primary),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              widget.selectMode ? '选择收货地址' : '收货地址管理',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const SizedBox(width: 8),
          FilledButton.tonalIcon(
            onPressed: _busy ? null : () => _openEditor(),
            style: FilledButton.styleFrom(
              visualDensity: VisualDensity.compact,
              padding: const EdgeInsets.symmetric(horizontal: 10),
            ),
            icon: const DesignThemeIcon(role: AppIconRole.add, size: 17),
            label: const Text('新增地址'),
          ),
        ],
      ),
      content: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: math.min(520.0, MediaQuery.sizeOf(context).width - 48),
          maxHeight: math.min(400.0, MediaQuery.sizeOf(context).height * 0.62),
        ),
        child: switch (_state) {
          Loading() => const Center(
              heightFactor: 1.0,
              child: Padding(
                padding: EdgeInsets.symmetric(vertical: 20),
                child: CircularProgressIndicator(),
              ),
            ),
          Error(:final errMsg) => Center(
              heightFactor: 1.0,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(errMsg ?? '加载收货地址失败'),
                    const SizedBox(height: 8),
                    FilledButton.tonal(
                      onPressed: _load,
                      child: const Text('重试'),
                    ),
                  ],
                ),
              ),
            ),
          Success(:final response) => response.isEmpty
              ? Center(
                  heightFactor: 1.0,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Text('暂无收货地址，请点击右上角新增'),
                        const SizedBox(height: 10),
                        FilledButton.icon(
                          onPressed: () => _openEditor(),
                          icon: const DesignThemeIcon(role: AppIconRole.add),
                          label: const Text('添加第一个收货地址'),
                        ),
                      ],
                    ),
                  ),
                )
              : ListView.separated(
                  shrinkWrap: true,
                  itemCount: response.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (_, idx) {
                    final addr = response[idx];
                    return DesignSurfaceCard(
                      padding: EdgeInsets.zero,
                      child: ListTile(
                        onTap: widget.selectMode
                            ? () => Navigator.of(context).pop(addr)
                            : () => _openEditor(addr),
                        title: Row(
                          children: [
                            Text(
                              '${addr.name}  ${addr.phone}',
                              style: const TextStyle(fontWeight: FontWeight.w600),
                            ),
                            if (addr.isDefault) ...[
                              const SizedBox(width: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 1,
                                ),
                                decoration: BoxDecoration(
                                  color: cs.primaryContainer,
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: Text(
                                  '默认',
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    color: cs.onPrimaryContainer,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                        subtitle: Text(addr.fullAddress),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              tooltip: '编辑',
                              onPressed: _busy ? null : () => _openEditor(addr),
                              icon: const DesignThemeIcon(
                                role: AppIconRole.edit,
                                size: 18,
                              ),
                            ),
                            IconButton(
                              tooltip: '删除',
                              onPressed: _busy ? null : () => _delete(addr),
                              icon: DesignThemeIcon(
                                role: AppIconRole.delete,
                                size: 18,
                                color: cs.error,
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
        },
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('关闭'),
        ),
      ],
    );
  }
}

class _MallAddressEditDialog extends StatefulWidget {
  const _MallAddressEditDialog({this.existing});

  final MallAddressItem? existing;

  @override
  State<_MallAddressEditDialog> createState() => _MallAddressEditDialogState();
}

class _MallAddressEditDialogState extends State<_MallAddressEditDialog> {
  late final TextEditingController _nameCtr;
  late final TextEditingController _phoneCtr;
  late final TextEditingController _addrCtr;
  bool _isDefault = false;
  bool _saving = false;

  List<MallDistrictNode> _provinces = const [];
  MallDistrictNode? _prov;
  MallDistrictNode? _city;
  MallDistrictNode? _area;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _nameCtr = TextEditingController(text: e?.name ?? '');
    _phoneCtr = TextEditingController(text: e?.phone ?? '');
    _addrCtr = TextEditingController(text: e?.addr ?? '');
    _isDefault = e?.isDefault ?? false;
    _loadDistricts();
  }

  Future<void> _loadDistricts() async {
    final res = await MallHttp.districtList();
    if (!mounted) return;
    if (res case Success(:final response) when response.isNotEmpty) {
      final e = widget.existing;
      MallDistrictNode? prov;
      MallDistrictNode? city;
      MallDistrictNode? area;
      if (e != null && e.provId > 0) {
        prov = response.where((p) => p.id == e.provId).firstOrNull;
      }
      prov ??= response.first;
      if (prov.children.isNotEmpty) {
        city = e != null && e.cityId > 0
            ? prov.children.where((c) => c.id == e.cityId).firstOrNull
            : null;
        city ??= prov.children.first;
        if (city.children.isNotEmpty) {
          area = e != null && e.areaId > 0
              ? city.children.where((a) => a.id == e.areaId).firstOrNull
              : null;
          area ??= city.children.first;
        }
      }
      setState(() {
        _provinces = response;
        _prov = prov;
        _city = city;
        _area = area;
      });
    }
  }

  @override
  void dispose() {
    _nameCtr.dispose();
    _phoneCtr.dispose();
    _addrCtr.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final name = _nameCtr.text.trim();
    final phone = _phoneCtr.text.trim();
    final detail = _addrCtr.text.trim();
    if (name.isEmpty || phone.isEmpty || detail.isEmpty) {
      SmartDialog.showToast('请完整填写收货人、手机号和详细地址');
      return;
    }
    setState(() => _saving = true);
    final res = await MallHttp.saveAddress(
      id: widget.existing?.id,
      name: name,
      phone: phone,
      provId: _prov?.id ?? widget.existing?.provId ?? 0,
      cityId: _city?.id ?? widget.existing?.cityId ?? 0,
      areaId: _area?.id ?? widget.existing?.areaId ?? 0,
      addr: detail,
      isDefault: _isDefault,
    );
    if (!mounted) return;
    setState(() => _saving = false);
    if (res.isSuccess) {
      SmartDialog.showToast('收货地址已保存');
      Navigator.of(context).pop(true);
    } else {
      res.toast();
    }
  }

  @override
  Widget build(BuildContext context) {
    final cities = _prov?.children ?? const <MallDistrictNode>[];
    final areas = _city?.children ?? const <MallDistrictNode>[];
    return DesignAlertDialog(
      titleIconRole: AppIconRole.location,
      title: Text(widget.existing == null ? '新增收货地址' : '编辑收货地址'),
      content: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: math.min(440.0, MediaQuery.sizeOf(context).width - 48),
          maxHeight: MediaQuery.sizeOf(context).height * 0.72,
        ),
        child: SizedBox(
          width: double.maxFinite,
          child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: _nameCtr,
                decoration: const InputDecoration(
                  labelText: '收货人姓名',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _phoneCtr,
                keyboardType: TextInputType.phone,
                decoration: const InputDecoration(
                  labelText: '联系电话',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              if (_provinces.isNotEmpty) ...[
                const SizedBox(height: 10),
                LayoutBuilder(
                  builder: (context, constraints) {
                    final provField = DropdownButtonFormField<MallDistrictNode>(
                      initialValue: _prov,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: '省',
                        isDense: true,
                        border: OutlineInputBorder(),
                      ),
                      items: [
                        for (final p in _provinces)
                          DropdownMenuItem(value: p, child: Text(p.name)),
                      ],
                      onChanged: (v) {
                        if (v == null) return;
                        final c = v.children.isNotEmpty
                            ? v.children.first
                            : null;
                        final a = (c != null && c.children.isNotEmpty)
                            ? c.children.first
                            : null;
                        setState(() {
                          _prov = v;
                          _city = c;
                          _area = a;
                        });
                      },
                    );
                    final cityField = cities.isNotEmpty
                        ? DropdownButtonFormField<MallDistrictNode>(
                            initialValue: _city,
                            isExpanded: true,
                            decoration: const InputDecoration(
                              labelText: '市',
                              isDense: true,
                              border: OutlineInputBorder(),
                            ),
                            items: [
                              for (final c in cities)
                                DropdownMenuItem(value: c, child: Text(c.name)),
                            ],
                            onChanged: (v) {
                              if (v == null) return;
                              final a = v.children.isNotEmpty
                                  ? v.children.first
                                  : null;
                              setState(() {
                                _city = v;
                                _area = a;
                              });
                            },
                          )
                        : null;
                    final areaField = areas.isNotEmpty
                        ? DropdownButtonFormField<MallDistrictNode>(
                            initialValue: _area,
                            isExpanded: true,
                            decoration: const InputDecoration(
                              labelText: '区/县',
                              isDense: true,
                              border: OutlineInputBorder(),
                            ),
                            items: [
                              for (final a in areas)
                                DropdownMenuItem(value: a, child: Text(a.name)),
                            ],
                            onChanged: (v) => setState(() => _area = v),
                          )
                        : null;
                    if (constraints.maxWidth < 340) {
                      return Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          provField,
                          if (cityField != null) ...[
                            const SizedBox(height: 8),
                            cityField,
                          ],
                          if (areaField != null) ...[
                            const SizedBox(height: 8),
                            areaField,
                          ],
                        ],
                      );
                    }
                    return Row(
                      children: [
                        Expanded(child: provField),
                        if (cityField != null) ...[
                          const SizedBox(width: 6),
                          Expanded(child: cityField),
                        ],
                        if (areaField != null) ...[
                          const SizedBox(width: 6),
                          Expanded(child: areaField),
                        ],
                      ],
                    );
                  },
                ),
              ],
              const SizedBox(height: 10),
              TextField(
                controller: _addrCtr,
                minLines: 2,
                maxLines: 3,
                decoration: const InputDecoration(
                  labelText: '详细地址（街道/小区/门牌号）',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 6),
              DesignSwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('设为默认收货地址'),
                value: _isDefault,
                onChanged: (v) => setState(() => _isDefault = v),
              ),
            ],
          ),
        ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.of(context).pop(false),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: _saving ? null : _submit,
          child: Text(_saving ? '保存中...' : '保存'),
        ),
      ],
    );
  }
}

/// 会员购购买人/实名证件信息管理与选择弹窗（对齐 `/api/ticket/buyerinfo/*`）
Future<MallBuyerItem?> showMallBuyerManagerDialog(
  BuildContext context, {
  bool selectMode = false,
}) {
  return showDesignDialog<MallBuyerItem?>(
    context: context,
    builder: (ctx) => _MallBuyerManagerDialog(selectMode: selectMode),
  );
}

class _MallBuyerManagerDialog extends StatefulWidget {
  const _MallBuyerManagerDialog({required this.selectMode});

  final bool selectMode;

  @override
  State<_MallBuyerManagerDialog> createState() =>
      _MallBuyerManagerDialogState();
}

class _MallBuyerManagerDialogState extends State<_MallBuyerManagerDialog> {
  LoadingState<List<MallBuyerItem>> _state = LoadingState.loading();
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _state = LoadingState.loading());
    final res = await MallHttp.buyerList();
    if (!mounted) return;
    setState(() => _state = res);
  }

  Future<void> _addBuyer() async {
    final nameCtr = TextEditingController();
    final idCardCtr = TextEditingController();
    final telCtr = TextEditingController();
    int idType = 0;
    final saved = await showDesignDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => DesignAlertDialog(
          title: const Text('添加实名购买人'),
          content: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: math.min(380.0, MediaQuery.sizeOf(ctx).width - 48),
              maxHeight: MediaQuery.sizeOf(ctx).height * 0.68,
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: nameCtr,
                    decoration: const InputDecoration(
                      labelText: '真实姓名',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<int>(
                    initialValue: idType,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: '证件类型',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                    items: const [
                      DropdownMenuItem(value: 0, child: Text('身份证')),
                      DropdownMenuItem(value: 1, child: Text('护照')),
                      DropdownMenuItem(value: 2, child: Text('港澳通行证')),
                      DropdownMenuItem(value: 3, child: Text('台胞证')),
                    ],
                    onChanged: (v) => setD(() => idType = v ?? 0),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: idCardCtr,
                    decoration: const InputDecoration(
                      labelText: '证件号码',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: telCtr,
                    keyboardType: TextInputType.phone,
                    decoration: const InputDecoration(
                      labelText: '手机号',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () async {
                final res = await MallHttp.saveBuyer(
                  name: nameCtr.text,
                  idType: idType,
                  idCard: idCardCtr.text,
                  tel: telCtr.text,
                );
                if (!ctx.mounted) return;
                if (res.isSuccess) {
                  Navigator.of(ctx).pop(true);
                } else {
                  res.toast();
                }
              },
              child: const Text('保存'),
            ),
          ],
        ),
      ),
    );
    nameCtr.dispose();
    idCardCtr.dispose();
    telCtr.dispose();
    if (saved == true && mounted) {
      await _load();
    }
  }

  Future<void> _deleteBuyer(MallBuyerItem b) async {
    setState(() => _busy = true);
    final res = await MallHttp.deleteBuyer(b.id);
    if (!mounted) return;
    setState(() => _busy = false);
    if (res.isSuccess) {
      SmartDialog.showToast('已删除购买人');
      await _load();
    } else {
      res.toast();
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return DesignAlertDialog(
      maxWidth: 520,
      title: Row(
        children: [
          DesignThemeIcon.adapt(
            Icon(Icons.badge_outlined, color: cs.primary),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              widget.selectMode ? '选择实名购买人' : '常用购买人信息',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const SizedBox(width: 8),
          FilledButton.tonalIcon(
            onPressed: _busy ? null : _addBuyer,
            style: FilledButton.styleFrom(
              visualDensity: VisualDensity.compact,
              padding: const EdgeInsets.symmetric(horizontal: 10),
            ),
            icon: DesignThemeIcon.adapt(
              const Icon(Icons.person_add_outlined, size: 17),
            ),
            label: const Text('新增购买人'),
          ),
        ],
      ),
      content: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: math.min(480.0, MediaQuery.sizeOf(context).width - 48),
          maxHeight: math.min(360.0, MediaQuery.sizeOf(context).height * 0.6),
        ),
        child: switch (_state) {
          Loading() => const Center(
              heightFactor: 1.0,
              child: Padding(
                padding: EdgeInsets.symmetric(vertical: 20),
                child: CircularProgressIndicator(),
              ),
            ),
          Error(:final errMsg) => Center(
              heightFactor: 1.0,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(errMsg ?? '加载购买人失败'),
                    const SizedBox(height: 8),
                    FilledButton.tonal(
                      onPressed: _load,
                      child: const Text('重试'),
                    ),
                  ],
                ),
              ),
            ),
          Success(:final response) => response.isEmpty
              ? Center(
                  heightFactor: 1.0,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Text('暂无实名购买人记录'),
                        const SizedBox(height: 8),
                        FilledButton.icon(
                          onPressed: _addBuyer,
                          icon: const DesignThemeIcon(role: AppIconRole.add),
                          label: const Text('添加购买人'),
                        ),
                      ],
                    ),
                  ),
                )
              : ListView.separated(
                  shrinkWrap: true,
                  itemCount: response.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (_, idx) {
                    final b = response[idx];
                    return DesignSurfaceCard(
                      padding: EdgeInsets.zero,
                      child: ListTile(
                        onTap: widget.selectMode
                            ? () => Navigator.of(context).pop(b)
                            : null,
                        title: Text(
                          '${b.name}  (${b.idName})',
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        subtitle: Text('${b.idCard}  ·  ${b.tel}'),
                        trailing: IconButton(
                          tooltip: '删除',
                          onPressed: _busy ? null : () => _deleteBuyer(b),
                          icon: DesignThemeIcon(
                            role: AppIconRole.delete,
                            size: 18,
                            color: cs.error,
                          ),
                        ),
                      ),
                    );
                  },
                ),
        },
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('关闭'),
        ),
      ],
    );
  }
}

/// 订单物流实时轨迹查看弹窗
Future<void> showMallExpressDialog(BuildContext context, int orderId) {
  return showDesignDialog<void>(
    context: context,
    builder: (ctx) => _MallExpressDialog(orderId: orderId),
  );
}

class _MallExpressDialog extends StatefulWidget {
  const _MallExpressDialog({required this.orderId});

  final int orderId;

  @override
  State<_MallExpressDialog> createState() => _MallExpressDialogState();
}

class _MallExpressDialogState extends State<_MallExpressDialog> {
  LoadingState<List<MallExpressInfo>> _state = LoadingState.loading();

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _state = LoadingState.loading());
    final res = await MallHttp.getOrderExpress(widget.orderId);
    if (!mounted) return;
    setState(() => _state = res);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return DesignAlertDialog(
      titleIconRole: AppIconRole.about,
      title: Text('订单 #${widget.orderId} 物流详情'),
      content: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: math.min(480.0, MediaQuery.sizeOf(context).width - 48),
          maxHeight: math.min(360.0, MediaQuery.sizeOf(context).height * 0.6),
        ),
        child: switch (_state) {
          Loading() => const Center(
              heightFactor: 1.0,
              child: Padding(
                padding: EdgeInsets.symmetric(vertical: 20),
                child: CircularProgressIndicator(),
              ),
            ),
          Error(:final errMsg) => Center(
              heightFactor: 1.0,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(errMsg ?? '暂无物流信息'),
                    const SizedBox(height: 8),
                    FilledButton.tonal(
                      onPressed: _load,
                      child: const Text('重试'),
                    ),
                  ],
                ),
              ),
            ),
          Success(:final response) => response.isEmpty
              ? const Center(
                  heightFactor: 1.0,
                  child: Padding(
                    padding: EdgeInsets.symmetric(vertical: 16),
                    child: Text('商家暂未录入物流单号，请留意发货通知'),
                  ),
                )
              : ListView(
                  shrinkWrap: true,
                  children: [
                    for (final info in response) ...[
                      DesignSurfaceCard(
                        padding: EdgeInsets.zero,
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  DesignThemeIcon.adapt(
                                    Icon(
                                      Icons.local_shipping_outlined,
                                      size: 18,
                                      color: cs.primary,
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  Expanded(
                                    child: Text(
                                      '${info.company} · ${info.stateDesc}',
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              if (info.trackingNo.isNotEmpty)
                                Align(
                                  alignment: Alignment.centerLeft,
                                  child: TextButton.icon(
                                    onPressed: () =>
                                        Utils.copyText(info.trackingNo),
                                    style: TextButton.styleFrom(
                                      visualDensity: VisualDensity.compact,
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 4,
                                      ),
                                    ),
                                    icon: const DesignThemeIcon(
                                      role: AppIconRole.copy,
                                      size: 14,
                                    ),
                                    label: Text(
                                      info.trackingNo,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                ),
                              if (info.latestContext.isNotEmpty)
                                Padding(
                                  padding: const EdgeInsets.only(top: 4),
                                  child: Text(
                                    '${info.latestTime} ${info.latestContext}',
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      color: cs.primary,
                                    ),
                                  ),
                                ),
                              const Divider(height: 16),
                              if (info.traces.isEmpty)
                                const Text('暂无更详细节点追踪')
                              else
                                for (final t in info.traces)
                                  Padding(
                                    padding: const EdgeInsets.only(bottom: 10),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          t.time,
                                          style: TextStyle(
                                            fontSize: 11,
                                            color: cs.outline,
                                          ),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          t.context,
                                          style: const TextStyle(fontSize: 12.5),
                                        ),
                                      ],
                                    ),
                                  ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                    ],
                  ],
                ),
        },
      ),
      actions: [
        FilledButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('关闭'),
        ),
      ],
    );
  }
}

/// 购物车多选合并结算与原生提交订单确认弹窗
Future<void> showNativeCartCheckoutDialog(
  BuildContext context, {
  required List<MallCartLineItem> items,
  VoidCallback? onCompleted,
}) {
  return showDesignDialog<void>(
    context: context,
    builder: (ctx) => _NativeCartCheckoutDialog(
      items: items,
      onCompleted: onCompleted,
    ),
  );
}

class _NativeCartCheckoutDialog extends StatefulWidget {
  const _NativeCartCheckoutDialog({
    required this.items,
    this.onCompleted,
  });

  final List<MallCartLineItem> items;
  final VoidCallback? onCompleted;

  @override
  State<_NativeCartCheckoutDialog> createState() =>
      _NativeCartCheckoutDialogState();
}

class _NativeCartCheckoutDialogState extends State<_NativeCartCheckoutDialog> {
  bool _loading = true;
  bool _submitting = false;
  String? _error;
  Map<String, dynamic>? _previewData;
  MallAddressItem? _selectedAddr;
  MallBuyerItem? _selectedBuyer;
  int _selectedCouponId = 0;
  final TextEditingController _remarkCtr = TextEditingController();

  @override
  void initState() {
    super.initState();
    _initCheckout();
  }

  @override
  void dispose() {
    _remarkCtr.dispose();
    super.dispose();
  }

  List<({int id, String title})> _extractCoupons(
    Map<String, dynamic> preview,
    Map<String, dynamic> presale,
  ) {
    final out = <({int id, String title})>[];
    final seen = <int>{};
    void addMap(dynamic raw) {
      if (raw is! Map) return;
      final id = MallGoodsItem.parseInt(
        raw['couponId'] ?? raw['couponUserId'] ?? raw['id'],
      );
      if (id <= 0 || !seen.add(id)) return;
      final name = (raw['couponName'] ?? raw['title'] ?? raw['name'] ?? '可用优惠券')
          .toString()
          .trim();
      final discountCent = MallGoodsItem.parseInt(
        raw['discountAmount'] ?? raw['discount'] ?? raw['couponMoney'],
      );
      final desc = discountCent > 0
          ? '$name (减¥${(discountCent / 100.0).toStringAsFixed(2)})'
          : name;
      out.add((id: id, title: desc));
    }

    for (final listObj in [
      presale['couponList'],
      presale['couponVOList'],
      presale['availableCoupons'],
      preview['couponList'],
      preview['couponVOList'],
    ]) {
      if (listObj is List) {
        for (final e in listObj) {
          addMap(e);
        }
      }
    }
    addMap(presale['couponInfo']);
    addMap(preview['couponInfo']);
    return out;
  }

  Future<void> _initCheckout() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    final hasPresale = widget.items.any((e) => e.isPresale);
    final checkRes = await MallHttp.cartCheck(widget.items);
    if (checkRes case Error(:final errMsg)) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = errMsg;
      });
      return;
    }

    final addrFuture = MallHttp.addressList();
    final buyerFuture = MallHttp.buyerList();
    final previewFuture = MallHttp.getMultiOrderPreview(
      items: widget.items,
      addressId: _selectedAddr?.id ?? 0,
      buyerId: _selectedBuyer?.id ?? 0,
      couponId: _selectedCouponId,
      remark: _remarkCtr.text,
      isPresale: hasPresale,
    );

    final addrRes = await addrFuture;
    final buyerRes = await buyerFuture;
    final previewRes = await previewFuture;
    if (!mounted) return;

    MallAddressItem? addr = _selectedAddr;
    if (addr == null && addrRes is Success<List<MallAddressItem>>) {
      addr =
          addrRes.response.where((a) => a.isDefault).firstOrNull ??
          addrRes.response.firstOrNull;
    }
    MallBuyerItem? buyer = _selectedBuyer;
    if (buyer == null && buyerRes is Success<List<MallBuyerItem>>) {
      buyer =
          buyerRes.response.where((b) => b.isDefault).firstOrNull ??
          buyerRes.response.firstOrNull;
    }

    if (previewRes case Success(:final response)) {
      setState(() {
        _selectedAddr = addr;
        _selectedBuyer = buyer;
        _previewData = response;
        _loading = false;
      });
    } else if (previewRes case Error(:final errMsg)) {
      setState(() {
        _selectedAddr = addr;
        _selectedBuyer = buyer;
        _error = errMsg ?? '拉取合并结算预览失败';
        _loading = false;
      });
    }
  }

  Future<void> _submitOrder() async {
    if (_selectedAddr == null || _selectedAddr!.id <= 0) {
      SmartDialog.showToast('请先添加或选择收货地址');
      return;
    }
    final preview = _previewData ?? const {};
    final presaleInfo = preview['presaleInfo'] is Map
        ? (preview['presaleInfo'] as Map).cast<String, dynamic>()
        : preview;
    final buyerRequired =
        presaleInfo['needBuyer'] == true ||
        presaleInfo['buyerRequired'] == true;
    if (buyerRequired && (_selectedBuyer == null || _selectedBuyer!.id <= 0)) {
      SmartDialog.showToast('所选商品需要实名购买人信息，请先选择或添加');
      return;
    }
    final seed = presaleInfo['orderCreateRequest'] is Map
        ? Map<String, dynamic>.from(
            (presaleInfo['orderCreateRequest'] as Map).cast<String, dynamic>(),
          )
        : <String, dynamic>{};
    final payMoneyCent = presaleInfo['payMoney'];
    final vtoken = seed['vtoken'] ?? presaleInfo['vtoken'] ?? preview['vtoken'];
    final trimmedRemark = _remarkCtr.text.trim();
    setState(() => _submitting = true);
    final res = await MallHttp.createOrder(
      isPresale: widget.items.any((e) => e.isPresale),
      payload: {
        ...seed,
        'from': 'cart',
        'source': 'cart',
        'msource': 'mall',
        'sourceType': seed['sourceType'] ?? 2,
        'shopId': seed['shopId'] ?? widget.items.first.shopId,
        if (vtoken != null && vtoken.toString().isNotEmpty) 'vtoken': vtoken,
        'addressId': _selectedAddr!.id,
        'distId': _selectedAddr!.id,
        if (_selectedBuyer != null && _selectedBuyer!.id > 0)
          'buyerId': _selectedBuyer!.id,
        if (_selectedCouponId > 0) ...{
          'couponId': _selectedCouponId,
          'couponUserId': _selectedCouponId,
        },
        if (trimmedRemark.isNotEmpty) ...{
          'remark': trimmedRemark,
          'userRemark': trimmedRemark,
        },
        if (payMoneyCent != null) 'payMoney': payMoneyCent,
        'items': seed['items'] ??
            [
              for (final it in widget.items)
                {
                  'itemsId': it.itemsId,
                  'skuId': it.skuId,
                  'skuNum': it.count,
                  'itemNum': it.count,
                  'shopId': it.shopId,
                  'cartId': it.cartId,
                },
            ],
      },
    );
    if (!mounted) return;
    setState(() => _submitting = false);
    if (res case Success(:final response)) {
      if (response.orderId > 0) {
        await MallHttp.pollOrderResultUntilReady(response.orderId);
      }
      widget.onCompleted?.call();
      if (!mounted) return;
      Navigator.of(context).pop();
      SmartDialog.showToast(
        response.orderId > 0
            ? '订单已创建 (#${response.orderId})'
            : '下单成功，正在前往收银台',
      );
      if (response.payUrl.isNotEmpty) {
        await Get.toNamed(
          '/webview',
          parameters: {'url': response.payUrl, 'uaType': 'biliApp'},
        );
        widget.onCompleted?.call();
      }
    } else if (res case Error(:final errMsg)) {
      SmartDialog.showToast(errMsg ?? '提交订单失败');
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final preview = _previewData;
    final presaleInfo = preview != null && preview['presaleInfo'] is Map
        ? (preview['presaleInfo'] as Map).cast<String, dynamic>()
        : (preview ?? const <String, dynamic>{});
    final payCent = presaleInfo['payMoney'];
    final fallbackSum = widget.items.fold<double>(
      0,
      (sum, it) => sum + it.priceYuan * it.count,
    );
    final totalYuan = (payCent is num && payCent > 0)
        ? (payCent / 100.0).toStringAsFixed(2)
        : fallbackSum.toStringAsFixed(2);
    final coupons = _extractCoupons(
      preview ?? const <String, dynamic>{},
      presaleInfo,
    );
    final buyerRequired =
        presaleInfo['needBuyer'] == true ||
        presaleInfo['buyerRequired'] == true;

    return DesignAlertDialog(
      maxWidth: 520,
      title: Text('确认购物车合并结算 (${widget.items.length} 款)'),
      content: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: math.min(500.0, MediaQuery.sizeOf(context).width - 48),
          maxHeight: MediaQuery.sizeOf(context).height * 0.72,
        ),
        child: SizedBox(
          width: double.maxFinite,
          child: _loading
            ? const SizedBox(
                height: 180,
                child: Center(child: CircularProgressIndicator()),
              )
            : _error != null
            ? Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(_error!, style: TextStyle(color: cs.error)),
                  const SizedBox(height: 10),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      FilledButton.tonal(
                        onPressed: _initCheckout,
                        child: const Text('重试'),
                      ),
                    ],
                  ),
                ],
              )
            : SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    DesignSurfaceCard(
                      padding: EdgeInsets.zero,
                      child: ListTile(
                        dense: true,
                        leading: DesignThemeIcon.adapt(
                          Icon(
                            Icons.location_on_outlined,
                            color: cs.primary,
                          ),
                        ),
                        title: Text(
                          _selectedAddr != null
                              ? '${_selectedAddr!.name}  ${_selectedAddr!.phone}'
                              : '选择或添加收货地址',
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        subtitle: Text(
                          _selectedAddr?.fullAddress ?? '点击设置收货地址',
                        ),
                        trailing: const Text('切换 ›'),
                        onTap: () async {
                          final picked = await showMallAddressManagerDialog(
                            context,
                            selectMode: true,
                          );
                          if (picked != null && mounted) {
                            setState(() => _selectedAddr = picked);
                            await _initCheckout();
                          }
                        },
                      ),
                    ),
                    const SizedBox(height: 8),
                    DesignSurfaceCard(
                      padding: EdgeInsets.zero,
                      child: ListTile(
                        dense: true,
                        leading: DesignThemeIcon.adapt(
                          Icon(Icons.badge_outlined, color: cs.primary),
                        ),
                        title: Text(
                          _selectedBuyer != null
                              ? '购买人: ${_selectedBuyer!.name}'
                              : '实名购买人（如需预售/演出实名可选填）',
                        ),
                        subtitle: _selectedBuyer != null
                            ? Text(_selectedBuyer!.idCard)
                            : null,
                        trailing: const Text('选择 ›'),
                        onTap: () async {
                          final picked = await showMallBuyerManagerDialog(
                            context,
                            selectMode: true,
                          );
                          if (picked != null && mounted) {
                            setState(() => _selectedBuyer = picked);
                            await _initCheckout();
                          }
                        },
                      ),
                    ),
                    const Divider(height: 18),
                    for (final item in widget.items)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Row(
                          children: [
                            ClipRRect(
                              borderRadius: BorderRadius.circular(6),
                              child: NetworkImgLayer(
                                src: item.coverUrl,
                                width: 44,
                                height: 44,
                                type: ImageType.emote,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    item.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  Text(
                                    '${item.skuSpec} × ${item.count}',
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: cs.outline,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Text(
                              '¥${(item.priceYuan * item.count).toStringAsFixed(2)}',
                              style: TextStyle(
                                color: cs.primary,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),
                    const Divider(height: 16),
                    if (coupons.isNotEmpty) ...[
                      DropdownButtonFormField<int>(
                        initialValue: coupons.any((c) => c.id == _selectedCouponId)
                            ? _selectedCouponId
                            : 0,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: '优惠券抵扣',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                        items: [
                          const DropdownMenuItem(value: 0, child: Text('不使用优惠券')),
                          for (final c in coupons)
                            DropdownMenuItem(value: c.id, child: Text(c.title)),
                        ],
                        onChanged: _submitting
                            ? null
                            : (v) {
                                setState(() => _selectedCouponId = v ?? 0);
                                _initCheckout();
                              },
                      ),
                      const SizedBox(height: 10),
                    ],
                    TextField(
                      controller: _remarkCtr,
                      enabled: !_submitting,
                      maxLength: 100,
                      decoration: const InputDecoration(
                        labelText: '订单留言（选填）',
                        hintText: '如有特殊配送需求可填于此',
                        border: OutlineInputBorder(),
                        isDense: true,
                        counterText: '',
                      ),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            buyerRequired
                                ? '预计合计应付（需实名购买人）'
                                : '预计合计应付',
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                        ),
                        Text(
                          '¥$totalYuan',
                          style: TextStyle(
                            fontSize: 18,
                            color: Theme.of(context).colorScheme.primary,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _submitting ? null : () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: (_loading || _error != null || _submitting)
              ? null
              : _submitOrder,
          child: Text(_submitting ? '提交中...' : '确认提交订单'),
        ),
      ],
    );
  }
}
