// G5：每路段独立进度、完播状态与旧数据迁移

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:kuangdang/core/storage/preferences.dart';
import 'package:kuangdang/core/storage/preferences_controller.dart';
import 'package:kuangdang/core/storage/preferences_store.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('SegmentProgress 模型', () {
    test('状态标签', () {
      expect(SegmentWatchStatus.unseen.label, '未看');
      expect(SegmentWatchStatus.watching.label, '观看中');
      expect(SegmentWatchStatus.completed.label, '已看');
    });

    test('完成后进度恒为 100%', () {
      const p = SegmentProgress(elapsedSeconds: 10, completed: true);
      expect(p.progressFraction(480), 1.0);
    });

    test('进度比例按路段总长折算并钳制', () {
      const p = SegmentProgress(elapsedSeconds: 240);
      expect(p.progressFraction(480), closeTo(0.5, 1e-9));
      expect(p.progressFraction(0), 0.0);
      expect(const SegmentProgress(elapsedSeconds: 9999).progressFraction(480),
          1.0);
    });

    test('JSON 往返与损坏字段降级', () {
      const p = SegmentProgress(elapsedSeconds: 123.5, completed: true);
      final restored = SegmentProgress.fromJson(p.toJson());
      expect(restored, p);

      expect(SegmentProgress.fromJson(null), SegmentProgress.empty);
      expect(
        SegmentProgress.fromJson({'elapsed': 'bad', 'completed': 1}),
        SegmentProgress.empty,
      );
    });
  });

  group('PlaybackMemory 状态查询', () {
    test('未看 / 观看中 / 已看', () {
      const m = PlaybackMemory(
        segmentProgress: {
          'j/cp01': SegmentProgress(elapsedSeconds: 120),
          'j/cp02': SegmentProgress(elapsedSeconds: 720, completed: true),
        },
      );
      expect(m.statusFor('j', 'cp01'), SegmentWatchStatus.watching);
      expect(m.statusFor('j', 'cp02'), SegmentWatchStatus.completed);
      expect(m.statusFor('j', 'cp03'), SegmentWatchStatus.unseen);
      expect(m.statusFor('other', 'cp01'), SegmentWatchStatus.unseen);
    });

    test('progressFractionFor 与 completedCountFor', () {
      const m = PlaybackMemory(
        segmentProgress: {
          'j/cp01': SegmentProgress(elapsedSeconds: 240),
          'j/cp02': SegmentProgress(elapsedSeconds: 720, completed: true),
          'j/cp03': SegmentProgress(elapsedSeconds: 120),
        },
      );
      expect(m.progressFractionFor('j', 'cp01', 480), closeTo(0.5, 1e-9));
      expect(m.progressFractionFor('j', 'cp02', 720), 1.0);
      expect(m.progressFractionFor('j', 'cp04', 480), 0.0);
      expect(m.completedCountFor('j'), 1);
      expect(m.completedCountFor('other'), 0);
    });

    test('JSON 编解码损坏时安全降级', () {
      const map = {
        'j/cp01': SegmentProgress(elapsedSeconds: 90),
        'j/cp02': SegmentProgress(elapsedSeconds: 720, completed: true),
      };
      final restored =
          PlaybackMemory.decodeProgressMap(PlaybackMemory.encodeProgressMap(map));
      expect(restored, map);
      expect(PlaybackMemory.decodeProgressMap('not-json'), isEmpty);
      expect(PlaybackMemory.decodeProgressMap(null), isEmpty);
    });
  });

  group('控制器记录独立进度', () {
    late InMemoryPreferencesStore store;
    late PreferencesController c;

    setUp(() async {
      store = InMemoryPreferencesStore();
      c = PreferencesController(store);
      await c.load();
    });

    tearDown(() => c.dispose());

    test('不同路段互不覆盖', () async {
      await c.stopAutosave(
        journeyId: 'j',
        segmentId: 'cp01',
        segmentDurationSeconds: 480,
        elapsedSeconds: 120,
      );
      await c.stopAutosave(
        journeyId: 'j',
        segmentId: 'cp02',
        segmentDurationSeconds: 720,
        elapsedSeconds: 300,
      );

      final m = c.prefs.memory;
      expect(m.progressOf('j', 'cp01')!.elapsedSeconds, 120);
      expect(m.progressOf('j', 'cp02')!.elapsedSeconds, 300);
      expect(m.statusFor('j', 'cp01'), SegmentWatchStatus.watching);
      expect(m.statusFor('j', 'cp02'), SegmentWatchStatus.watching);
    });

    test('不同线路的同名路段互不干扰', () async {
      await c.stopAutosave(
        journeyId: 'j1',
        segmentId: 'cp01',
        segmentDurationSeconds: 480,
        elapsedSeconds: 100,
      );
      await c.stopAutosave(
        journeyId: 'j2',
        segmentId: 'cp01',
        segmentDurationSeconds: 480,
        elapsedSeconds: 400,
      );
      expect(c.prefs.memory.progressOf('j1', 'cp01')!.elapsedSeconds, 100);
      expect(c.prefs.memory.progressOf('j2', 'cp01')!.elapsedSeconds, 400);
    });

    test('达到 97% 判定完播，重看不会退回观看中', () async {
      // 720s 的 97% = 698.4s
      await c.stopAutosave(
        journeyId: 'j',
        segmentId: 'cp02',
        segmentDurationSeconds: 720,
        elapsedSeconds: 690,
      );
      expect(c.prefs.memory.statusFor('j', 'cp02'),
          SegmentWatchStatus.watching);

      await c.stopAutosave(
        journeyId: 'j',
        segmentId: 'cp02',
        segmentDurationSeconds: 720,
        elapsedSeconds: 700,
      );
      expect(c.prefs.memory.statusFor('j', 'cp02'),
          SegmentWatchStatus.completed);
      expect(c.prefs.memory.progressFractionFor('j', 'cp02', 720), 1.0);

      // 重看 10 秒后退出：仍保持已看
      await c.stopAutosave(
        journeyId: 'j',
        segmentId: 'cp02',
        segmentDurationSeconds: 720,
        elapsedSeconds: 10,
      );
      expect(c.prefs.memory.statusFor('j', 'cp02'),
          SegmentWatchStatus.completed);
      expect(c.prefs.memory.completedCountFor('j'), 1);
    });

    test('不足 5 秒不创建进度，也不改写已有进度', () async {
      await c.stopAutosave(
        journeyId: 'j',
        segmentId: 'cp01',
        segmentDurationSeconds: 480,
        elapsedSeconds: 120,
      );
      // 新路段点开即退
      await c.stopAutosave(
        journeyId: 'j',
        segmentId: 'cp03',
        segmentDurationSeconds: 600,
        elapsedSeconds: 3,
      );
      expect(c.prefs.memory.statusFor('j', 'cp03'), SegmentWatchStatus.unseen);
      expect(c.prefs.memory.progressOf('j', 'cp03'), isNull,
          reason: '不足 5 秒不应生成独立进度记录');

      // 已有进度路段重新打开后 3 秒退出，不冲回 0
      await c.stopAutosave(
        journeyId: 'j',
        segmentId: 'cp01',
        segmentDurationSeconds: 480,
        elapsedSeconds: 3,
      );
      expect(c.prefs.memory.progressOf('j', 'cp01')!.elapsedSeconds, 120);
    });

    test('清除进度会清空独立进度', () async {
      await c.stopAutosave(
        journeyId: 'j',
        segmentId: 'cp01',
        segmentDurationSeconds: 480,
        elapsedSeconds: 120,
      );
      await c.clearProgress();
      expect(c.prefs.memory.segmentProgress, isEmpty);
      expect(c.prefs.memory.statusFor('j', 'cp01'), SegmentWatchStatus.unseen);
    });
  });

  group('存储格式与旧数据迁移', () {
    test('新版独立进度可保存并读回', () async {
      SharedPreferences.setMockInitialValues({});
      final store = SharedPreferencesStore();
      final prefs = UserPreferences(
        memory: const PlaybackMemory(
          journeyId: 'j',
          segmentId: 'cp02',
          elapsedSeconds: 300,
          watchedSegments: {'cp01', 'cp02'},
          totalWatchSeconds: 900,
          segmentProgress: {
            'j/cp01': SegmentProgress(elapsedSeconds: 120),
            'j/cp02': SegmentProgress(elapsedSeconds: 300),
            'j/cp03': SegmentProgress(elapsedSeconds: 660, completed: true),
          },
        ),
      );
      await store.save(prefs);

      final loaded = await store.load();
      expect(loaded.memory.segmentProgress.length, 3);
      expect(loaded.memory.progressOf('j', 'cp01')!.elapsedSeconds, 120);
      expect(loaded.memory.progressOf('j', 'cp02')!.elapsedSeconds, 300);
      expect(loaded.memory.statusFor('j', 'cp03'),
          SegmentWatchStatus.completed);
    });

    test('旧版单路段进度与看过路段自动迁移', () async {
      SharedPreferences.setMockInitialValues({
        'remember_progress': true,
        'last_journey_id': 'chengdu-lhasa',
        'last_segment_id': 'cp02',
        'last_elapsed': 240.0,
        'watched_segments': ['cp01', 'cp02'],
        'total_watch_seconds': 900.0,
      });

      final loaded = await SharedPreferencesStore().load();
      final m = loaded.memory;
      expect(m.segmentId, 'cp02');
      expect(m.elapsedSeconds, 240);
      expect(m.segmentProgress.length, 2);
      expect(m.progressOf('chengdu-lhasa', 'cp02')!.elapsedSeconds, 240);
      expect(m.statusFor('chengdu-lhasa', 'cp02'),
          SegmentWatchStatus.watching);
      expect(m.statusFor('chengdu-lhasa', 'cp01'),
          SegmentWatchStatus.watching,
          reason: '旧版看过的路段不能丢，且不编造秒数');
      expect(m.progressOf('chengdu-lhasa', 'cp01')!.elapsedSeconds, 0);
      expect(m.statusFor('chengdu-lhasa', 'cp03'), SegmentWatchStatus.unseen);
      expect(m.totalWatchSeconds, 900);
    });

    test('新格式损坏时回退旧字段，进度不丢失', () async {
      SharedPreferences.setMockInitialValues({
        'remember_progress': true,
        'last_journey_id': 'j',
        'last_segment_id': 'cp01',
        'last_elapsed': 150.0,
        'watched_segments': ['cp01'],
        'segment_progress_v1': '{broken-json',
      });

      final loaded = await SharedPreferencesStore().load();
      expect(loaded.memory.progressOf('j', 'cp01')!.elapsedSeconds, 150);
      expect(loaded.memory.statusFor('j', 'cp01'),
          SegmentWatchStatus.watching);
    });

    test('关闭记住进度后保存会移除新格式键', () async {
      SharedPreferences.setMockInitialValues({
        'segment_progress_v1': '{"j/cp01":{"elapsed":100.0,"completed":false}}',
      });
      final store = SharedPreferencesStore();
      await store.save(
        const UserPreferences(
          rememberProgress: false,
          memory: PlaybackMemory(
            segmentProgress: {
              'j/cp01': SegmentProgress(elapsedSeconds: 100),
            },
          ),
        ),
      );
      final p = await SharedPreferences.getInstance();
      expect(p.getString('segment_progress_v1'), isNull);
    });
  });
}
