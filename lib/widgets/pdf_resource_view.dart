/// PDF 讲义：手机用系统原生 PDF 阅读器，网页用浏览器内置 PDF 查看器。
library;

export 'pdf_resource_view_stub.dart'
    if (dart.library.io) 'pdf_resource_view_io.dart'
    if (dart.library.js_interop) 'pdf_resource_view_web.dart';
