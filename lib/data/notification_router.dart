import 'package:flutter/material.dart';

import '../pages/announcement_page.dart';
import '../pages/episode_page.dart';
import '../pages/event_page.dart';
import '../pages/homework_page.dart';
import '../pages/meeting_page.dart';
import '../pages/notice_page.dart';
import '../pages/quiz_page.dart';
import '../widgets/app_widgets.dart';
import 'api.dart';
import 'app_language.dart';
import 'models.dart';
import 'notifications.dart';

/// 全局导航：点系统通知 / 通知中心时，不管当前在哪个页面都能跳过去。
final GlobalKey<NavigatorState> appNavigatorKey = GlobalKey<NavigatorState>();

class NotificationRouter {
  NotificationRouter._();

  static final NotificationRouter instance = NotificationRouter._();

  String? _pending;

  NavigatorState? get _navigator => appNavigatorKey.currentState;

  /// 系统通知唤起 App 时先存着，等主界面恢复、解锁之后再跳。
  void setPending(String? payload) {
    if (payload == null || payload.trim().isEmpty) return;
    _pending = payload;
    openPending();
  }

  void clearPending() => _pending = null;

  void openPending() {
    final String? payload = _pending;
    if (payload == null) return;
    if (_navigator == null) return;
    _pending = null;
    _openPayload(payload);
  }

  Future<void> openNotification(AppNotification item) async {
    final NavigatorState? navigator = _navigator;
    if (navigator == null || !navigator.mounted) return;

    switch (item.kind) {
      case AppNotificationKind.announcement:
        await navigator.push(
          MaterialPageRoute<void>(
            builder: (BuildContext _) => AnnouncementPage(id: item.id),
          ),
        );
        return;
      case AppNotificationKind.notice:
        await navigator.push(
          MaterialPageRoute<void>(
            builder: (BuildContext _) => _NoticeLoaderPage(noticeId: item.id),
          ),
        );
        return;
      case AppNotificationKind.quiz:
        await navigator.push(
          MaterialPageRoute<void>(
            builder: (BuildContext _) => QuizPage(quizId: item.id),
          ),
        );
        return;
      case AppNotificationKind.homework:
        await navigator.push(
          MaterialPageRoute<void>(
            builder: (BuildContext _) => HomeworkPage(homeworkId: item.id),
          ),
        );
        return;
      case AppNotificationKind.episode:
        await navigator.push(
          MaterialPageRoute<void>(
            builder: (BuildContext _) => _EpisodeLoaderPage(episodeId: item.id),
          ),
        );
        return;
      case AppNotificationKind.eventUpdate:
        await navigator.push(
          MaterialPageRoute<void>(
            builder: (BuildContext _) => EventPage(eventId: item.id),
          ),
        );
        return;
    }
  }

  Future<void> _openPayload(String payload) async {
    final int colon = payload.indexOf(':');
    if (colon <= 0) return;
    final String kindName = payload.substring(0, colon);
    final int? id = int.tryParse(payload.substring(colon + 1));
    if (id == null || id <= 0) return;

    final AppNotificationKind? parsed = AppNotificationKind.tryParse(kindName);
    if (parsed != null) {
      final AppNotification item = AppNotification(
        kind: parsed,
        id: id,
        title: parsed.label,
      );
      await NotificationStore.instance.markRead(item.key);
    }
    await openTarget(kind: kindName, id: id);
  }

  /// 开屏提醒和系统通知共用的跳转：kind 是内容类型，id 是内容编号。
  Future<void> openTarget({
    required String kind,
    int? id,
    String? url,
  }) async {
    final NavigatorState? navigator = _navigator;
    if (navigator == null || !navigator.mounted) return;

    switch (kind) {
      case 'url':
        final String? target = url?.trim();
        if (target == null || target.isEmpty) return;
        await openExternal(navigator.context, target);
        return;
      case 'event':
      case 'event_update':
        if (id == null) return;
        await navigator.push(
          MaterialPageRoute<void>(
            builder: (BuildContext _) => EventPage(eventId: id),
          ),
        );
        return;
      case 'meeting':
        if (id == null) return;
        await navigator.push(
          MaterialPageRoute<void>(
            builder: (BuildContext _) => MeetingPage(meetingId: id),
          ),
        );
        return;
      case 'notice':
        if (id == null) return;
        await navigator.push(
          MaterialPageRoute<void>(
            builder: (BuildContext _) => _NoticeLoaderPage(noticeId: id),
          ),
        );
        return;
      case 'quiz':
        if (id == null) return;
        await navigator.push(
          MaterialPageRoute<void>(
            builder: (BuildContext _) => QuizPage(quizId: id),
          ),
        );
        return;
      case 'homework':
        if (id == null) return;
        await navigator.push(
          MaterialPageRoute<void>(
            builder: (BuildContext _) => HomeworkPage(homeworkId: id),
          ),
        );
        return;
      case 'announcement':
        if (id == null) return;
        await navigator.push(
          MaterialPageRoute<void>(
            builder: (BuildContext _) => AnnouncementPage(id: id),
          ),
        );
        return;
      case 'episode':
        if (id == null) return;
        await navigator.push(
          MaterialPageRoute<void>(
            builder: (BuildContext _) => _EpisodeLoaderPage(episodeId: id),
          ),
        );
        return;
      default:
        return;
    }
  }
}

/// 通知中心里只有摘要，打开时取全文，避免只看到前 180 个字。
class _NoticeLoaderPage extends StatefulWidget {
  const _NoticeLoaderPage({required this.noticeId});

  final int noticeId;

  @override
  State<_NoticeLoaderPage> createState() => _NoticeLoaderPageState();
}

class _NoticeLoaderPageState extends State<_NoticeLoaderPage> {
  late Future<ClassNotice> _future = Api.notice(widget.noticeId);

  void _retry() {
    setState(() => _future = Api.notice(widget.noticeId));
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<ClassNotice>(
      future: _future,
      builder: (BuildContext context, AsyncSnapshot<ClassNotice> snapshot) {
        if (snapshot.hasData) return NoticePage(notice: snapshot.data!);
        if (snapshot.hasError) {
          return Scaffold(
            appBar: AppBar(title: Text(tr('通知'))),
            body: ErrorView(
              message: apiErrorMessage(snapshot.error),
              onRetry: _retry,
            ),
          );
        }
        return Scaffold(
          appBar: AppBar(title: Text(tr('通知'))),
          body: const Center(child: CircularProgressIndicator()),
        );
      },
    );
  }
}

/// 单集通知只带了 id，先把详情取回来再打开原来的阅读页。
class _EpisodeLoaderPage extends StatefulWidget {
  const _EpisodeLoaderPage({required this.episodeId});

  final int episodeId;

  @override
  State<_EpisodeLoaderPage> createState() => _EpisodeLoaderPageState();
}

class _EpisodeLoaderPageState extends State<_EpisodeLoaderPage> {
  late Future<EpisodeInfo> _future = Api.episode(widget.episodeId);

  void _retry() {
    setState(() => _future = Api.episode(widget.episodeId));
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<EpisodeInfo>(
      future: _future,
      builder: (BuildContext context, AsyncSnapshot<EpisodeInfo> snapshot) {
        if (snapshot.hasData) {
          return EpisodePage(episode: snapshot.data!);
        }
        if (snapshot.hasError) {
          return Scaffold(
            appBar: AppBar(title: Text(tr('这一讲'))),
            body: ErrorView(
              message: apiErrorMessage(snapshot.error),
              onRetry: _retry,
            ),
          );
        }
        return Scaffold(
          appBar: AppBar(title: Text(tr('这一讲'))),
          body: const Center(child: CircularProgressIndicator()),
        );
      },
    );
  }
}
