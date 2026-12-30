// 哐当哐当 · 付费服务抽象
//
// ⚠️ **core 层不得依赖 RevenueCat / Flutter 插件**
//    ——否则这个文件无法单测（purchases_flutter 依赖原生 SDK）。
//    故 core 只定义接口，具体实现放在 platform/ 层。
//
// 设计要点：
//   1. **以 entitlement 判断，不用 product ID**
//      product ID 是商店里的商品编号，entitlement 才是"用户拥有什么权限"。
//      用 product ID 判断会在订阅过期、退款、跨平台时判错。
//   2. **服务不可用时必须优雅降级**，不能崩——氛围类 App 不该因付费服务
//      网络问题而打不开。
//   3. **本地缓存只是缓存**，真实凭据以服务端为准（见 unlock_resolver.dart）。

import 'purchase_controller.dart';

/// 权益 ID 约定
///
/// 与 RevenueCat 后台配置的 entitlement 名称保持一致。
/// 后台若改了名字，这里也要改——两处必须同步。
class Entitlements {
  /// 全解锁（一次性买断所有线路包）
  static const String allJourneys = 'all_journeys';

  /// 单条线路包
  static String journey(String journeyId) => 'journey_$journeyId';

  /// 从 entitlement 反推线路 ID（不是线路包则返回 null）
  static String? journeyOf(String entitlement) =>
      entitlement.startsWith('journey_')
          ? entitlement.substring('journey_'.length)
          : null;
}

/// 购买结果
enum PurchaseOutcome {
  /// 购买成功
  success,

  /// 用户取消
  cancelled,

  /// 等待外部确认（如家长确认、支付验证）
  pending,

  /// 失败
  failed,

  /// 已拥有该商品
  alreadyOwned,

  /// 未知（服务不可用等）
  unknown,
}

/// 购买结果（含可展示的信息）
class PurchaseResult {
  final PurchaseOutcome outcome;

  /// 可直接展示给用户的中文提示
  final String? message;

  const PurchaseResult(this.outcome, {this.message});

  const PurchaseResult.success() : this(PurchaseOutcome.success);

  const PurchaseResult.cancelled() : this(PurchaseOutcome.cancelled);

  bool get isSuccess => outcome == PurchaseOutcome.success;
}

/// 付费服务接口
abstract class PurchaseService {
  /// 是否已配置（缺少 API key 时为 false）
  bool get isConfigured;

  /// 是否已完成初始化
  bool get isInitialized;

  /// 初始化（配置 API key、拉取用户信息）
  ///
  /// ⚠️ 失败不应抛出——实现内部应捕获并降级。
  Future<void> initialize();

  /// 当前用户**活跃**的 entitlement 集合
  ///
  /// 空集合表示未购买任何内容（也可能是服务不可用——两者需区分，
  /// 故另有 [lastError]）。
  Future<Set<String>> activeEntitlements();

  /// 可购买商品列表（供 paywall 展示）
  ///
  /// ⚠️ 返回的是**商品**信息，不是 entitlement——
  ///    商品是商店里的东西，entitlement 是权限。
  ///    购买后服务端才把 entitlement 授予用户。
  Future<List<PaywallProduct>> availableProducts();

  /// 购买指定商品
  Future<PurchaseResult> purchase(String productId);

  /// 恢复购买
  ///
  /// 用户换设备或重装后调用，把服务端记录同步回本地。
  Future<PurchaseResult> restore();

  /// 最近一次操作的错误信息（null = 无错误）
  String? get lastError;
}

/// 无付费能力的降级实现
///
/// 用于：
///   · 未配置 API key（开发环境）
///   · 测试环境
///   · 平台不支持内购
///
/// 行为：所有操作都返回"未配置"，不崩溃、不阻塞。
class NoopPurchaseService implements PurchaseService {
  @override
  bool get isConfigured => false;

  @override
  bool get isInitialized => true;

  @override
  String? get lastError => null;

  @override
  Future<void> initialize() async {}

  @override
  Future<Set<String>> activeEntitlements() async => const {};

  @override
  Future<List<PaywallProduct>> availableProducts() async => const [];

  @override
  Future<PurchaseResult> purchase(String productId) async =>
      const PurchaseResult(
        PurchaseOutcome.unknown,
        message: '当前版本未启用内购',
      );

  @override
  Future<PurchaseResult> restore() async =>
      const PurchaseResult(
        PurchaseOutcome.unknown,
        message: '当前版本未启用内购',
      );
}