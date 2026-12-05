import 'dart:async';

import 'package:flutter/material.dart';

import '../widgets/app_popup_dialog.dart';
import 'models.dart';
import 'notification_router.dart';
import 'popup_state.dart';

/// 开屏提醒的调度：等首页数据、等过应用锁和更新弹窗，再决定弹不弹。
///
/// 一次冷启动最多弹一次；关掉不算完成，下次打开还会弹，直到点过 /
/// 弹够次数 / 到期 / 后台关掉。
class PopupController {
  PopupController._();

  static final PopupController instance = PopupController._();

  AppPopup? _pending;
  bool _unlocked = false;
  bool _shownThisLaunch = false;
  bool _busy = false;

  /// 首页拿到数据后交过来。缓存里的数据不弹，避免翻出已经过期的提醒。
  void submit(AppPopup? popup, {required bool fromCache}) {
    if (fromCache) return;
    _pending = popup;
    unawaited(_tryShow());
  }

  /// 过了启动页、应用锁和更新弹窗之后调用。
  void unlock() {
    _unlocked = true;
    unawaited(_tryShow());
  }

  Future<void> _tryShow() async {
    if (!_unlocked || _shownThisLaunch || _busy) return;
    final AppPopup? popup = _pending;
    if (popup == null) return;
    final DateTime? endsAt = popup.endsAt;
    if (endsAt != null && !DateTime.now().isBefore(endsAt)) return;

    _busy = true;
    try {
      if (!await PopupState.shouldShow(popup)) return;
      // 首页刚出来就怼一个弹窗会显得很急，等一下
      await Future<void>.delayed(const Duration(milliseconds: 800));
      final BuildContext? context = appNavigatorKey.currentContext;
      if (context == null || !context.mounted) return;

      if (!context.mounted) return;
      _shownThisLaunch = true;
      await PopupState.markShown(popup.id);
      if (!context.mounted) return;
      final bool clicked = await showAppPopup(context, popup);
      if (!clicked) return;
      await PopupState.markClicked(popup.id);
      await NotificationRouter.instance.openTarget(
        kind: popup.targetKind,
        id: popup.targetId,
        url: popup.targetUrl,
      );
    } finally {
      _busy = false;
    }
  }
}
