// 哐当哐当 · 运动学常量
//
// ⚠️ 本文件是 4 层视差参数的**唯一真源**，所有数值经 W1 原型实测验证。
// 实现时不得改动，否则会破坏已验证的运动学表现。
//
// 验证判据（详见《技术规格说明书.md》2.4）：
//   · A/D 速度比须≥ 40×        → 实测 82.5×
//   · A 层循环周期须 ≥ 120s      → 实测 122s
//   · D 层 1× 屏宽/秒须 ≤ 2.0   → 实测 1.69

import '../journey/layer_role.dart';

/// 图带长度 = 屏宽 × 此系数
///
/// 循环周期 T = 图带长度 / 速度。系数越大，循环越不易被察觉重复。
///
/// 为何 2.5 而非 1.5：
///   初版用 1.5 时A 层循环周期仅 42 秒，雪山每 42 秒重复一次，
///   长时间观看必然察觉。压低速度会让远景显得死板，
///   故加长图带（1.5→2.5）而非降速（14→8 px/s），循环提升至 122 秒。
const double kLoopMultiplier = 2.5;

/// 素材宽高比（16:9）
///
/// **这是图带宽度的计算依据，不是装饰常量。**
///
/// 每张素材在图带中占据的宽度必须 = 屏高 × 此比例，
/// 才能让 16:9 的素材**完整显示**而不被裁切。
///
/// 实测教训（2026-10-16）：初版用 `per = 图带长 / 素材数` 均分，
/// 5 张素材时每张仅 364pt，而 16:9 完整显示需 715pt——
/// `BoxFit.cover` 把每张图左右各裁掉约 49%，
/// 且不同图显示的是各自中段，构图必然割裂，屏幕中央出现竖直接缝。
const double kAssetAspect = 16 / 9;

/// 各层绝对速度（px/s，基准屏宽 390pt）
///
/// 这是运行时实际使用的值。清单 JSON 中的 parallax 字段仅用于文档与校验，
/// 运行时以本表为准，避免配置漂移。
const Map<LayerRole, double> kBaseSpeeds = {
  LayerRole.skyline: 8.0, // 循环周期 122s
  LayerRole.midground: 66.0, // 循环周期 14.8s
  LayerRole.subject: 220.0, // 循环周期 4.4s
  LayerRole.foreground: 660.0, // 循环周期 1.5s
};

/// 解码缩放——**与视差系数成反比**
///
/// 远景层几乎静止在屏幕上，每一像素都会被长时间注视 → 需高清；
/// 近景层掠过极快，人眼来不及分辨细节 → 低清即可（高清反而失真）。
///
/// 这条原则决定了包体大小：若按统一高分辨率铺满所有层，
/// 单路段素材会膨胀约 3 倍。
const Map<LayerRole, double> kDecodeScale = {
  LayerRole.skyline: 1.00,
  LayerRole.midground: 0.75,
  LayerRole.subject: 0.75,
  LayerRole.foreground: 0.35,
};

/// 各层垂直起伏振幅（像素）
///
/// 长时间匀速观看容易催眠，加入各层独立相位的轻微起伏可缓解。
/// 近景振幅最大——因为它本来就该"晃动"。
const Map<LayerRole, double> kAmplitudes = {
  LayerRole.skyline: 3.0,
  LayerRole.midground: 8.0,
  LayerRole.subject: 14.0,
  LayerRole.foreground: 22.0,
};

/// 各层地平线高度比例（占画面高度）
///
/// 用于裁切对齐：四层地平线须严格对齐，否则叠加时出现"错层"。
/// 检��脚本实测 cp01 试构图跨层差53%，须在成品阶段按此裁切。
const Map<LayerRole, double> kHeightRatios = {
  LayerRole.skyline: 0.33,
  LayerRole.midground: 0.40,
  LayerRole.subject: 0.45,
  LayerRole.foreground: 0.70,
};

/// 图层绘制顺序（自远及近）
///
/// 渲染管线不可调换：视差层 → 车窗框 → 特效 → UI
const List<LayerRole> kDrawOrder = [
  LayerRole.skyline,
  LayerRole.midground,
  LayerRole.subject,
  LayerRole.foreground,
];

// ─────────────────── 校验判据 ───────────────────

/// 校验判据阈值
class KinematicsAssert {
  const KinematicsAssert._();

  /// A/D 速度比下限（低于此值会产生"贴纸滑动"感）
  static const double minSkylineToForegroundRatio = 40.0;

  /// A 层循环周期下限（秒，低于此值远景重复感明显）
  static const double minSkylineLoopSeconds = 120.0;

  /// D 层每秒掠过屏宽上限（超出则产生"跳切感"）
  static const double maxForegroundScreensPerSecond = 2.0;

  /// 全局速度倍率范围
  static const double minSpeedMultiplier = 0.5;
  static const double maxSpeedMultiplier = 3.0;

  /// 基准屏宽（用于把 px/s 换算为屏宽/秒）
  static const double referenceViewportWidth = 390.0;
}

// ─────────────────── 派生计算 ───────────────────

/// 某图层的循环周期（秒）
///
/// T = 图带长度 / 速度 = (屏宽 × kLoopMultiplier) / 速度
double loopSeconds(LayerRole role, double viewportWidth) {
  final loop = viewportWidth * kLoopMultiplier;
  return loop / kBaseSpeeds[role]!;
}

/// 某图层每秒掠过多少个屏宽
///
/// ≤ 2.0 为宜，超出则观感上出现跳切。
double screensPerSecond(LayerRole role, double viewportWidth, {double speedMultiplier = 1.0}) {
  return kBaseSpeeds[role]! * speedMultiplier / viewportWidth;
}

/// 完整运动学自检。返回不通过的项（空列表 = 全部通过）。
///
/// 在 debug 模式或单测中调用，用于确认参数未被误改。
List<String> validateKinematics({double viewportWidth = KinematicsAssert.referenceViewportWidth}) {
  final issues = <String>[];

  // 判据 1：A/D 速度比
  final ratio = kBaseSpeeds[LayerRole.foreground]! / kBaseSpeeds[LayerRole.skyline]!;
  if (ratio < KinematicsAssert.minSkylineToForegroundRatio) {
    issues.add('A/D 速度比 ${ratio.toStringAsFixed(1)}× '
        '< ${KinematicsAssert.minSkylineToForegroundRatio}×');
  }

  // 判据 2：A 层循环周期
  final aLoop = loopSeconds(LayerRole.skyline, viewportWidth);
  if (aLoop < KinematicsAssert.minSkylineLoopSeconds) {
    issues.add('A 层循环周期 ${aLoop.toStringAsFixed(0)}s '
        '< ${KinematicsAssert.minSkylineLoopSeconds}s');
  }

  // 判据 3：D 层屏宽/秒（1× 速度下）
  final dScreens = screensPerSecond(LayerRole.foreground, viewportWidth);
  if (dScreens > KinematicsAssert.maxForegroundScreensPerSecond) {
    issues.add('D 层 ${dScreens.toStringAsFixed(2)} 屏宽/秒 '
        '> ${KinematicsAssert.maxForegroundScreensPerSecond}');
  }

  // 判据 4：速度自远及近严格递增
  for (var i = 1; i < kDrawOrder.length; i++) {
    final prev = kBaseSpeeds[kDrawOrder[i - 1]]!;
    final cur = kBaseSpeeds[kDrawOrder[i]]!;
    if (cur <= prev) {
      issues.add('速度未严格递增：${kDrawOrder[i - 1].name}=$prev → ${kDrawOrder[i].name}=$cur');
    }
  }

  // 判据 5：解码缩放与视差成反比（自远及近不递增）
  for (var i = 1; i < kDrawOrder.length; i++) {
    final prev = kDecodeScale[kDrawOrder[i - 1]]!;
    final cur = kDecodeScale[kDrawOrder[i]]!;
    if (cur > prev) {
      issues.add('解码缩放应自远及近不递增：'
          '${kDrawOrder[i - 1].name}=$prev → ${kDrawOrder[i].name}=$cur');
    }
  }

  return issues;
}


/// 各层默认垂直贡献带 [top, bottom]（0~1）
///
/// ⚠️ 四层素材各自都是完整画面（各有天空和地面）。
///    直接叠加时，上层会整块盖住下层——D 层的明亮天空会遮住
///    A/B/C 层的天空，D 层的深色地面又会压暗 C 层的田野。
///
///    让每层只贡献自己那条垂直带，叠加后才构成正确的纵深：
///    A 出天空远山、B 出丘陵、C 出田野、D 出前景剪影。
///
/// ⚠️ 相邻层的带必须有重叠，否则重叠区会出现透明断层。
///
/// 单段可在清单里用 `band: [top, bottom]` 覆盖。
const Map<LayerRole, (double, double)> kDefaultBands = {
  // 天空与远山：上方 75%，下方渐隐让位给 B 层丘陵
  LayerRole.skyline: (0.00, 0.75),
  // 丘陵河谷：中段，上下都渐隐
  LayerRole.midground: (0.28, 0.95),
  // 田野主体：中下段到底
  LayerRole.subject: (0.48, 1.00),
  // 近景剪影：只保留下方，上方渐隐（其天空会让位给上层）
  LayerRole.foreground: (0.62, 1.00),
};
