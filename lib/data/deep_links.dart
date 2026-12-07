import 'package:app_links/app_links.dart';
import 'package:flutter/foundation.dart';

/// 分享页底部「打开 App」用的深链：`qingjiaowei://event?v=1&server=…&id=6`。
///
/// 只认这一种；邀请二维码还是走扫码那条路（`qingjiaowei://join`）。
/// 没加入小组、还在启动页或应用锁时，先记在 [pendingEventId] 里，
/// 等主界面准备好再打开。
class DeepLinks {
  DeepLinks._();

  static final DeepLinks instance = DeepLinks._();

  /// 等待打开的活动 id；null 表示没有待处理。
  final ValueNotifier<int?> pendingEventId = ValueNotifier<int?>(null);

  Uri? _initial;
  bool _started = false;

  Future<void> start() async {
    if (_started) return;
    _started = true;
    final AppLinks links = AppLinks();
    try {
      final Uri? initial = await links.getInitialLink();
      _initial = initial;
      _handle(initial);
    } catch (_) {
      // 取不到就算了，不耽误启动
    }
    try {
      // 这是插件持有的广播流，不存 subscription 也会一直有监听。
      links.uriLinkStream.listen(_handle, onError: (Object _) {});
    } catch (_) {
      // 平台不支持时安静跳过
    }
  }

  void _handle(Uri? uri) {
    if (uri == null || kIsWeb) return;
    if (uri.scheme != 'qingjiaowei' || uri.host != 'event') return;
    // 冷启动时同一个链接可能既从 getInitialLink 来、又从链接流来，只算一次。
    if (_initial != null && uri.toString() == _initial.toString()) {
      _initial = null;
      return;
    }
    final int? id = int.tryParse(uri.queryParameters['id']?.trim() ?? '');
    if (id == null || id <= 0) return;
    pendingEventId.value = id;
  }

  void clear() {
    if (pendingEventId.value != null) pendingEventId.value = null;
  }
}
