// 哐当哐当 · 段落切换单元测试
//
// ⚠️ 每个用例名都对应一条硬约束——
//    这些约束做错时视觉上"只是有点怪"，极易漏掉。

import 'package:flutter_test/flutter_test.dart';

import 'package:kuangdang/core/engine/segment_transition.dart';
import 'package:kuangdang/core/journey/segment.dart';
import 'package:kuangdang/core/journey/journey.dart';

Segment _seg(String id, int minutes) => Segment(
      id: id,
      name: id,
      durationMinutes: minutes,
      baseSpeed: 1.0,
      layers: const {},
    );

void main() {
  group('约束 3：单段线路必须优雅跳过', () {
    test('单段线路不会触发切换', () {
      final c = SegmentTransitionController.manual(
        segments: [_seg('cp01', 1)], // 1 分钟
        spec: const TransitionSpec(durationSeconds: 2),
      );
      expect(c.canTransition, isFalse);

      // 推进远超段长
      c.tickForTest(120);
      expect(c.index, 0);
      expect(c.state.isTransitioning, isFalse,
          reason: '切到自己不算过渡，否则每段时长会卡一次');
    });

    test('单段线路的手动跳转也是空操作', () {
      final c = SegmentTransitionController.manual(
        segments: [_seg('cp01', 1)],
        spec: const TransitionSpec(durationSeconds: 2),
      );
      c.next();
      expect(c.index, 0);
      expect(c.state.isTransitioning, isFalse);
    });
  });

  group('约束 1：旧段在过渡期间必须继续滚动', () {
    test('过渡中旧段时间持续推进，不冻结不清零', () {
      final c = SegmentTransitionController.manual(
        segments: [_seg('cp01', 1), _seg('cp02', 1)],
        spec: const TransitionSpec(durationSeconds: 2),
      );
      c.tickForTest(60); // 到达 cp01 末尾，触发过渡

      final s1 = c.state;
      expect(s1.isTransitioning, isTrue);
      final prev1 = s1.previousSeconds;

      c.tickForTest(0.5);
      final s2 = c.state;
      expect(s2.previousSeconds, greaterThan(prev1),
          reason: '旧段时间必须继续走，否则画面会"卡住再跳"');
    });

    test('旧段从段末位置继续，不回到 0 秒', () {
      final c = SegmentTransitionController.manual(
        segments: [_seg('cp01', 1), _seg('cp02', 1)],
        spec: const TransitionSpec(durationSeconds: 2),
      );
      c.tickForTest(60);
      // G9：切换瞬间旧段停在段末（60s），而不是跳回 0s
      expect(c.state.previousSeconds, closeTo(60, 1e-6),
          reason: '旧段应从段末继续滚动，不得回到开头');
      c.tickForTest(0.5);
      expect(c.state.previousSeconds, closeTo(60.5, 1e-6),
          reason: '过渡期间旧段持续向前滚动');
    });
  });

  group('约束 2：新段从自身时间 0 起算', () {
    test('切段后新段局部时间归零', () {
      final c = SegmentTransitionController.manual(
        segments: [_seg('cp01', 1), _seg('cp02', 1)],
        spec: const TransitionSpec(durationSeconds: 2),
      );
      // ⚠️ tickForTest 是一次性大跨度推进，边界只切一次。
      //    真实场景每帧 ~16ms，需分步推进才能走到 15s。
      for (var i = 0; i < 75 * 60; i++) {
        c.tickForTest(1 / 60);
      }
      expect(c.index, 1);
      expect(c.state.localSeconds, closeTo(15, 0.02),
          reason: '新段从切换时刻起算自己的局部时间');
    });

    test('新旧两段时间各自独立推进', () {
      final c = SegmentTransitionController.manual(
        segments: [_seg('cp01', 1), _seg('cp02', 1)],
        spec: const TransitionSpec(durationSeconds: 4), // 长过渡便于观测
      );
      // 推进到刚进入过渡
      for (var i = 0; i < 62 * 60; i++) {
        c.tickForTest(1 / 60);
        if (c.state.isTransitioning) break;
      }
      // 再走 1.0s 到过渡中段
      final startPrev = c.state.previousSeconds;
      for (var i = 0; i < 60; i++) {
        c.tickForTest(1 / 60);
      }
      final a = c.state;
      final localA = a.localSeconds;
      final prevA = a.previousSeconds;
      expect(prevA, closeTo(startPrev + 1.0, 0.04),
          reason: '旧段从段末继续前进');
      expect(localA, closeTo(1.0, 0.04), reason: '新段从 0 起算');

      // 再走 0.5s，两者都应 +0.5（但**不能**用同一个变量驱动）
      for (var i = 0; i < 30; i++) {
        c.tickForTest(1 / 60);
      }
      final b = c.state;
      expect(b.localSeconds - localA, closeTo(0.5, 0.02), reason: '新段继续走');
      expect(b.previousSeconds - prevA, closeTo(0.5, 0.02), reason: '旧段也继续走');
    });
  });

  group('约束 4：过渡不可被暂停打断', () {
    test('暂停时过渡进度冻结，但不被重置', () {
      final c = SegmentTransitionController.manual(
        segments: [_seg('cp01', 1), _seg('cp02', 1)],
        spec: const TransitionSpec(durationSeconds: 2),
      );
      c.tickForTest(60.5);
      final before = c.state.progress;

      // 暂停：多次 tick 不应推进
      for (var i = 0; i < 10; i++) {
        c.tick(999, paused: true);
      }
      expect(c.state.progress, closeTo(before, 1e-9),
          reason: '暂停时进度冻结');
      expect(c.state.isTransitioning, isTrue,
          reason: '暂停不应让过渡卡在半途消失');
    });

    test('恢复后过渡继续推进', () {
      final c = SegmentTransitionController.manual(
        segments: [_seg('cp01', 1), _seg('cp02', 1)],
        spec: const TransitionSpec(durationSeconds: 2),
      );
      c.tickForTest(60.5);
      c.tick(0, paused: true);
      c.tickForTest(0.5);
      expect(c.state.progress, greaterThan(0));
    });
  });

  group('透明度与曲线', () {
    test('过渡起点新段透明、旧段不透明', () {
      final c = SegmentTransitionController.manual(
        segments: [_seg('cp01', 1), _seg('cp02', 1)],
        spec: const TransitionSpec(durationSeconds: 2),
      );
      c.tickForTest(60.0);
      final s = c.state;
      expect(s.currentOpacity, 0.0);
      expect(s.previousOpacity, 1.0);
    });

    test('过渡终点新段不透明、旧段透明', () {
      final c = SegmentTransitionController.manual(
        segments: [_seg('cp01', 1), _seg('cp02', 1)],
        spec: const TransitionSpec(durationSeconds: 2),
      );
      for (var i = 0; i < 63 * 60; i++) {
        c.tickForTest(1 / 60);
      }
      final s = c.state;
      expect(s.currentOpacity, 1.0);
      expect(s.previousOpacity, 0.0);
      expect(s.isTransitioning, isFalse);
    });

    test('透明度之和恒为 1（无重叠空洞也无过曝）', () {
      final c = SegmentTransitionController.manual(
        segments: [_seg('cp01', 1), _seg('cp02', 1)],
        spec: const TransitionSpec(durationSeconds: 2),
      );
      c.tickForTest(60.0);
      for (var i = 0; i < 40; i++) {
        c.tickForTest(0.05);
        final s = c.state;
        expect(s.currentOpacity + s.previousOpacity, closeTo(1.0, 1e-9));
      }
    });

    test('smoothstep 曲线：两端慢中间快', () {
      expect(transitionCurve(0.0), 0.0);
      expect(transitionCurve(1.0), 1.0);
      expect(transitionCurve(0.5), 0.5, reason: '对称曲线中点仍是 0.5');
      // 0.25 处应小于线性值 0.25 —— 两端慢
      expect(transitionCurve(0.25), lessThan(0.25));
      // 0.75 处应大于线性值 0.75 —— 两端慢
      expect(transitionCurve(0.75), greaterThan(0.75));
    });

    test('曲线单调递增', () {
      var prev = -1.0;
      for (var i = 0; i <= 100; i++) {
        final v = transitionCurve(i / 100);
        expect(v, greaterThanOrEqualTo(prev));
        prev = v;
      }
    });

    test('曲线在区间外被钳制', () {
      expect(transitionCurve(-1), 0.0);
      expect(transitionCurve(2), 1.0);
    });
  });

  group('循环播放', () {
    test('末段结束后回到首段', () {
      final c = SegmentTransitionController.manual(
        segments: [_seg('cp01', 1), _seg('cp02', 1), _seg('cp03', 1)],
        spec: const TransitionSpec(durationSeconds: 2),
      );
      // cp01 → cp02
      c.tickForTest(60);
      expect(c.index, 1);
      c.tickForTest(62.5); // 等过渡结束
      // cp02 → cp03
      c.tickForTest(60);
      expect(c.index, 2);
      c.tickForTest(62.5);
      // cp03 → 回到 cp01
      c.tickForTest(60);
      expect(c.index, 0, reason: '末段后应循环回首段');
    });

    test('手动 previous 可向前绕回', () {
      final c = SegmentTransitionController.manual(
        segments: [_seg('a', 1), _seg('b', 1), _seg('c', 1)],
        spec: const TransitionSpec(durationSeconds: 1),
      );
      c.previous_();
      expect(c.index, 2, reason: '第 0 段的前一段应是最后一段');
    });

    test('跳段索引越界安全', () {
      final c = SegmentTransitionController.manual(
        segments: [_seg('a', 1), _seg('b', 1)],
        spec: const TransitionSpec(durationSeconds: 1),
      );
      c.jumpTo(99);
      expect(c.index, 1, reason: '越界索引应被取模而非崩溃');
      c.jumpTo(-5);
      expect(c.index, 1, reason: '-5 对 2 段取模后仍落在索引 1');
      c.jumpTo(0);
      expect(c.index, 0);
    });
  });

  group('过渡中不重复触发', () {
    test('过渡进行中不会再次切段', () {
      final c = SegmentTransitionController.manual(
        segments: [_seg('cp01', 1), _seg('cp02', 1)],
        spec: const TransitionSpec(durationSeconds: 5), // 长过渡
      );
      c.tickForTest(60); // 触发过渡
      expect(c.index, 1);
      // 过渡期间大量推进，不应连锁切段
      for (var i = 0; i < 20; i++) {
        c.tickForTest(0.1);
      }
      expect(c.index, 1);
      expect(c.state.isTransitioning, isTrue);
    });
  });
}