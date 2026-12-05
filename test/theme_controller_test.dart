import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qingjiaowei/data/theme_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await ThemeController.instance.reset();
  });

  test('没选过时跟随后台默认外观', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      'qjw.theme.remote': 'dark',
    });
    await ThemeController.instance.load();

    expect(ThemeController.instance.mode, ThemeMode.dark);
    expect(ThemeController.instance.hasLocalChoice, isFalse);
  });

  test('本机选过的外观优先于后台默认', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      'qjw.theme.remote': 'dark',
      'qjw.theme.mode': 'light',
    });
    await ThemeController.instance.load();

    expect(ThemeController.instance.mode, ThemeMode.light);
    expect(ThemeController.instance.hasLocalChoice, isTrue);

    // 后台后来改成深色，也不能覆盖这台手机已经选好的浅色
    await ThemeController.instance.applyRemoteDefault('dark');
    expect(ThemeController.instance.mode, ThemeMode.light);
  });

  test('手动选择会立即生效并记住', () async {
    await ThemeController.instance.load();
    await ThemeController.instance.choose(ThemeMode.dark);

    expect(ThemeController.instance.mode, ThemeMode.dark);
    expect(ThemeController.instance.hasLocalChoice, isTrue);

    final SharedPreferences prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('qjw.theme.mode'), 'dark');
  });
}
