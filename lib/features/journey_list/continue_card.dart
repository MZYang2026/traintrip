// 哐当哐当 · 「继续上次观看」卡片
//
// ⚠️ 设计要点：**它是列表页的第一张卡片**，不是一个小入口。
//
//   理由：播放记忆是本次持久化中价值最高的一项
//   （用户可能一天只看一次）。若把它藏进二级页面或用小字标注，
//   等于白做存储——用户根本不会注意。
//
// 三态设计：
//   · 有进度   → 显示「继续」+ 进度条 + 剩余时间
//   · 已看完   → 显示「重看」（进度接近末尾）
//   · 无进度   → 不渲染此卡片，让线路列表上浮

import 'package:flutter/material.dart';

import '../../core/journey/journey.dart';
import '../../core/journey/layer_role.dart';
import '../../core/journey/segment.dart';
import '../../core/storage/preferences.dart';
import '../../ui/theme/app_theme.dart';

/// 判断是否值得展示「继续观看」
///
/// 阈值选择：进度 < 2% 或 > 97% 都不值得展示——
/// 前者等于刚开始，后者等于已看完，两种情况直接点线路卡片更自然。
bool shouldShowContinue(PlaybackMemory m) {
  if (!m.hasProgress || m.journeyId == null || m.segmentId == null) {
    return false;
  }
  return m.progressFraction >= 0.02 && m.progressFraction < 0.97;
}

/// 继续观看卡片
class ContinueCard extends StatelessWidget {
  final Journey journey;
  final PlaybackMemory memory;
  final VoidCallback onTap;

  const ContinueCard({
    required this.journey,
    required this.memory,
    required this.onTap,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final seg = _findSegment(journey, memory.segmentId!);
    if (seg == null) return const SizedBox.shrink();

    final remaining = _remainingLabel(seg, memory.elapsedSeconds);
    final accent = AppTheme.dark().colorScheme.primary;

    return Padding(
      padding: const EdgeInsets.only(bottom: 20),
      child: Semantics(
        button: true,
        label: '继续观看 ${journey.name}，${seg.name}，已观看 ${memory.progressFraction * 100 ~/ 1}%，剩余 $remaining',
        child: Material(
          color: const Color(0xFF1C1C1C),
          borderRadius: BorderRadius.circular(16),
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: onTap,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // 缩略图 + 标题
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Row(
                    children: [
                      _Thumb(journey: journey, seg: seg),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Icon(Icons.play_arrow,
                                    color: accent, size: 16),
                                const SizedBox(width: 4),
                                Text(
                                  '继续观看',
                                  style: TextStyle(
                                    color: accent,
                                    fontSize: 12,
                                    letterSpacing: 1.5,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Text(
                              journey.name,
                              style: const TextStyle(
                                fontSize: 17,
                                fontWeight: FontWeight.w500,
                                color: Colors.white,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              '${seg.name} · 剩余 $remaining',
                              style: const TextStyle(
                                fontSize: 12,
                                color: Colors.white54,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),

                // 进度条
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                  child: Column(
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(2),
                        child: LinearProgressIndicator(
                          value: memory.progressFraction,
                          minHeight: 3,
                          backgroundColor: Colors.white.withValues(alpha: 0.10),
                          valueColor: AlwaysStoppedAnimation(accent),
                        ),
                      ),
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          Text(
                            '已观看 ${(memory.progressFraction * 100).round()}%',
                            style: const TextStyle(
                              fontSize: 11,
                              color: Colors.white38,
                            ),
                          ),
                          const Spacer(),
                          Text(
                            memory.totalWatchLabel,
                            style: const TextStyle(
                              fontSize: 11,
                              color: Colors.white38,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// 剩余时间标签
  static String _remainingLabel(Segment seg, double elapsed) {
    final left = seg.durationSeconds - elapsed;
    if (left <= 0) return '0 分钟';
    final m = (left / 60).ceil();
    if (m >= 60) {
      return '${(m / 60).toStringAsFixed(1)} 小时';
    }
    return '$m 分钟';
  }

  static Segment? _findSegment(Journey j, String segId) {
    for (final s in j.segments) {
      if (s.id == segId) return s;
    }
    return null;
  }
}

/// 缩略图（用该路段的 A 层素材）
class _Thumb extends StatelessWidget {
  final Journey journey;
  final Segment seg;

  const _Thumb({required this.journey, required this.seg});

  @override
  Widget build(BuildContext context) {
    // ⚠️ 优先 C 层（主体层）——与 SegmentCard 保持一致。
    //    A 层是天空（实测天空占 87%），缩略图会是一片蓝白，无辨识度。
    final spec = seg.layers[LayerRole.subject] ??
        seg.layers[LayerRole.midground] ??
        seg.layers[LayerRole.skyline];
    final files = spec?.files ?? const <String>[];

    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: SizedBox(
        width: 108,
        height: 61,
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
    );
  }
}