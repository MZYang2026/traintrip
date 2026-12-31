// 哐当哐当 · 「继续上次观看」主行动卡
//
// ⚠️ 设计要点：**它是首页左栏的主行动卡**，不是一个小入口。
//
//   理由：播放记忆是本次持久化中价值最高的一项
//   （用户可能一天只看一次）。若把它藏进二级页面或用小字标注，
//   等于白做存储——用户根本不会注意。
//
// G17-B：从「横向小卡」改为「铺满左栏的高卡」——背景用当前路段的
// C 层素材 + 左/下双向黑色渐变遮罩，文字直接压在图上（暗色沉浸风）。

import 'package:flutter/material.dart';

import '../../core/i18n.dart';
import '../../core/journey/journey.dart';
import '../../core/journey/segment.dart';
import '../../core/storage/preferences.dart';
import '../../ui/layout_breakpoints.dart';
import '../../ui/theme/app_theme.dart';
import '../../ui/widgets/segment_art.dart';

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

/// 继续观看主卡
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

    final wide = isWideLayout(MediaQuery.sizeOf(context));
    final asset = segmentThumbAsset(seg);
    final elapsedLabel = _mmss(memory.elapsedSeconds);
    final remaining = remainingLabel(seg, memory.elapsedSeconds);
    final pct = (memory.progressFraction * 100).round();

    return Semantics(
      button: true,
      label: S.continueA11y(journey.name, seg.name, pct, remaining),
      child: Material(
        color: AppColors.surface,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(wide ? 18 : 16),
          side: const BorderSide(color: AppColors.accentBorder),
        ),
        child: InkWell(
          onTap: onTap,
          child: Stack(
            fit: StackFit.expand,
            children: [
              // 背景：当前路段 C 层素材（缺省为暗色渐变）
              if (asset != null)
                Opacity(
                  opacity: 0.58,
                  child: Image.asset(
                    asset,
                    fit: BoxFit.cover,
                    alignment: wide
                        ? const Alignment(0.16, 0)
                        : Alignment.center,
                    excludeFromSemantics: true,
                    errorBuilder: (c, e, s) => const SizedBox.shrink(),
                  ),
                ),
              // 左/下双向黑色遮罩：保证文字对比度
              const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.centerLeft,
                    end: Alignment.centerRight,
                    colors: [
                      Color(0xEB000000),
                      Color(0xB8000000),
                      Color(0x2E000000),
                    ],
                    stops: [0.0, 0.42, 1.0],
                  ),
                ),
              ),
              const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.bottomCenter,
                    end: Alignment.topCenter,
                    colors: [Color(0xC7000000), Color(0x00000000)],
                    stops: [0.0, 0.55],
                  ),
                ),
              ),
              Padding(
                padding: EdgeInsets.fromLTRB(
                  wide ? 22 : 16,
                  wide ? 22 : 15,
                  wide ? 22 : 16,
                  wide ? 20 : 14,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          Icons.play_arrow_rounded,
                          color: AppColors.accent,
                          size: wide ? 15 : 13,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          S.continueWatching,
                          style: AppText.eyebrow.copyWith(
                            fontSize: wide ? 13 : 12,
                          ),
                        ),
                      ],
                    ),
                    SizedBox(height: wide ? 10 : 8),
                    Text(
                      seg.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: wide ? 27 : 21,
                        fontWeight: FontWeight.w500,
                        color: AppColors.text1,
                        height: 1.15,
                        shadows: [
                          Shadow(
                            color: Colors.black.withValues(alpha: 0.6),
                            blurRadius: 10,
                            offset: const Offset(0, 1),
                          ),
                        ],
                      ),
                    ),
                    SizedBox(height: wide ? 5 : 3),
                    Text(
                      S.lastSeen(elapsedLabel, remaining),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: wide ? 13 : 12,
                        color: AppColors.text2,
                      ),
                    ),
                    const Spacer(),
                    // 进度条 4px
                    ClipRRect(
                      borderRadius: BorderRadius.circular(2),
                      child: SizedBox(
                        height: 4,
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            const ColoredBox(color: Color(0x24FFFFFF)),
                            FractionallySizedBox(
                              alignment: Alignment.centerLeft,
                              widthFactor:
                                  memory.progressFraction.clamp(0.0, 1.0),
                              child: const ColoredBox(color: AppColors.accent),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Text(
                          S.watchedPct(pct),
                          style: TextStyle(
                            fontSize: wide ? 13 : 12,
                            color: AppColors.text2,
                            fontFeatures: const [
                              FontFeature.tabularFigures()
                            ],
                          ),
                        ),
                        const Spacer(),
                        Padding(
                          padding: EdgeInsets.only(right: wide ? 66 : 58),
                          child: Text(
                            S.totalWatchPrefix(memory.totalWatchLabel),
                            style: TextStyle(
                              fontSize: wide ? 13 : 12,
                              color: AppColors.text2,
                              fontFeatures: const [
                                FontFeature.tabularFigures()
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              // 右下播放键
              Positioned(
                right: wide ? 22 : 14,
                bottom: wide ? 20 : 14,
                child: _PlayFab(size: wide ? 54 : 46),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// 剩余时间标签
  static String remainingLabel(Segment seg, double elapsed) {
    final left = seg.durationSeconds - elapsed;
    if (left <= 0) return S.minutes(0);
    final m = (left / 60).ceil();
    if (m >= 60) {
      return S.hours(m / 60);
    }
    return S.minutes(m);
  }

  static String _mmss(double seconds) {
    final s = seconds.clamp(0, 99 * 60 + 59).floor();
    final mm = (s ~/ 60).toString().padLeft(2, '0');
    final ss = (s % 60).toString().padLeft(2, '0');
    return '$mm:$ss';
  }

  static Segment? _findSegment(Journey j, String segId) {
    for (final s in j.segments) {
      if (s.id == segId) return s;
    }
    return null;
  }
}

/// 金色圆形播放键
class _PlayFab extends StatelessWidget {
  final double size;

  const _PlayFab({required this.size});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: const BoxDecoration(
        color: AppColors.accent,
        shape: BoxShape.circle,
        boxShadow: [
          BoxShadow(
            color: Color(0x73000000),
            blurRadius: 18,
            offset: Offset(0, 6),
          ),
        ],
      ),
      child: Icon(
        Icons.play_arrow_rounded,
        color: const Color(0xFF1A1408),
        size: size * 0.52,
      ),
    );
  }
}
