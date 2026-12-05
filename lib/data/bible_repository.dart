import 'dart:convert';

import 'package:flutter/services.dart';

/// 读取打包在 App 里的公版圣经：中文《和合本》和英文 World English Bible。
///
/// 每卷一个文件：assets/bible/NN.json（中文）、assets/bible/en/NN.json（英文）。
/// 内容是 `[[第1节, 第2节…], …]`。经文是静态的，第一次打开某卷之后
/// 就一直留在内存里，翻章不用再读盘；两种语言各缓存一份。
class BibleRepository {
  const BibleRepository._();

  static final Map<String, Future<List<List<String>>>> _cache =
      <String, Future<List<List<String>>>>{};

  static Future<List<List<String>>> loadBook(
    int bookId, {
    bool english = false,
  }) {
    final String key = '${english ? 'en' : 'zh'}:$bookId';
    return _cache.putIfAbsent(key, () async {
      try {
        final String idPart = bookId.toString().padLeft(2, '0');
        final String path = english
            ? 'assets/bible/en/$idPart.json'
            : 'assets/bible/$idPart.json';
        final String raw = await rootBundle.loadString(path);
        final List<dynamic> chapters = jsonDecode(raw) as List<dynamic>;
        return chapters
            .map((dynamic chapter) => (chapter as List<dynamic>).cast<String>())
            .toList(growable: false);
      } catch (_) {
        // 失败不要缓存，下次还能重试。
        _cache.remove(key);
        rethrow;
      }
    });
  }
}
