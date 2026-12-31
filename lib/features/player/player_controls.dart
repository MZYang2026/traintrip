// 哐当哐当 · 播放控制栏

import 'package:flutter/material.dart';

import '../../core/engine/journey_engine.dart';
import '../../core/engine/kinematics.dart';
import '../../core/fx/fx_director.dart';
import '../../core/fx/journey_event.dart';
import '../../core/i18n.dart';
import '../../core/journey/layer_role.dart';
import '../../ui/a11y.dart';
import '../../ui/theme/app_theme.dart';
import '../../ui/widgets/common.dart';

/// 播放控制栏
///
/// 设计原则：**不打断沉浸**。控件低调，用户不操作时几乎注意不到。
class PlayerControls extends StatelessWidget {
  final JourneyEngine engine;

  /// 是否显示（用户点击时淡入，一段时间后淡出）
  final bool visible;

  final VoidCallback onToggleVisibility;

  /// 上一段（第一段时为 null，按钮置灰）
  final VoidCallback? onPreviousSegment;

  /// 下一段（最后一段时为 null，按钮置灰）
  final VoidCallback? onNextSegment;

  /// 打开路段列表
  final VoidCallback? onOpenChapters;

  /// 暂停/继续（由播放页接管，以便过渡中先完成过渡再暂停）
  final VoidCallback? onTogglePause;

  /// 是否处于「过渡结束后将暂停」的待暂停状态
  final bool pausePending;

  const PlayerControls({
    required this.engine,
    required this.visible,
    required this.onToggleVisibility,
    this.onPreviousSegment,
    this.onNextSegment,
    this.onOpenChapters,
    this.onTogglePause,
    this.pausePending = false,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final a11y = A11yScope.of(context);

    // ⚠️ 整栏监听引擎：暂停/继续后按钮图标必须从「暂停」切到「继续」。
    //    此前只有速度指示内部监听了 engine，按钮图标不会随状态刷新。
    return AnimatedBuilder(
      animation: engine,
      builder: (context, _) => AnimatedOpacity(
        opacity: visible ? 1.0 : 0.0,
        duration: a11y.reduceMotion
            ? Duration.zero
            : const Duration(milliseconds: 280),
        child: Align(
          alignment: Alignment.bottomCenter,
          child: Container(
            margin: const EdgeInsets.only(bottom: 32),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              // ⚠️ 此前误用 media.disableAnimations 充当「减弱透明度」。
              // 两者是 iOS 上**独立**的设置，用户只开透明度时App 应响应。
              color: AppTheme.controlBarBackground(
                reduceTransparency: a11y.reduceTransparency,
              ),
              borderRadius: BorderRadius.circular(999),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                RoundButton(
                  icon: Icons.format_list_bulleted,
                  label: S.segmentList,
                  onTap: onOpenChapters,
                ),
                RoundButton(
                  icon: Icons.skip_previous,
                  label: S.prevSegment,
                  onTap: onPreviousSegment,
                  enabled: onPreviousSegment != null,
                ),
                RoundButton(
                  icon: (engine.isPaused || pausePending)
                      ? Icons.play_arrow
                      : Icons.pause,
                  label: (engine.isPaused || pausePending) ? S.resumeShort : S.pause,
                  onTap: () {
                    (onTogglePause ?? engine.togglePause)();
                    onToggleVisibility();
                  },
                ),
                RoundButton(
                  icon: Icons.skip_next,
                  label: S.nextSegment,
                  onTap: onNextSegment,
                  enabled: onNextSegment != null,
                ),
                Container(
                  width: 1,
                  height: 22,
                  margin: const EdgeInsets.symmetric(horizontal: 4),
                  color: Colors.white24,
                ),
                RoundButton(
                  icon: Icons.remove,
                  label: S.slower,
                  onTap: () {
                    engine.setSpeed(engine.globalSpeed - 0.5);
                    onToggleVisibility();
                  },
                ),
                _SpeedIndicator(engine: engine),
                RoundButton(
                  icon: Icons.add,
                  label: S.faster,
                  onTap: () {
                    engine.setSpeed(engine.globalSpeed + 0.5);
                    onToggleVisibility();
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 速度指示（×0.5 ~ ×3.0）
class _SpeedIndicator extends StatelessWidget {
  final JourneyEngine engine;

  const _SpeedIndicator({required this.engine});

  @override
  Widget build(BuildContext context) {
    // 监听引擎通知以刷新显示
    return AnimatedBuilder(
      animation: engine,
      builder: (context, _) {
        final tooFast = engine.nearLayerScreenPerSecond(
              MediaQuery.of(context).size.width,
            ) >
            KinematicsAssert.maxForegroundScreensPerSecond;

        return Semantics(
          label: S.speedLabel(engine.globalSpeed),
          child: Container(
            width: 52,
            height: 48,
            alignment: Alignment.center,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    '${engine.globalSpeed.toStringAsFixed(1)}×',
                    style: TextStyle(
                      color: tooFast ? Colors.orange : Colors.white,
                      fontSize: 15,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  if (tooFast)
                    Text(
                      S.tooFast,
                      style: TextStyle(color: Colors.orange, fontSize: 9),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// 调试面板（仅 debug 模式）
class DebugPanel extends StatelessWidget {
  final JourneyEngine engine;
  final double viewportWidth;

  /// 旅途事件状态（可为空）
  final FxDirector? fx;

  const DebugPanel({
    required this.engine,
    required this.viewportWidth,
    this.fx,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    return Positioned(
      left: 16,
      right: 16,
      bottom: 110,
      // 调试信息不进入 VoiceOver 语义树
      child: ExcludeSemantics(
        child: AnimatedBuilder(
        animation: engine,
        builder: (context, _) {
          return Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.7),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '运动学 · 已运行 ${engine.elapsedSeconds.toStringAsFixed(0)}s'
                  ' · ${engine.currentSegment?.name ?? "未装载"}',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 11,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(height: 6),
                for (final role in kDrawOrder)
                  _DebugRow(
                    role: role,
                    engine: engine,
                    viewportWidth: viewportWidth,
                  ),

                // 旅途事件状态——验证隧道/进站/会车是否按时间轴触发
                if (fx != null) ...[
                  const SizedBox(height: 8),
                  Divider(color: Colors.white24, height: 1),
                  const SizedBox(height: 6),
                  Text(
                    '旅途事件 · 段内 ${fx!.segmentElapsed.toStringAsFixed(0)}s'
                    ' · 暗场 ${(fx!.state.darkness * 100).round()}%'
                    ' · 速度 ${fx!.state.speedScale.toStringAsFixed(2)}×'
                    ' · 抖动 ${(fx!.state.shake * 100).round()}%'
                    '${fx!.state.activeEvent == null ? '' : ' · ${switch (fx!.state.activeEvent!) { JourneyEventType.tunnel => '隧道', JourneyEventType.station => '进站', JourneyEventType.passing => '会车' }}'}',
                    style: const TextStyle(
                      color: Colors.white70,
                      fontSize: 10,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ],
            ),
          );
        },
        ),
      ),
    );
  }
}

class _DebugRow extends StatelessWidget {
  final LayerRole role;
  final JourneyEngine engine;
  final double viewportWidth;

  const _DebugRow({
    required this.role,
    required this.engine,
    required this.viewportWidth,
  });

  @override
  Widget build(BuildContext context) {
    final speed = kBaseSpeeds[role]! * engine.effectiveSpeed;
    final loop = loopSeconds(role, viewportWidth);

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 1.5),
      child: Row(
        children: [
          SizedBox(
            width: 62,
            child: Text(role.label,
                style: const TextStyle(color: Colors.white70, fontSize: 10)),
          ),
          SizedBox(
            width: 66,
            child: Text('${speed.round()} px/s',
                style: const TextStyle(color: Colors.white54, fontSize: 10)),
          ),
          SizedBox(
            width: 54,
            child: Text('${loop.toStringAsFixed(0)}s/圈',
                style: const TextStyle(color: Colors.white54, fontSize: 10)),
          ),
          // 速度条
          Expanded(
            child: Container(
              height: 5,
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(3),
              ),
              child: FractionallySizedBox(
                alignment: Alignment.centerLeft,
                widthFactor: (speed / 660).clamp(0.0, 1.0),
                child: Container(
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.45),
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

