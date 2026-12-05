import 'dart:async';

import 'package:flutter/material.dart';

import '../data/api.dart';
import '../data/app_language.dart';
import '../data/models.dart';
import '../data/net_status.dart';
import '../theme/app_theme.dart';
import '../widgets/app_widgets.dart';
import 'episode_page.dart';

/// 系列详情：封面 + 单集列表，单集从后台读。
/// 单集多的时候按页取，滚到底自动加载下一页。
class SeriesDetailPage extends StatefulWidget {
  const SeriesDetailPage({super.key, required this.series});

  final SeriesInfo series;

  @override
  State<SeriesDetailPage> createState() => _SeriesDetailPageState();
}

class _SeriesDetailPageState extends State<SeriesDetailPage> {
  static const int _pageSize = 20;

  final ScrollController _scroll = ScrollController();
  late SeriesInfo _series = widget.series;
  final List<EpisodeInfo> _episodes = <EpisodeInfo>[];
  int _total = 0;
  bool _loading = true;
  bool _loadingMore = false;
  bool _hasMore = true;
  String? _error;
  String? _moreError;

  /// 刷新时 +1，旧请求回来直接丢掉
  int _requestId = 0;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
    _loadFirstPage();
    NetStatus.instance.addListener(_onNetChanged);
  }

  @override
  void dispose() {
    NetStatus.instance.removeListener(_onNetChanged);
    _scroll.removeListener(_onScroll);
    _scroll.dispose();
    super.dispose();
  }

  /// 网一恢复就重新拉最新内容，覆盖缓存
  void _onNetChanged() {
    if (!mounted || NetStatus.instance.offline) return;
    unawaited(_loadFirstPage());
  }

  void _onScroll() {
    if (!_hasMore || _loading || _loadingMore || _moreError != null) return;
    if (!_scroll.hasClients) return;
    final double remaining =
        _scroll.position.maxScrollExtent - _scroll.position.pixels;
    if (remaining <= 320) _loadMore();
  }

  Future<void> _loadFirstPage() async {
    final int request = ++_requestId;
    setState(() {
      // 下拉刷新时保留已有内容，别让整页闪成加载圈
      _loading = _episodes.isEmpty;
      _error = null;
      _moreError = null;
      _hasMore = true;
      _episodes.clear();
    });
    try {
      final SeriesDetail detail = await Api.seriesDetail(
        widget.series.id,
        limit: _pageSize,
        offset: 0,
      );
      if (!mounted || request != _requestId) return;
      setState(() {
        _series = detail.series;
        _total = detail.total;
        _episodes.addAll(detail.episodes);
        _hasMore = detail.hasMore;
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
      final SeriesDetail detail = await Api.seriesDetail(
        widget.series.id,
        limit: _pageSize,
        offset: _episodes.length,
      );
      if (!mounted || request != _requestId) return;
      setState(() {
        _series = detail.series;
        _total = detail.total;
        _episodes.addAll(detail.episodes);
        _hasMore = detail.hasMore;
        _loadingMore = false;
      });
      _loadMoreIfTooShort();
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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(_series.title)),
      body: _buildBody(),
    );
  }

  Widget _buildBody() {
    if (_loading) {
      return const ListSkeleton(count: 5);
    }
    if (_error != null && _episodes.isEmpty) {
      return ErrorView(message: _error!, onRetry: _loadFirstPage);
    }

    final bool done = !_hasMore && _episodes.length > _pageSize ~/ 2;
    final bool showFooter = _loadingMore || _moreError != null || done;
    return RefreshIndicator(
      onRefresh: () => _loadFirstPage(),
      child: ListView.builder(
        controller: _scroll,
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
        itemCount: 1 + _episodes.length + (showFooter ? 1 : 0),
        itemBuilder: (BuildContext context, int index) {
          if (index == 0) return _header();
          final int episodeIndex = index - 1;
          if (episodeIndex >= _episodes.length) {
            return LoadMoreFooter(
              error: _moreError,
              onRetry: _loadMore,
              done: done,
            );
          }
          final EpisodeInfo episode = _episodes[episodeIndex];
          return MediaTile(
            title: episode.episodeNo == null
                ? episode.title
                : tr(
                    '第 ${episode.episodeNo} 讲 · ${episode.title}',
                    'Part ${episode.episodeNo} · ${episode.title}',
                  ),
            subtitle: _episodeSubtitle(episode),
            mark: episode.displayMark,
            colors: AppPalette.cover(episode.id),
            imageUrl: episode.coverUrl,
            onTap: () {
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (BuildContext _) => EpisodePage(episode: episode),
                ),
              );
            },
          );
        },
      ),
    );
  }

  Widget _header() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        PosterCard(
          title: _series.title,
          subtitle: _series.subtitle,
          tag: tr('共 $_total 讲', '$_total episodes'),
          colors: AppPalette.cover(_series.id),
          imageUrl: _series.coverUrl,
        ),
        const SizedBox(height: 22),
        SectionHeader(title: tr('单集（$_total）', 'Episodes ($_total)')),
        const SizedBox(height: 4),
        if (_total == 0)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 24),
            child: EmptyView(
              text: tr('这个系列还没有单集'),
              icon: Icons.queue_music_outlined,
            ),
          ),
        if (_total > 0) const SizedBox(height: 4),
      ],
    );
  }

  static String? _episodeSubtitle(EpisodeInfo episode) {
    final List<String> parts = <String>[
      if (episode.duration != null) episode.duration!,
      if (episode.speaker != null) episode.speaker!,
    ];
    return parts.isEmpty ? null : parts.join(' · ');
  }
}
