// 哐当哐当 · 天气系统
//
// ⚠️ 渲染能力已实测通过（见 原型/fx_probe.dart，iOS 模拟器编译验证）
//   · ColorFiltered + srcATop → 单图层独立调暗
//   · CustomPaint → 独立雨滴层
//   · Container alpha 叠加 → 黑场
//
// ⚠️ **最容易做错的一点：雨滴必须独立于风景层**
//
//   若把雨滴混进 C/D 图层，雨滴会跟着风景横向滚动——
//   看起来像雨滴"贴在墙上"而不是打在玻璃上，整个雨感就废了。
//   故雨滴层是**独立 CustomPaint**，有自己的时间基准，不受 offset 影响。

import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'journey_event.dart';

/// 天气渲染层
///
/// 所有透明度值都乘以 [opacity]，便于按路段渐进过渡——
/// 天气必须是**连续量**，不能用布尔开关切换。
class WeatherOverlay extends StatelessWidget {
  final WeatherKind kind;
  final double opacity;

  /// 车厢晃动基准时间（由外部驱动，通常是引擎 elapsed）
  final double shakeSeed;

  /// 是否绘制雨滴（省电模式下关闭）
  final bool rainEnabled;

  const WeatherOverlay({
    required this.kind,
    this.opacity = 1.0,
    this.shakeSeed = 0,
    this.rainEnabled = true,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    if (kind == WeatherKind.clear || opacity <= 0.001) {
      return const SizedBox.shrink();
    }
    final a = opacity.clamp(0.0, 1.0);

    return IgnorePointer(
      child: Stack(
        fit: StackFit.expand,
        children: [
          // 阴天：降饱和 + 压暗
          ColorFiltered(
            colorFilter: ColorFilter.mode(
              const Color(0xFF5A6470).withValues(alpha: 0.26 * a),
              BlendMode.srcATop,
            ),
            // 底层铺满，保证 filter 有作用对象
            child: const ColoredBox(color: Colors.transparent),
          ),

          // 雨天：玻璃水珠（独立层，不随风景滚动）
          if (kind == WeatherKind.rain && rainEnabled)
            CustomPaint(
              painter: _GlassRainPainter(
                seed: shakeSeed,
                intensity: a,
              ),
              size: Size.infinite,
            ),
        ],
      ),
    );
  }
}

/// 玻璃水珠绘制
///
/// ⚠️ 三条实现要点（都是实测踩过的坑）：
///
/// 1. **独立时间基准**：不读引擎 offset，只读 [seed]。
///    若跟随风景 offset，水珠会横向滚动，看起来像贴在墙上。
///
/// 2. **静止为主 + 缓慢下滑**：真实车窗上的水珠主要是不动，
///    偶尔顺着玻璃下滑一道水痕。全部横向飞溅是错的。
///
/// 3. **数量随强度**：小雨稀疏、大雨密集，且大水珠少、小水珠多。
class _GlassRainPainter extends CustomPainter {
  final double seed;
  final double intensity;

  _GlassRainPainter({required this.seed, required this.intensity});

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty || intensity <= 0.001) return;

    // 伪随机但可复现：同一 seed 下分布一致
    final rnd = math.Random(seed.round() * 7919 + 13);

    // 水珠数量随强度增加，平方关系让小雨更稀疏
    final count = (18 + 60 * intensity * intensity).round();
    final paint = Paint()..style = PaintingStyle.fill;

    for (var i = 0; i < count; i++) {
      final x = rnd.nextDouble() * size.width;
      final y = rnd.nextDouble() * size.height;

      // 半径分布：小水珠居多（幂律）
      final r = 0.9 + 4.2 * math.pow(rnd.nextDouble(), 2.4).toDouble();

      // 强度影响不透明度
      final alpha = (0.10 + 0.26 * rnd.nextDouble()) * intensity;

      // 水珠本体（略偏冷，模拟玻璃折射）
      paint.color = Color.fromRGBO(
        210, 224, 236,
        alpha.clamp(0.0, 1.0),
      );
      canvas.drawCircle(Offset(x, y), r, paint);

      // 高光：偏移一小段距离，模拟光源在左上
      paint.color = Colors.white.withValues(
        alpha: (alpha * 0.55).clamp(0.0, 1.0),
      );
      canvas.drawCircle(
        Offset(x - r * 0.32, y - r * 0.32),
        r * 0.32,
        paint,
      );

      // 少量水珠带下滑水痕（概率随强度提升）
      if (rnd.nextDouble() < 0.12 * intensity) {
        final traceLen = r * (3 + rnd.nextDouble() * 7);
        paint.color = Color.fromRGBO(
          198, 214, 228,
          (alpha * 0.5).clamp(0.0, 1.0),
        );
        paint.style = PaintingStyle.stroke;
        paint.strokeWidth = r * 0.55;
        canvas.drawLine(
          Offset(x, y),
          Offset(x, y + traceLen),
          paint,
        );
        paint.style = PaintingStyle.fill;
      }
    }
  }

  @override
  bool shouldRepaint(_GlassRainPainter old) =>
      old.seed != seed || old.intensity != intensity;
}

/// 过渡雾幕类型（G11）
enum FogVeilKind {
  /// 雨雾：冷灰雾幕 + 玻璃雨滴
  rainFog,

  /// 云幕：高明度冷灰柔和渐变（非纯白，避免像闪光）
  mistVeil,
}

/// 段落过渡雾幕（雨雾 / 云幕）
///
/// ⚠️ 峰值遮挡效果：
///  · 雨雾最高 0.9，叠独立雨滴层；省电模式关闭雨滴时改用 0.95 实色冷灰雾幕
///  · 云幕最高 0.92，中心略亮、边缘略暗的冷灰径向渐变
class FogVeilOverlay extends StatelessWidget {
  final FogVeilKind kind;

  /// 当前不透明度（0~1，已含峰值折减）
  final double opacity;

  /// 是否绘制雨滴（省电模式关闭）
  final bool rainEnabled;

  /// 雨滴时间基准（独立于风景滚动）
  final double shakeSeed;

  const FogVeilOverlay({
    required this.kind,
    required this.opacity,
    this.rainEnabled = true,
    this.shakeSeed = 0,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    if (opacity <= 0.001) return const SizedBox.shrink();
    final a = opacity.clamp(0.0, 1.0);

    // 省电模式：雨滴关闭时雨雾改为实色冷灰雾幕，仍保证遮挡换景
    if (kind == FogVeilKind.rainFog && !rainEnabled) {
      return IgnorePointer(
        child: ColoredBox(
          color: const Color(0xFFA9B6C1).withValues(alpha: a),
        ),
      );
    }

    final isRain = kind == FogVeilKind.rainFog;
    final colors = isRain
        ? const [
            Color(0xFFD6DEE4),
            Color(0xFFB8C4CE),
            Color(0xFF94A6B5),
          ]
        : const [
            Color(0xFFEEF3F6),
            Color(0xFFDCE4EA),
            Color(0xFFC7D2DA),
          ];

    return IgnorePointer(
      child: Stack(
        fit: StackFit.expand,
        children: [
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: RadialGradient(
                center: Alignment.center,
                radius: 1.15,
                colors: [for (final c in colors) c.withValues(alpha: a)],
                stops: const [0.0, 0.55, 1.0],
              ),
            ),
          ),
          if (isRain)
            CustomPaint(
              painter: _GlassRainPainter(seed: shakeSeed, intensity: a),
              size: Size.infinite,
            ),
        ],
      ),
    );
  }
}

/// 隧道黑场
///
/// ⚠️ 关键：**只改明暗，不碰任何图层滚动**。
///    隧道期间四层继续滚动，否则用户会以为 App 卡死。
class TunnelOverlay extends StatelessWidget {
  final double darkness;

  /// 是否为完全不透明遮挡（G10 隧道过渡换景时使用，避免峰值处露出旧画面残影）
  final bool opaque;

  const TunnelOverlay({
    required this.darkness,
    this.opaque = false,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    if (darkness <= 0.001) return const SizedBox.shrink();
    final d = darkness.clamp(0.0, 1.0);
    final blackAlpha = (d * (opaque ? 1.0 : 0.97)).clamp(0.0, 1.0);

    return IgnorePointer(
      child: Stack(
        fit: StackFit.expand,
        children: [
          // 主黑场
          ColoredBox(
            color: Colors.black.withValues(alpha: blackAlpha),
          ),
          // 隧道口边缘的微光——纯黑会显得像"屏幕关了"
          // 用径向渐变模拟隧道壁灯在玻璃上的反射
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: RadialGradient(
                radius: 1.25,
                colors: [
                  Colors.white.withValues(alpha: 0.030 * d),
                  Colors.transparent,
                ],
                stops: const [0.0, 0.75],
              ),
            ),
          ),
        ],
      ),
    );
  }
}