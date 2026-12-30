// 哐当哐当 · 线路模型单元测试
//
// 守护阶段 C5 暴露的一个真实缺陷：
// `Journey.estimatedMinutes` 原是清单里的冗余字段，
// 加入 4 个新路段后它仍停在 8，而实际总长是 51 分钟——
// 列表页因此显示「5 个路段 · 8 分钟」这种明显错误的信息。
//
// 改为从各路段自动求和后，任何增删路段都不会再失配。

import 'package:flutter_test/flutter_test.dart';

import 'package:kuangdang/core/journey/journey.dart';
import 'package:kuangdang/core/journey/segment.dart';

Segment _seg(String id, int minutes) => Segment(
      id: id,
      name: id,
      durationMinutes: minutes,
      baseSpeed: 1.0,
      layers: const {},
    );

Journey _journey(List<Segment> segs) => Journey(
      id: 'cd-lhasa',
      name: '成都 → 拉萨',
      subtitle: '世界最高铁路',
      coverImage: '',
      isFree: true,
      segments: segs,
      transition: const TransitionSpec(),
    );

void main() {
  group('总时长自动求和', () {
    test('单段线路', () {
      final j = _journey([_seg('cp01', 8)]);
      expect(j.estimatedMinutes, 8);
    });

    test('五段线路求和为 51', () {
      final j = _journey([
        _seg('cp01', 8),
        _seg('cp02', 12),
        _seg('cp03', 10),
        _seg('cp04', 11),
        _seg('cp05', 10),
      ]);
      expect(j.estimatedMinutes, 51,
          reason: '必须等于各段之和，而不是清单里的旧值');
    });

    test('增删路段后自动跟随，不需改清单', () {
      final j = _journey([_seg('cp01', 8), _seg('cp02', 12)]);
      expect(j.estimatedMinutes, 20);
    });

    test('空线路为 0', () {
      expect(_journey(const []).estimatedMinutes, 0);
    });
  });

  group('校验', () {
    test('路段 id 重复会被捕获', () {
      final j = _journey([_seg('cp01', 8), _seg('cp01', 8)]);
      final issues = j.validate();
      expect(issues.any((i) => i.contains('重复')), isTrue);
    });

    test('空线路被捕获', () {
      final issues = _journey(const []).validate();
      expect(issues, isNotEmpty);
    });

    test('路段 id 唯一时无重复相关问题', () {
      final j = _journey([_seg('cp01', 8), _seg('cp02', 12)]);
      final issues = j.validate();
      // ⚠️ 测试段没有 layers，故会报"缺少 A/B/C/D 层"——那是预期的。
      //    这里只关心**重复**类问题不存在。
      expect(issues.any((i) => i.contains('重复')), isFalse);
    });

    test('缺层的路段会被捕获', () {
      final j = _journey([_seg('cp01', 8)]);
      final issues = j.validate();
      expect(issues.any((i) => i.contains('缺少')), isTrue,
          reason: '四层缺一都应被校验捕获');
    });
  });
}
