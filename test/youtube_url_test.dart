import 'package:flutter_test/flutter_test.dart';
import 'package:qingjiaowei/data/youtube_url.dart';

void main() {
  test('recognizes common YouTube video links', () {
    expect(
      youtubeVideoId('https://www.youtube.com/watch?v=dQw4w9WgXcQ'),
      'dQw4w9WgXcQ',
    );
    expect(youtubeVideoId('https://youtu.be/dQw4w9WgXcQ?t=10'), 'dQw4w9WgXcQ');
    expect(
      youtubeVideoId('https://www.youtube.com/embed/dQw4w9WgXcQ'),
      'dQw4w9WgXcQ',
    );
    expect(
      youtubeVideoId('https://www.youtube.com/shorts/dQw4w9WgXcQ'),
      'dQw4w9WgXcQ',
    );
    expect(
      youtubeVideoId('https://www.youtube.com/live/dQw4w9WgXcQ'),
      'dQw4w9WgXcQ',
    );
    expect(youtubeVideoId('dQw4w9WgXcQ'), 'dQw4w9WgXcQ');
    expect(
      youtubeVideoId('https://music.youtube.com/watch?v=dQw4w9WgXcQ'),
      'dQw4w9WgXcQ',
    );
  });

  test('rejects links without a single video id', () {
    expect(youtubeVideoId(null), isNull);
    expect(youtubeVideoId(''), isNull);
    expect(youtubeVideoId('https://example.com/watch?v=dQw4w9WgXcQ'), isNull);
    expect(
      youtubeVideoId('https://www.youtube.com/playlist?list=PL1234567890'),
      isNull,
    );
    expect(youtubeVideoId('https://www.youtube.com/watch?v=short'), isNull);
  });

  test('builds the official embed URL', () {
    expect(
      youtubeEmbedUrl('https://youtu.be/dQw4w9WgXcQ'),
      'https://www.youtube.com/embed/dQw4w9WgXcQ?playsinline=1&rel=0',
    );
  });
}
