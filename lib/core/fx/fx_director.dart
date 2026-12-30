// 哐当哐当 · 旅途事件调度器
//
// 把 [JourneyEventDirector] 的时间轴结果写进引擎。
//
// ⚠️ 本类**不含任何渲染逻辑**，只负责：
//   1. 监听引擎时间推进
//   2. 求出当前时刻的 [JourneyFxState]
//   3. 把 darkness / speedScale 写回引擎
//
// 渲染由 features/player/ 下的 Overlay 负责。
//
// ⚠️ 隧道期间**绝不调用 setPaused(true) 也不动速度倍率**——
//    四层必须继续滚动，否则用户以为 App 卡死。

import 'package:flutter/foundation.dart';

import '../engine/journey_engine.dart';
import 'journey_event.dart';

class FxDirector extends ChangeNotifier {
  final JourneyEngine engine;

  /// 当前路段的事件编排器
  JourneyEventDirector? _director;

  /// 当前路段的起始时刻（引擎 elapsed）
  double _segmentStartTime = 0;

  /// 当前路段内已过秒数
  double _segmentElapsed = 0;

  /// 上一帧的状态，用于只在变化时通知
  JourneyFxState _lastState = JourneyFxState.idle;

  /// 天气类型（当前由天气层单独管理，此处保留扩展位）
  WeatherSlot _weather = WeatherSlot.clear;

  /// 防重入标记
  ///
  /// [_onEngineTick] 内会调 `engine.setDarkness/setSegmentSpeedScale`，
  /// 它们会触发 `engine.notifyListeners()`。虽然引擎的 setter 有
  /// 「值相同则 return」保护、且 `elapsed` 与 `notifyListeners` 是两条
  /// 独立链路（不会自触发 [_onEngineTick]），但仍加显式标记，
  /// 防止将来引擎实现变化时产生递归。
  bool _updating = false;

  FxDirector(this.engine) {
    // ⚠️ 必须监听 [JourneyEngine.elapsed]（ValueNotifier），**不能**监听
    //    engine 本身（ChangeNotifier）。
    //
    // 原因：引擎的 `_onTick` 每帧只更新 `elapsed.value`，
    // **不调用** `notifyListeners()`——后者仅在 setSpeed/setDarkness 等
    // 状态变更时才触发。若监听 engine，事件时间轴将完全不被驱动。
    engine.elapsed.addListener(_onEngineTick);
  }

  JourneyFxState get state => _lastState;
  WeatherSlot get weather => _weather;

  /// 路段内已过秒数
  double get segmentElapsed => _segmentElapsed;

  @override
  void dispose() {
    engine.elapsed.removeListener(_onEngineTick);
    super.dispose();
  }

  /// 装载路段的事件编排
  ///
  /// [segmentSeconds] 为该路段的总时长，通常 = durationMinutes × 60。
  /// [startAt] 为调试快进起点（秒），正式播放传 0。
  void loadSegment({
    required JourneyEventDirector director,
    double startAt = 0.0,
  }) {
    _director = director;
    _segmentStartTime = engine.elapsedSeconds - startAt;
    _segmentElapsed = startAt;
    _lastState = JourneyFxState.idle;
    _apply();
  }

  /// 切换天气
  void setWeather(WeatherSlot w) {
    if (w.kind == _weather.kind &&
        (w.opacity - _weather.opacity).abs() < 0.001) {
      return;
    }
    _weather = w;
    notifyListeners();
  }

  void _onEngineTick() {
    if (_director == null || _updating) return;

    _updating = true;
    try {
      _segmentElapsed = engine.elapsedSeconds - _segmentStartTime;

      // 路段时长取编排器的配置
      final total = _director!.segmentSeconds;
      if (total <= 0) return;

      final next = _director!.stateAt(_segmentElapsed);

      // 状态无变化时不通知，避免 UI 每帧重建
      final changed = next.darkness != _lastState.darkness ||
          next.speedScale != _lastState.speedScale ||
          next.shake != _lastState.shake;
      _lastState = next;

      // 会车抖动：短暂加速后自然回落
      engine
        ..setDarkness(next.darkness)
        ..setSegmentSpeedScale(next.speedScale);

      if (changed) notifyListeners();
    } finally {
      _updating = false;
    }
  }

  /// 会车时的横向抖动像素偏移
  double shakeOffset(double maxPixels) {
    if (_director == null || _lastState.shake <= 0.001) return 0;
    return _director!.shakeOffset(_segmentElapsed, maxPixels: maxPixels);
  }

  void _apply() {
    engine
      ..setDarkness(_lastState.darkness)
      ..setSegmentSpeedScale(_lastState.speedScale);
  }
}

/// 天气槽位
class WeatherSlot {
  final WeatherKind kind;
  final double opacity;

  const WeatherSlot({
    this.kind = WeatherKind.clear,
    this.opacity = 0.0,
  });

  static const clear = WeatherSlot();
}