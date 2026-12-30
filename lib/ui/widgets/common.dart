// 哐当哐当 · 通用组件

import 'package:flutter/material.dart';

/// 接缝羽化遮罩
///
/// 作用：消除图带循环时的左右硬边。
///
/// 为何必需：四层素材是独立生成的，接缝处会看到明显的水平直线。
/// 两端各做 [feather] 比例的渐变，可让回绕发生在视觉上不可察觉处。
class SeamMask extends StatelessWidget {
  final Widget child;

  /// 羽化比例（建议 0.04，即两端各 4%）
  final double feather;

  const SeamMask({
    required this.child,
    this.feather = 0.04,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    return ShaderMask(
      shaderCallback: (bounds) => LinearGradient(
        begin: Alignment.centerLeft,
        end: Alignment.centerRight,
        colors: const [
          Colors.transparent,
          Colors.black,
          Colors.black,
          Colors.transparent,
        ],
        stops: [0.0, feather, 1 - feather, 1.0],
      ).createShader(bounds),
      blendMode: BlendMode.dstIn,
      child: child,
    );
  }
}

/// 车窗框
///
/// 强化"从车窗向外看"的框感。当前用纯装饰绘制，
/// 后续可替换为 assets/frames/ 中的真实素材。
class WindowFrame extends StatelessWidget {
  const WindowFrame({super.key});

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Stack(
        children: [
          // 上边框
          // 实测修正：原 alpha 0.85 过重，把远山与天空细节压死，
          // 横屏下顶部约 15% 高度失去层次。降至 0.55 保留车窗感但不吞细节。
          Align(
            alignment: Alignment.topCenter,
            child: Container(
              height: 28,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Colors.black.withValues(alpha: 0.55),
                    Colors.black.withValues(alpha: 0.0),
                  ],
                ),
              ),
            ),
          ),
          // 下边框
          Align(
            alignment: Alignment.bottomCenter,
            child: Container(
              height: 40,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.bottomCenter,
                  end: Alignment.topCenter,
                  colors: [
                    Colors.black.withValues(alpha: 0.65),
                    Colors.black.withValues(alpha: 0.0),
                  ],
                ),
              ),
            ),
          ),
          // 四角暗角，强化玻璃感
          // 实测修正：0x66(40%) 过重，降至 0x3D(24%)
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: RadialGradient(
                radius: 1.1,
                colors: [Colors.transparent, Color(0x3D000000)],
                stops: [0.7, 1.0],
              ),
            ),
            child: SizedBox.expand(),
          ),
        ],
      ),
    );
  }
}

/// 圆形按钮
class RoundButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback? onTap;

  /// 是否可用。禁用时保持可命中但不触发操作——否则点击会穿透到
  /// 背景手势，导致「点一下置灰的上一段/下一段，控件反而被隐藏」。
  final bool enabled;

  const RoundButton({
    required this.icon,
    required this.label,
    this.onTap,
    this.enabled = true,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final active = enabled && onTap != null;
    return Semantics(
      button: true,
      enabled: active,
      label: label,
      child: InkResponse(
        onTap: active ? onTap : () {},
        canRequestFocus: active,
        radius: 24,
        child: SizedBox(
          width: 48,
          height: 48,
          child: Icon(
            icon,
            color: active ? Colors.white : Colors.white24,
            size: 22,
          ),
        ),
      ),
    );
  }
}

/// 路段标签
class SegmentLabel extends StatelessWidget {
  final String name;

  /// 无障碍：为屏幕阅读器隐藏装饰性内容
  final bool decorative;

  const SegmentLabel({
    required this.name,
    this.decorative = false,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final label = Container(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 7),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.28),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        name,
        style: const TextStyle(
          color: Colors.white70,
          fontSize: 13,
          fontWeight: FontWeight.w400,
          letterSpacing: 1.5,
        ),
      ),
    );

    if (decorative) {
      return ExcludeSemantics(child: label);
    }
    return Semantics(label: '当前路段：$name', child: label);
  }
}