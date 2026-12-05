/// 从常见的 YouTube 链接里取出视频 ID。
///
/// 支持 watch、youtu.be、embed、shorts、live，以及直接填写 11 位 ID。
String? youtubeVideoId(String? raw) {
  final String value = raw?.trim() ?? '';
  if (value.isEmpty) return null;

  final RegExp idPattern = RegExp(r'^[A-Za-z0-9_-]{11}$');
  String? valid(String? candidate) {
    final String id = candidate?.trim() ?? '';
    return idPattern.hasMatch(id) ? id : null;
  }

  final String? direct = valid(value);
  if (direct != null) return direct;

  final Uri? uri = Uri.tryParse(value);
  if (uri == null) return null;
  final String host = uri.host.toLowerCase();

  if (host == 'youtu.be') {
    return uri.pathSegments.isEmpty ? null : valid(uri.pathSegments.first);
  }

  final bool isYouTube =
      host == 'youtube.com' ||
      host.endsWith('.youtube.com') ||
      host == 'youtube-nocookie.com' ||
      host.endsWith('.youtube-nocookie.com');
  if (!isYouTube) return null;

  final String? queryId = valid(uri.queryParameters['v']);
  if (queryId != null) return queryId;

  final List<String> segments = uri.pathSegments;
  for (int i = 0; i < segments.length - 1; i++) {
    if (segments[i] == 'embed' ||
        segments[i] == 'shorts' ||
        segments[i] == 'live' ||
        segments[i] == 'v') {
      final String? pathId = valid(segments[i + 1]);
      if (pathId != null) return pathId;
    }
  }
  return null;
}

/// 官方嵌入播放器地址；不要在 App 里解析视频流。
String? youtubeEmbedUrl(String? raw) {
  final String? id = youtubeVideoId(raw);
  if (id == null) return null;
  return Uri.https('www.youtube.com', '/embed/$id', <String, String>{
    'playsinline': '1',
    'rel': '0',
  }).toString();
}
