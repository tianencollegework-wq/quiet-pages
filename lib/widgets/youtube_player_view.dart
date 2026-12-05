import 'package:flutter/material.dart';

import '../data/app_language.dart';
import '../data/youtube_url.dart';
import '../theme/app_theme.dart';
import 'app_widgets.dart';
import 'web_page_view.dart';

/// 单集里的 YouTube 播放器：用官方嵌入页，不解析、不下载视频流。
class YouTubePlayerView extends StatelessWidget {
  const YouTubePlayerView({super.key, required this.url});

  final String? url;

  @override
  Widget build(BuildContext context) {
    final String? embedUrl = youtubeEmbedUrl(url);
    if (embedUrl == null) {
      return _InvalidYouTubeLink(url: url);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: ColoredBox(
            color: Colors.black,
            child: AspectRatio(
              aspectRatio: 16 / 9,
              child: WebPageView(url: embedUrl),
            ),
          ),
        ),
        Align(
          alignment: Alignment.centerRight,
          child: TextButton.icon(
            onPressed: () => openExternal(context, url),
            icon: const Icon(Icons.open_in_new_rounded, size: 17),
            label: Text(tr('在 YouTube 打开')),
          ),
        ),
      ],
    );
  }
}

class _InvalidYouTubeLink extends StatelessWidget {
  const _InvalidYouTubeLink({this.url});

  final String? url;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: context.colors.surfaceHigh,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(
            Icons.smart_display_outlined,
            color: context.colors.textSecondary,
            size: 30,
          ),
          const SizedBox(height: 8),
          Text(
            tr('这个 YouTube 链接无法识别，暂时不能内嵌播放。'),
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 13,
              height: 1.5,
              color: context.colors.textSecondary,
            ),
          ),
          if (url != null && url!.trim().isNotEmpty) ...<Widget>[
            const SizedBox(height: 4),
            TextButton.icon(
              onPressed: () => openExternal(context, url),
              icon: const Icon(Icons.open_in_new_rounded, size: 17),
              label: Text(tr('在 YouTube 打开')),
            ),
          ],
        ],
      ),
    );
  }
}
