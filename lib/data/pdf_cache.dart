import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';

/// 讲义 PDF 的本机缓存。
/// 打开一次后存到 App 目录，之后断网也能看；设置页可以整体清除。
class PdfCache {
  PdfCache._();

  static Future<Directory> _dir() async {
    final Directory base = await getApplicationSupportDirectory();
    final Directory dir = Directory(
      '${base.path}${Platform.pathSeparator}pdf_cache',
    );
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  /// 用 URL 生成稳定的短文件名；加长度避免不同 URL 的哈希碰撞。
  static String _name(String url) {
    int hash = 0x811c9dc5;
    for (final int code in url.codeUnits) {
      hash ^= code;
      hash = (hash * 0x01000193) & 0xFFFFFFFF;
    }
    return '${hash.toRadixString(16).padLeft(8, '0')}_${url.length}.pdf';
  }

  static Future<File> _file(String url) async {
    final Directory dir = await _dir();
    return File('${dir.path}${Platform.pathSeparator}${_name(url)}');
  }

  static Future<Uint8List?> read(String url) async {
    try {
      final File file = await _file(url);
      if (!await file.exists()) return null;
      final Uint8List bytes = await file.readAsBytes();
      // 不是 PDF 就当缓存坏了，删掉重新下载
      if (bytes.length < 4 ||
          bytes[0] != 0x25 ||
          bytes[1] != 0x50 ||
          bytes[2] != 0x44 ||
          bytes[3] != 0x46) {
        await file.delete();
        return null;
      }
      return bytes;
    } catch (_) {
      return null;
    }
  }

  static Future<bool> write(String url, Uint8List bytes) async {
    try {
      final File file = await _file(url);
      await file.writeAsBytes(bytes, flush: true);
      return true;
    } catch (_) {
      return false;
    }
  }

  static Future<void> clear() async {
    try {
      final Directory dir = await _dir();
      if (await dir.exists()) await dir.delete(recursive: true);
    } catch (_) {
      // 清不掉也不影响使用
    }
  }
}
