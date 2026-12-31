import '../../core/i18n.dart';
import '../../core/purchase/purchase_controller.dart';
import '../../core/purchase/purchase_service.dart';

/// v1.0 的占位实现 —— **不依赖 purchases_flutter，也不 import 任何原生 SDK**。
///
/// ⚠️ 背景（2026-11-04 实测）：
///    1.0 版本完全免费、不上架任何内购，但二进制里带着 RevenueCat SDK，
///    App Review 的自动扫描据此判定「可能涉及付费数字内容」，
///    触发 Guideline 2.1(b) 询问并拒审（Submission cedeed44-…）。
///
///    所以 v1.0 把原生 SDK 与本文件一并摘掉：
///    · pubspec.yaml 去掉 purchases_flutter
///    · ios/Podfile 去掉 RevenueCat / PurchasesHybridCommon 本地 pod
///    · 本文件改为纯 Dart 占位
///
///    设置页的「恢复购买」与「我的内容」改为仅在 [isConfigured] 为 true 时显示，
///    因此 v1.0 界面上不会出现任何内购入口。
///
/// ── v2 上线内购时如何恢复 ──
///    1. 从 `脚本/_backup_v2内购/revenuecat_service.dart.bak` 换回本文件
///    2. 恢复 `脚本/_backup_v2内购/pubspec.yaml.bak` 与 `Podfile.bak`
///    3. 重新 `pod install`
///    4. 构建时加 `--dart-define=REVENUECAT_API_KEY=...`
class RevenueCatPurchaseService implements PurchaseService {
  RevenueCatPurchaseService._();

  /// v1.0 永远返回 null —— 不启用内购。
  static RevenueCatPurchaseService? fromEnvironment() => null;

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
      PurchaseResult(
        PurchaseOutcome.unknown,
        message: S.iapDisabled,
      );

  @override
  Future<PurchaseResult> restore() async =>
      PurchaseResult(
        PurchaseOutcome.unknown,
        message: S.iapDisabled,
      );
}
