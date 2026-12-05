import Flutter
import UIKit
import UserNotifications

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private var screenChannel: FlutterMethodChannel?
  private var screenshotObserver: NSObjectProtocol?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    // 本地通知的点击回调交给 flutter_local_notifications 处理
    UNUserNotificationCenter.current().delegate = self
    // iOS 不允许 App 阻止截屏，但截图发生时可以收到通知。
    // 收到后通知测验页，立刻锁定这次作答。
    screenshotObserver = NotificationCenter.default.addObserver(
      forName: UIApplication.userDidTakeScreenshotNotification,
      object: nil,
      queue: .main
    ) { [weak self] _ in
      self?.screenChannel?.invokeMethod("screenshot", arguments: nil)
    }
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)

    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "QjwScreenGuard") {
      let channel = FlutterMethodChannel(
        name: "qingjiaowei/screen",
        binaryMessenger: registrar.messenger()
      )
      channel.setMethodCallHandler { call, result in
        // 截屏没法在 iOS 上拦住，secure 只是让 Dart 那边知道调用完成了。
        if call.method == "secure" {
          result(nil)
        } else {
          result(FlutterMethodNotImplemented)
        }
      }
      screenChannel = channel
    }
  }
}
