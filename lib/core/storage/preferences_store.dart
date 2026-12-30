// 哐当哐当 · 偏好持久化
//
// ⚠️ 设计原则：**存储失败绝不能让 App 崩溃**
//
//   SharedPreferences 在极端情况（磁盘满、权限异常、并发写冲突）
//   会抛异常。对氛围类 App 而言，读不到偏好只是回到默认值，
//   完全不值得让 App 崩在启动页。故所有读写都包 try/catch，
//   失败时静默降级并打日志。

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'preferences.dart';

/// 偏好存储接口
///
/// 抽象出接口便于替换实现（内存 / SQLite / 云同步）与测试替身。
abstract class PreferencesStore {
  Future<UserPreferences> load();
  Future<void> save(UserPreferences prefs);
  Future<UnlockState> loadUnlocks();
  Future<void> saveUnlocks(UnlockState state);

  /// 清除全部（恢复默认）
  Future<void> clear();
}

/// SharedPreferences 实现
class SharedPreferencesStore implements PreferencesStore {
  static const _kQuality = 'quality';
  static const _kForceSaver = 'force_saver';
  static const _kEvents = 'events_enabled';
  static const _kWeather = 'weather_enabled';
  static const _kRemember = 'remember_progress';
  static const _kLastSpeed = 'last_speed';

  /// 播放页首次使用提示是否已展示
  static const _kPlayerHintSeen = 'player_hint_seen';

  static const _kJourneyId = 'last_journey_id';
  static const _kSegmentId = 'last_segment_id';
  static const _kElapsed = 'last_elapsed';
  static const _kWatched = 'watched_segments';
  static const _kTotalWatch = 'total_watch_seconds';

  /// 每路段独立进度（JSON）。旧版本没有此键时由旧字段迁移。
  static const _kSegmentProgress = 'segment_progress_v1';

  static const _kUnlocked = 'unlocked_journeys';
  static const _kAllUnlocked = 'all_unlocked';
  static const _kVerifiedAt = 'verified_at_ms';

  /// 是否发生过读写失败——调试面板可显示
  bool lastOperationFailed = false;

  @override
  Future<UserPreferences> load() async {
    try {
      final p = await SharedPreferences.getInstance();

      final legacyJourneyId = p.getString(_kJourneyId);
      final legacySegmentId = p.getString(_kSegmentId);
      final legacyElapsed = p.getDouble(_kElapsed) ?? 0;
      final legacyWatched =
          (p.getStringList(_kWatched) ?? const []).toSet();

      // 新格式优先；没有新键（旧版本升级）时从旧字段自动迁移。
      // 新键内容损坏（非合法 JSON 且非合法空对象）时同样回退旧字段，避免进度丢失。
      final rawProgress = p.getString(_kSegmentProgress);
      Map<String, SegmentProgress>? parsed;
      if (rawProgress != null && rawProgress.isNotEmpty) {
        final decoded = PlaybackMemory.decodeProgressMap(rawProgress);
        if (decoded.isNotEmpty || rawProgress.trim() == '{}') {
          parsed = decoded;
        }
      }
      final segmentProgress = parsed ??
          PlaybackMemory.migrateLegacyProgress(
            journeyId: legacyJourneyId,
            segmentId: legacySegmentId,
            elapsedSeconds: legacyElapsed,
            watchedSegments: legacyWatched,
          );

      return UserPreferences(
        quality: MaterialQuality.fromName(p.getString(_kQuality)),
        forceSaver: p.getBool(_kForceSaver) ?? false,
        eventsEnabled: p.getBool(_kEvents) ?? true,
        weatherEnabled: p.getBool(_kWeather) ?? true,
        rememberProgress: p.getBool(_kRemember) ?? true,
        lastSpeed: p.getDouble(_kLastSpeed) ?? 1.0,
        playerHintSeen: p.getBool(_kPlayerHintSeen) ?? false,
        memory: PlaybackMemory(
          journeyId: legacyJourneyId,
          segmentId: legacySegmentId,
          elapsedSeconds: legacyElapsed,
          watchedSegments: legacyWatched,
          totalWatchSeconds: p.getDouble(_kTotalWatch) ?? 0,
          segmentProgress: segmentProgress,
        ),
      );
    } catch (e) {
      // ⚠️ 降级到默认值，不崩
      lastOperationFailed = true;
      debugPrint('⚠️ 读取偏好失败，使用默认值：$e');
      return UserPreferences.defaults;
    }
  }

  @override
  Future<void> save(UserPreferences prefs) async {
    try {
      final p = await SharedPreferences.getInstance();
      await Future.wait([
        p.setString(_kQuality, prefs.quality.name),
        p.setBool(_kForceSaver, prefs.forceSaver),
        p.setBool(_kEvents, prefs.eventsEnabled),
        p.setBool(_kWeather, prefs.weatherEnabled),
        p.setBool(_kRemember, prefs.rememberProgress),
        p.setDouble(_kLastSpeed, prefs.lastSpeed),
        p.setBool(_kPlayerHintSeen, prefs.playerHintSeen),
        // 播放记忆仅在开启"记住进度"时写入
        if (prefs.rememberProgress) ...[
          p.setString(_kJourneyId, prefs.memory.journeyId ?? ''),
          p.setString(_kSegmentId, prefs.memory.segmentId ?? ''),
          p.setDouble(_kElapsed, prefs.memory.elapsedSeconds),
          p.setStringList(_kWatched, prefs.memory.watchedSegments.toList()),
          p.setDouble(_kTotalWatch, prefs.memory.totalWatchSeconds),
          p.setString(
            _kSegmentProgress,
            PlaybackMemory.encodeProgressMap(prefs.memory.segmentProgress),
          ),
        ] else ...[
          p.remove(_kJourneyId),
          p.remove(_kSegmentId),
          p.remove(_kElapsed),
          p.remove(_kWatched),
          p.remove(_kTotalWatch),
          p.remove(_kSegmentProgress),
        ],
      ]);
      lastOperationFailed = false;
    } catch (e) {
      lastOperationFailed = true;
      debugPrint('⚠️ 保存偏好失败（已忽略）：$e');
    }
  }

  @override
  Future<UnlockState> loadUnlocks() async {
    try {
      final p = await SharedPreferences.getInstance();
      final ms = p.getInt(_kVerifiedAt);
      return UnlockState(
        unlockedJourneys: (p.getStringList(_kUnlocked) ?? const []).toSet(),
        allUnlocked: p.getBool(_kAllUnlocked) ?? false,
        lastVerifiedAt:
            ms == null ? null : DateTime.fromMillisecondsSinceEpoch(ms),
      );
    } catch (e) {
      lastOperationFailed = true;
      debugPrint('⚠️ 读取解锁状态失败：$e');
      return UnlockState.none;
    }
  }

  @override
  Future<void> saveUnlocks(UnlockState state) async {
    try {
      final p = await SharedPreferences.getInstance();
      await Future.wait([
        p.setStringList(_kUnlocked, state.unlockedJourneys.toList()),
        p.setBool(_kAllUnlocked, state.allUnlocked),
        p.setInt(
          _kVerifiedAt,
          (state.lastVerifiedAt ?? DateTime.now()).millisecondsSinceEpoch,
        ),
      ]);
      lastOperationFailed = false;
    } catch (e) {
      lastOperationFailed = true;
      debugPrint('⚠️ 保存解锁状态失败（已忽略）：$e');
    }
  }

  @override
  Future<void> clear() async {
    try {
      final p = await SharedPreferences.getInstance();
      await p.clear();
      lastOperationFailed = false;
    } catch (e) {
      lastOperationFailed = true;
      debugPrint('⚠️ 清除偏好失败（已忽略）：$e');
    }
  }
}

/// 内存实现（单测与降级用）
class InMemoryPreferencesStore implements PreferencesStore {
  UserPreferences _prefs = UserPreferences.defaults;
  UnlockState _unlocks = UnlockState.none;

  @override
  Future<UserPreferences> load() async => _prefs;

  @override
  Future<void> save(UserPreferences prefs) async => _prefs = prefs;

  @override
  Future<UnlockState> loadUnlocks() async => _unlocks;

  @override
  Future<void> saveUnlocks(UnlockState state) async => _unlocks = state;

  @override
  Future<void> clear() async {
    _prefs = UserPreferences.defaults;
    _unlocks = UnlockState.none;
  }
}