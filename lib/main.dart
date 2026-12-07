import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:just_audio_background/just_audio_background.dart';

import 'app.dart';
import 'data/app_language.dart';
import 'data/deep_links.dart';
import 'data/notification_service.dart';
import 'data/theme_controller.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // 先把这台手机选过的外观和语言读出来，避免启动后再闪一下
  await ThemeController.instance.load();
  await AppLanguageController.instance.load();
  // 本地通知：聚会/作业提醒要能提前交给系统
  await NotificationService.instance.init();

  // 从分享网页点「打开 App」进来的 qingjiaowei://event?id=… ：
  // 先接着，等主界面准备好再打开那场活动。
  if (!kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS)) {
    await DeepLinks.instance.start();
  }

  // 后台播放 + 通知栏控制：只在这两个平台上需要（网页本身有浏览器控制条）
  if (!kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS)) {
    await JustAudioBackground.init(
      androidNotificationChannelId: 'cc.gracelink.qingjiaowei.audio',
      androidNotificationChannelName: tr('青椒味 · 音频播放', 'QJW · Audio'),
      // 播放时通知不能被划掉，暂停后可以
      androidNotificationOngoing: true,
      androidStopForegroundOnPause: true,
    );
  }

  runApp(const QingJiaoWeiApp());
}
