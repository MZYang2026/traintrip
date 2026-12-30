// 哐当哐当 · 段落切换控制器
//
// ⚠️ 本类**只管计算**，不含任何渲染逻辑：
//   · 何时该切段（时长驱动）
//   · 当前处于过渡的哪个阶段、进度多少
//   · 新旧两段各自的局部时间基准
//
// 渲染由 features/player/ 下的 Overlay 完成。
//
// ⚠️ 四条硬约束（做错任一条都会立刻毁掉观感）
//
//  1. **旧段在过渡期间必须继续滚动**
//     若冻结或清零时间，用户会看到画面"卡住再跳"。
//
//  2. **新段从自身时间 0 起算**
//     否则两段共用同一个 elapsed，偏移量会打架。
//
//  3. **单段线路必须优雅跳过**
//     切到自己不算过渡。若不处理，每 8 分钟会卡一次。
//
//  4. **过渡不可被暂停打断**
//     暂停只应冻结时间推进，不应让过渡卡在半途。

import 'package:flutter/foundation.dart';

import '../journey/journey.dart';
import '../journey/segment.dart';

/// 过渡阶段
enum TransitionPhase {
  /// 稳定播放当前段
  idle,

  /// 正在过渡到下一段
  transitioning,

  /// 已抵达末段，循环回首段
  looping,

  /// 已抵达末段并停留（线路完播，等待用户选择再次观看或换段）
  completed,
}

/// 过渡时刻的状态
class SegmentTransitionState {
  /// 当前应显示的段（新段；idle 时为当前段）
  final Segment segment;

  /// 过渡起点的那一段（仅 transitioning 时非 null）
  final Segment? previous;

  /// 当前段内的局部时间（秒）
  final double localSeconds;

  /// 过渡进度 0~1（idle 时为 1）
  final double progress;

  /// 旧段在过渡期间应显示的时间（秒）
  final double previousSeconds;

  final TransitionPhase phase;

  const SegmentTransitionState({
    required this.segment,
    this.previous,
    required this.localSeconds,
    this.progress = 1.0,
    this.previousSeconds = 0,
    this.phase = TransitionPhase.idle,
  });

  bool get isTransitioning => phase == TransitionPhase.transitioning;

  /// 是否已到达线路终点并停留
  bool get isCompleted => phase == TransitionPhase.completed;

  /// 旧段的不透明度（1 → 0）
  ///
  /// ⚠️ 已套 [transitionCurve]，UI 层**不要**再套一次——
  /// 单测断言的是这个值，重复套曲线会导致中途过快。
  double get previousOpacity => isTransitioning ? 1.0 - progress : 0.0;

  /// 新段的不透明度（0 → 1）
  double get currentOpacity => isTransitioning ? progress : 1.0;
}

/// 段落切换控制器
class SegmentTransitionController extends ChangeNotifier {
  final List<Segment> _segments;
  final TransitionSpec _spec;

  /// 到达末段后是否停留（而非自动循环回首段）
  final bool _stopAtEnd;

  int _index;
  double _segmentStart = 0;
  double _now = 0;

  /// 过渡起点时刻（局部）
  double? _transitionStart;

  /// 是否已停在末段末尾（线路完播）
  bool _completed = false;

  SegmentTransitionController({
    required Journey journey,
    int startIndex = 0,
    bool stopAtEnd = false,
  })  : _segments = List.unmodifiable(journey.segments),
        _spec = journey.transition,
        _stopAtEnd = stopAtEnd,
        _index = startIndex.clamp(0, journey.segments.isEmpty ? 0 : journey.segments.length - 1);

  SegmentTransitionController.manual({
    required List<Segment> segments,
    required TransitionSpec spec,
    int startIndex = 0,
    bool stopAtEnd = false,
  })  : _segments = List.unmodifiable(segments),
        _spec = spec,
        _stopAtEnd = stopAtEnd,
        _index = startIndex;

  TransitionSpec get spec => _spec;

  /// 路段是否可切换（单段线路恒为 false）
  bool get canTransition => _segments.length > 1;

  /// 当前状态
  SegmentTransitionState get state {
    final seg = _segments[_index];

    // 已完播：停在最后一段末尾
    if (_completed) {
      return SegmentTransitionState(
        segment: seg,
        localSeconds: seg.durationSeconds,
        phase: TransitionPhase.completed,
      );
    }

    final local = _now - _segmentStart;

    if (_transitionStart == null) {
      return SegmentTransitionState(
        segment: seg,
        localSeconds: local,
        phase: TransitionPhase.idle,
      );
    }

    final ts = _transitionStart!;
    final elapsed = _now - ts;

    // 过渡进行中
    if (elapsed < _spec.durationSeconds) {
      // ⚠️ 曲线在这里套一次，UI 直接用 progress，勿重复
      final raw = (elapsed / _spec.durationSeconds).clamp(0.0, 1.0);
      return SegmentTransitionState(
        segment: seg,
        previous: _segments[(_index - 1 + _segments.length) % _segments.length],
        localSeconds: local,
        progress: transitionCurve(raw),
        // ⚠️ 旧段继续推进，不得清零（约束 1）
        previousSeconds: elapsed,
        phase: TransitionPhase.transitioning,
      );
    }

    // 过渡已完成（由 tick 内部的收尾逻辑清空标记）
    return SegmentTransitionState(
      segment: seg,
      localSeconds: local,
      phase: TransitionPhase.idle,
    );
  }

  /// 推进时钟
  ///
  /// [paused] 为 true 时只更新基准不推进时间——
  /// 保持约束 4：暂停不打断过渡进度，只是把它"冻住"。
  void tick(double elapsedSeconds, {required bool paused}) {
    if (paused) return;
    _now = elapsedSeconds;
    _checkBoundary();
    notifyListeners();
  }

  /// 单测用：直接推进
  @visibleForTesting
  void tickForTest(double delta) {
    _now += delta;
    _checkBoundary();
    notifyListeners();
  }

  /// 手动跳转到指定路段
  ///
  /// [animate] 为 false 时立即切换（章节导航用），不触发交叉淡化；
  /// [startSeconds] 用于从该路段已保存的位置继续观看。
  void jumpTo(
    int index, {
    bool animate = true,
    double startSeconds = 0,
  }) {
    if (_segments.length <= 1) return;
    final n = _segments.length;
    final target = ((index % n) + n) % n;
    final safeStart = _safeStart(startSeconds);
    if (target == _index && !_completed && safeStart <= 0) return;
    _index = target;
    _completed = false;
    _segmentStart = _now - safeStart;
    _transitionStart = animate ? _now : null;
    notifyListeners();
  }

  /// 从当前路段开头（或指定位置）重新播放
  ///
  /// 与 [jumpTo] 不同，单段线路也可用；也会清除完播停留状态。
  void restartCurrent({double startSeconds = 0}) {
    _completed = false;
    _transitionStart = null;
    _segmentStart = _now - _safeStart(startSeconds);
    notifyListeners();
  }

  double _safeStart(double seconds) =>
      seconds.isFinite && seconds > 0 ? seconds : 0.0;

  /// 下一段
  void next() => jumpTo(_index + 1);

  /// 上一段
  void previous_() => jumpTo(_index - 1);

  /// 当前段索引
  int get index => _index;

  /// 是否已线路完播
  bool get isCompleted => _completed;

  /// 检查是否到达本段末尾
  void _checkBoundary() {
    // 约束 3：单段不切——但若要求末段停留，仍需在末尾进入完播状态
    if (_segments.length <= 1 && !_stopAtEnd) return;

    // 过渡收尾：已过时长则清空标记
    // ⚠️ 这段若缺失，`_transitionStart` 会永久非空，
    //    导致 state 永远停在 transitioning 分支、且不再触发新切段。
    if (_transitionStart != null) {
      if (_now - _transitionStart! >= _spec.durationSeconds) {
        _transitionStart = null;
      }
      return;
    }

    if (_completed) return;

    final seg = _segments[_index];
    final local = _now - _segmentStart;
    if (local < seg.durationSeconds) return;

    // 末段完播：停留在终点，等待用户选择再次观看或换段
    if (_stopAtEnd && _index == _segments.length - 1) {
      _completed = true;
      _transitionStart = null;
      return;
    }

    // 到段末 → 启动过渡，并把新段的局部时间归零
    _index = (_index + 1) % _segments.length;
    _transitionStart = _now;
    _segmentStart = _now; // 新段从 0 起算（约束 2）
  }

  /// 过渡是否已结束（供 tick 收尾清理）
  @visibleForTesting
  bool get transitionFinished =>
      _transitionStart != null &&
      _now - _transitionStart! >= _spec.durationSeconds;
}

/// 过渡曲线
///
/// ⚠️ 不用线性 —— 线性淡入淡出会显得像 PPT 切换。
/// 用 **smoothstep**（3t²−2t³）：两端慢、中间快，
/// 符合"列车驶过"的自然节奏。
double transitionCurve(double t) {
  final x = t.clamp(0.0, 1.0);
  return x * x * (3 - 2 * x);
}