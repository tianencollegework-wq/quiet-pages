import 'package:flutter/material.dart';

import '../data/app_language.dart';
import '../data/models.dart';
import '../theme/app_theme.dart';

/// 课堂页上方的「城市捉迷藏」入口：主持人开房后才出现，和现场游戏并排。
/// 只显示房间码、人数和规则，点进去由 WebView 接管。
class HideLiveCard extends StatelessWidget {
  const HideLiveCard({super.key, required this.hide, required this.onTap});

  final HideActiveInfo hide;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final String action = hide.alreadyJoined
        ? tr('返回')
        : !hide.joinable
        ? tr('已满')
        : tr('加入');
    final String mode = hide.convert
        ? tr('被抓后变抓捕者', 'You become a catcher when caught')
        : tr('被抓后出局观战', 'You watch after being caught');
    return Padding(
      padding: const EdgeInsets.only(top: 12, bottom: 8),
      child: Material(
        color: Colors.transparent,
        borderRadius: const BorderRadius.all(Radius.circular(18)),
        clipBehavior: Clip.antiAlias,
        child: Ink(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: <Color>[Color(0xFF0E2E36), Color(0xFF1F5A54)],
            ),
          ),
          child: InkWell(
            onTap: onTap,
            child: Stack(
              children: <Widget>[
                Positioned(
                  right: -30,
                  top: -46,
                  child: Container(
                    width: 118,
                    height: 118,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: Colors.white.withValues(alpha: 0.05),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 13, 14),
                  child: Row(
                    children: <Widget>[
                      Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(13),
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.14),
                          ),
                        ),
                        child: const Icon(
                          Icons.travel_explore,
                          size: 24,
                          color: Colors.white,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Row(
                              children: <Widget>[
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFF7BE0C8)
                                        .withValues(alpha: 0.2),
                                    borderRadius: AppRadius.pill,
                                  ),
                                  child: Text(
                                    tr('藏', 'HIDE'),
                                    style: const TextStyle(
                                      fontSize: 9,
                                      height: 1.3,
                                      fontWeight: FontWeight.w800,
                                      letterSpacing: 0.5,
                                      color: Color(0xFFD6FFF4),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 7),
                                Flexible(
                                  child: Text(
                                    hide.title.trim().isEmpty
                                        ? tr('城市捉迷藏', 'Hide & Seek')
                                        : hide.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 16,
                                      height: 1.3,
                                      fontWeight: FontWeight.w700,
                                      color: Colors.white,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 5),
                            Text(
                              '${tr('房间')} ${hide.code} · '
                              '${hide.playerCount}${tr(' 人在场')} · $mode',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11.5,
                                color: Colors.white.withValues(alpha: 0.72),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 7),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: <Widget>[
                          Text(
                            action,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: hide.joinable || hide.alreadyJoined
                                  ? const Color(0xFFD6FFF4)
                                  : Colors.white.withValues(alpha: 0.55),
                            ),
                          ),
                          const SizedBox(height: 2),
                          Icon(
                            hide.joinable || hide.alreadyJoined
                                ? Icons.arrow_forward_rounded
                                : Icons.lock_outline,
                            size: 18,
                            color: hide.joinable || hide.alreadyJoined
                                ? const Color(0xFFD6FFF4)
                                : Colors.white.withValues(alpha: 0.45),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
