import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 上次读到哪一卷哪一章。
class BiblePlace {
  const BiblePlace({required this.bookId, required this.chapter});

  final int bookId;
  final int chapter;
}

/// 圣经页的本地状态：上次阅读位置、字号。
/// 只存在这台设备上，不上传后台。
class BiblePrefs {
  const BiblePrefs._();

  /// 设置页清掉记录、或读到新章节时通知圣经页刷新「继续读经」卡片。
  static final ValueNotifier<int> revision = ValueNotifier<int>(0);

  static const double defaultFontSize = 17;
  static const double minFontSize = 14;
  static const double maxFontSize = 24;

  static const String _bookKey = 'bible.last.book';
  static const String _chapterKey = 'bible.last.chapter';
  static const String _fontKey = 'bible.font.size';

  static Future<BiblePlace?> lastRead() async {
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      final int? book = prefs.getInt(_bookKey);
      final int? chapter = prefs.getInt(_chapterKey);
      if (book == null || chapter == null || chapter < 1) return null;
      return BiblePlace(bookId: book, chapter: chapter);
    } catch (_) {
      return null;
    }
  }

  static Future<void> saveLastRead(int bookId, int chapter) async {
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      await prefs.setInt(_bookKey, bookId);
      await prefs.setInt(_chapterKey, chapter);
      revision.value += 1;
    } catch (_) {
      // 记不住位置不影响读经，忽略。
    }
  }

  static Future<double> fontSize() async {
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      final double? size = prefs.getDouble(_fontKey);
      if (size == null) return defaultFontSize;
      return size.clamp(minFontSize, maxFontSize).toDouble();
    } catch (_) {
      return defaultFontSize;
    }
  }

  static Future<void> saveFontSize(double size) async {
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      await prefs.setDouble(_fontKey, size);
    } catch (_) {
      // 同上，忽略。
    }
  }

  /// 设置页的「清除阅读记录」：位置和字号都回到默认。
  static Future<void> clearAll() async {
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      await prefs.remove(_bookKey);
      await prefs.remove(_chapterKey);
      await prefs.remove(_fontKey);
      revision.value += 1;
    } catch (_) {
      // 本地存储不可用时也不阻断界面。
    }
  }
}
