import 'app_language.dart';
import 'models.dart';

/// 时间显示统一走这里。
/// 接口给的是绝对时刻，模型里已经转成手机所在时区；这里只负责排版。
/// 后台只填北京时间，美国用户看到的就是当地的日期和几点。

const List<String> _weekdays = <String>[
  '周一',
  '周二',
  '周三',
  '周四',
  '周五',
  '周六',
  '周日',
];

const List<String> _weekdaysEn = <String>[
  'Mon',
  'Tue',
  'Wed',
  'Thu',
  'Fri',
  'Sat',
  'Sun',
];

const List<String> _monthsEn = <String>[
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

String _two(int value) => value.toString().padLeft(2, '0');

/// 现在（手机本地时区）。
DateTime localNow() => DateTime.now();

/// 19:30
String clockLabel(DateTime time) => '${_two(time.hour)}:${_two(time.minute)}';

/// 周一 / Mon
String weekdayLabel(DateTime time) =>
    isEnglish ? _weekdaysEn[time.weekday - 1] : _weekdays[time.weekday - 1];

/// 10 月 27 日 / Oct 27
String dateLabel(DateTime? time) {
  if (time == null) return tr('时间待定');
  if (isEnglish) return '${_monthsEn[time.month - 1]} ${time.day}';
  return '${time.month} 月 ${time.day} 日';
}

/// 10 月 27 日 19:30 / Oct 27 19:30
String dateTimeLabel(DateTime? time) {
  if (time == null) return tr('时间待定');
  return '${dateLabel(time)} ${clockLabel(time)}';
}

/// 2027 年 7 月 17 日 / Jul 17, 2027
String fullDateLabel(DateTime? time) {
  if (time == null) return tr('时间待定');
  if (isEnglish) {
    return '${_monthsEn[time.month - 1]} ${time.day}, ${time.year}';
  }
  return '${time.year} 年 ${time.month} 月 ${time.day} 日';
}

/// 2027 年 7 月 17 日 09:30 / Jul 17, 2027 09:30
String fullDateTimeLabel(DateTime? time) {
  if (time == null) return tr('时间待定');
  return '${fullDateLabel(time)} ${clockLabel(time)}';
}

/// 活动时间：12 月 28 日 19:00 - 21:00（同一天只显示结束时刻）
String eventTimeLabel(DateTime? start, DateTime? end) {
  if (start == null) return tr('时间待定');
  final String startText = fullDateTimeLabel(start);
  if (end == null) return startText;
  if (end.year == start.year &&
      end.month == start.month &&
      end.day == start.day) {
    return '$startText - ${clockLabel(end)}';
  }
  return '$startText - ${fullDateTimeLabel(end)}';
}

/// 今天 19:30 / 明天 19:30 / 周五 19:30 / 10 月 30 日 19:30
String dayLabel(DateTime? time) {
  if (time == null) return tr('时间待定');
  final DateTime now = localNow();
  final int days = DateTime(
    time.year,
    time.month,
    time.day,
  ).difference(DateTime(now.year, now.month, now.day)).inDays;
  if (days == 0) {
    return isEnglish ? 'Today ${clockLabel(time)}' : '今天 ${clockLabel(time)}';
  }
  if (days == 1) {
    return isEnglish
        ? 'Tomorrow ${clockLabel(time)}'
        : '明天 ${clockLabel(time)}';
  }
  if (days > 1 && days < 7) return '${weekdayLabel(time)} ${clockLabel(time)}';
  return dateTimeLabel(time);
}

/// 聚会时间：周五 19:30 - 21:00（同一天才显示结束时间）
String meetingTimeLabel(MeetingInfo meeting) {
  final DateTime? start = meeting.startsAt;
  if (start == null) return tr('时间待定');
  final DateTime? end = meeting.endsAt;
  if (end != null &&
      end.year == start.year &&
      end.month == start.month &&
      end.day == start.day) {
    return '${dayLabel(start)} - ${clockLabel(end)}';
  }
  return dayLabel(start);
}

/// 活动 / 通知详情里显示的关联聚会时间。
String relatedMeetingTimeLabel(RelatedMeeting meeting) {
  final DateTime? start = meeting.startsAt;
  if (start == null) return tr('时间待定');
  final DateTime? end = meeting.endsAt;
  if (end != null &&
      end.year == start.year &&
      end.month == start.month &&
      end.day == start.day) {
    return '${dayLabel(start)} - ${clockLabel(end)}';
  }
  return dayLabel(start);
}

/// 2 小时前 / 昨天 / 10 月 20 日
String relativeLabel(DateTime? time) {
  if (time == null) return '';
  final Duration diff = localNow().difference(time);
  if (diff.inMinutes < 1) return tr('刚刚');
  if (diff.inMinutes < 60) {
    return tr('${diff.inMinutes} 分钟前', '${diff.inMinutes} min ago');
  }
  if (diff.inHours < 24) {
    return tr('${diff.inHours} 小时前', '${diff.inHours} hr ago');
  }
  final DateTime now = localNow();
  final int days = DateTime(
    now.year,
    now.month,
    now.day,
  ).difference(DateTime(time.year, time.month, time.day)).inDays;
  if (days == 1) return tr('昨天');
  if (days == 2) return tr('前天');
  if (days < 7) return tr('$days 天前', '$days days ago');
  return dateLabel(time);
}
