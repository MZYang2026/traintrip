// 哐当哐当 · 主题
//
// G17-A：把 G16 方案里的色板 / 字号收敛为常量，页面层不再散落
// `Colors.white38`、`Colors.white24` 这类低对比度写法。

import 'package:flutter/material.dart';

/// G17 设计 token（色板）
///
/// ⚠️ 所有承载信息的文字都用不透明色，**不要再叠透明度**——
///    白字叠透明度在深色底上对比度会掉到 3:1 以下（见 G16 §1.1）。
class AppColors {
  const AppColors._();

  static const bg = Color(0xFF000000);
  static const surface = Color(0xFF1C1C1C);
  static const surface2 = Color(0xFF242424);

  /// 主文字（暖白）
  static const text1 = Color(0xFFF4EFE6);

  /// 副标题 / 描述 / 未看标签
  static const text2 = Color(0xFFC9C1B4);

  /// 元信息 / 分组标题 / 说明（最小字号 12）
  static const text3 = Color(0xFFA69D8F);

  /// 暖金：主行动、观看中、强调
  static const accent = Color(0xFFD9A96E);

  /// 金 14% 叠底（观看中胶囊、当前行底）
  static const accentSoft = Color(0x24D9A96E);
  static const accentBorder = Color(0x47D9A96E);
  static const accentBorderStrong = Color(0x73D9A96E);

  /// 青瓷绿：**仅**用于「已看完」
  static const done = Color(0xFF8FC3A6);
  static const doneSoft = Color(0x248FC3A6);
  static const doneTrack = Color(0x2E8FC3A6);

  /// 中性 6% 叠底（未看 / 未解锁胶囊）
  static const neutralSoft = Color(0x0FFFFFFF);

  /// 分隔线 / 边框
  static const line = Color(0x14FFFFFF);

  /// 当前路段行底（暖金偏棕的极暗色）
  static const currentRow = Color(0xFF211D17);
  static const currentCard = Color(0xFF1F1B15);

  /// 进度条轨道
  static const track = Color(0x1AFFFFFF);
}

/// G17 设计 token（字号）
///
/// 最小信息字号 12；11px 及以下不再承载信息。
class AppText {
  const AppText._();

  static const TextStyle routeTitle = TextStyle(
    fontSize: 23,
    fontWeight: FontWeight.w500,
    letterSpacing: 0.5,
    color: AppColors.text1,
    height: 1.2,
  );

  static const TextStyle routeTitleWide = TextStyle(
    fontSize: 30,
    fontWeight: FontWeight.w500,
    letterSpacing: 0.5,
    color: AppColors.text1,
    height: 1.2,
  );

  static const TextStyle routeSub = TextStyle(
    fontSize: 13,
    color: AppColors.text2,
    height: 1.35,
  );

  static const TextStyle meta = TextStyle(
    fontSize: 12,
    color: AppColors.text3,
    height: 1.3,
  );

  /// 金色眉题（「继续观看」「开始旅途」）
  static const TextStyle eyebrow = TextStyle(
    fontSize: 12,
    fontWeight: FontWeight.w600,
    letterSpacing: 1.5,
    color: AppColors.accent,
    height: 1.0,
  );

  static const TextStyle segmentName = TextStyle(
    fontSize: 14,
    fontWeight: FontWeight.w500,
    color: AppColors.text1,
    height: 1.25,
  );

  static const TextStyle segmentNameWide = TextStyle(
    fontSize: 16,
    fontWeight: FontWeight.w500,
    color: AppColors.text1,
    height: 1.25,
  );

  static const TextStyle sectionLabel = TextStyle(
    fontSize: 12,
    color: AppColors.text3,
    letterSpacing: 2,
    height: 1.0,
  );

  static const TextStyle cardTitle = TextStyle(
    fontSize: 14,
    color: AppColors.text1,
    height: 1.3,
  );

  static const TextStyle body = TextStyle(
    fontSize: 13,
    color: AppColors.text2,
    height: 1.35,
  );
}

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
