import 'dart:async';
import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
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
  bool _busy = false;
  bool _checkinBusy = false;
  Timer? _checkinTicker;
  String? _error;

  final TextEditingController _nameController = TextEditingController();
  final TextEditingController _contactController = TextEditingController();
  final TextEditingController _noteController = TextEditingController();
  final List<TextEditingController> _guestControllers =
      <TextEditingController>[];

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
      _load(syncForm: false);
    });
  }

  @override
  void dispose() {
    _checkinTicker?.cancel();
    for (final TextEditingController controller in _guestControllers) {
      controller.dispose();
    }
    _nameController.dispose();
    _contactController.dispose();
    _noteController.dispose();
    super.dispose();
  }

  Future<void> _load({bool syncForm = true}) async {
    try {
      final ClassEventDetail detail = await Api.event(widget.eventId);
      if (!mounted) return;
      // 定时刷新只更新签到状态，不能覆盖用户正在编辑的报名表单。
      if (syncForm) _applySignup(detail.mySignup);
      setState(() {
        _detail = detail;
        _error = null;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      // 定时刷新失败时保留当前页面，不因为一次网络抖动把详情换成错误页。
      if (!syncForm && _detail != null) return;
      setState(() {
        _error = apiErrorMessage(error);
        _loading = false;
      });
    }
  }

  /// 只有「改自己的报名」才把上次填的带出来；
  /// 第一次报名一律空白，因为每场活动来的人可能不一样。
  void _applySignup(EventSignup? signup) {
    _nameController.text = signup?.name ?? '';
    _contactController.text = signup?.contact ?? '';
    _noteController.text = signup?.note ?? '';
    for (final TextEditingController controller in _guestControllers) {
      controller.dispose();
    }
    _guestControllers.clear();
    for (final String guest in signup?.guests ?? const <String>[]) {
      _guestControllers.add(TextEditingController(text: guest));
    }
  }

  void _snack(String message) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  void _addGuest() {
    if (_guestControllers.length >= 3) {
      _snack(tr('最多带 3 位同行人'));
      return;
    }
    setState(() {
      _guestControllers.add(TextEditingController());
    });
  }

  void _removeGuest(int index) {
    setState(() {
      _guestControllers.removeAt(index).dispose();
    });
  }

  Future<void> _submit() async {
    final ClassEventDetail? detail = _detail;
    if (detail == null || _busy) return;
    final String name = _nameController.text.trim();
    if (name.isEmpty) {
      _snack(tr('请先填写姓名'));
      return;
    }
    if (detail.askContact && _contactController.text.trim().isEmpty) {
      _snack(tr('请填写联系方式'));
      return;
    }
    final bool hadSignup = detail.mySignup != null;
    final List<String> guests = _guestControllers
        .map((TextEditingController controller) => controller.text.trim())
        .where((String guest) => guest.isNotEmpty)
        .toList(growable: false);
    setState(() => _busy = true);
    try {
      final String status = await Api.signupEvent(
        detail.id,
        name: name,
        guests: guests,
        contact: _contactController.text.trim(),
        note: _noteController.text.trim(),
      );
      if (!mounted) return;
      await _load();
      if (!mounted) return;
      setState(() => _busy = false);
      if (status == 'waitlist') {
        _snack(hadSignup ? tr('已保存，还在候补名单里') : tr('名额满了，已进候补名单'));
      } else {
        _snack(hadSignup ? tr('已更新报名') : tr('报名成功'));
      }
      // 报名状态变了，马上重排活动提醒（候补转正也靠下一次同步）
      unawaited(ReminderScheduler.instance.sync());
    } catch (error) {
      if (!mounted) return;
      setState(() => _busy = false);
      _snack(apiErrorMessage(error));
    }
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

  Future<void> _cancelSignup() async {
    final ClassEventDetail? detail = _detail;
    if (detail == null || _busy) return;
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: Text(tr('取消报名？')),
        content: Text(tr('取消后名额会立刻放出来，候补的人可能自动转正。确定取消吗？')),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(tr('再想想')),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(tr('取消报名')),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _busy = true);
    try {
      await Api.cancelEvent(detail.id);
      if (!mounted) return;
      await _load();
      if (!mounted) return;
      setState(() => _busy = false);
      _snack(tr('已取消报名'));
      unawaited(ReminderScheduler.instance.sync());
    } catch (error) {
      if (!mounted) return;
      setState(() => _busy = false);
      _snack(apiErrorMessage(error));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(_detail?.summary.kindLabel ?? tr('活动'))),
      body: _body(),
    );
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
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 40),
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
        const SizedBox(height: 26),
        if (detail.signupOpen && !detail.hasEnded)
          _signupForm(detail)
        else if (detail.mySignup != null)
          _readonlySignup(detail.mySignup!),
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
    _load(syncForm: false);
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

  String _shareText(ClassEventDetail detail) {
    final StringBuffer text = StringBuffer(detail.title);
    text.writeln();
    text.writeln(eventTimeLabel(detail.startsAt, detail.endsAt));
    if (detail.place != null && detail.place!.trim().isNotEmpty) {
      text.writeln(tr('地点：${detail.place}', 'Place: ${detail.place}'));
    }
    if (detail.isCancelled || detail.isPostponed) {
      text.writeln(
        detail.isCancelled
            ? tr('状态：活动已取消')
            : tr('状态：活动已延期'),
      );
      if (detail.statusNote != null && detail.statusNote!.trim().isNotEmpty) {
        text.writeln(detail.statusNote!.trim());
      }
    }
    if (detail.description != null && detail.description!.trim().isNotEmpty) {
      text.writeln();
      text.write(detail.description!.trim());
    }
    return text.toString().trim();
  }

  Future<void> _shareEvent(ClassEventDetail detail) async {
    final String text = _shareText(detail);
    try {
      final ShareResult result = await SharePlus.instance.share(
        ShareParams(
          text: text,
          subject: detail.title,
          title: detail.title,
          sharePositionOrigin: _shareOrigin(),
        ),
      );
      if (!mounted) return;
      if (result.status == ShareResultStatus.unavailable) {
        await Clipboard.setData(ClipboardData(text: text));
        if (!mounted) return;
        _snack(tr('分享面板用不了，活动信息已复制'));
      }
    } catch (_) {
      if (!mounted) return;
      _snack(tr('分享面板暂时打不开，请再试一次'));
    }
  }

  Future<void> _addToCalendar(ClassEventDetail detail) async {
    final DateTime? start = detail.startsAt;
    if (start == null) {
      _snack(tr('这场活动还没有确定时间'));
      return;
    }
    try {
      final Directory temp = await getTemporaryDirectory();
      final File file = File(
        '${temp.path}/qjw_event_${detail.id}_${DateTime.now().millisecondsSinceEpoch}.ics',
      );
      await file.writeAsString(_icsFor(detail), flush: true);
      if (!mounted) return;
      final ShareResult result = await SharePlus.instance.share(
        ShareParams(
          files: <XFile>[XFile(file.path, mimeType: 'text/calendar')],
          subject: detail.title,
          title: detail.title,
          sharePositionOrigin: _shareOrigin(),
        ),
      );
      if (!mounted) return;
      if (result.status == ShareResultStatus.unavailable) {
        _snack(tr('日历文件分享不了，请再试一次'));
      }
    } catch (_) {
      if (!mounted) return;
      _snack(tr('日历文件生成失败，请再试一次'));
    }
  }

  String _icsFor(ClassEventDetail detail) {
    final DateTime start = detail.startsAt!;
    final DateTime end =
        detail.endsAt ?? start.add(const Duration(hours: 3));
    final StringBuffer out = StringBuffer();
    out.writeln('BEGIN:VCALENDAR');
    out.writeln('VERSION:2.0');
    out.writeln('PRODID:-//QJW//Event//CN');
    out.writeln('CALSCALE:GREGORIAN');
    out.writeln('METHOD:PUBLISH');
    out.writeln('BEGIN:VEVENT');
    out.writeln('UID:qjw-event-${detail.id}@qingjiaowei');
    out.writeln('DTSTAMP:${_icsDate(DateTime.now())}');
    out.writeln('DTSTART:${_icsDate(start)}');
    out.writeln('DTEND:${_icsDate(end)}');
    out.writeln('SUMMARY:${_icsEscape(detail.title)}');
    final String location = detail.navigationText;
    if (location.isNotEmpty) {
      out.writeln('LOCATION:${_icsEscape(location)}');
    }
    final StringBuffer description = StringBuffer();
    if (detail.description != null) description.writeln(detail.description);
    if (detail.statusNote != null) description.writeln(detail.statusNote);
    if (description.isNotEmpty) {
      out.writeln('DESCRIPTION:${_icsEscape(description.toString().trim())}');
    }
    if (detail.isCancelled) out.writeln('STATUS:CANCELLED');
    out.writeln('END:VEVENT');
    out.writeln('END:VCALENDAR');
    return out.toString();
  }

  String _icsDate(DateTime value) {
    final DateTime utc = value.toUtc();
    String two(int n) => n.toString().padLeft(2, '0');
    return '${utc.year.toString().padLeft(4, '0')}${two(utc.month)}${two(utc.day)}'
        'T${two(utc.hour)}${two(utc.minute)}${two(utc.second)}Z';
  }

  String _icsEscape(String value) => value
      .replaceAll('\\', '\\\\')
      .replaceAll(';', '\\;')
      .replaceAll(',', '\\,')
      .replaceAll('\r\n', '\\n')
      .replaceAll('\n', '\\n');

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

  Widget _signupForm(ClassEventDetail detail) {
    final bool editing = detail.mySignup != null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          editing ? tr('修改报名') : tr('报名'),
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 10),
        Text(
          tr('你的姓名'),
          style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 8),
        _input(
          controller: _nameController,
          hint: tr('请填写姓名', 'Enter your name'),
          maxLength: 40,
        ),
        if (detail.allowGuests) ...<Widget>[
          const SizedBox(height: 18),
          Text(
            tr('同行人（最多 3 位）'),
            style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 8),
          for (int i = 0; i < _guestControllers.length; i += 1) ...<Widget>[
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: _input(
                      controller: _guestControllers[i],
                      hint: tr('同行人姓名'),
                      maxLength: 40,
                    ),
                  ),
                  IconButton(
                    onPressed: () => _removeGuest(i),
                    icon: const Icon(Icons.close, size: 19),
                    tooltip: tr('去掉这一位'),
                  ),
                ],
              ),
            ),
          ],
          if (_guestControllers.length < 3)
            TextButton.icon(
              onPressed: _addGuest,
              icon: const Icon(Icons.add, size: 18),
              label: Text(tr('加一位同行人')),
            ),
        ],
        if (detail.askContact) ...<Widget>[
          const SizedBox(height: 18),
          Text(
            tr('联系方式'),
            style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 8),
          _input(
            controller: _contactController,
            hint: tr('手机号或微信，只有组织者能看到'),
            maxLength: 60,
          ),
        ],
        const SizedBox(height: 18),
        Text(
          tr('备注（可留空）'),
          style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 8),
        _input(
          controller: _noteController,
          hint: tr('例如：需要接送、会晚到', 'e.g. need a ride, arriving late'),
          maxLength: 500,
          maxLines: 3,
        ),
        const SizedBox(height: 22),
        FilledButton(
          onPressed: _busy ? null : _submit,
          child: Text(_submitLabel(detail)),
        ),
        if (editing && detail.mySignup!.canCancel) ...<Widget>[
          const SizedBox(height: 6),
          Center(
            child: TextButton(
              onPressed: _busy ? null : _cancelSignup,
              child: Text(tr('取消报名')),
            ),
          ),
        ],
      ],
    );
  }

  String _submitLabel(ClassEventDetail detail) {
    if (detail.mySignup != null) return tr('保存修改');
    if (detail.full) return tr('加入候补');
    return tr('我要报名');
  }

  Widget _input({
    required TextEditingController controller,
    required String hint,
    required int maxLength,
    int maxLines = 1,
  }) {
    return TextField(
      controller: controller,
      maxLength: maxLength,
      maxLines: maxLines,
      textInputAction: maxLines > 1
          ? TextInputAction.newline
          : TextInputAction.done,
      decoration: InputDecoration(
        hintText: hint,
        counterText: '',
        filled: true,
        fillColor: context.colors.surface,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 15,
        ),
        border: OutlineInputBorder(
          borderRadius: AppRadius.cover,
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: AppRadius.cover,
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: AppRadius.cover,
          borderSide: BorderSide(color: context.colors.accent),
        ),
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
