// 哐当哐当 · 分段落进度格
//
// G17：左侧主卡 / 全程进度卡里的「5 格路段进度」。
// 数据来自 G5：每段独立进度（memory.progressFractionFor）+ 完成态
// （memory.statusFor）。

import 'package:flutter/material.dart';

import '../../core/journey/journey.dart';
import '../../core/storage/preferences.dart';
import '../theme/app_theme.dart';

class SegmentProgressCells extends StatelessWidget {
  final Journey journey;
  final PlaybackMemory memory;

  /// 每格高度（3 / 4）
  final double height;

  /// 格间距
  final double gap;

  const SegmentProgressCells({
    required this.journey,
    required this.memory,
    this.height = 4,
    this.gap = 6,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final segments = journey.segments;
    if (segments.isEmpty) return SizedBox(height: height);

    return Row(
      children: [
        for (var i = 0; i < segments.length; i++) ...[
          if (i > 0) SizedBox(width: gap),
          Expanded(
            child: _Cell(
              height: height,
              status: memory.statusFor(journey.id, segments[i].id),
              progress: memory.progressFractionFor(
                journey.id,
                segments[i].id,
                segments[i].durationSeconds,
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class _Cell extends StatelessWidget {
  final double height;
  final SegmentWatchStatus status;
  final double progress;

  const _Cell({
    required this.height,
    required this.status,
    required this.progress,
  });

  @override
  Widget build(BuildContext context) {
    final done = status == SegmentWatchStatus.completed;
    final frac = done ? 1.0 : progress.clamp(0.0, 1.0);
    final color = done ? AppColors.done : AppColors.accent;

    return ClipRRect(
      borderRadius: BorderRadius.circular(2),
      child: SizedBox(
        height: height,
        child: Stack(
          fit: StackFit.expand,
          children: [
            ColoredBox(color: done ? AppColors.doneTrack : AppColors.track),
            if (frac > 0)
              FractionallySizedBox(
                alignment: Alignment.centerLeft,
                widthFactor: frac,
                child: ColoredBox(color: color),
              ),
          ],
        ),
      ),
    );
  }
}
