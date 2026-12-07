import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform;
import 'dart:math' as math;
import 'dart:math' show Point;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:maplibre_gl/maplibre_gl.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import '../data/api.dart';
import '../data/models.dart';
import '../data/xiaoqing_float_state.dart';
import 'hide_photo_page.dart';

/// 城市捉迷藏玩家页（原生）。
/// 地图用 MapLibre 直接读游戏服务器的 /map/style.json；
/// 房间、票、座位都复用现有协议，服务器端不用改。
/// 视觉按网页版 game/public/hide/index.html + hide.css 复刻。
class HideGamePage extends StatefulWidget {
  const HideGamePage({
    super.key,
    required this.origin,
    required this.code,
    required this.ticket,
    required this.name,
    required this.role,
  });

  final String origin;
  final String code;
  final String ticket;
  final String name;
  final String role;

  @override
  State<HideGamePage> createState() => _HideGamePageState();
}

class _HideTask {
  const _HideTask(
    this.id,
    this.title,
    this.desc,
    this.seconds, {
    this.radius = 60,
    this.photo = true,
    this.once = false,
    this.reward = 'stealth',
    this.done = 0,
    this.lat,
    this.lng,
  });

  final String id;
  final String title;
  final String desc;
  final int seconds;
  /// 目标点周围多少米内可以提交；抓捕者收到的任务不带 lat/lng。
  final int radius;
  /// 这条任务是不是必须拍照。
  final bool photo;
  /// 一次性任务：全房只有第一个完成的人拿得到奖励。
  final bool once;
  /// 奖励类型：stealth 隐身（默认） / revive 复活机会。
  final String reward;
  bool get rewardRevive => reward == 'revive';
  /// 已经有多少人完成（服务器下发，用来显示进度）。
  final int done;
  final double? lat;
  final double? lng;

  bool get hasPoint => lat != null && lng != null;
}

/// 服务器没下发任务时的兜底，和网页版默认两条一致。
const List<_HideTask> _defaultTasks = <_HideTask>[
  _HideTask('t1', '到「城西基督教堂」门口拍一张照', '照片自动带上时间与位置', 45),
  _HideTask('t2', '在「松台山」找到标记物并拍照', '找到标记物后拍照提交', 60),
];

class _HidePlayer {
  _HidePlayer({required this.id, required this.name, required this.role});

  String id;
  String name;
  String role;
  int pal = 0;
  bool out = false;
  bool reviving = false;
  DateTime? reviveUntil;
  bool reviveUsed = false;
  /// 被抓的时间，用来算 60 秒复活窗口还剩多久。
  DateTime? caughtAt;
  double? lat;
  double? lng;
  double? acc;
  DateTime? stealthUntil;

  bool get stealth =>
      stealthUntil != null && stealthUntil!.isAfter(DateTime.now());

  bool get revivingNow =>
      reviving && reviveUntil != null && reviveUntil!.isAfter(DateTime.now());
}

class _MarkerSet {
  Symbol? avatar;
  Symbol? tag;
}

class _HideGamePageState extends State<HideGamePage>
    with WidgetsBindingObserver {
  // 网页版配色：lime #CBFF3A / ink #070A06 / panel #0B0E09 / red #FF5B3D
  static const Color _ink = Color(0xFF070A06);
  static const Color _panel = Color(0xFF0B0E09);
  static const Color _lime = Color(0xFFCBFF3A);
  static const Color _red = Color(0xFFFF5B3D);
  static const Color _text = Color(0xFFE8EDE0);
  static const Color _muted = Color(0xFF8B9384);
  static const Color _muted2 = Color(0xFF5E6656);
  static const Color _onLime = Color(0xFF0A0D08);
  static const String _mono = 'monospace';

  /// 网页版头像的调色板，顺序一致。
  static const List<Color> _palette = <Color>[
    Color(0xFFBAFF54),
    Color(0xFFFFD25A),
    Color(0xFF6FE3FF),
    Color(0xFFFF8FD1),
    Color(0xFFC6A6FF),
    Color(0xFFFF9E5A),
  ];

  MapLibreMapController? _map;
  bool _styleReady = false;
  bool _centered = false;

  WebSocketChannel? _ws;
  StreamSubscription<dynamic>? _wsSub;
  StreamSubscription<Position>? _posSub;
  Timer? _sendTimer;
  Timer? _reconnectTimer;
  Timer? _tick;

  final Map<String, _HidePlayer> _players = <String, _HidePlayer>{};
  final Map<String, _MarkerSet> _markers = <String, _MarkerSet>{};
  final Set<String> _images = <String>{};
  final Set<String> _markerBusy = <String>{};
  // 任务目标点（潜行者才看得到）
  final List<Circle> _taskCircles = <Circle>[];
  bool _taskSyncBusy = false;
  // 正在上传中的任务，避免重复提交
  final Set<String> _taskUploading = <String>{};

  String _myId = '';
  String _code = '';
  String _mode = 'out';
  // 票只有 2 小时，房间能开 4 小时；掉线重连时换新票用这两个。
  String _origin = '';
  String _ticket = '';
  bool _renewingTicket = false;
  bool _ticketRenewed = false;
  bool _joined = false;
  bool _reviveUsed = false;
  /// 做任务拿到的复活机会（一局最多一份）。
  int _reviveCharges = 0;
  DateTime? _reviveHoldUntil;
  /// 复活瞬间的整屏提示显示到什么时候；不挡操作，7 秒后自己消失。
  DateTime? _reviveFlashUntil;
  int _reviveMarkUntil = 0;
  final Set<int> _reviveMarks = <int>{};

  bool _ended = false;
  bool _connecting = false;
  bool _locationDenied = false;
  // 系统「定位服务」总开关没开（华为上很常见）；和没给权限是两回事，提示与跳转都不同。
  bool _locationServiceOff = false;
  bool _showLabels = true;

  double _dpr = 2;

  Position? _pos;
  DateTime? _stealthUntil;
  final Set<String> _tasksDone = <String>{};
  List<_HideTask> _tasks = List<_HideTask>.of(_defaultTasks);
  // 还在场的潜行者人数，做一次性任务进度的分母
  int _stalkerTotal = 0;
  Map<String, dynamic>? _pendingGrab;

  /// 这一页不显示悬浮小青。
  final XiaoqingFloatSuppression _xiaoqing = XiaoqingFloatSuppression();

  _HidePlayer? get _me => _players[_myId];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _code = widget.code;
    _origin = widget.origin;
    _ticket = widget.ticket;
    _xiaoqing.start();
    _startLocation();
    _connect();
    _sendTimer = Timer.periodic(const Duration(seconds: 2), (_) => _sendPos());
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      _reviveTick();
      if (mounted) setState(() {});
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _dpr = MediaQuery.of(context).devicePixelRatio;
  }

  /// 从系统设置改完权限/定位开关回来，自动重试一次，不用退出重进。
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && !_ended) _startLocation();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _sendTimer?.cancel();
    _tick?.cancel();
    _reconnectTimer?.cancel();
    _posSub?.cancel();
    _wsSub?.cancel();
    _ws?.sink.close();
    _xiaoqing.dispose();
    super.dispose();
  }

  /* ---------------- 定位 ---------------- */

  /// 华为等没有 Google 服务的机型上，geolocator 默认走 FusedLocationProvider 拿不到点，
  /// 这里在 Android 上统一改用系统 LocationManager，普通机型也照样能用。
  LocationSettings _locSettings({int distanceFilter = 0}) {
    if (Platform.isAndroid) {
      return AndroidSettings(
        accuracy: LocationAccuracy.high,
        distanceFilter: distanceFilter,
        forceLocationManager: true,
      );
    }
    return LocationSettings(
      accuracy: LocationAccuracy.high,
      distanceFilter: distanceFilter,
    );
  }

  Future<void> _startLocation() async {
    // 已经在收位置了就不用重复订阅（从设置页回来时会被调一次）。
    if (_posSub != null) return;
    try {
      // 顺序很重要：先申请权限，否则用户永远看不到系统弹窗；
      // 定位服务没开时只提示，不把它当成“没权限”。
      LocationPermission permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        if (mounted) {
          setState(() {
            _locationDenied = true;
            _locationServiceOff = false;
          });
        }
        return;
      }
      if (!await Geolocator.isLocationServiceEnabled()) {
        if (mounted) {
          setState(() {
            _locationDenied = false;
            _locationServiceOff = true;
          });
        }
        return;
      }
      if (mounted) {
        setState(() {
          _locationDenied = false;
          _locationServiceOff = false;
        });
      }
      final Position first = await Geolocator.getCurrentPosition(
        locationSettings: _locSettings(),
      );
      if (mounted) {
        setState(() {
          _locationDenied = false;
          _pos = first;
        });
        _useLocalPosition(first);
        _centerOnMe(first);
      }
      _posSub = Geolocator.getPositionStream(
        locationSettings: _locSettings(distanceFilter: 3),
      ).listen((Position p) {
        if (!mounted) return;
        setState(() => _pos = p);
        _useLocalPosition(p);
        _centerOnMe(p);
        _sendPos();
      });
    } catch (error) {
      debugPrint('hide location failed: $error');
      if (mounted) setState(() => _locationDenied = true);
    }
  }

  /// 自己的位置不用等服务端回传，先画在自己屏幕上。
  void _useLocalPosition(Position p) {
    final _HidePlayer? me = _players[_myId];
    if (me == null) return;
    me
      ..lat = p.latitude
      ..lng = p.longitude;
    _updateMarker(me);
  }

  void _centerOnMe(Position p) {
    if (_centered || _map == null || !_styleReady) return;
    _centered = true;
    _map!.animateCamera(
      CameraUpdate.newLatLngZoom(LatLng(p.latitude, p.longitude), 16),
    );
  }

  /* ---------------- WebSocket ---------------- */

  Uri get _wsUrl {
    final Uri base = Uri.parse(_origin);
    return base.replace(
      scheme: base.scheme == 'https' ? 'wss' : 'ws',
      path: '/ws/hide',
      queryParameters: <String, String>{
        'code': widget.code,
        'name': widget.name,
        'role': widget.role,
        'pal': '0',
        'token': 'app',
        'ticket': _ticket,
        'mode': _mode,
      },
    );
  }

  Future<void> _connect() async {
    if (_ended || _connecting) return;
    _connecting = true;
    _reconnectTimer?.cancel();
    await _wsSub?.cancel();
    await _ws?.sink.close();
    try {
      final WebSocketChannel channel = WebSocketChannel.connect(_wsUrl);
      _ws = channel;
      _wsSub = channel.stream.listen(
        _onMessage,
        onDone: _onSocketDone,
        onError: (Object _) {},
        cancelOnError: false,
      );
    } catch (_) {
      _scheduleReconnect();
    } finally {
      _connecting = false;
    }
  }

  void _onSocketDone() {
    if (_ended) return;
    final int? code = _ws?.closeCode;
    if (code == 4001) {
      // 票过期了：换一张再连回来，座位还在服务器上，不用回课堂页。
      if (_ticketRenewed) {
        _showEnd('游戏票已过期', '回课堂页重新进入。');
      } else {
        unawaited(_renewTicket());
      }
      return;
    }
    if (code == 4003) {
      _showEnd('你被移出了房间', '主持人把你移出了这一场。');
      return;
    }
    if (code == 4004) {
      _showEnd('活动已结束', '主持人结束了这一场，感谢参与。');
      return;
    }
    if (code == 4005) {
      _showEnd('只能从 App 进入', '这一场关闭了游客入口。');
      return;
    }
    _scheduleReconnect();
  }

  void _scheduleReconnect() {
    if (_ended) return;
    _reconnectTimer?.cancel();
    _reconnectTimer = Timer(const Duration(seconds: 3), _connect);
  }

  /// 一场最长 4 小时，票只有 2 小时：重连被 4001 拒掉时自动换票。
  /// 换过一次还是 4001（比如服务器换了签名密钥），才让用户回课堂页。
  Future<void> _renewTicket() async {
    if (_ended || _renewingTicket) return;
    _renewingTicket = true;
    _ticketRenewed = true;
    try {
      final GameTicket fresh = await Api.gameTicket();
      _ticket = fresh.token;
      _origin = fresh.gameOrigin;
      if (_ended) return;
      await _connect();
    } catch (_) {
      if (!_ended) _showEnd('游戏票已过期', '回课堂页重新进入。');
    } finally {
      _renewingTicket = false;
    }
  }

  void _send(Map<String, dynamic> message) {
    final WebSocketChannel? ws = _ws;
    if (ws == null) return;
    try {
      ws.sink.add(jsonEncode(message));
    } catch (_) {}
  }

  void _sendPos() {
    final Position? p = _pos;
    if (p == null || !_joined) return;
    _send(<String, dynamic>{
      'type': 'hide_pos',
      'lat': p.latitude,
      'lng': p.longitude,
      'acc': p.accuracy,
    });
  }

  void _onMessage(dynamic raw) {
    Map<String, dynamic> msg;
    try {
      msg = jsonDecode(raw as String) as Map<String, dynamic>;
    } catch (_) {
      return;
    }
    final String type = (msg['type'] as String?) ?? '';
    switch (type) {
      case 'hide_roster':
        _onRoster(msg);
      case 'hide_pos':
        _onPos(msg);
      case 'hide_state':
        _onState(msg);
      case 'hide_reward':
        _onReward(msg);
      case 'hide_left':
        final String id = (msg['id'] as String?) ?? '';
        _players.remove(id);
        _removeMarker(id);
        setState(() {});
      case 'hide_grab':
        final Map<String, dynamic>? grab =
            (msg['grab'] as Map<String, dynamic>?);
        if (grab != null) _showGrabDialog(grab);
      case 'hide_grab_sent':
        final Map<String, dynamic>? grab =
            (msg['grab'] as Map<String, dynamic>?);
        _toast('已通知 ${grab?['toName'] ?? '对方'}，等对方确认');
      case 'hide_caught':
        _onCaught(msg);
      case 'hide_caught_choice':
        _showCaughtChoice(msg);
      case 'hide_denied':
        _toast('抓捕被否认，已记录争议');
      case 'hide_converted':
        final bool mine = msg['id'] == _myId;
        _toast(mine ? '你变成了抓捕者' : '${msg['name']} 变成了抓捕者');
      case 'hide_notice':
        _toast((msg['message'] as String?) ?? '');
      case 'hide_revive':
        if (msg['id'] != _myId) {
          _toast('${msg['name']} 复活了，60 秒后回到场上');
        }
      case 'hide_revive_ok':
        final num? until = msg['until'] as num?;
        final DateTime next = until == null
            ? DateTime.now().add(const Duration(seconds: 60))
            : DateTime.fromMillisecondsSinceEpoch(until.toInt());
        setState(() {
          _reviveUsed = true;
          _reviveCharges = 0;
          final _HidePlayer? me = _me;
          if (me != null) {
            me.out = false;
            me.reviving = true;
            me.reviveUntil = next;
          }
        });
        _announceRevive(next);
      case 'hide_revive_end':
        if (msg['id'] == _myId) {
          setState(() {
            final _HidePlayer? me = _me;
            if (me != null) {
              me.reviving = false;
              me.reviveUntil = null;
            }
          });
          HapticFeedback.heavyImpact();
          _toast('保护结束：5 秒内还抓不到你，之后就能被抓了');
        } else {
          _toast('${msg['name']} 回到了场上');
        }
      case 'hide_closed':
        _showEnd('活动已结束', '主持人结束了这一场，感谢参与。');
      case 'hide_kicked':
        _showEnd('你被移出了房间', '主持人把你移出了这一场。');
    }
  }

  void _onRoster(Map<String, dynamic> msg) {
    // 换票后真正连上了，下一次掉线还可以再换。
    _ticketRenewed = false;
    _myId = (msg['you'] as String?) ?? _myId;
    _code = (msg['code'] as String?) ?? _code;
    _mode = (msg['mode'] as String?) ?? _mode;
    _stalkerTotal = (msg['stalkers'] as num?)?.toInt() ?? _stalkerTotal;
    // 房间任务由主持人设定，服务器随名单下发。
    final List<dynamic>? tasks = msg['tasks'] as List<dynamic>?;
    if (tasks != null) {
      final List<_HideTask> parsed = <_HideTask>[];
      for (final dynamic item in tasks) {
        if (item is! Map<String, dynamic>) continue;
        final String id = (item['id'] ?? '').toString();
        if (id.isEmpty) continue;
        parsed.add(
          _HideTask(
            id,
            (item['title'] ?? '').toString(),
            (item['desc'] ?? '').toString(),
            (item['seconds'] as num?)?.toInt() ?? 45,
            radius: (item['radius'] as num?)?.toInt() ?? 60,
            photo: item['photo'] != false,
            once: item['once'] == true,
            reward: (item['reward'] ?? 'stealth').toString(),
            done: (item['done'] as num?)?.toInt() ?? 0,
            lat: (item['lat'] as num?)?.toDouble(),
            lng: (item['lng'] as num?)?.toDouble(),
          ),
        );
      }
      if (parsed.isNotEmpty) _tasks = parsed;
    }
    final List<dynamic> list = (msg['players'] as List<dynamic>?) ?? <dynamic>[];
    for (final dynamic item in list) {
      if (item is! Map<String, dynamic>) continue;
      final String id = (item['id'] as String?) ?? '';
      if (id.isEmpty) continue;
      final _HidePlayer player = _players.putIfAbsent(
        id,
        () => _HidePlayer(
          id: id,
          name: (item['name'] as String?) ?? '同学',
          role: (item['role'] as String?) ?? 'stalker',
        ),
      );
      player
        ..name = (item['name'] as String?) ?? player.name
        ..role = (item['role'] as String?) ?? player.role
        ..pal = (item['pal'] as num?)?.toInt() ?? player.pal
        ..out = item['out'] == true
        ..reviving = item['reviving'] == true;
      // 保护期的人在别人地图上完全消失：服务器不再下发坐标，本地也不能留残影
      if (player.reviving && id != _myId) {
        player
          ..lat = null
          ..lng = null;
      }
      final num? reviveUntil = item['reviveUntil'] as num?;
      player.reviveUntil = reviveUntil == null || reviveUntil <= 0
          ? null
          : DateTime.fromMillisecondsSinceEpoch(reviveUntil.toInt());
      final num? lat = item['lat'] as num?;
      final num? lng = item['lng'] as num?;
      if (lat != null && lng != null) {
        player
          ..lat = lat.toDouble()
          ..lng = lng.toDouble();
      }
      final num? acc = item['acc'] as num?;
      if (acc != null) player.acc = acc.toDouble();
      final num? stealth = item['stealthUntil'] as num?;
      player.stealthUntil = stealth == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(stealth.toInt());
      if (id == _myId) {
        final List<dynamic> done =
            (item['tasksDone'] as List<dynamic>?) ?? <dynamic>[];
        _tasksDone
          ..clear()
          ..addAll(done.map((dynamic e) => e.toString()));
        if (player.stealthUntil != null) _stealthUntil = player.stealthUntil;
        _reviveUsed = item['reviveUsed'] == true;
        _reviveCharges = (item['reviveCharges'] as num?)?.toInt() ?? 0;
        final num? caught = item['caughtAt'] as num?;
        player.caughtAt = caught == null || caught <= 0
            ? null
            : DateTime.fromMillisecondsSinceEpoch(caught.toInt());
        final num? hold = item['reviveHoldUntil'] as num?;
        _reviveHoldUntil = hold == null || hold <= 0
            ? null
            : DateTime.fromMillisecondsSinceEpoch(hold.toInt());
      }
    }
    final bool wasJoined = _joined;
    _joined = true;
    _syncMarkers();
    // 身份和任务都到了才画任务点（抓捕者不给看）
    _syncTaskMarkers();
    if (!wasJoined) _sendPos();
    setState(() {});
  }

  void _onPos(Map<String, dynamic> msg) {
    final _HidePlayer? player = _players[(msg['id'] as String?) ?? ''];
    if (player == null) return;
    if (msg['hidden'] == true) {
      // 隐身只骗地图（还能被抓）；保护期是彻底消失，别人的地图上直接拿掉
      if (player.reviving) {
        player
          ..lat = null
          ..lng = null;
        _removeMarker(player.id);
      }
      setState(() {});
      return;
    }
    final num? lat = msg['lat'] as num?;
    final num? lng = msg['lng'] as num?;
    if (lat == null || lng == null) return;
    player
      ..lat = lat.toDouble()
      ..lng = lng.toDouble();
    final num? acc = msg['acc'] as num?;
    if (acc != null) player.acc = acc.toDouble();
    _updateMarker(player);
    setState(() {});
  }

  void _onState(Map<String, dynamic> msg) {
    final String id = (msg['id'] as String?) ?? '';
    final _HidePlayer? player = _players[id];
    if (player == null) return;
    final num? until = msg['stealthUntil'] as num?;
    player.stealthUntil = until == null
        ? null
        : DateTime.fromMillisecondsSinceEpoch(until.toInt());
    if (id == _myId) _stealthUntil = player.stealthUntil;
    _updateMarker(player);
    setState(() {});
  }

  void _onReward(Map<String, dynamic> msg) {
    final String? task = msg['task'] as String?;
    if (task != null) _tasksDone.add(task);
    if (msg['reward'] == 'revive') {
      setState(() {
        _reviveCharges = (msg['reviveCharges'] as num?)?.toInt() ?? 1;
      });
      _syncTaskMarkers();
      _toast('任务通过：获得一次复活机会（被抓时可用）');
      return;
    }
    final num? until = msg['until'] as num?;
    final int seconds = (msg['seconds'] as num?)?.toInt() ?? 0;
    final DateTime next = until != null
        ? DateTime.fromMillisecondsSinceEpoch(until.toInt())
        : DateTime.now().add(Duration(seconds: seconds));
    setState(() {
      _stealthUntil = next;
      final _HidePlayer? me = _me;
      if (me != null) me.stealthUntil = next;
    });
    _updateMarker(_me);
    _syncTaskMarkers();
    _toast('任务通过：隐身 $seconds 秒已生效');
  }

  void _onCaught(Map<String, dynamic> msg) {
    final Map<String, dynamic>? grab =
        (msg['grab'] as Map<String, dynamic>?);
    final _HidePlayer? me = _me;
    if (grab != null && grab['to'] == _myId && me != null) {
      if (_mode != 'convert') {
        if (grab['revived'] == true) {
          // 有复活机会：服务器直接让他进 60 秒保护期，不算出局。
          // 提示由先到的 hide_revive_ok 统一弹（整屏 + 震动），这里只同步状态。
          me.out = false;
        } else {
          me.out = true;
          me.caughtAt = DateTime.now();
          _removeMarker(me.id);
          _toast('你被抓到了，进入观战');
        }
      }
    }
    setState(() {});
  }

  /* ---------------- 抓捕 ---------------- */

  void _showGrabDialog(Map<String, dynamic> grab) {
    _pendingGrab = grab;
    final String fromName = (grab['fromName'] as String?) ?? '有人';
    final int distance = (grab['distance'] as num?)?.toInt() ?? 0;
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (BuildContext ctx) => Dialog(
        backgroundColor: _panel,
        insetPadding: const EdgeInsets.symmetric(horizontal: 20),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: _lime.withValues(alpha: 0.36)),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 18, 18, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  const Text(
                    '抓捕确认',
                    style: TextStyle(
                      color: _text,
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const Spacer(),
                  _closeX(() {
                    _pendingGrab = null;
                    Navigator.of(ctx).pop();
                  }),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                '$fromName 说你被抓到了',
                style: const TextStyle(
                  color: _muted2,
                  fontSize: 11,
                  height: 1.6,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                '距离 $distance m · 只作提示，不是判定',
                style: const TextStyle(
                  color: Color(0xFF9AA38F),
                  fontSize: 12,
                  height: 1.5,
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: <Widget>[
                  Expanded(
                    child: _bigButton(
                      '不是我',
                      ghost: true,
                      onTap: () => _answerGrab(false),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _bigButton(
                      '确认被抓',
                      onTap: () => _answerGrab(true),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _answerGrab(bool ok) {
    final Map<String, dynamic>? grab = _pendingGrab;
    if (grab != null) {
      _send(<String, dynamic>{
        'type': 'hide_grab_answer',
        'grab': grab['id'],
        'ok': ok,
      });
    }
    _pendingGrab = null;
    Navigator.of(context, rootNavigator: true).pop();
  }

  void _openGrabSheet() {
    final List<_HidePlayer> targets = _players.values
        .where((_HidePlayer p) => p.role == 'stalker' && !p.out && p.id != _myId)
        .toList();
    targets.sort((_HidePlayer a, _HidePlayer b) {
      final double da = _distanceTo(a) ?? double.infinity;
      final double db = _distanceTo(b) ?? double.infinity;
      return da.compareTo(db);
    });
    if (targets.isEmpty) {
      _toast('房间里还没有潜行者');
      return;
    }
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (BuildContext sheetCtx) => _sheet(
        ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(context).size.height * 0.76,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  const Text(
                    '抓到人了',
                    style: TextStyle(
                      color: _text,
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const Spacer(),
                  _closeX(() => Navigator.of(sheetCtx).pop()),
                ],
              ),
              const SizedBox(height: 4),
              const Text(
                '点一个人发出抓捕通知，对方确认后才算抓到。',
                style: TextStyle(
                  color: _muted2,
                  fontSize: 11,
                  height: 1.6,
                ),
              ),
              const SizedBox(height: 14),
              Flexible(
                child: SingleChildScrollView(
                  child: Column(
                    children: targets.map((_HidePlayer p) {
                      final double? d = _distanceTo(p);
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 9),
                        child: Material(
                          color: Colors.white.withValues(alpha: 0.025),
                          borderRadius: BorderRadius.circular(9),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(9),
                            onTap: () {
                              Navigator.of(sheetCtx).pop();
                              _send(<String, dynamic>{
                                'type': 'hide_grab',
                                'target': p.id,
                              });
                            },
                            child: Container(
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(9),
                                border: Border.all(
                                  color: Colors.white.withValues(alpha: 0.09),
                                ),
                              ),
                              child: Row(
                                children: <Widget>[
                                  Container(
                                    width: 34,
                                    height: 34,
                                    alignment: Alignment.center,
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: const Color(0xFF12160F),
                                      border: Border.all(
                                        color: _lime.withValues(alpha: 0.55),
                                        width: 1.5,
                                      ),
                                    ),
                                    child: Text(
                                      p.name.isEmpty
                                          ? '?'
                                          : p.name.substring(0, 1),
                                      style: TextStyle(
                                        color: _lime,
                                        fontSize: 13,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 11),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: <Widget>[
                                        Text(
                                          p.name,
                                          style: const TextStyle(
                                            color: _text,
                                            fontSize: 13,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                        const SizedBox(height: 3),
                                        Text(
                                          d == null
                                              ? '还没有位置'
                                              : '约 ${d.round()} m',
                                          style: const TextStyle(
                                            color: _muted2,
                                            fontSize: 10.5,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  Text(
                                    '抓捕',
                                    style: TextStyle(
                                      color: _lime,
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  double? _distanceTo(_HidePlayer p) {
    final Position? pos = _pos;
    if (pos == null || p.lat == null || p.lng == null) return null;
    return _meters(pos.latitude, pos.longitude, p.lat!, p.lng!);
  }

  /* ---------------- 地图标记（网页版头像样式） ---------------- */

  Color _palColor(int pal) => _palette[pal.abs() % _palette.length];

  String _avatarKey(_HidePlayer p) =>
      'hw_av_${p.pal}_${p.role}_${p.id == _myId ? 1 : 0}_${p.stealth ? 1 : 0}';

  String _tagKey(_HidePlayer p) =>
      'hw_tg_${p.id.hashCode.toRadixString(36)}_${p.name}_${p.id == _myId ? 1 : 0}';

  void _syncMarkers() {
    if (!_styleReady || _map == null) return;
    final Set<String> alive = <String>{};
    for (final _HidePlayer p in _players.values) {
      if (p.out || p.lat == null || p.lng == null) {
        _removeMarker(p.id);
        continue;
      }
      alive.add(p.id);
      _updateMarker(p);
    }
    final List<String> gone = _markers.keys
        .where((String id) => !alive.contains(id))
        .toList();
    for (final String id in gone) {
      _removeMarker(id);
    }
  }

  Future<void> _updateMarker(_HidePlayer? p) async {
    final MapLibreMapController? map = _map;
    if (p == null || map == null || !_styleReady) return;
    if (p.lat == null || p.lng == null || p.out) {
      _removeMarker(p.id);
      return;
    }
    if (_markerBusy.contains(p.id)) return;
    _markerBusy.add(p.id);
    try {
      await _ensureImages(p);
      final LatLng at = LatLng(p.lat!, p.lng!);
      final bool mine = p.id == _myId;
      final String avatarKey = _avatarKey(p);
      final String tagKey = _tagKey(p);
      final double tagOffset = (mine ? 31.0 : 27.0) + 12;
      final _MarkerSet? existing = _markers[p.id];
      if (existing == null) {
        final Symbol avatar = await map.addSymbol(
          SymbolOptions(
            geometry: at,
            iconImage: avatarKey,
            iconSize: 1,
            iconAnchor: 'center',
          ),
        );
        final Symbol tag = await map.addSymbol(
          SymbolOptions(
            geometry: at,
            iconImage: tagKey,
            iconSize: 1,
            iconAnchor: 'center',
            iconOffset: Offset(0, tagOffset),
            iconOpacity: _showLabels && !(mine && p.stealth) ? 1 : 0,
          ),
        );
        _markers[p.id] = _MarkerSet()
          ..avatar = avatar
          ..tag = tag;
        return;
      }
      await map.updateSymbol(
        existing.avatar!,
        SymbolOptions(geometry: at, iconImage: avatarKey),
      );
      await map.updateSymbol(
        existing.tag!,
        SymbolOptions(
          geometry: at,
          iconImage: tagKey,
          iconOpacity: _showLabels && !(mine && p.stealth) ? 1 : 0,
        ),
      );
    } catch (_) {
      // 地图还没准备好时忽略，下一次刷新会补上
    } finally {
      _markerBusy.remove(p.id);
    }
  }

  Future<void> _ensureImages(_HidePlayer p) async {
    final MapLibreMapController? map = _map;
    if (map == null) return;
    final String avatarKey = _avatarKey(p);
    if (!_images.contains(avatarKey)) {
      _images.add(avatarKey);
      try {
        await map.addImage(avatarKey, await _avatarPng(p), false, _dpr);
      } catch (_) {}
    }
    final String tagKey = _tagKey(p);
    if (!_images.contains(tagKey)) {
      _images.add(tagKey);
      try {
        await map.addImage(tagKey, await _tagPng(p), false, _dpr);
      } catch (_) {}
    }
  }

  void _removeMarker(String id) {
    final _MarkerSet? set = _markers.remove(id);
    if (set == null || _map == null) return;
    if (set.avatar != null) _map!.removeSymbol(set.avatar!);
    if (set.tag != null) _map!.removeSymbol(set.tag!);
  }

  /* ---------------- 任务目标点 ---------------- */

  /// 潜行者才看得到任务目标点；抓捕者不给看，否则直接去守点。
  Future<void> _syncTaskMarkers() async {
    final MapLibreMapController? map = _map;
    if (map == null || !_styleReady || _taskSyncBusy) return;
    _taskSyncBusy = true;
    try {
      for (final Circle circle in List<Circle>.of(_taskCircles)) {
        await map.removeCircle(circle);
      }
      _taskCircles.clear();
      final _HidePlayer? me = _me;
      if (me == null || me.role != 'stalker') return;
      for (final _HideTask task in _tasks) {
        if (!task.hasPoint) continue;
        final bool done = _tasksDone.contains(task.id);
        final Circle circle = await map.addCircle(
          CircleOptions(
            geometry: LatLng(task.lat!, task.lng!),
            circleColor: done ? '#5E6656' : '#CBFF3A',
            circleRadius: 8,
            circleStrokeColor: '#0A0D08',
            circleStrokeWidth: 2,
            circleOpacity: done ? 0.55 : 0.95,
          ),
        );
        _taskCircles.add(circle);
      }
    } catch (_) {
      // 地图没准备好就等下一次刷新
    } finally {
      _taskSyncBusy = false;
    }
  }

  /// 画一个头像：圆底 + 首字 + 身份徽章；自己隐身时只剩一个小绿点。
  Future<Uint8List> _avatarPng(_HidePlayer p) async {
    final bool mine = p.id == _myId;
    final bool catcher = p.role == 'catcher';
    final bool stealth = p.stealth;
    final double av = mine ? 62 : 54;
    const double pad = 12;
    final double side = av + pad * 2;
    final ui.PictureRecorder recorder = ui.PictureRecorder();
    final Canvas canvas = Canvas(recorder);
    canvas.scale(_dpr);
    final Offset c = Offset(side / 2, side / 2);
    final Color accent = catcher ? _red : _lime;

    if (mine && stealth) {
      // 自己隐身：地图上只留一个小绿点
      canvas.drawCircle(
        c,
        11,
        Paint()..color = _lime.withValues(alpha: 0.16),
      );
      canvas.drawCircle(c, 7, Paint()..color = _lime);
      canvas.drawCircle(
        c,
        7,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5
          ..color = const Color(0xFFEAF7C8),
      );
    } else {
      // 外圈微光
      canvas.drawCircle(
        c,
        av / 2 + 5,
        Paint()..color = accent.withValues(alpha: 0.10),
      );
      // 头像底
      canvas.drawCircle(
        c,
        av / 2,
        Paint()..color = const Color(0xFF12160F),
      );
      // 首字占位头像
      final String initial =
          p.name.isEmpty ? '?' : p.name.substring(0, 1);
      _paintText(
        canvas,
        initial,
        c,
        av * 0.40,
        _palColor(p.pal).withValues(alpha: stealth ? 0.28 : 1),
        FontWeight.w800,
      );
      // 边框
      canvas.drawCircle(
        c,
        av / 2,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = mine ? 3 : 2.5
          ..color = accent,
      );
      if (stealth) {
        // 别人看我隐身：头像压暗，中间盖一个 lime 问号
        canvas.drawCircle(
          c,
          av / 2 - 3,
          Paint()..color = _lime.withValues(alpha: 0.92),
        );
        canvas.drawCircle(
          c,
          av / 2 - 3,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.5
            ..color = const Color(0xFFEAF7C8),
        );
        _paintText(
          canvas,
          '?',
          c,
          av * 0.38,
          _onLime,
          FontWeight.w800,
        );
      }
      // 右上角身份徽章
      final Offset b = c + Offset(av / 2 - 7, -(av / 2 - 7));
      canvas.drawCircle(b, 9, Paint()..color = const Color(0xFF0A0D08));
      canvas.drawCircle(b, 8, Paint()..color = accent);
      if (catcher) {
        // 抓捕者：十字准心
        final Paint ink = Paint()
          ..color = const Color(0xFF1B0803)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.4;
        canvas.drawCircle(b, 3, ink);
        canvas.drawLine(
          b + const Offset(0, -7),
          b + const Offset(0, -4.5),
          ink,
        );
        canvas.drawLine(
          b + const Offset(0, 4.5),
          b + const Offset(0, 7),
          ink,
        );
        canvas.drawLine(
          b + const Offset(-7, 0),
          b + const Offset(-4.5, 0),
          ink,
        );
        canvas.drawLine(
          b + const Offset(4.5, 0),
          b + const Offset(7, 0),
          ink,
        );
      } else {
        // 潜行者：一片小叶子
        final Path leaf = Path()
          ..moveTo(b.dx + 4.2, b.dy - 4.6)
          ..quadraticBezierTo(b.dx - 4.6, b.dy - 3.4, b.dx - 3.4, b.dy + 3.4)
          ..quadraticBezierTo(b.dx + 1.4, b.dy + 3.8, b.dx + 4.2, b.dy - 4.6)
          ..close();
        canvas.drawPath(leaf, Paint()..color = const Color(0xFF12200A));
      }
    }

    final ui.Image image = await recorder.endRecording().toImage(
      (side * _dpr).round(),
      (side * _dpr).round(),
    );
    final ByteData? data =
        await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    return data!.buffer.asUint8List();
  }

  /// 画名字标签：深色胶囊 + 细边框，样式跟网页 .marker .tag 一样。
  Future<Uint8List> _tagPng(_HidePlayer p) async {
    final bool mine = p.id == _myId;
    final TextPainter tp = TextPainter(
      text: TextSpan(
        text: p.name,
        style: TextStyle(
          fontSize: 10,
          letterSpacing: 0.6,
          height: 1,
          fontWeight: FontWeight.w500,
          color: mine ? _lime : const Color(0xFFD9DFD1),
        ),
      ),
      maxLines: 1,
      ellipsis: '…',
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: 150);
    const double padH = 7;
    const double padV = 4;
    final double w = tp.width + padH * 2;
    final double h = tp.height + padV * 2;
    final ui.PictureRecorder recorder = ui.PictureRecorder();
    final Canvas canvas = Canvas(recorder);
    canvas.scale(_dpr);
    final RRect box = RRect.fromRectAndRadius(
      Rect.fromLTWH(0, 0, w, h),
      const Radius.circular(4),
    );
    canvas.drawRRect(
      box,
      Paint()..color = _ink.withValues(alpha: mine ? 0.90 : 0.82),
    );
    canvas.drawRRect(
      box.deflate(0.5),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = mine
            ? _lime.withValues(alpha: 0.55)
            : Colors.white.withValues(alpha: 0.14),
    );
    tp.paint(canvas, const Offset(padH, padV));
    final ui.Image image = await recorder.endRecording().toImage(
      (w * _dpr).round(),
      (h * _dpr).round(),
    );
    final ByteData? data =
        await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    return data!.buffer.asUint8List();
  }

  void _paintText(
    Canvas canvas,
    String text,
    Offset center,
    double size,
    Color color,
    FontWeight weight,
  ) {
    final TextPainter tp = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          fontSize: size,
          color: color,
          fontWeight: weight,
          height: 1,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, center - Offset(tp.width / 2, tp.height / 2));
  }

  Future<void> _toggleLabels() async {
    setState(() => _showLabels = !_showLabels);
    for (final _HidePlayer p in _players.values) {
      final _MarkerSet? set = _markers[p.id];
      if (set?.tag == null) continue;
      try {
        await _map?.updateSymbol(
          set!.tag!,
          SymbolOptions(
            iconOpacity: _showLabels && !(p.id == _myId && p.stealth) ? 1 : 0,
          ),
        );
      } catch (_) {}
    }
  }

  /* ---------------- 任务 / 改名 ---------------- */

  int get _tasksLeft =>
      _tasks.where((_HideTask t) => !_tasksDone.contains(t.id)).length;

  void _openTasks() {
    final _HidePlayer? me = _me;
    if (me == null || me.role != 'stalker') {
      _toast('抓捕者没有潜行任务');
      return;
    }
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (BuildContext sheetCtx) => _TasksSheet(page: this),
    );
  }

  /// 自己到任务点的距离；没定位或任务没设点时返回 null。
  double? _taskDistance(_HideTask task) {
    final Position? pos = _pos;
    if (pos == null || !task.hasPoint) return null;
    return _meters(pos.latitude, pos.longitude, task.lat!, task.lng!);
  }

  /// 到点判定：把手机自报的精度算进容错里（和服务器规则一致）。
  bool _taskInRange(_HideTask task) {
    final Position? pos = _pos;
    final double? dist = _taskDistance(task);
    if (pos == null || dist == null) return false;
    final double slack = math.min(50, pos.accuracy);
    return dist - slack <= task.radius;
  }

  /// 到点拍照提交；照片上传成功后服务器才发隐身。
  Future<void> _submitTask(
    BuildContext sheetCtx,
    StateSetter setSheet,
    _HideTask task,
  ) async {
    if (_taskUploading.contains(task.id)) return;
    String? photo;
    if (task.photo) {
      // 用 App 内相机：一唤起系统相机，这个进程就退到后台，
      // 内存紧的手机会直接被系统杀掉（三星实测 signal 9），回来房间就没了。
      XFile? shot;
      try {
        shot = await Navigator.of(context).push<XFile>(
          MaterialPageRoute<XFile>(
            fullscreenDialog: true,
            builder: (BuildContext _) => const HidePhotoPage(),
          ),
        );
      } catch (_) {
        _toast('相机打不开，再试一次');
        return;
      }
      if (shot == null) return;
      Uint8List bytes = await shot.readAsBytes();
      if (bytes.isEmpty) {
        _toast('照片是空的，重拍一张');
        return;
      }
      // 压到最长边 900 并转 WebP；压缩失败就按原样提交，别让拍照卡死
      String mime = shot.path.toLowerCase().endsWith('.png')
          ? 'image/png'
          : 'image/jpeg';
      try {
        final Uint8List packed = await FlutterImageCompress.compressWithList(
          bytes,
          minWidth: 900,
          minHeight: 900,
          quality: 72,
          format: CompressFormat.webp,
          keepExif: false,
        );
        if (packed.isNotEmpty) {
          bytes = packed;
          mime = 'image/webp';
        }
      } catch (_) {}
      photo = 'data:$mime;base64,${base64Encode(bytes)}';
    }
    _taskUploading.add(task.id);
    setSheet(() {});
    try {
      final Map<String, dynamic> body = <String, dynamic>{'task': task.id};
      if (photo != null) body['photo'] = photo;
      final http.Response res = await http
          .post(
            Uri.parse('$_origin/api/hide/tasks/submit'),
            headers: <String, String>{
              'authorization': 'Bearer $_ticket',
              'content-type': 'application/json',
            },
            body: jsonEncode(body),
          )
          .timeout(const Duration(seconds: 30));
      Map<String, dynamic> data = <String, dynamic>{};
      try {
        data = jsonDecode(res.body) as Map<String, dynamic>;
      } catch (_) {}
      if (res.statusCode == 200 && data['ok'] == true) {
        final int seconds =
            (data['seconds'] as num?)?.toInt() ?? task.seconds;
        final List<dynamic>? done = data['tasksDone'] as List<dynamic>?;
        if (done != null) {
          _tasksDone
            ..clear()
            ..addAll(done.map((dynamic e) => e.toString()));
        } else {
          _tasksDone.add(task.id);
        }
        if (mounted) {
          if (data['reward'] == 'revive') {
            _reviveCharges = (data['reviveCharges'] as num?)?.toInt() ?? 1;
          }
          setState(() {});
          _syncTaskMarkers();
        }
        if (data['reward'] == 'revive') {
          _toast('任务通过：获得一次复活机会（被抓时可用）');
        } else {
          _toast('任务通过：隐身 $seconds 秒已生效');
        }
        if (sheetCtx.mounted) Navigator.of(sheetCtx).pop();
      } else {
        _toast((data['error'] ?? '提交失败，再试一次').toString());
      }
    } catch (_) {
      _toast('网络不通，再试一次');
    } finally {
      _taskUploading.remove(task.id);
      try {
        setSheet(() {});
      } catch (_) {}
    }
  }

  Widget _taskItem(
    BuildContext sheetCtx,
    StateSetter setSheet,
    int index,
    _HideTask task,
  ) {
    final bool done = _tasksDone.contains(task.id);
    // 一次性任务被别人抢先完成：变灰，不能再交
    final bool taken = !done && task.once && task.done > 0;
    final bool uploading = _taskUploading.contains(task.id);
    final double? dist = _taskDistance(task);
    final bool inRange = _taskInRange(task);
    // 这张任务卡就是奖励状态：隐身看倒计时，复活看用没用
    final bool reviveReward = task.rewardRevive;
    final _HidePlayer? myPlayer = _me;
    final bool ambushing = myPlayer != null && myPlayer.revivingNow;
    final int ambushLeft = ambushing && myPlayer.reviveUntil != null
        ? myPlayer.reviveUntil!.difference(DateTime.now()).inSeconds
        : 0;
    final int stealthLeft = _stealthUntil == null
        ? 0
        : _stealthUntil!.difference(DateTime.now()).inSeconds;
    final String status = done
        ? (reviveReward
              ? (ambushing
                    ? '保护中 ${_fmtLeft(ambushLeft)}'
                    : _reviveUsed
                    ? '已复活 · 这一场用过了'
                    : _reviveCharges > 0
                    ? '未复活 · 被抓时自动用掉'
                    : '已完成')
              : (stealthLeft > 0
                    ? '隐身中 ${_fmtLeft(stealthLeft)}'
                    : '已完成'))
        : taken
        ? '已被别人完成'
        : !task.hasPoint
        ? '待主持人设点'
        : dist == null
        ? '正在定位…'
        : inRange
        ? (task.photo ? '已到范围，可以拍照' : '已到范围，可以提交')
        : '离目标 ${dist.round()} 米';
    // 复活后的冷静期：告诉玩家为什么站在圈里也交不了
    final DateTime? holdUntil = _reviveHoldUntil;
    final int holdLeft = holdUntil == null
        ? 0
        : holdUntil.difference(DateTime.now()).inSeconds;
    final String statusText = !done && !taken && holdLeft > 0
        ? '$status · 复活冷静期 $holdLeft 秒'
        : status;
    return Container(
      margin: const EdgeInsets.only(bottom: 9),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: done
            ? _lime.withValues(alpha: 0.05)
            : Colors.white.withValues(alpha: 0.025),
        borderRadius: BorderRadius.circular(9),
        border: Border.all(
          color: done
              ? _lime.withValues(alpha: 0.28)
              : Colors.white.withValues(alpha: 0.09),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: <Widget>[
          Container(
            width: 24,
            height: 24,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: _lime.withValues(alpha: 0.06),
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: _lime.withValues(alpha: 0.20)),
            ),
            child: Text(
              '${index + 1}'.padLeft(2, '0'),
              style: const TextStyle(
                color: _lime,
                fontSize: 11,
                fontFamily: _mono,
              ),
            ),
          ),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  task.title,
                  style: TextStyle(
                    color: done ? const Color(0xFFA9B58C) : _text,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    height: 1.45,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  done
                      ? '已完成'
                      : taken
                      ? '已被别人完成'
                      : task.desc,
                  style: const TextStyle(
                    color: _muted2,
                    fontSize: 10.5,
                    height: 1.5,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  statusText,
                  style: TextStyle(
                    color: !done && !taken && inRange ? _lime : _muted2,
                    fontSize: 10.5,
                    height: 1.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 7),
                Text(
                  (task.rewardRevive
                          ? '奖励 复活机会 · 被抓时能用一次'
                          : '奖励 隐身 ${task.seconds} 秒') +
                      (task.hasPoint ? ' · 目标 ${task.radius} 米内' : '') +
                      (task.once ? ' · 一次性' : '') +
                      (task.done > 0
                          ? ' · 已完成 ${task.done}${_stalkerTotal > 0 ? '/$_stalkerTotal' : ''} 人'
                          : ''),
                  style: const TextStyle(
                    color: _lime,
                    fontSize: 10.5,
                    letterSpacing: 0.4,
                  ),
                ),
              ],
            ),
          ),
          if (!done && !taken)
            Padding(
              padding: const EdgeInsets.only(left: 10),
              child: _submitButton(
                sheetCtx: sheetCtx,
                setSheet: setSheet,
                task: task,
                uploading: uploading,
                inRange: inRange,
                dist: dist,
              ),
            ),
        ],
      ),
    );
  }

  /// 任务卡上的提交按钮：不在圈内就是置灰的，进圈后才可点。
  Widget _submitButton({
    required BuildContext sheetCtx,
    required StateSetter setSheet,
    required _HideTask task,
    required bool uploading,
    required bool inRange,
    required double? dist,
  }) {
    final bool enabled = inRange && !uploading;
    final String label = uploading
        ? '提交中…'
        : !task.hasPoint
        ? '待设点'
        : dist == null
        ? '定位中'
        : inRange
        ? (task.photo ? '拍照提交' : '提交')
        : '还差 ${math.max(1, (dist - task.radius).round())} 米';
    return Material(
      color: enabled
          ? _lime.withValues(alpha: 0.06)
          : Colors.white.withValues(alpha: 0.02),
      borderRadius: BorderRadius.circular(6),
      child: InkWell(
        borderRadius: BorderRadius.circular(6),
        onTap: enabled ? () => _submitTask(sheetCtx, setSheet, task) : null,
        child: Container(
          height: 30,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(6),
            border: Border.all(
              color: enabled
                  ? _lime.withValues(alpha: 0.28)
                  : Colors.white.withValues(alpha: 0.10),
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              color: enabled ? _lime : _muted2,
              fontSize: 11,
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _rename() async {
    final TextEditingController controller = TextEditingController(
      text: _me?.name ?? widget.name,
    );
    final String? name = await showDialog<String>(
      context: context,
      builder: (BuildContext ctx) => Dialog(
        backgroundColor: _panel,
        insetPadding: const EdgeInsets.symmetric(horizontal: 24),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: _lime.withValues(alpha: 0.20)),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 18, 18, 14),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  const Text(
                    '编辑资料',
                    style: TextStyle(
                      color: _text,
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const Spacer(),
                  _closeX(() => Navigator.of(ctx).pop()),
                ],
              ),
              const SizedBox(height: 4),
              const Text(
                '房间里显示的名字，最多 8 个字。',
                style: TextStyle(color: _muted2, fontSize: 11),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: controller,
                maxLength: 8,
                autofocus: true,
                style: const TextStyle(color: _text, fontSize: 15),
                cursorColor: _lime,
                decoration: InputDecoration(
                  counterStyle: const TextStyle(
                    color: _muted2,
                    fontSize: 10,
                  ),
                  hintText: '房间里显示的名字',
                  hintStyle: const TextStyle(color: _muted2),
                  filled: true,
                  fillColor: const Color(0xFF0E120C),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 12,
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(7),
                    borderSide: BorderSide(
                      color: Colors.white.withValues(alpha: 0.11),
                    ),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(7),
                    borderSide: BorderSide(
                      color: _lime.withValues(alpha: 0.48),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 6),
              SizedBox(
                width: double.infinity,
                child: _bigButton(
                  '保存',
                  onTap: () =>
                      Navigator.of(ctx).pop(controller.text.trim()),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (name == null || name.isEmpty) return;
    final _HidePlayer? me = _me;
    if (me == null) return;
    setState(() => me.name = name);
    _send(<String, dynamic>{'type': 'hide_rename', 'name': name});
    _updateMarker(me);
    _toast('昵称已更新');
  }

  /* ---------------- 结束 / 提示 ---------------- */

  Future<void> _showEnd(String title, String text) async {
    if (_ended) return;
    setState(() {
      _ended = true;
    });
    _reconnectTimer?.cancel();
    _wsSub?.cancel();
    _ws?.sink.close();
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (BuildContext ctx) => Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.symmetric(horizontal: 24),
        child: Container(
          padding: const EdgeInsets.fromLTRB(22, 26, 22, 20),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: _lime.withValues(alpha: 0.25)),
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: <Color>[Color(0xF5161E0E), Color(0xFA090D07)],
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              const Text(
                'QJW · CITY HIDE & SEEK',
                style: TextStyle(
                  color: _lime,
                  fontSize: 10,
                  fontFamily: _mono,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 2.2,
                ),
              ),
              const SizedBox(height: 12),
              Text(
                title,
                style: const TextStyle(
                  color: Color(0xFFF2F7EA),
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                text,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: Color(0xFF9FAE93),
                  fontSize: 13,
                  height: 1.6,
                ),
              ),
              const SizedBox(height: 18),
              SizedBox(
                width: double.infinity,
                child: _bigButton(
                  '回到课堂',
                  onTap: () {
                    Navigator.of(ctx).pop();
                    if (mounted) Navigator.of(context).maybePop();
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _toast(String message) {
    if (!mounted || message.isEmpty) return;
    final double safeBottom = MediaQuery.of(context).padding.bottom;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            message,
            style: const TextStyle(
              color: _onLime,
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
            ),
          ),
          backgroundColor: _lime,
          behavior: SnackBarBehavior.floating,
          elevation: 0,
          margin: EdgeInsets.fromLTRB(40, 0, 40, 120 + safeBottom),
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 9),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(7),
          ),
          duration: const Duration(seconds: 2),
        ),
      );
  }

  int _count(String role) => _players.values
      .where((_HidePlayer p) => p.role == role && !p.out)
      .length;

  _HidePlayer? _nearestEnemy() {
    final _HidePlayer? me = _me;
    if (me == null || _pos == null) return null;
    final String target = me.role == 'catcher' ? 'stalker' : 'catcher';
    _HidePlayer? best;
    double bestDistance = double.infinity;
    for (final _HidePlayer p in _players.values) {
      if (p.id == _myId || p.role != target || p.out) continue;
      final double? d = _distanceTo(p);
      if (d == null) continue;
      if (d < bestDistance) {
        bestDistance = d;
        best = p;
      }
    }
    return best;
  }

  double _meters(double lat1, double lng1, double lat2, double lng2) {
    const double r = 6371000;
    final double dLat = (lat2 - lat1) * math.pi / 180;
    final double dLng = (lng2 - lng1) * math.pi / 180;
    final double a =
        math.sin(dLat / 2) * math.sin(dLat / 2) +
        math.cos(lat1 * math.pi / 180) *
            math.cos(lat2 * math.pi / 180) *
            math.sin(dLng / 2) *
            math.sin(dLng / 2);
    return 2 * r * math.atan2(math.sqrt(a), math.sqrt(1 - a));
  }

  /// 复活倒计时文本；不在复活中就是空串。
  String _fmtLeft(int seconds) {
    final int s = seconds < 0 ? 0 : seconds;
    return '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
  }

  String _reviveLeft() {
    final _HidePlayer? me = _me;
    final DateTime? until = me?.reviveUntil;
    if (me == null || !me.reviving || until == null) return '';
    final int seconds = until.difference(DateTime.now()).inSeconds;
    if (seconds <= 0) return '';
    return '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';
  }

  int _reviveSecondsLeft() {
    final DateTime? until = _me?.reviveUntil;
    if (until == null) return 0;
    final int seconds = until.difference(DateTime.now()).inSeconds;
    return seconds < 0 ? 0 : seconds;
  }

  /// 复活瞬间：整屏提示 + 震动，别让人低头一会儿就白丢 60 秒。
  void _announceRevive(DateTime until) {
    _reviveFlashUntil = DateTime.now().add(const Duration(seconds: 7));
    _reviveMarkUntil = 0;
    _reviveMarks.clear();
    HapticFeedback.heavyImpact();
    _toast('复活了：60 秒内别人看不到你，也抓不到你');
  }

  /// 保护期里每秒检查：30 秒冷静期过了能交任务，10 秒时要当心。
  void _reviveTick() {
    final _HidePlayer? me = _me;
    if (me == null || !me.revivingNow) {
      _reviveMarks.clear();
      return;
    }
    final int until = me.reviveUntil!.millisecondsSinceEpoch;
    if (until != _reviveMarkUntil) {
      _reviveMarkUntil = until;
      _reviveMarks.clear();
    }
    final int left = _reviveSecondsLeft();
    if (left <= 30 && _reviveMarks.add(30)) {
      HapticFeedback.lightImpact();
      _toast('现在可以交任务了 · 保护还剩 $left 秒');
    }
    if (left <= 10 && _reviveMarks.add(10)) {
      HapticFeedback.mediumImpact();
      _toast('保护还剩 $left 秒 · 之后别人又能看到你、抓到你了');
    }
  }

  // 被抓变抓捕者模式：有复活机会时弹窗二选一，15 秒不选默认变抓捕者
  void _showCaughtChoice(Map<String, dynamic> msg) {
    final int seconds = (msg['seconds'] as num?)?.toInt() ?? 15;
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (BuildContext dlgCtx) => _CaughtChoiceDialog(
        seconds: seconds,
        onChoose: (String choice) {
          _sendCaughtChoice(choice);
          Navigator.of(dlgCtx).pop();
        },
      ),
    );
  }

  void _sendCaughtChoice(String choice) {
    _send(<String, dynamic>{'type': 'hide_caught_choice', 'choice': choice});
    _toast(choice == 'revive' ? '选择复活：60 秒后回到场上' : '选择变成抓捕者');
  }

  String _stealthLeft() {
    final DateTime? until = _stealthUntil;
    final _HidePlayer? me = _me;
    final DateTime? target = until ?? me?.stealthUntil;
    if (target == null || !target.isAfter(DateTime.now())) return '';
    final int seconds = target.difference(DateTime.now()).inSeconds;
    return '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';
  }

  /* ---------------- UI ---------------- */

  @override
  Widget build(BuildContext context) {
    final _HidePlayer? me = _me;
    final _HidePlayer? enemy = _nearestEnemy();
    final double? enemyDistance = enemy == null ? null : _distanceTo(enemy);
    final bool hot = enemyDistance != null && enemyDistance < 100;
    final bool isCatcher = me?.role == 'catcher';
    final bool out = me?.out == true;

    return Scaffold(
      backgroundColor: _ink,
      body: Stack(
        children: <Widget>[
          MapLibreMap(
            styleString: '$_origin/map/style.json',
            initialCameraPosition: const CameraPosition(
              target: LatLng(27.9938, 120.6994),
              zoom: 14,
            ),
            // 默认 SurfaceView 会把 Flutter 叠加层放进 VirtualDisplay，
            // 在部分机器上叠加控件会错位；换成 TextureView 走纹理层。
            androidView: const AndroidMapView(
              surface: AndroidMapSurface.textureView,
            ),
            attributionButtonMargins: const Point<num>(10, 150),
            onMapCreated: (MapLibreMapController controller) {
              _map = controller;
            },
            onStyleLoadedCallback: () {
              _styleReady = true;
              // 标记之间不避让：人挤在一起也要都显示
              _map?.setSymbolIconAllowOverlap(true);
              _map?.setSymbolIconIgnorePlacement(true);
              _syncMarkers();
              _syncTaskMarkers();
              final Position? p = _pos;
              if (p != null) _centerOnMe(p);
            },
            compassEnabled: false,
            rotateGesturesEnabled: false,
            myLocationEnabled: false,
          ),

          // 网页 .mapFx：中间透亮、四周压暗，顶部和底部更暗
          Positioned.fill(
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: RadialGradient(
                    center: const Alignment(0, -0.35),
                    radius: 1.1,
                    colors: <Color>[
                      Colors.transparent,
                      Colors.black.withValues(alpha: 0.55),
                    ],
                    stops: const <double>[0.45, 1],
                  ),
                ),
              ),
            ),
          ),
          Positioned.fill(
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: <Color>[
                      const Color(0xB8040604),
                      Colors.transparent,
                      Colors.transparent,
                      const Color(0x8C040604),
                    ],
                    stops: const <double>[0, 0.22, 0.62, 1],
                  ),
                ),
              ),
            ),
          ),

          _buildHud(me),

          _buildStatHud(
            isCatcher: isCatcher,
            distance: enemyDistance,
            hot: hot,
            hasEnemy: enemy != null,
          ),

          _buildZoom(),

          if (_joined && me != null && !isCatcher && !out && !me.revivingNow)
            _buildTaskPill(),

          if (_joined && me != null && me.revivingNow) _buildGhostBar(),

          if (_joined &&
              _reviveFlashUntil != null &&
              DateTime.now().isBefore(_reviveFlashUntil!))
            _buildReviveFlash(),

          if (_joined && me != null)
            _buildStatusBar(
              me,
              isCatcher: isCatcher,
              out: out,
            ),

          if ((_locationDenied || _locationServiceOff) && !_ended)
            _buildLocationBanner(),

          if (!_joined && !_ended) _buildConnecting(),
        ],
      ),
    );
  }

  /* ---------- 顶部 HUD ---------- */

  Widget _buildHud(_HidePlayer? me) {
    final double safeTop = MediaQuery.of(context).padding.top;
    final int catchers = _count('catcher');
    final int stalkers = _count('stalker');
    return Positioned(
      left: 0,
      right: 0,
      top: 0,
      child: Container(
        padding: EdgeInsets.fromLTRB(10, safeTop + 10, 14, 18),
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: <Color>[
              Color(0xF0060905),
              Color(0xB8060905),
              Color(0x00060905),
            ],
            stops: <double>[0, 0.7, 1],
          ),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            // 网页没有返回键，但原生需要一个明确的出口
            Padding(
              padding: const EdgeInsets.only(top: 9),
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => Navigator.of(context).maybePop(),
                child: const SizedBox(
                  width: 26,
                  height: 26,
                  child: Icon(
                    Icons.arrow_back,
                    size: 22,
                    color: Color(0xFFD8DED0),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 6),
            Container(
              width: 44,
              height: 44,
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(11),
                boxShadow: <BoxShadow>[
                  BoxShadow(
                    color: _lime.withValues(alpha: 0.22),
                    blurRadius: 24,
                  ),
                ],
              ),
              child: Image.asset(
                'assets/logo.webp',
                width: 44,
                height: 44,
                fit: BoxFit.cover,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  const Text(
                    '城市捉迷藏',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: _text,
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.2,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    'LIVE POSITION',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: _muted2,
                      fontSize: 7.5,
                      letterSpacing: 1.7,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            _buildRoomBox(catchers, stalkers),
          ],
        ),
      ),
    );
  }

  Widget _buildRoomBox(int catchers, int stalkers) {
    return Container(
      constraints: const BoxConstraints(minWidth: 132),
      padding: const EdgeInsets.fromLTRB(10, 7, 10, 8),
      decoration: BoxDecoration(
        color: const Color(0xC6090C07),
        borderRadius: BorderRadius.circular(9),
        border: Border.all(color: Colors.white.withValues(alpha: 0.10)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            'ROOM $_code',
            style: const TextStyle(
              color: Color(0xFFE4E9DC),
              fontSize: 13,
              fontWeight: FontWeight.w700,
              fontFamily: _mono,
              letterSpacing: 0.8,
            ),
          ),
          const SizedBox(height: 4),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Container(
                width: 5,
                height: 5,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: _joined ? _lime : _red,
                  boxShadow: <BoxShadow>[
                    BoxShadow(
                      color: (_joined ? _lime : _red).withValues(alpha: 0.7),
                      blurRadius: 6,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 5),
              Text(
                '$catchers 抓捕 · $stalkers 潜行',
                style: const TextStyle(color: _muted, fontSize: 10),
              ),
            ],
          ),
        ],
      ),
    );
  }

  /* ---------- 左上距离 ---------- */

  Widget _buildStatHud({
    required bool isCatcher,
    required double? distance,
    required bool hot,
    required bool hasEnemy,
  }) {
    final double safeTop = MediaQuery.of(context).padding.top;
    return Positioned(
      left: 16,
      top: safeTop + 78,
      child: IgnorePointer(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              isCatcher ? '最近的潜行者' : '最近的抓捕者',
              style: const TextStyle(
                color: _muted2,
                fontSize: 9.5,
                letterSpacing: 1.8,
              ),
            ),
            const SizedBox(height: 2),
            Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: <Widget>[
                Text(
                  distance == null ? '--' : '${distance.round()}',
                  style: TextStyle(
                    color: hot ? _red : const Color(0xFFF2F6EC),
                    fontSize: 46,
                    height: 1.05,
                    fontWeight: FontWeight.w300,
                    fontFamily: _mono,
                    shadows: <Shadow>[
                      Shadow(
                        color: Colors.black.withValues(alpha: 0.85),
                        blurRadius: 18,
                        offset: const Offset(0, 2),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 5),
                Text(
                  'm',
                  style: TextStyle(
                    color: hot ? _red : const Color(0xFFC9D0C1),
                    fontSize: 16,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
            if (distance == null)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  isCatcher ? '最近的潜行者距离你还有' : '最近的抓捕者距离你还有',
                  style: const TextStyle(color: _muted, fontSize: 11),
                ),
              ),
          ],
        ),
      ),
    );
  }

  /* ---------- 右侧竖排按钮 ---------- */

  Widget _buildZoom() {
    return Positioned(
      right: 12,
      top: 0,
      bottom: 0,
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            _mapButton(
              Icons.add,
              onTap: () => _map?.animateCamera(CameraUpdate.zoomIn()),
            ),
            const SizedBox(height: 9),
            _mapButton(
              Icons.remove,
              onTap: () => _map?.animateCamera(CameraUpdate.zoomOut()),
            ),
            const SizedBox(height: 9),
            _mapButton(
              Icons.my_location,
              size: 18,
              onTap: () {
                final Position? p = _pos;
                if (p == null) {
                  _toast('还没有定位');
                  return;
                }
                _map?.animateCamera(
                  CameraUpdate.newLatLngZoom(
                    LatLng(p.latitude, p.longitude),
                    16.5,
                  ),
                );
              },
            ),
            const SizedBox(height: 9),
            _mapButton(
              _showLabels ? Icons.layers : Icons.layers_clear,
              size: 17,
              onTap: _toggleLabels,
            ),
          ],
        ),
      ),
    );
  }

  Widget _mapButton(IconData icon, {required VoidCallback onTap, double size = 20}) {
    return Material(
      color: const Color(0xD10A0D08),
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: Container(
          width: 42,
          height: 42,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: Colors.white.withValues(alpha: 0.11)),
          ),
          child: Icon(icon, size: size, color: const Color(0xFFD8DED0)),
        ),
      ),
    );
  }

  /* ---------- 潜行任务胶囊 ---------- */

  Widget _buildTaskPill() {
    final double safeBottom = MediaQuery.of(context).padding.bottom;
    return Positioned(
      left: 14,
      bottom: 112 + safeBottom,
      child: GestureDetector(
        onTap: _openTasks,
        child: Container(
          height: 40,
          padding: const EdgeInsets.only(left: 12, right: 14),
          decoration: BoxDecoration(
            color: _lime,
            borderRadius: BorderRadius.circular(8),
            boxShadow: <BoxShadow>[
              BoxShadow(
                color: _lime.withValues(alpha: 0.22),
                blurRadius: 24,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  for (int i = 0; i < 3; i += 1)
                    Container(
                      width: 13,
                      height: 2,
                      margin: EdgeInsets.only(top: i == 0 ? 0 : 2.5),
                      decoration: BoxDecoration(
                        color: _onLime,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                ],
              ),
              const SizedBox(width: 9),
              const Text(
                '潜行任务',
                style: TextStyle(
                  color: _onLime,
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.2,
                ),
              ),
              const SizedBox(width: 8),
              Container(
                constraints: const BoxConstraints(minWidth: 19),
                height: 19,
                padding: const EdgeInsets.symmetric(horizontal: 5),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: _onLime,
                  borderRadius: BorderRadius.circular(5),
                ),
                child: Text(
                  '$_tasksLeft',
                  style: const TextStyle(
                    color: _lime,
                    fontSize: 11,
                    fontFamily: _mono,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /* ---------- 保护期：看不到你、抓不到你 ---------- */

  Widget _buildGhostBar() {
    return Positioned(
      left: 0,
      right: 0,
      bottom: 132 + MediaQuery.of(context).padding.bottom,
      child: Center(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            color: _panel.withValues(alpha: 0.94),
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: _lime.withValues(alpha: 0.62)),
            boxShadow: <BoxShadow>[
              BoxShadow(
                color: _lime.withValues(alpha: 0.12),
                blurRadius: 18,
                spreadRadius: 3,
              ),
            ],
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              const Text(
                '保护中',
                style: TextStyle(
                  color: _text,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(width: 7),
              Text(
                _reviveLeft(),
                style: const TextStyle(
                  color: _lime,
                  fontSize: 16,
                  fontFamily: _mono,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(width: 7),
              const Text(
                '看不到你 · 抓不到你',
                style: TextStyle(color: Color(0xFF9FB58A), fontSize: 10.5),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /* ---------- 复活瞬间整屏提示 ---------- */

  Widget _buildReviveFlash() {
    return Positioned.fill(
      child: IgnorePointer(
        child: Container(
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 26),
          decoration: BoxDecoration(
            gradient: RadialGradient(
              center: const Alignment(0, -0.16),
              radius: 0.92,
              colors: <Color>[
                _lime.withValues(alpha: 0.18),
                const Color(0xE6040603),
              ],
            ),
          ),
          child: Container(
            width: double.infinity,
            constraints: const BoxConstraints(maxWidth: 340),
            padding: const EdgeInsets.fromLTRB(22, 24, 22, 24),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(22),
              border: Border.all(color: _lime.withValues(alpha: 0.50)),
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: <Color>[Color(0xF71A240E), Color(0xFC090D07)],
              ),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                const Text(
                  'REVIVED · QJW',
                  style: TextStyle(
                    color: _lime,
                    fontSize: 10,
                    letterSpacing: 2.6,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 10),
                const Text(
                  '你复活了',
                  style: TextStyle(
                    color: Color(0xFFF4FAEA),
                    fontSize: 29,
                    fontWeight: FontWeight.w800,
                    height: 1.15,
                  ),
                ),
                const SizedBox(height: 8),
                Text.rich(
                  TextSpan(
                    style: const TextStyle(
                      color: Color(0xFFB9C6AA),
                      fontSize: 13,
                      height: 1.6,
                    ),
                    children: <TextSpan>[
                      const TextSpan(text: '接下来 '),
                      TextSpan(
                        text: _reviveLeft(),
                        style: const TextStyle(
                          color: _lime,
                          fontSize: 18,
                          fontFamily: _mono,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const TextSpan(text: ' 内'),
                    ],
                  ),
                  textAlign: TextAlign.center,
                ),
                const Text(
                  '别人看不到你，也抓不到你',
                  style: TextStyle(
                    color: Color(0xFFB9C6AA),
                    fontSize: 13,
                    height: 1.5,
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 10),
                const Text(
                  '趁这 60 秒赶紧转移位置 · 30 秒后就能交任务',
                  style: TextStyle(
                    color: Color(0xFF8FA57A),
                    fontSize: 11.5,
                    height: 1.5,
                  ),
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /* ---------- 底部状态条 ---------- */

  Widget _buildStatusBar(
    _HidePlayer me, {
    required bool isCatcher,
    required bool out,
  }) {
    final double safeBottom = MediaQuery.of(context).padding.bottom;
    final String stealth = _stealthLeft();
    final bool hiding = stealth.isNotEmpty;
    final String reviveLeft = _reviveLeft();
    final bool reviving = reviveLeft.isNotEmpty;
    final String stateText = reviving
        ? '保护中 $reviveLeft'
        : out
        ? '已出局 · 观战'
        : hiding
        ? '隐身中 $stealth'
        : (isCatcher ? '追捕中' : '共享中');
    final Color stateColor = reviving
        ? _lime
        : out
        ? const Color(0xFFFF8A76)
        : _lime;
    final String subline = out
        ? '已出局，只能观战'
        : me.lat == null || me.lng == null
        ? '正在定位…'
        : '位置已共享 · ±${(me.acc ?? 0).round()}m';

    return Positioned(
      left: 0,
      right: 0,
      bottom: 0,
      child: Container(
        padding: EdgeInsets.fromLTRB(14, 13, 14, 14 + safeBottom),
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: <Color>[Color(0xE6090C07), Color(0xFA070A05)],
          ),
          border: Border(
            top: BorderSide(color: _lime.withValues(alpha: 0.16)),
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Row(
              children: <Widget>[
                Text(
                  isCatcher
                      ? 'CATCHER / PURSUIT STATUS'
                      : 'STALKER / STEALTH STATUS',
                  style: const TextStyle(
                    color: _muted2,
                    fontSize: 9.5,
                    letterSpacing: 1.5,
                  ),
                ),
                const Spacer(),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Container(
                      width: 5,
                      height: 5,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: stateColor,
                        boxShadow: <BoxShadow>[
                          BoxShadow(
                            color: stateColor.withValues(alpha: 0.9),
                            blurRadius: 7,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 5),
                    Text(
                      stateText,
                      style: TextStyle(
                        color: stateColor,
                        fontSize: 10.5,
                        fontFamily: _mono,
                        letterSpacing: 0.8,
                      ),
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: <Widget>[
                Container(
                  width: 42,
                  height: 42,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: const Color(0xFF12160F),
                    border: Border.all(
                      color: _lime.withValues(alpha: 0.55),
                      width: 1.5,
                    ),
                  ),
                  child: Text(
                    me.name.isEmpty ? '?' : me.name.substring(0, 1),
                    style: TextStyle(
                      color: isCatcher ? _red : _lime,
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        me.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: _text,
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.2,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        subline,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: _muted2,
                          fontSize: 10,
                          fontFamily: _mono,
                        ),
                      ),
                    ],
                  ),
                ),
                if (!out) ...<Widget>[
                  const SizedBox(width: 8),
                  _miniButton('编辑资料', _rename),
                ],
                if (!out && isCatcher) ...<Widget>[
                  const SizedBox(width: 8),
                  _miniButton('抓到人了', _openGrabSheet, danger: true),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _miniButton(
    String label,
    VoidCallback onTap, {
    bool danger = false,
  }) {
    return Material(
      color: danger
          ? _red.withValues(alpha: 0.06)
          : Colors.white.withValues(alpha: 0.03),
      borderRadius: BorderRadius.circular(7),
      child: InkWell(
        borderRadius: BorderRadius.circular(7),
        onTap: onTap,
        child: Container(
          height: 36,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(7),
            border: Border.all(
              color: danger
                  ? _red.withValues(alpha: 0.38)
                  : Colors.white.withValues(alpha: 0.14),
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              color: danger ? const Color(0xFFFF8A76) : const Color(0xFFCBD2C3),
              fontSize: 11.5,
            ),
          ),
        ),
      ),
    );
  }

  /* ---------- 提示 / 连接中 ---------- */

  Widget _buildLocationBanner() {
    final bool serviceOff = _locationServiceOff;
    return Positioned(
      left: 14,
      right: 14,
      bottom: 200 + MediaQuery.of(context).padding.bottom,
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
        decoration: BoxDecoration(
          color: const Color(0xFF2A1210),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: _red.withValues(alpha: 0.38)),
        ),
        child: Row(
          children: <Widget>[
            Expanded(
              child: Text(
                serviceOff
                    ? '手机定位服务没开，打开后才能共享位置'
                    : '没有定位权限，别人看不到你的位置',
                style: const TextStyle(
                  color: Color(0xFFFFB4A8),
                  fontSize: 11.5,
                ),
              ),
            ),
            TextButton(
              onPressed: serviceOff
                  ? Geolocator.openLocationSettings
                  : Geolocator.openAppSettings,
              child: const Text(
                '去设置',
                style: TextStyle(color: _lime, fontSize: 12),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildConnecting() {
    return Positioned.fill(
      child: ColoredBox(
        color: _ink.withValues(alpha: 0.65),
        child: const Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              SizedBox(
                width: 26,
                height: 26,
                child: CircularProgressIndicator(
                  strokeWidth: 2.4,
                  color: _lime,
                ),
              ),
              SizedBox(height: 12),
              Text(
                '正在进入房间…',
                style: TextStyle(color: _muted, fontSize: 12),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /* ---------- 通用小部件 ---------- */

  Widget _sheet(Widget child) {
    return Container(
      decoration: const BoxDecoration(
        color: _panel,
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
        border: Border(top: BorderSide(color: Color(0x7ACBFF3A))),
      ),
      padding: EdgeInsets.fromLTRB(
        16,
        18,
        16,
        18 + MediaQuery.of(context).padding.bottom,
      ),
      child: child,
    );
  }

  Widget _closeX(VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 30,
        height: 30,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(color: Colors.white.withValues(alpha: 0.07)),
        ),
        child: const Icon(Icons.close, size: 16, color: _muted),
      ),
    );
  }

  Widget _bigButton(
    String label, {
    required VoidCallback onTap,
    bool ghost = false,
  }) {
    return Material(
      color: ghost ? Colors.white.withValues(alpha: 0.03) : _lime,
      borderRadius: BorderRadius.circular(8),
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: onTap,
        child: Container(
          height: 48,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(8),
            border: ghost
                ? Border.all(color: Colors.white.withValues(alpha: 0.16))
                : null,
          ),
          child: Text(
            label,
            style: TextStyle(
              color: ghost ? const Color(0xFFC6CDBE) : _onLime,
              fontSize: 13.5,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.2,
            ),
          ),
        ),
      ),
    );
  }
}

/// 任务弹层：自己每 2 秒刷一次，走到范围内按钮就会亮。
class _TasksSheet extends StatefulWidget {
  const _TasksSheet({required this.page});

  final _HideGamePageState page;

  @override
  State<_TasksSheet> createState() => _TasksSheetState();
}

class _TasksSheetState extends State<_TasksSheet> {
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(seconds: 2), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final _HideGamePageState page = widget.page;
    return page._sheet(
      ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.76,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                const Text(
                  '潜行任务',
                  style: TextStyle(
                    color: _HideGamePageState._text,
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const Spacer(),
                page._closeX(() => Navigator.of(context).pop()),
              ],
            ),
            const SizedBox(height: 4),
            const Text(
              '走到任务点附近再拍照提交，通过就立刻隐身。隐身只骗地图，不免疫抓捕。',
              style: TextStyle(
                color: _HideGamePageState._muted2,
                fontSize: 11,
                height: 1.6,
              ),
            ),
            const SizedBox(height: 14),
            Flexible(
              child: SingleChildScrollView(
                child: Column(
                  children: <Widget>[
                    for (int i = 0; i < page._tasks.length; i += 1)
                      page._taskItem(context, setState, i, page._tasks[i]),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 6),
          ],
        ),
      ),
    );
  }
}

/// 被抓了且有复活机会：自己选复活还是变成抓捕者，倒计时结束默认变抓捕者。
class _CaughtChoiceDialog extends StatefulWidget {
  const _CaughtChoiceDialog({required this.seconds, required this.onChoose});

  final int seconds;
  final ValueChanged<String> onChoose;

  @override
  State<_CaughtChoiceDialog> createState() => _CaughtChoiceDialogState();
}

class _CaughtChoiceDialogState extends State<_CaughtChoiceDialog> {
  late int _left = widget.seconds;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (Timer t) {
      if (!mounted) return;
      setState(() => _left -= 1);
      if (_left <= 0) {
        t.cancel();
        widget.onChoose('convert');
      }
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Widget _card(String label, Color bg, Color fg, VoidCallback tap) {
    return Expanded(
      child: GestureDetector(
        onTap: tap,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 11),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(9),
            border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
          ),
          child: Text(
            label,
            style: TextStyle(color: fg, fontSize: 12.5, fontWeight: FontWeight.w800),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: _HideGamePageState._panel,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 18, 18, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            const Text(
              '你被抓了',
              style: TextStyle(
                color: _HideGamePageState._text,
                fontSize: 16,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              '你有一次复活机会：$_left 秒内二选一，不选就变成抓捕者。',
              style: const TextStyle(
                color: _HideGamePageState._muted2,
                fontSize: 11.5,
                height: 1.6,
              ),
            ),
            const SizedBox(height: 16),
            Row(
              children: <Widget>[
                _card(
                  '变成抓捕者',
                  Colors.white.withValues(alpha: 0.04),
                  _HideGamePageState._text,
                  () => widget.onChoose('convert'),
                ),
                const SizedBox(width: 10),
                _card(
                  '复活（$_left 秒）',
                  _HideGamePageState._lime,
                  _HideGamePageState._onLime,
                  () => widget.onChoose('revive'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
