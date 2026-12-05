import 'dart:async';

import 'package:flutter/material.dart';

import '../data/api.dart';
import '../data/app_language.dart';
import '../data/bible_books.dart';
import '../data/bible_search.dart';
import '../data/format.dart';
import '../data/models.dart';
import '../theme/app_theme.dart';
import '../widgets/app_widgets.dart';
import 'announcement_page.dart';
import 'bible_reader_page.dart';
import 'episode_page.dart';
import 'series_detail_page.dart';

/// 全站搜索：圣经经文、公告、系列、单集。输入后自动搜，点结果直接进详情。
class SearchPage extends StatefulWidget {
  const SearchPage({super.key, this.initialQuery});

  /// 小青带着关键词打开搜索页时直接搜这个，不用用户再手打一遍。
  final String? initialQuery;

  @override
  State<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends State<SearchPage> {
  final TextEditingController _controller = TextEditingController();
  final FocusNode _focus = FocusNode();

  Timer? _debounce;
  int _request = 0;
  int _bibleRequest = 0;
  bool _loading = false;
  Object? _error;
  SearchResults? _results;
  String _submitted = '';
  List<BibleVerseHit> _bibleHits = const <BibleVerseHit>[];
  int _bibleTotal = 0;
  bool _bibleLoading = false;
  bool _bibleSearched = false;
  String? _bibleTestament;
  BibleBook? _bibleBook;

  bool get _bibleFilterActive => _bibleBook != null || _bibleTestament != null;

  bool get _showBibleSection =>
      _submitted.isNotEmpty &&
      _bibleSearched &&
      (_bibleHits.isNotEmpty || _bibleTotal > 0 || _bibleFilterActive);

  @override
  void initState() {
    super.initState();
    final String initial = widget.initialQuery?.trim() ?? '';
    if (initial.isNotEmpty) {
      _controller.text = initial;
      _submitted = initial;
      _loading = true;
      _bibleLoading = true;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (initial.isEmpty) {
        _focus.requestFocus();
        return;
      }
      _run(initial, ++_request, ++_bibleRequest);
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _onChanged(String value) {
    _debounce?.cancel();
    final String query = value.trim();
    final int token = ++_request;
    final int bibleToken = ++_bibleRequest;

    if (query.isEmpty) {
      setState(() {
        _loading = false;
        _error = null;
        _results = null;
        _submitted = '';
        _bibleHits = const <BibleVerseHit>[];
        _bibleTotal = 0;
        _bibleLoading = false;
        _bibleSearched = false;
      });
      return;
    }

    setState(() {
      _loading = true;
      _error = null;
      _submitted = query;
      _bibleLoading = true;
    });
    _debounce = Timer(
      const Duration(milliseconds: 320),
      () => _run(query, token, bibleToken),
    );
  }

  void _submitNow(String value) {
    _debounce?.cancel();
    final String query = value.trim();
    if (query.isEmpty) return;
    final int token = ++_request;
    final int bibleToken = ++_bibleRequest;
    setState(() {
      _loading = true;
      _error = null;
      _submitted = query;
      _bibleLoading = true;
    });
    _run(query, token, bibleToken);
  }

  Future<void> _run(String query, int token, int bibleToken) async {
    await Future.wait<void>(<Future<void>>[
      _runSite(query, token),
      _runBible(query, bibleToken),
    ]);
  }

  Future<void> _runSite(String query, int token) async {
    try {
      final SearchResults results = await Api.search(query);
      if (!mounted || token != _request) return;
      setState(() {
        _results = results;
        _loading = false;
        _error = null;
      });
    } catch (error) {
      if (!mounted || token != _request) return;
      setState(() {
        _error = error;
        _results = null;
        _loading = false;
      });
    }
  }

  Future<void> _runBible(String query, int token) async {
    final String? testament = _bibleBook?.testament ?? _bibleTestament;
    final int? bookId = _bibleBook?.id;
    try {
      final BibleSearchResults results = await BibleSearch.search(
        query,
        english: isEnglish,
        testament: testament,
        bookId: bookId,
      );
      if (!mounted || token != _bibleRequest) return;
      setState(() {
        _bibleHits = results.hits;
        _bibleTotal = results.total;
        _bibleLoading = false;
        _bibleSearched = true;
      });
    } catch (_) {
      if (!mounted || token != _bibleRequest) return;
      setState(() {
        _bibleHits = const <BibleVerseHit>[];
        _bibleTotal = 0;
        _bibleLoading = false;
        _bibleSearched = false;
      });
    }
  }

  void _retry() {
    final String query = _submitted;
    if (query.isEmpty) return;
    final int token = ++_request;
    final int bibleToken = ++_bibleRequest;
    setState(() {
      _loading = true;
      _error = null;
      _bibleLoading = true;
    });
    _run(query, token, bibleToken);
  }

  void _clear() {
    _controller.clear();
    _onChanged('');
    _focus.requestFocus();
  }

  void _open(Widget page) {
    Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (BuildContext _) => page));
  }

  void _openBibleHit(BibleVerseHit hit) {
    _open(
      BibleReaderPage(book: hit.book, chapter: hit.chapter, verse: hit.verse),
    );
  }

  void _setBibleTestament(String? testament) {
    if (testament == null) {
      _clearBibleFilter();
      return;
    }
    if (_bibleBook == null && _bibleTestament == testament) return;
    setState(() {
      _bibleBook = null;
      _bibleTestament = testament;
    });
    _reloadBible();
  }

  void _clearBibleFilter() {
    if (!_bibleFilterActive) return;
    setState(() {
      _bibleBook = null;
      _bibleTestament = null;
    });
    _reloadBible();
  }

  Future<void> _pickBibleBook() async {
    final int? selected = await showModalBottomSheet<int>(
      context: context,
      isScrollControlled: true,
      backgroundColor: context.colors.bar,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (BuildContext _) => _BibleBookPickerSheet(
        current: _bibleBook,
        testament: _bibleTestament,
      ),
    );
    if (!mounted || selected == null) return;
    if (selected == 0) {
      if (_bibleBook == null) return;
      setState(() => _bibleBook = null);
    } else {
      final BibleBook? book = bibleBookById(selected);
      if (book == null) return;
      setState(() {
        _bibleBook = book;
        _bibleTestament = book.testament;
      });
    }
    _reloadBible();
  }

  void _reloadBible() {
    final String query = _submitted;
    if (query.isEmpty) return;
    final int token = ++_bibleRequest;
    setState(() => _bibleLoading = true);
    _runBible(query, token);
  }

  Widget _bibleFilters() {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: <Widget>[
          _bibleFilterChip(
            label: tr('全部', 'All'),
            selected: !_bibleFilterActive,
            onTap: () => _setBibleTestament(null),
          ),
          _bibleFilterChip(
            label: tr('旧约', 'Old Testament'),
            selected: _bibleTestament == 'old',
            onTap: () => _setBibleTestament('old'),
          ),
          _bibleFilterChip(
            label: tr('新约', 'New Testament'),
            selected: _bibleTestament == 'new',
            onTap: () => _setBibleTestament('new'),
          ),
          _bibleFilterChip(
            label: _bibleBook?.nameFor(isEnglish) ?? tr('书卷', 'Book'),
            selected: _bibleBook != null,
            onTap: _pickBibleBook,
            showArrow: true,
          ),
        ],
      ),
    );
  }

  Widget _bibleFilterChip({
    required String label,
    required bool selected,
    required VoidCallback onTap,
    bool showArrow = false,
  }) {
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: ChoiceChip(
        label: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Text(label),
            if (showArrow) ...<Widget>[
              const SizedBox(width: 3),
              Icon(
                Icons.expand_more,
                size: 15,
                color: selected
                    ? context.colors.accent
                    : context.colors.textSecondary,
              ),
            ],
          ],
        ),
        selected: selected,
        showCheckmark: false,
        onSelected: (bool _) => onTap(),
        backgroundColor: context.colors.surface,
        selectedColor: context.colors.accent.withValues(alpha: 0.14),
        labelStyle: TextStyle(
          fontSize: 12.5,
          fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
          color: selected ? context.colors.accent : context.colors.textPrimary,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: AppRadius.pill,
          side: BorderSide(
            color: selected ? context.colors.accent : context.colors.divider,
          ),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
        visualDensity: VisualDensity.compact,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          onPressed: () => Navigator.of(context).maybePop(),
          tooltip: tr('返回'),
          icon: const Icon(Icons.arrow_back),
        ),
        titleSpacing: 0,
        title: Padding(
          padding: const EdgeInsets.only(right: 12),
          child: TextField(
            controller: _controller,
            focusNode: _focus,
            autofocus: true,
            textInputAction: TextInputAction.search,
            onChanged: _onChanged,
            onSubmitted: _submitNow,
            style: const TextStyle(fontSize: 15.5),
            decoration: InputDecoration(
              hintText: tr(
                '搜索圣经经文、公告、系列和单集',
                'Search Bible verses, announcements, series, and episodes',
              ),
              hintStyle: TextStyle(
                fontSize: 15,
                color: context.colors.textSecondary,
              ),
              prefixIcon: Icon(
                Icons.search,
                size: 21,
                color: context.colors.textSecondary,
              ),
              suffixIcon: _controller.text.isEmpty
                  ? null
                  : IconButton(
                      onPressed: _clear,
                      tooltip: tr('清空'),
                      icon: const Icon(Icons.close, size: 19),
                    ),
              filled: true,
              fillColor: context.colors.surface,
              isDense: true,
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
      ),
      body: Column(
        children: <Widget>[
          if (_loading || _bibleLoading)
            LinearProgressIndicator(
              minHeight: 2,
              backgroundColor: Colors.transparent,
              color: context.colors.accent,
            ),
          Expanded(child: _body()),
        ],
      ),
    );
  }

  Widget _body() {
    final SearchResults? results = _results;
    final bool hasBible = _showBibleSection;
    final bool hasSite = results != null && !results.isEmpty;
    final bool nothing = !hasBible && !hasSite;

    if (nothing) {
      if (_loading || _bibleLoading) return const ListSkeleton(count: 4);
      if (_error != null) {
        return ErrorView(message: apiErrorMessage(_error), onRetry: _retry);
      }
      return ListView(
        padding: const EdgeInsets.fromLTRB(16, 70, 16, 32),
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        children: <Widget>[
          EmptyView(
            text: _submitted.isEmpty
                ? tr(
                    '输入关键词\n搜索圣经经文、公告、系列和单集',
                    'Type a keyword\nSearch Bible verses, announcements, series, and episodes',
                  )
                : tr(
                    '没有找到「$_submitted」的内容\n换个关键词试试',
                    'Nothing found for "$_submitted"\nTry another keyword',
                  ),
            icon: _submitted.isEmpty ? Icons.manage_search : Icons.search_off,
          ),
        ],
      );
    }

    final int total = (results?.total ?? 0) + _bibleTotal;
    final String bibleCount = _bibleTotal > _bibleHits.length
        ? '${_bibleHits.length} / $_bibleTotal'
        : '${_bibleHits.length}';
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 36),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      children: <Widget>[
        Text(
          tr('找到 $total 条结果', '$total results'),
          style: TextStyle(fontSize: 12.5, color: context.colors.textSecondary),
        ),
        if (hasBible) ...<Widget>[
          const SizedBox(height: 18),
          SectionHeader(title: tr('圣经（$bibleCount）', 'Bible ($bibleCount)')),
          const SizedBox(height: 8),
          _bibleFilters(),
          if (_bibleHits.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    _bibleLoading
                        ? tr('正在筛选…', 'Filtering…')
                        : tr(
                            '这个范围内没有匹配的经文',
                            'No matching verses in this range.',
                          ),
                    style: TextStyle(
                      fontSize: 12.5,
                      color: context.colors.textSecondary,
                    ),
                  ),
                  if (_bibleFilterActive && !_bibleLoading)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: TextButton(
                        onPressed: _clearBibleFilter,
                        style: TextButton.styleFrom(
                          padding: EdgeInsets.zero,
                          minimumSize: const Size(44, 40),
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          foregroundColor: context.colors.accent,
                        ),
                        child: Text(
                          tr('清除筛选，查看全部经文', 'Clear filter and show all verses'),
                        ),
                      ),
                    ),
                ],
              ),
            )
          else
            ..._withDividers(
              _bibleHits
                  .map(
                    (BibleVerseHit hit) => _BibleHitTile(
                      hit: hit,
                      query: _submitted,
                      onTap: () => _openBibleHit(hit),
                    ),
                  )
                  .toList(growable: false),
            ),
          if (_bibleTotal > _bibleHits.length)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                tr(
                  '只显示前 ${_bibleHits.length} 节，共 $_bibleTotal 节。可以按书卷筛选或再输入几个字缩小范围。',
                  'Showing the first ${_bibleHits.length} of $_bibleTotal verses. Filter by book or type more to narrow it down.',
                ),
                style: TextStyle(
                  fontSize: 12,
                  height: 1.5,
                  color: context.colors.textSecondary,
                ),
              ),
            ),
        ],
        if (results != null && results.announcements.isNotEmpty) ...<Widget>[
          const SizedBox(height: 18),
          SectionHeader(
            title: tr(
              '公告（${results.announcements.length}）',
              'Announcements (${results.announcements.length})',
            ),
          ),
          ..._withDividers(
            results.announcements
                .map(
                  (AnnouncementBrief item) => MediaTile(
                    title: item.title,
                    subtitle: _announcementSubtitle(item),
                    mark: tr('告', 'A'),
                    colors: AppPalette.cover(item.id),
                    onTap: () => _open(AnnouncementPage(id: item.id)),
                  ),
                )
                .toList(growable: false),
          ),
        ],
        if (results != null && results.series.isNotEmpty) ...<Widget>[
          const SizedBox(height: 18),
          SectionHeader(
            title: tr(
              '系列（${results.series.length}）',
              'Series (${results.series.length})',
            ),
          ),
          ..._withDividers(
            results.series
                .map((SeriesInfo item) {
                  final String? subtitle = item.subtitle;
                  return MediaTile(
                    title: item.title,
                    subtitle: subtitle == null
                        ? tr(
                            '共 ${item.episodeCount} 讲',
                            '${item.episodeCount} episodes',
                          )
                        : '$subtitle · ${tr('共 ${item.episodeCount} 讲', '${item.episodeCount} episodes')}',
                    mark: item.displayMark,
                    colors: AppPalette.cover(item.id),
                    imageUrl: item.coverUrl,
                    onTap: () => _open(SeriesDetailPage(series: item)),
                  );
                })
                .toList(growable: false),
          ),
        ],
        if (results != null && results.episodes.isNotEmpty) ...<Widget>[
          const SizedBox(height: 18),
          SectionHeader(
            title: tr(
              '单集（${results.episodes.length}）',
              'Episodes (${results.episodes.length})',
            ),
          ),
          ..._withDividers(
            results.episodes
                .map(
                  (EpisodeInfo item) => MediaTile(
                    title: item.episodeNo == null
                        ? item.title
                        : tr(
                            '第 ${item.episodeNo} 讲 · ${item.title}',
                            'Part ${item.episodeNo} · ${item.title}',
                          ),
                    subtitle: _episodeSubtitle(item),
                    mark: item.displayMark,
                    colors: AppPalette.cover(item.id),
                    imageUrl: item.coverUrl,
                    onTap: () => _open(EpisodePage(episode: item)),
                  ),
                )
                .toList(growable: false),
          ),
        ],
        if (_error != null) ...<Widget>[
          const SizedBox(height: 20),
          Center(
            child: TextButton(
              onPressed: _retry,
              child: Text(
                tr(
                  '其他内容没加载出来，点这里重试',
                  'Some results could not load. Tap to retry',
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }

  /// 每个结果之间加细分隔线，避免列表看起来糊成一块。
  List<Widget> _withDividers(List<Widget> tiles) {
    final List<Widget> children = <Widget>[];
    for (int i = 0; i < tiles.length; i += 1) {
      children.add(tiles[i]);
      if (i != tiles.length - 1) {
        children.add(Divider(height: 1, color: context.colors.divider));
      }
    }
    return children;
  }

  static String? _announcementSubtitle(AnnouncementBrief item) {
    final List<String> parts = <String>[
      if (item.summary != null) item.summary!,
      if (item.date != null) dateLabel(item.date),
    ];
    return parts.isEmpty ? null : parts.join(' · ');
  }

  static String? _episodeSubtitle(EpisodeInfo item) {
    final List<String> parts = <String>[
      if (item.seriesTitle != null) item.seriesTitle!,
      if (item.speaker != null) item.speaker!,
    ];
    return parts.isEmpty ? null : parts.join(' · ');
  }
}

/// 圣经搜索结果：书名 + 章:节，正文截取命中附近的一小段并高亮关键词。
class _BibleHitTile extends StatelessWidget {
  const _BibleHitTile({
    required this.hit,
    required this.query,
    required this.onTap,
  });

  final BibleVerseHit hit;
  final String query;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final String snippet = _snippet(hit.text, query);
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              hit.reference(isEnglish),
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: context.colors.accent,
              ),
            ),
            const SizedBox(height: 5),
            Text.rich(
              _highlightedVerse(context, snippet, query),
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 14.5,
                height: 1.6,
                color: context.colors.textPrimary,
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// 长经文只留命中前后的一小段，避免关键词被 maxLines 截掉看不到。
  static String _snippet(String text, String query) {
    final String needle = query.trim();
    if (needle.isEmpty) return text;
    final int index = text.toLowerCase().indexOf(needle.toLowerCase());
    if (index <= 24) return text;
    return '…${text.substring(index - 24)}';
  }

  static TextSpan _highlightedVerse(
    BuildContext context,
    String text,
    String query,
  ) {
    final String needle = query.trim();
    if (needle.isEmpty) return TextSpan(text: text);

    final String lower = text.toLowerCase();
    final String target = needle.toLowerCase();
    final List<TextSpan> spans = <TextSpan>[];
    int cursor = 0;
    while (true) {
      final int index = lower.indexOf(target, cursor);
      if (index < 0) break;
      if (index > cursor) {
        spans.add(TextSpan(text: text.substring(cursor, index)));
      }
      spans.add(
        TextSpan(
          text: text.substring(index, index + target.length),
          style: TextStyle(
            fontWeight: FontWeight.w700,
            color: context.colors.accent,
          ),
        ),
      );
      cursor = index + target.length;
    }
    if (cursor < text.length) {
      spans.add(TextSpan(text: text.substring(cursor)));
    }
    return TextSpan(children: spans);
  }
}

/// 书卷筛选面板：可搜索书名/简称，按旧约、新约分组，点一卷立刻限定搜索范围。
class _BibleBookPickerSheet extends StatefulWidget {
  const _BibleBookPickerSheet({required this.current, required this.testament});

  final BibleBook? current;
  final String? testament;

  @override
  State<_BibleBookPickerSheet> createState() => _BibleBookPickerSheetState();
}

class _BibleBookPickerSheetState extends State<_BibleBookPickerSheet> {
  final TextEditingController _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  String get _query => _search.text.trim();

  List<BibleBook> get _matches {
    final String query = _query.toLowerCase();
    if (query.isEmpty) return bibleBooks;
    return bibleBooks
        .where(
          (BibleBook book) =>
              book.name.toLowerCase().contains(query) ||
              book.short.toLowerCase().contains(query) ||
              book.nameEn.toLowerCase().contains(query) ||
              book.shortEn.toLowerCase().contains(query),
        )
        .toList(growable: false);
  }

  void _clearSearch() {
    _search.clear();
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final String allLabel = switch (widget.testament) {
      'old' => tr('全部旧约书卷', 'All Old Testament books'),
      'new' => tr('全部新约书卷', 'All New Testament books'),
      _ => tr('全部书卷', 'All books'),
    };
    final bool searching = _query.isNotEmpty;
    final List<BibleBook> matches = _matches;

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: FractionallySizedBox(
        heightFactor: 0.78,
        child: SafeArea(
          top: false,
          child: Column(
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 12, 4),
                child: Row(
                  children: <Widget>[
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            tr('按书卷筛选', 'Filter by book'),
                            style: const TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            searching
                                ? tr(
                                    '${matches.length} 卷匹配',
                                    '${matches.length} matches',
                                  )
                                : tr(
                                    '共 ${bibleBooks.length} 卷',
                                    '${bibleBooks.length} books',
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
                      onPressed: () => Navigator.of(context).pop(),
                      icon: const Icon(Icons.close, size: 22),
                      tooltip: tr('关闭'),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                child: TextField(
                  controller: _search,
                  onChanged: (_) => setState(() {}),
                  onTapOutside: (_) {
                    FocusManager.instance.primaryFocus?.unfocus();
                  },
                  textInputAction: TextInputAction.search,
                  autocorrect: false,
                  enableSuggestions: false,
                  decoration: InputDecoration(
                    hintText: tr(
                      '搜索书卷名或简称',
                      'Search book name or abbreviation',
                    ),
                    hintStyle: TextStyle(
                      fontSize: 14,
                      color: context.colors.textSecondary,
                    ),
                    prefixIcon: Icon(
                      Icons.search,
                      size: 20,
                      color: context.colors.textSecondary,
                    ),
                    suffixIcon: _query.isEmpty
                        ? null
                        : IconButton(
                            onPressed: _clearSearch,
                            tooltip: tr('清空'),
                            icon: const Icon(Icons.close, size: 18),
                          ),
                    filled: true,
                    fillColor: context.colors.surface,
                    isDense: true,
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
              Expanded(
                child: matches.isEmpty
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(28),
                          child: Text(
                            tr(
                              '没有找到这本书\n换个书名或简称试试',
                              'No books found\nTry another name or abbreviation',
                            ),
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 13.5,
                              height: 1.6,
                              color: context.colors.textSecondary,
                            ),
                          ),
                        ),
                      )
                    : ListView(
                        keyboardDismissBehavior:
                            ScrollViewKeyboardDismissBehavior.onDrag,
                        padding: const EdgeInsets.fromLTRB(8, 0, 8, 20),
                        children: <Widget>[
                          if (!searching)
                            ListTile(
                              dense: true,
                              selected: widget.current == null,
                              leading: const Icon(
                                Icons.all_inclusive,
                                size: 20,
                              ),
                              title: Text(allLabel),
                              trailing: widget.current == null
                                  ? Icon(
                                      Icons.check,
                                      size: 20,
                                      color: context.colors.accent,
                                    )
                                  : null,
                              onTap: () => Navigator.of(context).pop(0),
                            ),
                          ..._bookTiles(context, matches),
                        ],
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _bookTiles(BuildContext context, List<BibleBook> books) {
    final List<Widget> tiles = <Widget>[];
    String? lastTestament;
    for (final BibleBook book in books) {
      if (book.testament != lastTestament) {
        lastTestament = book.testament;
        tiles.add(
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
            child: Text(
              book.isOldTestament ? tr('旧约') : tr('新约'),
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                letterSpacing: 1.5,
                color: context.colors.textSecondary,
              ),
            ),
          ),
        );
      }
      final bool selected = widget.current?.id == book.id;
      tiles.add(
        ListTile(
          dense: true,
          selected: selected,
          title: Text(book.nameFor(isEnglish)),
          trailing: selected
              ? Icon(Icons.check, size: 20, color: context.colors.accent)
              : null,
          onTap: () => Navigator.of(context).pop(book.id),
        ),
      );
    }
    return tiles;
  }
}
