/// 小青聊天结束后要落地到哪个页面（bible_ref、announcement 等）。
///
/// 主界面把自己的跳转逻辑注册进来，悬浮小青和顶栏入口都走这里，
/// 避免各入口各写一套、漏掉返回值。
typedef AiTargetHandler = Future<void> Function(String target);

class AiNav {
  AiNav._();

  static AiTargetHandler? handler;
}
