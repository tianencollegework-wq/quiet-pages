import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import '../data/app_language.dart';
import '../data/game_music.dart';
import '../data/models.dart';
import '../data/xiaoqing_float_state.dart';
import '../theme/app_theme.dart';

/// 玩家手机上的现场游戏。
///
/// 这里只管当前这一局的展示和答题；房间、计分和报告都在独立游戏服务器上。
/// 网络短暂抖动会自动重连，服务器会重发当前题目 / 公布 / 最终状态，
/// 所以不要让一次断线把用户赶回课堂页。
enum _GameStage { connecting, lobby, question, reveal, finalResult, closed }

/// 交完答案等待时说的话。一句一句轮着来，让人别盯着空屏。
const List<List<String>> _waitPhrases = <List<String>>[
  <String>['好快！你是天才吗？', 'So fast. Are you a genius?'],
  <String>['手速惊人！', 'Lightning hands!'],
  <String>['这速度，服了。', 'That speed. Wow.'],
  <String>['答得漂亮。', 'Nicely done.'],
  <String>['稳！就等其他人了。', 'Solid. Now we wait.'],
  <String>['已经交卷，等人到齐。', 'Locked in. Waiting for the rest.'],
  <String>['不错不错，继续保持。', 'Nice. Keep it going.'],
];

/// 名次尽量写成「第一名」，只有 4 名以后才用数字。
String gameRankLabel(int rank) {
  if (rank <= 0) return '—';
  switch (rank) {
    case 1:
      return tr('第一名', '1st place');
    case 2:
      return tr('第二名', '2nd place');
    case 3:
      return tr('第三名', '3rd place');
    default:
      return tr('第$rank名', 'No. $rank');
  }
}

class GamePage extends StatefulWidget {
  const GamePage({
    super.key,
    required this.ticket,
    required this.gameOrigin,
    required this.name,
  });

  final String ticket;
  final String gameOrigin;
  final String name;

  @override
  State<GamePage> createState() => _GamePageState();
}

class _GamePageState extends State<GamePage> with WidgetsBindingObserver {
  static const List<Color> _optionColors = <Color>[
    Color(0xFFE0645B),
    Color(0xFF4D7DD8),
    Color(0xFFD39B36),
    Color(0xFF5C9A48),
  ];
  static const List<IconData> _optionIcons = <IconData>[
    Icons.change_history_rounded,
    Icons.diamond_outlined,
    Icons.circle,
    Icons.square_rounded,
  ];

  WebSocketChannel? _channel;
  StreamSubscription<dynamic>? _subscription;
  Timer? _reconnectTimer;
  Timer? _ticker;
  Stopwatch? _questionClock;
  int _socketGeneration = 0;
  bool _socketGoneHandled = false;
  bool _disposed = false;
  bool _noReconnect = false;

  _GameStage _stage = _GameStage.connecting;
  bool _connected = false;
  int _reconnectAttempt = 0;
  String _connectError = '';
  String _roomTitle = tr('现场游戏', 'Live game');
  String _playerName = '';
  int _playerCount = 0;
  int _questionCount = 0;
  bool _locked = false;
  GameQuestion? _question;
  GameReveal? _reveal;
  GameFinalResult? _finalResult;
  int? _choice;
  int _answerCount = 0;
  int _remainingMs = 0;
  bool _answerLate = false;
  String _waitPhrase = '';
  final Set<int> _multiPick = <int>{};
  String _closedTitle = tr('这一局已经结束', 'This round has ended');
  String _closedMessage = tr(
    '游戏房间已经关闭，可以回到课堂页。',
    'The game room is closed. You can go back to class.',
  );
  final GameMusicController _music = GameMusicController();
  final XiaoqingFloatSuppression _floatSuppression =
      XiaoqingFloatSuppression();
  bool _musicLoaded = false;
  final GlobalKey _resultCardKey = GlobalKey();
  bool _sharingResult = false;

  bool get _canAnswer =>
      _stage == _GameStage.question &&
      _connected &&
      !_answerLate &&
      _question != null &&
      _choice == null &&
      _remainingMs > 0;

  @override
  void initState() {
    super.initState();
    // 现场游戏从进场到最终成绩都收起悬浮小青，避免挡住题目和操作。
    _floatSuppression.start();
    _playerName = widget.name;
    WidgetsBinding.instance.addObserver(this);
    unawaited(_loadMusic());
    unawaited(_connect());
  }

  @override
  void dispose() {
    _disposed = true;
    _noReconnect = true;
    _floatSuppression.dispose();
    WidgetsBinding.instance.removeObserver(this);
    _reconnectTimer?.cancel();
    _ticker?.cancel();
    unawaited(_music.dispose());
    final StreamSubscription<dynamic>? sub = _subscription;
    _subscription = null;
    if (sub != null) unawaited(sub.cancel());
    final WebSocketChannel? channel = _channel;
    _channel = null;
    if (channel != null) {
      unawaited(channel.sink.close());
    }
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      if (mounted &&
          !_connected &&
          !_noReconnect &&
          _stage != _GameStage.finalResult &&
          _stage != _GameStage.closed) {
        _reconnectTimer?.cancel();
        unawaited(_connect());
      }
      _syncMusicForStage();
    } else if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      unawaited(_music.pause());
    }
  }

  Future<void> _loadMusic() async {
    await _music.load();
    if (!mounted) return;
    setState(() => _musicLoaded = true);
    _syncMusicForStage();
  }

  /// 配乐跟着这一局的阶段走：大厅、答题、公布时播放；报告和关闭页停下。
  void _syncMusicForStage() {
    if (!_musicLoaded || !mounted) return;
    final bool active =
        _stage == _GameStage.lobby ||
        _stage == _GameStage.question ||
        _stage == _GameStage.reveal;
    if (_music.enabled && active) {
      unawaited(_music.start());
    } else if (_stage == _GameStage.finalResult ||
        _stage == _GameStage.closed) {
      unawaited(_music.stop());
    } else {
      unawaited(_music.pause());
    }
  }

  Future<void> _toggleMusic() async {
    if (!_musicLoaded) return;
    final bool next = !_music.enabled;
    await _music.setEnabled(next);
    if (next) {
      _syncMusicForStage();
    } else {
      await _music.stop();
    }
    if (mounted) setState(() {});
  }

  // ------------------------------------------------------------------ socket

  Uri _socketUri() {
    final Uri base = Uri.parse(widget.gameOrigin);
    final String scheme = base.scheme == 'https' ? 'wss' : 'ws';
    return base.replace(
      scheme: scheme,
      path: '/ws',
      queryParameters: <String, String>{
        'ticket': widget.ticket,
        'name': widget.name,
      },
    );
  }

  Future<void> _connect() async {
    if (_disposed || _noReconnect) return;
    _reconnectTimer?.cancel();
    final int generation = ++_socketGeneration;
    _socketGoneHandled = false;
    final StreamSubscription<dynamic>? oldSub = _subscription;
    _subscription = null;
    if (oldSub != null) unawaited(oldSub.cancel());
    final WebSocketChannel? oldChannel = _channel;
    _channel = null;
    if (oldChannel != null) unawaited(oldChannel.sink.close());

    if (mounted) {
      setState(() {
        _connected = false;
        if (_stage == _GameStage.connecting) {
          _connectError = _reconnectAttempt == 0
              ? ''
              : tr('正在重新连接…', 'Reconnecting…');
        }
      });
    }

    final WebSocketChannel channel;
    try {
      channel = WebSocketChannel.connect(_socketUri());
    } catch (_) {
      _handleSocketGone(
        generation,
        message: tr(
          '连不上游戏服务器，正在重试…',
          'Cannot reach the game server. Retrying…',
        ),
      );
      return;
    }
    _channel = channel;
    _subscription = channel.stream.listen(
      (dynamic raw) => _onSocketData(generation, raw),
      onError: (Object error) {
        _handleSocketGone(
          generation,
          message: tr(
            '网络断开了，正在自动重连…',
            'Network lost. Reconnecting automatically…',
          ),
        );
      },
      onDone: () {
        if (generation != _socketGeneration) return;
        if (_noReconnect ||
            _stage == _GameStage.finalResult ||
            _stage == _GameStage.closed) {
          return;
        }
        final int? code = channel.closeCode;
        if (_isTerminalClose(code)) {
          _showClosedForCode(code);
          return;
        }
        _handleSocketGone(
          generation,
          message: tr(
            '连接断开了，正在自动重连…',
            'Connection lost. Reconnecting automatically…',
          ),
        );
      },
      cancelOnError: false,
    );

    unawaited(
      channel.ready
          .timeout(const Duration(seconds: 8))
          .then<void>((_) {
            if (_disposed || generation != _socketGeneration) return;
            if (mounted) {
              setState(() {
                _connected = true;
                _connectError = '';
              });
            }
          })
          .catchError((Object _) {
            _handleSocketGone(
              generation,
              message: tr(
                '连不上游戏服务器，正在重试…',
                'Cannot reach the game server. Retrying…',
              ),
            );
          }),
    );
  }

  void _handleSocketGone(int generation, {required String message}) {
    if (_disposed || generation != _socketGeneration || _socketGoneHandled) {
      return;
    }
    _socketGoneHandled = true;
    if (_noReconnect ||
        _stage == _GameStage.finalResult ||
        _stage == _GameStage.closed) {
      return;
    }
    final StreamSubscription<dynamic>? sub = _subscription;
    _subscription = null;
    if (sub != null) unawaited(sub.cancel());
    final WebSocketChannel? lostChannel = _channel;
    _channel = null;
    if (lostChannel != null) unawaited(lostChannel.sink.close());
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    if (mounted) {
      setState(() {
        _connected = false;
        _connectError = message;
      });
    }
    final int delay = const <int>[
      1000,
      2000,
      4000,
      5000,
    ][math.min(_reconnectAttempt, 3)];
    _reconnectAttempt += 1;
    _reconnectTimer = Timer(Duration(milliseconds: delay), () {
      unawaited(_connect());
    });
  }

  bool _isTerminalClose(int? code) {
    return code == 4001 ||
        code == 4002 ||
        code == 4003 ||
        code == 4004 ||
        code == 4005 ||
        code == 4006;
  }

  void _showClosedForCode(int? code) {
    _noReconnect = true;
    _ticker?.cancel();
    if (!mounted) return;
    String title;
    String message;
    switch (code) {
      case 4001:
        title = tr('已在另一处加入', 'Joined somewhere else');
        message = tr(
          '这个身份在另一个页面重新连上了。为避免重复答题，这一页已经停止。',
          'This name reconnected in another window. This page has stopped to prevent duplicate answers.',
        );
        break;
      case 4002:
        title = tr('这场游戏满了', 'This game is full');
        message = tr(
          '现场最多 25 人，等下一场再一起玩。',
          'The room holds up to 25 people. Join the next game.',
        );
        break;
      case 4003:
        title = tr('加入已锁定', 'Joining is locked');
        message = tr(
          '主持人已经开始，暂时不接受新的玩家。',
          'The host has started and is not taking new players.',
        );
        break;
      case 4004:
        title = tr('没有进行中的游戏', 'No game in progress');
        message = tr(
          '这场游戏可能已经结束，回到课堂页看看最新状态。',
          'This game may have ended. Go back to class to check.',
        );
        break;
      case 4005:
        title = tr('你被移出了游戏', 'You were removed from the game');
        message = tr(
          '主持人把你从这一场移除了，可以回到课堂页。',
          'The host removed you from this game. You can go back to class.',
        );
        break;
      case 4006:
        title = tr('这一局结束了', 'This round has ended');
        message = tr(
          '游戏房间已经关闭，完整报告在主持人的电脑上。',
          'The game room is closed. The host has the full report.',
        );
        break;
      default:
        title = tr('连接断开了', 'Connection lost');
        message = tr(
          '游戏服务器暂时连不上，可以回到课堂页稍后再试。',
          'Cannot reach the game server. Go back to class and try again later.',
        );
    }
    setState(() {
      _stage = _GameStage.closed;
      _closedTitle = title;
      _closedMessage = message;
      _connected = false;
    });
    _syncMusicForStage();
  }

  void _onSocketData(int generation, dynamic raw) {
    if (_disposed || generation != _socketGeneration) return;
    if (raw is! String) return;
    dynamic decoded;
    try {
      decoded = jsonDecode(raw);
    } catch (_) {
      return;
    }
    if (decoded is! Map) return;
    final Map<String, dynamic> data = decoded.map<String, dynamic>(
      (dynamic key, dynamic value) => MapEntry<String, dynamic>('$key', value),
    );
    _onMessage(data);
  }

  void _onMessage(Map<String, dynamic> data) {
    if (!mounted || _disposed) return;
    final String type = data['type'] is String ? data['type'] as String : '';
    switch (type) {
      case 'joined':
        final Map<String, dynamic> player = _asMap(data['player']);
        final GameRoomInfo room = GameRoomInfo.fromJson(_asMap(data['room']));
        _reconnectAttempt = 0;
        setState(() {
          _connected = true;
          _connectError = '';
          _playerName = _textOr(player['name'], _playerName);
          _roomTitle = room.title.trim().isEmpty
              ? tr('现场游戏', 'Live game')
              : room.title;
          _playerCount = room.playerCount;
          _questionCount = room.questionCount;
          _locked = room.locked;
          _stage = room.state == 'question' || room.state == 'reveal'
              ? _stage
              : _GameStage.lobby;
        });
        break;
      case 'lobby':
        final GameLobbyInfo lobby = GameLobbyInfo.fromJson(data);
        _ticker?.cancel();
        setState(() {
          _connected = true;
          _stage = _GameStage.lobby;
          _roomTitle = lobby.title.trim().isEmpty
              ? tr('现场游戏', 'Live game')
              : lobby.title;
          _playerCount = lobby.playerCount;
          _questionCount = lobby.questionCount;
          _locked = lobby.locked;
          _choice = null;
          _answerLate = false;
        });
        break;
      case 'question':
        final GameQuestion question = GameQuestion.fromJson(data);
        _ticker?.cancel();
        setState(() {
          _connected = true;
          _stage = _GameStage.question;
          _question = question;
          _reveal = null;
          _finalResult = null;
          _choice = question.answeredChoice;
          _answerLate = false;
          _remainingMs = question.remainingMs;
          _answerCount = 0;
          _multiPick
            ..clear()
            ..addAll(question.answeredChoices);
          if (question.answeredChoice != null) _pickWaitPhrase();
        });
        _beginQuestionClock();
        break;
      case 'answer_ack':
        final GameAnswerAck ack = GameAnswerAck.fromJson(data);
        setState(() {
          _connected = true;
          _choice = ack.choice;
          _multiPick
            ..clear()
            ..addAll(ack.choices);
          _answerCount = ack.answerCount;
          if (ack.playerCount > 0) _playerCount = ack.playerCount;
          _pickWaitPhrase();
        });
        break;
      case 'answer_late':
        setState(() {
          _connected = true;
          _answerLate = true;
          _choice = null;
        });
        if (data['message'] is String) {
          _showSnack(data['message'] as String);
        }
        break;
      case 'reveal':
        final GameReveal reveal = GameReveal.fromJson(data);
        _ticker?.cancel();
        setState(() {
          _connected = true;
          _stage = _GameStage.reveal;
          _reveal = reveal;
          _choice = reveal.choice;
          _multiPick
            ..clear()
            ..addAll(reveal.choices);
          _answerCount = reveal.answerCount;
          _playerCount = reveal.playerCount;
          _remainingMs = 0;
        });
        break;
      case 'final':
        final GameFinalResult result = GameFinalResult.fromJson(data);
        _ticker?.cancel();
        _noReconnect = true;
        setState(() {
          _connected = true;
          _stage = _GameStage.finalResult;
          _finalResult = result;
          _remainingMs = 0;
        });
        break;
      case 'closed':
        _noReconnect = true;
        _ticker?.cancel();
        setState(() {
          _stage = _GameStage.closed;
          _connected = false;
          _closedTitle = tr('这一局结束了', 'This round has ended');
          _closedMessage = tr(
            '游戏房间已经关闭，可以回到课堂页。',
            'The game room has closed. You can return to class.',
          );
        });
        break;
      case 'player_count':
        final int count = data['playerCount'] is num
            ? (data['playerCount'] as num).toInt()
            : 0;
        if (count > 0) setState(() => _playerCount = count);
        break;
      case 'lock_state':
        setState(() => _locked = data['locked'] == true);
        break;
      case 'error':
        _connected = true;
        if (data['code'] == 'kicked') {
          _showClosedForCode(4005);
        } else if (data['message'] is String) {
          _showSnack(data['message'] as String);
        }
        break;
      default:
        break;
    }
    _syncMusicForStage();
  }

  void _pickWaitPhrase() {
    final List<String> pair =
        _waitPhrases[math.Random().nextInt(_waitPhrases.length)];
    _waitPhrase = tr(pair[0], pair[1]);
  }

  /// 交完答案的整屏等待：一句鼓励话 + 已经交了几个人。
  Widget _waitingView() {
    final GameQuestion? question = _question;
    final int seconds = (_remainingMs + 999) ~/ 1000;
    final bool hasChoice =
        question != null &&
        _choice != null &&
        _choice! >= 0 &&
        _choice! < question.options.length;
    final List<int> picked = hasChoice
        ? (question.isMulti && _multiPick.isNotEmpty
              ? (_multiPick.toList()..sort())
              : <int>[_choice!])
        : const <int>[];
    final String pickedLabel = picked
        .where((int index) => index >= 0 && index < question!.options.length)
        .map((int index) => question!.options[index])
        .join('、');
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 20, 24, 34),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            SizedBox(
              width: 96,
              height: 96,
              child: Stack(
                alignment: Alignment.center,
                children: <Widget>[
                  SizedBox(
                    width: 96,
                    height: 96,
                    child: CircularProgressIndicator(
                      strokeWidth: 3,
                      backgroundColor: context.colors.surfaceHigh,
                      valueColor: AlwaysStoppedAnimation<Color>(
                        context.colors.accent,
                      ),
                    ),
                  ),
                  Icon(
                    Icons.check_rounded,
                    size: 38,
                    color: context.colors.accent,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 26),
            Text(
              _waitPhrase.isEmpty
                  ? tr('答案已提交', 'Answer submitted')
                  : _waitPhrase,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 23,
                height: 1.4,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 10),
            Text(
              _question?.isPoll == true
                  ? tr(
                      '已投票 $_answerCount/$_playerCount 人',
                      'Voted · $_answerCount/$_playerCount',
                    )
                  : tr(
                      '已提交 $_answerCount/$_playerCount 人，等其他人答完',
                      'Submitted $_answerCount/$_playerCount · waiting for the rest',
                    ),
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 13,
                color: context.colors.textSecondary,
              ),
            ),
            if (seconds > 0) ...<Widget>[
              const SizedBox(height: 4),
              Text(
                tr('还剩 $seconds 秒公布结果', 'Results in $seconds s'),
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 12.5,
                  color: context.colors.textSecondary,
                ),
              ),
            ],
            if (hasChoice) ...<Widget>[
              const SizedBox(height: 24),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: context.colors.surface,
                  borderRadius: AppRadius.pill,
                  border: Border.all(color: context.colors.divider),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Container(
                      width: 10,
                      height: 10,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: _optionColors[_choice! % _optionColors.length],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        tr(
                          '你选了：$pickedLabel',
                          'You picked: $pickedLabel',
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  void _beginQuestionClock() {
    _ticker?.cancel();
    _questionClock = Stopwatch()..start();
    if (_remainingMs <= 0) return;
    _ticker = Timer.periodic(const Duration(milliseconds: 200), (Timer timer) {
      final GameQuestion? question = _question;
      final Stopwatch? clock = _questionClock;
      if (!mounted || question == null || clock == null) {
        timer.cancel();
        return;
      }
      final int next = question.remainingMsAt(clock.elapsed);
      if (next == _remainingMs) return;
      setState(() => _remainingMs = next);
      if (next <= 0) timer.cancel();
    });
  }

  void _submitAnswer(int index) {
    if (!_canAnswer) return;
    final WebSocketChannel? channel = _channel;
    if (channel == null) {
      _showSnack(tr('还没连上，稍等一下', 'Not connected yet. One moment.'));
      return;
    }
    setState(() {
      _choice = index;
      _answerCount = math.max(_answerCount, 1);
      _answerLate = false;
    });
    unawaited(HapticFeedback.lightImpact());
    try {
      channel.sink.add(
        jsonEncode(<String, dynamic>{'type': 'answer', 'choice': index}),
      );
    } catch (_) {
      setState(() => _choice = null);
      _showSnack(tr('没发出去，正在重连', 'Could not send. Reconnecting.'));
    }
  }

  void _toggleMulti(int index) {
    if (_choice != null || !_connected || _remainingMs <= 0) return;
    unawaited(HapticFeedback.selectionClick());
    setState(() {
      if (!_multiPick.add(index)) _multiPick.remove(index);
    });
  }

  void _submitMulti() {
    if (!_canAnswer || _multiPick.isEmpty) return;
    final WebSocketChannel? channel = _channel;
    if (channel == null) {
      _showSnack(tr('还没连上，稍等一下', 'Not connected yet. One moment.'));
      return;
    }
    final List<int> picks = _multiPick.toList()..sort();
    setState(() {
      _choice = picks.first;
      _answerCount = math.max(_answerCount, 1);
      _answerLate = false;
    });
    unawaited(HapticFeedback.lightImpact());
    try {
      channel.sink.add(
        jsonEncode(<String, dynamic>{'type': 'answer', 'choices': picks}),
      );
    } catch (_) {
      setState(() => _choice = null);
      _showSnack(tr('没发出去，正在重连', 'Could not send. Reconnecting.'));
    }
  }

  void _retryNow() {
    _reconnectAttempt = 0;
    _noReconnect = false;
    _reconnectTimer?.cancel();
    unawaited(_connect());
  }

  void _showSnack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(tr(message))));
  }

  Map<String, dynamic> _asMap(Object? value) =>
      value is Map<String, dynamic> ? value : const <String, dynamic>{};

  String _textOr(Object? value, String fallback) {
    if (value is! String) return fallback;
    final String text = value.trim();
    return text.isEmpty ? fallback : text;
  }

  Future<void> _shareResult() async {
    if (_sharingResult) return;
    final GameFinalResult? result = _finalResult;
    if (result == null) return;
    setState(() => _sharingResult = true);
    try {
      // Logo 先解码，避免分享图片上的角标是空白。
      try {
        await precacheImage(const AssetImage('assets/logo.webp'), context);
      } catch (_) {}
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted) return;

      final RenderObject? renderObject = _resultCardKey.currentContext
          ?.findRenderObject();
      if (renderObject is! RenderRepaintBoundary) {
        throw StateError('game result card is not ready');
      }
      final ui.Image image = await renderObject.toImage(pixelRatio: 3);
      final ByteData? data = await image.toByteData(
        format: ui.ImageByteFormat.png,
      );
      image.dispose();
      if (data == null) throw StateError('game result png is empty');

      final Directory tempDir = await getTemporaryDirectory();
      final File file = File(
        '${tempDir.path}/qjw_game_result_'
        '${DateTime.now().microsecondsSinceEpoch}.png',
      );
      await file.writeAsBytes(data.buffer.asUint8List(), flush: true);
      if (!mounted) return;

      final RenderBox? box = context.findRenderObject() as RenderBox?;
      final String rank = gameRankLabel(result.rank);
      final String caption = tr(
        '我在「$_roomTitle」拿了$rank，${result.score} 分，'
            '答对 ${result.correctCount}/${result.totalQuestions} 题。\n'
            '青椒味 · QJW',
        'I finished $rank in "$_roomTitle" with ${result.score} points and '
            '${result.correctCount}/${result.totalQuestions} correct.\nQJW',
      );
      final ShareResult shareResult = await SharePlus.instance.share(
        ShareParams(
          files: <XFile>[XFile(file.path, mimeType: 'image/png')],
          text: caption,
          subject: tr('青椒味 · 我的战绩', 'QJW · My game result'),
          title: tr('青椒味 · 我的战绩', 'QJW · My game result'),
          sharePositionOrigin: box == null
              ? null
              : box.localToGlobal(Offset.zero) & box.size,
        ),
      );
      if (!mounted) return;
      if (shareResult.status == ShareResultStatus.unavailable) {
        _showSnack(
          tr(
            '分享面板暂时用不了，请稍后再试',
            'Sharing is unavailable right now. Try again later.',
          ),
        );
      }
    } catch (error) {
      debugPrint('game result share failed: $error');
      if (mounted) {
        _showSnack(
          tr(
            '战绩图片生成失败，请再试一次',
            'Could not make the result image. Try again.',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _sharingResult = false);
    }
  }

  // -------------------------------------------------------------------- UI

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(_roomTitle, maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: <Widget>[
          IconButton(
            tooltip: _music.enabled
                ? tr('关闭配乐', 'Turn music off')
                : tr('打开配乐', 'Turn music on'),
            onPressed: _musicLoaded ? _toggleMusic : null,
            icon: AnimatedSwitcher(
              duration: const Duration(milliseconds: 180),
              transitionBuilder: (Widget child, Animation<double> animation) =>
                  ScaleTransition(scale: animation, child: child),
              child: Icon(
                _music.enabled
                    ? Icons.music_note_rounded
                    : Icons.music_off_rounded,
                key: ValueKey<bool>(_music.enabled),
                color: _music.enabled
                    ? context.colors.accent
                    : context.colors.textSecondary,
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(right: 10),
            child: _ConnectionDot(connected: _connected),
          ),
        ],
      ),
      body: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: <Color>[
              context.colors.accent.withValues(alpha: 0.045),
              context.colors.background,
              context.colors.info.withValues(alpha: 0.035),
            ],
          ),
        ),
        child: Column(
          children: <Widget>[
            if (!_connected &&
                _stage != _GameStage.connecting &&
                _stage != _GameStage.closed &&
                _stage != _GameStage.finalResult)
              _ReconnectBanner(message: _connectError),
            Expanded(child: _body()),
          ],
        ),
      ),
    );
  }

  Widget _body() {
    switch (_stage) {
      case _GameStage.connecting:
        return _connectingView();
      case _GameStage.lobby:
        return _lobbyView();
      case _GameStage.question:
        return _choice != null ? _waitingView() : _questionView();
      case _GameStage.reveal:
        return _revealView();
      case _GameStage.finalResult:
        return _finalView();
      case _GameStage.closed:
        return _closedView();
    }
  }

  Widget _connectingView() {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            const _GameLogo(size: 82),
            const SizedBox(height: 22),
            Text(
              tr('正在加入现场游戏', 'Joining the live game'),
              style: const TextStyle(fontSize: 23, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            Text(
              _reconnectAttempt == 0
                  ? tr('用 $_playerName 的名字进场…', 'Joining as $_playerName…')
                  : tr('网络有点抖，正在自动重连…', 'Reconnecting automatically…'),
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 13,
                height: 1.6,
                color: context.colors.textSecondary,
              ),
            ),
            if (_connectError.isNotEmpty) ...<Widget>[
              const SizedBox(height: 12),
              Text(
                tr(_connectError),
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12.5, color: context.colors.warning),
              ),
            ],
            const SizedBox(height: 24),
            if (_reconnectAttempt > 0)
              TextButton(
                onPressed: _retryNow,
                child: Text(tr('马上重试', 'Retry now')),
              ),
          ],
        ),
      ),
    );
  }

  Widget _lobbyView() {
    return RefreshIndicator(
      onRefresh: () async {
        _retryNow();
        await Future<void>.delayed(const Duration(milliseconds: 350));
      },
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 20, 16, 32),
        children: <Widget>[
          Container(
            padding: const EdgeInsets.fromLTRB(20, 24, 20, 26),
            decoration: BoxDecoration(
              borderRadius: const BorderRadius.all(Radius.circular(26)),
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: <Color>[
                  Color(0xFF12372B),
                  Color(0xFF2D724A),
                  Color(0xFF1E5162),
                ],
              ),
              border: Border.all(color: const Color(0x3D9BE56B)),
              boxShadow: const <BoxShadow>[
                BoxShadow(
                  color: Color(0x33000000),
                  blurRadius: 24,
                  offset: Offset(0, 12),
                ),
              ],
            ),
            child: Column(
              children: <Widget>[
                const _GameLogo(size: 76),
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.22),
                    borderRadius: AppRadius.pill,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      const Icon(
                        Icons.circle,
                        size: 7,
                        color: Color(0xFF9CE56A),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        tr('已加入', 'JOINED'),
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.8,
                          color: Color(0xFFE5F8D8),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 18),
                Text(
                  _roomTitle,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 28,
                    height: 1.25,
                    fontWeight: FontWeight.w800,
                    color: Colors.white,
                  ),
                ),
                const SizedBox(height: 9),
                Text(
                  tr(
                    '等主持人开始，题目会自己出现在手机上',
                    'Wait for the host to start. Questions will appear on your phone.',
                  ),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 13,
                    height: 1.55,
                    color: Colors.white.withValues(alpha: 0.72),
                  ),
                ),
                const SizedBox(height: 22),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: _LobbyStat(
                        icon: Icons.groups_2_outlined,
                        value: '$_playerCount',
                        label: tr('玩家', 'Players'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _LobbyStat(
                        icon: Icons.quiz_outlined,
                        value: '$_questionCount',
                        label: tr('题目', 'Questions'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          _MusicPill(
            ready: _musicLoaded,
            enabled: _music.enabled,
            onTap: _toggleMusic,
          ),
          const SizedBox(height: 12),
          Material(
            color: context.colors.surface,
            borderRadius: AppRadius.card,
            child: Padding(
              padding: const EdgeInsets.all(17),
              child: Row(
                children: <Widget>[
                  Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                      color: context.colors.accent.withValues(alpha: 0.12),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      Icons.person_outline,
                      size: 22,
                      color: context.colors.accent,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          tr('你的名字', 'Your name'),
                          style: TextStyle(
                            fontSize: 11.5,
                            color: context.colors.textSecondary,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          _playerName,
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (_locked)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: context.colors.warning.withValues(alpha: 0.12),
                        borderRadius: AppRadius.pill,
                      ),
                      child: Text(
                        tr('已锁定', 'Locked'),
                        style: TextStyle(
                          fontSize: 11,
                          color: context.colors.warning,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 18),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              SizedBox(
                width: 15,
                height: 15,
                child: CircularProgressIndicator(
                  strokeWidth: 1.8,
                  color: context.colors.accent,
                ),
              ),
              const SizedBox(width: 9),
              Text(
                                  tr('等主持人开始…', 'Waiting for the host…'),
                style: TextStyle(
                  fontSize: 13,
                  color: context.colors.textSecondary,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _questionView() {
    final GameQuestion? question = _question;
    if (question == null) return _connectingView();
    final double progress = (question.timeLimit * 1000) <= 0
        ? 0
        : (_remainingMs / (question.timeLimit * 1000)).clamp(0.0, 1.0);
    final int seconds = (_remainingMs + 999) ~/ 1000;
    final bool urgent = seconds <= 5;
    final bool isMulti = question.isMulti;
    final bool isPoll = question.isPoll;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
      children: <Widget>[
        Row(
          children: <Widget>[
            Text(
              tr(
                '第 ${question.index + 1} / ${question.total} 题',
                'Question ${question.index + 1} / ${question.total}',
              ),
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.2,
                color: context.colors.textSecondary,
              ),
            ),
            const Spacer(),
            _TimerBubble(seconds: seconds, progress: progress, urgent: urgent),
          ],
        ),
        const SizedBox(height: 10),
        ClipRRect(
          borderRadius: AppRadius.pill,
          child: LinearProgressIndicator(
            value: progress,
            minHeight: 7,
            backgroundColor: context.colors.surfaceHigh,
            valueColor: AlwaysStoppedAnimation<Color>(
              urgent ? context.colors.danger : context.colors.accent,
            ),
          ),
        ),
        const SizedBox(height: 20),
        Container(
          padding: const EdgeInsets.fromLTRB(18, 15, 18, 18),
          decoration: BoxDecoration(
            color: context.colors.surface,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: context.colors.divider),
            boxShadow: <BoxShadow>[
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.07),
                blurRadius: 16,
                offset: const Offset(0, 7),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Container(
                    width: 24,
                    height: 24,
                    decoration: BoxDecoration(
                      color: context.colors.accent.withValues(alpha: 0.13),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Icon(
                      Icons.bolt_rounded,
                      size: 15,
                      color: context.colors.accent,
                    ),
                  ),
                  const SizedBox(width: 7),
                  Text(
                    tr('题目', 'QUESTION'),
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1.1,
                      color: context.colors.textSecondary,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                question.prompt,
                style: const TextStyle(
                  fontSize: 24,
                  height: 1.42,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        for (int index = 0; index < question.options.length; index += 1)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: _AnswerOption(
              index: index,
              text: question.options[index],
              color: _optionColors[index % _optionColors.length],
              icon: _optionIcons[index % _optionIcons.length],
              selected: isMulti ? _multiPick.contains(index) : _choice == index,
              disabled: _choice != null || !_connected || _remainingMs <= 0,
              onTap: () => isMulti ? _toggleMulti(index) : _submitAnswer(index),
            ),
          ),
        if (isMulti && _choice == null)
          Padding(
            padding: const EdgeInsets.only(top: 2, bottom: 8),
            child: FilledButton(
              onPressed: _multiPick.isEmpty || !_connected || _remainingMs <= 0
                  ? null
                  : _submitMulti,
              child: Text(
                tr(
                  '提交（已选 ${_multiPick.length} 个）',
                  'Submit (${_multiPick.length} picked)',
                ),
              ),
            ),
          ),
        const SizedBox(height: 7),
        if (_answerLate)
          _AnswerHint(
            icon: Icons.timer_off_outlined,
            color: context.colors.warning,
            text: tr(
              '这次没赶上，等下一题',
              'You missed this one. Wait for the next question.',
            ),
          )
        else if (isMulti)
          _AnswerHint(
            icon: Icons.check_box_outlined,
            color: context.colors.textSecondary,
            text: tr(
              '可以选多个，全对才得分。选完点提交。',
              'You can pick more than one. All correct scores. Tap submit.',
            ),
          )
        else if (isPoll)
          _AnswerHint(
            icon: Icons.how_to_vote_outlined,
            color: context.colors.textSecondary,
            text: tr(
              '投票没有对错，选一个就行。',
              'A poll has no right answer. Pick one.',
            ),
          )
        else
          _AnswerHint(
            icon: Icons.tap_and_play,
            color: context.colors.textSecondary,
            text: tr(
              '选一个答案，答得越快分越高',
              'Pick an answer. Quicker correct answers score higher.',
            ),
          ),
      ],
    );
  }

  Widget _revealView() {
    final GameReveal? reveal = _reveal;
    if (reveal == null) return _connectingView();
    final bool isPoll = reveal.isPoll;
    final bool isMulti = reveal.isMulti;
    final bool? correct = reveal.unanswered || isPoll ? null : reveal.correct;
    final Color statusColor = isPoll
        ? context.colors.info
        : correct == true
        ? context.colors.success
        : correct == false
        ? context.colors.danger
        : context.colors.textSecondary;
    final IconData statusIcon = isPoll
        ? Icons.how_to_vote_outlined
        : correct == true
        ? Icons.check_circle
        : correct == false
        ? Icons.cancel
        : Icons.remove_circle_outline;
    final String statusText = isPoll
        ? tr('投票已记录', 'Vote recorded')
        : correct == true
        ? (isMulti ? tr('全对', 'All correct') : tr('答对了', 'Correct'))
        : correct == false
        ? (isMulti ? tr('没全对', 'Not all correct') : tr('答错了', 'Wrong'))
        : tr('这题没作答', 'No answer');
    final GameQuestion? question = _question;
    final List<int> keyIndexes = reveal.correctIndices.isNotEmpty
        ? reveal.correctIndices
        : (reveal.correctIndex >= 0
              ? <int>[reveal.correctIndex]
              : const <int>[]);
    String correctAnswerText = '';
    if (!isPoll && question != null) {
      correctAnswerText = keyIndexes
          .where((int index) => index >= 0 && index < question.options.length)
          .map((int index) => question.options[index])
          .join('、');
    }
    final String? correctAnswer = correctAnswerText.isEmpty
        ? null
        : correctAnswerText;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 30),
      children: <Widget>[
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: statusColor.withValues(alpha: 0.09),
            borderRadius: AppRadius.card,
            border: Border.all(color: statusColor.withValues(alpha: 0.25)),
          ),
          child: Column(
            children: <Widget>[
              Container(
                width: 64,
                height: 64,
                decoration: BoxDecoration(
                  color: statusColor.withValues(alpha: 0.12),
                  shape: BoxShape.circle,
                ),
                child: Icon(statusIcon, size: 36, color: statusColor),
              ),
              const SizedBox(height: 8),
              Text(
                statusText,
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                  color: statusColor,
                ),
              ),
              if (correctAnswer != null) ...<Widget>[
                const SizedBox(height: 10),
                Text(
                  tr('正确答案：$correctAnswer', 'Correct answer: $correctAnswer'),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 13,
                    height: 1.55,
                    color: context.colors.textSecondary,
                  ),
                ),
              ],
            ],
          ),
        ),
        if (!isPoll) ...<Widget>[
          const SizedBox(height: 14),
          Row(
            children: <Widget>[
              Expanded(
                child: _ResultStat(
                  label: tr('本题得分', 'Question score'),
                  value: '+${reveal.points}',
                  color: reveal.correct
                      ? context.colors.accent
                      : context.colors.textSecondary,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _ResultStat(
                  label: tr('总分', 'Total score'),
                  value: '${reveal.score}',
                  color: context.colors.textPrimary,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _ResultStat(
                  label: tr('当前名次', 'Current rank'),
                  value: gameRankLabel(reveal.rank),
                  color: context.colors.info,
                ),
              ),
            ],
          ),
        ],
        const SizedBox(height: 22),
        if (question != null)
          Text(
            question.prompt,
            style: const TextStyle(
              fontSize: 18,
              height: 1.45,
              fontWeight: FontWeight.w600,
            ),
          ),
        const SizedBox(height: 10),
        Text(
          isPoll
              ? tr(
                  '${reveal.answerCount} / ${reveal.playerCount} 人已投 · 等主持人下一题',
                  '${reveal.answerCount} / ${reveal.playerCount} voted · waiting for host',
                )
              : tr(
                  '${reveal.answerCount} / ${reveal.playerCount} 人作答 · 等主持人下一题',
                  '${reveal.answerCount} / ${reveal.playerCount} answered · waiting for host',
                ),
          style: TextStyle(
            fontSize: 12.5,
            height: 1.55,
            color: context.colors.textSecondary,
          ),
        ),
      ],
    );
  }

  Widget _finalView() {
    final GameFinalResult? result = _finalResult;
    if (result == null) return _connectingView();
    final List<GamePodiumEntry> podium = result.podium
        .where((GamePodiumEntry entry) => entry.rank > 0)
        .toList(growable: false);
    return ListView(
      padding: EdgeInsets.zero,
      children: <Widget>[
        RepaintBoundary(
          key: _resultCardKey,
          child: Container(
            color: context.colors.background,
            padding: const EdgeInsets.fromLTRB(16, 18, 16, 18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                const Center(child: _GameLogo(size: 54)),
                const SizedBox(height: 10),
                Text(
                  tr('本场结束', 'Game over'),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1.2,
                    color: context.colors.accent,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  _roomTitle,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 25,
                    height: 1.3,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 20),
                Container(
                  padding: const EdgeInsets.fromLTRB(18, 20, 18, 18),
                  decoration: BoxDecoration(
                    borderRadius: AppRadius.card,
                    gradient: const LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: <Color>[Color(0xFF153D2D), Color(0xFF2B6B45)],
                    ),
                  ),
                  child: Column(
                    children: <Widget>[
                      Text(
                        tr('你的成绩', 'Your result'),
                        style: TextStyle(
                          fontSize: 12,
                          color: Colors.white.withValues(alpha: 0.7),
                        ),
                      ),
                      const SizedBox(height: 5),
                      Text(
                        '${result.score}',
                        style: const TextStyle(
                          fontSize: 42,
                          height: 1.05,
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                        ),
                      ),
                      Text(
                        tr('总分', 'Total score'),
                        style: TextStyle(
                          fontSize: 11,
                          color: Colors.white.withValues(alpha: 0.62),
                        ),
                      ),
                      const SizedBox(height: 16),
                      Row(
                        children: <Widget>[
                          Expanded(
                            child: _LobbyStat(
                              icon: Icons.emoji_events_outlined,
                              value: gameRankLabel(result.rank),
                              label: tr('名次', 'Rank'),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: _LobbyStat(
                              icon: Icons.check_circle_outline,
                              value:
                                  '${result.correctCount}/${result.totalQuestions}',
                              label: tr('答对', 'Correct'),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: _LobbyStat(
                              icon: Icons.people_outline,
                              value: '${result.totalPlayers}',
                              label: tr('玩家', 'Players'),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                if (podium.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 25),
                  Text(
                    tr('前三名', 'Top 3'),
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 12),
                  _Podium(entries: podium),
                ],
                const SizedBox(height: 18),
                Text(
                  tr('青椒味 · QJW', 'QJW'),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 11,
                    letterSpacing: 0.8,
                    color: context.colors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
          child: FilledButton.icon(
            onPressed: _sharingResult ? null : _shareResult,
            icon: _sharingResult
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.ios_share_rounded),
            label: Text(
              _sharingResult
                  ? tr('正在生成战绩图片…', 'Making result image…')
                  : tr('分享战绩', 'Share result'),
            ),
            style: FilledButton.styleFrom(
              backgroundColor: context.colors.accent,
              foregroundColor: context.colors.onAccent,
              minimumSize: const Size.fromHeight(50),
            ),
          ),
        ),
      ],
    );
  }

  Widget _closedView() {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(26),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            const _GameLogo(size: 64),
            const SizedBox(height: 17),
            Text(
              tr(_closedTitle),
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            Text(
              tr(_closedMessage),
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 13,
                height: 1.65,
                color: context.colors.textSecondary,
              ),
            ),
            const SizedBox(height: 22),
            FilledButton.tonal(
              onPressed: () => Navigator.of(context).maybePop(),
              child: Text(tr('回到课堂', 'Back to class')),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------- 小组件

/// 玩家页统一的小 Logo 徽章，比通用游戏手柄图标更像「青椒味现场」。
class _GameLogo extends StatelessWidget {
  const _GameLogo({this.size = 72});

  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      padding: EdgeInsets.all(size * 0.12),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(size * 0.3),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: <Color>[Color(0xFF28462A), Color(0xFF0E1B0E)],
        ),
        border: Border.all(color: Colors.white.withValues(alpha: 0.18)),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.25),
            blurRadius: size * 0.28,
            offset: Offset(0, size * 0.14),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(size * 0.2),
        child: Image.asset('assets/logo.webp', fit: BoxFit.cover),
      ),
    );
  }
}

class _TimerBubble extends StatelessWidget {
  const _TimerBubble({
    required this.seconds,
    required this.progress,
    required this.urgent,
  });

  final int seconds;
  final double progress;
  final bool urgent;

  @override
  Widget build(BuildContext context) {
    final Color color = urgent ? context.colors.danger : context.colors.accent;
    return Semantics(
      label: tr('还剩 $seconds 秒', '$seconds seconds left'),
      child: SizedBox(
        width: 48,
        height: 48,
        child: Stack(
          alignment: Alignment.center,
          children: <Widget>[
            SizedBox(
              width: 48,
              height: 48,
              child: CircularProgressIndicator(
                value: progress,
                strokeWidth: 4.2,
                backgroundColor: context.colors.surfaceHigh,
                valueColor: AlwaysStoppedAnimation<Color>(color),
              ),
            ),
            Text(
              '$seconds',
              style: TextStyle(
                fontSize: 16,
                height: 1,
                fontWeight: FontWeight.w800,
                color: color,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MusicPill extends StatelessWidget {
  const _MusicPill({
    required this.ready,
    required this.enabled,
    required this.onTap,
  });

  final bool ready;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final Color accent = context.colors.accent;
    return Material(
      color: enabled ? accent.withValues(alpha: 0.1) : context.colors.surface,
      borderRadius: AppRadius.pill,
      child: InkWell(
        onTap: ready ? onTap : null,
        borderRadius: AppRadius.pill,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 13, 10),
          child: Row(
            children: <Widget>[
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.13),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  enabled ? Icons.graphic_eq_rounded : Icons.music_note_rounded,
                  size: 21,
                  color: accent,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      ready
                          ? (enabled
                                ? tr('配乐已开', 'Music on')
                                : tr('打开配乐', 'Turn music on'))
                          : tr('准备配乐…', 'Preparing music…'),
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: enabled ? accent : context.colors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      !ready
                          ? tr(
                              '稍等一下，正在准备音频',
                              'One moment. Preparing audio.',
                            )
                          : enabled
                          ? tr(
                              '点此关闭，等待时也有点气氛',
                              'Tap to turn off. Music plays while you wait.',
                            )
                          : tr(
                              '等开场时来点轻音乐，想听再开',
                              'Play light music before the start. Turn it on if you like.',
                            ),
                      style: TextStyle(
                        fontSize: 11,
                        height: 1.4,
                        color: context.colors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(
                enabled ? Icons.pause_circle_outline : Icons.chevron_right,
                size: 20,
                color: context.colors.textSecondary,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ConnectionDot extends StatelessWidget {
  const _ConnectionDot({required this.connected});

  final bool connected;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: connected
          ? tr('已连接', 'Connected')
          : tr('正在连接', 'Connecting'),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Container(
            width: 7,
            height: 7,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: connected ? context.colors.accent : context.colors.warning,
            ),
          ),
          const SizedBox(width: 5),
          Text(
            connected ? tr('在线', 'Online') : tr('重连', 'Reconnect'),
            style: TextStyle(
              fontSize: 11,
              color: connected
                  ? context.colors.textSecondary
                  : context.colors.warning,
            ),
          ),
        ],
      ),
    );
  }
}

class _ReconnectBanner extends StatelessWidget {
  const _ReconnectBanner({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(
        color: context.colors.warning.withValues(alpha: 0.09),
        borderRadius: AppRadius.card,
        border: Border.all(
          color: context.colors.warning.withValues(alpha: 0.2),
        ),
      ),
      child: Row(
        children: <Widget>[
          SizedBox(
            width: 14,
            height: 14,
            child: CircularProgressIndicator(
              strokeWidth: 1.7,
              color: context.colors.warning,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message.isEmpty
                  ? tr(
                      '连接断开了，正在自动重连…',
                      'Connection lost. Reconnecting automatically…',
                    )
                  : tr(message),
              style: TextStyle(fontSize: 12, color: context.colors.warning),
            ),
          ),
        ],
      ),
    );
  }
}

class _LobbyStat extends StatelessWidget {
  const _LobbyStat({
    required this.icon,
    required this.value,
    required this.label,
  });

  final IconData icon;
  final String value;
  final String label;

  @override
  Widget build(BuildContext context) {
    final bool dark = context.colors.brightness == Brightness.dark;
    final Color textColor = dark ? Colors.white : context.colors.textPrimary;
    final Color subColor = dark
        ? Colors.white.withValues(alpha: 0.62)
        : context.colors.textSecondary;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
      decoration: BoxDecoration(
        color: dark ? Colors.white.withValues(alpha: 0.08) : Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: dark
              ? Colors.white.withValues(alpha: 0.09)
              : context.colors.divider,
        ),
      ),
      child: Column(
        children: <Widget>[
          Icon(icon, size: 17, color: subColor),
          const SizedBox(height: 3),
          Text(
            value,
            style: TextStyle(
              fontSize: 19,
              height: 1.15,
              fontWeight: FontWeight.w800,
              color: textColor,
            ),
          ),
          Text(label, style: TextStyle(fontSize: 10.5, color: subColor)),
        ],
      ),
    );
  }
}

class _AnswerOption extends StatelessWidget {
  const _AnswerOption({
    required this.index,
    required this.text,
    required this.color,
    required this.icon,
    required this.selected,
    required this.disabled,
    required this.onTap,
  });

  final int index;
  final String text;
  final Color color;
  final IconData icon;
  final bool selected;
  final bool disabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final bool dark = context.colors.brightness == Brightness.dark;
    final Color background = dark
        ? Color.alphaBlend(
            color.withValues(alpha: 0.16),
            context.colors.surface,
          )
        : Color.alphaBlend(
            color.withValues(alpha: 0.09),
            context.colors.surface,
          );
    final Color border = selected
        ? (dark ? Colors.white.withValues(alpha: 0.82) : color)
        : color.withValues(alpha: 0.32);
    final BorderRadius radius = BorderRadius.circular(18);
    return Semantics(
      button: true,
      selected: selected,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        decoration: BoxDecoration(
          color: background,
          borderRadius: radius,
          border: Border.all(color: border, width: selected ? 1.8 : 1),
          boxShadow: <BoxShadow>[
            BoxShadow(
              color: color.withValues(alpha: selected ? 0.18 : 0.07),
              blurRadius: selected ? 18 : 10,
              offset: const Offset(0, 5),
            ),
          ],
        ),
        child: Material(
          color: Colors.transparent,
          borderRadius: radius,
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: disabled ? null : onTap,
            borderRadius: radius,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 11, 12, 11),
              child: Row(
                children: <Widget>[
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: color.withValues(alpha: dark ? 0.24 : 0.14),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Icon(icon, size: 25, color: color),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      text,
                      style: TextStyle(
                        fontSize: 16,
                        height: 1.4,
                        fontWeight: FontWeight.w600,
                        color: disabled && !selected
                            ? context.colors.textSecondary
                            : context.colors.textPrimary,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    width: 29,
                    height: 29,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: selected
                          ? context.colors.accent
                          : Colors.transparent,
                      border: Border.all(
                        color: selected
                            ? context.colors.accent
                            : color.withValues(alpha: 0.42),
                      ),
                    ),
                    child: selected
                        ? Icon(
                            Icons.check_rounded,
                            size: 18,
                            color: context.colors.onAccent,
                          )
                        : Text(
                            String.fromCharCode(65 + index),
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                              color: color,
                            ),
                          ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _AnswerHint extends StatelessWidget {
  const _AnswerHint({
    required this.icon,
    required this.color,
    required this.text,
  });

  final IconData icon;
  final Color color;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: <Widget>[
          Icon(icon, size: 16, color: color),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              text,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, color: color),
            ),
          ),
        ],
      ),
    );
  }
}

class _ResultStat extends StatelessWidget {
  const _ResultStat({
    required this.label,
    required this.value,
    required this.color,
  });

  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 13, horizontal: 8),
      decoration: BoxDecoration(
        color: context.colors.surface,
        borderRadius: AppRadius.card,
        border: Border.all(color: context.colors.divider),
      ),
      child: Column(
        children: <Widget>[
          Text(
            label,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 10.5,
              color: context.colors.textSecondary,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            value,
            style: TextStyle(
              fontSize: 19,
              fontWeight: FontWeight.w800,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}

class _Podium extends StatelessWidget {
  const _Podium({required this.entries});

  final List<GamePodiumEntry> entries;

  @override
  Widget build(BuildContext context) {
    final List<GamePodiumEntry> byRank = entries
        .where((GamePodiumEntry entry) => entry.rank > 0)
        .take(3)
        .toList(growable: false);
    if (byRank.isEmpty) return const SizedBox.shrink();
    final List<GamePodiumEntry> ordered = byRank.length >= 3
        ? <GamePodiumEntry>[byRank[1], byRank[0], byRank[2]]
        : byRank.length == 2
        ? <GamePodiumEntry>[byRank[1], byRank[0]]
        : byRank;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: <Widget>[
        for (int index = 0; index < ordered.length; index += 1) ...<Widget>[
          if (index > 0) const SizedBox(width: 8),
          Expanded(
            child: _PodiumPlace(
              entry: ordered[index],
              height: ordered[index].rank == 1
                  ? 104
                  : ordered[index].rank == 2
                  ? 82
                  : 68,
            ),
          ),
        ],
      ],
    );
  }
}

class _PodiumPlace extends StatelessWidget {
  const _PodiumPlace({required this.entry, required this.height});

  final GamePodiumEntry entry;
  final double height;

  @override
  Widget build(BuildContext context) {
    final bool first = entry.rank == 1;
    final Color accent = first ? context.colors.warning : context.colors.info;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Icon(
          first ? Icons.emoji_events : Icons.military_tech_outlined,
          size: first ? 24 : 19,
          color: accent,
        ),
        const SizedBox(height: 3),
        Text(
          entry.name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
        ),
        Text(
          '${entry.score}',
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            color: accent,
          ),
        ),
        const SizedBox(height: 6),
        Container(
          height: height,
          width: double.infinity,
          alignment: Alignment.topCenter,
          padding: const EdgeInsets.only(top: 8),
          decoration: BoxDecoration(
            color: first
                ? context.colors.accent.withValues(alpha: 0.16)
                : context.colors.surface,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(12)),
            border: Border.all(
              color: first
                  ? context.colors.accent.withValues(alpha: 0.34)
                  : context.colors.divider,
            ),
          ),
          child: Text(
            gameRankLabel(entry.rank),
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w800,
              color: first
                  ? context.colors.accent
                  : context.colors.textSecondary,
            ),
          ),
        ),
      ],
    );
  }
}
