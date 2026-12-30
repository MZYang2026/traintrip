// 哐当哐当 · 线路

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;

import 'segment.dart';

/// 路段之间的过渡方式
enum TransitionType {
  /// 交叉淡化（默认）
  crossfade,

  /// 横向推入
  slide,
}

/// 过渡配置
@immutable
class TransitionSpec {
  final TransitionType type;
  final double durationSeconds;

  const TransitionSpec({
    this.type = TransitionType.crossfade,
    this.durationSeconds = 2.5,
  });

  factory TransitionSpec.fromJson(Map<String, dynamic>? json) {
    if (json == null) return const TransitionSpec();
    final type = switch (json['type'] as String?) {
      'slide' => TransitionType.slide,
      _ => TransitionType.crossfade,
    };
    return TransitionSpec(
      type: type,
      durationSeconds: (json['durationSeconds'] as num?)?.toDouble() ?? 2.5,
    );
  }
}

/// 一条线路（如"成都 → 拉萨"）
@immutable
class Journey {
  final String id; // "cd-lhasa"
  final String name; // "成都 → 拉萨"
  final String subtitle;

  /// 封面图（相对 assets/journeys/）
  final String coverImage;

  final List<Segment> segments;
  final TransitionSpec transition;

  const Journey({
    required this.id,
    required this.name,
    required this.subtitle,
    required this.coverImage,
    required this.isFree,
    required this.segments,
    required this.transition,
  });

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
      subtitle: json['subtitle'] as String? ?? '',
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
