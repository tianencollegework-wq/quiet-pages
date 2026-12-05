import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../data/app_language.dart';
import '../data/bible_reference.dart';
import '../data/models.dart';
import '../theme/app_theme.dart';
import '../widgets/app_widgets.dart';
import '../widgets/bible_passage.dart';
import '../widgets/inline_audio_player.dart';
import '../widgets/inline_video_player.dart';
import '../widgets/pdf_resource_view.dart';
import '../widgets/web_page_view.dart';
import '../widgets/youtube_player_view.dart';
import 'speaker_page.dart';

/// 单集详情：封面 + 音视频入口 + 本讲简介 + 本讲资料。
/// 音频、视频和 YouTube 都在这里播放；PDF 用 App 内阅读器，网页仍内嵌。
class EpisodePage extends StatefulWidget {
  const EpisodePage({super.key, required this.episode});

  final EpisodeInfo episode;

  @override
  State<EpisodePage> createState() => _EpisodePageState();
}

class _EpisodePageState extends State<EpisodePage> {
  final GlobalKey<InlineAudioPlayerState> _audioKey =
      GlobalKey<InlineAudioPlayerState>();

  EpisodeInfo get episode => widget.episode;

  bool get _isInlineAudio => episode.hasMedia && episode.mediaType == 'audio';
  bool get _isInlineVideo => episode.hasMedia && episode.mediaType == 'video';
  bool get _isYouTube => episode.hasMedia && episode.mediaType == 'youtube';

  /// 音频在页面内播放；视频和 YouTube 走各自的播放器，其他链接才外部打开。
  Future<void> _openMedia() async {
    if (_isInlineAudio) {
      final InlineAudioPlayerState? player = _audioKey.currentState;
      if (player != null) await player.toggle();
      return;
    }
    await openExternal(context, episode.mediaUrl);
  }

  /// 本讲经文能识别时就变成可点的入口。
  Widget _scriptureInfo() {
    final String? raw = episode.scripture;
    if (raw == null) return const SizedBox.shrink();
    final String label = tr('经文：$raw', 'Passage: $raw');
    final BibleReference? reference = BibleReference.parse(raw);
    if (reference == null) {
      return InfoRow(icon: Icons.bookmark_border, text: label);
    }
    return BiblePassageLink(reference: reference, text: label);
  }

  @override
  Widget build(BuildContext context) {
    final String? mediaLabel = episode.mediaLabel;
    final String? resourceLink = episode.resourceLink;
    final bool isPdfResource =
        resourceLink != null && _looksLikePdf(resourceLink);
    final List<String> coverMeta = <String>[
      if (episode.duration != null) episode.duration!,
    ];
    // 内嵌网页给得高一些，手机上接近一屏，桌面端封顶免得无限拉长
    final double embedHeight = math.min(
      820,
      math.max(480, MediaQuery.sizeOf(context).height * 0.8),
    );

    return Scaffold(
      appBar: AppBar(title: Text(episode.seriesTitle ?? tr('这一讲'))),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
        children: <Widget>[
          // 顶上只做封面（用系列封面），不放播放按钮；音视频入口在下面
          PosterCard(
            title: episode.title,
            subtitle: coverMeta.isEmpty ? null : coverMeta.join(' · '),
            colors: AppPalette.cover(episode.id),
            imageUrl: episode.headerImageUrl,
          ),
          const SizedBox(height: 22),
          Text(
            episode.title,
            style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
          ),
          if (episode.seriesTitle != null ||
              episode.speaker != null) ...<Widget>[
            const SizedBox(height: 6),
            _EpisodeMeta(episode: episode),
          ],
          if (episode.scripture != null) ...<Widget>[
            const SizedBox(height: 4),
            _scriptureInfo(),
          ],
          if (mediaLabel != null) ...<Widget>[
            const SizedBox(height: 20),
            if (_isInlineAudio)
              InlineAudioPlayer(key: _audioKey, episode: episode)
            else if (_isInlineVideo)
              InlineVideoPlayer(episode: episode)
            else if (_isYouTube)
              YouTubePlayerView(url: episode.mediaUrl)
            else
              FilledButton.icon(
                onPressed: () => _openMedia(),
                icon: const Icon(Icons.play_arrow_rounded, size: 22),
                label: Text(mediaLabel),
              ),
          ] else ...<Widget>[
            const SizedBox(height: 20),
            Text(
              tr('这一讲暂时没有音视频'),
              style: TextStyle(
                fontSize: 13,
                color: context.colors.textSecondary,
              ),
            ),
          ],
          if (episode.summary != null) ...<Widget>[
            const SizedBox(height: 28),
            Text(
              tr('本讲简介'),
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            Text(
              episode.summary!,
              style: TextStyle(
                fontSize: 14,
                height: 1.7,
                color: context.colors.textSecondary,
              ),
            ),
          ],
          if (resourceLink != null) ...<Widget>[
            const SizedBox(height: 26),
            Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    tr('本讲资料'),
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                if (!isPdfResource)
                  IconButton(
                    tooltip: tr('全屏查看'),
                    visualDensity: VisualDensity.compact,
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => _ResourcePage(link: resourceLink),
                      ),
                    ),
                    icon: const Icon(Icons.open_in_full_rounded, size: 19),
                  ),
                TextButton(
                  onPressed: () => openExternal(context, resourceLink),
                  child: Text(tr('浏览器打开')),
                ),
              ],
            ),
            const SizedBox(height: 4),
            if (isPdfResource)
              _PdfResourceCard(link: resourceLink)
            else
              ClipRRect(
                borderRadius: BorderRadius.circular(14),
                child: Container(
                  height: embedHeight,
                  decoration: BoxDecoration(
                    color: context.colors.background,
                    border: Border.all(color: context.colors.divider),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: WebPageView(url: resourceLink),
                ),
              ),
          ],
        ],
      ),
    );
  }
}

/// 系列名和讲员：有讲员资料时，讲员名可以直接点进去。
class _EpisodeMeta extends StatelessWidget {
  const _EpisodeMeta({required this.episode});

  final EpisodeInfo episode;

  @override
  Widget build(BuildContext context) {
    final String? series = episode.seriesTitle;
    final String? speaker = episode.speaker;
    final int? speakerId = episode.speakerId;
    final TextStyle base = TextStyle(
      fontSize: 14,
      color: context.colors.textSecondary,
    );

    return Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      children: <Widget>[
        if (series != null) Text(series, style: base),
        if (series != null && speaker != null) Text(' · ', style: base),
        if (speaker != null)
          if (speakerId != null)
            InkWell(
              borderRadius: BorderRadius.circular(4),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (BuildContext _) =>
                      SpeakerPage(speakerId: speakerId),
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 2, horizontal: 1),
                child: Text(
                  speaker,
                  style: TextStyle(
                    fontSize: 14,
                    color: context.colors.accent,
                    decoration: TextDecoration.underline,
                    decorationColor: context.colors.accent.withValues(
                      alpha: 0.45,
                    ),
                    decorationThickness: 1,
                  ),
                ),
              ),
            )
          else
            Text(speaker, style: base),
      ],
    );
  }
}

/// 资料全屏页：手机上内嵌网页在详情里偏矮，这里占满整屏。
class _ResourcePage extends StatelessWidget {
  const _ResourcePage({required this.link});

  final String link;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('本讲资料')),
        actions: <Widget>[
          IconButton(
            tooltip: tr('在浏览器打开'),
            onPressed: () => openExternal(context, link),
            icon: const Icon(Icons.open_in_new_rounded),
          ),
        ],
      ),
      body: WebPageView(url: link),
    );
  }
}

/// PDF 资料卡：点开进 App 内阅读器，不在详情页里硬塞一个 WebView。
class _PdfResourceCard extends StatelessWidget {
  const _PdfResourceCard({required this.link});

  final String link;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: context.colors.surfaceHigh,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute<void>(builder: (_) => _PdfResourcePage(link: link)),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 15, 12, 15),
          child: Row(
            children: <Widget>[
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: context.colors.accent.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(11),
                ),
                child: Icon(
                  Icons.picture_as_pdf_outlined,
                  color: context.colors.accent,
                  size: 23,
                ),
              ),
              const SizedBox(width: 13),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      tr('讲义 PDF', 'Sermon notes (PDF)'),
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    SizedBox(height: 3),
                    Text(
                      tr(
                        '打开一次后保存到本机，断网也能看',
                        'Saved after the first open — readable offline',
                      ),
                      style: TextStyle(
                        fontSize: 12.5,
                        color: context.colors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(Icons.chevron_right, color: context.colors.textSecondary),
            ],
          ),
        ),
      ),
    );
  }
}

/// PDF 全屏页：手机用原生阅读器，网页用浏览器内置 PDF 查看器。
class _PdfResourcePage extends StatelessWidget {
  const _PdfResourcePage({required this.link});

  final String link;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('本讲讲义')),
        actions: <Widget>[
          IconButton(
            tooltip: tr('在浏览器打开'),
            onPressed: () => openExternal(context, link),
            icon: const Icon(Icons.open_in_new_rounded),
          ),
        ],
      ),
      body: PdfResourceView(url: link),
    );
  }
}

bool _looksLikePdf(String url) {
  final Uri? uri = Uri.tryParse(url.trim());
  if (uri == null) return false;
  return uri.path.toLowerCase().endsWith('.pdf');
}
