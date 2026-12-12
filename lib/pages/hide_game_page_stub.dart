import 'package:flutter/material.dart';

import '../data/app_language.dart';
import '../widgets/web_page_view.dart';

/// Web 版没有原生地图，直接用内嵌网页打开。
/// 浏览器会自己问定位权限，身份在页面里选。
class HideGamePage extends StatelessWidget {
  const HideGamePage({
    super.key,
    required this.origin,
    required this.code,
    required this.ticket,
    required this.name,
    required this.role,
  });

  final String origin;
  final String code;
  final String ticket;
  final String name;
  final String role;

  @override
  Widget build(BuildContext context) {
    final Uri url = Uri.parse('$origin/hide').replace(
      queryParameters: <String, String>{
        'code': code,
        'ticket': ticket,
        'name': name,
      },
    );
    return Scaffold(
      appBar: AppBar(
        title: Text(
          tr('城市捉迷藏', 'City Hide & Seek'),
          style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
        ),
      ),
      body: WebPageView(url: url.toString()),
    );
  }
}
