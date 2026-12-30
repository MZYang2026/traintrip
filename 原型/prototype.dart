// RailView 原型 v0.2 — Flutter 版
// 目的：在投入素材生产前，验证 4 层视差是否成立
// 关键设计：单 Ticker 驱动全部图层，避免层间相位漂移
//
// 运行：把本文件放入 lib/prototype/main.dart 后 flutter run

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

/// 循环周期 T = 图带长度 / 速度。图带越长，循环越不易被察觉重复。
///
/// 为何远景（A）要用更长图带而非更低速度？
///   远景本应"几乎不动"（雪山位移极小），但图带过短会导致循环周期过短——
///   42秒就重复一次，长时间观看会察觉。若单纯压低速度，远景又会显得死板。
///   加长图带可在保持"几乎不动"观感的同时把循环拉到 2 分钟以上。
///
/// 代价：素材宽度需按倍数提升（2.5× 屏宽 ≈ 975px @390pt）。
const double kLoopMultiplier = 2.5;

// ============ 数据模型 ============

class LayerSpec {
  final String name;
  final double parallax;
  final double baseSpeed; // 像素/秒
  final Color color;

  /// 解码缩放比（与视差系数成反比：近景低清即可，远景需高清）
  final double decodeScale;

  /// 垂直起伏振幅
  final double amplitude;

  /// 占屏幕高度比例（地平线位置）
  final double heightRatio;

  const LayerSpec({
    required this.name,
    required this.parallax,
    required this.baseSpeed,
    required this.color,
    required this.decodeScale,
    required this.amplitude,
    required this.heightRatio,
  });
}

// ============ 核心引擎 ============

/// 单 Ticker 驱动全部图层。
///
/// 为何不每层各开一个 AnimationController？
///   4 个独立 Ticker 会产生同步开销，且各自动画起始时刻不同会导致
///   层间相位漂移——远处山和近处树的运动对不上，视觉上极假。
///   共用单一时钟基准可彻底避免该问题。
class JourneyEngine extends ChangeNotifier {
  late final Ticker _ticker;
  final ValueNotifier<double> _progress;

  Duration _elapsed = Duration.zero;
  Duration _lastTick = Duration.zero;

  double globalSpeed = 1.0;
  bool isPaused = false;

  JourneyEngine({required TickerProvider vsync})
      : _progress = ValueNotifier<double>(0) {
    _ticker = vsync.createTicker(_onTick);
    _ticker.start();
  }

  double get elapsedSeconds => _elapsed.inMicroseconds / 1e6;

  ValueNotifier<double> get progress => _progress;

  void _onTick(Duration now) {
    if (isPaused) {
      _lastTick = now;
      return;
    }
    final dt = now - _lastTick;
    _lastTick = now;
    _elapsed += dt;
    // 通知各图层重绘
    _progress.value = elapsedSeconds;
  }

  /// 某图层当前应处的水平偏移（像素）
  double offsetFor(LayerSpec layer, double viewportWidth) {
    final distance = elapsedSeconds * layer.baseSpeed * globalSpeed;
    final loopWidth = viewportWidth * kLoopMultiplier;
    return distance % loopWidth;
  }

  /// 近景健康度：1秒掠过多少屏宽。> 2.0 会产生跳切感
  double nearLayerScreenPerSecond(LayerSpec layer, double viewportWidth) {
    return (layer.baseSpeed * globalSpeed) / viewportWidth;
  }

  void togglePause() {
    isPaused = !isPaused;
    notifyListeners();
  }

  /// 仅供单元测试手动推进时钟。
  /// 生产代码不应调用——真实时间由 Ticker 驱动。
  @visibleForTesting
  void tickForTest(Duration delta) {
    _lastTick += delta;
    _onTick(_lastTick);
  }

  void adjustSpeed(double delta) {
    globalSpeed = math.max(0.5, math.min(3.0, globalSpeed + delta));
    notifyListeners();
  }

  @override
  void dispose() {
    _ticker.dispose();
    _progress.dispose();
    super.dispose();
  }
}

// ============ 图层视图 ============

class ParallaxLayerView extends StatelessWidget {
  final LayerSpec layer;
  final JourneyEngine engine;
  final double viewportWidth;
  final double viewportHeight;
  final int layerIndex;

  const ParallaxLayerView({
    super.key,
    required this.layer,
    required this.engine,
    required this.viewportWidth,
    required this.viewportHeight,
    required this.layerIndex,
  });

  @override
  Widget build(BuildContext context) {
    final loopWidth = viewportWidth * kLoopMultiplier;

    return ValueListenableBuilder<double>(
      valueListenable: engine.progress,
      builder: (context, progress, _) {
        final offset = engine.offsetFor(layer, viewportWidth);

        // 垂直起伏：各层有独立相位，避免同步摆动
        final phase =
            (engine.elapsedSeconds / 8 + layerIndex * 0.15) % 1.0;
        final vertical =
            math.sin(phase * math.pi * 2) * layer.amplitude;

        return Transform.translate(
          offset: Offset(-offset, vertical * 0.3),
          child: _LayerStrip(
            layer: layer,
            width: loopWidth,
            height: viewportHeight,
          ),
        );
      },
    );
  }
}

/// 单层的横向连续图带。
///
/// 当前用纯色+ 路径模拟画面以专注验证运动学。
/// 接入真实素材时，把_PlaceholderStrip 替换为 Image.asset 横向 Row：
/// ```dart
/// Row(children: List.generate(files.length, (i) => Image.asset(
///   files[i],
///   cacheWidth: (viewportWidth * layer.decodeScale).round(),
///   fit: BoxFit.cover,
///   width: viewportWidth,
///   height: viewportHeight,
///   alignment: Alignment.topLeft,
/// )))
/// ```
class _LayerStrip extends StatelessWidget {
  final LayerSpec layer;
  final double width;
  final double height;

  const _LayerStrip({
    required this.layer,
    required this.width,
    required this.height,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: width,
      height: height,
      child: CustomPaint(painter: _PlaceholderPainter(layer: layer)),
    );
  }
}

class _PlaceholderPainter extends CustomPainter {
  final LayerSpec layer;

  const _PlaceholderPainter({required this.layer});

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;

    // 天空/地面基色渐变
    final paint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [layer.color.withValues(alpha: 0.75), layer.color],
      ).createShader(rect);
    canvas.drawRect(rect, paint);

    // 模拟地平线与地形起伏
    final y = size.height * layer.heightRatio;
    final linePaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.25)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;

    final path = Path()..moveTo(0, y);
    path.quadraticBezierTo(size.width / 2, y - 40, size.width, y);
    canvas.drawPath(path, linePaint);
  }

  @override
  bool shouldRepaint(covariant _PlaceholderPainter oldDelegate) =>
      oldDelegate.layer != layer;
}

// ============ 播放器界面 ============

class PrototypePlayer extends StatefulWidget {
  const PrototypePlayer({super.key});

  @override
  State<PrototypePlayer> createState() => _PrototypePlayerState();
}

class _PrototypePlayerState extends State<PrototypePlayer>
    with SingleTickerProviderStateMixin {
  late final JourneyEngine _engine;
  bool _showDebug = true;

  /// 四层结构。parallax 与 baseSpeed 共同决定运动表现：
  /// baseSpeed 是绝对像素速度，parallax 用于文档与清单配置。
  static const _layers = [
    LayerSpec(
      name: 'A 天际线',
      parallax: 0.04,
      baseSpeed: 8,
      color: Color(0xFFD1DEEF),
      decodeScale: 1.0,
      amplitude: 3,
      heightRatio: 0.32,
    ),
    LayerSpec(
      name: 'B 中景',
      parallax: 0.22,
      baseSpeed: 66,
      color: Color(0xFF9EC7AD),
      decodeScale: 0.75,
      amplitude: 8,
      heightRatio: 0.50,
    ),
    LayerSpec(
      name: 'C 主体',
      parallax: 0.80,
      baseSpeed: 220,
      color: Color(0xFFE0C26B),
      decodeScale: 0.75,
      amplitude: 14,
      heightRatio: 0.68,
    ),
    LayerSpec(
      name: 'D 近景',
      parallax: 2.40,
      baseSpeed: 660,
      color: Color(0xFF5C734D),
      decodeScale: 0.35,
      amplitude: 22,
      heightRatio: 0.86,
    ),
  ];

  @override
  void initState() {
    super.initState();
    _engine = JourneyEngine(vsync: this);
  }

  @override
  void dispose() {
    _engine.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    // 无障碍：尊重系统的减少动态效果设置
    final reduceMotion = media.disableAnimations;

    return Scaffold(
      backgroundColor: Colors.black,
      body: LayoutBuilder(
        builder: (context, constraints) {
          final vw = constraints.maxWidth;
          final vh = constraints.maxHeight;

          return Stack(
            fit: StackFit.expand,
            children: [
              // 四层视差，自远及近
              for (var i = 0; i < _layers.length; i++)
                if (!reduceMotion || i != 3) // 减少动态时关闭近景层
                  ParallaxLayerView(
                    layer: _layers[i],
                    engine: _engine,
                    viewportWidth: vw,
                    viewportHeight: vh,
                    layerIndex: i,
                  ),

              // 顶部路段标签
              Positioned(
                top: media.padding.top + 16,
                left: 0,
                right: 0,
                child: Center(
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.28),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: const Text(
                      '成都平原',
                      style: TextStyle(
                        color: Colors.white70,
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ),
              ),

              if (_showDebug)
                _DebugPanel(
                  engine: _engine,
                  layers: _layers,
                  viewportWidth: vw,
                ),

              _Controls(engine: _engine, showDebug: _showDebug),
            ],
          );
        },
      ),
    );
  }
}

// ============ 调试面板 ============

class _DebugPanel extends StatelessWidget {
  final JourneyEngine engine;
  final List<LayerSpec> layers;
  final double viewportWidth;

  const _DebugPanel({
    required this.engine,
    required this.layers,
    required this.viewportWidth,
  });

  @override
  Widget build(BuildContext context) {
    return Positioned(
      left: 16,
      right: 16,
      bottom: 110,
      child: ValueListenableBuilder<double>(
        valueListenable: engine.progress,
        builder: (context, _, __) {
          final nearLayer = layers.last;
          final screensPerSec =
              engine.nearLayerScreenPerSecond(nearLayer, viewportWidth);
          final tooFast = screensPerSec > 2.0;

          return Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.65),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  '视差调试 · 每秒像素位移',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(height: 8),
                for (final layer in layers)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: _DebugRow(
                      layer: layer,
                      engine: engine,
                    ),
                  ),
                const SizedBox(height: 4),
                Row(
                  children: [
                    Icon(
                      tooFast ? Icons.warning_amber : Icons.check,
                      size: 14,
                      color: tooFast ? Colors.orange : Colors.green,
                    ),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Text(
                        tooFast
                            ? '近景 1 秒掠过 ${screensPerSec.toStringAsFixed(1)} 屏宽 — 有跳切感'
                            : '近景速度在合理区间',
                        style: TextStyle(
                          color: tooFast ? Colors.orange : Colors.green,
                          fontSize: 10,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _DebugRow extends StatelessWidget {
  final LayerSpec layer;
  final JourneyEngine engine;

  const _DebugRow({required this.layer, required this.engine});

  @override
  Widget build(BuildContext context) {
    final px = layer.baseSpeed * engine.globalSpeed;
    final barWidth = math.min(120.0, px / 6);

    return Row(
      children: [
        SizedBox(
          width: 68,
          child: Text(layer.name,
              style: const TextStyle(color: Colors.white70, fontSize: 11)),
        ),
        SizedBox(
          width: 62,
          child: Text('系数 ${layer.parallax.toStringAsFixed(2)}',
              style: const TextStyle(color: Colors.white54, fontSize: 10)),
        ),
        SizedBox(
          width: 64,
          child: Text('${px.round()} px/s',
              style: const TextStyle(color: Colors.white54, fontSize: 10)),
        ),
        Container(
          width: barWidth,
          height: 6,
          decoration: BoxDecoration(
            color: Colors.green.withValues(alpha: 0.5),
            borderRadius: BorderRadius.circular(3),
          ),
        ),
      ],
    );
  }
}

// ============ 控制栏 ============

class _Controls extends StatelessWidget {
  final JourneyEngine engine;
  final bool showDebug;

  const _Controls({required this.engine, required this.showDebug});

  @override
  Widget build(BuildContext context) {
    final reduceTransparency = MediaQuery.of(context).disableAnimations;

    return Positioned(
      left: 0,
      right: 0,
      bottom: 34,
      child: Center(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
          decoration: BoxDecoration(
            // 无障碍：减少透明时改用实色背景
            color: reduceTransparency
                ? Colors.grey[900]
                : Colors.white.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(999),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _RoundButton(
                icon: engine.isPaused ? Icons.play_arrow : Icons.pause,
                label: engine.isPaused ? '继续' : '暂停',
                onTap: engine.togglePause,
              ),
              _RoundButton(
                icon: Icons.remove,
                label: '减速',
                onTap: () => engine.adjustSpeed(-0.5),
              ),
              ValueListenableBuilder<double>(
                valueListenable: engine.progress,
                builder: (context, _, __) => SizedBox(
                  width: 44,
                  child: Text(
                    '${engine.globalSpeed.toStringAsFixed(1)}×',
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.white, fontSize: 14),
                  ),
                ),
              ),
              _RoundButton(
                icon: Icons.add,
                label: '加速',
                onTap: () => engine.adjustSpeed(0.5),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RoundButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  const _RoundButton({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: label,
      child: InkResponse(
        onTap: onTap,
        radius: 22,
        child: SizedBox(
          width: 44,
          height: 44,
          child: Icon(icon, color: Colors.white, size: 20),
        ),
      ),
    );
  }
}

// ============ 入口 ============

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const MaterialApp(
    debugShowCheckedModeBanner: false,
    home: PrototypePlayer(),
  ));
}