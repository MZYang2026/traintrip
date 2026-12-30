// G10：隧道黑场分镜
//   · 黑色遮挡包络：进入 1.4s → 遮挡 1.0s → 退出 1.6s（smoothstep）
//   · 遮挡峰值中点（1.9s）换景，换景前只渲染旧段、换景后只渲染新段，无叠影
//   · 新段从 0 秒起算；旧段在黑场期间继续滚动
//   · 手动跳段与减弱动态效果不套用隧道分镜

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:kuangdang/core/engine/segment_transition.dart';
import 'package:kuangdang/core/fx/weather_overlay.dart';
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

const _tunnelSpec = BoundaryTransitionSpec(
  from: 'cp01',
  to: 'cp02',
  kind: BoundaryTransitionKind.tunnel,
  durationSeconds: 4.0,
  inSeconds: 1.4,
  holdSeconds: 1.0,
  outSeconds: 1.6,
);

TransitionSpec _spec({List<BoundaryTransitionSpec> boundaries = const []}) =>
    TransitionSpec(
      durationSeconds: 2.0,
      manualDurationSeconds: 0.7,
      reduceMotionDurationSeconds: 1.0,
      manualReduceMotionDurationSeconds: 0.35,
      boundaries: boundaries,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await prefsController.load();
    await prefsController.clearProgress();
  });

  group('G10 隧道黑场包络', () {
    test('进入 1.4s / 保持 1.0s / 退出 1.6s，峰值恒为 1', () {
      final c = SegmentTransitionController.manual(
        segments: [_seg('cp01', 1), _seg('cp02', 1)],
        spec: _spec(boundaries: const [_tunnelSpec]),
      );
      c.tickForTest(60);
      expect(c.state.transitionKind, BoundaryTransitionKind.tunnel);
      expect(c.state.transitionDuration, 4.0);
      expect(c.state.coverOpacity, 0.0);
      expect(c.state.sceneSwitched, isFalse);

      // 进入段：0.7s 时 smoothstep(0.5) = 0.5
      c.tickForTest(0.7);
      expect(c.state.coverOpacity, closeTo(0.5, 1e-6));
      expect(c.state.sceneSwitched, isFalse);

      // 1.4s 达到全黑，尚未换景
      c.tickForTest(0.7);
      expect(c.state.coverOpacity, closeTo(1.0, 1e-9));
      expect(c.state.sceneSwitched, isFalse);

      // 遮挡保持段内恒为 1
      c.tickForTest(0.45); // 1.85s
      expect(c.state.coverOpacity, closeTo(1.0, 1e-9));
      expect(c.state.sceneSwitched, isFalse);

      // 1.9s 峰值中点换景
      c.tickForTest(0.05);
      expect(c.state.sceneSwitched, isTrue);
      expect(c.state.coverOpacity, closeTo(1.0, 1e-9));

      // 2.4s 退出开始，仍为全黑
      c.tickForTest(0.5);
      expect(c.state.coverOpacity, closeTo(1.0, 1e-6));
      expect(c.state.sceneSwitched, isTrue);

      // 3.2s：退出过半 → 0.5
      c.tickForTest(0.8);
      expect(c.state.coverOpacity, closeTo(0.5, 1e-6));

      // 3.9s：接近 0，仍处于过渡中
      c.tickForTest(0.7);
      expect(c.state.coverOpacity, lessThan(0.02));
      expect(c.state.isTransitioning, isTrue);

      // 4.0s 结束：遮挡归零，回到稳定新段
      c.tickForTest(0.1);
      expect(c.state.isTransitioning, isFalse);
      expect(c.state.coverOpacity, 0.0);
      expect(c.state.segment.id, 'cp02');
    });

    test('换景前只显示旧段，换景时新段从 0 秒起算', () {
      final c = SegmentTransitionController.manual(
        segments: [_seg('cp01', 1, baseSpeed: 1.05), _seg('cp02', 1, baseSpeed: 0.95)],
        spec: _spec(
          boundaries: const [
            BoundaryTransitionSpec(
              from: 'cp01',
              to: 'cp02',
              kind: BoundaryTransitionKind.tunnel,
              durationSeconds: 4.0,
              inSeconds: 1.4,
              holdSeconds: 1.0,
              outSeconds: 1.6,
            ),
          ],
        ),
      );
      c.tickForTest(60);

      // 进入段：旧段继续从 60s 往前滚动
      c.tickForTest(1.0);
      expect(c.state.previousSeconds, closeTo(61.0, 1e-6));
      expect(c.state.localSeconds, closeTo(0.0, 1e-6),
          reason: '换景前新段不发车，对外保持 0 秒');

      // 换景点 1.9s：新段恰好 0 秒
      c.tickForTest(0.9);
      expect(c.state.sceneSwitched, isTrue);
      expect(c.state.localSeconds, closeTo(0.0, 1e-6));
      expect(c.state.previousSeconds, closeTo(61.9, 1e-6));

      // 换景后新段开始滚动，旧段继续前进
      c.tickForTest(0.5);
      expect(c.state.localSeconds, closeTo(0.5, 1e-6));
      expect(c.state.previousSeconds, closeTo(62.4, 1e-6));

      // 黑场中旧段一直单调前进
      var lastPrev = c.state.previousSeconds;
      for (var i = 0; i < 15; i++) {
        c.tickForTest(0.1);
        expect(c.state.previousSeconds, greaterThan(lastPrev));
        lastPrev = c.state.previousSeconds;
      }
    });

    test('速度在隧道过渡内按 smoothstep 从 1.05 降到 0.95', () {
      final c = SegmentTransitionController.manual(
        segments: [_seg('cp04', 1, baseSpeed: 1.05), _seg('cp05', 1, baseSpeed: 0.95)],
        spec: _spec(
          boundaries: const [
            BoundaryTransitionSpec(
              from: 'cp04',
              to: 'cp05',
              kind: BoundaryTransitionKind.tunnel,
              durationSeconds: 4.0,
              inSeconds: 1.4,
              holdSeconds: 1.0,
              outSeconds: 1.6,
            ),
          ],
        ),
      );
      c.tickForTest(60);
      expect(c.state.baseSpeed, closeTo(1.05, 1e-9));
      c.tickForTest(2.0);
      expect(c.state.baseSpeed, closeTo(1.0, 1e-6));
      c.tickForTest(2.1);
      expect(c.state.isTransitioning, isFalse);
      expect(c.state.baseSpeed, closeTo(0.95, 1e-9));
    });

    test('退到后台立即完成：未到换景点时停在新段 0 秒', () {
      final c = SegmentTransitionController.manual(
        segments: [_seg('cp01', 1), _seg('cp02', 1)],
        spec: _spec(boundaries: const [_tunnelSpec]),
      );
      c.tickForTest(60);
      c.tickForTest(0.5);
      expect(c.state.sceneSwitched, isFalse);

      c.finishTransitionImmediately();
      expect(c.state.isTransitioning, isFalse);
      expect(c.state.segment.id, 'cp02');
      expect(c.state.localSeconds, closeTo(0.0, 1e-9));
      expect(c.state.coverOpacity, 0.0);
    });
  });

  group('G10 手动跳段与减弱动态效果', () {
    test('手动跳段不套用隧道黑场，仍为 0.7s 交叉淡化', () {
      final c = SegmentTransitionController.manual(
        segments: [_seg('cp01', 1), _seg('cp02', 1)],
        spec: _spec(boundaries: const [_tunnelSpec]),
      );
      c.tickForTest(10);
      c.jumpTo(1);
      expect(c.state.transitionKind, BoundaryTransitionKind.crossfade);
      expect(c.state.transitionDuration, closeTo(0.7, 1e-9));
      expect(c.state.coverOpacity, 0.0);
      expect(c.state.sceneSwitched, isTrue);
      expect(c.state.previousSeconds, closeTo(10.0, 1e-6));
    });

    test('减弱动态效果不套用隧道黑场，改为 1.0s 直接交叉淡化', () {
      final c = SegmentTransitionController.manual(
        segments: [_seg('cp01', 1), _seg('cp02', 1)],
        spec: _spec(boundaries: const [_tunnelSpec]),
      )..reduceMotion = true;
      c.tickForTest(60);
      expect(c.state.transitionKind, BoundaryTransitionKind.crossfade);
      expect(c.state.transitionDuration, 1.0);
      expect(c.state.coverOpacity, 0.0);
      expect(c.state.sceneSwitched, isTrue);
    });

    test('真实线路 chengdu-lhasa 的两个隧道边界均为 1.4/1.0/1.6', () async {
      rootBundle.clear();
      final j = await Journey.load('chengdu-lhasa.json');
      for (final pair in [
        ['cp01', 'cp02'],
        ['cp04', 'cp05'],
      ]) {
        final b = j.transition.boundaryFor(pair[0], pair[1]);
        expect(b, isNotNull);
        expect(b!.kind, BoundaryTransitionKind.tunnel);
        expect(b.durationSeconds, 4.0);
        expect(b.inSeconds, 1.4);
        expect(b.holdSeconds, 1.0);
        expect(b.outSeconds, 1.6);
      }
    });
  });

  // ───────────── 组件级验证 ─────────────

  Journey journey() => Journey(
        id: 'g10-line',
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

  testWidgets('G10 隧道黑场：换景前旧段独显，峰值换景后新段独显，黑场中仍在滚动', (tester) async {
    await enter(tester, journey());
    final controls = find.byType(PlayerControls);
    final engine = tester.widget<PlayerControls>(controls).engine;

    // 到达段末触发 2.0s 隧道过渡（0.7 进入 / 0.6 遮挡 / 0.7 退出，1.0s 换景）
    await tester.pump(const Duration(seconds: 60));
    expect(engine.currentSegment?.id, 's2');

    // 0.5s：黑场渐浓，尚未换景，只渲染旧段且旧段继续滚动
    await tester.pump(const Duration(milliseconds: 500));
    var scenes = tester.widgetList<SegmentScene>(find.byType(SegmentScene));
    expect(scenes.length, 1, reason: '隧道过渡不做双段叠化');
    expect(scenes.first.segment.id, 's1');
    expect(scenes.first.localSeconds, greaterThan(60.0));
    var cover = tester.widget<TunnelOverlay>(
      find.byWidgetPredicate((w) => w is TunnelOverlay && w.opaque),
    );
    expect(cover.darkness, greaterThan(0.5));
    expect(cover.darkness, lessThan(1.0));

    // 1.05s：已换景且仍在全黑遮挡段；新段从 0 秒起算
    await tester.pump(const Duration(milliseconds: 550));
    scenes = tester.widgetList<SegmentScene>(find.byType(SegmentScene));
    expect(scenes.length, 1);
    expect(scenes.first.segment.id, 's2');
    final localA = scenes.first.localSeconds!;
    expect(localA, closeTo(0.05, 0.03));
    cover = tester.widget<TunnelOverlay>(
      find.byWidgetPredicate((w) => w is TunnelOverlay && w.opaque),
    );
    expect(cover.darkness, closeTo(1.0, 1e-9));

    // 1.2s：全黑中画面仍在推进（不是静止黑屏）
    await tester.pump(const Duration(milliseconds: 150));
    scenes = tester.widgetList<SegmentScene>(find.byType(SegmentScene));
    expect(scenes.first.localSeconds, greaterThan(localA));

    // 1.45s：退出段开始，黑场由 1 回落
    await tester.pump(const Duration(milliseconds: 250));
    cover = tester.widget<TunnelOverlay>(
      find.byWidgetPredicate((w) => w is TunnelOverlay && w.opaque),
    );
    expect(cover.darkness, lessThan(1.0));
    expect(cover.darkness, greaterThan(0.0));

    // 2.0s 过渡结束：遮挡消失，HUD 更新为新段
    await tester.pump(const Duration(milliseconds: 650));
    await tester.pump();
    await tester.pump();
    expect(
      find.byWidgetPredicate((w) => w is TunnelOverlay && w.opaque),
      findsNothing,
    );
    expect(find.text('第 2/2 段'), findsOneWidget);
    expect(find.text('第 1/2 段'), findsNothing);
  });
}
