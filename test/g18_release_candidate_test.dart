// G18 发布候选回归：完整旅程 / 进度持久化 / 后台中断 / 减弱动态 / 省电 / VoiceOver

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:kuangdang/core/engine/segment_transition.dart';
import 'package:kuangdang/core/journey/journey.dart';
import 'package:kuangdang/core/journey/segment.dart';
import 'package:kuangdang/core/engine/journey_engine.dart';
import 'package:kuangdang/core/storage/preferences.dart';
import 'package:kuangdang/core/storage/preferences_controller.dart';
import 'package:kuangdang/core/storage/preferences_store.dart';
import 'package:kuangdang/features/journey_list/journey_list_screen.dart';
import 'package:kuangdang/features/player/player_controls.dart';
import 'package:kuangdang/features/player/player_screen.dart';
import 'package:kuangdang/features/player/segment_transition_view.dart';
import 'package:kuangdang/main.dart' show prefsController;
import 'package:kuangdang/platform/display/keep_awake.dart';
import 'package:kuangdang/ui/a11y.dart';
import 'package:kuangdang/ui/theme/app_theme.dart';

const _wakelockChannel = MethodChannel('kuangdang/wakelock');
const _journeyId = 'g18-line';

Segment _seg(String id, String name) => Segment(
      id: id,
      name: name,
      durationMinutes: 1,
      baseSpeed: 1.0,
      layers: const {},
    );

/// 与真实线路一致的 5 段 × 1 分钟 + 4 个真实边界配置（tunnel / rainFog / mistVeil / tunnel）
Journey _journey5() => Journey(
      id: _journeyId,
      name: '成都 → 拉萨',
      subtitle: '测试',
      coverImage: '',
      isFree: true,
      transition: const TransitionSpec(
        durationSeconds: 2.5,
        boundaries: [
          BoundaryTransitionSpec(
            from: 'cp01',
            to: 'cp02',
            kind: BoundaryTransitionKind.tunnel,
            durationSeconds: 4.0,
            inSeconds: 1.4,
            holdSeconds: 1.0,
            outSeconds: 1.6,
          ),
          BoundaryTransitionSpec(
            from: 'cp02',
            to: 'cp03',
            kind: BoundaryTransitionKind.rainFog,
            durationSeconds: 4.6,
            inSeconds: 1.8,
            holdSeconds: 0.8,
            outSeconds: 2.0,
          ),
          BoundaryTransitionSpec(
            from: 'cp03',
            to: 'cp04',
            kind: BoundaryTransitionKind.mistVeil,
            durationSeconds: 4.4,
            inSeconds: 1.8,
            holdSeconds: 0.8,
            outSeconds: 1.8,
          ),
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
      segments: [
        _seg('cp01', '成都平原'),
        _seg('cp02', '雅安 · 峡谷'),
        _seg('cp03', '康定 · 高原'),
        _seg('cp04', '林芝 · 峡谷森林'),
        _seg('cp05', '拉萨 · 河谷'),
      ],
    );

Widget _host(
  Journey journey, {
  String? startSegmentId,
  double startSeconds = 0,
  A11yConfig? config,
}) {
  return A11yScope(
    config: config ?? A11yConfig(),
    child: MaterialApp(
      theme: AppTheme.dark(),
      home: Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: ElevatedButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => PlayerScreen(
                    journey: journey,
                    startSegmentId: startSegmentId,
                    startSeconds: startSeconds,
                  ),
                ),
              ),
              child: const Text('进入播放'),
            ),
          ),
        ),
      ),
    ),
  );
}

Future<void> _enter(
  WidgetTester tester,
  Journey journey, {
  String? startSegmentId,
  double startSeconds = 0,
  A11yConfig? config,
}) async {
  await tester.pumpWidget(
    _host(
      journey,
      startSegmentId: startSegmentId,
      startSeconds: startSeconds,
      config: config,
    ),
  );
  await tester.tap(find.text('进入播放'));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 16));
}

SegmentTransitionController _transitionOf(WidgetTester tester) => tester
    .widget<SegmentTransitionView>(find.byType(SegmentTransitionView))
    .controller;

PlayerControls _controlsOf(WidgetTester tester) =>
    tester.widget<PlayerControls>(find.byType(PlayerControls));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final calls = <bool>[];

  setUp(() async {
    calls.clear();
    KeepAwake.resetForTest();
    SharedPreferences.setMockInitialValues({});
    await prefsController.load();
    await prefsController.clearProgress();

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_wakelockChannel, (call) async {
      if (call.method == 'setEnabled') {
        calls.add(call.arguments as bool);
      }
      return null;
    });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_wakelockChannel, null);
    KeepAwake.resetForTest();
  });

  testWidgets('G18-1 全程连续播放：4 个真实边界换段后抵达，5 段均记为已看完',
      (tester) async {
    await _enter(tester, _journey5());

    final order = <String>[];
    final transitions = <BoundaryTransitionKind>[];
    var lastTransitioning = false;
    var arrived = false;

    for (var sec = 0; sec < 420 && !arrived; sec++) {
      await tester.pump(const Duration(seconds: 1));
      final st = _transitionOf(tester).state;
      if (st.isTransitioning && !lastTransitioning) {
        transitions.add(st.transitionKind);
      }
      lastTransitioning = st.isTransitioning;
      if (!st.isTransitioning) {
        final id = st.segment.id;
        if (order.isEmpty || order.last != id) order.add(id);
      }
      arrived = find.text('全程已看完').evaluate().isNotEmpty;
    }

    expect(arrived, isTrue, reason: '420 秒内应抵达终点并显示抵达页');
    expect(order, ['cp01', 'cp02', 'cp03', 'cp04', 'cp05']);
    expect(transitions, [
      BoundaryTransitionKind.tunnel,
      BoundaryTransitionKind.rainFog,
      BoundaryTransitionKind.mistVeil,
      BoundaryTransitionKind.tunnel,
    ]);

    expect(find.text('已抵达拉萨'), findsOneWidget);
    expect(find.text('5 / 5 路段'), findsOneWidget);

    final engine = _controlsOf(tester).engine;
    expect(engine.isPaused, isTrue, reason: '抵达后应暂停');
    expect(calls.last, isFalse, reason: '抵达后应关闭常亮');

    for (final id in ['cp01', 'cp02', 'cp03', 'cp04', 'cp05']) {
      expect(
        prefsController.prefs.memory.statusFor(_journeyId, id),
        SegmentWatchStatus.completed,
        reason: '$id 应记为已看完',
      );
    }
    expect(prefsController.prefs.memory.completedCountFor(_journeyId), 5);
  });

  testWidgets('G18-2 手动跳段不算看完；退出后进度跨会话恢复', (tester) async {
    await _enter(tester, _journey5());
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(seconds: 1));
    }
    expect(
      prefsController.prefs.memory.statusFor(_journeyId, 'cp01'),
      SegmentWatchStatus.watching,
    );
    expect(prefsController.prefs.memory.elapsedSeconds, closeTo(20, 1.5));

    // 唤出控件 → 手动下一段（0.7s 手动过渡）
    await tester.tapAt(const Offset(300, 300));
    await tester.pump();
    await tester.tap(find.byIcon(Icons.skip_next));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 800));

    expect(_transitionOf(tester).index, 1, reason: '应切到 cp02');
    expect(
      prefsController.prefs.memory.statusFor(_journeyId, 'cp01'),
      SegmentWatchStatus.watching,
      reason: '手动跳段不等于看完，cp01 应保持观看中',
    );

    // 在 cp02 继续播放 8 秒
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(seconds: 1));
    }
    expect(prefsController.prefs.memory.segmentId, 'cp02');

    // 唤出控件并退出
    await tester.tapAt(const Offset(300, 300));
    await tester.pump();
    await tester.tap(find.byIcon(Icons.arrow_back));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('进入播放'), findsOneWidget, reason: '应返回列表页');

    // 模拟重启：新建控制器从磁盘重读
    final reloaded = PreferencesController(SharedPreferencesStore());
    await reloaded.load();
    final m = reloaded.prefs.memory;
    expect(m.segmentId, 'cp02');
    expect(m.elapsedSeconds, closeTo(8.8, 1.6));
    expect(m.completedCountFor(_journeyId), 0);
    expect(m.statusFor(_journeyId, 'cp01'), SegmentWatchStatus.watching);
    expect(m.statusFor(_journeyId, 'cp02'), SegmentWatchStatus.watching);
  });

  testWidgets('G18-3 换段过渡中退后台：立即收束、暂停、降画质，回前台不自动续播',
      (tester) async {
    await _enter(tester, _journey5(), startSeconds: 59.5);
    await tester.pump(const Duration(milliseconds: 600));
    final tr = _transitionOf(tester);
    expect(tr.isTransitioning, isTrue, reason: '应正处于 cp01→cp02 隧道过渡');
    expect(tr.transitionKind, BoundaryTransitionKind.tunnel);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(tr.isTransitioning, isFalse,
        reason: '退后台应直接收束到新段稳定画面，不停在半黑场');
    final engine = _controlsOf(tester).engine;
    expect(engine.isPaused, isTrue);
    expect(engine.qualityLevel, RenderQuality.reduced);
    expect(engine.shouldRenderForeground, isFalse);
    expect(_controlsOf(tester).visible, isTrue, reason: '回来后应直接看到「继续」');
    expect(calls.last, isFalse);
    expect(tr.index, 1);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(engine.isPaused, isTrue, reason: '回前台不自动续播');
    expect(engine.qualityLevel, RenderQuality.full);
    expect(engine.shouldRenderForeground, isTrue);
    expect(calls.last, isFalse);
    expect(find.text('第 2/5 段'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.play_arrow));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(engine.isPaused, isFalse);
    expect(calls.last, isTrue);
  });

  testWidgets('G18-4 减弱动态效果：自动换段改为 1.0s 交叉淡化并关闭垂直起伏',
      (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(
      tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
    );

    await _enter(tester, _journey5(), startSeconds: 59.5);
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 600));

    final tr = _transitionOf(tester);
    expect(tr.isTransitioning, isTrue);
    expect(tr.transitionKind, BoundaryTransitionKind.crossfade,
        reason: '减弱动态效果不走隧道/雨雾分镜');
    expect(tr.state.transitionDuration, closeTo(1.0, 0.001));

    final engine = _controlsOf(tester).engine;
    expect(engine.qualityLevel, RenderQuality.full);
    expect(engine.shouldRenderForeground, isFalse,
        reason: '减弱动态效果应关闭近景层与垂直起伏');

    // 1.0s 后过渡完成
    await tester.pump(const Duration(milliseconds: 1100));
    await tester.pump();
    expect(tr.isTransitioning, isFalse);
    expect(tr.index, 1);
  });

  testWidgets('G18-5 省电模式：关闭雨滴与近景层，引擎降为 reduced',
      (tester) async {
    final config = A11yConfig()..setPowerSave(true);
    expect(config.quality, RenderQuality.reduced);
    expect(config.shouldRenderForeground, isFalse);

    await _enter(tester, _journey5(), config: config);
    await tester.pump(const Duration(milliseconds: 50));

    final view = tester.widget<SegmentTransitionView>(
      find.byType(SegmentTransitionView),
    );
    final engine = _controlsOf(tester).engine;
    expect(engine.qualityLevel, RenderQuality.reduced);
    expect(engine.shouldRenderForeground, isFalse);
    expect(view.rainEnabled, isFalse, reason: '省电模式关闭雨滴绘制');
    expect(view.showForeground, isFalse, reason: '省电模式关闭近景层');

    // 关闭省电后恢复完整渲染
    config.setPowerSave(false);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(engine.qualityLevel, RenderQuality.full);
    expect(engine.shouldRenderForeground, isTrue);
    final view2 = tester.widget<SegmentTransitionView>(
      find.byType(SegmentTransitionView),
    );
    expect(view2.rainEnabled, isTrue);
    expect(view2.showForeground, isTrue);
  });

  testWidgets('G18-7 强制省电模式在播放页生效，设置页关闭后即时恢复', (tester) async {
    await prefsController.setForceSaver(true);
    await _enter(tester, _journey5());
    // 等入场路由动画结束，控件仍在 3.5s 常显窗口内
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 50));

    final engine = _controlsOf(tester).engine;
    expect(engine.qualityLevel, RenderQuality.reduced,
        reason: '强制省电应在播放页生效（此前被 a11y.applyTo 覆盖回 full）');
    expect(engine.shouldRenderForeground, isFalse);

    // 播放页右上角设置入口 → 关闭强制省电 → 返回
    await tester.tap(find.byIcon(Icons.tune));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.byType(Switch).first);
    await tester.pump();
    await tester.tap(find.byIcon(Icons.chevron_left));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(prefsController.prefs.forceSaver, isFalse);
    expect(engine.qualityLevel, RenderQuality.full, reason: '关闭后应立即恢复完整画质');
    expect(engine.shouldRenderForeground, isTrue);
  });

  testWidgets('G18-6 VoiceOver：播放页控件具备语义标签与 ≥44dp 触控热区',
      (tester) async {
    final handle = tester.ensureSemantics();

    await _enter(tester, _journey5());
    await tester.pump(const Duration(milliseconds: 50));

    for (final label in ['退出播放', '设置', '路段列表', '上一段', '暂停', '下一段', '减速', '加速']) {
      final f = find.bySemanticsLabel(label);
      expect(f, findsOneWidget, reason: '缺少语义标签：$label');
    }
    final pause = tester.getSize(find.bySemanticsLabel('暂停'));
    final back = tester.getSize(find.bySemanticsLabel('退出播放'));
    expect(pause.width, greaterThanOrEqualTo(44));
    expect(pause.height, greaterThanOrEqualTo(44));
    expect(back.width, greaterThanOrEqualTo(44));
    expect(back.height, greaterThanOrEqualTo(44));

    // 结束播放页，避免语义树残留
    await tester.tap(find.byIcon(Icons.arrow_back));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    handle.dispose();
  });

  testWidgets('G18-6c VoiceOver：控件不自动隐藏，抵达页按钮可被读屏聚焦',
      (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(accessibleNavigation: true);
    addTearDown(
      tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
    );

    final handle = tester.ensureSemantics();

    await _enter(tester, _journey5(), startSeconds: 59.5);
    // 超过 3.5s 自动隐藏时限
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(seconds: 1));
    }

    expect(_controlsOf(tester).visible, isTrue,
        reason: '读屏开启时控件应常显，不能自动隐藏');
    expect(find.bySemanticsLabel('暂停'), findsOneWidget);
    expect(find.bySemanticsLabel('退出播放'), findsOneWidget);

    // 继续播放到抵达（cp02..cp05 共 4 分钟，抵达页出现）
    var arrived = false;
    for (var sec = 0; sec < 360 && !arrived; sec++) {
      await tester.pump(const Duration(seconds: 1));
      arrived = find.text('全程已看完').evaluate().isNotEmpty;
    }
    expect(arrived, isTrue);
    // 等 0.4s 停顿 + 0.8s 淡入完成（透明度为 0 时语义节点会被隐藏）
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump(const Duration(milliseconds: 900));
    await tester.pump();

    // 抵达页三个按钮都在语义树中
    expect(find.bySemanticsLabel(RegExp('再次出发')), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('选择路段')), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('返回线路')), findsOneWidget);

    handle.dispose();
  });

  testWidgets('G18-6b VoiceOver：首页路段行 / 主卡 / 设置入口均有语义标签',
      (tester) async {
    final handle = tester.ensureSemantics();
    rootBundle.clear();
    await prefsController.clearProgress();

    tester.view.physicalSize = const Size(844, 390);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      A11yScope(
        config: A11yConfig(),
        child: MaterialApp(
          theme: AppTheme.dark(),
          home: const JourneyListScreen(),
        ),
      ),
    );
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 100));
      if (find.byType(CircularProgressIndicator).evaluate().isEmpty) {
        await tester.pump(const Duration(milliseconds: 50));
        break;
      }
    }

    expect(find.bySemanticsLabel('设置'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('^第 1 段，成都平原')), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('^第 5 段，拉萨')), findsOneWidget);
    expect(
      find.bySemanticsLabel(RegExp('^开始旅途，成都 → 拉萨')),
      findsOneWidget,
    );
    final gear = tester.getSize(find.bySemanticsLabel('设置'));
    expect(gear.width, greaterThanOrEqualTo(44));
    expect(gear.height, greaterThanOrEqualTo(44));
    handle.dispose();
  });

  test('G18-8 系统低电量模式：与后台省电取或，任一开启即降级', () {
    final config = A11yConfig();
    var notified = 0;
    config.addListener(() => notified++);

    expect(config.powerSave, isFalse);
    expect(config.quality, RenderQuality.full);

    config.setLowPowerMode(true);
    expect(config.powerSave, isTrue);
    expect(config.quality, RenderQuality.reduced);
    expect(config.shouldRenderForeground, isFalse);
    expect(notified, 1);

    // 后台省电开→关，不应把系统低电量状态一起清掉
    config.setPowerSave(true);
    config.setPowerSave(false);
    expect(config.powerSave, isTrue, reason: '系统低电量仍开启，画质应保持降级');
    expect(config.quality, RenderQuality.reduced);
    expect(notified, 1, reason: '生效值未变化时不重复通知');

    config.setLowPowerMode(false);
    expect(config.powerSave, isFalse);
    expect(config.quality, RenderQuality.full);
    expect(notified, 2);
  });

  testWidgets('G18-8b iOS 低电量：原生读取初值 + 变化事件接入 A11yConfig', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    addTearDown(() {
      debugDefaultTargetPlatformOverride = null;
      const MethodChannel('kuangdang/a11y').setMethodCallHandler(null);
    });

    const channel = MethodChannel('kuangdang/a11y');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'readLowPowerMode') return true;
      return null;
    });

    final config = A11yConfig();
    PlatformBridge.observeLowPowerMode(config.setLowPowerMode);

    // 启动时读取初值（系统已开启低电量）
    final initial = await PlatformBridge.readLowPowerMode();
    expect(initial, isTrue);
    config.setLowPowerMode(initial);
    expect(config.powerSave, isTrue);

    // 原生通知系统关闭低电量
    await messenger.handlePlatformMessage(
      'kuangdang/a11y',
      const StandardMethodCodec()
          .encodeMethodCall(const MethodCall('lowPowerModeChanged', false)),
      (_) {},
    );
    expect(config.powerSave, isFalse);
    expect(config.quality, RenderQuality.full);

    // 再次开启
    await messenger.handlePlatformMessage(
      'kuangdang/a11y',
      const StandardMethodCodec()
          .encodeMethodCall(const MethodCall('lowPowerModeChanged', true)),
      (_) {},
    );
    expect(config.powerSave, isTrue);
    expect(config.quality, RenderQuality.reduced);

    // ⚠️ 必须在本用例体内复位：binding 的 invariants 校验先于 tearDown 执行
    debugDefaultTargetPlatformOverride = null;
  });
}
