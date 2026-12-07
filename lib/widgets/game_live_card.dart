import 'package:flutter/material.dart';

import '../data/app_language.dart';
import '../data/models.dart';
import '../theme/app_theme.dart';

/// 课堂页上方的现场游戏入口：只在游戏服务器报告有房间时出现。
/// 不和测验/作业/活动混排，因为它是正在发生的、需要马上加入的东西。
class GameLiveCard extends StatelessWidget {
  const GameLiveCard({super.key, required this.game, required this.onTap});

  final GameActiveInfo game;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final String title = game.title.trim().isEmpty ? tr('现场游戏') : game.title;
    final bool ended = game.state == 'final';
    final String action = game.alreadyJoined
        ? (ended ? tr('看结果') : tr('返回'))
        : game.locked
        ? tr('已锁定')
        : !game.joinable
        ? tr('已满')
        : tr('加入');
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
              colors: <Color>[Color(0xFF123A2E), Color(0xFF2A6E46)],
            ),
          ),
          child: InkWell(
            onTap: onTap,
            child: Stack(
              children: <Widget>[
                Positioned(
                  right: -34,
                  top: -42,
                  child: Container(
                    width: 116,
                    height: 116,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: Colors.white.withValues(alpha: 0.055),
                    ),
                  ),
                ),
                Positioned(
                  right: 36,
                  bottom: -52,
                  child: Container(
                    width: 100,
                    height: 100,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: Colors.white.withValues(alpha: 0.04),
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
                          Icons.sports_esports_outlined,
                          size: 23,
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
                                    color: const Color(0xFF91DD5C)
                                        .withValues(alpha: 0.2),
                                    borderRadius: AppRadius.pill,
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: <Widget>[
                                      Container(
                                        width: 5,
                                        height: 5,
                                        decoration: const BoxDecoration(
                                          shape: BoxShape.circle,
                                          color: Color(0xFFA8ED72),
                                        ),
                                      ),
                                      const SizedBox(width: 4),
                                      Text(
                                        tr('现场', 'LIVE'),
                                        style: const TextStyle(
                                          fontSize: 9,
                                          height: 1.3,
                                          fontWeight: FontWeight.w800,
                                          letterSpacing: 0.5,
                                          color: Color(0xFFDFF9CE),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 7),
                                Flexible(
                                  child: Text(
                                    title,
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
                              ended
                                  ? tr('已结束', 'Finished')
                                  : game.alreadyJoined
                                  ? tr('你已加入', 'You are in')
                                  : tr('进行中', 'Live'),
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
                              color: game.joinable
                                  ? const Color(0xFFDDF8CA)
                                  : Colors.white.withValues(alpha: 0.55),
                            ),
                          ),
                          const SizedBox(height: 2),
                          Icon(
                            game.joinable
                                ? Icons.arrow_forward_rounded
                                : Icons.lock_outline,
                            size: 18,
                            color: game.joinable
                                ? const Color(0xFFDDF8CA)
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

/// 第一次玩时问一次名字；以后用 SharedPreferences 记住。
Future<String?> showGameNameSheet(
  BuildContext context, {
  String initialName = '',
  String? title,
  String? subtitle,
}) {
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (BuildContext context) =>
        _GameNameSheet(initialName: initialName, title: title, subtitle: subtitle),
  );
}

class _GameNameSheet extends StatefulWidget {
  const _GameNameSheet({
    required this.initialName,
    this.title,
    this.subtitle,
  });

  final String initialName;
  final String? title;
  final String? subtitle;

  @override
  State<_GameNameSheet> createState() => _GameNameSheetState();
}

class _GameNameSheetState extends State<_GameNameSheet> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.initialName,
  );
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final String name = _controller.text.trim();
    if (name.isEmpty) {
      setState(() => _error = tr('写一个名字，报告里会用'));
      return;
    }
    if (name.length > 20) {
      setState(() => _error = tr('名字最多 20 个字'));
      return;
    }
    Navigator.of(context).pop(name);
  }

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    return Material(
      color: colors.surface,
      borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      child: Padding(
        padding: EdgeInsets.only(
          left: 20,
          right: 20,
          top: 12,
          bottom: MediaQuery.viewInsetsOf(context).bottom + 22,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Center(
              child: Container(
                width: 34,
                height: 4,
                decoration: BoxDecoration(
                  color: colors.divider,
                  borderRadius: AppRadius.pill,
                ),
              ),
            ),
            const SizedBox(height: 18),
            Text(
              widget.title ?? tr('加入现场游戏'),
              style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 6),
            Text(
              widget.subtitle ??
                  tr(
                    '用真名或大家认得出的名字，主持人的报告里会显示。',
                    'Use a name your group will recognize. It appears in the host report.',
                  ),
              style: TextStyle(
                fontSize: 13,
                height: 1.55,
                color: colors.textSecondary,
              ),
            ),
            const SizedBox(height: 17),
            TextField(
              controller: _controller,
              autofocus: true,
              maxLength: 20,
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => _submit(),
              onChanged: (_) {
                if (_error != null) setState(() => _error = null);
              },
              decoration: InputDecoration(
                hintText: tr('例如：小明', 'e.g. Alex'),
                counterText: '',
                errorText: _error,
                filled: true,
                fillColor: colors.surfaceHigh,
                border: OutlineInputBorder(
                  borderRadius: AppRadius.card,
                  borderSide: BorderSide.none,
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: AppRadius.card,
                  borderSide: BorderSide.none,
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: AppRadius.card,
                  borderSide: BorderSide(color: colors.accent),
                ),
              ),
            ),
            const SizedBox(height: 14),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: _submit,
                style: FilledButton.styleFrom(
                  backgroundColor: colors.accent,
                  foregroundColor: colors.onAccent,
                  minimumSize: const Size.fromHeight(50),
                  shape: const RoundedRectangleBorder(
                    borderRadius: AppRadius.pill,
                  ),
                ),
                child: Text(tr('用这个名字加入')),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
