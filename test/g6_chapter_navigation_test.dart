// G6：章节导航、路段列表与完播后再次出发

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:kuangdang/core/engine/segment_transition.dart';
import 'package:kuangdang/core/journey/journey.dart';
import 'package:kuangdang/core/journey/segment.dart';
import 'package:kuangdang/core/storage/preferences.dart';
import 'package:kuangdang/features/player/chapter_sheet.dart';
import 'package:kuangdang/features/player/player_controls.dart';
import 'package:kuangdang/features/player/player_screen.dart';
import 'package:kuangdang/main.dart' show prefsController;
import 'package:kuangdang/ui/a11y.dart';

const _journeyId = 'g6-line';

Segment _seg(String id, String name, int minutes) => Segment(
      id: id,
      name: name,
      durationMinutes: minutes,
      baseSpeed: 1.0,
      layers: const {},
    );

Journey _journey({int minutes = 10, int count = 2}) => Journey(
      id: _journeyId,
      name: '测试线路',
      subtitle: '测试',
      coverImage: '',
      isFree: true,
      transition: const TransitionSpec(durationSeconds: 2),
      segments: List.generate(
        count,
        (i) => _seg('s${i + 1}', i == 0 ? '第一段' : '第二段', minutes),
      ),
    );

Widget _host(Journey journey) {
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

Future<void> _enterPlayer(WidgetTester tester, Journey journey) async {
  await tester.pumpWidget(_host(journey));
  await tester.tap(find.text('进入播放'));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 200));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await prefsController.load();
    await prefsController.clearProgress();
  });

  group('段落控制器：章节跳转与完播停留', () {
    test('末段到终点后停留，不自动循环回首段', () {
      final c = SegmentTransitionController.manual(
        segments: [_seg('cp01', '一', 1), _seg('cp02', '二', 1)],
        spec: const TransitionSpec(durationSeconds: 2),
        stopAtEnd: true,
      );

      c.tickForTest(60); // cp01 结束 → 过渡到 cp02
      expect(c.index, 1);
      c.tickForTest(2.5); // 过渡结束
      c.tickForTest(60); // cp02 到达终点

      expect(c.isCompleted, isTrue);
      expect(c.index, 1, reason: '末段结束应停留在末段，不应绕回首段');
      final s = c.state;
      expect(s.phase, TransitionPhase.completed);
      expect(s.segment.id, 'cp02');
      expect(s.localSeconds, closeTo(60, 1e-6));
    });

    test('restartCurrent 可从完播状态重新开始', () {
      final c = SegmentTransitionController.manual(
        segments: [_seg('cp01', '一', 1)],
        spec: const TransitionSpec(durationSeconds: 2),
        stopAtEnd: true,
      );
      c.tickForTest(60);
      expect(c.isCompleted, isTrue);

      c.restartCurrent();
      expect(c.isCompleted, isFalse);
      expect(c.state.phase, TransitionPhase.idle);
      expect(c.state.localSeconds, closeTo(0, 1e-6));
    });

    test('手动跳段可立即切换并指定起始位置', () {
      final c = SegmentTransitionController.manual(
        segments: [_seg('cp01', '一', 1), _seg('cp02', '二', 2)],
        spec: const TransitionSpec(durationSeconds: 2),
      );
      c.tickForTest(10);

      c.jumpTo(1, animate: false, startSeconds: 45);
      final s = c.state;
      expect(c.index, 1);
      expect(s.segment.id, 'cp02');
      expect(s.isTransitioning, isFalse, reason: '章节跳转不应卡在淡化过渡');
      expect(s.localSeconds, closeTo(45, 1e-6));
    });
  });

  testWidgets('G6 顶部显示第 x/y 段，上一段/下一段可切换', (tester) async {
    await _enterPlayer(tester, _journey());

    expect(find.text('第 1/2 段'), findsOneWidget);
    expect(find.text('第一段'), findsOneWidget);
    expect(find.textContaining('剩余 '), findsOneWidget);

    // 下一段（G9：手动跳段为 0.7s 交叉淡化，HUD 在过渡结束后更新）
    await tester.tap(find.byIcon(Icons.skip_next));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump();

    final controls = find.byType(PlayerControls);
    final engine = tester.widget<PlayerControls>(controls).engine;
    expect(find.text('第 2/2 段'), findsOneWidget);
    expect(find.text('第二段'), findsOneWidget);
    expect(engine.currentSegment?.id, 's2');

    // 末段再点下一段应无变化
    await tester.tap(find.byIcon(Icons.skip_next));
    await tester.pump();
    expect(find.text('第 2/2 段'), findsOneWidget);
    expect(engine.currentSegment?.id, 's2');

    // 上一段返回
    await tester.tap(find.byIcon(Icons.skip_previous));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump();
    expect(find.text('第 1/2 段'), findsOneWidget);
    expect(engine.currentSegment?.id, 's1');
  });

  testWidgets('G6 路段列表显示状态，已看完路段可再次观看', (tester) async {
    // 预置 s1 已看完
    prefsController.recordProgressNow(
      journeyId: _journeyId,
      segmentId: 's1',
      segmentDurationSeconds: 600,
      elapsedSeconds: 600,
      persist: true,
    );

    await _enterPlayer(tester, _journey());
    final controls = find.byType(PlayerControls);
    final engine = tester.widget<PlayerControls>(controls).engine;

    // 先切到第二段，让 s1 成为「已看完」的非当前段
    // （G9：手动跳段需要等 0.7s 过渡结束，期间路段列表入口置灰）
    await tester.tap(find.byIcon(Icons.skip_next));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump();

    // 打开路段列表
    await tester.tap(find.byIcon(Icons.format_list_bulleted));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));

    expect(find.byType(ChapterSheet), findsOneWidget);
    expect(engine.isPaused, isTrue, reason: '选段期间应暂停播放');
    expect(find.text('再次观看'), findsOneWidget, reason: '已看完路段应有再次观看入口');

    final sheet = find.byType(ChapterSheet);
    expect(find.descendant(of: sheet, matching: find.text('第一段')), findsOneWidget);
    expect(find.descendant(of: sheet, matching: find.text('第二段')), findsOneWidget);

    // 点击已看完的第一段 → 从 0 重看
    await tester.tap(
      find.descendant(of: sheet, matching: find.text('第一段')),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump();
    await tester.pump();

    expect(find.byType(ChapterSheet), findsNothing);
    expect(engine.isPaused, isFalse, reason: '选段结束后应恢复播放');
    expect(engine.currentSegment?.id, 's1');
    expect(find.text('第 1/2 段'), findsOneWidget);
    expect(find.text('剩余 10:00'), findsOneWidget);
  });

  testWidgets('G6 播完最后一段显示抵达页，点击再次出发从第一段重播', (tester) async {
    await _enterPlayer(tester, _journey(minutes: 1, count: 1));
    final controls = find.byType(PlayerControls);
    final engine = tester.widget<PlayerControls>(controls).engine;

    // 推进超过 1 分钟到达终点
    await tester.pump(const Duration(seconds: 61));
    await tester.pump();
    await tester.pump();

    // G12：抵达后先停顿 0.4 s，再 0.8 s 淡入抵达页
    expect(find.text('全程已看完'), findsNothing, reason: '抵达瞬间尚未显示卡片');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 800));

    expect(find.text('全程已看完'), findsOneWidget);
    expect(find.text('再次出发'), findsOneWidget);
    expect(engine.isPaused, isTrue, reason: '完播后应停在终点');
    expect(
      prefsController.prefs.memory.statusFor(_journeyId, 's1'),
      SegmentWatchStatus.completed,
    );

    await tester.tap(find.text('再次出发'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.text('全程已看完'), findsNothing);
    expect(engine.isPaused, isFalse);
    expect(engine.currentSegment?.id, 's1');
    expect(find.text('第 1/1 段'), findsOneWidget);
    expect(find.text('剩余 1:00'), findsOneWidget);
  });
}
