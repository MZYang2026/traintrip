// 哐当哐当 · 路段卡片
//
// G17-A：两个形态共用一个组件：
//   · [SegmentCard]      手机横屏右栏的紧凑行（约 57dp 高，一屏 5 行）
//   · [SegmentCard.wide] iPad / 宽屏两列网格卡（16:9 缩略图 + 描述 + 进度条）
//
// 状态一律来自 G5：SegmentWatchStatus + 每段独立进度，不再用
// `watchedSegments.contains(...)` 这种旧口径。

import 'package:flutter/material.dart';

import '../../core/fx/journey_event.dart';
import '../../core/i18n.dart';
import '../../core/journey/segment.dart';
import '../../core/storage/preferences.dart';
import '../../ui/theme/app_theme.dart';
import '../../ui/widgets/segment_art.dart';
import '../../ui/widgets/status_badge.dart';

/// 元信息：时长 + 事件统计（时长始终在最前）
String segmentMetaLabel(Segment segment) {
  final parts = <String>[S.minutes(segment.durationMinutes)];
  var tunnel = 0, station = 0, passing = 0;
  for (final e in segment.events) {
    switch (e.type) {
      case JourneyEventType.tunnel:
        tunnel++;
      case JourneyEventType.station:
        station++;
      case JourneyEventType.passing:
        passing++;
    }
  }
  if (tunnel > 0) parts.add(S.tunnels(tunnel));
  if (station > 0) parts.add(S.stations(station));
  if (passing > 0) parts.add(S.passings(passing));
  return parts.join(' · ');
}

class SegmentCard extends StatelessWidget {
  final Segment segment;

  /// 段序号（1 起）
  final int index;

  /// 观看状态（G5）
  final SegmentWatchStatus status;

  /// 该段观看进度 0~1（来自 G5 progressFractionFor）
  final double progress;

  /// 是否当前停留路段（高亮行）
  final bool current;

  /// 是否未解锁（显示锁标记，点击会转向购买页）
  final bool locked;

  /// true = 宽屏网格卡；false = 手机紧凑行
  final bool wide;

  final VoidCallback onTap;

  const SegmentCard({
    required this.segment,
    required this.index,
    this.status = SegmentWatchStatus.unseen,
    this.progress = 0,
    this.current = false,
    this.locked = false,
    required this.onTap,
    super.key,
  }) : wide = false;

  const SegmentCard.wide({
    required this.segment,
    required this.index,
    this.status = SegmentWatchStatus.unseen,
    this.progress = 0,
    this.current = false,
    this.locked = false,
    required this.onTap,
    super.key,
  }) : wide = true;

  String get _num => index.toString().padLeft(2, '0');

  @override
  Widget build(BuildContext context) {
    return wide ? _buildWide() : _buildCompact();
  }

  // ---------------------------------------------------------------- 紧凑行

  Widget _buildCompact() {
    final done = status == SegmentWatchStatus.completed;
    final hasBar = done || progress > 0;

    return Semantics(
      button: true,
      selected: current,
      label: S.segmentA11y(index, segment.name, segmentMetaLabel(segment), locked),
      child: Material(
        color: current ? AppColors.currentRow : AppColors.surface,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: current
              ? const BorderSide(color: AppColors.accentBorder)
              : BorderSide.none,
        ),
        child: InkWell(
          onTap: onTap,
          child: Stack(
            children: [
              Row(
                children: [
                  const SizedBox(width: 11),
                  SizedBox(
                    width: 16,
                    child: Text(
                      _num,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                        color: current || done
                            ? AppColors.accent
                            : AppColors.text3,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  _Thumb(
                    segment: segment,
                    locked: locked,
                    width: 54,
                    height: 31,
                    radius: 7,
                    lockSize: 14,
                  ),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          segment.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppText.segmentName,
                        ),
                        const SizedBox(height: 1),
                        Text(
                          segmentMetaLabel(segment),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppText.meta,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  StatusBadge(
                    status: status,
                    progress: progress,
                    locked: locked,
                  ),
                  const SizedBox(width: 9),
                ],
              ),
              // 当前行左侧 2px 金条
              if (current)
                Positioned(
                  left: 0,
                  top: 10,
                  bottom: 10,
                  child: Container(
                    width: 2,
                    decoration: BoxDecoration(
                      color: AppColors.accent,
                      borderRadius: BorderRadius.circular(1),
                    ),
                  ),
                ),
              // 底部进度条 2px
              if (hasBar)
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: _ProgressBar(
                    height: 2,
                    progress: done ? 1 : progress.clamp(0.0, 1.0),
                    color: done ? AppColors.done : AppColors.accent,
                    track: done ? AppColors.doneTrack : const Color(0x00000000),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  // ---------------------------------------------------------------- 宽屏卡

  Widget _buildWide() {
    final done = status == SegmentWatchStatus.completed;
    final narration = segment.narration;
    final hasBar = done || progress > 0;

    return Semantics(
      button: true,
      selected: current,
      label: S.segmentA11y(index, segment.name, segmentMetaLabel(segment), locked),
      child: Material(
        color: current ? AppColors.currentCard : AppColors.surface,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: current
              ? const BorderSide(color: AppColors.accentBorder)
              : BorderSide.none,
        ),
        child: InkWell(
          onTap: onTap,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // 16:9 缩略图（高度随可用空间伸缩，避免小屏溢出）
              Expanded(
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    _Thumb(
                      segment: segment,
                      locked: locked,
                      radius: 0,
                      lockSize: 22,
                    ),
                    const DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.bottomCenter,
                          end: Alignment.topCenter,
                          colors: [Color(0x6B000000), Color(0x00000000)],
                          stops: [0.0, 0.55],
                        ),
                      ),
                    ),
                    Positioned(
                      left: 10,
                      top: 10,
                      // ⚠️ 胶囊叠在缩略图上：垫一层半透明黑底，
                      //    否则高明度素材（如金色田野）上的胶囊几乎看不清
                      child: Container(
                        padding: const EdgeInsets.all(1.5),
                        decoration: BoxDecoration(
                          color: const Color(0x8C000000),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: StatusBadge(
                          status: status,
                          progress: progress,
                          locked: locked,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 11, 14, 0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      segment.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppText.segmentNameWide,
                    ),
                    const SizedBox(height: 3),
                    Text(
                      (narration != null && narration.isNotEmpty)
                          ? narration
                          : S.narrationFallback,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppColors.text2,
                        height: 1.35,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      segmentMetaLabel(segment),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppText.meta,
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
                child: _ProgressBar(
                  height: 3,
                  progress: done
                      ? 1
                      : (hasBar ? progress.clamp(0.0, 1.0) : 0),
                  color: done ? AppColors.done : AppColors.accent,
                  track: done ? AppColors.doneTrack : AppColors.track,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 进度条（轨道 + 进度）
class _ProgressBar extends StatelessWidget {
  final double height;
  final double progress;
  final Color color;
  final Color track;

  const _ProgressBar({
    required this.height,
    required this.progress,
    required this.color,
    required this.track,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: height,
      child: Stack(
        fit: StackFit.expand,
        children: [
          ColoredBox(color: track),
          FractionallySizedBox(
            alignment: Alignment.centerLeft,
            widthFactor: progress.clamp(0.0, 1.0),
            child: ColoredBox(color: color),
          ),
        ],
      ),
    );
  }
}

/// 缩略图（C 层素材，缺省回退到暗色渐变，不显示破图）
class _Thumb extends StatelessWidget {
  final Segment segment;
  final bool locked;
  final double? width;
  final double? height;
  final double radius;
  final double lockSize;

  const _Thumb({
    required this.segment,
    this.locked = false,
    this.width,
    this.height,
    this.radius = 8,
    this.lockSize = 18,
  });

  @override
  Widget build(BuildContext context) {
    final asset = segmentThumbAsset(segment);

    const fallback = DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF3A3126), Color(0xFF1E2A2E), Color(0xFF2D2419)],
          stops: [0.0, 0.55, 1.0],
        ),
      ),
    );

    Widget image = fallback;
    if (asset != null) {
      image = Image.asset(
        asset,
        fit: BoxFit.cover,
        excludeFromSemantics: true,
        errorBuilder: (c, e, s) => fallback,
      );
    }

    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: SizedBox(
        width: width,
        height: height,
        child: Stack(
          fit: StackFit.expand,
          children: [
            image,
            if (locked)
              ColoredBox(
                color: Colors.black.withValues(alpha: 0.62),
                child: Center(
                  child: Icon(
                    Icons.lock_outline,
                    size: lockSize,
                    color: Colors.white70,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
