import 'package:flutter/material.dart';

import '../data/app_language.dart';
import '../theme/app_theme.dart';

/// 不支持的平台（桌面端等）上的兜底：提示用浏览器打开。
class WebPageView extends StatelessWidget {
  const WebPageView({super.key, required this.url});

  final String url;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: EdgeInsets.all(22),
        child: Text(
          tr('这个设备上不能直接内嵌网页，点右上角「在浏览器打开」查看。'),
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 13,
            height: 1.6,
            color: context.colors.textSecondary,
          ),
        ),
      ),
    );
  }
}
