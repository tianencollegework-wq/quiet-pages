import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// 城市捉迷藏：把「现在在哪一间房」记在本机。
///
/// 手机内存紧张时会把我们的进程杀掉（三星实测：拍照/切到相机就 signal 9），
/// 重开 App 是冷启动，房间、座位、任务全丢。记一份在本机，重开就能自己接回去。
class HideSession {
  const HideSession({
    required this.origin,
    required this.code,
    required this.name,
    required this.role,
    required this.at,
  });

  final String origin;
  final String code;
  final String name;
  final String role;
  final int at;

  static const String _key = 'qjw.hide.session';
  /// 超过这个时间就不用接了：房间本身 6 小时就回收了。
  static const Duration _ttl = Duration(hours: 5);

  static Future<void> save({
    required String origin,
    required String code,
    required String name,
    required String role,
  }) async {
    if (origin.isEmpty || code.isEmpty) return;
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _key,
        jsonEncode(<String, Object>{
          'origin': origin,
          'code': code,
          'name': name,
          'role': role,
          'at': DateTime.now().millisecondsSinceEpoch,
        }),
      );
    } catch (_) {
      // 存不下就算了，不影响当前这一局
    }
  }

  static Future<HideSession?> load() async {
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      final String? raw = prefs.getString(_key);
      if (raw == null || raw.isEmpty) return null;
      final Map<String, dynamic> map = jsonDecode(raw) as Map<String, dynamic>;
      final String origin = (map['origin'] ?? '').toString();
      final String code = (map['code'] ?? '').toString();
      final int at = (map['at'] as num?)?.toInt() ?? 0;
      if (origin.isEmpty || code.isEmpty) {
        await clear();
        return null;
      }
      if (DateTime.now().millisecondsSinceEpoch - at > _ttl.inMilliseconds) {
        await clear();
        return null;
      }
      return HideSession(
        origin: origin,
        code: code,
        name: (map['name'] ?? '').toString(),
        role: (map['role'] ?? 'stalker').toString(),
        at: at,
      );
    } catch (_) {
      return null;
    }
  }

  static Future<void> clear() async {
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      await prefs.remove(_key);
    } catch (_) {}
  }
}
