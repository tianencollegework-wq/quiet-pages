/// 内嵌网页：手机用系统 WebView，Web 版用 iframe。
///
/// 各平台的实现分在三个文件里，这里只做条件导入，
/// 这样 Web 构建不会把 webview_flutter 带进去，手机构建也不会碰 dart:ui_web。
library;

export 'web_page_view_stub.dart'
    if (dart.library.io) 'web_page_view_io.dart'
    if (dart.library.js_interop) 'web_page_view_web.dart';
