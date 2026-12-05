import 'dart:async';
import 'dart:js_interop';
import 'dart:ui_web' as ui_web;

import 'package:flutter/material.dart';
import 'package:web/web.dart' as web;

import '../data/app_language.dart';
import '../theme/app_theme.dart';

int _viewSeq = 0;

/// Web 版：用 iframe 内嵌。对方网站如果禁止被嵌入（X-Frame-Options），
/// 这里会显示空白，用「在浏览器打开」就好。
class WebPageView extends StatefulWidget {
  const WebPageView({super.key, required this.url});

  final String url;

  @override
  State<WebPageView> createState() => _WebPageViewState();
}

class _WebPageViewState extends State<WebPageView> {
  late final String _viewType;
  Timer? _loadTimer;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _viewType = 'qjw-page-${_viewSeq++}';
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
      _loadTimer?.cancel();
      if (mounted) setState(() => _loading = false);
    }).toJS;
    _loadTimer = Timer(const Duration(seconds: 15), () {
      if (mounted) setState(() => _loading = false);
    });
    ui_web.platformViewRegistry.registerViewFactory(
      _viewType,
      (int _) => frame,
    );
  }

  @override
  void dispose() {
    _loadTimer?.cancel();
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
                    tr('正在加载'),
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
