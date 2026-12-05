import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_pdfview/flutter_pdfview.dart';
import 'package:http/http.dart' as http;

import '../data/app_language.dart';
import '../data/pdf_cache.dart';
import '../theme/app_theme.dart';
import 'app_widgets.dart';

/// 手机（Android / iOS）：先把 PDF 下载到内存，再用系统原生阅读器打开。
///
/// Android 的 WebView 本身不会渲染 PDF，所以不能把 PDF 丢给 WebView；
/// 这里用原生 PDFView，支持双指缩放和翻页。
class PdfResourceView extends StatefulWidget {
  const PdfResourceView({
    super.key,
    required this.url,
    this.headers = const <String, String>{},
    this.allowBrowserOpen = true,
  });

  final String url;

  /// 私有附件（例如课堂通知里的 PDF）要带设备通行证。
  final Map<String, String> headers;

  /// 私有附件不要给「用浏览器打开」的出口，否则浏览器拿不到通行证。
  final bool allowBrowserOpen;

  @override
  State<PdfResourceView> createState() => _PdfResourceViewState();
}

class _PdfResourceViewState extends State<PdfResourceView> {
  Uint8List? _bytes;
  String? _error;
  int _requestId = 0;
  int _pageCount = 0;
  int _currentPage = 1;
  bool _fromCache = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final int request = ++_requestId;
    setState(() {
      _error = null;
      _bytes = null;
      _fromCache = false;
    });

    // 已经下过就直接从本机读，断网也能看
    final Uint8List? cached = await PdfCache.read(widget.url);
    if (!mounted || request != _requestId) return;
    if (cached != null) {
      setState(() {
        _bytes = cached;
        _fromCache = true;
      });
      return;
    }

    final Uri? uri = Uri.tryParse(widget.url.trim());
    if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https')) {
      _fail(tr('这个讲义链接不对'));
      return;
    }

    try {
      final http.Response response = await http
          .get(
            uri,
            headers: <String, String>{
              'accept': 'application/pdf,*/*',
              // 有些站点会挑 User-Agent，带一个正常的浏览器 UA 更稳
              'user-agent':
                  'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 '
                  '(KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36',
              ...widget.headers,
            },
          )
          .timeout(const Duration(seconds: 30));

      if (!mounted || request != _requestId) return;
      if (response.statusCode != 200) {
        _fail(
          tr(
            '讲义暂时打不开（${response.statusCode}）',
            'The notes cannot be opened (${response.statusCode})',
          ),
        );
        return;
      }

      final Uint8List bytes = response.bodyBytes;
      // 不只看后缀，确认拿到的是真的 PDF，避免把登录页当 PDF 渲染
      if (bytes.length < 4 ||
          bytes[0] != 0x25 ||
          bytes[1] != 0x50 ||
          bytes[2] != 0x44 ||
          bytes[3] != 0x46) {
        _fail(tr('这个链接返回的不是 PDF 文件'));
        return;
      }

      final bool saved = await PdfCache.write(widget.url, bytes);
      if (!mounted || request != _requestId) return;
      setState(() {
        _bytes = bytes;
        _fromCache = saved;
      });
    } on TimeoutException {
      if (mounted && request == _requestId) {
        _fail(tr('讲义加载超时了，请再试一次'));
      }
    } catch (_) {
      if (mounted && request == _requestId) {
        _fail(tr('讲义没有下载下来，检查一下网络再试'));
      }
    }
  }

  void _fail(String message) {
    if (!mounted) return;
    setState(() {
      _bytes = null;
      _error = message;
    });
  }

  @override
  Widget build(BuildContext context) {
    final Uint8List? bytes = _bytes;
    if (bytes != null) {
      return Stack(
        children: <Widget>[
          PDFView(
            pdfData: bytes,
            // 纸是白的，底色也用白的，页面之间不会夹着一条黑边
            backgroundColor: Colors.white,
            fitPolicy: FitPolicy.WIDTH,
            enableSwipe: true,
            swipeHorizontal: false,
            pageFling: true,
            pageSnap: true,
            autoSpacing: true,
            onRender: (int? pages) {
              if (!mounted) return;
              setState(() => _pageCount = pages ?? 0);
            },
            onPageChanged: (int? page, int? total) {
              if (!mounted) return;
              setState(() {
                _currentPage = (page ?? 0) + 1;
                if (total != null && total > 0) _pageCount = total;
              });
            },
            onError: (dynamic _) {
              _fail(tr('讲义没有打开，可以再试一次'));
            },
          ),
          if (_fromCache)
            Positioned(
              left: 14,
              bottom: 14,
              child: IgnorePointer(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.55),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      const Icon(
                        Icons.offline_pin_outlined,
                        size: 14,
                        color: Colors.white,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        tr('已保存到本机'),
                        style: const TextStyle(
                          fontSize: 11.5,
                          color: Colors.white,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          if (_pageCount > 0)
            Positioned(
              right: 14,
              bottom: 14,
              child: IgnorePointer(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.55),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    '$_currentPage / $_pageCount',
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
            ),
        ],
      );
    }

    if (_error != null) {
      return _PdfMessage(
        message: _error!,
        onRetry: _load,
        onOpenBrowser: widget.allowBrowserOpen
            ? () => openExternal(context, widget.url)
            : null,
      );
    }

    return const _PdfLoading();
  }
}

class _PdfLoading extends StatelessWidget {
  const _PdfLoading();

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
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
    );
  }
}

class _PdfMessage extends StatelessWidget {
  const _PdfMessage({
    required this.message,
    required this.onRetry,
    required this.onOpenBrowser,
  });

  final String message;
  final VoidCallback onRetry;
  final VoidCallback? onOpenBrowser;

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: context.colors.background,
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(
                Icons.picture_as_pdf_outlined,
                size: 42,
                color: context.colors.textSecondary,
              ),
              const SizedBox(height: 14),
              Text(
                message,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 13,
                  height: 1.6,
                  color: context.colors.textSecondary,
                ),
              ),
              const SizedBox(height: 16),
              FilledButton.tonal(
                onPressed: onRetry,
                child: Text(tr('再试一次')),
              ),
              if (onOpenBrowser != null) ...<Widget>[
                const SizedBox(height: 8),
                TextButton(
                  onPressed: onOpenBrowser,
                  child: Text(tr('用浏览器打开')),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
