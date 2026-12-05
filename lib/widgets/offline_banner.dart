import 'dart:async';

import 'package:flutter/material.dart';

import '../data/app_language.dart';
import '../data/net_status.dart';
import '../theme/app_theme.dart';

/// 断网时顶部的一条提示（类似微信那条），联网后自动消失。
class OfflineBanner extends StatelessWidget {
  const OfflineBanner({super.key});

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: NetStatus.instance,
      builder: (BuildContext context, Widget? _) {
        if (!NetStatus.instance.offline) return const SizedBox.shrink();
        final Color warn = context.colors.warning;
        return Material(
          color: warn.withValues(alpha: 0.14),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 7, 8, 7),
            child: Row(
              children: <Widget>[
                Icon(Icons.wifi_off_rounded, size: 15, color: warn),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    tr('网络连接失败，正在显示缓存内容'),
                    style: TextStyle(fontSize: 12.5, height: 1.3, color: warn),
                  ),
                ),
                TextButton(
                  onPressed: () => unawaited(NetStatus.instance.probeNow()),
                  style: TextButton.styleFrom(
                    minimumSize: const Size(0, 30),
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    foregroundColor: context.colors.accent,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  child: Text(
                    tr('重试'),
                    style: const TextStyle(fontSize: 12.5),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
