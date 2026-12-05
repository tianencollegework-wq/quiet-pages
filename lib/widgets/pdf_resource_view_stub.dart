import 'package:flutter/material.dart';

import '../data/app_language.dart';
import '../theme/app_theme.dart';
import 'app_widgets.dart';

/// 不支持的设备上给一个明确的出口，不显示空白。
class PdfResourceView extends StatelessWidget {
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
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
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
              tr('这个设备上不能直接看 PDF，用浏览器打开吧。'),
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 13,
                height: 1.6,
                color: context.colors.textSecondary,
              ),
            ),
            if (allowBrowserOpen) ...<Widget>[
              const SizedBox(height: 16),
              OutlinedButton.icon(
                onPressed: () => openExternal(context, url),
                icon: const Icon(Icons.open_in_new_rounded, size: 18),
                label: Text(tr('在浏览器打开')),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
