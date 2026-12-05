import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app_strings_en.dart';

/// App 语言：跟随手机系统 / 中文 / English。
///
/// 和外观一样只存在这台手机上，不上传后台；退出并清除数据时一起清掉。
enum AppLanguage { system, zh, en }

class AppLanguageController extends ChangeNotifier with WidgetsBindingObserver {
  AppLanguageController._();

  static final AppLanguageController instance = AppLanguageController._();

  static const String _localKey = 'qjw.language.mode';

  AppLanguage _preference = AppLanguage.system;
  bool _attached = false;

  AppLanguage get preference => _preference;

  /// 实际生效的语言。跟随系统时，只有系统语言是英文才用英文，其余都回中文。
  bool get isEnglish {
    switch (_preference) {
      case AppLanguage.en:
        return true;
      case AppLanguage.zh:
        return false;
      case AppLanguage.system:
        return _systemIsEnglish();
    }
  }

  /// 系统语言是不是英文。走 WidgetsBinding 是为了测试里改 locale 也能生效；
  /// 纯 Dart 环境（还没初始化 binding）就退回系统默认值。
  bool _systemIsEnglish() {
    Locale locale;
    try {
      locale = WidgetsBinding.instance.platformDispatcher.locale;
    } catch (_) {
      locale = PlatformDispatcher.instance.locale;
    }
    return locale.languageCode.toLowerCase() == 'en';
  }

  /// MaterialApp 用的 locale。跟随系统时也解析成具体语言，
  /// 这样自带组件（日期选择、返回提示）和 App 文案不会一个中一个英。
  Locale get locale => Locale(isEnglish ? 'en' : 'zh');

  /// 启动时先读出来，避免界面先中文再变英文。
  Future<void> load() async {
    _attach();
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      _preference = _parse(prefs.getString(_localKey));
    } catch (_) {
      _preference = AppLanguage.system;
    }
    notifyListeners();
  }

  Future<void> choose(AppLanguage language) async {
    if (_preference == language) return;
    _preference = language;
    notifyListeners();
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      await prefs.setString(_localKey, _raw(language));
    } catch (_) {
      // 记不住也不影响这次切换
    }
  }

  /// 退出并清除所有数据时回到跟随系统。
  Future<void> reset() async {
    _preference = AppLanguage.system;
    notifyListeners();
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      await prefs.remove(_localKey);
    } catch (_) {
      // 本地存储不可用也不影响界面
    }
  }

  void _attach() {
    if (_attached) return;
    _attached = true;
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeLocales(List<Locale>? locales) {
    if (_preference == AppLanguage.system) notifyListeners();
  }

  static AppLanguage _parse(String? raw) {
    switch (raw) {
      case 'zh':
        return AppLanguage.zh;
      case 'en':
        return AppLanguage.en;
      default:
        return AppLanguage.system;
    }
  }

  static String _raw(AppLanguage language) {
    switch (language) {
      case AppLanguage.zh:
        return 'zh';
      case AppLanguage.en:
        return 'en';
      case AppLanguage.system:
        return 'system';
    }
  }
}

/// 取当前语言的文案。中文原文就是 key；英文在 [appStringsEn] 里。
///
/// 动态句子（带变量）直接传英文：
/// `tr('共 $n 题', '$n questions')`
String tr(String zh, [String? en]) {
  if (!AppLanguageController.instance.isEnglish) return zh;
  return en ?? appStringsEn[zh] ?? zh;
}

/// 给日期、星期等用的语言判断，省得每处都写 controller。
bool get isEnglish => AppLanguageController.instance.isEnglish;
