import 'package:flutter_test/flutter_test.dart';
import 'package:qingjiaowei/data/bible_reference.dart';

void main() {
  test('中文简称、全名、范围都能解析', () {
    final BibleReference? short = BibleReference.parse('腓2:5');
    expect(short?.book.name, '腓立比书');
    expect(short?.chapter, 2);
    expect(short?.verse, 5);

    final BibleReference? full = BibleReference.parse('经文：腓立比书 2:1-11');
    expect(full?.book.id, 50);
    expect(full?.chapter, 2);
    expect(full?.verse, 1);

    final BibleReference? samuel = BibleReference.parse('撒母耳记上 3:10');
    expect(samuel?.book.name, '撒母耳记上');
    expect(samuel?.chapter, 3);
    expect(samuel?.verse, 10);
  });

  test('英文全名和简称都能解析', () {
    final BibleReference? john = BibleReference.parse('John 3:16');
    expect(john?.book.name, '约翰福音');
    expect(john?.chapter, 3);
    expect(john?.verse, 16);

    final BibleReference? corinthians = BibleReference.parse('1 Cor 13:4');
    expect(corinthians?.book.name, '哥林多前书');
    expect(corinthians?.chapter, 13);
    expect(corinthians?.verse, 4);
  });

  test('全角冒号、空格、章号都能处理', () {
    final BibleReference? psalm = BibleReference.parse('诗篇 23');
    expect(psalm?.book.name, '诗篇');
    expect(psalm?.chapter, 23);
    expect(psalm?.verse, isNull);

    final BibleReference? fullWidth = BibleReference.parse('约 3：16');
    expect(fullWidth?.book.name, '约翰福音');
    expect(fullWidth?.chapter, 3);
    expect(fullWidth?.verse, 16);
  });

  test('小青回答里的书名号和并列经文也能解析', () {
    final BibleReference? answer = BibleReference.parse(
      '主祷文记载在《马太福音》6:9-13；《路加福音》11:2-4 另有一个较短的版本。',
    );
    expect(answer?.book.name, '马太福音');
    expect(answer?.chapter, 6);
    expect(answer?.verse, 9);
  });

  test('普通文字和超出章数的引用不会误判', () {
    expect(BibleReference.parse('今天没有经文'), isNull);
    expect(BibleReference.parse('腓立比书 5:1'), isNull);
    expect(BibleReference.parse(''), isNull);
  });
}
