// 哐当哐当 · 旅途事件编排
//
// ⚠️ 设计决策：**按时间轴编排，而非随机触发**
//
//   随机的问题：循环播放时每次事件位置都变，用户摸不到节奏，
//   反复看会烦躁——与"安静沉浸"的定位冲突。
//
//   时间轴的好处：
//     · 反复循环形成熟悉感（像真实旅程的第二遍）
//     · 不同路段节奏不同，仍有变化
//     · 可与地理对应编排（高原多隧道，平原多会车）
//
// ⚠️ 三条硬约束（做错任一条都会立刻毁掉观感）
//
//   1. **隧道期间四层必须继续滚动**
//      若同时停止，用户会以为 App 卡死。这是最容易做错的一点。
//      → darkness 只改明暗，绝不碰 Ticker 或速度倍率。
//
//   2. **一切变化必须是连续量**
//      隧道不能用"进入/离开"布尔开关，必须淡入淡出。
//      否则黑场突现突消，像闪烁 bug。
//
//   3. **事件不可打断**
//      不弹提示、不暂停、不要求操作。错过就错过了。

import 'dart:math' as math;

/// 事件类型
enum JourneyEventType {
  /// 隧道——黑场，但四层继续滚动
  tunnel,

  /// 进站——减速，引擎仍滚动
  station,

  /// 会车——短暂加速 + 轻微横向抖动
  passing,
}

/// 天气类型
///
/// ⚠️ 定义在 core（纯 Dart）而非 UI 层——[FxDirector] 需要引用它，
/// 而 core 不得依赖 Flutter。
enum WeatherKind {
  /// 晴——无特效
  clear,

  /// 阴——全局降饱和 + 压暗
  cloudy,

  /// 雨——阴效果 + 玻璃水珠
  rain,
}

/// 单个旅途事件
class JourneyEvent {
  final JourneyEventType type;

  /// 事件在路段中的位置（0~1 归一化）
  final double atFraction;

  /// 事件持续时长（秒）
  final double durationSeconds;

  /// 进入/离开的过渡时长（秒）
  final double fadeSeconds;

  const JourneyEvent({
    required this.type,
    required this.atFraction,
    required this.durationSeconds,
    this.fadeSeconds = 2.0,
  });

  /// 从清单 JSON 解析
  static JourneyEvent decode(Map<String, dynamic> json) {
    final typeName = (json['type'] as String?) ?? 'tunnel';
    final type = switch (typeName) {
      'tunnel' => JourneyEventType.tunnel,
      'station' => JourneyEventType.station,
      'passing' => JourneyEventType.passing,
      _ => JourneyEventType.tunnel,
    };
    return JourneyEvent(
      type: type,
      atFraction: ((json['at'] as num?)?.toDouble() ?? 0.5).clamp(0.0, 1.0),
      durationSeconds:
          ((json['duration'] as num?)?.toDouble() ?? 8.0).clamp(1.0, 120.0),
      fadeSeconds:
          ((json['fade'] as num?)?.toDouble() ?? 2.0).clamp(0.1, 10.0),
    );
  }

  Map<String, dynamic> toJson() => {
        'type': switch (type) {
          JourneyEventType.tunnel => 'tunnel',
          JourneyEventType.station => 'station',
          JourneyEventType.passing => 'passing',
        },
        'at': atFraction,
        'duration': durationSeconds,
        'fade': fadeSeconds,
      };

  /// 校验
  List<String> validate() {
    final issues = <String>[];
    if (atFraction < 0 || atFraction > 1) {
      issues.add('事件位置越界：at=$atFraction 应在 0~1');
    }
    if (durationSeconds <= 0) {
      issues.add('事件时长须为正：$durationSeconds');
    }
    if (fadeSeconds * 2 >= durationSeconds) {
      issues.add(
        '过渡时长须小于事件时长的一半：'
        'fade=$fadeSeconds, duration=$durationSeconds',
      );
    }
    return issues;
  }
}

/// 某一时刻的旅途状态
class JourneyFxState {
  /// 变暗程度 0~1（隧道）
  final double darkness;

  /// 速度倍率 1.0 = 正常
  final double speedScale;

  /// 会车抖动强度 0~1
  final double shake;

  /// 当前所处的事件（用于 UI 显示路牌等）
  final JourneyEventType? activeEvent;

  const JourneyFxState({
    this.darkness = 0.0,
    this.speedScale = 1.0,
    this.shake = 0.0,
    this.activeEvent,
  });

  static const idle = JourneyFxState();

  bool get isTunnel => darkness > 0.05;

  bool get hasEffect =>
      darkness > 0.001 || shake > 0.001 || speedScale < 0.999;
}

/// 事件编排器
///
/// 纯 Dart，无 Flutter 依赖——可在单测中完整验证时间轴。
///
/// ## 各事件的物理依据
///
/// | 事件 | darkness | speedScale | 依据 |
/// |---|---|---|---|
/// | 隧道 | 0 → 0.97 | 1.0（不变） | 隧道内**不减速**，四层继续滚 |
/// | 进站 | 0 | 1.0 → 0.25 | 真实列车进站减速约 40km/h |
/// | 会车 | 0 | 1.0 → 1.15 | 会车时两车相对运动，观感上是"更快" |
class JourneyEventDirector {
  final List<JourneyEvent> events;

  /// 路段总时长（秒）
  final double segmentSeconds;

  /// 伪随机种子——保证 shake 可复现（单测需要）
  final int seed;

  JourneyEventDirector({
    required this.events,
    required this.segmentSeconds,
    this.seed = 0,
  });

  /// 按路段 ID 与总时长构造
  factory JourneyEventDirector.forSegment({
    required String segmentId,
    required double segmentSeconds,
    List<JourneyEvent> events = const [],
  }) {
    // 无事件配置时，按路段 ID 的字符派生稳定种子
    final seed = segmentId.codeUnits.fold<int>(7, (a, b) => a * 31 + b);
    return JourneyEventDirector(
      events: events,
      segmentSeconds: segmentSeconds,
      seed: seed,
    );
  }

  /// 计算 [elapsed] 秒处的旅途状态
  JourneyFxState stateAt(double elapsed) {
    if (events.isEmpty || segmentSeconds <= 0) return JourneyFxState.idle;

    // 循环：超出路段时长则回绕，模拟无限循环播放
    final t = _wrap(elapsed, segmentSeconds);

    var darkness = 0.0;
    var speedScale = 1.0;
    var shake = 0.0;
    JourneyEventType? active;

    for (final e in events) {
      final center = e.atFraction * segmentSeconds;
      final half = e.durationSeconds / 2;
      final start = center - half;
      final end = center + half;

      // 事件在循环边界处可能被切断，需检查前后环绕
      if (!_overlaps(t, start, end, segmentSeconds)) continue;

      final progress = _progress(t, start, end, segmentSeconds);
      final envelope = _envelope(progress, e.fadeSeconds / e.durationSeconds);

      active = e.type;
      switch (e.type) {
        case JourneyEventType.tunnel:
          // ⚠️ 不改 speedScale —— 隧道内四层必须继续滚动
          darkness = math.max(darkness, envelope);
        case JourneyEventType.station:
          speedScale = math.min(speedScale, 1.0 - 0.75 * envelope);
        case JourneyEventType.passing:
          speedScale = math.max(speedScale, 1.0 + 0.15 * envelope);
          shake = math.max(shake, envelope);
      }
    }

    return JourneyFxState(
      darkness: darkness.clamp(0.0, 1.0),
      speedScale: speedScale.clamp(0.2, 1.2),
      shake: shake.clamp(0.0, 1.0),
      activeEvent: active,
    );
  }

  /// 会车时的横向抖动偏移（像素）
  ///
  /// 用确定性伪随机（基于 seed 与时间），保证同一时刻结果可复现——
  /// 否则单测无法断言，真机也会出现帧间跳变。
  double shakeOffset(double elapsed, {double maxPixels = 3.0}) {
    final s = stateAt(elapsed);
    if (s.shake <= 0.001) return 0;
    final t = elapsed * 12; // 抖动频率约 12Hz，接近车厢晃动
    final noise = math.sin(t * 1.7 + seed * 0.013) *
        math.sin(t * 0.53 + seed * 0.007) *
        math.sin(t * 3.1 + seed * 0.021);
    return noise * maxPixels * s.shake;
  }

  /// 事件时间轴摘要（调试面板用）
  List<String> describe() => events
      .map((e) => '${switch (e.type) {
            JourneyEventType.tunnel => '隧道',
            JourneyEventType.station => '进站',
            JourneyEventType.passing => '会车',
          }} @${(e.atFraction * 100).round()}% '
          '${e.durationSeconds.toStringAsFixed(0)}s')
      .toList();

  // ───── 内部工具 ─────

  /// 循环回绕：把时间限制在 [0, period)
  double _wrap(double t, double period) {
    final m = t % period;
    return m < 0 ? m + period : m;
  }

  /// [start, end) 是否与 t 时刻相交（含循环边界）
  bool _overlaps(double t, double start, double end, double period) {
    if (t >= start && t < end) return true;
    // 处理跨越 0 点的事件：把区间平移 ±period 后再判
    for (final shift in [-period, period]) {
      if (t >= start + shift && t < end + shift) return true;
    }
    return false;
  }

  /// t 在 [start, end) 内的进度 0~1
  double _progress(double t, double start, double end, double period) {
    for (final shift in [0.0, -period, period]) {
      final s = start + shift;
      final e = end + shift;
      if (t >= s && t < e) {
        return ((t - s) / (e - s)).clamp(0.0, 1.0);
      }
    }
    return 0;
  }

  /// 梯形包络：两端渐变，中间恒定
  ///
  /// 不用正弦——正弦会让事件"慢慢起慢慢落"，
  /// 隧道进出的明暗变化应该更接近线性，光学上更真实。
  double _envelope(double progress, double fadeRatio) {
    final f = fadeRatio.clamp(0.0, 0.49);
    if (progress < f) return progress / f;
    if (progress > 1 - f) return (1 - progress) / f;
    return 1.0;
  }
}