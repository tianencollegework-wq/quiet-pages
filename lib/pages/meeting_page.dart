import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../data/api.dart';
import '../data/app_language.dart';
import '../data/bible_reference.dart';
import '../data/format.dart';
import '../data/models.dart';
import '../data/net_status.dart';
import '../theme/app_theme.dart';
import '../widgets/app_widgets.dart';
import '../widgets/bible_passage.dart';
import '../widgets/meeting_widgets.dart';
import 'event_page.dart';
import 'notice_page.dart';

/// 参加聚会：时间、地点、经文、带领人，以及线上聚会入口。
/// 每次进入都重新请求后端，避免首页停留太久后拿到过期的线上状态。
class MeetingPage extends StatefulWidget {
  const MeetingPage({super.key, this.meetingId});

  /// 指定看哪一场；为空表示看当前这一场。
  final int? meetingId;

  @override
  State<MeetingPage> createState() => _MeetingPageState();
}

class _MeetingPageState extends State<MeetingPage> {
  MeetingInfo? _meeting;
  List<ClassEventSummary> _relatedEvents = const <ClassEventSummary>[];
  List<ClassNotice> _relatedNotices = const <ClassNotice>[];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
    NetStatus.instance.addListener(_onNetChanged);
  }

  @override
  void dispose() {
    NetStatus.instance.removeListener(_onNetChanged);
    super.dispose();
  }

  /// 网一恢复就重新拉一次：线上聚会的开放状态要最新
  void _onNetChanged() {
    if (!mounted || NetStatus.instance.offline) return;
    _refresh();
  }

  Future<MeetingInfo?> _fetch() {
    final int? id = widget.meetingId;
    return id == null ? Api.currentMeeting() : Api.meeting(id);
  }

  Future<_RelatedContent> _loadRelated(MeetingInfo? meeting) async {
    if (meeting == null) return const _RelatedContent();
    List<ClassEventSummary> events = const <ClassEventSummary>[];
    List<ClassNotice> notices = const <ClassNotice>[];
    final Set<int> eventIds = meeting.relatedEventIds.toSet();
    final Set<int> noticeIds = meeting.relatedNoticeIds.toSet();
    if (eventIds.isNotEmpty) {
      try {
        events = (await Api.events())
            .where((ClassEventSummary event) => eventIds.contains(event.id))
            .toList(growable: false);
      } catch (_) {
        // 关联内容打不开时，聚会详情本身照常显示
      }
    }
    if (noticeIds.isNotEmpty) {
      try {
        notices = (await Api.notices())
            .where((ClassNotice notice) => noticeIds.contains(notice.id))
            .toList(growable: false);
      } catch (_) {
        // 同上
      }
    }
    return _RelatedContent(events: events, notices: notices);
  }

  Future<void> _load() async {
    try {
      final MeetingInfo? latest = await _fetch();
      final _RelatedContent related = await _loadRelated(latest);
      if (!mounted) return;
      setState(() {
        _meeting = latest;
        _relatedEvents = related.events;
        _relatedNotices = related.notices;
        _error = null;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = apiErrorMessage(error);
        _loading = false;
      });
    }
  }

  void _retry() {
    setState(() {
      _loading = true;
      _error = null;
    });
    _load();
  }

  Future<void> _refresh() async {
    try {
      final MeetingInfo? latest = await _fetch();
      final _RelatedContent related = await _loadRelated(latest);
      if (!mounted) return;
      setState(() {
        _meeting = latest;
        _relatedEvents = related.events;
        _relatedNotices = related.notices;
        _error = null;
      });
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(apiErrorMessage(error))));
    }
  }

  Future<void> _copySummary(MeetingInfo meeting) async {
    final String text = <String>[
      tr('参加聚会：${meeting.topic}', 'Meeting: ${meeting.topic}'),
      tr(
        '时间：${meetingTimeLabel(meeting)}',
        'Time: ${meetingTimeLabel(meeting)}',
      ),
      tr('方式：${meeting.modeLabel}', 'Format: ${meeting.modeLabel}'),
      if (meeting.hasPlace)
        tr('地点：${meeting.place}', 'Place: ${meeting.place}'),
      if (meeting.scripture != null)
        tr('经文：${meeting.scripture}', 'Passage: ${meeting.scripture}'),
      if (meeting.leader != null)
        tr('带领：${meeting.leader}', 'Leader: ${meeting.leader}'),
    ].join('\n');
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(tr('已复制，可以粘到群里', 'Copied — paste it in the group chat')),
      ),
    );
  }

  Future<void> _chooseMap(MeetingInfo meeting) async {
    final Map<MeetingMapApp, String> addresses = <MeetingMapApp, String>{};
    for (final MeetingMapApp app in MeetingMapApp.values) {
      final String? address = meeting.navigationAddressFor(app);
      if (address != null) addresses[app] = address;
    }
    if (addresses.isEmpty) return;
    if (addresses.length == 1) {
      final MapEntry<MeetingMapApp, String> only = addresses.entries.first;
      await _openMapApp(only.key, only.value);
      return;
    }

    final MeetingMapApp? selected = await showModalBottomSheet<MeetingMapApp>(
      context: context,
      showDragHandle: true,
      builder: (BuildContext sheetContext) {
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    tr('选择地图', 'Choose a map'),
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
              if (addresses.containsKey(MeetingMapApp.amap))
                _MapOption(
                  icon: Icons.navigation_rounded,
                  label: tr('高德地图', 'Amap'),
                  color: const Color(0xFF1677FF),
                  onTap: () =>
                      Navigator.of(sheetContext).pop(MeetingMapApp.amap),
                ),
              if (addresses.containsKey(MeetingMapApp.baidu))
                _MapOption(
                  icon: Icons.map_rounded,
                  label: tr('百度地图', 'Baidu Maps'),
                  color: const Color(0xFF2932E1),
                  onTap: () =>
                      Navigator.of(sheetContext).pop(MeetingMapApp.baidu),
                ),
              if (addresses.containsKey(MeetingMapApp.google))
                _MapOption(
                  icon: Icons.public_rounded,
                  label: tr('Google 地图', 'Google Maps'),
                  color: const Color(0xFF4285F4),
                  onTap: () =>
                      Navigator.of(sheetContext).pop(MeetingMapApp.google),
                ),
              const SizedBox(height: 8),
            ],
          ),
        );
      },
    );
    if (selected == null || !mounted) return;
    final String? address = addresses[selected];
    if (address == null) return;
    await _openMapApp(selected, address);
  }

  Future<void> _openMapApp(MeetingMapApp app, String address) async {
    final bool opened = await _launchMap(app, address);
    if (!opened && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            tr(
              '地图暂时打不开，请稍后再试',
              'Cannot open the map right now. Try again later.',
            ),
          ),
        ),
      );
    }
  }

  Future<bool> _launchMap(MeetingMapApp app, String address) async {
    final String query = Uri.encodeComponent(address);
    final List<String> targets = switch (app) {
      MeetingMapApp.amap => <String>[
        // keywordNavi 在高德 17.x 只会打开首页，不处理地址；
        // poi 会进入地址搜索结果页，稳定得多。
        if (defaultTargetPlatform == TargetPlatform.android)
          'androidamap://poi?sourceApplication=QJW&keywords=$query&dev=0',
        if (defaultTargetPlatform == TargetPlatform.iOS)
          'iosamap://poi?sourceApplication=QJW&name=$query',
        'https://uri.amap.com/search?keyword=$query&src=QJW&coordinate=gaode&callnative=1',
      ],
      MeetingMapApp.baidu => <String>[
        'baidumap://map/geocoder?src=QJW&address=$query',
        'https://api.map.baidu.com/geocoder?address=$query&output=html&src=QJW',
      ],
      MeetingMapApp.google => <String>[
        'https://www.google.com/maps/search/?api=1&query=$query',
      ],
    };

    for (final String target in targets) {
      final Uri? uri = Uri.tryParse(target);
      if (uri == null) continue;
      try {
        if (await launchUrl(uri, mode: LaunchMode.externalApplication)) {
          return true;
        }
      } catch (_) {
        // 没装对应地图 App 时继续试网页版
      }
    }
    return false;
  }

  Future<void> _openEvent(ClassEventSummary event) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (BuildContext _) => EventPage(eventId: event.id),
      ),
    );
    if (mounted) _refresh();
  }

  Future<void> _openNotice(ClassNotice notice) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (BuildContext _) => NoticePage(notice: notice),
      ),
    );
  }

  /// 经文能识别时就变成可点的入口，聚会现场直接打开大字读经。
  Widget _scriptureInfo(MeetingInfo meeting) {
    final String? raw = meeting.scripture;
    if (raw == null) return const SizedBox.shrink();
    final String label = tr('经文：$raw', 'Passage: $raw');
    final BibleReference? reference = BibleReference.parse(raw);
    if (reference == null) {
      return InfoRow(icon: Icons.bookmark_border, text: label);
    }
    return BiblePassageLink(
      reference: reference,
      text: label,
      largeText: true,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(tr('参加聚会'))),
      body: _body(),
    );
  }

  Widget _body() {
    if (_loading) {
      return const DetailSkeleton();
    }

    if (_error != null) {
      return ErrorView(message: _error!, onRetry: _retry);
    }

    final MeetingInfo? meeting = _meeting;
    if (meeting == null) {
      return EmptyView(text: tr('还没有安排聚会'), icon: Icons.event_outlined);
    }

    return RefreshIndicator(
      onRefresh: _refresh,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
        children: <Widget>[
          if (meeting.coverUrl != null) ...<Widget>[
            Artwork(colors: AppPalette.cover(3), imageUrl: meeting.coverUrl),
            const SizedBox(height: 24),
          ] else
            const SizedBox(height: 8),
          Text(
            tr('参加聚会'),
            style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 6),
          Text(
            meetingTimeLabel(meeting),
            style: TextStyle(fontSize: 15, color: context.colors.textSecondary),
          ),
          const SizedBox(height: 24),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              RoundAction(
                icon: Icons.copy_all_outlined,
                label: tr('复制信息'),
                onTap: () => _copySummary(meeting),
              ),
              if (meeting.hasNavigation) ...<Widget>[
                const SizedBox(width: 44),
                RoundAction(
                  icon: Icons.near_me_outlined,
                  label: tr('导航'),
                  onTap: () => _chooseMap(meeting),
                ),
              ],
            ],
          ),
          const SizedBox(height: 26),
          Divider(height: 1, color: context.colors.divider),
          const SizedBox(height: 16),
          InfoRow(
            icon: meeting.isOnline
                ? Icons.videocam_outlined
                : Icons.people_outline,
            text: tr('方式：${meeting.modeLabel}', 'Format: ${meeting.modeLabel}'),
          ),
          if (meeting.hasPlace)
            InfoRow(icon: Icons.place_outlined, text: meeting.place!),
          InfoRow(
            icon: Icons.menu_book_outlined,
            text: tr('主题：${meeting.topic}', 'Topic: ${meeting.topic}'),
          ),
          if (meeting.scripture != null) _scriptureInfo(meeting),
          if (meeting.leader != null)
            InfoRow(
              icon: Icons.person_outline,
              text: tr('带领：${meeting.leader}', 'Leader: ${meeting.leader}'),
            ),
          if (_relatedEvents.isNotEmpty ||
              _relatedNotices.isNotEmpty) ...<Widget>[
            const SizedBox(height: 26),
            Divider(height: 1, color: context.colors.divider),
            const SizedBox(height: 16),
            Text(
              tr('课堂相关', 'Related in class'),
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 10),
            ..._relatedEvents.map(
              (ClassEventSummary event) => Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: _RelatedEventTile(
                  event: event,
                  onTap: () => _openEvent(event),
                ),
              ),
            ),
            ..._relatedNotices.map(
              (ClassNotice notice) => Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: _RelatedNoticeTile(
                  notice: notice,
                  onTap: () => _openNotice(notice),
                ),
              ),
            ),
          ],
          if (meeting.isOnline) ...<Widget>[
            const SizedBox(height: 24),
            JoinMeetingButton(meeting: meeting),
          ],
        ],
      ),
    );
  }
}

/// 地图选择面板里的一行：用地图类图标和品牌色区分，不再用缩略字。
class _MapOption extends StatelessWidget {
  const _MapOption({
    required this.icon,
    required this.label,
    required this.color,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 24),
      leading: Container(
        width: 40,
        height: 40,
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Icon(icon, color: color, size: 22),
      ),
      title: Text(label),
      trailing: Icon(Icons.chevron_right, color: context.colors.textSecondary),
      onTap: onTap,
    );
  }
}

class _RelatedContent {
  const _RelatedContent({
    this.events = const <ClassEventSummary>[],
    this.notices = const <ClassNotice>[],
  });

  final List<ClassEventSummary> events;
  final List<ClassNotice> notices;
}

class _RelatedEventTile extends StatelessWidget {
  const _RelatedEventTile({required this.event, required this.onTap});

  final ClassEventSummary event;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final String when = event.startsAt == null
        ? ''
        : dateTimeLabel(event.startsAt);
    final String place = event.place ?? '';
    return Material(
      color: context.colors.surface,
      borderRadius: AppRadius.card,
      child: InkWell(
        borderRadius: AppRadius.card,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 13, 10, 13),
          child: Row(
            children: <Widget>[
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: context.colors.info.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(13),
                ),
                child: Icon(
                  Icons.event_available_outlined,
                  size: 22,
                  color: context.colors.info,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      '${event.kindLabel}：${event.title}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (when.isNotEmpty || place.isNotEmpty) ...<Widget>[
                      const SizedBox(height: 5),
                      Text(
                        <String>[
                          when,
                          place,
                        ].where((String value) => value.isNotEmpty).join(' · '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          color: context.colors.textSecondary,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              Icon(
                Icons.chevron_right,
                size: 20,
                color: context.colors.textSecondary,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RelatedNoticeTile extends StatelessWidget {
  const _RelatedNoticeTile({required this.notice, required this.onTap});

  final ClassNotice notice;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final String time = notice.publishedAt == null
        ? ''
        : relativeLabel(notice.publishedAt);
    return Material(
      color: context.colors.surface,
      borderRadius: AppRadius.card,
      child: InkWell(
        borderRadius: AppRadius.card,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 13, 10, 13),
          child: Row(
            children: <Widget>[
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: context.colors.warning.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(13),
                ),
                child: Icon(
                  Icons.campaign_outlined,
                  size: 22,
                  color: context.colors.warning,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      tr('通知：${notice.title}', 'Notice: ${notice.title}'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (time.isNotEmpty) ...<Widget>[
                      const SizedBox(height: 5),
                      Text(
                        time,
                        style: TextStyle(
                          fontSize: 12,
                          color: context.colors.textSecondary,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              Icon(
                Icons.chevron_right,
                size: 20,
                color: context.colors.textSecondary,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
