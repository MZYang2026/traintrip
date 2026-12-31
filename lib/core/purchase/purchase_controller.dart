// 哐当哐当 · 付费控制器
//
// 管理层��状态：拉取 offering、发起购买、恢复购买。
// UI 只订阅本类，不直接碰 PurchaseService。
//
// ⚠️ **core 层只用 flutter/foundation**（ChangeNotifier），
//    不用 material——保持可单测。

import 'package:flutter/foundation.dart';

import '../i18n.dart';

import '../purchase/purchase_service.dart';
import '../storage/preferences_controller.dart';

/// 付费控制器
class PurchaseController extends ChangeNotifier {
  final PurchaseService service;
  final PreferencesController prefs;

  /// 当前状态
  PurchaseState _state = PurchaseState.idle;

  /// 可购买的商品（从 RevenueCat offering 解析）
  List<PaywallProduct> _products = const [];

  /// 最近一次操作的结果消息
  String? _message;

  PurchaseController({
    required this.service,
    required this.prefs,
  });

  PurchaseState get state => _state;

  List<PaywallProduct> get products => _products;

  String? get message => _message;

  /// 是否已配置付费服务
  bool get isConfigured => service.isConfigured;

  /// 初始化：拉取商品列表 + 同步权益
  Future<void> initialize() async {
    if (!service.isConfigured) {
      _state = PurchaseState.unavailable;
      _message = S.iapDisabled;
      notifyListeners();
      return;
    }

    _state = PurchaseState.loading;
    notifyListeners();

    await service.initialize();

    // 拉取商品列表（paywall 展示用）
    _products = await service.availableProducts();

    // 同步权益（本地只作缓存）
    await prefs.syncUnlocksFromService(service, force: true);

    _state = PurchaseState.ready;
    notifyListeners();
  }

  /// 购买指定商品
  ///
  /// [journeyId] 传入时，购买成功后自动把对应 entitlement 纳入本地缓存。
  Future<PurchaseResult> purchase(
    String productId, {
    String? journeyId,
  }) async {
    if (_state == PurchaseState.purchasing) {
      return const PurchaseResult(
        PurchaseOutcome.unknown,
        message: '正在处理中',
      );
    }

    _state = PurchaseState.purchasing;
    _message = null;
    notifyListeners();

    final result = await service.purchase(productId);

    switch (result.outcome) {
      case PurchaseOutcome.success:
        // 成功后重新同步权益（以服务端为准）
        await prefs.syncUnlocksFromService(service, force: true);
        _state = PurchaseState.ready;
        _message = result.message ?? S.unlockedMsg;
      case PurchaseOutcome.cancelled:
        _state = PurchaseState.ready;
        _message = null; // 用户主动取消，不提示
      case PurchaseOutcome.pending:
        _state = PurchaseState.ready;
        _message = result.message ?? S.pendingMsg;
      case PurchaseOutcome.alreadyOwned:
        await prefs.syncUnlocksFromService(service, force: true);
        _state = PurchaseState.ready;
        _message = S.alreadyOwnedMsg;
      case PurchaseOutcome.failed:
      case PurchaseOutcome.unknown:
        _state = PurchaseState.ready;
        _message = result.message ?? S.purchaseFailedMsg;
    }

    notifyListeners();
    return result;
  }

  /// 恢复购买
  ///
  /// 用户换设备或重装后调用。
  Future<PurchaseResult> restore() async {
    if (_state == PurchaseState.purchasing) {
      return const PurchaseResult(
        PurchaseOutcome.unknown,
        message: '正在处理中',
      );
    }

    _state = PurchaseState.purchasing;
    _message = null;
    notifyListeners();

    final result = await service.restore();

    if (result.outcome == PurchaseOutcome.success) {
      await prefs.syncUnlocksFromService(service, force: true);
      _message = S.restoredOk;
    } else {
      _message = result.message ?? S.restoreNone;
    }

    _state = PurchaseState.ready;
    notifyListeners();
    return result;
  }

  /// 清除提示消息
  void clearMessage() {
    if (_message == null) return;
    _message = null;
    notifyListeners();
  }
}

/// 付费状态
enum PurchaseState {
  /// 空闲
  idle,

  /// 加载中
  loading,

  /// 就绪
  ready,

  /// 正在购买
  purchasing,

  /// 服务不可用（未配置 / 平台不支持）
  unavailable,
}

/// paywall 上的商品项
class PaywallProduct {
  /// 商品 ID（product ID，不是 entitlement）
  final String productId;

  /// 显示名
  final String title;

  /// 描述
  final String description;

  /// 价格（本地化后的字符串，如 "¥28"）
  final String price;

  /// 对应的线路 ID（用于购买后确定解锁什么）
  final String? journeyId;

  const PaywallProduct({
    required this.productId,
    required this.title,
    required this.description,
    required this.price,
    this.journeyId,
  });
}
