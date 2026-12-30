// G12：拉萨抵达状态与完整抵达页

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:kuangdang/core/journey/journey.dart';
import 'package:kuangdang/core/journey/segment.dart';
import 'package:kuangdang/core/storage/preferences.dart';
import 'package:kuangdang/features/player/chapter_sheet.dart';
import 'package:kuangdang/features/player/player_controls.dart';
import 'package:kuangdang/features/player/player_screen.dart';
import 'package:kuangdang/main.dart' show prefsController;
import 'package:kuangdang/platform/display/keep_awake.dart';
import 'package:kuangdang/ui/a11y.dart';
import 'package:kuangdang/ui/theme/app_theme.dart';

const _wakelockChannel = MethodChannel('kuangdang/wakelock');
const _journeyId = 'g12-line';
const _arrivalFadeKey = ValueKey('arrivalFade');

Segment _seg(String id, String name) => Segment(
      id: id,
      name: name,
      durationMinutes: 1,
      baseSpeed: 1.0,
      layers: const {},
    );

Journey _journey({int count = 1}) => Journey(
      id: _journeyId,
      name: '成都 → 拉萨',
      subtitle: '测试',
      coverImage: '',
      isFree: true,
      transition: const TransitionSpec(durationSeconds: 2),
      segments: List.generate(
        count,
        (i) => _seg(
          's${i + 1}',
          count == 1 ? '第一段' : (i == 0 ? '第一段' : '拉萨 · 河谷'),
        ),
      ),
    );

Widget _host(Journey journey, {String? startSegmentId, double startSeconds = 0}) {
  return A11yScope(
    config: A11yConfig(),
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

/// 从距终点 0.05 s 处进入播放页（先让引擎 ticker 起跑，不提前触发抵达）
Future<void> _enterNearEnd(
  WidgetTester tester,
  Journey journey, {
  String? startSegmentId,
}) async {
  await tester.pumpWidget(
    _host(journey, startSegmentId: startSegmentId, startSeconds: 59.95),
  );
  await tester.tap(find.text('进入播放'));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 16));
}

/// 再推进 0.1 s 触发抵达（此刻开始 0.4 s 停顿）
Future<void> _triggerArrival(WidgetTester tester) async {
  await tester.pump(const Duration(milliseconds: 100));
  await tester.pump();
}

/// 等抵达页 0.4 s 停顿 + 0.8 s 淡入全部完成
Future<void> _settleArrival(WidgetTester tester) async {
  await tester.pump(const Duration(milliseconds: 500));
  await tester.pump(const Duration(milliseconds: 900));
  await tester.pump();
}

PlayerControls _controls(WidgetTester tester) =>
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

  testWidgets('G12 抵达后暂停并保持常亮关闭，0.4 s 停顿后 0.8 s 淡入', (tester) async {
    await _enterNearEnd(tester, _journey());
    final engine = _controls(tester).engine;

    expect(engine.isPaused, isFalse, reason: '进入时仍在播放');
    expect(calls.last, isTrue, reason: '播放中应保持常亮');

    await _triggerArrival(tester);
    expect(engine.isPaused, isTrue, reason: '抵达终点立即暂停');
    expect(calls.last, isFalse, reason: '抵达后应关闭常亮');
    expect(find.text('全程已看完'), findsNothing, reason: '0.4 s 停顿内不显示抵达页');

    // 停顿 250 ms：仍未到 0.4 s
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.text('全程已看完'), findsNothing);

    // 再 150 ms：到达 0.4 s，卡片挂载但透明度为 0
    await tester.pump(const Duration(milliseconds: 150));
    await tester.pump();
    expect(find.text('全程已看完'), findsOneWidget);
    expect(find.text('已抵达拉萨'), findsOneWidget);
    expect(find.text('再次出发'), findsOneWidget);
    expect(find.text('选择路段'), findsOneWidget);
    expect(find.text('返回线路'), findsOneWidget);

    var fade = tester.widget<FadeTransition>(
      find.byKey(_arrivalFadeKey),
    );
    expect(fade.opacity.value, closeTo(0, 0.001), reason: '淡入开始前透明度为 0');

    // 淡入进行到一半（0.4 s）：透明度介于 0 与 1 之间
    await tester.pump(const Duration(milliseconds: 400));
    fade = tester.widget<FadeTransition>(find.byKey(_arrivalFadeKey));
    expect(fade.opacity.value, greaterThan(0.1));
    expect(fade.opacity.value, lessThan(0.99));

    // 再 0.4 s：淡入完成
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    fade = tester.widget<FadeTransition>(find.byKey(_arrivalFadeKey));
    expect(fade.opacity.value, closeTo(1.0, 0.001));
  });

  testWidgets('G12 末段结束后停留在终点，不循环回第一段', (tester) async {
    final journey = _journey(count: 2);
    await _enterNearEnd(tester, journey, startSegmentId: 's2');
    final engine = _controls(tester).engine;

    await _triggerArrival(tester);
    await _settleArrival(tester);

    expect(find.text('已抵达拉萨'), findsOneWidget);
    expect(find.text('第 2/2 段'), findsOneWidget);
    expect(engine.currentSegment?.id, 's2');
    expect(engine.isPaused, isTrue);

    // 抵达后再等 10 s，仍应停在终点，不回环
    await tester.pump(const Duration(seconds: 10));
    await tester.pump();
    expect(engine.currentSegment?.id, 's2');
    expect(engine.isPaused, isTrue);
    expect(find.text('第 1/2 段'), findsNothing);
    expect(find.text('全程已看完'), findsOneWidget);
    expect(find.textContaining('2 个路段'), findsOneWidget);
  });

  testWidgets('G12 抵达后不响应背景点击唤出控件，返回线路可退出', (tester) async {
    final journey = _journey();
    await _enterNearEnd(tester, journey);
    final engine = _controls(tester).engine;

    await _triggerArrival(tester);
    await _settleArrival(tester);
    expect(find.text('全程已看完'), findsOneWidget);
    expect(_controls(tester).visible, isFalse, reason: '抵达后隐藏播放控件');

    // 点击卡片外背景：不唤出控件
    await tester.tapAt(const Offset(16, 16));
    await tester.pump(const Duration(milliseconds: 100));
    expect(_controls(tester).visible, isFalse, reason: '抵达页拦截背景点击');
    await tester.pump(const Duration(milliseconds: 500));
    expect(_controls(tester).visible, isFalse);

    // 退后台再回前台：仍不唤出控件、不自动续播、常亮保持关闭
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump(const Duration(milliseconds: 50));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump(const Duration(milliseconds: 50));
    expect(engine.isPaused, isTrue);
    expect(_controls(tester).visible, isFalse);
    expect(calls.last, isFalse);
    expect(find.text('全程已看完'), findsOneWidget);

    // 返回线路：退出播放页，保留完播状态
    await tester.tap(find.text('返回线路'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('进入播放'), findsOneWidget);
    expect(find.text('全程已看完'), findsNothing);
    expect(calls.last, isFalse);
    expect(
      prefsController.prefs.memory.statusFor(_journeyId, 's1'),
      SegmentWatchStatus.completed,
    );
  });

  testWidgets('G12 抵达页「再次出发」从第一段开头重新播放', (tester) async {
    final journey = _journey();
    await _enterNearEnd(tester, journey);
    final engine = _controls(tester).engine;

    await _triggerArrival(tester);
    await _settleArrival(tester);
    expect(find.text('全程已看完'), findsOneWidget);

    await tester.tap(find.text('再次出发'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.text('全程已看完'), findsNothing);
    expect(engine.isPaused, isFalse, reason: '再次出发应恢复播放');
    expect(engine.currentSegment?.id, 's1');
    expect(_controls(tester).visible, isTrue);
    expect(find.text('剩余 1:00'), findsOneWidget, reason: '应从第一段开头重新计时');
    expect(calls.last, isTrue, reason: '重新播放应恢复常亮');
    expect(find.text('第 1/1 段'), findsOneWidget);

    // 停顿计时器与淡入状态已清理，卡片不会再次弹出
    await tester.pump(const Duration(milliseconds: 800));
    expect(find.text('全程已看完'), findsNothing);
  });

  testWidgets('G12 抵达页「选择路段」可从列表重新选段', (tester) async {
    final journey = _journey(count: 2);
    await _enterNearEnd(tester, journey, startSegmentId: 's2');
    final engine = _controls(tester).engine;

    await _triggerArrival(tester);
    await _settleArrival(tester);
    expect(find.text('全程已看完'), findsOneWidget);

    await tester.tap(find.text('选择路段'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.byType(ChapterSheet), findsOneWidget);

    final sheet = find.byType(ChapterSheet);
    await tester.tap(find.descendant(of: sheet, matching: find.text('第一段')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump();

    expect(find.byType(ChapterSheet), findsNothing);
    expect(find.text('全程已看完'), findsNothing);
    expect(find.text('已抵达拉萨'), findsNothing);
    expect(engine.isPaused, isFalse);
    expect(engine.currentSegment?.id, 's1');
    expect(find.text('第 1/2 段'), findsOneWidget);
  });
}
