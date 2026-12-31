// 哐当哐当 · 「开始旅途」主行动卡
//
// ⚠️ 与「继续观看」互补：
//   · 有观看记录 → 显示 ContinueCard（继续上次位置）；
//   · 无观看记录（首次进入 / 全部看完）→ 显示本卡片，明确告诉用户从哪里开始。
//   两者不同时出现，避免首页出现两个「播放入口」争抢注意力。
//
// G17-B：改为铺满左栏的高卡（与 ContinueCard 同尺寸）：
//   眉题「开始旅途」+ 大标题「从「成都平原」出发」+ 5 格路段进度 + 播放键。

import 'package:flutter/material.dart';

import '../../core/i18n.dart';
import '../../core/journey/journey.dart';
import '../../core/storage/preferences.dart';
import '../../ui/layout_breakpoints.dart';
import '../../ui/theme/app_theme.dart';
import '../../ui/widgets/segment_progress_cells.dart';

class StartJourneyCard extends StatelessWidget {
  final Journey journey;
  final VoidCallback onTap;

  /// 播放记忆（可空）：用于底部 5 格进度与「x / 5 段已看完」
  final PlaybackMemory? memory;

  const StartJourneyCard({
    required this.journey,
    required this.onTap,
    this.memory,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final wide = isWideLayout(MediaQuery.sizeOf(context));
    final first = journey.segments.isEmpty ? null : journey.segments.first;
    final total = journey.segments.length;
    final done = memory?.completedCountFor(journey.id) ?? 0;

    final title = first == null ? S.startJourney : S.departFrom(first.name);
    final subtitle = S.startSubtitle(journey.estimatedMinutes, total);

    return Semantics(
      button: true,
      label: S.isEn
          ? '${S.startJourney}, ${journey.name}, $subtitle'
          : '${S.startJourney}，${journey.name}，$subtitle',
      child: ClipRRect(
        borderRadius: BorderRadius.circular(wide ? 18 : 16),
        child: Stack(
          fit: StackFit.expand,
          children: [
            // 暖金偏棕的暗色渐变底 + 金色描边
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment(0.6, 0.9),
                  colors: [Color(0xFF241E15), Color(0xFF1A1A1A)],
                  stops: [0.0, 0.62],
                ),
              ),
            ),
            IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(wide ? 18 : 16),
                  border: Border.all(color: AppColors.accentBorderStrong),
                ),
              ),
            ),
            Material(
              color: Colors.transparent,
              child: InkWell(
                onTap: onTap,
                child: Stack(
                  children: [
                    Padding(
                      padding: EdgeInsets.fromLTRB(
                        wide ? 22 : 17,
                        wide ? 22 : 17,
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
                                S.startJourney,
                                style: AppText.eyebrow.copyWith(
                                  fontSize: wide ? 13 : 12,
                                ),
                              ),
                            ],
                          ),
                          SizedBox(height: wide ? 12 : 10),
                          Text(
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: wide ? 30 : 22,
                              fontWeight: FontWeight.w600,
                              color: AppColors.text1,
                              height: 1.15,
                            ),
                          ),
                          SizedBox(height: wide ? 6 : 4),
                          Text(
                            subtitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: wide ? 13 : 12,
                              color: AppColors.text2,
                            ),
                          ),
                          const Spacer(),
                          SegmentProgressCells(
                            journey: journey,
                            memory: memory ?? PlaybackMemory.empty,
                            height: 3,
                            gap: 6,
                          ),
                          const SizedBox(height: 8),
                          Padding(
                            padding: EdgeInsets.only(right: wide ? 64 : 56),
                            child: Text(
                              S.segmentsDoneOf(done, total),
                              style: TextStyle(
                                fontSize: wide ? 13 : 12,
                                color: AppColors.text3,
                                fontFeatures: const [
                                  FontFeature.tabularFigures()
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    Positioned(
                      right: wide ? 22 : 14,
                      bottom: wide ? 20 : 14,
                      child: Container(
                        width: wide ? 54 : 48,
                        height: wide ? 54 : 48,
                        decoration: const BoxDecoration(
                          color: AppColors.accent,
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          Icons.play_arrow_rounded,
                          color: const Color(0xFF1A1408),
                          size: wide ? 28 : 24,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
