import 'dart:async';

import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';

import '../data/app_language.dart';
import '../data/audio_controller.dart';
import '../data/models.dart';
import '../pages/episode_page.dart';
import '../theme/app_theme.dart';
import 'app_widgets.dart';

/// 底部导航上面的迷你播放条：正在放的时候随时能暂停、回到这一讲。
/// 没有音频时整条不占高度。
class MiniPlayer extends StatelessWidget {
  const MiniPlayer({super.key});

  @override
  Widget build(BuildContext context) {
    final AudioController audio = AudioController.instance;
    return AnimatedBuilder(
      animation: audio,
      builder: (BuildContext context, Widget? _) {
        final EpisodeInfo? episode = audio.episode;
        if (episode == null) return const SizedBox.shrink();

        final PlayerState state = audio.player.playerState;
        final bool completed =
            state.processingState == ProcessingState.completed;
        final bool busy =
            audio.loading ||
            state.processingState == ProcessingState.loading ||
            state.processingState == ProcessingState.buffering;

        return Material(
          color: context.colors.surfaceHigh,
          child: InkWell(
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (BuildContext _) => EpisodePage(episode: episode),
              ),
            ),
            child: Container(
              height: 58,
              padding: const EdgeInsets.fromLTRB(14, 0, 6, 0),
              decoration: BoxDecoration(
                border: Border(top: BorderSide(color: context.colors.divider)),
              ),
              child: Row(
                children: <Widget>[
                  CoverArt(
                    mark: episode.displayMark,
                    colors: AppPalette.cover(episode.id),
                    imageUrl: episode.headerImageUrl,
                    size: 38,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          episode.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          busy
                              ? tr('正在准备…')
                              : completed
                              ? tr('播放完了')
                              : audio.playing
                              ? tr('正在播放')
                              : tr('已暂停'),
                          style: TextStyle(
                            fontSize: 11.5,
                            color: context.colors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: audio.playing ? tr('暂停') : tr('播放'),
                    onPressed: busy ? null : () => unawaited(audio.toggle()),
                    icon: busy
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : Icon(
                            completed
                                ? Icons.replay_rounded
                                : audio.playing
                                ? Icons.pause_rounded
                                : Icons.play_arrow_rounded,
                          ),
                  ),
                  IconButton(
                    tooltip: tr('关掉'),
                    visualDensity: VisualDensity.compact,
                    onPressed: () => unawaited(audio.clear()),
                    icon: Icon(
                      Icons.close_rounded,
                      size: 19,
                      color: context.colors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
