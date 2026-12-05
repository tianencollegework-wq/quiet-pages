import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'models.dart';

/// 开屏提醒的本机记录：一条提醒弹过几次、点没点过。
///
/// 只存在这台手机上，和语言、外观、阅读记录一样；「退出并清除所有数据」
/// 会连它一起清掉。换手机后重新开始弹，这是符合预期的。
class PopupState {
  PopupState._();

  static const String _key = 'qjw.popup.state';
  static const int _keep = 40;

  static Future<Map<String, Map<String, dynamic>>> _read() async {
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      final String? raw = prefs.getString(_key);
      if (raw == null || raw.isEmpty) return <String, Map<String, dynamic>>{};
      final Object? decoded = jsonDecode(raw);
      if (decoded is! Map) return <String, Map<String, dynamic>>{};
      final Map<String, Map<String, dynamic>> out =
          <String, Map<String, dynamic>>{};
      decoded.forEach((Object? key, Object? value) {
        if (value is Map) {
          out['$key'] = <String, dynamic>{
            for (final MapEntry<dynamic, dynamic> entry in value.entries)
              '${entry.key}': entry.value,
          };
        }
      });
      return out;
    } catch (_) {
      return <String, Map<String, dynamic>>{};
    }
  }

  static Future<void> _write(Map<String, Map<String, dynamic>> state) async {
    try {
      final List<MapEntry<String, Map<String, dynamic>>> entries =
          state.entries.toList()
            ..sort((MapEntry<String, Map<String, dynamic>> a,
                    MapEntry<String, Map<String, dynamic>> b) =>
                _at(b.value).compareTo(_at(a.value)));
      final Map<String, dynamic> trimmed = <String, dynamic>{
        for (final MapEntry<String, Map<String, dynamic>> entry
            in entries.take(_keep))
          entry.key: entry.value,
      };
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      await prefs.setString(_key, jsonEncode(trimmed));
    } catch (_) {
      // 记不住也不该挡住弹窗，最坏就是多弹一次
    }
  }

  static int _at(Map<String, dynamic> entry) {
    final Object? value = entry['at'];
    return value is int ? value : 0;
  }

  /// 这次打开 App 该不该弹。
  static Future<bool> shouldShow(AppPopup popup) async {
    final Map<String, dynamic>? entry = (await _read())['${popup.id}'];
    if (entry == null) return true;
    if (entry['clicked'] == true) return false;
    final Object? shown = entry['shown'];
    final int count = shown is int ? shown : 0;
    if (popup.maxShows > 0 && count >= popup.maxShows) return false;
    return true;
  }

  static Future<void> markShown(int id) async {
    final Map<String, Map<String, dynamic>> state = await _read();
    final Map<String, dynamic> entry =
        state['$id'] ?? <String, dynamic>{'shown': 0, 'clicked': false};
    final Object? shown = entry['shown'];
    entry['shown'] = (shown is int ? shown : 0) + 1;
    entry['at'] = DateTime.now().millisecondsSinceEpoch;
    state['$id'] = entry;
    await _write(state);
  }

  static Future<void> markClicked(int id) async {
    final Map<String, Map<String, dynamic>> state = await _read();
    final Map<String, dynamic> entry =
        state['$id'] ?? <String, dynamic>{'shown': 0, 'clicked': false};
    entry['clicked'] = true;
    entry['at'] = DateTime.now().millisecondsSinceEpoch;
    state['$id'] = entry;
    await _write(state);
  }
}
