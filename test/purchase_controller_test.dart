// 哐当哐当 · 付费控制器单元测试
//
// ⚠️ 守护状态机的几个关键点：
//   1. 未配置时进入 unavailable，不崩溃
//   2. 购买成功后**重新同步权益**（以服务端为准，不能只信本地）
//   3. 购买中不重复触发
//   4. 用户取消**不弹提示**（不打扰）

import 'package:flutter_test/flutter_test.dart';

import 'package:kuangdang/core/purchase/purchase_controller.dart';
import 'package:kuangdang/core/purchase/purchase_service.dart';
import 'package:kuangdang/core/storage/preferences_controller.dart';
import 'package:kuangdang/core/storage/preferences_store.dart';

/// 可配置的假服务
class _FakeService implements PurchaseService {
  Set<String> entitlements;
  bool configured;
  PurchaseOutcome outcome;
  int purchaseCalls = 0;
  int restoreCalls = 0;

  _FakeService({
    this.entitlements = const {},
    this.configured = true,
    this.outcome = PurchaseOutcome.success,
  });

  @override
  bool get isConfigured => configured;

  @override
  bool get isInitialized => true;

  @override
  String? get lastError => null;

  @override
  Future<void> initialize() async {}

  @override
  Future<Set<String>> activeEntitlements() async => entitlements;

  @override
  Future<List<PaywallProduct>> availableProducts() async => const [
        PaywallProduct(
          productId: 'journey_cd-lhasa',
          title: '成都 → 拉萨',
          description: '完整旅程',
          price: '¥28',
          journeyId: 'cd-lhasa',
        ),
      ];

  @override
  Future<PurchaseResult> purchase(String productId) async {
    purchaseCalls++;
    if (outcome == PurchaseOutcome.success) {
      entitlements = {...entitlements, 'journey_cd-lhasa'};
    }
    return PurchaseResult(outcome);
  }

  @override
  Future<PurchaseResult> restore() async {
    restoreCalls++;
    return PurchaseResult(outcome);
  }
}

void main() {
  late InMemoryPreferencesStore store;
  late PreferencesController prefs;

  setUp(() async {
    store = InMemoryPreferencesStore();
    prefs = PreferencesController(store);
    await prefs.load();
  });

  tearDown(() => prefs.dispose());

  group('初始化', () {
    test('未配置 → unavailable，不崩溃', () async {
      final c = PurchaseController(
        service: _FakeService(configured: false),
        prefs: prefs,
      );
      await c.initialize();
      expect(c.state, PurchaseState.unavailable);
      expect(c.message, isNotNull);
      c.dispose();
    });

    test('已配置 → ready 且拉到商品', () async {
      final c = PurchaseController(
        service: _FakeService(),
        prefs: prefs,
      );
      await c.initialize();
      expect(c.state, PurchaseState.ready);
      expect(c.products.length, 1);
      expect(c.products.first.journeyId, 'cd-lhasa');
      c.dispose();
    });
  });

  group('购买', () {
    test('成功后重新同步权益（以服务端为准）', () async {
      final service = _FakeService();
      final c = PurchaseController(service: service, prefs: prefs);

      await c.initialize();
      expect(prefs.unlocks.unlockedJourneys, isEmpty);

      final r = await c.purchase('journey_cd-lhasa');
      expect(r.isSuccess, isTrue);
      // ⚠️ 关键：购买后必须重新拉服务端，不能只改本地
      expect(prefs.unlocks.unlockedJourneys, {'cd-lhasa'});
      expect(prefs.unlocks.needsRevalidation, isFalse);
      c.dispose();
    });

    test('取消时不产生提示消息', () async {
      final service = _FakeService(outcome: PurchaseOutcome.cancelled);
      final c = PurchaseController(service: service, prefs: prefs);
      await c.initialize();

      await c.purchase('journey_cd-lhasa');
      expect(c.message, isNull, reason: '用户主动取消不该被打扰');
      expect(c.state, PurchaseState.ready);
      c.dispose();
    });

    test('失败时给出提示', () async {
      final service = _FakeService(outcome: PurchaseOutcome.failed);
      final c = PurchaseController(service: service, prefs: prefs);
      await c.initialize();

      await c.purchase('journey_cd-lhasa');
      expect(c.message, isNotNull);
      c.dispose();
    });

    test('购买中不重复触发', () async {
      final service = _FakeService();
      final c = PurchaseController(service: service, prefs: prefs);
      await c.initialize();

      // 并发调用两次
      final results = await Future.wait([
        c.purchase('journey_cd-lhasa'),
        c.purchase('journey_cd-lhasa'),
      ]);
      // 只应有一次真正调用了 purchase
      expect(service.purchaseCalls, 1);
      // 被挡下的那次返回 unknown（提示"正在处理中"）
      expect(results.any((r) => r.outcome == PurchaseOutcome.unknown),
          isTrue,
          reason: '第二次调用应被状态机挡下');
      c.dispose();
    });
  });

  group('恢复购买', () {
    test('成功时重新同步权益', () async {
      final service = _FakeService(entitlements: {'journey_cd-lhasa'});
      final c = PurchaseController(service: service, prefs: prefs);
      await c.initialize();

      final r = await c.restore();
      expect(r.isSuccess, isTrue);
      expect(prefs.unlocks.unlockedJourneys, {'cd-lhasa'});
      c.dispose();
    });

    test('失败时给出提示', () async {
      final service = _FakeService(outcome: PurchaseOutcome.failed);
      final c = PurchaseController(service: service, prefs: prefs);
      await c.initialize();

      await c.restore();
      expect(c.message, isNotNull);
      c.dispose();
    });
  });

  group('同步策略', () {
    test('缓存有效且非 force 时**不**拉取服务端', () async {
      // 先写入一个"刚校验过"的解锁状态
      await prefs.syncUnlocks(unlocked: {'cd-lhasa'}, allUnlocked: false);
      // 服务端返回空——若真去拉了，解锁会被清空
      final service = _FakeService();
      final c = PurchaseController(service: service, prefs: prefs);

      final r = await prefs.syncUnlocksFromService(service);
      expect(r.fromServer, isFalse, reason: '缓存仍在有效期内，应直接用');
      expect(prefs.unlocks.unlockedJourneys, {'cd-lhasa'});
      c.dispose();
    });

    test('force:true 时强制拉取并覆盖缓存', () async {
      await prefs.syncUnlocks(unlocked: {'old-line'}, allUnlocked: false);
      final service = _FakeService(entitlements: {'journey_cd-lhasa'});
      final c = PurchaseController(service: service, prefs: prefs);

      final r = await prefs.syncUnlocksFromService(service, force: true);
      expect(r.fromServer, isTrue);
      expect(prefs.unlocks.unlockedJourneys, {'cd-lhasa'});
      expect(prefs.unlocks.unlockedJourneys.contains('old-line'), isFalse);
      c.dispose();
    });

    test('⚠️ initialize 走 force——用户可能刚在别的设备买了', () async {
      // 服务端已有权益，本地没有
      final service = _FakeService(entitlements: {'journey_cd-lhasa'});
      final c = PurchaseController(service: service, prefs: prefs);

      await c.initialize();
      expect(prefs.unlocks.unlockedJourneys, {'cd-lhasa'},
          reason: '进入付费页必须同步一次，否则刚买的设备上看不到');
      c.dispose();
    });
  });
}
