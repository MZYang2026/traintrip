// 哐当哐当 · 视差图层视图

import 'package:flutter/material.dart';

import '../../core/engine/journey_engine.dart';
import '../../core/journey/layer_role.dart';
import '../../core/journey/layer_spec.dart';
import 'crossfade_strip.dart';

/// 单个视差图层。
///
/// 监听引擎的 [JourneyEngine.elapsed] 重绘，位移由引擎统一计算——
/// **本类不含任何运动学计算**，只负责渲染。
class ParallaxLayerView extends StatelessWidget {
  final LayerSpec layer;
  final JourneyEngine engine;
  final double viewportWidth;
  final double viewportHeight;

  /// 图层绘制顺序索引（用于计算垂直起伏相位）
  final int layerIndex;

  /// ⚠️ 段内局部时间覆盖值
  ///
  /// 为 null 时用引擎的全局 elapsed（常规播放）。
  /// 非 null 时用该值计算偏移——这是**段落过渡**的关键：
  /// 过渡期间新旧两段各自用自己的局部时间，
  /// 否则两段会共用同一时间基准，偏移量打架（约束 2）。
  final double? localTimeOverride;

  /// 路段基础速度倍率（过渡期间由控制器平滑混合）
  final double baseSpeedMultiplier;

  const ParallaxLayerView({
    required this.layer,
    required this.engine,
    required this.viewportWidth,
    required this.viewportHeight,
    required this.layerIndex,
    this.localTimeOverride,
    this.baseSpeedMultiplier = 1.0,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<double>(
      valueListenable: engine.elapsed,
      builder: (context, value, child) {
        // ⚠️ 段落过渡时用局部时间，其余用全局时间
        final time = localTimeOverride ?? value;

        final offset = engine.offsetForAt(
          layer,
          viewportWidth,
          time,
          baseSpeedMultiplier: baseSpeedMultiplier,
        );
        final vertical = engine.verticalOffsetForAt(layer, viewportWidth, time);

        // 交叉淡化：每张图左右羽化，接缝处交叉淡化
        // 底层（C 层）不羽化，作为画面兜底
        final feather = defaultFeather()[layer.role] ?? 0.22;

        return Transform.translate(
          offset: Offset(0, vertical),
          child: CrossFadeStrip(
            layer: layer,
            offset: offset,
            viewportWidth: viewportWidth,
            viewportHeight: viewportHeight,
            feather: feather,
          ),
        );
      },
    );
  }
}

/// 图层占位图（素材缺失时显示）
///
/// 用于素材未就绪时验证 UI 结构，不阻塞开发。
class LayerPlaceholder extends StatelessWidget {
  final LayerRole role;

  const LayerPlaceholder({required this.role, super.key});

  @override
  Widget build(BuildContext context) {
    const colors = {
      LayerRole.skyline: Color(0xFF8FA9C4),
      LayerRole.midground: Color(0xFF7EA87F),
      LayerRole.subject: Color(0xFFD9BE6C),
      LayerRole.foreground: Color(0xFF4F6440),
    };

    return Container(
      color: colors[role],
      alignment: Alignment.center,
      child: Text(
        role.label,
        style: const TextStyle(color: Colors.white24, fontSize: 12),
      ),
    );
  }
}