import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../data/ai_availability.dart';
import '../data/ai_nav.dart';
import '../data/app_language.dart';
import '../data/bible_books.dart';
import '../data/bible_prefs.dart';
import '../data/bible_reference.dart';
import '../data/bible_repository.dart';
import '../data/bible_selection.dart';
import '../theme/app_theme.dart';
import '../widgets/app_widgets.dart';
import 'ai_chat_page.dart';

/// 读经页：一节一行；长按可复制、分享经文卡片或问小青。
/// 底部翻章，右上角调字号。
class BibleReaderPage extends StatefulWidget {
  const BibleReaderPage({
    super.key,
    required this.book,
    required this.chapter,
    this.verse,
    this.largeText = false,
  });

  final BibleBook book;
  final int chapter;

  /// 从搜索点进来时要定位的节号；普通阅读不传。
  final int? verse;

  /// 聚会读经：一进来就用大字，不改平时的字号。
  final bool largeText;

  @override
  State<BibleReaderPage> createState() => _BibleReaderPageState();
}

class _BibleReaderPageState extends State<BibleReaderPage> {
  late BibleBook _book = widget.book;
  late int _chapter = widget.chapter;
  late Future<List<List<String>>> _future;
  bool _english = false;
  double _fontSize = BiblePrefs.defaultFontSize;
  int? _highlightedVerse;
  int? _selectedVerse;
  int? _pendingVerse;
  Timer? _highlightTimer;
  final Map<int, GlobalKey> _verseKeys = <int, GlobalKey>{};

  @override
  void initState() {
    super.initState();
    _english = isEnglish;
    _pendingVerse = widget.verse;
    _fontSize = widget.largeText ? 22 : BiblePrefs.defaultFontSize;
    _future = _load();
    BibleSelection.set(this, BibleReference(book: _book, chapter: _chapter));
    _restoreFontSize();
  }

  @override
  void dispose() {
    _highlightTimer?.cancel();
    BibleSelection.clear(this);
    super.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // 阅读中切换语言时，换成另一套经文重新加载，章节位置不变。
    if (isEnglish != _english) {
      _english = isEnglish;
      _future = _load();
    }
  }

  Future<List<List<String>>> _load() {
    BiblePrefs.saveLastRead(_book.id, _chapter);
    return BibleRepository.loadBook(_book.id, english: _english);
  }

  Future<void> _restoreFontSize() async {
    if (widget.largeText) return;
    final double size = await BiblePrefs.fontSize();
    if (!mounted) return;
    setState(() => _fontSize = size);
  }

  bool get _canPrev => _chapter > 1 || _book.id > 1;
  bool get _canNext => _chapter < _book.chapters || _book.id < 66;

  void _turn(int direction) {
    final BibleBook? nextBook = direction > 0
        ? bibleBookById(_book.id + 1)
        : bibleBookById(_book.id - 1);

    setState(() {
      if (direction > 0) {
        if (_chapter < _book.chapters) {
          _chapter += 1;
        } else if (nextBook != null) {
          _book = nextBook;
          _chapter = 1;
        }
      } else if (_chapter > 1) {
        _chapter -= 1;
      } else if (nextBook != null) {
        _book = nextBook;
        _chapter = nextBook.chapters;
      }
      _future = _load();
      _pendingVerse = null;
      _highlightedVerse = null;
      _selectedVerse = null;
      _verseKeys.clear();
    });
    _highlightTimer?.cancel();
    BibleSelection.set(this, BibleReference(book: _book, chapter: _chapter));
  }

  void _changeFont(double delta) {
    final double next = (_fontSize + delta)
        .clamp(BiblePrefs.minFontSize, BiblePrefs.maxFontSize)
        .toDouble();
    if (next == _fontSize) return;
    setState(() => _fontSize = next);
    // 聚会大字模式只影响这一次，不改平时的字号
    if (!widget.largeText) BiblePrefs.saveFontSize(next);
  }

  Future<void> _copyVerse(int number, String text) async {
    final String bookName = _book.nameFor(_english);
    await Clipboard.setData(
      ClipboardData(text: '$bookName $_chapter:$number $text'),
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          tr(
            '已复制 $bookName $_chapter:$number',
            'Copied $bookName $_chapter:$number',
          ),
        ),
        duration: const Duration(seconds: 1),
      ),
    );
  }

  /// 长按经节：复制、分享卡片，或直接带着这节问小青。
  Future<void> _showVerseActions(int number, String text) async {
    unawaited(HapticFeedback.mediumImpact());
    final String reference = '${_book.nameFor(_english)} $_chapter:$number';
    final _VerseAction? action = await showModalBottomSheet<_VerseAction>(
      context: context,
      backgroundColor: Colors.transparent,
      useSafeArea: true,
      builder: (BuildContext context) => _VerseActionSheet(
        reference: reference,
        verse: text,
      ),
    );
    if (!mounted || action == null) return;
    switch (action) {
      case _VerseAction.copy:
        await _copyVerse(number, text);
      case _VerseAction.share:
        await _showVerseCard(number, text);
      case _VerseAction.ask:
        await _askXiaoqing(number);
    }
  }

  Future<void> _showVerseCard(int number, String text) async {
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (BuildContext context) => _VerseCardSheet(
        reference: '${_book.nameFor(_english)} $_chapter:$number',
        translation: _english ? 'WEB' : '和合本',
        verse: text,
        english: _english,
      ),
    );
  }

  Future<void> _askXiaoqing(int number) async {
    if (!AiAvailability.enabled.value) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(tr('小青暂时没有开启'))),
      );
      return;
    }
    final BibleReference reference = BibleReference(
      book: _book,
      chapter: _chapter,
      verse: number,
    );
    setState(() {
      _selectedVerse = number;
      _highlightedVerse = null;
    });
    BibleSelection.set(this, reference);
    final String? target = await AiChatPage.show(
      context,
      'bible',
      bibleRef: reference,
    );
    if (target == null || !mounted) return;
    await AiNav.handler?.call(target);
  }

  /// 轻点经节：选中后悬浮小青会带着这节经文打开聊天。再点一次取消。
  void _selectVerse(int number) {
    unawaited(HapticFeedback.selectionClick());
    _highlightTimer?.cancel();
    setState(() {
      _selectedVerse = _selectedVerse == number ? null : number;
      _highlightedVerse = null;
    });
    BibleSelection.set(
      this,
      BibleReference(
        book: _book,
        chapter: _chapter,
        verse: _selectedVerse,
      ),
    );
  }

  void _scrollToVerse(int number) {
    if (!mounted) return;
    final BuildContext? target = _verseKeys[number]?.currentContext;
    if (target == null) return;
    unawaited(
      Scrollable.ensureVisible(
        target,
        alignment: 0.18,
        duration: const Duration(milliseconds: 320),
        curve: Curves.easeOut,
      ),
    );
    _showHighlight(number);
  }

  void _showHighlight(int number) {
    _highlightTimer?.cancel();
    setState(() => _highlightedVerse = number);
    _highlightTimer = Timer(const Duration(seconds: 4), () {
      if (!mounted) return;
      setState(() => _highlightedVerse = null);
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text('${_book.nameFor(_english)} $_chapter'),
        actions: <Widget>[
          IconButton(
            onPressed: _fontSize > BiblePrefs.minFontSize
                ? () => _changeFont(-1)
                : null,
            icon: const Icon(Icons.text_decrease, size: 22),
            tooltip: tr('缩小字号'),
          ),
          IconButton(
            onPressed: _fontSize < BiblePrefs.maxFontSize
                ? () => _changeFont(1)
                : null,
            icon: const Icon(Icons.text_increase, size: 22),
            tooltip: tr('放大字号'),
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: FutureBuilder<List<List<String>>>(
        future: _future,
        builder:
            (BuildContext context, AsyncSnapshot<List<List<String>>> snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting) {
                return Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      const CircularProgressIndicator(),
                      const SizedBox(height: 14),
                      Text(
                        tr('正在打开经文…'),
                        style: TextStyle(
                          fontSize: 13,
                          color: context.colors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                );
              }

              final List<List<String>>? chapters = snapshot.data;
              if (snapshot.hasError ||
                  chapters == null ||
                  _chapter > chapters.length) {
                return ErrorView(
                  message: tr('这一章暂时读不出来'),
                  onRetry: () => setState(() {
                    _future = _load();
                  }),
                );
              }

              final List<String> verses = chapters[_chapter - 1];
              final int? pending = _pendingVerse;
              if (pending != null) {
                _pendingVerse = null;
                final int target = pending
                    .clamp(1, verses.isEmpty ? 1 : verses.length)
                    .toInt();
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  _scrollToVerse(target);
                });
              }
              return SingleChildScrollView(
                key: ValueKey<String>('${_book.id}-$_chapter'),
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Text(
                      tr('第 $_chapter 章', 'Chapter $_chapter'),
                      style: TextStyle(
                        fontSize: 12.5,
                        letterSpacing: 2,
                        color: context.colors.textSecondary,
                      ),
                    ),
                    if (_selectedVerse != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Row(
                          children: <Widget>[
                            Icon(
                              Icons.menu_book_rounded,
                              size: 14,
                              color: context.colors.accent,
                            ),
                            const SizedBox(width: 5),
                            Expanded(
                              child: Text(
                                tr(
                                  '已选 $_chapter:$_selectedVerse · 点小青提问',
                                  'Selected $_chapter:$_selectedVerse · tap QJW AI',
                                ),
                                style: TextStyle(
                                  fontSize: 12,
                                  color: context.colors.accent,
                                ),
                              ),
                            ),
                            GestureDetector(
                              onTap: () => _selectVerse(_selectedVerse!),
                              child: Text(
                                tr('取消', 'Clear'),
                                style: TextStyle(
                                  fontSize: 12,
                                  color: context.colors.textSecondary,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    const SizedBox(height: 10),
                    ...List<Widget>.generate(verses.length, (int index) {
                      final int number = index + 1;
                      final String text = verses[index];
                      // WEB 有个别空节，只占节号不显示内容。
                      if (text.trim().isEmpty) return const SizedBox.shrink();
                      return Container(
                        key: _verseKeys.putIfAbsent(number, () => GlobalKey()),
                        decoration: BoxDecoration(
                          color: _selectedVerse == number
                              ? context.colors.accent.withValues(alpha: 0.14)
                              : _highlightedVerse == number
                              ? context.colors.accent.withValues(alpha: 0.12)
                              : Colors.transparent,
                          border: _selectedVerse == number
                              ? Border.all(
                                  color: context.colors.accent.withValues(
                                    alpha: 0.35,
                                  ),
                                )
                              : null,
                          borderRadius: const BorderRadius.all(
                            Radius.circular(6),
                          ),
                        ),
                        child: _VerseLine(
                          number: number,
                          text: text,
                          fontSize: _fontSize,
                          onTap: () => _selectVerse(number),
                          onLongPress: () => _showVerseActions(number, text),
                        ),
                      );
                    }),
                    const SizedBox(height: 18),
                    Center(
                      child: Text(
                        tr('轻点经节选中，点小青提问；长按复制、分享', 'Tap a verse to select it for QJW AI; long-press to copy or share.'),
                        style: TextStyle(
                          fontSize: 11.5,
                          color: context.colors.textSecondary,
                        ),
                      ),
                    ),
                  ],
                ),
              );
            },
      ),
      bottomNavigationBar: _ChapterNav(
        canPrev: _canPrev,
        canNext: _canNext,
        chapter: _chapter,
        total: _book.chapters,
        onPrev: () => _turn(-1),
        onNext: () => _turn(1),
      ),
    );
  }
}

class _VerseLine extends StatelessWidget {
  const _VerseLine({
    required this.number,
    required this.text,
    required this.fontSize,
    required this.onTap,
    required this.onLongPress,
  });

  final int number;
  final String text;
  final double fontSize;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      onLongPress: onLongPress,
      behavior: HitTestBehavior.opaque,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            SizedBox(
              width: 27,
              child: Padding(
                padding: const EdgeInsets.only(top: 3),
                child: Text(
                  '$number',
                  style: TextStyle(
                    fontSize: fontSize * 0.62,
                    height: 1.2,
                    fontWeight: FontWeight.w600,
                    color: context.colors.textSecondary,
                  ),
                ),
              ),
            ),
            Expanded(
              child: Text(
                text,
                style: TextStyle(
                  fontSize: fontSize,
                  height: 1.85,
                  color: context.colors.textPrimary,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

enum _VerseAction { copy, share, ask }

class _VerseActionSheet extends StatelessWidget {
  const _VerseActionSheet({required this.reference, required this.verse});

  final String reference;
  final String verse;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    return Padding(
      padding: const EdgeInsets.all(10),
      child: Material(
        color: colors.bar,
        borderRadius: BorderRadius.circular(24),
        clipBehavior: Clip.antiAlias,
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              const SizedBox(height: 9),
              Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: colors.hairline,
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 14, 10, 8),
                child: Row(
                  children: <Widget>[
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            reference,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: colors.accent,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            verse,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 14,
                              height: 1.55,
                              color: colors.textPrimary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.of(context).pop(),
                      icon: Icon(Icons.close, color: colors.textSecondary),
                      tooltip: tr('关闭', 'Close'),
                    ),
                  ],
                ),
              ),
              Divider(height: 1, color: colors.divider),
              _VerseActionTile(
                icon: Icons.copy_rounded,
                title: tr('复制经文', 'Copy verse'),
                subtitle: tr('复制经文和出处', 'Copy the verse and reference'),
                onTap: () => Navigator.of(context).pop(_VerseAction.copy),
              ),
              _VerseActionTile(
                icon: Icons.ios_share_rounded,
                title: tr('分享经文卡片', 'Share verse card'),
                subtitle: tr('生成一张带青椒味标识的图片', 'Create a card with the QJW mark'),
                onTap: () => Navigator.of(context).pop(_VerseAction.share),
              ),
              _VerseActionTile(
                icon: Icons.chat_bubble_outline_rounded,
                title: tr('问小青', 'Ask QJW Assistant'),
                subtitle: tr('带着这节经文继续问', 'Continue with this verse in chat'),
                onTap: () => Navigator.of(context).pop(_VerseAction.ask),
              ),
              const SizedBox(height: 8),
            ],
          ),
        ),
      ),
    );
  }
}

class _VerseActionTile extends StatelessWidget {
  const _VerseActionTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
        child: Row(
          children: <Widget>[
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: colors.accent.withValues(alpha: 0.10),
                borderRadius: BorderRadius.circular(11),
              ),
              child: Icon(icon, size: 19, color: colors.accent),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w600,
                      color: colors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: TextStyle(
                      fontSize: 11.5,
                      color: colors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
            Icon(Icons.chevron_right, size: 20, color: colors.textSecondary),
          ],
        ),
      ),
    );
  }
}

class _VerseCardSheet extends StatefulWidget {
  const _VerseCardSheet({
    required this.reference,
    required this.translation,
    required this.verse,
    required this.english,
  });

  final String reference;
  final String translation;
  final String verse;
  final bool english;

  @override
  State<_VerseCardSheet> createState() => _VerseCardSheetState();
}

class _VerseCardSheetState extends State<_VerseCardSheet> {
  final GlobalKey _cardKey = GlobalKey();
  bool _sharing = false;

  String get _caption {
    final String brand = widget.english ? 'QJW' : '青椒味 · QJW';
    return '${widget.reference}\n${widget.verse}\n\n$brand';
  }

  Future<void> _share() async {
    if (_sharing) return;
    setState(() => _sharing = true);
    try {
      // 预览可以先出现，真正抓图前再确保 logo 已经解码，避免分享出去是空白角标。
      try {
        await precacheImage(const AssetImage('assets/logo.webp'), context);
      } catch (_) {
        // 没有 logo 也不阻塞分享。
      }
      await WidgetsBinding.instance.endOfFrame;
      final BuildContext? cardContext = _cardKey.currentContext;
      final RenderObject? renderObject = cardContext?.findRenderObject();
      if (renderObject is! RenderRepaintBoundary) {
        throw StateError('verse card is not ready');
      }
      final ui.Image image = await renderObject.toImage(pixelRatio: 3);
      final ByteData? data = await image.toByteData(
        format: ui.ImageByteFormat.png,
      );
      image.dispose();
      if (data == null) throw StateError('verse card png is empty');

      final Directory tempDir = await getTemporaryDirectory();
      final File file = File(
        '${tempDir.path}/qjw_verse_${DateTime.now().microsecondsSinceEpoch}.png',
      );
      await file.writeAsBytes(data.buffer.asUint8List(), flush: true);
      if (!mounted) return;

      final RenderBox? box = context.findRenderObject() as RenderBox?;
      final ShareResult result = await SharePlus.instance.share(
        ShareParams(
          files: <XFile>[XFile(file.path, mimeType: 'image/png')],
          text: _caption,
          subject: widget.english ? 'QJW · Verse card' : '青椒味 · 经文卡片',
          title: widget.english ? 'QJW · Verse card' : '青椒味 · 经文卡片',
          sharePositionOrigin: box == null
              ? null
              : box.localToGlobal(Offset.zero) & box.size,
        ),
      );
      if (!mounted) return;
      if (result.status == ShareResultStatus.unavailable) {
        await Clipboard.setData(ClipboardData(text: _caption));
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(tr('分享面板用不了，经文已复制'))),
        );
      }
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(tr('卡片暂时分享不了，请再试一次'))),
      );
    } finally {
      if (mounted) setState(() => _sharing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    final double width = (MediaQuery.sizeOf(context).width - 48)
        .clamp(240.0, 340.0)
        .toDouble();
    return Padding(
      padding: const EdgeInsets.all(10),
      child: Material(
        color: colors.bar,
        borderRadius: BorderRadius.circular(24),
        clipBehavior: Clip.antiAlias,
        child: SafeArea(
          top: false,
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 9, 16, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: colors.hairline,
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        tr('分享经文卡片', 'Share verse card'),
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: colors.textPrimary,
                        ),
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.of(context).maybePop(),
                      icon: Icon(Icons.close, color: colors.textSecondary),
                      tooltip: tr('关闭', 'Close'),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                SizedBox(
                  width: width,
                  child: AspectRatio(
                    aspectRatio: 3 / 4,
                    child: RepaintBoundary(
                      key: _cardKey,
                      child: _VerseShareCard(
                        reference: widget.reference,
                        translation: widget.translation,
                        verse: widget.verse,
                        english: widget.english,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                SizedBox(
                  width: width,
                  child: FilledButton.icon(
                    onPressed: _sharing ? null : _share,
                    icon: _sharing
                        ? const SizedBox(
                            width: 17,
                            height: 17,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.ios_share_rounded, size: 19),
                    label: Text(
                      _sharing
                          ? tr('正在准备…', 'Preparing…')
                          : tr('分享到其他 App', 'Share to another app'),
                    ),
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFF173A2A),
                      foregroundColor: const Color(0xFFFFFBF4),
                      minimumSize: const Size.fromHeight(50),
                      shape: const RoundedRectangleBorder(
                        borderRadius: AppRadius.pill,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  tr(
                    '卡片包含青椒味标识，可直接发给朋友',
                    'The card includes the QJW mark, ready to send',
                  ),
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 11.5, color: colors.textSecondary),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _VerseShareCard extends StatelessWidget {
  const _VerseShareCard({
    required this.reference,
    required this.translation,
    required this.verse,
    required this.english,
  });

  final String reference;
  final String translation;
  final String verse;
  final bool english;

  static const Color _paper = Color(0xFFFFFBF3);
  static const Color _paperDeep = Color(0xFFF2E7D6);
  static const Color _ink = Color(0xFF173A2A);
  static const Color _inkSoft = Color(0xFF486152);
  static const Color _gold = Color(0xFFB38745);

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(7),
      color: _paperDeep,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(22),
        child: DecoratedBox(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: <Color>[_paper, Color(0xFFF9F1E4), _paperDeep],
            ),
          ),
          child: Stack(
            children: <Widget>[
              Positioned(
                top: -64,
                right: -52,
                child: Container(
                  width: 190,
                  height: 190,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: RadialGradient(
                      colors: <Color>[
                        const Color(0xFF7ACB4B).withValues(alpha: 0.20),
                        const Color(0xFF7ACB4B).withValues(alpha: 0),
                      ],
                    ),
                  ),
                ),
              ),
              Positioned(
                bottom: -76,
                left: -64,
                child: Container(
                  width: 210,
                  height: 210,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: RadialGradient(
                      colors: <Color>[
                        _gold.withValues(alpha: 0.14),
                        _gold.withValues(alpha: 0),
                      ],
                    ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(22, 20, 22, 17),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        ClipRRect(
                          borderRadius: BorderRadius.circular(9),
                          child: Image.asset(
                            'assets/logo.webp',
                            width: 36,
                            height: 36,
                            fit: BoxFit.cover,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              english ? 'QJW' : '青椒味',
                              style: const TextStyle(
                                color: _ink,
                                fontSize: 16,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 0.3,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              english ? 'VERSE CARD' : '经文卡片',
                              style: TextStyle(
                                color: _gold.withValues(alpha: 0.95),
                                fontSize: 8.5,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 1.9,
                              ),
                            ),
                          ],
                        ),
                        const Spacer(),
                        Icon(
                          Icons.auto_stories_outlined,
                          size: 18,
                          color: _inkSoft.withValues(alpha: 0.65),
                        ),
                      ],
                    ),
                    const SizedBox(height: 18),
                    Text(
                      '“',
                      style: TextStyle(
                        color: _gold.withValues(alpha: 0.78),
                        fontFamily: 'serif',
                        fontSize: 52,
                        height: 0.9,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Expanded(
                      child: LayoutBuilder(
                        builder:
                            (BuildContext context, BoxConstraints constraints) {
                              return Align(
                                alignment: Alignment.topLeft,
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  alignment: Alignment.topLeft,
                                  child: SizedBox(
                                    width: constraints.maxWidth,
                                    child: Text(
                                      verse,
                                      style: const TextStyle(
                                        color: _ink,
                                        fontFamily: 'serif',
                                        fontSize: 20,
                                        height: 1.65,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                ),
                              );
                            },
                      ),
                    ),
                    const SizedBox(height: 13),
                    Container(width: 36, height: 1.5, color: _gold),
                    const SizedBox(height: 10),
                    Text(
                      reference,
                      style: const TextStyle(
                        color: _ink,
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      translation,
                      style: TextStyle(
                        color: _inkSoft.withValues(alpha: 0.85),
                        fontSize: 9.5,
                        letterSpacing: 1.3,
                      ),
                    ),
                    const SizedBox(height: 16),
                    Row(
                      children: <Widget>[
                        Container(width: 16, height: 1, color: _gold),
                        const SizedBox(width: 8),
                        Text(
                          english
                              ? 'QJW · READ WITH US'
                              : '青椒味 · QJW · 一起读经',
                          style: TextStyle(
                            color: _inkSoft.withValues(alpha: 0.85),
                            fontSize: 8.5,
                            letterSpacing: 0.9,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ChapterNav extends StatelessWidget {
  const _ChapterNav({
    required this.canPrev,
    required this.canNext,
    required this.chapter,
    required this.total,
    required this.onPrev,
    required this.onNext,
  });

  final bool canPrev;
  final bool canNext;
  final int chapter;
  final int total;
  final VoidCallback onPrev;
  final VoidCallback onNext;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: context.colors.bar,
        border: Border(top: BorderSide(color: context.colors.divider)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
          child: Row(
            children: <Widget>[
              TextButton.icon(
                onPressed: canPrev ? onPrev : null,
                icon: const Icon(Icons.chevron_left, size: 20),
                label: Text(tr('上一章')),
              ),
              Expanded(
                child: Text(
                  '$chapter / $total',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 12.5,
                    color: context.colors.textSecondary,
                  ),
                ),
              ),
              TextButton.icon(
                onPressed: canNext ? onNext : null,
                iconAlignment: IconAlignment.end,
                icon: const Icon(Icons.chevron_right, size: 20),
                label: Text(tr('下一章')),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
