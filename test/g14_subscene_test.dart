// G14：前半程子场景（cp01 成都平原、cp02 雅安峡谷、cp03 康定高原）
//   · 节点文案淡入 0.4s / 停留 4.0s / 淡出 0.4s
//   · 事件进行时不新弹文案；正在显示时淡出让位且不补播
//   · 退后台 / 路段过渡 / 抵达 / 打开路段列表时中断且不补播
//   · 轻量路线进度：5 个路段 × 3 个节点共 15 个位置

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:kuangdang/core/journey/journey.dart';
import 'package:kuangdang/core/journey/segment.dart';
import 'package:kuangdang/core/journey/subscene.dart';
import 'package:kuangdang/features/player/chapter_sheet.dart';
import 'package:kuangdang/features/player/player_controls.dart';
import 'package:kuangdang/features/player/player_screen.dart';
import 'package:kuangdang/features/player/subscene_overlay.dart';
import 'package:kuangdang/main.dart' show prefsController;
import 'package:kuangdang/ui/a11y.dart';
import 'package:kuangdang/ui/theme/app_theme.dart';

SubsceneNode _node(
  String id,
  double start,
  double end,
  double showAt, {
  String? title,
  String? subtitle,
}) =>
    SubsceneNode(
      id: id,
      title: title ?? '标题-$id',
      subtitle: subtitle ?? '副文案-$id',
      startSeconds: start,
      endSeconds: end,
      displayAtSeconds: showAt,
    );

Segment _seg(
  String id,
  int minutes, {
  List<SubsceneNode> nodes = const [],
  String name = '',
}) =>
    Segment(
      id: id,
      name: name.isEmpty ? id : name,
      durationMinutes: minutes,
      baseSpeed: 1.0,
      layers: const {},
      subscenes: nodes,
    );

Journey _journey(List<Segment> segs) => Journey(
      id: 'g14-line',
      name: '成都 → 拉萨',
      subtitle: '测试',
      coverImage: '',
      isFree: true,
      transition: const TransitionSpec(durationSeconds: 2),
      segments: segs,
    );

/// 简单的测试线路：每段 1 分钟，首段 3 个节点，文案在 1s 出现
Journey _fastJourney() => _journey([
      _seg('s1', 1, name: '第一段', nodes: [
        _node('s1-1', 0, 20, 1, title: '平原田野', subtitle: '田野向后退去，远处的山脊还笼着薄雾。'),
        _node('s1-2', 20, 40, 22),
        _node('s1-3', 40, 60, 42),
      ]),
      _seg('s2', 1, name: '第二段'),
      _seg('s3', 1, name: '第三段'),
      _seg('s4', 1, name: '第四段'),
      _seg('s5', 1, name: '第五段'),
    ]);

Widget _host(Journey journey) => A11yScope(
      config: A11yConfig(),
      child: MaterialApp(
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

Future<void> _enterPlayer(WidgetTester tester, Journey journey) async {
  await tester.pumpWidget(_host(journey));
  await tester.tap(find.text('进入播放'));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
}

Future<void> _pumpFrames(WidgetTester tester, int count,
    {int ms = 100}) async {
  for (var i = 0; i < count; i++) {
    await tester.pump(Duration(milliseconds: ms));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await prefsController.load();
    await prefsController.clearProgress();
  });

  group('G14 实际线路配置', () {
    test('cp01–cp03 各有 3 个子场景节点，文案与时间符合 G13', () async {
      rootBundle.clear();
      final j = await Journey.load('chengdu-lhasa.json');
      expect(j.segments.length, 5);

      final cp01 = j.segments[0];
      expect(cp01.subscenes.map((n) => n.title).toList(),
          ['平原田野', '浅丘与河湾', '平原尽头']);
      expect(cp01.subscenes.map((n) => n.startSeconds).toList(),
          [0, 170, 350]);
      expect(cp01.subscenes.map((n) => n.endSeconds).toList(),
          [170, 350, 480]);
      expect(cp01.subscenes.map((n) => n.displayAtSeconds).toList(),
          [8, 172, 352]);
      expect(cp01.narration, contains('田野'));
      expect(cp01.narration, isNot(contains('果园')));

      final cp02 = j.segments[1];
      expect(cp02.subscenes.map((n) => n.title).toList(),
          ['山间梯田', '深切峡谷', '雨雾山脊']);
      expect(cp02.subscenes.map((n) => n.startSeconds).toList(),
          [0, 250, 540]);
      expect(cp02.subscenes.map((n) => n.endSeconds).toList(),
          [250, 540, 720]);
      expect(cp02.subscenes.map((n) => n.displayAtSeconds).toList(),
          [2, 252, 542]);

      final cp03 = j.segments[2];
      expect(cp03.subscenes.map((n) => n.title).toList(),
          ['雪山初现', '草甸上的牦牛', '经幡与雪峰']);
      expect(cp03.subscenes.map((n) => n.startSeconds).toList(),
          [0, 180, 430]);
      expect(cp03.subscenes.map((n) => n.endSeconds).toList(),
          [180, 430, 600]);
      expect(cp03.subscenes.map((n) => n.displayAtSeconds).toList(),
          [2, 182, 432]);

      // G14 只实现前半程；后半程留给 G15
      expect(j.segments[3].subscenes, isEmpty);
      expect(j.segments[4].subscenes, isEmpty);

      // 子场景校验不应产生任何问题
      final subIssues = j
          .validate()
          .where((i) => i.contains('子场景'))
          .toList();
      expect(subIssues, isEmpty);

      // 节点连续覆盖整段，且显示时刻都在节点内
      for (final seg in j.segments.take(3)) {
        expect(seg.subscenes.first.startSeconds, 0);
        expect(seg.subscenes.last.endSeconds, seg.durationSeconds);
        for (final n in seg.subscenes) {
          expect(n.validate(seg.durationSeconds), isEmpty);
        }
      }
    });

    test('校验能发现缺失标题、越界与不连续节点', () {
      final bad = _node('bad', 0, 10, 20, title: ' ');
      expect(bad.validate(60).any((s) => s.contains('缺少标题')), isTrue);
      expect(bad.validate(60).any((s) => s.contains('文案时间不在节点内')), isTrue);

      final gapSeg = _seg('g', 1, nodes: [
        _node('a', 0, 20, 2),
        _node('b', 25, 60, 27),
      ]);
      final issues = gapSeg.validate();
      expect(issues.any((i) => i.contains('不连续')), isTrue);
      expect(issues.any((i) => i.contains('覆盖到路段末尾')), isFalse);

      final shortSeg = _seg('s', 1, nodes: [
        _node('a', 0, 30, 2),
        _node('b', 30, 50, 32),
      ]);
      expect(shortSeg.validate().any((i) => i.contains('覆盖到路段末尾')), isTrue);
    });
  });

  group('G14 叙事状态机：淡入 / 停留 / 淡出', () {
    test('0.4s 淡入、4.0s 停留、0.4s 淡出，之后不再显示', () {
      final seg = _seg('p', 8, nodes: [
        _node('p-1', 0, 170, 8),
        _node('p-2', 170, 350, 172),
      ]);
      final n = SubsceneNarrator();

      expect(n.update(segment: seg, localSeconds: 7.9, eventActive: false),
          isNull);
      expect(n.update(segment: seg, localSeconds: 8.0, eventActive: false),
          isNull, reason: '淡入起点透明度为 0，不挂载');

      final half = n.update(segment: seg, localSeconds: 8.2, eventActive: false)!;
      expect(half.opacity, closeTo(0.5, 1e-6));
      expect(half.node.title, '标题-p-1');
      expect(half.nodeIndex, 0);

      final full = n.update(segment: seg, localSeconds: 8.4, eventActive: false)!;
      expect(full.opacity, closeTo(1.0, 1e-6));
      expect(
        n.update(segment: seg, localSeconds: 12.3, eventActive: false)!.opacity,
        closeTo(1.0, 1e-6),
      );

      final out = n.update(segment: seg, localSeconds: 12.6, eventActive: false)!;
      expect(out.opacity, closeTo(0.5, 1e-6));
      expect(n.update(segment: seg, localSeconds: 12.8, eventActive: false),
          isNull);
      expect(n.update(segment: seg, localSeconds: 13.5, eventActive: false),
          isNull);

      // 下一节点在 172s 重新出现（先经过显示时刻开始淡入）
      expect(n.update(segment: seg, localSeconds: 171.9, eventActive: false),
          isNull);
      expect(n.update(segment: seg, localSeconds: 172.0, eventActive: false),
          isNull);
      final second =
          n.update(segment: seg, localSeconds: 172.2, eventActive: false)!;
      expect(second.node.id, 'p-2');
      expect(second.opacity, closeTo(0.5, 1e-6));
    });

    test('暂停时同一段内时间不推进透明度，恢复后继续', () {
      final seg = _seg('p', 8, nodes: [_node('p-1', 0, 170, 8)]);
      final n = SubsceneNarrator();
      n.update(segment: seg, localSeconds: 8.0, eventActive: false);
      final a = n.update(segment: seg, localSeconds: 8.2, eventActive: false)!;
      // 暂停 = 多次调用传入同一个 localSeconds
      for (var i = 0; i < 10; i++) {
        final paused =
            n.update(segment: seg, localSeconds: 8.2, eventActive: false)!;
        expect(paused.opacity, closeTo(a.opacity, 1e-9));
      }
      // 恢复后继续淡入
      final b = n.update(segment: seg, localSeconds: 8.4, eventActive: false)!;
      expect(b.opacity, greaterThan(a.opacity));
    });

    test('进入新段时若已越过文案窗口则不补播，换景后的开头可显示', () {
      final oldSeg = _seg('p1', 8, nodes: [_node('p1-1', 0, 170, 8)]);
      final newSeg = _seg('p2', 12, nodes: [_node('p2-1', 0, 250, 2)]);
      final n = SubsceneNarrator();

      // 从中间进入旧段（100s，已过 8~12.8s 文案窗口）→ 不显示
      expect(n.update(segment: oldSeg, localSeconds: 100, eventActive: false),
          isNull);

      // 模拟 cp01→cp02 过渡结束：新段局部时间约 2.1s（文案 showAt=2）
      // 过渡刚结束时应从透明度 0 开始淡入，而不是直接跳过
      expect(n.update(segment: newSeg, localSeconds: 2.1, eventActive: false),
          isNull);
      final shown =
          n.update(segment: newSeg, localSeconds: 2.3, eventActive: false)!;
      expect(shown.node.id, 'p2-1');
      expect(shown.opacity, closeTo(0.5, 1e-6));
    });

    test('reset 后同一节点重播可再次显示', () {
      final seg = _seg('p', 8, nodes: [_node('p-1', 0, 170, 8)]);
      final n = SubsceneNarrator();
      n.update(segment: seg, localSeconds: 8.0, eventActive: false);
      expect(n.update(segment: seg, localSeconds: 8.4, eventActive: false)!
          .opacity, closeTo(1.0, 1e-6));
      expect(n.dismissCurrent(), isTrue);
      expect(n.update(segment: seg, localSeconds: 8.5, eventActive: false),
          isNull);

      n.reset();
      expect(n.update(segment: seg, localSeconds: 8.4, eventActive: false),
          isNull, reason: 'reset 后重新淡入，起点透明度为 0');
      expect(n.update(segment: seg, localSeconds: 8.8, eventActive: false)!
          .opacity, closeTo(1.0, 1e-6));
    });
  });

  group('G14 事件避让与中断', () {
    test('事件进行中不新弹文案，事件结束后也不补播', () {
      final seg = _seg('p', 8, nodes: [_node('p-1', 0, 170, 8)]);
      final n = SubsceneNarrator();
      expect(n.update(segment: seg, localSeconds: 7.9, eventActive: false),
          isNull);

      // 文案时刻正遇事件：不显示
      expect(n.update(segment: seg, localSeconds: 8.2, eventActive: true),
          isNull);
      // 事件已结束：同一节点不补播
      expect(n.update(segment: seg, localSeconds: 8.5, eventActive: false),
          isNull);
      expect(n.update(segment: seg, localSeconds: 10.0, eventActive: false),
          isNull);

      // 下一节点仍可正常显示
      final seg2 = _seg('p', 8, nodes: [
        _node('p-1', 0, 170, 8),
        _node('p-2', 170, 350, 172),
      ]);
      final n2 = SubsceneNarrator();
      expect(n2.update(segment: seg2, localSeconds: 171.9, eventActive: false),
          isNull);
      expect(n2.update(segment: seg2, localSeconds: 172.0, eventActive: false),
          isNull);
      expect(n2.update(segment: seg2, localSeconds: 172.2, eventActive: false)!
          .node
          .id, 'p-2');
    });

    test('文案显示中遇到事件：0.25s 淡出让位，事件结束后不恢复', () {
      final seg = _seg('p', 8, nodes: [_node('p-1', 0, 170, 8)]);
      final n = SubsceneNarrator();
      n.update(segment: seg, localSeconds: 8.0, eventActive: false);
      expect(n.update(segment: seg, localSeconds: 8.4, eventActive: false)!
          .opacity, closeTo(1.0, 1e-6));

      // 事件开始：本帧仍为 1，随后 0.25s 内淡出
      expect(n.update(segment: seg, localSeconds: 9.0, eventActive: true)!
          .opacity, closeTo(1.0, 1e-6));
      final mid = n.update(segment: seg, localSeconds: 9.125, eventActive: true)!;
      expect(mid.opacity, closeTo(0.5, 1e-6));
      expect(n.update(segment: seg, localSeconds: 9.25, eventActive: true),
          isNull);

      // 事件结束也不恢复
      expect(n.update(segment: seg, localSeconds: 9.5, eventActive: false),
          isNull);
    });

    test('dismissCurrent 立即结束并标记当前节点不补播', () {
      final seg = _seg('p', 8, nodes: [
        _node('p-1', 0, 170, 8),
        _node('p-2', 170, 350, 172),
      ]);
      final n = SubsceneNarrator();
      n.update(segment: seg, localSeconds: 8.0, eventActive: false);
      expect(n.update(segment: seg, localSeconds: 8.4, eventActive: false),
          isNotNull);
      expect(n.dismissCurrent(), isTrue);
      expect(n.update(segment: seg, localSeconds: 8.5, eventActive: false),
          isNull);

      // 即使还在 pending 阶段被中断，也不补播
      final p = SubsceneNarrator();
      expect(p.update(segment: seg, localSeconds: 171.0, eventActive: false),
          isNull);
      expect(p.dismissCurrent(), isFalse);
      expect(p.update(segment: seg, localSeconds: 172.2, eventActive: false),
          isNull);
    });
  });

  group('G14 播放页文案与路线进度', () {
    testWidgets('节点到达显示时间后出现文案，暂停时透明度冻结', (tester) async {
      await _enterPlayer(tester, _fastJourney());

      expect(find.byType(SubsceneCaption), findsNothing);

      // 推进到 1s 之后，让淡入开始并持续几帧
      await _pumpFrames(tester, 11, ms: 100); // 约 1.2s
      expect(find.byType(SubsceneCaption), findsOneWidget);
      expect(find.text('平原田野'), findsOneWidget);
      expect(
        find.text('田野向后退去，远处的山脊还笼着薄雾。'),
        findsOneWidget,
      );
      // 文案层不拦截点击
      expect(
        find.descendant(
          of: find.byType(SubsceneCaption),
          matching: find.byType(IgnorePointer),
        ),
        findsOneWidget,
      );

      final controls = find.byType(PlayerControls);
      final engine = tester.widget<PlayerControls>(controls).engine;

      // 暂停：透明度不再变化
      engine.setPaused(true);
      await tester.pump();
      final before = tester
          .widget<SubsceneCaption>(find.byType(SubsceneCaption))
          .display
          .opacity;
      await _pumpFrames(tester, 5, ms: 100);
      final paused = tester
          .widget<SubsceneCaption>(find.byType(SubsceneCaption))
          .display
          .opacity;
      expect(paused, closeTo(before, 1e-9));

      // 继续播放后文案继续推进
      engine.setPaused(false);
      await _pumpFrames(tester, 3, ms: 100);
      final resumed = tester
          .widget<SubsceneCaption>(find.byType(SubsceneCaption))
          .display
          .opacity;
      expect(resumed, greaterThan(paused));
    });

    testWidgets('打开路段列表立即结束文案，关闭后不重复播放', (tester) async {
      await _enterPlayer(tester, _fastJourney());
      await _pumpFrames(tester, 11, ms: 100);
      expect(find.byType(SubsceneCaption), findsOneWidget);

      // 控件初始可见，打开路段列表
      expect(find.byIcon(Icons.format_list_bulleted), findsOneWidget);
      await tester.tap(find.byIcon(Icons.format_list_bulleted));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));

      expect(find.text('平原田野'), findsNothing, reason: '打开列表立即结束文案');

      // 不选路段，直接关闭列表 → 恢复播放但不补播
      expect(find.byType(ChapterSheet), findsOneWidget);
      Navigator.of(tester.element(find.byType(ChapterSheet))).pop();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      await _pumpFrames(tester, 4, ms: 100);
      expect(find.text('平原田野'), findsNothing);
    });

    testWidgets('路线进度始终为 5 段 × 3 节点共 15 个位置', (tester) async {
      rootBundle.clear();
      final j = await Journey.load('chengdu-lhasa.json');
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark(),
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 210,
                child: RouteProgressRail(
                  journey: j,
                  segmentIndex: 1,
                  segmentLocalSeconds: 125,
                ),
              ),
            ),
          ),
        ),
      );

      Finder block(String seg, int i) =>
          find.byKey(ValueKey('route-node-$seg-$i'));
      for (final seg in ['cp01', 'cp02', 'cp03', 'cp04', 'cp05']) {
        for (var i = 0; i < 3; i++) {
          expect(block(seg, i), findsOneWidget,
              reason: '$seg 应有第 ${i + 1} 个节点刻度');
        }
      }

      double fill(String seg, int i) => tester
          .widget<FractionallySizedBox>(
            find.descendant(
              of: block(seg, i),
              matching: find.byType(FractionallySizedBox),
            ),
          )
          .widthFactor!;

      // 已完成的 cp01 三段全满
      expect(fill('cp01', 0), 1.0);
      expect(fill('cp01', 2), 1.0);
      // 当前 cp02 第一节点 0–250s，已走 125s
      expect(fill('cp02', 0), closeTo(0.5, 1e-6));
      expect(fill('cp02', 1), 0.0);
      // 后续段未开始
      expect(fill('cp03', 0), 0.0);
      expect(fill('cp04', 0), 0.0);
      expect(fill('cp05', 2), 0.0);
    });

    testWidgets('HUD 显示当前节点序号', (tester) async {
      await _enterPlayer(tester, _fastJourney());
      expect(find.text('节点 1/3'), findsOneWidget);
      expect(find.byType(RouteProgressRail), findsOneWidget);
    });
  });
}
