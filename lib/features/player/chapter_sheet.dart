// 哐当哐当 · 路段列表（章节导航）

import 'package:flutter/material.dart';

import '../../core/i18n.dart';
import '../../core/journey/journey.dart';
import '../../core/journey/segment.dart';
import '../../core/storage/preferences.dart';

/// 路段列表弹层
///
/// 点击某一段返回其索引；点击当前段或关闭按钮返回 null。
/// 观看中的路段会从上次位置继续，已看完的路段重新从 0 开始（再次观看）。
class ChapterSheet extends StatelessWidget {
  final Journey journey;

  /// 当前播放的路段索引
  final int currentIndex;

  /// 当前段内已播放秒数（用于显示实时进度）
  final double currentLocalSeconds;

  /// 打开弹层时的进度快照
  final PlaybackMemory memory;

  const ChapterSheet({
    required this.journey,
    required this.currentIndex,
    required this.currentLocalSeconds,
    required this.memory,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final segments = journey.segments;
    final completed = memory.completedCountFor(journey.id);
    final bottom = MediaQuery.of(context).padding.bottom;

    return SafeArea(
      top: false,
      child: Container(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.9,
        ),
        decoration: const BoxDecoration(
          color: Color(0xFF151515),
          borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 8, 6),
              child: Row(
                children: [
                  Text(
                    S.segmentsWord,
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 16,
                      fontWeight: FontWeight.w500,
                      letterSpacing: 1.5,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Text(
                    S.chapterCount(completed, segments.length),
                    style: const TextStyle(
                      color: Colors.white38,
                      fontSize: 12,
                    ),
                  ),
                  const Spacer(),
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close,
                        color: Colors.white54, size: 20),
                    tooltip: S.close,
                  ),
                ],
              ),
            ),
            Flexible(
              child: ListView.separated(
                shrinkWrap: true,
                padding: EdgeInsets.fromLTRB(12, 0, 12, 12 + bottom),
                itemCount: segments.length,
                separatorBuilder: (_, _) => const SizedBox(height: 4),
                itemBuilder: (context, i) => _ChapterRow(
                  index: i,
                  segment: segments[i],
                  isCurrent: i == currentIndex,
                  progress: _progressFor(segments[i], i),
                  status: memory.statusFor(journey.id, segments[i].id),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  double _progressFor(Segment segment, int index) {
    if (index == currentIndex) {
      final total = segment.durationSeconds;
      if (total <= 0) return 0;
      return (currentLocalSeconds / total).clamp(0.0, 1.0);
    }
    return memory.progressFractionFor(
      journey.id,
      segment.id,
      segment.durationSeconds,
    );
  }
}

class _ChapterRow extends StatelessWidget {
  final int index;
  final Segment segment;
  final bool isCurrent;
  final double progress;
  final SegmentWatchStatus status;

  const _ChapterRow({
    required this.index,
    required this.segment,
    required this.isCurrent,
    required this.progress,
    required this.status,
  });

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    final completed = status == SegmentWatchStatus.completed;
    final pct = (progress.clamp(0.0, 1.0) * 100).round();

    final String statusText;
    if (isCurrent) {
      statusText = S.seenPct(pct);
    } else if (completed) {
      statusText = S.seenLabel;
    } else if (status == SegmentWatchStatus.watching) {
      statusText = S.watchingPct(pct);
    } else {
      statusText = S.unseenBadge;
    }

    final String actionLabel;
    final IconData actionIcon;
    if (isCurrent) {
      actionLabel = S.currentLabel;
      actionIcon = Icons.graphic_eq;
    } else if (completed) {
      actionLabel = S.watchAgain;
      actionIcon = Icons.replay;
    } else if (status == SegmentWatchStatus.watching) {
      actionLabel = S.resumeShort;
      actionIcon = Icons.play_arrow;
    } else {
      actionLabel = S.playShort;
      actionIcon = Icons.play_arrow;
    }

    final actionColor = isCurrent
        ? primary
        : completed
            ? primary
            : Colors.white54;

    return Material(
      color: isCurrent
          ? primary.withValues(alpha: 0.10)
          : Colors.transparent,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () {
          if (isCurrent) {
            Navigator.of(context).pop();
          } else {
            Navigator.of(context).pop(index);
          }
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            children: [
              SizedBox(
                width: 28,
                child: Text(
                  '${index + 1}'.padLeft(2, '0'),
                  style: TextStyle(
                    color: isCurrent ? primary : Colors.white38,
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    letterSpacing: 1,
                  ),
                ),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            segment.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: isCurrent ? Colors.white : Colors.white70,
                              fontSize: 14,
                              fontWeight: isCurrent
                                  ? FontWeight.w500
                                  : FontWeight.w400,
                              letterSpacing: 0.5,
                            ),
                          ),
                        ),
                        if (isCurrent) ...[
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 6, vertical: 1),
                            decoration: BoxDecoration(
                              color: primary.withValues(alpha: 0.18),
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              S.nowPlaying,
                              style: TextStyle(
                                color: primary,
                                fontSize: 9,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 6),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(2),
                      child: SizedBox(
                        height: 2.5,
                        child: Stack(
                          children: [
                            Container(color: Colors.white12),
                            FractionallySizedBox(
                              widthFactor: progress.clamp(0.0, 1.0),
                              child: Container(
                                color: completed
                                    ? primary.withValues(alpha: 0.8)
                                    : Colors.white54,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      '${S.minutes(segment.durationMinutes)} · $statusText',
                      style: const TextStyle(
                        color: Colors.white38,
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(actionIcon, color: actionColor, size: 16),
                  const SizedBox(width: 4),
                  Text(
                    actionLabel,
                    style: TextStyle(
                      color: actionColor,
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
