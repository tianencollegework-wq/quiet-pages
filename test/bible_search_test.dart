// 圣经全文搜索 + 跳转到具体节的测试（不联网）。

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:qingjiaowei/data/bible_books.dart';
import 'package:qingjiaowei/data/bible_question.dart';
import 'package:qingjiaowei/data/bible_search.dart';
import 'package:qingjiaowei/pages/bible_reader_page.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('口语问经文出处时提取引文，普通搜索不受影响', () {
    const String phrase =
        '你给我搜一下那啥很经典的，你要专心仰赖耶和华那是几章几节来着';

    expect(isScriptureLocationQuestion(phrase), isTrue);
    expect(scriptureQuoteFromQuestion(phrase), '你要专心仰赖耶和华');
    expect(isScriptureLocationQuestion('搜索 恩典'), isFalse);
    expect(scriptureQuoteFromQuestion('搜索 恩典'), isNull);
  });

  test('提取的引文能在本地圣经里找到箴言 3:5', () async {
    final String? quote = scriptureQuoteFromQuestion(
      '你给我搜一下那啥很经典的，你要专心仰赖耶和华那是几章几节来着',
    );
    expect(quote, isNotNull);

    final BibleSearchResults results = await BibleSearch.search(
      quote!,
      english: false,
    );
    expect(results.hits, isNotEmpty);
    expect(results.hits.first.book.id, 20);
    expect(results.hits.first.chapter, 3);
    expect(results.hits.first.verse, 5);
  });

  test('中文关键词能搜到具体节', () async {
    final BibleSearchResults results = await BibleSearch.search(
      '起初神',
      english: false,
    );

    expect(results.total, greaterThanOrEqualTo(1));
    expect(results.hits.first.book.id, 1);
    expect(results.hits.first.chapter, 1);
    expect(results.hits.first.verse, 1);
    expect(results.hits.first.reference(false), '创世记 1:1');
    expect(results.hits.first.text, contains('起初神创造天地'));
  });

  test('结果限制数量，同时保留总命中数', () async {
    final BibleSearchResults results = await BibleSearch.search(
      '神',
      english: false,
      limit: 5,
    );

    expect(results.hits, hasLength(5));
    expect(results.total, greaterThan(5));
    expect(results.hasMore, isTrue);
  });

  test('可以按旧约/新约筛选', () async {
    final BibleSearchResults all = await BibleSearch.search(
      '神',
      english: false,
      limit: 5,
    );
    final BibleSearchResults oldTestament = await BibleSearch.search(
      '神',
      english: false,
      testament: 'old',
      limit: 5,
    );
    final BibleSearchResults newTestament = await BibleSearch.search(
      '神',
      english: false,
      testament: 'new',
      limit: 5,
    );

    expect(oldTestament.hits, isNotEmpty);
    expect(
      oldTestament.hits.map((BibleVerseHit hit) => hit.book.testament),
      everyElement('old'),
    );
    expect(newTestament.hits, isNotEmpty);
    expect(
      newTestament.hits.map((BibleVerseHit hit) => hit.book.testament),
      everyElement('new'),
    );
    expect(oldTestament.total + newTestament.total, all.total);
  });

  test('可以按书卷筛选', () async {
    final BibleSearchResults psalms = await BibleSearch.search(
      '神',
      english: false,
      bookId: 19,
      limit: 5,
    );

    expect(psalms.hits, isNotEmpty);
    expect(
      psalms.hits.map((BibleVerseHit hit) => hit.book.id),
      everyElement(19),
    );
    expect(psalms.hits.first.reference(false), startsWith('诗篇 '));
  });

  test('书卷与约不一致或书卷不存在时返回空结果', () async {
    final BibleSearchResults wrongTestament = await BibleSearch.search(
      '神',
      english: false,
      testament: 'new',
      bookId: 1,
    );
    final BibleSearchResults missingBook = await BibleSearch.search(
      '神',
      english: false,
      bookId: 999,
    );
    final BibleSearchResults unknownTestament = await BibleSearch.search(
      '神',
      english: false,
      testament: 'unknown',
    );

    expect(wrongTestament.isEmpty, isTrue);
    expect(missingBook.isEmpty, isTrue);
    expect(unknownTestament.isEmpty, isTrue);
  });

  test('英文搜索不区分大小写', () async {
    final BibleSearchResults results = await BibleSearch.search(
      'IN THE BEGINNING',
      english: true,
    );

    expect(results.hits, isNotEmpty);
    expect(results.hits.first.book.id, 1);
    expect(results.hits.first.chapter, 1);
    expect(results.hits.first.verse, 1);
    expect(results.hits.first.reference(true), 'Genesis 1:1');
  });

  test('空关键词直接返回空结果', () async {
    final BibleSearchResults results = await BibleSearch.search(
      '   ',
      english: false,
    );

    expect(results.isEmpty, isTrue);
    expect(results.total, 0);
  });

  testWidgets('带节号打开读经页会滚到目标节', (WidgetTester tester) async {
    tester.platformDispatcher.localeTestValue = const Locale('zh');
    addTearDown(tester.platformDispatcher.clearLocaleTestValue);

    await tester.runAsync(() async {
      await tester.pumpWidget(
        MaterialApp(
          home: BibleReaderPage(book: bibleBooks.first, chapter: 1, verse: 27),
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    final ScrollableState scrollable = tester.state<ScrollableState>(
      find.byType(Scrollable).first,
    );
    expect(scrollable.position.pixels, greaterThan(0));
    expect(find.text('神就照着自己的形像造人，乃是照着他的形像造男造女。'), findsOneWidget);
  });
}
