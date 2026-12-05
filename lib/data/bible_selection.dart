import 'package:flutter/foundation.dart';

import 'bible_reference.dart';

/// 读经页当前选中的经节，供悬浮小青打开聊天时带上上下文。
///
/// 用页面实例做 owner：从读经页跳到另一页时，旧页面的 dispose 不会
/// 把新页面刚设好的经节清掉。
class BibleSelection {
  BibleSelection._();

  static final ValueNotifier<BibleReference?> current =
      ValueNotifier<BibleReference?>(null);

  static Object? _owner;

  static void set(Object owner, BibleReference reference) {
    _owner = owner;
    current.value = reference;
  }

  static void clear(Object owner) {
    if (!identical(_owner, owner)) return;
    _owner = null;
    current.value = null;
  }
}
