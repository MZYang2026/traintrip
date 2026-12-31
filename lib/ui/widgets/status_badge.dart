// 哐当哐当 · 路段状态胶囊
//
// G16/G17：状态用「图标形状 + 文字 + 颜色」三重编码，不靠单一颜色区分。
//   · 未看   → 空心圆 + 文字 `未看`，中性灰
//   · 观看中 → 半实心圆 + `观看中 42%`，暖金
//   · 已看完 → 勾 + `已看完`，青瓷绿（唯一使用辅助色的语义）
//   · 未解锁 → 锁 + `未解锁`，灰（仅付费线路）
//
// 数据来自 G5 的 PlaybackMemory.statusFor / progressFractionFor。

import 'package:flutter/material.dart';

import '../../core/i18n.dart';
import '../../core/storage/preferences.dart';
import '../theme/app_theme.dart';

class StatusBadge extends StatelessWidget {
  final SegmentWatchStatus status;

  /// 该段进度 0~1；仅「观看中」用于显示百分比
  final double progress;

  /// 是否未解锁（优先于 status 显示）
  final bool locked;

  const StatusBadge({
    this.status = SegmentWatchStatus.unseen,
    this.progress = 0,
    this.locked = false,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final Color fg;
    final Color bg;
    final IconData icon;
    final String label;

    if (locked) {
      fg = AppColors.text3;
      bg = AppColors.neutralSoft;
      icon = Icons.lock_outline;
      label = S.lockedBadge;
    } else {
      switch (status) {
        case SegmentWatchStatus.completed:
          fg = AppColors.done;
          bg = AppColors.doneSoft;
          icon = Icons.check_circle;
          label = S.completedBadge;
        case SegmentWatchStatus.watching:
          fg = AppColors.accent;
          bg = AppColors.accentSoft;
          icon = Icons.contrast;
          label = S.watchingPct((progress.clamp(0.0, 1.0) * 100).round());
        case SegmentWatchStatus.unseen:
          fg = AppColors.text2;
          bg = AppColors.neutralSoft;
          icon = Icons.radio_button_unchecked;
          label = S.unseenBadge;
      }
    }

    return Container(
      height: 22,
      padding: const EdgeInsets.symmetric(horizontal: 7),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 11, color: fg),
          const SizedBox(width: 4),
          Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w500,
              color: fg,
              height: 1.0,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}
