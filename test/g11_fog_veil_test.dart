// G11：雨雾与云幕遮挡分镜
//   · cp02→cp03 雨雾：1.8s 起雾 / 0.8s 遮挡 / 2.0s 雾散，峰值 0.9
//   · cp03→cp04 云幕：1.8s 云聚 / 0.8s 遮挡 / 1.8s 云散，峰值 0.92，近景临时 1.6×
//   · 换景交叉淡化只发生在遮挡峰值窗口内（中心 ±0.1s）
//   · 省电模式关闭雨滴时，雨雾改用 0.95 实色冷灰雾幕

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

const _rainSpec = BoundaryTransitionSpec(
  from: 'cp02',
  to: 'cp03',
  kind: BoundaryTransitionKind.rainFog,
  durationSeconds: 4.6,
  inSeconds: 1.8,
  holdSeconds: 0.8,
  outSeconds: 2.0,
);

const _mistSpec = BoundaryTransitionSpec(
  from: 'cp03',
  to: 'cp04',
  kind: BoundaryTransitionKind.mistVeil,
  durationSeconds: 4.4,
  inSeconds: 1.8,
  holdSeconds: 0.8,
  outSeconds: 1.8,
);

TransitionSpec _transitionSpec(List<BoundaryTransitionSpec> boundaries) =>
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

  group('G11 雨雾边界 cp02→cp03', () {
    test('起雾 1.8s / 遮挡 0.8s / 雾散 2.0s，峰值 0.9', () {
      final c = SegmentTransitionController.manual(
        segments: [
          _seg('cp02', 1),
          _seg('cp03', 1, baseSpeed: 1.15),
        ],
        spec: _transitionSpec(const [_rainSpec]),
      );
      c.tickForTest(60);
      expect(c.state.transitionKind, BoundaryTransitionKind.rainFog);
      expect(c.state.transitionDuration, 4.6);
      expect(c.state.coverOpacity, 0.0);
      expect(c.state.sceneBlend, 0.0);

      // 起雾 0.9s：smoothstep(0.5) * 0.9 = 0.45
      c.tickForTest(0.9);
      expect(c.state.coverOpacity, closeTo(0.45, 1e-6));

      // 1.8s 达到峰值 0.9，尚未换景，新段仍为 0 秒
      c.tickForTest(0.9);
      expect(c.state.coverOpacity, closeTo(0.9, 1e-6));
      expect(c.state.sceneBlend, 0.0);
      expect(c.state.sceneSwitched, isFalse);
      expect(c.state.localSeconds, closeTo(0.0, 1e-9));

      // 2.05s：仍在换景窗口前
      c.tickForTest(0.25);
      expect(c.state.sceneBlend, 0.0);
      expect(c.state.coverOpacity, closeTo(0.9, 1e-6));

      // 2.2s：峰值窗口中心，交叉淡化 0.5，新段已开始滚动
      c.tickForTest(0.15);
      expect(c.state.sceneBlend, closeTo(0.5, 1e-6));
      expect(c.state.sceneSwitched, isTrue);
      expect(c.state.coverOpacity, closeTo(0.9, 1e-6));
      expect(c.state.localSeconds, closeTo(0.1, 1e-6));
      expect(c.state.previousSeconds, closeTo(62.2, 1e-6));

      // 2.4s：换景完成，仍处于遮挡峰值
      c.tickForTest(0.2);
      expect(c.state.sceneBlend, 1.0);
      expect(c.state.coverOpacity, closeTo(0.9, 1e-6));
      expect(c.state.localSeconds, closeTo(0.3, 1e-6));

      // 3.7s：雾散过半（1.1/2.0），遮挡回落到 0.9*(1-smoothstep(0.55))
      c.tickForTest(1.3);
      expect(
        c.state.coverOpacity,
        closeTo(0.9 * (1 - transitionCurve(0.55)), 1e-5),
      );

      // 4.7s：过渡结束
      c.tickForTest(1.0);
      expect(c.state.isTransitioning, isFalse);
      expect(c.state.coverOpacity, 0.0);
      expect(c.state.segment.id, 'cp03');
    });

    test('雨雾期间旧段持续滚动且速度平滑到 1.15', () {
      final c = SegmentTransitionController.manual(
        segments: [
          _seg('cp02', 1),
          _seg('cp03', 1, baseSpeed: 1.15),
        ],
        spec: _transitionSpec(const [_rainSpec]),
      );
      c.tickForTest(60);
      var lastPrev = c.state.previousSeconds;
      for (var i = 0; i < 23; i++) {
        c.tickForTest(0.1);
        expect(c.state.previousSeconds, greaterThan(lastPrev));
        lastPrev = c.state.previousSeconds;
      }
      // 2.3s 时速度按 smoothstep(2.3/4.6=0.5) 混合
      expect(c.state.baseSpeed, closeTo(1.075, 1e-3));
      c.tickForTest(2.4);
      expect(c.state.isTransitioning, isFalse);
      expect(c.state.baseSpeed, closeTo(1.15, 1e-9));
    });
  });

  group('G11 云幕边界 cp03→cp04', () {
    test('云聚 / 遮挡 / 云散与近景 1.6× 加速收回', () {
      final c = SegmentTransitionController.manual(
        segments: [
          _seg('cp03', 1, baseSpeed: 1.15),
          _seg('cp04', 1, baseSpeed: 1.05),
        ],
        spec: _transitionSpec(const [_mistSpec]),
      );
      c.tickForTest(60);
      expect(c.state.transitionKind, BoundaryTransitionKind.mistVeil);
      expect(c.state.transitionDuration, 4.4);
      expect(c.state.foregroundSpeedMultiplier, 1.0);

      // 0.9s：云聚过半，遮挡 0.92*0.5，近景 1.3×
      c.tickForTest(0.9);
      expect(c.state.coverOpacity, closeTo(0.46, 1e-6));
      expect(c.state.foregroundSpeedMultiplier, closeTo(1.3, 1e-6));

      // 1.8s：遮挡峰值 0.92，近景 1.6×
      c.tickForTest(0.9);
      expect(c.state.coverOpacity, closeTo(0.92, 1e-6));
      expect(c.state.foregroundSpeedMultiplier, closeTo(1.6, 1e-6));
      expect(c.state.sceneBlend, 0.0);
      expect(c.state.localSeconds, closeTo(0.0, 1e-9));

      // 2.2s：峰值窗口中心换景，近景保持 1.6×
      c.tickForTest(0.4);
      expect(c.state.sceneBlend, closeTo(0.5, 1e-6));
      expect(c.state.coverOpacity, closeTo(0.92, 1e-6));
      expect(c.state.foregroundSpeedMultiplier, closeTo(1.6, 1e-6));
      expect(c.state.localSeconds, closeTo(0.1, 1e-6));

      // 3.6s：云散过半（1.0/1.8），遮挡与近景倍率同步回落
      c.tickForTest(1.4);
      final outT = 1.0 / 1.8;
      expect(
        c.state.coverOpacity,
        closeTo(0.92 * (1 - transitionCurve(outT)), 1e-5),
      );
      expect(
        c.state.foregroundSpeedMultiplier,
        closeTo(1.6 - 0.6 * transitionCurve(outT), 1e-5),
      );

      // 4.5s：结束，近景回到 1.0×
      c.tickForTest(0.9);
      expect(c.state.isTransitioning, isFalse);
      expect(c.state.coverOpacity, 0.0);
      expect(c.state.foregroundSpeedMultiplier, 1.0);
      expect(c.state.segment.id, 'cp04');
    });

    test('云幕期间速度从 1.15 平滑降到 1.05', () {
      final c = SegmentTransitionController.manual(
        segments: [
          _seg('cp03', 1, baseSpeed: 1.15),
          _seg('cp04', 1, baseSpeed: 1.05),
        ],
        spec: _transitionSpec(const [_mistSpec]),
      );
      c.tickForTest(60);
      expect(c.state.baseSpeed, closeTo(1.15, 1e-9));
      c.tickForTest(2.2);
      expect(c.state.baseSpeed, closeTo(1.10, 1e-6));
      c.tickForTest(2.3);
      expect(c.state.isTransitioning, isFalse);
      expect(c.state.baseSpeed, closeTo(1.05, 1e-9));
    });
  });

  test('真实线路 chengdu-lhasa 的雨雾与云幕配置', () async {
    rootBundle.clear();
    final j = await Journey.load('chengdu-lhasa.json');
    final rain = j.transition.boundaryFor('cp02', 'cp03')!;
    expect(rain.kind, BoundaryTransitionKind.rainFog);
    expect(rain.durationSeconds, 4.6);
    expect(rain.inSeconds, 1.8);
    expect(rain.holdSeconds, 0.8);
    expect(rain.outSeconds, 2.0);

    final mist = j.transition.boundaryFor('cp03', 'cp04')!;
    expect(mist.kind, BoundaryTransitionKind.mistVeil);
    expect(mist.durationSeconds, 4.4);
    expect(mist.inSeconds, 1.8);
    expect(mist.holdSeconds, 0.8);
    expect(mist.outSeconds, 1.8);
  });

  group('G11 雾幕渲染与省电降级', () {
    testWidgets('省电模式雨滴关闭时使用 0.95 实色冷灰雾幕', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: FogVeilOverlay(
              kind: FogVeilKind.rainFog,
              opacity: 0.95,
              rainEnabled: false,
            ),
          ),
        ),
      );
      final overlay = find.byType(FogVeilOverlay);
      expect(overlay, findsOneWidget);
      expect(
        find.descendant(of: overlay, matching: find.byType(CustomPaint)),
        findsNothing,
        reason: '省电模式不绘制雨滴层',
      );
      final box = tester.widget<ColoredBox>(
        find.descendant(of: overlay, matching: find.byType(ColoredBox)),
      );
      expect(box.color.a, closeTo(0.95, 1e-6));
      expect(box.color.r, lessThan(0.75));
      expect(box.color.g, lessThan(0.8));
    });

    testWidgets('普通模式雨雾绘制雨滴层', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: FogVeilOverlay(
              kind: FogVeilKind.rainFog,
              opacity: 0.9,
              rainEnabled: true,
              shakeSeed: 3,
            ),
          ),
        ),
      );
      final overlay = find.byType(FogVeilOverlay);
      expect(
        find.descendant(of: overlay, matching: find.byType(CustomPaint)),
        findsOneWidget,
      );
    });
  });

  // ───────────── 组件级验证 ─────────────

  Journey journey(BoundaryTransitionSpec boundary) => Journey(
        id: 'g11-line',
        name: '测试线路',
        subtitle: '测试',
        coverImage: '',
        isFree: true,
        transition: _transitionSpec([boundary]),
        segments: [
          _seg(boundary.from, 1),
          _seg(boundary.to, 1),
        ],
      );

  Widget host(Journey journey, {A11yConfig? config}) => A11yScope(
        config: config ?? A11yConfig(),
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

  Future<void> enter(
    WidgetTester tester,
    Journey journey, {
    A11yConfig? config,
  }) async {
    await tester.pumpWidget(host(journey, config: config));
    await tester.tap(find.text('进入播放'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
  }

  testWidgets('G11 雨雾过渡：峰值窗口内交叉淡化，雾幕覆盖，结束后更新 HUD', (tester) async {
    await enter(
      tester,
      journey(const BoundaryTransitionSpec(
        from: 's1',
        to: 's2',
        kind: BoundaryTransitionKind.rainFog,
        durationSeconds: 2.0,
        inSeconds: 0.7,
        holdSeconds: 0.6,
        outSeconds: 0.7,
      )),
    );
    final controls = find.byType(PlayerControls);
    final engine = tester.widget<PlayerControls>(controls).engine;

    // 到达段末触发 2.0s 雨雾过渡（换景窗口 0.9~1.1s）
    await tester.pump(const Duration(seconds: 60));
    expect(engine.currentSegment?.id, 's2');

    // 0.5s：起雾中，只有旧段
    await tester.pump(const Duration(milliseconds: 500));
    var scenes = tester.widgetList<SegmentScene>(find.byType(SegmentScene));
    expect(scenes.length, 1);
    expect(scenes.first.segment.id, 's1');
    expect(scenes.first.localSeconds, greaterThan(60.0));
    final oldLocalAtHalf = scenes.first.localSeconds!;
    var fog = tester.widget<FogVeilOverlay>(find.byType(FogVeilOverlay));
    expect(fog.kind, FogVeilKind.rainFog);
    expect(fog.opacity, greaterThan(0.5));
    expect(fog.opacity, lessThan(0.9));

    // 1.0s：峰值窗口中心，新旧两段短暂交叉淡化，雾幕维持峰值 0.9
    await tester.pump(const Duration(milliseconds: 500));
    scenes = tester.widgetList<SegmentScene>(find.byType(SegmentScene));
    expect(scenes.length, 2, reason: '换景只允许在遮挡峰值内交叉淡化');
    final oldScene = scenes.firstWhere((s) => s.segment.id == 's1');
    final newScene = scenes.firstWhere((s) => s.segment.id == 's2');
    expect(oldScene.localSeconds! - oldLocalAtHalf, closeTo(0.5, 0.04));
    expect(newScene.localSeconds, closeTo(0.1, 0.04));
    fog = tester.widget<FogVeilOverlay>(find.byType(FogVeilOverlay));
    expect(fog.opacity, closeTo(0.9, 1e-6));

    // 1.15s：换景完成，只剩新段，雾幕仍在峰值
    await tester.pump(const Duration(milliseconds: 150));
    scenes = tester.widgetList<SegmentScene>(find.byType(SegmentScene));
    expect(scenes.length, 1);
    expect(scenes.first.segment.id, 's2');
    fog = tester.widget<FogVeilOverlay>(find.byType(FogVeilOverlay));
    expect(fog.opacity, closeTo(0.9, 1e-6));

    // 1.75s：雾散中，雾幕变淡
    await tester.pump(const Duration(milliseconds: 600));
    fog = tester.widget<FogVeilOverlay>(find.byType(FogVeilOverlay));
    expect(fog.opacity, lessThan(0.9));
    expect(fog.opacity, greaterThan(0.0));

    // 2.05s：过渡结束，雾幕消失，HUD 更新
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump();
    await tester.pump();
    expect(find.byType(FogVeilOverlay), findsNothing);
    expect(find.text('第 2/2 段'), findsOneWidget);
    expect(find.text('第 1/2 段'), findsNothing);
  });

  testWidgets('G11 雨雾 + 省电模式：改用 0.95 实色雾幕且不绘制雨滴', (tester) async {
    final config = A11yConfig()..setPowerSave(true);
    await enter(
      tester,
      journey(const BoundaryTransitionSpec(
        from: 's1',
        to: 's2',
        kind: BoundaryTransitionKind.rainFog,
        durationSeconds: 2.0,
        inSeconds: 0.7,
        holdSeconds: 0.6,
        outSeconds: 0.7,
      )),
      config: config,
    );
    await tester.pump(const Duration(seconds: 60));
    // 到峰值中心 1.0s
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 500));
    final fog = tester.widget<FogVeilOverlay>(find.byType(FogVeilOverlay));
    expect(fog.rainEnabled, isFalse);
    expect(fog.opacity, closeTo(0.95, 1e-6));
  });

  testWidgets('G11 云幕过渡：峰值 0.92 且近景临时加速到 1.6×', (tester) async {
    await enter(
      tester,
      journey(const BoundaryTransitionSpec(
        from: 's1',
        to: 's2',
        kind: BoundaryTransitionKind.mistVeil,
        durationSeconds: 2.0,
        inSeconds: 0.7,
        holdSeconds: 0.6,
        outSeconds: 0.7,
      )),
    );
    await tester.pump(const Duration(seconds: 60));

    // 0.35s：云聚过半，近景 1.3×
    await tester.pump(const Duration(milliseconds: 350));
    var scenes = tester.widgetList<SegmentScene>(find.byType(SegmentScene));
    expect(scenes.length, 1);
    expect(scenes.first.segment.id, 's1');
    expect(scenes.first.foregroundSpeedMultiplier, closeTo(1.3, 0.02));

    // 1.0s：峰值窗口中心，雾幕 0.92，近景 1.6×
    await tester.pump(const Duration(milliseconds: 650));
    scenes = tester.widgetList<SegmentScene>(find.byType(SegmentScene));
    expect(scenes.length, 2);
    for (final s in scenes) {
      expect(s.foregroundSpeedMultiplier, closeTo(1.6, 0.02));
    }
    final fog = tester.widget<FogVeilOverlay>(find.byType(FogVeilOverlay));
    expect(fog.kind, FogVeilKind.mistVeil);
    expect(fog.opacity, closeTo(0.92, 1e-6));

    // 2.05s：结束，近景恢复 1.0×，雾幕消失
    await tester.pump(const Duration(milliseconds: 1050));
    await tester.pump();
    await tester.pump();
    expect(find.byType(FogVeilOverlay), findsNothing);
    scenes = tester.widgetList<SegmentScene>(find.byType(SegmentScene));
    expect(scenes.length, 1);
    expect(scenes.first.segment.id, 's2');
    expect(scenes.first.foregroundSpeedMultiplier, 1.0);
    expect(find.text('第 2/2 段'), findsOneWidget);
  });
}
