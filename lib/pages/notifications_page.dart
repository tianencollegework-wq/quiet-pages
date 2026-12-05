import 'package:flutter/material.dart';

import '../data/app_language.dart';
import '../data/format.dart';
import '../data/notification_router.dart';
import '../data/notifications.dart';
import '../theme/app_theme.dart';
import '../widgets/app_widgets.dart';

/// 通知中心：新公告、课堂通知、测验、作业、单集都汇总在这里。
class NotificationsPage extends StatefulWidget {
  const NotificationsPage({super.key});

  @override
  State<NotificationsPage> createState() => _NotificationsPageState();
}

enum _Filter { all, announcement, classroom, episode }

class _NotificationsPageState extends State<NotificationsPage> {
  _Filter _filter = _Filter.all;

  static bool _matches(_Filter filter, AppNotification item) {
    switch (filter) {
      case _Filter.all:
        return true;
      case _Filter.announcement:
        return item.kind == AppNotificationKind.announcement;
      case _Filter.classroom:
        return item.kind == AppNotificationKind.notice ||
            item.kind == AppNotificationKind.quiz ||
            item.kind == AppNotificationKind.homework ||
            item.kind == AppNotificationKind.eventUpdate;
      case _Filter.episode:
        return item.kind == AppNotificationKind.episode;
    }
  }

  Future<void> _open(AppNotification item) async {
    await NotificationStore.instance.markRead(item.key);
    if (!mounted) return;
    await NotificationRouter.instance.openNotification(item);
  }

  Future<void> _confirmClear() async {
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: Text(tr('清空通知？')),
        content: Text(tr('通知中心里的记录会清掉，未读红点也会消失。')),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(tr('取消')),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            style: TextButton.styleFrom(
              foregroundColor: Theme.of(dialogContext).colorScheme.error,
            ),
            child: Text(tr('清空')),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await NotificationStore.instance.clear();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: NotificationStore.instance,
      builder: (BuildContext context, Widget? _) {
        final List<AppNotification> all = NotificationStore.instance.items;
        final List<AppNotification> items = all
            .where((AppNotification item) => _matches(_filter, item))
            .toList(growable: false);
        final int unread = NotificationStore.instance.unreadCount;

        return Scaffold(
          appBar: AppBar(
            leading: IconButton(
              onPressed: () => Navigator.of(context).maybePop(),
              tooltip: tr('返回'),
              icon: const Icon(Icons.arrow_back),
            ),
            title: Text(tr('通知', 'Notifications')),
            actions: <Widget>[
              if (unread > 0)
                IconButton(
                  onPressed: NotificationStore.instance.markAllRead,
                  tooltip: tr('全部已读'),
                  icon: const Icon(Icons.done_all, size: 22),
                ),
              if (all.isNotEmpty)
                PopupMenuButton<String>(
                  tooltip: tr('更多'),
                  onSelected: (String value) {
                    if (value == 'clear') _confirmClear();
                  },
                  itemBuilder: (BuildContext context) =>
                      <PopupMenuEntry<String>>[
                        PopupMenuItem<String>(
                          value: 'clear',
                          child: Text(tr('清空通知')),
                        ),
                      ],
                ),
            ],
          ),
          body: Column(
            children: <Widget>[
              SegmentedTabs(
                tabs: <String>[tr('全部'), tr('公告'), tr('课堂'), tr('单集')],
                index: _filter.index,
                onChanged: (int index) =>
                    setState(() => _filter = _Filter.values[index]),
              ),
              Expanded(
                child: items.isEmpty
                    ? EmptyView(
                        text: all.isEmpty
                            ? tr('还没有通知\n有新公告、测验、作业或单集时会出现在这里')
                            : tr('没有这一类通知'),
                        icon: Icons.notifications_none,
                      )
                    : ListView.separated(
                        padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
                        itemCount: items.length,
                        separatorBuilder: (BuildContext context, int index) =>
                            const SizedBox(height: 10),
                        itemBuilder: (BuildContext context, int index) =>
                            _NotificationTile(
                              item: items[index],
                              onTap: () => _open(items[index]),
                            ),
                      ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _NotificationTile extends StatelessWidget {
  const _NotificationTile({required this.item, required this.onTap});

  final AppNotification item;
  final VoidCallback onTap;

  IconData get _icon {
    switch (item.kind) {
      case AppNotificationKind.announcement:
        return Icons.campaign_outlined;
      case AppNotificationKind.notice:
        return Icons.notifications_active_outlined;
      case AppNotificationKind.quiz:
        return Icons.quiz_outlined;
      case AppNotificationKind.homework:
        return Icons.assignment_outlined;
      case AppNotificationKind.episode:
        return Icons.play_circle_outline;
      case AppNotificationKind.eventUpdate:
        return Icons.event_note_outlined;
    }
  }

  @override
  Widget build(BuildContext context) {
    final String? body = item.body.trim().isEmpty ? null : item.body.trim();
    final String? subtitle = item.subtitle?.trim();

    return Material(
      color: context.colors.surface,
      borderRadius: AppRadius.card,
      child: InkWell(
        borderRadius: AppRadius.card,
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            borderRadius: AppRadius.card,
            border: Border.all(
              color: item.read
                  ? context.colors.divider
                  : context.colors.accent.withValues(alpha: 0.45),
            ),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  borderRadius: AppRadius.cover,
                  gradient: LinearGradient(
                    colors: AppPalette.cover(item.kind.index),
                  ),
                ),
                child: Icon(_icon, color: Colors.white, size: 22),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Expanded(
                          child: Text(
                            item.title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 15,
                              height: 1.35,
                              fontWeight: item.read
                                  ? FontWeight.w600
                                  : FontWeight.w700,
                            ),
                          ),
                        ),
                        if (!item.read) ...<Widget>[
                          const SizedBox(width: 8),
                          Container(
                            width: 7,
                            height: 7,
                            margin: const EdgeInsets.only(top: 5),
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: context.colors.accent,
                            ),
                          ),
                        ],
                      ],
                    ),
                    if (subtitle != null) ...<Widget>[
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          color: context.colors.textSecondary,
                        ),
                      ),
                    ],
                    if (body != null) ...<Widget>[
                      const SizedBox(height: 4),
                      Text(
                        body,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12.5,
                          height: 1.5,
                          color: context.colors.textSecondary,
                        ),
                      ),
                    ],
                    const SizedBox(height: 7),
                    Text(
                      '${item.kind.label} · ${relativeLabel(item.publishedAt)}',
                      style: TextStyle(
                        fontSize: 11.5,
                        color: context.colors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
