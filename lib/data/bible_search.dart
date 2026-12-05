import 'bible_books.dart';
import 'bible_repository.dart';

/// 一条经文搜索结果：书卷、章、节和正文。
class BibleVerseHit {
  const BibleVerseHit({
    required this.book,
    required this.chapter,
    required this.verse,
    required this.text,
  });

  final BibleBook book;
  final int chapter;
  final int verse;
  final String text;

  String reference(bool english) => '${book.nameFor(english)} $chapter:$verse';
}

/// 一次本地经文搜索的结果。
///
/// [total] 是所有命中的节数，[hits] 只保留前 [limit] 条；
/// 这样界面能说清楚「只显示了前几条」，又不用把几千节都塞进列表。
class BibleSearchResults {
  const BibleSearchResults({
    this.query = '',
    this.hits = const <BibleVerseHit>[],
    this.total = 0,
  });

  final String query;
  final List<BibleVerseHit> hits;
  final int total;

  bool get isEmpty => total == 0;
  bool get hasMore => total > hits.length;
}

/// 圣经全文搜索：完全在本地做，不联网。
///
/// 中文和合本、英文 WEB 各缓存一份扁平化的经文表。第一次搜索时逐卷读取
/// （约 3 MB、31,000 节），之后每次只做一次线性扫描。这个规模不需要
/// 倒排索引，也不该把经文再传到后端。
///
/// 每卷在扁平表中的起止位置会一起缓存，按书卷或约筛选时只扫描对应区间，
/// 不再从创世记一路扫到启示录。
class BibleSearch {
  BibleSearch._();

  static const int defaultLimit = 50;

  static final Map<bool, Future<_Edition>> _editions =
      <bool, Future<_Edition>>{};

  /// [testament] 可传 `'old'` / `'new'`，[bookId] 限定单卷。
  /// 筛选在匹配时进行，所以 50 条上限和 total 都是筛选后的结果。
  static Future<BibleSearchResults> search(
    String rawQuery, {
    required bool english,
    int limit = defaultLimit,
    String? testament,
    int? bookId,
  }) async {
    final String query = rawQuery.trim();
    if (query.isEmpty) return const BibleSearchResults();

    final _Edition edition = await _all(english);
    final _VerseRange range;

    if (bookId != null) {
      final BibleBook? book = bibleBookById(bookId);
      final _VerseRange? bookRange = edition.books[bookId];
      if (book == null ||
          bookRange == null ||
          (testament != null && book.testament != testament)) {
        return BibleSearchResults(query: query);
      }
      range = bookRange;
    } else if (testament == null) {
      range = _VerseRange(0, edition.verses.length);
    } else if (testament == 'old') {
      range = edition.oldTestament;
    } else if (testament == 'new') {
      range = edition.newTestament;
    } else {
      return BibleSearchResults(query: query);
    }

    final String needle = english ? query.toLowerCase() : query;
    final List<BibleVerseHit> hits = <BibleVerseHit>[];
    int total = 0;

    for (int i = range.start; i < range.end; i += 1) {
      final _Verse verse = edition.verses[i];
      if (!verse.searchText.contains(needle)) continue;
      total += 1;
      if (hits.length < limit) {
        hits.add(
          BibleVerseHit(
            book: verse.book,
            chapter: verse.chapter,
            verse: verse.number,
            text: verse.text,
          ),
        );
      }
    }

    return BibleSearchResults(query: query, hits: hits, total: total);
  }

  /// 资源和语言变化时清掉缓存；正常使用不需要调用。
  static void clear() => _editions.clear();

  static Future<_Edition> _all(bool english) async {
    final Future<_Edition>? cached = _editions[english];
    if (cached != null) return cached;

    final Future<_Edition> loading = _load(english);
    _editions[english] = loading;
    try {
      return await loading;
    } catch (_) {
      // 读失败不要留下坏缓存，下次还能重试。
      _editions.remove(english);
      rethrow;
    }
  }

  static Future<_Edition> _load(bool english) async {
    final List<_Verse> verses = <_Verse>[];
    final Map<int, _VerseRange> books = <int, _VerseRange>{};
    int newTestamentStart = -1;

    // 分批并行读取，避免 66 个 JSON 串行 await 把第一次搜索拖长，
    // 也不至于一次把所有经文文件同时读进来。
    const int batchSize = 8;
    for (
      int batchStart = 0;
      batchStart < bibleBooks.length;
      batchStart += batchSize
    ) {
      final int batchEnd = batchStart + batchSize < bibleBooks.length
          ? batchStart + batchSize
          : bibleBooks.length;
      final List<BibleBook> batch = bibleBooks.sublist(batchStart, batchEnd);
      final List<List<List<String>>> chaptersByBook =
          await Future.wait<List<List<String>>>(
            batch.map(
              (BibleBook book) =>
                  BibleRepository.loadBook(book.id, english: english),
            ),
          );

      for (int index = 0; index < batch.length; index += 1) {
        final BibleBook book = batch[index];
        if (book.testament == 'new' && newTestamentStart < 0) {
          newTestamentStart = verses.length;
        }

        final int bookStart = verses.length;
        final List<List<String>> chapters = chaptersByBook[index];
        for (int c = 0; c < chapters.length; c += 1) {
          final List<String> texts = chapters[c];
          for (int v = 0; v < texts.length; v += 1) {
            final String text = texts[v].trim();
            // WEB 有个别空节，只占节号不显示内容，搜索时直接跳过。
            if (text.isEmpty) continue;
            verses.add(
              _Verse(
                book: book,
                chapter: c + 1,
                number: v + 1,
                text: text,
                searchText: english ? text.toLowerCase() : text,
              ),
            );
          }
        }
        books[book.id] = _VerseRange(bookStart, verses.length);
      }
    }

    final int split = newTestamentStart < 0 ? verses.length : newTestamentStart;
    return _Edition(
      verses: verses,
      books: books,
      oldTestament: _VerseRange(0, split),
      newTestament: _VerseRange(split, verses.length),
    );
  }
}

/// 一份语言版本的全部经文和按卷切好的扫描区间。
///
/// 经文按圣经顺序排列，所以每卷、每个约的命中都落在连续区间内。
class _Edition {
  const _Edition({
    required this.verses,
    required this.books,
    required this.oldTestament,
    required this.newTestament,
  });

  final List<_Verse> verses;
  final Map<int, _VerseRange> books;
  final _VerseRange oldTestament;
  final _VerseRange newTestament;
}

class _VerseRange {
  const _VerseRange(this.start, this.end);

  final int start;
  final int end;
}

class _Verse {
  const _Verse({
    required this.book,
    required this.chapter,
    required this.number,
    required this.text,
    required this.searchText,
  });

  final BibleBook book;
  final int chapter;
  final int number;
  final String text;

  /// 英文预先转小写，避免每次搜索把三万多节重新转一遍。
  final String searchText;
}
