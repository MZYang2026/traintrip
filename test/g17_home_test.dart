// G17-B：首页两栏 / 宽屏 / 设置入口 / 状态胶囊接 G5 数据

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:kuangdang/core/storage/preferences.dart';
import 'package:kuangdang/features/journey_list/journey_list_screen.dart';
import 'package:kuangdang/features/journey_list/segment_card.dart';
import 'package:kuangdang/features/journey_list/start_journey_card.dart';
import 'package:kuangdang/features/journey_list/continue_card.dart';
import 'package:kuangdang/features/settings/settings_screen.dart';
import 'package:kuangdang/main.dart' show prefsController;
import 'package:kuangdang/ui/a11y.dart';
import 'package:kuangdang/ui/theme/app_theme.dart';
import 'package:kuangdang/ui/widgets/status_badge.dart';

Widget _listHost({Key? key}) => A11yScope(
      config: A11yConfig(),
      child: MaterialApp(
        key: key,
        theme: AppTheme.dark(),
        home: const JourneyListScreen(),
      ),
    );

Future<void> _pumpList(
  WidgetTester tester, {
  Size size = const Size(844, 390),
  Key? key,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(_listHost(key: key));
  for (var i = 0; i < 40; i++) {
    await tester.pump(const Duration(milliseconds: 100));
    if (find.byType(CircularProgressIndicator).evaluate().isEmpty) {
      await tester.pump(const Duration(milliseconds: 50));
      return;
    }
  }
}

void _seed(String segId, double elapsed, {double? duration, bool persist = false}) {
  prefsController.recordProgressNow(
    journeyId: 'chengdu-lhasa',
    segmentId: segId,
    segmentDurationSeconds: duration,
    elapsedSeconds: elapsed,
    persist: persist,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    rootBundle.clear();
    SharedPreferences.setMockInitialValues({});
    await prefsController.load();
    await prefsController.clearProgress();
  });

  testWidgets('手机横屏 844×390：一屏 5 个路段行 + 主行动卡，无溢出',
      (tester) async {
    await _pumpList(tester);

    expect(find.byType(SegmentCard), findsNWidgets(5));
    expect(find.byType(StartJourneyCard), findsOneWidget);
    expect(find.text('已看完 0 / 5 段'), findsOneWidget);
    expect(find.byIcon(Icons.settings_outlined), findsOneWidget);
    expect(find.text('未看'), findsNWidgets(5));

    // 5 行都在首屏内
    final cards = find.byType(SegmentCard);
    for (var i = 0; i < 5; i++) {
      final r = tester.getRect(cards.at(i));
      expect(r.bottom, lessThanOrEqualTo(390.01), reason: '第 ${i + 1} 行超出屏幕');
      expect(r.right, lessThanOrEqualTo(844.01));
    }
    final hero = tester.getRect(find.byType(StartJourneyCard));
    expect(hero.bottom, lessThanOrEqualTo(390.01));
    expect(hero.left, lessThanOrEqualTo(60));

    // 左主右辅：主卡在路段列表左侧，且宽度约 326
    expect(hero.width, closeTo(326, 1));
    final firstRow = tester.getRect(cards.first);
    expect(hero.right, lessThan(firstRow.left));
  });

  testWidgets('大屏手机横屏 956×440 仍走手机两栏（不误判为宽屏）',
      (tester) async {
    await _pumpList(tester, size: const Size(956, 440));

    final cards = tester.widgetList<SegmentCard>(find.byType(SegmentCard));
    expect(cards.length, 5);
    expect(cards.every((c) => !c.wide), isTrue,
        reason: '高度不足 600 时不应使用 iPad 网格布局');
    expect(find.text('全程进度'), findsNothing);
    for (var i = 0; i < 5; i++) {
      expect(tester.getRect(find.byType(SegmentCard).at(i)).bottom,
          lessThanOrEqualTo(440.01));
    }
    expect(tester.getRect(find.byType(StartJourneyCard)).bottom,
        lessThanOrEqualTo(440.01));
  });

  testWidgets('状态胶囊接 G5：观看中 42% / 已看完 / 未看，并高亮当前行',
      (tester) async {
    // cp02 12 分钟，705.6s 达到 97% → 已看完；cp01 8 分钟，201.6s = 42%（最后写入 → 记忆停在该段）
    _seed('cp02', 705.6, duration: 720);
    _seed('cp01', 201.6, duration: 480);

    await _pumpList(tester);

    expect(find.text('观看中 42%'), findsOneWidget);
    expect(find.text('已看完'), findsOneWidget);
    expect(find.text('未看'), findsNWidgets(3));
    expect(find.text('已看完 1 / 5 段'), findsOneWidget);
    // 有可继续进度 → 显示继续观看主卡
    expect(find.byType(ContinueCard), findsOneWidget);
    expect(find.byType(StartJourneyCard), findsNothing);
    expect(find.text('上次看到 03:21 · 剩余 5 分钟'), findsOneWidget);

    // 当前停留路段 cp01（记忆在 cp01）→ 只有它被标为 current
    final cards = tester
        .widgetList<SegmentCard>(find.byType(SegmentCard))
        .toList();
    final currentFlags = cards.map((c) => c.current).toList();
    expect(currentFlags, [true, false, false, false, false]);
  });

  testWidgets('宽屏 1194×834：2 列网格 5 张宽卡 + 全程进度卡',
      (tester) async {
    _seed('cp01', 470, duration: 480); // 已看完
    _seed('cp02', 300, duration: 720);
    await _pumpList(tester, size: const Size(1194, 834));

    final cards = find.byType(SegmentCard);
    expect(cards, findsNWidgets(5));
    expect(
      tester.widgetList<SegmentCard>(cards).every((c) => c.wide),
      isTrue,
    );
    expect(find.text('全程进度'), findsOneWidget);
    expect(find.text('路段'), findsOneWidget);
    // 前两行各 2 张，第 5 张左对齐单独一格
    final r0 = tester.getRect(cards.at(0));
    final r1 = tester.getRect(cards.at(1));
    final r4 = tester.getRect(cards.at(4));
    expect(r0.top, closeTo(r1.top, 0.5));
    expect(r0.left, lessThan(r1.left));
    expect(r4.top, greaterThan(r1.bottom));
    expect(r4.left, closeTo(r0.left, 0.5));

    for (var i = 0; i < 5; i++) {
      final r = tester.getRect(cards.at(i));
      expect(r.bottom, lessThanOrEqualTo(834.01));
      expect(r.right, lessThanOrEqualTo(1194.01));
    }
  });

  testWidgets('首页设置齿轮可进入设置页并返回', (tester) async {
    await _pumpList(tester);

    await tester.tap(find.byIcon(Icons.settings_outlined));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.byType(SettingsScreen), findsOneWidget);
    expect(find.text('设置'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.chevron_left));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pump(const Duration(milliseconds: 350));
    tester.takeException();

    expect(find.byType(SettingsScreen), findsNothing);
    expect(find.byType(JourneyListScreen), findsOneWidget);
    expect(find.byType(SegmentCard), findsNWidgets(5));
  });

  testWidgets('设置页清除进度后返回首页，主卡与状态即时刷新', (tester) async {
    _seed('cp01', 201.6, duration: 480);
    await _pumpList(tester);
    expect(find.byType(ContinueCard), findsOneWidget);

    await tester.tap(find.byIcon(Icons.settings_outlined));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    await tester.tap(find.text('清除播放进度'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('清除播放进度？'), findsOneWidget);
    await tester.tap(find.text('确定'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    await tester.tap(find.byIcon(Icons.chevron_left));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.byType(StartJourneyCard), findsOneWidget);
    expect(find.byType(ContinueCard), findsNothing);
    expect(find.text('未看'), findsNWidgets(5));
    expect(find.text('已看完 0 / 5 段'), findsOneWidget);
  });

  testWidgets('StatusBadge：未解锁优先于状态显示', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Center(
            child: StatusBadge(
              status: SegmentWatchStatus.watching,
              progress: 0.5,
              locked: true,
            ),
          ),
        ),
      ),
    );
    expect(find.text('未解锁'), findsOneWidget);
    expect(find.text('观看中 50%'), findsNothing);
  });
}
