// RailView 趣味机制渲染能力验证
// 目的：验证「图层整体调暗」「雨滴独立于风景层」「隧道黑场」三项能力是否成立
// 这是天气系统、动物剪影、彩蛋发现三个机制的技术前提

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

void main() => runApp(const MaterialApp(home: ProbeApp()));

/// 探针 1：图层整体调暗（隧道/黄昏/夜间的基础）
///
/// 验证方式：给单个图层套 ColorFiltered，检查是否只影响该图层而不影响其他层。
class TintLayer extends StatelessWidget {
  final Widget child;
  final Color tint;
  final double strength;

  const TintLayer({
    super.key,
    required this.child,
    required this.tint,
    this.strength = 1.0,
  });

  @override
  Widget build(BuildContext context) {
    return ColorFiltered(
      colorFilter: ColorFilter.mode(
        tint.withValues(alpha: strength),
        BlendMode.srcATop,
      ),
      child: child,
    );
  }
}

/// 探针 2：雨滴层独立于风景
///
/// 关键：雨滴必须绘制在风景之上、且随"镜头"轻微抖动（模拟车厢震动），
/// 而不能混入 C/D 图层——否则雨滴会跟着风景横向滚动，看起来像贴在墙上。
class RainDropPainter extends CustomPainter {
  final int dropCount;
  final double time;
  final int seed;

  const RainDropPainter({
    required this.dropCount,
    required this.time,
    required this.seed,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final rnd = math.Random(seed);
    final paint = Paint()..color = Colors.white.withValues(alpha: 0.28);

    for (var i = 0; i < dropCount; i++) {
      final x = rnd.nextDouble() * size.width;
      final baseY = rnd.nextDouble() * size.height;
      final speed = 90.0 + rnd.nextDouble() * 160.0;
      final y = (baseY + time * speed) % (size.height + 40) - 20;
      final len = 6 + rnd.nextDouble() * 14;
      canvas.drawLine(
        Offset(x, y),
        Offset(x - 3, y + len),
        paint..strokeWidth = 0.8 + rnd.nextDouble() * 0.8,
      );
    }
  }

  @override
  bool shouldRepaint(covariant RainDropPainter old) =>
      old.time != time;
}

/// 探针 3：隧道黑场（带边缘光晕）
class TunnelOverlay extends StatelessWidget {
  final double progress; // 0=完全通过  1=完全在隧道内

  const TunnelOverlay({super.key, required this.progress});

  @override
  Widget build(BuildContext context) {
    if (progress <= 0.01) return const SizedBox.shrink();
    return IgnorePointer(
      child: Container(
        color: Colors.black.withValues(alpha: progress),
        foregroundDecoration: BoxDecoration(
          gradient: RadialGradient(
            radius: 0.9,
            colors: [
              Colors.transparent,
              Colors.black.withValues(alpha: progress * 0.6),
            ],
            stops: const [0.75, 1.0],
          ),
        ),
      ),
    );
  }
}

class ProbeApp extends StatefulWidget {
  const ProbeApp({super.key});

  @override
  State<ProbeApp> createState() => _ProbeAppState();
}

class _ProbeAppState extends State<ProbeApp>
    with SingleTickerProviderStateMixin {
  late final Ticker _ticker;
  Duration _elapsed = Duration.zero;

  // 三个开关，便于逐一验证
  bool showTint = false;
  bool showRain = false;
  bool showTunnel = false;

  @override
  void initState() {
    super.initState();
    _ticker = this.createTicker(_onTick);
    _ticker.start();
  }

  void _onTick(Duration now) {
    _elapsed = now;
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  /// 隧道周期：每 12 秒进一次隧道，在内约 2.5 秒
  double get tunnelProgress {
    const period = 12.0;
    const inTunnel = 2.5;
    final t = (_elapsed.inMilliseconds / 1000) % period;
    if (t > inTunnel) return 0;
    if (t < 0.8) return Curves.easeIn.transform(t / 0.8);
    if (t < 1.8) return 1.0;
    return 1 - Curves.easeOut.transform((t - 1.8) / 0.7);
  }

  @override
  Widget build(BuildContext context) {
    final t = _elapsed.inMilliseconds / 1000.0;
    final tp = tunnelProgress;

    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: [
          for (final s in _scenes)
            _ScrollingBand(
              speed: s.speed,
              color: s.color,
              offsetBase: t * s.speed,
              tint: showTint
                  ? (tp > 0.5
                      ? const Color(0xFF1A2436)
                      : const Color(0xFFB8860B).withValues(alpha: 0.10))
                  : null,
            ),

          if (showRain)
            Positioned.fill(
              // 车厢轻微震动，让雨滴"贴"在玻璃上
              child: Transform.translate(
                offset: Offset(
                  math.sin(t * 7.3) * 1.6,
                  math.cos(t * 5.1) * 1.1,
                ),
                child: CustomPaint(
                  painter: RainDropPainter(
                    dropCount: 90,
                    time: t,
                    seed: 42,
                  ),
                ),
              ),
            ),

          TunnelOverlay(progress: tp),

          Positioned(
            left: 16,
            right: 16,
            bottom: 40,
            child: Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.7),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '渲染能力验证 · ${(_elapsed.inMilliseconds / 1000) % 30 ~/ 1}s',
                    style: const TextStyle(color: Colors.white, fontSize: 12),
                  ),
                  const SizedBox(height: 8),
                  _Switch(
                    label: '探针1  图层调暗（黄昏/隧道）',
                    value: showTint,
                    onChanged: (v) => setState(() => showTint = v),
                  ),
                  _Switch(
                    label: '探针2  雨滴层（独立不随景滚动）',
                    value: showRain,
                    onChanged: (v) => setState(() => showRain = v),
                  ),
                  _Switch(
                    label: '探针3  隧道周期（12s 进一次）',
                    value: showTunnel,
                    onChanged: (v) => setState(() => showTunnel = v),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '隧道进度 ${(tp * 100).round()}%',
                    style: const TextStyle(color: Colors.white54, fontSize: 11),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Switch extends StatelessWidget {
  final String label;
  final bool value;
  final ValueChanged<bool> onChanged;

  const _Switch({
    required this.label,
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Text(label,
              style: const TextStyle(color: Colors.white70, fontSize: 11)),
        ),
        Switch(
          value: value,
          onChanged: onChanged,
          activeThumbColor: Colors.green,
        ),
      ],
    );
  }
}

class _Scene {
  final double speed;
  final Color color;
  const _Scene(this.speed, this.color);
}

const _scenes = [
  _Scene(8, Color(0xFF8FA9C4)),
  _Scene(66, Color(0xFF7EA87F)),
  _Scene(220, Color(0xFFD9BE6C)),
  _Scene(660, Color(0xFF4F6440)),
];

class _ScrollingBand extends StatelessWidget {
  final double speed;
  final Color color;
  final double offsetBase;
  final Color? tint;

  const _ScrollingBand({
    required this.speed,
    required this.color,
    required this.offsetBase,
    this.tint,
  });

  @override
  Widget build(BuildContext context) {
    final band = Container(
      height: 70,
      color: color,
      child: Row(
        children: List.generate(
          12,
          (_) => Expanded(
            child: Container(
              margin: const EdgeInsets.symmetric(horizontal: 1),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.06),
              ),
            ),
          ),
        ),
      ),
    );

    final content = Transform.translate(
      offset: Offset(-(offsetBase % 40), 0),
      child: Row(
        children: List.generate(24, (_) => SizedBox(width: 40, child: band)),
      ),
    );

    if (tint != null) {
      return TintLayer(tint: tint!, strength: 1.0, child: content);
    }
    return content;
  }
}