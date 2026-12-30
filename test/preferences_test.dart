// 哐当哐当 · 存储层单元测试
//
// 守护三类性质完全不同的持久化项：
//   · 用户偏好   —— 丢了回到默认，不致命
//   · 播放记忆   —— 丢了体验断裂，值钱
//   · 解锁状态   —— 本地不可信，必须能重校验

import 'package:flutter/scheduler.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:kuangdang/core/engine/journey_engine.dart';
import 'package:kuangdang/core/storage/preferences.dart';
import 'package:kuangdang/core/storage/preferences_controller.dart';
import 'package:kuangdang/core/storage/preferences_store.dart';

class _FakeVsync implements TickerProvider {
  @override
  Ticker createTicker(TickerCallback onTick) => Ticker(onTick);
}

void main() {
  group('偏好模型', () {
    test('默认值合理', () {
      const p = UserPreferences.defaults;
      expect(p.quality, MaterialQuality.standard);
      expect(p.eventsEnabled, isTrue);
      expect(p.rememberProgress, isTrue);
      expect(p.lastSpeed, 1.0);
      expect(p.memory, PlaybackMemory.empty);
    });

    test('质量档位与引擎档位映射', () {
      expect(
        MaterialQuality.saver.toRenderQuality(),
        RenderQuality.reduced,
      );
      expect(
        MaterialQuality.standard.toRenderQuality(),
        RenderQuality.full,
      );
      expect(
        MaterialQuality.high.toRenderQuality(),
        RenderQuality.full,
      );
    });

    test('省电生效条件', () {
      const base = UserPreferences.defaults;
      expect(base.saverActive, isFalse);
      expect(
        base.copyWith(quality: MaterialQuality.saver).saverActive,
        isTrue,
        reason: '选 saver 应进入省电',
      );
      expect(
        base.copyWith(forceSaver: true).saverActive,
        isTrue,
        reason: '手动锁定应进入省电',
      );
    });

    test('质量档位名可往返', () {
      for (final q in MaterialQuality.values) {
        expect(MaterialQuality.fromName(q.name), q);
      }
    });

    test('未知质量名回落 standard 而不崩溃', () {
      expect(MaterialQuality.fromName('garbage'), MaterialQuality.standard);
      expect(MaterialQuality.fromName(null), MaterialQuality.standard);
    });
  });

  group('播放记忆', () {
    test('无进度时 hasProgress 为 false', () {
      expect(PlaybackMemory.empty.hasProgress, isFalse);
      expect(
        PlaybackMemory(segmentId: 'cp01', elapsedSeconds: 3).hasProgress,
        isFalse,
        reason: '不足 5 秒视为无进度，避免误恢复',
      );
    });

    test('有进度时为 true', () {
      final m = PlaybackMemory(segmentId: 'cp01', elapsedSeconds: 120);
      expect(m.hasProgress, isTrue);
    });

    test('进度比例按路段计算', () {
      final m = PlaybackMemory(segmentId: 'cp01', elapsedSeconds: 240);
      expect(m.progressFor('cp01', 480), 0.5);
      expect(m.progressFor('cp02', 480), 0.0, reason: '不同路段应为 0');
    });

    test('累计时长的人类可读表述', () {
      expect(PlaybackMemory(totalWatchSeconds: 45).totalWatchLabel, '45 秒');
      expect(PlaybackMemory(totalWatchSeconds: 600).totalWatchLabel, '10 分钟');
      expect(
        PlaybackMemory(totalWatchSeconds: 5400).totalWatchLabel,
        '1.5 小时',
      );
    });

    test('clearSegment 可清除路段但保留累计时长', () {
      final m = PlaybackMemory(
        segmentId: 'cp01',
        elapsedSeconds: 100,
        totalWatchSeconds: 3600,
      );
      final c = m.copyWith(clearSegment: true);
      expect(c.segmentId, isNull);
      expect(c.totalWatchSeconds, 3600, reason: '累计时长不应被清除');
    });
  });

  group('解锁状态', () {
    test('全解锁时任意线路均可玩', () {
      const u = UnlockState(allUnlocked: true);
      expect(u.isUnlocked('any'), isTrue);
    });

    test('单条解锁只对该线路生效', () {
      const u = UnlockState(unlockedJourneys: {'cd-lhasa'});
      expect(u.isUnlocked('cd-lhasa'), isTrue);
      expect(u.isUnlocked('sh-km'), isFalse);
    });

    test('未校验过需重新拉取', () {
      expect(UnlockState.none.needsRevalidation, isTrue);
    });

    test('7 天内不需重校验', () {
      final u = UnlockState(
        unlockedJourneys: {'x'},
        lastVerifiedAt: DateTime.now().subtract(const Duration(days: 2)),
      );
      expect(u.needsRevalidation, isFalse);
    });

    test('超过 7 天需重校验', () {
      final u = UnlockState(
        unlockedJourneys: {'x'},
        lastVerifiedAt: DateTime.now().subtract(const Duration(days: 8)),
      );
      expect(u.needsRevalidation, isTrue);
    });

    test('⚠️ 空状态合法，不判为异常', () {
      // 新用户未购买任何内容——这是正常状态
      expect(UnlockState.none.validate({'cd-lhasa'}), isEmpty);
      expect(
        const UnlockState(allUnlocked: true).validate({'cd-lhasa'}),
        isEmpty,
      );
    });

    test('⚠️ 解锁记录指向已下架线路时告警', () {
      const u = UnlockState(unlockedJourneys: {'removed-line'});
      final issues = u.validate({'cd-lhasa'});
      expect(issues.length, 1);
      expect(issues.first, contains('removed-line'));
    });

    test('解锁记录有效时不告警', () {
      const u = UnlockState(unlockedJourneys: {'cd-lhasa'});
      expect(u.validate({'cd-lhasa', 'sh-km'}), isEmpty);
    });
  });

  group('持久化控制器', () {
    late InMemoryPreferencesStore store;
    late PreferencesController c;

    setUp(() async {
      store = InMemoryPreferencesStore();
      c = PreferencesController(store);
      await c.load();
    });

    tearDown(() => c.dispose());

    test('初始为默认值且标记已载入', () {
      expect(c.isLoaded, isTrue);
      expect(c.prefs, UserPreferences.defaults);
    });

    test('设置项变更被持久化', () async {
      await c.setQuality(MaterialQuality.saver);
      await c.setEventsEnabled(false);

      final reloaded = await store.load();
      expect(reloaded.quality, MaterialQuality.saver);
      expect(reloaded.eventsEnabled, isFalse);
    });

    test('重复设置同值不触发写入', () async {
      await c.setQuality(MaterialQuality.standard);
      final before = c.prefs;
      await c.setQuality(MaterialQuality.standard);
      expect(identical(c.prefs, before), isTrue, reason: '同值不应重建对象');
    });

    test('播放进度被记录', () async {
      await c.stopAutosave(
        journeyId: 'cd-lhasa',
        segmentId: 'cp01',
        elapsedSeconds: 120,
      );
      final m = c.prefs.memory;
      expect(m.journeyId, 'cd-lhasa');
      expect(m.segmentId, 'cp01');
      expect(m.elapsedSeconds, 120);
      expect(m.watchedSegments, contains('cp01'));
    });

    test('关闭"记住进度"后不记录', () async {
      await c.setRememberProgress(false);
      await c.stopAutosave(
        journeyId: 'cd-lhasa',
        segmentId: 'cp01',
        elapsedSeconds: 120,
      );
      expect(c.prefs.memory.segmentId, isNull);
    });

    test('累计时长单调不减且单次增量受限', () async {
      await c.stopAutosave(
        journeyId: 'j',
        segmentId: 'cp01',
        elapsedSeconds: 10,
      );
      final t1 = c.prefs.memory.totalWatchSeconds;
      expect(t1, greaterThanOrEqualTo(0));

      // 跳变到 9999s，单次增量应被 clamp 到 30s
      await c.stopAutosave(
        journeyId: 'j',
        segmentId: 'cp01',
        elapsedSeconds: 9999,
      );
      final t2 = c.prefs.memory.totalWatchSeconds;
      expect(t2 - t1, lessThanOrEqualTo(30.0));
    });

    test('已观看路段集合去重', () async {
      for (var i = 0; i < 3; i++) {
        await c.stopAutosave(
          journeyId: 'j',
          segmentId: 'cp01',
          elapsedSeconds: 10.0 * (i + 1),
        );
      }
      expect(c.prefs.memory.watchedSegments, {'cp01'});
    });

    test('切换路段后累计时长不跳变', () async {
      await c.stopAutosave(journeyId: 'j', segmentId: 'cp01', elapsedSeconds: 200);
      final before = c.prefs.memory.totalWatchSeconds;

      // 跳到下一段起点，elapsedSeconds 变小（段内计时重置）
      await c.stopAutosave(journeyId: 'j', segmentId: 'cp02', elapsedSeconds: 5);
      final after = c.prefs.memory.totalWatchSeconds;
      expect(after, greaterThanOrEqualTo(before), reason: '切段不应使累计减少');
    });

    test('清除进度', () async {
      await c.stopAutosave(journeyId: 'j', segmentId: 'cp01', elapsedSeconds: 100);
      await c.clearProgress();
      expect(c.prefs.memory, PlaybackMemory.empty);
    });

    test('恢复全部默认', () async {
      await c.setQuality(MaterialQuality.high);
      await c.syncUnlocks(unlocked: {'x'}, allUnlocked: true);
      await c.resetAll();
      expect(c.prefs, UserPreferences.defaults);
      expect(c.unlocks.unlockedJourneys, isEmpty);
    });

    test('syncUnlocks 刷新校验时间戳', () async {
      expect(c.unlocks.needsRevalidation, isTrue);
      await c.syncUnlocks(unlocked: {'a', 'b'}, allUnlocked: false);
      expect(c.unlocks.unlockedJourneys, {'a', 'b'});
      expect(c.unlocks.needsRevalidation, isFalse);
    });

    test('⚠️ 载入时剔除指向已下架线路的解锁记录', () async {
      final badStore = _CorruptStore();
      final c2 = PreferencesController(badStore);
      await c2.load(knownJourneyIds: {'cd-lhasa'});
      expect(c2.unlocks.unlockedJourneys, {'cd-lhasa'},
          reason: '已下架的线路应被剔除，合法记录应保留');
      expect(c2.unlocks.unlockedJourneys.contains('ghost-line'), isFalse);
      c2.dispose();
    });

    test('applyTo 引擎：省电档应降级引擎', () {
      final engine = JourneyEngine(vsync: _FakeVsync());
      expect(engine.qualityLevel, RenderQuality.full);

      c.setForceSaver(true);
      c.applyTo(engine);
      expect(engine.qualityLevel, RenderQuality.reduced);
      engine.dispose();
    });
  });

  group('设置页文案', () {
    test('三个质量档位都有标签与说明', () {
      for (final q in MaterialQuality.values) {
        expect(q.label.isNotEmpty, isTrue);
        expect(q.description.isNotEmpty, isTrue);
      }
    });
  });
}

/// 模拟磁盘上被损坏的解锁数据
class _CorruptStore implements PreferencesStore {
  @override
  Future<UserPreferences> load() async => UserPreferences.defaults;

  @override
  Future<void> save(UserPreferences prefs) async {}

  @override
  Future<UnlockState> loadUnlocks() async =>
      const UnlockState(unlockedJourneys: {'cd-lhasa', 'ghost-line'});

  @override
  Future<void> saveUnlocks(UnlockState state) async {}

  @override
  Future<void> clear() async {}
}