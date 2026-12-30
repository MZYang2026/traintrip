// 哐当哐当 · 偏好控制器
//
// 把 [UserPreferences] 提升为全局状态，并负责自动持久化。
//
// ⚠️ 自动保存策略（避免频繁写盘）：
//   · 播放中每 5 秒写一次进度
//   · 切后台（onInactive）立即写一次
//   · 退出播放页写一次
//   · 设置项变更立即写
//
// 频繁写 SharedPreferences 会导致掉帧，且移动端 FS 写入有成本。

import 'dart:async';

import 'package:flutter/foundation.dart';

import '../build_flags.dart';
import '../engine/journey_engine.dart';
import '../purchase/purchase_service.dart';
import '../purchase/unlock_resolver.dart';
import 'preferences.dart';
import 'preferences_store.dart';

class PreferencesController extends ChangeNotifier {
  final PreferencesStore _store;

  UserPreferences _prefs = UserPreferences.defaults;
  UnlockState _unlocks = UnlockState.none;
  bool _loaded = false;

  /// 播放进度自动保存间隔
  static const _autosaveInterval = Duration(seconds: 5);

  Timer? _autosaveTimer;

  PreferencesController(this._store);

  /// 工厂：使用 SharedPreferences
  factory PreferencesController.shared() =>
      PreferencesController(SharedPreferencesStore());

  UserPreferences get prefs => _prefs;
  UnlockState get unlocks => _unlocks;

  /// 是否已从磁盘载入
  bool get isLoaded => _loaded;

  /// 载入偏好
  ///
  /// [knownJourneyIds] 为当前包内已知的线路 ID，用于校验解锁记录有效性。
  /// 传入 null 时跳过该校验（单元测试场景）。
  Future<void> load({Set<String>? knownJourneyIds}) async {
    _prefs = await _store.load();
    _unlocks = await _store.loadUnlocks();

    // ⚠️ 解锁记录指向不存在的线路 → 丢弃该条（多半是线路已下架）
    final issues = _unlocks.validate(knownJourneyIds);
    if (issues.isNotEmpty) {
      debugPrint('⚠️ 解锁记录异常，已剔除：$issues');
      if (knownJourneyIds != null) {
        _unlocks = UnlockState(
          unlockedJourneys:
              _unlocks.unlockedJourneys.intersection(knownJourneyIds),
          allUnlocked: _unlocks.allUnlocked,
          lastVerifiedAt: _unlocks.lastVerifiedAt,
        );
      }
    }

    _loaded = true;
    notifyListeners();
  }

  // ───── 设置项修改（立即持久化）─────

  Future<void> setQuality(MaterialQuality q) async {
    if (_prefs.quality == q) return;
    _prefs = _prefs.copyWith(quality: q);
    notifyListeners();
    await _store.save(_prefs);
  }

  Future<void> setForceSaver(bool v) async {
    if (_prefs.forceSaver == v) return;
    _prefs = _prefs.copyWith(forceSaver: v);
    notifyListeners();
    await _store.save(_prefs);
  }

  Future<void> setEventsEnabled(bool v) async {
    if (_prefs.eventsEnabled == v) return;
    _prefs = _prefs.copyWith(eventsEnabled: v);
    notifyListeners();
    await _store.save(_prefs);
  }

  Future<void> setWeatherEnabled(bool v) async {
    if (_prefs.weatherEnabled == v) return;
    _prefs = _prefs.copyWith(weatherEnabled: v);
    notifyListeners();
    await _store.save(_prefs);
  }

  Future<void> setRememberProgress(bool v) async {
    if (_prefs.rememberProgress == v) return;
    _prefs = _prefs.copyWith(rememberProgress: v);
    notifyListeners();
    await _store.save(_prefs);
  }

  /// 记录上次使用的速度（不立即写盘，随下次进度保存一并写入）
  void setLastSpeed(double v) =>
      _prefs = _prefs.copyWith(lastSpeed: v.clamp(0.5, 3.0));

  // ───── 播放进度 ─────

  /// 开始自动保存
  ///
  /// [segmentIdProvider] 可选：播放中会跨段，传入后每次保存都取**当前**路段，
  /// 否则旧写法会把换段后的进度错记到起始路段名下。
  void startAutosave({
    required String journeyId,
    required String segmentId,
    String Function()? segmentIdProvider,
    required double Function() elapsedSeconds,
  }) {
    _autosaveTimer?.cancel();
    _autosaveTimer = Timer.periodic(_autosaveInterval, (_) {
      _record(
        journeyId,
        segmentIdProvider?.call() ?? segmentId,
        elapsedSeconds(),
        persist: false,
      );
    });
  }

  /// 停止自动保存并立即写盘
  Future<void> stopAutosave({
    required String journeyId,
    required String segmentId,
    required double elapsedSeconds,
  }) async {
    _autosaveTimer?.cancel();
    _autosaveTimer = null;
    _record(journeyId, segmentId, elapsedSeconds, persist: true);
  }

  /// 记录播放进度
  void _record(
    String journeyId,
    String segmentId,
    double elapsedSeconds, {
    required bool persist,
  }) {
    if (!_prefs.rememberProgress) return;

    final watched = {..._prefs.memory.watchedSegments, segmentId};
    // 累计时长按 5 秒粒度累加，避免抖动导致的虚高
    final added = _prefs.memory.totalWatchSeconds;
    final delta = (elapsedSeconds - _prefs.memory.elapsedSeconds)
        .clamp(0.0, 30.0); // 单次最多计 30 秒，防止跳变

    _prefs = _prefs.copyWith(
      memory: _prefs.memory.copyWith(
        journeyId: journeyId,
        segmentId: segmentId,
        elapsedSeconds: elapsedSeconds,
        watchedSegments: watched,
        totalWatchSeconds: added + (segmentId == _prefs.memory.segmentId ? delta : 0),
      ),
    );

    if (persist) _store.save(_prefs);
  }

  /// 清除播放进度（设置页的"重置"）
  Future<void> clearProgress() async {
    _prefs = _prefs.copyWith(memory: PlaybackMemory.empty);
    notifyListeners();
    await _store.save(_prefs);
  }

  /// 恢复全部默认
  Future<void> resetAll() async {
    _prefs = UserPreferences.defaults;
    _unlocks = UnlockState.none;
    notifyListeners();
    await _store.clear();
  }

  // ───── 解锁状态（本地仅缓存）─────

  /// 用服务端（RevenueCat entitlement）结果覆盖本地
  ///
  /// ⚠️ 这是**唯一**被信任的入口。不得从别处直接写 _unlocks。
  Future<void> syncUnlocks({
    required Set<String> unlocked,
    required bool allUnlocked,
  }) async {
    _unlocks = UnlockState(
      unlockedJourneys: unlocked,
      allUnlocked: allUnlocked,
      lastVerifiedAt: DateTime.now(),
    );
    notifyListeners();
    await _store.saveUnlocks(_unlocks);
  }

  /// 用服务端 entitlement 同步解锁状态
  ///
  /// ⚠️ **本地只作缓存**：
  ///   · 服务不可用时**保留旧缓存**（不清空）——
  ///     否则网络抖动会让已付费用户突然看到"未解锁"。
  ///   · 拉取成功才更新时间戳。
  Future<UnlockResolution> syncUnlocksFromService(
    PurchaseService service, {
    bool force = false,
  }) async {
    // 未到校验周期且非强制 → 直接用缓存
    if (!force && !UnlockResolver.needsRevalidation(_unlocks)) {
      return UnlockResolution(state: _unlocks, fromServer: false);
    }

    final resolution = await UnlockResolver.refresh(service, cached: _unlocks);

    if (resolution.fromServer) {
      // 服务端数据可信 → 覆盖缓存
      _unlocks = resolution.state;
      notifyListeners();
      await _store.saveUnlocks(_unlocks);
    } else if (resolution.error != null) {
      // 服务不可用 → 保留旧缓存，仅记录
      debugPrint('⚠️ 权益同步失败（保留本地缓存）：${resolution.error}');
    }

    return resolution;
  }

  /// 把当前偏好应用到引擎
  void applyTo(JourneyEngine engine) {
    if (_prefs.saverActive) {
      engine.setQualityLevel(RenderQuality.reduced);
    }
  }

  /// ⚠️ **仅调试用**：注入模拟播放进度
  ///
  /// 用于在真机上验证「继续观看」卡片与列表进度条——
  /// 否则需真实播放 8 分钟才能看到，验证成本过高。
  ///
  /// 由 `main.dart` 在 `FAKE_PROGRESS_SEC` 编译参数下调用；
  /// 正式构建时该常量为 0，**此方法永远不会被执行**。
  void debugSeedProgress({
    required String journeyId,
    required String segmentId,
    required double elapsedSeconds,
    double totalWatchSeconds = 5400,
  }) {
    assert(
      _debugModeOnly,
      'debugSeedProgress 仅在 debug 模式下允许调用',
    );
    _prefs = _prefs.copyWith(
      memory: PlaybackMemory(
        journeyId: journeyId,
        segmentId: segmentId,
        elapsedSeconds: elapsedSeconds,
        watchedSegments: {segmentId},
        totalWatchSeconds: totalWatchSeconds,
      ),
    );
    notifyListeners();
  }

  /// debug 模式标记
  static final bool _debugModeOnly = kShowDebugPanel;

  @override
  void dispose() {
    _autosaveTimer?.cancel();
    super.dispose();
  }
}