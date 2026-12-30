// 哐当哐当 · 路段卡片
//
// 线路内的分段选择。5 个路段现在各有独立的风景与事件，
// 用户应能直接挑想看的那一段，而不是只能从起点顺序播放。
//
// ⚠️ 缩略图用 **C 层（主体层）** 而非 A 层：
//    A 层是天空（实测天空占 87%），缩略图会是一片蓝白，没有辨识度；
//    C 层才是该段风景的主体。

import 'package:flutter/material.dart';

import '../../core/fx/journey_event.dart';
import '../../core/journey/layer_role.dart';
import '../../core/journey/segment.dart';
import '../../ui/theme/app_theme.dart';

class SegmentCard extends StatelessWidget {
  final Segment segment;

  /// 段序号（1 起）
  final int index;

  /// 该段观看进度 0~1（0 = 未开始）
  final double progress;

  /// 是否曾经看过（用于"已看"标记）
  final bool watched;

  /// 是否未解锁（显示锁标记，点击会转向购买页）
  final bool locked;

  final VoidCallback onTap;

  const SegmentCard({
    required this.segment,
    required this.index,
    this.progress = 0,
    this.watched = false,
    this.locked = false,
    required this.onTap,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final accent = AppTheme.dark().colorScheme.primary;

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Semantics(
        button: true,
        label: '第 $index 段，${segment.name}，${segment.durationMinutes} 分钟',
        child: Material(
          color: const Color(0xFF1C1C1C),
          borderRadius: BorderRadius.circular(14),
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // 段序号
                  Padding(
                    padding: const EdgeInsets.only(top: 4, right: 12),
                    child: Text(
                      '$index',
                      style: TextStyle(
                        fontSize: 15,
                        color: progress > 0 ? accent : Colors.white24,
                        fontWeight: FontWeight.w500,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),

                  // 缩略图
                  _Thumb(segment: segment, locked: locked),
                  const SizedBox(width: 14),

                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                segment.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w500,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                            if (watched) ...[
                              const SizedBox(width: 8),
                              Icon(Icons.check_circle,
                                  size: 13, color: accent.withValues(alpha: 0.7)),
                            ],
                            if (locked) ...[
                              const SizedBox(width: 8),
                              const Text(
                                '未解锁',
                                style: TextStyle(
                                  fontSize: 11,
                                  color: Colors.white38,
                                ),
                              ),
                            ],
                          ],
                        ),
                        if (segment.narration != null &&
                            segment.narration!.isNotEmpty) ...[
                          const SizedBox(height: 4),
                          Text(
                            segment.narration!,
                            // ⚠️ 最多 2 行——cp01 的导览文案较长，
                            //    其余段是短句，限 2 行让卡片高度差不超过一行
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 12,
                              color: Colors.white54,
                              height: 1.35,
                            ),
                          ),
                        ],
                        const SizedBox(height: 8),
                        _MetaRow(segment: segment),
                        if (progress > 0) ...[
                          const SizedBox(height: 8),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(2),
                            child: LinearProgressIndicator(
                              value: progress,
                              minHeight: 3,
                              backgroundColor:
                                  Colors.white.withValues(alpha: 0.10),
                              valueColor: AlwaysStoppedAnimation(accent),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 缩略图
class _Thumb extends StatelessWidget {
  final Segment segment;
  final bool locked;

  const _Thumb({required this.segment, this.locked = false});

  @override
  Widget build(BuildContext context) {
    // 优先 C 层（主体层）——代表该段风景
    final spec = segment.layers[LayerRole.subject] ??
        segment.layers[LayerRole.midground] ??
        segment.layers[LayerRole.skyline];
    final files = spec?.files ?? const <String>[];

    return Stack(
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: SizedBox(
            width: 96,
            height: 54,
            child: files.isEmpty
                ? const ColoredBox(color: Color(0xFF2A2A2A))
                : Image.asset(
                    files.first,
                    fit: BoxFit.cover,
                    excludeFromSemantics: true,
                    errorBuilder: (c, e, s) =>
                        const ColoredBox(color: Color(0xFF2A2A2A)),
                  ),
          ),
        ),
        // 未解锁：压暗 + 锁标记
        if (locked)
          Positioned.fill(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: Container(
                color: Colors.black.withValues(alpha: 0.62),
                alignment: Alignment.center,
                child: const Icon(Icons.lock_outline,
                    size: 18, color: Colors.white70),
              ),
            ),
          ),
      ],
    );
  }
}

/// 元信息行：时长 + 事件统计
class _MetaRow extends StatelessWidget {
  final Segment segment;

  const _MetaRow({required this.segment});

  @override
  Widget build(BuildContext context) {
    final parts = <String>['${segment.durationMinutes} 分钟'];

    // 事件统计——让用户对这一段会发生什么有预期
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
    if (tunnel > 0) parts.add('$tunnel 隧道');
    if (station > 0) parts.add('$station 进站');
    if (passing > 0) parts.add('$passing 会车');

    return Text(
      parts.join(' · '),
      style: const TextStyle(fontSize: 11, color: Colors.white38),
    );
  }
}
