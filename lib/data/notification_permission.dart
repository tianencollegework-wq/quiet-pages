import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Android 13+ 的通知权限。
///
/// 音频在后台播放时靠通知栏 / 锁屏控制，所以第一次真正开始播放前申请一次。
/// iOS 的锁屏播放控制不需要通知权限，不在这里打扰用户。
class NotificationPermission {
  NotificationPermission._();

  static const MethodChannel _channel = MethodChannel(
    'qingjiaowei/notifications',
  );

  static bool? _granted;

  static Future<bool> ensure() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return true;
    // 只在已授权时走缓存：用户去系统设置里打开权限后，不用重启 App 也能恢复通知。
    if (_granted == true) return true;
    try {
      final bool granted =
          await _channel.invokeMethod<bool>('ensurePermission') ?? false;
      _granted = granted;
      return granted;
    } catch (_) {
      _granted = false;
      return false;
    }
  }
}
