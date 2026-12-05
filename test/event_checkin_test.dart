import 'package:flutter_test/flutter_test.dart';

import 'package:qingjiaowei/data/models.dart';

void main() {
  test('活动详情能解析签到开关、窗口和本人签到时间', () {
    final ClassEventDetail detail = ClassEventDetail.fromJson(<String, dynamic>{
      'id': 12,
      'title': '周五小组聚餐',
      'kind': 'activity',
      'startsAt': '2026-12-04T11:30:00.000Z',
      'endsAt': '2026-12-04T13:30:00.000Z',
      'checkinEnabled': true,
      'checkinOpen': true,
      'checkinOpensAt': '2026-12-04T11:00:00.000Z',
      'checkinClosesAt': '2026-12-04T13:30:00.000Z',
      'myStatus': 'going',
      'mySignup': <String, dynamic>{
        'id': 88,
        'name': '小明',
        'guests': <String>['小红'],
        'status': 'going',
        'checkedInAt': '2026-12-04T11:42:00.000Z',
      },
    });

    expect(detail.checkinEnabled, isTrue);
    expect(detail.checkinOpen, isTrue);
    expect(detail.checkinOpensAt?.toUtc(), DateTime.utc(2026, 12, 4, 11));
    expect(detail.checkinClosesAt?.toUtc(), DateTime.utc(2026, 12, 4, 13, 30));
    expect(detail.mySignup?.guests, <String>['小红']);
    expect(
      detail.mySignup?.checkedInAt?.toUtc(),
      DateTime.utc(2026, 12, 4, 11, 42),
    );
  });
}
