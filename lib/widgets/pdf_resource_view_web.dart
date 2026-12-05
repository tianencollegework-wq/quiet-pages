import 'dart:async';
import 'dart:js_interop';
import 'dart:ui_web' as ui_web;

import 'package:flutter/material.dart';
import 'package:web/web.dart' as web;

import '../data/app_language.dart';
import '../theme/app_theme.dart';

int _pdfSeq = 0;

/// Web 版：把 PDF 放进 iframe，让浏览器自己的 PDF 插件渲染。
class PdfResourceView extends StatefulWidget {
  const PdfResourceView({
    super.key,
    required this.url,
    this.headers = const <String, String>{},
    this.allowBrowserOpen = true,
  });

  final String url;
  final Map<String, String> headers;
  final bool allowBrowserOpen;

  @override
  State<PdfResourceView> createState() => _PdfResourceViewState();
}

class _PdfResourceViewState extends State<PdfResourceView> {
  late final String _viewType;
  Timer? _timer;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _viewType = 'qjw-pdf-${_pdfSeq++}';
    final web.HTMLIFrameElement frame = web.HTMLIFrameElement()
      ..src = widget.url
      ..allow = 'fullscreen'
      ..referrerPolicy = 'no-referrer-when-downgrade'
      ..style.border = 'none'
      ..style.display = 'block'
      ..style.width = '100%'
      ..style.height = '100%'
      ..style.backgroundColor = 'transparent';
    frame.onload = ((web.Event _) {
      _timer?.cancel();
      if (mounted) setState(() => _loading = false);
    }).toJS;
    _timer = Timer(const Duration(seconds: 15), () {
      if (mounted) setState(() => _loading = false);
    });
    ui_web.platformViewRegistry.registerViewFactory(
      _viewType,
      (int _) => frame,
    );
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: <Widget>[
        HtmlElementView(viewType: _viewType),
        if (_loading)
          ColoredBox(
            color: context.colors.background,
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  SizedBox(
                    width: 26,
                    height: 26,
                    child: CircularProgressIndicator(strokeWidth: 2.4),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    tr('正在加载讲义…'),
                    style: TextStyle(
                      fontSize: 13,
                      color: context.colors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}
