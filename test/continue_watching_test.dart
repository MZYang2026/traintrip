// 哐当哐当 · 「继续观看」逻辑单元测试
//
// ⚠️ 守护三个最容易做错的地方：
//   1. 阈值判断（刚开始 / 已看完 不该显示"继续"）
//   2. 进度比例的换算与钳制
//   3. 线路已下架时不显示悬空入口

import 'package:flutter_test/flutter_test.dart';

import 'package:kuangdang/core/storage/preferences.dart';
import 'package:kuangdang/features/journey_list/continue_card.dart';

void main() {
  group('是否显示「继续观看」', () {
    PlaybackMemory m({
      String? j = 'cd-lhasa',
      String? s = 'cp01',
      double e = 120,
    }) =>
        PlaybackMemory(journeyId: j, segmentId: s, elapsedSeconds: e);

    test('有进度时显示', () {
      expect(shouldShowContinue(m()), isTrue);
    });

    test('无线路或无路段时不显示', () {
      expect(shouldShowContinue(m(j: null)), isFalse);
      expect(shouldShowContinue(m(s: null)), isFalse);
    });

    test('刚开始（<2%）不显示', () {
      // 8 分钟路段的 2% = 9.6 秒
      expect(shouldShowContinue(m(e: 5)), isFalse,
          reason: '不到 2% 等于刚开始，直接进线路卡片更自然');
      expect(shouldShowContinue(m(e: 12)), isTrue);
    });

    test('快看完（≥97%）不显示', () {
      // 8 分钟路段的 97% = 465.6 秒
      expect(shouldShowContinue(m(e: 480)), isFalse,
          reason: '已看完，应显示"重看"而非"继续"');
      expect(shouldShowContinue(m(e: 400)), isTrue);
    });

    test('边界值：恰好 5 秒不算进度', () {
      expect(shouldShowContinue(m(e: 5)), isFalse,
          reason: 'hasProgress 要求 > 5 秒');
      expect(shouldShowContinue(m(e: 5.1)), isFalse,
          reason: '虽 >5 秒，但不足 2% 阈值');
    });
  });

  group('进度比例', () {
    test('按典型 8 分钟折算', () {
      final m = PlaybackMemory(segmentId: 'cp01', elapsedSeconds: 240);
      expect(m.progressFraction, closeTo(0.5, 1e-9));
    });

    test('超出总长时被钳制在 1', () {
      final m = PlaybackMemory(segmentId: 'cp01', elapsedSeconds: 9999);
      expect(m.progressFraction, 1.0);
    });

    test('负值被钳制在 0', () {
      final m = PlaybackMemory(segmentId: 'cp01', elapsedSeconds: -10);
      expect(m.progressFraction, 0.0);
    });

    test('指定线路的进度：仅对记忆中的线路有效', () {
      final m = PlaybackMemory(
        journeyId: 'cd-lhasa',
        segmentId: 'cp01',
        elapsedSeconds: 240,
      );
      expect(m.progressForSegment('cd-lhasa'), closeTo(0.5, 1e-9));
      expect(m.progressForSegment('sh-km'), 0.0,
          reason: '其他线路不应显示进度');
    });

    test('hasProgressFor 仅对记忆中的线路为真', () {
      final m = PlaybackMemory(
        journeyId: 'cd-lhasa',
        segmentId: 'cp01',
        elapsedSeconds: 120,
      );
      expect(m.hasProgressFor('cd-lhasa'), isTrue);
      expect(m.hasProgressFor('sh-km'), isFalse);
    });
  });

  group('空记忆的安全行为', () {
    test('全新用户不显示继续卡片', () {
      expect(shouldShowContinue(PlaybackMemory.empty), isFalse);
    });

    test('空记忆的进度为 0', () {
      expect(PlaybackMemory.empty.progressFraction, 0.0);
      expect(PlaybackMemory.empty.progressForSegment('any'), 0.0);
    });
  });

  group('累计时长展示', () {
    test('随进度更新', () {
      final m = PlaybackMemory(totalWatchSeconds: 7200);
      expect(m.totalWatchLabel, '2.0 小时');
    });
  });
}