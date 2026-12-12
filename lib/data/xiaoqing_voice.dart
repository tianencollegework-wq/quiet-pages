import 'dart:async';
import 'dart:io';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_edge_tts/flutter_edge_tts.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app_language.dart';
import 'audio_controller.dart';

/// 小青朗读：把流式回答按句切开发给 Edge 朗读接口，合成一段播一段。
///
/// 合成和播放是流水线：第一句在播的时候，后面的句子已经在合成，
/// 所以句与句之间不会等整个网络往返。
///
/// - 免费、不用 key，但走的是微软 Edge 的非官方接口，随时可能失效；
///   失败只影响朗读，不影响聊天本身。
/// - 默认关闭；打开前会说明回答文字会发到微软在线语音服务。
class XiaoqingVoice extends ChangeNotifier {
  XiaoqingVoice._() {
    // 一句播完才播下一句。
    _player.onPlayerComplete.listen((_) => _finishClip());
    // 播完别把底层播放器释放掉，否则下一句要重新准备，句间会多一段空白。
    unawaited(_player.setReleaseMode(ReleaseMode.stop));
  }

  static final XiaoqingVoice instance = XiaoqingVoice._();

  // 换新 key：旧版默认开启，升级后不能沿用旧设置，避免在用户不知情时
  // 继续把回答发给第三方语音服务。
  static const String _prefKey = 'xiaoqing_voice_on_v2';
  static const String _voiceZh = 'zh-CN-XiaoxiaoNeural';
  static const String _voiceEn = 'en-US-AriaNeural';

  /// 同时最多合成两条：一条在播，一条已经备好。
  static const int _maxSynthesis = 2;

  // 不用 just_audio：项目里的 just_audio_background 要求音源带 MediaItem，
  // 朗读不该出现在通知栏，所以单独用一个播放器。
  final AudioPlayer _player = AudioPlayer();
  final StringBuffer _buffer = StringBuffer();
  final List<Future<Uint8List?>> _clips = <Future<Uint8List?>>[];
  final List<File> _tempFiles = <File>[];
  final List<Completer<void>> _synthWaiters = <Completer<void>>[];

  int _synthInFlight = 0;
  Completer<void>? _playing;
  Directory? _cacheDir;
  int _fileSeq = 0;
  int _run = 0;
  Future<void>? _pump;
  bool _firstClip = true;

  bool _enabled = false;
  bool _loadStarted = false;
  bool _speaking = false;

  /// 合成失败次数，界面拿它决定要不要提示一次。
  int errorTick = 0;
  String? lastError;

  bool get enabled => _enabled;
  bool get speaking => _speaking;

  Future<void> load() async {
    if (_loadStarted) return;
    _loadStarted = true;
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      _enabled = prefs.getBool(_prefKey) ?? false;
    } catch (_) {
      _enabled = false;
    }
    notifyListeners();
  }

  Future<void> toggle() => setEnabled(!_enabled);

  Future<void> setEnabled(bool value) async {
    if (_enabled == value) return;
    _enabled = value;
    notifyListeners();
    if (!value) {
      await stop();
    }
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_prefKey, value);
    } catch (_) {}
  }

  /// 流式回答每来一小段就喂进来，凑够一句就排队。
  void feed(String delta) {
    if (!_enabled || delta.isEmpty) return;
    _buffer.write(delta);
    _drain(isFinal: false);
  }

  /// 回答结束，把剩下的半句也读掉。
  void finish() {
    if (!_enabled) return;
    _drain(isFinal: true);
  }

  Future<void> stop() async {
    _run += 1;
    _clips.clear();
    _buffer.clear();
    _pump = null;
    _firstClip = true;
    _setSpeaking(false);
    try {
      await _player.stop();
    } catch (_) {}
    _finishClip();
    for (final File file in List<File>.of(_tempFiles)) {
      try {
        await file.delete();
      } catch (_) {}
    }
    _tempFiles.clear();
  }

  void _setSpeaking(bool value) {
    if (_speaking == value) return;
    _speaking = value;
    notifyListeners();
  }

  void _finishClip() {
    final Completer<void>? current = _playing;
    if (current != null && !current.isCompleted) current.complete();
  }

  void _drain({required bool isFinal}) {
    String text = _buffer.toString();
    while (true) {
      final int cut = _sentenceEnd(text, first: _firstClip);
      if (cut <= 0) break;
      final String sentence = _clean(text.substring(0, cut));
      text = text.substring(cut);
      if (sentence.isNotEmpty) _enqueue(sentence);
    }

    // 一大段没有标点时，别一直憋着。
    if (text.length > 140) {
      int cut = text.lastIndexOf(RegExp(r'[，,、 ]'));
      if (cut < 60) cut = 140;
      final String sentence = _clean(text.substring(0, cut));
      text = text.substring(cut);
      if (sentence.isNotEmpty) _enqueue(sentence);
    }

    _buffer
      ..clear()
      ..write(text);

    if (isFinal) {
      final String rest = _clean(text);
      _buffer.clear();
      if (rest.isNotEmpty) _enqueue(rest);
    }
  }

  /// 返回句子结束的位置（含标点）；没有结束符返回 -1。
  ///
  /// 第一句在逗号处就提前断开：短句合成快，能更早出声。
  int _sentenceEnd(String text, {required bool first}) {
    final int commaMin = first ? 8 : 32;
    for (int i = 0; i < text.length; i++) {
      final String ch = text[i];
      if ('。！？!?；;\n'.contains(ch)) return i + 1;
      if (i > commaMin && '，,、'.contains(ch)) return i + 1;
    }
    return -1;
  }

  /// 去掉 markdown、链接和多余空白，别把符号念出来。
  String _clean(String raw) {
    return raw
        .replaceAll(RegExp(r'```[\s\S]*?```'), ' ')
        .replaceAllMapped(
          RegExp(r'\[([^\]]*)\]\([^)]*\)'),
          (Match m) => m.group(1) ?? '',
        )
        .replaceAll(RegExp(r'https?://\S+'), ' ')
        .replaceAll(RegExp(r'[*_#>`~]'), '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  void _enqueue(String sentence) {
    if (sentence.length < 2) return;
    final int run = _run;
    _firstClip = false;
    // 立刻开始合成，不等轮到它播放——这是句间不卡顿的关键。
    _clips.add(_synthesize(sentence, run));
    _pump ??= _runQueue();
  }

  Future<void> _runQueue() async {
    final int run = _run;
    _setSpeaking(true);
    try {
      while (_clips.isNotEmpty && run == _run) {
        final Future<Uint8List?> clip = _clips.removeAt(0);
        final Uint8List? bytes = await clip;
        if (run != _run) break;
        if (bytes == null || bytes.isEmpty) continue;
        await _play(bytes, run);
      }
    } finally {
      if (run == _run) {
        if (_clips.isNotEmpty) {
          _pump = _runQueue();
        } else {
          _pump = null;
          _setSpeaking(false);
        }
      }
    }
  }

  Future<void> _acquireSynth() async {
    if (_synthInFlight < _maxSynthesis) {
      _synthInFlight += 1;
      return;
    }
    final Completer<void> waiter = Completer<void>();
    _synthWaiters.add(waiter);
    await waiter.future;
  }

  void _releaseSynth() {
    if (_synthWaiters.isNotEmpty) {
      // 名额直接转交给排队的那一条。
      _synthWaiters.removeAt(0).complete();
    } else if (_synthInFlight > 0) {
      _synthInFlight -= 1;
    }
  }

  Future<Uint8List?> _synthesize(String text, int run) async {
    await _acquireSynth();
    if (run != _run) {
      _releaseSynth();
      return null;
    }
    FlutterEdgeTts? tts;
    try {
      // 讲道音频在播就先停一下，别两种声音打架。
      if (AudioController.instance.playing) {
        await AudioController.instance.player.pause();
      }
      final bool en = AppLanguageController.instance.isEnglish;
      tts = FlutterEdgeTts(
        voice: en ? _voiceEn : _voiceZh,
        outputFormat: EdgeTtsOutputFormat.audio24Khz96KbitrateMonoMp3,
      );
      final dynamic result = await tts.synthesize(text);
      final List<int> data = result.audioBytes as List<int>;
      return Uint8List.fromList(data);
    } catch (error) {
      debugPrint('xiaoqing voice failed: $error');
      lastError = error.toString();
      errorTick += 1;
      notifyListeners();
      return null;
    } finally {
      _releaseSynth();
      try {
        await tts?.close();
      } catch (_) {}
    }
  }

  Future<void> _play(Uint8List bytes, int run) async {
    File? file;
    final Completer<void> done = Completer<void>();
    _playing = done;
    try {
      final Directory dir = _cacheDir ??= await getTemporaryDirectory();
      file = File('${dir.path}/xq_voice_${_fileSeq++}.mp3');
      await file.writeAsBytes(bytes, flush: false);
      _tempFiles.add(file);
      if (run != _run) return;
      await _player.play(DeviceFileSource(file.path));
      await done.future.timeout(
        const Duration(seconds: 30),
        onTimeout: () {},
      );
    } catch (error) {
      debugPrint('xiaoqing voice playback failed: $error');
      lastError = tr('播放：$error', 'Playback: $error');
      errorTick += 1;
      notifyListeners();
    } finally {
      _playing = null;
      if (file != null) {
        _tempFiles.remove(file);
        try {
          if (await file.exists()) await file.delete();
        } catch (_) {}
      }
    }
  }
}
