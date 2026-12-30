// G3：退出按钮与隐藏控件触控

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:kuangdang/core/journey/journey.dart';
import 'package:kuangdang/core/journey/segment.dart';
import 'package:kuangdang/features/player/player_controls.dart';
import 'package:kuangdang/features/player/player_screen.dart';
import 'package:kuangdang/main.dart' show prefsController;
import 'package:kuangdang/ui/a11y.dart';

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
        Segment(
          id: 's2',
          name: '第二段',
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

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await prefsController.load();
    await prefsController.clearProgress();
  });

  testWidgets('G3 退出按钮返回上一页并按当前路段与段内时间保存进度',
      (tester) async {
    await tester.pumpWidget(_host());
    await tester.tap(find.text('进入播放'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));

    expect(find.byIcon(Icons.arrow_back), findsOneWidget);

    await tester.tap(find.byIcon(Icons.arrow_back));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.text('进入播放'), findsOneWidget, reason: '应返回列表页');
    final memory = prefsController.prefs.memory;
    expect(memory.segmentId, 's1');
    expect(memory.elapsedSeconds, greaterThan(0));
  });

  testWidgets('G3 控件隐藏时不再拦截底部点击，单击画面可重新唤出',
      (tester) async {
    await tester.pumpWidget(_host());
    await tester.tap(find.text('进入播放'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 4));

    final controls = find.byType(PlayerControls);
    final engine = tester.widget<PlayerControls>(controls).engine;
    expect(tester.widget<PlayerControls>(controls).visible, isFalse,
        reason: '4 秒后控件应自动隐藏');
    expect(engine.isPaused, isFalse);

    // 点击原来控制栏所在位置（底部中央）
    final size = tester.getSize(find.byType(PlayerScreen));
    await tester.tapAt(Offset(size.width / 2, size.height - 56));
    await tester.pump();

    expect(engine.isPaused, isFalse, reason: '隐藏的暂停按钮不应被误触');
    expect(tester.widget<PlayerControls>(controls).visible, isTrue,
        reason: '单击画面应重新唤出控件');
  });
}
