// G15：后半程子场景（cp04 林芝森林、cp05 拉萨河谷）
//   · 文案与时间严格按 G13 脚本
//   · 节点与文案窗口不与既有事件冲突
//   · 路线进度 15 个位置全部使用真实节点时长，无占位节点
//   · 真实线路从 cp05 第三节点进入播放页，抵达前文案正常出现并按时结束

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:kuangdang/core/fx/journey_event.dart';
import 'package:kuangdang/core/journey/journey.dart';
import 'package:kuangdang/core/journey/subscene.dart';
import 'package:kuangdang/features/player/player_screen.dart';
import 'package:kuangdang/features/player/subscene_overlay.dart';
import 'package:kuangdang/main.dart' show prefsController;
import 'package:kuangdang/ui/a11y.dart';
import 'package:kuangdang/ui/theme/app_theme.dart';

Journey? _cached;

Future<Journey> _realJourney() async {
  rootBundle.clear();
  _cached ??= await Journey.load('chengdu-lhasa.json');
  return _cached!;
}

Widget _host(Journey journey, {String? startSegmentId, double startSeconds = 0}) =>
    A11yScope(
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

Future<void> _enterPlayer(
  WidgetTester tester,
  Journey journey, {
  String? startSegmentId,
  double startSeconds = 0,
}) async {
  await tester.pumpWidget(
    _host(journey, startSegmentId: startSegmentId, startSeconds: startSeconds),
  );
  await tester.tap(find.text('进入播放'));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
}

/// 事件中心（秒）与完整影响窗口（含淡入淡出）
({double start, double end, String type}) _eventWindow(
  JourneyEvent e,
  double durationSeconds,
) {
  final center = e.atFraction * durationSeconds;
  final half = e.durationSeconds / 2 + e.fadeSeconds;
  return (start: center - half, end: center + half, type: e.type.name);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await prefsController.load();
    await prefsController.clearProgress();
  });

  group('G15 后半程实际线路配置', () {
    test('cp04 与 cp05 各有 3 个节点，文案与时间符合 G13', () async {
      final j = await _realJourney();
      expect(j.segments.length, 5);

      final cp04 = j.segments[3];
      expect(cp04.name, '林芝 · 峡谷森林');
      expect(cp04.durationSeconds, 660);
      expect(cp04.subscenes.map((n) => n.title).toList(),
          ['云海与雪峰', '林海与河谷', '晨光穿过松林']);
      expect(cp04.subscenes.map((n) => n.startSeconds).toList(),
          [0, 260, 420]);
      expect(cp04.subscenes.map((n) => n.endSeconds).toList(), [260, 420, 660]);
      expect(cp04.subscenes.map((n) => n.displayAtSeconds).toList(),
          [2, 262, 422]);
      expect(cp04.subscenes.map((n) => n.subtitle).toList(), [
        '雪峰浮在云海之上，森林还笼着一层晨雾。',
        '河水在谷地里分出支汊，针叶林一层叠着一层。',
        '阳光穿过松枝，雪峰与河谷一同亮了起来。',
      ]);

      final cp05 = j.segments[4];
      expect(cp05.name, '拉萨 · 河谷');
      expect(cp05.durationSeconds, 600);
      expect(cp05.subscenes.map((n) => n.title).toList(),
          ['河谷与雪山', '河滩与远岸', '抵近拉萨']);
      expect(cp05.subscenes.map((n) => n.startSeconds).toList(),
          [0, 230, 450]);
      expect(cp05.subscenes.map((n) => n.endSeconds).toList(), [230, 450, 600]);
      expect(cp05.subscenes.map((n) => n.displayAtSeconds).toList(),
          [2, 232, 452]);
      expect(cp05.subscenes.map((n) => n.subtitle).toList(), [
        '拉萨河谷在正午的阳光下铺开，雪山横在天边。',
        '河水在宽浅的河滩上散开，远岸的建筑贴着山脚。',
        '拉萨就在前方，列车开始缓缓减速。',
      ]);
      // 反复确认文案不点名具体景点或建筑
      for (final n in [...cp04.subscenes, ...cp05.subscenes]) {
        expect(n.title, isNot(contains('布达拉')));
        expect(n.title, isNot(contains('南迦巴瓦')));
        expect(n.subtitle, isNot(contains('布达拉')));
        expect(n.subtitle, isNot(contains('南迦巴瓦')));
        expect(n.subtitle, isNot(contains('雅鲁藏布')));
      }
    });

    test('五段共 15 个节点，全部连续覆盖且通过校验', () async {
      final j = await _realJourney();
      final total = j.segments.fold<int>(0, (s, seg) => s + seg.subscenes.length);
      expect(total, 15);
      for (final seg in j.segments) {
        expect(seg.subscenes.length, 3, reason: '${seg.id} 应有 3 个节点');
        expect(seg.subscenes.first.startSeconds, 0);
        expect(seg.subscenes.last.endSeconds, seg.durationSeconds);
        for (var i = 0; i < seg.subscenes.length; i++) {
          final n = seg.subscenes[i];
          expect(n.validate(seg.durationSeconds), isEmpty);
          // 除 cp01 首节点延后到 0:08 外，其余均为节点起点后 2 秒
          final expectedShowAt = seg.id == 'cp01' && i == 0 ? 8.0 : n.startSeconds + 2;
          expect(n.displayAtSeconds, closeTo(expectedShowAt, 1e-6));
        }
      }
      expect(j.segments[0].subscenes[0].displayAtSeconds, 8);

      expect(
        j.validate().where((i) => i.contains('子场景')),
        isEmpty,
      );
    });

    test('后半程 6 个节点的文案窗口与节点边界均不落入既有事件', () async {
      final j = await _realJourney();
      for (final seg in j.segments.skip(3)) {
        for (final n in seg.subscenes) {
          final textStart = n.displayAtSeconds;
          final textEnd = n.displayUntilSeconds;
          for (final e in seg.events) {
            final w = _eventWindow(e, seg.durationSeconds);
            final overlap = textStart < w.end && textEnd > w.start;
            expect(overlap, isFalse,
                reason:
                    '${seg.id} ${n.id} 文案 $textStart~$textEnd 与 ${w.type} ${w.start.toStringAsFixed(1)}~${w.end.toStringAsFixed(1)} 重叠');
            // 节点边界也不应落在事件窗口内
            expect(n.startSeconds > w.start && n.startSeconds < w.end, isFalse,
                reason: '${seg.id} ${n.id} 起点落入 ${w.type} 事件');
            expect(n.endSeconds > w.start && n.endSeconds < w.end, isFalse,
                reason: '${seg.id} ${n.id} 终点落入 ${w.type} 事件');
          }
        }
      }
    });
  });

  group('G15 真实线路叙事与路线进度', () {
    test('cp05 第三节点在 7:32 出现，7:37 前结束，进站与抵达都不再显示', () async {
      final j = await _realJourney();
      final cp05 = j.segments[4];
      final n = SubsceneNarrator();

      // 从 7:30 之后进入，前两个节点错过即不补播
      expect(n.update(segment: cp05, localSeconds: 451.9, eventActive: false),
          isNull);
      expect(n.update(segment: cp05, localSeconds: 452.0, eventActive: false),
          isNull);
      final half = n.update(segment: cp05, localSeconds: 452.2, eventActive: false)!;
      expect(half.node.id, 'cp05-3');
      expect(half.nodeIndex, 2);
      expect(half.opacity, closeTo(0.5, 1e-6));
      expect(n.update(segment: cp05, localSeconds: 452.4, eventActive: false)!.opacity,
          closeTo(1.0, 1e-6));
      expect(n.update(segment: cp05, localSeconds: 456.9, eventActive: false),
          isNull);

      // 8:10 进站与 10:00 抵达时已无文案
      expect(n.update(segment: cp05, localSeconds: 490, eventActive: true),
          isNull);
      expect(n.update(segment: cp05, localSeconds: 599.9, eventActive: false),
          isNull);
    });

    testWidgets('路线进度 15 个刻度均按真实节点时长分配，占位逻辑不再生效',
        (tester) async {
      final j = await _realJourney();
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark(),
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 210,
                child: RouteProgressRail(
                  journey: j,
                  segmentIndex: 3,
                  segmentLocalSeconds: 100,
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
          expect(block(seg, i), findsOneWidget);
        }
      }

      int flex(String seg, int i) => tester
          .widget<Expanded>(
            find.ancestor(of: block(seg, i), matching: find.byType(Expanded)),
          )
          .flex;
      // 后半程为真实节点时长（秒），而非占位等宽 220
      expect([flex('cp04', 0), flex('cp04', 1), flex('cp04', 2)],
          [260, 160, 240]);
      expect([flex('cp05', 0), flex('cp05', 1), flex('cp05', 2)],
          [230, 220, 150]);

      double fill(String seg, int i) => tester
          .widget<FractionallySizedBox>(
            find.descendant(
              of: block(seg, i),
              matching: find.byType(FractionallySizedBox),
            ),
          )
          .widthFactor!;

      // 前三段已完成
      expect(fill('cp01', 0), 1.0);
      expect(fill('cp03', 2), 1.0);
      // 当前 cp04 第一节点 0~260s，已走 100s
      expect(fill('cp04', 0), closeTo(100 / 260, 1e-6));
      expect(fill('cp04', 1), 0.0);
      // 后续段未开始
      expect(fill('cp05', 0), 0.0);
      expect(fill('cp05', 2), 0.0);
    });

    testWidgets('真实线路从 cp05 7:31 进入：文案与节点序号正确，随后自动结束',
        (tester) async {
      final j = await _realJourney();
      await _enterPlayer(
        tester,
        j,
        startSegmentId: 'cp05',
        startSeconds: 451.0,
      );
      // 等一帧让过渡控制器同步到起始秒数
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('第 5/5 段'), findsOneWidget);
      expect(find.text('拉萨 · 河谷'), findsWidgets);
      expect(find.text('节点 3/3'), findsOneWidget);
      expect(find.byType(SubsceneCaption), findsNothing);

      // 推进到 7:32 之后，第三节点文案淡入
      for (var i = 0; i < 18; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.byType(SubsceneCaption), findsOneWidget);
      expect(find.text('抵近拉萨'), findsOneWidget);
      expect(find.text('拉萨就在前方，列车开始缓缓减速。'), findsOneWidget);

      // 推进到 7:40，此时未到 8:10 进站，文案已按 4.8s 窗口结束
      for (var i = 0; i < 70; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.byType(SubsceneCaption), findsNothing);
      expect(find.text('第 5/5 段'), findsOneWidget);
      expect(find.text('全程已看完'), findsNothing);
    });
  });
}
