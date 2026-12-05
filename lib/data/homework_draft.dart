import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// 作业草稿只存在这台手机上：没提交之前组织者看不到。
/// 发回修正后重新编辑的草稿也用这里，重新提交成功再清掉。
class HomeworkDraft {
  const HomeworkDraft({
    required this.homeworkId,
    required this.submissionId,
    required this.name,
    required this.answers,
    required this.savedAt,
  });

  final int homeworkId;

  /// 0 表示还没提交过；发回修正后是组织者发回的那份提交 id
  final int submissionId;
  final String name;
  final Map<int, String> answers;
  final DateTime savedAt;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'homeworkId': homeworkId,
    'submissionId': submissionId,
    'name': name,
    'answers': answers.map(
      (int key, String value) => MapEntry<String, String>('$key', value),
    ),
    'savedAt': savedAt.toIso8601String(),
  };

  factory HomeworkDraft.fromJson(Map<String, dynamic> json) {
    final Map<int, String> answers = <int, String>{};
    final Object? raw = json['answers'];
    if (raw is Map) {
      raw.forEach((Object? key, Object? value) {
        final int? id = int.tryParse('$key');
        if (id != null && value is String) answers[id] = value;
      });
    }
    return HomeworkDraft(
      homeworkId: _int(json['homeworkId']),
      submissionId: _int(json['submissionId']),
      name: json['name'] is String ? json['name'] as String : '',
      answers: answers,
      savedAt:
          DateTime.tryParse(json['savedAt'] is String ? json['savedAt'] as String : '') ??
          DateTime.fromMillisecondsSinceEpoch(0),
    );
  }

  static int _int(Object? value) {
    if (value is int) return value;
    return int.tryParse('$value') ?? 0;
  }
}

class HomeworkDraftStore {
  HomeworkDraftStore._();

  static const String _prefix = 'homework.draft.1.';
  static SharedPreferences? _prefs;
  static bool _opened = false;

  static Future<SharedPreferences?> _store() async {
    if (_opened) return _prefs;
    _opened = true;
    try {
      _prefs = await SharedPreferences.getInstance();
    } catch (_) {
      _prefs = null;
    }
    return _prefs;
  }

  static Future<HomeworkDraft?> read(int homeworkId) async {
    final SharedPreferences? prefs = await _store();
    if (prefs == null) return null;
    try {
      final String? raw = prefs.getString('$_prefix$homeworkId');
      if (raw == null) return null;
      final Object? decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      return HomeworkDraft.fromJson(
        decoded.map(
          (Object? key, Object? value) =>
              MapEntry<String, dynamic>('$key', value),
        ),
      );
    } catch (_) {
      return null;
    }
  }

  static Future<void> write(HomeworkDraft draft) async {
    final SharedPreferences? prefs = await _store();
    if (prefs == null) return;
    try {
      await prefs.setString(
        '$_prefix${draft.homeworkId}',
        jsonEncode(draft.toJson()),
      );
    } catch (_) {
      // 草稿存不上不影响继续写；提交前别丢得太离谱就行
    }
  }

  static Future<void> clear(int homeworkId) async {
    final SharedPreferences? prefs = await _store();
    if (prefs == null) return;
    try {
      await prefs.remove('$_prefix$homeworkId');
    } catch (_) {
      // 清不掉也不影响提交
    }
  }
}
