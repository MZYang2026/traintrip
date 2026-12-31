// 哐当哐当 · 购买页（paywall）
//
// ⚠️ 设计原则：**不打断、不促销**。
//
//   氛围类 App 的付费页若做成"限时五折""立即抢购"，会毁掉整个调性。
//   这里刻意保持克制：陈述内容 + 一个价格 + 一个按钮。
//   没有倒计时、没有花哨动效、没有弹窗轰炸。
//
// ⚠️ 强制横屏 + 刘海屏：必须按安全区内缩（同设置页、列表页）。

import 'package:flutter/material.dart';

import '../../core/i18n.dart';
import '../../core/journey/journey.dart';
import '../../core/purchase/purchase_controller.dart';
import '../../core/purchase/purchase_service.dart';
import '../../ui/theme/app_theme.dart';

class PaywallScreen extends StatefulWidget {
  /// 要解锁的线路
  final Journey journey;

  final PurchaseController controller;

  /// 购买成功后回调（通常是关掉本页）
  final VoidCallback? onPurchased;

  const PaywallScreen({
    required this.journey,
    required this.controller,
    this.onPurchased,
    super.key,
  });

  @override
  State<PaywallScreen> createState() => _PaywallScreenState();
}

class _PaywallScreenState extends State<PaywallScreen> {
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    // 首次进入时拉一次商品列表
    if (widget.controller.products.isEmpty) {
      widget.controller.initialize();
    }
  }

  Future<void> _buy(PaywallProduct product) async {
    if (_busy) return;
    setState(() => _busy = true);

    final result = await widget.controller.purchase(
      product.productId,
      journeyId: product.journeyId,
    );

    if (!mounted) return;
    setState(() => _busy = false);

    if (result.isSuccess) {
      widget.onPurchased?.call();
      Navigator.of(context).pop(true);
      return;
    }

    // 失败/取消时给出提示（取消不打扰）
    final msg = widget.controller.message;
    if (msg != null && result.outcome != PurchaseOutcome.cancelled) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(msg),
          backgroundColor: const Color(0xFF2A2A2A),
          duration: const Duration(seconds: 3),
        ),
      );
    }
  }

  Future<void> _restore() async {
    if (_busy) return;
    setState(() => _busy = true);

    final result = await widget.controller.restore();

    if (!mounted) return;
    setState(() => _busy = false);

    final msg = widget.controller.message;
    if (msg != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(msg),
          backgroundColor: const Color(0xFF2A2A2A),
        ),
      );
    }
    if (result.isSuccess) {
      widget.onPurchased?.call();
      Navigator.of(context).pop(true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final pad = MediaQuery.paddingOf(context);
    final accent = AppTheme.dark().colorScheme.primary;

    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: AnimatedBuilder(
          animation: widget.controller,
          builder: (context, _) {
            final products = widget.controller.products;

            return Column(
              children: [
                // 顶部：返回
                Align(
                  alignment: Alignment.centerLeft,
                  child: IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.arrow_back, color: Colors.white70),
                    tooltip: S.back,
                  ),
                ),

                Expanded(
                  child: Center(
                    child: SingleChildScrollView(
                      padding: EdgeInsets.fromLTRB(
                        28 + pad.left,
                        0,
                        28 + pad.right,
                        20,
                      ),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 420),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            // 标题
                            Text(
                              S.fullJourney,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 24,
                                fontWeight: FontWeight.w300,
                                letterSpacing: 4,
                                color: Colors.white,
                              ),
                            ),
                            const SizedBox(height: 10),
                            Text(
                              widget.journey.name,
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                fontSize: 15,
                                color: Colors.white70,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              S.segmentsMinutes(
                                  widget.journey.segments.length,
                                  widget.journey.estimatedMinutes),
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                fontSize: 12,
                                color: Colors.white38,
                              ),
                            ),
                            const SizedBox(height: 30),

                            // 商品列表
                            if (!widget.controller.isConfigured)
                              _Notice(text: S.iapDisabled)
                            else if (widget.controller.state ==
                                PurchaseState.loading)
                              const Center(
                                child: Padding(
                                  padding: EdgeInsets.all(24),
                                  child: CircularProgressIndicator(
                                    color: Colors.white24,
                                  ),
                                ),
                              )
                            else if (products.isEmpty)
                              _Notice(text: S.nothingToBuy)
                            else
                              for (final p in products)
                                _ProductTile(
                                  product: p,
                                  busy: _busy,
                                  accent: accent,
                                  onBuy: () => _buy(p),
                                ),

                            const SizedBox(height: 22),

                            // 说明
                            Text(
                              S.onceOwnedForever,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 12,
                                color: Colors.white38,
                                letterSpacing: 1,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              S.familySharing,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 11,
                                color: Colors.white24,
                              ),
                            ),

                            const SizedBox(height: 18),

                            // 恢复购买
                            TextButton(
                              onPressed: _busy ? null : _restore,
                              child: Text(
                                S.restorePurchases,
                                style: TextStyle(
                                  color: Colors.white38,
                                  fontSize: 13,
                                  decoration: TextDecoration.underline,
                                  decorationColor: Colors.white24,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// 商品行
class _ProductTile extends StatelessWidget {
  final PaywallProduct product;
  final bool busy;
  final Color accent;
  final VoidCallback onBuy;

  const _ProductTile({
    required this.product,
    required this.busy,
    required this.accent,
    required this.onBuy,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.fromLTRB(18, 14, 12, 14),
      decoration: BoxDecoration(
        color: const Color(0xFF1C1C1C),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  product.title.isEmpty ? S.fullPack : product.title,
                  style: const TextStyle(
                    fontSize: 15,
                    color: Colors.white,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                if (product.description.isNotEmpty) ...[
                  const SizedBox(height: 3),
                  Text(
                    product.description,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 11,
                      color: Colors.white38,
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 12),
          Text(
            product.price.isEmpty ? '—' : product.price,
            style: const TextStyle(
              fontSize: 16,
              color: Colors.white,
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(width: 10),
          FilledButton(
            onPressed: busy ? null : onBuy,
            style: FilledButton.styleFrom(
              backgroundColor: accent,
              foregroundColor: Colors.black,
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
              textStyle: const TextStyle(fontSize: 14),
            ),
            child: busy
                ? const SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.black54,
                    ),
                  )
                : Text(S.buy),
          ),
        ],
      ),
    );
  }
}

/// 提示条
class _Notice extends StatelessWidget {
  final String text;
  const _Notice({required this.text});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 22),
      alignment: Alignment.center,
      child: Text(
        text,
        style: const TextStyle(fontSize: 13, color: Colors.white38),
      ),
    );
  }
}
