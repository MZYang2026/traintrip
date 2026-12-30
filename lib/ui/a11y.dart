// 哐当哐当 · 无障碍与画质管理
//
// ⚠️ 本模块解决一个此前被忽略的问题：
//   Flutter 的 `MediaQueryData` **只暴露 disableAnimations**
//   （对应 iOS 的 Reduce Motion /「减弱动态效果」），
//   但 iOS 还有一个**独立设置**——Reduce Transparency
//   （「减弱透明度」），Flutter 并没有对应 API，
//   必须走 Platform Channel 读取原生值。
//
// 此前 player_controls.dart 里写的是：
//     final reduceTransparency = media.disableAnimations;
// 这把「减弱透明度」错误地等同于「减弱动态效果」——
// 用户只开了透明度设置时，App 完全无响应。
//
// 本模块通过 iOS 原生桥接读取真实值，
// 并在非 iOS 平台回落到保守默认（视为开启透明度降低）。

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/engine/journey_engine.dart';

/// 无障碍与画质状态（InheritedWidget 下发）
class A11yConfig extends ChangeNotifier {
  /// 系统「减弱动态效果」——Flutter 原生支持
  bool _reduceMotion = false;

  /// 系统「减弱透明度」——需 Platform Channel（iOS 独有）
  bool _reduceTransparency = false;

  /// 后台省电（App 退到后台 / 被来电等中断时由播放页置位）
  bool _backgroundPowerSave = false;

  /// 系统低电量模式（iOS Low Power Mode，经原生桥接读取）
  ///
  /// ⚠️ G18 之前只有「后台省电」与设置页「强制省电」两条路径，
  ///    iOS 系统低电量模式不会触发降画质（规格中的 P0 缺口）。
  ///    这里与后台省电分开存，避免回前台时 setPowerSave(false)
  ///    把系统低电量状态一起清掉。
  bool _systemLowPowerMode = false;

  bool get reduceMotion => _reduceMotion;
  bool get reduceTransparency => _reduceTransparency;

  /// 省电模式（后台省电 OR 系统低电量模式，任一开启即生效）
  bool get powerSave => _backgroundPowerSave || _systemLowPowerMode;

  /// 系统低电量模式当前状态（供测试/诊断）
  bool get systemLowPowerMode => _systemLowPowerMode;

  /// 引擎是否应渲染近景层
  ///
  /// 减弱动态效果或省电模式时关闭。
  bool get shouldRenderForeground => !_reduceMotion && !powerSave;

  /// 引擎画质档位
  RenderQuality get quality =>
      powerSave ? RenderQuality.reduced : RenderQuality.full;

  Future<void> refresh({bool reduceMotion = false}) async {
    _reduceMotion = reduceMotion;
    final t = await PlatformBridge.readReduceTransparency();
    final lowPower = await PlatformBridge.readLowPowerMode();
    final transparencyChanged = t != _reduceTransparency;
    final lowPowerChanged = lowPower != _systemLowPowerMode;
    _reduceTransparency = t;
    _systemLowPowerMode = lowPower;
    if (transparencyChanged || lowPowerChanged) notifyListeners();
  }

  /// 后台省电开关：仅影响后台标记，不覆盖系统低电量状态
  void setPowerSave(bool v) {
    final before = powerSave;
    _backgroundPowerSave = v;
    if (powerSave != before) notifyListeners();
  }

  /// 系统低电量模式变化：与后台省电取或，任一开启即降级
  void setLowPowerMode(bool v) {
    final before = powerSave;
    _systemLowPowerMode = v;
    if (powerSave != before) notifyListeners();
  }

  /// 把状态应用到引擎
  void applyTo(JourneyEngine engine) {
    engine
      ..setVerticalMotionEnabled(!_reduceMotion)
      ..setQualityLevel(quality);
  }
}

/// 原生桥接
class PlatformBridge {
  static const _channel = MethodChannel('kuangdang/a11y');

  /// 读取 iOS 的 `UIAccessibility.isReduceTransparencyEnabled`
  ///
  /// ⚠️ 非 iOS 平台（Android/测试）回落到 `true`——
  /// 保守策略：宁可少用半透明，也别让低视力用户面对毛玻璃。
  static Future<bool> readReduceTransparency() async {
    if (defaultTargetPlatform != TargetPlatform.iOS) return true;
    try {
      return await _channel.invokeMethod<bool>('readReduceTransparency') ?? true;
    } on MissingPluginException {
      // 原生侧未注册（如热重载/单元测试）→ 保守默认
      debugPrint('⚠️ a11y channel 未就绪，reduceTransparency 回落到 true');
      return true;
    } on PlatformException catch (e) {
      debugPrint('⚠️ 读取 reduceTransparency 失败：${e.message}');
      return true;
    }
  }

  /// 读取 iOS 系统低电量模式 `ProcessInfo.processInfo.isLowPowerModeEnabled`
  ///
  /// 非 iOS / 原生未注册（测试）回落到 `false`。
  static Future<bool> readLowPowerMode() async {
    if (defaultTargetPlatform != TargetPlatform.iOS) return false;
    try {
      return await _channel.invokeMethod<bool>('readLowPowerMode') ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException catch (e) {
      debugPrint('⚠️ 读取 lowPowerMode 失败：${e.message}');
      return false;
    }
  }

  /// 监听原生推送的低电量模式变化（`lowPowerModeChanged`）
  static void observeLowPowerMode(ValueChanged<bool> onChanged) {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'lowPowerModeChanged') {
        onChanged(call.arguments == true);
      }
      return null;
    });
  }
}

/// 下发 [A11yConfig]
class A11yScope extends InheritedNotifier<A11yConfig> {
  const A11yScope({
    required A11yConfig config,
    required super.child,
    super.key,
  }) : super(notifier: config);

  static A11yConfig of(BuildContext context) {
    final scope =
        context.dependOnInheritedWidgetOfExactType<A11yScope>();
    assert(scope != null, 'A11yScope 缺失，请在 MaterialApp 内包裹');
    return scope!.notifier!;
  }
}
