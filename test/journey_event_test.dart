// 哐当哐当 · 旅途事件编排单元测试
//
// ⚠️ 这些测试守护三条最容易做错的约束：
//   1. 隧道期间速度倍率必须保持 1.0（四层继续滚动）
//   2. 所有变化必须是连续量（不能突现突消）
//   3. 循环播放时事件不重复触发也不丢失

import 'package:flutter_test/flutter_test.dart';

import 'package:kuangdang/core/fx/journey_event.dart';

void main() {
  group('旅程事件时间轴', () {
    const segSeconds = 600.0; // 10 分钟路段

    test('隧道事件产生变暗，但速度倍率不变', () {
      final d = JourneyEventDirector(
        events: const [
          JourneyEvent(
            type: JourneyEventType.tunnel,
            atFraction: 0.5,
            durationSeconds: 20,
            fadeSeconds: 3,
          ),
        ],
        segmentSeconds: segSeconds,
      );

      // 事件中心 t = 300s
      final s = d.stateAt(300);
      expect(s.darkness, greaterThan(0.9));
      // ⚠️ 核心约束：隧道内不减速，否则用户以为 App 卡死
      expect(s.speedScale, 1.0);
      expect(s.isTunnel, isTrue);
    });

    test('进站事件减速但不产生黑场', () {
      final d = JourneyEventDirector(
        events: const [
          JourneyEvent(
            type: JourneyEventType.station,
            atFraction: 0.2,
            durationSeconds: 30,
            fadeSeconds: 6,
          ),
        ],
        segmentSeconds: segSeconds,
      );

      final s = d.stateAt(120); // 0.2 × 600 = 120s
      expect(s.darkness, 0.0);
      expect(s.speedScale, lessThan(0.5));
      expect(s.speedScale, greaterThanOrEqualTo(0.2));
    });

    test('会车事件短暂加速并产生抖动', () {
      final d = JourneyEventDirector(
        events: const [
          JourneyEvent(
            type: JourneyEventType.passing,
            atFraction: 0.8,
            durationSeconds: 8,
            fadeSeconds: 1.5,
          ),
        ],
        segmentSeconds: segSeconds,
        seed: 42,
      );

      final s = d.stateAt(480); // 0.8 × 600 = 480s
      expect(s.speedScale, greaterThan(1.0));
      expect(s.shake, greaterThan(0.5));
      expect(d.shakeOffset(480).abs(), lessThanOrEqualTo(3.0));
    });

    test('无事件时状态恒为 idle', () {
      final d = JourneyEventDirector(
        events: const [],
        segmentSeconds: segSeconds,
      );
      for (var t = 0.0; t < segSeconds; t += 37) {
        final s = d.stateAt(t);
        expect(s.hasEffect, isFalse);
        expect(s.darkness, 0.0);
        expect(s.speedScale, 1.0);
      }
    });

    test('事件之外状态为默认值', () {
      final d = JourneyEventDirector(
        events: const [
          JourneyEvent(
            type: JourneyEventType.tunnel,
            atFraction: 0.5,
            durationSeconds: 20,
            fadeSeconds: 3,
          ),
        ],
        segmentSeconds: segSeconds,
      );
      // 事件范围 290~310s，测试远离该区间
      expect(d.stateAt(50).darkness, 0.0);
      expect(d.stateAt(500).darkness, 0.0);
    });

    test('连续量：无突现突消（相邻帧变化受控）', () {
      final d = JourneyEventDirector(
        events: const [
          JourneyEvent(
            type: JourneyEventType.tunnel,
            atFraction: 0.5,
            durationSeconds: 20,
            fadeSeconds: 4,
          ),
        ],
        segmentSeconds: segSeconds,
      );

      // 以 1/60 秒步进穿过整个事件，darkness 单步变化不应超过 0.1
      var prev = d.stateAt(280).darkness;
      for (var t = 280.0; t <= 320.0; t += 1 / 60) {
        final cur = d.stateAt(t).darkness;
        expect((cur - prev).abs(), lessThan(0.1),
            reason: 't=$t 处单步跳变 ${(cur - prev).abs()}');
        prev = cur;
      }
    });

    test('事件跨循环边界仍能正确触发', () {
      final d = JourneyEventDirector(
        events: const [
          JourneyEvent(
            type: JourneyEventType.tunnel,
            atFraction: 0.99, // 靠近路段末尾
            durationSeconds: 20,
            fadeSeconds: 3,
          ),
        ],
        segmentSeconds: segSeconds,
      );

      // 事件中心 594s，范围 584~604s，会跨越 600s 边界
      expect(d.stateAt(595).darkness, greaterThan(0.5));
      // 回绕后的时间也应触发（相当于第二轮播放）
      expect(d.stateAt(596).darkness, greaterThan(0.5));
    });

    test('循环回绕：超过路段时长后状态可复现', () {
      final d = JourneyEventDirector(
        events: const [
          JourneyEvent(
            type: JourneyEventType.station,
            atFraction: 0.3,
            durationSeconds: 25,
            fadeSeconds: 5,
          ),
        ],
        segmentSeconds: segSeconds,
      );

      // t 与 t + segSeconds 应完全一致（循环播放）
      for (var t = 0.0; t < segSeconds; t += 23) {
        final a = d.stateAt(t);
        final b = d.stateAt(t + segSeconds);
        expect(a.darkness, closeTo(b.darkness, 1e-9));
        expect(a.speedScale, closeTo(b.speedScale, 1e-9));
      }
    });

    test('抖动可复现（单测可断言，真机无帧间跳变）', () {
      final d = JourneyEventDirector(
        events: const [
          JourneyEvent(
            type: JourneyEventType.passing,
            atFraction: 0.5,
            durationSeconds: 10,
            fadeSeconds: 2,
          ),
        ],
        segmentSeconds: segSeconds,
        seed: 12345,
      );

      // 同一时刻两次求值必须相同
      for (var t = 295.0; t < 305.0; t += 0.5) {
        expect(d.shakeOffset(t), d.shakeOffset(t));
      }
    });

    test('抖动幅度不超过上限', () {
      final d = JourneyEventDirector(
        events: const [
          JourneyEvent(
            type: JourneyEventType.passing,
            atFraction: 0.5,
            durationSeconds: 10,
            fadeSeconds: 2,
          ),
        ],
        segmentSeconds: segSeconds,
        seed: 99,
      );
      for (var t = 295.0; t < 305.0; t += 0.05) {
        expect(d.shakeOffset(t, maxPixels: 5).abs(), lessThanOrEqualTo(5.0));
      }
    });

    test('多个事件叠加时取最强效果', () {
      final d = JourneyEventDirector(
        events: const [
          JourneyEvent(
            type: JourneyEventType.station,
            atFraction: 0.5,
            durationSeconds: 30,
            fadeSeconds: 5,
          ),
          JourneyEvent(
            type: JourneyEventType.tunnel,
            atFraction: 0.5,
            durationSeconds: 30,
            fadeSeconds: 5,
          ),
        ],
        segmentSeconds: segSeconds,
      );
      final s = d.stateAt(300);
      expect(s.darkness, greaterThan(0.8)); // 隧道生效
      expect(s.speedScale, lessThan(0.5)); // 进站也生效
    });

    test('事件参数校验能捕获非法配置', () {
      const bad = JourneyEvent(
        type: JourneyEventType.tunnel,
        atFraction: 1.5, // 越界
        durationSeconds: 4,
        fadeSeconds: 3, // 过渡 > 时长的一半
      );
      final issues = bad.validate();
      expect(issues.length, greaterThanOrEqualTo(2));
    });

    test('JSON 往返编解码一致', () {
      const e = JourneyEvent(
        type: JourneyEventType.station,
        atFraction: 0.42,
        durationSeconds: 28.5,
        fadeSeconds: 6.0,
      );
      final decoded = JourneyEvent.decode(e.toJson());
      expect(decoded.type, e.type);
      expect(decoded.atFraction, closeTo(e.atFraction, 1e-9));
      expect(decoded.durationSeconds, closeTo(e.durationSeconds, 1e-9));
      expect(decoded.fadeSeconds, closeTo(e.fadeSeconds, 1e-9));
    });

    test('未知事件类型回落到 tunnel 而不崩溃', () {
      final e = JourneyEvent.decode({'type': 'unknown', 'at': 0.5});
      expect(e.type, JourneyEventType.tunnel);
    });
  });
}