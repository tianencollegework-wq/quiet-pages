import 'dart:async';

import 'package:flutter/material.dart';

import '../data/api.dart';
import '../data/app_language.dart';
import '../data/models.dart';
import '../data/net_status.dart';
import '../theme/app_theme.dart';
import '../widgets/app_widgets.dart';
import 'series_detail_page.dart';

/// 内容：默认只有普通 / 特别；后端有生命河内容时才多出这一栏。
/// 系列多的时候按页取，滚到底自动加载下一页。
class ContentPage extends StatefulWidget {
  const ContentPage({super.key});

  @override
  State<ContentPage> createState() => _ContentPageState();
}

class _ContentPageState extends State<ContentPage> {
  static const List<String> _baseCategories = <String>['sermon', 'study'];
  final List<String> _categories = <String>[..._baseCategories];

  List<String> get _tabLabels => _categories
      .map(
        (String category) => switch (category) {
          'study' => tr('特别'),
          'rolcc' => tr('生命河'),
          _ => tr('普通'),
        },
      )
      .toList(growable: false);

  static const int _pageSize = 20;

  int _tab = 0;
  final ScrollController _scroll = ScrollController();
  final List<SeriesInfo> _items = <SeriesInfo>[];
  bool _loading = true;
  bool _loadingMore = false;
  bool _hasMore = true;
  String? _error;
  String? _moreError;

  /// 切分类或下拉刷新时 +1，旧请求回来直接丢掉，避免两类的数据串在一起
  int _requestId = 0;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
    _loadFirstPage();
    unawaited(_loadRolccTab());
    NetStatus.instance.addListener(_onNetChanged);
  }

  @override
  void dispose() {
    NetStatus.instance.removeListener(_onNetChanged);
    _scroll.removeListener(_onScroll);
    _scroll.dispose();
    super.dispose();
  }

  /// 只有后端真的有生命河系列时才显示这一栏，新小组默认就是两栏。
  Future<void> _loadRolccTab() async {
    if (_categories.contains('rolcc')) return;
    try {
      final List<SeriesInfo> page = await Api.series(
        category: 'rolcc',
        limit: 1,
        offset: 0,
      );
      if (!mounted || page.isEmpty) return;
      setState(() => _categories.add('rolcc'));
    } catch (_) {
      // 取不到就保持默认两栏，不影响正常内容
    }
  }

  /// 网一恢复就重新拉最新内容，覆盖缓存
  void _onNetChanged() {
    if (!mounted || NetStatus.instance.offline) return;
    unawaited(_loadFirstPage(keepExisting: true));
    unawaited(_loadRolccTab());
  }

  void _onScroll() {
    if (!_hasMore || _loading || _loadingMore || _moreError != null) return;
    if (!_scroll.hasClients) return;
    final double remaining =
        _scroll.position.maxScrollExtent - _scroll.position.pixels;
    if (remaining <= 320) _loadMore();
  }

  Future<void> _loadFirstPage({bool keepExisting = false}) async {
    final int request = ++_requestId;
    setState(() {
      // 下拉刷新 / 联网恢复时保留旧内容，别让整页闪成骨架
      _loading = !keepExisting || _items.isEmpty;
      _error = null;
      _moreError = null;
      _hasMore = true;
      if (!keepExisting) _items.clear();
    });
    try {
      final List<SeriesInfo> page = await Api.series(
        category: _categories[_tab],
        limit: _pageSize,
        offset: 0,
      );
      if (!mounted || request != _requestId) return;
      setState(() {
        _items
          ..clear()
          ..addAll(page);
        _hasMore = page.length >= _pageSize;
        _loading = false;
      });
      _loadMoreIfTooShort();
    } catch (error) {
      if (!mounted || request != _requestId) return;
      setState(() {
        _loading = false;
        _error = apiErrorMessage(error);
      });
    }
  }

  Future<void> _loadMore() async {
    if (_loadingMore || !_hasMore) return;
    final int request = _requestId;
    setState(() {
      _loadingMore = true;
      _moreError = null;
    });
    try {
      final List<SeriesInfo> page = await Api.series(
        category: _categories[_tab],
        limit: _pageSize,
        offset: _items.length,
      );
      if (!mounted || request != _requestId) return;
      setState(() {
        _items.addAll(page);
        _hasMore = page.length >= _pageSize;
        _loadingMore = false;
      });
    } catch (error) {
      if (!mounted || request != _requestId) return;
      setState(() {
        _loadingMore = false;
        _moreError = apiErrorMessage(error);
      });
    }
  }

  /// 一页内容不够铺满屏幕时不会触发滚动，这里主动补一页
  void _loadMoreIfTooShort() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_hasMore || _loadingMore) return;
      if (!_scroll.hasClients) return;
      if (_scroll.position.maxScrollExtent <= 0) _loadMore();
    });
  }

  void _switchTab(int index) {
    if (index == _tab) return;
    setState(() => _tab = index);
    _loadFirstPage();
  }

  /// 下拉刷新：这一栏从头再取一次，顺便看看有没有新增生命河内容
  Future<void> _refresh() async {
    unawaited(_loadRolccTab());
    await _loadFirstPage(keepExisting: true);
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: <Widget>[
        SegmentedTabs(tabs: _tabLabels, index: _tab, onChanged: _switchTab),
        Expanded(child: _buildBody()),
      ],
    );
  }

  Widget _buildBody() {
    if (_loading) {
      return const ListSkeleton(count: 5);
    }
    if (_error != null && _items.isEmpty) {
      return ErrorView(message: _error!, onRetry: _loadFirstPage);
    }
    if (_items.isEmpty) {
      return RefreshIndicator(
        onRefresh: _refresh,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          children: <Widget>[
            const SizedBox(height: 80),
            EmptyView(text: tr('这一类还没有内容'), icon: Icons.library_books_outlined),
          ],
        ),
      );
    }

    final bool done = !_hasMore && _items.length > _pageSize ~/ 2;
    final bool showFooter = _loadingMore || _moreError != null || done;
    return RefreshIndicator(
      onRefresh: _refresh,
      child: ListView.separated(
        controller: _scroll,
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        itemCount: _items.length + (showFooter ? 1 : 0),
        separatorBuilder: (BuildContext context, int index) =>
            Divider(height: 1, color: context.colors.divider),
        itemBuilder: (BuildContext context, int index) {
          if (index >= _items.length) {
            return LoadMoreFooter(
              error: _moreError,
              onRetry: _loadMore,
              done: done,
            );
          }
          final SeriesInfo series = _items[index];
          final String? subtitle = series.subtitle;
          final String count = series.episodeCount > 0
              ? tr(
                  '共 ${series.episodeCount} 讲',
                  '${series.episodeCount} episodes',
                )
              : tr('即将上线', 'Coming soon');
          return MediaTile(
            title: series.title,
            subtitle: subtitle == null ? count : '$subtitle · $count',
            mark: series.displayMark,
            colors: AppPalette.cover(series.id),
            imageUrl: series.coverUrl,
            onTap: () {
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (BuildContext _) => SeriesDetailPage(series: series),
                ),
              );
            },
          );
        },
      ),
    );
  }
}
