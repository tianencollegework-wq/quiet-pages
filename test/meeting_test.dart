import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qingjiaowei/data/format.dart';
import 'package:qingjiaowei/data/models.dart';

void main() {
  // 这些断言检查中文文案，固定成中文，不受测试机语言影响
  final TestWidgetsFlutterBinding binding =
      TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() => binding.platformDispatcher.localeTestValue = const Locale('zh'));
  tearDownAll(binding.platformDispatcher.clearLocaleTestValue);

  test('后端给的 UTC 时刻按手机所在时区显示', () {
    const String startsAt = '2026-10-31T11:30:00.000Z';
    const String endsAt = '2026-10-31T13:30:00.000Z';
    final MeetingInfo meeting = MeetingInfo.fromJson(<String, dynamic>{
      'id': 1,
      'topic': '腓立比书 第二章',
      'startsAt': startsAt,
      'endsAt': endsAt,
      'mode': 'hybrid',
    });

    // 同一天里同一个时刻，只是按手机时区换算，不再固定成北京时间
    final DateTime localStart = DateTime.parse(startsAt).toLocal();
    final DateTime localEnd = DateTime.parse(endsAt).toLocal();
    final String startClock = clockLabel(localStart);
    final String endClock = clockLabel(localEnd);

    expect(meeting.startsAt!.isUtc, isFalse);
    expect(
      meeting.startsAt!.millisecondsSinceEpoch,
      localStart.millisecondsSinceEpoch,
    );
    expect(meeting.startsAt!.hour, localStart.hour);
    expect(
      dateTimeLabel(meeting.startsAt),
      '${localStart.month} 月 ${localStart.day} 日 $startClock',
    );
    expect(meetingTimeLabel(meeting), endsWith('$startClock - $endClock'));
  });

  test('三种聚会方式：线上、线下、地址和链接取舍', () {
    MeetingInfo parse(String mode, {String? place}) =>
        MeetingInfo.fromJson(<String, dynamic>{
          'id': 1,
          'topic': '聚会',
          'mode': mode,
          'place': place,
          'isOnline': mode != 'offline',
        });

    final MeetingInfo offline = parse('offline', place: '陈姊妹家');
    expect(offline.modeLabel, '线下');
    expect(offline.isOnline, isFalse);
    expect(offline.hasPlace, isTrue);

    final MeetingInfo online = parse('online', place: '陈姊妹家');
    expect(online.modeLabel, '线上');
    expect(online.isOnline, isTrue);
    // 线上聚会不显示线下地址
    expect(online.hasPlace, isFalse);

    final MeetingInfo hybrid = parse('hybrid', place: '陈姊妹家');
    expect(hybrid.modeLabel, '线上线下同步进行');
    expect(hybrid.isOnline, isTrue);
    expect(hybrid.hasPlace, isTrue);
  });

}
