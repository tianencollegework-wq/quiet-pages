import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';
import 'package:video_player/video_player.dart';

import '../data/app_language.dart';
import '../data/audio_controller.dart' show AudioController, mediaUri;
import '../data/models.dart';
import '../data/xiaoqing_float_state.dart';
import '../theme/app_theme.dart';

/// 单集里的视频播放器。
///
/// 自己服务器上的视频会通过 [mediaUri] 带上设备通行证；外部 MP4 / WebM
/// 原样播放。YouTube 由 YouTubePlayerView 用官方嵌入页播放。
class InlineVideoPlayer extends StatefulWidget {
  const InlineVideoPlayer({super.key, required this.episode});

  final EpisodeInfo episode;

  @override
  State<InlineVideoPlayer> createState() => _InlineVideoPlayerState();
}

class _InlineVideoPlayerState extends State<InlineVideoPlayer> {
  VideoPlayerController? _controller;
  bool _initializing = true;
  String? _error;
  int _request = 0;

  @override
  void initState() {
    super.initState();
    _initialize();
  }

  @override
  void didUpdateWidget(covariant InlineVideoPlayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.episode.mediaUrl != widget.episode.mediaUrl) {
      // didUpdateWidget 后面本来就会重建，这里不要再 setState。
      _initializing = true;
      _error = null;
      _initialize();
    }
  }

  /// 重试前先把错误界面切回加载中；initState / didUpdateWidget 不用调它。
  void _retry() {
    setState(() {
      _initializing = true;
      _error = null;
    });
    _initialize();
  }

  Future<void> _initialize() async {
    final int request = ++_request;
    final String? raw = widget.episode.mediaUrl;
    _disposeController();
    if (raw == null || raw.trim().isEmpty) {
      if (mounted && request == _request) {
        setState(() {
          _initializing = false;
          _error = tr('这一讲还没有视频地址');
        });
      }
      return;
    }

    final Uri uri;
    try {
      uri = mediaUri(raw);
    } catch (_) {
      if (mounted && request == _request) {
        setState(() {
          _initializing = false;
          _error = tr('视频地址不对');
        });
      }
      return;
    }

    final VideoPlayerController controller = VideoPlayerController.networkUrl(
      uri,
    );
    _controller = controller;
    controller.addListener(_onChanged);
    try {
      await controller.initialize();
      await controller.setLooping(false);
      if (!mounted || request != _request) return;
      setState(() => _initializing = false);
    } catch (_) {
      if (!mounted || request != _request) return;
      setState(() {
        _initializing = false;
        _error = tr('视频暂时播放不了，检查一下网络再试。');
      });
    }
  }

  void _onChanged() {
    if (mounted) setState(() {});
  }

  void _disposeController() {
    final VideoPlayerController? controller = _controller;
    _controller = null;
    controller?.removeListener(_onChanged);
    controller?.dispose();
  }

  Future<void> _togglePlay() async {
    final VideoPlayerController? controller = _controller;
    if (controller == null || !controller.value.isInitialized) return;
    if (controller.value.isPlaying) {
      await controller.pause();
    } else {
      // 视频开始播放时停掉全局音频，避免两路声音叠在一起。
      await AudioController.instance.player.pause();
      await controller.play();
    }
  }

  Future<void> _toggleMute() async {
    final VideoPlayerController? controller = _controller;
    if (controller == null) return;
    await controller.setVolume(controller.value.volume > 0 ? 0 : 1);
  }

  void _openFullscreen() {
    final VideoPlayerController? controller = _controller;
    if (controller == null || !controller.value.isInitialized) return;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (BuildContext _) => _FullscreenVideoPage(
          controller: controller,
          title: widget.episode.title,
        ),
      ),
    );
  }

  @override
  void dispose() {
    _request += 1;
    _disposeController();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: ColoredBox(
        color: Colors.black,
        child: AspectRatio(
          aspectRatio: _controller?.value.isInitialized == true
              ? _controller!.value.aspectRatio
              : 16 / 9,
          child: _body(context),
        ),
      ),
    );
  }

  Widget _body(BuildContext context) {
    if (_initializing) {
      return const Center(
        child: CircularProgressIndicator(color: Colors.white),
      );
    }
    final String? error = _error;
    if (error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              const Icon(
                Icons.videocam_off_outlined,
                color: Colors.white70,
                size: 30,
              ),
              const SizedBox(height: 8),
              Text(
                error,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: Colors.white70,
                  fontSize: 12.5,
                  height: 1.5,
                ),
              ),
              const SizedBox(height: 8),
              TextButton(
                onPressed: _retry,
                style: TextButton.styleFrom(foregroundColor: Colors.white),
                child: Text(tr('再试一次')),
              ),
            ],
          ),
        ),
      );
    }

    final VideoPlayerController? controller = _controller;
    if (controller == null) return const SizedBox.shrink();
    final VideoPlayerValue value = controller.value;
    if (value.hasError) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Text(
            tr('视频暂时播放不了，检查一下网络再试。'),
            textAlign: TextAlign.center,
            style: const TextStyle(color: Colors.white70, fontSize: 12.5),
          ),
        ),
      );
    }

    return Stack(
      fit: StackFit.expand,
      children: <Widget>[
        VideoPlayer(controller),
        if (value.isBuffering)
          const Center(
            child: SizedBox(
              width: 24,
              height: 24,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: Colors.white,
              ),
            ),
          )
        else if (!value.isPlaying)
          Center(
            child: IconButton(
              onPressed: _togglePlay,
              iconSize: 44,
              style: IconButton.styleFrom(
                backgroundColor: Colors.black45,
                foregroundColor: Colors.white,
              ),
              icon: const Icon(Icons.play_arrow_rounded),
              tooltip: tr('播放'),
            ),
          ),
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          child: _VideoBar(
            controller: controller,
            onPlayPause: _togglePlay,
            onMute: _toggleMute,
            onFullscreen: _openFullscreen,
          ),
        ),
      ],
    );
  }
}

/// 播放条：进度、时间、播放/暂停、静音和全屏共用一套。
class _VideoBar extends StatelessWidget {
  const _VideoBar({
    required this.controller,
    required this.onPlayPause,
    required this.onMute,
    this.onFullscreen,
    this.isFullscreen = false,
  });

  final VideoPlayerController controller;
  final VoidCallback onPlayPause;
  final VoidCallback onMute;
  final VoidCallback? onFullscreen;
  final bool isFullscreen;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: controller,
      builder: (BuildContext context, Widget? _) {
        final VideoPlayerValue value = controller.value;
        return Container(
          padding: const EdgeInsets.fromLTRB(8, 18, 8, 4),
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: <Color>[Colors.transparent, Color(0xB3000000)],
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              VideoProgressIndicator(
                controller,
                allowScrubbing: true,
                padding: const EdgeInsets.symmetric(vertical: 4),
                colors: VideoProgressColors(
                  playedColor: context.colors.accent,
                  bufferedColor: Colors.white38,
                  backgroundColor: Colors.white24,
                ),
              ),
              Row(
                children: <Widget>[
                  IconButton(
                    onPressed: onPlayPause,
                    visualDensity: VisualDensity.compact,
                    icon: Icon(
                      value.isPlaying
                          ? Icons.pause_rounded
                          : Icons.play_arrow_rounded,
                      color: Colors.white,
                      size: 22,
                    ),
                    tooltip: tr(value.isPlaying ? '暂停' : '播放'),
                  ),
                  Text(
                    '${_clock(value.position)} / ${_clock(value.duration)}',
                    style: const TextStyle(
                      color: Colors.white70,
                      fontSize: 11,
                      fontFeatures: <FontFeature>[FontFeature.tabularFigures()],
                    ),
                  ),
                  const Spacer(),
                  PopupMenuButton<double>(
                    tooltip: tr('播放速度'),
                    initialValue: value.playbackSpeed,
                    onSelected: controller.setPlaybackSpeed,
                    itemBuilder: (BuildContext context) => <double>[
                      0.5,
                      1.0,
                      1.25,
                      1.5,
                      2.0,
                    ]
                        .map(
                          (double speed) => PopupMenuItem<double>(
                            value: speed,
                            child: Text(_speedLabel(speed)),
                          ),
                        )
                        .toList(growable: false),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      child: Text(
                        _speedLabel(value.playbackSpeed),
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: onMute,
                    visualDensity: VisualDensity.compact,
                    icon: Icon(
                      value.volume <= 0
                          ? Icons.volume_off_rounded
                          : Icons.volume_up_rounded,
                      color: Colors.white,
                      size: 20,
                    ),
                    tooltip: value.volume <= 0
                        ? tr('取消静音', 'Unmute')
                        : tr('静音', 'Mute'),
                  ),
                  if (onFullscreen != null)
                    IconButton(
                      onPressed: onFullscreen,
                      visualDensity: VisualDensity.compact,
                      icon: Icon(
                        isFullscreen
                            ? Icons.fullscreen_exit_rounded
                            : Icons.fullscreen_rounded,
                        color: Colors.white,
                        size: 22,
                      ),
                      tooltip: isFullscreen
                          ? tr('退出全屏', 'Exit full screen')
                          : tr('全屏', 'Full screen'),
                    ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }

  static String _clock(Duration value) {
    final int total = value.inSeconds.clamp(0, 359999).toInt();
    final int hours = total ~/ 3600;
    final int minutes = (total % 3600) ~/ 60;
    final int seconds = total % 60;
    String two(int number) => number.toString().padLeft(2, '0');
    return hours > 0
        ? '$hours:${two(minutes)}:${two(seconds)}'
        : '${two(minutes)}:${two(seconds)}';
  }

  static String _speedLabel(double speed) {
    return speed == speed.roundToDouble()
        ? '${speed.toInt()}x'
        : '${speed}x';
  }
}

/// 首页视频卡片点开后用的独立播放页：自带加载、失败重试和外部分享。
class VideoPlayerPage extends StatefulWidget {
  const VideoPlayerPage({
    super.key,
    required this.url,
    required this.title,
    this.onCreateShareLink,
    this.shareEnabled = false,
  });

  final String url;
  final String title;

  /// 返回一个可分享的外链；未开启分享时按钮会变灰并给出提示。
  final Future<String> Function()? onCreateShareLink;
  final bool shareEnabled;

  @override
  State<VideoPlayerPage> createState() => _VideoPlayerPageState();
}

class _VideoPlayerPageState extends State<VideoPlayerPage> {
  VideoPlayerController? _controller;
  bool _initializing = true;
  bool _sharing = false;
  String? _error;
  int _request = 0;

  @override
  void initState() {
    super.initState();
    // 全屏视频页不显示悬浮小青，别挡画面和操作。
    xiaoqingFloatSuppress.value += 1;
    _initialize();
  }

  Future<void> _initialize() async {
    final int request = ++_request;
    _disposeController();
    final Uri uri;
    try {
      uri = mediaUri(widget.url);
    } catch (_) {
      if (mounted && request == _request) {
        setState(() {
          _initializing = false;
          _error = tr('视频地址不对');
        });
      }
      return;
    }

    final VideoPlayerController controller = VideoPlayerController.networkUrl(
      uri,
    );
    _controller = controller;
    controller.addListener(_onChanged);
    try {
      await controller.initialize();
      await controller.setLooping(false);
      // 从首页视频卡片进来时直接开始播放，不用再点一次播放键。
      try {
        await AudioController.instance.player.pause();
        await controller.play();
      } catch (_) {
        // 自动播放失败就保持暂停，用户仍然可以点播放按钮
      }
      if (!mounted || request != _request) return;
      setState(() => _initializing = false);
    } catch (_) {
      if (!mounted || request != _request) return;
      setState(() {
        _initializing = false;
        _error = tr('视频暂时播放不了，检查一下网络再试。');
      });
    }
  }

  void _onChanged() {
    if (mounted) setState(() {});
  }

  void _disposeController() {
    final VideoPlayerController? controller = _controller;
    _controller = null;
    controller?.removeListener(_onChanged);
    controller?.dispose();
  }

  Future<void> _retry() async {
    setState(() {
      _initializing = true;
      _error = null;
    });
    await _initialize();
  }

  Future<void> _share() async {
    final Future<String> Function()? create = widget.onCreateShareLink;
    if (!widget.shareEnabled || create == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(tr('后台还没有开启这个视频的分享'))),
      );
      return;
    }
    if (_sharing) return;
    setState(() => _sharing = true);
    try {
      final String url = await create();
      if (!mounted) return;
      final RenderBox? box = context.findRenderObject() as RenderBox?;
      final ShareResult result = await SharePlus.instance.share(
        ShareParams(
          text: url,
          subject: widget.title,
          title: widget.title,
          sharePositionOrigin: box == null
              ? null
              : box.localToGlobal(Offset.zero) & box.size,
        ),
      );
      if (!mounted) return;
      if (result.status == ShareResultStatus.unavailable) {
        await Clipboard.setData(ClipboardData(text: url));
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(tr('分享链接已复制'))),
        );
      }
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(error.toString())),
      );
    } finally {
      if (mounted) setState(() => _sharing = false);
    }
  }

  @override
  void dispose() {
    _request += 1;
    if (xiaoqingFloatSuppress.value > 0) xiaoqingFloatSuppress.value -= 1;
    _disposeController();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_initializing) {
      return const Scaffold(
        backgroundColor: Colors.black,
        body: Center(child: CircularProgressIndicator(color: Colors.white)),
      );
    }
    final String? error = _error;
    if (error != null) {
      return Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(
          backgroundColor: Colors.black,
          foregroundColor: Colors.white,
        ),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                const Icon(
                  Icons.videocam_off_outlined,
                  color: Colors.white70,
                  size: 34,
                ),
                const SizedBox(height: 10),
                Text(
                  error,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white70, fontSize: 13),
                ),
                const SizedBox(height: 10),
                TextButton(
                  onPressed: _retry,
                  style: TextButton.styleFrom(foregroundColor: Colors.white),
                  child: Text(tr('再试一次')),
                ),
              ],
            ),
          ),
        ),
      );
    }
    final VideoPlayerController? controller = _controller;
    if (controller == null) {
      return const Scaffold(backgroundColor: Colors.black);
    }
    return _FullscreenVideoPage(
      controller: controller,
      title: widget.title,
      onShare: _share,
      shareEnabled: widget.shareEnabled,
      sharing: _sharing,
    );
  }
}

class _FullscreenVideoPage extends StatefulWidget {
  const _FullscreenVideoPage({
    required this.controller,
    required this.title,
    this.onShare,
    this.shareEnabled = false,
    this.sharing = false,
  });

  final VideoPlayerController controller;
  final String title;
  final Future<void> Function()? onShare;
  final bool shareEnabled;
  final bool sharing;

  @override
  State<_FullscreenVideoPage> createState() => _FullscreenVideoPageState();
}

class _FullscreenVideoPageState extends State<_FullscreenVideoPage> {
  bool _immersive = false;

  VideoPlayerController get controller => widget.controller;

  @override
  void initState() {
    super.initState();
    xiaoqingFloatSuppress.value += 1;
  }

  @override
  void dispose() {
    if (xiaoqingFloatSuppress.value > 0) xiaoqingFloatSuppress.value -= 1;
    if (_immersive) {
      unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge));
      unawaited(
        SystemChrome.setPreferredOrientations(<DeviceOrientation>[
          DeviceOrientation.portraitUp,
        ]),
      );
    }
    super.dispose();
  }

  Future<void> _toggleFullscreen() async {
    final bool next = !_immersive;
    setState(() => _immersive = next);
    if (next) {
      await SystemChrome.setPreferredOrientations(<DeviceOrientation>[
        DeviceOrientation.landscapeLeft,
        DeviceOrientation.landscapeRight,
      ]);
      await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    } else {
      await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
      await SystemChrome.setPreferredOrientations(<DeviceOrientation>[
        DeviceOrientation.portraitUp,
      ]);
    }
  }

  Future<void> _togglePlay() async {
    if (controller.value.isPlaying) {
      await controller.pause();
    } else {
      await AudioController.instance.player.pause();
      await controller.play();
    }
  }

  Future<void> _toggleMute() async {
    await controller.setVolume(controller.value.volume > 0 ? 0 : 1);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF090B09),
      body: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          AnimatedBuilder(
            animation: controller,
            builder: (BuildContext context, Widget? _) {
              final Size size = controller.value.size;
              final double width = size.width > 0 ? size.width : 16;
              final double height = size.height > 0 ? size.height : 9;
              return ClipRect(
                child: ImageFiltered(
                  imageFilter: ui.ImageFilter.blur(sigmaX: 28, sigmaY: 28),
                  child: FittedBox(
                    fit: BoxFit.cover,
                    child: SizedBox(
                      width: width,
                      height: height,
                      child: VideoPlayer(controller),
                    ),
                  ),
                ),
              );
            },
          ),
          const ColoredBox(color: Color(0x99000000)),
          Center(
            child: AnimatedBuilder(
              animation: controller,
              builder: (BuildContext context, Widget? _) {
                final double ratio = controller.value.isInitialized
                    ? controller.value.aspectRatio
                    : 16 / 9;
                return AspectRatio(
                  aspectRatio: ratio,
                  child: VideoPlayer(controller),
                );
              },
            ),
          ),
          if (!_immersive)
            Positioned(
              left: 0,
              right: 0,
              top: 0,
              child: SafeArea(
                bottom: false,
                child: Container(
                  padding: const EdgeInsets.fromLTRB(4, 2, 4, 22),
                  decoration: const BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: <Color>[Color(0xCC000000), Colors.transparent],
                    ),
                  ),
                  child: Row(
                    children: <Widget>[
                      IconButton(
                        onPressed: () => Navigator.maybePop(context),
                        icon: const Icon(Icons.arrow_back_rounded),
                        color: Colors.white,
                        tooltip: tr('返回'),
                      ),
                      Expanded(
                        child: Text(
                          widget.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                            shadows: <Shadow>[
                              Shadow(blurRadius: 8, color: Colors.black87),
                            ],
                          ),
                        ),
                      ),
                      if (widget.onShare != null)
                        IconButton(
                          onPressed: widget.sharing ? null : widget.onShare,
                          icon: widget.sharing
                              ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                              : Icon(
                                  Icons.ios_share_rounded,
                                  color: widget.shareEnabled
                                      ? Colors.white
                                      : Colors.white38,
                                ),
                          tooltip: widget.shareEnabled
                              ? tr('分享', 'Share')
                              : tr('分享未开启', 'Sharing is off'),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: SafeArea(
              top: false,
              child: _VideoBar(
                controller: controller,
                onPlayPause: _togglePlay,
                onMute: _toggleMute,
                onFullscreen: _toggleFullscreen,
                isFullscreen: _immersive,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
