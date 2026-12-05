import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'api.dart';
import 'app_language.dart';
import 'format.dart';
import 'models.dart';
import 'notification_service.dart';
import 'notifications.dart';
import 'session.dart';

/// 把「未来已知的时间」排进系统：聚会开始前 15 分钟、作业截止前 3 小时、
/// 已报名的活动前一晚 20:00（来不及就提前 2 小时）。
///
/// App 不需要常驻后台；排好之后由系统负责到点弹通知。只有在上次打开 App 时
/// 已经存在的聚会/作业/活动才会被排进去，之后新发布的要等下次打开才会补上。
class ReminderScheduler {
  ReminderScheduler._();

  static final ReminderScheduler instance = ReminderScheduler._();

  static const String _idsKey = 'qjw.reminders.ids';
  static const int _meetingBase = 10000000;
  static const int _homeworkBase = 20000000;
  static const int _eventBase = 30000000;
  static const int _repeatWeeks = 8;

  bool _running = false;

  Future<void> sync() async {
    if (_running || !NotificationService.instance.supported) return;
    if (!AppSession.connected) return;
    _running = true;
    try {
      await NotificationPrefs.instance.load();
      final NotificationPrefs prefs = NotificationPrefs.instance;
      final List<int> previous = await _loadIds();

      if (!prefs.enabled ||
          (!prefs.meetingReminder &&
              !prefs.homeworkReminder &&
              !prefs.eventReminder)) {
        for (final int id in previous) {
          await NotificationService.instance.cancel(id);
        }
        await _saveIds(const <int>[]);
        return;
      }

      final DateTime now = DateTime.now();
      final Set<int> desired = <int>{};
      final Set<int> keep = <int>{};

      if (prefs.meetingReminder) {
        try {
          final List<MeetingInfo> meetings = await Api.meetings();
          for (final MeetingInfo meeting in meetings) {
            final DateTime? firstStart = meeting.startsAt;
            if (firstStart == null) continue;
            // 每周重复的聚会一次排几周，避免这周没打开 App 下周就忘了提醒
            final int weeks = meeting.repeatWeekly ? _repeatWeeks : 1;
            for (int week = 0; week < weeks; week += 1) {
              // 按日历加 7 天，跨夏令时时仍然保持当地 19:30，不会变成 18:30
              final DateTime start = DateTime(
                firstStart.year,
                firstStart.month,
                firstStart.day + 7 * week,
                firstStart.hour,
                firstStart.minute,
                firstStart.second,
              );
              final DateTime trigger = start.subtract(
                const Duration(minutes: 15),
              );
              // 已经进入 15 分钟窗口就不再补排，避免每次同步重复弹
              if (!trigger.isAfter(now)) continue;
              final int id = _meetingBase + meeting.id * 100 + week;
              await NotificationService.instance.scheduleReminder(
                id: id,
                title: tr('聚会提醒'),
                body:
                    '${meeting.topic} · ${clockLabel(start)} · ${meeting.modeLabel}',
                when: trigger,
                payload: 'meeting:${meeting.id}',
              );
              desired.add(id);
            }
          }
        } catch (_) {
          // 网络失败时保留之前排好的聚会提醒，不要因为一次刷新把它们清掉
          for (final int id in previous) {
            if (id >= _meetingBase && id < _homeworkBase) keep.add(id);
          }
        }
      }

      if (prefs.homeworkReminder) {
        try {
          final List<HomeworkSummary> homeworks = await Api.homeworks();
          for (final HomeworkSummary homework in homeworks) {
            if (homework.isSubmitted || homework.isGraded) continue;
            final DateTime? due = homework.dueAt;
            if (due == null) continue;
            final DateTime trigger = due.subtract(const Duration(hours: 3));
            if (!trigger.isAfter(now)) continue;
            final int id = _homeworkBase + homework.id;
            await NotificationService.instance.scheduleReminder(
              id: id,
              title: tr('作业截止提醒'),
              body: '${homework.title} · ${dateTimeLabel(due)}',
              when: trigger,
              payload: 'homework:${homework.id}',
            );
            desired.add(id);
          }
        } catch (_) {
          for (final int id in previous) {
            if (id >= _homeworkBase) keep.add(id);
          }
        }
      }

      if (prefs.eventReminder) {
        try {
          final List<ClassEventSummary> events = await Api.events();
          for (final ClassEventSummary event in events) {
            // 只提醒自己真的报上名的活动；候补等转正后的下一次同步
            if (!event.iAmGoing) continue;
            final DateTime? start = event.startsAt;
            if (start == null ||
                event.hasEnded ||
                event.isCancelled ||
                event.isPostponed) {
              continue;
            }
            final DateTime eveningBefore = DateTime(
              start.year,
              start.month,
              start.day - 1,
              20,
            );
            final DateTime trigger = eveningBefore.isAfter(now)
                ? eveningBefore
                : start.subtract(const Duration(hours: 2));
            if (!trigger.isAfter(now)) continue;
            final int id = _eventBase + event.id;
            final String place = event.place?.trim() ?? '';
            await NotificationService.instance.scheduleReminder(
              id: id,
              title: tr('活动提醒'),
              body: <String>[
                event.title,
                dateTimeLabel(start),
                if (place.isNotEmpty) place,
                // 提醒里直接指出票在哪，当天不用再去翻活动详情
                tr('入场券在首页', 'Ticket on Home'),
              ].join(' · '),
              when: trigger,
              payload: 'event:${event.id}',
            );
            desired.add(id);
          }
        } catch (_) {
          // 网络失败时保留之前排好的活动提醒
          for (final int id in previous) {
            if (id >= _eventBase) keep.add(id);
          }
        }
      }

      // 只取消这次不再需要的；已经弹过的通知不会被顺手清掉
      for (final int id in previous) {
        if (!desired.contains(id) && !keep.contains(id)) {
          await NotificationService.instance.cancel(id);
        }
      }
      await _saveIds(<int>{...desired, ...keep});
    } finally {
      _running = false;
    }
  }

  Future<void> reset() async {
    final List<int> previous = await _loadIds();
    for (final int id in previous) {
      await NotificationService.instance.cancel(id);
    }
    await _saveIds(const <int>[]);
  }

  Future<List<int>> _loadIds() async {
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      final String? raw = prefs.getString(_idsKey);
      if (raw == null || raw.isEmpty) return const <int>[];
      final dynamic decoded = jsonDecode(raw);
      if (decoded is! List) return const <int>[];
      return decoded
          .whereType<num>()
          .map((num value) => value.toInt())
          .toList(growable: false);
    } catch (_) {
      return const <int>[];
    }
  }

  Future<void> _saveIds(Iterable<int> ids) async {
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      await prefs.setString(_idsKey, jsonEncode(ids.toSet().toList()));
    } catch (_) {
      // 记不住也只是下次同步时重新排
    }
  }
}
