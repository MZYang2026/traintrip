// 哐当哐当 · 屏幕常亮桥接
//
// 播放时禁止系统自动息屏；暂停、退到后台或退出播放时恢复系统默认息屏策略。
//
// 为什么不用第三方包：
//   · 需求只有一个布尔开关，原生两行代码即可；
//   · 少一个依赖，包体和审核面都更小。
//
// 原生实现：
//   · iOS：UIApplication.shared.isIdleTimerDisabled
//   · Android：WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

class KeepAwake {
  static const _channel = MethodChannel('kuangdang/wakelock');

  /// 当前已请求的状态（去重，避免重复跨平台调用）
  static bool _enabled = false;

  @visibleForTesting
  static bool get enabled => _enabled;

  @visibleForTesting
  static void resetForTest() => _enabled = false;

  /// 请求开启或关闭屏幕常亮
  ///
  /// 桥接不可用（测试环境/通道未注册）时静默降级，绝不打断播放。
  static Future<void> setEnabled(bool enabled) async {
    if (_enabled == enabled) return;
    _enabled = enabled;
    try {
      await _channel.invokeMethod<void>('setEnabled', enabled);
    } on MissingPluginException {
      debugPrint('⚠️ wakelock 通道未就绪，跳过屏幕常亮');
    } on PlatformException catch (e) {
      debugPrint('⚠️ wakelock 调用失败：${e.message}');
    }
  }
}
