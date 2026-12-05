// 通知的本地记录、去重和免打扰时段（不涉及系统通知插件）。

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:qingjiaowei/data/notifications.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await NotificationStore.instance.reset();
    await NotificationPrefs.instance.reset();
  });

  test('第一次拿到更新流只做基线，不把历史内容弹出来', () async {
    final DateTime now = DateTime(2026, 11, 1, 12);
    final AppUpdateItem old = AppUpdateItem(
      kind: AppNotificationKind.announcement,
      id: 1,
      title: '旧公告',
      publishedAt: now.subtract(const Duration(days: 3)),
    );
    final AppUpdateItem oldQuiz = AppUpdateItem(
      kind: AppNotificationKind.quiz,
      id: 1,
      title: '旧测验',
      publishedAt: now.subtract(const Duration(days: 2)),
    );

    final List<AppNotification> added = await NotificationStore.instance.ingest(
      <AppUpdateItem>[oldQuiz, old],
      add: (AppUpdateItem _) => true,
    );

    expect(added, isEmpty);
    expect(NotificationStore.instance.items, isEmpty);
  });

  test('之后的新内容只加一次，并按发布时间从新到旧排', () async {
    final DateTime now = DateTime(2026, 11, 1, 12);
    final AppUpdateItem base = AppUpdateItem(
      kind: AppNotificationKind.announcement,
      id: 1,
      title: '基线',
      publishedAt: now.subtract(const Duration(days: 5)),
    );
    await NotificationStore.instance.ingest(<AppUpdateItem>[
      base,
    ], add: (AppUpdateItem _) => true);

    final AppUpdateItem quiz = AppUpdateItem(
      kind: AppNotificationKind.quiz,
      id: 7,
      title: '新测验',
      body: '主日查经',
      publishedAt: now.subtract(const Duration(minutes: 10)),
    );
    final AppUpdateItem homework = AppUpdateItem(
      kind: AppNotificationKind.homework,
      id: 9,
      title: '新作业',
      publishedAt: now.subtract(const Duration(minutes: 5)),
    );

    final List<AppNotification> added = await NotificationStore.instance.ingest(
      <AppUpdateItem>[quiz, homework],
      add: (AppUpdateItem _) => true,
    );

    expect(added, hasLength(2));
    expect(
      NotificationStore.instance.items
          .map((AppNotification item) => item.title)
          .toList(),
      <String>['新作业', '新测验'],
    );
    expect(NotificationStore.instance.unreadCount, 2);

    final List<AppNotification> repeated = await NotificationStore.instance
        .ingest(<AppUpdateItem>[
          quiz,
          homework,
        ], add: (AppUpdateItem _) => true);
    expect(repeated, isEmpty);
    expect(NotificationStore.instance.items, hasLength(2));
  });

  test('关掉的类型会被记成已见过，重新打开也不会补弹旧内容', () async {
    final DateTime now = DateTime(2026, 11, 1, 12);
    await NotificationStore.instance.ingest(<AppUpdateItem>[
      AppUpdateItem(
        kind: AppNotificationKind.announcement,
        id: 1,
        title: '基线',
        publishedAt: now.subtract(const Duration(days: 1)),
      ),
    ], add: (AppUpdateItem _) => true);

    final AppUpdateItem quiz = AppUpdateItem(
      kind: AppNotificationKind.quiz,
      id: 3,
      title: '关掉时发布的测验',
      publishedAt: now,
    );
    final List<AppNotification> skipped = await NotificationStore.instance
        .ingest(<AppUpdateItem>[quiz], add: (AppUpdateItem _) => false);
    expect(skipped, isEmpty);
    expect(NotificationStore.instance.items, isEmpty);

    final List<AppNotification> later = await NotificationStore.instance.ingest(
      <AppUpdateItem>[quiz],
      add: (AppUpdateItem _) => true,
    );
    expect(later, isEmpty);
  });

  test('免打扰时段跨午夜算对，提醒不受影响', () async {
    final NotificationPrefs prefs = NotificationPrefs.instance;
    await prefs.setQuietRange(start: 22 * 60, end: 8 * 60);

    expect(prefs.isQuietNow(DateTime(2026, 11, 1, 21, 59)), isFalse);
    expect(prefs.isQuietNow(DateTime(2026, 11, 1, 22)), isTrue);
    expect(prefs.isQuietNow(DateTime(2026, 11, 1, 23, 30)), isTrue);
    expect(prefs.isQuietNow(DateTime(2026, 11, 1, 7, 59)), isTrue);
    expect(prefs.isQuietNow(DateTime(2026, 11, 1, 8)), isFalse);
    expect(prefs.isQuietNow(DateTime(2026, 11, 1, 12)), isFalse);

    // 关掉免打扰后，同一个时刻就不算安静时段了
    await prefs.setQuietEnabled(false);
    expect(prefs.isQuietNow(DateTime(2026, 11, 1, 23, 30)), isFalse);
    expect(prefs.typeEnabled(AppNotificationKind.announcement), isTrue);
  });

  test('系统通知 ID 对同一内容稳定，不同内容不冲突', () {
    AppNotification item(AppNotificationKind kind, int id) =>
        AppNotification(kind: kind, id: id, title: '测试');

    expect(
      item(AppNotificationKind.announcement, 7).notificationId,
      item(AppNotificationKind.announcement, 7).notificationId,
    );
    expect(
      item(AppNotificationKind.announcement, 7).notificationId,
      isNot(item(AppNotificationKind.quiz, 7).notificationId),
    );
  });
}
