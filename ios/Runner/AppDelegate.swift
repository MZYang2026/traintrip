import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    GeneratedPluginRegistrant.register(with: self)

    // 无障碍桥接：读取 iOS 的「减弱透明度」设置
    //
    // ⚠️ Flutter 的 MediaQueryData 只暴露 disableAnimations
    //   （对应 Reduce Motion），Reduce Transparency 是**独立设置**，
    //   必须走原生读取。缺失会让低视力用户面对毛玻璃底板而毫无缓解。
    if let controller = window?.rootViewController as? FlutterViewController {
      let channel = FlutterMethodChannel(
        name: "kuangdang/a11y",
        binaryMessenger: controller.binaryMessenger
      )
      channel.setMethodCallHandler { call, result in
        switch call.method {
        case "readReduceTransparency":
          result(UIAccessibility.isReduceTransparencyEnabled)
        case "readLowPowerMode":
          result(ProcessInfo.processInfo.isLowPowerModeEnabled)
        default:
          result(FlutterMethodNotImplemented)
        }
      }

      // 系统低电量模式（Low Power Mode）变化时主动推送给 Dart 侧，
      // 用于自动降画质（30fps / 关闭近景层 / 降低素材质量）。
      NotificationCenter.default.addObserver(
        forName: .NSProcessInfoPowerStateDidChange,
        object: nil,
        queue: .main
      ) { _ in
        channel.invokeMethod(
          "lowPowerModeChanged",
          arguments: ProcessInfo.processInfo.isLowPowerModeEnabled
        )
      }
    }

    // 屏幕常亮桥接：播放时禁止自动息屏，暂停/退后台/退出时恢复
    if let controller = window?.rootViewController as? FlutterViewController {
      let channel = FlutterMethodChannel(
        name: "kuangdang/wakelock",
        binaryMessenger: controller.binaryMessenger
      )
      channel.setMethodCallHandler { call, result in
        switch call.method {
        case "setEnabled":
          let enabled = (call.arguments as? Bool) ?? false
          DispatchQueue.main.async {
            UIApplication.shared.isIdleTimerDisabled = enabled
          }
          result(nil)
        default:
          result(FlutterMethodNotImplemented)
        }
      }
    }

    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }
}
