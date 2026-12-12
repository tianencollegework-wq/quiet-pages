import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../data/api.dart';
import '../data/app_language.dart';
import '../data/models.dart';
import '../data/net_status.dart';
import '../theme/app_theme.dart';
import '../widgets/app_widgets.dart';
import '../widgets/text_blocks.dart';
import 'episode_page.dart';

/// 讲员详情：不是简历页，底部接着 TA 讲过的单集，看完就能听。
/// 单集多的时候按页取，滚到底自动加载下一页。
class SpeakerPage extends StatefulWidget {
  const SpeakerPage({super.key, required this.speakerId});

  final int speakerId;

  @override
  State<SpeakerPage> createState() => _SpeakerPageState();
}

class _SpeakerPageState extends State<SpeakerPage> {
  static const int _pageSize = 20;

  final ScrollController _scroll = ScrollController();
  SpeakerInfo? _speaker;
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
    unawaited(_loadFirstPage());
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
      final SpeakerInfo speaker = await Api.speaker(
        widget.speakerId,
        limit: _pageSize,
        offset: 0,
      );
      if (!mounted || request != _requestId) return;
      setState(() {
        _speaker = speaker;
        _total = speaker.total;
        _episodes.addAll(speaker.episodes);
        _hasMore = speaker.hasMore;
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
      final SpeakerInfo speaker = await Api.speaker(
        widget.speakerId,
        limit: _pageSize,
        offset: _episodes.length,
      );
      if (!mounted || request != _requestId) return;
      setState(() {
        _speaker = speaker;
        _total = speaker.total;
        _episodes.addAll(speaker.episodes);
        _hasMore = speaker.hasMore;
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
    final SpeakerInfo? speaker = _speaker;
    return Scaffold(
      appBar: AppBar(title: Text(speaker?.name ?? tr('讲员'))),
      body: _body(speaker),
    );
  }

  Widget _body(SpeakerInfo? speaker) {
    if (_loading) return const ListSkeleton(count: 4);
    if (_error != null && _episodes.isEmpty) {
      return ErrorView(
        message: _error!,
        onRetry: () => unawaited(_loadFirstPage()),
      );
    }
    if (speaker == null) {
      return ErrorView(
        message: tr('讲员资料暂时打不开'),
        onRetry: () => unawaited(_loadFirstPage()),
      );
    }

    final bool done = !_hasMore && _episodes.length > _pageSize ~/ 2;
    final bool showFooter = _loadingMore || _moreError != null || done;
    return RefreshIndicator(
      onRefresh: _loadFirstPage,
      child: ListView.builder(
        controller: _scroll,
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 36),
        itemCount: 1 + _episodes.length + (showFooter ? 1 : 0),
        itemBuilder: (BuildContext context, int index) {
          if (index == 0) return _header(speaker);
          final int episodeIndex = index - 1;
          if (episodeIndex >= _episodes.length) {
            return LoadMoreFooter(
              error: _moreError,
              onRetry: _loadMore,
              done: done,
            );
          }
          return _episodeTile(_episodes[episodeIndex]);
        },
      ),
    );
  }

  Widget _header(SpeakerInfo speaker) {
    final String? role = speaker.role;
    final String? focus = speaker.focus;
    // 后台存的是 brother / sister，页面上只显示“弟兄 / 姊妹”
    final String gender = genderLabel(speaker.gender);
    final bool hasDetails =
        speaker.bio != null ||
        speaker.courses != null ||
        speaker.background != null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            SpeakerAvatar(
              name: speaker.name,
              imageUrl: speaker.imageUrl,
              size: 84,
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    speaker.name,
                    style: const TextStyle(
                      fontSize: 24,
                      height: 1.2,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  if (role != null) ...<Widget>[
                    const SizedBox(height: 5),
                    Text(
                      role,
                      style: TextStyle(
                        fontSize: 13.5,
                        color: context.colors.textSecondary,
                      ),
                    ),
                  ],
                  if (gender.isNotEmpty || focus != null) ...<Widget>[
                    const SizedBox(height: 9),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: <Widget>[
                        if (gender.isNotEmpty) _SpeakerChip(text: gender),
                        if (focus != null) _SpeakerChip(text: focus),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
        if (speaker.bio != null)
          _section(title: tr('个人简介'), child: ParagraphText(speaker.bio!)),
        if (speaker.courses != null)
          _section(title: tr('代表课程与主题'), child: BulletLines(speaker.courses!)),
        if (speaker.background != null)
          _section(
            title: tr('专业背景 / 社会职务'),
            child: BulletLines(speaker.background!),
          ),
        if (!hasDetails && _total == 0) ...<Widget>[
          const SizedBox(height: 40),
          EmptyView(text: tr('这位讲员的详细资料正在整理'), icon: Icons.person_outline),
        ],
        if (_total > 0) ...<Widget>[
          const SizedBox(height: 28),
          SectionHeader(title: tr('讲过的单集（$_total）', 'Episodes ($_total)')),
          const SizedBox(height: 4),
        ],
      ],
    );
  }

  Widget _episodeTile(EpisodeInfo episode) {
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
        unawaited(
          Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (BuildContext _) => EpisodePage(episode: episode),
            ),
          ),
        );
      },
    );
  }

  Widget _section({required String title, required Widget child}) {
    return Container(
      margin: const EdgeInsets.only(top: 16),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
      decoration: BoxDecoration(
        color: context.colors.surface,
        borderRadius: AppRadius.card,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Text(
            title,
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 10),
          child,
        ],
      ),
    );
  }

  static String? _episodeSubtitle(EpisodeInfo episode) {
    final List<String> parts = <String>[
      if (episode.seriesTitle != null) episode.seriesTitle!,
      if (episode.duration != null) episode.duration!,
    ];
    return parts.isEmpty ? null : parts.join(' · ');
  }
}

class _SpeakerChip extends StatelessWidget {
  const _SpeakerChip({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: context.colors.surfaceHigh,
        borderRadius: AppRadius.pill,
      ),
      child: Text(
        text,
        style: TextStyle(fontSize: 11.5, color: context.colors.textSecondary),
      ),
    );
  }
}

/// 讲员的头像：有照片显示照片，没有就用姓名首字做占位。
class SpeakerAvatar extends StatelessWidget {
  const SpeakerAvatar({
    super.key,
    required this.name,
    this.imageUrl,
    this.size = 52,
  });

  final String name;
  final String? imageUrl;
  final double size;

  @override
  Widget build(BuildContext context) {
    final BorderRadius radius = BorderRadius.circular(size * 0.28);
    final Widget fallback = Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        borderRadius: radius,
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: <Color>[Color(0xFF14322E), Color(0xFF2C6B3F)],
        ),
      ),
      child: Text(
        name.isEmpty ? tr('讲', 'S') : name.substring(0, 1),
        style: TextStyle(
          fontSize: size * 0.36,
          fontWeight: FontWeight.w700,
          color: Colors.white,
        ),
      ),
    );

    final String? url = imageUrl?.trim();
    if (url == null || url.isEmpty) return fallback;
    return ClipRRect(
      borderRadius: radius,
      child: CachedNetworkImage(
        imageUrl: url,
        width: size,
        height: size,
        fit: BoxFit.cover,
        httpHeaders: imageHeaders(url),
        placeholder: (BuildContext _, String _) => fallback,
        errorWidget: (BuildContext _, String _, Object _) => fallback,
      ),
    );
  }
}
