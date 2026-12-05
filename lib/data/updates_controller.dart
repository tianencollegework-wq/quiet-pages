import 'dart:async';

import 'package:flutter/widgets.dart';

import 'api.dart';
import 'notification_service.dart';
import 'notifications.dart';
import 'reminder_scheduler.dart';
import 'session.dart';

/// App 在线时的通知轮询。
///
/// 只在前台每 60 秒拉一次 `/api/updates`；退到后台就停，避免耗电和
/// 浪费 Cloudflare 免费额度。新内容进本地通知中心，并直接弹系统通知。
class UpdatesController extends WidgetsBindingObserver {
  UpdatesController._();

  static final UpdatesController instance = UpdatesController._();

  static const Duration _pollEvery = Duration(seconds: 60);
  static const Duration _reminderEvery = Duration(minutes: 10);

  Timer? _timer;
  bool _started = false;
  bool _polling = false;
  DateTime? _lastReminderSync;

  Future<void> start() async {
    if (_started) return;
    _started = true;
    WidgetsBinding.instance.addObserver(this);
    await NotificationPrefs.instance.load();
    await NotificationStore.instance.load();
    if (!_started) return;
    unawaited(_poll());
    _restartTimer();
    unawaited(_syncReminders(force: true));
  }

  void stop() {
    _started = false;
    _timer?.cancel();
    _timer = null;
    WidgetsBinding.instance.removeObserver(this);
  }

  /// 设置里改完开关、或从后台回来时手动催一次
  void refreshNow() {
    if (!_started) return;
    unawaited(_poll());
    unawaited(_syncReminders(force: true));
  }

  Future<void> reset() async {
    stop();
    await ReminderScheduler.instance.reset();
    await NotificationStore.instance.reset();
    await NotificationPrefs.instance.reset();
  }

  Future<void> _poll() async {
    if (_polling || !_started || !AppSession.connected) return;
    await NotificationPrefs.instance.load();
    if (!NotificationPrefs.instance.enabled) return;

    _polling = true;
    try {
      final List<AppUpdateItem> items = await Api.updates();
      final List<AppNotification> added = await NotificationStore.instance
          .ingest(
            items,
            add: (AppUpdateItem item) =>
                NotificationPrefs.instance.typeEnabled(item.kind),
          );
      if (added.isEmpty) return;
      final List<AppNotification> alerts = added
          .where(
            (AppNotification item) =>
                NotificationPrefs.instance.shouldAlert(item.kind),
          )
          .toList(growable: false);
      if (alerts.isNotEmpty) await _showSystemNotifications(alerts);
    } catch (_) {
      // 后台更新失败不打扰用户；断网提示由 NetStatus 统一处理
    } finally {
      _polling = false;
    }
  }

  Future<void> _showSystemNotifications(List<AppNotification> items) async {
    if (items.isEmpty) return;
    final bool granted = await NotificationService.instance.ensurePermission();
    if (!granted) return;

    for (final AppNotification item in items) {
      final String summary = item.body.trim().isNotEmpty
          ? item.body.trim()
          : (item.subtitle?.trim() ?? '');
      await NotificationService.instance.showUpdateNotification(
        id: item.notificationId,
        title: '${item.kind.label} · ${item.title}',
        body: summary.isEmpty ? item.title : summary,
        payload: item.payload,
      );
    }
  }

  Future<void> _syncReminders({bool force = false}) async {
    if (!_started) return;
    final DateTime now = DateTime.now();
    final DateTime? last = _lastReminderSync;
    if (!force && last != null && now.difference(last) < _reminderEvery) {
      return;
    }
    _lastReminderSync = now;
    await ReminderScheduler.instance.sync();
  }

  void _restartTimer() {
    _timer?.cancel();
    _timer = Timer.periodic(_pollEvery, (_) {
      unawaited(_poll());
      unawaited(_syncReminders());
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!_started) return;
    if (state == AppLifecycleState.resumed) {
      _restartTimer();
      unawaited(_poll());
      unawaited(_syncReminders(force: true));
    } else {
      _timer?.cancel();
      _timer = null;
    }
  }
}
