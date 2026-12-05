import 'package:flutter/foundation.dart';

/// 小青入口是否可用（后台开关 + Key 配置）。
/// 主界面加载配置后写入，详情页的悬浮小青据此决定要不要出现。
class AiAvailability {
  AiAvailability._();

  static final ValueNotifier<bool> enabled = ValueNotifier<bool>(false);
}
