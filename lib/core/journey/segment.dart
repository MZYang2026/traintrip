// 哐当哐当 · 路段

import 'package:flutter/foundation.dart';

import '../engine/kinematics.dart';
import '../fx/journey_event.dart';
import '../i18n.dart';
import 'layer_role.dart';
import 'layer_spec.dart';
import 'subscene.dart';

/// 一个路段（如"成都平原"）。
///
/// 每段包含完整 4 层。段与段之间由播放器做交叉淡化过渡。
@immutable
class Segment implements SegmentLike {
  @override
  final String id; // "cp01"

  /// 中文名称（清单 `name`，语言回退基准）
  final String nameZh;

  /// 英文名称（清单 `nameEn`，缺省回退中文）
  final String? nameEn;

  /// 中文解说文案（可选，v2.x 启用）
  final String? narrationZh;

  /// 英文解说文案（缺省回退中文）
  final String? narrationEn;

  /// 建议播放时长（分钟）——仅作参考，实际播放按引擎推进
  final int durationMinutes;

  /// 本段速度倍率。用于进站减速、出站加速等变化
  /// （1.0 = 基准速度）
  final double baseSpeed;

  /// 四层规格，键为图层角色
  final Map<LayerRole, LayerSpec> layers;

  /// 旅途事件（隧道 / 进站 / 会车）
  ///
  /// 按时间轴编排而非随机触发——循环播放时形成熟悉感，
  /// 且可与地理对应（高原多隧道，平原多会车）。
  final List<JourneyEvent> events;

  /// 子场景节点（G13 / G14）：每段 3 个地貌节点，仅用于文案与路线进度
  ///
  /// 缺省为空（兼容旧线路与测试）；不改动事件时间。
  final List<SubsceneNode> subscenes;

  @override
  List<SubsceneNode> get subsceneNodes => subscenes;

  /// 按当前语言取名称
  String get name =>
      S.isEn && nameEn != null && nameEn!.isNotEmpty ? nameEn! : nameZh;

  /// 按当前语言取解说文案
  String? get narration => S.isEn &&
          narrationEn != null &&
          narrationEn!.isNotEmpty
      ? narrationEn
      : narrationZh;

  const Segment({
    required this.id,
    required String name,
    this.nameEn,
    String? narration,
    this.narrationEn,
    required this.durationMinutes,
    required this.baseSpeed,
    required this.layers,
    this.events = const [],
    this.subscenes = const [],
  })  : nameZh = name,
        narrationZh = narration;

  /// 路段总时长（秒）——事件时间轴的基准
  double get durationSeconds => durationMinutes * 60.0;

  /// 按绘制顺序取图层（自远及近）
  List<LayerSpec> get orderedLayers => kDrawOrder
      .map((r) => layers[r])
      .whereType<LayerSpec>()
      .toList(growable: false);

  /// 四层是否齐全
  bool get isComplete => kDrawOrder.every(layers.containsKey);

  /// 指定段内秒数所处的子场景节点下标（无节点或越界返回 -1）
  int subsceneIndexAt(double localSeconds) {
    for (var i = 0; i < subscenes.length; i++) {
      if (subscenes[i].contains(localSeconds)) return i;
    }
    return -1;
  }

  /// 指定段内秒数所处的子场景节点（无则返回 null）
  SubsceneNode? subsceneAt(double localSeconds) {
    final i = subsceneIndexAt(localSeconds);
    return i >= 0 ? subscenes[i] : null;
  }

  /// 校验本段。返回问题列表（空 = 通过）。
  List<String> validate() {
    final issues = <String>[];

    // 四层完整性——缺层会在运行时暴露为明显穿帮
    for (final role in kDrawOrder) {
      if (!layers.containsKey(role)) {
        issues.add('路段 $id 缺少 ${role.label}');
      }
    }

    // 逐层校验
    for (final role in kDrawOrder) {
      final spec = layers[role];
      if (spec != null) {
        issues.addAll(spec.validate());
      }
    }

    if (baseSpeed <= 0) {
      issues.add('路段 $id 的 baseSpeed 须为正数，当前 $baseSpeed');
    }

    // 事件校验：位置越界或过渡过长会破坏观感
    for (final e in events) {
      issues.addAll(e.validate().map((s) => '路段 $id 事件：$s'));
    }

    // 子场景节点校验：时间范围为段内时间，按顺序首尾相接且覆盖整段
    for (var i = 0; i < subscenes.length; i++) {
      issues.addAll(
        subscenes[i].validate(durationSeconds).map((s) => '路段 $id：$s'),
      );
      if (i == 0 && (subscenes[i].startSeconds - 0).abs() > 1e-6) {
        issues.add('路段 $id 子场景须从 0 秒开始');
      }
      if (i > 0 &&
          (subscenes[i].startSeconds - subscenes[i - 1].endSeconds).abs() >
              1e-6) {
        issues.add('路段 $id 子场景 #$i 与上一节点不连续');
      }
    }
    if (subscenes.isNotEmpty &&
        (subscenes.last.endSeconds - durationSeconds).abs() > 1e-6) {
      issues.add('路段 $id 子场景须覆盖到路段末尾');
    }

    // 事件重叠检测：两个事件中心过近会导致效果叠加失真
    for (var i = 0; i < events.length; i++) {
      for (var j = i + 1; j < events.length; j++) {
        final gap = ((events[i].atFraction - events[j].atFraction).abs() *
                durationSeconds) -
            (events[i].durationSeconds + events[j].durationSeconds) / 2;
        if (gap < 0) {
          issues.add(
            '路段 $id 事件 #$i 与 #$j 时间重叠 '
            '${(-gap).toStringAsFixed(1)}s（建议间隔 ≥ 3s，否则效果叠加失真）',
          );
        }
      }
    }

    return issues;
  }

  factory Segment.fromJson(Map<String, dynamic> json) {
    final id = json['id'] as String? ?? '';
    final name = json['name'] as String? ?? '';

    final rawLayers = json['layers'] as Map<String, dynamic>? ?? const {};
    final layers = <LayerRole, LayerSpec>{};

    rawLayers.forEach((key, value) {
      final LayerRole role;
      try {
        role = LayerRoleX.fromKey(key);
      } on ArgumentError {
        return; // 忽略未知层，保持向前兼容
      }
      if (value is! Map<String, dynamic>) return;
      final files = (value['files'] as List?)?.cast<String>() ?? const [];
      final parallax = (value['parallax'] as num?)?.toDouble() ?? role.parallax;

      // 可选：本段该层的垂直带覆盖
      (double, double)? band;
      final rawBand = value['band'];
      if (rawBand is List && rawBand.length == 2) {
        final t = (rawBand[0] as num?)?.toDouble();
        final b = (rawBand[1] as num?)?.toDouble();
        if (t != null && b != null && t >= 0 && b <= 1 && t < b) {
          band = (t, b);
        }
      }

      layers[role] = LayerSpec(
        role: role,
        files: files,
        declaredParallax: parallax,
        band: band,
      );
    });

    return Segment(
      id: id,
      name: name,
      nameEn: json['nameEn'] as String?,
      narration: json['narration'] as String?,
      narrationEn: json['narrationEn'] as String?,
      durationMinutes: (json['durationMinutes'] as num?)?.toInt() ?? 10,
      baseSpeed: (json['baseSpeed'] as num?)?.toDouble() ?? 1.0,
      layers: layers,
      events: ((json['events'] as List?) ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(JourneyEvent.decode)
          .toList(growable: false),
      subscenes: ((json['subscenes'] as List?) ?? const [])
          .whereType<Map<String, dynamic>>()
          .toList(growable: false)
          .asMap()
          .entries
          .map((e) => SubsceneNode.fromJson(e.value, e.key))
          .toList(growable: false),
    );
  }

  @override
  String toString() =>
      'Segment($id, $name, ${layers.length} 层, ${durationMinutes}min, '
      '${events.length} 事件)';
}
