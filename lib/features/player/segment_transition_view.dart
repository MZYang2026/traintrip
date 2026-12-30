// 哐当哐当 · 段落过渡渲染
//
// ⚠️ 过渡期间需要**同时渲染两段画面**：
//   · 旧段淡出（继续滚动，不得冻结）
//   · 新段淡入（从自身局部时间 0 起算）
//
// 叠加顺序：新段在下、旧段在上——
//   若旧段在下，透明处会露出新段之上、背景之下，
//   表现为"两层画面互相穿插"；新段在下则过渡更干净。
//
// ⚠️ 本文件承担**每帧驱动**的责任（见 SegmentTransitionView 的注释）：
//    引擎的 _onTick 只更新 elapsed.value，**不调用 notifyListeners()**，
//    所以外层 AnimatedBuilder 不会每帧重建。若把 tick 放在外层 build 里，
//    时间轴将永久冻结——实测表现为"画面完全静止，像素差 0.00"。

import 'package:flutter/material.dart';

import '../../core/engine/journey_engine.dart';
import '../../core/engine/kinematics.dart';
import '../../core/engine/segment_transition.dart';
import '../../core/journey/layer_role.dart';
import '../../core/journey/segment.dart';
import '../../ui/widgets/common.dart';
import 'parallax_layer_view.dart';

/// 单段的四层画面
class SegmentScene extends StatelessWidget {
  final Segment segment;
  final JourneyEngine engine;
  final double viewportWidth;
  final double viewportHeight;

  /// 该段的局部时间（秒）——决定图层偏移
  ///
  /// ⚠️ 为 null 时表示"跟随引擎实时时间"（idle 状态）。
  ///    过渡期间才传入固定的局部时间，两段各自独立。
  final double? localSeconds;

  /// 是否渲染近景层（无障碍/省电时关闭）
  final bool showForeground;

  const SegmentScene({
    required this.segment,
    required this.engine,
    required this.viewportWidth,
    required this.viewportHeight,
    required this.localSeconds,
    required this.showForeground,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        for (var i = 0; i < kDrawOrder.length; i++)
          if (showForeground || kDrawOrder[i] != LayerRole.foreground)
            _buildLayer(kDrawOrder[i]),
      ],
    );
  }

  Widget _buildLayer(LayerRole role) {
    final spec = segment.layers[role];

    Widget content;
    if (spec == null || spec.files.isEmpty) {
      content = LayerPlaceholder(role: role);
    } else {
      content = ParallaxLayerView(
        layer: spec,
        engine: engine,
        viewportWidth: viewportWidth,
        viewportHeight: viewportHeight,
        layerIndex: kDrawOrder.indexOf(role),
        localTimeOverride: localSeconds,
      );
    }

    return SeamMask(child: content);
  }
}

/// 段落过渡视图
///
/// ## ⚠️ 为什么在这里做每帧驱动
///
/// [JourneyEngine] 的 `_onTick` 每帧只更新 `elapsed`（ValueNotifier），
/// **不调用 `notifyListeners()`**——后者仅在 setSpeed/setDarkness 等
/// 状态变更时触发。
///
/// 因此外层 `AnimatedBuilder(animation: engine)` **不会每帧重建**。
/// 若把 `controller.tick()` 放在外层 build 里，时间轴永不推进，
/// 画面完全静止（实测像素差 0.00）。
///
/// 正确做法：本组件自己监听 `engine.elapsed`，在 builder 内 tick，
/// 使"重建链"与"时间推进"闭合成环。
class SegmentTransitionView extends StatelessWidget {
  final SegmentTransitionController controller;
  final JourneyEngine engine;
  final double viewportWidth;
  final double viewportHeight;
  final bool showForeground;

  /// 段落切换回调（用于同步旅途事件调度等）
  final void Function(Segment segment, double localSeconds)? onSegmentChanged;

  /// 线路完播回调（末段到达终点时触发，可能在 build 阶段调用，勿直接 setState）
  final VoidCallback? onCompleted;

  const SegmentTransitionView({
    required this.controller,
    required this.engine,
    required this.viewportWidth,
    required this.viewportHeight,
    required this.showForeground,
    this.onSegmentChanged,
    this.onCompleted,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<double>(
      valueListenable: engine.elapsed,
      builder: (context, elapsed, _) {
        // ⚠️ 每帧推进时间轴——这是画面能动的唯一来源
        controller.tick(elapsed, paused: engine.isPaused);
        final state = controller.state;

        // 段落变化时通知外部（事件调度需换到新段的时间轴）
        onSegmentChanged?.call(state.segment, state.localSeconds);
        if (state.isCompleted) onCompleted?.call();

        final prev = state.previous;

        // 顺序：新段在下，旧段在上
        return Stack(
          fit: StackFit.expand,
          children: [
            Opacity(
              opacity: state.currentOpacity,
              child: SegmentScene(
                segment: state.segment,
                engine: engine,
                viewportWidth: viewportWidth,
                viewportHeight: viewportHeight,
                // ⚠️ 始终用段内局部时间：idle 时用引擎全局 elapsed 会让
                //    画面前后相位脱节——换段时画面从全局时间继续，
                //    而进度条和事件从 0 起算，且过渡结束瞬间还会跳帧。
                localSeconds: state.localSeconds,
                showForeground: showForeground,
              ),
            ),
            if (prev != null && state.isTransitioning)
              Opacity(
                opacity: state.previousOpacity,
                child: SegmentScene(
                  segment: prev,
                  engine: engine,
                  viewportWidth: viewportWidth,
                  viewportHeight: viewportHeight,
                  // 旧段用过渡内时间，继续滚动（约束 1）
                  localSeconds: state.previousSeconds,
                  showForeground: showForeground,
                ),
              ),
          ],
        );
      },
    );
  }
}