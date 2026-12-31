// 厦深线（xiamen-shenzhen）线路清单与素材完整性
//
//   · JSON 可解析，validate() 0 问题
//   · 全程无 tunnel 事件，边界过渡全部 crossfade（阳光线路的核心约束）
//   · 5 段 × 3 节点 = 15 个子场景，节点连续且覆盖整段
//   · 100 张素材全部存在于 assets/lines/

import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_test/flutter_test.dart';

import 'package:kuangdang/core/fx/journey_event.dart';
import 'package:kuangdang/core/journey/journey.dart';
import 'package:kuangdang/core/journey/layer_role.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Journey journey;

  setUpAll(() async {
    final raw = await rootBundle.loadString('assets/journeys/xiamen-shenzhen.json');
    journey = Journey.decode(raw);
  });

  test('线路基本信息', () {
    expect(journey.id, 'xiamen-shenzhen');
    expect(journey.name, contains('厦门'));
    expect(journey.name, contains('深圳'));
    expect(journey.isFree, isTrue);
    expect(journey.segments.length, 5);
    // 8 + 10 + 10 + 9 + 11 = 48 分钟
    expect(journey.estimatedMinutes, 48);
  });

  test('validate() 无问题', () {
    expect(journey.validate(), isEmpty);
  });

  test('全程无 tunnel 事件，仅 station / passing', () {
    for (final seg in journey.segments) {
      expect(seg.events, isNotEmpty, reason: '路段 ${seg.id} 无事件');
      for (final e in seg.events) {
        expect(e.type, isNot(JourneyEventType.tunnel),
            reason: '路段 ${seg.id} 出现 tunnel 事件');
      }
    }
  });

  test('段间边界全部 crossfade', () {
    final t = journey.transition;
    expect(t.boundaries.length, 4);
    for (final b in t.boundaries) {
      expect(b.kind, BoundaryTransitionKind.crossfade,
          reason: '${b.from} → ${b.to} 应为 crossfade');
    }
    expect(t.boundaryFor('xm01', 'xm02'), isNotNull);
    expect(t.boundaryFor('xm04', 'xm05'), isNotNull);
  });

  test('每段 3 个子场景，共 15 个', () {
    var total = 0;
    for (final seg in journey.segments) {
      expect(seg.subscenes.length, 3, reason: '路段 ${seg.id} 子场景数');
      total += seg.subscenes.length;
    }
    expect(total, 15);
  });

  test('100 张素材全部存在', () async {
    var count = 0;
    for (final seg in journey.segments) {
      for (final role in LayerRole.values) {
        final spec = seg.layers[role];
        if (spec == null) continue;
        expect(spec.files.length, 5,
            reason: '路段 ${seg.id} ${role.label} 应有 5 张');
        for (final path in spec.files) {
          final data = await rootBundle.load(path);
          expect(data.lengthInBytes, greaterThan(0), reason: '$path 为空');
          count++;
        }
      }
    }
    expect(count, 100);
  });
}
