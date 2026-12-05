import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'session.dart';

/// 网络状态。
///
/// 接口层失败时标记断网，页面上方会出来一条提示；
/// 断网期间每隔几秒悄悄试一次，通了就通知页面马上拉最新内容覆盖缓存。
class NetStatus extends ChangeNotifier {
  NetStatus._();

  static final NetStatus instance = NetStatus._();

  static const Duration _probeEvery = Duration(seconds: 6);

  bool _offline = false;
  Timer? _probe;
  bool _probing = false;

  bool get offline => _offline;

  /// 有一次请求成功了：网通了，通知页面刷新。
  void noteSuccess() {
    _stopProbe();
    if (!_offline) return;
    _offline = false;
    notifyListeners();
  }

  /// 请求因为断网失败了：亮提示，并开始后台探测。
  void noteFailure() {
    if (!_offline) {
      _offline = true;
      notifyListeners();
    }
    _startProbe();
  }

  /// 用户点「重试」时手动探一次。
  Future<void> probeNow() async {
    if (_probing) return;
    _probing = true;
    try {
      final Uri uri = Uri.parse(AppSession.baseUrl).resolve('/logo.webp');
      final http.Response response = await http
          .head(uri)
          .timeout(const Duration(seconds: 6));
      if (response.statusCode < 500) noteSuccess();
    } catch (_) {
      // 还是不通，继续等下一次探测
    } finally {
      _probing = false;
    }
  }

  void _startProbe() {
    _probe ??= Timer.periodic(_probeEvery, (_) => probeNow());
  }

  void _stopProbe() {
    _probe?.cancel();
    _probe = null;
  }
}
