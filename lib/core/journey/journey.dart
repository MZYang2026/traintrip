// 哐当哐当 · 线路

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;

import '../i18n.dart';
import 'segment.dart';

/// 路段之间的过渡方式
enum TransitionType {
  /// 交叉淡化（默认）
  crossfade,

  /// 横向推入
  slide,
}

/// 单个边界的自动过渡类型（G8 分镜）
enum BoundaryTransitionKind {
  /// 默认交叉淡化
  crossfade,

  /// 隧道黑场（入隧 / 短黑 / 出隧）
  tunnel,

  /// 雨雾遮罩
  rainFog,

  /// 云层雾幕
  mistVeil,
}

/// 单个路段边界的过渡配置
///
/// 结构：进入 in → 完全遮挡 hold（换景发生在此段内）→ 退出 fadeOut。
/// 缺省时总时长 = in + hold + fadeOut；仅有总时长时也可正常工作。
@immutable
class BoundaryTransitionSpec {
  final String from;
  final String to;
  final BoundaryTransitionKind kind;
  final double durationSeconds;
  final double inSeconds;
  final double holdSeconds;
  final double outSeconds;

  const BoundaryTransitionSpec({
    required this.from,
    required this.to,
    this.kind = BoundaryTransitionKind.crossfade,
    this.durationSeconds = 4.0,
    this.inSeconds = 1.4,
    this.holdSeconds = 1.0,
    this.outSeconds = 1.6,
  });

  static BoundaryTransitionKind _parseKind(String? raw) =>
      switch (raw) {
        'tunnel' => BoundaryTransitionKind.tunnel,
        'rainFog' => BoundaryTransitionKind.rainFog,
        'mistVeil' => BoundaryTransitionKind.mistVeil,
        _ => BoundaryTransitionKind.crossfade,
      };

  factory BoundaryTransitionSpec.fromJson(Map<String, dynamic> json) {
    final rawIn = (json['in'] as num?)?.toDouble();
    final rawHold = (json['hold'] as num?)?.toDouble();
    final rawOut = (json['fadeOut'] as num?)?.toDouble();
    final inS = rawIn ?? 1.4;
    final holdS = rawHold ?? 1.0;
    final outS = rawOut ?? 1.6;
    final totalRaw = (json['durationSeconds'] as num?)?.toDouble();
    final total = totalRaw != null && totalRaw > 0
        ? totalRaw
        : (inS + holdS + outS);
    return BoundaryTransitionSpec(
      from: json['from'] as String? ?? '',
      to: json['to'] as String? ?? '',
      kind: _parseKind(json['type'] as String?),
      durationSeconds: total,
      inSeconds: inS,
      holdSeconds: holdS,
      outSeconds: outS,
    );
  }
}

/// 过渡配置
@immutable
class TransitionSpec {
  final TransitionType type;

  /// 自动换段的默认时长（无边界配置时使用）
  final double durationSeconds;

  /// 手动跳段（上一段/下一段/路段列表）时长
  final double manualDurationSeconds;

  /// 减弱动态效果下的自动过渡时长（直接交叉淡化）
  final double reduceMotionDurationSeconds;

  /// 减弱动态效果下的手动跳段时长
  final double manualReduceMotionDurationSeconds;

  /// 各边界的自动过渡配置
  final List<BoundaryTransitionSpec> boundaries;

  const TransitionSpec({
    this.type = TransitionType.crossfade,
    this.durationSeconds = 2.5,
    this.manualDurationSeconds = 0.7,
    this.reduceMotionDurationSeconds = 1.0,
    this.manualReduceMotionDurationSeconds = 0.35,
    this.boundaries = const [],
  });

  factory TransitionSpec.fromJson(Map<String, dynamic>? json) {
    if (json == null) return const TransitionSpec();
    final type = switch (json['type'] as String?) {
      'slide' => TransitionType.slide,
      _ => TransitionType.crossfade,
    };
    final rawBoundaries = json['boundaries'];
    final boundaries = <BoundaryTransitionSpec>[];
    if (rawBoundaries is List) {
      for (final item in rawBoundaries) {
        if (item is Map<String, dynamic>) {
          boundaries.add(BoundaryTransitionSpec.fromJson(item));
        }
      }
    }
    return TransitionSpec(
      type: type,
      durationSeconds: (json['durationSeconds'] as num?)?.toDouble() ?? 2.5,
      manualDurationSeconds:
          (json['manualDurationSeconds'] as num?)?.toDouble() ?? 0.7,
      reduceMotionDurationSeconds:
          (json['reduceMotionDurationSeconds'] as num?)?.toDouble() ?? 1.0,
      manualReduceMotionDurationSeconds:
          (json['manualReduceMotionDurationSeconds'] as num?)?.toDouble() ??
              0.35,
      boundaries: List.unmodifiable(boundaries),
    );
  }

  /// 查找 from → to 的边界配置（不支持反向/跨段匹配）
  BoundaryTransitionSpec? boundaryFor(String fromId, String toId) {
    for (final b in boundaries) {
      if (b.from == fromId && b.to == toId) return b;
    }
    return null;
  }

  /// 自动过渡时长（无边界配置时回退到 [durationSeconds]）
  double autoDurationFor(String fromId, String toId) =>
      boundaryFor(fromId, toId)?.durationSeconds ?? durationSeconds;

  /// 自动过渡类型（无边界配置时为 crossfade）
  BoundaryTransitionKind kindFor(String fromId, String toId) =>
      boundaryFor(fromId, toId)?.kind ?? BoundaryTransitionKind.crossfade;
}

/// 一条线路（如"成都 → 拉萨"）
@immutable
class Journey {
  final String id;

  /// 中文名称（清单 `name`，语言回退基准）
  final String nameZh;

  /// 英文名称（清单 `nameEn`，缺省回退中文）
  final String? nameEn;

  final String subtitleZh;
  final String? subtitleEn;

  /// 封面图（相对 assets/journeys/）
  final String coverImage;

  final List<Segment> segments;
  final TransitionSpec transition;

  const Journey({
    required this.id,
    required String name,
    this.nameEn,
    required String subtitle,
    this.subtitleEn,
    required this.coverImage,
    required this.isFree,
    required this.segments,
    required this.transition,
  })  : nameZh = name,
        subtitleZh = subtitle;

  /// 按当前语言取名称（S.isEn 且有英文名时用英文，否则中文）
  String get name =>
      S.isEn && nameEn != null && nameEn!.isNotEmpty ? nameEn! : nameZh;

  String get subtitle => S.isEn && subtitleEn != null && subtitleEn!.isNotEmpty
      ? subtitleEn!
      : subtitleZh;

  /// 是否免费线路
  ///
  /// ⚠️ **第一条线路必须免费**——否则 App 装上后完全无法使用，
  ///    没有任何可观赏的内容。新用户没有付费意愿前也要能看。
  ///
  /// 清单里用 `"free": true` 声明，缺省视为**免费**
  /// （宁可少收钱，也不能让人打开就是锁）。
  final bool isFree;

  /// 预计总时长（分钟）——**由各路段自动求和**
  ///
  /// ⚠️ 清单里的 `estimatedMinutes` 字段**已不再使用**。
  ///    它是冗余数据：一旦增删路段就必然与实际脱节。
  ///    实测：加入 4 个新路段后它仍停在 8，而实际总长是 51 分钟，
  ///    列表页因此显示「5 个路段 · 8 分钟」这种明显错误的信息。
  ///
  ///    改为从路段求和后，任何增删都不会再失配。
  int get estimatedMinutes =>
      segments.fold(0, (sum, seg) => sum + seg.durationMinutes);

  /// 校验整条线路。返回问题列表（空 = 通过）。
  List<String> validate() {
    final issues = <String>[];

    if (id.isEmpty) issues.add('线路缺少 id');
    if (segments.isEmpty) {
      issues.add('线路 $id 无任何路段');
      return issues;
    }

    // 路段 ID 不应重复
    final segIds = <String>{};
    for (final s in segments) {
      if (!segIds.add(s.id)) {
        issues.add('线路 $id 中路段 id 重复：${s.id}');
      }
      issues.addAll(s.validate());
    }

    return issues;
  }

  // ─────────── 解析 ───────────

  factory Journey.fromJson(Map<String, dynamic> json) {
    final segs = (json['segments'] as List?)
            ?.whereType<Map<String, dynamic>>()
            .map(Segment.fromJson)
            .toList() ??
        const <Segment>[];

    return Journey(
      id: json['id'] as String? ?? '',
      name: json['name'] as String? ?? '',
      nameEn: json['nameEn'] as String?,
      subtitle: json['subtitle'] as String? ?? '',
      subtitleEn: json['subtitleEn'] as String?,
      coverImage: json['coverImage'] as String? ?? '',
      // ⚠️ 缺省为免费——见 isFree 的说明
      isFree: json['free'] as bool? ?? true,
      segments: segs,
      transition: TransitionSpec.fromJson(
        json['transitions'] as Map<String, dynamic>?,
      ),
    );
  }

  /// 从 JSON 字符串解析
  factory Journey.decode(String source) {
    final data = jsonDecode(source);
    if (data is! Map<String, dynamic>) {
      throw const FormatException('线路 JSON 根节点须为对象');
    }
    return Journey.fromJson(data);
  }

  /// 从 assets 加载
  ///
  /// [path] 相对 `assets/journeys/`，如 `cd-lhasa.json`
  static Future<Journey> load(String path) async {
    final raw = await rootBundle.loadString('assets/journeys/$path');
    return Journey.decode(raw);
  }

  /// 批量加载。单个失败不影响其余（返回仅含成功项的列表）。
  static Future<List<Journey>> loadAll(List<String> paths) async {
    final results = <Journey>[];
    for (final p in paths) {
      try {
        results.add(await load(p));
      } catch (e) {
        debugPrint('⚠️ 线路加载失败 $p：$e');
      }
    }
    return results;
  }

  @override
  String toString() => 'Journey($id, $name, ${segments.length} 段)';
}
