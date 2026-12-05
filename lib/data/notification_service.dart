import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import 'app_language.dart';
import 'notification_router.dart';

/// 本地通知：聚会开始、作业截止这些「已知的未来时间」提前交给系统，
/// App 关掉之后系统也会在到点时弹出来；App 在线发现的新内容也走系统通知。
class NotificationService {
  NotificationService._();

  static final NotificationService instance = NotificationService._();

  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();

  bool _initialized = false;

  bool get supported =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  Future<void> init() async {
    if (_initialized || !supported) return;
    _initialized = true;

    tzdata.initializeTimeZones();

    const AndroidInitializationSettings android = AndroidInitializationSettings(
      'ic_notification',
    );
    const DarwinInitializationSettings ios = DarwinInitializationSettings(
      // 权限等到用户真正打开通知设置时再申请，启动时不吓人
      requestAlertPermission: false,
      requestBadgePermission: false,
      requestSoundPermission: false,
    );
    const InitializationSettings settings = InitializationSettings(
      android: android,
      iOS: ios,
    );

    try {
      await _plugin.initialize(
        settings: settings,
        onDidReceiveNotificationResponse: (NotificationResponse response) {
          NotificationRouter.instance.setPending(response.payload);
        },
      );
      final NotificationAppLaunchDetails? launch = await _plugin
          .getNotificationAppLaunchDetails();
      if (launch?.didNotificationLaunchApp == true) {
        NotificationRouter.instance.setPending(
          launch?.notificationResponse?.payload,
        );
      }
    } catch (_) {
      _initialized = false;
    }
  }

  /// 系统现在到底允不允许弹通知。用于设置页提示，不主动打扰用户。
  Future<bool> isPermissionGranted() async {
    if (!supported) return false;
    await init();
    try {
      if (defaultTargetPlatform == TargetPlatform.android) {
        return await _plugin
                .resolvePlatformSpecificImplementation<
                  AndroidFlutterLocalNotificationsPlugin
                >()
                ?.areNotificationsEnabled() ??
            false;
      }
      final NotificationsEnabledOptions? options = await _plugin
          .resolvePlatformSpecificImplementation<
            IOSFlutterLocalNotificationsPlugin
          >()
          ?.checkPermissions();
      return options?.isEnabled ?? false;
    } catch (_) {
      return false;
    }
  }

  /// 第一次打开通知设置、或者用户重新打开通知时申请系统权限。
  Future<bool> ensurePermission() async {
    if (!supported) return false;
    await init();
    try {
      if (defaultTargetPlatform == TargetPlatform.android) {
        final bool? granted = await _plugin
            .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin
            >()
            ?.requestNotificationsPermission();
        return granted ?? true;
      }
      final bool? granted = await _plugin
          .resolvePlatformSpecificImplementation<
            IOSFlutterLocalNotificationsPlugin
          >()
          ?.requestPermissions(alert: true, badge: true, sound: true);
      return granted ?? false;
    } catch (_) {
      return false;
    }
  }

  /// App 在线时发现新内容，直接发一条系统通知。
  Future<void> showUpdateNotification({
    required int id,
    required String title,
    required String body,
    required String payload,
  }) async {
    if (!supported) return;
    await init();

    final AndroidNotificationDetails android = AndroidNotificationDetails(
      'qjw_updates',
      tr('新内容', 'Updates'),
      channelDescription: tr(
        '公告、测验、作业和单集更新',
        'Announcements, quizzes, homework and episodes',
      ),
      icon: 'ic_notification',
      importance: Importance.high,
      priority: Priority.high,
    );
    const DarwinNotificationDetails ios = DarwinNotificationDetails(
      presentAlert: true,
      presentBanner: true,
      presentList: true,
      presentSound: true,
    );
    final NotificationDetails details = NotificationDetails(
      android: android,
      iOS: ios,
    );

    try {
      await _plugin.show(
        id: id,
        title: title,
        body: body,
        notificationDetails: details,
        payload: payload,
      );
    } catch (_) {
      // 没有通知权限或系统不让弹，不影响 App 正常使用
    }
  }

  /// 把提醒写进系统闹钟。时间已过的直接忽略，避免打开 App 时补弹旧提醒。
  Future<void> scheduleReminder({
    required int id,
    required String title,
    required String body,
    required DateTime when,
    required String payload,
  }) async {
    if (!supported) return;
    await init();
    if (!when.isAfter(DateTime.now())) return;

    final AndroidNotificationDetails android = AndroidNotificationDetails(
      'qjw_reminders',
      tr('提醒', 'Reminders'),
      channelDescription: tr('聚会开始与作业截止提醒', 'Meeting and homework reminders'),
      icon: 'ic_notification',
      importance: Importance.high,
      priority: Priority.high,
      category: AndroidNotificationCategory.reminder,
    );
    const DarwinNotificationDetails ios = DarwinNotificationDetails(
      presentAlert: true,
      presentBanner: true,
      presentList: true,
      presentSound: true,
    );
    final NotificationDetails details = NotificationDetails(
      android: android,
      iOS: ios,
    );

    try {
      await _plugin.zonedSchedule(
        id: id,
        scheduledDate: tz.TZDateTime.from(when.toUtc(), tz.UTC),
        notificationDetails: details,
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        title: title,
        body: body,
        payload: payload,
      );
    } catch (_) {
      // 没有通知权限或系统不让排，不影响 App 正常使用
    }
  }

  Future<void> cancel(int id) async {
    if (!supported) return;
    try {
      await _plugin.cancel(id: id);
    } catch (_) {
      // 取消失败时下一次同步会再试
    }
  }

  Future<void> cancelAll() async {
    if (!supported) return;
    try {
      await _plugin.cancelAll();
    } catch (_) {
      // 同上
    }
  }
}
