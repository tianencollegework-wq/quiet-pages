// 语言：默认跟随手机，设置里手动切换后覆盖系统语言。

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:qingjiaowei/app.dart';
import 'package:qingjiaowei/data/app_language.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  tearDown(() async {
    await AppLanguageController.instance.reset();
  });

  testWidgets('默认跟随系统：英文系统显示英文', (WidgetTester tester) async {
    tester.platformDispatcher.localeTestValue = const Locale('en');
    addTearDown(tester.platformDispatcher.clearLocaleTestValue);

    await tester.pumpWidget(const MaterialApp(home: AppShell()));
    await tester.pump();

    expect(find.text('Home'), findsOneWidget);
    expect(find.text('Content'), findsOneWidget);
    expect(find.text('Groups'), findsOneWidget);
    expect(find.text('Bible'), findsOneWidget);
    expect(find.text('首页'), findsNothing);
  });

  testWidgets('默认跟随系统：中文系统显示中文', (WidgetTester tester) async {
    tester.platformDispatcher.localeTestValue = const Locale('zh');
    addTearDown(tester.platformDispatcher.clearLocaleTestValue);

    await tester.pumpWidget(const MaterialApp(home: AppShell()));
    await tester.pump();

    expect(find.text('首页'), findsOneWidget);
    expect(find.text('圣经'), findsOneWidget);
  });

  testWidgets('设置里手动选英文后，中文系统也显示英文', (WidgetTester tester) async {
    tester.platformDispatcher.localeTestValue = const Locale('zh');
    addTearDown(tester.platformDispatcher.clearLocaleTestValue);

    await AppLanguageController.instance.choose(AppLanguage.en);

    await tester.pumpWidget(const MaterialApp(home: AppShell()));
    await tester.pump();

    expect(find.text('Home'), findsOneWidget);
    expect(find.text('Bible'), findsOneWidget);
    expect(find.text('首页'), findsNothing);
  });
}
