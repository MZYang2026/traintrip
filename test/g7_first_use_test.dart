// G7：首页「开始旅途」入口与播放页首次使用提示

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:kuangdang/core/journey/journey.dart';
import 'package:kuangdang/core/journey/segment.dart';
import 'package:kuangdang/core/storage/preferences_controller.dart';
import 'package:kuangdang/features/journey_list/journey_list_screen.dart';
import 'package:kuangdang/features/journey_list/start_journey_card.dart';
import 'package:kuangdang/features/player/player_controls.dart';
import 'package:kuangdang/features/player/player_screen.dart';
import 'package:kuangdang/main.dart' show prefsController;
import 'package:kuangdang/ui/a11y.dart';
import 'package:kuangdang/ui/theme/app_theme.dart';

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

Widget _playerHost({Key? key}) {
  final journey = _journey();
  return A11yScope(
    config: A11yConfig(),
    child: MaterialApp(
      key: key,
      theme: AppTheme.dark(),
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

Widget _listHost() => A11yScope(
      config: A11yConfig(),
      child: MaterialApp(
        theme: AppTheme.dark(),
        home: const JourneyListScreen(),
      ),
    );

/// 等待线路资源异步载入完成（加载期间显示 CircularProgressIndicator）
Future<void> _pumpList(WidgetTester tester) async {
  await tester.pumpWidget(_listHost());
  for (var i = 0; i < 30; i++) {
    await tester.pump(const Duration(milliseconds: 100));
    if (find.byType(CircularProgressIndicator).evaluate().isEmpty) return;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    // ⚠️ rootBundle 会跨测试缓存 Future；上一个测试的缓存 Future 属于旧的 FakeAsync 区域，
    //    新测试里 await 它会永远挂起，导致线路列表一直停在 loading。
    rootBundle.clear();
    SharedPreferences.setMockInitialValues({});
    await prefsController.load();
    await prefsController.clearProgress();
  });

  testWidgets('G7 首页无进度时显示「开始旅途」', (tester) async {
    await _pumpList(tester);

    expect(find.text('开始旅途'), findsOneWidget);
    expect(find.text('继续观看'), findsNothing);
    expect(find.byType(StartJourneyCard), findsOneWidget);
  });

  testWidgets('G7 有观看记录时显示「继续观看」并隐藏「开始旅途」', (tester) async {
    prefsController.recordProgressNow(
      journeyId: 'chengdu-lhasa',
      segmentId: 'cp01',
      segmentDurationSeconds: 480,
      elapsedSeconds: 120,
      persist: true,
    );

    await _pumpList(tester);

    expect(find.text('继续观看'), findsOneWidget);
    expect(find.byType(StartJourneyCard), findsNothing);
    expect(find.text('开始旅途'), findsNothing);
  });

  testWidgets('G7 首次进入播放页，控件隐藏后提示一次「轻点画面显示控制」',
      (tester) async {
    await tester.pumpWidget(_playerHost());
    await tester.tap(find.text('进入播放'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    // 控件仍在显示阶段，不应提前出现提示
    expect(find.text('轻点画面显示控制'), findsNothing);

    // 3.5 秒后控件自动隐藏，提示随之出现
    await tester.pump(const Duration(seconds: 3));
    expect(find.text('轻点画面显示控制'), findsOneWidget);
    expect(prefsController.prefs.playerHintSeen, isTrue,
        reason: '提示展示后应立即持久化标记');

    // 轻点画面 → 控件唤出，提示消失
    final size = tester.getSize(find.byType(PlayerScreen));
    await tester.tapAt(Offset(size.width / 2, size.height / 2));
    await tester.pump();
    expect(find.text('轻点画面显示控制'), findsNothing);
    expect(
      tester.widget<PlayerControls>(find.byType(PlayerControls)).visible,
      isTrue,
    );

    // 卸载播放页，清理定时器
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  testWidgets('G7 再次进入播放页不再显示首次提示', (tester) async {
    // 先标记已看过提示
    await prefsController.markPlayerHintSeen();

    await tester.pumpWidget(_playerHost());
    await tester.tap(find.text('进入播放'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 6));

    expect(find.text('轻点画面显示控制'), findsNothing);
    expect(prefsController.prefs.playerHintSeen, isTrue);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  test('G7 首次提示标记会持久化', () async {
    expect(prefsController.prefs.playerHintSeen, isFalse);
    await prefsController.markPlayerHintSeen();

    final another = PreferencesController.shared();
    await another.load();
    expect(another.prefs.playerHintSeen, isTrue);
  });
}
