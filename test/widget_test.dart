// 基础的界面冒烟测试：主界面能起来，四个 Tab 都在。
// 连接门禁需要系统安全存储，这里直接测主界面，不碰真实存储。

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:qingjiaowei/app.dart';

void main() {
  testWidgets('四个 Tab 都在', (WidgetTester tester) async {
    // 这个用例检查中文界面，固定成中文，不受测试机语言影响
    tester.platformDispatcher.localeTestValue = const Locale('zh');
    addTearDown(tester.platformDispatcher.clearLocaleTestValue);
    await tester.pumpWidget(const MaterialApp(home: AppShell()));
    await tester.pump();

    expect(find.text('首页'), findsOneWidget);
    expect(find.text('内容'), findsOneWidget);
    expect(find.text('小组'), findsOneWidget);
    expect(find.text('圣经'), findsOneWidget);

    // 切到圣经：书卷列表是打包在 App 里的本地数据，不涉及网络
    await tester.tap(find.text('圣经'));
    await tester.pumpAndSettle();
    expect(find.text('旧约'), findsOneWidget);
    expect(find.text('新约'), findsOneWidget);
    expect(find.text('创世记'), findsOneWidget);
  });
}
