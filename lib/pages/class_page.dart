import 'dart:async';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/api.dart';
import '../data/app_language.dart';
import '../data/format.dart';
import '../data/hide_session.dart';
import '../data/models.dart';
import '../data/net_status.dart';
import '../data/session.dart';
import '../theme/app_theme.dart';
import '../widgets/app_widgets.dart';
import '../widgets/game_live_card.dart';
import '../widgets/hide_live_card.dart';
import '../widgets/offline_banner.dart';
import 'event_page.dart';
import 'game_page.dart';
import 'hide_game_page.dart';
import 'homework_page.dart';
import 'notice_page.dart';
import 'quiz_page.dart';
import 'staff_checkin_page.dart';

/// 小组课堂：顶部是小组的大卡片，下面是后台发布的测验、作业和通知。
/// 测验写「新测验：标题」，作业和通知直接写「作业：标题」「通知：标题」。
/// 都不写是谁发布的。
class ClassPage extends StatefulWidget {
  const ClassPage({super.key, this.group});

  final GroupInfo? group;

  @override
  State<ClassPage> createState() => _ClassPageState();
}

class _ClassPageState extends State<ClassPage> with WidgetsBindingObserver {
  static const int _pageSize = 20;
  static const String _gameNameKey = 'qjw.game.player_name';
  static const Set<String> _genericDeviceNames = <String>{
    'Android 手机',
    'Android phone',
    'iPhone',
    '手机',
    'Phone',
    '网页',
    'Web',
  };

  final ScrollController _scroll = ScrollController();
  List<ClassFeedEntry>? _entries;
  Map<String, int> _counts = const <String, int>{};
  String? _nextCursor;
  bool _legacy = false;
  bool _loading = true;
  bool _loadingMore = false;
  String? _error;
  String? _moreError;

  Timer? _gamePollTimer;
  GameTicket? _gameTicket;
  GameActiveInfo? _game;
  HideActiveInfo? _hide;
  bool _gameRequestInFlight = false;
  bool _appResumed = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _scroll.addListener(_onScroll);
    _load();
    NetStatus.instance.addListener(_onNetChanged);
    _gamePollTimer = Timer.periodic(const Duration(seconds: 4), (_) {
      unawaited(_refreshGameEntry());
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_refreshGameEntry());
    });
  }

  @override
  void dispose() {
    _gamePollTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    _scroll
      ..removeListener(_onScroll)
      ..dispose();
    NetStatus.instance.removeListener(_onNetChanged);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _appResumed = state == AppLifecycleState.resumed;
    if (_appResumed) unawaited(_refreshGameEntry());
  }

  /// 课堂页上方只在真的有游戏时显示入口；轮询失败一律静默。
  /// 票两小时有效，过期或 401 时只换一次票。
  Future<void> _refreshGameEntry() async {
    if (!mounted || !_appResumed || _gameRequestInFlight) return;
    if (!TickerMode.valuesOf(context).enabled) return;
    final ModalRoute<dynamic>? route = ModalRoute.of(context);
    if (route != null && !route.isCurrent) return;
    _gameRequestInFlight = true;
    try {
      for (int attempt = 0; attempt < 2; attempt += 1) {
        GameTicket? ticket = _gameTicket;
        if (ticket == null || ticket.isExpired) {
          ticket = await Api.gameTicket();
          _gameTicket = ticket;
        }
        try {
          final GameActiveInfo info = await Api.gameActive(
            token: ticket.token,
            gameOrigin: ticket.gameOrigin,
          );
          if (!mounted) return;
          final GameActiveInfo? next = info.active ? info : null;
          // 捉迷藏是独立的一套；它挂了不影响答题入口。
          HideActiveInfo? hide;
          try {
            final HideActiveInfo h = await Api.hideActive(
              token: ticket.token,
              gameOrigin: ticket.gameOrigin,
            );
            hide = h.active ? h : null;
          } catch (_) {
            hide = null;
          }
          if (!mounted) return;
          if (_game?.title != next?.title ||
              _game?.playerCount != next?.playerCount ||
              _game?.questionCount != next?.questionCount ||
              _game?.locked != next?.locked ||
              _game?.alreadyJoined != next?.alreadyJoined ||
              _game?.joinable != next?.joinable ||
              _game?.state != next?.state ||
              (_game == null) != (next == null) ||
              _hide?.code != hide?.code ||
              _hide?.playerCount != hide?.playerCount ||
              _hide?.alreadyJoined != hide?.alreadyJoined ||
              (_hide == null) != (hide == null)) {
            setState(() {
              _game = next;
              _hide = hide;
            });
          }
          return;
        } on ApiException catch (error) {
          if (error.status == 401 && attempt == 0) {
            _gameTicket = null;
            continue;
          }
          rethrow;
        }
      }
    } catch (_) {
      // 游戏服务器还没启动 / DNS 还没生效时，课堂页不能跟着报错。
      if (mounted && (_game != null || _hide != null)) {
        setState(() {
          _game = null;
          _hide = null;
        });
      }
    } finally {
      _gameRequestInFlight = false;
    }
  }

  Future<void> _openGame() async {
    GameActiveInfo? game = _game;
    if (game == null) return;
    if (!game.joinable && !game.alreadyJoined) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            game.locked ? tr('主持人已经锁定加入，等下一场吧') : tr('这一场已经满员了，等下一场吧'),
          ),
        ),
      );
      return;
    }
    GameTicket? ticket = _gameTicket;
    if (ticket == null || ticket.isExpired) {
      await _refreshGameEntry();
      if (!mounted) return;
      ticket = _gameTicket;
      game = _game;
    }
    if (ticket == null ||
        game == null ||
        (!game.joinable && !game.alreadyJoined)) {
      return;
    }

    final String? name = await _askGameName();
    if (name == null || !mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (BuildContext _) => GamePage(
          ticket: ticket!.token,
          gameOrigin: ticket.gameOrigin,
          name: name,
        ),
      ),
    );
    if (!mounted) return;
    await Future<void>.delayed(const Duration(milliseconds: 400));
    if (!mounted) return;
    unawaited(_refreshGameEntry());
  }

  /// 城市捉迷藏：主持人开房后，App 用户点卡片直接进。
  /// 房间码和规则由服务器定，这里只带票、昵称过去。
  Future<void> _openHide() async {
    HideActiveInfo? hide = _hide;
    if (hide == null) return;
    if (!hide.joinable && !hide.alreadyJoined) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            tr('这一场已经满了，等下一场吧', 'This game is full. Join the next one.'),
          ),
        ),
      );
      return;
    }
    // 现取一张新票：一场可能玩两小时，不能拿着快过期的票进房。
    GameTicket? ticket;
    try {
      ticket = await Api.gameTicket();
      _gameTicket = ticket;
    } catch (_) {
      ticket = _gameTicket;
    }
    if (!mounted) return;
    hide = _hide;
    if (ticket == null || hide == null) return;

    final String? name = await _askGameName(forHide: true);
    if (name == null || !mounted) return;
    final String? role = await _askHideRole();
    if (role == null || !mounted) return;
    final GameTicket session = ticket;
    final HideActiveInfo room = hide;
    // 记住房号：万一中途进程被杀（拍照切相机就可能），重开 App 能自己接回去
    await HideSession.save(
      origin: session.gameOrigin,
      code: room.code,
      name: name,
      role: role,
    );
    if (!mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (BuildContext _) => HideGamePage(
          origin: session.gameOrigin,
          code: room.code,
          ticket: session.token,
          name: name,
          role: role,
        ),
      ),
    );
    // 正常退出房间（或房间结束）就不用再接回去了
    await HideSession.clear();
    if (!mounted) return;
    await Future<void>.delayed(const Duration(milliseconds: 400));
    if (!mounted) return;
    unawaited(_refreshGameEntry());
  }

  /// 进房前选身份；进房后服务端会锁住，不能再换。
  Future<String?> _askHideRole() {
    return showModalBottomSheet<String>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (BuildContext context) {
        final AppColors colors = context.colors;
        return Material(
          color: colors.surface,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          child: SingleChildScrollView(
            padding: EdgeInsets.only(
              left: 20,
              right: 20,
              top: 18,
              bottom: MediaQuery.paddingOf(context).bottom + 20,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  tr('选一个身份', 'Choose a role'),
                  style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  tr(
                    '进房后不能换，只对现在这一场有效。',
                    'You cannot change it after joining. It applies to this game only.',
                  ),
                  style: TextStyle(
                    fontSize: 12.5,
                    color: colors.textSecondary,
                  ),
                ),
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: colors.surfaceHigh,
                    borderRadius: AppRadius.card,
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Icon(
                        Icons.location_on_outlined,
                        size: 18,
                        color: colors.accent,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          tr(
                            '开始后，同房间的人会在地图上看到你的实时位置；离开房间就停止共享。不参加不会读取位置。',
                            'Once the game starts, others in the room can see your live location on the map. Sharing stops when you leave. Location is not read if you do not join.',
                          ),
                          style: TextStyle(
                            fontSize: 11.5,
                            height: 1.55,
                            color: colors.textSecondary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                _hideRoleTile(
                  colors: colors,
                  role: 'stalker',
                  icon: Icons.visibility_off_outlined,
                  title: tr('潜行者', 'Stalker'),
                  desc: tr(
                    '隐秘移动 · 做任务换隐身',
                    'Move unseen · Complete tasks to earn stealth',
                  ),
                ),
                const SizedBox(height: 10),
                _hideRoleTile(
                  colors: colors,
                  role: 'catcher',
                  icon: Icons.center_focus_strong_outlined,
                  title: tr('抓捕者', 'Catcher'),
                  desc: tr(
                    '读取所有潜行者位置',
                    'See every stalker’s location',
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _hideRoleTile({
    required AppColors colors,
    required String role,
    required IconData icon,
    required String title,
    required String desc,
  }) {
    return InkWell(
      borderRadius: AppRadius.card,
      onTap: () => Navigator.of(context).pop(role),
      child: Ink(
        decoration: BoxDecoration(
          color: colors.surfaceHigh,
          borderRadius: AppRadius.card,
        ),
        child: Padding(
          padding: const EdgeInsets.all(15),
          child: Row(
            children: <Widget>[
              Icon(icon, color: colors.accent, size: 24),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      title,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      desc,
                      style: TextStyle(
                        fontSize: 11.5,
                        color: colors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(
                Icons.arrow_forward_rounded,
                size: 18,
                color: colors.textSecondary,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<String?> _askGameName({bool forHide = false}) async {
    SharedPreferences? prefs;
    try {
      prefs = await SharedPreferences.getInstance();
      final String saved = (prefs.getString(_gameNameKey) ?? '').trim();
      if (saved.isNotEmpty) return saved;
    } catch (_) {
      // 偏好存储不可用时仍然让用户进来，只是下次还要再填。
    }
    if (!mounted) return null;
    final String? name = await showGameNameSheet(
      context,
      initialName: _suggestedGameName(),
      title: forHide ? tr('加入城市捉迷藏', 'Join Hide & Seek') : null,
      subtitle: forHide
          ? tr(
              '用真名或大家认得出的名字，房间里会显示。',
              'Use your real name or a name everyone knows. It will show in the room.',
            )
          : null,
    );
    final String? clean = name?.trim();
    if (clean == null || clean.isEmpty) return null;
    try {
      prefs ??= await SharedPreferences.getInstance();
      await prefs.setString(_gameNameKey, clean);
    } catch (_) {
      // 记不住名字不影响这一局。
    }
    return clean;
  }

  String _suggestedGameName() {
    final String name = (AppSession.deviceName ?? '').trim();
    if (name.isEmpty || _genericDeviceNames.contains(name)) return '';
    return name.length <= 20 ? name : name.substring(0, 20);
  }

  void _onNetChanged() {
    if (!mounted || NetStatus.instance.offline) return;
    unawaited(_refresh());
  }

  void _onScroll() {
    if (!_scroll.hasClients || _moreError != null) return;
    final ScrollPosition position = _scroll.position;
    if (position.maxScrollExtent - position.pixels < 320) {
      unawaited(_loadMore());
    }
  }

  Future<void> _load() async {
    try {
      final _ClassFeed feed = await _fetchFeed();
      if (!mounted) return;
      setState(() {
        _applyFeed(feed);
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

  Future<void> _refresh() async {
    unawaited(_refreshGameEntry());
    try {
      final _ClassFeed feed = await _fetchFeed();
      if (!mounted) return;
      setState(() {
        _applyFeed(feed);
        _error = null;
      });
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(apiErrorMessage(error))));
    }
  }

  void _retry() {
    setState(() {
      _loading = true;
      _error = null;
    });
    _load();
  }

  Future<void> _openQuiz(QuizSummary quiz) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (BuildContext _) => QuizPage(quizId: quiz.id),
      ),
    );
    if (!mounted) return;
    // 交卷 / 批改之后回来，状态要立刻更新
    unawaited(_refresh());
  }

  Future<void> _openNotice(ClassNotice notice) async {
    // 课堂流只带标题，正文点开再取，避免一次拉下所有长通知。
    ClassNotice full = notice;
    if (notice.body.isEmpty) {
      try {
        full = await Api.notice(notice.id);
      } catch (error) {
        if (!mounted) return;
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(apiErrorMessage(error))));
        return;
      }
    }
    if (!mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (BuildContext _) => NoticePage(notice: full),
      ),
    );
  }

  Future<void> _openHomework(HomeworkSummary homework) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (BuildContext _) => HomeworkPage(homeworkId: homework.id),
      ),
    );
    if (!mounted) return;
    unawaited(_refresh());
  }

  Future<void> _openEvent(ClassEventSummary event) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (BuildContext _) => EventPage(eventId: event.id),
      ),
    );
    if (!mounted) return;
    unawaited(_refresh());
  }

  /// 有签到权限时从课堂卡片一步进签到台，不用先开活动再找按钮。
  Future<void> _openStaffCheckin(ClassEventSummary event) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (BuildContext _) => StaffCheckinPage(
          eventId: event.id,
          title: event.title,
          allowGuests: event.allowGuests,
        ),
      ),
    );
    if (!mounted) return;
    unawaited(_refresh());
  }

  Future<_ClassFeed> _fetchFeed() async {
    try {
      final ClassFeedPage page = await Api.classFeed(limit: _pageSize);
      return _ClassFeed(
        entries: page.items,
        counts: page.counts,
        nextCursor: page.nextCursor,
        legacy: false,
      );
    } on ApiException catch (error) {
      // 还没升级的后端没有统一课堂流：退回原来的四个列表，在本地混排。
      if (error.status != 404) rethrow;
      return _fetchLegacyFeed();
    }
  }

  Future<_ClassFeed> _fetchLegacyFeed() async {
    final List<Object> results = await Future.wait<Object>(<Future<Object>>[
      Api.quizzes(),
      Api.notices(),
      // 老后端还没有作业接口时，课堂里的测验和通知照样能打开。
      _loadHomeworks(),
      _loadEvents(),
    ]);
    final List<QuizSummary> quizzes = results[0] as List<QuizSummary>;
    final List<ClassNotice> notices = results[1] as List<ClassNotice>;
    final List<HomeworkSummary> homeworks = results[2] as List<HomeworkSummary>;
    final List<ClassEventSummary> events =
        results[3] as List<ClassEventSummary>;
    final List<ClassFeedEntry> entries = <ClassFeedEntry>[
      ...quizzes.map<ClassFeedEntry>(ClassFeedEntry.quiz),
      ...notices.map<ClassFeedEntry>(ClassFeedEntry.notice),
      ...homeworks.map<ClassFeedEntry>(ClassFeedEntry.homework),
      ...events.map<ClassFeedEntry>(ClassFeedEntry.event),
    ]..sort((ClassFeedEntry a, ClassFeedEntry b) => b.time.compareTo(a.time));
    return _ClassFeed(
      entries: entries,
      counts: <String, int>{
        'quiz': quizzes.length,
        'homework': homeworks.length,
        'notice': notices.length,
        'event': events.length,
      },
      nextCursor: null,
      legacy: true,
    );
  }

  Future<List<HomeworkSummary>> _loadHomeworks() async {
    try {
      return await Api.homeworks();
    } catch (_) {
      return const <HomeworkSummary>[];
    }
  }

  Future<List<ClassEventSummary>> _loadEvents() async {
    try {
      return await Api.events();
    } catch (_) {
      return const <ClassEventSummary>[];
    }
  }

  void _applyFeed(_ClassFeed feed) {
    _entries = feed.entries;
    _counts = feed.counts;
    _nextCursor = feed.nextCursor;
    _legacy = feed.legacy;
    _loadingMore = false;
    _moreError = null;
  }

  Future<void> _loadMore() async {
    final String? cursor = _nextCursor;
    if (_loading || _loadingMore || _legacy || cursor == null) return;
    setState(() {
      _loadingMore = true;
      _moreError = null;
    });
    try {
      final ClassFeedPage page = await Api.classFeed(
        cursor: cursor,
        limit: _pageSize,
      );
      if (!mounted) return;
      final Set<String> seen = <String>{
        for (final ClassFeedEntry entry in _entries ?? const <ClassFeedEntry>[])
          entry.key,
      };
      final List<ClassFeedEntry> fresh = page.items
          .where((ClassFeedEntry entry) => !seen.contains(entry.key))
          .toList(growable: false);
      setState(() {
        _entries = <ClassFeedEntry>[...?_entries, ...fresh];
        _nextCursor = page.nextCursor;
        _counts = page.counts;
        _loadingMore = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loadingMore = false;
        _moreError = apiErrorMessage(error);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(tr('小组课堂'))),
      body: Column(
        children: <Widget>[
          // 课堂流会先用缓存顶上；断网时给一条提示，联网后自动消失并刷新
          const OfflineBanner(),
          Expanded(child: _body()),
        ],
      ),
    );
  }

  Widget _body() {
    if (_loading) {
      return const ListSkeleton(count: 4);
    }
    if (_error != null) {
      return ErrorView(message: _error!, onRetry: _retry);
    }

    final List<ClassFeedEntry> entries = _entries ?? const <ClassFeedEntry>[];
    final int pinnedCount = entries
        .takeWhile((ClassFeedEntry entry) => entry.pinned)
        .length;
    final int quizCount = _counts['quiz'] ?? 0;
    final int homeworkCount = _counts['homework'] ?? 0;
    final int noticeCount = _counts['notice'] ?? 0;
    final int eventCount = _counts['event'] ?? 0;
    final String summary = <String>[
      if (quizCount > 0) tr('$quizCount 个测验', '$quizCount quizzes'),
      if (homeworkCount > 0)
        tr('$homeworkCount 份作业', '$homeworkCount assignments'),
      if (noticeCount > 0) tr('$noticeCount 条通知', '$noticeCount notices'),
      if (eventCount > 0) tr('$eventCount 个活动', '$eventCount events'),
    ].join(' · ');
    final bool showFooter =
        entries.isNotEmpty &&
        (_nextCursor != null || _loadingMore || _moreError != null);
    final GameActiveInfo? liveGame = _game;
    final HideActiveInfo? liveHide = _hide;
    final int gameOffset =
        (liveGame == null ? 0 : 1) + (liveHide == null ? 0 : 1);
    return RefreshIndicator(
      onRefresh: _refresh,
      child: ListView.builder(
        controller: _scroll,
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 36),
        itemCount:
            2 +
            gameOffset +
            (entries.isEmpty ? 1 : entries.length) +
            (showFooter ? 1 : 0),
        itemBuilder: (BuildContext context, int index) {
          if (index == 0) {
            return _ClassHeader(group: widget.group);
          }
          if (index == 1 && liveGame != null) {
            return Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: GameLiveCard(game: liveGame, onTap: _openGame),
            );
          }
          if (index == (liveGame == null ? 1 : 2) && liveHide != null) {
            return Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: HideLiveCard(hide: liveHide, onTap: _openHide),
            );
          }
          final int sectionIndex = 1 + gameOffset;
          if (index == sectionIndex) {
            return Padding(
              padding: const EdgeInsets.only(top: 18, bottom: 10),
              child: Row(
                children: <Widget>[
                  Text(
                    tr('课堂'),
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(width: 8),
                  if (summary.isNotEmpty)
                    Expanded(
                      child: Text(
                        summary,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          color: context.colors.textSecondary,
                        ),
                      ),
                    ),
                ],
              ),
            );
          }
          if (entries.isEmpty) {
            return SizedBox(
              height: 280,
              child: EmptyView(
                text: tr('还没有内容\n组织者发布后会出现在这里'),
                icon: Icons.campaign_outlined,
              ),
            );
          }
          final int entryIndex = index - 2 - gameOffset;
          if (entryIndex >= entries.length) {
            return _feedFooter();
          }
          final ClassFeedEntry entry = entries[entryIndex];
          final Widget card = entry.notice != null
              ? _NoticeFeedCard(
                  notice: entry.notice!,
                  onTap: () => _openNotice(entry.notice!),
                  pinned: entry.pinned,
                )
              : entry.homework != null
              ? _HomeworkFeedCard(
                  homework: entry.homework!,
                  onTap: () => _openHomework(entry.homework!),
                  pinned: entry.pinned,
                )
              : entry.event != null
              ? _EventFeedCard(
                  event: entry.event!,
                  onTap: () => _openEvent(entry.event!),
                  onStaffCheckin: entry.event!.staffCheckin
                      ? () => _openStaffCheckin(entry.event!)
                      : null,
                  pinned: entry.pinned,
                )
              : _QuizFeedCard(
                  quiz: entry.quiz!,
                  onTap: () => _openQuiz(entry.quiz!),
                  pinned: entry.pinned,
                );
          final bool firstPinned = entryIndex == 0 && pinnedCount > 0;
          final bool firstLatest =
              pinnedCount > 0 &&
              pinnedCount < entries.length &&
              entryIndex == pinnedCount;
          return Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                if (firstPinned)
                  _FeedSectionLabel(
                    icon: Icons.push_pin,
                    label: tr('置顶内容', 'Pinned'),
                  ),
                if (firstLatest)
                  _FeedSectionDivider(label: tr('最新内容', 'Latest')),
                card,
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _feedFooter() {
    if (_moreError != null) {
      return TextButton(
        onPressed: _loadMore,
        child: Text(tr('加载更多失败，点这里重试', 'Could not load more. Tap to retry')),
      );
    }
    if (_loadingMore) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 18),
        child: Center(
          child: SizedBox(
            width: 20,
            height: 20,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
        ),
      );
    }
    return TextButton(
      onPressed: _loadMore,
      child: Text(tr('加载更多', 'Load more')),
    );
  }
}

/// 像谷歌课堂那样的课程大卡片：小组名、简介和「课堂」标识。
class _ClassHeader extends StatelessWidget {
  const _ClassHeader({this.group});

  final GroupInfo? group;

  @override
  Widget build(BuildContext context) {
    final String? intro = group?.intro;
    return ClipRRect(
      borderRadius: const BorderRadius.all(Radius.circular(20)),
      child: Stack(
        children: <Widget>[
          Positioned.fill(
            child: DecoratedBox(
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: <Color>[Color(0xFF164231), Color(0xFF2F7A46)],
                ),
              ),
            ),
          ),
          Positioned(
            right: -54,
            top: -62,
            child: Container(
              width: 170,
              height: 170,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Colors.white.withValues(alpha: 0.06),
              ),
            ),
          ),
          Positioned(
            right: 26,
            bottom: -40,
            child: Container(
              width: 110,
              height: 110,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Colors.white.withValues(alpha: 0.05),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 12, 18, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  group?.name ?? tr('小组课堂'),
                  style: const TextStyle(
                    fontSize: 22,
                    height: 1.2,
                    fontWeight: FontWeight.w700,
                    // 深绿渐变卡上的标题，浅色主题下也保持白字
                    color: Colors.white,
                  ),
                ),
                if (intro != null) ...<Widget>[
                  const SizedBox(height: 4),
                  Text(
                    intro,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      height: 1.4,
                      color: Colors.white.withValues(alpha: 0.82),
                    ),
                  ),
                ],
                const SizedBox(height: 9),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.18),
                    borderRadius: const BorderRadius.all(Radius.circular(9)),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      const Icon(
                        Icons.co_present_outlined,
                        size: 13,
                        color: Colors.white,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        group?.leader == null
                            ? tr('课堂')
                            : tr(
                                '组织：${group!.leader}',
                                'Organizer: ${group!.leader}',
                              ),
                        style: const TextStyle(
                          fontSize: 11.5,
                          color: Colors.white,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// 课堂流的取数结果。
class _ClassFeed {
  const _ClassFeed({
    required this.entries,
    required this.counts,
    required this.nextCursor,
    required this.legacy,
  });

  final List<ClassFeedEntry> entries;
  final Map<String, int> counts;
  final String? nextCursor;

  /// 老后端没有统一课堂流：只取了一次四个列表，不能继续翻页。
  final bool legacy;
}

/// 置顶区和普通内容之间的分组标题。
class _FeedSectionLabel extends StatelessWidget {
  const _FeedSectionLabel({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    final Color color = context.colors.accent;
    return Padding(
      padding: const EdgeInsets.only(left: 4, top: 4, bottom: 8),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(icon, size: 14, color: color),
          const SizedBox(width: 5),
          Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}

/// 置顶卡片和下面最新内容之间的分隔线。
class _FeedSectionDivider extends StatelessWidget {
  const _FeedSectionDivider({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 6, bottom: 14),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Divider(
              height: 1,
              thickness: 1,
              color: context.colors.divider,
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Text(
              label,
              style: TextStyle(
                fontSize: 11,
                color: context.colors.textSecondary,
              ),
            ),
          ),
          Expanded(
            child: Divider(
              height: 1,
              thickness: 1,
              color: context.colors.divider,
            ),
          ),
        ],
      ),
    );
  }
}

/// 放在卡片内部的小置顶标签，避免标签飘在卡片外面。
class _PinnedInlineTag extends StatelessWidget {
  const _PinnedInlineTag();

  @override
  Widget build(BuildContext context) {
    final Color color = context.colors.accent;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        border: Border.all(color: color.withValues(alpha: 0.25)),
        borderRadius: const BorderRadius.all(Radius.circular(20)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(Icons.push_pin, size: 10, color: color),
          const SizedBox(width: 3),
          Text(
            tr('置顶', 'Pinned'),
            style: TextStyle(
              fontSize: 10,
              height: 1.2,
              fontWeight: FontWeight.w600,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}

/// 课堂流里的一条通知。
class _NoticeFeedCard extends StatelessWidget {
  const _NoticeFeedCard({
    required this.notice,
    required this.onTap,
    this.pinned = false,
  });

  final ClassNotice notice;
  final VoidCallback onTap;
  final bool pinned;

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
          padding: const EdgeInsets.fromLTRB(14, 14, 10, 14),
          child: Row(
            children: <Widget>[
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: context.colors.info.withValues(alpha: 0.12),
                  borderRadius: const BorderRadius.all(Radius.circular(13)),
                ),
                child: Icon(
                  Icons.campaign_outlined,
                  size: 22,
                  color: context.colors.info,
                ),
              ),
              const SizedBox(width: 13),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      tr('通知：${notice.title}', 'Notice: ${notice.title}'),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 15,
                        height: 1.4,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (pinned || time.isNotEmpty) ...<Widget>[
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: <Widget>[
                          if (pinned) const _PinnedInlineTag(),
                          if (time.isNotEmpty)
                            Text(
                              time,
                              style: TextStyle(
                                fontSize: 12,
                                color: context.colors.textSecondary,
                              ),
                            ),
                        ],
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

/// 课堂流里的一份作业。
class _HomeworkFeedCard extends StatelessWidget {
  const _HomeworkFeedCard({
    required this.homework,
    required this.onTap,
    this.pinned = false,
  });

  final HomeworkSummary homework;
  final VoidCallback onTap;
  final bool pinned;

  @override
  Widget build(BuildContext context) {
    final String time = homework.publishedAt == null
        ? ''
        : relativeLabel(homework.publishedAt);
    final String due = homework.dueAt == null
        ? ''
        : tr(
            '截止 ${dateTimeLabel(homework.dueAt)}',
            'Due ${dateTimeLabel(homework.dueAt)}',
          );
    final bool showStatus =
        homework.isSubmitted || homework.isGraded || homework.isReturned;
    return Material(
      color: context.colors.surface,
      borderRadius: AppRadius.card,
      child: InkWell(
        borderRadius: AppRadius.card,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 14, 10, 14),
          child: Row(
            children: <Widget>[
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: context.colors.warning.withValues(alpha: 0.12),
                  borderRadius: const BorderRadius.all(Radius.circular(13)),
                ),
                child: Icon(
                  Icons.edit_note,
                  size: 23,
                  color: context.colors.warning,
                ),
              ),
              const SizedBox(width: 13),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      tr(
                        '作业：${homework.title}',
                        'Assignment: ${homework.title}',
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 15,
                        height: 1.4,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: <Widget>[
                        if (pinned) const _PinnedInlineTag(),
                        if (due.isNotEmpty)
                          Text(
                            due,
                            style: TextStyle(
                              fontSize: 12,
                              color: context.colors.textSecondary,
                            ),
                          ),
                        if (showStatus)
                          _HomeworkStatusChip(homework: homework)
                        else ...<Widget>[
                          if (time.isNotEmpty)
                            Text(
                              time,
                              style: TextStyle(
                                fontSize: 12,
                                color: context.colors.textSecondary,
                              ),
                            ),
                          if (homework.questionCount > 0)
                            Text(
                              tr(
                                '${homework.questionCount} 题',
                                '${homework.questionCount} questions',
                              ),
                              style: TextStyle(
                                fontSize: 12,
                                color: context.colors.textSecondary,
                              ),
                            ),
                        ],
                      ],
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

class _HomeworkStatusChip extends StatelessWidget {
  const _HomeworkStatusChip({required this.homework});

  final HomeworkSummary homework;

  @override
  Widget build(BuildContext context) {
    Color color = context.colors.textSecondary;
    if (homework.isGraded) {
      color = context.colors.accent;
    } else if (homework.isReturned) {
      color = context.colors.warning;
    } else if (homework.isSubmitted) {
      color = context.colors.info;
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: const BorderRadius.all(Radius.circular(20)),
      ),
      child: Text(
        homework.statusLabel,
        style: TextStyle(fontSize: 11, color: color),
      ),
    );
  }
}

/// 课堂流里的一条测验。
/// 课堂流里的一场活动：时间、人数和「我报没报」。
class _EventFeedCard extends StatelessWidget {
  const _EventFeedCard({
    required this.event,
    required this.onTap,
    this.onStaffCheckin,
    this.pinned = false,
  });

  final ClassEventSummary event;
  final VoidCallback onTap;
  final VoidCallback? onStaffCheckin;
  final bool pinned;

  @override
  Widget build(BuildContext context) {
    final String when = event.startsAt == null
        ? ''
        : fullDateTimeLabel(event.startsAt);
    return Material(
      color: context.colors.surface,
      borderRadius: AppRadius.card,
      child: InkWell(
        borderRadius: AppRadius.card,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 14, 10, 14),
          child: Row(
            children: <Widget>[
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: context.colors.info.withValues(alpha: 0.12),
                  borderRadius: const BorderRadius.all(Radius.circular(13)),
                ),
                child: Icon(
                  Icons.event_available_outlined,
                  size: 22,
                  color: context.colors.info,
                ),
              ),
              const SizedBox(width: 13),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      tr(
                        '${event.kindLabel}：${event.title}',
                        '${event.kindLabel}: ${event.title}',
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 15,
                        height: 1.4,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: <Widget>[
                        if (pinned) const _PinnedInlineTag(),
                        if (onStaffCheckin != null)
                          GestureDetector(
                            onTap: onStaffCheckin,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: context.colors.accent,
                                borderRadius: const BorderRadius.all(
                                  Radius.circular(20),
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: <Widget>[
                                  const Icon(
                                    Icons.qr_code_scanner,
                                    size: 12,
                                    color: Colors.white,
                                  ),
                                  const SizedBox(width: 4),
                                  Text(
                                    tr('签到台', 'Check-in'),
                                    style: const TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w600,
                                      color: Colors.white,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        if (when.isNotEmpty)
                          Text(
                            when,
                            style: TextStyle(
                              fontSize: 12,
                              color: context.colors.textSecondary,
                            ),
                          ),
                        if (event.myStatus != 'none' ||
                            event.full ||
                            event.deadlinePassed ||
                            event.signupNotOpenYet ||
                            event.hasEnded)
                          _EventFeedChip(event: event),
                      ],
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

class _EventFeedChip extends StatelessWidget {
  const _EventFeedChip({required this.event});

  final ClassEventSummary event;

  @override
  Widget build(BuildContext context) {
    final Color color = event.hasEnded
        ? context.colors.textSecondary
        : event.iAmGoing
        ? context.colors.accent
        : context.colors.warning;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: const BorderRadius.all(Radius.circular(20)),
      ),
      child: Text(
        event.statusLabel,
        style: TextStyle(fontSize: 11, color: color),
      ),
    );
  }
}

class _QuizFeedCard extends StatelessWidget {
  const _QuizFeedCard({
    required this.quiz,
    required this.onTap,
    this.pinned = false,
  });

  final QuizSummary quiz;
  final VoidCallback onTap;
  final bool pinned;

  @override
  Widget build(BuildContext context) {
    final String time = quiz.publishedAt == null
        ? ''
        : relativeLabel(quiz.publishedAt);
    final bool showStatus =
        quiz.isSubmitted || quiz.isGraded || quiz.isLocked || quiz.isDraft;
    return Material(
      color: context.colors.surface,
      borderRadius: AppRadius.card,
      child: InkWell(
        borderRadius: AppRadius.card,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 14, 10, 14),
          child: Row(
            children: <Widget>[
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: context.colors.accent.withValues(alpha: 0.12),
                  borderRadius: const BorderRadius.all(Radius.circular(13)),
                ),
                child: Icon(
                  Icons.assignment_outlined,
                  size: 22,
                  color: context.colors.accent,
                ),
              ),
              const SizedBox(width: 13),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      tr('新测验：${quiz.title}', 'New quiz: ${quiz.title}'),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 15,
                        height: 1.4,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: <Widget>[
                        if (pinned) const _PinnedInlineTag(),
                        if (time.isNotEmpty)
                          Text(
                            time,
                            style: TextStyle(
                              fontSize: 12,
                              color: context.colors.textSecondary,
                            ),
                          ),
                        if (showStatus)
                          _StatusChip(quiz: quiz)
                        else
                          Text(
                            tr(
                              '${quiz.questionCount} 题',
                              '${quiz.questionCount} questions',
                            ),
                            style: TextStyle(
                              fontSize: 12,
                              color: context.colors.textSecondary,
                            ),
                          ),
                      ],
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

class _StatusChip extends StatelessWidget {
  const _StatusChip({required this.quiz});

  final QuizSummary quiz;

  @override
  Widget build(BuildContext context) {
    Color color = context.colors.textSecondary;
    if (quiz.isGraded) {
      color = context.colors.accent;
    } else if (quiz.isSubmitted || quiz.isDraft) {
      color = context.colors.info;
    } else if (quiz.isLocked) {
      color = context.colors.danger;
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: const BorderRadius.all(Radius.circular(20)),
      ),
      child: Text(
        quiz.statusLabel,
        style: TextStyle(fontSize: 11, color: color),
      ),
    );
  }
}
