import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'data/ai_availability.dart';
import 'data/ai_nav.dart';
import 'data/api.dart';
import 'data/app_language.dart';
import 'data/models.dart';
import 'data/app_lock.dart';
import 'data/app_route_observer.dart';
import 'data/app_update.dart';
import 'data/audio_controller.dart';
import 'data/bible_books.dart';
import 'data/bible_prefs.dart';
import 'data/deep_links.dart';
import 'data/hide_session.dart';
import 'data/notification_router.dart';
import 'data/popup_controller.dart';
import 'data/session.dart';
import 'data/updates_controller.dart';
import 'data/theme_controller.dart';
import 'pages/ai_chat_page.dart';
import 'pages/announcement_page.dart';
import 'pages/bible_page.dart';
import 'pages/bible_reader_page.dart';
import 'pages/class_page.dart';
import 'pages/content_page.dart';
import 'pages/event_page.dart';
import 'pages/groups_page.dart';
import 'pages/hide_game_page.dart';
import 'pages/home_page.dart';
import 'pages/homework_page.dart';
import 'pages/join_page.dart';
import 'pages/lock_page.dart';
import 'pages/notice_page.dart';
import 'pages/notifications_page.dart';
import 'pages/quiz_page.dart';
import 'pages/search_page.dart';
import 'pages/settings_page.dart';
import 'pages/splash_page.dart';
import 'theme/app_theme.dart';
import 'widgets/app_update_dialog.dart';
import 'widgets/app_widgets.dart';
import 'widgets/mini_player.dart';
import 'widgets/xiaoqing_float.dart';
import 'widgets/offline_banner.dart';

class QingJiaoWeiApp extends StatelessWidget {
  const QingJiaoWeiApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge(<Listenable>[
        ThemeController.instance,
        AppLanguageController.instance,
      ]),
      builder: (BuildContext context, Widget? _) => MaterialApp(
        title: tr('青椒味', 'QJW'),
        navigatorKey: appNavigatorKey,
        navigatorObservers: <NavigatorObserver>[
          appRouteObserver,
          appDepthObserver,
        ],
        debugShowCheckedModeBanner: false,
        theme: buildAppTheme(Brightness.light),
        darkTheme: buildAppTheme(Brightness.dark),
        themeMode: ThemeController.instance.mode,
        locale: AppLanguageController.instance.locale,
        supportedLocales: const <Locale>[Locale('zh'), Locale('en')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        // 状态栏 / 系统导航栏也跟着浅深主题换图标颜色，避免浅色底上是白图标
        builder: (BuildContext context, Widget? child) {
          final bool isDark = Theme.of(context).brightness == Brightness.dark;
          return AnnotatedRegion<SystemUiOverlayStyle>(
            value: SystemUiOverlayStyle(
              statusBarColor: Colors.transparent,
              statusBarIconBrightness: isDark
                  ? Brightness.light
                  : Brightness.dark,
              statusBarBrightness: isDark ? Brightness.dark : Brightness.light,
              systemNavigationBarColor: Colors.transparent,
              systemNavigationBarDividerColor: Colors.transparent,
              systemNavigationBarIconBrightness: isDark
                  ? Brightness.light
                  : Brightness.dark,
            ),
            child: Stack(
              fit: StackFit.expand,
              children: <Widget>[
                child ?? const SizedBox.shrink(),
                const XiaoqingFloat(),
              ],
            ),
          );
        },
        home: const AppGate(),
      ),
    );
  }
}

/// 启动门禁：先看这台手机有没有加入小组，再看应用锁，最后才进主界面。
class AppGate extends StatefulWidget {
  const AppGate({super.key});

  @override
  State<AppGate> createState() => _AppGateState();
}

class _AppGateState extends State<AppGate> with WidgetsBindingObserver {
  bool _loading = true;
  bool _connected = false;
  bool _locked = false;
  bool _updateChecked = false;
  bool _updateDialogOpen = false;
  DateTime? _pausedAt;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // 分享网页的「打开 App」可能在启动页、应用锁或还没加入小组时到达，
    // 先记下来，等主界面准备好再打开。
    DeepLinks.instance.pendingEventId.addListener(_openPendingLink);
    _bootstrap();
  }

  @override
  void dispose() {
    DeepLinks.instance.pendingEventId.removeListener(_openPendingLink);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// 打开分享链接指向的那场活动；没准备好时什么都不做，等下一次时机。
  void _openPendingLink() {
    final int? id = DeepLinks.instance.pendingEventId.value;
    if (id == null || !mounted || _loading || !_connected || _locked) return;
    final NavigatorState? navigator = appNavigatorKey.currentState;
    if (navigator == null) return;
    DeepLinks.instance.clear();
    navigator.push(
      MaterialPageRoute<void>(
        builder: (BuildContext _) => EventPage(eventId: id),
      ),
    );
  }

  Future<void> _bootstrap() async {
    final Stopwatch watch = Stopwatch()..start();
    final bool connected = await AppSession.restore();
    final bool lockEnabled = connected && await AppLock.isEnabled();
    if (!mounted) return;

    // 品牌启动页至少停留 1.7 秒，避免一闪而过。
    const int minSplashMs = 1700;
    final int remain = minSplashMs - watch.elapsedMilliseconds;
    if (remain > 0) {
      await Future<void>.delayed(Duration(milliseconds: remain));
    }
    if (!mounted) return;
    setState(() {
      _connected = connected;
      _locked = lockEnabled;
      _loading = false;
    });
    if (connected) {
      // 后台断开了这台设备就清掉本地连接；离线时保持能读圣经
      unawaited(_checkStillValid());
      if (!lockEnabled) _afterLaunch();
    }
    _openPendingLink();
  }

  Future<void> _checkStillValid() async {
    final bool stillValid = await AppSession.stillValid();
    if (!mounted) return;
    if (stillValid) {
      await ThemeController.instance.applyRemoteDefault(
        AppSession.groupThemeMode,
      );
      return;
    }
    await BiblePrefs.clearAll();
    if (!mounted) return;
    setState(() {
      _connected = false;
      _locked = false;
    });
  }

  Future<void> _joined() async {
    await ThemeController.instance.applyRemoteDefault(
      AppSession.groupThemeMode,
    );
    if (!mounted) return;
    setState(() {
      _connected = true;
      _locked = false;
    });
    unawaited(_checkStillValid());
    _afterLaunch();
    _openPendingLink();
  }

  Future<void> _unlock() async {
    if (!mounted) return;
    setState(() => _locked = false);
    _afterLaunch();
    _openPendingLink();
  }

  /// 更新检查（连更新弹窗一起）结束之后再放行开屏提醒，两个弹窗别叠在一起。
  void _afterLaunch() {
    unawaited(
      _checkForUpdate().whenComplete(() {
        if (!mounted || !_connected || _locked) return;
        PopupController.instance.unlock();
      }),
    );
  }

  /// 每次启动只查一次；没网或接口出错都安静地当作没有更新。
  Future<void> _checkForUpdate() async {
    if (_updateChecked ||
        _updateDialogOpen ||
        !mounted ||
        !_connected ||
        _locked) {
      return;
    }
    _updateChecked = true;

    final AppUpdateInfo? update = await findAppUpdate();
    if (!mounted) return;
    if (!_connected || _locked) {
      // 检查期间被锁上或断开，等下次解锁 / 加入再查
      _updateChecked = false;
      return;
    }
    if (update == null) return;

    _updateDialogOpen = true;
    try {
      await showAppUpdateDialog(context, update);
    } catch (_) {
      // 弹窗出问题不能影响正常使用
    } finally {
      _updateDialogOpen = false;
    }
  }

  /// 退出小组并清除这台手机上的所有数据。
  Future<void> _disconnect() async {
    await AudioController.instance.clear();
    NotificationRouter.instance.clearPending();
    await UpdatesController.instance.reset();
    await AppSession.revokeRemote();
    await AppSession.clear();
    await AppLock.clear();
    await BiblePrefs.clearAll();
    await ThemeController.instance.reset();
    await AppLanguageController.instance.reset();
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      await prefs.clear();
    } catch (_) {
      // 清不掉也不影响退出
    }
    if (!mounted) return;
    setState(() {
      _connected = false;
      _locked = false;
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive ||
        state == AppLifecycleState.hidden) {
      _pausedAt ??= DateTime.now();
      return;
    }
    if (state == AppLifecycleState.resumed) {
      final DateTime? pausedAt = _pausedAt;
      _pausedAt = null;
      if (pausedAt == null) return;
      // 回到前台后按应用锁设置决定是否重新上锁。
      unawaited(_afterResume(pausedAt));
    }
  }

  Future<void> _afterResume(DateTime pausedAt) async {
    if (!mounted || !_connected) return;
    if (DateTime.now().difference(pausedAt) < const Duration(seconds: 30)) {
      return;
    }
    await _lockIfNeeded();
  }

  Future<void> _lockIfNeeded() async {
    final bool enabled = await AppLock.isEnabled();
    if (!enabled || !mounted || !_connected) return;
    setState(() => _locked = true);
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const SplashPage();
    if (!_connected) return JoinPage(onJoined: _joined);
    if (_locked) {
      return AppLockScreen(onUnlocked: _unlock, onForgot: _disconnect);
    }
    return AppShell(onDisconnected: _disconnect);
  }
}

/// 应用外壳：顶部栏 + 四个 Tab + 底部导航。
class AppShell extends StatefulWidget {
  const AppShell({super.key, this.onDisconnected});

  final Future<void> Function()? onDisconnected;

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> with WidgetsBindingObserver {
  int _index = 0;
  bool _aiEnabled = false;
  bool _hideResumeTried = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    AiNav.handler = _navigateFromAi;
    unawaited(_loadAiConfig());
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(UpdatesController.instance.start());
      // 从系统通知点进来的，等主界面真正挂好再跳
      NotificationRouter.instance.openPending();
      unawaited(_resumeHide());
    });
  }

  /// 上一场捉迷藏还没结束时进程被系统杀了：重开 App 直接回到那间房。
  /// 只有本机记着房号、且服务器那边这一场还开着、房号没变，才会接回去。
  Future<void> _resumeHide() async {
    if (_hideResumeTried) return;
    _hideResumeTried = true;
    final HideSession? saved = await HideSession.load();
    if (saved == null || !mounted) return;
    try {
      final GameTicket ticket = await Api.gameTicket();
      final HideActiveInfo active = await Api.hideActive(
        token: ticket.token,
        gameOrigin: ticket.gameOrigin,
      );
      if (!active.active || active.code.isEmpty || active.code != saved.code) {
        await HideSession.clear();
        return;
      }
      if (!mounted) return;
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (BuildContext _) => HideGamePage(
            origin: ticket.gameOrigin,
            code: active.code,
            ticket: ticket.token,
            name: saved.name.isEmpty ? tr('玩家') : saved.name,
            role: saved.role,
          ),
        ),
      );
      await HideSession.clear();
    } catch (_) {
      // 没网 / 票过期：安静地不接，用户自己进也一样的
    }
  }

  Future<void> _loadAiConfig() async {
    try {
      final AiConfig config = await Api.aiConfig();
      AiAvailability.enabled.value = config.enabled;
      if (!mounted) return;
      setState(() => _aiEnabled = config.enabled);
    } catch (_) {
      // 后台没开、没配 Key、或接口读不到：入口完全不出现
      AiAvailability.enabled.value = false;
      if (mounted) setState(() => _aiEnabled = false);
    }
  }

  Future<void> _openAi() async {
    const List<String> surfaces = <String>[
      'home',
      'content',
      'groups',
      'bible',
    ];
    final int safeIndex = _index >= 0 && _index < surfaces.length ? _index : 0;
    final String? target = await AiChatPage.show(
      context,
      surfaces[safeIndex],
    );
    if (!mounted || target == null) return;
    await _navigateFromAi(target);
  }

  /// 小青识别到“打开某页”后，由主界面统一落地；不请求模型、不扣次数。
  Future<void> _navigateFromAi(String target) async {
    // 具体经文：bible_ref:书卷号:章[:节]。
    if (target.startsWith('bible_ref:')) {
      final List<String> parts = target.split(':');
      final int? bookId = parts.length > 1 ? int.tryParse(parts[1]) : null;
      final int? chapter = parts.length > 2 ? int.tryParse(parts[2]) : null;
      final int? verse = parts.length > 3 ? int.tryParse(parts[3]) : null;
      BibleBook? book;
      for (final BibleBook candidate in bibleBooks) {
        if (candidate.id == bookId) {
          book = candidate;
          break;
        }
      }
      if (book != null && chapter != null) {
        _open(
          BibleReaderPage(book: book, chapter: chapter, verse: verse),
        );
        return;
      }
      _goToRoot(3);
      return;
    }
    if (target.startsWith('search:')) {
      final String query = Uri.decodeComponent(
        target.substring('search:'.length),
      ).trim();
      _open(
        query.isEmpty ? const SearchPage() : SearchPage(initialQuery: query),
      );
      return;
    }
    if (target == 'bible_last') {
      await _openLastBible();
      return;
    }
    switch (target) {
      case 'home':
        _goToRoot(0);
        return;
      case 'content':
        _goToRoot(1);
        return;
      case 'groups':
        _goToRoot(2);
        return;
      case 'bible':
        _goToRoot(3);
        return;
      case 'class':
        _open(const ClassPage());
        return;
      case 'search':
        _open(const SearchPage());
        return;
      case 'announcement':
        // “打开公告页”是首页“本周公告”对应的详情页，不是通知中心。
        await _openLatestAnnouncement();
        return;
      case 'latest_notice':
        await _openLatestNotice();
        return;
      case 'latest_event':
        await _openLatestEvent();
        return;
      case 'latest_homework':
        await _openLatestHomework();
        return;
      case 'latest_quiz':
        await _openLatestQuiz();
        return;
      case 'notifications':
        _open(const NotificationsPage());
        return;
      case 'settings':
        _open(SettingsPage(onDisconnected: widget.onDisconnected));
        return;
    }
  }

  /// 打开上次读到的那一章；没有记录就回圣经页，让用户自己选。
  Future<void> _openLastBible() async {
    final BiblePlace? place = await BiblePrefs.lastRead();
    if (!mounted) return;
    final BibleBook? book = place == null ? null : bibleBookById(place.bookId);
    if (place == null || book == null) {
      _goToRoot(3);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(tr('还没有读经记录，先打开圣经读一章吧'))),
      );
      return;
    }
    _open(BibleReaderPage(book: book, chapter: place.chapter));
  }

  Future<void> _openLatestNotice() async {
    try {
      final List<ClassNotice> notices = await Api.notices();
      if (!mounted) return;
      if (notices.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(tr('课堂里还没有通知'))),
        );
        return;
      }
      ClassNotice full = notices.first;
      if (full.body.trim().isEmpty) full = await Api.notice(full.id);
      if (!mounted) return;
      _open(NoticePage(notice: full));
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(tr('通知暂时打不开，请稍后再试'))),
      );
    }
  }

  Future<void> _openLatestHomework() async {
    try {
      final List<HomeworkSummary> homeworks = await Api.homeworks();
      if (!mounted) return;
      if (homeworks.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(tr('课堂里还没有作业'))),
        );
        return;
      }
      _open(HomeworkPage(homeworkId: homeworks.first.id));
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(tr('作业暂时打不开，请稍后再试'))),
      );
    }
  }

  Future<void> _openLatestQuiz() async {
    try {
      final List<QuizSummary> quizzes = await Api.quizzes();
      if (!mounted) return;
      if (quizzes.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(tr('课堂里还没有测验'))),
        );
        return;
      }
      _open(QuizPage(quizId: quizzes.first.id));
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(tr('测验暂时打不开，请稍后再试'))),
      );
    }
  }

  Future<void> _openLatestEvent() async {
    try {
      final List<ClassEventSummary> events = await Api.events();
      if (!mounted) return;
      if (events.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(tr('还没有活动安排'))),
        );
        return;
      }
      ClassEventSummary? chosen;
      for (final ClassEventSummary event in events) {
        if (event.startsAt == null || event.hasEnded) continue;
        if (chosen == null || event.startsAt!.isBefore(chosen.startsAt!)) {
          chosen = event;
        }
      }
      _open(EventPage(eventId: (chosen ?? events.first).id));
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(tr('活动暂时打不开，请稍后再试'))),
      );
    }
  }

  Future<void> _openLatestAnnouncement() async {
    try {
      final HomeData home = await Api.home();
      if (!mounted) return;
      final AnnouncementBrief? latest = home.announcement;
      if (latest == null || latest.id <= 0) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(tr('还没有发布公告'))),
        );
        return;
      }
      _open(AnnouncementPage(id: latest.id));
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(tr('公告暂时打不开，请稍后再试'))),
      );
    }
  }

  @override
  void dispose() {
    AiNav.handler = null;
    WidgetsBinding.instance.removeObserver(this);
    UpdatesController.instance.stop();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // 后台开关可能在 App 开着时被改；回到前台重新问一次，关了就立刻收起入口
    if (state == AppLifecycleState.resumed) unawaited(_loadAiConfig());
  }

  void _goTo(int index) => setState(() => _index = index);

  /// 切 Tab 前先回到主界面：从详情页里问“打开首页”时不能把人留在详情页。
  void _goToRoot(int index) {
    appNavigatorKey.currentState?.popUntil(
      (Route<dynamic> route) => route.isFirst,
    );
    _goTo(index);
  }

  void _open(Widget page) {
    Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (BuildContext _) => page));
  }

  void _openNotifications() => _open(const NotificationsPage());

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          children: <Widget>[
            AppTopBar(
              onTapSearch: () => _open(const SearchPage()),
              onTapNotifications: _openNotifications,
              onTapSettings: () =>
                  _open(SettingsPage(onDisconnected: widget.onDisconnected)),
              onTapAi: _aiEnabled ? _openAi : null,
            ),
            // 断网时像微信那样在顶部提示，缓存内容照常看
            const OfflineBanner(),
            Expanded(
              child: LayoutBuilder(
                builder: (BuildContext context, BoxConstraints constraints) {
                  // iPad / 大屏：限制阅读宽度并居中；手机宽度本来就更窄，不受影响。
                  final double width = math.min(
                    constraints.maxWidth,
                    840.0,
                  );
                  return MediaQuery(
                    data: MediaQuery.of(context).copyWith(
                      size: Size(
                        width,
                        MediaQuery.sizeOf(context).height,
                      ),
                    ),
                    child: Center(
                      child: SizedBox(
                        width: width,
                        height: constraints.maxHeight,
                        child: IndexedStack(
                          index: _index,
                          children: <Widget>[
                            HomePage(active: _index == 0),
                            const ContentPage(),
                            const GroupsPage(),
                            const BiblePage(),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
      bottomNavigationBar: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          const MiniPlayer(),
          _BottomBar(index: _index, onChanged: _goTo),
        ],
      ),
    );
  }
}

class _BottomBar extends StatelessWidget {
  const _BottomBar({required this.index, required this.onChanged});

  final int index;
  final ValueChanged<int> onChanged;

  static const List<_Tab> _tabs = <_Tab>[
    _Tab(label: '首页', icon: Icons.home_outlined, activeIcon: Icons.home),
    _Tab(
      label: '内容',
      icon: Icons.smart_display_outlined,
      activeIcon: Icons.smart_display,
    ),
    _Tab(label: '小组', icon: Icons.groups_outlined, activeIcon: Icons.groups),
    _Tab(
      label: '圣经',
      icon: Icons.menu_book_outlined,
      activeIcon: Icons.menu_book,
    ),
  ];

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: context.colors.bar,
        border: Border(top: BorderSide(color: context.colors.divider)),
      ),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: 62,
          child: Row(
            children: List<Widget>.generate(_tabs.length, (int i) {
              final _Tab tab = _tabs[i];
              final bool selected = i == index;
              return Expanded(
                child: InkWell(
                  onTap: () => onChanged(i),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: <Widget>[
                      Icon(
                        selected ? tab.activeIcon : tab.icon,
                        size: 24,
                        color: selected
                            ? context.colors.accent
                            : context.colors.textSecondary,
                      ),
                      const SizedBox(height: 3),
                      Text(
                        tr(tab.label),
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: selected
                              ? FontWeight.w600
                              : FontWeight.w400,
                          color: selected
                              ? context.colors.accent
                              : context.colors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              );
            }),
          ),
        ),
      ),
    );
  }
}

class _Tab {
  const _Tab({
    required this.label,
    required this.icon,
    required this.activeIcon,
  });

  final String label;
  final IconData icon;
  final IconData activeIcon;
}
