import 'dart:async';

import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';

import '../data/app_language.dart';
import '../data/audio_controller.dart';
import '../data/models.dart';
import '../theme/app_theme.dart';
import 'app_widgets.dart';

/// 单集里的音频播放器。
///
/// 真正的播放器是全局的 [AudioController]：这个 widget 只是它的界面。
/// 所以离开这一页（返回、切 Tab、锁屏）音频不会断，通知栏还能继续控制。
class InlineAudioPlayer extends StatefulWidget {
  const InlineAudioPlayer({super.key, required this.episode});

  final EpisodeInfo episode;

  @override
  InlineAudioPlayerState createState() => InlineAudioPlayerState();
}

class InlineAudioPlayerState extends State<InlineAudioPlayer> {
  final AudioController _audio = AudioController.instance;
  Duration? _dragPosition;

  /// 播放 / 暂停。
  /// 只在这一页点播放时才换音源：随口点开别的单集不会把正在放的音频掐掉。
  Future<void> toggle() async {
    if (!_audio.isCurrent(widget.episode.id)) {
      await _audio.prepare(widget.episode);
    }
    await _audio.toggle();
  }

  Future<void> _retry() async {
    await _audio.prepare(widget.episode, force: true);
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 6),
      decoration: BoxDecoration(
        color: context.colors.surface,
        borderRadius: AppRadius.card,
        border: Border.all(color: context.colors.divider),
      ),
      child: AnimatedBuilder(
        animation: _audio,
        builder: (BuildContext context, Widget? _) {
          final bool current = _audio.isCurrent(widget.episode.id);
          final String? error = current ? _audio.error : null;
          if (error != null) return _errorBody(error);
          return _playerBody(
            current: current,
            loading: current && _audio.loading,
          );
        },
      ),
    );
  }

  Widget _playerBody({required bool current, required bool loading}) {
    return Column(
      children: <Widget>[
        StreamBuilder<PlayerState>(
          stream: _audio.player.playerStateStream,
          builder: (BuildContext context, AsyncSnapshot<PlayerState> snapshot) {
            final PlayerState? state = current ? snapshot.data : null;
            final bool playing = current && (state?.playing ?? _audio.playing);
            final ProcessingState processing = current
                ? state?.processingState ?? ProcessingState.idle
                : ProcessingState.idle;
            final bool completed = processing == ProcessingState.completed;
            final bool busy =
                loading ||
                processing == ProcessingState.loading ||
                processing == ProcessingState.buffering;

            final Widget icon;
            if (busy) {
              icon = SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: context.colors.accent,
                ),
              );
            } else if (completed) {
              icon = const Icon(Icons.replay_rounded);
            } else {
              icon = Icon(
                playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
              );
            }

            final String status;
            if (!current) {
              status = tr('点一下开始播放');
            } else if (busy) {
              status = tr('正在准备…');
            } else if (completed) {
              status = tr('播放完了，点一下重播');
            } else if (playing) {
              status = tr('正在播放，退出这一页也不会停');
            } else {
              status = tr('点一下继续播放');
            }

            return Row(
              children: <Widget>[
                IconButton.filled(
                  onPressed: busy ? null : () => unawaited(toggle()),
                  style: IconButton.styleFrom(
                    backgroundColor: context.colors.accent,
                    foregroundColor: context.colors.onAccent,
                    disabledBackgroundColor: context.colors.surfaceHigh,
                    disabledForegroundColor: context.colors.textSecondary,
                    minimumSize: const Size(44, 44),
                  ),
                  icon: icon,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        tr('本讲音频'),
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        status,
                        style: TextStyle(
                          fontSize: 12,
                          color: context.colors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
        StreamBuilder<Duration?>(
          stream: _audio.player.durationStream,
          builder:
              (BuildContext context, AsyncSnapshot<Duration?> durationSnap) {
                final Duration duration = current
                    ? durationSnap.data ??
                          _audio.player.duration ??
                          Duration.zero
                    : Duration.zero;
                final int durationMs = duration.inMilliseconds;
                return StreamBuilder<Duration>(
                  stream: _audio.player.positionStream,
                  builder:
                      (
                        BuildContext context,
                        AsyncSnapshot<Duration> positionSnap,
                      ) {
                        final Duration rawPosition = current
                            ? _dragPosition ??
                                  positionSnap.data ??
                                  Duration.zero
                            : Duration.zero;
                        final double value = durationMs <= 0
                            ? 0
                            : rawPosition.inMilliseconds
                                  .clamp(0, durationMs)
                                  .toDouble();

                        return Column(
                          children: <Widget>[
                            SliderTheme(
                              data: SliderTheme.of(context).copyWith(
                                trackHeight: 3,
                                thumbShape: const RoundSliderThumbShape(
                                  enabledThumbRadius: 6,
                                ),
                                overlayShape: const RoundSliderOverlayShape(
                                  overlayRadius: 13,
                                ),
                              ),
                              child: Slider(
                                value: value,
                                max: durationMs > 0 ? durationMs.toDouble() : 1,
                                onChanged: durationMs <= 0
                                    ? null
                                    : (double next) {
                                        setState(() {
                                          _dragPosition = Duration(
                                            milliseconds: next.round(),
                                          );
                                        });
                                      },
                                onChangeEnd: durationMs <= 0
                                    ? null
                                    : (double next) {
                                        unawaited(
                                          _audio.player.seek(
                                            Duration(
                                              milliseconds: next.round(),
                                            ),
                                          ),
                                        );
                                        setState(() => _dragPosition = null);
                                      },
                              ),
                            ),
                            Padding(
                              padding: const EdgeInsets.fromLTRB(4, 0, 4, 6),
                              child: Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: <Widget>[
                                  Text(
                                    _timeLabel(
                                      _dragPosition ?? positionSnap.data,
                                    ),
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: context.colors.textSecondary,
                                    ),
                                  ),
                                  Text(
                                    durationMs > 0
                                        ? _timeLabel(duration)
                                        : '--:--',
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: context.colors.textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        );
                      },
                );
              },
        ),
      ],
    );
  }

  Widget _errorBody(String error) {
    final String? raw = widget.episode.mediaUrl;
    bool own = false;
    if (raw != null) {
      final Uri? parsed = Uri.tryParse(raw);
      own = parsed != null && isOwnMedia(parsed);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Row(
          children: <Widget>[
            Icon(
              Icons.headset_off_outlined,
              size: 22,
              color: context.colors.textSecondary,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                tr('音频暂时放不了'),
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          error,
          style: TextStyle(
            fontSize: 12.5,
            height: 1.5,
            color: context.colors.textSecondary,
          ),
        ),
        const SizedBox(height: 4),
        Row(
          children: <Widget>[
            TextButton(
              onPressed: () => unawaited(_retry()),
              child: Text(tr('再试一次')),
            ),
            // 自己的媒体链接带设备通行证，不往系统浏览器里带；
            // 外部直链打不开时还可以用浏览器兜底。
            if (raw != null && !own)
              TextButton(
                onPressed: () => openExternal(context, raw),
                child: Text(tr('用浏览器打开')),
              ),
          ],
        ),
      ],
    );
  }

  String _timeLabel(Duration? duration) {
    if (duration == null) return '0:00';
    final int seconds = duration.inSeconds;
    final int hours = seconds ~/ 3600;
    final int minutes = (seconds % 3600) ~/ 60;
    final String rest = (seconds % 60).toString().padLeft(2, '0');
    if (hours > 0) {
      return '$hours:${minutes.toString().padLeft(2, '0')}:$rest';
    }
    return '$minutes:$rest';
  }
}
