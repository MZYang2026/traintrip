// 哐当哐当 · 单层规格

import 'package:flutter/foundation.dart';

import '../engine/kinematics.dart';
import 'layer_role.dart';

/// 单个图层的规格。
///
/// 运动学参数（速度、解码缩放、振幅、地平线比例）**不在此定义**，
/// 而是取自 `kinematics.dart` 的全局常量——这样可确保运行时参数
/// 与实测验证过的值一致，不会因清单配置漂移而破坏表现。
///
/// 清单 JSON 中若提供这些字段，仅用于**校验**（发现配置与代码不一致），
/// 不参与运行时计算。
class LayerSpec {
  final LayerRole role;

  /// 素材文件名（相对 `assets/lines/`），须符合
  /// `{线路ID}-{路段ID}-{层字母}_{序号}.jpg`
  final List<String> files;

  /// 清单中声明的视差系数（仅用于校验与文档）
  final double declaredParallax;

  /// 垂直贡献带 [top, bottom]（0~1，可空）
  ///
  /// ⚠️ 为什么需要**每段单独配置**：
  ///   全局默认带（crossfade_strip.dart 的 defaultVerticalBand）
  ///   对大多数素材适用，但个别素材的主体过高——
  ///   例如 cp03 康定的近景经幡杆延伸到画面顶部 5%，
  ///   按默认带 D(0.62,1.0) 取景会切出一根贯穿画面的粗黑柱，
  ///   视差 2.4 下极快地掠过，非常突兀。
  ///
  ///   此时可只取最底部（如 0.82–1.0），让剪影退为一条前景暗带。
  ///
  /// 为 null 时使用全局默认带。
  final (double, double)? band;

  LayerSpec({
    required this.role,
    required this.files,
    required this.declaredParallax,
    this.band,
  });

  /// 实际生效的垂直带（band 优先，否则用全局默认）
  (double, double) get effectiveBand => band ?? kDefaultBands[role]!;

  /// 运行时速度（px/s）——来自全局常量，不可配置
  double get baseSpeed => kBaseSpeeds[role]!;

  /// 运行时解码缩放——与视差成反比，不可配置
  double get decodeScale => kDecodeScale[role]!;

  /// 运行时垂直起伏振幅
  double get amplitude => kAmplitudes[role]!;

  /// 运行时地平线高度比例
  double get heightRatio => kHeightRatios[role]!;

  /// 拼接总宽（px）——用于校验图带是否足够长
  ///
  /// 图带须≥ 屏宽 × kLoopMultiplier，否则循环回绕会在屏内可见。
  /// 由引擎在素材加载后通过 [markStripWidth] 标注。
  ///
  /// 注：因含可变字段，本类不可标注 `@immutable`（Dart 限制）。
  double? _stripWidth;

  double? get stripWidth => _stripWidth;

  /// 标注拼接总宽（由引擎在素材加载后调用）
  void markStripWidth(double width) => _stripWidth = width;

  /// 校验本层规格。返回问题列表（空 = 通过）。
  List<String> validate() {
    final issues = <String>[];

    if (files.isEmpty) {
      issues.add('${role.label}：无素材文件');
      return issues;
    }

    // 每层至少 3 张，否则循环可察觉
    if (files.length < 3) {
      issues.add('${role.label}：仅 ${files.length} 张素材，建议至少 3~6 张');
    }

    // 文件命名规范：{线路}-{路段}-{层字母}_{序号}.jpg
    // ⚠️ 清单里写的是完整 asset 路径（assets/lines/...），
    //    规范只约束文件名本身——对 basename 校验，
    //    否则 `^` 撞上路径前缀永远不匹配（成都线同样会误报）。
    for (final f in files) {
      final base = f.split('/').last.toLowerCase();
      if (!RegExp(r'^[a-z]+-[a-z0-9]+-[a-d]_\d+\.(jpg|jpeg|heic|heif|png)$')
          .hasMatch(base)) {
        issues.add('${role.label}：文件名不符规范 → $f');
        break; // 只报首个，避免刷屏
      }
    }

    // 声明的视差系数应与代码常量接近（偏差 > 50% 视为配置漂移）
    final expected = role.parallax;
    if (expected > 0) {
      final drift = (declaredParallax - expected).abs() / expected;
      if (drift > 0.5) {
        issues.add('${role.label}：清单声明视差 $declaredParallax '
            '与代码常量 $expected 偏差 ${(drift * 100).round()}%');
      }
    }

    return issues;
  }

  @override
  bool operator ==(Object other) =>
      other is LayerSpec &&
      other.role == role &&
      listEquals(other.files, files);

  @override
  int get hashCode => Object.hash(role, Object.hashAll(files));

  @override
  String toString() => 'LayerSpec(${role.name}, ${files.length} 张)';
}
