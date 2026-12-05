import 'package:flutter/material.dart';

import '../data/app_language.dart';
import '../data/bible_books.dart';
import '../data/bible_prefs.dart';
import '../data/bible_reference.dart';
import '../theme/app_theme.dart';
import '../widgets/app_widgets.dart';
import 'bible_reader_page.dart';

/// 圣经：旧约 / 新约 → 书卷 → 章 → 阅读。
/// 中文界面读公版《和合本》，英文界面读 World English Bible，都不联网。
class BiblePage extends StatefulWidget {
  const BiblePage({super.key});

  @override
  State<BiblePage> createState() => _BiblePageState();
}

class _BiblePageState extends State<BiblePage> {
  static List<String> get _tabs => <String>[tr('旧约'), tr('新约')];

  int _tab = 0;
  BiblePlace? _last;
  final TextEditingController _search = TextEditingController();
  String _query = '';

  @override
  void initState() {
    super.initState();
    BiblePrefs.revision.addListener(_onPrefsChanged);
    _loadLastRead();
  }

  @override
  void dispose() {
    BiblePrefs.revision.removeListener(_onPrefsChanged);
    _search.dispose();
    super.dispose();
  }

  void _onPrefsChanged() {
    _loadLastRead();
  }

  Future<void> _loadLastRead() async {
    final BiblePlace? place = await BiblePrefs.lastRead();
    if (!mounted) return;
    setState(() => _last = place);
  }

  Future<void> _openChapter(
    BibleBook book,
    int chapter, {
    int? verse,
  }) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (BuildContext _) =>
            BibleReaderPage(book: book, chapter: chapter, verse: verse),
      ),
    );
    await _loadLastRead();
  }

  Future<void> _pickChapter(BibleBook book) async {
    final BiblePlace? last = _last;
    final int? chapter = await showModalBottomSheet<int>(
      context: context,
      isScrollControlled: true,
      backgroundColor: context.colors.bar,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (BuildContext sheetContext) {
        return FractionallySizedBox(
          heightFactor: 0.62,
          child: SafeArea(
            top: false,
            child: Column(
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 16, 12, 8),
                  child: Row(
                    children: <Widget>[
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              book.nameFor(isEnglish),
                              style: const TextStyle(
                                fontSize: 19,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              tr(
                                '共 ${book.chapters} 章',
                                book.chapters == 1
                                    ? '1 chapter'
                                    : '${book.chapters} chapters',
                              ),
                              style: TextStyle(
                                fontSize: 12.5,
                                color: context.colors.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        onPressed: () => Navigator.of(sheetContext).pop(),
                        icon: const Icon(Icons.close, size: 22),
                        tooltip: tr('关闭'),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: GridView.builder(
                    padding: const EdgeInsets.fromLTRB(16, 6, 16, 20),
                    gridDelegate:
                        const SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 6,
                          mainAxisSpacing: 10,
                          crossAxisSpacing: 10,
                        ),
                    itemCount: book.chapters,
                    itemBuilder: (BuildContext context, int index) {
                      final int number = index + 1;
                      final bool current =
                          last != null &&
                          last.bookId == book.id &&
                          last.chapter == number;
                      return Material(
                        color: current
                            ? context.colors.surfaceHigh
                            : context.colors.surface,
                        shape: RoundedRectangleBorder(
                          borderRadius: AppRadius.cover,
                          side: BorderSide(
                            color: current
                                ? context.colors.accent
                                : context.colors.divider,
                          ),
                        ),
                        child: InkWell(
                          borderRadius: AppRadius.cover,
                          onTap: () => Navigator.of(sheetContext).pop(number),
                          child: Center(
                            child: Text(
                              '$number',
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: current
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                                color: current
                                    ? context.colors.accent
                                    : context.colors.textPrimary,
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );

    if (chapter == null || !mounted) return;
    await _openChapter(book, chapter);
  }

  @override
  Widget build(BuildContext context) {
    final BibleBook? lastBook = _last == null
        ? null
        : bibleBookById(_last!.bookId);
    final int lastChapter = lastBook == null
        ? 1
        : _last!.chapter.clamp(1, lastBook.chapters).toInt();
    final String query = _query.trim().toLowerCase();
    final bool searching = query.isNotEmpty;
    final BibleReference? jump = searching
        ? BibleReference.parse(_query)
        : null;
    final List<BibleBook> books = bibleBooks
        .where((BibleBook book) {
          if (searching) {
            return book.name.toLowerCase().contains(query) ||
                book.short.toLowerCase().contains(query) ||
                book.nameEn.toLowerCase().contains(query) ||
                book.shortEn.toLowerCase().contains(query);
          }
          return book.isOldTestament == (_tab == 0);
        })
        .toList(growable: false);

    return Column(
      children: <Widget>[
        if (lastBook != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 14),
            child: _ContinueCard(
              book: lastBook,
              chapter: lastChapter,
              english: isEnglish,
              onTap: () => _openChapter(lastBook, lastChapter),
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 8),
          child: TextField(
            controller: _search,
            textInputAction: TextInputAction.search,
            onChanged: (String value) => setState(() => _query = value),
            decoration: InputDecoration(
              hintText: tr(
                '搜索书卷 / 输入腓2:5',
                'Search books / Try John 3:16',
              ),
              prefixIcon: const Icon(Icons.search, size: 20),
              suffixIcon: _query.isEmpty
                  ? null
                  : IconButton(
                      tooltip: tr('清空'),
                      onPressed: () {
                        _search.clear();
                        setState(() => _query = '');
                      },
                      icon: const Icon(Icons.close, size: 18),
                    ),
              isDense: true,
              filled: true,
              fillColor: context.colors.surface,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 12,
                vertical: 11,
              ),
              border: OutlineInputBorder(
                borderRadius: AppRadius.pill,
                borderSide: BorderSide.none,
              ),
            ),
          ),
        ),
        if (!searching)
          SegmentedTabs(
            tabs: _tabs,
            index: _tab,
            onChanged: (int index) => setState(() => _tab = index),
          )
        else
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 2, 16, 6),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                jump != null
                    ? tr('按经文跳转', 'Jump to passage')
                    : tr(
                        '找到 ${books.length} 卷',
                        '${books.length} books found',
                      ),
                style: TextStyle(
                  fontSize: 12,
                  color: context.colors.textSecondary,
                ),
              ),
            ),
          ),
        Expanded(
          child: jump != null
              ? ListView(
                  padding: const EdgeInsets.fromLTRB(16, 6, 16, 28),
                  children: <Widget>[
                    _JumpCard(
                      reference: jump,
                      english: isEnglish,
                      onTap: () => _openChapter(
                        jump.book,
                        jump.chapter,
                        verse: jump.verse,
                      ),
                    ),
                  ],
                )
              : books.isEmpty
              ? EmptyView(
                  text: tr('没有找到书卷', 'No books found'),
                  icon: Icons.search_off,
                )
              : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(16, 6, 16, 28),
                  itemCount: books.length,
                  separatorBuilder: (BuildContext context, int index) =>
                      Divider(height: 1, color: context.colors.divider),
                  itemBuilder: (BuildContext context, int index) {
                    final BibleBook book = books[index];
                    return _BookRow(
                      book: book,
                      english: isEnglish,
                      onTap: () => _pickChapter(book),
                    );
                  },
                ),
        ),
      ],
    );
  }
}

class _ContinueCard extends StatelessWidget {
  const _ContinueCard({
    required this.book,
    required this.chapter,
    required this.english,
    required this.onTap,
  });

  final BibleBook book;
  final int chapter;
  final bool english;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: context.colors.surface,
      borderRadius: AppRadius.card,
      child: InkWell(
        borderRadius: AppRadius.card,
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            borderRadius: AppRadius.card,
            border: Border.all(color: context.colors.divider),
          ),
          child: Row(
            children: <Widget>[
              Container(
                width: 44,
                height: 44,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  borderRadius: AppRadius.cover,
                  gradient: LinearGradient(colors: AppPalette.cover(book.id)),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 3),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      book.shortFor(english),
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      tr('继续读经'),
                      style: TextStyle(
                        fontSize: 11.5,
                        letterSpacing: 0.6,
                        color: context.colors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      tr(
                        '${book.nameFor(english)} $chapter 章',
                        '${book.nameFor(english)} $chapter',
                      ),
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(
                Icons.chevron_right,
                size: 20,
                color: context.colors.textSecondary,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 搜索框里输入「腓2:5」时出现的跳转卡。
class _JumpCard extends StatelessWidget {
  const _JumpCard({
    required this.reference,
    required this.english,
    required this.onTap,
  });

  final BibleReference reference;
  final bool english;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final bool hasVerse = reference.verse != null;
    return Material(
      color: context.colors.surface,
      borderRadius: AppRadius.card,
      child: InkWell(
        borderRadius: AppRadius.card,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
          child: Row(
            children: <Widget>[
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(12),
                  color: context.colors.accent.withValues(alpha: 0.12),
                ),
                child: Icon(
                  Icons.menu_book_outlined,
                  size: 20,
                  color: context.colors.accent,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      tr('打开经文', 'Open passage'),
                      style: TextStyle(
                        fontSize: 11.5,
                        color: context.colors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      reference.label(english),
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      hasVerse
                          ? tr(
                              '直接跳到第 ${reference.verse} 节',
                              'Jump to verse ${reference.verse}',
                            )
                          : tr(
                              '跳到第 ${reference.chapter} 章',
                              'Jump to chapter ${reference.chapter}',
                            ),
                      style: TextStyle(
                        fontSize: 11.5,
                        color: context.colors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(
                Icons.chevron_right,
                size: 20,
                color: context.colors.textSecondary,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BookRow extends StatelessWidget {
  const _BookRow({
    required this.book,
    required this.english,
    required this.onTap,
  });

  final BibleBook book;
  final bool english;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 11),
        child: Row(
          children: <Widget>[
            Container(
              width: 42,
              height: 42,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                borderRadius: AppRadius.cover,
                gradient: LinearGradient(colors: AppPalette.cover(book.id)),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 3),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    book.shortFor(english),
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    book.nameFor(english),
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    tr(
                      '${book.chapters} 章',
                      book.chapters == 1
                          ? '1 chapter'
                          : '${book.chapters} chapters',
                    ),
                    style: TextStyle(
                      fontSize: 12.5,
                      color: context.colors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
            Icon(
              Icons.chevron_right,
              size: 18,
              color: context.colors.textSecondary,
            ),
          ],
        ),
      ),
    );
  }
}
