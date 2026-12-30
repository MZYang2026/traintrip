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
//
// G9：
//  · 过渡期间两个场景共用控制器混合后的 baseSpeed，速度无阶跃。
//  · 暂停状态下的手动跳段由本地 Ticker 按真实时间推进过渡，
//    并按真实时间走完后停在稳定画面。

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../../core/engine/journey_engine.dart';
import '../../core/engine/kinematics.dart';
import '../../core/engine/segment_transition.dart';
import '../../core/fx/weather_overlay.dart';
import '../../core/journey/journey.dart';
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

  /// 路段基础速度倍率（过渡期间由控制器混合）
  final double baseSpeedMultiplier;

  /// 近景层额外速度倍率（G11 云幕遮挡时临时加速）
  final double foregroundSpeedMultiplier;

  const SegmentScene({
    required this.segment,
    required this.engine,
    required this.viewportWidth,
    required this.viewportHeight,
    required this.localSeconds,
    required this.showForeground,
    this.baseSpeedMultiplier = 1.0,
    this.foregroundSpeedMultiplier = 1.0,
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
        baseSpeedMultiplier: role == LayerRole.foreground
            ? baseSpeedMultiplier * foregroundSpeedMultiplier
            : baseSpeedMultiplier,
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
class SegmentTransitionView extends StatefulWidget {
  final SegmentTransitionController controller;
  final JourneyEngine engine;
  final double viewportWidth;
  final double viewportHeight;
  final bool showForeground;

  /// 是否允许绘制雨滴（省电模式关闭时雨雾改用实色冷灰雾幕）
  final bool rainEnabled;

  /// 段落切换回调（用于同步旅途事件调度等）
  final void Function(Segment segment, double localSeconds)? onSegmentChanged;

  /// 线路完播回调（末段到达终点时触发，可能在 build 阶段调用，勿直接 setState）
  final VoidCallback? onCompleted;

  /// 过渡结束回调（帧后触发，可安全 setState / 暂停引擎）
  final VoidCallback? onTransitionEnded;

  const SegmentTransitionView({
    required this.controller,
    required this.engine,
    required this.viewportWidth,
    required this.viewportHeight,
    required this.showForeground,
    this.rainEnabled = true,
    this.onSegmentChanged,
    this.onCompleted,
    this.onTransitionEnded,
    super.key,
  });

  @override
  State<SegmentTransitionView> createState() => _SegmentTransitionViewState();
}

class _SegmentTransitionViewState extends State<SegmentTransitionView>
    with SingleTickerProviderStateMixin {
  /// 仅在「引擎已暂停但过渡仍在进行」（暂停状态手动跳段）时启用，
  /// 按真实帧间隔推进过渡；平时不常驻，避免暂停时仍每帧出帧耗电。
  Ticker? _ticker;
  Duration _lastTick = Duration.zero;

  bool _lastSeenTransitioning = false;

  void _startTicker() {
    if (!widget.engine.isPaused) return;
    if (!widget.controller.isTransitioning) return;
    _ticker ??= createTicker(_onTick);
    if (!_ticker!.isActive) {
      _lastTick = Duration.zero;
      _ticker!.start();
    }
  }

  void _onTick(Duration elapsed) {
    final dt = (elapsed - _lastTick).inMicroseconds / 1e6;
    _lastTick = elapsed;
    // 引擎恢复播放后由 tick() 按引擎帧推进，不能让 Ticker 重复累加
    if (!widget.engine.isPaused) {
      _ticker?.stop();
      return;
    }
    final controller = widget.controller;
    if (controller.isTransitioning && dt > 0) {
      controller.advanceTransition(dt);
    }
    if (mounted) setState(() {});
    if (!controller.isTransitioning) {
      _ticker?.stop();
    }
  }

  @override
  void dispose() {
    _ticker?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<double>(
      valueListenable: widget.engine.elapsed,
      builder: (context, elapsed, _) {
        // ⚠️ 每帧推进时间轴——这是画面能动的唯一来源
        widget.controller.tick(elapsed, paused: widget.engine.isPaused);
        final state = widget.controller.state;

        // 段落变化时通知外部（事件调度需换到新段的时间轴）
        widget.onSegmentChanged?.call(state.segment, state.localSeconds);
        if (state.isCompleted) widget.onCompleted?.call();

        final transitioning = state.isTransitioning;

        // 过渡刚结束：帧后通知外部（用于「先完成过渡再暂停」与 HUD 刷新）
        if (_lastSeenTransitioning && !transitioning) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) widget.onTransitionEnded?.call();
          });
        }
        _lastSeenTransitioning = transitioning;

        // 暂停状态下的过渡需要本地 Ticker 推进
        if (transitioning && widget.engine.isPaused) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted) return;
            _startTicker();
          });
        }

        final prev = state.previous;
        final kind = state.transitionKind;
        final tunnel = transitioning && kind == BoundaryTransitionKind.tunnel;
        final fog = transitioning &&
            (kind == BoundaryTransitionKind.rainFog ||
                kind == BoundaryTransitionKind.mistVeil);

        // 单段画面构建（避免各过渡分支重复参数）
        SegmentScene scene(Segment segment, double seconds) => SegmentScene(
              segment: segment,
              engine: widget.engine,
              viewportWidth: widget.viewportWidth,
              viewportHeight: widget.viewportHeight,
              // ⚠️ 始终用段内局部时间：idle 时用引擎全局 elapsed 会让
              //    画面前后相位脱节——换段时画面从全局时间继续，
              //    而进度条和事件从 0 起算，且过渡结束瞬间还会跳帧。
              localSeconds: seconds,
              showForeground: widget.showForeground,
              baseSpeedMultiplier: state.baseSpeed,
              foregroundSpeedMultiplier: state.foregroundSpeedMultiplier,
            );

        // G10 隧道黑场：遮挡峰值中点才换景，旧段/新段二选一渲染，绝不同屏叠加
        if (tunnel) {
          final showNew = state.sceneSwitched || prev == null;
          return Stack(
            fit: StackFit.expand,
            children: [
              if (showNew)
                scene(state.segment, state.localSeconds)
              else
                // 旧段从切换瞬间的位置继续滚动，不在换景前冻结/清零
                scene(prev, state.previousSeconds),
              if (state.coverOpacity > 0.001)
                ExcludeSemantics(
                  child: TunnelOverlay(
                    darkness: state.coverOpacity,
                    opaque: true,
                  ),
                ),
            ],
          );
        }

        // G11 雨雾 / 云幕：遮挡峰值窗口内短暂交叉淡化，雾幕覆盖在上层
        if (fog) {
          final blend = state.sceneBlend;
          final oldOpacity = 1.0 - blend;
          final isRainFog = kind == BoundaryTransitionKind.rainFog;

          // 省电模式：雨滴关闭时雨雾峰值改用 0.95 实色冷灰雾幕
          var coverOpacity = state.coverOpacity;
          if (isRainFog && !widget.rainEnabled) {
            coverOpacity =
                (state.coverOpacity / 0.9 * 0.95).clamp(0.0, 0.95);
          }

          return Stack(
            fit: StackFit.expand,
            children: [
              if (blend > 0.001)
                Opacity(
                  opacity: blend,
                  child: scene(state.segment, state.localSeconds),
                ),
              if (prev != null && oldOpacity > 0.001)
                Opacity(
                  opacity: oldOpacity,
                  child: scene(prev, state.previousSeconds),
                ),
              if (coverOpacity > 0.001)
                ExcludeSemantics(
                  child: FogVeilOverlay(
                    kind: isRainFog
                        ? FogVeilKind.rainFog
                        : FogVeilKind.mistVeil,
                    opacity: coverOpacity,
                    rainEnabled: widget.rainEnabled,
                    shakeSeed: widget.engine.elapsedSeconds,
                  ),
                ),
            ],
          );
        }

        // 顺序：新段在下，旧段在上
        return Stack(
          fit: StackFit.expand,
          children: [
            Opacity(
              opacity: state.currentOpacity,
              child: scene(state.segment, state.localSeconds),
            ),
            if (prev != null && transitioning)
              Opacity(
                opacity: state.previousOpacity,
                child: scene(prev, state.previousSeconds),
              ),
          ],
        );
      },
    );
  }
}
