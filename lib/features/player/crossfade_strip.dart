// 哐当哐当 · 交叉淡化图带
//
// ⚠️ 解决一个根本性问题：**AI 独立生成的素材首尾必然割裂**
//
// 实测接缝差26~81（阈值 6），任何重新生成都无解——
// AI 每次生成都是独立构图，不存在"上一张的延续"。
//
// 本方案：不追求像素衔接，改用**运行时交叉淡化**
// 把硬接缝变成光线渐变，观感自然且性能开销低。

import 'package:flutter/material.dart';

import '../../core/engine/kinematics.dart';
import '../../core/journey/layer_role.dart';
import '../../core/journey/layer_spec.dart';

/// 图带渲染器
///
/// 每张素材左右各羽化 [feather]，接缝处形成交叉淡化。
///
/// ## 两个关键设计
///
/// **1. 首尾同图（[wrapFirst]）**
/// 图带按 `[f0..fn, f0]` 排列，循环回绕时末尾的 f0 与开头的 f0
/// **内容完全相同**，接缝天然无缝。若不这样做，循环点会出现跳变。
///
/// **2. 各层羽化宽度不同**
/// 底层（C 层）羽化最窄——它占画面主要面积，羽化了会透出上层内容；
/// 上层羽化较宽，接缝更柔和。经实测，全部层统一不羽化会导致
/// C 层硬接缝在屏幕中央形成一条可见亮带。
class CrossFadeStrip extends StatelessWidget {
  final LayerSpec layer;
  final double offset;      // 当前水平偏移（像素）
  final double viewportWidth;
  final double viewportHeight;

  /// 羽化比例（0 表示不羽化）
  final double feather;

  /// 是否在图带末尾追加首图（消除循环点接缝）
  final bool wrapFirst;

  const CrossFadeStrip({
    required this.layer,
    required this.offset,
    required this.viewportWidth,
    required this.viewportHeight,
    required this.feather,
    this.wrapFirst = true,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final loop = viewportWidth * kLoopMultiplier;

    // 每张素材按原始宽高比完整显示所需的宽度。
    // ⚠️ 不能用 loop / 素材数 均分——那会让 16:9 素材被 BoxFit.cover
    //    裁掉近一半，且各图只显示各自中段，构图割裂、中央出竖缝。
    final per = viewportHeight * kAssetAspect;

    // 需要多少个 slot 才能覆盖取景窗口 [0, loop + viewportWidth]
    final need = ((loop + viewportWidth) / per).ceil() + 1;

    // 素材序列：循环复用；末尾追加首图，使循环点内容相同 → 无缝
    final sequence = <String>[
      for (var i = 0; i < need; i++) layer.files[i % layer.files.length],
      layer.files.first,
    ];

    return Stack(
      clipBehavior: Clip.none,
      children: [
        for (var i = 0; i < sequence.length; i++)
          Positioned(
            left: -offset + i * per,
            top: 0,
            width: per,
            height: viewportHeight,
            child: _FeatheredImage(
              path: sequence[i],
              width: per,
              height: viewportHeight,
              feather: feather,
              decodeScale: layer.decodeScale,
              verticalBand: layer.effectiveBand,
            ),
          ),
      ],
    );
  }
}

/// 单张羽化图片
///
/// 羽化通过 [ShaderMask] 实现——两端渐变，中间实心。
class _FeatheredImage extends StatelessWidget {
  final String path;
  final double width;
  final double height;
  final double feather;
  final double decodeScale;

  /// 垂直贡献带 [top, bottom]（0~1）
  ///
  /// **为何需要**：四层素材各自都是完整画面（各有天空和地面）。
  /// 直接叠加时，上层会整块盖住下层——D 层的明亮天空会遮住
  /// A/B/C 层的天空，D 层的深色地面又会压暗 C 层的田野
  /// （实测下部亮度仅 22/255，而 C 层素材本身是 104）。
  ///
  /// 让每层只贡献自己那条垂直带，叠加后才构成正确的纵深：
  /// A 出天空远山、B 出丘陵、C 出田野、D 出前景剪影。
  final (double, double) verticalBand;

  const _FeatheredImage({
    required this.path,
    required this.width,
    required this.height,
    required this.feather,
    required this.decodeScale,
    this.verticalBand = (0.0, 1.0),
  });

  @override
  Widget build(BuildContext context) {
    final image = Image.asset(
      path,
      cacheWidth: (width * decodeScale).round(),
      cacheHeight: (height * decodeScale).round(),
      fit: BoxFit.cover,
      // 素材已按 16:9 制作，无需居中裁切偏移
      alignment: Alignment.center,
      filterQuality: FilterQuality.medium,
      excludeFromSemantics: true,
    );

    Widget result = SizedBox(width: width, height: height, child: image);

    // 垂直遮罩：本层只贡献 [top, bottom] 带，带外渐变为透明
    //
    // ⚠️ LinearGradient 要求 colors 与 stops **数量严格一致**，
    //    且 stops 必须递增。此前用 4 色配 6 stop 导致整层被遮成
    //    全透明（画面全黑）。故按边界情况分别构造，确保恒等长、恒递增。
    final (vt, vb) = verticalBand;
    if (vt > 0.001 && vb < 0.999) {
      // 上下都渐隐：透明 → 实心 → 透明
      result = ShaderMask(
        shaderCallback: (bounds) => LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: const [
            Colors.transparent,
            Colors.black,
            Colors.black,
            Colors.transparent,
          ],
          stops: [0.0, vt, vb, 1.0],
        ).createShader(bounds),
        blendMode: BlendMode.dstIn,
        child: result,
      );
    } else if (vt > 0.75) {
      // ⚠️ 「只取底部窄带」（vt > 0.75）用**陡峭渐隐**
      //
      // 线性渐隐（0 → vt）在中间高度仍有可观不透明度：
      // vt=0.92 时，画面 50% 处仍有约 45% 的实心度。
      // 若该层剪影本身很高（如 cp03 的经幡杆延伸到顶部 5%），
      // 就会切出一根贯穿半个画面的柱子，视差 2.4 下极快地掠过。
      //
      // 故改为：先在 [0, vt-0.15] 保持全透明，再在 0.15 区间内
      // 快速渐变到实心。高杆的上部因此被完全消除，只留底部暗带。
      final fadeStart = (vt - 0.15).clamp(0.0, 0.99);
      result = ShaderMask(
        shaderCallback: (bounds) => LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: const [
            Colors.transparent,
            Colors.transparent,
            Colors.black,
            Colors.black,
          ],
          stops: [0.0, fadeStart, vt, 1.0],
        ).createShader(bounds),
        blendMode: BlendMode.dstIn,
        child: result,
      );
    } else if (vt > 0.001) {
      // 仅顶部渐隐（本层从画面顶开始）
      result = ShaderMask(
        shaderCallback: (bounds) => LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: const [Colors.transparent, Colors.black, Colors.black],
          stops: [0.0, vt, 1.0],
        ).createShader(bounds),
        blendMode: BlendMode.dstIn,
        child: result,
      );
    } else if (vb < 0.999) {
      // 仅底部渐隐（本层延伸到画面底）
      result = ShaderMask(
        shaderCallback: (bounds) => LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: const [Colors.black, Colors.black, Colors.transparent],
          stops: [0.0, vb, 1.0],
        ).createShader(bounds),
        blendMode: BlendMode.dstIn,
        child: result,
      );
    }

    // 水平羽化：消除图带接缝硬边
    if (feather <= 0) {
      return result;
    }

    return ShaderMask(
      shaderCallback: (bounds) => LinearGradient(
        begin: Alignment.centerLeft,
        end: Alignment.centerRight,
        colors: const [Colors.transparent, Colors.black, Colors.black, Colors.transparent],
        // 羽化区不可过宽（>0.25 会让画面周期性明显变暗）
        stops: [0.0, feather, 1 - feather, 1.0],
      ).createShader(bounds),
      blendMode: BlendMode.dstIn,
      child: result,
    );
  }
}

/// 各层羽化配置
///
/// 实测依据（2026-10-16，iPhone 16 Pro 模拟器）：
/// 最初 C 层（底层）不羽化，导致其硬接缝在屏幕中央形成一条
/// 垂直亮带。改为**所有层都羽化**，底层用最窄宽度：
///
/// - C 层 0.10：最窄。它占画面主要面积，羽化区会透出 A/B/D 层
///   内容（各层 offset 不同，该处必有内容），不会出现黑条。
/// - A/B/D 层 0.18：较宽，接缝更柔和。
///
/// ⚠️ 羽化比例 > 0.25 会让画面周期性明显变暗，须控制在 0.2 以内。
/// ⚠️ 循环点接缝由首尾同图消除，不依赖羽化。
Map<LayerRole, double> defaultFeather() => const {
      LayerRole.skyline: 0.18,
      LayerRole.midground: 0.18,
      LayerRole.subject: 0.10,   // 最窄：底层，避免透出过多
      LayerRole.foreground: 0.18,
    };

/// 各层垂直贡献带 [top, bottom]（0~1）
///
/// **这是四层叠加不互相遮挡的关键。**
///
/// 四层素材各自都是完整画面。若不限制垂直范围，直接叠加时：
/// - D 层（近景）的明亮天空会盖住 A/B/C 层的天空
/// - D 层的深色地面又会压暗 C 层的田野
///   （实测：下部亮度仅 22/255，而 C 层素材本身平均 104）
///
/// 限定每层只贡献自己那条带后，四层叠加才构成正确纵深。
/// 取值依据各层素材的地平线实测位置（cp01：A≈33% B≈42% C≈50% D≈72%）。
///
/// ⚠️ 相邻层的带必须有重叠，否则重叠区会出现透明断层。
///
/// 注：默认值已迁移至 kinematics.dart 的 kDefaultBands（供 core 层共用），
///     此处保留以兼容；单段覆盖见 LayerSpec.band。
Map<LayerRole, (double, double)> defaultVerticalBand() => const {
      // 天空与远山：上方 75%，下方渐隐让位给 B 层丘陵
      LayerRole.skyline: (0.0, 0.75),
      // 丘陵河谷：中段，上下都渐隐
      LayerRole.midground: (0.28, 0.95),
      // 田野主体：中下段到底
      LayerRole.subject: (0.48, 1.0),
      // 近景剪影：只保留下方，上方渐隐（其天空会让位给上层）
      LayerRole.foreground: (0.62, 1.0),
    };