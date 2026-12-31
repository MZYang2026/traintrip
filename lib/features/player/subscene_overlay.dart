// 哐当哐当 · 子场景文案与轻量路线进度
//
// G13 / G14：
//   · 文案只展示，不拦截点击，不新增事件、不改事件时间；
//   · 节点时间随段内播放时间（0.5×～3× 同步缩放，暂停即暂停）；
//   · 路线进度按「5 个路段 × 3 个节点」共 15 个位置展示，
//     路段为主刻度（组间距），节点为次刻度（组内小块）。

import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/i18n.dart';
import '../../core/journey/journey.dart';
import '../../core/journey/subscene.dart';

/// 子场景文案层（标题 + 副文案）
///
/// 不透明度和挂载时机由 [SubsceneNarrator] 驱动，本身不做定时动画。
class SubsceneCaption extends StatelessWidget {
  final SubsceneDisplay display;

  const SubsceneCaption({required this.display, super.key});

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    final node = display.node;
    final opacity = display.opacity.clamp(0.0, 1.0);

    return IgnorePointer(
      child: Semantics(
        container: true,
        label: '${node.title}，${node.subtitle}',
        child: ExcludeSemantics(
          child: Opacity(
            opacity: opacity,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 360),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(14),
                  gradient: LinearGradient(
                    begin: Alignment.centerLeft,
                    end: Alignment.centerRight,
                    colors: [
                      Colors.black.withValues(alpha: 0.50),
                      Colors.black.withValues(alpha: 0.18),
                    ],
                  ),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.10),
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 10, 16, 11),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        width: 2.5,
                        height: 38,
                        margin: const EdgeInsets.only(top: 1),
                        decoration: BoxDecoration(
                          color: primary.withValues(alpha: 0.9),
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                      const SizedBox(width: 11),
                      Flexible(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              node.title,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 17,
                                fontWeight: FontWeight.w500,
                                letterSpacing: 1.4,
                                height: 1.2,
                                shadows: [
                                  Shadow(
                                    color: Colors.black54,
                                    blurRadius: 8,
                                    offset: Offset(0, 1),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 5),
                            Text(
                              node.subtitle,
                              style: const TextStyle(
                                color: Colors.white70,
                                fontSize: 12,
                                height: 1.45,
                                letterSpacing: 0.3,
                                shadows: [
                                  Shadow(
                                    color: Colors.black54,
                                    blurRadius: 6,
                                    offset: Offset(0, 1),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 轻量路线进度：5 个路段为主刻度，每段 3 个节点为次刻度
///
/// 未配置节点的路段（兼容旧线路）按 3 个等宽占位节点展示，
/// 保证路线进度始终是 15 个位置；只展示，不提供点击跳转。
class RouteProgressRail extends StatelessWidget {
  final Journey journey;
  final int segmentIndex;
  final double segmentLocalSeconds;

  const RouteProgressRail({
    required this.journey,
    required this.segmentIndex,
    required this.segmentLocalSeconds,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    final segments = journey.segments;
    if (segments.isEmpty) return const SizedBox.shrink();

    final current = segmentIndex.clamp(0, segments.length - 1);
    final local = segmentLocalSeconds.isFinite && segmentLocalSeconds > 0
        ? segmentLocalSeconds
        : 0.0;

    final children = <Widget>[];
    for (var i = 0; i < segments.length; i++) {
      if (i > 0) children.add(const SizedBox(width: 3));
      final seg = segments[i];
      final nodes = seg.subscenes;
      if (nodes.isNotEmpty) {
        for (var j = 0; j < nodes.length; j++) {
          if (j > 0) children.add(const SizedBox(width: 1.5));
          final node = nodes[j];
          final fill = _fillForNode(
            segIndex: i,
            current: current,
            local: local,
            nodeStart: node.startSeconds,
            nodeEnd: node.endSeconds,
          );
          children.add(
            Expanded(
              flex: math.max(1, node.durationSeconds.round()),
              child: _RailBlock(
                key: ValueKey('route-node-${seg.id}-$j'),
                fill: fill,
                color: primary,
              ),
            ),
          );
        }
      } else {
        // 尚未配置节点的路段：3 个等宽占位次刻度
        const slots = 3;
        final dur = seg.durationSeconds;
        for (var j = 0; j < slots; j++) {
          if (j > 0) children.add(const SizedBox(width: 1.5));
          final start = dur * j / slots;
          final end = dur * (j + 1) / slots;
          final fill = _fillForNode(
            segIndex: i,
            current: current,
            local: local,
            nodeStart: start,
            nodeEnd: end,
          );
          children.add(
            Expanded(
              flex: math.max(1, (dur / slots).round()),
              child: _RailBlock(
                key: ValueKey('route-node-${seg.id}-$j'),
                fill: fill,
                color: primary,
              ),
            ),
          );
        }
      }
    }

    return Semantics(
      container: true,
      label: S.routeProgressA11y(current + 1, segments.length),
      child: ExcludeSemantics(
        child: SizedBox(
          height: 3,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: children,
          ),
        ),
      ),
    );
  }

  double _fillForNode({
    required int segIndex,
    required int current,
    required double local,
    required double nodeStart,
    required double nodeEnd,
  }) {
    if (segIndex < current) return 1.0;
    if (segIndex > current) return 0.0;
    if (local >= nodeEnd) return 1.0;
    if (local <= nodeStart || nodeEnd <= nodeStart) return 0.0;
    return ((local - nodeStart) / (nodeEnd - nodeStart)).clamp(0.0, 1.0);
  }
}

class _RailBlock extends StatelessWidget {
  final double fill;
  final Color color;

  const _RailBlock({required this.fill, required this.color, super.key});

  @override
  Widget build(BuildContext context) {
    final value = fill.clamp(0.0, 1.0);
    return ClipRRect(
      borderRadius: BorderRadius.circular(1.5),
      child: ColoredBox(
        color: Colors.white.withValues(alpha: 0.16),
        child: Align(
          alignment: Alignment.centerLeft,
          child: FractionallySizedBox(
            widthFactor: value,
            heightFactor: 1.0,
            child: ColoredBox(color: color),
          ),
        ),
      ),
    );
  }
}
