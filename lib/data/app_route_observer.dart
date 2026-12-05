import 'package:flutter/material.dart';

/// 全局路由观察者：首页轮播视频在打开别的页面时暂停，回来后继续。
final RouteObserver<PageRoute<dynamic>> appRouteObserver =
    RouteObserver<PageRoute<dynamic>>();

/// 当前压在主界面之上的整页数量（主界面本身算 1）。
/// 详情页的悬浮小青只在 > 1 时出现，所以首页和四个 Tab 上不会有它。
final ValueNotifier<int> appPageDepth = ValueNotifier<int>(0);

/// 当前打开的弹层数量（对话框、底部弹层、菜单）。
/// 有弹层时悬浮小青先让开，避免盖住聊天页或确认框。
final ValueNotifier<int> appPopupDepth = ValueNotifier<int>(0);

/// 只负责数层数，不影响页面行为。
class AppDepthObserver extends NavigatorObserver {
  void _push(Route<dynamic> route) {
    if (route is PopupRoute) {
      appPopupDepth.value += 1;
    } else if (route is PageRoute) {
      appPageDepth.value += 1;
    }
  }

  void _pop(Route<dynamic> route) {
    if (route is PopupRoute) {
      if (appPopupDepth.value > 0) appPopupDepth.value -= 1;
    } else if (route is PageRoute) {
      if (appPageDepth.value > 0) appPageDepth.value -= 1;
    }
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) => _push(route);

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) => _pop(route);

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _pop(route);

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    if (oldRoute != null) _pop(oldRoute);
    if (newRoute != null) _push(newRoute);
  }
}

/// 挂到 MaterialApp.navigatorObservers 上的单例。
final AppDepthObserver appDepthObserver = AppDepthObserver();
