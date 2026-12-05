import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../data/ai_availability.dart';
import '../data/ai_nav.dart';
import '../data/app_language.dart';
import '../data/app_route_observer.dart';
import '../data/bible_selection.dart';
import '../data/notification_router.dart';
import '../data/xiaoqing_float_state.dart';
import '../pages/ai_chat_page.dart';
import '../theme/app_theme.dart';
import 'xiaoqing_mascot.dart';

/// 悬浮在详情页上的小青。
///
/// 只在主界面之上推入了整页时出现（首页、四个 Tab 上不出现），
/// 有聊天弹层或对话框时自动让开。可以拖着走，松手贴到最近的边，
/// 点一下打开小青聊天。
class XiaoqingFloat extends StatefulWidget {
  const XiaoqingFloat({super.key});

  @override
  State<XiaoqingFloat> createState() => _XiaoqingFloatState();
}

class _XiaoqingFloatState extends State<XiaoqingFloat> {
  static const double _size = 60;
  static const double _margin = 8;

  /// 换页也记住上次拖到的位置。
  static Offset? _saved;

  static const List<XiaoqingMood> _antics = <XiaoqingMood>[
    XiaoqingMood.reading,
    XiaoqingMood.watching,
    XiaoqingMood.coffee,
    XiaoqingMood.music,
    XiaoqingMood.thinking,
    XiaoqingMood.typing,
    XiaoqingMood.happy,
  ];

  final math.Random _random = math.Random();
  Timer? _anticTimer;
  XiaoqingMood _mood = XiaoqingMood.idle;
  XiaoqingMood? _lastAntic;

  Offset? _position;
  bool _dragging = false;

  @override
  void initState() {
    super.initState();
    _scheduleAntic();
  }

  @override
  void dispose() {
    _anticTimer?.cancel();
    super.dispose();
  }

  /// 待机一会儿就换个动作：翻书、看望远镜、拿放大镜、记笔记、笑一下。
  void _scheduleAntic() {
    _anticTimer?.cancel();
    _anticTimer = Timer(Duration(milliseconds: 2600 + _random.nextInt(2600)), () {
      if (!mounted) return;
      XiaoqingMood next = _antics[_random.nextInt(_antics.length)];
      if (next == _lastAntic) {
        next = _antics[(_antics.indexOf(next) + 1) % _antics.length];
      }
      _lastAntic = next;
      setState(() => _mood = next);
      // 做完这个动作再回到普通待机，过一会儿换下一个。
      _anticTimer = Timer(const Duration(milliseconds: 2800), () {
        if (!mounted) return;
        setState(() => _mood = XiaoqingMood.idle);
        _scheduleAntic();
      });
    });
  }

  bool get _visible =>
      AiAvailability.enabled.value &&
      appPageDepth.value > 1 &&
      appPopupDepth.value == 0 &&
      xiaoqingFloatSuppress.value == 0;

  Offset _clamp(Offset value, Size screen, EdgeInsets padding, double bottom) {
    final double maxLeft = screen.width - _size - _margin;
    final double maxTop = screen.height - bottom - _size - _margin;
    return Offset(
      value.dx.clamp(_margin, maxLeft < _margin ? _margin : maxLeft),
      value.dy.clamp(padding.top + _margin, maxTop < padding.top ? padding.top : maxTop),
    );
  }

  Offset _defaultPosition(Size screen, EdgeInsets padding, double bottom) {
    return Offset(
      screen.width - _size - 14,
      screen.height - bottom - _size - 96,
    );
  }

  /// 松手后贴向更近的一侧，别停在屏幕中间挡内容。
  void _snap(Size screen, EdgeInsets padding, double bottom) {
    final Offset current = _position ?? _defaultPosition(screen, padding, bottom);
    final bool left = current.dx + _size / 2 < screen.width / 2;
    final Offset target = Offset(
      left ? _margin + 6 : screen.width - _size - _margin - 6,
      current.dy,
    );
    setState(() {
      _dragging = false;
      _position = _clamp(target, screen, padding, bottom);
    });
    _saved = _position;
  }

  Future<void> _openChat() async {
    final BuildContext? navContext = appNavigatorKey.currentContext;
    if (navContext == null) return;
    final reference = BibleSelection.current.value;
    final String? target = await AiChatPage.show(
      navContext,
      reference == null ? 'content' : 'bible',
      bibleRef: reference,
    );
    if (target == null || !mounted) return;
    // 和小青聊完要打开的页面，交给主界面统一处理（经文章节、公告等）。
    await AiNav.handler?.call(target);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge(<Listenable>[
        AiAvailability.enabled,
        appPageDepth,
        appPopupDepth,
        xiaoqingFloatSuppress,
      ]),
      builder: (BuildContext context, Widget? _) {
        if (!_visible) return const SizedBox.shrink();
        final Size screen = MediaQuery.sizeOf(context);
        final EdgeInsets padding = MediaQuery.paddingOf(context);
        final double bottom = padding.bottom + MediaQuery.viewInsetsOf(context).bottom;
        _position ??= _clamp(
          _saved ?? _defaultPosition(screen, padding, bottom),
          screen,
          padding,
          bottom,
        );
        final Offset pos = _clamp(_position!, screen, padding, bottom);

        return AnimatedPositioned(
          duration: _dragging
              ? Duration.zero
              : const Duration(milliseconds: 180),
          curve: Curves.easeOut,
          left: pos.dx,
          top: pos.dy,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onPanStart: (_) {
              setState(() => _dragging = true);
            },
            onPanUpdate: (DragUpdateDetails details) {
              setState(() {
                _position = _clamp(
                  ( _position ?? pos) + details.delta,
                  screen,
                  padding,
                  bottom,
                );
              });
            },
            onPanEnd: (_) {
              _snap(screen, padding, bottom);
            },
            child: Semantics(
              button: true,
              label: tr('小青', 'QJW AI'),
              child: Container(
                width: _size,
                height: _size,
                padding: const EdgeInsets.all(3),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: context.colors.background.withValues(alpha: 0.92),
                  boxShadow: <BoxShadow>[
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.14),
                      blurRadius: 14,
                      offset: const Offset(0, 5),
                    ),
                  ],
                ),
                child: XiaoqingMascot(
                  size: _size - 6,
                  mood: _mood,
                  onTap: _openChat,
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
