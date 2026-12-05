import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// 测验页的截屏 / 录屏保护。
///
/// Android：打开系统级 FLAG_SECURE，截屏和录屏都会失败，最近任务里也看不到画面。
/// iOS：系统不允许 App 阻止截屏，只能收到「用户刚刚截屏」的通知。
/// 网页版没有这个能力，直接跳过。
class ScreenGuard {
  ScreenGuard._();

  static const MethodChannel _channel = MethodChannel('qingjiaowei/screen');
  static final List<VoidCallback> _screenshotListeners = <VoidCallback>[];

  static Future<void> enable() async {
    if (kIsWeb) return;
    _channel.setMethodCallHandler(_handleNativeCall);
    try {
      await _channel.invokeMethod<void>('secure', true);
    } catch (_) {
      // 平台通道不可用时不影响答题，只是没有截屏保护
    }
  }

  static Future<void> disable() async {
    if (kIsWeb) return;
    try {
      await _channel.invokeMethod<void>('secure', false);
    } catch (_) {
      // 同上
    }
    _channel.setMethodCallHandler(null);
  }

  /// 收到截屏事件（目前 iOS 会上报）时回调，页面据此立刻锁定作答。
  static void addScreenshotListener(VoidCallback listener) {
    _screenshotListeners.add(listener);
  }

  static void removeScreenshotListener(VoidCallback listener) {
    _screenshotListeners.remove(listener);
  }

  static Future<dynamic> _handleNativeCall(MethodCall call) async {
    if (call.method == 'screenshot') {
      for (final VoidCallback listener
          in List<VoidCallback>.from(_screenshotListeners)) {
        listener();
      }
    }
    return null;
  }
}
