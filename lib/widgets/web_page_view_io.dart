import 'dart:async';

import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../data/app_language.dart';
import '../theme/app_theme.dart';

/// 手机（Android / iOS）：用系统 WebView 打开资料网页。
class WebPageView extends StatefulWidget {
  const WebPageView({super.key, required this.url});

  final String url;

  @override
  State<WebPageView> createState() => _WebPageViewState();
}

class _WebPageViewState extends State<WebPageView> {
  late final WebViewController _controller;
  Timer? _loadTimer;
  Timer? _errorTimer;

  bool _loading = true;
  Brightness? _backgroundBrightness;

  /// 页面成功显示过就置 true：之后子资源、跳转出的错误都不再盖提示。
  bool _loadedOnce = false;
  String? _failed;

  @override
  void initState() {
    super.initState();
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setNavigationDelegate(
        NavigationDelegate(
          onPageStarted: (String _) {
            _errorTimer?.cancel();
            if (!mounted) return;
            setState(() {
              _loading = true;
              _failed = null;
            });
            _armTimeout();
          },
          onPageFinished: (String _) {
            _loadTimer?.cancel();
            _errorTimer?.cancel();
            if (!mounted) return;
            setState(() {
              _loading = false;
              _loadedOnce = true;
              _failed = null;
            });
          },
          onWebResourceError: (WebResourceError error) {
            // 只有「整个页面」首次都没打开才算失败：
            // 图片、统计脚本之类的子资源报错，或者页面已经显示过之后的跳转报错，都不打扰。
            if (!mounted || error.isForMainFrame != true || _loadedOnce) {
              return;
            }
            // -3 是被后续跳转取消，-10 是非网页协议（weixin://、tel: 之类），都不算打不开
            if (error.errorCode == -3 || error.errorCode == -10) return;
            // 有些网页自己会重试或者跳转，等一会儿再看是不是真的没打开
            _errorTimer?.cancel();
            _errorTimer = Timer(const Duration(milliseconds: 1500), () {
              if (!mounted || _loadedOnce) return;
              _loadTimer?.cancel();
              setState(() {
                _loading = false;
                _failed = tr(
                  '这个页面没有打开，可以点「再试一次」，或者用右上角在浏览器打开。',
                );
              });
            });
          },
          onNavigationRequest: (NavigationRequest request) {
            final Uri? uri = Uri.tryParse(request.url);
            if (uri == null) return NavigationDecision.prevent;
            const Set<String> inPageSchemes = <String>{
              'http',
              'https',
              'about',
              'data',
            };
            if (inPageSchemes.contains(uri.scheme)) {
              return NavigationDecision.navigate;
            }
            // 微信 / 拨号 / 其他 App 的链接不在网页窗口里加载，避免弹出错误页
            return NavigationDecision.prevent;
          },
        ),
      )
      ..loadRequest(Uri.parse(widget.url));
    _armTimeout();
  }

  void _armTimeout() {
    _loadTimer?.cancel();
    _loadTimer = Timer(const Duration(seconds: 15), () {
      if (mounted) setState(() => _loading = false);
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final Brightness next = Theme.of(context).brightness;
    if (_backgroundBrightness == next) return;
    _backgroundBrightness = next;
    unawaited(_controller.setBackgroundColor(context.colors.background));
  }

  void _retry() {
    setState(() {
      _failed = null;
      _loading = true;
    });
    _armTimeout();
    _controller.reload();
  }

  @override
  void dispose() {
    _loadTimer?.cancel();
    _errorTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: <Widget>[
        WebViewWidget(controller: _controller),
        if (_loading)
          Positioned.fill(
            child: ColoredBox(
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
          ),
        if (_failed != null)
          Positioned.fill(
            child: ColoredBox(
              color: context.colors.background,
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.all(22),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Text(
                        _failed!,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 13,
                          height: 1.6,
                          color: context.colors.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 14),
                      OutlinedButton(
                        onPressed: _retry,
                        child: Text(tr('再试一次')),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
