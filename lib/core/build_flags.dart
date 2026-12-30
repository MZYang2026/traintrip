// 哐当哐当 · 编译期开关
//
// ⚠️ 为什么要"编译期"而不是运行时：
//    App Store 截屏必须用**不带调试面板**的界面，
//    但 Flutter 不支持在模拟器上做 release/profile 构建
//    （"Release mode is not supported for simulators"）。
//    所以这里用 dart-define 做开关：
//
//      flutter build ios --simulator --debug \
//        --dart-define=HIDE_DEBUG_PANEL=true
//
//    正式构建（release）不需要这个参数——那里 kDebugMode 本来就是 false。

import 'package:flutter/foundation.dart';

/// 隐藏调试面板（用于商店截屏 / 演示录像）
const bool kHideDebugPanel = bool.fromEnvironment('HIDE_DEBUG_PANEL');

/// 是否显示开发者调试面板
///
/// ⚠️ 正式包（release）里恒为 false——kDebugMode 由 Flutter SDK 提供，
///    定义为 `!kReleaseMode && !kProfileMode`。
bool get kShowDebugPanel => kDebugMode && !kHideDebugPanel;
