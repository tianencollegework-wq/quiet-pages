import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';
import 'package:just_audio_background/just_audio_background.dart';

import 'app_language.dart';
import 'models.dart';
import 'notification_permission.dart';
import 'session.dart';

/// 全局唯一的音频播放器。
///
/// 单集页面只是它的一个界面：离开页面、切到别的 Tab 都继续播，
/// 通知栏 / 锁屏能暂停、继续（Android、iOS），MiniPlayer 也能控制。
/// 换一讲才换音源，同一讲来回进出保持原来的进度。
class AudioController extends ChangeNotifier {
  AudioController._() {
    // 播放状态变了就让界面刷新（按钮、迷你条）
    _stateSub = player.playerStateStream.listen((_) => notifyListeners());
    _errorSub = player.playbackEventStream.listen(
      (_) {},
      onError: (Object error, StackTrace _) {
        _error = tr('这段音频暂时加载不了，检查一下网络再试。');
        _loading = false;
        notifyListeners();
      },
    );
  }

  static final AudioController instance = AudioController._();

  final AudioPlayer player = AudioPlayer();
  StreamSubscription<PlayerState>? _stateSub;
  StreamSubscription<PlaybackEvent>? _errorSub;

  EpisodeInfo? _episode;
  bool _loading = false;
  String? _error;
  Future<void>? _pending;

  /// 现在装在播放器里的那一讲（可能是暂停状态）。
  EpisodeInfo? get episode => _episode;
  bool get hasTrack => _episode != null;
  bool get loading => _loading;
  bool get playing => player.playing;
  String? get error => _error;

  bool isCurrent(int? id) => id != null && _episode?.id == id;

  /// 打开一讲：同一讲保持原来的进度，换讲才换音源（不自动播）。
  Future<void> prepare(EpisodeInfo episode, {bool force = false}) {
    if (!force && episode.id == _episode?.id) {
      return _pending ?? Future<void>.value();
    }
    _episode = episode;
    _error = null;
    _loading = true;
    notifyListeners();
    final Future<void> task = _load(episode);
    _pending = task;
    return task;
  }

  Future<void> _load(EpisodeInfo episode) async {
    try {
      await player.stop();
      final String? url = episode.mediaUrl;
      if (url == null || url.isEmpty) return;
      await player.setAudioSource(
        AudioSource.uri(
          mediaUri(url),
          tag: MediaItem(
            id: 'episode-${episode.id}',
            title: episode.title,
            album: episode.seriesTitle ?? 'QJW',
            artist: episode.speaker ?? 'QJW',
            artUri: _artUri(episode),
          ),
        ),
      );
    } catch (_) {
      _error = tr('这段音频暂时加载不了，检查一下网络再试。');
    } finally {
      _loading = false;
      notifyListeners();
    }
  }

  /// 通知栏封面：用系列封面（没有就单集缩略图）。
  /// 媒体接口要通行证，图片地址同样补 access_token。
  Uri? _artUri(EpisodeInfo episode) {
    final String? raw = episode.headerImageUrl;
    if (raw == null) return null;
    try {
      return mediaUri(raw);
    } catch (_) {
      return null;
    }
  }

  /// 播放 / 暂停。出错后点一下会重新加载。
  Future<void> toggle() async {
    final EpisodeInfo? current = _episode;
    if (current == null) return;

    if (_loading) {
      await _pending;
    }
    if (_error != null) {
      _error = null;
      _loading = true;
      notifyListeners();
      _pending = _load(current);
      await _pending;
      if (_error != null) return;
    }

    if (player.processingState == ProcessingState.completed) {
      // 第一次真正播放前申请 Android 13+ 的通知权限，
      // 否则后台播放的通知栏 / 锁屏控制不会出现。
      await NotificationPermission.ensure();
      await player.seek(Duration.zero);
      unawaited(player.play());
      return;
    }
    if (player.playing) {
      await player.pause();
    } else {
      await NotificationPermission.ensure();
      unawaited(player.play());
    }
  }

  /// 停掉并清空（退出小组、清除数据时用）。
  Future<void> clear() async {
    _episode = null;
    _error = null;
    _loading = false;
    _pending = null;
    notifyListeners();
    try {
      await player.stop();
    } catch (_) {
      // 播放器已经不可用就算了
    }
  }

  @override
  void dispose() {
    _stateSub?.cancel();
    _errorSub?.cancel();
    unawaited(player.dispose());
    super.dispose();
  }
}

/// 媒体地址：自己服务器的音频要补上设备通行证（播放器不方便带 header）。
Uri mediaUri(String raw) {
  final String text = raw.trim();
  if (text.isEmpty) throw const FormatException('empty audio url');

  Uri? uri = Uri.tryParse(text);
  if (uri == null) throw const FormatException('bad audio url');
  if (!uri.hasScheme) {
    if (text.startsWith('/')) {
      uri = Uri.parse(AppSession.baseUrl).resolve(text);
    } else if (text.contains('.')) {
      uri = Uri.tryParse('https://$text');
    }
  }
  if (uri == null || !uri.hasAuthority) {
    throw const FormatException('bad audio url');
  }

  // Web 和部分播放器不方便带 Authorization 头，后端支持 access_token 参数。
  // 只加在自己的媒体地址上，避免把小组通行证发给外部音频站。
  if (AppSession.token != null && isOwnMedia(uri)) {
    final Map<String, String> query = Map<String, String>.from(
      uri.queryParameters,
    );
    query['access_token'] = AppSession.token!;
    uri = uri.replace(queryParameters: query);
  }
  return uri;
}

/// 是不是自己服务器上的地址（只有这些才带通行证）。
bool isOwnMedia(Uri uri) {
  final Uri? base = Uri.tryParse(AppSession.baseUrl);
  return base != null &&
      uri.scheme == base.scheme &&
      uri.host == base.host &&
      uri.port == base.port;
}
