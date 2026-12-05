import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// App 外观：这台手机的选择优先，没选过就按后台给小组设的默认值。
///
/// 存在本机 SharedPreferences 里，不上传后台；退出并清除数据时会一起清掉。
class ThemeController extends ChangeNotifier {
  ThemeController._();

  static final ThemeController instance = ThemeController._();

  static const String _localKey = 'qjw.theme.mode';
  static const String _remoteKey = 'qjw.theme.remote';

  ThemeMode _mode = ThemeMode.system;
  ThemeMode _remote = ThemeMode.system;
  bool _hasLocalChoice = false;

  ThemeMode get mode => _mode;

  /// 这台手机有没有自己选过；没选过时用小组默认值。
  bool get hasLocalChoice => _hasLocalChoice;

  ThemeMode get remoteDefault => _remote;

  /// 启动时先把本机选择读出来，避免 App 已经显示后才突然换色。
  Future<void> load() async {
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      _remote = _parse(prefs.getString(_remoteKey)) ?? ThemeMode.system;
      final String? local = prefs.getString(_localKey);
      if (local != null) {
        _mode = _parse(local) ?? ThemeMode.system;
        _hasLocalChoice = true;
      } else {
        _mode = _remote;
      }
    } catch (_) {
      _mode = ThemeMode.system;
    }
  }

  /// 设置页里手动选：立刻换色，并记住这台手机的选择。
  Future<void> choose(ThemeMode mode) async {
    _mode = mode;
    _hasLocalChoice = true;
    notifyListeners();
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      await prefs.setString(_localKey, _raw(mode));
    } catch (_) {
      // 记不住也不影响这次切换
    }
  }

  /// 后台改了小组默认外观：只影响还没在这台手机上单独选过的设备。
  Future<void> applyRemoteDefault(String? raw) async {
    final ThemeMode? next = _parse(raw);
    if (next == null) return;
    _remote = next;
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      await prefs.setString(_remoteKey, _raw(next));
    } catch (_) {
      // 网络成功但本地存储失败时，至少这次会话已经生效
    }
    if (_hasLocalChoice || _mode == next) return;
    _mode = next;
    notifyListeners();
  }

  /// 「退出并清除所有数据」时回到跟随系统，别把上一台设备的偏好留下。
  Future<void> reset() async {
    _mode = ThemeMode.system;
    _remote = ThemeMode.system;
    _hasLocalChoice = false;
    notifyListeners();
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      await prefs.remove(_localKey);
      await prefs.remove(_remoteKey);
    } catch (_) {
      // 本地存储不可用也不影响界面
    }
  }

  static ThemeMode? _parse(String? raw) {
    switch (raw) {
      case 'light':
        return ThemeMode.light;
      case 'dark':
        return ThemeMode.dark;
      case 'system':
        return ThemeMode.system;
      default:
        return null;
    }
  }

  static String _raw(ThemeMode mode) {
    switch (mode) {
      case ThemeMode.light:
        return 'light';
      case ThemeMode.dark:
        return 'dark';
      case ThemeMode.system:
        return 'system';
    }
  }
}
