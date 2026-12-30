// 哐当哐当 · 付费与解锁解析单元测试
//
// ⚠️ 守护三条最容易做错的规则：
//   1. **用 entitlement 判断，不用 product ID**
//   2. **服务不可用时保留本地缓存**，不清空
//   3. **超过 7 天必须重新校验**（防止退款/过期后仍能永久使用）

import 'package:flutter_test/flutter_test.dart';

import 'package:kuangdang/core/purchase/purchase_controller.dart';
import 'package:kuangdang/core/purchase/purchase_service.dart';
import 'package:kuangdang/core/purchase/unlock_resolver.dart';
import 'package:kuangdang/core/storage/preferences.dart';

/// 可配置的假付费服务
class _FakeService implements PurchaseService {
  Set<String> entitlements;
  bool configured;
  bool shouldThrow;
  String? error;

  _FakeService({
    this.entitlements = const {},
    this.configured = true,
    this.shouldThrow = false,
    this.error,
  });

  @override
  bool get isConfigured => configured;

  @override
  bool get isInitialized => true;

  @override
  String? get lastError => error;

  @override
  Future<void> initialize() async {}

  @override
  Future<Set<String>> activeEntitlements() async {
    if (shouldThrow) throw StateError('网络错误');
    return entitlements;
  }

  @override
  Future<List<PaywallProduct>> availableProducts() async => const [];

  @override
  Future<PurchaseResult> purchase(String productId) async =>
      const PurchaseResult.success();

  @override
  Future<PurchaseResult> restore() async => const PurchaseResult.success();
}

void main() {
  group('entitlement 映射', () {
    test('线路包 entitlement 反推线路 ID', () {
      expect(Entitlements.journeyOf('journey_cd-lhasa'), 'cd-lhasa');
      expect(Entitlements.journey('cd-lhasa'), 'journey_cd-lhasa');
    });

    test('非线路包的 entitlement 返回 null', () {
      expect(Entitlements.journeyOf('all_journeys'), isNull);
      expect(Entitlements.journeyOf('random'), isNull);
    });
  });

  group('从 entitlement 解析解锁状态', () {
    test('空 entitlement → 未解锁', () {
      final s = UnlockResolver.fromEntitlements(const {});
      expect(s.unlockedJourneys, isEmpty);
      expect(s.allUnlocked, isFalse);
    });

    test('单条线路包 → 解锁该线路', () {
      final s = UnlockResolver.fromEntitlements({'journey_cd-lhasa'});
      expect(s.unlockedJourneys, {'cd-lhasa'});
      expect(s.allUnlocked, isFalse);
      expect(s.isUnlocked('cd-lhasa'), isTrue);
      expect(s.isUnlocked('sh-km'), isFalse);
    });

    test('all_journeys → 全解锁', () {
      final s = UnlockResolver.fromEntitlements({'all_journeys'});
      expect(s.allUnlocked, isTrue);
      expect(s.isUnlocked('任意线路'), isTrue);
    });

    test('混合 entitlement 时两者都生效', () {
      final s = UnlockResolver.fromEntitlements({
        'all_journeys',
        'journey_cd-lhasa',
      });
      expect(s.allUnlocked, isTrue);
      expect(s.unlockedJourneys, {'cd-lhasa'});
    });

    test('⚠️ 无关的 entitlement 被忽略', () {
      final s = UnlockResolver.fromEntitlements({
        'some_random_entitlement',
        'journey_cd-lhasa',
      });
      expect(s.unlockedJourneys, {'cd-lhasa'});
      expect(s.unlockedJourneys.contains('some_random_entitlement'), isFalse);
    });

    test('解析后带校验时间戳', () {
      final s = UnlockResolver.fromEntitlements(const {});
      expect(s.lastVerifiedAt, isNotNull);
      expect(s.needsRevalidation, isFalse);
    });
  });

  group('⚠️ 规则 2：服务不可用时保留本地缓存', () {
    test('抛异常时用缓存，不清空', () async {
      final cached = UnlockState(
        unlockedJourneys: {'cd-lhasa'},
        lastVerifiedAt: DateTime.now(),
      );
      final service = _FakeService(shouldThrow: true);

      final r = await UnlockResolver.refresh(service, cached: cached);
      expect(r.fromServer, isFalse);
      expect(r.error, isNotNull);
      expect(r.state.unlockedJourneys, {'cd-lhasa'},
          reason: '已付费用户不能因网络抖动而看到未解锁');
    });

    test('未配置服务时用缓存', () async {
      final cached = UnlockState(
        unlockedJourneys: {'cd-lhasa'},
        lastVerifiedAt: DateTime.now(),
      );
      final service = _FakeService(configured: false);

      final r = await UnlockResolver.refresh(service, cached: cached);
      expect(r.fromServer, isFalse);
      expect(r.state.unlockedJourneys, {'cd-lhasa'});
    });

    test('服务记录了错误时也用缓存', () async {
      final cached = UnlockState(unlockedJourneys: {'cd-lhasa'});
      final service = _FakeService(error: '拉取失败');

      final r = await UnlockResolver.refresh(service, cached: cached);
      expect(r.fromServer, isFalse);
      expect(r.state.unlockedJourneys, {'cd-lhasa'});
    });
  });

  group('服务端数据覆盖缓存', () {
    test('成功时以服务端为准', () async {
      final cached = UnlockState(unlockedJourneys: {'old-line'});
      final service = _FakeService(entitlements: {'journey_cd-lhasa'});

      final r = await UnlockResolver.refresh(service, cached: cached);
      expect(r.fromServer, isTrue);
      expect(r.state.unlockedJourneys, {'cd-lhasa'});
      expect(r.state.unlockedJourneys.contains('old-line'), isFalse);
    });
  });

  group('⚠️ 规则 3：7 天重新校验', () {
    test('刚校验过 → 无需重校验', () {
      final s = UnlockState(
        unlockedJourneys: {'x'},
        lastVerifiedAt: DateTime.now().subtract(const Duration(days: 2)),
      );
      expect(UnlockResolver.needsRevalidation(s), isFalse);
    });

    test('超过 7 天 → 需重校验', () {
      final s = UnlockState(
        unlockedJourneys: {'x'},
        lastVerifiedAt: DateTime.now().subtract(const Duration(days: 8)),
      );
      expect(UnlockResolver.needsRevalidation(s), isTrue);
    });

    test('从未校验过 → 需重校验', () {
      expect(UnlockResolver.needsRevalidation(UnlockState.none), isTrue);
    });

    test('边界：正好 7 天', () {
      final s = UnlockState(
        lastVerifiedAt: DateTime.now().subtract(const Duration(days: 7)),
      );
      expect(UnlockResolver.needsRevalidation(s), isTrue);
    });
  });

  group('降级实现', () {
    test('Noop 服务不崩溃且一切为空', () async {
      final s = NoopPurchaseService();
      expect(s.isConfigured, isFalse);
      await s.initialize();
      expect(await s.activeEntitlements(), isEmpty);
      final r = await s.purchase('x');
      expect(r.outcome, PurchaseOutcome.unknown);
      expect(r.message, isNotNull);
    });
  });

  group('购买结果', () {
    test('成功判定', () {
      expect(const PurchaseResult.success().isSuccess, isTrue);
      expect(const PurchaseResult.cancelled().isSuccess, isFalse);
    });
  });
}
