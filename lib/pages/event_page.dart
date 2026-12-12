import 'dart:async';

import 'package:add_2_calendar/add_2_calendar.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../data/api.dart';
import '../data/app_language.dart';
import '../data/format.dart';
import '../data/models.dart';
import '../data/reminder_scheduler.dart';
import '../data/session.dart';
import '../theme/app_theme.dart';
import '../widgets/app_widgets.dart';
import '../widgets/related_meetings.dart';
import '../widgets/web_page_view.dart';
import 'event_signup_page.dart';
import 'meeting_page.dart';
import 'staff_checkin_page.dart';
import 'ticket_page.dart';

/// 一场课堂活动：看时间地点、看名单、报名 / 改报名 / 取消。
/// 没有账号，一台手机一场活动只有一条报名；名额按人头算，满了进候补。
class EventPage extends StatefulWidget {
  const EventPage({super.key, required this.eventId});

  final int eventId;

  @override
  State<EventPage> createState() => _EventPageState();
}

class _EventPageState extends State<EventPage> {
  ClassEventDetail? _detail;
  bool _loading = true;
  bool _checkinBusy = false;
  Timer? _checkinTicker;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
    // 签到窗口可能在页面停留时刚好打开；每 30 秒轻轻刷新一次状态。
    _checkinTicker = Timer.periodic(const Duration(seconds: 30), (_) {
      if (!mounted) return;
      final ClassEventDetail? detail = _detail;
      if (detail == null ||
          !detail.checkinEnabled ||
          detail.hasEnded ||
          detail.mySignup?.checkedInAt != null) {
        return;
      }
      _load();
    });
  }

  @override
  void dispose() {
    _checkinTicker?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final ClassEventDetail detail = await Api.event(widget.eventId);
      if (!mounted) return;
      setState(() {
        _detail = detail;
        _error = null;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      // 定时刷新失败时保留当前页面，不因为一次网络抖动把详情换成错误页。
      if (_detail != null) return;
      setState(() {
        _error = apiErrorMessage(error);
        _loading = false;
      });
    }
  }

  void _snack(String message) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _checkin() async {
    final ClassEventDetail? detail = _detail;
    if (detail == null || _checkinBusy) return;
    setState(() => _checkinBusy = true);
    try {
      await Api.checkinEvent(detail.id);
      if (!mounted) return;
      await _load();
      if (!mounted) return;
      setState(() => _checkinBusy = false);
      _snack(tr('签到成功，愿你有美好的一天'));
    } catch (error) {
      if (!mounted) return;
      setState(() => _checkinBusy = false);
      _snack(apiErrorMessage(error));
    }
  }

  @override
  Widget build(BuildContext context) {
    final ClassEventDetail? detail = _detail;
    final bool showBar =
        !_loading &&
        _error == null &&
        detail != null &&
        (detail.signupOpen || detail.signupNotOpenYet) &&
        !detail.hasEnded;
    return Scaffold(
      appBar: AppBar(title: Text(detail?.summary.kindLabel ?? tr('活动'))),
      body: _body(),
      bottomNavigationBar: showBar ? _signupBar(detail) : null,
    );
  }

  /// 底部固定报名入口：报名是这一页最主要的动作，不能埋在正文里。
  Widget _signupBar(ClassEventDetail detail) {
    final EventSignup? signup = detail.mySignup;
    final bool signed = signup != null;
    final bool waiting = signup?.isWaiting == true;
    final bool notOpen = detail.signupNotOpenYet;
    final String openAt = fullDateTimeLabel(detail.signupOpensAt);
    final String party = signed
        ? (signup.guests.isEmpty
              ? signup.name
              : tr(
                  '${signup.name} + ${signup.guests.length} 位同行',
                  '${signup.name} + ${signup.guests.length} guests',
                ))
        : '';
    return Container(
      decoration: BoxDecoration(
        color: context.colors.surface,
        border: Border(
          top: BorderSide(
            color: context.colors.textSecondary.withValues(alpha: 0.14),
          ),
        ),
      ),
      child: SafeArea(
        top: false,
        minimum: const EdgeInsets.fromLTRB(20, 10, 20, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            if (signed) ...<Widget>[
              Row(
                children: <Widget>[
                  Icon(
                    waiting ? Icons.hourglass_empty : Icons.check_circle,
                    size: 16,
                    color: waiting
                        ? context.colors.warning
                        : context.colors.accent,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      waiting
                          ? tr('$party · 候补中', '$party · Waitlisted')
                          : tr('$party · 已报名', '$party · Signed up'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12.5,
                        color: context.colors.textSecondary,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
            ],
            TweenAnimationBuilder<double>(
              tween: Tween<double>(begin: 0.96, end: 1),
              duration: const Duration(milliseconds: 250),
              curve: Curves.easeOutBack,
              builder: (BuildContext context, double value, Widget? child) =>
                  Transform.scale(scale: value, child: child),
              child: SizedBox(
                width: double.infinity,
                height: 52,
                child: FilledButton.icon(
                  onPressed: notOpen
                      ? () => _snack(
                          tr(
                            '报名还没开放，$openAt 开放',
                            'Sign-up is not open yet. It opens $openAt.',
                          ),
                        )
                      : _openSignup,
                  style: notOpen
                      ? FilledButton.styleFrom(
                          backgroundColor: context.colors.textSecondary
                              .withValues(alpha: 0.18),
                          foregroundColor: context.colors.textSecondary,
                        )
                      : null,
                  icon: Icon(
                    notOpen
                        ? Icons.lock_clock_outlined
                        : signed
                        ? Icons.edit_outlined
                        : Icons.how_to_reg_outlined,
                    size: 19,
                  ),
                  label: Text(
                    notOpen
                        ? tr('$openAt 开放报名', 'Sign-up opens $openAt')
                        : signed
                        ? tr('修改报名信息', 'Edit sign-up')
                        : tr('立即报名'),
                    style: const TextStyle(
                      fontSize: 15.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// 进报名页；回来只认结果，具体提示按“新增 / 修改 / 候补 / 取消”分开。
  Future<void> _openSignup() async {
    final ClassEventDetail? detail = _detail;
    if (detail == null) return;
    final bool hadSignup = detail.mySignup != null;
    final String? result = await Navigator.of(context).push<String>(
      MaterialPageRoute<String>(
        builder: (BuildContext _) => EventSignupPage(detail: detail),
      ),
    );
    if (!mounted || result == null) return;
    await _load();
    if (!mounted) return;
    unawaited(ReminderScheduler.instance.sync());
    if (result == 'cancelled') {
      _snack(tr('已取消报名'));
    } else if (result == 'waitlist') {
      _snack(tr('名额满了，已进候补名单'));
    } else {
      _snack(hadSignup ? tr('已更新报名') : tr('报名成功'));
    }
  }

  Widget _body() {
    if (_loading) return const ListSkeleton(count: 3);
    if (_error != null) {
      return ErrorView(
        message: _error!,
        onRetry: () {
          setState(() {
            _loading = true;
            _error = null;
          });
          _load();
        },
      );
    }
    final ClassEventDetail detail = _detail!;
    final ClassEventSummary summary = detail.summary;
    // 底部有固定报名按钮时留出空间，正文最后一块不要被挡。
    final bool barVisible =
        (detail.signupOpen || detail.signupNotOpenYet) &&
        !detail.hasEnded;
    return ListView(
      padding: EdgeInsets.fromLTRB(20, 14, 20, barVisible ? 120 : 40),
      children: <Widget>[
        Text(
          detail.title,
          style: const TextStyle(
            fontSize: 25,
            height: 1.35,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 10,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: <Widget>[
            _EventStatusChip(summary: summary),
            OutlinedButton.icon(
              onPressed: () => _shareEvent(detail),
              icon: const Icon(Icons.ios_share, size: 17),
              label: Text(tr('分享活动')),
            ),
            if (detail.mySignup != null)
              OutlinedButton.icon(
                onPressed: () => _openTicket(detail),
                icon: const Icon(Icons.confirmation_number_outlined, size: 17),
                label: Text(tr('入场券', 'Ticket')),
              ),
            if (detail.staffCheckin)
              FilledButton.icon(
                onPressed: () => _openStaffCheckin(detail),
                icon: const Icon(Icons.qr_code_scanner, size: 17),
                label: Text(tr('签到台', 'Check-in')),
              ),
            if (summary.startsAt != null &&
                !summary.isCancelled &&
                !summary.isPostponed)
              OutlinedButton.icon(
                onPressed: () => _addToCalendar(detail),
                icon: const Icon(Icons.calendar_month_outlined, size: 17),
                label: Text(tr('添加到日历')),
              ),
          ],
        ),
        if (summary.isCancelled || summary.isPostponed) ...<Widget>[
          const SizedBox(height: 14),
          _EventBanner(
            color: summary.isCancelled
                ? context.colors.danger
                : context.colors.warning,
            icon: summary.isCancelled
                ? Icons.cancel_outlined
                : Icons.update_outlined,
            text: (summary.statusNote?.trim().isNotEmpty ?? false)
                ? summary.statusNote!.trim()
                : summary.isCancelled
                ? tr('这场活动已经取消，报名和签到已关闭。')
                : tr('这场活动已经延期，新的时间请留意后续通知。'),
          ),
        ],
        if (detail.images.isNotEmpty) ...<Widget>[
          const SizedBox(height: 16),
          _images(detail.images),
        ],
        if (summary.checkinEnabled) ...<Widget>[
          const SizedBox(height: 16),
          _checkinCard(detail),
        ],
        const SizedBox(height: 18),
        Container(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
          decoration: BoxDecoration(
            color: context.colors.surface,
            borderRadius: AppRadius.card,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              _meta(
                Icons.schedule_outlined,
                eventTimeLabel(detail.startsAt, detail.endsAt),
              ),
              if (detail.navigationText.isNotEmpty) ...<Widget>[
                const SizedBox(height: 10),
                _navigationMeta(detail),
              ],
              if (detail.fee != null) ...<Widget>[
                const SizedBox(height: 10),
                _meta(
                  Icons.payments_outlined,
                  tr('费用：${detail.fee}', 'Fee: ${detail.fee}'),
                ),
              ],
              if (detail.contact != null) ...<Widget>[
                const SizedBox(height: 10),
                _contactRow(detail.contact!),
              ],
              if (detail.signupNotOpenYet) ...<Widget>[
                const SizedBox(height: 10),
                _meta(
                  Icons.event_available_outlined,
                  tr(
                    '报名开放 ${fullDateTimeLabel(detail.signupOpensAt)}',
                    'Sign-up opens ${fullDateTimeLabel(detail.signupOpensAt)}',
                  ),
                ),
              ],
              if (detail.signupDeadline != null) ...<Widget>[
                const SizedBox(height: 10),
                _meta(
                  Icons.event_busy_outlined,
                  tr(
                    '报名截止 ${fullDateTimeLabel(detail.signupDeadline)}',
                    'Sign-up closes ${fullDateTimeLabel(detail.signupDeadline)}',
                  ),
                ),
              ],
            ],
          ),
        ),
        if (detail.description != null) ...<Widget>[
          const SizedBox(height: 16),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: context.colors.surface,
              borderRadius: AppRadius.card,
            ),
            child: Text(
              detail.description!,
              style: const TextStyle(fontSize: 14.5, height: 1.75),
            ),
          ),
        ],
        if (detail.links.isNotEmpty) ...<Widget>[
          const SizedBox(height: 16),
          _links(detail.links),
        ],
        if (detail.updates.isNotEmpty) ...<Widget>[
          const SizedBox(height: 26),
          Text(
            tr('活动通知'),
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 10),
          Container(
            decoration: BoxDecoration(
              color: context.colors.surface,
              borderRadius: AppRadius.card,
            ),
            child: Column(
              children: <Widget>[
                for (int i = 0; i < detail.updates.length; i += 1) ...<Widget>[
                  if (i > 0)
                    Divider(
                      height: 1,
                      color: context.colors.textSecondary.withValues(
                        alpha: 0.12,
                      ),
                    ),
                  _eventUpdateRow(detail.updates[i]),
                ],
              ],
            ),
          ),
        ],
        if (detail.hasEnded) ...<Widget>[
          const SizedBox(height: 16),
          _EventBanner(
            color: context.colors.textSecondary,
            icon: Icons.event_busy_outlined,
            text: detail.summary.endedBanner,
          ),
        ] else if (detail.deadlinePassed) ...<Widget>[
          const SizedBox(height: 16),
          _EventBanner(
            color: context.colors.warning,
            icon: Icons.lock_clock_outlined,
            text: tr('报名已经截止了，要改请联系组织者。'),
          ),
        ],
        if (detail.mySignup?.isWaiting == true &&
            !detail.deadlinePassed &&
            !detail.hasEnded) ...<Widget>[
          const SizedBox(height: 16),
          _EventBanner(
            color: context.colors.info,
            icon: Icons.hourglass_empty,
            text: tr('你在候补名单里，有人取消会自动转正。'),
          ),
        ],
        if (detail.full &&
            detail.mySignup == null &&
            !detail.deadlinePassed &&
            !detail.hasEnded) ...<Widget>[
          const SizedBox(height: 16),
          _EventBanner(
            color: context.colors.warning,
            icon: Icons.groups_outlined,
            text: tr('名额已经满了，现在报名会先放进候补。'),
          ),
        ],
        if (detail.rosterPublic && detail.roster.isNotEmpty) ...<Widget>[
          const SizedBox(height: 28),
          Text(
            tr('报名名单'),
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 10),
          Container(
            decoration: BoxDecoration(
              color: context.colors.surface,
              borderRadius: AppRadius.card,
            ),
            child: Column(
              children: <Widget>[
                for (int i = 0; i < detail.roster.length; i += 1) ...<Widget>[
                  if (i > 0)
                    Divider(
                      height: 1,
                      color: context.colors.textSecondary.withValues(
                        alpha: 0.12,
                      ),
                    ),
                  _rosterRow(detail.roster[i]),
                ],
              ],
            ),
          ),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              onPressed: () => openExternal(
                context,
                'mailto:contact@gracelink.cc?subject=QJW%20roster%20report',
              ),
              icon: Icon(
                Icons.flag_outlined,
                size: 15,
                color: context.colors.textSecondary,
              ),
              label: Text(
                tr('发现不当内容？举报给组织者'),
                style: TextStyle(
                  fontSize: 11.5,
                  color: context.colors.textSecondary,
                ),
              ),
            ),
          ),
        ],
        if (detail.relatedMeetings.isNotEmpty) ...<Widget>[
          const SizedBox(height: 28),
          RelatedMeetingsSection(
            meetings: detail.relatedMeetings,
            onTap: _openMeeting,
          ),
        ],
        // 报名表单已经搬进单独的报名页；这里只在报名关闭后保留只读卡片。
        if ((!detail.signupOpen || detail.hasEnded) &&
            detail.mySignup != null) ...<Widget>[
          const SizedBox(height: 26),
          _readonlySignup(detail.mySignup!),
        ],
      ],
    );
  }

  String _assetUrl(String url) {
    if (url.startsWith('http://') || url.startsWith('https://')) return url;
    return '${AppSession.baseUrl}$url';
  }

  Widget _images(List<EventAsset> images) {
    final double singleWidth = MediaQuery.sizeOf(context).width - 40;
    return SizedBox(
      height: 210,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: images.length,
        separatorBuilder: (BuildContext _, int _) => const SizedBox(width: 10),
        itemBuilder: (BuildContext context, int index) {
          final EventAsset asset = images[index];
          final String url = _assetUrl(asset.url);
          return GestureDetector(
            onTap: () => _openImage(images, index),
            child: ClipRRect(
              borderRadius: AppRadius.card,
              child: CachedNetworkImage(
                imageUrl: url,
                httpHeaders: imageHeaders(url),
                width: images.length == 1 ? singleWidth : 278,
                height: 210,
                fit: BoxFit.cover,
                placeholder: (BuildContext _, String _) => Container(
                  color: context.colors.surface,
                  child: const Center(
                    child: SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  ),
                ),
                errorWidget: (BuildContext _, String _, Object _) => Container(
                  color: context.colors.surface,
                  child: Icon(
                    Icons.broken_image_outlined,
                    color: context.colors.textSecondary,
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  void _openImage(List<EventAsset> images, int index) {
    final EventAsset asset = images[index];
    final String url = _assetUrl(asset.url);
    showDialog<void>(
      context: context,
      barrierColor: Colors.black87,
      builder: (BuildContext dialogContext) => Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.all(12),
        child: SizedBox(
          width: MediaQuery.sizeOf(dialogContext).width - 24,
          height: MediaQuery.sizeOf(dialogContext).height * 0.78,
          child: Stack(
            children: <Widget>[
              Positioned.fill(
                child: InteractiveViewer(
                  minScale: 1,
                  maxScale: 4,
                  child: CachedNetworkImage(
                    imageUrl: url,
                    httpHeaders: imageHeaders(url),
                    fit: BoxFit.contain,
                    placeholder: (BuildContext _, String _) => const Center(
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                    errorWidget: (BuildContext _, String _, Object _) =>
                        const Center(
                          child: Icon(
                            Icons.broken_image_outlined,
                            color: Colors.white70,
                            size: 40,
                          ),
                        ),
                  ),
                ),
              ),
              Positioned(
                top: 0,
                right: 0,
                child: IconButton(
                  onPressed: () => Navigator.of(dialogContext).pop(),
                  icon: const Icon(Icons.close, color: Colors.white),
                  tooltip: tr('关闭'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _links(List<EventAsset> links) {
    return Container(
      decoration: BoxDecoration(
        color: context.colors.surface,
        borderRadius: AppRadius.card,
      ),
      child: Column(
        children: <Widget>[
          for (int i = 0; i < links.length; i += 1) ...<Widget>[
            if (i > 0)
              Divider(
                height: 1,
                color: context.colors.textSecondary.withValues(alpha: 0.12),
              ),
            ListTile(
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 16,
                vertical: 2,
              ),
              leading: Icon(Icons.link, color: context.colors.accent, size: 20),
              title: Text(
                links[i].title?.trim().isNotEmpty == true
                    ? links[i].title!
                    : links[i].url,
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
              subtitle: Text(
                links[i].url,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  color: context.colors.textSecondary,
                ),
              ),
              trailing: Icon(
                Icons.open_in_new,
                size: 18,
                color: context.colors.textSecondary,
              ),
              onTap: () => openExternal(context, links[i].url),
            ),
          ],
        ],
      ),
    );
  }

  Widget _checkinCard(ClassEventDetail detail) {
    final EventSignup? signup = detail.mySignup;
    final bool going = signup?.status == 'going';
    final bool waiting = signup?.status == 'waitlist';
    final DateTime? checkedInAt = signup?.checkedInAt;
    final DateTime now = DateTime.now();
    final DateTime? opensAt = detail.checkinOpensAt;
    final bool beforeOpen = opensAt != null && now.isBefore(opensAt);
    final bool canCheckin =
        detail.checkinOpen &&
        going &&
        checkedInAt == null &&
        !detail.staffRequired;
    final bool done = checkedInAt != null;

    final String title;
    final String subtitle;
    if (done) {
      final bool verified = signup?.isVerified ?? false;
      title = verified ? tr('已核验') : tr('已登记');
      subtitle = verified
          ? tr(
              '核验时间 ${fullDateTimeLabel(checkedInAt)}',
              'Verified ${fullDateTimeLabel(checkedInAt)}',
            )
          : tr(
              '登记时间 ${fullDateTimeLabel(checkedInAt)}',
              'Registered ${fullDateTimeLabel(checkedInAt)}',
            );
    } else if (waiting) {
      title = tr('活动签到');
      subtitle = tr('你在候补名单里，转正后才能签到。');
    } else if (!going) {
      title = tr('活动签到');
      subtitle = tr('报名后才能签到。');
    } else if (detail.checkinOpen && detail.staffRequired) {
      title = tr('签到员核验');
      subtitle = tr('到门口把票给签到员扫一下；没带手机也可以让签到员在名单里点签到。');
    } else if (detail.checkinOpen) {
      title = tr('活动签到');
      subtitle = tr('点一下确认你已到场，同行人会一起签到。');
    } else if (beforeOpen) {
      title = tr('活动签到');
      subtitle = tr(
        '签到将在 ${fullDateTimeLabel(opensAt)} 开放。',
        'Check-in opens ${fullDateTimeLabel(opensAt)}.',
      );
    } else {
      title = tr('活动签到');
      subtitle = detail.staffRequired
          ? tr(
              '签到窗口已结束；迟到了可以找签到员补签。',
              'The check-in window has closed; ask a staff member to check you in.',
            )
          : tr('签到已经结束了。');
    }

    final Color accent = context.colors.accent;
    final String party = signup == null
        ? ''
        : signup.guests.isEmpty
        ? signup.name
        : tr(
            '${signup.name} + ${signup.guests.length} 位同行',
            '${signup.name} + ${signup.guests.length} guests',
          );

    return Container(
      padding: const EdgeInsets.fromLTRB(16, 15, 16, 15),
      decoration: BoxDecoration(
        color: done
            ? accent.withValues(alpha: 0.1)
            : context.colors.surface,
        borderRadius: AppRadius.card,
        border: Border.all(
          color: accent.withValues(alpha: done ? 0.35 : 0.2),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(
                done ? Icons.check_circle : Icons.how_to_reg_outlined,
                color: accent,
                size: 22,
              ),
              const SizedBox(width: 9),
              Text(
                title,
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: accent,
                ),
              ),
              if (party.isNotEmpty) ...<Widget>[
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    party,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.end,
                    style: TextStyle(
                      fontSize: 12.5,
                      color: context.colors.textSecondary,
                    ),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 6),
          Text(
            subtitle,
            style: TextStyle(
              fontSize: 13,
              height: 1.5,
              color: context.colors.textSecondary,
            ),
          ),
          if (canCheckin) ...<Widget>[
            const SizedBox(height: 13),
            SizedBox(
              width: double.infinity,
              height: 58,
              child: FilledButton.icon(
                onPressed: _checkinBusy ? null : _checkin,
                icon: _checkinBusy
                    ? const SizedBox(
                        width: 19,
                        height: 19,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.check, size: 22),
                label: Text(
                  _checkinBusy
                      ? tr('正在签到…', 'Checking in…')
                      : tr('我到了', 'I am here'),
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                style: FilledButton.styleFrom(
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  void _openTicket(ClassEventDetail detail) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (BuildContext _) => TicketPage(eventId: detail.id),
      ),
    );
  }

  Future<void> _openStaffCheckin(ClassEventDetail detail) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (BuildContext _) => StaffCheckinPage(
          eventId: detail.id,
          title: detail.title,
          allowGuests: detail.allowGuests,
        ),
      ),
    );
    if (!mounted) return;
    // 签到台里可能改了到场状态，回来顺手刷新一下。
    _load();
  }

  void _openMeeting(RelatedMeeting meeting) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (BuildContext _) => MeetingPage(meetingId: meeting.id),
      ),
    );
  }

  Rect? _shareOrigin() {
    final RenderBox? box = context.findRenderObject() as RenderBox?;
    if (box == null) return null;
    return box.localToGlobal(Offset.zero) & box.size;
  }

  /// 分享的是那张网页本身（系统链接项），不是一段文字。
  /// 链接由服务端生成，带随机 token，按 id 猜不到。
  Future<void> _shareEvent(ClassEventDetail detail) async {
    final String url;
    try {
      url = await Api.eventShareUrl(detail.id);
    } catch (_) {
      if (!mounted) return;
      _snack(tr('分享链接生成失败，请稍后再试'));
      return;
    }
    if (!mounted) return;
    try {
      final ShareResult result = await SharePlus.instance.share(
        ShareParams(
          uri: Uri.parse(url),
          subject: detail.title,
          title: detail.title,
          sharePositionOrigin: _shareOrigin(),
        ),
      );
      if (!mounted) return;
      if (result.status == ShareResultStatus.unavailable) {
        await Clipboard.setData(ClipboardData(text: url));
        if (!mounted) return;
        _snack(tr('分享面板用不了，链接已复制'));
      }
    } catch (_) {
      if (!mounted) return;
      _snack(tr('分享面板暂时打不开，请再试一次'));
    }
  }

  /// 打开手机上的日历，把这场活动填进「新建日程」里；用户在日历里按保存才算加好。
  /// 以前是生成 .ics 再走分享面板，手机上看起来像“分享一个文件”，不是要的效果。
  Future<void> _addToCalendar(ClassEventDetail detail) async {
    final DateTime? start = detail.startsAt;
    if (start == null) {
      _snack(tr('这场活动还没有确定时间'));
      return;
    }
    final DateTime from = start.toLocal();
    final DateTime to = (detail.endsAt ?? start.add(const Duration(hours: 3)))
        .toLocal();
    final String notes = <String>[
      if (detail.description != null) detail.description!,
      if (detail.statusNote != null) detail.statusNote!,
    ].join('\n\n').trim();
    try {
      final bool opened = await Add2Calendar.addEvent2Cal(
        Event(
          title: detail.title,
          description: notes.isEmpty ? null : notes,
          location: detail.navigationText.isEmpty
              ? null
              : detail.navigationText,
          startDate: from,
          endDate: to,
        ),
      );
      if (!mounted || opened) return;
      _snack(
        tr(
          '没有找到日历 App，请先装一个日历',
          'No calendar app found. Please install a calendar app first.',
        ),
      );
    } catch (_) {
      if (!mounted) return;
      _snack(tr('日历打不开，请稍后再试', 'Could not open the calendar. Try again later.'));
    }
  }

  Future<void> _chooseEventMap(ClassEventDetail detail) async {
    final String address = detail.navigationText;
    if (address.isEmpty) return;
    final MeetingMapApp? selected = await showModalBottomSheet<MeetingMapApp>(
      context: context,
      showDragHandle: true,
      builder: (BuildContext sheetContext) => SafeArea(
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
            ListTile(
              leading: const Icon(Icons.navigation_rounded),
              title: Text(tr('高德地图', 'Amap')),
              onTap: () => Navigator.of(sheetContext).pop(MeetingMapApp.amap),
            ),
            ListTile(
              leading: const Icon(Icons.map_rounded),
              title: Text(tr('百度地图', 'Baidu Maps')),
              onTap: () => Navigator.of(sheetContext).pop(MeetingMapApp.baidu),
            ),
            ListTile(
              leading: const Icon(Icons.public_rounded),
              title: Text(tr('Google 地图', 'Google Maps')),
              onTap: () =>
                  Navigator.of(sheetContext).pop(MeetingMapApp.google),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (selected == null || !mounted) return;
    final bool opened = await _launchEventMap(selected, address);
    if (!opened && mounted) {
      _snack(tr('地图暂时打不开，请稍后再试'));
    }
  }

  Future<bool> _launchEventMap(MeetingMapApp app, String address) async {
    final String query = Uri.encodeComponent(address);
    final List<String> targets = switch (app) {
      MeetingMapApp.amap => <String>[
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

  Widget _navigationMeta(ClassEventDetail detail) {
    return InkWell(
      onTap: () => _chooseEventMap(detail),
      borderRadius: AppRadius.cover,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Icon(Icons.place_outlined, size: 16, color: context.colors.accent),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                detail.place ?? detail.navigationText,
                style: TextStyle(
                  fontSize: 13,
                  height: 1.5,
                  color: context.colors.accent,
                ),
              ),
            ),
            Icon(Icons.navigation_rounded, size: 18, color: context.colors.accent),
          ],
        ),
      ),
    );
  }

  /// 负责人联系方式：手机号拨号、邮箱走 mailto、网址用内置浏览器打开。
  Widget _contactRow(String contact) {
    final _ContactKind kind = _contactKind(contact);
    final IconData icon = kind == _ContactKind.phone
        ? Icons.phone_outlined
        : kind == _ContactKind.email
        ? Icons.mail_outline
        : Icons.link;
    return InkWell(
      onTap: () => _openContact(contact),
      borderRadius: AppRadius.cover,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(
          children: <Widget>[
            Icon(icon, size: 16, color: context.colors.accent),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                contact,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 13, color: context.colors.accent),
              ),
            ),
            Icon(Icons.chevron_right, size: 18, color: context.colors.accent),
          ],
        ),
      ),
    );
  }

  Future<void> _openContact(String value) async {
    final String text = value.trim();
    if (text.isEmpty) return;
    final _ContactKind kind = _contactKind(text);
    if (kind == _ContactKind.link) {
      final String url =
          text.startsWith('http://') || text.startsWith('https://')
          ? text
          : 'https://$text';
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (BuildContext _) => Scaffold(
            appBar: AppBar(title: Text(tr('活动负责人'))),
            body: WebPageView(url: url),
          ),
        ),
      );
      return;
    }
    final Uri uri = kind == _ContactKind.email
        ? Uri(scheme: 'mailto', path: text)
        : Uri(scheme: 'tel', path: text.replaceAll(RegExp(r'[^0-9+]'), ''));
    bool opened = false;
    try {
      opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      opened = false;
    }
    if (!opened && mounted) {
      _snack(tr('没有找到能打开这个联系方式的 App'));
    }
  }

  Widget _meta(IconData icon, String text) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Icon(icon, size: 16, color: context.colors.textSecondary),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            text,
            style: TextStyle(
              fontSize: 13,
              height: 1.5,
              color: context.colors.textSecondary,
            ),
          ),
        ),
      ],
    );
  }

  Widget _eventUpdateRow(EventUpdate update) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            update.title,
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
          ),
          if (update.createdAt != null) ...<Widget>[
            const SizedBox(height: 3),
            Text(
              dateTimeLabel(update.createdAt),
              style: TextStyle(
                fontSize: 11.5,
                color: context.colors.textSecondary,
              ),
            ),
          ],
          if (update.body != null && update.body!.trim().isNotEmpty) ...<Widget>[
            const SizedBox(height: 6),
            Text(
              update.body!.trim(),
              style: const TextStyle(fontSize: 13.5, height: 1.65),
            ),
          ],
        ],
      ),
    );
  }

  Widget _rosterRow(EventRosterEntry entry) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Icon(
            Icons.person_outline,
            size: 18,
            color: context.colors.textSecondary,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  entry.name,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (entry.guests.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 3),
                  Text(
                    tr(
                      '同行：${entry.guests.join('、')}',
                      'With: ${entry.guests.join(', ')}',
                    ),
                    style: TextStyle(
                      fontSize: 12.5,
                      color: context.colors.textSecondary,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _readonlySignup(EventSignup signup) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: context.colors.surface,
        borderRadius: AppRadius.card,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            tr('你的报名'),
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 10),
          Text(
            signup.guests.isEmpty
                ? signup.name
                : tr(
                    '${signup.name}，同行：${signup.guests.join('、')}',
                    '${signup.name}, with ${signup.guests.join(', ')}',
                  ),
            style: const TextStyle(fontSize: 14, height: 1.6),
          ),
          if (signup.contact != null) ...<Widget>[
            const SizedBox(height: 6),
            Text(
              tr('联系方式：${signup.contact}', 'Contact: ${signup.contact}'),
              style: TextStyle(
                fontSize: 12.5,
                color: context.colors.textSecondary,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

enum _ContactKind { phone, email, link }

_ContactKind _contactKind(String value) {
  final String text = value.trim();
  if (text.startsWith('http://') || text.startsWith('https://')) {
    return _ContactKind.link;
  }
  if (text.contains('@') && !text.contains(' ')) return _ContactKind.email;
  final String digits = text.replaceAll(RegExp(r'[^0-9]'), '');
  if (digits.length >= 5) return _ContactKind.phone;
  return _ContactKind.link;
}

class _EventStatusChip extends StatelessWidget {
  const _EventStatusChip({required this.summary});

  final ClassEventSummary summary;

  @override
  Widget build(BuildContext context) {
    Color color = context.colors.textSecondary;
    if (summary.isCancelled) {
      color = context.colors.danger;
    } else if (summary.isPostponed) {
      color = context.colors.warning;
    } else if (summary.hasEnded) {
      color = context.colors.textSecondary;
    } else if (summary.iAmGoing) {
      color = context.colors.accent;
    } else if (summary.iAmWaiting) {
      color = context.colors.warning;
    } else if (summary.deadlinePassed) {
      color = context.colors.textSecondary;
    } else if (summary.full) {
      color = context.colors.danger;
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: const BorderRadius.all(Radius.circular(20)),
      ),
      child: Text(
        summary.statusLabel,
        style: TextStyle(fontSize: 11.5, color: color),
      ),
    );
  }
}

class _EventBanner extends StatelessWidget {
  const _EventBanner({
    required this.color,
    required this.icon,
    required this.text,
  });

  final Color color;
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: AppRadius.cover,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Icon(icon, size: 18, color: color),
          const SizedBox(width: 9),
          Expanded(
            child: Text(
              text,
              style: TextStyle(fontSize: 13, height: 1.55, color: color),
            ),
          ),
        ],
      ),
    );
  }
}
