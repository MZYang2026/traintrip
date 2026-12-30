// G4：屏幕常亮与后台自动暂停

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:kuangdang/core/journey/journey.dart';
import 'package:kuangdang/core/journey/segment.dart';
import 'package:kuangdang/features/player/player_controls.dart';
import 'package:kuangdang/features/player/player_screen.dart';
import 'package:kuangdang/main.dart' show prefsController;
import 'package:kuangdang/platform/display/keep_awake.dart';
import 'package:kuangdang/ui/a11y.dart';

const _wakelockChannel = MethodChannel('kuangdang/wakelock');

Journey _journey() => const Journey(
      id: 'test-line',
      name: '测试线路',
      subtitle: '测试',
      coverImage: '',
      isFree: true,
      transition: TransitionSpec(),
      segments: [
        Segment(
          id: 's1',
          name: '第一段',
          durationMinutes: 10,
          baseSpeed: 1.0,
          layers: {},
        ),
      ],
    );

Widget _host() {
  final journey = _journey();
  return A11yScope(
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
}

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

  Future<void> enterPlayer(WidgetTester tester) async {
    await tester.pumpWidget(_host());
    await tester.tap(find.text('进入播放'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
  }

  testWidgets('G4 播放时开启常亮，暂停恢复息屏，继续后重新开启', (tester) async {
    await enterPlayer(tester);
    expect(calls, isNotEmpty);
    expect(calls.last, isTrue, reason: '播放中应禁止自动息屏');

    await tester.tap(find.byIcon(Icons.pause));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(calls.last, isFalse, reason: '暂停后应恢复系统息屏策略');

    await tester.tap(find.byIcon(Icons.play_arrow));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(calls.last, isTrue, reason: '继续播放后应重新常亮');
  });

  testWidgets('G4 退后台自动暂停并释放常亮，回来后不自动播放', (tester) async {
    await enterPlayer(tester);
    final controls = find.byType(PlayerControls);
    final engine = tester.widget<PlayerControls>(controls).engine;
    expect(engine.isPaused, isFalse);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(engine.isPaused, isTrue, reason: '退到后台应自动暂停');
    expect(calls.last, isFalse, reason: '后台不应保持常亮');
    expect(tester.widget<PlayerControls>(controls).visible, isTrue,
        reason: '暂停后控件应保持可见');

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(engine.isPaused, isTrue, reason: '回到前台不应自动继续播放');
    expect(calls.last, isFalse);

    await tester.tap(find.byIcon(Icons.play_arrow));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(engine.isPaused, isFalse);
    expect(calls.last, isTrue);
  });

  testWidgets('G4 退出播放后恢复系统息屏策略', (tester) async {
    await enterPlayer(tester);
    expect(calls.last, isTrue);

    await tester.tap(find.byIcon(Icons.arrow_back));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    expect(calls.last, isFalse);
  });
}
