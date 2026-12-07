/// 城市捉迷藏：手机用系统 WebView（带定位授权），Web 版退回内嵌网页。
///
/// 分开写是为了让 Web 构建不把 webview_flutter / permission_handler 带进去。
library;

export 'hide_game_page_stub.dart'
    if (dart.library.io) 'hide_game_page_io.dart';
