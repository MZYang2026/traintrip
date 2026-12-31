// 哐当哐当 · 子场景节点与叙事显示状态机
//
// G13 / G14：每段由 3 个地貌节点组成，节点只负责「标题 + 副文案」与
// 轻量路线进度，不新增素材、不新增事件、不改现有事件时间。
//
// ⚠️ 文案时间跟随**段内播放时间**：
//   · 0.5×～3× 与现有事件同步缩放；
//   · 暂停时节点计时自然暂停；
//   · 退后台 / 段落过渡 / 抵达 / 打开路段列表时中断，回来后不补播。

import 'package:flutter/foundation.dart';

import '../i18n.dart';

/// 单个子场景节点（段内时间，单位秒）
@immutable
class SubsceneNode {
  final String id;

  /// 中文标题（清单 `title`，语言回退基准）
  final String titleZh;

  /// 英文标题（清单 `titleEn`，缺省回退中文）
  final String? titleEn;

  final String subtitleZh;
  final String? subtitleEn;

  /// 节点开始时间（段内秒）
  final double startSeconds;

  /// 节点结束时间（段内秒，开区间）
  final double endSeconds;

  /// 文案开始出现时间（段内秒）
  ///
  /// 常规为节点起点后 2 s；cp01 首个节点延后到 0:08，
  /// 避开开场控件与首次使用提示。
  final double displayAtSeconds;

  /// 文案淡入时长
  static const double fadeInSeconds = 0.4;

  /// 文案停留时长
  static const double holdSeconds = 4.0;

  /// 文案淡出时长
  static const double fadeOutSeconds = 0.4;

  /// 文案完整显示时长（淡入 + 停留 + 淡出）
  static const double displayDurationSeconds =
      fadeInSeconds + holdSeconds + fadeOutSeconds;

  const SubsceneNode({
    required this.id,
    required String title,
    this.titleEn,
    required String subtitle,
    this.subtitleEn,
    required this.startSeconds,
    required this.endSeconds,
    required this.displayAtSeconds,
  })  : titleZh = title,
        subtitleZh = subtitle;

  /// 按当前语言取标题
  String get title =>
      S.isEn && titleEn != null && titleEn!.isNotEmpty ? titleEn! : titleZh;

  /// 按当前语言取副文案
  String get subtitle => S.isEn &&
          subtitleEn != null &&
          subtitleEn!.isNotEmpty
      ? subtitleEn!
      : subtitleZh;

  /// 节点在段内持续时长
  double get durationSeconds => endSeconds - startSeconds;

  /// 文案窗口结束时间
  double get displayUntilSeconds => displayAtSeconds + displayDurationSeconds;

  bool contains(double localSeconds) =>
      localSeconds >= startSeconds && localSeconds < endSeconds;

  factory SubsceneNode.fromJson(Map<String, dynamic> json, int index) {
    final start = (json['start'] as num?)?.toDouble() ?? 0.0;
    final end = (json['end'] as num?)?.toDouble() ?? start;
    final showAt = (json['showAt'] as num?)?.toDouble() ?? start + 2.0;
    return SubsceneNode(
      id: json['id'] as String? ?? 'n${index + 1}',
      title: json['title'] as String? ?? '',
      titleEn: json['titleEn'] as String?,
      subtitle: json['subtitle'] as String? ?? '',
      subtitleEn: json['subtitleEn'] as String?,
      startSeconds: start,
      endSeconds: end,
      displayAtSeconds: showAt,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': titleZh,
        'subtitle': subtitleZh,
        'start': startSeconds,
        'end': endSeconds,
        'showAt': displayAtSeconds,
      };

  /// 校验单个节点。返回问题列表（空 = 通过）。
  List<String> validate(double segmentDurationSeconds) {
    final issues = <String>[];
    if (id.trim().isEmpty) issues.add('子场景缺少 id');
    if (title.trim().isEmpty) issues.add('子场景 $id 缺少标题');
    if (endSeconds <= startSeconds) {
      issues.add('子场景 $id 时间范围无效：$startSeconds~$endSeconds');
    }
    if (startSeconds < 0 || endSeconds > segmentDurationSeconds + 1e-6) {
      issues.add(
        '子场景 $id 超出路段时长：$startSeconds~$endSeconds / $segmentDurationSeconds',
      );
    }
    if (displayAtSeconds < startSeconds || displayAtSeconds >= endSeconds) {
      issues.add(
        '子场景 $id 文案时间不在节点内：showAt=$displayAtSeconds',
      );
    }
    return issues;
  }
}

/// 当前应显示的文案帧
@immutable
class SubsceneDisplay {
  final SubsceneNode node;

  /// 节点在本段中的序号（从 0 开始）
  final int nodeIndex;

  /// 0~1 不透明度（已按淡入/停留/淡出计算）
  final double opacity;

  /// 自文案开始显示以来的段内秒数
  final double elapsedSeconds;

  const SubsceneDisplay({
    required this.node,
    required this.nodeIndex,
    required this.opacity,
    required this.elapsedSeconds,
  });
}

enum _NarrationPhase { pending, showing, fadingOut, done }

/// 子场景叙事状态机（纯 Dart，可单测）
///
/// 用法：播放页每帧调用 [update] 传入当前稳定路段、段内秒数与事件状态；
/// 需要中断时调用 [dismissCurrent]；重播同一段前调用 [reset]。
class SubsceneNarrator {
  /// 文案被事件打断时的让位淡出时长（秒）
  static const double eventFadeOutSeconds = 0.25;

  String? _segmentId;
  List<SubsceneNode> _nodes = const [];
  int _nodeIndex = -1;
  _NarrationPhase _phase = _NarrationPhase.done;

  /// 文案开始显示时的段内秒数
  double _shownAt = 0;

  /// 事件打断淡出开始时的段内秒数
  double _dismissAt = 0;
  double _dismissFromOpacity = 1;

  SubsceneDisplay? _lastDisplay;

  /// 最近一次返回的显示（用于调试/断言）
  SubsceneDisplay? get current => _lastDisplay;

  /// 当前是否有可显示的节点
  bool get hasNodes => _nodes.isNotEmpty;

  /// 重置全部状态（更换路段、重播同一段时调用）
  void reset() {
    _segmentId = null;
    _nodes = const [];
    _nodeIndex = -1;
    _phase = _NarrationPhase.done;
    _shownAt = 0;
    _dismissAt = 0;
    _dismissFromOpacity = 1;
    _lastDisplay = null;
  }

  /// 立即结束当前节点文案，之后同一节点不再补播
  ///
  /// 返回是否原本正在显示淡入/停留/淡出画面（供播放页决定是否 setState）。
  bool dismissCurrent() {
    final hadVisible = _lastDisplay != null;
    if (_nodeIndex >= 0 && _nodeIndex < _nodes.length) {
      // pending 也必须标为 done：退后台 / 打开列表期间错过的文案不补播
      if (_phase != _NarrationPhase.done) {
        _phase = _NarrationPhase.done;
      }
    }
    _lastDisplay = null;
    return hadVisible;
  }

  /// 每帧更新并返回当前应显示的文案帧；无文案时返回 null
  ///
  /// [segment] 当前稳定显示的路段
  /// [localSeconds] 该路段的段内播放时间
  /// [eventActive] 当前是否有隧道/进站/会车事件正在生效
  SubsceneDisplay? update({
    required SegmentLike segment,
    required double localSeconds,
    required bool eventActive,
  }) {
    var local = localSeconds.isFinite && localSeconds > 0 ? localSeconds : 0.0;
    if (_segmentId != segment.id) {
      _beginSegment(segment, local);
    }

    final idx = _indexAt(segment, local);
    if (idx < 0) {
      _nodeIndex = -1;
      _phase = _NarrationPhase.done;
      return _lastDisplay = null;
    }

    if (idx != _nodeIndex) {
      // 正常向前进入下一节点；倒退（重播/跳转但未 reset）也重新初始化
      _nodeIndex = idx;
      _phase = _NarrationPhase.pending;
      _initNode(_nodes[idx], local);
    }

    final node = _nodes[_nodeIndex];

    // 事件正在生效时：未出现的文案直接跳过，正在显示的短暂淡出让位
    if (_phase == _NarrationPhase.pending) {
      if (eventActive) {
        if (local >= node.displayAtSeconds || local < node.startSeconds) {
          _phase = _NarrationPhase.done;
        }
        return _lastDisplay = null;
      }
      if (local < node.displayAtSeconds) return _lastDisplay = null;
      if (local >= node.displayUntilSeconds) {
        _phase = _NarrationPhase.done;
        return _lastDisplay = null;
      }
      // 在窗口内开始显示：从透明度 0 淡入，不截断停留时长
      _phase = _NarrationPhase.showing;
      _shownAt = local;
    }

    if (_phase == _NarrationPhase.showing) {
      final elapsed = local - _shownAt;
      final opacity = _opacityAt(elapsed);
      if (eventActive && opacity > 0.001) {
        _phase = _NarrationPhase.fadingOut;
        _dismissAt = local;
        _dismissFromOpacity = opacity;
      } else {
        if (elapsed >= SubsceneNode.displayDurationSeconds) {
          _phase = _NarrationPhase.done;
          return _lastDisplay = null;
        }
        if (opacity <= 0.001) {
          return _lastDisplay = null;
        }
        return _lastDisplay = SubsceneDisplay(
          node: node,
          nodeIndex: _nodeIndex,
          opacity: opacity,
          elapsedSeconds: elapsed,
        );
      }
    }

    if (_phase == _NarrationPhase.fadingOut) {
      final e = local - _dismissAt;
      if (e >= eventFadeOutSeconds || e < 0) {
        _phase = _NarrationPhase.done;
        return _lastDisplay = null;
      }
      final t = (e / eventFadeOutSeconds).clamp(0.0, 1.0);
      final opacity = _dismissFromOpacity * (1 - _smooth(t));
      if (opacity <= 0.001) {
        _phase = _NarrationPhase.done;
        return _lastDisplay = null;
      }
      return _lastDisplay = SubsceneDisplay(
        node: node,
        nodeIndex: _nodeIndex,
        opacity: opacity,
        elapsedSeconds: local - _shownAt,
      );
    }

    return _lastDisplay = null;
  }

  void _beginSegment(SegmentLike segment, double local) {
    _segmentId = segment.id;
    _nodes = segment.subsceneNodes;
    _nodeIndex = -1;
    _phase = _NarrationPhase.done;
    _lastDisplay = null;
  }

  void _initNode(SubsceneNode node, double local) {
    if (local < node.displayAtSeconds) {
      _phase = _NarrationPhase.pending;
    } else if (local < node.displayUntilSeconds) {
      _phase = _NarrationPhase.pending;
    } else {
      _phase = _NarrationPhase.done;
    }
  }

  int _indexAt(SegmentLike segment, double local) {
    final nodes = segment.subsceneNodes;
    for (var i = 0; i < nodes.length; i++) {
      if (nodes[i].contains(local)) return i;
    }
    return -1;
  }

  static double _opacityAt(double elapsed) {
    if (elapsed <= 0) return 0;
    const fadeIn = SubsceneNode.fadeInSeconds;
    const hold = SubsceneNode.holdSeconds;
    const fadeOut = SubsceneNode.fadeOutSeconds;
    if (elapsed < fadeIn) return _smooth(elapsed / fadeIn);
    if (elapsed <= fadeIn + hold) return 1.0;
    if (elapsed < fadeIn + hold + fadeOut) {
      return 1.0 - _smooth((elapsed - fadeIn - hold) / fadeOut);
    }
    return 0.0;
  }

  static double _smooth(double t) {
    final x = t.clamp(0.0, 1.0);
    return x * x * (3 - 2 * x);
  }
}

/// 叙事状态机需要的路段视图（由 Segment 实现，避免循环依赖）
abstract class SegmentLike {
  String get id;
  List<SubsceneNode> get subsceneNodes;
}
