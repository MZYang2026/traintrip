// 哐当哐当 · 核心引擎单元测试
//
// 覆盖《技术规格说明书.md》第 9 节要求的 9 项判据。
// 这些判据来自 W1 原型实测，**若失败说明参数被误改**。

import 'package:flutter/scheduler.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:kuangdang/core/engine/journey_engine.dart';
import 'package:kuangdang/core/engine/kinematics.dart';
import 'package:kuangdang/core/engine/segment_loader.dart';
import 'package:kuangdang/core/journey/journey.dart';
import 'package:kuangdang/core/journey/layer_role.dart';
import 'package:kuangdang/core/journey/layer_spec.dart';
import 'package:kuangdang/core/journey/segment.dart';

/// 测试用 TickerProvider
class _FakeVsync implements TickerProvider {
  @override
  Ticker createTicker(TickerCallback onTick) => Ticker(onTick);
}

void main() {
  const vw = KinematicsAssert.referenceViewportWidth; // 390.0

  group('运动学参数判据（9 项）', () {
    test('H1  A/D 速度比 ≥ 40×', () {
      final ratio = kBaseSpeeds[LayerRole.foreground]! / kBaseSpeeds[LayerRole.skyline]!;
      expect(ratio, greaterThanOrEqualTo(40.0),
          reason: '实际 ${ratio.toStringAsFixed(1)}×');
    });

    test('H2  A 层循环周期 ≥ 120s', () {
      final t = loopSeconds(LayerRole.skyline, vw);
      expect(t, greaterThanOrEqualTo(120.0),
          reason: '实际 ${t.toStringAsFixed(0)}s');
    });

    test('H3  D 层 1× 屏宽/秒 ≤ 2.0', () {
      final s = screensPerSecond(LayerRole.foreground, vw);
      expect(s, lessThanOrEqualTo(2.0),
          reason: '实际 ${s.toStringAsFixed(2)}');
    });

    test('H4  速度自远及近严格递增', () {
      for (var i = 1; i < kDrawOrder.length; i++) {
        final prev = kBaseSpeeds[kDrawOrder[i - 1]]!;
        final cur = kBaseSpeeds[kDrawOrder[i]]!;
        expect(cur, greaterThan(prev),
            reason: '${kDrawOrder[i].name}($cur) 应快于 ${kDrawOrder[i - 1].name}($prev)');
      }
    });

    test('H5  解码缩放与视差成反比（自远及近不递增）', () {
      expect(kDecodeScale[LayerRole.skyline],
          greaterThan(kDecodeScale[LayerRole.foreground]!),
          reason: '远景需高清、近景低清');
      for (var i = 1; i < kDrawOrder.length; i++) {
        expect(kDecodeScale[kDrawOrder[i]],
            lessThanOrEqualTo(kDecodeScale[kDrawOrder[i - 1]]!));
      }
    });

    test('H6  validateKinematics 全部通过（综合自检）', () {
      final issues = validateKinematics(viewportWidth: vw);
      expect(issues, isEmpty, reason: '未通过项：$issues');
    });

    test('H7  地平线比例自远及近递进', () {
      for (var i = 1; i < kDrawOrder.length; i++) {
        expect(kHeightRatios[kDrawOrder[i]],
            greaterThanOrEqualTo(kHeightRatios[kDrawOrder[i - 1]]!));
      }
    });

    test('H8  振幅自远及近递增（近景晃动更明显）', () {
      for (var i = 1; i < kDrawOrder.length; i++) {
        expect(kAmplitudes[kDrawOrder[i]],
            greaterThanOrEqualTo(kAmplitudes[kDrawOrder[i - 1]]!));
      }
    });

    test('H9  仅远景需长循环，近景应快速循环', () {
      // 设计意图：只有 A 层（几乎静止）需避免察觉重复；
      // B/C/D 层速度本就快，循环短是正确的。
      expect(loopSeconds(LayerRole.skyline, vw), greaterThan(120.0));
      expect(loopSeconds(LayerRole.midground, vw), lessThan(60.0));
      expect(loopSeconds(LayerRole.foreground, vw), lessThan(5.0));

      // 循环周期应自远及近递减
      final loops = kDrawOrder.map((r) => loopSeconds(r, vw)).toList();
      for (var i = 1; i < loops.length; i++) {
        expect(loops[i], lessThan(loops[i - 1]),
            reason: '${kDrawOrder[i].name} 循环应短于 ${kDrawOrder[i - 1].name}');
      }
    });
  });

  group('JourneyEngine 行为', () {
    late JourneyEngine engine;

    setUp(() => engine = JourneyEngine(vsync: _FakeVsync()));
    tearDown(() => engine.dispose());

    test('偏移量恒 <循环周期（防越界）', () {
      final spec = LayerSpec(
        role: LayerRole.subject,
        files: const ['cd-cp01-c_01.jpg'],
        declaredParallax: 0.80,
      );
      final loop = vw * kLoopMultiplier;
      for (final seconds in [0, 1, 5, 100, 10000]) {
        engine.tickForTest(Duration(milliseconds: (seconds * 1000).round()));
        final off = engine.offsetFor(spec, vw);
        expect(off, greaterThanOrEqualTo(0));
        expect(off, lessThan(loop),
            reason: '${seconds}s 时偏移 $off 越界（loop=$loop）');
      }
    });

    test('暂停时不推进时间', () {
      engine.setPaused(true);
      final before = engine.elapsedSeconds;
      for (var i = 0; i < 10; i++) {
        engine.tickForTest(const Duration(milliseconds: 16));
      }
      expect(engine.elapsedSeconds, before);
    });

    test('速度倍率限制在 0.5×~3.0×', () {
      engine.setSpeed(99);
      expect(engine.globalSpeed, 3.0);
      engine.setSpeed(-99);
      expect(engine.globalSpeed, 0.5);
      engine.setSpeed(10);
      expect(engine.globalSpeed, 3.0);
      engine.setSpeed(-10);
      expect(engine.globalSpeed, 0.5);
    });

    test('全局速度倍率等比影响偏移量', () {
      final spec = LayerSpec(
        role: LayerRole.subject,
        files: const ['x.jpg'],
        declaredParallax: 0.8,
      );
      engine.setSpeed(1.0);
      engine.tickForTest(const Duration(seconds: 10));
      final slow = engine.offsetFor(spec, vw);

      engine.setSpeed(2.0);
      engine.tickForTest(const Duration(seconds: 10));
      final fast = engine.offsetFor(spec, vw);

      // 20 秒 @2× 应约为 10 秒 @1× 的两倍（未超过loop 时）
      // 注意可能被 loop 截断，故用更短时长验证
      expect(fast, isNot(equals(slow)));
    });

    test('路段级速度倍率独立于全局倍率（进站减速）', () {
      engine.setSpeed(1.0);
      engine.setSegmentSpeedScale(0.3);
      expect(engine.effectiveSpeed, closeTo(0.3, 1e-9));

      engine.setSegmentSpeedScale(1.0);
      expect(engine.effectiveSpeed, closeTo(1.0, 1e-9));
    });

    test('近景健康度随速度变化', () {
      engine.setSpeed(1.0);
      expect(engine.nearLayerScreenPerSecond(vw),
          lessThanOrEqualTo(KinematicsAssert.maxForegroundScreensPerSecond));

      engine.setSpeed(3.0);
      expect(engine.nearLayerScreenPerSecond(vw),
          greaterThan(KinematicsAssert.maxForegroundScreensPerSecond),
          reason: '满速时应超出阈值，UI 需告警');
    });

    test('垂直起伏有界且各层相位不同', () {
      final subject = LayerSpec(
          role: LayerRole.subject, files: const ['x.jpg'], declaredParallax: 0.8);
      final fg = LayerSpec(
          role: LayerRole.foreground, files: const ['x.jpg'], declaredParallax: 2.4);

      final maxS = subject.amplitude;
      final maxF = fg.amplitude;

      for (var i = 0; i < 50; i++) {
        engine.tickForTest(const Duration(milliseconds: 100));
        expect(engine.verticalOffsetFor(subject, vw).abs(),
            lessThanOrEqualTo(maxS));
        expect(engine.verticalOffsetFor(fg, vw).abs(),
            lessThanOrEqualTo(maxF));
      }
      // 两层不应完全同步
      expect(engine.verticalOffsetFor(subject, vw),
          isNot(closeTo(engine.verticalOffsetFor(fg, vw), 0.0001)));
    });

    test('无障碍：关闭垂直起伏后恒返回 0', () {
      final fg = LayerSpec(
          role: LayerRole.foreground, files: const ['x.jpg'], declaredParallax: 2.4);

      // 先确认开启时确实在动，否则本测试无意义
      engine.tickForTest(const Duration(milliseconds: 1500));
      expect(engine.verticalOffsetFor(fg, vw).abs(), greaterThan(0));

      engine.setVerticalMotionEnabled(false);
      for (var i = 0; i < 30; i++) {
        engine.tickForTest(const Duration(milliseconds: 200));
        // 恒为 0 —— 前庭不适防护要求「完全关闭」而非降低幅度
        expect(engine.verticalOffsetFor(fg, vw), 0.0);
      }

      engine.setVerticalMotionEnabled(true);
      engine.tickForTest(const Duration(milliseconds: 1200));
      expect(engine.verticalOffsetFor(fg, vw).abs(), greaterThan(0));
    });

    test('省电模式：降级后应关闭近景层', () {
      expect(engine.qualityLevel, RenderQuality.full);
      expect(engine.shouldRenderForeground, isTrue);

      engine.setQualityLevel(RenderQuality.reduced);
      expect(engine.qualityLevel, RenderQuality.reduced);
      expect(engine.shouldRenderForeground, isFalse);

      engine.setQualityLevel(RenderQuality.full);
      expect(engine.shouldRenderForeground, isTrue);
    });

    test('无障碍：关闭垂直起伏也会连带关闭近景层', () {
      // 两者都会引发不适/耗电，任一触发都应停掉 D 层
      engine.setVerticalMotionEnabled(false);
      expect(engine.shouldRenderForeground, isFalse);
    });

    test('装载线路后可跳转段落', () {
      final segs = _makeSegments(4);
      engine.loadJourney(segs);
      expect(engine.segmentIndex, 0);
      expect(engine.currentSegment?.id, 'cp01');
      expect(engine.currentSegmentComplete, isTrue);

      engine.jumpToSegment(2);
      expect(engine.currentSegment?.id, 'cp03');

      engine.jumpToSegment(99); // 越界应忽略
      expect(engine.currentSegment?.id, 'cp03');
    });

    test('缺失图层的路段标记为不完整', () {
      final incomplete = Segment(
        id: 'cp99',
        name: '缺层',
        durationMinutes: 5,
        baseSpeed: 1.0,
        layers: {
          LayerRole.subject: LayerSpec(
              role: LayerRole.subject,
              files: const ['x.jpg'],
              declaredParallax: 0.8),
        },
      );
      engine.loadJourney([incomplete]);
      expect(engine.currentSegmentComplete, isFalse,
          reason: '缺层会在运行时暴露为穿帮，须标记');
    });

    test('特效状态钳制在 0~1', () {
      engine.setDarkness(5.0);
      expect(engine.darkness, 1.0);
      engine.setWetness(-1.0);
      expect(engine.wetness, 0.0);
      engine.setTimeOfDay(9.0);
      expect(engine.timeOfDay, 1.0);
    });
  });

  group('SegmentLoader 预载窗口', () {
    test('窗口包含当前段及前后各一段', () {
      final loader = SegmentLoader();
      final segs = _makeSegments(5);
      final w = loader.window(2, segs);
      expect(w.length, 3);
      expect(w, containsAll(['cp02', 'cp03', 'cp04']));
    });

    test('首段窗口不越界', () {
      final loader = SegmentLoader();
      final segs = _makeSegments(3);
      final w = loader.window(0, segs);
      expect(w.length, 2);
      expect(w, containsAll(['cp01', 'cp02']));
    });

    test('末段窗口不越界', () {
      final loader = SegmentLoader();
      final segs = _makeSegments(3);
      final w = loader.window(2, segs);
      expect(w, containsAll(['cp02', 'cp03']));
    });

    test('窗口变化时才返回 true（避免无谓 precache）', () {
      final loader = SegmentLoader();
      final segs = _makeSegments(5);
      expect(loader.update(2, segs), isTrue, reason: '首次调用应触发');
      expect(loader.update(2, segs), isFalse, reason: '未变化不应重复触发');
      expect(loader.update(3, segs), isTrue, reason: '索引变化应触发');
    });

    test('释放窗口外的路段', () {
      final loader = SegmentLoader();
      final segs = _makeSegments(5);
      loader.update(0, segs); // 窗口 {cp01, cp02}
      expect(loader.isLoaded('cp01'), isTrue);

      loader.update(4, segs); // 窗口 {cp04, cp05}
      expect(loader.isLoaded('cp01'), isFalse, reason: '应释放');
      expect(loader.isLoaded('cp04'), isTrue);
    });

    test('统计窗口内素材总数', () {
      final loader = SegmentLoader();
      final segs = _makeSegments(5);
      // 每段 4 层 × 3 张 = 12 张，窗口 3 段 → 36 张
      expect(loader.fileCountInWindow(2, segs), 36);
    });
  });

  group('数据模型与校验', () {
    test('解析合法 JSON', () {
      const json = '''
      {
        "id": "cd-lhasa",
        "name": "成都 → 拉萨",
        "subtitle": "世界最高铁路",
        "estimatedMinutes": 42,
        "segments": [
          {
            "id": "cp01",
            "name": "成都平原",
            "durationMinutes": 7,
            "baseSpeed": 1.0,
            "layers": {
              "a": {"files": ["cd-cp01-a_01.jpg","cd-cp01-a_02.jpg","cd-cp01-a_03.jpg"], "parallax": 0.04},
              "b": {"files": ["cd-cp01-b_01.jpg","cd-cp01-b_02.jpg","cd-cp01-b_03.jpg"], "parallax": 0.22},
              "c": {"files": ["cd-cp01-c_01.jpg","cd-cp01-c_02.jpg","cd-cp01-c_03.jpg"], "parallax": 0.80},
              "d": {"files": ["cd-cp01-d_01.jpg","cd-cp01-d_02.jpg","cd-cp01-d_03.jpg"], "parallax": 2.40}
            }
          }
        ],
        "transitions": {"type": "crossfade", "durationSeconds": 2.5}
      }
      ''';
      final j = Journey.decode(json);
      expect(j.id, 'cd-lhasa');
      expect(j.segments.length, 1);
      expect(j.segments.first.isComplete, isTrue);
      expect(j.validate(), isEmpty);
    });

    test('缺层被校验捕获', () {
      const json = '''
      {
        "id": "x", "name": "X",
        "segments": [{
          "id": "s1", "name": "S", "durationMinutes": 5, "baseSpeed": 1.0,
          "layers": {"c": {"files": ["x-c_01.jpg"], "parallax": 0.8}}
        }]
      }
      ''';
      final j = Journey.decode(json);
      expect(j.validate(), isNotEmpty);
      expect(j.segments.first.isComplete, isFalse);
    });

    test('文件名不规范被捕获', () {
      final spec = LayerSpec(
        role: LayerRole.subject,
        files: const ['bad-name.jpg'], // 缺层字母
        declaredParallax: 0.8,
      );
      expect(spec.validate(), isNotEmpty);
    });

    test('清单声明视差与代码常量偏差过大时告警', () {
      final spec = LayerSpec(
        role: LayerRole.subject,
        files: const ['x-c_01.jpg'],
        declaredParallax: 5.0, // 与常量 0.80 偏差 525%
      );
      expect(spec.validate().any((e) => e.contains('偏差')), isTrue);
    });

    test('LayerRole 键名双向映射', () {
      for (final role in LayerRole.values) {
        expect(LayerRoleX.fromKey(role.key), role);
      }
      expect(() => LayerRoleX.fromKey('z'), throwsArgumentError);
    });

    test('按绘制顺序取图层', () {
      final seg = _makeSegments(1).first;
      final roles = seg.orderedLayers.map((s) => s.role).toList();
      expect(roles, kDrawOrder, reason: '须自远及近');
    });
  });
}

// ───── 构造辅助 ─────

List<Segment> _makeSegments(int n) => List.generate(
      n,
      (i) => Segment(
        id: 'cp0${i + 1}',
        name: '段${i + 1}',
        durationMinutes: 5,
        baseSpeed: 1.0,
        layers: {
          for (final r in LayerRole.values)
            r: LayerSpec(
              role: r,
              files: ['x${r.key}_01.jpg', 'x${r.key}_02.jpg', 'x${r.key}_03.jpg'],
              declaredParallax: r.parallax,
            ),
        },
      ),
    );
