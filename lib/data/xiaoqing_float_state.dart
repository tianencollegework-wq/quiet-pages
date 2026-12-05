import 'package:flutter/foundation.dart';

/// 有页面需要暂时收起小青时加一，悬浮小青据此隐藏。
/// 视频全屏、测验答题、作业作答、现场游戏都用它；计数归零才重新出现。
final ValueNotifier<int> xiaoqingFloatSuppress = ValueNotifier<int>(0);

/// 页面自己持有的一份抑制状态；重复调用 start/stop 不会把计数弄乱，
/// 页面销毁时再 stop 一次也不会减到负数。
class XiaoqingFloatSuppression {
  bool _active = false;

  bool get active => _active;

  void start() {
    if (_active) return;
    _active = true;
    xiaoqingFloatSuppress.value += 1;
  }

  void stop() {
    if (!_active) return;
    _active = false;
    if (xiaoqingFloatSuppress.value > 0) {
      xiaoqingFloatSuppress.value -= 1;
    }
  }

  void dispose() => stop();
}
