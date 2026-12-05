// 圣经页的离线数据 + 阅读页渲染测试（不联网）。

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:qingjiaowei/data/bible_books.dart';
import 'package:qingjiaowei/data/bible_repository.dart';
import 'package:qingjiaowei/pages/bible_reader_page.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('创世记经文能从本地资源读出来', () async {
    final List<List<String>> chapters = await BibleRepository.loadBook(1);

    expect(chapters, hasLength(50));
    expect(chapters.first, hasLength(31));
    expect(chapters.first.first, '起初神创造天地。');
    expect(bibleBooks, hasLength(66));
    expect(bibleBooks.first.name, '创世记');
    expect(bibleBooks.last.name, '启示录');
  });

  test('英文 WEB 经文和书名都能读', () async {
    final List<List<String>> chapters = await BibleRepository.loadBook(
      1,
      english: true,
    );

    expect(chapters, hasLength(50));
    expect(chapters.first, hasLength(31));
    expect(
      chapters.first.first,
      'In the beginning, God created the heavens and the earth.',
    );

    expect(bibleBooks.first.nameFor(false), '创世记');
    expect(bibleBooks.first.nameFor(true), 'Genesis');
    expect(bibleBooks.first.shortFor(true), 'Gen');
    expect(bibleBooks[18].nameFor(true), 'Psalms');
    expect(bibleBooks.last.nameFor(true), 'Revelation');

    final List<List<String>> revelation = await BibleRepository.loadBook(
      66,
      english: true,
    );
    expect(revelation, hasLength(22));
  });

  test('66 卷书都用标准简称，不是取名字首字', () {
    // 和合本通用的 66 卷简称；列出全部，避免以后改数据时把「撒上」写成「撒」
    const List<String> standard = <String>[
      '创',
      '出',
      '利',
      '民',
      '申',
      '书',
      '士',
      '得',
      '撒上',
      '撒下',
      '王上',
      '王下',
      '代上',
      '代下',
      '拉',
      '尼',
      '斯',
      '伯',
      '诗',
      '箴',
      '传',
      '歌',
      '赛',
      '耶',
      '哀',
      '结',
      '但',
      '何',
      '珥',
      '摩',
      '俄',
      '拿',
      '弥',
      '鸿',
      '哈',
      '番',
      '该',
      '亚',
      '玛',
      '太',
      '可',
      '路',
      '约',
      '徒',
      '罗',
      '林前',
      '林后',
      '加',
      '弗',
      '腓',
      '西',
      '帖前',
      '帖后',
      '提前',
      '提后',
      '多',
      '门',
      '来',
      '雅',
      '彼前',
      '彼后',
      '约一',
      '约二',
      '约三',
      '犹',
      '启',
    ];

    expect(standard, hasLength(66));
    expect(bibleBooks.map((BibleBook book) => book.short).toList(), standard);
    // 每卷一个专属简称，上/下卷、前/后书不能共用同一个字
    expect(
      bibleBooks.map((BibleBook book) => book.short).toSet(),
      hasLength(66),
    );

    expect(bibleBooks[8].short, '撒上');
    expect(bibleBooks[45].short, '林前');
    expect(bibleBooks[61].short, '约一');
  });

  testWidgets('读经页显示第一节并且能翻到下一章', (WidgetTester tester) async {
    // 这个用例检查中文界面，固定成中文，不受测试机语言影响
    tester.platformDispatcher.localeTestValue = const Locale('zh');
    addTearDown(tester.platformDispatcher.clearLocaleTestValue);
    // 资源读取是真实 I/O，在 runAsync 里给真实时间完成，再 pump 出画面。
    await tester.runAsync(() async {
      await tester.pumpWidget(
        MaterialApp(home: BibleReaderPage(book: bibleBooks.first, chapter: 1)),
      );
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await tester.pump();

    expect(find.text('创世记 1'), findsOneWidget);
    expect(find.text('起初神创造天地。'), findsOneWidget);
    expect(find.text('1 / 50'), findsOneWidget);

    await tester.tap(find.text('下一章'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.text('创世记 2'), findsOneWidget);
    expect(find.text('天地万物都造齐了。'), findsOneWidget);
  });

  testWidgets('英文界面读 WEB，书名、章号和按钮都是英文', (WidgetTester tester) async {
    tester.platformDispatcher.localeTestValue = const Locale('en');
    addTearDown(tester.platformDispatcher.clearLocaleTestValue);

    await tester.runAsync(() async {
      await tester.pumpWidget(
        MaterialApp(home: BibleReaderPage(book: bibleBooks.first, chapter: 1)),
      );
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await tester.pump();

    expect(find.text('Genesis 1'), findsOneWidget);
    expect(
      find.text('In the beginning, God created the heavens and the earth.'),
      findsOneWidget,
    );
    expect(find.text('Chapter 1'), findsOneWidget);
    expect(find.text('Next chapter'), findsOneWidget);

    await tester.tap(find.text('Next chapter'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.text('Genesis 2'), findsOneWidget);
    expect(
      find.text(
        'The heavens, the earth, and all their vast array were finished.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('长按经文出现复制、分享卡片和问小青', (WidgetTester tester) async {
    tester.platformDispatcher.localeTestValue = const Locale('zh');
    addTearDown(tester.platformDispatcher.clearLocaleTestValue);

    await tester.runAsync(() async {
      await tester.pumpWidget(
        MaterialApp(home: BibleReaderPage(book: bibleBooks.first, chapter: 1)),
      );
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await tester.pump();

    await tester.longPress(find.text('起初神创造天地。'));
    await tester.pumpAndSettle();

    expect(find.text('复制经文'), findsOneWidget);
    expect(find.text('分享经文卡片'), findsOneWidget);
    expect(find.text('问小青'), findsOneWidget);

    await tester.tap(find.text('分享经文卡片'));
    await tester.pumpAndSettle();

    expect(find.text('分享到其他 App'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
