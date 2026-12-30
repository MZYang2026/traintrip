// 哐当哐当 · 解锁状态解析
//
// ⚠️ **本地只作缓存，真实凭据以服务端 entitlement 为准**。
//
// 信任链：
//   服务端 entitlement  →  解析  →  本地 UnlockState（缓存）
//                                    ↓
//                              离线时读缓存
//
// 关键规则：
//   1. **绝不能因为本地有记录就永久信任**——超过 7 天必须重新拉取。
//      否则用户退款/订阅过期后仍能永久使用。
//   2. **拉取失败时保留旧缓存**，而不是清空。
//      网络抖动不该让已付费用户突然看到"未解锁"。
//   3. **entitlement 才是判据**，product ID 不是。

import '../storage/preferences.dart';
import 'purchase_service.dart';

/// 解锁解析结果
class UnlockResolution {
  /// 解析后的状态
  final UnlockState state;

  /// 是否成功向服务端校验过
  ///
  /// false 表示用了本地缓存（离线或服务不可用）
  final bool fromServer;

  /// 错误信息（服务不可用时非 null）
  final String? error;

  const UnlockResolution({
    required this.state,
    required this.fromServer,
    this.error,
  });
}

/// 解锁解析器
class UnlockResolver {
  /// 校验有效期（天）——超过则须重新拉取
  static const int revalidateDays = 7;

  /// 由服务端 entitlement 解析出解锁状态
  ///
  /// [entitlements] 为空表示用户未购买任何内容；
  /// 为空**不**等于"服务不可用"——两者由调用方区分。
  static UnlockState fromEntitlements(
    Set<String> entitlements, {
    DateTime? verifiedAt,
  }) {
    final journeys = <String>{};
    var all = false;

    for (final e in entitlements) {
      if (e == Entitlements.allJourneys) {
        all = true;
        continue;
      }
      final jid = Entitlements.journeyOf(e);
      if (jid != null && jid.isNotEmpty) journeys.add(jid);
    }

    return UnlockState(
      unlockedJourneys: journeys,
      allUnlocked: all,
      lastVerifiedAt: verifiedAt ?? DateTime.now(),
    );
  }

  /// 完整流程：拉取 → 解析 → 落缓存
  ///
  /// [cached] 是本地缓存的状态，用于服务不可用时兜底。
  ///
  /// ⚠️ 服务不可用时**保留缓存**（规则 2），但 `fromServer` 为 false，
  ///    上层可据此提示用户"当前为离线状态"。
  static Future<UnlockResolution> refresh(
    PurchaseService service, {
    UnlockState cached = UnlockState.none,
  }) async {
    // 未配置 → 直接用缓存
    if (!service.isConfigured) {
      return UnlockResolution(
        state: cached,
        fromServer: false,
        error: service.lastError ?? '未配置付费服务',
      );
    }

    try {
      final ents = await service.activeEntitlements();
      if (service.lastError != null) {
        // 服务内部记录了错误 → 视为不可用
        return UnlockResolution(
          state: cached,
          fromServer: false,
          error: service.lastError,
        );
      }
      return UnlockResolution(
        state: fromEntitlements(ents),
        fromServer: true,
      );
    } catch (e) {
      return UnlockResolution(
        state: cached,
        fromServer: false,
        error: '$e',
      );
    }
  }

  /// 是否需要重新校验
  ///
  /// ⚠️ 只有**确认拿到过服务端数据**才需要重校验。
  ///    从未校验过（lastVerifiedAt == null）时也需要——那表示还没同步过。
  static bool needsRevalidation(UnlockState state) {
    if (state.lastVerifiedAt == null) return true;
    return DateTime.now().difference(state.lastVerifiedAt!).inDays >=
        revalidateDays;
  }
}
