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
//  2. **新段从自身时间 0 起算**
//     否则两段共用同一个 elapsed，偏移量会打架。
//  3. **单段线路必须优雅跳过**
//     切到自己不算过渡。若不处理，每 8 分钟会卡一次。
//  4. **过渡不可被暂停打断**
//     暂停只应冻结时间推进，不应让过渡卡在半途。
//
// G8/G9 规则：
//  · 自动换段按边界配置使用不同时长与分镜类型（tunnel / rainFog / mistVeil）。
//  · 手动跳段统一 0.7s 交叉淡化（减弱动态效果 0.35s）。
//  · 过渡计时独立于段内时间线，暂停状态下也可由 [advanceTransition] 推进。
//  · 速度在过渡期间按 smoothstep 平滑混合；减弱动态效果时直接取新段速度。

import 'package:flutter/foundation.dart';

import '../journey/journey.dart';
import '../journey/segment.dart';

/// G11：雨雾 / 云幕在遮挡峰值内的换景交叉淡化半宽（秒）
const double _kFogBlendHalfWindow = 0.1;

/// G11：雨雾峰值遮挡不透明度
const double _kRainFogPeakOpacity = 0.9;

/// G11：云幕峰值遮挡不透明度
const double _kMistVeilPeakOpacity = 0.92;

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

  /// 过渡进度 0~1（idle 时为 1，已套 smoothstep）
  final double progress;

  /// 旧段在过渡期间应显示的时间（秒）
  ///
  /// ⚠️ G9 起从旧段切换瞬间的实际位置继续递增，不再从 0 重播。
  final double previousSeconds;

  final TransitionPhase phase;

  /// 过渡类型（自动换段来自边界配置；手动跳段恒为 crossfade）
  final BoundaryTransitionKind transitionKind;

  /// 过渡已经过的秒数
  final double transitionElapsed;

  /// 过渡总时长（秒）
  final double transitionDuration;

  /// 是否手动跳段
  final bool isManual;

  /// 当前混合后的路段基础速度倍率
  final double baseSpeed;

  /// 过渡遮挡层不透明度（0~1）
  ///
  /// G10：隧道边界按「进入 in → 遮挡 hold → 退出 fadeOut」的 smoothstep 包络计算，
  /// 峰值恒为 1.0；其他过渡类型为 0（交叉淡化不使用遮挡层）。
  final double coverOpacity;

  /// 新段画面是否已经可见
  ///
  /// G10：隧道过渡在遮挡峰值中点（in + hold/2）才换景；
  /// G11：雨雾 / 云幕在遮挡峰值内交叉淡化，过半视为已换景；
  /// 其他过渡类型恒为 true。
  final bool sceneSwitched;

  /// 新段画面混合比例（0 = 全旧段，1 = 全新段）
  ///
  /// G11：雨雾 / 云幕只在遮挡峰值内的短暂窗口做交叉淡化；
  /// 隧道为 0/1 硬切；普通交叉淡化等于 [progress]。
  final double sceneBlend;

  /// 近景层额外速度倍率（G11 云幕：云聚时临时加速到 1.6×，散开时收回 1.0×）
  final double foregroundSpeedMultiplier;

  const SegmentTransitionState({
    required this.segment,
    this.previous,
    required this.localSeconds,
    this.progress = 1.0,
    this.previousSeconds = 0,
    this.phase = TransitionPhase.idle,
    this.transitionKind = BoundaryTransitionKind.crossfade,
    this.transitionElapsed = 0,
    this.transitionDuration = 0,
    this.isManual = false,
    this.baseSpeed = 1.0,
    this.coverOpacity = 0,
    this.sceneSwitched = true,
    this.sceneBlend = 1.0,
    this.foregroundSpeedMultiplier = 1.0,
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

  /// 过渡运行态（null 表示不在过渡中）
  int? _fromIndex;

  /// 旧段在切换瞬间的段内时间（秒）
  double _fromStartLocal = 0;

  double _transitionElapsed = 0;
  double _transitionDuration = 0;
  BoundaryTransitionKind _transitionKind = BoundaryTransitionKind.crossfade;
  bool _manualTransition = false;

  /// 当前自动过渡命中的边界配置（手动跳段 / 减弱动态效果为 null）
  BoundaryTransitionSpec? _activeBoundary;

  /// 减弱动态效果（无障碍）：自动改 1.0s 直接交叉淡化，手动 0.35s
  bool reduceMotion = false;

  /// 是否已停在末段末尾（线路完播）
  bool _completed = false;

  SegmentTransitionController({
    required Journey journey,
    int startIndex = 0,
    bool stopAtEnd = false,
  })  : _segments = List.unmodifiable(journey.segments),
        _spec = journey.transition,
        _stopAtEnd = stopAtEnd,
        _index = startIndex
            .clamp(0, journey.segments.isEmpty ? 0 : journey.segments.length - 1);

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

  /// 当前是否有过渡在进行
  bool get isTransitioning => _fromIndex != null;

  /// 当前过渡类型
  BoundaryTransitionKind get transitionKind => _transitionKind;

  /// 当前过渡时长（秒）
  double get transitionDuration => _transitionDuration;

  /// 当前是否为手动跳段过渡
  bool get isManualTransition => _manualTransition;

  /// 当前状态
  SegmentTransitionState get state {
    final seg = _segments[_index];

    // 已完播：停在最后一段末尾
    if (_completed) {
      return SegmentTransitionState(
        segment: seg,
        localSeconds: seg.durationSeconds,
        phase: TransitionPhase.completed,
        baseSpeed: seg.baseSpeed,
      );
    }

    final localRaw = _now - _segmentStart;
    // G10：隧道换景前新段时间被延迟，对外钳制在 0 秒
    final local = localRaw < 0 ? 0.0 : localRaw;

    if (_fromIndex == null) {
      return SegmentTransitionState(
        segment: seg,
        localSeconds: local,
        phase: TransitionPhase.idle,
        baseSpeed: seg.baseSpeed,
      );
    }

    final from = _segments[_fromIndex!];
    final raw = _transitionDuration > 0
        ? (_transitionElapsed / _transitionDuration).clamp(0.0, 1.0)
        : 1.0;
    final eased = transitionCurve(raw);
    final prevSeg = from;

    // G10/G11：遮挡包络、峰值换景与云幕近景加速
    var cover = 0.0;
    var switched = true;
    var blend = eased;
    var fgMul = 1.0;
    final boundary = _activeBoundary;
    if (boundary != null &&
        (_transitionKind == BoundaryTransitionKind.tunnel ||
            _transitionKind == BoundaryTransitionKind.rainFog ||
            _transitionKind == BoundaryTransitionKind.mistVeil)) {
      final inS = boundary.inSeconds;
      final holdS = boundary.holdSeconds;
      final outS = boundary.outSeconds;
      final t = _transitionElapsed;
      final holdEnd = inS + holdS;

      // 进入 / 遮挡 / 退出三段 smoothstep 包络（0→1→0）
      double env;
      if (t <= 0) {
        env = 0;
      } else if (t < inS) {
        env = transitionCurve(t / inS);
      } else if (t <= holdEnd) {
        env = 1;
      } else {
        final outT = outS > 0 ? (t - holdEnd) / outS : 1.0;
        env = 1 - transitionCurve(outT.clamp(0.0, 1.0));
      }

      if (_transitionKind == BoundaryTransitionKind.tunnel) {
        // 隧道：峰值全黑，在遮挡峰值中点硬切换景
        cover = env;
        switched = t >= inS + holdS / 2;
        blend = switched ? 1.0 : 0.0;
      } else {
        // 雨雾 / 云幕：峰值不完全遮实，换景交叉淡化收在遮挡峰值窗口内
        final peak = _transitionKind == BoundaryTransitionKind.rainFog
            ? _kRainFogPeakOpacity
            : _kMistVeilPeakOpacity;
        cover = env * peak;

        final half = holdS / 2 < _kFogBlendHalfWindow
            ? holdS / 2
            : _kFogBlendHalfWindow;
        final switchStart = inS + holdS / 2 - half;
        final switchEnd = switchStart + half * 2;
        if (t <= switchStart || half <= 0) {
          blend = 0;
        } else if (t >= switchEnd) {
          blend = 1;
        } else {
          blend = transitionCurve((t - switchStart) / (half * 2));
        }
        switched = half > 0 && t >= switchStart && blend > 0;

        if (_transitionKind == BoundaryTransitionKind.mistVeil) {
          // 云聚时近景临时加速到 1.6×，云散时平滑收回 1.0×
          if (t <= 0) {
            fgMul = 1.0;
          } else if (t < inS) {
            fgMul = 1 + 0.6 * transitionCurve(t / inS);
          } else if (t <= holdEnd) {
            fgMul = 1.6;
          } else {
            final outT = outS > 0 ? (t - holdEnd) / outS : 1.0;
            fgMul = 1.6 - 0.6 * transitionCurve(outT.clamp(0.0, 1.0));
          }
        }
      }
    }

    return SegmentTransitionState(
      segment: seg,
      previous: prevSeg,
      localSeconds: local,
      progress: eased,
      // ⚠️ 旧段从切换瞬间的位置继续滚动（约束 1 + G9 修复）
      previousSeconds: _fromStartLocal + _transitionElapsed,
      phase: TransitionPhase.transitioning,
      transitionKind: _transitionKind,
      transitionElapsed: _transitionElapsed,
      transitionDuration: _transitionDuration,
      isManual: _manualTransition,
      baseSpeed: _blendedBaseSpeed(prevSeg, seg, eased),
      coverOpacity: cover.clamp(0.0, 1.0),
      sceneSwitched: switched,
      sceneBlend: blend.clamp(0.0, 1.0),
      foregroundSpeedMultiplier: fgMul,
    );
  }

  double _blendedBaseSpeed(Segment from, Segment to, double eased) {
    // 减弱动态效果：不做速度混合动画，直接采用新段速度
    if (reduceMotion) return to.baseSpeed;
    return from.baseSpeed + (to.baseSpeed - from.baseSpeed) * eased;
  }

  /// 推进段内时间线（引擎时间）
  ///
  /// [paused] 为 true 时不推进。过渡进度由同一帧的 dt 推进；
  /// 若引擎已暂停（例如暂停状态下手动跳段），由渲染层通过
  /// [advanceTransition] 按真实帧间隔推进，保证过渡不被冻结。
  void tick(double elapsedSeconds, {required bool paused}) {
    if (paused) return;
    final dtRaw = elapsedSeconds - _now;
    final dt = dtRaw > 0 ? dtRaw : 0.0;
    _now = elapsedSeconds;
    if (_fromIndex != null) {
      if (dt > 0) {
        _transitionElapsed += dt;
        if (_transitionElapsed >= _transitionDuration) {
          _clearTransition();
          notifyListeners();
          return;
        }
      }
      notifyListeners();
      return;
    }
    _checkBoundary();
    notifyListeners();
  }

  /// 按真实时间推进过渡（与引擎暂停无关）
  ///
  /// 用于暂停状态下手动跳段的淡入淡出；正常播放时由 [tick] 推进。
  void advanceTransition(double dt) {
    if (_fromIndex == null || _completed) return;
    if (dt <= 0) return;
    _transitionElapsed += dt;
    if (_transitionElapsed >= _transitionDuration) {
      _clearTransition();
    }
    notifyListeners();
  }

  /// 单测用：直接推进（同时推进段内时间线与过渡时钟）
  @visibleForTesting
  void tickForTest(double delta) {
    if (delta <= 0) return;
    _now += delta;
    if (_fromIndex != null) {
      _transitionElapsed += delta;
      if (_transitionElapsed >= _transitionDuration) {
        _clearTransition();
      }
      notifyListeners();
      return;
    }
    _checkBoundary();
    notifyListeners();
  }

  /// 立即结束当前过渡（退到后台/来电等场景）
  void finishTransitionImmediately() {
    if (_fromIndex == null) return;
    // G10：若尚未到隧道换景点，稳定画面从新段 0 秒开始，不暴露负时间
    if (_now - _segmentStart < 0) {
      _segmentStart = _now;
    }
    _clearTransition();
    notifyListeners();
  }

  /// 手动跳转到指定路段
  ///
  /// [animate] 默认 true：使用手动过渡（0.7s 交叉淡化）；
  /// 为 false 时立即切换。 [startSeconds] 指定新段起点。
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
    if (target == _index) {
      restartCurrent(startSeconds: safeStart);
      return;
    }

    if (!animate) {
      _clearTransition();
      _completed = false;
      _index = target;
      _segmentStart = _now - safeStart;
      notifyListeners();
      return;
    }

    // 手动过渡：旧段从当前位置继续滚动
    final fromIndex = _index;
    final fromLocal = (_now - _segmentStart).clamp(
      0.0,
      _segments[fromIndex].durationSeconds,
    );
    _completed = false;
    _startTransition(
      fromIndex: fromIndex,
      toIndex: target,
      fromLocal: fromLocal,
      toStartSeconds: safeStart,
      manual: true,
    );
    notifyListeners();
  }

  /// 从当前路段开头（或指定位置）重新播放
  ///
  /// 与 [jumpTo] 不同，单段线路也可用；也会清除完播停留状态。
  void restartCurrent({double startSeconds = 0}) {
    _clearTransition();
    _completed = false;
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

  void _startTransition({
    required int fromIndex,
    required int toIndex,
    required double fromLocal,
    required double toStartSeconds,
    required bool manual,
  }) {
    final fromSeg = _segments[fromIndex];
    final toSeg = _segments[toIndex];
    final reduce = reduceMotion;

    final boundary =
        (manual || reduce) ? null : _spec.boundaryFor(fromSeg.id, toSeg.id);
    final kind = boundary?.kind ?? BoundaryTransitionKind.crossfade;
    final duration = manual
        ? (reduce
            ? _spec.manualReduceMotionDurationSeconds
            : _spec.manualDurationSeconds)
        : (reduce
            ? _spec.reduceMotionDurationSeconds
            : (boundary?.durationSeconds ?? _spec.durationSeconds));

    // G10/G11：在遮挡峰值内换景，新段从 0 秒起算
    //  · 隧道：峰值中点硬切
    //  · 雨雾 / 云幕：峰值内短暂交叉淡化的窗口起点
    var switchDelay = 0.0;
    if (boundary != null) {
      if (kind == BoundaryTransitionKind.tunnel) {
        switchDelay = boundary.inSeconds + boundary.holdSeconds / 2;
      } else if (kind == BoundaryTransitionKind.rainFog ||
          kind == BoundaryTransitionKind.mistVeil) {
        final holdHalf = boundary.holdSeconds / 2;
        final half =
            holdHalf < _kFogBlendHalfWindow ? holdHalf : _kFogBlendHalfWindow;
        switchDelay = boundary.inSeconds + holdHalf - half;
      }
    }

    _fromIndex = fromIndex;
    _fromStartLocal = fromLocal;
    _transitionElapsed = 0;
    _transitionDuration = duration > 0 ? duration : 0.001;
    _transitionKind = kind;
    _manualTransition = manual;
    _activeBoundary = boundary;
    _index = toIndex;
    _segmentStart = _now - toStartSeconds + switchDelay;
  }

  void _clearTransition() {
    _fromIndex = null;
    _fromStartLocal = 0;
    _transitionElapsed = 0;
    _transitionDuration = 0;
    _transitionKind = BoundaryTransitionKind.crossfade;
    _manualTransition = false;
    _activeBoundary = null;
  }

  /// 检查是否到达本段末尾
  void _checkBoundary() {
    if (_segments.isEmpty) return;
    // 约束 3：单段不切——但若要求末段停留，仍需在末尾进入完播状态
    if (_segments.length <= 1 && !_stopAtEnd) return;
    if (_fromIndex != null || _completed) return;

    final seg = _segments[_index];
    final local = _now - _segmentStart;
    if (local < seg.durationSeconds) return;

    // 末段完播：停留在终点，等待用户选择再次观看或换段
    if (_stopAtEnd && _index == _segments.length - 1) {
      _completed = true;
      return;
    }

    // 到段末 → 启动自动过渡（新段从 0 起算）
    final fromIndex = _index;
    final toIndex = (_index + 1) % _segments.length;
    _startTransition(
      fromIndex: fromIndex,
      toIndex: toIndex,
      fromLocal: local,
      toStartSeconds: 0,
      manual: false,
    );
  }

  /// 过渡是否已结束（供 tick 收尾清理）
  @visibleForTesting
  bool get transitionFinished => _fromIndex == null;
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
