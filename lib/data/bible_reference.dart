import 'bible_books.dart';

/// 一条可以跳转的经文引用，例如「腓立比书 2:5」。
class BibleReference {
  const BibleReference({
    required this.book,
    required this.chapter,
    this.verse,
  });

  final BibleBook book;
  final int chapter;
  final int? verse;

  String label(bool english) {
    final String name = book.nameFor(english);
    return verse == null ? '$name $chapter' : '$name $chapter:$verse';
  }

  /// 从一段文字里找第一条能识别的经文。
  /// 支持「腓2:5」「腓立比书 2:1-11」「John 3:16」「1 Cor 13:4」等写法。
  static BibleReference? parse(String raw) {
    final String text = _normalize(raw);
    if (text.isEmpty) return null;

    // 一段回答里可能同时引用马太和路加；按出现位置取第一处，
    // 不能按书卷表顺序取，否则会打开主经文后面的补充经文。
    BibleReference? best;
    int bestStart = 1 << 30;
    int bestLength = 0;

    for (final _BookName name in _bookNames()) {
      int start = text.indexOf(name.key);
      while (start >= 0) {
        // 单字/双字简称（「书」「腓」）不能是另一个书卷名的一部分。
        if (name.key.length <= 2 &&
            start > 0 &&
            _isCjk(text.codeUnitAt(start - 1))) {
          start = text.indexOf(name.key, start + 1);
          continue;
        }
        final String after = text.substring(start + name.key.length);
        final RegExpMatch? match = RegExp(
          r'^[:\-()（）第章.]*(\d{1,3})(?:\s*[:.]\s*(\d{1,3}))?',
        ).firstMatch(after);
        if (match != null) {
          final BibleReference? candidate = _checked(
            name.book,
            match.group(1)!,
            match.group(2),
          );
          if (candidate != null &&
              (start < bestStart ||
                  (start == bestStart && name.key.length > bestLength))) {
            best = candidate;
            bestStart = start;
            bestLength = name.key.length;
          }
        }
        start = text.indexOf(name.key, start + 1);
      }
    }
    return best;
  }

  /// 常见“有名字的经文段落”，不是书卷名，但用户会说“打开主祷文”。
  /// 只收录能确定到书卷/章/节的条目；信经不是圣经章节，不放进这里。
  static const Map<String, List<int>> _namedReferences = <String, List<int>>{
    '主祷文': <int>[40, 6, 9],
    '主导文': <int>[40, 6, 9],
    '天主经': <int>[40, 6, 9],
    '八福': <int>[40, 5, 3],
    '登山宝训': <int>[40, 5, 1],
    '十条诫命': <int>[2, 20, 1],
    '十诫': <int>[2, 20, 1],
    '摩西十诫': <int>[2, 20, 1],
    '爱的篇章': <int>[46, 13, 1],
    '爱的真谛': <int>[46, 13, 1],
  };

  /// 从“打开主祷文”这类说法里认出常见段落；不认识就返回 null。
  static BibleReference? parseNamed(String raw) {
    final String text = _normalize(_stripFillers(raw));
    if (text.isEmpty) return null;
    final List<String> keys = _namedReferences.keys.toList()
      ..sort((String a, String b) => b.length.compareTo(a.length));
    for (final String key in keys) {
      if (!text.contains(_normalize(key))) continue;
      final List<int> value = _namedReferences[key]!;
      for (final BibleBook book in bibleBooks) {
        if (book.id == value[0] && value.length >= 3) {
          return BibleReference(
            book: book,
            chapter: value[1],
            verse: value[2],
          );
        }
      }
    }
    return null;
  }

  /// 口语/语音输入：容忍语气词、重复改口、中文数字和“张/姐”这类同音错字。
  /// 例：「帮我打开，呃，以弗所书一张 呃，我想想啊 一章一节」→ 以弗所书 1:1
  static BibleReference? parseSpoken(String raw) {
    String text = _stripFillers(raw);
    text = text
        .replaceAll('张', '章')
        .replaceAll('帐', '章')
        .replaceAll('掌', '章')
        .replaceAll('丈', '章')
        .replaceAll('仗', '章')
        .replaceAll('姐', '节')
        .replaceAll('杰', '节')
        .replaceAll('截', '节');
    text = _normalize(text);
    if (text.isEmpty) return null;

    // 找出句子里所有书名；长名字先记，短名字落进长名字里的就不算。
    final List<(int, _BookName)> hits = <(int, _BookName)>[];
    for (final _BookName name in _bookNames()) {
      int start = text.indexOf(name.key);
      while (start >= 0) {
        // 单字简称（「书」「得」）跟在“这/那/本”后面时是普通词，
        // 但“打开弗1:1”里的“弗”要能认出来。
        if (name.key.length == 1 &&
            start > 0 &&
            '这那本该此每各'.contains(text[start - 1])) {
          start = text.indexOf(name.key, start + 1);
          continue;
        }
        final int end = start + name.key.length;
        bool covered = false;
        for (final (int, _BookName) hit in hits) {
          final int hitEnd = hit.$1 + hit.$2.key.length;
          if (start < hitEnd && end > hit.$1) {
            covered = true;
            break;
          }
        }
        if (!covered) hits.add((start, name));
        start = text.indexOf(name.key, start + 1);
      }
    }
    hits.sort(
      ((int, _BookName) a, (int, _BookName) b) => a.$1.compareTo(b.$1),
    );

    // 用户会“说错了重来”：优先认最后提到、而且后面真带了章号的那卷。
    final RegExp hasNumber = RegExp(r'\d');
    for (int i = hits.length - 1; i >= 0; i--) {
      final (int start, _BookName name) = hits[i];
      final String after = text.substring(start + name.key.length);
      if (!hasNumber.hasMatch(_cnDigits(after))) continue;
      final BibleReference? parsed = _parseSpokenAfter(name.book, after);
      if (parsed != null) return parsed;
    }

    // 只说了书名，没有章号：默认第一章。
    if (hits.isNotEmpty) {
      final (int start, _BookName name) = hits.last;
      final String after = text.substring(start + name.key.length);
      if (after.trim().isEmpty) {
        return BibleReference(book: name.book, chapter: 1);
      }
    }
    return null;
  }

  /// 常见的同音/形近书卷错字。
  static const Map<String, int> _bookAliases = <String, int>{
    '已弗所书': 49,
    '以弗所': 49,
    '菲立比书': 50,
    '腓利比书': 50,
    '格林多前书': 46,
    '格林多后书': 47,
    '希伯莱书': 58,
  };

  /// 句子里有没有提到圣经书卷（不要求带章号）。
  /// 用来把“以弗所书讲什么”这类短问句交给后端，而不是当成寒晦。
  static bool mentionsBook(String raw) {
    final String text = _normalize(_stripFillers(raw));
    if (text.isEmpty) return false;
    for (final _BookName name in _bookNames()) {
      if (name.key.length > 1 && text.contains(name.key)) return true;
    }
    return false;
  }

  /// 同一卷书的多个名字，长名字优先，避免「约」抢先匹配「约翰福音」。
  static List<_BookName> _bookNames() {
    final List<_BookName> names = <_BookName>[];
    for (final BibleBook book in bibleBooks) {
      for (final String name in <String>[
        book.name,
        book.short,
        book.nameEn,
        book.shortEn,
      ]) {
        final String key = _normalize(name);
        if (key.isNotEmpty) names.add(_BookName(book: book, key: key));
      }
    }
    final Map<int, BibleBook> byId = <int, BibleBook>{
      for (final BibleBook book in bibleBooks) book.id: book,
    };
    for (final MapEntry<String, int> alias in _bookAliases.entries) {
      final BibleBook? book = byId[alias.value];
      if (book == null) continue;
      final String key = _normalize(alias.key);
      if (key.isNotEmpty) names.add(_BookName(book: book, key: key));
    }
    names.sort((_BookName a, _BookName b) => b.key.length.compareTo(a.key.length));
    return names;
  }

  /// 书卷名后面的部分：支持「1章」「第1章第1节」「一首」「一章一节」「1:1」。
  /// 有多次就取最后一次，因为用户会“说错了重说”。
  static BibleReference? _parseSpokenAfter(BibleBook book, String raw) {
    final String after = _cnDigits(raw);
    final Iterable<RegExpMatch> chapterMatches = RegExp(
      r'第?(\d{1,3})\s*(?:章|篇)(?:\s*第?(\d{1,3})\s*节)?',
    ).allMatches(after);
    if (chapterMatches.isNotEmpty) {
      final RegExpMatch last = chapterMatches.last;
      return _checked(book, last.group(1)!, last.group(2));
    }
    final RegExpMatch? colon = RegExp(
      r'(?:第)?(\d{1,3})\s*[:.]\s*(\d{1,3})',
    ).firstMatch(after);
    if (colon != null) {
      return _checked(book, colon.group(1)!, colon.group(2));
    }
    final RegExpMatch? chapterOnly = RegExp(r'第?(\d{1,3})').firstMatch(after);
    if (chapterOnly != null) {
      return _checked(book, chapterOnly.group(1)!, null);
    }
    // 只说了书名，没有章号：默认第一章。
    if (after.trim().isEmpty) {
      return BibleReference(book: book, chapter: 1);
    }
    return null;
  }

  static BibleReference? _checked(
    BibleBook book,
    String chapterText,
    String? verseText,
  ) {
    final int chapter = int.parse(chapterText);
    if (chapter < 1 || chapter > book.chapters) return null;
    final int? verse = verseText == null ? null : int.parse(verseText);
    if (verse != null && (verse < 1 || verse > 200)) return null;
    return BibleReference(book: book, chapter: chapter, verse: verse);
  }

  /// 去掉“呃/嗯/我想想/啊”这类语气词；它们经常把书名和章号隔开。
  static String _stripFillers(String raw) {
    String text = raw;
    const List<String> fillers = <String>[
      '我想想啊',
      '我想想',
      '我想一下',
      '让我想想',
      '我想了想',
      '叫什么来着',
      '怎么说呢',
      '应该是',
      '好像是',
      '等一下',
      '等下',
      '呃',
      '额',
      '嗯',
      '啊',
      '呀',
      '哎',
      '诶',
      '欸',
      '哦',
      '噢',
      '那个',
      '这个',
      '就是',
      '然后',
      '吧',
      '呢',
      '啦',
      '嘛',
    ];
    for (final String filler in fillers) {
      text = text.replaceAll(filler, '');
    }
    return text;
  }

  /// 把“二十三”“一百一十九”这类中文数字转成阿拉伯数字。
  static String _cnDigits(String raw) {
    const Map<String, int> digits = <String, int>{
      '零': 0,
      '〇': 0,
      '一': 1,
      '二': 2,
      '两': 2,
      '三': 3,
      '四': 4,
      '五': 5,
      '六': 6,
      '七': 7,
      '八': 8,
      '九': 9,
    };
    final RegExp run = RegExp(r'[零〇一二三四五六七八九十百两]{1,6}');
    return raw.replaceAllMapped(run, (Match match) {
      final String source = match.group(0)!;
      int total = 0;
      int current = 0;
      bool seen = false;
      for (final String char in source.split('')) {
        final int? digit = digits[char];
        if (digit != null) {
          current = digit;
          seen = true;
        } else if (char == '十') {
          total += (current == 0 ? 1 : current) * 10;
          current = 0;
          seen = true;
        } else if (char == '百') {
          total += (current == 0 ? 1 : current) * 100;
          current = 0;
          seen = true;
        }
      }
      return seen ? '${total + current}' : source;
    });
  }

  /// 去掉空格和常见标点，统一全角数字/冒号，方便匹配。
  static String _normalize(String raw) {
    final StringBuffer out = StringBuffer();
    for (final int rune in raw.runes) {
      if (rune >= 0xFF10 && rune <= 0xFF19) {
        out.writeCharCode(rune - 0xFF10 + 0x30);
        continue;
      }
      final String char = String.fromCharCode(rune);
      switch (char) {
        case '：':
          out.write(':');
          continue;
        case '－':
        case '—':
        case '–':
        case '～':
        case '~':
          out.write('-');
          continue;
        case ' ':
        case '\u00A0':
        case '\t':
        case '\n':
        case '\r':
        case '·':
        case '。':
        case '，':
        case ',':
        case '；':
        case ';':
        case '、':
        case '《':
        case '》':
          continue;
      }
      out.write(char.toLowerCase());
    }
    return out.toString();
  }

  static bool _isCjk(int code) => code >= 0x4E00 && code <= 0x9FFF;
}

class _BookName {
  const _BookName({required this.book, required this.key});

  final BibleBook book;
  final String key;
}
