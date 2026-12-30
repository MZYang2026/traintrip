// 哐当哐当 · 核心引擎
//
// ⚠️ 关键设计：**单 Ticker 驱动全部 4 层**
//
// 为何不用每层各开一个 AnimationController：
//   4 个独立 Ticker 会产生同步开销，且各自动画起始时刻不同会导致
//   层间相位漂移——远处的山和近处的树运动对不上，视觉上极假。
//   共用单一时钟基准可彻底避免该问题。
//
// ⚠️ Dart 陷阱（原型阶段踩过，实现时勿改）：
//   1. Ticker 不能在初始化列表引用 this._onTick，须在构造函数体内创建
//   2. late final 字段声明必须在构造函数之前
//   3. Dart 不支持 +10 前缀运算符，写 adjustSpeed(10)

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';

import '../journey/layer_role.dart';
import '../journey/layer_spec.dart';
import '../journey/segment.dart';
import 'kinematics.dart';
import 'segment_loader.dart';

/// 渲染画质档位
///
/// 省电模式（低电量 / App 退到后台）自动降为 [reduced]，
/// 恢复正常后回到 [full]。
enum RenderQuality {
  /// 完整：4 层全部渲染，60fps
  full,

  /// 降级：关闭 D 层近景，30fps。省电模式与减弱动态效果共用。
  reduced,
}

class JourneyEngine extends ChangeNotifier {
  // ⚠️ 必须 late final（见文件头注释）
  late final Ticker _ticker;

  /// 时间基准通知。各图层监听它重绘。
  final ValueNotifier<double> elapsed = ValueNotifier<double>(0);

  Duration _tick = Duration.zero;
  Duration _last = Duration.zero;

  bool _paused = false;
  double _globalSpeed = 1.0;

  // ───── 线路状态 ─────

  List<Segment> _segments = const [];
  int _segmentIndex = 0;

  /// 路段级速度倍率（进站减速用）
  double _segmentSpeedScale = 1.0;

  final SegmentLoader _loader = SegmentLoader();

  // ───── 特效状态 ─────

  /// 全局变暗程度 0~1（隧道/黄昏）
  double _darkness = 0.0;

  /// 天气湿度 0~1（连续量，禁止布尔切换）
  double _wetness = 0.0;

  /// 天色 0~1（0 黎明 / 0.5 白昼 / 1 夜）
  double _timeOfDay = 0.5;

  // ───── 无障碍与画质降级 ─────

  /// 是否允许垂直起伏（无障碍：减弱动态效果时关闭）
  ///
  /// 起伏是**前庭不适的主要诱因**——持续的画面上下移动会让
  /// 前庭功能障碍用户眩晕，即使幅度很小。故系统开启「减弱动态效果」
  /// 时必须完全关闭，而非仅降低幅度。
  bool _verticalMotionEnabled = true;

  /// 渲染画质档位
  ///
  /// 省电模式下由 [qualityLevel] 降为 [RenderQuality.reduced]：
  /// 关闭近景层并把刷新率降到 30fps。开发文档列为 P0，
  /// 但此前代码中无任何实现。
  RenderQuality _qualityLevel = RenderQuality.full;

  /// 近景层（D）是否应被渲染
  ///
  /// 减弱动态效果或省电模式时关闭——D 层速度最快，
  /// 是 GPU 与功耗的主要来源，也是最易引发不适的层。
  bool get shouldRenderForeground => _verticalMotionEnabled &&
      _qualityLevel == RenderQuality.full;

  RenderQuality get qualityLevel => _qualityLevel;

  /// 允许/禁止垂直起伏（无障碍接线）
  void setVerticalMotionEnabled(bool v) {
    if (v == _verticalMotionEnabled) return;
    _verticalMotionEnabled = v;
    notifyListeners();
  }

  /// 切换画质档位（省电模式接线）
  void setQualityLevel(RenderQuality q) {
    if (q == _qualityLevel) return;
    _qualityLevel = q;
    notifyListeners();
  }

  // ───── 构造 ─────

  JourneyEngine({
    required TickerProvider vsync,
    double startTime = 0.0,
  }) {
    // ⚠️ 快进只初始化 [_tick]（已累计时长），**绝不能**动 [_last]。
    //
    // [_last] 是 Ticker 的**绝对时刻基准**（与 Ticker 回调的 `now` 同源）。
    // 若把 startTime 填进去，首次 tick 会算出
    //   dt = now(≈0) - _last(124s) = -124s
    // 从而把 [_tick] 从 124s 拉回 ≈0s——快进被完全抵消。
    //
    // 正确做法：_last 保持 Duration.zero（Ticker 起点），
    // 只让 _tick 从 startTime 起步。
    _tick = Duration(microseconds: (startTime * 1e6).round());
    _ticker = vsync.createTicker(_onTick);
    _ticker.start();
  }

  /// 单测用：手动推进时钟。生产代码不应调用。
  ///
  /// ⚠️ Dart 时序陷阱（2026-10-16 实测发现，此前长期静默失效）：
  ///   错误写法是 `_last += delta; _onTick(_last);`
  ///   因为 [_onTick] 内部计算 `dt = now - _last`，
  ///   传入的 `now` 恰好等于 `_last`，**delta 被完全抵消**，
  ///   时钟永远停在 0——所有依赖 `tickForTest` 的单测其实从未真正推进时间。
  ///
  /// 正确做法：让 `_onTick` 自己维护 `_last`，这里只负责"把时钟往前拨"。
  @visibleForTesting
  void tickForTest(Duration delta) {
    _onTick(_last + delta);
  }

  // ───── 状态查询 ─────

  double get elapsedSeconds => _tick.inMicroseconds / 1e6;
  bool get isPaused => _paused;
  double get globalSpeed => _globalSpeed;
  double get darkness => _darkness;
  double get wetness => _wetness;
  double get timeOfDay => _timeOfDay;

  List<Segment> get segments => _segments;
  int get segmentIndex => _segmentIndex;
  Segment? get currentSegment =>
      _segmentIndex >= 0 && _segmentIndex < _segments.length
          ? _segments[_segmentIndex]
          : null;

  /// 本段是否四层齐全（不齐全时应降级显示，避免穿帮）
  bool get currentSegmentComplete => currentSegment?.isComplete ?? false;

  SegmentLoader get loader => _loader;

  /// 有效速度倍率（全局 × 路段）
  double get effectiveSpeed => _globalSpeed * _segmentSpeedScale;

  // ───── 控制 ─────

  void togglePause() {
    _paused = !_paused;
    notifyListeners();
  }

  void setPaused(bool v) {
    if (_paused == v) return;
    _paused = v;
    notifyListeners();
  }

  /// 设置全局速度倍率，限制在 0.5×~3.0×
  void setSpeed(double v) {
    final clamped = v.clamp(
      KinematicsAssert.minSpeedMultiplier,
      KinematicsAssert.maxSpeedMultiplier,
    );
    if (clamped == _globalSpeed) return;
    _globalSpeed = clamped;
    notifyListeners();
  }

  /// 路段级速度倍率（进站减速用，不受全局上限约束）
  void setSegmentSpeedScale(double v) {
    final clamped = v.clamp(0.0, 1.0);
    if (clamped == _segmentSpeedScale) return;
    _segmentSpeedScale = clamped;
    notifyListeners();
  }

  void setDarkness(double v) {
    final c = v.clamp(0.0, 1.0);
    if (c == _darkness) return;
    _darkness = c;
    notifyListeners();
  }

  void setWetness(double v) {
    final c = v.clamp(0.0, 1.0);
    if (c == _wetness) return;
    _wetness = c;
    notifyListeners();
  }

  void setTimeOfDay(double v) {
    final c = v.clamp(0.0, 1.0);
    if (c == _timeOfDay) return;
    _timeOfDay = c;
    notifyListeners();
  }

  /// 装载线路
  void loadJourney(List<Segment> segments) {
    _segments = segments;
    _segmentIndex = 0;
    _segmentSpeedScale = 1.0;
    _loader.reset();
    _loader.update(0, _segments);
    notifyListeners();
  }

  /// 跳转到指定路段
  void jumpToSegment(int index) {
    if (index < 0 || index >= _segments.length) return;
    if (index == _segmentIndex) return;
    _segmentIndex = index;
    _loader.update(index, _segments);
    notifyListeners();
  }

  /// 推进到下一段（过渡动画结束时调用）
  void advanceSegment() {
    if (_segmentIndex + 1 >= _segments.length) return;
    jumpToSegment(_segmentIndex + 1);
  }

  // ───── 核心计算 ─────

  void _onTick(Duration now) {
    if (_paused) {
      _last = now;
      return;
    }
    final dt = now - _last;
    _last = now;
    _tick += dt;
    elapsed.value = elapsedSeconds;
  }

  /// 某图层当前水平偏移（像素）。
  ///
  /// 保证 0 ≤ offset < loopWidth，图带回绕发生在屏外。
  double offsetFor(LayerSpec layer, double viewportWidth) =>
      offsetForAt(layer, viewportWidth, elapsedSeconds);

  /// 按**指定时间**计算水平偏移。
  ///
  /// ⚠️ 段落过渡的关键：过渡期间新旧两段各自用自己的局部时间，
  /// 若都走 [offsetFor]（内部用全局 elapsed），
  /// 两段会共用同一时间基准 → 偏移量打架，画面出现不自然的同步。
  double offsetForAt(
    LayerSpec layer,
    double viewportWidth,
    double time, {
    double baseSpeedMultiplier = 1.0,
  }) {
    final loop = viewportWidth * kLoopMultiplier;
    final distance =
        time * layer.baseSpeed * effectiveSpeed * baseSpeedMultiplier;
    return distance % loop;
  }

  /// 某图层当前垂直起伏偏移（像素）。
  ///
  /// 各层独立相位，避免同步摆动。
  ///
  /// ⚠️ 无障碍：当 [verticalMotionEnabled] 为 false（系统开启
  /// 「减弱动态效果」）时**恒返回 0**。起伏幅度虽小（≤3% 屏高），
  /// 但持续画面上下移动是前庭不适的主要诱因，须完全关闭而非降低幅度。
  double verticalOffsetFor(LayerSpec layer, double viewportWidth) =>
      verticalOffsetForAt(layer, viewportWidth, elapsedSeconds);

  /// 按**指定时间**计算垂直起伏偏移。
  ///
  /// 与 [offsetForAt] 同理——段落过渡时新旧两段各自独立起伏。
  double verticalOffsetForAt(
      LayerSpec layer, double viewportWidth, double time) {
    if (!_verticalMotionEnabled) return 0;

    final period = 8.0; // 起伏周期（秒）
    final phaseOffset = layer.role.index * 0.15;
    final phase = ((time / period) + phaseOffset) % 1.0;
    // 用三角波而非正弦，产生更"机械"的匀速感（真实车窗上下轻微起伏）
    final triangle = phase < 0.5
        ? (phase * 2)
        : (2 - phase * 2);
    return (triangle - 0.5) * 2 * layer.amplitude * 0.3;
  }

  /// 近景健康度（调试面板用）。> 2.0 会有跳切感。
  double nearLayerScreenPerSecond(double viewportWidth) =>
      kBaseSpeeds[LayerRole.foreground]! * effectiveSpeed / viewportWidth;

  /// 运动学自检。debug 模式可调用以确认参数未被误改。
  List<String> validateKinematics() => validateKinematicsParams(viewportWidth: 390.0);

  @override
  void dispose() {
    _ticker.dispose();
    elapsed.dispose();
    super.dispose();
  }
}

/// 避免与顶层函数同名导致的歧义
List<String> validateKinematicsParams({double viewportWidth = 390.0}) =>
    validateKinematics(viewportWidth: viewportWidth);
