import 'dart:math' as math;

import 'package:PiliPlus/common/widgets/image/network_img_layer.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/http/mall.dart';
import 'package:PiliPlus/models/common/image_type.dart';
import 'package:PiliPlus/models_new/mall/mall_models.dart';
import 'package:PiliPlus/pages/mall/widgets/mall_native_dialogs.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/app_theme_icons.dart';
import 'package:PiliPlus/utils/design_style.dart';
import 'package:PiliPlus/utils/utils.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

/// 会员购 · 商家小店商品原生详情、规格/SKU 选择、应用内加购/下单结算与附件下载面板（自适应 PC 分栏 & 移动端）
class MallItemDetailPanel extends StatefulWidget {
  const MallItemDetailPanel({
    super.key,
    required this.previewItem,
    this.onOpenShop,
    this.onShare,
    this.onCartChanged,
    this.isEmbeddedPane = false,
    this.onClosePane,
  });

  final MallGoodsItem previewItem;
  final void Function(int shopId, String shopName)? onOpenShop;
  final void Function(MallGoodsItem item)? onShare;
  final VoidCallback? onCartChanged;
  final bool isEmbeddedPane;
  final VoidCallback? onClosePane;

  static Future<void> showSheet(
    BuildContext context, {
    required MallGoodsItem item,
    void Function(int shopId, String shopName)? onOpenShop,
    void Function(MallGoodsItem item)? onShare,
    VoidCallback? onCartChanged,
  }) {
    final size = MediaQuery.sizeOf(context);
    final isDesktop = size.width >= 900;
    if (isDesktop) {
      return showDesignDialog<void>(
        context: context,
        builder: (ctx) {
          final tokens = AppDesign.of(ctx);
          return Dialog(
            backgroundColor: tokens.isMaterial ? null : tokens.cardColor,
            surfaceTintColor: Colors.transparent,
            shape: tokens.cardShape(
              radius: tokens.isMaterial ? 24.0 : tokens.cardRadius,
            ),
            clipBehavior: Clip.antiAlias,
            insetPadding: const EdgeInsets.symmetric(horizontal: 40, vertical: 28),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 960, maxHeight: 740),
              child: MallItemDetailPanel(
                previewItem: item,
                onOpenShop: (sid, sname) {
                  Navigator.of(ctx).pop();
                  onOpenShop?.call(sid, sname);
                },
                onShare: onShare,
                onCartChanged: onCartChanged,
                onClosePane: () => Navigator.of(ctx).pop(),
              ),
            ),
          );
        },
      );
    }
    return showDesignBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => FractionallySizedBox(
        heightFactor: 0.9,
        child: MallItemDetailPanel(
          previewItem: item,
          onOpenShop: (sid, sname) {
            Navigator.of(ctx).pop();
            onOpenShop?.call(sid, sname);
          },
          onShare: onShare,
          onCartChanged: onCartChanged,
          onClosePane: () => Navigator.of(ctx).pop(),
        ),
      ),
    );
  }

  @override
  State<MallItemDetailPanel> createState() => _MallItemDetailPanelState();
}

class _MallItemDetailPanelState extends State<MallItemDetailPanel> {
  LoadingState<MallItemDetail> _detailState = LoadingState.loading();
  final Map<int, String> _selectedSpecs = {};
  int _selectedSkuIdx = 0;
  int _quantity = 1;
  int _imgIndex = 0;
  bool _submittingCart = false;
  bool _submittingBuy = false;
  String? _downloadingUrl;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant MallItemDetailPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.previewItem.itemsId != widget.previewItem.itemsId) {
      _selectedSpecs.clear();
      _selectedSkuIdx = 0;
      _quantity = 1;
      _imgIndex = 0;
      _load();
    }
  }

  Future<void> _load() async {
    setState(() => _detailState = LoadingState.loading());
    final res = await MallHttp.getItemDetail(
      widget.previewItem.itemsId,
      shopId: widget.previewItem.shopId,
    );
    if (!mounted) return;
    setState(() {
      _detailState = res;
      if (res case Success(:final response)) {
        final firstAvailIdx = response.skus.indexWhere((s) => s.isAvailable);
        final preferredSku = firstAvailIdx >= 0
            ? response.skus[firstAvailIdx]
            : response.skus.firstOrNull;
        for (int i = 0; i < response.specGroups.length; i++) {
          final groupVals = response.specGroups[i].values;
          if (preferredSku != null &&
              i < preferredSku.specValues.length &&
              preferredSku.specValues[i].isNotEmpty) {
            _selectedSpecs[i] = preferredSku.specValues[i];
          } else if (groupVals.isNotEmpty) {
            _selectedSpecs[i] = groupVals.first.name;
          }
        }
        _syncSelectedSku(response);
      }
    });
  }

  void _syncSelectedSku(MallItemDetail detail) {
    if (detail.skus.isEmpty) {
      _selectedSkuIdx = -1;
      return;
    }
    if (_selectedSpecs.isEmpty) {
      final firstAvail = detail.skus.indexWhere((s) => s.isAvailable);
      _selectedSkuIdx = firstAvail >= 0 ? firstAvail : 0;
      _clampQuantityToSku(_activeSku(detail));
      return;
    }
    final wanted = List.generate(
      detail.specGroups.length,
      (i) => _selectedSpecs[i] ?? '',
    );
    final idx = detail.skus.indexWhere((s) {
      if (s.specValues.length < wanted.length) return false;
      for (int i = 0; i < wanted.length; i++) {
        if (wanted[i].isNotEmpty && s.specValues[i] != wanted[i]) return false;
      }
      return true;
    });
    _selectedSkuIdx = idx;
    _clampQuantityToSku(_activeSku(detail));
  }

  bool _hasAvailableSkuForSpec(
    MallItemDetail detail,
    int groupIndex,
    String valueName,
  ) {
    if (detail.skus.isEmpty) return true;
    return detail.skus.any(
      (s) =>
          s.isAvailable &&
          groupIndex < s.specValues.length &&
          s.specValues[groupIndex] == valueName,
    );
  }

  int _maxQuantityFor(MallSkuItem? sku) {
    if (sku == null) return 99;
    if (!sku.isAvailable) return 1;
    int maxQ = 99;
    if (sku.limitCount > 0 && sku.limitCount < maxQ) {
      maxQ = sku.limitCount;
    }
    if (sku.stock > 0 && sku.stock < maxQ) {
      maxQ = sku.stock;
    }
    return maxQ < 1 ? 1 : maxQ;
  }

  void _clampQuantityToSku(MallSkuItem? sku) {
    final maxQ = _maxQuantityFor(sku);
    if (_quantity > maxQ) _quantity = maxQ;
    if (_quantity < 1) _quantity = 1;
  }

  MallSkuItem? _activeSku(MallItemDetail? detail) {
    if (detail == null || detail.skus.isEmpty) return null;
    if (_selectedSkuIdx < 0 || _selectedSkuIdx >= detail.skus.length) {
      return null;
    }
    return detail.skus[_selectedSkuIdx];
  }

  Future<void> _addToCart(MallItemDetail? detail) async {
    if (!Accounts.main.isLogin) {
      SmartDialog.showToast('请先登录账号后再加入购物车');
      return;
    }
    final sku = _activeSku(detail);
    if (detail != null && detail.skus.isNotEmpty && sku == null) {
      SmartDialog.showToast('当前规格组合暂无现货，请切换规格');
      return;
    }
    if (sku != null && !sku.isAvailable) {
      SmartDialog.showToast('当前所选规格已售罄或暂不可购');
      return;
    }
    final skuId = sku?.skuId ?? 0;
    if (skuId <= 0) {
      Get.toNamed('/webview', parameters: {'url': widget.previewItem.effectiveUrl});
      return;
    }
    setState(() => _submittingCart = true);
    final res = await MallHttp.cartAddSku(
      itemsId: widget.previewItem.itemsId,
      skuId: skuId,
      shopId: detail?.shopId ?? widget.previewItem.shopId,
      count: _quantity,
      saleType: sku?.saleType ?? detail?.saleType ?? 0,
    );
    if (!mounted) return;
    setState(() => _submittingCart = false);
    if (res is Success) {
      SmartDialog.showToast('已加入购物车（${sku?.specLabel ?? ''} × $_quantity）');
      widget.onCartChanged?.call();
    } else if (res case Error(:final errMsg)) {
      SmartDialog.showToast(errMsg ?? '加入购物车失败');
    }
  }

  static List<({int id, String title})> _extractPreviewCoupons(
    Map<String, dynamic> preview,
    Map<String, dynamic> presale,
  ) {
    final out = <({int id, String title})>[];
    final seenIds = <int>{};
    void addCouponMap(dynamic raw) {
      if (raw is! Map) return;
      final id = MallGoodsItem.parseInt(
        raw['couponId'] ?? raw['couponUserId'] ?? raw['id'],
      );
      if (id <= 0 || !seenIds.add(id)) return;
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
          addCouponMap(e);
        }
      }
    }
    addCouponMap(presale['couponInfo']);
    addCouponMap(preview['couponInfo']);
    return out;
  }

  Future<void> _buyNow(MallItemDetail? detail) async {
    final sku = _activeSku(detail);
    if (detail != null && detail.skus.isNotEmpty && sku == null) {
      SmartDialog.showToast('当前规格组合暂无现货，请切换规格');
      return;
    }
    if (sku != null && !sku.isAvailable) {
      SmartDialog.showToast('当前所选规格已售罄，请切换其他规格');
      return;
    }
    final skuId = sku?.skuId ?? 0;
    if (!Accounts.main.isLogin || skuId <= 0) {
      Get.toNamed(
        '/webview',
        parameters: {'url': widget.previewItem.effectiveUrl, 'uaType': 'biliApp'},
      );
      return;
    }
    setState(() => _submittingBuy = true);
    final shopId = (detail?.shopId ?? 0) > 0
        ? detail!.shopId
        : widget.previewItem.shopId;
    final saleType = detail?.saleType ?? widget.previewItem.saleType;
    final isPresale = saleType == 2 ||
        widget.previewItem.subType.contains('定金') ||
        widget.previewItem.subType.contains('预售');
    final addrFuture = MallHttp.addressList();
    final buyerFuture = MallHttp.buyerList();
    final previewRes = await MallHttp.getOrderPreview(
      itemsId: widget.previewItem.itemsId,
      skuId: skuId,
      count: _quantity,
      shopId: shopId,
      isPresale: isPresale,
    );
    final addrRes = await addrFuture;
    final buyerRes = await buyerFuture;
    if (!mounted) return;
    setState(() => _submittingBuy = false);

    Map<String, dynamic> previewData = const {};
    if (previewRes case Success(:final response)) {
      previewData = response;
    } else if (previewRes case Error(:final errMsg)) {
      final action = await showDesignDialog<String>(
        context: context,
        builder: (ctx) => DesignAlertDialog(
          titleIconRole: AppIconRole.about,
          title: const Text('结算引导'),
          content: Text(
            '${errMsg ?? '当前商品需在官方确认页核对收货/定金协议'}\n\n可先加入购物车统一结算，或打开会员购内嵌页完成购买。',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('取消'),
            ),
            OutlinedButton(
              onPressed: () => Navigator.of(ctx).pop('cart'),
              child: const Text('加入原生购物车'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop('web'),
              child: const Text('H5 内嵌下单'),
            ),
          ],
        ),
      );
      if (action == 'cart' && mounted) {
        await _addToCart(detail);
      } else if (action == 'web' && mounted) {
        Get.toNamed(
          '/webview',
          parameters: {
            'url': widget.previewItem.effectiveUrl,
            'uaType': 'biliApp',
          },
        );
      }
      return;
    }

    var resolvedPresale =
        isPresale || previewData['_presaleMode'] == true;
    Map<String, dynamic> extractPresaleInfo(Map<String, dynamic> raw) =>
        raw['presaleInfo'] is Map
        ? (raw['presaleInfo'] as Map).cast<String, dynamic>()
        : raw;
    Map<String, dynamic> extractSeed(Map<String, dynamic> pInfo) =>
        pInfo['orderCreateRequest'] is Map
        ? Map<String, dynamic>.from(
            (pInfo['orderCreateRequest'] as Map).cast<String, dynamic>(),
          )
        : <String, dynamic>{};

    var presaleInfo = extractPresaleInfo(previewData);
    var orderCreateSeed = extractSeed(presaleInfo);
    final addrInfo = (presaleInfo['address'] ??
            presaleInfo['defaultAddress'] ??
            previewData['address'])
        is Map
        ? ((presaleInfo['address'] ??
                  presaleInfo['defaultAddress'] ??
                  previewData['address'])
              as Map)
            .cast<String, dynamic>()
        : const <String, dynamic>{};

    MallAddressItem? selectedAddr = addrInfo.isNotEmpty
        ? MallAddressItem.fromJson(addrInfo)
        : null;
    if (selectedAddr == null && addrRes is Success<List<MallAddressItem>>) {
      selectedAddr =
          addrRes.response.where((a) => a.isDefault).firstOrNull ??
          addrRes.response.firstOrNull;
    }
    MallBuyerItem? selectedBuyer;
    if (buyerRes is Success<List<MallBuyerItem>>) {
      selectedBuyer =
          buyerRes.response.where((b) => b.isDefault).firstOrNull ??
          buyerRes.response.firstOrNull;
    }

    bool refreshingPreview = false;
    bool submittingOrder = false;
    int selectedCouponId = 0;
    final remarkCtr = TextEditingController();

    try {
      await showDesignDialog<void>(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, setD) {
            final priceUnit = sku?.priceYuan ?? widget.previewItem.priceYuan;
            final payMoneyCent = presaleInfo['payMoney'];
            final expressFeeCent = presaleInfo['expressFee'];
            final subtotal = (payMoneyCent is num && payMoneyCent > 0)
                ? (payMoneyCent / 100.0).toStringAsFixed(2)
                : (priceUnit * _quantity).toStringAsFixed(2);
            final coupons = _extractPreviewCoupons(previewData, presaleInfo);
            final buyerRequired =
                presaleInfo['needBuyer'] == true ||
                presaleInfo['buyerRequired'] == true;

            Future<void> refreshPreviewForSelection() async {
              setD(() => refreshingPreview = true);
              final updated = await MallHttp.getOrderPreview(
                itemsId: widget.previewItem.itemsId,
                skuId: skuId,
                count: _quantity,
                shopId: shopId,
                addressId: selectedAddr?.id ?? 0,
                buyerId: selectedBuyer?.id ?? 0,
                couponId: selectedCouponId,
                remark: remarkCtr.text,
                isPresale: isPresale,
              );
              if (!ctx.mounted) return;
              setD(() {
                refreshingPreview = false;
                if (updated case Success(:final response)) {
                  previewData = response;
                  resolvedPresale =
                      isPresale || previewData['_presaleMode'] == true;
                  presaleInfo = extractPresaleInfo(previewData);
                  orderCreateSeed = extractSeed(presaleInfo);
                }
              });
            }

            return DesignAlertDialog(
              titleIconRole: AppIconRole.cart,
              title: Text(resolvedPresale ? '确认应用内预售定金下单' : '确认应用内下单'),
              content: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: math.min(
                    460.0,
                    MediaQuery.sizeOf(ctx).width - 48,
                  ),
                  maxHeight: MediaQuery.sizeOf(ctx).height * 0.72,
                ),
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        detail?.name ?? widget.previewItem.name,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        '规格: ${sku?.specLabel ?? '默认'}  ·  数量: $_quantity',
                        style: Theme.of(ctx).textTheme.bodySmall,
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            '预计应付: ¥$subtotal',
                            style: Theme.of(ctx).textTheme.titleMedium?.copyWith(
                              color: const Color(0xFFFF6699),
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          if (expressFeeCent is num && expressFeeCent > 0)
                            Text(
                              '(含运费 ¥${(expressFeeCent / 100.0).toStringAsFixed(2)})',
                              style: Theme.of(ctx).textTheme.labelSmall,
                            ),
                          if (refreshingPreview)
                            const SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            ),
                        ],
                      ),
                      const Divider(height: 18),
                      ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        leading: const DesignThemeIcon(
                          role: AppIconRole.location,
                          size: 20,
                        ),
                        title: Text(
                          selectedAddr != null
                              ? '${selectedAddr!.name} ${selectedAddr!.phone}'
                              : '请先添加/选择收货地址 *',
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        subtitle: Text(
                          selectedAddr?.fullAddress ?? '尚未配置默认地址，可立即点此原生新增',
                        ),
                        trailing: const Text('切换 ›'),
                        onTap: submittingOrder
                            ? null
                            : () async {
                                final picked = await showMallAddressManagerDialog(
                                  ctx,
                                  selectMode: true,
                                );
                                if (picked != null && ctx.mounted) {
                                  setD(() => selectedAddr = picked);
                                  await refreshPreviewForSelection();
                                }
                              },
                      ),
                      ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        leading: DesignThemeIcon.adapt(
                          const Icon(Icons.badge_outlined, size: 20),
                        ),
                        title: Text(
                          selectedBuyer != null
                              ? '购买人: ${selectedBuyer!.name}'
                              : (buyerRequired
                                    ? '请选择实名购买人（必填 *）'
                                    : '实名购买人（可选/预售按需选择）'),
                        ),
                        subtitle: selectedBuyer != null
                            ? Text(selectedBuyer!.idCard)
                            : null,
                        trailing: const Text('选择 ›'),
                        onTap: submittingOrder
                            ? null
                            : () async {
                                final picked = await showMallBuyerManagerDialog(
                                  ctx,
                                  selectMode: true,
                                );
                                if (picked != null && ctx.mounted) {
                                  setD(() => selectedBuyer = picked);
                                  await refreshPreviewForSelection();
                                }
                              },
                      ),
                      if (coupons.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        DropdownButtonFormField<int>(
                          initialValue: coupons.any((c) => c.id == selectedCouponId)
                              ? selectedCouponId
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
                          onChanged: submittingOrder
                              ? null
                              : (v) async {
                                  setD(() => selectedCouponId = v ?? 0);
                                  await refreshPreviewForSelection();
                                },
                        ),
                      ],
                      const SizedBox(height: 8),
                      TextField(
                        controller: remarkCtr,
                        enabled: !submittingOrder,
                        maxLength: 100,
                        decoration: const InputDecoration(
                          labelText: '订单留言（选填）',
                          hintText: '如有特殊配送需求可填于此',
                          border: OutlineInputBorder(),
                          isDense: true,
                          counterText: '',
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: submittingOrder ? null : () => Navigator.of(ctx).pop(),
                  child: const Text('取消'),
                ),
                OutlinedButton(
                  onPressed: submittingOrder
                      ? null
                      : () {
                          Navigator.of(ctx).pop();
                          Get.toNamed(
                            '/webview',
                            parameters: {
                              'url': widget.previewItem.effectiveUrl,
                              'uaType': 'biliApp',
                            },
                          );
                        },
                  child: const Text('H5 商品页'),
                ),
                FilledButton(
                  onPressed: (refreshingPreview || submittingOrder)
                      ? null
                      : () async {
                          if (selectedAddr == null || selectedAddr!.id <= 0) {
                            SmartDialog.showToast('请先添加或选择收货地址');
                            return;
                          }
                          if (buyerRequired &&
                              (selectedBuyer == null || selectedBuyer!.id <= 0)) {
                            SmartDialog.showToast('该商品需实名购买人信息，请先选择或添加');
                            return;
                          }
                          setD(() => submittingOrder = true);
                          final vtoken =
                              orderCreateSeed['vtoken'] ??
                              presaleInfo['vtoken'] ??
                              previewData['vtoken'];
                          final trimmedRemark = remarkCtr.text.trim();
                          final payload = <String, dynamic>{
                            ...orderCreateSeed,
                            'from': 'detail',
                            'source': 'detail',
                            'msource': 'mall',
                            'sourceType': orderCreateSeed['sourceType'] ?? 1,
                            'shopId': shopId,
                            if (vtoken != null && vtoken.toString().isNotEmpty)
                              'vtoken': vtoken,
                            'addressId': selectedAddr!.id,
                            'distId': selectedAddr!.id,
                            if (selectedBuyer != null && selectedBuyer!.id > 0)
                              'buyerId': selectedBuyer!.id,
                            if (selectedCouponId > 0) ...{
                              'couponId': selectedCouponId,
                              'couponUserId': selectedCouponId,
                            },
                            if (trimmedRemark.isNotEmpty) ...{
                              'remark': trimmedRemark,
                              'userRemark': trimmedRemark,
                            },
                            if (payMoneyCent != null) 'payMoney': payMoneyCent,
                            'items': orderCreateSeed['items'] ??
                                [
                                  {
                                    'itemsId': widget.previewItem.itemsId,
                                    'skuId': skuId,
                                    'skuNum': _quantity,
                                    'itemNum': _quantity,
                                    'shopId': shopId,
                                  },
                                ],
                          };
                          final orderRes = await MallHttp.createOrder(
                            payload: payload,
                            isPresale: resolvedPresale,
                          );
                          if (orderRes case Success(:final response)) {
                            if (response.orderId > 0) {
                              await MallHttp.pollOrderResultUntilReady(
                                response.orderId,
                              );
                            }
                            if (ctx.mounted) {
                              Navigator.of(ctx).pop();
                            }
                            SmartDialog.showToast(
                              response.orderId > 0
                                  ? '订单已创建 (#${response.orderId})，正在前往收银台'
                                  : '正在打开收银台完成支付',
                            );
                            widget.onCartChanged?.call();
                            await Get.toNamed(
                              '/webview',
                              parameters: {
                                'url': response.payUrl.isNotEmpty
                                    ? response.payUrl
                                    : widget.previewItem.effectiveUrl,
                                'uaType': 'biliApp',
                              },
                            );
                            widget.onCartChanged?.call();
                          } else if (orderRes case Error(:final errMsg)) {
                            if (ctx.mounted) {
                              setD(() => submittingOrder = false);
                            }
                            SmartDialog.showToast(errMsg ?? '提交订单失败，请检查地址与库存');
                          }
                        },
                  child: submittingOrder
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Text(resolvedPresale ? '提交定金订单' : '提交订单并支付'),
                ),
              ],
            );
          },
        ),
      );
    } finally {
      remarkCtr.dispose();
    }
  }

  Future<void> _downloadAttachment(MallFileAttachment att) async {
    setState(() => _downloadingUrl = att.url);
    final res = await MallHttp.downloadAttachment(att);
    if (!mounted) return;
    setState(() => _downloadingUrl = null);
    if (res case Success(:final response)) {
      SmartDialog.showToast('已下载至文件管家: $response');
    } else if (res case Error(:final errMsg)) {
      SmartDialog.showToast(errMsg ?? '下载失败');
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final detail = _detailState is Success<MallItemDetail>
        ? (_detailState as Success<MallItemDetail>).response
        : null;
    final sku = _activeSku(detail);
    final gallery = <String>{
      if (sku != null && sku.imgUrl.isNotEmpty) sku.imgUrl,
      ...?detail?.imgs,
      if (widget.previewItem.coverUrl.isNotEmpty) widget.previewItem.coverUrl,
    }.toList();
    final activeImg = gallery.isNotEmpty
        ? gallery[_imgIndex.clamp(0, gallery.length - 1)]
        : '';
    final priceText = sku != null && sku.priceDesc.isNotEmpty
        ? sku.priceDesc
        : (detail?.priceDesc.isNotEmpty == true
              ? detail!.priceDesc
              : widget.previewItem.priceDesc);
    final shopName = detail?.shopName.isNotEmpty == true
        ? detail!.shopName
        : widget.previewItem.shopName;
    final shopId = detail?.shopId ?? widget.previewItem.shopId;

    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: false,
        titleSpacing: 14,
        title: Text(
          detail?.name ?? widget.previewItem.name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
        ),
        actions: [
          if (widget.onShare != null)
            IconButton(
              tooltip: '分享（含 QQ/微信卡片）',
              onPressed: () => widget.onShare!(widget.previewItem),
              icon: const DesignThemeIcon(role: AppIconRole.share, size: 20),
            ),
          IconButton(
            tooltip: '在网页查看原商品',
            onPressed: () => Get.toNamed(
              '/webview',
              parameters: {'url': widget.previewItem.effectiveUrl},
            ),
            icon: DesignThemeIcon.adapt(
              const Icon(Icons.open_in_browser_outlined, size: 20),
            ),
          ),
          if (widget.onClosePane != null)
            IconButton(
              tooltip: '关闭详情',
              onPressed: widget.onClosePane,
              icon: const DesignThemeIcon(role: AppIconRole.close),
            ),
        ],
      ),
      body: LayoutBuilder(
        builder: (context, box) {
          final wide = box.maxWidth >= 680;
          final galleryWidget = Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AspectRatio(
                aspectRatio: 1,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(14),
                  child: activeImg.isNotEmpty
                      ? NetworkImgLayer(
                          src: activeImg,
                          width: wide ? 360 : box.maxWidth - 28,
                          height: wide ? 360 : box.maxWidth - 28,
                          type: ImageType.emote,
                        )
                      : ColoredBox(
                          color: cs.surfaceContainerHighest,
                          child: DesignThemeIcon.adapt(
                            Icon(
                              Icons.shopping_bag_outlined,
                              size: 56,
                              color: cs.outline,
                            ),
                          ),
                        ),
                ),
              ),
              if (gallery.length > 1) ...[
                const SizedBox(height: 8),
                SizedBox(
                  height: 54,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: gallery.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 6),
                    itemBuilder: (_, i) => GestureDetector(
                      onTap: () => setState(() => _imgIndex = i),
                      child: Container(
                        width: 54,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: i == _imgIndex
                                ? cs.primary
                                : cs.outlineVariant,
                            width: i == _imgIndex ? 2 : 1,
                          ),
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: NetworkImgLayer(
                          src: gallery[i],
                          width: 54,
                          height: 54,
                          type: ImageType.emote,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ],
          );

          final infoCol = Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    priceText.isNotEmpty ? '¥$priceText' : '价格同步中',
                    style: theme.textTheme.headlineSmall?.copyWith(
                      color: const Color(0xFFFF6699),
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  if (sku != null && sku.depositDesc.isNotEmpty && sku.depositDesc != '0') ...[
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                      decoration: BoxDecoration(
                        color: cs.secondaryContainer,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        '预售定金 ¥${sku.depositDesc}',
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: cs.onSecondaryContainer,
                        ),
                      ),
                    ),
                  ],
                  const Spacer(),
                  if (sku != null)
                    Text(
                      sku.stockStatus.isNotEmpty
                          ? sku.stockStatus
                          : '库存 ${sku.stock}',
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: cs.outline,
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              SelectableText(
                detail?.name ?? widget.previewItem.name,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                  height: 1.35,
                ),
              ),
              if ((detail?.brief ?? '').isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(
                  detail!.brief,
                  style: theme.textTheme.bodySmall?.copyWith(color: cs.outline),
                ),
              ],
              if ((detail?.deliveryDesc ?? '').isNotEmpty) ...[
                const SizedBox(height: 6),
                Row(
                  children: [
                    DesignThemeIcon.adapt(
                      Icon(
                        Icons.local_shipping_outlined,
                        size: 15,
                        color: cs.primary,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        detail!.deliveryDesc,
                        style: theme.textTheme.bodySmall,
                      ),
                    ),
                  ],
                ),
              ],
              if (shopName.isNotEmpty) ...[
                const SizedBox(height: 10),
                InkWell(
                  borderRadius: BorderRadius.circular(10),
                  onTap: shopId > 0
                      ? () => widget.onOpenShop?.call(shopId, shopName)
                      : null,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                    decoration: BoxDecoration(
                      color: cs.surfaceContainerHighest.withValues(alpha: 0.6),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Row(
                      children: [
                        DesignThemeIcon.adapt(
                          Icon(
                            Icons.storefront_rounded,
                            size: 16,
                            color: cs.primary,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            shopName,
                            style: theme.textTheme.labelLarge?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        if (shopId > 0 && widget.onOpenShop != null)
                          Text(
                            '进店逛逛 >',
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: cs.primary,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ],
              const Divider(height: 20),
              if (_detailState is Loading)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 16),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                      SizedBox(width: 8),
                      Text('正在实时加载服务端 SKU 与附件资料...'),
                    ],
                  ),
                ),
              if (detail != null && detail.specGroups.isNotEmpty) ...[
                for (int gi = 0; gi < detail.specGroups.length; gi++) ...[
                  Text(
                    detail.specGroups[gi].specName,
                    style: theme.textTheme.labelMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: detail.specGroups[gi].values.map((val) {
                      final selected = _selectedSpecs[gi] == val.name;
                      final hasAvail = _hasAvailableSkuForSpec(
                        detail,
                        gi,
                        val.name,
                      );
                      return DesignChoiceChip(
                        label: Text(hasAvail ? val.name : '${val.name}(无货)'),
                        selected: selected,
                        onSelected: hasAvail || selected
                            ? (_) {
                                setState(() {
                                  _selectedSpecs[gi] = val.name;
                                  _syncSelectedSku(detail);
                                  _imgIndex = 0;
                                });
                              }
                            : null,
                      );
                    }).toList(),
                  ),
                  if (detail.skus.isNotEmpty && sku == null)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(
                        '当前规格组合暂无库存，请调整其他选项',
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: cs.error,
                        ),
                      ),
                    ),
                  const SizedBox(height: 12),
                ],
              ] else if (detail != null && detail.skus.isNotEmpty) ...[
                Text(
                  '可选款式',
                  style: theme.textTheme.labelMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: List.generate(detail.skus.length, (i) {
                    final s = detail.skus[i];
                    return DesignChoiceChip(
                      label: Text(
                        s.isAvailable
                            ? '${s.specLabel} · ¥${s.priceDesc}'
                            : '${s.specLabel} (售罄)',
                      ),
                      selected: i == _selectedSkuIdx,
                      onSelected: s.isAvailable
                          ? (_) => setState(() {
                              _selectedSkuIdx = i;
                              _imgIndex = 0;
                              _clampQuantityToSku(s);
                            })
                          : null,
                    );
                  }),
                ),
                const SizedBox(height: 12),
              ],
              Row(
                children: [
                  Text(
                    '购买数量${(sku?.limitCount ?? 0) > 0 ? ' (限购 ${sku!.limitCount} 件)' : ''}',
                    style: theme.textTheme.labelMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const Spacer(),
                  IconButton.outlined(
                    iconSize: 16,
                    visualDensity: VisualDensity.compact,
                    onPressed: _quantity > 1
                        ? () => setState(() => _quantity--)
                        : null,
                    icon: const DesignThemeIcon(role: AppIconRole.minus),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: Text(
                      '$_quantity',
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  IconButton.outlined(
                    iconSize: 16,
                    visualDensity: VisualDensity.compact,
                    onPressed: _quantity < _maxQuantityFor(sku)
                        ? () => setState(() => _quantity++)
                        : null,
                    icon: const DesignThemeIcon(role: AppIconRole.add),
                  ),
                ],
              ),
              if (detail != null && detail.attachments.isNotEmpty) ...[
                const Divider(height: 22),
                Row(
                  children: [
                    DesignThemeIcon.adapt(
                      Icon(
                        Icons.folder_zip_outlined,
                        size: 18,
                        color: cs.primary,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      '小店/商品提供附件 (${detail.attachments.length})',
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                ...detail.attachments.map(
                  (att) => Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: DesignSurfaceCard(
                      padding: EdgeInsets.zero,
                      child: ListTile(
                        dense: true,
                        leading: DesignThemeIcon.adapt(
                          const Icon(Icons.attach_file_rounded),
                        ),
                        title: Text(att.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                        subtitle: Text(
                          '${att.sourceLabel}${att.sizeDesc.isNotEmpty ? ' · ${att.sizeDesc}' : ''}',
                        ),
                        trailing: _downloadingUrl == att.url
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(strokeWidth: 2),
                              )
                            : FilledButton.tonalIcon(
                                onPressed: () => _downloadAttachment(att),
                                icon: const DesignThemeIcon(
                                  role: AppIconRole.download,
                                  size: 16,
                                ),
                                label: const Text('下载'),
                              ),
                      ),
                    ),
                  ),
                ),
              ],
            ],
          );

          return Column(
            children: [
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(14),
                  child: wide
                      ? Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            SizedBox(width: 310, child: galleryWidget),
                            const SizedBox(width: 18),
                            Expanded(child: infoCol),
                          ],
                        )
                      : Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            galleryWidget,
                            const SizedBox(height: 14),
                            infoCol,
                          ],
                        ),
                ),
              ),
              SafeArea(
                top: false,
                child: Container(
                  padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
                  decoration: BoxDecoration(
                    color: cs.surface,
                    border: Border(top: BorderSide(color: cs.outlineVariant)),
                  ),
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final isCompact = constraints.maxWidth < 400;
                      final unavailable =
                          (detail != null &&
                              detail.skus.isNotEmpty &&
                              sku == null) ||
                          (sku != null && !sku.isAvailable);
                      final cartBtn = OutlinedButton.icon(
                        onPressed:
                            _submittingCart || unavailable
                            ? null
                            : () => _addToCart(detail),
                        style: isCompact
                            ? OutlinedButton.styleFrom(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                ),
                              )
                            : null,
                        icon: _submittingCart
                            ? const SizedBox(
                                width: 14,
                                height: 14,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : DesignThemeIcon.adapt(
                                const Icon(
                                  Icons.add_shopping_cart_rounded,
                                  size: 18,
                                ),
                              ),
                        label: Flexible(
                          child: Text(
                            unavailable
                                ? (sku == null ? '暂缺' : '已售罄')
                                : '加入购物车',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      );
                      final buyBtn = FilledButton.icon(
                        onPressed:
                            _submittingBuy || unavailable
                            ? null
                            : () => _buyNow(detail),
                        style: isCompact
                            ? FilledButton.styleFrom(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                ),
                              )
                            : null,
                        icon: _submittingBuy
                            ? const SizedBox(
                                width: 14,
                                height: 14,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : DesignThemeIcon.adapt(
                                const Icon(
                                  Icons.shopping_bag_rounded,
                                  size: 18,
                                ),
                              ),
                        label: Flexible(
                          child: Text(
                            unavailable
                                ? (sku == null ? '暂缺' : '已售罄')
                                : '立即购买',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      );
                      if (isCompact) {
                        return Row(
                          children: [
                            IconButton(
                              tooltip: '复制链接',
                              onPressed: () {
                                Utils.copyText(widget.previewItem.effectiveUrl);
                              },
                              icon: const DesignThemeIcon(
                                role: AppIconRole.link,
                                size: 20,
                              ),
                            ),
                            const SizedBox(width: 4),
                            Expanded(child: cartBtn),
                            const SizedBox(width: 8),
                            Expanded(child: buyBtn),
                          ],
                        );
                      }
                      return Row(
                        children: [
                          TextButton.icon(
                            onPressed: () {
                              Utils.copyText(widget.previewItem.effectiveUrl);
                            },
                            icon: const DesignThemeIcon(
                              role: AppIconRole.link,
                              size: 18,
                            ),
                            label: const Text('复制链接'),
                          ),
                          const Spacer(),
                          cartBtn,
                          const SizedBox(width: 10),
                          buyBtn,
                        ],
                      );
                    },
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
