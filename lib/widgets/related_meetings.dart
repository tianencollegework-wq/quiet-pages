import 'package:flutter/material.dart';

import '../data/app_language.dart';
import '../data/format.dart';
import '../data/models.dart';
import '../theme/app_theme.dart';

/// 活动 / 通知详情里的「相关聚会」入口。
class RelatedMeetingsSection extends StatelessWidget {
  const RelatedMeetingsSection({
    super.key,
    required this.meetings,
    required this.onTap,
  });

  final List<RelatedMeeting> meetings;
  final ValueChanged<RelatedMeeting> onTap;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          tr('相关聚会'),
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 10),
        for (final RelatedMeeting meeting in meetings)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Material(
              color: context.colors.surface,
              borderRadius: AppRadius.card,
              child: InkWell(
                borderRadius: AppRadius.card,
                onTap: () => onTap(meeting),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(14, 13, 10, 13),
                  child: Row(
                    children: <Widget>[
                      Container(
                        width: 42,
                        height: 42,
                        decoration: BoxDecoration(
                          color: context.colors.accent.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(13),
                        ),
                        child: Icon(
                          Icons.groups_outlined,
                          size: 22,
                          color: context.colors.accent,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              meeting.topic,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 5),
                            Text(
                              <String>[
                                relatedMeetingTimeLabel(meeting),
                                if (meeting.place != null && !meeting.isOnline)
                                  meeting.place!,
                              ].join(' · '),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12,
                                color: context.colors.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Icon(
                        Icons.chevron_right,
                        size: 20,
                        color: context.colors.textSecondary,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
