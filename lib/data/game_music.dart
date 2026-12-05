import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 玩家手机上的现场游戏配乐。
///
/// 默认开启：进入游戏后自动播放，不喜欢的同学可以点右上角的音符关掉；
/// 选择会记在这台手机上。音频是原创的短循环，
/// 放在 assets/audio/game-loop.wav，不依赖网络。
class GameMusicController {
  static const String _prefKey = 'qjw.game.music.on';
  static const String _asset = 'audio/game-loop.wav';

  final AudioPlayer _player = AudioPlayer();
  bool _enabled = true;
  bool _prepared = false;
  bool _playing = false;
  bool _wantPlaying = false;
  bool _disposed = false;

  bool get enabled => _enabled;
  bool get playing => _playing;

  Future<void> load() async {
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      _enabled = prefs.getBool(_prefKey) ?? true;
    } catch (_) {
      _enabled = true;
    }
    if (_disposed) return;
    try {
      // 跟其他音频混音，不打断正在播放的讲道 / 课程音频。
      await _player.setAudioContext(
        AudioContextConfig(focus: AudioContextConfigFocus.mixWithOthers)
            .build(),
      );
      await _player.setReleaseMode(ReleaseMode.loop);
      await _player.setVolume(0.32);
    } catch (error) {
      debugPrint('game music setup failed: $error');
    }
  }

  Future<void> setEnabled(bool value) async {
    if (_disposed || _enabled == value) return;
    _enabled = value;
    if (!value) {
      await stop();
    }
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_prefKey, value);
    } catch (_) {}
  }

  Future<void> start() async {
    if (_disposed || !_enabled) return;
    _wantPlaying = true;
    if (_playing) return;
    try {
      if (!_prepared) {
        await _player.setSource(AssetSource(_asset));
        _prepared = true;
      }
      // 加载 / 恢复期间可能已经进入报告页、切到后台或被关掉。
      if (_disposed || !_enabled || !_wantPlaying) return;
      await _player.resume();
      if (_disposed || !_enabled || !_wantPlaying) {
        await _player.pause();
        return;
      }
      _playing = true;
    } catch (error) {
      debugPrint('game music start failed: $error');
    }
  }

  Future<void> pause() async {
    _wantPlaying = false;
    if (_disposed || !_playing) return;
    _playing = false;
    try {
      await _player.pause();
    } catch (error) {
      debugPrint('game music pause failed: $error');
    }
  }

  Future<void> stop() async {
    _wantPlaying = false;
    _playing = false;
    try {
      await _player.stop();
      await _player.seek(Duration.zero);
    } catch (error) {
      debugPrint('game music stop failed: $error');
    }
  }

  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    _wantPlaying = false;
    _playing = false;
    try {
      await _player.dispose();
    } catch (_) {}
  }
}
