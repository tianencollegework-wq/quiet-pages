import 'dart:async';

import 'package:flutter/material.dart';

import '../data/app_language.dart';
import '../data/notification_service.dart';
import '../data/notifications.dart';
import '../data/reminder_scheduler.dart';
import '../data/updates_controller.dart';
import '../theme/app_theme.dart';

/// 通知的详细设置。设置首页只留一个入口，避免那一页越堆越长。
class NotificationSettingsPage extends StatefulWidget {
  const NotificationSettingsPage({super.key});

  @override
  State<NotificationSettingsPage> createState() =>
      _NotificationSettingsPageState();
}

class _NotificationSettingsPageState extends State<NotificationSettingsPage> {
  bool _granted = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    await NotificationPrefs.instance.load();
    final bool granted = await NotificationService.instance
        .isPermissionGranted();
    if (!mounted) return;
    setState(() => _granted = granted);
  }

  Future<void> _toggleNotifications(bool value) async {
    if (value) {
      final bool granted = await NotificationService.instance
          .ensurePermission();
      if (!mounted) return;
      if (!granted) {
        setState(() => _granted = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(tr('系统里没有开启通知权限，请到手机设置里打开'))),
        );
        return;
      }
    }
    await NotificationPrefs.instance.setEnabled(value);
    if (!mounted) return;
    if (value) setState(() => _granted = true);
    if (value) UpdatesController.instance.refreshNow();
    await ReminderScheduler.instance.sync();
  }

  Future<void> _requestPermission() async {
    final bool granted = await NotificationService.instance.ensurePermission();
    if (!mounted) return;
    setState(() => _granted = granted);
    if (!granted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(tr('系统里没有开启通知权限，请到手机设置里打开'))),
      );
      return;
    }
    UpdatesController.instance.refreshNow();
    await ReminderScheduler.instance.sync();
  }

  Future<void> _pickQuietTime({required bool start}) async {
    final NotificationPrefs prefs = NotificationPrefs.instance;
    final int current = start ? prefs.quietStartMinutes : prefs.quietEndMinutes;
    final TimeOfDay? picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: current ~/ 60, minute: current % 60),
      helpText: tr(start ? '免打扰开始时间' : '免打扰结束时间'),
    );
    if (picked == null) return;
    final int minutes = picked.hour * 60 + picked.minute;
    await prefs.setQuietRange(
      start: start ? minutes : null,
      end: start ? null : minutes,
    );
  }

  static String _clock(int minutes) {
    final int hour = (minutes ~/ 60) % 24;
    final int minute = minutes % 60;
    return '${hour.toString().padLeft(2, '0')}:${minute.toString().padLeft(2, '0')}';
  }

  Widget _card(List<Widget> children) {
    final List<Widget> items = <Widget>[];
    for (int i = 0; i < children.length; i += 1) {
      items.add(children[i]);
      if (i != children.length - 1) {
        items.add(Divider(height: 1, color: context.colors.divider));
      }
    }
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: context.colors.surface,
        borderRadius: AppRadius.card,
      ),
      child: Column(children: items),
    );
  }

  @override
  Widget build(BuildContext context) {
    final NotificationPrefs prefs = NotificationPrefs.instance;
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          onPressed: () => Navigator.of(context).maybePop(),
          tooltip: tr('返回'),
          icon: const Icon(Icons.arrow_back),
        ),
        title: Text(tr('通知', 'Notifications')),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
        children: <Widget>[
          ListenableBuilder(
            listenable: prefs,
            builder: (BuildContext context, Widget? _) {
              Widget contentSwitch(
                IconData icon,
                String title,
                bool value,
                AppNotificationKind kind,
              ) {
                return SwitchListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 16),
                  secondary: Icon(icon),
                  title: Text(title),
                  value: value,
                  onChanged: prefs.enabled
                      ? (bool next) => unawaited(
                          prefs.setTypeEnabled(kind, next).then((_) {
                            if (next) UpdatesController.instance.refreshNow();
                          }),
                        )
                      : null,
                );
              }

              return Column(
                children: <Widget>[
                  _card(<Widget>[
                    SwitchListTile(
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 16,
                      ),
                      secondary: Icon(
                        Icons.notifications_active_outlined,
                        color: context.colors.accent,
                      ),
                      title: Text(tr('接收通知')),
                      subtitle: Text(tr('新内容、聚会和作业提醒')),
                      value: prefs.enabled,
                      onChanged: (bool value) =>
                          unawaited(_toggleNotifications(value)),
                    ),
                    if (prefs.enabled && !_granted)
                      ListTile(
                        contentPadding: const EdgeInsets.fromLTRB(56, 0, 12, 0),
                        leading: Icon(
                          Icons.warning_amber_rounded,
                          color: context.colors.danger,
                        ),
                        title: Text(tr('系统通知没有打开')),
                        subtitle: Text(tr('聚会和作业提醒不会弹出来')),
                        trailing: TextButton(
                          onPressed: () => unawaited(_requestPermission()),
                          child: Text(tr('去开启')),
                        ),
                        onTap: () => unawaited(_requestPermission()),
                      ),
                    contentSwitch(
                      Icons.campaign_outlined,
                      tr('新公告'),
                      prefs.announcement,
                      AppNotificationKind.announcement,
                    ),
                    contentSwitch(
                      Icons.notifications_active_outlined,
                      tr('课堂通知'),
                      prefs.notice,
                      AppNotificationKind.notice,
                    ),
                    contentSwitch(
                      Icons.quiz_outlined,
                      tr('新测验'),
                      prefs.quiz,
                      AppNotificationKind.quiz,
                    ),
                    contentSwitch(
                      Icons.assignment_outlined,
                      tr('新作业'),
                      prefs.homework,
                      AppNotificationKind.homework,
                    ),
                    contentSwitch(
                      Icons.play_circle_outline,
                      tr('新单集'),
                      prefs.episode,
                      AppNotificationKind.episode,
                    ),
                    contentSwitch(
                      Icons.event_note_outlined,
                      tr('活动通知'),
                      prefs.eventUpdate,
                      AppNotificationKind.eventUpdate,
                    ),
                  ]),
                  const SizedBox(height: 14),
                  _card(<Widget>[
                    SwitchListTile(
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 16,
                      ),
                      secondary: const Icon(Icons.alarm),
                      title: Text(tr('聚会开始提醒')),
                      subtitle: Text(tr('开始前 15 分钟，App 关了也会提醒')),
                      value: prefs.meetingReminder,
                      onChanged: prefs.enabled
                          ? (bool value) => unawaited(
                              prefs
                                  .setMeetingReminder(value)
                                  .then(
                                    (_) => ReminderScheduler.instance.sync(),
                                  ),
                            )
                          : null,
                    ),
                    SwitchListTile(
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 16,
                      ),
                      secondary: const Icon(Icons.assignment_late_outlined),
                      title: Text(tr('作业截止提醒')),
                      subtitle: Text(tr('截止前 3 小时，App 关了也会提醒')),
                      value: prefs.homeworkReminder,
                      onChanged: prefs.enabled
                          ? (bool value) => unawaited(
                              prefs
                                  .setHomeworkReminder(value)
                                  .then(
                                    (_) => ReminderScheduler.instance.sync(),
                                  ),
                            )
                          : null,
                    ),
                    SwitchListTile(
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 16,
                      ),
                      secondary: const Icon(Icons.event_available_outlined),
                      title: Text(tr('活动报名提醒')),
                      subtitle: Text(
                        tr(
                          '报名后，活动前一晚 8 点提醒；App 关了也会提醒',
                          'Reminds you the evening before an event you signed up for',
                        ),
                      ),
                      value: prefs.eventReminder,
                      onChanged: prefs.enabled
                          ? (bool value) => unawaited(
                              prefs
                                  .setEventReminder(value)
                                  .then(
                                    (_) => ReminderScheduler.instance.sync(),
                                  ),
                            )
                          : null,
                    ),
                  ]),
                  const SizedBox(height: 14),
                  _card(<Widget>[
                    SwitchListTile(
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 16,
                      ),
                      secondary: const Icon(Icons.bedtime_outlined),
                      title: Text(tr('夜间免打扰')),
                      subtitle: Text(tr('这段时间不弹新内容，聚会和作业提醒照常')),
                      value: prefs.quietEnabled,
                      onChanged: (bool value) =>
                          unawaited(prefs.setQuietEnabled(value)),
                    ),
                    if (prefs.quietEnabled) ...<Widget>[
                      ListTile(
                        contentPadding: const EdgeInsets.fromLTRB(
                          56,
                          0,
                          16,
                          0,
                        ),
                        title: Text(tr('开始时间')),
                        trailing: Text(
                          _clock(prefs.quietStartMinutes),
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: context.colors.accent,
                          ),
                        ),
                        onTap: () => _pickQuietTime(start: true),
                      ),
                      ListTile(
                        contentPadding: const EdgeInsets.fromLTRB(
                          56,
                          0,
                          16,
                          0,
                        ),
                        title: Text(tr('结束时间')),
                        trailing: Text(
                          _clock(prefs.quietEndMinutes),
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: context.colors.accent,
                          ),
                        ),
                        onTap: () => _pickQuietTime(start: false),
                      ),
                    ],
                  ]),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}
