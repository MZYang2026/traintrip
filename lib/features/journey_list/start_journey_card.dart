// 哐当哐当 · 「开始旅途」入口卡片
//
// ⚠️ 与「继续观看」互补：
//   · 有观看记录 → 显示 ContinueCard（继续上次位置）；
//   · 无观看记录（首次进入 / 全部看完）→ 显示本卡片，明确告诉用户从哪里开始。
//   两者不同时出现，避免首页出现两个「播放入口」争抢注意力。

import 'package:flutter/material.dart';

import '../../core/journey/journey.dart';
import '../../ui/theme/app_theme.dart';

class StartJourneyCard extends StatelessWidget {
  final Journey journey;
  final VoidCallback onTap;

  const StartJourneyCard({
    required this.journey,
    required this.onTap,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final accent = AppTheme.dark().colorScheme.primary;
    final firstSegment = journey.segments.isEmpty ? null : journey.segments.first;

    final subtitle = firstSegment == null
        ? '全程约 ${journey.estimatedMinutes} 分钟'
        : '从「${firstSegment.name}」出发 · 全程约 ${journey.estimatedMinutes} 分钟';

    return Padding(
      padding: const EdgeInsets.only(bottom: 20),
      child: Semantics(
        button: true,
        label: '开始旅途，${journey.name}，$subtitle',
        child: Material(
          color: const Color(0xFF1C1C1C),
          borderRadius: BorderRadius.circular(16),
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: onTap,
            child: Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: accent.withValues(alpha: 0.28)),
              ),
              child: Row(
                children: [
                  // 播放图标
                  Container(
                    width: 46,
                    height: 46,
                    decoration: BoxDecoration(
                      color: accent.withValues(alpha: 0.16),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(Icons.play_arrow_rounded,
                        color: accent, size: 28),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '开始旅途',
                          style: TextStyle(
                            color: accent,
                            fontSize: 17,
                            fontWeight: FontWeight.w600,
                            letterSpacing: 1.5,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          subtitle,
                          style: const TextStyle(
                            fontSize: 12,
                            color: Colors.white54,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Icon(Icons.chevron_right, color: accent, size: 22),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
