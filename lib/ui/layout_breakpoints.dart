// 哐当哐当 · 响应式断点
//
// G17：宽屏（iPad 横屏）判定必须同时看宽和高——
// 大屏手机横屏（如 iPhone 16 Pro Max 约 956×440）宽度也超过 900，
// 但高度装不下 iPad 的两列网格，仍应走手机两栏布局。

import 'dart:ui' show Size;

const double kWideMinWidth = 900;
const double kWideMinHeight = 600;

bool isWideLayout(Size size) =>
    size.width >= kWideMinWidth && size.height >= kWideMinHeight;
