// G17-C：设置页两栏 / 统计口径 / 可读副标题 / 版本号自动读取

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:kuangdang/core/journey/journey.dart';
import 'package:kuangdang/core/journey/segment.dart';
import 'package:kuangdang/core/storage/preferences.dart';
import 'package:kuangdang/features/settings/settings_screen.dart';
import 'package:kuangdang/main.dart' show prefsController;
import 'package:kuangdang/ui/app_version.dart';
import 'package:kuangdang/ui/theme/app_theme.dart';

Journey _journey() => const Journey(
      id: 'chengdu-lhasa',
      name: '成都 → 拉萨',
      subtitle: '世界最高铁路 · 跨越四级台阶',
      coverImage: '',
      isFree: true,
      transition: TransitionSpec(),
      segments: [
        Segment(
          id: 'cp01',
          name: '成都平原',
          durationMinutes: 8,
          baseSpeed: 1.0,
          layers: {},
        ),
        Segment(
          id: 'cp02',
          name: '雅安 · 峡谷',
          durationMinutes: 12,
          baseSpeed: 1.0,
          layers: {},
        ),
        Segment(
          id: 'cp03',
          name: '康定 · 高原',
          durationMinutes: 10,
          baseSpeed: 1.0,
          layers: {},
        ),
        Segment(
          id: 'cp04',
          name: '林芝 · 峡谷森林',
          durationMinutes: 11,
          baseSpeed: 1.0,
          layers: {},
        ),
        Segment(
          id: 'cp05',
          name: '拉萨 · 河谷',
          durationMinutes: 10,
          baseSpeed: 1.0,
          layers: {},
        ),
      ],
    );

Future<AppVersionInfo> _fakeVersion() async =>
    const AppVersionInfo(version: '1.1.0', buildNumber: '4');

Widget _host({AppVersionLoader? loader}) => MaterialApp(
      theme: AppTheme.dark(),
      home: SettingsScreen(
        controller: prefsController,
        journey: _journey(),
        versionLoader: loader ?? _fakeVersion,
      ),
    );

Future<void> _pumpSettings(
  WidgetTester tester, {
  Size size = const Size(844, 390),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(_host());
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 50));
}

void _seed(String segId, double elapsed, {double? duration}) {
  prefsController.recordProgressNow(
    journeyId: 'chengdu-lhasa',
    segmentId: segId,
    segmentDurationSeconds: duration,
    elapsedSeconds: elapsed,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    rootBundle.clear();
    SharedPreferences.setMockInitialValues({});
    await prefsController.load();
    await prefsController.clearProgress();
    await prefsController.setRememberProgress(true);
  });

  testWidgets('手机横屏 844×390：两栏一屏放下全部条目，无溢出', (tester) async {
    await _pumpSettings(tester);

    for (final label in [
      '画面',
      '旅途',
      '素材质量',
      '强制省电模式',
      '旅途事件',
      '天气效果',
      '记住播放进度',
      '已看完',
      '累计观看',
      '清除播放进度',
      '恢复默认设置',
    ]) {
      final f = find.text(label);
      expect(f, findsOneWidget, reason: '缺少「$label」');
      final r = tester.getRect(f);
      expect(r.bottom, lessThanOrEqualTo(390.01), reason: '「$label」超出屏幕');
      expect(r.right, lessThanOrEqualTo(844.01));
    }

    // 两栏：左「画面」、右「旅途」，左栏更靠左
    final leftLabel = tester.getRect(find.text('画面'));
    final rightLabel = tester.getRect(find.text('旅途'));
    expect(leftLabel.left, lessThan(rightLabel.left));
    expect(leftLabel.top, closeTo(rightLabel.top, 1));

    // 版本号自动读取（来自 loader，不再硬编码 1.0.0 (1)）
    expect(find.textContaining('v1.1.0 (4)', findRichText: true), findsOneWidget);
    expect(find.textContaining('v1.0.0', findRichText: true), findsNothing);
  });

  testWidgets('「记住播放进度」副标题可读：路段名 + 分:秒', (tester) async {
    _seed('cp02', 302, duration: 720);
    await _pumpSettings(tester);

    expect(find.text('上次看到 · 雅安 · 峡谷 05:02'), findsOneWidget);
    expect(find.textContaining('第 302 秒'), findsNothing);
    expect(find.textContaining('cp02'), findsNothing);
  });

  testWidgets('统计改为 G5 口径：已看完 x / 5 段 + 累计观看', (tester) async {
    _seed('cp01', 400, duration: 480);
    _seed('cp01', 470, duration: 480); // 达到 97% → 已看完；累计 +30 秒
    await _pumpSettings(tester);

    expect(find.text('已看完'), findsOneWidget);
    expect(find.text('1'), findsOneWidget);
    expect(find.text('/ 5 段'), findsOneWidget);
    expect(find.text('累计观看'), findsOneWidget);
    expect(find.text('30'), findsOneWidget);
    // 旧口径「看过路段」不再出现
    expect(find.text('看过路段'), findsNothing);
    expect(find.text('累计时长'), findsNothing);
  });

  testWidgets('重置为弱化文字操作，点击仍弹确认框并可清除进度', (tester) async {
    _seed('cp02', 302, duration: 720);
    await _pumpSettings(tester);
    expect(find.text('上次看到 · 雅安 · 峡谷 05:02'), findsOneWidget);

    await tester.tap(find.text('清除播放进度'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('清除播放进度？'), findsOneWidget);

    await tester.tap(find.text('确定'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    expect(find.text('下次打开可从上次的路段继续'), findsOneWidget);
    expect(prefsController.prefs.memory.hasProgress, isFalse);
  });

  testWidgets('宽屏 1194×834：同一两栏结构，内容居中不溢出', (tester) async {
    await _pumpSettings(tester, size: const Size(1194, 834));

    expect(find.text('画面'), findsOneWidget);
    expect(find.text('旅途'), findsOneWidget);
    expect(find.text('清除播放进度'), findsOneWidget);
    // 内容最大宽 1100 居中：两侧留白 ≈ (1194 - 1100) / 2 + 内边距
    final left = tester.getRect(find.text('画面'));
    final right = tester.getRect(find.text('旅途'));
    expect(left.left, greaterThan(40));
    expect(right.right, lessThan(1194 - 40));
    expect(left.left, lessThan(80));
  });

  group('纯函数', () {
    test('formatClock', () {
      expect(formatClock(302), '05:02');
      expect(formatClock(0), '00:00');
      expect(formatClock(59.9), '00:59');
      expect(formatClock(-3), '00:00');
    });

    test('progressSubtitle 无进度时回退默认文案', () {
      expect(progressSubtitle(PlaybackMemory.empty, _journey()),
          '下次打开可从上次的路段继续');
    });

    test('progressSubtitle 找不到线路名时回退路段 ID', () {
      const m = PlaybackMemory(
        journeyId: 'chengdu-lhasa',
        segmentId: 'cp02',
        elapsedSeconds: 302,
      );
      expect(progressSubtitle(m, null), '上次看到 · cp02 05:02');
    });

    test('AppVersionInfo.display', () {
      expect(
        const AppVersionInfo(version: '1.1.0', buildNumber: '4').display,
        'v1.1.0 (4)',
      );
      expect(const AppVersionInfo(version: '1.1.0', buildNumber: '').display,
          'v1.1.0');
      expect(AppVersionInfo.unknown.isKnown, isFalse);
    });
  });
}
