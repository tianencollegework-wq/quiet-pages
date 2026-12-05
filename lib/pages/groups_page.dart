import 'dart:async';

import 'package:flutter/material.dart';

import '../data/api.dart';
import '../data/app_language.dart';
import '../data/format.dart';
import '../data/models.dart';
import '../data/net_status.dart';
import '../theme/app_theme.dart';
import '../widgets/app_widgets.dart';
import '../widgets/meeting_widgets.dart';
import 'about_page.dart';
import 'class_page.dart';
import 'meeting_page.dart';

/// 小组：年度主题大图 + 课堂入口 + 下一场聚会 + 祷告事项。
/// 年度主题代替原来的绿色头卡，小组名、组织者和资料入口压在图上。
/// 聚会只展开最前面一场，其余默认收起。
class GroupsPage extends StatefulWidget {
  const GroupsPage({super.key});

  @override
  State<GroupsPage> createState() => _GroupsPageState();
}

class _GroupsPageState extends State<GroupsPage> {
  late Future<GroupData> _future;
  bool _showAllMeetings = false;

  @override
  void initState() {
    super.initState();
    _future = Api.group();
    NetStatus.instance.addListener(_onNetChanged);
  }

  @override
  void dispose() {
    NetStatus.instance.removeListener(_onNetChanged);
    super.dispose();
  }

  /// 网一恢复就重新拉最新内容，覆盖缓存
  void _onNetChanged() {
    if (!mounted || NetStatus.instance.offline) return;
    unawaited(_reload());
  }

  Future<void> _reload() async {
    final Future<GroupData> next = Api.group();
    setState(() => _future = next);
    try {
      await next;
    } catch (_) {
      // 错误由 FutureBuilder 显示
    }
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<GroupData>(
      future: _future,
      builder: (BuildContext context, AsyncSnapshot<GroupData> snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting &&
            !snapshot.hasData) {
          return const ListSkeleton(count: 3, heroHeight: 130);
        }
        if (snapshot.hasError) {
          return ErrorView(
            message: apiErrorMessage(snapshot.error),
            onRetry: _reload,
          );
        }

        final GroupData data = snapshot.data ?? const GroupData();
        // 后台有几场就显示几场，顺序跟后台列表一致；老接口只有一场时也能显示
        final List<MeetingInfo> meetings = data.meetings.isNotEmpty
            ? data.meetings
            : <MeetingInfo>[if (data.meeting != null) data.meeting!];
        final MeetingInfo? featured = meetings.isEmpty ? null : meetings.first;
        final DateTime now = localNow();
        final DateTime? featuredStart = featured?.startsAt;
        final DateTime? featuredEnd = featured == null
            ? null
            : (featured.endsAt ?? featured.startsAt);
        final bool featuredIsNow =
            featuredStart != null &&
            !featuredStart.isAfter(now) &&
            (featuredEnd == null || !featuredEnd.isBefore(now));
        final bool featuredIsPast =
            featuredEnd != null && featuredEnd.isBefore(now);

        return RefreshIndicator(
          onRefresh: _reload,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
            children: <Widget>[
              _GroupHero(
                group: data.group,
                theme: data.theme,
                onAboutTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (BuildContext _) => AboutPage(
                      group: data.group,
                      theme: data.theme,
                      speakers: data.speakers,
                      profile: data.profile,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              _ClassroomEntry(
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (BuildContext _) => ClassPage(group: data.group),
                  ),
                ),
              ),
              const SizedBox(height: 26),
              SectionHeader(
                title: featured == null
                    ? tr('参加聚会')
                    : featuredIsNow
                    ? tr('正在聚会', 'Happening now')
                    : featuredIsPast
                    ? tr('最近聚会', 'Latest meeting')
                    : tr('下次聚会', 'Next meeting'),
              ),
              const SizedBox(height: 10),
              if (featured == null)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  child: EmptyView(
                    text: tr('还没有安排聚会'),
                    icon: Icons.event_outlined,
                  ),
                )
              else ...<Widget>[
                _MeetingCard(
                  meeting: featured,
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (BuildContext _) =>
                          MeetingPage(meetingId: featured.id),
                    ),
                  ),
                ),
                if (meetings.length > 1) ...<Widget>[
                  _MoreMeetingsToggle(
                    count: meetings.length - 1,
                    expanded: _showAllMeetings,
                    onTap: () =>
                        setState(() => _showAllMeetings = !_showAllMeetings),
                  ),
                  if (_showAllMeetings)
                    for (final MeetingInfo meeting in meetings.skip(1))
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: _MeetingRow(
                          meeting: meeting,
                          onTap: () => Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (BuildContext _) =>
                                  MeetingPage(meetingId: meeting.id),
                            ),
                          ),
                        ),
                      ),
                ],
              ],
              if (data.prayers.isNotEmpty) ...<Widget>[
                const SizedBox(height: 26),
                SectionHeader(title: tr('祷告事项')),
                const SizedBox(height: 10),
                ...data.prayers.map(
                  (PrayerInfo item) => Container(
                    margin: const EdgeInsets.only(bottom: 12),
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: context.colors.surface,
                      borderRadius: AppRadius.card,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Row(
                          children: <Widget>[
                            Text(
                              item.author,
                              style: const TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              relativeLabel(item.createdAt),
                              style: TextStyle(
                                fontSize: 12,
                                color: context.colors.textSecondary,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text(
                          item.content,
                          style: const TextStyle(fontSize: 14, height: 1.55),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}

/// 课堂入口：独立成卡，不再把整张小组头卡当成课堂按钮。
class _ClassroomEntry extends StatelessWidget {
  const _ClassroomEntry({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: context.colors.surface,
      borderRadius: AppRadius.card,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        borderRadius: AppRadius.card,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
          child: Row(
            children: <Widget>[
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: context.colors.accent.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(13),
                ),
                child: Icon(
                  Icons.school_outlined,
                  size: 23,
                  color: context.colors.accent,
                ),
              ),
              const SizedBox(width: 13),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      tr('小组课堂'),
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      tr('测验 · 作业 · 课堂通知', 'Quizzes · Assignments · Notices'),
                      style: TextStyle(
                        fontSize: 12,
                        color: context.colors.textSecondary,
                      ),
                    ),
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

/// 收起状态下的聚会：只留日期、主题、时间，详情点进去看。
class _MeetingRow extends StatelessWidget {
  const _MeetingRow({required this.meeting, required this.onTap});

  final MeetingInfo meeting;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final DateTime? start = meeting.startsAt;
    final String date = start == null
        ? tr('待定')
        : '${start.month}/${start.day}';
    final String weekday = start == null ? '' : weekdayLabel(start);
    return Material(
      color: context.colors.surface,
      borderRadius: AppRadius.card,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        borderRadius: AppRadius.card,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 10, 10),
          child: Row(
            children: <Widget>[
              Container(
                width: 48,
                padding: const EdgeInsets.symmetric(vertical: 7),
                decoration: BoxDecoration(
                  color: context.colors.surfaceHigh,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Column(
                  children: <Widget>[
                    Text(
                      date,
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if (weekday.isNotEmpty) ...<Widget>[
                      const SizedBox(height: 1),
                      Text(
                        weekday,
                        style: TextStyle(
                          fontSize: 10.5,
                          color: context.colors.textSecondary,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      meeting.topic,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${meetingTimeLabel(meeting)} · ${meeting.modeLabel}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        color: context.colors.textSecondary,
                      ),
                    ),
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

/// 「查看其余 N 场」/「收起」，不把后面所有聚会一次铺开。
class _MoreMeetingsToggle extends StatelessWidget {
  const _MoreMeetingsToggle({
    required this.count,
    required this.expanded,
    required this.onTap,
  });

  final int count;
  final bool expanded;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.centerLeft,
      child: TextButton.icon(
        style: TextButton.styleFrom(
          foregroundColor: context.colors.accent,
          padding: const EdgeInsets.symmetric(horizontal: 4),
          minimumSize: const Size(0, 48),
          tapTargetSize: MaterialTapTargetSize.padded,
        ),
        onPressed: onTap,
        icon: Icon(expanded ? Icons.expand_less : Icons.expand_more, size: 18),
        label: Text(
          expanded ? tr('收起', 'Hide') : tr('查看其余 $count 场', 'Show $count more'),
        ),
      ),
    );
  }
}

/// 小组页里的一场聚会。点卡片进详情，线上入口直接点按钮。
class _MeetingCard extends StatelessWidget {
  const _MeetingCard({required this.meeting, required this.onTap});

  final MeetingInfo meeting;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final bool showBefore =
        meeting.isOnline && meeting.onlineStatus == 'before';
    final String modeText = meeting.leader == null
        ? meeting.modeLabel
        : tr(
            '${meeting.modeLabel} · 带领：${meeting.leader}',
            '${meeting.modeLabel} · Leader: ${meeting.leader}',
          );
    return Material(
      color: context.colors.surface,
      borderRadius: AppRadius.card,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        borderRadius: AppRadius.card,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Expanded(
                    child: Text(
                      meeting.topic,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  if (showBefore) ...<Widget>[
                    Container(
                      margin: const EdgeInsets.only(left: 8),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: context.colors.warning.withValues(alpha: 0.12),
                        borderRadius: AppRadius.pill,
                      ),
                      child: Text(
                        tr('待开始', 'Not started'),
                        style: TextStyle(
                          fontSize: 11,
                          color: context.colors.warning,
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(width: 4),
                  Icon(
                    Icons.chevron_right,
                    size: 20,
                    color: context.colors.textSecondary,
                  ),
                ],
              ),
              const SizedBox(height: 6),
              InfoRow(icon: Icons.schedule, text: meetingTimeLabel(meeting)),
              InfoRow(
                icon: meeting.isOnline
                    ? Icons.videocam_outlined
                    : Icons.people_outline,
                text: modeText,
              ),
              if (meeting.hasPlace)
                InfoRow(icon: Icons.place_outlined, text: meeting.place!),
              if (meeting.isOnline) ...<Widget>[
                const SizedBox(height: 4),
                JoinMeetingButton(meeting: meeting, compact: true),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// 小组页顶部主视觉：年度主题大图。
/// 原绿色头卡的小组名、组织者和资料入口都保留在图上，
/// 但主标题换成年度主题，图片比原来的 16:9 卡片更高。
class _GroupHero extends StatelessWidget {
  const _GroupHero({this.group, this.theme, required this.onAboutTap});

  final GroupInfo? group;
  final AnnualTheme? theme;
  final VoidCallback onAboutTap;

  @override
  Widget build(BuildContext context) {
    final AnnualTheme? annual = theme;
    final String? leader = group?.leader;
    final String? verse = annual?.verse;
    final String groupName = group?.name ?? tr('小组');
    final String? eyebrow = annual == null ? null : groupName;
    final String title = annual?.displayTitle ?? groupName;
    final String? yearLabel = annual == null
        ? null
        : tr(
            '${annual.displayYear} · 年度主题',
            '${annual.displayYear} · Annual theme',
          );
    // 字号放大时把图卡同步升高，避免 4:3 固定高度把文字挤爆。
    final double textScale = MediaQuery.textScalerOf(context)
        .scale(1)
        .clamp(1.0, 2.0)
        .toDouble();
    final double heroAspect = (4 / 3) / textScale;

    return Artwork(
      colors: const <Color>[Color(0xFF14322E), Color(0xFF2C6B3F)],
      // 没有年度主题时不要硬塞一张圣经图，回退成品牌绿渐变。
      imageUrl: annual == null
          ? null
          : (annual.imageUrl ?? 'assets/hero-bible.webp'),
      aspectRatio: heroAspect,
      overlay: Positioned.fill(
        child: DecoratedBox(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: <Color>[
                Color(0x1A000000),
                Color(0x33000000),
                Color(0xD9000000),
              ],
              stops: <double>[0, 0.45, 1],
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 14, 12, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    // 大字号时年份胶囊可以让位给右侧资料入口，
                    // 不要把这一行挤成横向溢出。
                    Expanded(
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: yearLabel == null
                            ? const SizedBox.shrink()
                            : Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: Colors.black.withValues(alpha: 0.26),
                                  borderRadius: AppRadius.pill,
                                ),
                                child: Text(
                                  yearLabel,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 11,
                                    height: 1.2,
                                    fontWeight: FontWeight.w600,
                                    color: Color(0xFFE7EEE7),
                                  ),
                                ),
                              ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    _AboutPill(onTap: onAboutTap),
                  ],
                ),
                const Spacer(),
                if (eyebrow != null) ...<Widget>[
                  Text(
                    eyebrow,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 0.4,
                      color: Color(0xFFCFD6CF),
                    ),
                  ),
                  const SizedBox(height: 5),
                ],
                Text(
                  title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 26,
                    height: 1.18,
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                  ),
                ),
                if (verse != null) ...<Widget>[
                  const SizedBox(height: 7),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      const Padding(
                        padding: EdgeInsets.only(top: 1),
                        child: Icon(
                          Icons.format_quote_rounded,
                          size: 15,
                          color: Color(0xFFCFD6CF),
                        ),
                      ),
                      const SizedBox(width: 5),
                      Expanded(
                        child: Text(
                          verse,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 12.5,
                            height: 1.5,
                            color: Color(0xFFCFD6CF),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
                if (leader != null) ...<Widget>[
                  const SizedBox(height: 9),
                  Row(
                    children: <Widget>[
                      const Icon(
                        Icons.person_outline,
                        size: 14,
                        color: Color(0xFFCFD6CF),
                      ),
                      const SizedBox(width: 5),
                      Expanded(
                        child: Text(
                          tr('组织：$leader', 'Organizer: $leader'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 12,
                            color: Color(0xFFCFD6CF),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 头卡右上角的小入口：小组资料仍可以进，但不再独占一栏。
class _AboutPill extends StatelessWidget {
  const _AboutPill({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    // 视觉上还是小胶囊，但把可点区域撑到 48 高，方便单手点。
    return SizedBox(
      height: 48,
      child: Material(
        color: Colors.transparent,
        borderRadius: AppRadius.pill,
        child: InkWell(
          borderRadius: AppRadius.pill,
          onTap: onTap,
          child: Center(
            child: Container(
              padding: const EdgeInsets.fromLTRB(10, 6, 7, 6),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.10),
                borderRadius: AppRadius.pill,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  const Icon(
                    Icons.info_outline,
                    size: 14,
                    color: Color(0xFFE7EEE7),
                  ),
                  const SizedBox(width: 5),
                  Text(
                    tr('小组资料', 'Group info'),
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      color: Color(0xFFE7EEE7),
                    ),
                  ),
                  const SizedBox(width: 1),
                  const Icon(
                    Icons.chevron_right,
                    size: 14,
                    color: Color(0xFFCFD6CF),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
