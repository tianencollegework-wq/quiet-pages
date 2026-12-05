import 'package:shared_preferences/shared_preferences.dart';

/// 小青使用第三方模型的本机同意记录。
///
/// 只存在这台设备上，不上传服务器；版本号变化后会重新询问。
class AiConsent {
  static const int version = 1;
  static const String _key = 'xiaoqing_ai_consent_version';
  static const String _introKey = 'xiaoqing_ai_intro_version';

  static Future<bool> has() async {
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      return (prefs.getInt(_key) ?? 0) >= version;
    } catch (_) {
      return false;
    }
  }

  static Future<void> grant() async {
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      await prefs.setInt(_key, version);
    } catch (_) {
      // 存不进去只影响下次是否再次询问，不阻止本次使用。
    }
  }

  static Future<void> revoke() async {
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      await prefs.remove(_key);
    } catch (_) {
      // 读不到时按未同意处理，下次仍会询问。
    }
  }

  /// 是否已经看过第一次发送时的工作方式选择。
  static Future<bool> introSeen() async {
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      return (prefs.getInt(_introKey) ?? 0) >= version;
    } catch (_) {
      return false;
    }
  }

  static Future<void> markIntroSeen() async {
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      await prefs.setInt(_introKey, version);
    } catch (_) {
      // 下次再问一次即可，不影响本次使用。
    }
  }
}
