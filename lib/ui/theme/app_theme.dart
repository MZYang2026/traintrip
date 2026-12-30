// 哐当哐当 · 主题

import 'package:flutter/material.dart';

class AppTheme {
  const AppTheme._();

  /// 暗色为主——车窗外的风景需要暗色衬托
  static ThemeData dark() {
    final base = ThemeData.dark(useMaterial3: true);
    return base.copyWith(
      scaffoldBackgroundColor: Colors.black,
      colorScheme: base.colorScheme.copyWith(
        surface: const Color(0xFF141414),
        primary: const Color(0xFFD9A96E), // 暖金，取自黄昏色调
        onSurface: Colors.white,
      ),
      textTheme: base.textTheme.apply(
        bodyColor: Colors.white,
        displayColor: Colors.white,
      ),
    );
  }

  /// 控制栏底色（毛玻璃或实色，由无障碍设置决定）
  static Color controlBarBackground({required bool reduceTransparency}) {
    return reduceTransparency
        ? const Color(0xFF1A1A1A)
        : Colors.white.withValues(alpha: 0.10);
  }

  /// 路段标签底色
  static Color segmentLabelBackground() => Colors.black.withValues(alpha: 0.28);

  /// 画面暗角（模拟车窗玻璃边缘）
  static LinearGradient get vignette => const LinearGradient(
        begin: Alignment.center,
        end: Alignment.center,
        colors: [Colors.transparent, Colors.transparent],
        stops: [0.0, 1.0],
      );
}