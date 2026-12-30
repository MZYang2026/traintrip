// G9：过渡计时、旧段连续、速度混合、暂停规则与 HUD 延后更新

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:kuangdang/core/engine/segment_transition.dart';
import 'package:kuangdang/core/journey/journey.dart';
import 'package:kuangdang/core/journey/segment.dart';
import 'package:kuangdang/features/player/player_controls.dart';
import 'package:kuangdang/features/player/player_screen.dart';
import 'package:kuangdang/features/player/segment_transition_view.dart';
import 'package:kuangdang/main.dart' show prefsController;
import 'package:kuangdang/ui/a11y.dart';

Segment _seg(String id, int minutes, {double baseSpeed = 1.0}) => Segment(
      id: id,
      name: id,
      durationMinutes: minutes,
      baseSpeed: baseSpeed,
      layers: const {},
    );

TransitionSpec _spec({
  double durationSeconds = 2.0,
  List<BoundaryTransitionSpec> boundaries = const [],
}) =>
    TransitionSpec(
      durationSeconds: durationSeconds,
      manualDurationSeconds: 0.7,
      reduceMotionDurationSeconds: 1.0,
      manualReduceMotionDurationSeconds: 0.35,
      boundaries: boundaries,
    );

const _cp01cp02 = BoundaryTransitionSpec(
  from: 'cp01',
  to: 'cp02',
  kind: BoundaryTransitionKind.tunnel,
  durationSeconds: 4.0,
  inSeconds: 1.4,
  holdSeconds: 1.0,
  outSeconds: 1.6,
);

const _cp02cp03 = BoundaryTransitionSpec(
  from: 'cp02',
  to: 'cp03',
  kind: BoundaryTransitionKind.rainFog,
  durationSeconds: 4.6,
  inSeconds: 1.8,
  holdSeconds: 0.8,
  outSeconds: 2.0,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await prefsController.load();
    await prefsController.clearProgress();
  });

  group('G9 配置解析', () {
    test('解析边界配置与默认值', () {
      final spec = TransitionSpec.fromJson({
        'type': 'crossfade',
        'durationSeconds': 2.5,
        'manualDurationSeconds': 0.7,
        'boundaries': [
          {
            'from': 'cp01',
            'to': 'cp02',
            'type': 'tunnel',
            'durationSeconds': 4.0,
            'in': 1.4,
            'hold': 1.0,
            'fadeOut': 1.6,
          },
          {
            'from': 'cp02',
            'to': 'cp03',
            'type': 'rainFog',
            'durationSeconds': 4.6,
            'in': 1.8,
            'hold': 0.8,
            'fadeOut': 2.0,
          },
          {
            'from': 'cp03',
            'to': 'cp04',
            'type': 'mistVeil',
            'durationSeconds': 4.4,
            'in': 1.8,
            'hold': 0.8,
            'fadeOut': 1.8,
          },
        ],
      });
      expect(spec.manualDurationSeconds, 0.7);
      expect(spec.boundaries.length, 3);
      expect(spec.boundaryFor('cp01', 'cp02')?.kind,
          BoundaryTransitionKind.tunnel);
      expect(spec.autoDurationFor('cp02', 'cp03'), 4.6);
      expect(spec.kindFor('cp03', 'cp04'), BoundaryTransitionKind.mistVeil);
      // 反向 / 跨段跳转回退到默认交叉淡化
      expect(spec.kindFor('cp02', 'cp01'), BoundaryTransitionKind.crossfade);
      expect(spec.autoDurationFor('cp02', 'cp01'), 2.5);
    });

    test('真实线路 chengdu-lhasa 的四个边界配置', () async {
      rootBundle.clear();
      final j = await Journey.load('chengdu-lhasa.json');
      final t = j.transition;
      expect(t.manualDurationSeconds, 0.7);
      expect(t.durationSeconds, 2.5);
      expect(t.autoDurationFor('cp01', 'cp02'), 4.0);
      expect(t.kindFor('cp01', 'cp02'), BoundaryTransitionKind.tunnel);
      expect(t.autoDurationFor('cp02', 'cp03'), 4.6);
      expect(t.kindFor('cp02', 'cp03'), BoundaryTransitionKind.rainFog);
      expect(t.autoDurationFor('cp03', 'cp04'), 4.4);
      expect(t.kindFor('cp03', 'cp04'), BoundaryTransitionKind.mistVeil);
      expect(t.autoDurationFor('cp04', 'cp05'), 4.0);
      expect(t.kindFor('cp04', 'cp05'), BoundaryTransitionKind.tunnel);
    });
  });

  group('G9 自动换段时长与类型', () {
    test('不同边界使用各自时长与类型', () {
      final c = SegmentTransitionController.manual(
        segments: [_seg('cp01', 1), _seg('cp02', 1, baseSpeed: 1.15), _seg('cp03', 1)],
        spec: _spec(boundaries: const [_cp01cp02, _cp02cp03]),
      );
      c.tickForTest(60);
      expect(c.state.transitionKind, BoundaryTransitionKind.tunnel);
      expect(c.state.transitionDuration, 4.0);
      c.tickForTest(4.1);
      expect(c.state.isTransitioning, isFalse);

      // cp02 → cp03
      c.tickForTest(60);
      expect(c.state.transitionKind, BoundaryTransitionKind.rainFog);
      expect(c.state.transitionDuration, 4.6);
    });

    test('默认时长 4.0s 内旧段连续前进', () {
      final c = SegmentTransitionController.manual(
        segments: [_seg('cp01', 1), _seg('cp02', 1)],
        spec: _spec(boundaries: const [_cp01cp02]),
      );
      c.tickForTest(60);
      expect(c.state.previousSeconds, closeTo(60.0, 1e-6));
      var last = c.state.previousSeconds;
      for (var i = 0; i < 39; i++) {
        c.tickForTest(0.1);
        final cur = c.state.previousSeconds;
        expect(cur, greaterThan(last), reason: '旧段时间应单调递增');
        last = cur;
      }
      expect(c.state.isTransitioning, isTrue);
      expect(last, closeTo(63.9, 0.01));
      c.tickForTest(0.2);
      expect(c.state.isTransitioning, isFalse);
    });
  });

  group('G9 手动跳段', () {
    test('默认 0.7s 交叉淡化，旧段从当前位置继续', () {
      final c = SegmentTransitionController.manual(
        segments: [_seg('cp01', 1), _seg('cp02', 1)],
        spec: _spec(),
      );
      c.tickForTest(10);
      c.jumpTo(1);
      final s = c.state;
      expect(s.isTransitioning, isTrue);
      expect(s.isManual, isTrue);
      expect(s.transitionKind, BoundaryTransitionKind.crossfade);
      expect(s.transitionDuration, closeTo(0.7, 1e-9));
      expect(s.previous?.id, 'cp01');
      expect(s.previousSeconds, closeTo(10.0, 1e-6),
          reason: '手动跳段旧段不回到 0 秒');
      expect(s.segment.id, 'cp02');
      expect(s.localSeconds, closeTo(0, 1e-6));

      c.tickForTest(0.8);
      expect(c.state.isTransitioning, isFalse);
    });

    test('从指定位置续播并继承起始时间', () {
      final c = SegmentTransitionController.manual(
        segments: [_seg('cp01', 1), _seg('cp02', 1)],
        spec: _spec(),
      );
      c.tickForTest(10);
      c.jumpTo(1, startSeconds: 45);
      expect(c.state.localSeconds, closeTo(45, 1e-6));
      c.tickForTest(0.8);
      expect(c.state.localSeconds, closeTo(45.8, 0.03));
    });

    test('暂停状态下 advanceTransition 仍可走完过渡', () {
      final c = SegmentTransitionController.manual(
        segments: [_seg('cp01', 1), _seg('cp02', 1)],
        spec: _spec(),
      );
      c.tickForTest(10);
      c.jumpTo(1);
      // 模拟引擎暂停：tick(paused) 不推进，由真实时间推进过渡
      c.tick(999, paused: true);
      expect(c.state.progress, closeTo(0, 1e-6));
      c.advanceTransition(0.35);
      expect(c.state.isTransitioning, isTrue);
      expect(c.state.progress, closeTo(transitionCurve(0.5), 1e-6));
      c.advanceTransition(0.36);
      expect(c.state.isTransitioning, isFalse);
    });
  });

  group('G9 减弱动态效果', () {
    test('自动过渡改为 1.0s 直接交叉淡化且速度不混合', () {
      final c = SegmentTransitionController.manual(
        segments: [_seg('cp01', 1), _seg('cp02', 1, baseSpeed: 1.15)],
        spec: _spec(boundaries: const [_cp01cp02]),
      )..reduceMotion = true;
      c.tickForTest(60);
      final s = c.state;
      expect(s.transitionDuration, 1.0);
      expect(s.transitionKind, BoundaryTransitionKind.crossfade);
      expect(s.baseSpeed, 1.15, reason: '减弱动态效果不做速度混合动画');
    });

    test('手动跳段改为 0.35s', () {
      final c = SegmentTransitionController.manual(
        segments: [_seg('cp01', 1), _seg('cp02', 1)],
        spec: _spec(),
      )..reduceMotion = true;
      c.tickForTest(10);
      c.jumpTo(1);
      expect(c.state.transitionDuration, 0.35);
      c.tickForTest(0.36);
      expect(c.state.isTransitioning, isFalse);
    });
  });

  group('G9 速度混合', () {
    test('过渡期间 baseSpeed 按 smoothstep 平滑过渡', () {
      final c = SegmentTransitionController.manual(
        segments: [_seg('cp01', 1), _seg('cp02', 1, baseSpeed: 1.15)],
        spec: _spec(boundaries: const [_cp01cp02]),
      );
      c.tickForTest(60);
      expect(c.state.baseSpeed, closeTo(1.0, 1e-9));
      c.tickForTest(2.0);
      expect(c.state.baseSpeed, closeTo(1.075, 1e-6));
      c.tickForTest(2.1);
      expect(c.state.isTransitioning, isFalse);
      expect(c.state.baseSpeed, closeTo(1.15, 1e-9));
    });
  });

  test('finishTransitionImmediately 立即进入稳定画面', () {
    final c = SegmentTransitionController.manual(
      segments: [_seg('cp01', 1), _seg('cp02', 1)],
      spec: _spec(boundaries: const [_cp01cp02]),
    );
    c.tickForTest(60);
    expect(c.state.isTransitioning, isTrue);
    c.finishTransitionImmediately();
    expect(c.state.isTransitioning, isFalse);
    expect(c.state.segment.id, 'cp02');
  });

  // ───────────── 组件级验证 ─────────────

  Journey journey() => Journey(
        id: 'g9-line',
        name: '测试线路',
        subtitle: '测试',
        coverImage: '',
        isFree: true,
        transition: _spec(
          boundaries: const [
            BoundaryTransitionSpec(
              from: 's1',
              to: 's2',
              kind: BoundaryTransitionKind.tunnel,
              durationSeconds: 2.0,
              inSeconds: 0.7,
              holdSeconds: 0.6,
              outSeconds: 0.7,
            ),
          ],
        ),
        segments: [
          _seg('s1', 1),
          _seg('s2', 1),
        ],
      );

  Widget host(Journey journey) => A11yScope(
        config: A11yConfig(),
        child: MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: ElevatedButton(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => PlayerScreen(journey: journey),
                    ),
                  ),
                  child: const Text('进入播放'),
                ),
              ),
            ),
          ),
        ),
      );

  Future<void> enter(WidgetTester tester, Journey journey) async {
    await tester.pumpWidget(host(journey));
    await tester.tap(find.text('进入播放'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
  }

  testWidgets('G9 过渡中暂停：先走完过渡再暂停，HUD 过渡后更新', (tester) async {
    await enter(tester, journey());
    final controls = find.byType(PlayerControls);
    final engine = tester.widget<PlayerControls>(controls).engine;

    // 到达段末触发 2.0s 自动过渡
    await tester.pump(const Duration(seconds: 60));
    expect(engine.currentSegment?.id, 's2');
    expect(find.text('第 1/2 段'), findsOneWidget,
        reason: '过渡中 HUD 仍显示旧段，不应提前跳变');

    await tester.pump(const Duration(milliseconds: 500));
    expect(engine.isPaused, isFalse);

    // 唤出控件并点击暂停
    await tester.tapAt(const Offset(200, 200));
    await tester.pump();
    await tester.tap(find.byIcon(Icons.pause));
    await tester.pump();
    expect(engine.isPaused, isFalse, reason: '过渡未结束时应保持播放');
    expect(find.byIcon(Icons.play_arrow), findsOneWidget,
        reason: '待暂停时按钮显示为「继续」，再次点击可取消');

    // 过渡结束 → 自动暂停并更新 HUD
    await tester.pump(const Duration(milliseconds: 1700));
    await tester.pump();
    await tester.pump();
    expect(engine.isPaused, isTrue);
    expect(find.text('第 2/2 段'), findsOneWidget);
    expect(find.text('第 1/2 段'), findsNothing);
  });

  testWidgets('G9 3× 速度下过渡仍按表定 2.0s 计时', (tester) async {
    await enter(tester, journey());
    final controls = find.byType(PlayerControls);
    final engine = tester.widget<PlayerControls>(controls).engine;
    engine.setSpeed(3.0);
    await tester.pump();

    // 到达段末触发 2.0s 自动过渡
    await tester.pump(const Duration(seconds: 60));
    expect(engine.currentSegment?.id, 's2');
    expect(find.text('第 1/2 段'), findsOneWidget);

    // 1.8s 后仍应在过渡中（不会因 3× 播放而缩短到 0.67s）
    await tester.pump(const Duration(milliseconds: 900));
    await tester.pump(const Duration(milliseconds: 900));
    expect(find.text('第 1/2 段'), findsOneWidget,
        reason: '3× 速度下过渡时长仍应为表定秒数');

    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump();
    await tester.pump();
    expect(find.text('第 2/2 段'), findsOneWidget);
  });

  testWidgets('G9 暂停状态下手动跳段仍按真实时间完成淡入', (tester) async {
    await enter(tester, journey());
    final controls = find.byType(PlayerControls);
    final engine = tester.widget<PlayerControls>(controls).engine;

    await tester.tap(find.byIcon(Icons.pause));
    await tester.pump();
    expect(engine.isPaused, isTrue);

    await tester.tap(find.byIcon(Icons.skip_next));
    await tester.pump();
    final view = tester.widget<SegmentTransitionView>(
      find.byType(SegmentTransitionView),
    );
    expect(view.controller.isTransitioning, isTrue);
    expect(engine.isPaused, isTrue, reason: '暂停状态不因淡入而恢复播放');

    // 0.7s 淡入按真实时间走完（首个 tick 的 elapsed 从 0 起算）
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    await tester.pump();
    expect(view.controller.isTransitioning, isFalse);
    expect(engine.isPaused, isTrue);
    expect(find.text('第 2/2 段'), findsOneWidget);
  });
}
