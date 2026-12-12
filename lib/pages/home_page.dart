import 'dart:async';

import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

import '../data/api.dart';
import '../data/app_language.dart';
import '../data/app_route_observer.dart';
import '../data/audio_controller.dart' show AudioController, mediaUri;
import '../data/format.dart';
import '../data/models.dart';
import '../data/net_status.dart';
import '../data/popup_controller.dart';
import '../theme/app_theme.dart';
import '../widgets/app_widgets.dart';
import '../widgets/inline_video_player.dart';
import 'announcement_page.dart';
import 'meeting_page.dart';
import 'staff_checkin_page.dart';
import 'ticket_page.dart';

/// 首页：轮播（后台图片）+ 卡片。
/// 轮播的位置和是否显示都由后台决定；所有内容都来自后端。
class HomePage extends StatefulWidget {
  const HomePage({super.key, this.active = true});

  /// 当前是不是首页 Tab。切走后轮播视频要暂停。
  final bool active;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  late Future<HomeData> _future;

  @override
  void initState() {
    super.initState();
    _future = Api.home();
    _watchPopup(_future);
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
    final Future<HomeData> next = Api.home();
    setState(() => _future = next);
    _watchPopup(next);
    try {
      await next;
    } catch (_) {
      // 错误由 FutureBuilder 显示
    }
  }

  /// 首页数据到手后交给开屏提醒调度；缓存数据会被忽略。
  void _watchPopup(Future<HomeData> future) {
    unawaited(
      future
          .then<void>((HomeData data) {
            if (!mounted) return;
            PopupController.instance.submit(
              data.popup,
              fromCache: Api.lastHomeWasCached,
            );
          })
          .catchError((Object _) {}),
    );
  }

  void _openMeeting({int? id}) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (BuildContext _) => MeetingPage(meetingId: id),
      ),
    );
  }

  /// 首页横幅：有签到权限时一键开门。
  void _openStaffCheckin(StaffEventBrief event) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (BuildContext _) => StaffCheckinPage(
          eventId: event.id,
          title: event.title,
          allowGuests: event.allowGuests,
        ),
      ),
    );
  }

  /// 一次授权了好几场时，让用户挑进哪一场的签到台。
  Future<void> _pickStaffCheckin(List<StaffEventBrief> events) async {
    final StaffEventBrief? picked = await showModalBottomSheet<StaffEventBrief>(
      context: context,
      showDragHandle: true,
      builder: (BuildContext sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 0, 22, 6),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  tr('选择签到台', 'Choose an event'),
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
            for (final StaffEventBrief event in events)
              ListTile(
                leading: CircleAvatar(
                  radius: 18,
                  backgroundColor: context.colors.accent.withValues(
                    alpha: 0.14,
                  ),
                  child: Icon(
                    Icons.qr_code_scanner,
                    size: 19,
                    color: context.colors.accent,
                  ),
                ),
                title: Text(
                  event.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                subtitle: event.startsAt == null
                    ? null
                    : Text(
                        dayLabel(event.startsAt),
                        style: TextStyle(
                          fontSize: 12.5,
                          color: context.colors.textSecondary,
                        ),
                      ),
                trailing: Icon(
                  Icons.chevron_right,
                  size: 20,
                  color: context.colors.textSecondary,
                ),
                onTap: () => Navigator.of(sheetContext).pop(event),
              ),
            const SizedBox(height: 10),
          ],
        ),
      ),
    );
    if (picked == null || !mounted) return;
    _openStaffCheckin(picked);
  }

  void _openCard(HomeCard card, {required bool shareEnabled}) {
    if (card.hasVideo) {
      _openVideo(card, shareEnabled: shareEnabled);
      return;
    }
    if (card.meeting != null) {
      _openMeeting(id: card.meeting!.id);
    } else if (card.announcement != null) {
      _openAnnouncement(card.announcement!.id);
    }
  }

  void _openVideo(HomeCard card, {required bool shareEnabled}) {
    final String? url = card.videoUrl?.trim();
    if (url == null || url.isEmpty) return;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (BuildContext _) => VideoPlayerPage(
          url: url,
          title: card.displayTitle,
          shareEnabled: shareEnabled && card.shareEnabled,
          onCreateShareLink: shareEnabled && card.shareEnabled
              ? () => Api.shareVideo(cardId: card.id)
              : null,
        ),
      ),
    );
  }

  void _openTicket(int eventId) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (BuildContext _) => TicketPage(eventId: eventId),
      ),
    );
  }

  void _openAnnouncement(int id) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (BuildContext _) => AnnouncementPage(id: id),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<HomeData>(
      future: _future,
      builder: (BuildContext context, AsyncSnapshot<HomeData> snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting &&
            !snapshot.hasData) {
          return const ListSkeleton(count: 4, heroHeight: 190);
        }
        if (snapshot.hasError) {
          return ErrorView(
            message: apiErrorMessage(snapshot.error),
            onRetry: _reload,
          );
        }

        final HomeData? data = snapshot.data;
        if (data == null || data.isEmpty) {
          return RefreshIndicator(
            onRefresh: _reload,
            child: ListView(
              children: <Widget>[
                const SizedBox(height: 90),
                EmptyView(
                  text: tr('还没有内容\n有新内容后会显示在这里'),
                  icon: Icons.wb_sunny_outlined,
                ),
              ],
            ),
          );
        }

        final List<Widget> children = <Widget>[];
        final bool hasCarousel = data.carouselVisible && data.slides.isNotEmpty;
        final String carouselPosition = _effectiveCarouselPosition(data);
        bool carouselPlaced = false;

        // 今天负责签到的话，第一条就是签到台，不用去课堂里翻。
        // 只在活动当天出现，按手机本地时区算（在美国看到的就是美国那天）。
        final List<StaffEventBrief> staffEvents = data.staffEvents
            .where((StaffEventBrief event) => _isEventDay(event.startsAt))
            .toList(growable: false);
        final StaffEventBrief? staffEvent = staffEvents.isEmpty
            ? null
            : staffEvents.first;
        if (staffEvent != null) {
          children.add(
            _StaffCheckinBanner(
              event: staffEvent,
              others: staffEvents.length - 1,
              onTap: () => _openStaffCheckin(staffEvent),
              onPickOthers: staffEvents.length > 1
                  ? () => _pickStaffCheckin(staffEvents)
                  : null,
            ),
          );
          children.add(const SizedBox(height: 18));
        }

        // 报了名就把入场券放到首页，活动当天不用再翻到活动详情里找；
        // 同样只在活动当天显示，提前几天摆着也用不上。
        final MyTicket? myTicket =
            data.ticket != null && _isEventDay(data.ticket!.startsAt)
                ? data.ticket
                : null;
        if (myTicket != null) {
          children.add(
            _MyTicketCard(
              ticket: myTicket,
              onTap: () => _openTicket(myTicket.eventId),
            ),
          );
          children.add(const SizedBox(height: 18));
        }

        void addCarousel() {
          if (carouselPlaced || !hasCarousel) return;
          children.add(
            _HeroCarousel(slides: data.slides, active: widget.active),
          );
          children.add(const SizedBox(height: 24));
          carouselPlaced = true;
        }

        if (hasCarousel && carouselPosition == 'top') addCarousel();

        if (data.cards.isNotEmpty) {
          // 后台「首页」栏目配了卡片，就完全按后台的类型和顺序显示
          for (final HomeCard card in data.cards) {
            children.add(
              ContentBlock(
                title: card.displayTitle,
                subtitle: _cardSubtitle(card),
                colors: AppPalette.cover(card.id),
                imageUrl: card.coverUrl,
                showPlay: card.hasVideo,
                onTap: () => _openCard(card, shareEnabled: data.shareEnabled),
              ),
            );
            children.add(const SizedBox(height: 24));
            if (!carouselPlaced && carouselPosition == 'after:${card.id}') {
              addCarousel();
            }
          }
          if (children.isNotEmpty) children.removeLast();
        } else {
          // 还没配卡片时保留原来的默认首页，不会突然变成空白
          final MeetingInfo? meeting = data.meeting;
          if (meeting != null) {
            children.add(
              ContentBlock(
                title: tr('参加聚会'),
                subtitle: '${meetingTimeLabel(meeting)} · ${meeting.modeLabel}',
                colors: AppPalette.cover(3),
                imageUrl: meeting.coverUrl,
                onTap: _openMeeting,
              ),
            );
            children.add(const SizedBox(height: 24));
          }

          final AnnouncementBrief? announcement = data.announcement;
          if (announcement != null) {
            children.add(
              ContentBlock(
                title: announcement.title,
                subtitle: announcement.summary ?? dateLabel(announcement.date),
                colors: AppPalette.cover(0),
                imageUrl: announcement.coverUrl,
                onTap: () => _openAnnouncement(announcement.id),
              ),
            );
          }
        }

        if (hasCarousel && !carouselPlaced && carouselPosition == 'bottom') {
          if (children.isNotEmpty) children.add(const SizedBox(height: 24));
          addCarousel();
        }

        return RefreshIndicator(
          onRefresh: _reload,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 36),
            children: children,
          ),
        );
      },
    );
  }
}

/// 首页的入场券入口：已经报名、活动还没结束才出现。
class _MyTicketCard extends StatelessWidget {
  const _MyTicketCard({required this.ticket, required this.onTap});

  final MyTicket ticket;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final bool postponed = ticket.isPostponed;
    final String when = eventTimeLabel(ticket.startsAt, ticket.endsAt).trim();
    final String place = ticket.place?.trim() ?? '';
    final String detail = <String>[
      if (when.isNotEmpty)
        postponed ? '${tr('原定', 'Originally')} $when' : when,
      if (place.isNotEmpty) place,
    ].join(' · ');
    final bool checkedIn = ticket.checkedInAt != null;
    final bool verified = ticket.isVerified;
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
                  color: context.colors.accent.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  Icons.confirmation_number_outlined,
                  size: 22,
                  color: context.colors.accent,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Text(
                          tr('我的入场券', 'My ticket'),
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.4,
                            color: context.colors.textSecondary,
                          ),
                        ),
                        if (postponed) ...<Widget>[
                          const SizedBox(width: 6),
                          Text(
                            tr('已延期', 'Postponed'),
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              color: context.colors.warning,
                            ),
                          ),
                        ],
                        if (checkedIn) ...<Widget>[
                          const SizedBox(width: 6),
                          Text(
                            verified
                                ? tr('已核验', 'Verified')
                                : tr('已登记', 'Registered'),
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              color: verified
                                  ? context.colors.success
                                  : context.colors.warning,
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      ticket.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 15.5,
                        height: 1.35,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if (detail.isNotEmpty) ...<Widget>[
                      const SizedBox(height: 3),
                      Text(
                        detail,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12.5,
                          color: context.colors.textSecondary,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              Icon(
                Icons.chevron_right,
                size: 21,
                color: context.colors.textSecondary,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 首页最上面的一条签到台：只有这场活动授权给这台手机时才出现。
class _StaffCheckinBanner extends StatelessWidget {
  const _StaffCheckinBanner({
    required this.event,
    required this.others,
    required this.onTap,
    this.onPickOthers,
  });

  final StaffEventBrief event;
  final int others;
  final VoidCallback onTap;

  /// 「另有 N 场」的点击：弹一张列表让用户挑进哪一场。
  final VoidCallback? onPickOthers;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final String when = event.startsAt == null ? '' : dayLabel(event.startsAt);
    return Material(
      color: scheme.primary,
      borderRadius: AppRadius.card,
      child: InkWell(
        borderRadius: AppRadius.card,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
          child: Row(
            children: <Widget>[
              Icon(Icons.qr_code_scanner, size: 26, color: scheme.onPrimary),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      tr('签到台', 'Check-in'),
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.6,
                        color: scheme.onPrimary.withValues(alpha: 0.85),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      event.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 16,
                        height: 1.3,
                        fontWeight: FontWeight.w700,
                        color: scheme.onPrimary,
                      ),
                    ),
                    if (when.isNotEmpty || others > 0) ...<Widget>[
                      const SizedBox(height: 3),
                      Row(
                        children: <Widget>[
                          if (when.isNotEmpty)
                            Text(
                              when,
                              style: TextStyle(
                                fontSize: 12,
                                color: scheme.onPrimary.withValues(alpha: 0.85),
                              ),
                            ),
                          if (when.isNotEmpty && others > 0)
                            Text(
                              ' · ',
                              style: TextStyle(
                                fontSize: 12,
                                color: scheme.onPrimary.withValues(alpha: 0.85),
                              ),
                            ),
                          if (others > 0)
                            GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTap: onPickOthers,
                              child: Padding(
                                padding: const EdgeInsets.symmetric(vertical: 3),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: <Widget>[
                                    Text(
                                      tr('另有 $others 场', '$others more'),
                                      style: TextStyle(
                                        fontSize: 12,
                                        height: 1.2,
                                        fontWeight: FontWeight.w700,
                                        color: scheme.onPrimary,
                                        decoration: TextDecoration.underline,
                                        decorationColor: scheme.onPrimary,
                                      ),
                                    ),
                                    Icon(
                                      Icons.expand_more,
                                      size: 15,
                                      color: scheme.onPrimary,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
              Icon(Icons.chevron_right, size: 22, color: scheme.onPrimary),
            ],
          ),
        ),
      ),
    );
  }
}

/// 轮播位置兜底：后台删掉了选中的卡片、或旧接口没有这个字段时回到顶部。
String _effectiveCarouselPosition(HomeData data) {
  final String raw = data.carouselPosition.trim();
  if (raw == 'top' || raw == 'bottom') return raw;
  if (raw.startsWith('after:')) {
    final int? id = int.tryParse(raw.substring('after:'.length));
    if (id != null && data.cards.any((HomeCard card) => card.id == id)) {
      return raw;
    }
  }
  return 'top';
}

/// 卡片副标题：聚会显示时间 + 方式，公告显示摘要或日期。
String? _cardSubtitle(HomeCard card) {
  final MeetingInfo? meeting = card.meeting;
  if (meeting != null) {
    return '${meetingTimeLabel(meeting)} · ${meeting.modeLabel}';
  }
  final AnnouncementBrief? announcement = card.announcement;
  if (announcement != null) {
    final String? summary = announcement.summary?.trim();
    if (summary != null && summary.isNotEmpty) return summary;
    return dateLabel(announcement.date);
  }
  if (card.hasVideo) return tr('点击全屏播放');
  return null;
}

/// 首页轮播：图片全部由后台下发，点一下可以跳后台配的链接。
class _HeroCarousel extends StatefulWidget {
  const _HeroCarousel({required this.slides, required this.active});

  final List<HomeSlide> slides;
  final bool active;

  @override
  State<_HeroCarousel> createState() => _HeroCarouselState();
}

class _HeroCarouselState extends State<_HeroCarousel>
    with WidgetsBindingObserver, RouteAware {
  static const Duration _interval = Duration(seconds: 3);
  static const Duration _slideDuration = Duration(milliseconds: 420);

  late final PageController _controller;
  Timer? _timer;
  int _page = 0;
  int _basePage = 0;
  bool _dragging = false;
  bool _appActive = true;
  bool _routeActive = true;
  PageRoute<dynamic>? _route;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _basePage = _initialPageFor(widget.slides.length);
    _controller = PageController(
      viewportFraction: 0.94,
      initialPage: _basePage,
    );
    _syncTimer();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final ModalRoute<dynamic>? route = ModalRoute.of(context);
    if (route is! PageRoute<dynamic> || route == _route) return;
    if (_route != null) appRouteObserver.unsubscribe(this);
    _route = route;
    appRouteObserver.subscribe(this, route);
  }

  bool get _isActive => widget.active && _appActive && _routeActive;

  bool get _currentHasVideo {
    if (widget.slides.isEmpty) return false;
    final int index = _page.clamp(0, widget.slides.length - 1);
    return widget.slides[index].hasVideo;
  }

  void _syncTimer() {
    _timer?.cancel();
    if (!_isActive ||
        _dragging ||
        widget.slides.length < 2 ||
        _currentHasVideo) {
      return;
    }
    _timer = Timer.periodic(_interval, (Timer timer) => _advance());
  }

  /// 多张图时从很靠前的一页开始，左右都能无限滑；单张图就正常一页。
  static int _initialPageFor(int length) => length > 1 ? length * 1000 : 0;

  void _advance({bool force = false}) {
    if (!mounted || !_isActive || !_controller.hasClients) return;
    if (!force && _currentHasVideo) return;
    _controller.nextPage(duration: _slideDuration, curve: Curves.easeOutCubic);
  }

  void _onVideoEnded() {
    if (!_isActive || _dragging) return;
    _advance(force: true);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final bool active = state == AppLifecycleState.resumed;
    if (active == _appActive) return;
    setState(() => _appActive = active);
    if (active) {
      _syncTimer();
    } else {
      _timer?.cancel();
    }
  }

  @override
  void didPushNext() {
    if (!mounted) return;
    setState(() => _routeActive = false);
    _timer?.cancel();
  }

  @override
  void didPopNext() {
    if (!mounted) return;
    setState(() => _routeActive = true);
    _syncTimer();
  }

  /// 手指拖动时先别自动翻，松手后重新计 3 秒。
  bool _onScroll(ScrollNotification notification) {
    if (notification is ScrollStartNotification &&
        notification.dragDetails != null) {
      _dragging = true;
      _timer?.cancel();
      setState(() {});
    } else if (notification is ScrollEndNotification && _dragging) {
      _dragging = false;
      _syncTimer();
      setState(() {});
    }
    return false;
  }

  @override
  void didUpdateWidget(covariant _HeroCarousel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.slides.length != widget.slides.length) {
      _basePage = _initialPageFor(widget.slides.length);
      _page = 0;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_controller.hasClients) return;
        _controller.jumpToPage(_basePage);
      });
    }
    if (!widget.active) {
      _timer?.cancel();
    } else {
      _syncTimer();
    }
  }

  @override
  void dispose() {
    appRouteObserver.unsubscribe(this);
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final List<HomeSlide> slides = widget.slides;
    if (slides.isEmpty) return const SizedBox.shrink();
    final bool multiple = slides.length > 1;
    final int safePage = _page.clamp(0, slides.length - 1);

    return Column(
      children: <Widget>[
        AspectRatio(
          aspectRatio: 16 / 8,
          child: NotificationListener<ScrollNotification>(
            onNotification: _onScroll,
            child: PageView.builder(
              controller: _controller,
              itemCount: multiple ? null : 1,
              onPageChanged: (int index) {
                final int page = multiple ? index % slides.length : 0;
                if (page != _page) setState(() => _page = page);
                _syncTimer();
              },
              itemBuilder: (BuildContext context, int index) {
                final int slideIndex = multiple ? index % slides.length : 0;
                final HomeSlide slide = slides[slideIndex];
                return Padding(
                  padding: const EdgeInsets.only(right: 10),
                  child: _HeroSlideView(
                    key: ValueKey<int>(index),
                    slide: slide,
                    active: _isActive && !_dragging && slideIndex == safePage,
                    onVideoEnded: _onVideoEnded,
                  ),
                );
              },
            ),
          ),
        ),
        if (multiple) ...<Widget>[
          const SizedBox(height: 14),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: List<Widget>.generate(
              slides.length,
              (int index) => AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                width: index == safePage ? 18 : 7,
                height: 7,
                margin: const EdgeInsets.symmetric(horizontal: 3),
                decoration: BoxDecoration(
                  borderRadius: AppRadius.pill,
                  color: index == safePage
                      ? context.colors.accent
                      : context.colors.divider,
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

/// 单张轮播：有视频就播视频，没有就显示图片。
/// 只有 [active] 为 true 的那一张会初始化/播放，滑走马上暂停。
class _HeroSlideView extends StatefulWidget {
  const _HeroSlideView({
    super.key,
    required this.slide,
    required this.active,
    this.onVideoEnded,
  });

  final HomeSlide slide;
  final bool active;
  final VoidCallback? onVideoEnded;

  @override
  State<_HeroSlideView> createState() => _HeroSlideViewState();
}

class _HeroSlideViewState extends State<_HeroSlideView> {
  VideoPlayerController? _controller;
  bool _loading = false;
  bool _failed = false;
  bool _muted = false;
  bool _ended = false;
  int _request = 0;

  @override
  void initState() {
    super.initState();
    if (widget.active && widget.slide.hasVideo) _loadVideo();
  }

  @override
  void didUpdateWidget(covariant _HeroSlideView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.slide.videoUrl != widget.slide.videoUrl) {
      _request += 1;
      _disposeController();
      _loading = false;
      _failed = false;
      _ended = false;
      if (widget.active && widget.slide.hasVideo) _loadVideo();
      return;
    }
    if (oldWidget.active == widget.active) return;
    if (!widget.active) {
      _pause();
    } else if (widget.slide.hasVideo) {
      if ((_controller == null && !_loading) || _failed) {
        _loadVideo();
      } else {
        _play();
      }
    }
  }

  Future<void> _loadVideo() async {
    final String? raw = widget.slide.videoUrl;
    if (raw == null || raw.trim().isEmpty) return;
    final int request = ++_request;
    _disposeController();
    _loading = true;
    _failed = false;
    final Uri uri;
    try {
      uri = mediaUri(raw);
    } catch (_) {
      if (mounted && request == _request) {
        setState(() {
          _loading = false;
          _failed = true;
        });
      }
      return;
    }
    final VideoPlayerController controller = VideoPlayerController.networkUrl(
      uri,
    );
    _controller = controller;
    controller.addListener(_onChanged);
    try {
      await controller.initialize();
      await controller.setLooping(false);
      await controller.setVolume(_muted ? 0 : 1);
      if (!mounted || request != _request) return;
      setState(() => _loading = false);
      if (widget.active) _play();
    } catch (_) {
      if (!mounted || request != _request) return;
      setState(() {
        _loading = false;
        _failed = true;
      });
    }
  }

  int _lastVideoTick = 0;

  void _onChanged() {
    if (!mounted) return;
    final VideoPlayerValue? value = _controller?.value;
    if (value != null &&
        value.isInitialized &&
        value.duration > Duration.zero &&
        value.position >= value.duration &&
        !value.isPlaying) {
      if (!_ended) {
        _ended = true;
        widget.onVideoEnded?.call();
      }
    }
    // 播放器每一帧都会回调；控制层只需要几帧一次，别整页跟着重建
    final int now = DateTime.now().millisecondsSinceEpoch;
    if (now - _lastVideoTick < 200) return;
    _lastVideoTick = now;
    setState(() {});
  }

  Future<void> _play() async {
    final VideoPlayerController? controller = _controller;
    if (controller == null ||
        !controller.value.isInitialized ||
        !mounted ||
        !widget.active) {
      return;
    }
    _ended = false;
    // 轮播默认有声音；开始前先停掉全局音频，避免两路叠在一起。
    await AudioController.instance.player.pause();
    if (!mounted || !widget.active || _controller != controller) return;
    // 已经播完的视频再点播放时，从头开始，而不是停在最后一帧。
    if (controller.value.duration > Duration.zero &&
        controller.value.position >= controller.value.duration) {
      await controller.seekTo(Duration.zero);
      if (!mounted || !widget.active || _controller != controller) return;
    }
    await controller.setVolume(_muted ? 0 : 1);
    if (!mounted || !widget.active || _controller != controller) return;
    await controller.play();
  }

  void _pause() {
    _controller?.pause();
  }

  Future<void> _togglePlay() async {
    final VideoPlayerController? controller = _controller;
    if (controller == null || !controller.value.isInitialized) return;
    if (controller.value.isPlaying) {
      await controller.pause();
    } else {
      await _play();
    }
  }

  Future<void> _toggleMute() async {
    final VideoPlayerController? controller = _controller;
    _muted = !_muted;
    await controller?.setVolume(_muted ? 0 : 1);
    if (mounted) setState(() {});
  }

  void _disposeController() {
    final VideoPlayerController? controller = _controller;
    _controller = null;
    controller?.removeListener(_onChanged);
    controller?.dispose();
  }

  @override
  void dispose() {
    _request += 1;
    _disposeController();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final HomeSlide slide = widget.slide;
    if (!slide.hasVideo) {
      return Artwork(
        colors: AppPalette.cover(slide.id),
        imageUrl: slide.imageUrl,
        placeholder: tr('轮播图', 'Slide'),
        fit: BoxFit.contain,
        stretch: true,
        onTap: slide.linkUrl == null
            ? null
            : () => openExternal(context, slide.linkUrl),
      );
    }

    final VideoPlayerController? controller = _controller;
    final VideoPlayerValue? value = controller?.value;
    final bool ready = value?.isInitialized == true;
    return ClipRRect(
      borderRadius: AppRadius.card,
      child: ColoredBox(
        color: Colors.black,
        child: Stack(
          fit: StackFit.expand,
          children: <Widget>[
            if (ready)
              Center(
                child: AspectRatio(
                  aspectRatio: value!.aspectRatio,
                  child: VideoPlayer(controller!),
                ),
              )
            else
              Artwork(
                colors: AppPalette.cover(slide.id),
                imageUrl: slide.imageUrl,
                placeholder: tr('视频轮播', 'Video'),
                fit: BoxFit.cover,
                stretch: true,
              ),
            if (_loading)
              const Center(
                child: CircularProgressIndicator(color: Colors.white),
              )
            else if (_failed)
              Center(
                child: Icon(
                  Icons.videocam_off_outlined,
                  color: Colors.white70,
                  size: 30,
                ),
              )
            else if (ready && !value!.isPlaying)
              Center(
                child: IconButton(
                  onPressed: _togglePlay,
                  iconSize: 38,
                  style: IconButton.styleFrom(
                    backgroundColor: Colors.black54,
                    foregroundColor: Colors.white,
                  ),
                  icon: const Icon(Icons.play_arrow_rounded),
                  tooltip: tr('播放'),
                ),
              ),
            Positioned.fill(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: ready ? _togglePlay : null,
              ),
            ),
            Positioned(
              top: 8,
              right: 8,
              child: Row(
                children: <Widget>[
                  if (ready)
                    _CarouselButton(
                      icon: _muted
                          ? Icons.volume_off_rounded
                          : Icons.volume_up_rounded,
                      tooltip: _muted
                          ? tr('取消静音', 'Unmute')
                          : tr('静音', 'Mute'),
                      onPressed: _toggleMute,
                    ),
                  if (slide.linkUrl != null) ...<Widget>[
                    const SizedBox(width: 6),
                    _CarouselButton(
                      icon: Icons.open_in_new_rounded,
                      tooltip: tr('打开链接'),
                      onPressed: () => openExternal(context, slide.linkUrl),
                    ),
                  ],
                ],
              ),
            ),
            if (ready && value != null && value.duration > Duration.zero)
              Positioned(
                left: 10,
                right: 10,
                bottom: 8,
                child: ClipRRect(
                  borderRadius: AppRadius.pill,
                  child: LinearProgressIndicator(
                    minHeight: 2,
                    value:
                        (value.position.inMilliseconds /
                                value.duration.inMilliseconds)
                            .clamp(0.0, 1.0),
                    backgroundColor: Colors.white24,
                    valueColor: AlwaysStoppedAnimation<Color>(
                      context.colors.accent,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _CarouselButton extends StatelessWidget {
  const _CarouselButton({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      onPressed: onPressed,
      visualDensity: VisualDensity.compact,
      style: IconButton.styleFrom(
        backgroundColor: Colors.black54,
        foregroundColor: Colors.white,
        minimumSize: const Size(34, 34),
        padding: EdgeInsets.zero,
      ),
      icon: Icon(icon, size: 18),
      tooltip: tooltip,
    );
  }
}



/// 首页的入场券、签到台只在活动当天出现，按手机本地时区判断：
/// 北京时间 1 月 30 日早上的活动，在美国就是当地 1 月 29 日显示。
bool _isEventDay(DateTime? startsAt) {
  if (startsAt == null) return true;
  final DateTime now = DateTime.now();
  final DateTime dayStart =
      DateTime(startsAt.year, startsAt.month, startsAt.day);
  return !now.isBefore(dayStart);
}
