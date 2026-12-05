import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// 接口结果的本地缓存。
///
/// 每次联网成功就把这一次的结果覆盖进来，所以缓存永远是「最近一次成功」的内容；
/// 断网时接口层读它顶上，页面不会整页变错误。
/// 键就是请求路径（含参数），超过上限按时间淘汰最旧的。
class ApiCache {
  ApiCache._();

  static const String _prefix = 'api.cache.1.';
  static const String _indexKey = 'api.cache.1.index';
  static const int _maxEntries = 120;

  /// 一条结果最多缓存这么大，太大就不占地方了
  static const int _maxBytes = 400 * 1024;

  static SharedPreferences? _prefs;
  static bool _opened = false;

  static Future<SharedPreferences?> _store() async {
    if (_opened) return _prefs;
    _opened = true;
    try {
      _prefs = await SharedPreferences.getInstance();
    } catch (_) {
      _prefs = null;
    }
    return _prefs;
  }

  /// 存一次成功的结果（同一个地址直接覆盖）。
  static Future<void> write(String key, Object? body) async {
    final SharedPreferences? prefs = await _store();
    if (prefs == null) return;
    try {
      final String raw = jsonEncode(body);
      if (raw.length > _maxBytes) return;
      await prefs.setString('$_prefix$key', raw);

      final List<List<Object>> index = _readIndex(prefs)
        ..removeWhere((List<Object> entry) => entry.isNotEmpty && entry[0] == key)
        ..removeWhere((List<Object> entry) => entry.isEmpty);
      index.add(<Object>[key, DateTime.now().millisecondsSinceEpoch]);
      while (index.length > _maxEntries) {
        final List<Object> dropped = index.removeAt(0);
        await prefs.remove('$_prefix${dropped[0]}');
      }
      await prefs.setString(_indexKey, jsonEncode(index));
    } catch (_) {
      // 缓存失败不影响正常显示
    }
  }

  /// 读缓存；没有就返回 null。
  static Future<Object?> read(String key) async {
    final SharedPreferences? prefs = await _store();
    if (prefs == null) return null;
    try {
      final String? raw = prefs.getString('$_prefix$key');
      if (raw == null) return null;
      return jsonDecode(raw);
    } catch (_) {
      return null;
    }
  }

  static List<List<Object>> _readIndex(SharedPreferences prefs) {
    final String? raw = prefs.getString(_indexKey);
    if (raw == null) return <List<Object>>[];
    try {
      final Object? decoded = jsonDecode(raw);
      if (decoded is! List) return <List<Object>>[];
      return decoded
          .whereType<List<dynamic>>()
          .map((List<dynamic> item) => item.cast<Object>())
          .toList();
    } catch (_) {
      return <List<Object>>[];
    }
  }
}
