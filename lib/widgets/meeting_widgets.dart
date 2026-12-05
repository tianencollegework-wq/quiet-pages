import 'package:flutter/material.dart';

import '../data/app_language.dart';
import '../data/format.dart';
import '../data/models.dart';
import '../theme/app_theme.dart';
import 'app_widgets.dart';

/// 「进入线上聚会」按钮。
/// 能不能点完全由后端给的状态决定：
///   open   → 可点，唤起 Zoom
///   before → 显示开放时间
///   after  → 已结束
///   off    → 线下聚会，不显示按钮
class JoinMeetingButton extends StatelessWidget {
  const JoinMeetingButton({
    super.key,
    required this.meeting,
    this.compact = false,
  });

  final MeetingInfo meeting;

  /// 小组列表里用紧凑版：不占整行，没开始时只显示一行开放时间。
  final bool compact;

  static TextStyle _hint(BuildContext context) => TextStyle(
    fontSize: 12,
    height: 1.45,
    color: context.colors.textSecondary,
  );

  String _beforeHint() {
    if (meeting.onlineOpensAt == null) {
      return tr('聚会开始前 20 分钟可以进来', 'Opens 20 minutes earlier');
    }
    return tr(
      '${dateTimeLabel(meeting.onlineOpensAt)} 后可以进来',
      'Opens at ${dateTimeLabel(meeting.onlineOpensAt)}',
    );
  }

  @override
  Widget build(BuildContext context) {
    switch (meeting.onlineStatus) {
      case 'open':
        if (compact) {
          return Align(
            alignment: Alignment.centerRight,
            child: FilledButton.icon(
              style: FilledButton.styleFrom(
                minimumSize: const Size(0, 40),
                padding: const EdgeInsets.symmetric(horizontal: 14),
              ),
              onPressed: () => openExternal(context, meeting.onlineUrl),
              icon: const Icon(Icons.videocam_outlined, size: 18),
              label: Text(tr('进入线上聚会')),
            ),
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            FilledButton.icon(
              onPressed: () => openExternal(context, meeting.onlineUrl),
              icon: const Icon(Icons.videocam_outlined, size: 20),
              label: Text(tr('进入线上聚会')),
            ),
            if (meeting.onlineNote != null) ...<Widget>[
              const SizedBox(height: 8),
              Text(
                meeting.onlineNote!,
                textAlign: TextAlign.center,
                style: _hint(context),
              ),
            ],
          ],
        );
      case 'before':
        if (compact) {
          return Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Row(
              children: <Widget>[
                Icon(
                  Icons.schedule,
                  size: 15,
                  color: context.colors.textSecondary,
                ),
                const SizedBox(width: 6),
                Expanded(child: Text(_beforeHint(), style: _hint(context))),
              ],
            ),
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            FilledButton(
              onPressed: null,
              child: Text(tr('线上聚会还没开始', 'The online meeting has not started')),
            ),
            const SizedBox(height: 8),
            Text(
              _beforeHint(),
              textAlign: TextAlign.center,
              style: _hint(context),
            ),
          ],
        );
      case 'after':
        if (compact) {
          return Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Row(
              children: <Widget>[
                Icon(
                  Icons.event_busy_outlined,
                  size: 15,
                  color: context.colors.textSecondary,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    tr('本次线上聚会已结束', 'This online meeting has ended'),
                    style: _hint(context),
                  ),
                ),
              ],
            ),
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            FilledButton(
              onPressed: null,
              child: Text(tr('本次线上聚会已结束', 'This online meeting has ended')),
            ),
          ],
        );
      default:
        return const SizedBox.shrink();
    }
  }
}
