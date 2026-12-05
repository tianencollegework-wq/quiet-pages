import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:qingjiaowei/app.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('iPad shell renders', (WidgetTester tester) async {
    tester.platformDispatcher.localeTestValue = const Locale('zh');
    addTearDown(tester.platformDispatcher.clearLocaleTestValue);

    await tester.pumpWidget(
      const MaterialApp(debugShowCheckedModeBanner: false, home: AppShell()),
    );
    await tester.pump(const Duration(seconds: 2));

    expect(find.text('首页'), findsOneWidget);
    expect(find.text('内容'), findsOneWidget);
    expect(find.text('小组'), findsOneWidget);
    expect(find.text('圣经'), findsOneWidget);

    // Keep the shell on screen so the workflow can capture the simulator.
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(seconds: 45));
    });
  });
}
