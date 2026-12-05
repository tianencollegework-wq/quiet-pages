import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app_language.dart';

/// 通知类型。wire 是后端 `/api/updates` 里的 kind。
enum AppNotificationKind {
  announcement('announcement'),
  notice('notice'),
  quiz('quiz'),
  homework('homework'),
  episode('episode'),
  eventUpdate('event_update');

  const AppNotificationKind(this.wire);

  final String wire;

  static AppNotificationKind? tryParse(Object? value) {
    for (final AppNotificationKind kind in values) {
      if (kind.wire == value) return kind;
    }
    return null;
  }

  String get label {
    switch (this) {
      case AppNotificationKind.announcement:
        return tr('公告');
      case AppNotificationKind.notice:
        return tr('课堂通知');
      case AppNotificationKind.quiz:
        return tr('新测验');
      case AppNotificationKind.homework:
        return tr('新作业');
      case AppNotificationKind.episode:
        return tr('新单集');
      case AppNotificationKind.eventUpdate:
        return tr('活动通知');
    }
  }
}

String? _text(dynamic value) {
  if (value is! String) return null;
  final String text = value.trim();
  return text.isEmpty ? null : text;
}

int _int(dynamic value) {
  if (value is int) return value;
  return int.tryParse('$value') ?? 0;
}

DateTime? _date(dynamic value) {
  if (value is! String || value.isEmpty) return null;
  return DateTime.tryParse(value)?.toLocal();
}

/// 后端更新流里的一条内容。
class AppUpdateItem {
  const AppUpdateItem({
    required this.kind,
    required this.id,
    required this.title,
    this.body = '',
    this.subtitle,
    this.coverUrl,
    this.publishedAt,
    this.dueAt,
  });

  factory AppUpdateItem.fromJson(Map<String, dynamic> json) {
    final AppNotificationKind? kind = AppNotificationKind.tryParse(
      json['kind'],
    );
    if (kind == null) {
      throw const FormatException('unknown notification kind');
    }
    return AppUpdateItem(
      kind: kind,
      id: _int(json['id']),
      title: _text(json['title']) ?? kind.label,
      body: _text(json['body']) ?? '',
      subtitle: _text(json['subtitle']),
      coverUrl: _text(json['coverUrl']),
      publishedAt: _date(json['publishedAt']),
      dueAt: _date(json['dueAt']),
    );
  }

  final AppNotificationKind kind;
  final int id;
  final String title;
  final String body;
  final String? subtitle;
  final String? coverUrl;
  final DateTime? publishedAt;
  final DateTime? dueAt;

  String get key => '${kind.wire}:$id';
}

/// 系统通知和本地通知中心里的一条。没有账号，已读/未读只记在这台手机上。
class AppNotification {
  const AppNotification({
    required this.kind,
    required this.id,
    required this.title,
    this.body = '',
    this.subtitle,
    this.coverUrl,
    this.publishedAt,
    this.read = false,
  });

  factory AppNotification.fromUpdate(AppUpdateItem item) => AppNotification(
    kind: item.kind,
    id: item.id,
    title: item.title,
    body: item.body,
    subtitle: item.subtitle,
    coverUrl: item.coverUrl,
    publishedAt: item.publishedAt,
  );

  factory AppNotification.fromJson(Map<String, dynamic> json) {
    final AppNotificationKind? kind = AppNotificationKind.tryParse(
      json['kind'],
    );
    if (kind == null) {
      throw const FormatException('unknown notification kind');
    }
    return AppNotification(
      kind: kind,
      id: _int(json['id']),
      title: _text(json['title']) ?? kind.label,
      body: _text(json['body']) ?? '',
      subtitle: _text(json['subtitle']),
      coverUrl: _text(json['coverUrl']),
      publishedAt: _date(json['publishedAt']),
      read: json['read'] == true,
    );
  }

  final AppNotificationKind kind;
  final int id;
  final String title;
  final String body;
  final String? subtitle;
  final String? coverUrl;
  final DateTime? publishedAt;
  final bool read;

  String get key => '${kind.wire}:$id';

  /// 系统通知点开后回到哪一页，例如 meeting:12
  String get payload => key;

  /// 系统通知 ID：同一内容覆盖同一条，不同内容互不覆盖。
  int get notificationId => 100000000 + kind.index * 10000000 + id;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'kind': kind.wire,
    'id': id,
    'title': title,
    'body': body,
    'subtitle': subtitle,
    'coverUrl': coverUrl,
    'publishedAt': publishedAt?.toIso8601String(),
    'read': read,
  };

  AppNotification copyWith({bool? read}) => AppNotification(
    kind: kind,
    id: id,
    title: title,
    body: body,
    subtitle: subtitle,
    coverUrl: coverUrl,
    publishedAt: publishedAt,
    read: read ?? this.read,
  );
}

/// 通知中心：最近 100 条，已读状态和「见过哪些」都存在本机。
class NotificationStore extends ChangeNotifier {
  NotificationStore._();

  static final NotificationStore instance = NotificationStore._();

  static const String _itemsKey = 'qjw.notifications.items';
  static const String _seenKey = 'qjw.notifications.seen';
  static const String _initializedKey = 'qjw.notifications.initialized';
  static const int _maxItems = 100;
  static const int _maxSeen = 600;

  final List<AppNotification> _items = <AppNotification>[];
  final List<String> _seen = <String>[];
  final Set<String> _seenSet = <String>{};
  bool _initialized = false;
  Future<void>? _loadFuture;

  List<AppNotification> get items => List<AppNotification>.unmodifiable(_items);

  int get unreadCount =>
      _items.where((AppNotification item) => !item.read).length;

  Future<void> load() => _loadFuture ??= _load();

  Future<void> _load() async {
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      _initialized = prefs.getBool(_initializedKey) ?? false;

      final String? itemsRaw = prefs.getString(_itemsKey);
      if (itemsRaw != null) {
        final dynamic decoded = jsonDecode(itemsRaw);
        if (decoded is List) {
          for (final dynamic item in decoded) {
            if (item is! Map) continue;
            try {
              _items.add(
                AppNotification.fromJson(
                  item.map(
                    (dynamic key, dynamic value) =>
                        MapEntry<String, dynamic>('$key', value),
                  ),
                ),
              );
            } catch (_) {
              // 单条坏了就跳过，别让整个通知中心打不开
            }
          }
        }
      }

      final String? seenRaw = prefs.getString(_seenKey);
      if (seenRaw != null) {
        final dynamic decoded = jsonDecode(seenRaw);
        if (decoded is List) {
          for (final dynamic key in decoded) {
            if (key is String && _seenSet.add(key)) _seen.add(key);
          }
        }
      }
      if (_seenSet.isEmpty) {
        for (final AppNotification item in _items) {
          _markSeen(item.key);
        }
      }
    } catch (_) {
      // 本地存储不可用时按空通知中心处理
    }
    notifyListeners();
  }

  /// 把后端更新流跟本地记录比对。
  ///
  /// [add] 返回 false 的类型会被标成「已见过」但不进通知中心，用户关掉某类通知
  /// 之后不会在重新打开时被旧内容刷屏。
  Future<List<AppNotification>> ingest(
    List<AppUpdateItem> updates, {
    required bool Function(AppUpdateItem item) add,
  }) async {
    await load();

    // 第一次拿到更新流：把现有内容当作基线，不把历史内容全部弹出来
    if (!_initialized) {
      for (final AppUpdateItem item in updates) {
        _markSeen(item.key);
      }
      _initialized = true;
      await _save();
      return const <AppNotification>[];
    }

    final List<AppUpdateItem> ordered = <AppUpdateItem>[...updates]
      ..sort(
        (AppUpdateItem a, AppUpdateItem b) =>
            (a.publishedAt ?? DateTime.fromMillisecondsSinceEpoch(0)).compareTo(
              b.publishedAt ?? DateTime.fromMillisecondsSinceEpoch(0),
            ),
      );

    final List<AppNotification> added = <AppNotification>[];
    for (final AppUpdateItem item in ordered) {
      if (_seenSet.contains(item.key)) continue;
      _markSeen(item.key);
      if (!add(item)) continue;
      final AppNotification notification = AppNotification.fromUpdate(item);
      _items.insert(0, notification);
      added.add(notification);
    }

    if (added.isEmpty) return added;
    if (_items.length > _maxItems) {
      _items.removeRange(_maxItems, _items.length);
    }
    await _save();
    notifyListeners();
    return added;
  }

  Future<void> markRead(String key) async {
    final int index = _items.indexWhere(
      (AppNotification item) => item.key == key,
    );
    if (index < 0 || _items[index].read) return;
    _items[index] = _items[index].copyWith(read: true);
    notifyListeners();
    await _save();
  }

  Future<void> markAllRead() async {
    if (unreadCount == 0) return;
    for (int i = 0; i < _items.length; i += 1) {
      if (!_items[i].read) _items[i] = _items[i].copyWith(read: true);
    }
    notifyListeners();
    await _save();
  }

  /// 清空列表，但保留「见过」记录，避免下次轮询又把旧内容加回来。
  Future<void> clear() async {
    await load();
    if (_items.isEmpty) return;
    _items.clear();
    notifyListeners();
    await _save();
  }

  /// 退出小组时一起清掉。
  Future<void> reset() async {
    _items.clear();
    _seen.clear();
    _seenSet.clear();
    _initialized = false;
    _loadFuture = null;
    notifyListeners();
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      await prefs.remove(_itemsKey);
      await prefs.remove(_seenKey);
      await prefs.remove(_initializedKey);
    } catch (_) {
      // 本地存储不可用也不影响退出
    }
  }

  void _markSeen(String key) {
    if (!_seenSet.add(key)) return;
    _seen.add(key);
    if (_seen.length <= _maxSeen) return;
    final String removed = _seen.removeAt(0);
    _seenSet.remove(removed);
  }

  Future<void> _save() async {
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _itemsKey,
        jsonEncode(
          _items.map((AppNotification item) => item.toJson()).toList(),
        ),
      );
      await prefs.setString(_seenKey, jsonEncode(_seen));
      await prefs.setBool(_initializedKey, _initialized);
    } catch (_) {
      // 存不下不影响这次通知
    }
  }
}

/// 通知开关。默认全开，内容通知晚上 22:00–08:00 不打扰；
/// 聚会和作业截止提醒不受免打扰影响。
class NotificationPrefs extends ChangeNotifier {
  NotificationPrefs._();

  static final NotificationPrefs instance = NotificationPrefs._();

  static const String _enabledKey = 'qjw.notify.enabled';
  static const String _announcementKey = 'qjw.notify.announcement';
  static const String _noticeKey = 'qjw.notify.notice';
  static const String _quizKey = 'qjw.notify.quiz';
  static const String _homeworkKey = 'qjw.notify.homework';
  static const String _episodeKey = 'qjw.notify.episode';
  static const String _eventUpdateKey = 'qjw.notify.event_update';
  static const String _meetingReminderKey = 'qjw.notify.meeting';
  static const String _homeworkReminderKey = 'qjw.notify.homework.reminder';
  static const String _eventReminderKey = 'qjw.notify.event.reminder';
  static const String _quietEnabledKey = 'qjw.notify.quiet';
  static const String _quietStartKey = 'qjw.notify.quiet.start';
  static const String _quietEndKey = 'qjw.notify.quiet.end';

  bool _enabled = true;
  bool _announcement = true;
  bool _notice = true;
  bool _quiz = true;
  bool _homework = true;
  bool _episode = true;
  bool _eventUpdate = true;
  bool _meetingReminder = true;
  bool _homeworkReminder = true;
  bool _eventReminder = true;
  bool _quietEnabled = true;
  int _quietStart = 22 * 60;
  int _quietEnd = 8 * 60;
  Future<void>? _loadFuture;

  bool get enabled => _enabled;
  bool get announcement => _announcement;
  bool get notice => _notice;
  bool get quiz => _quiz;
  bool get homework => _homework;
  bool get episode => _episode;
  bool get eventUpdate => _eventUpdate;
  bool get meetingReminder => _meetingReminder;
  bool get homeworkReminder => _homeworkReminder;
  bool get eventReminder => _eventReminder;
  bool get quietEnabled => _quietEnabled;
  int get quietStartMinutes => _quietStart;
  int get quietEndMinutes => _quietEnd;

  Future<void> load() => _loadFuture ??= _load();

  Future<void> _load() async {
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      _enabled = prefs.getBool(_enabledKey) ?? true;
      _announcement = prefs.getBool(_announcementKey) ?? true;
      _notice = prefs.getBool(_noticeKey) ?? true;
      _quiz = prefs.getBool(_quizKey) ?? true;
      _homework = prefs.getBool(_homeworkKey) ?? true;
      _episode = prefs.getBool(_episodeKey) ?? true;
      _eventUpdate = prefs.getBool(_eventUpdateKey) ?? true;
      _meetingReminder = prefs.getBool(_meetingReminderKey) ?? true;
      _homeworkReminder = prefs.getBool(_homeworkReminderKey) ?? true;
      _eventReminder = prefs.getBool(_eventReminderKey) ?? true;
      _quietEnabled = prefs.getBool(_quietEnabledKey) ?? true;
      _quietStart = prefs.getInt(_quietStartKey) ?? _quietStart;
      _quietEnd = prefs.getInt(_quietEndKey) ?? _quietEnd;
    } catch (_) {
      // 读不到就用默认值
    }
    notifyListeners();
  }

  bool typeEnabled(AppNotificationKind kind) {
    switch (kind) {
      case AppNotificationKind.announcement:
        return _announcement;
      case AppNotificationKind.notice:
        return _notice;
      case AppNotificationKind.quiz:
        return _quiz;
      case AppNotificationKind.homework:
        return _homework;
      case AppNotificationKind.episode:
        return _episode;
      case AppNotificationKind.eventUpdate:
        return _eventUpdate;
    }
  }

  /// 这条内容现在要不要弹系统通知。关掉的类型不会进通知中心；
  /// 免打扰只影响系统通知，内容仍会留在通知中心。
  bool shouldAlert(AppNotificationKind kind) {
    if (!_enabled || !typeEnabled(kind)) return false;
    if (!_quietEnabled) return true;
    return !isQuietNow();
  }

  bool isQuietNow([DateTime? now]) {
    if (!_quietEnabled) return false;
    final DateTime local = (now ?? DateTime.now()).toLocal();
    final int minutes = local.hour * 60 + local.minute;
    if (_quietStart == _quietEnd) return false;
    if (_quietStart < _quietEnd) {
      return minutes >= _quietStart && minutes < _quietEnd;
    }
    return minutes >= _quietStart || minutes < _quietEnd;
  }

  Future<void> setEnabled(bool value) async {
    if (_enabled == value) return;
    _enabled = value;
    notifyListeners();
    await _write(_enabledKey, value);
  }

  Future<void> setTypeEnabled(AppNotificationKind kind, bool value) async {
    switch (kind) {
      case AppNotificationKind.announcement:
        _announcement = value;
        await _write(_announcementKey, value);
        break;
      case AppNotificationKind.notice:
        _notice = value;
        await _write(_noticeKey, value);
        break;
      case AppNotificationKind.quiz:
        _quiz = value;
        await _write(_quizKey, value);
        break;
      case AppNotificationKind.homework:
        _homework = value;
        await _write(_homeworkKey, value);
        break;
      case AppNotificationKind.episode:
        _episode = value;
        await _write(_episodeKey, value);
        break;
      case AppNotificationKind.eventUpdate:
        _eventUpdate = value;
        await _write(_eventUpdateKey, value);
        break;
    }
    notifyListeners();
  }

  Future<void> setMeetingReminder(bool value) async {
    if (_meetingReminder == value) return;
    _meetingReminder = value;
    notifyListeners();
    await _write(_meetingReminderKey, value);
  }

  Future<void> setHomeworkReminder(bool value) async {
    if (_homeworkReminder == value) return;
    _homeworkReminder = value;
    notifyListeners();
    await _write(_homeworkReminderKey, value);
  }

  Future<void> setEventReminder(bool value) async {
    if (_eventReminder == value) return;
    _eventReminder = value;
    notifyListeners();
    await _write(_eventReminderKey, value);
  }

  Future<void> setQuietEnabled(bool value) async {
    if (_quietEnabled == value) return;
    _quietEnabled = value;
    notifyListeners();
    await _write(_quietEnabledKey, value);
  }

  Future<void> setQuietRange({int? start, int? end}) async {
    if (start != null) _quietStart = start.clamp(0, 23 * 60 + 59);
    if (end != null) _quietEnd = end.clamp(0, 23 * 60 + 59);
    notifyListeners();
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      await prefs.setInt(_quietStartKey, _quietStart);
      await prefs.setInt(_quietEndKey, _quietEnd);
    } catch (_) {
      // 记不住也不影响这次设置
    }
  }

  Future<void> reset() async {
    _enabled = true;
    _announcement = true;
    _notice = true;
    _quiz = true;
    _homework = true;
    _episode = true;
    _eventUpdate = true;
    _meetingReminder = true;
    _homeworkReminder = true;
    _quietEnabled = true;
    _quietStart = 22 * 60;
    _quietEnd = 8 * 60;
    _loadFuture = null;
    notifyListeners();
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      await prefs.remove(_enabledKey);
      await prefs.remove(_announcementKey);
      await prefs.remove(_noticeKey);
      await prefs.remove(_quizKey);
      await prefs.remove(_homeworkKey);
      await prefs.remove(_episodeKey);
      await prefs.remove(_eventUpdateKey);
      await prefs.remove(_meetingReminderKey);
      await prefs.remove(_homeworkReminderKey);
      await prefs.remove(_quietEnabledKey);
      await prefs.remove(_quietStartKey);
      await prefs.remove(_quietEndKey);
    } catch (_) {
      // 本地存储不可用也不影响退出
    }
  }

  Future<void> _write(String key, bool value) async {
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      await prefs.setBool(key, value);
    } catch (_) {
      // 记不住也不影响这次切换
    }
  }
}
